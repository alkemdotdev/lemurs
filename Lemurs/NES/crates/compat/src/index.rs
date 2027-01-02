//! A private list of local images. It names files, so keep it out of Git.
//! Everything printed from here counts images and never names one.
use crate::header::Header;
use anyhow::{Context, Result, ensure};
use serde::{Deserialize, Serialize};
use sha2::{Digest, Sha256};
use std::{
    collections::BTreeMap,
    fs,
    path::{Path, PathBuf},
};

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct Entry {
    pub path: PathBuf,
    pub sha256: String,
    pub bytes: u64,
    #[serde(flatten)]
    pub header: Header,
}

impl Entry {
    /// The file name alone, for private notes.
    pub fn name(&self) -> String {
        let name = self.path.file_name().unwrap_or_default();
        name.to_string_lossy().into_owned()
    }
}

#[derive(Debug, Default, Serialize, Deserialize)]
pub struct Index {
    pub images: Vec<Entry>,
    /// Files with an `.nes` name whose header no parser accepts, by reason.
    pub unreadable: BTreeMap<String, u32>,
    /// Further copies of an image that the list already holds.
    pub duplicates: u32,
}

impl Index {
    pub fn scan(roots: &[PathBuf]) -> Result<Self> {
        let mut files = Vec::new();
        for root in roots {
            collect(root, &mut files)?;
        }
        files.sort();
        files.dedup();
        let mut index = Self::default();
        let mut known = std::collections::HashSet::new();
        for path in files {
            let image = fs::read(&path).context("cannot read a listed image")?;
            let header = match Header::parse(&image) {
                Ok(header) => header,
                Err(reason) => {
                    *index.unreadable.entry(reason.into()).or_default() += 1;
                    continue;
                }
            };
            let sha256 = hex::encode(Sha256::digest(&image));
            if known.insert(sha256.clone()) {
                index.images.push(Entry {
                    path,
                    sha256,
                    bytes: image.len() as u64,
                    header,
                });
            } else {
                index.duplicates += 1;
            }
        }
        Ok(index)
    }

    pub fn load(path: &Path) -> Result<Self> {
        let text = fs::read(path).context("cannot read the image index")?;
        serde_json::from_slice(&text).context("invalid image index")
    }

    pub fn save(&self, path: &Path) -> Result<()> {
        if let Some(parent) = path.parent() {
            fs::create_dir_all(parent)?;
        }
        fs::write(path, serde_json::to_vec_pretty(self)?)?;
        Ok(())
    }

    /// The one image whose digest starts with these digits.
    pub fn find(&self, prefix: &str) -> Result<&Entry> {
        let mut found = (self.images.iter()).filter(|entry| entry.sha256.starts_with(prefix));
        let entry = found.next().context("no image has that digest")?;
        ensure!(found.next().is_none(), "several images share that prefix");
        Ok(entry)
    }
}

/// Image files below a directory, or the file itself.
fn collect(path: &Path, files: &mut Vec<PathBuf>) -> Result<()> {
    if path.is_dir() {
        for entry in fs::read_dir(path).context("cannot list an image directory")? {
            collect(&entry?.path(), files)?;
        }
    } else if path
        .extension()
        .is_some_and(|ext| ext.eq_ignore_ascii_case("nes"))
    {
        files.push(path.canonicalize()?);
    } else {
        ensure!(path.exists(), "an image directory does not exist");
    }
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::cart;

    #[test]
    fn scan_hashes_each_image_once_and_counts_the_rest() {
        let dir = tempfile::tempdir().unwrap();
        let inner = dir.path().join("inner");
        fs::create_dir(&inner).unwrap();
        fs::write(dir.path().join("a.nes"), cart::markers()).unwrap();
        fs::write(inner.join("copy.NES"), cart::markers()).unwrap();
        fs::write(inner.join("text.nes"), "not an image").unwrap();
        fs::write(inner.join("notes.txt"), "ignored").unwrap();
        let index = Index::scan(&[dir.path().into()]).unwrap();
        assert_eq!((index.images.len(), index.duplicates), (1, 1));
        assert_eq!(index.unreadable["shorter than a header"], 1);
        let out = dir.path().join("private/index.json");
        index.save(&out).unwrap();
        let again = Index::load(&out).unwrap();
        let prefix = &again.images[0].sha256[..8];
        assert_eq!(again.find(prefix).unwrap().name(), "a.nes");
        assert!(again.find("zz").is_err());
        assert!(Index::scan(&[dir.path().join("missing")]).is_err());
    }
}
