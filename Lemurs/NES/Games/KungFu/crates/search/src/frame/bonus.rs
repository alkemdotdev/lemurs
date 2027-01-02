//! The floor clock and automatic stair sequence. Each call consumes only
//! the previous picture's state. See Physics/Modes.lean and Physics/Score.lean.

fn decimal(bytes: &[u8]) -> Option<u32> {
    bytes
        .iter()
        .try_fold(0, |n, &d| (d < 10).then_some(10 * n + u32::from(d)))
}

fn digits(mut n: u32, offset: usize, width: usize, emit: &mut impl FnMut(usize, u8)) {
    for i in (offset..offset + width).rev() {
        emit(i, (n % 10) as u8);
        n /= 10;
    }
}

// $C6FE. Keep the actual fractional byte. 16/52 is the source of the
// four timer decrements per thirteen ordinary updates in Route.lean.
// During play this assumes no earlier contact killed Thomas this frame.
// A lethal hit before $8831 cancels the tick and needs the full combat model.
fn clock(r: &[u8; 2048], emit: &mut impl FnMut(usize, u8)) {
    if r[0x6c] != 1 || r[0x3ab] >= 52 || r[0x4a6] > 48 {
        return;
    }
    // $A76B can spend the last hit point before the clock. $C93D
    // can also land two 12-point boomerang hits on the same update.
    if (r[0x4a6] == 0 && r[0x2a] <= 1 && (r[0x373] | r[0x374]) != 0)
        || (r[0x4a6] < 24 && (r[0x3f8] | r[0x3f9]) != 0)
    {
        return;
    }
    let Some(ticks) = decimal(&r[0x390..0x394]) else {
        return;
    };
    let accumulated = r[0x3ab] + 16;
    let due = u32::from(accumulated >= 52);
    emit(0x3ab, accumulated % 52);
    digits(ticks.saturating_sub(due), 0x390, 4, emit);
    if ticks < due {
        emit(0x368, 2);
    }
}

/// Values needed after the 24 slow ticks preceding the tally.
/// The health delay counts every running frame, including the first one.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Tally {
    pub health: u8,
    pub time: u16,
    pub health_delay: u8,
    pub paying_time: bool,
    pub large_bonus: bool,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Payment {
    Health(u32),
    Time { points: u32, save: bool },
}

impl Tally {
    /// $8BF5, $CC9D, $CCC7. Eight successful decrements use the whole
    /// frame. A failed ninth decrement must wait until the next frame.
    pub fn step(&mut self) -> Payment {
        self.health_delay = self.health_delay.saturating_sub(1);
        if self.paying_time {
            let save = self.time < 8;
            let paid = self.time.min(8);
            self.time -= paid;
            return Payment::Time {
                points: 10 * u32::from(paid),
                save,
            };
        }
        if self.health_delay != 0 {
            return Payment::Health(0);
        }
        self.health_delay = 2;
        self.health = self.health.wrapping_sub(1);
        self.paying_time = self.health >= 128;
        Payment::Health(if self.paying_time {
            0
        } else if self.large_bonus {
            1000
        } else {
            100
        })
    }
}

fn tally(r: &[u8; 2048], emit: &mut impl FnMut(usize, u8)) -> Option<(bool, u8)> {
    // This projection covers normalized scores without a pending combat
    // award or a seventh-digit overflow. Keep the full game for those cases.
    if r[0x520..0x527].iter().any(|&d| d != 0) || r[0x368] != 0 {
        return None;
    }
    let score = decimal(&r[0x530..0x537])?;
    let mut t = Tally {
        health: r[0x4a6],
        time: decimal(&r[0x390..0x394])? as u16,
        health_delay: r[0x34],
        paying_time: r[0x53b] != 0,
        large_bonus: r[0x3b2] != 0,
    };
    // $8AB2 checks stock after the time loop but before $8E56 adds health.
    let (points, check, save) = match t.step() {
        Payment::Health(n) => (n, score, false),
        Payment::Time { points, save } => (points, score + points, save),
    };
    let after = score + points;
    if after >= 10_000_000 {
        return None;
    }
    if save {
        digits(after, 0x500, 7, emit);
    }
    let extra = r[0x52d] == 0 && check / 10_000 % 10 >= 5;
    emit(0x52d, r[0x52d].wrapping_add(u8::from(extra)));
    emit(0x5c, r[0x5c].wrapping_add(u8::from(extra)));
    digits(after, 0x530, 7, emit);
    emit(0x34, t.health_delay);
    emit(0x4a6, t.health);
    digits(u32::from(t.time), 0x390, 4, emit);
    emit(0x368, if save { 2 } else { 0 });
    Some((save, u8::from(t.paying_time)))
}

