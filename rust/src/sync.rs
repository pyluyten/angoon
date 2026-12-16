use crate::api::git::{remote, SyncAction, SyncStatus};
use anyhow::{ensure, Context, Result};
use base64::{engine::general_purpose::STANDARD_NO_PAD, Engine};
use git2::{
    build::CheckoutBuilder, CertificateCheckStatus, Cred, FetchOptions, PushOptions,
    RemoteCallbacks, Repository, RepositoryState, Status, StatusOptions,
};
use std::{cell::Cell, fs, path::Path, rc::Rc};

fn callbacks<'a>(pin: String, secret: &'a [u8]) -> RemoteCallbacks<'a> {
    let verified = Rc::new(Cell::new(false));
    let checked = verified.clone();
    let mut cb = RemoteCallbacks::new();
    cb.certificate_check(move |cert, _| {
        let hash = cert
            .as_hostkey()
            .and_then(|k| k.hash_sha256())
            .ok_or_else(|| git2::Error::from_str("Empreinte SSH indisponible"))?;
        if format!("SHA256:{}", STANDARD_NO_PAD.encode(hash)) != pin {
            return Err(git2::Error::from_str(
                "Clé SSH du serveur modifiée. Connexion refusée.",
            ));
        }
        checked.set(true);
        Ok(CertificateCheckStatus::CertificateOk)
    });
    let mut attempted = false;
    cb.credentials(move |_, user, allowed| {
        if !verified.get() || attempted || !allowed.is_ssh_memory() {
            return Err(git2::Error::from_str("Authentification SSH refusée"));
        }
        attempted = true;
        let pem =
            std::str::from_utf8(secret).map_err(|_| git2::Error::from_str("Clé illisible"))?;
        Cred::ssh_key_from_memory(user.unwrap_or("git"), None, pem, None)
    });
    cb
}

pub(crate) fn status(repo: &Repository) -> Result<SyncStatus> {
    let head = repo
        .head()
        .context("Branche locale absente ou sans premier commit")?;
    ensure!(head.is_branch(), "HEAD détachée");
    let branch = head
        .shorthand()
        .context("Nom de branche illisible")?
        .to_owned();
    let mut opts = StatusOptions::new();
    opts.include_untracked(true).recurse_untracked_dirs(true);
    let mut changes = vec![];
    let mut blocked = repo.state() != RepositoryState::Clean || repo.index()?.has_conflicts();
    for entry in repo.statuses(Some(&mut opts))?.iter() {
        let path = entry.path().context("Chemin non UTF-8")?;
        let flags = entry.status();
        let kind = if flags == Status::WT_NEW {
            "+"
        } else if flags == Status::WT_MODIFIED {
            "M"
        } else if flags == Status::WT_DELETED {
            "D"
        } else {
            "!"
        };
        let regular = if kind == "D" {
            // Validate the tracked file, including its type, before staging removal.
            entry.index_to_workdir().is_some_and(|delta| {
                matches!(
                    delta.old_file().mode(),
                    git2::FileMode::Blob | git2::FileMode::BlobExecutable
                )
            })
        } else {
            repo.workdir()
                .unwrap()
                .join(path)
                .symlink_metadata()
                .is_ok_and(|m| m.is_file())
        };
        blocked |= kind == "!" || !path.to_lowercase().ends_with(".md") || !regular;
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
    ensure!(!repo.is_bare(), "Dépôt sans fichiers de travail");
    let initial = status(&repo)?;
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
            "Liste des changements modifiée. Vérifie les fichiers."
        );
        ensure!(!message.trim().is_empty(), "Message de commit vide");
        let mut index = repo.index()?;
        for change in expected {
            let path = Path::new(&change[2..]);
            if change.starts_with("D ") {
                index.remove_path(path)?;
            } else {
                index.add_path(path)?;
            }
        }
        let tree = repo.find_tree(index.write_tree()?)?;
        let sig = git2::Signature::now("Angoon", "angoon@localhost")?;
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
        "Branche de suivi absente ou différente"
    );
    let origin = repo.find_remote("origin")?;
    let (url, endpoint) = remote(origin.url().context("Adresse SSH absente")?)?;
    ensure!(
        origin.pushurl()?.is_none(),
        "Adresse d’envoi distincte non prise en charge"
    );
    let pin =
        fs::read_to_string(root.join("hosts").join(endpoint)).context("Empreinte SSH absente")?;
    let mut remote = repo.remote_anonymous(&url)?;
    let mut fetch = FetchOptions::new();
    fetch.remote_callbacks(callbacks(pin.clone(), secret));
    remote.fetch(&[format!("+{local}:{tracking}")], Some(&mut fetch), None)?;
    ensure!(
        remote
            .list()?
            .iter()
            .any(|r| r.name() == local && repo.refname_to_id(&tracking).ok() == Some(r.oid())),
        "Branche distante introuvable"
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
        "État local modifié. Vérifie le carnet."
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
                .context("Envoi refusé. Commit conservé sur cet appareil")?;
            ensure!(accepted.get(), "Envoi non confirmé");
            repo.reference(&tracking, old, true, "Angoon push")?;
        }
        _ => anyhow::bail!("Historiques divergents. Fusion manuelle nécessaire."),
    }
    status(&repo)
}
