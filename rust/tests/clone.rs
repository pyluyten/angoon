use angoon_git::api::git::{clone_notes, generate_identity, sync_notes, SyncAction};
use std::{fs, net::TcpListener, process::Command, time::Duration};

#[test]
fn rejects_local_transports_and_existing_notebook() {
    let dir = tempfile::tempdir_in(std::env::current_dir().unwrap().join("target")).unwrap();
    let root = dir.path().to_str().unwrap().to_owned();
    for url in [
        "file:///tmp/bad",
        "https://example.org/a",
        "/tmp/bad",
        "ssh://me:password@localhost/a",
    ] {
        assert!(clone_notes(root.clone(), url.into(), String::new(), vec![], None).is_err());
    }
    fs::create_dir(dir.path().join("notes")).unwrap();
    assert!(clone_notes(
        root,
        "git@localhost:notes".into(),
        String::new(),
        vec![],
        None
    )
    .unwrap_err()
    .to_string()
    .contains("already exists"));
}

#[test]
#[ignore = "requires OpenSSH server and git in the Nix shell"]
fn loopback_ssh() {
    let dir = tempfile::tempdir_in(std::env::current_dir().unwrap().join("target")).unwrap();
    let p = dir.path();
    let fixture = p.join("fixture");
    let repo = git2::Repository::init(&fixture).unwrap();
    let mut index = repo.index().unwrap();
    fs::write(fixture.join("test.md"), "# Bonjour").unwrap();
    index.add_path("test.md".as_ref()).unwrap();
    let tree = repo.find_tree(index.write_tree().unwrap()).unwrap();
    let sig = git2::Signature::now("Test", "test@example.org").unwrap();
    repo.commit(Some("HEAD"), &sig, &sig, "test", &tree, &[])
        .unwrap();

    let identity = generate_identity().unwrap();
    fs::write(p.join("authorized"), format!("{}\n", identity.public_line)).unwrap();
    let port = TcpListener::bind("127.0.0.1:0")
        .unwrap()
        .local_addr()
        .unwrap()
        .port();
    let endpoint = format!("127.0.0.1:{port}");
    let user = std::env::var("USER").unwrap();
    let path = p.display();
    let server = std::env::var("TEST_SSHD").unwrap();
    let upload = std::env::var("TEST_UPLOAD_PACK").unwrap();
    let receive = std::env::var("TEST_RECEIVE_PACK").unwrap();
    fs::write(
        p.join("serve"),
        format!(
            r#"case "$SSH_ORIGINAL_COMMAND" in
      git-upload-pack*) exec "{upload}" "{path}/fixture" ;;
      git-receive-pack*) exec "{receive}" "{path}/fixture" ;;
      *) exit 1 ;;
    esac"#
        ),
    )
    .unwrap();
    let start = |id| {
        let key = p.join(format!("host{id}"));
        assert!(Command::new("ssh-keygen")
            .args(["-q", "-t", "ed25519", "-N", "", "-f"])
            .arg(&key)
            .status()
            .unwrap()
            .success());
        let config = format!("ListenAddress 127.0.0.1\nPort {port}\nHostKey {path}/host{id}\nPidFile {path}/pid\nAuthorizedKeysFile {path}/authorized\nAllowUsers {user}\nAuthenticationMethods publickey\nPasswordAuthentication no\nDisableForwarding yes\nPermitTTY no\nForceCommand /bin/sh {path}/serve\n");
        fs::write(p.join("sshd_config"), config).unwrap();
        let child = Command::new(&server)
            .args(["-D", "-e", "-f"])
            .arg(p.join("sshd_config"))
            .spawn()
            .unwrap();
        std::thread::sleep(Duration::from_millis(500));
        Server(child)
    };
    struct Server(std::process::Child);
    impl Drop for Server {
        fn drop(&mut self) {
            let _ = self.0.kill();
            let _ = self.0.wait();
        }
    }
    let first = start(1);
    let root = p.join("private");
    let attempt = |approved| {
        clone_notes(
            root.display().to_string(),
            format!("ssh://{user}@{endpoint}/fixture"),
            String::new(),
            identity.secret.clone(),
            approved,
        )
    };
    let check = attempt(None).unwrap().unwrap();
    assert_eq!(check.endpoint, endpoint);
    assert!(!root.join("notes").exists());
    let key = Command::new("ssh-keygen")
        .args(["-lf"])
        .arg(p.join("host1.pub"))
        .output()
        .unwrap();
    assert!(String::from_utf8_lossy(&key.stdout).contains(&check.fingerprint));
    assert!(attempt(Some(check.fingerprint)).unwrap().is_none());
    assert_eq!(
        fs::read_to_string(root.join("notes/test.md")).unwrap(),
        "# Bonjour"
    );
    let sync = |action, changes| {
        sync_notes(
            root.display().to_string(),
            action,
            identity.secret.clone(),
            "Test".into(),
            changes,
        )
    };
    let startup = sync(SyncAction::Probe, vec![]).unwrap();
    assert_eq!(startup.remote_differs, Some(false));
    assert_eq!(
        startup.last_commit_seconds,
        Some(
            repo.head()
                .unwrap()
                .peel_to_commit()
                .unwrap()
                .time()
                .seconds()
        )
    );
    assert_eq!(sync(SyncAction::Fetch, vec![]).unwrap().behind, Some(0));
    let parent = repo.head().unwrap().peel_to_commit().unwrap();
    fs::write(fixture.join("test.md"), "# Distant").unwrap();
    index.add_path("test.md".as_ref()).unwrap();
    let updated = repo.find_tree(index.write_tree().unwrap()).unwrap();
    repo.commit(Some("HEAD"), &sig, &sig, "remote", &updated, &[&parent])
        .unwrap();
    let fetch_head = root.join("notes/.git/FETCH_HEAD");
    let before = fs::read(&fetch_head).unwrap();
    let probe = sync(SyncAction::Probe, vec![]).unwrap();
    assert_eq!(probe.remote_differs, Some(true));
    assert_eq!(probe.behind, None);
    assert_eq!(fs::read(fetch_head).unwrap(), before);
    assert_eq!(sync(SyncAction::Inspect, vec![]).unwrap().behind, Some(0));
    assert_eq!(sync(SyncAction::Fetch, vec![]).unwrap().behind, Some(1));
    let local = root.join("notes/test.md");
    assert_eq!(fs::read_to_string(&local).unwrap(), "# Bonjour");
    assert_eq!(sync(SyncAction::Go, vec![]).unwrap().behind, Some(0));
    assert_eq!(fs::read_to_string(&local).unwrap(), "# Distant");
    fs::write(&local, "# Local").unwrap();
    fs::write(root.join("notes/new.md"), "Nouvelle").unwrap();
    assert!(sync(SyncAction::Go, vec![]).is_err());
    let changes = sync(SyncAction::Inspect, vec![]).unwrap().changes;
    assert_eq!(changes.len(), 2);
    assert_eq!(sync(SyncAction::Commit, changes).unwrap().ahead, Some(1));
    repo.config()
        .unwrap()
        .set_str("receive.denyCurrentBranch", "refuse")
        .unwrap();
    assert!(sync(SyncAction::Go, vec![]).is_err());
    assert_eq!(sync(SyncAction::Inspect, vec![]).unwrap().ahead, Some(1));
    repo.config()
        .unwrap()
        .set_str("receive.denyCurrentBranch", "ignore")
        .unwrap();
    assert_eq!(sync(SyncAction::Go, vec![]).unwrap().ahead, Some(0));
    assert!(repo
        .head()
        .unwrap()
        .peel_to_tree()
        .unwrap()
        .get_name("new.md")
        .is_some());
    let parent = repo.head().unwrap().peel_to_commit().unwrap();
    repo.commit(
        Some("HEAD"),
        &sig,
        &sig,
        "autre appareil",
        &updated,
        &[&parent],
    )
    .unwrap();
    fs::write(&local, "# Brouillon").unwrap();
    let changes = sync(SyncAction::Inspect, vec![]).unwrap().changes;
    sync(SyncAction::Commit, changes).unwrap();
    let diverged = sync(SyncAction::Fetch, vec![]).unwrap();
    assert_eq!((diverged.ahead, diverged.behind), (Some(1), Some(1)));
    assert!(sync(SyncAction::Go, vec![]).is_err());
    assert_eq!(fs::read_to_string(&local).unwrap(), "# Brouillon");
    fs::rename(root.join("notes"), root.join("first")).unwrap();
    drop(first);
    let _second = start(2);
    assert!(attempt(None)
        .unwrap_err()
        .to_string()
        .contains("has changed"));
    assert!(!root.join("notes").exists());
}
