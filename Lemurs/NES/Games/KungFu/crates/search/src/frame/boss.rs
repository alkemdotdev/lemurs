//! One frame of first-loop Game A melee. Coordinates are screen pixels.
//! Predict from the previous frame in the order of the calls at $87D2–$884F.
//! See Physics/Boss.lean for the collision rules and their assumptions.

type Ram = [u8; 2048];

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum Boss {
    Staff,
    Boomerang,
    Giant,
    Wizard,
    MrX,
}

impl Boss {
    /// The slot-5 projection only applies to an ordinary visible, live boss.
    fn visible(r: &Ram) -> Option<Self> {
        if r[0x50] != 1
            || r[0x51] != 2
            || r[0x5f] > 4
            || r[0x53] | r[0xbe] | r[0x366] | r[0x367] | r[0x368] | r[0x537] != 0
            || r[0x85] != 1
            || r[0x8c] != 3 + r[0x5f]
            || r[0xa4] != 1
            || r[0x4a5] > 48
            || r[0x4a6] > 48
        {
            return None;
        }
        Some(
            [
                Self::Staff,
                Self::Boomerang,
                Self::Giant,
                Self::Wizard,
                Self::MrX,
            ][r[0x5f] as usize],
        )
    }
}

#[derive(Clone, Copy, Debug)]
struct Rect(i16, i16, i16, i16);

impl Rect {
    fn touches(self, target: Self) -> bool {
        // $C0F3 compares endpoints in order. The jump launch has Y = 178..4.
        let axis = |a, b, c, d| if a < c { b >= c } else { a == c || a <= d };
        axis(self.0, self.1, target.0, target.1) && axis(self.2, self.3, target.2, target.3)
    }
}

#[derive(Clone, Copy)]
pub struct Thomas {
    pub x: i16,
    pub pose: u8,
    pub step: u8,
}

fn dispatch(r: &Ram) -> bool {
    r[0x36f] == r[0x69] && r[0x36e] == r[0x68] && r[0x38f] == 0
}

impl Thomas {
    // The collision check sees a new jump immediately. Animation runs later.
    fn at_contact(r: &Ram, pad: u8, x: i16, other_x: i16) -> Self {
        let mut p = Self {
            x,
            pose: r[0x69],
            step: r[0x68],
        };
        if !dispatch(r) || p.pose & 8 != 0 || r[0x23] > 1 || r[0x496] != 0 {
            return p;
        }
        let free = r[0x373] | r[0x374] | r[0x7d] == 0;
        if p.pose & 4 != 0 {
            if p.pose & 48 == 0 && matches!(p.step, 4 | 5) && free {
                let fresh = pad.reverse_bits() & !r[0x36b];
                p.pose |= if fresh & 64 != 0 {
                    16
                } else {
                    (fresh & 128) >> 2
                };
            }
            return p;
        }
        // $A655 suppresses an about-face near a lone boss.
        if pad & 192 != 0 {
            let right = (pad >> 7) & 1;
            if right == r[0x372]
                || r[0x7e] == 0
                || (other_x - x).abs() >= 48
                || (r[0x5f] != 4 && r[0x37c] | r[0x39b] != 0)
            {
                p.pose = p.pose & !1 | right;
            }
        }
        if p.pose & 48 == 0 || p.step == 0 {
            if pad & 16 != 0 && r[0x36a] == 0 && free {
                p.pose = p.pose & 1 | 4;
                p.step = 10;
            } else if p.pose & 48 == 0 {
                p.pose = p.pose & !2 | (pad & 32) >> 4;
            }
        }
        p
    }

    fn body(self) -> Rect {
        let x = self.x;
        if self.pose & 4 != 0 {
            let (top, bottom) = match self.step {
                0 | 9 => (143, 178),
                1 | 8 => (138, 175),
                2 | 7 => (134, 172),
                3 | 6 => (130, 168),
                4 => (124, 160),
                5 => (127, 164),
                _ => (178, 4),
            };
            Rect(
                x,
                if self.pose & 1 == 0 { x + 4 } else { x - 4 },
                top,
                bottom,
            )
        } else if self.pose & 2 != 0 {
            Rect(x - 5, x + 5, 156, 184)
        } else {
            Rect(
                x - 5,
                x + 5,
                146,
                if self.pose & 8 == 0 { 189 } else { 184 },
            )
        }
    }

