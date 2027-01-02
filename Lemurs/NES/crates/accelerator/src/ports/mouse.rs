//! Mice. Mirrors `Ports/Mouse.lean`.

#[cfg_attr(test, derive(Debug))]
#[derive(Clone, Default, PartialEq, Eq)]
pub(super) struct Mouse {
    subor: bool,
    pub(super) left_button: bool,
    pub(super) right_button: bool,
    /// Steps to the right and down that no report has shown, within 127.
    motion: [i16; 2],
    sensitivity: u8,
    /// Left and up. A report of no movement repeats the last direction.
    went: [bool; 2],
    /// The next bit is on top. Ones follow.
    report: u32,
}

/// The mouse speeds up at its two higher sensitivities.
fn scaled(sensitivity: u8, steps: u16) -> u32 {
    let steps = usize::from(steps);
    match sensitivity {
        0 => steps.min(63) as u32,
        1 => [0, 1, 2, 3, 8, 10, 12, 21][steps.min(7)],
        _ => [0, 1, 4, 9, 12, 20, 24, 28][steps.min(7)],
    }
}

impl Mouse {
    pub(super) fn new(subor: bool) -> Self {
        Self {
            subor,
            ..Self::default()
        }
    }

    pub(super) fn step(&mut self, right: i8, down: i8) {
        for (sum, step) in self.motion.iter_mut().zip([right, down]) {
            *sum = (*sum + i16::from(step)).clamp(-127, 127);
        }
    }

    fn super_report(&self) -> u32 {
        let [x, y] = self
            .motion
            .map(|n| scaled(self.sensitivity, n.unsigned_abs()));
        u32::from(self.right_button) << 23
            | u32::from(self.left_button) << 22
            | u32::from(self.sensitivity) << 20
            | 1 << 16
            | u32::from(self.went[1]) << 15
            | y << 8
            | u32::from(self.went[0]) << 7
            | x
    }

    /// The first eight bits look like a pad to a program that knows no mouse.
    fn subor_report(&self) -> u32 {
        let [x, y] = self.motion;
        let extended = x.abs() > 1 || y.abs() > 1;
        let amount = |n: i16| {
            if extended {
                u32::from(n.unsigned_abs())
            } else {
                0
            }
        };
        u32::from(self.left_button) << 31
            | u32::from(self.right_button) << 30
            | u32::from(extended) << 29
            | u32::from(y < 0) << 27
            | u32::from(y > 0) << 26
            | u32::from(x < 0) << 25
            | u32::from(x > 0) << 24
            | amount(x) << 16
            | amount(y) << 8
            | 0xff
    }

    pub(super) fn drive(&mut self, old: u8, new: u8) {
        if old & 1 == 0 || new & 1 != 0 {
            return;
        }
        for (went, steps) in self.went.iter_mut().zip(self.motion) {
            if steps != 0 {
                *went = steps < 0;
            }
        }
        self.report = if self.subor {
            self.subor_report()
        } else {
            self.super_report()
        };
        self.motion = [0; 2];
    }

    /// A read while OUT0 is high changes the sensitivity of Nintendo's mouse.
    pub(super) fn clock(&mut self, pins: u8) {
        if pins & 1 == 0 {
            self.report = self.report << 1 | 1;
        } else if !self.subor {
            self.sensitivity = (self.sensitivity + 1) % 3;
        }
    }

    pub(super) fn lines(&self, socket: usize, port: usize, pins: u8) -> u8 {
        let value = if pins & 1 == 0 {
            self.report >> 31 != 0
        } else {
            self.subor && self.left_button
        };
        u8::from(port == socket & 1 && value) << u8::from(socket >= 2)
    }
}

crate::state::state!(Mouse { left_button, right_button, motion, sensitivity, went, report; subor });
