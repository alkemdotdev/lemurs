//! Weigh the evidence that a missing match is a fault of the engine.
//!
//! References that agree can still agree by luck on a game that feeds idle
//! time into its random numbers. So each one also plays with other work RAM
//! and with the script one frame later. A picture that it shows in all three
//! runs is steady. A fault is likely where the references agree on a steady
//! picture and Lemurs shows it on neither console and in none of its phases.
use crate::{
    calibration::Calibration,
    compare::{Moment, SEARCH},
    kind::Kind,
    recording::{Recording, plain},
    schedule::MOMENTS,
};
use serde::{Deserialize, Serialize};

/// Frames in a row that work RAM must differ. Emulators cut frames at
/// slightly different cycles.
const HOLD: i64 = 8;

/// How sure the references are about the moments that Lemurs misses.
#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum Strength {
    /// Three references or more show one steady picture.
    Strong,
    /// Two references show one steady picture.
    Medium,
    /// References agree, but the picture changes with their settings.
    Unsteady,
    /// No two references agree where Lemurs differs.
    Open,
}

/// Work RAM next to the pictures.
#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum Memory {
    /// Work RAM still agrees when the picture first differs. Look at drawing.
    Same,
    /// It differs from this script frame on. Look at the program's path.
    DiffersFrom(u32),
    /// The references do not agree on it.
    Unclear,
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
pub struct Evidence {
    pub strength: Strength,
    /// Moments that support this strength.
    pub moments: Vec<u32>,
    /// The references behind the first of them.
    pub references: Vec<String>,
    pub kind: Kind,
    pub memory: Memory,
}

/// A reference with its first recording and how it did in other settings.
pub struct Witness<'a> {
    pub name: &'a str,
    pub recording: &'a Recording,
    pub colors: &'a Calibration,
    /// For each moment, whether every setting shows the same picture.
    pub steady: Vec<bool>,
}

/// Everything that Lemurs tried.
pub struct Case<'a> {
    pub native: &'a Recording,
    pub witnesses: &'a [Witness<'a>],
    /// Each run of Lemurs against each witness, in the order of witnesses.
    pub tries: &'a [Vec<Vec<Moment>>],
    /// Every two witnesses, by position.
    pub pairs: &'a [(usize, usize, Vec<Moment>)],
}

fn exact(moments: &[Moment], i: usize) -> bool {
    moments[i].best.is_some_and(|best| best.exact)
}

