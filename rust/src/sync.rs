use crate::api::git::{remote, SyncAction, SyncStatus};
use anyhow::{ensure, Context, Result};
use base64::{engine::general_purpose::STANDARD_NO_PAD, Engine};
use git2::{
    build::CheckoutBuilder, CertificateCheckStatus, Cred, FetchOptions, PushOptions,
    RemoteCallbacks, Repository, RepositoryState, Status, StatusOptions,
};
use std::{cell::Cell, fs, path::Path, rc::Rc};

pub(crate) fn commit_signature() -> Result<git2::Signature<'static>> {
    let seconds = std::time::SystemTime::now()
        .duration_since(std::time::UNIX_EPOCH)?
        .as_secs();
    let utc = git2::Time::new(seconds.try_into()?, 0);
    Ok(git2::Signature::new("Angoon", "angoon@localhost", &utc)?)
}

fn callbacks<'a>(pin: String, secret: &'a [u8]) -> RemoteCallbacks<'a> {
    let verified = Rc::new(Cell::new(false));
    let checked = verified.clone();
    let mut cb = RemoteCallbacks::new();
    cb.certificate_check(move |cert, _| {
        let hash = cert
            .as_hostkey()
            .and_then(|k| k.hash_sha256())
            .ok_or_else(|| git2::Error::from_str("SSH fingerprint unavailable"))?;
        if format!("SHA256:{}", STANDARD_NO_PAD.encode(hash)) != pin {
            return Err(git2::Error::from_str(
                "The SSH host key has changed. Connection refused.",
            ));
        }
        checked.set(true);
        Ok(CertificateCheckStatus::CertificateOk)
    });
    let mut attempted = false;
    cb.credentials(move |_, user, allowed| {
        if !verified.get() || attempted || !allowed.is_ssh_memory() {
            return Err(git2::Error::from_str("SSH authentication failed"));
        }
        attempted = true;
        let pem =
            std::str::from_utf8(secret).map_err(|_| git2::Error::from_str("Could not read key"))?;
        Cred::ssh_key_from_memory(user.unwrap_or("git"), None, pem, None)
    });
    cb
}

pub(crate) fn status(repo: &Repository) -> Result<SyncStatus> {
    let head = repo
        .head()
        .context("Missing local branch or initial commit")?;
    ensure!(head.is_branch(), "Detached HEAD");
    let branch = head
        .shorthand()
        .context("Could not read branch name")?
        .to_owned();
    let mut opts = StatusOptions::new();
    opts.include_untracked(true).recurse_untracked_dirs(true);
    let mut changes = vec![];
    let mut blocked = repo.state() != RepositoryState::Clean || repo.index()?.has_conflicts();
    for entry in repo.statuses(Some(&mut opts))?.iter() {
        let path = entry.path().context("Non-UTF-8 path")?;
        let flags = entry.status();
        let kind = if flags == Status::WT_NEW {
            "+"
        } else if flags == Status::WT_MODIFIED {
            "M"
        } else if flags == Status::WT_DELETED
            || flags == Status::INDEX_DELETED
            || flags == (Status::WT_DELETED | Status::INDEX_DELETED)
        {
            "D"
        } else {
            "!"
        };
        let regular = if kind == "D" {
            let tracked = entry
                .index_to_workdir()
                .map(|delta| delta.old_file().mode())
                .or_else(|| entry.head_to_index().map(|delta| delta.old_file().mode()));
            matches!(
                tracked,
                Some(git2::FileMode::Blob | git2::FileMode::BlobExecutable)
            )
        } else {
            repo.workdir()
                .unwrap()
                .join(path)
                .symlink_metadata()
                .is_ok_and(|m| m.is_file())
        };
        let image = path.strip_prefix("image/").is_some_and(|name| {
            !name.contains('/') && !name.starts_with('.') && name.to_lowercase().ends_with(".png")
        });
        blocked |= kind == "!" || !(path.to_lowercase().ends_with(".md") || image) || !regular;
        changes.push(format!("{kind} {path}"));
    }
    let counts = repo
        .refname_to_id(&format!("refs/remotes/origin/{branch}"))
        .ok()
        .and_then(|id| repo.graph_ahead_behind(head.target()?, id).ok());
    Ok(SyncStatus {
        branch,
        changes,
        blocked,
        ahead: counts.map(|v| v.0 as u32),
        behind: counts.map(|v| v.1 as u32),
        last_commit_seconds: Some(head.peel_to_commit()?.time().seconds()),
        remote_differs: None,
    })
}