    /// Decode the attack and horizontal reflection at $C65B.
    fn strike(self) -> Option<(Rect, u8)> {
        if self.pose & 48 == 0 || (self.pose & 4 == 0 && self.step != 1) {
            return None;
        }
        let kind = (self.pose & 6) | ((self.pose >> 4) & 1);
        let (near, far, top, bottom) = match kind {
            0 => (10, 18, 150, 160),
            1 => (14, 22, 150, 160),
            2 => (10, 18, 160, 163),
            3 => (14, 22, 176, 184),
            4 => (10, 18, 120, 128),
            5 => (12, 23, 135, 152),
            _ => return None,
        };
        let (left, right) = match self.pose & 1 {
            1 if self.x < 230 => (self.x + near, self.x + far),
            0 if self.x >= 26 => (self.x - far, self.x - near),
            _ => return None,
        };
        Some((Rect(left, right, top, bottom), kind))
    }
}

#[derive(Debug, Clone, Copy)]
pub struct Action {
    pub phase: u8,
    pub step: u8,
    pub timer: u8,
}

fn choose(boss: Boss, roll: u8) -> u8 {
    let threshold = match boss {
        Boss::Giant => 168,
        Boss::MrX => 84,
        _ => 128,
    };
    if roll < threshold {
        2
    } else if boss == Boss::MrX && (168..255).contains(&roll) {
        4
    } else {
        3
    }
}

// During phase 0 or 1 a nearby alert skips the random threshold ($D33A).
fn guards(phase: u8, pose: u8, distance: u8, roll: u8) -> bool {
    let threshold = match phase {
        0 | 1 => return distance < 32,
        2..=4 if pose & 32 != 0 => {
            if phase == 3 {
                154
            } else {
                103
            }
        }
        2..=4 if pose & 4 != 0 => {
            if phase == 4 {
                29
            } else {
                78
            }
        }
        2..=4 if pose & 2 != 0 => {
            if phase == 3 {
                29
            } else {
                52
            }
        }
        2..=4 => {
            if phase == 3 {
                52
            } else {
                78
            }
        }
        _ => return false,
    };
    roll <= threshold
}

impl Action {
    fn new(phase: u8, step: u8, timer: u8) -> Self {
        Self { phase, step, timer }
    }