impl Case<'_> {
    /// The largest group of witnesses that show one picture at a moment that
    /// no run of Lemurs shows next to any of them. Nobody speaks against
    /// Lemurs where another witness shows its picture. A screen of one color
    /// says nothing either.
    fn against_lemurs(&self, i: usize) -> Vec<usize> {
        let same = |a: usize, b: usize| {
            (self.pairs.iter()).any(|(x, y, moments)| (*x, *y) == (a, b) && exact(moments, i))
        };
        let missed = |witness: usize| !self.tries.iter().any(|run| exact(&run[witness], i));
        let count = self.witnesses.len();
        if !(0..count).all(missed) {
            return Vec::new();
        }
        let drawn = |witness: usize| {
            let picture = self.witnesses[witness]
                .recording
                .picture(i64::from(MOMENTS[i]));
            picture.is_some_and(|picture| !plain(picture))
        };
        let group = |first: usize| -> Vec<usize> {
            let rest = (first + 1..count).filter(|&other| same(first, other));
            std::iter::once(first).chain(rest).collect()
        };
        (0..count)
            .map(group)
            .filter(|group| group.len() > 1 && drawn(group[0]))
            .max_by_key(Vec::len)
            .unwrap_or_default()
    }

    pub fn weigh(&self) -> Evidence {
        let judge = |i: usize| {
            let group = self.against_lemurs(i);
            let steady = group
                .iter()
                .all(|&witness| self.witnesses[witness].steady[i]);
            let strength = match (group.len(), steady) {
                (0, _) => Strength::Open,
                (_, false) => Strength::Unsteady,
                (2, true) => Strength::Medium,
                _ => Strength::Strong,
            };
            (strength, i, group)
        };
        let judged: Vec<_> = (0..MOMENTS.len()).map(judge).collect();
        let strength = judged.iter().map(|(strength, ..)| *strength).min();
        let strength = strength.unwrap_or(Strength::Open);
        let support: Vec<_> = (judged.iter().filter(|(found, ..)| *found == strength)).collect();
        // Without a verdict of the references, look where the closest one differs.
        let (first, group) = match support.first() {
            Some((_, i, group)) if strength != Strength::Open => (*i, group.clone()),
            _ => self.first_difference(),
        };
        let names = group
            .iter()
            .map(|&witness| self.witnesses[witness].name.into());
        Evidence {
            strength,
            moments: match strength {
                Strength::Open => Vec::new(),
                _ => support.iter().map(|(_, i, _)| MOMENTS[*i]).collect(),
            },
            references: names.collect(),
            kind: self.kind(first, group.first().copied()),
            memory: self.memory(first, &group),
        }
    }

    /// The first moment that the closest witness does not share.
    fn first_difference(&self) -> (usize, Vec<usize>) {
        let Some(usual) = self.tries.first() else {
            return (0, Vec::new());
        };
        let count = |witness: &usize| {
            (0..MOMENTS.len())
                .filter(|&i| exact(&usual[*witness], i))
                .count()
        };
        let Some(closest) = (0..self.witnesses.len()).max_by_key(count) else {
            return (0, Vec::new());
        };
        let differs = (0..MOMENTS.len()).find(|&i| !exact(&usual[closest], i));
        (differs.unwrap_or(0), vec![closest])
    }

    fn kind(&self, i: usize, witness: Option<usize>) -> Kind {
        let frame = i64::from(MOMENTS[i]);
        if self.native.meta.stop.is_some() && self.native.color_digest(frame).is_none() {
            return Kind::Stopped;
        }
        if self.native.blank() {
            return Kind::Blank;
        }
        let Some(other) = witness.map(|witness| self.witnesses[witness].recording) else {
            return Kind::Whole;
        };
        let Some(ours) = self.native.picture(frame) else {
            return Kind::Stopped;
        };
        // Two flat pictures in a row prove nothing about the speed.
        let key = self.native.color_digest(frame);
        let elsewhere = (0..i64::from(other.frames()))
            .filter(|at| at.abs_diff(frame) > u64::from(SEARCH))
            .any(|at| other.color_digest(at) == key);
        if elsewhere && !plain(ours) {
            return Kind::Clock;
        }
        // Compare with the closest picture around the moment.
        let best = witness.and_then(|witness| self.tries[0][witness][i].best);
        let offset = best.map_or(0, |best| i64::from(best.offset));
        other
            .picture(frame + offset)
            .map_or(Kind::Stopped, |theirs| Kind::of(ours, theirs))
    }

    fn memory(&self, i: usize, group: &[usize]) -> Memory {
        let Some((&first, rest)) = group.split_first() else {
            return Memory::Unclear;
        };
        let first = self.witnesses[first].recording;
        let differs = |frame: i64| {
            let theirs = first.ram_digest(frame);
            let agreed = (rest.iter())
                .all(|&other| self.witnesses[other].recording.ram_digest(frame) == theirs);
            theirs.is_some() && agreed && self.native.ram_digest(frame) != theirs
        };
        let at = i64::from(MOMENTS[i]);
        let lasting = (0..=at).find(|&frame| (frame..frame + HOLD).all(differs));
        if let Some(frame) = lasting {
            return Memory::DiffersFrom(frame as u32);
        }
        let same = |frame: i64| {
            first.ram_digest(frame).is_some()
                && first.ram_digest(frame) == self.native.ram_digest(frame)
        };
        if (at - HOLD..=at).any(same) {
            Memory::Same
        } else {
            Memory::Unclear
        }
    }
}

