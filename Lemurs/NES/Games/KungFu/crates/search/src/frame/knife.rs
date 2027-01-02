//! Knife throwers and projectiles on floors 1 and 3, first tower, Game A.
//! See Physics/Knife.lean. A projectile survives its thrower. A release
//! can hit before either end of the frame shows an active knife.

use super::{
    jump::unarmed_phase,
    spawn::random_step,
    walk::{possible_lethal_knife, projection},
};

type Ram = [u8; 2048];

#[derive(Clone, Copy, Debug)]
struct Thrower {
    x: u16,
    fraction: u8,
    right: bool,
    pose: u8,
    timer: u8,
    cooldown: u8,
    wall: u8,
    count: u8,
    backed_off: bool,
}

impl Thrower {
    fn read(r: &Ram, i: usize) -> Self {
        Self {
            x: u16::from_le_bytes([r[0xce + i], r[0xdf + i]]),
            fraction: r[0x498 + i],
            right: r[0xc0 + i] != 0,
            pose: r[0xb7 + i],
            timer: r[0x2b + i],
            cooldown: r[0x3f + i],
            wall: r[0x3e4 + i],
            count: r[0x3f0 + i],
            backed_off: r[0x3f4 + i] != 0,
        }
    }

    fn write(self, i: usize, emit: &mut impl FnMut(usize, u8)) {
        let [lo, hi] = self.x.to_le_bytes();
        emit(0xce + i, lo);
        emit(0xdf + i, hi);
        emit(0x498 + i, self.fraction);
        emit(0xc0 + i, self.right.into());
        emit(0xb7 + i, self.pose);
        emit(0x2b + i, self.timer);
        emit(0x3f + i, self.cooldown);
        emit(0x3e4 + i, self.wall);
        emit(0x3f0 + i, self.count);
        emit(0x3f4 + i, self.backed_off.into());
    }

    fn walk(&mut self) {
        if self.timer == 0 {
            self.pose ^= 1;
            self.timer = 7;
        }
        self.wall = match (self.right, self.x) {
            (true, 1776..=1791) => self.x as u8,
            (false, 0..74) => 1,
            _ => 0,
        };
        if self.wall != 0 {
            self.pose = 0;
            return;
        }
        let (frac, carry) = self.fraction.overflowing_add(136);
        self.fraction = frac;
        let step = 1 + u16::from(carry);
        self.x = if self.right {
            self.x.wrapping_add(step)
        } else {
            self.x.wrapping_sub(step)
        };
    }

    // $BF21 uses the stored low byte, so 80 means an ordinary gap of 81 px.
    fn approach(&mut self, home: bool, distance: u8, delay: u8) -> bool {
        if self.wall != 0 {
            if self.cooldown == 0 {
                return true;
            }
            self.right = home;
            self.pose = 0;
            return false;
        }
        match distance {
            128.. => (),
            80.. => {
                self.right = home;
                self.backed_off |= self.count == 1;
            }
            0..11 => {
                self.right = !home;
                self.cooldown = delay;
            }
            11..74 if self.cooldown == 0 => return true,
            11..74 if self.count == 0 || (self.count == 1 && self.backed_off) => {
                self.right = !home;
            }
            _ => {
                self.backed_off &= self.count == 1;
                if self.cooldown == 0 {
                    return true;
                }
                if self.right == home {
                    self.pose = 0;
                    return false;
                }
            }
        }
        if self.pose >= 2 {
            self.pose = 0;
        }
        self.walk();
        false
    }

