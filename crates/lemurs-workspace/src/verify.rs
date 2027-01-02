//! Reproduce a candidate in separate processes before proposing a public run.
//! A saved grade is a claim. Nothing in that file authorizes publication.
use crate::{Candidate, Direction, Error, Proposal, Review, Workspace, propose, receipt};
use serde::{Deserialize, Serialize};
use serde_json::Value;
use std::{collections::BTreeMap, fs, path::Path};

impl Review {
    /// Parse public attribution without echoing private draft values in errors.
    pub fn from_toml(text: &str) -> Result<Self, Error> {
        let review: Self = toml::from_str(text).map_err(|err: toml::de::Error| {
            let row = err
                .span()
                .map(|s| {
                    text.as_bytes()[..s.start]
                        .iter()
                        .filter(|&&b| b == b'\n')
                        .count()
                        + 1
                })
                .unwrap_or(1);
            Error::Message(format!(
                "invalid review metadata near line {row}; check the TOML fields"
            ))
        })?;
        review.validate()?;
        Ok(review)
    }
}

/// The public subset of a verified time. Only successful replay can create one.
/// The first finish came from the requested engine, the second from the reference.
#[derive(Debug, Serialize)]
pub struct VerifiedRun {
    #[serde(skip)]
    pub(crate) unique_inputs: bool,
    pub(crate) game: String,
    pub(crate) category: String,
    pub(crate) rule_version: u32,
    pub(crate) revision: String,
    pub(crate) timing: String,
    pub(crate) clock_id: String,
    pub(crate) grader: String,
    pub(crate) profile: String,
    pub(crate) game_sha256: String,
    pub(crate) input_sha256: String,
    pub(crate) input_frames: u64,
    pub(crate) start_row: u64,
    pub(crate) finish_frame: u64,
    pub(crate) confirmation_row: u64,
    pub(crate) prompt_row: Option<u64>,
    pub(crate) neutral_frames: u64,
    pub(crate) value: u64,
    pub(crate) score_ms: u64,
    pub(crate) engine_id: String,
    pub(crate) candidate_engine_id: String,
    pub(crate) finishes: [u64; 2],
}

impl VerifiedRun {
    pub fn game(&self) -> &str {
        &self.game
    }
    pub fn category(&self) -> &str {
        &self.category
    }
    pub fn frames(&self) -> u64 {
        self.value
    }
    pub fn milliseconds(&self) -> u64 {
        self.score_ms
    }
    pub fn finishes(&self) -> [u64; 2] {
        self.finishes
    }
    pub fn reference_engine(&self) -> &str {
        &self.engine_id
    }
}

/// Only use these fields to select a trusted grader in the local registry.
/// Compare the complete claim, including game-specific evidence, after replay.
#[derive(Deserialize)]
struct Claim {
    game: String,
    category: String,
    version: u32,
    status: String,
    engine_id: String,
    comparison_engine_id: Option<String>,
    input_sha256: String,
    game_sha256: String,
    headless: bool,
}

#[derive(Deserialize)]
struct Measured {
    profile: String,
    input_frames: u64,
    start_row: u64,
    finish_frame: u64,
    confirmation_row: u64,
    prompt_row: Option<u64>,
    #[serde(default)]
    neutral_frames: u64,
    value: u64,
    score_ms: u64,
}

// A comparison deliberately changes the mode and engine identities. Require
// every other field, including optional per-game evidence, to match exactly.
fn agree(expected: &str, actual: &str, reference: bool) -> Result<(), Error> {
    type Evidence = BTreeMap<String, Value>;
    let parse = |text: &str| -> Result<Evidence, Error> {
        let mut fields: Evidence = serde_json::from_str(text)
            .map_err(|_| Error::Message("expected one grade object".into()))?;
        if reference {
            for name in ["engine", "engine_id", "comparison_engine_id"] {
                fields.remove(name);
            }
        }
        Ok(fields)
    };
    let a = parse(expected)?;
    let b = parse(actual)?;
    if a != b {
        let source = if reference {
            "reference replay"
        } else {
            "saved grade"
        };
        // Never print arbitrary field contents or user-supplied object keys.
        let field = b
            .keys()
            .find(|k| a.get(*k) != b.get(*k))
            .map_or("unexpected field", String::as_str);
        return Err(Error::Message(format!(
            "{source} disagrees with cold replay ({field})"
        )));
    }
    Ok(())
}

