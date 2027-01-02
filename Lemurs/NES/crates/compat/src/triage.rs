//! Put the images without a match into a few groups, so that a person reads
//! the likeliest engine faults first and each cause once.
use crate::{
    evidence::{Memory, Strength},
    header::Board,
    kind::Kind,
    outcome::Outcome,
    verdict::Verdict,
};
use serde::Serialize;
use std::{cmp::Reverse, collections::BTreeMap, fmt::Write};

/// Where work RAM stands when the picture first differs.
#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord, Serialize)]
#[serde(rename_all = "snake_case")]
pub enum Ram {
    Same,
    Differs,
    Unclear,
}

impl Ram {
    fn of(memory: Memory) -> Self {
        match memory {
            Memory::Same => Self::Same,
            Memory::DiffersFrom(_) => Self::Differs,
            Memory::Unclear => Self::Unclear,
        }
    }

    fn text(self) -> &'static str {
        match self {
            Self::Same => "same",
            Self::Differs => "differs",
            Self::Unclear => "unclear",
        }
    }
}

/// What the members of a group share. References that agree make the board
/// worth a group of its own. Without them, the kind of difference is enough.
#[derive(Clone, Debug, PartialEq, Eq, PartialOrd, Ord, Serialize)]
pub struct Key {
    pub strength: Strength,
    pub board: Option<Board>,
    pub kind: Kind,
    pub ram: Ram,
}

#[derive(Clone, Debug, Serialize)]
pub struct Member {
    pub sha256: String,
    pub file: String,
    pub board: String,
    /// The first moment behind the strength, or the first difference.
    pub first: Option<u32>,
    /// How many moments support it.
    pub moments: usize,
    pub references: Vec<String>,
    /// The first script frame with lasting differences in work RAM.
    pub ram_from: Option<u32>,
}

#[derive(Debug, Serialize)]
pub struct Group {
    #[serde(flatten)]
    pub key: Key,
    /// The member with the most support first.
    pub members: Vec<Member>,
}

/// Group every image that matches in no run and has something to compare.
/// An image that only the other console matches has a known cause.
pub fn groups(outcomes: &[Outcome]) -> Vec<Group> {
    let mut groups: BTreeMap<Key, Vec<Member>> = BTreeMap::new();
    for outcome in outcomes {
        let Some(evidence) = &outcome.evidence else {
            continue;
        };
        if matches!(outcome.verdict(), Verdict::Loads) || outcome.any_matches() {
            continue;
        }
        let agreed = evidence.strength <= Strength::Medium;
        let key = Key {
            strength: evidence.strength,
            board: agreed.then_some(outcome.header.board),
            kind: evidence.kind,
            ram: Ram::of(evidence.memory),
        };
        groups.entry(key).or_default().push(Member {
            sha256: outcome.sha256.clone(),
            file: outcome.file.clone(),
            board: outcome.header.board.to_string(),
            first: evidence.moments.first().copied(),
            moments: evidence.moments.len(),
            references: evidence.references.clone(),
            ram_from: match evidence.memory {
                Memory::DiffersFrom(frame) => Some(frame),
                _ => None,
            },
        });
    }
    let mut groups: Vec<_> = (groups.into_iter())
        .map(|(key, mut members)| {
            members.sort_by_key(|member| (Reverse(member.moments), member.first));
            Group { key, members }
        })
        .collect();
    // Many moments in one image weigh more than one moment in many images.
    groups.sort_by_key(|group| {
        let best = &group.members[0];
        let size = Reverse(group.members.len());
        (group.key.strength, Reverse(best.moments), size, best.first)
    });
    groups
}

/// A Markdown table of the first groups and a count of the others.
pub fn table(groups: &[Group], top: usize) -> String {
    let mut text = String::from(
        "| Evidence | Board | Difference | Work RAM | Images | Moments | First frame | Example |\n\
         | --- | --- | --- | --- | ---: | ---: | ---: | --- |\n",
    );
    for Group { key, members } in groups.iter().take(top) {
        let best = &members[0];
        let board = match key.board {
            Some(board) => board.to_string(),
            None => {
                let mut boards: Vec<_> = members.iter().map(|member| &member.board).collect();
                boards.sort_unstable();
                boards.dedup();
                match boards.len() {
                    1 => boards[0].clone(),
                    n => format!("{n} boards"),
                }
            }
        };
        let strength = match key.strength {
            Strength::Strong => "strong",
            Strength::Medium => "medium",
            Strength::Unsteady => "unsteady",
            Strength::Open => "open",
        };
        let first = best.first.map_or("-".into(), |frame| frame.to_string());
        let _ = writeln!(
            text,
            "| {strength} | {board} | {} | {} | {} | {} | {first} | {} |",
            key.kind,
            key.ram.text(),
            members.len(),
            best.moments,
            &best.sha256[..best.sha256.len().min(10)],
        );
    }
    let rest = groups.iter().skip(top);
    let (count, images) = rest.fold((0, 0), |(count, images), group| {
        (count + 1, images + group.members.len())
    });
    if count != 0 {
        let _ = writeln!(text, "\n{count} more groups hold {images} images.");
    }
    text
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::{cart, evidence::Evidence, header::Header, outcome::Run, outcome::SelfCheck};

    fn outcome(digest: &str, mapper: u16, evidence: Option<Evidence>) -> Outcome {
        let mut header = Header::parse(&cart::markers()).unwrap();
        header.board.mapper = mapper;
        let played = Run::Played {
            frames: 900,
            ntsc: true,
            blank: false,
        };
        Outcome {
            build: String::new(),
            sha256: digest.into(),
            file: "Private Title.nes".into(),
            header,
            startup: None,
            native: played.clone(),
            event_driven: played.clone(),
            other: None,
            phases: Vec::new(),
            pads: None,
            evidence,
            self_check: SelfCheck::Same,
            references: [("a".to_string(), played)].into(),
            start_shift: BTreeMap::new(),
            against: BTreeMap::new(),
            among: Vec::new(),
            milliseconds: 0,
        }
    }

    fn evidence(strength: Strength, moments: &[u32], kind: Kind) -> Option<Evidence> {
        Some(Evidence {
            strength,
            moments: moments.into(),
            references: vec!["a".into()],
            kind,
            memory: Memory::DiffersFrom(3),
        })
    }

    #[test]
    fn strong_groups_keep_their_board_and_open_ones_share_a_row() {
        let outcomes = [
            outcome("open-1", 1, evidence(Strength::Open, &[], Kind::Part)),
            outcome("open-2", 2, evidence(Strength::Open, &[], Kind::Part)),
            outcome("late", 5, evidence(Strength::Strong, &[700], Kind::Part)),
            outcome(
                "early",
                4,
                evidence(Strength::Strong, &[20, 50], Kind::Part),
            ),
            outcome("early-2", 4, evidence(Strength::Strong, &[80], Kind::Part)),
            outcome("matched", 4, None),
        ];
        let groups = groups(&outcomes);
        let sizes: Vec<_> = groups.iter().map(|group| group.members.len()).collect();
        assert_eq!(sizes, [2, 1, 2]);
        assert_eq!(groups[0].members[0].sha256, "early");
        assert_eq!(groups[0].members[0].ram_from, Some(3));
        let text = table(&groups, 2);
        assert!(
            text.contains("| strong | 4.0 | part of the picture | differs | 2 | 2 | 20 | early |")
        );
        assert!(text.contains("1 more groups hold 2 images."));
        assert!(!text.contains("Private"));
        assert!(table(&groups, 9).contains("| open | 2 boards |"));
    }
}
