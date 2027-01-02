//! Count verdicts per board. The public form holds no digest, file name or
//! path. The private form lists images to look at, most suspicious first.
use crate::{
    evidence::Evidence,
    header::Board,
    outcome::{Outcome, Run, SelfCheck},
    recording::Stop,
    verdict::{Need, Relation, Verdict},
};
use serde::Serialize;
use std::{collections::BTreeMap, fmt::Write};

/// One column per verdict. No column mixes two of them.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq, Serialize)]
pub struct Counts {
    pub images: u32,
    pub rejected: u32,
    pub fault: u32,
    pub jams_alike: u32,
    pub worker_failed: u32,
    pub blank: u32,
    pub matches: u32,
    pub matches_in_phase: u32,
    pub matches_with_pads: u32,
    pub similar: u32,
    pub differs: u32,
    pub references_disagree: u32,
    pub reference_missing: u32,
    pub loads: u32,
}

impl Counts {
    const COLUMNS: [&str; 14] = [
        "Images",
        "Rejected",
        "Fault",
        "Jams alike",
        "Worker failed",
        "Blank",
        "Matches",
        "Matches in phase",
        "Matches with pads",
        "Similar",
        "Differs",
        "References disagree",
        "Reference missing",
        "Loads only",
    ];

    fn add(&mut self, verdict: &Verdict) {
        self.images += 1;
        *match verdict {
            Verdict::Rejected { .. } => &mut self.rejected,
            Verdict::Fault { .. } => &mut self.fault,
            Verdict::JamsAlike { .. } => &mut self.jams_alike,
            Verdict::Failed { .. } => &mut self.worker_failed,
            Verdict::Blank => &mut self.blank,
            Verdict::Matches { .. } => &mut self.matches,
            Verdict::MatchesInPhase { .. } => &mut self.matches_in_phase,
            Verdict::MatchesWithPads { .. } => &mut self.matches_with_pads,
            Verdict::Similar { .. } => &mut self.similar,
            Verdict::Differs { .. } => &mut self.differs,
            Verdict::ReferencesDisagree { .. } => &mut self.references_disagree,
            Verdict::ReferenceMissing => &mut self.reference_missing,
            Verdict::Loads => &mut self.loads,
        } += 1;
    }

    fn cells(&self) -> [u32; 14] {
        [
            self.images,
            self.rejected,
            self.fault,
            self.jams_alike,
            self.worker_failed,
            self.blank,
            self.matches,
            self.matches_in_phase,
            self.matches_with_pads,
            self.similar,
            self.differs,
            self.references_disagree,
            self.reference_missing,
            self.loads,
        ]
    }
}

/// How often a reference could serve as one.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq, Serialize)]
pub struct Reference {
    pub played: u32,
    pub refused: u32,
    pub stopped: u32,
    pub worker_failed: u32,
    /// Images on which Lemurs shows the same picture at every moment.
    pub matched: u32,
    /// Images whose game starts on another frame than on Lemurs.
    pub shifted: u32,
    /// Images that ran at another video rate than on Lemurs.
    pub other_rate: u32,
}

/// Images per kind of console that they need.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq, Serialize)]
pub struct Consoles {
    pub either: u32,
    pub famicom_to_play: u32,
    pub famicom_to_match: u32,
    pub nes001_to_play: u32,
    pub nes001_to_match: u32,
    pub neither: u32,
}

impl Consoles {
    const COLUMNS: [&str; 6] = [
        "Either",
        "Famicom to play",
        "Famicom to match",
        "NES-001 to play",
        "NES-001 to match",
        "Neither",
    ];

    fn add(&mut self, need: Need) {
        *match need {
            Need::Either => &mut self.either,
            Need::FamicomToPlay => &mut self.famicom_to_play,
            Need::FamicomToMatch => &mut self.famicom_to_match,
            Need::Nes001ToPlay => &mut self.nes001_to_play,
            Need::Nes001ToMatch => &mut self.nes001_to_match,
            Need::Neither => &mut self.neither,
        } += 1;
    }

    fn cells(&self) -> [u32; 6] {
        [
            self.either,
            self.famicom_to_play,
            self.famicom_to_match,
            self.nes001_to_play,
            self.nes001_to_match,
            self.neither,
        ]
    }

    /// Whether the console makes a difference for any image.
    fn matters(&self) -> bool {
        self.cells()[1..5].iter().any(|&images| images != 0)
    }
}

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq, Serialize)]
pub struct Engines {
    pub same: u32,
    pub differ: u32,
    pub unchecked: u32,
}