pub(crate) fn run(
    root: &Path,
    action: SyncAction,
    secret: &[u8],
    message: &str,
    expected: &[String],
) -> Result<SyncStatus> {
    let repo = Repository::open(root.join("notes"))?;
    ensure!(!repo.is_bare(), "Repository has no working tree");
    let mut initial = status(&repo)?;
    if matches!(action, SyncAction::Inspect) {
        return Ok(initial);
    }
    let branch = &initial.branch;
    let local = format!("refs/heads/{branch}");
    let tracking = format!("refs/remotes/origin/{branch}");
    let old = repo.refname_to_id(&local)?;
    if matches!(action, SyncAction::Commit) {
        ensure!(
            !initial.blocked && !initial.changes.is_empty() && initial.changes == expected,
            "Changes have been updated. Check the files."
        );
        ensure!(!message.trim().is_empty(), "Empty commit message");
        let mut index = repo.index()?;
        for change in expected {
            let path = Path::new(&change[2..]);
            if change.starts_with("D ") {
                if index.get_path(path, 0).is_some() {
                    index.remove_path(path)?;
                }
            } else {
                index.add_path(path)?;
            }
        }
        let tree = repo.find_tree(index.write_tree()?)?;
        let sig = commit_signature()?;
        repo.commit(
            Some("HEAD"),
            &sig,
            &sig,
            message.trim(),
            &tree,
            &[&repo.find_commit(old)?],
        )?;
        index.write()?;
        return status(&repo);
    }
    let cfg = repo.config()?;
    ensure!(
        cfg.get_string(&format!("branch.{branch}.remote"))
            .ok()
            .as_deref()
            == Some("origin")
            && cfg.get_string(&format!("branch.{branch}.merge")).ok() == Some(local.clone()),
        "Missing or mismatched tracking branch"
    );
    let origin = repo.find_remote("origin")?;
    let (url, endpoint) = remote(origin.url().context("Missing SSH address")?)?;
    ensure!(
        origin.pushurl()?.is_none(),
        "Separate push URLs are unsupported"
    );
    let pin =
        fs::read_to_string(root.join("hosts").join(endpoint)).context("Missing SSH fingerprint")?;
    let mut remote = repo.remote_anonymous(&url)?;
    if matches!(action, SyncAction::Probe) {
        // Read advertised refs only. A fetch would update origin and FETCH_HEAD.
        let connection =
            remote.connect_auth(git2::Direction::Fetch, Some(callbacks(pin, secret)), None)?;
        let tip = connection
            .list()?
            .iter()
            .find(|r| r.name() == local)
            .context("Remote branch not found")?
            .oid();
        initial.remote_differs = Some(tip != old);
        // A new remote commit may not exist in our object database yet.
        let counts = repo.graph_ahead_behind(old, tip).ok();
        initial.ahead = counts.map(|v| v.0 as u32);
        initial.behind = counts.map(|v| v.1 as u32);
        return Ok(initial);
    }
    let mut fetch = FetchOptions::new();
    fetch.remote_callbacks(callbacks(pin.clone(), secret));
    remote.fetch(&[format!("+{local}:{tracking}")], Some(&mut fetch), None)?;
    ensure!(
        remote
            .list()?
            .iter()
            .any(|r| r.name() == local && repo.refname_to_id(&tracking).ok() == Some(r.oid())),
        "Remote branch not found"
    );
    let current = status(&repo)?;
    if matches!(action, SyncAction::Fetch) {
        return Ok(current);
    }
    ensure!(
        current.changes.is_empty()
            && !current.blocked
            && current.branch == *branch
            && repo.refname_to_id(&local)? == old,
        "Local state has changed. Check the notebook."
    );
    let target = repo.refname_to_id(&tracking)?;
    match repo.graph_ahead_behind(old, target)? {
        (0, 0) => {}
        (0, _) => {
            // Never force checkout. Refuse collisions with ignored files too.
            repo.checkout_tree(
                repo.find_commit(target)?.as_object(),
                Some(CheckoutBuilder::new().safe().overwrite_ignored(false)),
            )?;
            repo.reference_matching(&local, target, true, old, "Angoon fast-forward")?;
        }
        (_, 0) => {
            let accepted = Cell::new(false);
            let mut cb = callbacks(pin, secret);
            cb.push_update_reference(|_, reason| {
                if let Some(reason) = reason {
                    return Err(git2::Error::from_str(reason));
                }
                accepted.set(true);
                Ok(())
            });
            let mut opts = PushOptions::new();
            opts.remote_callbacks(cb);
            remote
                .push(&[format!("{local}:{local}")], Some(&mut opts))
                .context("Push rejected. Commit kept on this device")?;
            ensure!(accepted.get(), "Push not confirmed");
            repo.reference(&tracking, old, true, "Angoon push")?;
        }
        _ => anyhow::bail!("Branches have diverged. Manual merge required."),
    }
    status(&repo)
}

