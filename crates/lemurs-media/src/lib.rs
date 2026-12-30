//! Verify evidence in its original pixel grid and inventory media by owner.
pub mod catalog;
pub mod image;

use anyhow::{Result, ensure};
use sha2::{Digest, Sha256};
use std::path::Path;

fn digest(data: &[u8]) -> String {
    hex::encode(Sha256::digest(data))
}

fn extension(path: &Path) -> String {
    path.extension()
        .and_then(|s| s.to_str())
        .unwrap_or_default()
        .to_ascii_lowercase()
}

/// Count samples from the frames themselves. The stream header can omit the duration.
#[derive(Debug, PartialEq, Eq, PartialOrd, Ord, serde::Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Audio {
    pub sample_rate: u32,
    pub bits_per_sample: u32,
    pub channels: u32,
    pub samples_per_channel: u64,
    pub pcm_sha256: String,
}

pub fn inspect_flac(path: &Path) -> Result<Audio> {
    let mut reader = claxon::FlacReader::open(path)?;
    let info = reader.streaminfo();
    let mut hash = Sha256::new();
    let mut count = 0_u64;
    for sample in reader.samples() {
        hash.update(sample?.to_le_bytes());
        count += 1;
    }
    let channels = u64::from(info.channels);
    ensure!(
        count > 0 && count.is_multiple_of(channels),
        "missing or incomplete sample frame"
    );
    let samples = count / channels;
    ensure!(
        info.samples.is_none_or(|n| n == samples),
        "decoded sample count disagrees with FLAC header"
    );
    Ok(Audio {
        sample_rate: info.sample_rate,
        bits_per_sample: info.bits_per_sample,
        channels: info.channels,
        samples_per_channel: samples,
        pcm_sha256: hex::encode(hash.finalize()),
    })
}
