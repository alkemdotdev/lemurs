//! Turn the evidence for one image into one verdict. A run that is missing,
//! refused or out of time never becomes a match.
use crate::{
    compare::Moment,
    outcome::{Attempt, Outcome, Run},
    recording::Stop,
    worker::Failure,
};
use lemurs_nes_accelerator::AREA;
use serde::{Deserialize, Serialize};
use std::collections::BTreeMap;

/// Below this mean pixel agreement two runs count as different.
const SIMILAR: f32 = 0.9;

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case", tag = "verdict")]
pub enum Verdict {
    /// Lemurs refused the image.
    Rejected { reason: String },
    /// Playback stopped with an error.
    Fault {
        frame: u32,
        pc: Option<u16>,
        reason: String,
    },
    /// The CPU jams, and a reference shows the same pictures all along. The
    /// program crashes there too.
    JamsAlike { core: String, frame: u32 },
    /// The Lemurs worker ran out of time or crashed.
    Failed { failure: Failure },
    /// Lemurs plays, and no reference does.
    ReferenceMissing,
    /// Lemurs plays, and there is no picture to compare.
    Loads,
    /// Lemurs shows one color at every moment and most references show more.
    Blank,
    /// The same picture as this reference at every moment.
    Matches { core: String, offset: i32 },
    /// No match from the usual start, and one in another power-on phase. A
    /// console can show this. The start that Lemurs picks by default does not.
    MatchesInPhase {
        core: String,
        offset: i32,
        phase: String,
    },
    /// No match with the devices that the header names, and one with two
    /// standard pads. Some references ignore the header here.
    MatchesWithPads { core: String, offset: i32 },
    /// Two references agree at every moment. Lemurs comes close.
    Similar { core: String, score: f32 },
    /// Two references agree at every moment. Lemurs shows something else.
    Differs { core: String, score: f32 },
    /// Lemurs matches no reference, and no two references match either.
    ReferencesDisagree { core: String, score: f32 },
}

/// How two recordings relate over all moments.
#[derive(Clone, Copy, Debug, PartialEq, Serialize)]
pub struct Relation {
    pub moments: u32,
    /// Moments with the same picture.
    pub exact: u32,
    /// Moments with the same picture and more than one color in it.
    pub drawn: u32,
    /// Mean pixel agreement. A moment without a counterpart scores 0.
    pub score: f32,
    /// Median offset of the identical pictures.
    pub offset: i32,
    /// The most pixels that differ at any moment, out of 61,440.
    pub worst: u32,
}

impl Relation {
    pub fn of(moments: &[Moment]) -> Self {
        let best = || moments.iter().filter_map(|moment| moment.best);
        let same = |m: &&Moment| m.best.is_some_and(|best| best.exact);
        let mut offsets: Vec<_> = best().filter(|b| b.exact).map(|b| b.offset).collect();
        offsets.sort_unstable();
        let count = moments.len().max(1) as f32;
        Self {
            moments: moments.len() as u32,
            exact: offsets.len() as u32,
            drawn: (moments.iter().filter(same))
                .filter(|moment| !moment.plain)
                .count() as u32,
            score: best().map(|best| best.pixels).sum::<f32>() / count,
            offset: offsets.get(offsets.len() / 2).copied().unwrap_or(0),
            worst: (moments.iter())
                .map(|moment| moment.best.map_or(AREA as u32, |best| best.differing))
                .max()
                .unwrap_or(0),
        }
    }

    /// Identical everywhere. An empty screen alone proves nothing.
    pub fn matches(&self) -> bool {
        self.exact == self.moments && self.drawn > 0
    }
}

/// What the two kinds of console do with one image.
#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum Need {
    /// Both play. Neither comes closer to the references in a way that counts.
    Either,
    /// Only the Famicom gets past a blank screen or a fault.
    FamicomToPlay,
    /// Both play. Only the Famicom matches a reference.
    FamicomToMatch,
    Nes001ToPlay,
    Nes001ToMatch,
    /// Both stay blank or stop.
    Neither,
}

impl Outcome {
    /// Whether a reference ran at the same video rate as Lemurs. At another
    /// rate the game meets the inputs elsewhere, so a comparison says nothing.
    pub fn comparable(&self, name: &str) -> bool {
        let rate = self.native.ntsc();
        rate.is_some() && rate == self.references.get(name).and_then(Run::ntsc)
    }

    /// Two references that show the same pictures at every moment.
    pub fn references_agree(&self) -> bool {
        let same = |name: &String| self.comparable(name);
        (self.among.iter().filter(|pair| pair.names.iter().all(same)))
            .any(|pair| Relation::of(&pair.moments).matches())
    }

    fn matches(&self, against: &BTreeMap<String, Vec<Moment>>) -> bool {
        (against.iter().filter(|(name, _)| self.comparable(name)))
            .any(|(_, moments)| Relation::of(moments).matches())
    }

