//! Grade a fixed-width controller recording and compare completed runs.
//! The game supplies the start, legality, step and first-finish functions.
use crate::{Decision, Outcome, ReplayError, replay};
use sha2::{Digest, Sha256};
use thiserror::Error;

mod evidence;
pub use evidence::{Consecutive, EvidenceError, Region, agree, read};

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Objective {
    Minimize,
    Maximize,
}

/// Give any change to eligibility, sampling or scoring a new version.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Rules {
    pub game: &'static str,
    /// SHA-256 of the complete image, including any header.
    pub game_sha256: [u8; 32],
    pub category: &'static str,
    pub version: u32,
    /// Name the engine, revision, machine configuration and initial state.
    pub profile: &'static str,
    /// Name the clock, its origin and the observation boundary.
    pub clock: &'static str,
    /// Unit of the integer returned in `Decision::Finish`, e.g. points.
    pub unit: &'static str,
    pub objective: Objective,
}

#[derive(Debug, Error)]
pub enum GradeError<I, S, V, R> {
    #[error("invalid grading parameter: {0}")]
    Parameter(&'static str),
    #[error("image SHA-256 mismatch: expected {expected:02x?}, got {actual:02x?}")]
    Image {
        expected: [u8; 32],
        actual: [u8; 32],
    },
    #[error("frame {frame}: invalid recording input: {error}")]
    Input {
        frame: u64,
        #[source]
        error: R,
    },
    #[error(transparent)]
    Replay(#[from] ReplayError<I, S, V>),
}

/// Only a replay can issue a grade. The row width is part of its type.
#[derive(Clone, Debug, PartialEq, Eq)]
#[must_use]
pub struct Grade<const WIDTH: usize> {
    rules: Rules,
    input_sha256: [u8; 32],
    input_frames: u64,
    outcome: Outcome<u64>,
}

impl Rules {
    /// Check *every* raw input row, including the unused tail, then boot the
    /// verified image. Reject state-dependent illegal moves in `step` before
    /// applying them. A successful step advances exactly one frame.
    ///
    /// `judge` observes only completed frames. Return an error on ambiguous
    /// evidence. An exhausted recording earns no score or implicit extra input.
    pub fn grade<const WIDTH: usize, M, I, R, S, V>(
        self,
        image: &[u8],
        inputs: &[[u8; WIDTH]],
        start: impl FnOnce(&[u8]) -> Result<M, I>,
        mut check: impl FnMut(&[u8; WIDTH], u64) -> Result<(), R>,
        step: impl FnMut(&mut M, [u8; WIDTH]) -> Result<(), S>,
        judge: impl FnMut(&M, u64) -> Result<Decision<u64>, V>,
    ) -> Result<Grade<WIDTH>, GradeError<I, S, V, R>> {
        for (field, name) in [
            ("game", self.game),
            ("category", self.category),
            ("profile", self.profile),
            ("clock", self.clock),
            ("unit", self.unit),
        ] {
            if name.is_empty() || name.trim() != name || name.contains(char::is_control) {
                return Err(GradeError::Parameter(field));
            }
        }
        if self.version == 0 || WIDTH == 0 {
            return Err(GradeError::Parameter(
                "version and input width must be positive",
            ));
        }
        let actual = Sha256::digest(image).into();
        if self.game_sha256 != actual {
            return Err(GradeError::Image {
                expected: self.game_sha256,
                actual,
            });
        }
        for (i, input) in inputs.iter().enumerate() {
            let frame = i as u64 + 1;
            check(input, frame).map_err(|error| GradeError::Input { frame, error })?;
        }

        let outcome = replay(|| start(image), inputs.iter().copied(), step, judge)?;
        Ok(Grade {
            rules: self,
            input_sha256: Sha256::digest(inputs.as_flattened()).into(),
            input_frames: inputs.len() as u64,
            outcome,
        })
    }
}

#[derive(Debug, PartialEq, Eq, Error)]
pub enum ComparisonError {
    #[error("different rules, image, machine profile, clock or objective")]
    Incompatible,
    #[error("{run} did not finish after {frames} frames")]
    Incomplete { run: &'static str, frames: u64 },
    #[error("regression: baseline {baseline} {unit}, candidate {candidate} {unit}")]
    Regression {
        baseline: u64,
        candidate: u64,
        unit: &'static str,
    },
}

impl<const WIDTH: usize> Grade<WIDTH> {
    pub fn rules(&self) -> Rules {
        self.rules
    }

    pub fn input_sha256(&self) -> [u8; 32] {
        self.input_sha256
    }

    pub fn input_frames(&self) -> u64 {
        self.input_frames
    }

    pub fn outcome(&self) -> &Outcome<u64> {
        &self.outcome
    }

    /// Return the exact improvement in native units, or zero for a tie.
    /// Always compare the ranked values, even when a recording is shorter.
    pub fn require_tie_or_better(&self, baseline: &Self) -> Result<u64, ComparisonError> {
        if self.rules != baseline.rules {
            return Err(ComparisonError::Incompatible);
        }
        let score = |run, grade: &Self| match grade.outcome {
            Outcome::Finished { score, .. } => Ok(score),
            Outcome::Exhausted { frames } => Err(ComparisonError::Incomplete { run, frames }),
        };
        let baseline = score("baseline", baseline)?;
        let candidate = score("candidate", self)?;
        match self.rules.objective {
            Objective::Minimize => baseline.checked_sub(candidate),
            Objective::Maximize => candidate.checked_sub(baseline),
        }
        .ok_or(ComparisonError::Regression {
            baseline,
            candidate,
            unit: self.rules.unit,
        })
    }
}