/// How much of the 256 × 240 picture differs.
#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord, Serialize)]
#[serde(rename_all = "snake_case")]
pub enum Size {
    UpTo16,
    UpTo256,
    UpTo4096,
    More,
}

impl Size {
    fn of(pixels: u32) -> Self {
        match pixels {
            0..=16 => Self::UpTo16,
            17..=256 => Self::UpTo256,
            257..=4096 => Self::UpTo4096,
            _ => Self::More,
        }
    }

    fn text(self) -> &'static str {
        match self {
            Self::UpTo16 => "Up to 16 pixels",
            Self::UpTo256 => "17 to 256 pixels",
            Self::UpTo4096 => "257 to 4,096 pixels",
            Self::More => "More than 4,096 pixels",
        }
    }
}

/// What one program judged. A recheck keeps matches of an older one.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq, Serialize)]
pub struct Build {
    pub images: u32,
    pub matches: u32,
}

#[derive(Debug, Default, Serialize)]
pub struct Report {
    pub total: Counts,
    pub boards: BTreeMap<String, Counts>,
    /// The kind of console that each board's images need.
    pub consoles: BTreeMap<String, Consoles>,
    /// Reason, then board, then images.
    pub rejections: BTreeMap<String, BTreeMap<String, u32>>,
    pub references: BTreeMap<String, Reference>,
    pub native_against_event_driven: Engines,
    /// Images that match no reference, by the most pixels that differ from
    /// the closest one at any moment.
    pub largest_difference: BTreeMap<Size, u32>,
    /// The first digits of each program that judged images.
    pub builds: BTreeMap<String, Build>,
    /// Matches in each phase other than the usual one.
    pub phases: BTreeMap<String, u32>,
    #[serde(skip)]
    order: Vec<Board>,
}

impl Report {
    pub fn of(outcomes: &[Outcome]) -> Self {
        let mut report = Self::default();
        for outcome in outcomes {
            let verdict = outcome.verdict();
            let board = outcome.header.board;
            report.total.add(&verdict);
            let counts = report.boards.entry(board.to_string());
            counts.or_default().add(&verdict);
            report.order.push(board);
            let build = report.builds.entry(outcome.build.clone()).or_default();
            build.images += 1;
            build.matches += u32::from(matches!(verdict, Verdict::Matches { .. }));
            if let Verdict::MatchesInPhase { phase, .. } = &verdict {
                *report.phases.entry(phase.clone()).or_default() += 1;
            }
            if let Some(need) = outcome.need() {
                let consoles = report.consoles.entry(board.to_string());
                consoles.or_default().add(need);
            }
            if let Verdict::Similar { .. }
            | Verdict::Differs { .. }
            | Verdict::ReferencesDisagree { .. } = verdict
                && let Some((_, relation)) = outcome.closest()
            {
                let size = Size::of(relation.worst);
                *report.largest_difference.entry(size).or_default() += 1;
            }
            if let Verdict::Rejected { reason } = verdict {
                let boards = report.rejections.entry(reason).or_default();
                *boards.entry(board.to_string()).or_default() += 1;
            }
            *match outcome.self_check {
                SelfCheck::Same => &mut report.native_against_event_driven.same,
                SelfCheck::Differs(_) => &mut report.native_against_event_driven.differ,
                SelfCheck::Unchecked => &mut report.native_against_event_driven.unchecked,
            } += 1;
            for (name, run) in &outcome.references {
                let count = report.references.entry(name.clone()).or_default();
                *match run {
                    Run::Played { .. } => &mut count.played,
                    Run::Failed { .. } => &mut count.worker_failed,
                    Run::Stopped { stop, .. } => match stop {
                        Stop::Rejected { .. } => &mut count.refused,
                        Stop::Fault { .. } => &mut count.stopped,
                    },
                } += 1;
                let moments = outcome.against.get(name);
                let same = moments.is_some_and(|moments| Relation::of(moments).matches());
                count.matched += u32::from(same);
                let played = matches!(run, Run::Played { .. });
                count.other_rate += u32::from(played && !outcome.comparable(name));
                let shift = outcome.start_shift.get(name);
                count.shifted += u32::from(shift.is_some_and(|&shift| shift != 0));
            }
        }
        report.order.sort_unstable();
        report.order.dedup();
        report
    }