    // $BDEB. The timer advances every update. Only the slow clock ticks
    // the cooldown. The random shift at $833B precedes either decision.
    fn update(&mut self, r: &Ram, i: usize, stairs: bool, random: [u8; 8]) -> Option<Shot> {
        self.timer = self.timer.saturating_sub(1);
        self.cooldown = self.cooldown.saturating_sub(u8::from(r[0x20] == 0));
        if i == 0 && stairs {
            return None;
        }
        if r[0x9f + i] != 1 {
            self.walk();
            return None;
        }
        let home = r[0x80 + i] & 2 != 0;
        if r[0x490 + i] != 0 || self.pose < 3 {
            if r[0x490 + i] == 0 && !self.approach(home, r[0x4dc + i], r[0x382]) {
                return None;
            }
            if r[0x3ec + i] != 0 {
                self.pose = 2;
                return None;
            }
            self.right = home;
            self.pose = if random[0] < r[0x383] { 5 } else { 3 };
            self.timer = 14;
        } else if self.timer == 0 {
            if self.pose == 3 || self.pose == 5 {
                self.pose += 1;
                self.timer = 14;
                return Some(Shot {
                    x: r[0x8e + i].wrapping_add_signed(if self.right { 8 } else { -8 }),
                    fraction: r[0x3ad + i],
                    right: self.right,
                    low: self.pose == 6,
                });
            }
            self.count = self.count.wrapping_add(1);
            if self.count == r[0x381] {
                self.count = 0;
                self.right = !self.right;
                self.cooldown = r[0x382];
                self.pose = 0;
            } else {
                self.cooldown = match random[1] & 3 {
                    0 => 9,
                    1 => 11,
                    2 => 17,
                    _ => 13,
                };
                self.pose = 2;
            }
        }
        None
    }
}

#[derive(Clone, Copy, Debug)]
pub struct Shot {
    pub x: u8,
    pub fraction: u8,
    pub right: bool,
    pub low: bool,
}

impl Shot {
    /// First-tower Game A. Add 2⅛ px and the signed camera correction,
    /// followed by the removal test at X ≥ 248 px ($BFD8–$BFE2).
    pub fn fly(self, scroll: i8) -> Self {
        let (fraction, carry) = self.fraction.overflowing_add(32);
        let speed = 2 + i8::from(carry);
        let dx = if self.right { speed } else { -speed };
        Self {
            x: self.x.wrapping_add_signed(dx).wrapping_add_signed(scroll),
            fraction,
            ..self
        }
    }

    /// Horizontal envelope for a standing Thomas at screen X = 16..240.
    /// A left-facing jump narrows this range further (Knife.jump_iff).
    pub fn hits(self, player: u8, jump_step: Option<u8>) -> bool {
        let gap = i16::from(self.x) - i16::from(player);
        match jump_step {
            None => (-10..=2).contains(&gap),
            Some(step) => (-5..=1).contains(&gap) && (!self.low || !(2..=7).contains(&step)),
        }
    }

    fn touches(self, player: u8, r: &Ram, pad: u8) -> Option<bool> {
        if !self.hits(player, None) {
            return Some(false);
        }
        // Near contact we model only the unarmed leftward walk and jump.
        if pad & 0xaf != 0 || [0x23, 0x496, 0x373, 0x374, 0x7d].iter().any(|&a| r[a] != 0) {
            return None;
        }
        let dispatch = r[0x36f] == r[0x69] && r[0x36e] == r[0x68] && r[0x38f] == 0;
        let phase = match r[0x69] {
            0 if dispatch && pad & 16 != 0 && r[0x36a] == 0 => Some(9),
            0 => None,
            4 if r[0x68] <= 9 => unarmed_phase(r[0x68], r[0x21]),
            _ => return None,
        };
        Some(self.hits(player, phase))
    }
}

