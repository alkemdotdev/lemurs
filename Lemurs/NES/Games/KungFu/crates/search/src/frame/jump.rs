//! US Game A jump controls and vertical movement. See Physics/{Jump,Arc}.lean.
//! The core advances one unfrozen update independently of the NES or renderer.

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Strike {
    Kick,
    Punch,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Jump {
    step: u8,
    timer: u8,
    pub y: u8,
    strike: Option<Strike>,
}

impl Jump {
    /// After the first animation update. Offset zero includes the launch.
    pub const LAUNCH: Self = Self {
        step: 9,
        timer: 2,
        y: 132,
        strike: None,
    };

    /// $A8A9. Supply a strike only on the update that accepts the button.
    /// None on return means Thomas has landed. Contacts belong to the caller.
    pub fn advance(mut self, accepted: Option<Strike>) -> Option<Self> {
        if accepted.is_some() {
            self.strike = accepted;
            self.step = 4;
            self.timer = 7;
        } else if self.timer > 1 {
            self.timer -= 1;
        } else if self.strike.is_some() && self.step > 4 {
            self.step -= 1;
            self.timer = 7;
        } else if self.strike.is_some() {
            // Clearing the attack preserves the incoming height for three ticks.
            self.strike = None;
            self.step = 3;
            self.timer = 3;
        } else {
            self.step = self.step.checked_sub(1)?;
            self.timer = match self.step {
                4 => 12,
                2 | 3 | 5 => 3,
                _ => 2,
            };
            self.y = match self.step {
                0 | 9 => 132,
                1 | 8 => 124,
                2 | 7 => 120,
                3 | 6 => 116,
                4 => 108,
                5 => 112,
                _ => unreachable!("jump starts at step 9"),
            };
        }
        Some(self)
    }
}

/// Coast without new input, as in the stair animation. Both strikes use
/// the same vertical rule. Return (step, timer, Y) until Thomas lands.
/// Invalid steps outside the post-launch range also return None.
pub fn motion(step: u8, timer: u8, y: u8, strike: bool) -> Option<(u8, u8, u8)> {
    if step > Jump::LAUNCH.step {
        return None;
    }
    Jump {
        step,
        timer,
        y,
        strike: strike.then_some(Strike::Kick),
    }
    .advance(None)
    .map(|j| (j.step, j.timer, j.y))
}

/// The knife check uses the step after animation. Y cannot affect the step.
pub fn unarmed_phase(step: u8, timer: u8) -> Option<u8> {
    motion(step, timer, 0, false).map(|(step, _, _)| step)
}

#[derive(Clone, Copy)]
struct Controls {
    up: u8,
    latch: u8,
    launch: bool,
    strike: Option<Strike>,
}

impl Controls {
    fn poll(r: &[u8; 2048], input: u8) -> Self {
        let held = input & 0xc0;
        let mut next = Self {
            up: r[0x36a],
            // $9019 runs even on a frame where $87D8 skips the handler.
            latch: held & r[0x36b],
            launch: false,
            strike: None,
        };
        let (action, step) = (r[0x69], r[0x68]);
        if action != r[0x36f]
            || step != r[0x36e]
            || r[0x38f] != 0
            || action & 8 != 0
            || r[0x23] > 1 // The lock counts down before dispatch.
            || r[0x496] != 0
        {
            return next;
        }
        let attacking = action & 0x30;
        if action & 4 != 0 {
            if attacking == 0 {
                // $A4CD latches early presses too. $A59A gives B priority.
                let fresh = held & !next.latch;
                next.latch = held;
                if matches!(step, 4 | 5) {
                    next.strike = match fresh {
                        0 => None,
                        0x80 => Some(Strike::Punch),
                        _ => Some(Strike::Kick),
                    };
                }
            }
        } else if attacking == 0 || step == 0 {
            // $A4E6 samples Up on the ground and on the last ground attack step.
            next.up = input & 8;
            next.launch = next.up != 0 && r[0x36a] == 0;
            let crouching = action & 2 != 0;
            let change_stance = crouching != (input & 4 != 0);
            let check_buttons = if attacking == 0 {
                !change_stance
            } else {
                (crouching || !change_stance) && attacking == held >> 2
            };
            if !next.launch && check_buttons {
                next.latch = held;
            }
        }
        next
    }
}

/// $C47B can reset the step before or after animation. Hand off possible
/// damage to the emulator. No need to guess a hit from this frame's result.
fn possible_hit(r: &[u8; 2048]) -> bool {
    let boss_turn = r[0x49] & 1 == 0; // $8336 increments before $881D.
    let melee = boss_turn && r[0x85] != 0 && matches!(r[0x8c], 3 | 5 | 7) && r[0x4a5] <= 48;
    let knife = (0..4).any(|i| {
        // Physics.Knife gives a union of -10..=2 px for all poses.
        // The player can move up to 2 px before the test. A thrower
        // winding up may release a knife before it appears in RAM.
        let dx = i16::from(r[0x3d4 + i]) - i16::from(r[0x94]);
        let flying = r[0x3ec + i] != 0 && (-12..=4).contains(&dx);
        let winding_up = r[0x80 + i] != 0 && r[0x87 + i] == 2 && matches!(r[0xb7 + i], 3 | 5);
        flying || winding_up
    });
    melee || knife || r[0x3f8] != 0 || r[0x3f9] != 0
}

pub fn predict(r: &[u8; 2048], pad: u8, mut emit: impl FnMut(usize, u8)) {
    if r[0x50] != 1
        || r[0x51] != 2
        || r[0x53] != 0
        || r[0x55] != 0
        || r[0x537] != 0
        || r[0x366] != 0
        || r[0x367] != 0
        || r[0x4a6] > 48
        || pad & 12 != 0
    {
        return;
    }
    // The movie lists A in bit 0. The serial poll puts A in bit 7.
    let input = pad.reverse_bits();
    emit(0x6a, input);
    // Small objects update before input and may inhibit the handler. Grabs
    // can release on a direction change and enable Up in the very same call.
    if r[0x373] != 0
        || r[0x374] != 0
        || r[0x7d] != 0
        || (0..6).any(|i| {
            // A new grab at $AE01 also precedes the handler. The two
            // facing windows span -5..=6 px. Include up to 2 px of walking.
            let dx = i16::from(r[0x8e + i]) - i16::from(r[0x94]);
            let kind = r[0x87 + i];
            r[0x80 + i] != 0 && (kind >= 10 || (kind <= 1 && (-7..=8).contains(&dx)))
        })
    {
        return;
    }
    let controls = Controls::poll(r, input);
    emit(0x36a, controls.up);
    emit(0x36b, controls.latch);
    if (!controls.launch && r[0x69] & 4 == 0) || possible_hit(r) || r[0x23] > 1 {
        return;
    }
    let after = if controls.launch {
        Some(Jump::LAUNCH)
    } else {
        if r[0x68] > 9 {
            return;
        }
        Jump {
            step: r[0x68],
            y: r[0xb6],
            timer: r[0x21],
            strike: match r[0x69] & 0x30 {
                0 => None,
                0x10 => Some(Strike::Kick),
                0x20 => Some(Strike::Punch),
                _ => return,
            },
        }
        .advance(controls.strike)
    };
    if !controls.launch {
        // Facing can change on launch. Once airborne, it stays fixed.
        let action = match after {
            None => 0,
            Some(jump) => match jump.strike {
                None => 4,
                Some(Strike::Kick) => 0x14,
                Some(Strike::Punch) => 0x24,
            },
        };
        emit(0x69, action | (r[0x69] & 1));
    }
    let (step, timer, y) = after.map_or((2, 2, 135), |j| (j.step, j.timer, j.y));
    emit(0x68, step);
    emit(0x21, timer);
    emit(0xb6, y);
}

#[cfg(test)]
mod tests {
    use super::*;

    fn active() -> [u8; 2048] {
        let mut r = [0; 2048];
        r[0x50] = 1;
        r[0x51] = 2;
        r[0x94] = 128;
        r[0x4a6] = 48;
        r
    }

    #[test]
    fn ordinary_arc_and_both_attack_heights() {
        assert_eq!(motion(5, 0, 108, true), Some((4, 7, 108)));
        assert_eq!(motion(4, 1, 112, true), Some((3, 3, 112)));
        assert_eq!(unarmed_phase(0, 1), None);
        assert_eq!(unarmed_phase(9, 1), Some(8));
        assert_eq!(unarmed_phase(10, 1), None);
        let mut jump = Jump::LAUNCH;
        for offset in 0..=33 {
            assert_eq!(jump.y == 108, (11..23).contains(&offset));
            let Some(next) = jump.advance(None) else {
                assert_eq!(offset, 32);
                return;
            };
            if matches!(offset, 9 | 10 | 12 | 22) {
                let expected = if offset <= 10 { 112 } else { 108 };
                let mut attack = jump.advance(Some(Strike::Kick));
                for tick in 0..17 {
                    let state = attack.unwrap();
                    assert_eq!(
                        state.y,
                        match tick {
                            0..=9 => expected,
                            10..=12 => 120,
                            13..=14 => 124,
                            _ => 132,
                        }
                    );
                    attack = state.advance(None);
                }
                assert_eq!(attack, None);
            }
            jump = next;
        }
        panic!("jump did not land");
    }

    #[test]
    fn fresh_attacks_match_the_lean_air_window() {
        // Physics.Jump.air_window counts the launch as offset zero.
        let mut r = active();
        r[0x69] = 4;
        let mut jump = Jump::LAUNCH;
        for offset in 1..=33 {
            r[0x68] = jump.step;
            for (buttons, attack) in [(0x80, Strike::Punch), (0x40, Strike::Kick)] {
                let eligible = matches!(offset, 10 | 11 | 13..=23);
                assert_eq!(
                    Controls::poll(&r, buttons).strike,
                    eligible.then_some(attack),
                    "offset {offset}"
                );
            }
            r[0x36f] = r[0x69];
            r[0x36e] = r[0x68];
            if offset < 33 {
                jump = jump.advance(None).unwrap();
            }
        }
    }

    #[test]
    fn release_during_skipped_handler_rearms_the_kick() {
        let mut r = active();
        r[0x69] = 4;
        r[0x36f] = 4;
        r[0x68] = 4;
        r[0x36e] = 5;
        r[0x36b] = 0x40;
        let released = Controls::poll(&r, 0);
        assert_eq!(released.latch, 0);
        assert_eq!(Controls::poll(&r, 0x40).strike, None);
        r[0x36e] = 4;
        assert_eq!(Controls::poll(&r, 0x40).strike, None);
        r[0x36b] = released.latch;
        let both = Controls::poll(&r, 0xc0);
        assert_eq!(both.strike, Some(Strike::Kick));
        assert_eq!(both.latch, 0xc0);
    }

    #[test]
    fn launch_respects_up_and_defers_possible_contacts() {
        let mut r = active();
        let predict_y = |r: &[u8; 2048]| {
            let mut y = None;
            predict(r, 16, |address, value| {
                if address == 0xb6 {
                    y = Some(value);
                }
            });
            y
        };
        assert_eq!(predict_y(&r), Some(132));
        r[0x36a] = 8;
        assert_eq!(predict_y(&r), None);
        r[0x36a] = 0;
        r[0x80] = 3;
        r[0x8e] = 124;
        assert_eq!(predict_y(&r), None);
        r[0x80] = 0;
        r[0x3ec] = 1;
        r[0x3d4] = 123;
        assert_eq!(predict_y(&r), None);
        r[0x3d4] = 115;
        assert_eq!(predict_y(&r), Some(132));
        r[0x80] = 1;
        r[0x87] = 2;
        r[0xb7] = 3;
        assert_eq!(predict_y(&r), None);
    }
}
