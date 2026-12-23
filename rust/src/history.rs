use crate::api::git::{NoteHistory, NoteRevision, RevisionContent};
use anyhow::{ensure, Context, Result};
use git2::{Commit, ErrorCode, Oid, Patch, Repository, Status};
use std::path::Path;

fn blob(commit: &Commit, path: &Path) -> Result<Option<Oid>> {
    match commit.tree()?.get_path(path) {
        Ok(entry) if matches!(entry.filemode(), 0o100644 | 0o100755) => Ok(Some(entry.id())),
        Ok(_) => Ok(None),
        Err(e) if e.code() == ErrorCode::NotFound => Ok(None),
        Err(e) => Err(e.into()),
    }
}

fn parent<'a>(commit: &Commit<'a>) -> Result<Option<Commit<'a>>> {
    if commit.parent_count() == 0 {
        return Ok(None);
    }
    Ok(Some(commit.parent(0)?))
}

pub fn history(root: &Path, path: &Path, cursor: Option<String>) -> Result<NoteHistory> {
    let repo = Repository::open(root.join("notes"))?;
    let head = match repo.head() {
        Ok(reference) => Some(reference.peel_to_commit()?),
        Err(e) if e.code() == ErrorCode::UnbornBranch => None,
        Err(e) => return Err(e.into()),
    };
    let mut page = NoteHistory {
        head: head
            .as_ref()
            .map(|c| c.id().to_string())
            .unwrap_or_default(),
        dirty: head.is_none() || repo.status_file(path)? != Status::CURRENT,
        revisions: vec![],
        next: None,
    };
    let mut current = match cursor {
        Some(id) => Some(repo.find_commit(id.parse()?)?),
        None => head,
    };
    // Follow the checked-out branch. A merge represents its net change
    // against parent zero. Stop at creation instead of crossing a deletion.
    for _ in 0..300 {
        let Some(commit) = current else {
            return Ok(page);
        };
        let Some(oid) = blob(&commit, path)? else {
            return Ok(page);
        };
        current = parent(&commit)?;
        let before = current
            .as_ref()
            .map(|c| blob(c, path))
            .transpose()?
            .flatten();
        if before != Some(oid) {
            page.revisions.push(NoteRevision {
                id: commit.id().to_string(),
                author: commit
                    .author()
                    .name()
                    .unwrap_or("Unknown")
                    .chars()
                    .take(128)
                    .collect(),
                seconds: commit.time().seconds(),
                summary: commit
                    .summary()
                    .ok()
                    .flatten()
                    .unwrap_or("")
                    .chars()
                    .take(256)
                    .collect(),
            });
        }
        if before.is_none() {
            return Ok(page);
        }
    }
    page.next = current.map(|c| c.id().to_string());
    Ok(page)
}

fn text(repo: &Repository, commit: &Commit, path: &Path) -> Result<Option<String>> {
    let Some(oid) = blob(commit, path)? else {
        return Ok(None);
    };
    let data = repo.find_blob(oid)?;
    ensure!(
        !data.is_binary() && data.size() <= 4 * 1024 * 1024,
        "Unsupported note version"
    );
    Ok(Some(std::str::from_utf8(data.content())?.to_owned()))
}

pub fn revision(
    root: &Path,
    path: &Path,
    id: Option<String>,
    working: String,
) -> Result<RevisionContent> {
    let repo = Repository::open(root.join("notes"))?;
    let (previous, markdown) = if let Some(id) = id {
        let commit = repo.find_commit(id.parse()?)?;
        (
            parent(&commit)?,
            text(&repo, &commit, path)?.context("Note not found")?,
        )
    } else {
        let head = match repo.head() {
            Ok(reference) => Some(reference.peel_to_commit()?),
            Err(e) if e.code() == ErrorCode::UnbornBranch => None,
            Err(e) => return Err(e.into()),
        };
        (head, working)
    };
    let before = previous
        .as_ref()
        .map(|c| text(&repo, c, path))
        .transpose()?
        .flatten()
        .unwrap_or_default();
    let mut lines = vec![];
    let patch = Patch::from_buffers(before.as_bytes(), None, markdown.as_bytes(), None, None)?;
    for h in 0..patch.num_hunks() {
        let (hunk, count) = patch.hunk(h)?;
        lines.push(String::from_utf8_lossy(hunk.header()).trim_end().to_owned());
        for i in 0..count {
            let line = patch.line_in_hunk(h, i)?;
            if matches!(line.origin(), '+' | '-' | ' ') {
                lines.push(format!(
                    "{}{}",
                    line.origin(),
                    std::str::from_utf8(line.content())?.trim_end_matches(['\r', '\n'])
                ));
            }
        }
    }
    drop(patch);
    Ok(RevisionContent { markdown, lines })
}

#[cfg(test)]
mod tests {
    use super::*;
    use git2::{build::CheckoutBuilder, Signature};

    #[test]
    fn first_parent_and_working_copy() -> Result<()> {
        let dir = tempfile::tempdir()?;
        let root = dir.path();
        let repo = Repository::init(root.join("notes"))?;
        let path = Path::new("note.md");
        let sig = Signature::now("Alice", "a@localhost")?;
        let commit = |label: &str, text: &str, parents: &[&Commit]| -> Result<Oid> {
            let mut builder = repo.treebuilder(None)?;
            builder.insert("note.md", repo.blob(text.as_bytes())?, 0o100644)?;
            builder.insert("other.md", repo.blob(label.as_bytes())?, 0o100644)?;
            let tree = repo.find_tree(builder.write()?)?;
            Ok(repo.commit(None, &sig, &sig, label, &tree, parents)?)
        };
        let first = repo.find_commit(commit("first", "one\n", &[])?)?;
        let side = repo.find_commit(commit("side", "two\n", &[&first])?)?;
        let same = repo.find_commit(commit("other", "one\n", &[&first])?)?;
        let merge = commit("merge", "two\n", &[&same, &side])?;
        repo.reference("refs/heads/main", merge, true, "test")?;
        repo.set_head("refs/heads/main")?;
        repo.checkout_head(Some(CheckoutBuilder::new().force()))?;
        let page = history(root, path, None)?;
        assert!(!page.dirty);
        assert_eq!(
            page.revisions
                .iter()
                .map(|r| r.summary.as_str())
                .collect::<Vec<_>>(),
            ["merge", "first"]
        );
        let diff = revision(root, path, Some(merge.to_string()), String::new())?;
        assert_eq!(&diff.lines[1..], ["-one", "+two"]);
        let base = revision(root, path, Some(first.id().to_string()), String::new())?;
        assert_eq!(base.markdown, "one\n");
        assert_eq!(base.lines.last().unwrap(), "+one");
        std::fs::write(root.join("notes/other.md"), "unsaved")?;
        assert!(!history(root, path, None)?.dirty);
        std::fs::write(root.join("notes/note.md"), "café")?;
        assert!(history(root, path, None)?.dirty);
        assert_eq!(
            revision(root, path, None, "café".into())?
                .lines
                .last()
                .unwrap(),
            "+café"
        );
        assert_eq!(repo.head()?.target(), Some(merge));
        Ok(())
    }
}
