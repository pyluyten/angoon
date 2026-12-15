use anyhow::{bail, ensure, Context, Result};
use base64::{engine::general_purpose::STANDARD_NO_PAD, Engine};
use git2::{build::RepoBuilder, CertificateCheckStatus, Cred, FetchOptions, RemoteCallbacks};
use rand_core::OsRng;
use ssh_key::{Algorithm, LineEnding, PrivateKey};
use std::{cell::Cell, fs, path::Path, sync::Mutex};
use url::Url;
use zeroize::Zeroizing;

static GIT: Mutex<()> = Mutex::new(());

pub struct Identity {
    pub public_line: String,
    pub secret: Vec<u8>,
}

pub fn generate_identity() -> Result<Identity> {
    let key = PrivateKey::random(&mut OsRng, Algorithm::Ed25519)?;
    Ok(Identity {
        public_line: key.public_key().to_openssh()?,
        secret: key.to_openssh(LineEnding::LF)?.as_bytes().to_vec(),
    })
}

#[derive(Debug)]
pub struct HostCheck {
    pub endpoint: String,
    pub fingerprint: String,
}

// Accept explicit SSH URLs and the usual git@host:owner/project.git shorthand.
pub(crate) fn remote(input: &str) -> Result<(String, String)> {
    ensure!(
        !input.chars().any(|c| c.is_whitespace() || c.is_control()),
        "Adresse SSH invalide"
    );
    let resolved = if input.starts_with("ssh://") {
        input.to_owned()
    } else {
        let (server, path) = input.split_once(':').context("Adresse SSH attendue")?;
        ensure!(
            server.contains('@') && !server.contains('/'),
            "Utiliser SSH uniquement"
        );
        format!("ssh://{server}/{}", path.trim_start_matches('/'))
    };
    let url = Url::parse(&resolved)?;
    let host = url.host_str().context("Hôte manquant")?;
    let port = url.port().unwrap_or(22);
    ensure!(
        port > 0
            && !url.username().is_empty()
            && url.password().is_none()
            && url.fragment().is_none()
            && url.query().is_none()
            && url.path().len() > 1
            && host
                .bytes()
                .all(|c| c.is_ascii_alphanumeric() || b".-_[]:".contains(&c))
            && url
                .username()
                .bytes()
                .all(|c| c.is_ascii_alphanumeric() || b".-_".contains(&c)),
        "Format attendu : ssh://git@serveur:22/groupe/notes.git"
    );
    Ok((
        url.to_string(),
        format!("{}:{port}", host.to_ascii_lowercase()),
    ))
}

