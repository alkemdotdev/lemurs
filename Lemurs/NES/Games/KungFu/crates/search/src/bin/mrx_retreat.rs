//! Bound a second hit on Mr. X after the first jump kick in the two-frame turn run.
//! This is an exact enumeration of relaxed movement budgets, not all NES states.
//! It assumes an active boss ahead, current distances, normal timers and turns,
//! and no pushes toward the stairs that exceed ordinary walking progress.
#![forbid(unsafe_code)]

const HIT: usize = 12_907;
const BACK: usize = HIT + 8; // $D2F8, then seven fast timer decrements at $D482.
const TARGET: usize = 13_122; // Beat the recorded stairs by at least one frame.
const STEP: usize = 288; // 1 + 32/256 px.
const EXIT: usize = 79; // A step attempts x <= 79 before clamping to 80.
const START_X: usize = 254; // Mr. X after the first 9 px retreat.
const START_FRAC: usize = 64;

// $D426 stores 4 *after* the timer update. At BACK the phase is 8, so
// the next decrement is 9 frames later, then one every 11 frames.
fn fourth_tick(reset: usize) -> usize {
    let first = BACK + 9;
    first + 11 * ((reset + 11 - first) / 11) + 33
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, PartialOrd, Ord)]
struct Bound {
    stairs: usize,
    next_hit: usize,
    guards: usize,
    jumps: usize,
    boss_floor: usize,
}

// $D42A subtracts 9 px only at the end of a reaction. A block takes at
// least 1+13 updates ($D3E7, $D475), a jump at least 1+20+1 ($D445).
// Grant a retreat walk on *every* remaining update, even when Mr. X
// actually waits or approaches. This bounds all earlier positions too.
fn boss_floor(elapsed: usize, guards: usize, jumps: usize) -> usize {
    let walks = elapsed - 14 * guards - 22 * jumps;
    START_X - 9 * (guards + jumps) - (START_FRAC + 85 * walks) / 256
}

fn enumerate() -> Result<(Bound, usize, usize), String> {
    let mut best = None;
    let mut max_gap = 0;
    let mut cases = 0;
    for row in BACK..TARGET {
        // If the boss wait has not already been cleared, this bounds the
        // distance *before* a first clear at $D357. Holding the deadline
        // means even a perfect suffix must have enough walking time left.
        let max_x = EXIT + (STEP * (TARGET - row)).div_ceil(256);
        let age = row - BACK;
        for guards in 0..=age / 14 {
            for jumps in 0..=(age - 14 * guards) / 22 {
                let x = boss_floor(age, guards, jumps);
                max_gap = max_gap.max(max_x.saturating_sub(x));
                let next_hit = row + 1;
                // $881D alternates player turns. $D426 restarts the wait
                // after each block. Grant every guard as early as possible.
                if next_hit.is_multiple_of(2) || next_hit < fourth_tick(BACK + 14 * guards) {
                    continue;
                }
                // The movement check on the hit row sees the *previous*
                // boss position. A permitted step starts at least 19 px
                // away, with fraction at most 255, and moves at most STEP.
                // After that step, remove the boss and even skip landing.
                let distance = (x + 19 - EXIT) * 256 - 255 - STEP;
                let b = Bound {
                    stairs: next_hit + distance.div_ceil(STEP),
                    next_hit,
                    guards,
                    jumps,
                    boss_floor: x,
                };
                cases += 1;
                best = Some(best.map_or(b, |prev: Bound| prev.min(b)));
            }
        }
    }
    if max_gap >= 65 {
        return Err(format!("possible 65 px reset, upper bound {max_gap} px"));
    }
    Ok((best.ok_or("no attack budgets checked")?, cases, max_gap))
}

// A first overlap at $C26A raises the alert. In walking phases at a
// gap <=32 px, $D33A responds before the next hit check. At >=33 px
// neither actor can close the gap to 29 px in one ordinary update
// (Thomas <=2 px, Mr. X <=1 px). Phases 5–7 are immune at $C265 and
// clear the alert on exit. See Route/Retreat.md for the assumptions.
fn run() -> Result<(), String> {
    if std::env::args_os().len() != 1 {
        return Err("usage: mrx_retreat".into());
    }
    let (b, n, gap) = enumerate()?;
    println!("{n} relaxed attack budgets, maximum gap {gap} px for a possible improvement");
    println!(
        "Stairs no earlier than frame {}, visible exit no earlier than frame {} under the ordinary assumptions",
        b.stairs,
        b.stairs + 2
    );
    println!(
        "First minimizing budget on frame {} with block count {}, jump count {}, boss x >= {} px",
        b.next_hit, b.guards, b.jumps, b.boss_floor
    );
    Ok(())
}

fn main() {
    if let Err(e) = run() {
        eprintln!("{e}");
        std::process::exit(1)
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn tick_after_reset() {
        assert_eq!(fourth_tick(BACK), 12957);
        assert_eq!(fourth_tick(12923), 12957);
        assert_eq!(fourth_tick(12924), 12968);
        assert_eq!(fourth_tick(12929), 12968);
    }

    #[test]
    fn projected_boss_motion() {
        assert_eq!(boss_floor(0, 0, 0), 254);
        assert_eq!(boss_floor(2, 0, 0), 254);
        assert_eq!(boss_floor(3, 0, 0), 253);
        assert_eq!(boss_floor(14, 1, 0), 245);
        assert_eq!(boss_floor(22, 0, 1), 245);
    }

    #[test]
    fn ordinary_bound() {
        let (b, cases, gap) = enumerate().unwrap();
        assert_eq!(cases, 2666);
        assert_eq!(gap, 58);
        assert_eq!(
            b,
            Bound {
                stairs: 13115,
                next_hit: 12957,
                guards: 0,
                jumps: 1,
                boss_floor: 239
            }
        );
    }
}
