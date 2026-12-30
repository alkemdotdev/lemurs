//! Keep credits and pixel references beside the files they describe.
use crate::{Audio, digest, extension, image, inspect_flac};
use anyhow::{Context, Result, bail, ensure};
use serde::Deserialize;
use std::{
    collections::{BTreeMap, BTreeSet},
    fs,
    path::{Component, Path, PathBuf},
    process::Command,
};

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct Manifest {
    source: Vec<Source>,
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct Source {
    credit: String,
    origin: String,
    rights: String,
    #[serde(default)]
    files: Vec<PathBuf>,
    #[serde(default)]
    artwork: Vec<PathBuf>,
    #[serde(default)]
    images: BTreeMap<PathBuf, image::Image>,
    #[serde(default)]
    audio: BTreeMap<PathBuf, Audio>,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, PartialOrd, Ord)]
pub enum Kind {
    Raster,
    Vector,
    Font,
    Audio,
    Video,
}

fn kind(path: &Path) -> Option<Kind> {
    match extension(path).as_str() {
        "webp" | "png" | "apng" | "jpg" | "jpeg" | "gif" | "avif" | "bmp" | "jxl" | "tif"
        | "tiff" | "heic" | "heif" | "ico" => Some(Kind::Raster),
        "svg" => Some(Kind::Vector),
        "ttf" | "otf" | "woff" | "woff2" => Some(Kind::Font),
        "flac" | "ogg" | "opus" | "aac" | "mp3" | "m4a" | "aif" | "aiff" | "wav" => {
            Some(Kind::Audio)
        }
        "mkv" | "mp4" | "mov" | "webm" => Some(Kind::Video),
        _ => None,
    }
}

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub struct Size {
    pub count: u64,
    pub bytes: u64,
}

#[derive(Debug, Default)]
pub struct Inventory(pub BTreeMap<Kind, Size>);

impl Inventory {
    fn add(&mut self, k: Kind, bytes: u64) {
        let row = self.0.entry(k).or_default();
        row.count += 1;
        row.bytes += bytes;
    }

    pub fn total(&self) -> Size {
        self.0.values().fold(Size::default(), |a, b| Size {
            count: a.count + b.count,
            bytes: a.bytes + b.bytes,
        })
    }
}

fn git_bytes(root: &Path, args: &[&str]) -> Result<Vec<u8>> {
    let result = Command::new("git").current_dir(root).args(args).output()?;
    ensure!(
        result.status.success(),
        "git {}: {}",
        args[0],
        String::from_utf8_lossy(&result.stderr).trim()
    );
    Ok(result.stdout)
}

fn git(root: &Path, args: &[&str]) -> Result<String> {
    String::from_utf8(git_bytes(root, args)?).context("use UTF-8 names for project files")
}

fn resolve(root: &Path, revision: &str) -> Result<String> {
    let commit = git(
        root,
        &[
            "rev-parse",
            "--verify",
            "--end-of-options",
            &format!("{revision}^{{commit}}"),
        ],
    )?;
    Ok(commit.trim().to_owned())
}

/// Read sizes from the base commit without checking it out or loading its blobs.
pub fn at_revision(root: &Path, revision: &str) -> Result<Inventory> {
    let commit = resolve(root, revision)?;
    let tree = git(
        root,
        &[
            "ls-tree",
            "-rz",
            "--format=%(objectsize)%x09%(path)",
            &commit,
        ],
    )?;
    let mut stats = Inventory::default();
    for record in tree.split_terminator('\0') {
        let (size, name) = record.split_once('\t').context("invalid git tree record")?;
        if let Some(k) = kind(Path::new(name)) {
            stats.add(k, size.parse()?);
        }
    }
    Ok(stats)
}

enum Entry {
    File,
    Artwork,
    Exact(Identity),
}

fn manifest_at(root: &Path, path: &Path) -> Result<Manifest> {
    let text = fs::read_to_string(root.join(path))?;
    toml::from_str(&text).with_context(|| path.display().to_string())
}

pub struct Catalog {
    root: PathBuf,
    files: BTreeMap<PathBuf, Kind>,
    manifests: Vec<PathBuf>,
}