    /// Boss updates before contact. Return the world displacement alongside
    /// the new action. Leave cast tricks, thrown objects and free walks to NES.
    fn advance(boss: Boss, r: &Ram) -> Option<(Self, i16)> {
        let mut phase = r[0x7b];
        let step = r[0x7a];
        let timer = r[0x30].saturating_sub(1);
        let hit = r[0x495] != 0;
        let roll = |n: usize| r[n] >> 1 | r[n - 1] << 7; // $834B
        let next = choose(boss, roll(0x19));
        let distance = r[0x4e1];
        if r[0x4e8] != 0 {
            return None;
        }
        if boss == Boss::MrX {
            if hit {
                return Some((Self::new(7, 0, 7), 0));
            }
            if r[0x38c] != 0 && guards(phase, r[0x69], distance, roll(0x1c)) {
                return Some((
                    if r[0x69] & 34 == 2 {
                        Self::new(5, 3, 0)
                    } else {
                        Self::new(6, 0, 13)
                    },
                    0,
                ));
            }
            if phase == 0 && distance < 32 && r[0x3c] <= u8::from(r[0x20] == 0) {
                return Some((Self::new(next, 3, 20), if distance >= 21 { 7 } else { 0 }));
            }
            if phase == 5 && timer == 0 {
                let (step, timer) = match r[0x7f] {
                    5 => (1, 1),
                    4 => (if roll(0x1b) >= 205 { 2 } else { step }, 6),
                    3 => (1, 2),
                    2 => (1, 1),
                    1 => (1, 10),
                    _ => return None,
                };
                return Some((Self::new(phase, step, timer), 0));
            }
            if (2..=4).contains(&phase) && timer == 0 && (1..=3).contains(&step) {
                return Some((
                    Self::new(phase, step - 1, [8, 17, 14][usize::from(step - 1)]),
                    0,
                ));
            }
            if phase >= 2 && timer == 0 {
                return None;
            }
        } else if matches!(boss, Boss::Giant | Boss::Staff) {
            if hit && (boss == Boss::Staff || r[0x379] >= 4) {
                if boss == Boss::Staff && step == 3 {
                    return None;
                }
                return Some((
                    Self::new(next, 3, if boss == Boss::Giant { 7 } else { 16 }),
                    0,
                ));
            }
            if (phase == 0 && distance < 32) || (phase < 2 && hit) || (phase >= 2 && timer == 0) {
                let stage = if phase < 2 || step == 0 {
                    if phase >= 2 && r[0x7c] <= 1 {
                        return None;
                    }
                    phase = next;
                    2
                } else {
                    step - 1
                };
                let index = usize::from(roll(0x1a) & 3);
                let delay = match stage {
                    0 => 8,
                    1 => {
                        if boss == Boss::Giant {
                            9
                        } else {
                            5
                        }
                    }
                    2 => {
                        if boss == Boss::Giant {
                            [19, 20, 22, 21][index]
                        } else {
                            [14, 16, 24, 19][index]
                        }
                    }
                    _ => return None,
                };
                return Some((Self::new(phase, stage, delay), 0));
            }
        } else if hit || r[0x7d] != 0 {
            return None;
        }
        if phase == 1 {
            let below = r[0xe4] == 0 && r[0xd3] < 112;
            let above = r[0xe4] == 6 && r[0xd3] >= 144;
            if r[0x44] <= u8::from(r[0x20] == 0) || below || above {
                return None;
            }
            let (speed, wait) = if boss == Boss::MrX && distance < 32 {
                (85, 7)
            } else {
                (r[0x38b], r[0x38a])
            };
            let dx = if r[0x49d].overflowing_add(speed).1 {
                if r[0xc5] == 0 { 1 } else { -1 }
            } else {
                0
            };
            return Some((
                Self::new(phase, step, if timer == 0 { wait } else { timer }),
                dx,
            ));
        }
        (phase >= 2).then_some((Self::new(phase, step, timer), 0))
    }

    fn attack(self, boss: Boss, x: i16) -> Option<Rect> {
        match boss {
            Boss::Giant | Boss::Staff if self.phase >= 2 && self.step == 1 => {
                let top = if self.phase == 3 { 160 } else { 144 };
                Some(Rect(
                    x + if boss == Boss::Staff { 18 } else { 8 },
                    x + 28,
                    top,
                    top + 8,
                ))
            }
            Boss::MrX if self.step == 2 => match self.phase {
                2 => Some(Rect(x + 15, x + 23, 152, 156)),
                3 => Some(Rect(x + 8, x + 16, 156, 160)),
                4 => Some(Rect(x + 15, x + 23, 180, 184)),
                5 => Some(Rect(x + 8, x + 32, 156, 176)),
                _ => None,
            },
            _ => None,
        }
    }

    fn body(self, boss: Boss, x: i16, y: i16) -> Rect {
        let duck = matches!((boss, self.phase), (Boss::Staff, 3) | (Boss::MrX, 4));
        let top = y + if boss == Boss::Giant { 0 } else { 10 } + if duck { 16 } else { 0 };
        Rect(
            x,
            x + 6,
            top,
            y + if boss == Boss::Wizard { 32 } else { 48 },
        )
    }
}

fn damage(boss: Boss, kind: u8) -> u8 {
    match (boss, kind) {
        (Boss::Wizard, 2) => 13,
        (Boss::Wizard, _) | (_, 4) => 0,
        (_, 5) => 25,
        (Boss::Giant, 0 | 2) => 9,
        (Boss::Giant, _) => 7,
        (Boss::Boomerang, _) | (_, 0 | 2) => 13,
        _ => 9,
    }
}

