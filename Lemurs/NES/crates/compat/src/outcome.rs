//! The private evidence for one image. Verdicts are derived from it later,
//! so a changed threshold never needs a new sweep.
use crate::{
    compare::Moment,
    evidence::Evidence,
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

/// The same image on Lemurs with another choice at power on.
#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
pub struct Attempt {
    /// The console, if it is not the suggested one.
    pub startup: Option<String>,
    /// The phase between the chips, if it is not the usual one.
    #[serde(default)]
    pub phase: Option<String>,
    /// Two standard pads in place of the devices that the header names.
    #[serde(default)]
    pub pads: bool,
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
    /// The first digits of the program that judged the image. An empty text
    /// means the program in the setup of the same directory.
    #[serde(default)]
    pub build: String,
    pub sha256: String,
    /// File name for private triage. Public reports leave it out.
    pub file: String,
    pub header: Header,
    /// The console that Lemurs suggested, and both engines on it.
    pub startup: Option<String>,
    pub native: Run,
    pub event_driven: Run,
    /// The console that Lemurs did not suggest.
    pub other: Option<Attempt>,
    /// The other power-on phases. Empty if the usual one matches a reference.
    #[serde(default)]
    pub phases: Vec<Attempt>,
    /// The same image with two standard pads, if its header names other
    /// devices and the usual start matches no reference.
    #[serde(default)]
    pub pads: Option<Attempt>,
    /// Why this may be a fault of the engine. None if any run matches.
    #[serde(default)]
    pub evidence: Option<Evidence>,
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