impl Catalog {
    /// Include untracked work, excluding ignored build products and private captures.
    pub fn discover(root: &Path) -> Result<Self> {
        let paths = git(
            root,
            &[
                "ls-files",
                "--cached",
                "--others",
                "--exclude-standard",
                "-z",
            ],
        )?;
        let mut catalog = Self {
            root: root.to_owned(),
            files: BTreeMap::new(),
            manifests: Vec::new(),
        };
        for name in paths.split_terminator('\0') {
            let path = Path::new(name);
            let is_manifest = path.file_name().is_some_and(|n| n == "media.toml");
            let k = kind(path);
            if !is_manifest && k.is_none() {
                continue;
            }
            let actual = root.join(path);
            let meta = match actual.symlink_metadata() {
                Ok(meta) => meta,
                Err(e) if e.kind() == std::io::ErrorKind::NotFound => continue,
                Err(e) => return Err(e.into()),
            };
            ensure!(meta.is_file(), "{name}: expected a regular file");
            if let Some(k) = k {
                catalog.files.insert(path.to_owned(), k);
            } else {
                catalog.manifests.push(path.to_owned());
            }
        }
        Ok(catalog)
    }

    pub fn stats(&self) -> Result<Inventory> {
        let mut stats = Inventory::default();
        for (path, &k) in &self.files {
            stats.add(k, self.root.join(path).metadata()?.len());
        }
        Ok(stats)
    }

    /// For an extension-only conversion the source of truth is the previous PNG.
    /// A rename to a different stem needs an explicit `media compare`.
    pub fn check_conversions(&self, revision: &str) -> Result<usize> {
        let commit = resolve(&self.root, revision)?;
        let tree = git(
            &self.root,
            &[
                "ls-tree",
                "-rz",
                "--format=%(objectname)%x09%(path)",
                &commit,
            ],
        )?;
        let mut pngs = BTreeMap::new();
        let mut art = BTreeSet::new();
        for path in &self.manifests {
            for source in manifest_at(&self.root, path)?.source {
                art.extend(
                    source
                        .artwork
                        .into_iter()
                        .map(|p| path.parent().unwrap().join(p)),
                );
            }
        }
        for record in tree.split_terminator('\0') {
            let (blob, name) = record.split_once('\t').context("invalid Git tree record")?;
            let old = Path::new(name);
            // Moving a capture into the artwork list must not exempt it from checks.
            if !art.is_empty() && old.file_name().is_some_and(|n| n == "media.toml") {
                let text = git(&self.root, &["cat-file", "blob", blob])?;
                let prior: Manifest =
                    toml::from_str(&text).with_context(|| format!("{revision}:{name}"))?;
                for source in prior.source {
                    for image in source.images.keys() {
                        let file = old.parent().unwrap().join(image);
                        ensure!(
                            !art.contains(&file),
                            "{}: pinned in {revision} under source.images, cannot reclassify as artwork",
                            file.display()
                        );
                    }
                }
            }
            if extension(old) == "png" {
                ensure!(
                    pngs.insert(old.with_extension(""), (blob, name)).is_none(),
                    "ambiguous PNG sources for {name}"
                );
            }
        }
        let mut count = 0;
        for new in self.files.keys().filter(|path| extension(path) == "webp") {
            let Some(&(blob, name)) = pngs.get(&new.with_extension("")) else {
                continue;
            };
            let bytes = git_bytes(&self.root, &["cat-file", "blob", blob])?;
            image::compare_png(&bytes, &self.root.join(new))
                .with_context(|| format!("{revision}:{name} → {}", new.display()))?;
            count += 1;
        }
        Ok(count)
    }

    pub fn check(&self) -> Result<Inventory> {
        let mut credited = BTreeSet::new();
        let mut seen = BTreeMap::new();
        for manifest in &self.manifests {
            let doc = manifest_at(&self.root, manifest)?;
            for source in doc.source {
                ensure!(
                    [source.credit, source.origin, source.rights]
                        .iter()
                        .all(|s| !s.trim().is_empty()),
                    "{}: provide credit, origin and rights",
                    manifest.display()
                );
                ensure!(
                    !source.files.is_empty()
                        || !source.artwork.is_empty()
                        || !source.images.is_empty()
                        || !source.audio.is_empty(),
                    "{}: empty source",
                    manifest.display()
                );
                let files = source.files.into_iter().map(|file| (file, Entry::File));
                let artwork = source
                    .artwork
                    .into_iter()
                    .map(|file| (file, Entry::Artwork));
                let images = source
                    .images
                    .into_iter()
                    .map(|(file, image)| (file, Entry::Exact(Identity::Image(image))));
                let audio = source
                    .audio
                    .into_iter()
                    .map(|(file, audio)| (file, Entry::Exact(Identity::Audio(audio))));
                for (name, proof) in files.chain(artwork).chain(images).chain(audio) {
                    ensure!(
                        name.components().all(|c| matches!(c, Component::Normal(_))),
                        "{}: use a path below the manifest",
                        name.display()
                    );
                    let path = manifest.parent().unwrap().join(name);
                    let k = self.files.get(&path).with_context(|| {
                        format!(
                            "{}: missing or unsupported file {}",
                            manifest.display(),
                            path.display()
                        )
                    })?;
                    ensure!(
                        credited.insert(path.clone()),
                        "{}: listed twice",
                        path.display()
                    );
                    let key = verify_file(&self.root.join(&path), *k, proof)
                        .with_context(|| path.display().to_string())?;
                    if let Some(first) = seen.insert(key, path.clone()) {
                        bail!("{} duplicates {}", path.display(), first.display());
                    }
                }
            }
        }
        for (path, k) in &self.files {
            if *k == Kind::Raster {
                ensure!(extension(path) == "webp", "{}: use WebP", path.display());
            }
            ensure!(
                credited.contains(path),
                "{}: missing credit and evidence in media.toml",
                path.display()
            );
        }
        self.stats()
    }
}