/// Values at the start of the collision check. Health wraps on knockout.
/// The two contacts have separate latches but share pending damage.
#[derive(Clone, Copy, Debug, Default, Eq, PartialEq)]
pub struct Health {
    pub player: u8,
    pub enemy: u8,
    pub pending: u8,
    pub spent: bool,
    pub struck: bool,
    pub alert: bool,
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum Contact {
    Miss,
    Alert,
    Block,
    Deflect,
    Spent,
    Hit,
}

impl Health {
    /// $C208. A later slot can consume or replace the pending damage.
    pub fn strike(
        &mut self,
        boss: Boss,
        action: Action,
        x: i16,
        y: i16,
        player: Thomas,
    ) -> Contact {
        let Some((hit, kind)) = player.strike() else {
            self.spent = false;
            return Contact::Miss;
        };
        if !hit.touches(action.body(boss, x, y)) {
            return Contact::Miss;
        }
        if boss == Boss::MrX {
            if !self.alert {
                self.alert = true;
                return Contact::Alert;
            }
            if action.phase >= 5 {
                return Contact::Block;
            }
        }
        self.pending = damage(boss, kind);
        if boss == Boss::Wizard && kind != 2 {
            return Contact::Deflect;
        }
        if self.spent {
            return Contact::Spent;
        }
        self.enemy = self.enemy.wrapping_sub(self.pending);
        self.pending = 0;
        self.spent = true;
        Contact::Hit
    }

    /// $C88C and $CD5A. Leaving the box re-arms the same strike.
    pub fn defend(&mut self, boss: Boss, action: Action, x: i16, player: Thomas) -> Contact {
        if matches!(boss, Boss::Wizard | Boss::Boomerang)
            || (boss == Boss::Giant && self.enemy == 0)
        {
            return Contact::Miss;
        }
        if !action
            .attack(boss, x)
            .is_some_and(|hit| hit.touches(player.body()))
        {
            self.struck = false;
            return Contact::Miss;
        }
        if self.struck {
            return Contact::Spent;
        }
        self.struck = true;
        let loss = match boss {
            Boss::Staff => 8u8.wrapping_add(self.pending),
            Boss::Giant => 12u8.wrapping_add(self.pending),
            _ => 12,
        };
        self.player = self.player.wrapping_sub(loss);
        self.pending = 0;
        Contact::Hit
    }

    /// $C7AB follows collision on updates that redraw the health bars.
    pub fn regenerate(&mut self, delay: u8, redraw: bool) -> u8 {
        if redraw && self.enemy < 48 && delay == 0 {
            self.enemy += 1;
            13
        } else {
            delay
        }
    }
}

pub fn predict(r: &Ram, pad: u8, mut emit: impl FnMut(usize, u8)) {
    let Some(boss) = Boss::visible(r) else {
        return;
    };
    let Some((player, scroll, false)) = super::walk::projection(r) else {
        return;
    };
    let Some((action, dx)) = Action::advance(boss, r) else {
        return;
    };
    let x = i16::from(r[0x93]) + i16::from(scroll) + dx;
    if !(8..=222).contains(&x) {
        return;
    }
    let p = Thomas::at_contact(r, pad, i16::from(player), x);
    let mut health = Health {
        player: r[0x4a6],
        enemy: r[0x4a5],
        pending: r[0x37a],
        spent: r[0x4b6] != 0,
        struck: r[0x4b5] != 0,
        alert: r[0x38c] != 0,
    };
    // $8336 increments before $881D assigns the turn.
    if r[0x49] & 1 == 1 {
        let result = health.strike(boss, action, x, i16::from(r[0xb5]), p);
        match result {
            Contact::Alert | Contact::Block => emit(0x38c, 1),
            Contact::Hit => emit(0x4b6, 1),
            Contact::Spent => emit(0x37a, health.pending),
            _ => {}
        }
        emit(0x495, u8::from(result == Contact::Hit));
    } else if matches!(boss, Boss::Giant | Boss::MrX | Boss::Staff) {
        let result = health.defend(boss, action, x, p);
        emit(0x4b5, u8::from(health.struck));
        if result == Contact::Hit {
            emit(0x4a6, health.player);
            emit(0x37a, health.pending);
        }
    }
    // Lethal hits change the action after contact. The boomerang thrower
    // and Wizard have separate animation handlers outside this projection.
    if matches!(boss, Boss::Giant | Boss::Staff | Boss::MrX) && health.enemy <= 48 {
        emit(0x7b, action.phase);
        emit(0x7a, action.step);
        emit(0x30, action.timer);
    }
    let delay = r[0x3e].saturating_sub(u8::from(r[0x20] == 0));
    let timer = health.regenerate(delay, dispatch(r) && r[0x70] == 1);
    emit(0x4a5, health.enemy);
    emit(0x3e, timer);
}

#[cfg(test)]
mod tests {
    use super::*;

