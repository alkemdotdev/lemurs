#![doc = include_str!("../README.md")]

use std::convert::Infallible;
use thiserror::Error;

pub mod compare;
pub mod grade;
pub mod trace;

/// The validator's decision after a completed frame.
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum Decision<S> {
    /// Consume another input, if one is available.
    Continue,
    /// Stop at this frame and return its score.
    Finish(S),
}

/// The first finish, or a recording that ended without one.
#[derive(Debug, Clone, PartialEq, Eq)]
#[must_use = "an exhausted replay has no score"]
pub enum Outcome<S> {
    /// The validator accepted a finish after this many completed frames.
    Finished { frames: u64, score: S },
    /// All supplied inputs were consumed without a finish, including near misses.
    Exhausted { frames: u64 },
}

/// The first failure. Frame numbers start at one, including attempted frames.
#[derive(Debug, Clone, PartialEq, Eq, Error)]
pub enum ReplayError<I, E, V, R = Infallible> {
    /// The machine could not be created. No inputs have been read.
    #[error("replay initialization failed: {0}")]
    Init(#[source] I),
    /// A rule rejected this input before it reached the machine.
    #[error("frame {frame}: invalid input: {error}")]
    InvalidInput {
        frame: u64,
        #[source]
        error: R,
    },
    /// This frame did not complete. The validator did not run for it.
    #[error("frame {frame}: step failed: {error}")]
    Step {
        frame: u64,
        #[source]
        error: E,
    },
    /// The validator could not establish a result for this completed frame.
    #[error("frame {frame}: validation failed: {error}")]
    Validate {
        frame: u64,
        #[source]
        error: V,
    },
    /// The next frame number cannot be represented.
    #[error("frame count exceeds u64::MAX")]
    FrameOverflow,
}

/// Replay an unrestricted or previously checked input stream.
///
/// Use [`replay_with_input_check`] if legality depends on a raw input that
/// the emulator can normalize or discard.
pub fn replay<M, I, S, InitError, StepError, ValidateError>(
    make: impl FnOnce() -> Result<M, InitError>,
    inputs: impl IntoIterator<Item = I>,
    step: impl FnMut(&mut M, I) -> Result<(), StepError>,
    validate: impl FnMut(&M, u64) -> Result<Decision<S>, ValidateError>,
) -> Result<Outcome<S>, ReplayError<InitError, StepError, ValidateError>> {
    replay_with_input_check(make, inputs, |_, _, _| Ok(()), step, validate)
}

/// Check each raw input against the pre-frame state, then advance and validate.
///
/// The caller must supply a fresh machine and advance it exactly one frame
/// per successful step. Both checks can retain history. A finish or error
/// returns immediately, leaving later inputs unread. The initial state is
/// never a completed frame, so an empty recording cannot earn a score.
pub fn replay_with_input_check<M, I, S, InitError, RuleError, StepError, ValidateError>(
    make: impl FnOnce() -> Result<M, InitError>,
    inputs: impl IntoIterator<Item = I>,
    mut check_input: impl FnMut(&M, &I, u64) -> Result<(), RuleError>,
    mut step: impl FnMut(&mut M, I) -> Result<(), StepError>,
    mut validate: impl FnMut(&M, u64) -> Result<Decision<S>, ValidateError>,
) -> Result<Outcome<S>, ReplayError<InitError, StepError, ValidateError, RuleError>> {
    let mut machine = make().map_err(ReplayError::Init)?;
    let mut frames = 0_u64;
    for input in inputs {
        let frame = frames.checked_add(1).ok_or(ReplayError::FrameOverflow)?;
        check_input(&machine, &input, frame)
            .map_err(|error| ReplayError::InvalidInput { frame, error })?;
        step(&mut machine, input).map_err(|error| ReplayError::Step { frame, error })?;
        match validate(&machine, frame).map_err(|error| ReplayError::Validate { frame, error })? {
            Decision::Continue => frames = frame,
            Decision::Finish(score) => {
                return Ok(Outcome::Finished {
                    frames: frame,
                    score,
                });
            }
        }
    }
    Ok(Outcome::Exhausted { frames })
}