// $8B88. The threshold uses the old screen X even though the half-pixel
// walk already changed world X. The four-frame hold precedes the first rise.
fn climb(r: &[u8; 2048], emit: &mut impl FnMut(usize, u8)) -> (u8, bool) {
    let mut pose = r[0xbd];
    let mut delay = r[0x21].saturating_sub(1);
    let mut x = u16::from_le_bytes([r[0xd4], r[0xe5]]);
    let mut y = r[0xb6];
    let mut pose_delay = r[0x30].saturating_sub(1);
    let mut flag = r[0x53b];
    let mut done = false;
    let direction: i16 = if r[0xc6] == 0 { -1 } else { 1 };
    if flag == 0 {
        let (fraction, carry) = r[0x49d].overflowing_add(r[0x38b]);
        emit(0x49d, fraction);
        if carry {
            x = x.wrapping_add_signed(direction);
        }
        if pose_delay == 0 {
            pose_delay = r[0x38a];
            pose ^= 1;
        }
        if !(92..164).contains(&r[0x94]) {
            flag = 1;
            pose = 2;
            delay = 4;
        }
    } else if delay == 0 {
        delay = 12;
        pose ^= 3;
        if pose == 1 {
            if y < 64 {
                done = true;
            } else {
                y -= 8;
                x = x.wrapping_add_signed(direction * 8);
            }
        }
    }
    emit(0x30, pose_delay);
    emit(0xbd, pose);
    emit(0x21, delay);
    emit(0xb6, y);
    let [low, high] = x.to_le_bytes();
    emit(0x94, low.wrapping_sub(r[0x12]));
    emit(0xd4, low);
    emit(0xe5, high);
    (flag, done)
}

fn running(r: &[u8; 2048]) -> bool {
    r[0x50] != 0
        && r[0x53] == 0
        && r[0x55] == 0
        && r[0x537] == 0
        && r[0x366] == 0
        && r[0x367] == 0
        && r[0x20] <= 10
}

fn timers(r: &[u8; 2048], emit: &mut impl FnMut(usize, u8)) {
    emit(0x20, if r[0x20] == 0 { 10 } else { r[0x20] - 1 });
    emit(0x49, r[0x49].wrapping_add(1));
}

/// $8319 runs before the mode handlers. A pause or its button lock,
/// demo playback and other players are outside this prediction.
pub fn predict(r: &[u8; 2048], pad: u8, mut emit: impl FnMut(usize, u8)) {
    if !running(r) || pad & 8 != 0 {
        return;
    }
    match r[0x51] {
        2 => {
            timers(r, &mut emit);
            clock(r, &mut emit);
        }
        3 => {
            stairs(r, &mut emit);
        }
        _ => {}
    }
}

/// Start with the snapshot at stair entry, then call once per unpaused
/// picture through the mode change. Only the fields passed to `emit` are
/// modeled. An unsupported step returns false without writing anything.
pub fn update_tally(ram: &mut [u8; 2048], mut emit: impl FnMut(usize, u8)) -> bool {
    if !running(ram) || ram[0x51] != 3 {
        return false;
    }
    let before = *ram;
    stairs(&before, &mut |addr, value| {
        ram[addr] = value;
        emit(addr, value);
    })
}

