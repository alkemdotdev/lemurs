//! Match local NES images against game-owned identities.
//!
//! This checks file identity and locates the PRG + CHR bytes. The Lean
//! cartridge model decides which boards and hardware features it can run.
use serde::{Deserialize, Deserializer, de::Error as _};
use sha2::{Digest, Sha256};
use std::{
    fs::{self, File},
    io::{self, Read},
    path::{Path, PathBuf},
};
use thiserror::Error;

const HEADER: usize = 16;
const TRAINER: usize = 512;
const PRG_UNIT: usize = 16 * 1024;
const CHR_UNIT: usize = 8 * 1024;
// The high nibble 0xF selects exponent encoding in NES 2.0, outside this reader.
const MAX_IMAGE: usize = HEADER + TRAINER + 0xeff * (PRG_UNIT + CHR_UNIT);

#[derive(Debug, Error)]
pub enum Error {
    #[error("cannot read local cartridge: {0}")]
    Read(#[from] io::Error),
    #[error("expected a regular NES cartridge file")]
    NotFile,
    #[error("expected an image of {expected} bytes, got {actual} bytes")]
    Length { expected: usize, actual: u64 },
    #[error("invalid NES image: {0}")]
    Header(&'static str),
    #[error("cannot read the NES cartridge catalog: {0}")]
    Catalog(io::Error),
    #[error("invalid {game}/cartridge.json: {reason}")]
    Manifest { game: String, reason: String },
    #[error("multiple game manifests identify the same cartridge file")]
    Duplicate,
    #[error("the program and graphics match, but the header or trainer differs")]
    HeaderMismatch,
    #[error("unknown cartridge image (exact file match required)")]
    Unknown,
    #[error("the registered mapper or payload digest disagrees with the exact image")]
    Inconsistent,
}

type Hash = [u8; 32];

fn hash<'de, D: Deserializer<'de>>(d: D) -> Result<Hash, D::Error> {
    let text = String::deserialize(d)?;
    if text.bytes().any(|b| b.is_ascii_uppercase()) {
        return Err(D::Error::custom("SHA-256 requires lowercase hexadecimal"));
    }
    let mut bytes = [0; 32];
    hex::decode_to_slice(text, &mut bytes).map_err(D::Error::custom)?;
    Ok(bytes)
}

#[derive(Debug, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Cartridge {
    pub name: String,
    pub mapper: u16,
    #[serde(deserialize_with = "hash")]
    file_sha256: Hash,
    #[serde(deserialize_with = "hash")]
    payload_sha256: Hash,
}

struct Fingerprint {
    file: Hash,
    payload: Hash,
    mapper: u16,
}

impl Fingerprint {
    fn of(bytes: &[u8]) -> Result<Self, Error> {
        let h = bytes
            .first_chunk::<HEADER>()
            .ok_or(Error::Header("short header"))?;
        if &h[..4] != b"NES\x1a" {
            return Err(Error::Header("missing iNES signature"));
        }
        if h[7] & 3 != 0 {
            return Err(Error::Header("expected a standard NES or Famicom image"));
        }
        let (mapper_hi, sizes) = match h[7] & 0x0c {
            0 if h[12..] == [0; 4] => (0, 0),
            8 if h[14] != 0 => return Err(Error::Header("miscellaneous ROMs are unsupported")),
            8 if h[9] & 15 == 15 || h[9] >> 4 == 15 => {
                return Err(Error::Header("NES 2.0 exponent sizes are unsupported"));
            }
            8 => (u16::from(h[8] & 15) << 8, h[9]),
            _ => return Err(Error::Header("ambiguous legacy header")),
        };
        let prg = usize::from(h[4]) | (usize::from(sizes & 15) << 8);
        let chr = usize::from(h[5]) | (usize::from(sizes >> 4) << 8);
        if prg == 0 {
            return Err(Error::Header("missing PRG ROM"));
        }
        let start = HEADER + if h[6] & 4 == 0 { 0 } else { TRAINER };
        let expected = start + prg * PRG_UNIT + chr * CHR_UNIT;
        if bytes.len() != expected {
            return Err(Error::Length {
                expected,
                actual: bytes.len() as u64,
            });
        }
        Ok(Self {
            file: Sha256::digest(bytes).into(),
            payload: Sha256::digest(&bytes[start..]).into(),
            mapper: mapper_hi | u16::from(h[7] & 0xf0) | u16::from(h[6] >> 4),
        })
    }
}

fn read_image(path: &Path) -> Result<Vec<u8>, Error> {
    if !path.metadata()?.is_file() {
        return Err(Error::NotFile);
    }
    let file = File::open(path)?;
    let len = file.metadata()?.len();
    if len > MAX_IMAGE as u64 {
        return Err(Error::Header(
            "file exceeds the largest supported linear layout",
        ));
    }
    let mut bytes = Vec::new();
    file.take(len + 1).read_to_end(&mut bytes)?;
    if bytes.len() as u64 != len {
        return Err(Error::Length {
            expected: len as usize,
            actual: bytes.len() as u64,
        });
    }
    Ok(bytes)
}

impl Cartridge {
    /// Verify the same bytes that the emulator will execute.
    pub fn verify(&self, bytes: &[u8]) -> Result<(), Error> {
        self.check(&Fingerprint::of(bytes)?)
    }

