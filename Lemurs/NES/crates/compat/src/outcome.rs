//! The private evidence for one image. Verdicts are derived from it later,
//! so a changed threshold never needs a new sweep.
use crate::{
    compare::Moment,
    header::Header,
    recording::{Recording, Stop},
    selfcheck::Difference,
    worker::Failure,
};
use serde::{Deserialize, Serialize};
use std::collections::BTreeMap;

/// How one engine got through the script.
#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case", tag = "run")]
pub enum Run {
    Played {
        frames: u32,
        ntsc: bool,
        /// Every sampled picture shows a single color.
        blank: bool,
    },
    Stopped {
        frames: u32,
        ntsc: bool,
        stop: Stop,
    },
    Failed {
        failure: Failure,
    },
}

impl Run {
    /// None when no frame tells.
    pub fn ntsc(&self) -> Option<bool> {
        match self {
            Self::Played { ntsc, .. } | Self::Stopped { ntsc, .. } => Some(*ntsc),
            Self::Failed { .. } => None,
        }
    }

    /// Played to the end and showed more than one color. None when the
    /// worker failed, which says nothing about the image.
    pub fn healthy(&self) -> Option<bool> {
        match self {
            Self::Played { blank, .. } => Some(!blank),
            Self::Stopped { .. } => Some(false),
            Self::Failed { .. } => None,
        }
    }

    pub fn of(result: &Result<Recording, Failure>) -> Self {
        match result {
            Err(failure) => Self::Failed {
                failure: failure.clone(),
            },
            Ok(recording) => {
                let (frames, ntsc) = (recording.frames(), recording.meta.ntsc);
                match recording.meta.stop.clone() {
                    Some(stop) => Self::Stopped { frames, ntsc, stop },
                    None => Self::Played {
                        frames,
                        ntsc,
                        blank: recording.blank(),
                    },
                }
            }
        }
    }
}

/// The same image on the console that the board does not default to.
#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
pub struct OtherStartup {
    pub startup: String,
    pub run: Run,
    /// Its pictures against each reference.
    pub against: BTreeMap<String, Vec<Moment>>,
}

/// Two references compared with each other.
#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
pub struct Pair {
    pub names: [String; 2],
    pub moments: Vec<Moment>,
}

/// Whether the two Lemurs engines agree on every field of every step.
#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case", tag = "result")]
pub enum SelfCheck {
    Same,
    Differs(Difference),
    /// A worker failed, so there is nothing to compare.
    Unchecked,
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
pub struct Outcome {
    pub sha256: String,
    /// File name for private triage. Public reports leave it out.
    pub file: String,
    pub header: Header,
    /// The console that the board started as, and both engines on it.
    pub startup: Option<String>,
    pub native: Run,
    pub event_driven: Run,
    pub other: Option<OtherStartup>,
    pub self_check: SelfCheck,
    pub references: BTreeMap<String, Run>,
    /// Frames by which the game starts later on Lemurs than on a reference.
    /// The reference then played a script moved by as much.
    pub start_shift: BTreeMap<String, i32>,
    /// Native pictures against each reference.
    pub against: BTreeMap<String, Vec<Moment>>,
    pub among: Vec<Pair>,
    pub milliseconds: u64,
}