    fn thomas(pose: u8, step: u8) -> Thomas {
        Thomas { x: 128, pose, step }
    }

    #[test]
    fn spent_punch_survives_release_and_jump_rearms_the_kick() {
        let mut health = Health {
            player: 46,
            enemy: 24,
            spent: true,
            ..Health::default()
        };
        let kick = Action::new(3, 1, 9);
        assert_eq!(
            health.strike(Boss::Giant, kick, 110, 135, thomas(32, 1)),
            Contact::Spent
        );
        assert_eq!(
            health.strike(Boss::Giant, kick, 110, 135, thomas(33, 0)),
            Contact::Miss
        );
        assert_eq!((health.pending, health.enemy, health.spent), (9, 24, false));
        let mut blow = |step| {
            let event = health.defend(Boss::Giant, kick, 110, thomas(5, step));
            (event, health.player, health.struck)
        };
        assert_eq!(blow(9), (Contact::Hit, 25, true));
        assert_eq!(blow(9), (Contact::Spent, 25, true));
        assert_eq!(blow(10), (Contact::Miss, 25, false));
        assert_eq!(blow(9), (Contact::Hit, 13, true));
    }

    #[test]
    fn first_overlap_alerts_mr_x_then_his_action_matters() {
        let mut health = Health {
            enemy: 24,
            ..Health::default()
        };
        let mut kick =
            |phase| health.strike(Boss::MrX, Action::new(phase, 3, 1), 110, 135, thomas(20, 4));
        assert_eq!(kick(3), Contact::Alert);
        assert_eq!(kick(5), Contact::Block);
        assert_eq!(kick(4), Contact::Miss);
        assert_eq!(kick(3), Contact::Hit);
        assert_eq!(health.enemy, 255);
        assert_eq!(health.regenerate(0, true), 0);
        assert_eq!(health.enemy, 255);
        assert!(guards(3, 20, 17, 78));
        assert!(!guards(3, 20, 17, 79));
        assert!(guards(1, 18, 31, 255));
        assert!(!guards(1, 18, 32, 0));
    }

    #[test]
    fn enemy_at_zero_health_can_heal_on_the_same_update() {
        let mut health = Health {
            enemy: 25,
            ..Health::default()
        };
        let kick = thomas(20, 4);
        let action = Action::new(2, 1, 1);
        assert_eq!(
            health.strike(Boss::Giant, action, 98, 135, kick),
            Contact::Miss
        );
        assert_eq!(
            health.strike(Boss::Giant, action, 99, 135, kick),
            Contact::Hit
        );
        assert_eq!(health.enemy, 0);
        assert_eq!(health.regenerate(0, false), 0);
        assert_eq!(health.enemy, 0);
        assert_eq!(health.regenerate(0, true), 13);
        assert_eq!(health.enemy, 1);
    }

    #[test]
    fn a_fresh_b_can_connect_when_the_pose_is_stable() {
        let mut r = [0; 2048];
        r[0x69] = 4;
        r[0x36f] = 4;
        r[0x68] = 4;
        r[0x36e] = 5;
        let kick = |r: &Ram| Thomas::at_contact(r, 2, 128, 110).strike().is_some();
        assert!(!kick(&r));
        r[0x36e] = 4;
        assert!(kick(&r));
        r[0x36b] = 64;
        assert!(!kick(&r));
    }

    #[test]
    fn giant_counter_timing_uses_rotated_roll() {
        let mut r = [0; 2048];
        r[0x7b] = 2;
        r[0x7a] = 3;
        r[0x30] = 1;
        for (raw, delay) in [19, 20, 22, 21].into_iter().enumerate() {
            r[0x1a] = (raw as u8) << 1;
            let (next, dx) = Action::advance(Boss::Giant, &r).unwrap();
            assert_eq!((next.step, next.timer, dx), (2, delay, 0));
        }
    }
}
