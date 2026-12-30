//! The runner and cache consume exactly the bytes covered by the pinned SHA-256.
use anyhow::{Context, Result, ensure};
use sha2::{Digest, Sha256};
use std::{
    fs,
    io::{ErrorKind, Read},
    path::Path,
    process::Command,
};
use tempfile::NamedTempFile;

const REVISION: &str = "2f6980a2d95757486c7bee24355c360e40e2a224";
// The largest JSON file at this revision is 5,462,422 bytes.
const LIMIT: u64 = 8 * 1024 * 1024;

#[derive(Clone, Copy)]
pub enum Corpus<'a> {
    Local(&'a Path),
    FetchMissing(&'a Path),
}

fn download(name: &str, destination: &Path) -> Result<()> {
    let url = format!("https://raw.githubusercontent.com/SingleStepTests/65x02/{REVISION}/{name}");
    eprintln!("Fetching {name} from SingleStepTests/65x02 at {REVISION}");
    let status = Command::new("curl")
        .args([
            "--disable",
            "--fail",
            "--silent",
            "--show-error",
            "--compressed",
            "--retry",
            "3",
            "--max-time",
            "120",
            "--max-filesize",
        ])
        .arg(LIMIT.to_string())
        .arg("--output")
        .arg(destination)
        .arg(url)
        .status()
        .context("start curl for --fetch")?;
    ensure!(status.success(), "curl failed for {name}: {status}");
    Ok(())
}

fn verified(path: &Path, expected: &str) -> Result<Vec<u8>> {
    let file = fs::File::open(path)?;
    ensure!(file.metadata()?.is_file(), "expected a regular file");
    let mut bytes = Vec::new();
    file.take(LIMIT + 1).read_to_end(&mut bytes)?;
    ensure!(bytes.len() as u64 <= LIMIT, "vector file exceeds 8MiB");
    ensure!(
        hex::encode(Sha256::digest(&bytes)) == expected,
        "wrong revision or damaged file (SHA-256 mismatch)"
    );
    Ok(bytes)
}

impl Corpus<'_> {
    // Only called after the manifest name has matched the requested profile and opcode.
    pub(super) fn read(self, name: &str, hash: &str) -> Result<Vec<u8>> {
        self.load(name, hash, download)
            .with_context(|| format!("load {name}"))
    }

    fn load(
        self,
        name: &str,
        hash: &str,
        fetch: impl FnOnce(&str, &Path) -> Result<()>,
    ) -> Result<Vec<u8>> {
        let root = match self {
            Self::Local(root) | Self::FetchMissing(root) => root,
        };
        let path = root.join(name);
        if path.try_exists()? {
            return verified(&path, hash);
        }
        ensure!(
            matches!(self, Self::FetchMissing(_)),
            "missing file, repeat with --fetch to download it"
        );
        let directory = path.parent().context("missing cache directory")?;
        fs::create_dir_all(directory)?;
        let pending = NamedTempFile::new_in(directory)?;
        fetch(name, pending.path())?;
        let bytes = verified(pending.path(), hash)?;
        match pending.persist_noclobber(&path) {
            Ok(_) => Ok(bytes),
            // Another worker or process won the race. Check its bytes too.
            Err(e) if e.error.kind() == ErrorKind::AlreadyExists => verified(&path, hash),
            Err(e) => Err(e.error.into()),
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    const NAME: &str = "nes6502/v1/6c.json";

    fn hash() -> String {
        hex::encode(Sha256::digest(b"valid"))
    }

    #[test]
    fn only_fetch_missing_files_and_recheck_each_use() -> Result<()> {
        let dir = tempfile::tempdir()?;
        let local = Corpus::Local(dir.path());
        let cache = Corpus::FetchMissing(dir.path());
        let offline = |_: &str, _: &Path| panic!("unexpected network request");
        assert!(local.load(NAME, &hash(), offline).is_err());
        assert_eq!(fs::read_dir(dir.path())?.count(), 0);
        cache.load(NAME, &hash(), |name, temp| {
            assert_eq!(name, NAME);
            fs::write(temp, b"valid")?;
            Ok(())
        })?;
        assert_eq!(local.load(NAME, &hash(), offline)?, b"valid");
        assert_eq!(cache.load(NAME, &hash(), offline)?, b"valid");
        let path = dir.path().join(NAME);
        fs::write(&path, b"local edits")?;
        assert!(cache.load(NAME, &hash(), offline).is_err());
        assert_eq!(fs::read(path)?, b"local edits");
        Ok(())
    }

    #[test]
    fn failures_leave_no_partial_result_or_temporary_file() -> Result<()> {
        let dir = tempfile::tempdir()?;
        let cache = Corpus::FetchMissing(dir.path());
        for interrupted in [false, true] {
            let result = cache.load(NAME, &hash(), |_, temp| {
                fs::write(temp, b"partial")?;
                ensure!(!interrupted, "connection interrupted");
                Ok(())
            });
            assert!(result.is_err());
            assert_eq!(fs::read_dir(dir.path().join("nes6502/v1"))?.count(), 0);
        }
        Ok(())
    }

    #[test]
    fn concurrent_downloads_never_clobber_the_winner() -> Result<()> {
        for other in ["valid", "local edits"] {
            let dir = tempfile::tempdir()?;
            let result = Corpus::FetchMissing(dir.path()).load(NAME, &hash(), |name, temp| {
                fs::write(temp, b"valid")?;
                fs::write(dir.path().join(name), other)?;
                Ok(())
            });
            assert_eq!(result.is_ok(), other == "valid");
            assert_eq!(fs::read_to_string(dir.path().join(NAME))?, other);
        }
        Ok(())
    }
}
