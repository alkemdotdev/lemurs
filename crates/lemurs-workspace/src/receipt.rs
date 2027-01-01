//! Common receipt fields. A game can add observations specific to its rules.
use crate::Error;
use serde::Deserialize;
use sha2::{Digest, Sha256};
use std::{fs::File, io::Read, path::Path};

#[derive(Deserialize)]
#[serde(rename_all = "lowercase")]
enum Objective {
    Minimize,
    Maximize,
}

#[derive(Deserialize)]
struct Receipt {
    game: String,
    game_sha256: String,
    input_sha256: String,
    version: u64,
    category: String,
    clock: String,
    profile: String,
    unit: String,
    #[serde(rename = "objective")]
    _objective: Objective,
    input_frames: u64,
    finish_frame: u64,
    #[serde(rename = "value")]
    _value: u64,
}

pub(super) fn digest(path: &Path) -> Result<String, Error> {
    let mut file = File::open(path)?;
    let mut hasher = Sha256::new();
    let mut buffer = [0; 16384];
    loop {
        let n = file.read(&mut buffer)?;
        if n == 0 {
            return Ok(hex::encode(hasher.finalize()));
        }
        hasher.update(&buffer[..n]);
    }
}

/// Release stdout only after checking a single complete receipt. Leave
/// game-specific fields intact and keep malformed output out of diagnostics.
pub(super) fn validate(
    bytes: Vec<u8>,
    game: &str,
    image: &Path,
    input: &Path,
    category: Option<&str>,
) -> Result<String, Error> {
    let invalid = |why: &str| Error::Message(format!("{game}: invalid grade receipt ({why})"));
    let output = String::from_utf8(bytes).map_err(|_| invalid("expected UTF-8"))?;
    if !output.trim_start().starts_with('{') {
        return Err(invalid("expected a JSON object"));
    }
    let r: Receipt = serde_json::from_str(&output).map_err(|_| invalid("expected one receipt"))?;
    if r.game != game {
        return Err(invalid("wrong game"));
    }
    if category.is_some_and(|requested| requested != r.category) {
        return Err(invalid("wrong category"));
    }
    if r.version == 0
        || [&r.category, &r.clock, &r.profile, &r.unit]
            .iter()
            .any(|field| field.trim().is_empty())
        || r.finish_frame == 0
        || r.finish_frame > r.input_frames
    {
        return Err(invalid("missing rules or finish outside the recording"));
    }
    if r.game_sha256 != digest(image)? || r.input_sha256 != digest(input)? {
        return Err(invalid("image or input SHA-256 mismatch"));
    }
    Ok(output)
}