// Compare raster identity after decoding. Recompression can change every file byte.
#[derive(Debug, PartialEq, Eq, PartialOrd, Ord)]
enum Identity {
    Image(image::Image),
    Audio(Audio),
    Bytes(String),
}

fn verify_file(path: &Path, k: Kind, entry: Entry) -> Result<Identity> {
    let proof = match entry {
        Entry::File => None,
        Entry::Exact(proof) => Some(proof),
        Entry::Artwork => {
            ensure!(extension(path) == "webp", "artwork must be a still WebP");
            let (image, _) = image::inspect_webp(path)?;
            return Ok(Identity::Image(image));
        }
    };
    let bytes = || fs::read(path).with_context(|| path.display().to_string());
    let actual = match k {
        Kind::Raster => {
            ensure!(extension(path) == "webp", "use WebP");
            ensure!(
                matches!(proof, Some(Identity::Image(_))),
                "use artwork for one-off pictures or source.images for exact pixels"
            );
            Identity::Image(image::inspect(path)?)
        }
        Kind::Audio => {
            ensure!(extension(path) == "flac", "store original PCM as FLAC");
            ensure!(
                matches!(proof, Some(Identity::Audio(_))),
                "record the FLAC sample properties and pcm_sha256 under source.audio"
            );
            Identity::Audio(inspect_flac(path)?)
        }
        Kind::Font => {
            let font = bytes()?;
            ensure!(
                extension(path) == "woff2" && font.starts_with(b"wOF2"),
                "expected a WOFF2 font"
            );
            Identity::Bytes(digest(&font))
        }
        Kind::Vector => {
            let svg = fs::read_to_string(path)?;
            let parsed = roxmltree::Document::parse(&svg)?;
            ensure!(
                parsed.root_element().tag_name().name() == "svg",
                "expected an SVG document"
            );
            ensure!(
                !svg.to_ascii_lowercase().contains("data:image/"),
                "keep embedded images separate so they can be verified"
            );
            Identity::Bytes(digest(svg.as_bytes()))
        }
        Kind::Video => {
            ensure!(
                extension(path) == "mkv",
                "keep archival captures in Matroska"
            );
            verify_video(path)?;
            Identity::Bytes(digest(&bytes()?))
        }
    };
    if let Some(reference) = proof {
        ensure!(
            actual == reference,
            "media changed: expected {reference:?}, decoded {actual:?}"
        );
    }
    Ok(actual)
}

fn verify_video(path: &Path) -> Result<()> {
    let result = Command::new("ffprobe")
        .args([
            "-v",
            "error",
            "-protocol_whitelist",
            "file",
            "-f",
            "matroska",
            "-show_entries",
            "stream=codec_name",
            "-of",
            "default=noprint_wrappers=1:nokey=1",
            "-i",
        ])
        .arg(path)
        .output()
        .context("install FFmpeg to verify Matroska captures")?;
    ensure!(
        result.status.success(),
        "ffprobe failed: {}",
        String::from_utf8_lossy(&result.stderr).trim()
    );
    let codecs = String::from_utf8(result.stdout)?;
    ensure!(
        codecs.lines().any(|codec| codec == "ffv1")
            && codecs.lines().all(|codec| matches!(codec, "ffv1" | "flac")),
        "expected FFV1 video with optional FLAC audio"
    );
    Ok(())
}
