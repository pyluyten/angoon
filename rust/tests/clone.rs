use angoon_git::api::git::{clone_notes, generate_identity};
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
    .contains("existe déjà"));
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
    let start = |id| {
        let key = p.join(format!("host{id}"));
        assert!(Command::new("ssh-keygen")
            .args(["-q", "-t", "ed25519", "-N", "", "-f"])
            .arg(&key)
            .status()
            .unwrap()
            .success());
        let config = format!("ListenAddress 127.0.0.1\nPort {port}\nHostKey {path}/host{id}\nPidFile {path}/pid\nAuthorizedKeysFile {path}/authorized\nAllowUsers {user}\nAuthenticationMethods publickey\nPasswordAuthentication no\nDisableForwarding yes\nPermitTTY no\nForceCommand {upload} {path}/fixture\n");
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
    fs::rename(root.join("notes"), root.join("first")).unwrap();
    drop(first);
    let _second = start(2);
    assert!(attempt(None).unwrap_err().to_string().contains("modifiée"));
    assert!(!root.join("notes").exists());
}