/// Predict live throwers and at most one projectile. A second projectile,
/// an unsupported pose near the knife or conflicting simultaneous damage
/// lies outside this model. The caller supplies the next unmodeled fields.
pub fn predict(r: &Ram, pad: u8, mut emit: impl FnMut(usize, u8)) {
    if (r[0x50], r[0x51]) != (1, 2)
        || !matches!(r[0x5f], 0 | 2)
        || r[0xbe] | r[0x53] | r[0x366] | r[0x367] | r[0x537] != 0
        || pad & 12 != 0
        || r[0x4a6] > 48
    {
        return;
    }
    // A grab drains health at $A76B before the actor and projectile loops.
    // Negative health skips both at $ACE4 and $8815. Leave defeat to the CPU.
    if r[0x4a6] == 0 && r[0x2a] <= 1 && (r[0x373] | r[0x374]) != 0 {
        return;
    }
    let active = |i: usize| r[0x87 + i] == 2 && r[0x80 + i] != 0 && r[0x4a0 + i] < 128;
    if !(0..4).any(|i| active(i) || r[0x3ec + i] != 0) {
        return;
    }
    let Some((player, scroll, stairs)) = projection(r) else {
        return;
    };
    let random = random_step(u64::from_be_bytes(r[0x18..0x20].try_into().unwrap())).to_be_bytes();
    let mut shot = None;
    for i in (0..4).rev() {
        let mut released = None;
        if active(i) {
            let mut actor = Thrower::read(r, i);
            released = actor.update(r, i, stairs, random);
            actor.write(i, &mut emit);
        }
        let projectile = match (r[0x3ec + i], released) {
            (0, new) => new,
            (flag @ (1 | 17), None) if matches!(r[0x3d0 + i], 144 | 168) => Some(Shot {
                x: r[0x3d4 + i],
                fraction: r[0x3ad + i],
                right: flag == 17,
                low: r[0x3d0 + i] == 168,
            }),
            _ => return,
        };
        if let Some(s) = projectile {
            // Shared damage and knockback can affect another hit.
            if shot.is_some() {
                return;
            }
            shot = Some((i, s));
        } else {
            emit(0x3ec + i, 0);
        }
    }
    // Boss contact comes between the thrower and its projectile ($881D).
    // A lethal hit suppresses flight at $C05E. Leave overlapping damage
    // and any resulting displacement to the emulator on the boss's turn.
    // $C8B2 requires step 1 after the boss acts. The staff fighter and
    // Giant can stay on step 1 or count down from 2 in one update.
    let boss_damage: u8 = if r[0x5f] == 0 { 8 } else { 12 };
    if r[0x49] & 1 == 0
        && r[0x85] != 0
        && r[0x4a5] <= 48
        && r[0x7b] >= 2
        && matches!(r[0x7a], 1 | 2)
        && r[0x4b5] == 0
        && (r[0x4a6] < boss_damage.saturating_add(r[0x37a])
            || shot.is_some_and(|(_, s)| s.hits(player, None)))
    {
        return;
    }
    let mut lethal = false;
    if let Some((i, s)) = shot {
        let Some(hit) = s.touches(player, r, pad) else {
            return;
        };
        emit(0x3d0 + i, if s.low { 168 } else { 144 });
        let next = if hit {
            // $C462. Exactly zero survives. Timer mode 2 bypasses the
            // lethal response and keeps the wrapping subtraction.
            lethal = r[0x4a6] < 12 && r[0x6c] != 2;
            emit(
                0x4a6,
                if lethal {
                    255
                } else {
                    r[0x4a6].wrapping_sub(12)
                },
            );
            emit(0x67, 0);
            emit(0x496, 1);
            emit(0x37a, 0);
            s
        } else {
            s.fly(scroll)
        };
        let removed = hit || next.x >= 248;
        emit(0x3d4 + i, next.x);
        emit(
            0x3ec + i,
            if removed {
                0
            } else if s.right {
                17
            } else {
                1
            },
        );
        emit(0x3ad + i, if removed { 0 } else { next.fraction });
    }

    // $C517 pushes Thomas right 4 px on a lethal left-facing hit, even
    // after stair entry. The defeat display job clears the offset ($A8F5).
    // The screen coordinate used in the collision test stays unchanged.
    if possible_lethal_knife(r) && r[0x390..0x394].iter().any(|&digit| digit != 0) {
        let page = u16::from_le_bytes([r[0x12], r[0x65]]).wrapping_add_signed(-i16::from(scroll));
        let [lo, hi] = (page + u16::from(player) + if lethal { 4 } else { 0 }).to_le_bytes();
        emit(0xd4, lo);
        emit(0xe5, hi);
        emit(
            0x64,
            if lethal {
                0
            } else {
                128u8.wrapping_sub(player)
            },
        );
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn corridor() -> Ram {
        let mut r = [0; 2048];
        r[0x50] = 1;
        r[0x51] = 2;
        r[0x65] = 4;
        r[0xd4] = 128;
        r[0xe5] = 4;
        r[0x390] = 1;
        r[0x4a6] = 12;
        r[0x6c] = 1;
        r
    }

    fn next(r: &Ram, pad: u8) -> [Option<u8>; 2048] {
        let mut values = [None; 2048];
        predict(r, pad, |addr, value| {
            assert_eq!(values[addr].replace(value), None)
        });
        values
    }

    #[test]
    fn launch_narrows_the_target_before_the_knife_moves() {
        let mut r = corridor();
        r[0x3ec] = 17;
        r[0x3d4] = 120;
        r[0x3d0] = 144;
        r[0x3ad] = 224;
        let ground = next(&r, 64);
        assert_eq!(ground[0x4a6], Some(0));
        assert_eq!(ground[0x3ec], Some(0));
        let jump = next(&r, 64 | 16);
        assert_eq!(jump[0x3ec], Some(17));
        assert_eq!(jump[0x3d4], Some(123));
        assert_eq!(jump[0x3ad], Some(0));
        assert_eq!(jump[0x4a6], None);
    }

    #[test]
    fn release_and_hit_share_one_update() {
        let mut r = corridor();
        r[0x80] = 3;
        r[0x87] = 2;
        r[0x9f] = 1;
        r[0x8e] = 117;
        r[0xc0] = 1;
        r[0xb7] = 3;
        r[0x2b] = 1;
        r[0x4a6] = 28;
        let after = next(&r, 0);
        assert_eq!(after[0xb7], Some(4));
        assert_eq!(after[0x3d4], Some(125));
        assert_eq!(after[0x3ec], Some(0));
        assert_eq!(after[0x4a6], Some(16));
        assert_eq!(after[0x67], Some(0));
    }

    #[test]
    fn lethal_hit_pushes_thomas_back_after_stair_entry() {
        let mut r = corridor();
        r[0x5f] = 2;
        r[0x12] = 64;
        r[0x65] = 0;
        r[0x64] = 111;
        r[0xd4] = 81;
        r[0xe5] = 0;
        r[0x67] = 2;
        r[0x49e] = 224;
        r[0x4a6] = 1;
        r[0x3ec] = 1;
        r[0x3d4] = 18;
        r[0x3d0] = 144;
        assert_eq!(projection(&r), Some((16, 0, true)));
        let after = next(&r, 64);
        assert_eq!(after[0xd4], Some(84));
        assert_eq!(after[0x64], Some(0));
        assert_eq!(after[0x4a6], Some(255));
        r[0x3d4] += 1;
        let miss = next(&r, 64);
        assert_eq!(miss[0xd4], Some(80));
        assert_eq!(miss[0x64], Some(112));
        assert_eq!(miss[0x3ec], Some(1));
    }

    #[test]
    fn low_knife_passes_under_the_middle_six_jump_steps() {
        let high = Shot {
            x: 128,
            fraction: 0,
            right: false,
            low: false,
        };
        let low = Shot { low: true, ..high };
        for step in 0..10 {
            assert!(high.hits(128, Some(step)));
            assert_eq!(low.hits(128, Some(step)), !(2..=7).contains(&step));
        }
        let early = Shot {
            x: 130,
            fraction: 160,
            ..high
        };
        assert!(!early.hits(128, Some(0)));
        assert!(early.fly(1).hits(128, Some(0)));
    }

    #[test]
    fn crossing_the_screen_edge_clears_fraction_and_activity() {
        let mut r = corridor();
        r[0x3ec] = 1;
        r[0x3d0] = 144;
        r[0x3d4] = 1;
        let after = next(&r, 0);
        assert_eq!(after[0x3d4], Some(255));
        assert_eq!(after[0x3ec], Some(0));
        assert_eq!(after[0x3ad], Some(0));
    }

    #[test]
    fn a_lethal_grab_precedes_the_projectile_loop() {
        let mut r = corridor();
        r[0x4a6] = 0;
        r[0x2a] = 1;
        r[0x373] = 2;
        r[0x3ed] = 17;
        r[0x3d1] = 144;
        r[0x3d5] = 33;
        assert_eq!(next(&r, 128)[0x3d5], None);
        r[0x2a] = 2;
        assert_eq!(next(&r, 128)[0x3d5], Some(35));
    }

    #[test]
    fn a_lethal_staff_hit_can_stop_a_distant_knife() {
        let mut r = corridor();
        r[0x4a6] = 6;
        r[0x85] = 1;
        r[0x7b] = 2;
        r[0x7a] = 1;
        r[0x3ed] = 17;
        r[0x3d1] = 144;
        r[0x3d5] = 139;
        r[0x3ae] = 224;
        assert_eq!(next(&r, 0)[0x3d5], None);
        r[0x49] = 1;
        assert_eq!(next(&r, 0)[0x3d5], Some(142));
    }
}