    /// Read once and return the exact verified bytes for replay.
    pub fn load(&self, path: &Path) -> Result<Vec<u8>, Error> {
        let bytes = read_image(path)?;
        self.verify(&bytes)?;
        Ok(bytes)
    }

    fn check(&self, fp: &Fingerprint) -> Result<(), Error> {
        if self.file_sha256 != fp.file {
            return Err(if self.payload_sha256 == fp.payload {
                Error::HeaderMismatch
            } else {
                Error::Unknown
            });
        }
        if self.mapper != fp.mapper || self.payload_sha256 != fp.payload {
            return Err(Error::Inconsistent);
        }
        Ok(())
    }
}

fn manifest(directory: &Path) -> Result<Option<Cartridge>, Error> {
    let path = directory.join("cartridge.json");
    let invalid = |reason: String| Error::Manifest {
        game: directory
            .file_name()
            .unwrap_or_default()
            .to_string_lossy()
            .into_owned(),
        reason,
    };
    let meta = match path.symlink_metadata() {
        Err(e) if e.kind() == io::ErrorKind::NotFound => return Ok(None),
        Err(e) => return Err(Error::Catalog(e)),
        Ok(meta) => meta,
    };
    if !meta.is_file() {
        return Err(invalid("expected a regular file".into()));
    }
    let file = File::open(path).map_err(Error::Catalog)?;
    let game: Cartridge = serde_json::from_reader(io::BufReader::new(file))
        .map_err(|err| invalid(err.to_string()))?;
    if game.name.trim().is_empty() || game.name.chars().any(char::is_control) {
        return Err(invalid("expected a printable game name".into()));
    }
    if game.mapper > 0xfff {
        return Err(invalid("mapper exceeds 12 bits".into()));
    }
    Ok(Some(game))
}

/// Identify an image among the direct game directories under `Lemurs/NES/Games`.
pub fn identify(bytes: &[u8], games: &Path) -> Result<Cartridge, Error> {
    let fp = Fingerprint::of(bytes)?;
    let mut dirs: Vec<PathBuf> = Vec::new();
    for entry in fs::read_dir(games).map_err(Error::Catalog)? {
        let entry = entry.map_err(Error::Catalog)?;
        if entry.file_type().map_err(Error::Catalog)?.is_dir() {
            dirs.push(entry.path());
        }
    }
    dirs.sort();
    let mut found = None;
    let mut miss = Error::Unknown;
    for directory in dirs {
        let Some(game) = manifest(&directory)? else {
            continue;
        };
        match game.check(&fp) {
            Ok(()) if found.is_some() => return Err(Error::Duplicate),
            Ok(()) => found = Some(game),
            Err(Error::HeaderMismatch) => miss = Error::HeaderMismatch,
            Err(Error::Unknown) => {}
            Err(e) => return Err(e),
        }
    }
    found.ok_or(miss)
}

/// Identify a local file without exposing its path or contents in the result.
pub fn identify_file(path: &Path, games: &Path) -> Result<Cartridge, Error> {
    identify(&read_image(path)?, games)
}

#[cfg(test)]
mod tests;
