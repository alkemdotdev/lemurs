//! Horizontal motion in one-player Game A. The walk precedes input dispatch
//! ($87D2, $87DD). See Physics/{Walk,Geometry,Camera}.lean and Decomp/Pixel.md.

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub struct Walker {
    pub x: u16,
    pub fraction: u8,
    pub right_stairs: bool,
}

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub struct Actor {
    pub x: u16,
    pub kind: u8,
}

impl Actor {
    /// Inclusive stopping distance in pixels. Zero ignores this kind.
    pub fn limit(self) -> u16 {
        match self.kind {
            2..=4 => 8,
            5 => 10,
            6 | 8 => 13,
            7 => 18,
            _ => 0,
        }
    }

    /// $A696. Use the true inclusive gap. The stored distance subtracts
    /// one, and a tie wraps its low byte to 255, so neither side blocks.
    fn blocks(self, x: u16, direction: u8) -> bool {
        let ahead = if direction == 1 {
            self.x > x
        } else {
            self.x < x
        };
        ahead && self.x.abs_diff(x) <= self.limit()
    }
}

impl Walker {
    pub fn limits(self) -> (u16, u16) {
        if self.right_stairs {
            (16, 1712)
        } else {
            (80, 1776)
        }
    }

    /// Physics.Camera.recover determines the entire camera from world X.
    fn scroll(self) -> u16 {
        let (left, right) = self.limits();
        self.x.saturating_sub(128).clamp(left - 16, right - 240)
    }

    fn screen_x(self) -> u8 {
        (self.x - self.scroll()) as u8
    }
}

/// One $A696 walk. Direction 0 waits, 1 walks right, 2 walks left.
/// Assume fresh distances and side flags for all six slots. The caller
/// updates enemies between calls. A true return flag means stair entry.
pub fn step(walker: Walker, actors: &[Actor; 6], direction: u8) -> Option<(Walker, bool)> {
    let (left, right) = walker.limits();
    if direction > 2
        || !(left..=right).contains(&walker.x)
        || actors.iter().any(|actor| actor.x >= 32768)
    {
        return None;
    }
    if direction == 0 || actors.iter().any(|actor| actor.blocks(walker.x, direction)) {
        return Some((walker, false));
    }
    let (fraction, carry) = walker.fraction.overflowing_add(32);
    let pixels = 1 + u16::from(carry);
    let attempted = if direction == 1 {
        walker.x + pixels
    } else {
        walker.x - pixels
    };
    let stairs = if walker.right_stairs {
        attempted > right
    } else {
        attempted < left
    };
    let x = attempted.clamp(left, right);
    Some((
        Walker {
            x,
            fraction,
            ..walker
        },
        stairs,
    ))
}

/// $A4C0. In a standing corridor without contact, jumps, attacks or locks,
/// a skipped input call preserves the walk saved for the following frame.
pub fn next_direction(pad: u8, previous: u8, dispatch: bool) -> u8 {
    if !dispatch {
        previous
    } else if pad & 128 != 0 {
        1
    } else if pad & 64 != 0 {
        2
    } else {
        0
    }
}

struct Motion {
    before: Walker,
    after: Walker,
    stairs: bool,
}

impl Motion {
    fn read(r: &[u8; 2048]) -> Option<Self> {
        if r[0x50] != 1
            || r[0x51] != 2
            || r[0x5f] >= 5
            || r[0x372] != r[0x5f] & 1
            || r[0x4a6] > 48
            || r[0x53] | r[0x55] | r[0xbe] | r[0x537] | r[0x366] | r[0x367] | r[0x388] != 0
        {
            return None;
        }
        let word = |lo: usize, hi: usize| u16::from_le_bytes([r[lo], r[hi]]);
        let before = Walker {
            x: word(0xd4, 0xe5),
            fraction: r[0x49e],
            right_stairs: r[0x372] == 1,
        };
        let actors = std::array::from_fn(|i| Actor {
            x: word(0xce + i, 0xdf + i),
            kind: r[0x87 + i],
        });
        let (after, stairs) = step(before, &actors, r[0x67])?;
        if before.scroll() != word(0x12, 0x65) || before.screen_x() != 128u8.wrapping_sub(r[0x64]) {
            return None;
        }
        Some(Self {
            before,
            after,
            stairs,
        })
    }

    fn displacement(&self) -> i8 {
        (self.before.scroll() as i16 - self.after.scroll() as i16) as i8
    }
}

/// Screen X, displacement for screen-relative objects and stair entry,
/// immediately after walking and before updating other actors.
pub fn projection(ram: &[u8; 2048]) -> Option<(u8, i8, bool)> {
    let motion = Motion::read(ram)?;
    Some((
        motion.after.screen_x(),
        motion.displacement(),
        motion.stairs,
    ))
}