/// None means success. On first contact abort before authentication and return
/// the fingerprint. A second explicit request supplies the approved fingerprint.
pub fn clone_notes(
    root: String,
    address: String,
    branch: String,
    secret: Vec<u8>,
    approved: Option<String>,
) -> Result<Option<HostCheck>> {
    let secret = Zeroizing::new(secret);
    let _guard = GIT
        .lock()
        .map_err(|_| anyhow::anyhow!("Moteur Git indisponible"))?;
    let (url, endpoint) = remote(&address)?;
    ensure!(
        branch.is_empty() || git2::Branch::name_is_valid(&branch)?,
        "Branche invalide"
    );
    let root = Path::new(&root);
    let destination = root.join("notes");
    ensure!(
        !destination.try_exists()?,
        "Un carnet existe déjà. Aucun remplacement."
    );
    let trust = root.join("hosts");
    fs::create_dir_all(&trust)?;
    let pin = trust.join(&endpoint);
    let saved = if pin.try_exists()? {
        Some(fs::read_to_string(&pin)?)
    } else {
        None
    };
    let expected = saved.as_ref().or(approved.as_ref());
    let mut observed = None;
    let verified = Cell::new(false);
    let mut attempted = false;
    let staging = tempfile::Builder::new().prefix("clone-").tempdir_in(root)?;
    let result = {
        let mut callbacks = RemoteCallbacks::new();
        callbacks.certificate_check(|cert, _| {
            let hash = cert
                .as_hostkey()
                .and_then(|k| k.hash_sha256())
                .ok_or_else(|| git2::Error::from_str("Empreinte SSH indisponible"))?;
            let fingerprint = format!("SHA256:{}", STANDARD_NO_PAD.encode(hash));
            verified.set(expected == Some(&fingerprint));
            observed = Some(fingerprint);
            if !verified.get() {
                return Err(git2::Error::from_str("Hôte SSH non vérifié"));
            }
            if saved.is_none() && !pin.exists() {
                fs::write(&pin, expected.unwrap())
                    .map_err(|_| git2::Error::from_str("Échec de mémorisation de l’hôte"))?;
            }
            Ok(CertificateCheckStatus::CertificateOk)
        });
        callbacks.credentials(|_, user, allowed| {
            if !verified.get() || attempted || !allowed.is_ssh_memory() {
                return Err(git2::Error::from_str("Authentification SSH refusée"));
            }
            attempted = true;
            let pem =
                std::str::from_utf8(&secret).map_err(|_| git2::Error::from_str("Clé illisible"))?;
            Cred::ssh_key_from_memory(user.unwrap_or("git"), None, pem, None)
        });
        let mut fetch = FetchOptions::new();
        fetch.remote_callbacks(callbacks);
        let mut builder = RepoBuilder::new();
        builder.fetch_options(fetch);
        if !branch.is_empty() {
            builder.branch(&branch);
        }
        builder.clone(&url, staging.path())
    };
    if let Some(fingerprint) = observed {
        if expected.is_none() {
            return Ok(Some(HostCheck {
                endpoint,
                fingerprint,
            }));
        }
        ensure!(
            verified.get(),
            "Clé SSH du serveur modifiée pour {endpoint}. Connexion refusée."
        );
    }
    match result {
        Ok(repo) if verified.get() => drop(repo),
        Ok(_) => bail!("Aucune vérification SSH"),
        Err(e) => bail!("Clonage impossible ({:?}) : {}", e.class(), e.message()),
    }
    fs::rename(staging.path(), destination)?;
    Ok(None)
}

pub struct SyncStatus {
    pub branch: String,
    pub changes: Vec<String>,
    pub blocked: bool,
    pub ahead: Option<u32>,
    pub behind: Option<u32>,
}

pub enum SyncAction {
    Inspect,
    Fetch,
    Commit,
    Go,
}

pub fn sync_notes(
    root: String,
    action: SyncAction,
    secret: Vec<u8>,
    message: String,
    expected: Vec<String>,
) -> Result<SyncStatus> {
    let secret = Zeroizing::new(secret);
    let _guard = GIT
        .lock()
        .map_err(|_| anyhow::anyhow!("Moteur Git indisponible"))?;
    crate::sync::run(Path::new(&root), action, &secret, &message, &expected)
}

pub struct MergePlan {
    pub branch: String,
    pub local_id: String,
    pub remote_id: String,
    pub conflicts: Vec<ConflictFile>,
    pub incoming: Vec<String>,
}

pub struct ConflictFile {
    pub path: String,
    pub base: Option<String>,
    pub local: Option<String>,
    pub remote: Option<String>,
    pub supported: bool,
}

pub struct MergeChoice {
    pub path: String,
    pub side: String,
    pub text: String,
}

pub fn preview_merge(root: String) -> Result<MergePlan> {
    let _guard = GIT
        .lock()
        .map_err(|_| anyhow::anyhow!("Moteur Git indisponible"))?;
    crate::merge::preview(Path::new(&root))
}

pub fn apply_merge(
    root: String,
    secret: Vec<u8>,
    branch: String,
    local_id: String,
    remote_id: String,
    choices: Vec<MergeChoice>,
) -> Result<SyncStatus> {
    let secret = Zeroizing::new(secret);
    let _guard = GIT
        .lock()
        .map_err(|_| anyhow::anyhow!("Moteur Git indisponible"))?;
    let root = Path::new(&root);
    crate::sync::run(root, SyncAction::Fetch, &secret, "", &[])?;
    crate::merge::apply(root, &branch, &local_id, &remote_id, choices)
}
