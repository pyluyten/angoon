use crate::{
    api::git::{ConflictFile, MergeChoice, MergePlan, SyncStatus},
    sync::{commit_signature, status},
};
use anyhow::{ensure, Context, Result};
use git2::{build::CheckoutBuilder, Index, IndexEntry, Repository};
use std::path::Path;

fn version(
    repo: &Repository,
    entry: Option<&IndexEntry>,
    supported: &mut bool,
    budget: &mut usize,
) -> Result<Option<String>> {
    let Some(entry) = entry else { return Ok(None) };
    if entry.mode != 0o100644 {
        *supported = false;
        return Ok(Some("Special file type".into()));
    }
    let blob = repo.find_blob(entry.id)?;
    if blob.size() <= *budget && !blob.is_binary() {
        if let Ok(text) = std::str::from_utf8(blob.content()) {
            *budget -= blob.size();
            return Ok(Some(text.to_owned()));
        }
    }
    *supported = false;
    Ok(Some("Binary, oversized or non-UTF-8 content".into()))
}

// Rebuild a fresh in-memory index on approval. No native handle or draft
// survives navigation away from the screen.
fn prepare(repo: &Repository) -> Result<(MergePlan, Index)> {
    let state = status(repo)?;
    ensure!(
        !state.blocked && state.changes.is_empty(),
        "The notebook has local changes."
    );
    let branch = state.branch;
    let local = repo.head()?.peel_to_commit()?;
    let remote = repo
        .find_reference(&format!("refs/remotes/origin/{branch}"))?
        .peel_to_commit()?;
    let (a, b) = repo.graph_ahead_behind(local.id(), remote.id())?;
    ensure!(a > 0 && b > 0, "The branches no longer diverge.");
    let base = repo.find_commit(
        repo.merge_base(local.id(), remote.id())
            .context("No common ancestor")?,
    )?;
    let diff = repo.diff_tree_to_tree(Some(&base.tree()?), Some(&remote.tree()?), None)?;
    let incoming = diff
        .deltas()
        .map(|d| {
            let name = d.new_file().path_bytes().unwrap_or_default();
            format!(
                "{} {}",
                match d.status() {
                    git2::Delta::Added => "+",
                    git2::Delta::Deleted => "−",
                    _ => "M",
                },
                String::from_utf8_lossy(name)
            )
        })
        .collect();
    let index = repo.merge_commits(&local, &remote, None)?;
    let mut budget = 8 * 1024 * 1024;
    let mut conflicts = vec![];
    for conflict in index.conflicts()? {
        let c = conflict?;
        let entries = [c.ancestor.as_ref(), c.our.as_ref(), c.their.as_ref()];
        let first = entries
            .iter()
            .flatten()
            .next()
            .context("Could not read conflict")?;
        let path = String::from_utf8_lossy(&first.path);
        let mut supported = entries.iter().flatten().count() >= 2
            && entries.iter().flatten().all(|e| e.path == first.path)
            && matches!(path, std::borrow::Cow::Borrowed(_))
            && path.to_lowercase().ends_with(".md");
        // A missing side must represent a deletion, never a directory.
        for tree in [local.tree()?, remote.tree()?] {
            if let Ok(entry) = tree.get_path(Path::new(path.as_ref())) {
                supported &= entry.filemode() == 0o100644;
            }
        }
        conflicts.push(ConflictFile {
            path: path.into_owned(),
            base: version(repo, c.ancestor.as_ref(), &mut supported, &mut budget)?,
            local: version(repo, c.our.as_ref(), &mut supported, &mut budget)?,
            remote: version(repo, c.their.as_ref(), &mut supported, &mut budget)?,
            supported,
        });
    }
    Ok((
        MergePlan {
            branch,
            local_id: local.id().to_string(),
            remote_id: remote.id().to_string(),
            conflicts,
            incoming,
        },
        index,
    ))
}

pub(crate) fn preview(root: &Path) -> Result<MergePlan> {
    Ok(prepare(&Repository::open(root.join("notes"))?)?.0)
}