/// A floor 1 or 3 knife, including a possible same-update release, can
/// displace Thomas by 4 px when fewer than 12 health points remain.
pub fn possible_lethal_knife(ram: &[u8; 2048]) -> bool {
    ram[0x4a6] < 12
        && matches!(ram[0x5f], 0 | 2)
        && (0..4).any(|i| {
            ram[0x3ec + i] != 0
                || (ram[0x87 + i] == 2 && ram[0x80 + i] != 0 && ram[0x4a0 + i] < 128)
        })
}

pub fn predict(ram: &[u8; 2048], pad: u8, mut emit: impl FnMut(usize, u8)) {
    let Some(motion) = Motion::read(ram) else {
        return;
    };
    let Motion {
        before,
        after,
        stairs,
    } = motion;
    let [lo, hi] = after.scroll().to_le_bytes();
    emit(0x12, lo);
    emit(0x65, hi);
    emit(0x66, motion.displacement() as u8);
    emit(0x49e, after.fraction);
    emit(0x51, 2 + u8::from(stairs));
    // $A7D9. An edge attempt at the entrance end with a cleared boss
    // flag sets the larger bonus. The flag starts at 2, becomes 1 in
    // the fight and clears on removal ($B24F). Reachability is open.
    let edge_attempt =
        before.fraction != after.fraction && (before.screen_x() != 128 || after.screen_x() != 128);
    let away = (before.scroll() >> 10) as u8 != ram[0x372];
    emit(
        0x3b2,
        if edge_attempt && away && ram[0x7e] == 0 {
            1
        } else {
            ram[0x3b2]
        },
    );

    // A lethal knife can change X and clear the offset after the walk.
    // Give those predictions to the knife contact model, even on stairs.
    let time_left = ram[0x390..0x394].iter().any(|&digit| digit != 0);
    // Near other hazards the camera still advances before contact. Keep
    // the post-frame position with the emulator when a hit could move it.
    let clear = ram[0x373] | ram[0x374] == 0
        && ram[0x3ec..0x3f0].iter().all(|&state| state == 0)
        && ram[0x3f8..0x3fa].iter().all(|&state| state == 0)
        && ram[0x430..0x433].iter().all(|&state| state == 0)
        && (0..6).all(|i| {
            ram[0x80 + i] == 0
                || u16::from_le_bytes([ram[0xce + i], ram[0xdf + i]]).abs_diff(before.x) > 64
        });
    if time_left && !possible_lethal_knife(ram) && clear {
        let [lo, hi] = after.x.to_le_bytes();
        emit(0xd4, lo);
        emit(0xe5, hi);
        emit(0x64, 128u8.wrapping_sub(after.screen_x()));
    }

    // $A805 remembers actual travel. An attempt that clips at the edge
    // changes the fraction but cannot refresh the six-tick carry.
    let dx = after.x as i16 - before.x as i16;
    emit(
        0x24,
        if dx != 0 {
            6
        } else {
            ram[0x24].saturating_sub(1)
        },
    );
    emit(0x72, if dx != 0 { ram[0x67] } else { ram[0x72] });

    // $A716. When two pixels cross the left boundary the game discards
    // any overshoot. On the right it keeps the extra pixel.
    let mut fine = ram[0x73] as i16;
    let mut coarse = ram[0x74];
    let mut timer = ram[0x3b].saturating_sub(u8::from(ram[0x20] == 0));
    if !stairs {
        fine += dx;
        if fine < 0 {
            coarse = coarse.wrapping_sub(1);
            fine = 23;
            timer = 26;
        } else if fine >= 24 {
            coarse = coarse.wrapping_add(1);
            fine -= 24;
            timer = 26;
        }
    }
    emit(0x73, fine as u8);
    emit(0x74, coarse);
    emit(0x3b, timer);
    if pad & 0x3f == 0
        && ram[0x69] <= 1
        && ram[0x23] <= 1
        && ram[0x496] | ram[0x7d] == 0
        && time_left
        && clear
    {
        let dispatch = ram[0x36e] == ram[0x68] && ram[0x36f] == ram[0x69] && ram[0x38f] == 0;
        emit(
            0x67,
            next_direction(pad, if stairs { 0 } else { ram[0x67] }, dispatch),
        );
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    const EMPTY: [Actor; 6] = [Actor { x: 0, kind: 0 }; 6];

    fn state(x: u16, fraction: u8, right_stairs: bool) -> Walker {
        Walker {
            x,
            fraction,
            right_stairs,
        }
    }

    fn play(walker: Walker, direction: u8) -> [u8; 2048] {
        let mut r = [0; 2048];
        r[0x50] = 1;
        r[0x51] = 2;
        r[0x390] = 1;
        r[0x4a6] = 48;
        r[0x372] = walker.right_stairs.into();
        r[0x5f] = r[0x372];
        r[0x67] = direction;
        r[0x64] = 128u8.wrapping_sub(walker.screen_x());
        [r[0x12], r[0x65]] = walker.scroll().to_le_bytes();
        [r[0xd4], r[0xe5]] = walker.x.to_le_bytes();
        r[0x49e] = walker.fraction;
        r
    }

    fn run(r: &[u8; 2048], pad: u8) -> [Option<u8>; 2048] {
        let mut outputs = [None; 2048];
        predict(r, pad, |a, b| assert_eq!(outputs[a].replace(b), None));
        outputs
    }

    #[test]
    fn kind_and_side_gate_every_slot() {
        let walker = state(300, 224, false);
        for (kind, limit) in [(2, 8), (3, 8), (4, 8), (5, 10), (6, 13), (7, 18), (8, 13)] {
            for i in 0..6 {
                for direction in [1, 2] {
                    let mut actors = EMPTY;
                    for gap in [0, 1, limit, limit + 1, 256] {
                        let x = if direction == 1 { 300 + gap } else { 300 - gap };
                        actors[i] = Actor { x, kind };
                        let (result, _) = step(walker, &actors, direction).unwrap();
                        assert_eq!(result == walker, (1..=limit).contains(&gap));
                        assert_ne!(step(walker, &actors, 3 - direction).unwrap().0, walker);
                    }
                }
            }
        }
    }

    #[test]
    fn carry_can_reach_the_wall_and_enter_in_one_update() {
        for fraction in 0..=255 {
            for (x, edge, right, dir) in [(81, 80, false, 2), (1711, 1712, true, 1)] {
                let (end, stairs) = step(state(x, fraction, right), &EMPTY, dir).unwrap();
                assert_eq!(stairs, fraction >= 224);
                assert_eq!(end, state(edge, fraction.wrapping_add(32), right));
                assert!(step(end, &EMPTY, dir).unwrap().1);
            }
        }
        assert_eq!(
            step(state(16, 224, true), &EMPTY, 2),
            Some((state(16, 0, true), false))
        );
        assert_eq!(
            step(state(1776, 224, false), &EMPTY, 1),
            Some((state(1776, 0, false), false))
        );
    }

    #[test]
    fn previous_direction_moves_before_the_pad_is_saved() {
        let mut r = play(state(193, 224, false), 2);
        let result = run(&r, 128);
        assert_eq!(result[0xd4], Some(191));
        assert_eq!(result[0x12], Some(64));
        assert_eq!(result[0x64], Some(1));
        assert_eq!(result[0x66], Some(1));
        assert_eq!(result[0x67], Some(1));
        assert_eq!(result[0x72], Some(2));
        assert_eq!(result[0x24], Some(6));
        assert_eq!(result[0x73], Some(23)); // Discard one pixel of overshoot.
        assert_eq!(result[0x74], Some(255));
        assert_eq!(result[0x3b], Some(26));
        r[0x36e] = 1;
        assert_eq!(run(&r, 128)[0x67], Some(2));
    }

    #[test]
    fn lethal_knife_defers_the_position_but_keeps_the_stair_decision() {
        let mut r = play(state(81, 224, false), 2);
        r[0x4a6] = 1;
        r[0x3ec] = 1;
        assert!(possible_lethal_knife(&r));
        assert_eq!(projection(&r), Some((16, 0, true)));
        let result = run(&r, 64);
        assert_eq!(result[0x51], Some(3));
        assert_eq!(result[0xd4], None);
        assert_eq!(result[0x64], None);
        r[0x4a6] = 12;
        assert!(!possible_lethal_knife(&r)); // Zero is still alive.
    }

    #[test]
    fn walking_at_the_far_wall_latches_the_larger_bonus() {
        for (x, right, dir) in [(1776, false, 1), (16, true, 2)] {
            let mut r = play(state(x, 128, right), dir);
            r[0x24] = 4;
            let result = run(&r, 0);
            assert_eq!(result[0x3b2], Some(1));
            assert_eq!(result[0x24], Some(3));
            assert_eq!(result[0x51], Some(2));
            for phase in [1, 2] {
                r[0x7e] = phase;
                assert_eq!(run(&r, 0)[0x3b2], Some(0));
            }
        }
    }

    #[test]
    fn decline_unsupported_play_and_stale_camera() {
        let start = play(state(300, 0, false), 2);
        assert_eq!(projection(&start), Some((128, 1, false)));
        for field in [0x366, 0x367, 0x537, 0x388, 0x53, 0xbe, 0x64, 0x372] {
            let mut r = start;
            r[field] = 1;
            assert_eq!(projection(&r), None);
        }
        assert_eq!(step(state(80, 0, false), &EMPTY, 3), None);
        assert_eq!(step(state(79, 0, false), &EMPTY, 2), None);
    }
}