    /// Markdown tables with counts only.
    pub fn tables(&self) -> String {
        let mut text = String::new();
        row(&mut text, "Board", &Counts::COLUMNS);
        rule(&mut text, Counts::COLUMNS.len());
        for board in &self.order {
            let name = board.to_string();
            row(&mut text, &name, &self.boards[&name].cells());
        }
        row(&mut text, "All", &self.total.cells());
        if !self.references.is_empty() {
            text.push('\n');
            let columns = [
                "Played",
                "Refused",
                "Stopped",
                "Worker failed",
                "Lemurs matches",
                "Starts on another frame",
                "Other video rate",
            ];
            row(&mut text, "Reference", &columns);
            rule(&mut text, columns.len());
            for (name, n) in &self.references {
                let cells = [
                    n.played,
                    n.refused,
                    n.stopped,
                    n.worker_failed,
                    n.matched,
                    n.shifted,
                    n.other_rate,
                ];
                row(&mut text, name, &cells);
            }
        }
        let named =
            |board: &Board| Some((board.to_string(), self.consoles.get(&board.to_string())?));
        let consoles: Vec<_> = (self.order.iter().filter_map(named))
            .filter(|(_, consoles)| consoles.matters())
            .collect();
        if !consoles.is_empty() {
            text.push('\n');
            row(&mut text, "Console that matters", &Consoles::COLUMNS);
            rule(&mut text, Consoles::COLUMNS.len());
            for (name, consoles) in consoles {
                row(&mut text, &name, &consoles.cells());
            }
        }
        if !self.rejections.is_empty() {
            text.push('\n');
            row(&mut text, "Reason to reject", &["Images", "Boards"]);
            rule(&mut text, 2);
            let mut reasons: Vec<_> = (self.rejections.iter())
                .map(|(reason, boards)| (boards.values().sum::<u32>(), reason, boards))
                .collect();
            reasons.sort_by_key(|(images, ..)| std::cmp::Reverse(*images));
            for (images, reason, boards) in reasons {
                let boards = match boards.len() {
                    1..=8 => boards.keys().cloned().collect::<Vec<_>>().join(", "),
                    n => format!("{n} boards"),
                };
                row(&mut text, reason, &[images.to_string(), boards]);
            }
        }
        if !self.largest_difference.is_empty() {
            text.push('\n');
            row(&mut text, "Largest difference without a match", &["Images"]);
            rule(&mut text, 1);
            for (size, images) in &self.largest_difference {
                row(&mut text, size.text(), &[images]);
            }
        }
        if !self.phases.is_empty() {
            text.push('\n');
            row(&mut text, "Phase that matches", &["Images"]);
            rule(&mut text, 1);
            for (phase, images) in &self.phases {
                row(&mut text, phase, &[images]);
            }
        }
        text.push('\n');
        row(&mut text, "Judged by build", &["Images", "Matches"]);
        rule(&mut text, 2);
        for (name, build) in &self.builds {
            row(&mut text, name, &[build.images, build.matches]);
        }
        let engines = self.native_against_event_driven;
        let _ = write!(
            text,
            "\nNative and event-driven agree on {} images, differ on {} and lack a run on {}.\n",
            engines.same, engines.differ, engines.unchecked
        );
        text
    }
}

fn row(text: &mut String, name: &str, cells: &[impl std::fmt::Display]) {
    let _ = write!(text, "| {name} |");
    for cell in cells {
        let _ = write!(text, " {cell} |");
    }
    text.push('\n');
}

fn rule(text: &mut String, columns: usize) {
    text.push_str("| --- |");
    text.push_str(&" ---: |".repeat(columns));
    text.push('\n');
}

/// One image that plays or matches on one kind of console only.
#[derive(Debug, Serialize)]
pub struct ConsoleCase {
    pub board: String,
    pub need: Need,
    /// The console that Lemurs chose.
    pub startup: Option<String>,
    pub sha256: String,
    pub file: String,
}

/// Every image for which the console matters, by board.
pub fn console_cases(outcomes: &[Outcome]) -> Vec<ConsoleCase> {
    let case = |outcome: &Outcome| {
        let need = outcome.need()?;
        let matters = !matches!(need, Need::Either | Need::Neither);
        matters.then(|| ConsoleCase {
            board: outcome.header.board.to_string(),
            need,
            startup: outcome.startup.clone(),
            sha256: outcome.sha256.clone(),
            file: outcome.file.clone(),
        })
    };
    let mut ordered: Vec<_> = outcomes.iter().collect();
    ordered.sort_by_key(|outcome| outcome.header.board);
    ordered.into_iter().filter_map(case).collect()
}