#[cfg(test)]
mod tests {
    use super::*;
    use git2::Signature;

    fn repository() -> (tempfile::TempDir, Repository) {
        let root = tempfile::tempdir().unwrap();
        let notes = root.path().join("notes");
        fs::create_dir(&notes).unwrap();
        let repo = Repository::init(notes).unwrap();
        fs::write(root.path().join("notes/mail.md"), "# Mail").unwrap();
        let mut index = repo.index().unwrap();
        index.add_path(Path::new("mail.md")).unwrap();
        let tree = repo.find_tree(index.write_tree().unwrap()).unwrap();
        let signature = Signature::now("Test", "test@example.org").unwrap();
        repo.commit(Some("HEAD"), &signature, &signature, "Add note", &tree, &[])
            .unwrap();
        drop(tree);
        (root, repo)
    }

    #[test]
    fn commits_note_and_png_but_rejects_other_files() {
        let (root, repo) = repository();
        repo.index().unwrap().write().unwrap();
        let dir = root.path().join("notes/image");
        fs::create_dir(&dir).unwrap();
        fs::write(dir.join("dog.png"), [137, 80, 78, 71, 0]).unwrap();
        fs::write(root.path().join("notes/mail.md"), "![dog](image/dog.png)").unwrap();
        let inspected = status(&repo).unwrap();
        assert!(!inspected.blocked);
        assert_eq!(inspected.changes.len(), 2);
        let done = run(
            root.path(),
            SyncAction::Commit,
            &[],
            "Image",
            &inspected.changes,
        )
        .unwrap();
        assert!(done.changes.is_empty());
        let head = repo.head().unwrap().peel_to_commit().unwrap();
        assert_eq!(head.author().when().offset_minutes(), 0);
        assert_eq!(head.committer().when().offset_minutes(), 0);
        fs::write(dir.join("other.txt"), "not a note").unwrap();
        assert!(status(&repo).unwrap().blocked);
    }

    #[test]
    fn reports_and_commits_a_deleted_note() {
        let (root, repo) = repository();
        fs::remove_file(root.path().join("notes/mail.md")).unwrap();

        let inspected = run(root.path(), SyncAction::Inspect, &[], "", &[]).unwrap();
        assert_eq!(inspected.changes, ["D mail.md"]);
        assert!(!inspected.blocked);

        let committed = run(
            root.path(),
            SyncAction::Commit,
            &[],
            "Delete note",
            &inspected.changes,
        )
        .unwrap();
        assert!(committed.changes.is_empty());
        assert!(repo
            .head()
            .unwrap()
            .peel_to_tree()
            .unwrap()
            .get_path(Path::new("mail.md"))
            .is_err());
    }

    #[test]
    fn commits_a_deletion_already_staged_in_the_index() {
        let (root, _) = repository();
        fs::remove_file(root.path().join("notes/mail.md")).unwrap();
        let repo = Repository::open(root.path().join("notes")).unwrap();
        let mut index = repo.index().unwrap();
        index.remove_path(Path::new("mail.md")).unwrap();
        index.write().unwrap();

        let inspected = run(root.path(), SyncAction::Inspect, &[], "", &[]).unwrap();
        assert_eq!(inspected.changes, ["D mail.md"]);
        assert!(!inspected.blocked);

        let committed = run(
            root.path(),
            SyncAction::Commit,
            &[],
            "Delete note",
            &inspected.changes,
        )
        .unwrap();
        assert!(committed.changes.is_empty());
    }

    #[test]
    fn blocks_an_index_deletion_when_the_working_file_still_exists() {
        let (root, _) = repository();
        let repo = Repository::open(root.path().join("notes")).unwrap();
        let mut index = repo.index().unwrap();
        index.remove_path(Path::new("mail.md")).unwrap();
        index.write().unwrap();

        let inspected = run(root.path(), SyncAction::Inspect, &[], "", &[]).unwrap();
        assert_eq!(inspected.changes, ["! mail.md"]);
        assert!(inspected.blocked);
    }
}