fn stairs(r: &[u8; 2048], emit: &mut impl FnMut(usize, u8)) -> bool {
    let slow = u8::from(r[0x20] == 0);
    if r[0x60] > 9 || r[0x5f] > 4 || r[0x58] != r[0x5f] {
        return false;
    }
    // $8AD6. The fifth floor scrolls to Sylvia, bypassing the climb.
    let mut wait = r[0x38].saturating_sub(slow);
    let scene = r[0x39].saturating_sub(slow);
    let mut step = r[0x60];
    let mut flag = r[0x53b];
    let mut advance = false;
    let mut begin_bonus = false;
    match step {
        0 if wait == 0 => {
            if r[0x5f] == 4 {
                step = 6;
            } else {
                advance = true;
            }
            emit(0xc6, r[0x372]);
            emit(0x38b, 128);
            emit(0x38a, 9);
        }
        0 if r[0x69] & 4 != 0 && r[0x4a6] < 128 => {
            // $8AE8 completes the jump without taking another attack.
            if r[0x23] > 1 || r[0x496] != 0 || r[0x68] > 9 {
                return false;
            }
            let strike = r[0x69] & 0xf0 != 0;
            let motion = super::jump::motion(r[0x68], r[0x21], r[0xb6], strike);
            let (pose, timer, y) = motion.unwrap_or((0, 2, 135));
            let action = if motion.is_none() {
                r[0x69] & 3
            } else if strike && r[0x21] <= 1 {
                r[0x69] & 15
            } else {
                r[0x69]
            };
            emit(0x68, pose);
            emit(0x69, action);
            emit(0x21, timer);
            emit(0xb6, y);
        }
        1 => advance = true,
        2 | 6 => {
            // A lethal entry can reset the edge offset to zero. The
            // first move goes past zero, so the byte takes 128 updates
            // to wrap around instead of the ordinary 56.
            let direction: i8 = if r[0x372] == 0 { -2 } else { 2 };
            let edge = r[0x64].wrapping_add_signed(direction);
            let scroll =
                u16::from_le_bytes([r[0x12], r[0x65]]).wrapping_add_signed(direction.into());
            let [lo, hi] = scroll.to_le_bytes();
            emit(0x12, lo);
            emit(0x65, hi);
            emit(0x94, r[0xd4].wrapping_sub(lo));
            emit(0x64, edge);
            if edge == 0 {
                wait = 4;
                advance = true;
            }
        }
        3 => (flag, begin_bonus) = climb(r, emit),
        7 => begin_bonus = wait == 0,
        4 | 8 if wait == 0 => {
            let Some((save, next_flag)) = tally(r, emit) else {
                return false;
            };
            flag = next_flag;
            if save {
                wait = 5;
                advance = true;
            }
        }
        5 | 9 if wait == 0 && scene == 0 => {
            // $8C3C advances the saved floor before the loaded one.
            let floor = r[0x58].wrapping_add(1);
            let mode = match floor {
                1 | 3 => 1,
                2 | 4 => 5,
                _ => 6,
            };
            emit(0x58, if mode == 6 { 0 } else { floor });
            emit(0x56, r[0x56].wrapping_add(u8::from(mode == 6)));
            emit(0x50, 0);
            emit(0x51, mode);
            emit(0x35, if mode == 6 { 0 } else { 2 });
        }
        _ => {}
    }
    timers(r, emit);
    if r[0x60] != 3 {
        emit(0x30, r[0x30].saturating_sub(1));
    }
    if !matches!(r[0x60], 4 | 8) || r[0x38] > slow {
        emit(0x34, r[0x34].saturating_sub(1));
    }
    // A pending hit or an active attack during the initial wait can
    // restart the action timer ($A826). Only predict its idle path.
    let idle = r[0x4a6] >= 128 || (r[0x69] & 14 == 0 && r[0x496] == 0);
    if matches!(r[0x60], 1 | 2) || (r[0x60] == 0 && idle) {
        emit(0x21, r[0x21].saturating_sub(1));
    }
    if begin_bonus {
        emit(0x4a6, r[0x4a6].max(1));
        wait = 24;
        advance = true;
    }
    if advance {
        step += 1;
        flag = 0;
    }
    emit(0x60, step);
    emit(0x53b, flag);
    emit(0x38, wait);
    emit(0x39, scene);
    true
}

#[cfg(test)]
mod tests {
    use super::*;

    fn state(step: u8) -> [u8; 2048] {
        let mut r = [0; 2048];
        r[0x50] = 1;
        r[0x51] = 3;
        r[0x60] = step;
        r
    }

    fn advance(r: &mut [u8; 2048]) {
        assert!(update_tally(r, |_, _| {}));
    }

    #[test]
    fn thirteen_play_updates_spend_four_decimal_ticks() {
        let mut r = state(0);
        r[0x51] = 2;
        r[0x6c] = 1;
        r[0x390] = 1;
        for _ in 0..13 {
            let before = r;
            predict(&before, 0, |a, b| r[a] = b);
        }
        assert_eq!(r[0x3ab], 0);
        assert_eq!(r[0x390..0x394], [0, 9, 9, 6]);
        assert_eq!((r[0x20], r[0x49]), (9, 13));
    }