/// One image in the private list.
#[derive(Debug, Serialize)]
pub struct Lead {
    pub sha256: String,
    pub file: String,
    pub board: String,
    #[serde(flatten)]
    pub verdict: Verdict,
    pub build: String,
    /// First frame where two references agree against Lemurs.
    pub first_outvoted: Option<u32>,
    pub evidence: Option<Evidence>,
    pub against: BTreeMap<String, Relation>,
    pub among: BTreeMap<String, Relation>,
    pub self_check: SelfCheck,
}

/// Every image that is neither a match nor rejected, or whose two Lemurs
/// engines differ. Engine suspects come first, the earliest frame on top.
pub fn leads(outcomes: &[Outcome]) -> Vec<Lead> {
    let lead = |outcome: &Outcome| Lead {
        sha256: outcome.sha256.clone(),
        file: outcome.file.clone(),
        board: outcome.header.board.to_string(),
        verdict: outcome.verdict(),
        build: outcome.build.clone(),
        first_outvoted: outcome.first_outvoted(),
        evidence: outcome.evidence.clone(),
        against: (outcome.against.iter())
            .map(|(name, moments)| (name.clone(), Relation::of(moments)))
            .collect(),
        among: (outcome.among.iter())
            .map(|pair| (pair.names.join("/"), Relation::of(&pair.moments)))
            .collect(),
        self_check: outcome.self_check.clone(),
    };
    let suspicious = |lead: &Lead| {
        let quiet = matches!(
            lead.verdict,
            Verdict::Matches { .. } | Verdict::Rejected { .. }
        );
        !quiet || matches!(lead.self_check, SelfCheck::Differs(_))
    };
    let mut leads: Vec<_> = outcomes.iter().map(lead).filter(suspicious).collect();
    let rank = |lead: &Lead| match lead.verdict {
        _ if matches!(lead.self_check, SelfCheck::Differs(_)) => 0,
        Verdict::Failed { .. } | Verdict::Fault { .. } => 1,
        Verdict::Blank => 2,
        Verdict::Differs { .. } | Verdict::Similar { .. } => 3,
        Verdict::MatchesInPhase { .. }
        | Verdict::MatchesWithPads { .. }
        | Verdict::JamsAlike { .. } => 5,
        _ => 4,
    };
    leads.sort_by_key(|lead| (rank(lead), lead.first_outvoted.unwrap_or(u32::MAX)));
    leads
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::{cart, header::Header};

    fn outcome(native: Run) -> Outcome {
        Outcome {
            build: "0b1d".into(),
            sha256: "5ec7e7".into(),
            file: "Private Title.nes".into(),
            header: Header::parse(&cart::markers()).unwrap(),
            startup: None,
            native: native.clone(),
            event_driven: native,
            other: None,
            phases: Vec::new(),
            pads: None,
            evidence: None,
            self_check: SelfCheck::Same,
            references: BTreeMap::new(),
            start_shift: BTreeMap::new(),
            against: BTreeMap::new(),
            among: Vec::new(),
            milliseconds: 1,
        }
    }

    #[test]
    fn the_public_report_counts_images_and_names_none() {
        let refused = outcome(Run::Stopped {
            frames: 0,
            ntsc: true,
            stop: Stop::Rejected {
                reason: "unsupported mapper 5.0".into(),
            },
        });
        let jam = outcome(Run::Stopped {
            frames: 9,
            ntsc: true,
            stop: Stop::Fault {
                frame: 9,
                pc: Some(0x8000),
                reason: "CPU jam".into(),
            },
        });
        let outcomes = [refused, jam];
        let report = Report::of(&outcomes);
        assert_eq!((report.total.images, report.total.rejected), (2, 1));
        assert_eq!(report.boards["0.0"].fault, 1);
        assert_eq!(report.total.cells()[1..].iter().sum::<u32>(), 2);
        let public = report.tables() + &serde_json::to_string(&report).unwrap();
        assert!(public.contains("unsupported mapper 5.0"));
        assert!(!public.contains("Private") && !public.contains("5ec7e7"));
        let leads = leads(&outcomes);
        assert_eq!(leads.len(), 1);
        assert_eq!(leads[0].file, "Private Title.nes");
    }
}