/// For each moment, whether all these comparisons found the same picture.
pub fn steady(settings: &[Vec<Moment>]) -> Vec<bool> {
    (0..MOMENTS.len())
        .map(|i| settings.iter().all(|moments| exact(moments, i)))
        .collect()
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::{
        compare::moments,
        recording::{Meta, digest},
    };
    use lemurs_nes_accelerator::AREA;
    use std::collections::HashMap;

    /// A game that fills more of the screen each frame. From a script frame
    /// on it can take another path, with other pictures and other work RAM.
    fn game(path: u8, from: u32, same_ram: bool) -> Recording {
        let mut recording = Recording {
            meta: Meta {
                ntsc: true,
                ..Meta::default()
            },
            pictures: HashMap::new(),
        };
        for frame in 0..900u32 {
            let path = if frame < from { 0 } else { path };
            let mut picture = vec![0x0f; AREA];
            picture[..frame as usize * 60 + 300].fill(0x21 + path);
            picture[AREA - 300..].fill(0x30);
            let key = digest(&[&picture]);
            recording.meta.colors.push(key);
            recording.meta.emphasis.push(0);
            let ram = u64::from(frame) * 10 + u64::from(if same_ram { 0 } else { path });
            recording.meta.ram.push(ram);
            recording.pictures.insert(key, picture);
        }
        recording
    }

    fn weigh(tries: &[&Recording], references: &[&Recording], steady: bool) -> Evidence {
        let raw = Calibration::default();
        let compare = |a: &Recording, b: &Recording| moments((a, &raw), (b, &raw), &MOMENTS);
        let names = ["a", "b", "c"];
        let witnesses: Vec<_> = (references.iter().zip(names))
            .map(|(&recording, name)| Witness {
                name,
                recording,
                colors: &raw,
                steady: vec![steady; MOMENTS.len()],
            })
            .collect();
        let tries: Vec<Vec<_>> = (tries.iter())
            .map(|ours| {
                references
                    .iter()
                    .map(|other| compare(ours, other))
                    .collect()
            })
            .collect();
        let mut pairs = Vec::new();
        for i in 0..references.len() {
            for j in i + 1..references.len() {
                pairs.push((i, j, compare(references[i], references[j])));
            }
        }
        Case {
            native: &game(1, 400, false),
            witnesses: &witnesses,
            tries: &tries,
            pairs: &pairs,
        }
        .weigh()
    }

    #[test]
    fn three_steady_references_against_every_run_are_strong() {
        let (ours, theirs) = (game(1, 400, false), game(2, 400, false));
        let found = weigh(&[&ours, &ours], &[&theirs; 3], true);
        assert_eq!(found.strength, Strength::Strong);
        assert_eq!((found.moments[0], found.references.len()), (420, 3));
        assert_eq!(found.moments.len(), 9);
        assert_eq!(found.memory, Memory::DiffersFrom(400));
        assert_eq!(found.kind, Kind::Recolored);
    }

    #[test]
    fn one_phase_that_shows_the_picture_clears_the_moment() {
        let (ours, theirs) = (game(1, 400, false), game(2, 400, false));
        // Another phase follows the references until frame 600.
        let phase = game(1, 600, false);
        let other = game(2, 400, false);
        let found = weigh(&[&ours, &phase], &[&theirs; 3], true);
        assert_eq!(found.strength, Strength::Strong);
        let found = weigh(&[&ours, &other], &[&theirs; 3], true);
        assert_eq!(found.strength, Strength::Open);
    }

    #[test]
    fn fewer_or_unsteady_references_say_less() {
        let ours = game(1, 400, false);
        let (one, two) = (game(2, 400, false), game(3, 400, false));
        let pair = weigh(&[&ours], &[&one, &one, &two], true);
        assert_eq!(pair.strength, Strength::Medium);
        assert_eq!(pair.references, ["a", "b"]);
        let shaky = weigh(&[&ours], &[&one; 3], false);
        assert_eq!(shaky.strength, Strength::Unsteady);
        // The third one shows what Lemurs shows, so the vote is open.
        let sided = weigh(&[&ours], &[&one, &one, &ours], true);
        assert_eq!(sided.strength, Strength::Open);
        let split = weigh(&[&ours], &[&one, &two], true);
        assert_eq!(split.strength, Strength::Open);
        assert!(split.moments.is_empty());
        assert_eq!(split.memory, Memory::DiffersFrom(400));
    }

    #[test]
    fn equal_work_ram_points_at_drawing() {
        let raw = Calibration::default();
        let (ours, theirs) = (game(1, 400, true), game(2, 400, true));
        let run = moments((&ours, &raw), (&theirs, &raw), &MOMENTS);
        let same = moments((&theirs, &raw), (&theirs, &raw), &MOMENTS);
        let witness = |name| Witness {
            name,
            recording: &theirs,
            colors: &raw,
            steady: steady(std::slice::from_ref(&same)),
        };
        let case = Case {
            native: &ours,
            witnesses: &[witness("a"), witness("b")],
            tries: &[vec![run.clone(), run]],
            pairs: &[(0, 1, same.clone())],
        };
        assert_eq!(case.weigh().memory, Memory::Same);
    }
}