    /// The suggested console in the usual phase matches a reference.
    pub fn usual_matches(&self) -> bool {
        self.matches(&self.against)
    }

    /// Any run of Lemurs matches a reference.
    pub fn any_matches(&self) -> bool {
        let others = self.other.iter().chain(&self.phases).chain(&self.pads);
        self.usual_matches() || others.into_iter().any(|other| self.matches(&other.against))
    }

    /// The reference that another run of Lemurs matches.
    fn attempt_match(&self, attempt: &Attempt) -> Option<(String, i32)> {
        let comparable = attempt
            .against
            .iter()
            .filter(|(name, _)| self.comparable(name));
        let relations = comparable.map(|(name, moments)| (name, Relation::of(moments)));
        let (core, relation) = relations.into_iter().find(|(_, found)| found.matches())?;
        Some((core.clone(), relation.offset))
    }

    /// A match in the first other phase that has one, or else with two pads.
    fn other_match(&self) -> Option<Verdict> {
        let phase = self.phases.iter().find_map(|attempt| {
            let (core, offset) = self.attempt_match(attempt)?;
            let phase = attempt.phase.clone()?;
            Some(Verdict::MatchesInPhase {
                core,
                offset,
                phase,
            })
        });
        phase.or_else(|| {
            let (core, offset) = self.attempt_match(self.pads.as_ref()?)?;
            Some(Verdict::MatchesWithPads { core, offset })
        })
    }

    /// A jam that ends in the same pictures as on a reference.
    fn jams_alike(&self, stop: &Stop) -> Option<Verdict> {
        let Stop::Fault { frame, .. } = stop else {
            return None;
        };
        let (core, relation) = self.closest()?;
        relation.matches().then(|| Verdict::JamsAlike {
            core: core.into(),
            frame: *frame,
        })
    }

    /// Compare the suggested console with the other one. None if
    /// Lemurs refused the image or lost a worker.
    pub fn need(&self) -> Option<Need> {
        let other = self.other.as_ref()?;
        let usual = (self.native.healthy()?, self.matches(&self.against));
        let second = (other.run.healthy()?, self.matches(&other.against));
        let (famicom, nes001) = if other.startup.as_deref() == Some("famicom") {
            (second, usual)
        } else {
            (usual, second)
        };
        Some(match (famicom, nes001) {
            ((false, _), (false, _)) => Need::Neither,
            ((true, _), (false, _)) => Need::FamicomToPlay,
            ((false, _), (true, _)) => Need::Nes001ToPlay,
            ((_, true), (_, false)) => Need::FamicomToMatch,
            ((_, false), (_, true)) => Need::Nes001ToMatch,
            _ => Need::Either,
        })
    }

    /// The closest reference and how it relates to Lemurs.
    pub fn closest(&self) -> Option<(&str, Relation)> {
        let relations = self.against.iter();
        let relations = relations.filter(|(name, _)| self.comparable(name));
        let relations = relations.map(|(name, moments)| (name.as_str(), Relation::of(moments)));
        relations.max_by(|(_, a), (_, b)| {
            (a.exact, a.score)
                .partial_cmp(&(b.exact, b.score))
                .expect("scores are finite")
        })
    }

    /// The first moment where two references show the same picture and
    /// Lemurs shows it nowhere near. Start looking for a bug there.
    pub fn first_outvoted(&self) -> Option<u32> {
        let same = |moments: &[Moment], at| {
            let moment = moments.iter().find(|moment| moment.at == at);
            moment.and_then(|moment| moment.best).map(|best| best.exact)
        };
        let moments = self.against.values().next()?;
        moments.iter().map(|moment| moment.at).find(|&at| {
            let alone = (self.against.values()).all(|moments| same(moments, at) == Some(false));
            alone && (self.among.iter()).any(|pair| same(&pair.moments, at) == Some(true))
        })
    }

    pub fn verdict(&self) -> Verdict {
        let blank = match &self.native {
            Run::Failed { failure } => {
                return Verdict::Failed {
                    failure: failure.clone(),
                };
            }
            Run::Stopped { stop, .. } => {
                return (self.jams_alike(stop).or_else(|| self.other_match()))
                    .unwrap_or_else(|| Verdict::of_stop(stop));
            }
            Run::Played { blank, .. } => blank,
        };
        if self.references.is_empty() {
            return Verdict::Loads;
        }
        let playing = || {
            let comparable = |(name, _): &(&String, &Run)| self.comparable(name);
            (self.references.iter().filter(comparable)).filter_map(|(_, run)| match run {
                Run::Played { blank, .. } => Some(*blank),
                _ => None,
            })
        };
        let Some((core, relation)) = self.closest().filter(|_| playing().count() > 0) else {
            return Verdict::ReferenceMissing;
        };
        let core = core.to_owned();
        let score = relation.score;
        if !relation.matches()
            && let Some(verdict) = self.other_match()
        {
            return verdict;
        }
        if *blank {
            let dark = playing().filter(|blank| *blank).count();
            return match playing().count() - dark {
                0 => Verdict::Loads,
                drawing if drawing > dark => Verdict::Blank,
                _ => Verdict::ReferencesDisagree { core, score },
            };
        }
        if relation.matches() {
            let offset = relation.offset;
            return Verdict::Matches { core, offset };
        }
        match (self.references_agree(), score >= SIMILAR) {
            (false, _) => Verdict::ReferencesDisagree { core, score },
            (true, true) => Verdict::Similar { core, score },
            (true, false) => Verdict::Differs { core, score },
        }
    }
}

