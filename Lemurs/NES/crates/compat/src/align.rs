//! Some games start one frame later on one emulator than on another. Their
//! first loop polls PPUSTATUS, and a read on the very cycle that raises the
//! vertical blank flag misses it. Which read hits depends on the phase
//! between the chips at power on. The same script would then press Start at
//! another point of the game, so measure the shift and move the script.
use crate::recording::Recording;
use std::ops::Range;

/// Compare work RAM on these script frames, all before the first input.
const FRAMES: Range<i64> = 20..110;
/// The largest shift to look for. It never exceeds the lead of an engine.
pub const REACH: i32 = 3;
/// A shift must explain this many more frames than no shift does.
const MARGIN: usize = 5;

/// How many frames later the game runs in `a` than in `b`. Zero when the work
/// RAM never agrees well enough to tell.
pub fn start_shift(a: &Recording, b: &Recording) -> i32 {
    let equal = |shift: i32| {
        let same = |&frame: &i64| {
            let ours = a.ram_digest(frame + i64::from(shift));
            ours.is_some() && ours == b.ram_digest(frame)
        };
        FRAMES.filter(same).count()
    };
    let still = equal(0);
    let shifts = (1..=REACH).flat_map(|n| [n, -n]);
    let best = shifts.map(|shift| (equal(shift), shift)).reduce(|a, b| {
        // Keep the smaller shift on a tie. It comes first.
        if b.0 > a.0 { b } else { a }
    });
    best.filter(|(count, _)| *count >= still + MARGIN)
        .map_or(0, |(_, shift)| shift)
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::recording::Meta;

    fn recording(lead: u32, ram: impl Fn(u32) -> u64) -> Recording {
        Recording {
            meta: Meta {
                lead,
                ram: (0..lead + 200).map(ram).collect(),
                ..Meta::default()
            },
            ..Recording::default()
        }
    }

    #[test]
    fn a_missed_vertical_blank_shows_up_as_a_shift() {
        let a = recording(3, |step| u64::from(step.saturating_sub(5)));
        let b = recording(4, |step| u64::from(step.saturating_sub(4)));
        assert_eq!(start_shift(&a, &b), 2);
        assert_eq!(start_shift(&b, &a), -2);
        assert_eq!(start_shift(&a, &a), 0);
    }

    #[test]
    fn idle_or_unrelated_games_stay_in_place() {
        let idle = recording(3, |_| 7);
        assert_eq!(start_shift(&idle, &idle), 0);
        let other = recording(3, |step| 1000 + u64::from(step));
        assert_eq!(start_shift(&idle, &other), 0);
        let short = Recording::default();
        assert_eq!(start_shift(&idle, &short), 0);
    }
}