    #[test]
    fn all_four_digit_times_pay_for_successes_only() {
        for time in 0..=9999 {
            let mut t = Tally {
                health: 255,
                time,
                health_delay: 0,
                paying_time: true,
                large_bonus: false,
            };
            assert_eq!(
                t.step(),
                Payment::Time {
                    points: 10 * u32::from(time.min(8)),
                    save: time < 8
                }
            );
            assert_eq!(t.time, time.saturating_sub(8));
        }
    }

    #[test]
    fn zero_health_still_pays_once_and_the_last_eight_ticks_need_another_frame() {
        let mut r = state(7);
        r[0x5f] = 4;
        r[0x58] = 4;
        r[0x393] = 8;
        advance(&mut r);
        assert_eq!((r[0x60], r[0x38], r[0x4a6]), (8, 24, 1));
        for _ in 0..24 * 11 - 1 {
            advance(&mut r);
        }
        assert_eq!(r[0x4a6], 1);
        advance(&mut r);
        assert_eq!((r[0x4a6], r[0x534]), (0, 1));
        advance(&mut r);
        assert_eq!(r[0x53b], 0);
        advance(&mut r);
        assert_eq!((r[0x4a6], r[0x53b]), (255, 1));
        advance(&mut r);
        assert_eq!((r[0x393], r[0x535], r[0x368], r[0x60]), (0, 8, 0, 8));
        advance(&mut r);
        assert_eq!((r[0x368], r[0x60], r[0x38]), (2, 9, 5));
        assert_eq!(decimal(&r[0x500..0x507]), Some(180));
    }

    #[test]
    fn extra_life_check_between_the_time_and_health_payments() {
        let mut r = state(4);
        r[0x532..0x535].copy_from_slice(&[4, 9, 9]);
        r[0x5c] = 3;
        r[0x4a6] = 1;
        let mut other = r;
        other[0x535] = 9;
        other[0x53b] = 1;
        other[0x393] = 1;
        advance(&mut r);
        advance(&mut other);
        assert_eq!(decimal(&r[0x530..0x537]), Some(50000));
        assert_eq!(decimal(&other[0x530..0x537]), Some(50000));
        assert_eq!((r[0x5c], other[0x5c]), (3, 4));
        advance(&mut r);
        assert_eq!((r[0x5c], r[0x52d]), (4, 1));
    }

    #[test]
    fn climb_starts_one_step_after_crossing_the_screen_threshold() {
        let mut r = state(3);
        r[0x94] = 92;
        r[0xd4] = 92;
        r[0x49d] = 128;
        r[0x38b] = 128;
        advance(&mut r);
        assert_eq!((r[0x94], r[0x53b]), (91, 0));
        advance(&mut r);
        assert_eq!((r[0x94], r[0x53b], r[0x21]), (91, 1, 4));
    }

    #[test]
    fn a_lethal_hit_starts_the_scroll_at_zero_and_skips_the_health_payment() {
        let mut r = state(2);
        r[0x4a6] = 255;
        r[0xb6] = 143;
        r[0xd4] = 84;
        r[0x12] = 64;
        r[0x38b] = 128;
        for _ in 0..127 {
            advance(&mut r);
        }
        assert_eq!((r[0x60], r[0x64]), (2, 2));
        advance(&mut r);
        assert_eq!((r[0x60], r[0x64], r[0x94]), (3, 0, 20));
        advance(&mut r);
        assert_eq!(r[0x53b], 1);
        for _ in 0..244 {
            advance(&mut r);
        }
        assert_eq!((r[0x60], r[0xb6], r[0x4a6]), (4, 63, 255));
        r[0x38] = 0;
        advance(&mut r);
        assert_eq!((r[0x53b], r[0x4a6], r[0x534]), (1, 254, 0));
    }

    #[test]
    fn a_jump_can_land_during_the_initial_wait() {
        let mut r = state(0);
        r[0x38] = 5;
        r[0x69] = 4;
        r[0x68] = 2;
        r[0xb6] = 120;
        r[0x21] = 1;
        for _ in 0..5 {
            advance(&mut r);
        }
        assert_eq!((r[0xb6], r[0x69], r[0x68]), (135, 0, 0));
    }

    #[test]
    fn unsupported_steps_leave_the_previous_state_intact() {
        for (step, addr, v) in [(0, 0x366, 1), (0, 0x60, 255), (4, 0x390, 10), (8, 0x526, 1)] {
            let mut r = state(step);
            r[addr] = v;
            let before = r;
            assert!(!update_tally(&mut r, |_, _| panic!("unexpected write")));
            assert_eq!(r, before);
        }
    }
}