impl Verdict {
    fn of_stop(stop: &Stop) -> Self {
        match stop.clone() {
            Stop::Rejected { reason } => Self::Rejected { reason },
            Stop::Fault { frame, pc, reason } => Self::Fault { frame, pc, reason },
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::{
        cart,
        compare::Best,
        header::Header,
        outcome::{Pair, SelfCheck},
    };
    use std::collections::BTreeMap;

    fn moments(scores: &[f32]) -> Vec<Moment> {
        let moment = |(at, &pixels): (usize, &f32)| Moment {
            at: at as u32,
            plain: at == 0,
            best: Some(Best {
                offset: 2,
                exact: pixels == 1.0,
                differing: if pixels == 1.0 { 0 } else { 9 },
                pixels,
                colors: pixels,
                emphasis: true,
            }),
        };
        scores.iter().enumerate().map(moment).collect()
    }

    fn played(blank: bool) -> Run {
        Run::Played {
            frames: 900,
            ntsc: true,
            blank,
        }
    }

    /// Lemurs against a and b, and a against b.
    fn outcome(a: &[f32], b: &[f32], pair: &[f32]) -> Outcome {
        let names = ["a".to_string(), "b".to_string()];
        let [first, second] = names.clone();
        Outcome {
            build: String::new(),
            sha256: String::new(),
            file: String::new(),
            header: Header::parse(&cart::markers()).unwrap(),
            startup: Some("nes001".into()),
            native: played(false),
            event_driven: played(false),
            other: None,
            phases: Vec::new(),
            pads: None,
            evidence: None,
            self_check: SelfCheck::Same,
            references: names.clone().map(|name| (name, played(false))).into(),
            start_shift: BTreeMap::new(),
            against: [(first, moments(a)), (second, moments(b))].into(),
            among: vec![Pair {
                names,
                moments: moments(pair),
            }],
            milliseconds: 0,
        }
    }

    #[test]
    fn one_exact_reference_is_a_match_and_keeps_its_offset() {
        let verdict = outcome(&[0.5, 1.0], &[1.0, 1.0], &[0.5, 1.0]).verdict();
        let core = "b".into();
        assert_eq!(verdict, Verdict::Matches { core, offset: 2 });
    }

    #[test]
    fn only_agreeing_references_can_outvote_lemurs() {
        let near = outcome(&[1.0, 0.98], &[1.0, 0.9], &[1.0, 1.0]);
        assert!(matches!(near.verdict(), Verdict::Similar { core, .. } if core == "a"));
        assert_eq!(near.first_outvoted(), Some(1));
        let far = outcome(&[1.0, 0.1], &[1.0, 0.1], &[1.0, 1.0]);
        assert!(matches!(far.verdict(), Verdict::Differs { .. }));
        let split = outcome(&[1.0, 0.1], &[1.0, 0.1], &[1.0, 0.2]);
        assert!(matches!(
            split.verdict(),
            Verdict::ReferencesDisagree { .. }
        ));
        assert_eq!(split.first_outvoted(), None);
    }

    #[test]
    fn an_empty_screen_never_matches() {
        let same = [1.0];
        let mut dark = outcome(&same, &same, &same);
        assert!(!matches!(dark.verdict(), Verdict::Matches { .. }));
        dark.native = played(true);
        assert_eq!(dark.verdict(), Verdict::Blank);
        // One reference draws and one stays dark, so nobody has a majority.
        dark.references.insert("a".into(), played(true));
        assert!(matches!(dark.verdict(), Verdict::ReferencesDisagree { .. }));
        dark.references.insert("b".into(), played(true));
        assert_eq!(dark.verdict(), Verdict::Loads);
    }

    #[test]
    fn another_video_rate_is_no_evidence() {
        let same = [1.0, 1.0];
        let mut image = outcome(&same, &same, &same);
        for run in image.references.values_mut() {
            *run = Run::Played {
                frames: 900,
                ntsc: false,
                blank: false,
            };
        }
        assert_eq!(image.verdict(), Verdict::ReferenceMissing);
        assert!(!image.references_agree());
    }

    #[test]
    fn the_other_console_settles_what_an_image_needs() {
        let (good, poor) = ([1.0, 1.0], [1.0, 0.1]);
        let need = |usual: &[f32], blank, second: &[f32], dark| {
            let mut image = outcome(usual, usual, &good);
            image.native = played(blank);
            image.other = Some(Attempt {
                startup: Some("famicom".into()),
                phase: None,
                pads: false,
                run: played(dark),
                against: [("a".to_string(), moments(second))].into(),
            });
            let need = image.need().unwrap();
            // The answer names a console, so the default must not matter.
            image.startup = Some("famicom".into());
            image.other.as_mut().unwrap().startup = Some("nes001".into());
            (need, image.need().unwrap())
        };
        assert_eq!(need(&good, false, &good, false).0, Need::Either);
        assert_eq!(need(&poor, false, &poor, false).0, Need::Either);
        assert_eq!(need(&poor, true, &poor, true).0, Need::Neither);
        let (famicom, swapped) = need(&poor, true, &good, false);
        assert_eq!(
            (famicom, swapped),
            (Need::FamicomToPlay, Need::Nes001ToPlay)
        );
        let (famicom, swapped) = need(&poor, false, &good, false);
        assert_eq!(
            (famicom, swapped),
            (Need::FamicomToMatch, Need::Nes001ToMatch)
        );
    }

    #[test]
    fn a_match_in_another_phase_stays_apart_from_a_match() {
        let (good, poor) = ([1.0, 1.0], [1.0, 0.1]);
        let attempt = |phase: &str, scores: &[f32]| Attempt {
            startup: None,
            phase: Some(phase.into()),
            pads: false,
            run: played(false),
            against: [("b".to_string(), moments(scores))].into(),
        };
        let mut image = outcome(&poor, &poor, &good);
        image.phases = vec![attempt("1-put", &poor)];
        assert!(matches!(image.verdict(), Verdict::Differs { .. }));
        assert!(!image.any_matches());
        image.phases.push(attempt("2-put", &good));
        let in_phase = Verdict::MatchesInPhase {
            core: "b".into(),
            offset: 2,
            phase: "2-put".into(),
        };
        assert_eq!(image.verdict(), in_phase);
        assert!(image.any_matches() && !image.usual_matches());
        // A jam or a blank screen in the usual phase gives way as well.
        image.native = played(true);
        assert_eq!(image.verdict(), in_phase);
        let jam = Run::Stopped {
            frames: 9,
            ntsc: true,
            stop: Stop::Fault {
                frame: 9,
                pc: None,
                reason: "jam".into(),
            },
        };
        image.native = jam.clone();
        assert_eq!(image.verdict(), in_phase);
        // A reference that freezes on the same picture crashed as well.
        let mut image = outcome(&good, &poor, &good);
        image.native = jam.clone();
        let core = "a".into();
        assert_eq!(image.verdict(), Verdict::JamsAlike { core, frame: 9 });
        let mut image = outcome(&poor, &poor, &good);
        image.native = jam;
        assert!(matches!(image.verdict(), Verdict::Fault { .. }));
        // Two pads count last, and under their own name.
        let mut image = outcome(&poor, &poor, &good);
        image.pads = Some(Attempt {
            phase: None,
            pads: true,
            ..attempt("unused", &good)
        });
        let core = "b".into();
        assert_eq!(
            image.verdict(),
            Verdict::MatchesWithPads { core, offset: 2 }
        );
        assert!(image.any_matches() && !image.usual_matches());
        // The usual start comes first when it matches too.
        let mut image = outcome(&good, &poor, &good);
        image.phases = vec![attempt("2-put", &good)];
        assert!(matches!(image.verdict(), Verdict::Matches { .. }));
    }

    #[test]
    fn a_missing_run_is_never_a_pass() {
        let same = [1.0, 1.0];
        let lost = Failure::TimedOut { seconds: 30 };
        let mut image = outcome(&same, &same, &same);
        for run in image.references.values_mut() {
            *run = Run::Failed {
                failure: lost.clone(),
            };
        }
        image.against.clear();
        assert_eq!(image.verdict(), Verdict::ReferenceMissing);
        image.references.clear();
        assert_eq!(image.verdict(), Verdict::Loads);
        image.native = Run::Failed {
            failure: lost.clone(),
        };
        assert_eq!(image.verdict(), Verdict::Failed { failure: lost });
        let reason = "unsupported mapper 5.0".to_string();
        let stop = Stop::Rejected {
            reason: reason.clone(),
        };
        image.native = Run::Stopped {
            frames: 0,
            ntsc: true,
            stop,
        };
        assert_eq!(image.verdict(), Verdict::Rejected { reason });
    }
}