pub(crate) fn apply(
    root: &Path,
    branch: &str,
    local_id: &str,
    remote_id: &str,
    choices: Vec<MergeChoice>,
) -> Result<SyncStatus> {
    let repo = Repository::open(root.join("notes"))?;
    let reference = format!("refs/heads/{branch}");
    let mut tx = repo.transaction()?;
    tx.lock_ref(&reference)?;
    tx.lock_ref(&format!("refs/remotes/origin/{branch}"))?;
    let (plan, mut index) = prepare(&repo)?;
    ensure!(
        plan.branch == branch && plan.local_id == local_id && plan.remote_id == remote_id,
        "The versions have changed. Cancel and check again."
    );
    ensure!(
        choices.len() == plan.conflicts.len(),
        "Incomplete decisions"
    );
    for (item, choice) in plan.conflicts.iter().zip(choices) {
        ensure!(
            item.supported && choice.path == item.path,
            "Unresolved or unsupported conflict"
        );
        let path = Path::new(&item.path);
        let conflict = index.conflict_get(path)?;
        let selected = match choice.side.as_str() {
            "local" => conflict.our,
            "remote" => conflict.their,
            "manual" if conflict.our.is_some() && conflict.their.is_some() => {
                let mut entry = conflict.our.unwrap();
                entry.id = repo.blob(choice.text.as_bytes())?;
                entry.file_size = choice.text.len() as u32;
                Some(entry)
            }
            _ => anyhow::bail!("Invalid resolution"),
        };
        index.conflict_remove(path)?;
        if let Some(mut entry) = selected {
            entry.flags &= !0x3000;
            index.add(&entry)?;
        }
    }
    ensure!(!index.has_conflicts(), "Conflicts remain");
    let tree = repo.find_tree(index.write_tree_to(&repo)?)?;
    let local = repo.find_commit(local_id.parse()?)?;
    let remote = repo.find_commit(remote_id.parse()?)?;
    let sig = commit_signature()?;
    let id = repo.commit(
        None,
        &sig,
        &sig,
        "Merge notes",
        &tree,
        &[&local, &remote],
    )?;
    tx.set_target(&reference, id, Some(&sig), "Angoon merge")?;
    let state = status(&repo)?;
    ensure!(
        state.branch == branch && !state.blocked && state.changes.is_empty(),
        "The notebook has changed."
    );
    repo.checkout_tree(
        tree.as_object(),
        Some(CheckoutBuilder::new().safe().overwrite_ignored(false)),
    )?;
    tx.commit()?;
    status(&repo)
}

#[cfg(test)]
mod tests {
    use super::*;
    use git2::{Oid, Signature};

    fn fixture(remote_path: &str) -> Result<tempfile::TempDir> {
        let root = tempfile::tempdir()?;
        let repo = Repository::init(root.path().join("notes"))?;
        repo.set_head("refs/heads/main")?;
        let sig = Signature::now("Test", "test@localhost")?;
        let commit =
            |reference: &str, path: &str, content: &[u8], parent: Option<Oid>| -> Result<Oid> {
                let parent = parent.map(|id| repo.find_commit(id)).transpose()?;
                let mut builder = repo.treebuilder(None)?;
                builder.insert(path, repo.blob(content)?, 0o100644)?;
                let tree = repo.find_tree(builder.write()?)?;
                Ok(repo.commit(
                    Some(reference),
                    &sig,
                    &sig,
                    "test",
                    &tree,
                    &parent.iter().collect::<Vec<_>>(),
                )?)
            };
        let base = commit("HEAD", "base.md", b"base", None)?;
        commit("HEAD", "local.txt", b"local", Some(base))?;
        commit(
            "refs/remotes/origin/main",
            remote_path,
            b"distant",
            Some(base),
        )?;
        repo.checkout_head(Some(CheckoutBuilder::new().force()))?;
        Ok(root)
    }

    #[test]
    fn clean_divergence_requires_explicit_merge_and_has_two_parents() -> Result<()> {
        let root = fixture("remote.md")?;
        let plan = preview(root.path())?;
        assert!(plan.conflicts.is_empty());
        assert!(!root.path().join("notes/remote.md").exists());
        let state = apply(
            root.path(),
            &plan.branch,
            &plan.local_id,
            &plan.remote_id,
            vec![],
        )?;
        assert!(state.changes.is_empty());
        let repo = Repository::open(root.path().join("notes"))?;
        let head = repo.head()?.peel_to_commit()?;
        assert_eq!(head.parent_count(), 2);
        assert_eq!(head.author().when().offset_minutes(), 0);
        assert_eq!(head.committer().when().offset_minutes(), 0);
        assert_eq!(head.parent_id(0)?.to_string(), plan.local_id);
        assert_eq!(head.parent_id(1)?.to_string(), plan.remote_id);
        Ok(())
    }

    #[test]
    fn non_markdown_conflict_cannot_be_forced() -> Result<()> {
        let root = fixture("local.txt")?;
        let plan = preview(root.path())?;
        assert_eq!(plan.conflicts.len(), 1);
        assert!(!plan.conflicts[0].supported);
        let choice = MergeChoice {
            path: "local.txt".into(),
            side: "remote".into(),
            text: String::new(),
        };
        assert!(apply(
            root.path(),
            &plan.branch,
            &plan.local_id,
            &plan.remote_id,
            vec![choice]
        )
        .is_err());
        assert_eq!(
            std::fs::read(root.path().join("notes/local.txt"))?,
            b"local"
        );
        Ok(())
    }
}