impl Workspace {
    /// Re-grade the same movie from power-on twice. Reproduce the original
    /// engine and options, then select the platform reference independently.
    /// No playback cache, checkpoint, or saved score can replace either run.
    pub fn verify(&self, saved: &str, image: &Path, input: &Path) -> Result<VerifiedRun, Error> {
        let claim: Claim = serde_json::from_str(saved)
            .map_err(|_| Error::Message("expected one full-game candidate receipt".into()))?;
        if claim.version != 1 || claim.status != "candidate" {
            return Err(Error::Message(
                "expected a version 1 candidate receipt".into(),
            ));
        }
        let game = self.select(Some(&claim.game), self.root())?;
        let rule = game.category(&claim.category)?;
        let grader = rule
            .grader
            .as_ref()
            .ok_or_else(|| Error::Message("category has no grader".into()))?;
        if rule.score_unit.as_deref() != Some("frames")
            || rule.unit != "ms"
            || rule.direction != Direction::Min
            || !matches!(rule.clock.as_str(), "elapsed" | "movie" | "edges")
        {
            return Err(Error::Message(
                "verification requires a timed category ranked by fewest frames".into(),
            ));
        }
        if game.images[&rule.revision] != claim.game_sha256
            || claim.game_sha256 != receipt::digest(image)?
            || claim.input_sha256 != receipt::digest(input)?
        {
            return Err(Error::Message(
                "saved grade does not match cartridge and input SHA-256".into(),
            ));
        }
        let candidate = Candidate {
            category: &claim.category,
            headless: claim.headless,
            engine: Some(&claim.engine_id),
            compare_with: claim.comparison_engine_id.as_deref(),
        };
        let first = self.grade_candidate(&game, image, input, candidate)?;
        agree(saved, &first, false)?;
        let measured: Measured = serde_json::from_str(&first)
            .map_err(|_| Error::Message("missing clock evidence, generate a new grade".into()))?;
        // Counts are also read by Astro. Reject a value that cannot round-trip
        // through a JavaScript number, even if a third-party adapter emits it.
        if [
            measured.input_frames,
            measured.confirmation_row,
            measured.value,
            measured.score_ms,
        ]
        .iter()
        .any(|&n| n == 0 || n > 9_007_199_254_740_991)
        {
            return Err(Error::Message(
                "time or frame count outside the record format".into(),
            ));
        }
        let second = self.grade_candidate(
            &game,
            image,
            input,
            Candidate {
                engine: None,
                compare_with: None,
                ..candidate
            },
        )?;
        agree(&first, &second, true)?;
        let reference: Measured = serde_json::from_str(&second)?;
        let reference_engine = game.playback.select(None, None, &[])?.id.to_owned();
        Ok(VerifiedRun {
            unique_inputs: game.replay.unique_inputs,
            game: game.id.clone(),
            category: claim.category,
            rule_version: rule.rule_version.get(),
            revision: rule.revision.clone(),
            timing: rule.timing.clone(),
            clock_id: rule.clock.clone(),
            grader: grader.clone(),
            profile: reference.profile,
            game_sha256: claim.game_sha256,
            input_sha256: claim.input_sha256,
            input_frames: reference.input_frames,
            start_row: reference.start_row,
            finish_frame: reference.finish_frame,
            confirmation_row: reference.confirmation_row,
            prompt_row: reference.prompt_row,
            neutral_frames: reference.neutral_frames,
            value: reference.value,
            score_ms: reference.score_ms,
            engine_id: reference_engine,
            candidate_engine_id: claim.engine_id,
            finishes: [measured.finish_frame, reference.finish_frame],
        })
    }

    /// Prepare a replacement ledger in memory. The caller owns its review and storage.
    pub fn submission(&self, run: &VerifiedRun, review: &Review) -> Result<Proposal, Error> {
        let game = self.select(Some(&run.game), self.root())?;
        let rule = game.category(&run.category)?;
        if game.replay.unique_inputs != run.unique_inputs
            || rule.rule_version.get() != run.rule_version
            || rule.revision != run.revision
            || game.images[&rule.revision] != run.game_sha256
            || rule.timing != run.timing
            || rule.clock != run.clock_id
            || rule.grader.as_ref() != Some(&run.grader)
            || game.playback.select(None, None, &[])?.id != run.engine_id
        {
            return Err(Error::Message("category changed since verification".into()));
        }
        if game.categories.contains_key(&review.id) {
            return Err(Error::Message("run ID collides with a category".into()));
        }
        let path = self.root().join(&game.directory).join("runs.json");
        if path.is_symlink() || !path.is_file() {
            return Err(Error::Message(
                "expected an existing game runs.json ledger".into(),
            ));
        }
        propose(&fs::read_to_string(path)?, run, review)
    }
}

#[cfg(test)]
pub(crate) mod tests {
    use super::*;
    pub(crate) fn verified() -> VerifiedRun {
        VerifiedRun {
            unique_inputs: false,
            game: "test/game".into(),
            category: "synthetic".into(),
            rule_version: 1,
            revision: "world".into(),
            timing: "NTSC".into(),
            clock_id: "elapsed".into(),
            grader: "full-game".into(),
            profile: "NTSC / power on".into(),
            game_sha256: "b".repeat(64),
            input_sha256: "a".repeat(64),
            input_frames: 5,
            start_row: 1,
            finish_frame: 4,
            confirmation_row: 5,
            prompt_row: None,
            neutral_frames: 0,
            value: 4,
            score_ms: 67,
            engine_id: "lemurs-nes-lean".into(),
            candidate_engine_id: "lemurs-nes-rust".into(),
            finishes: [4, 4],
        }
    }
}
