//! The Konami VRC6's two pulses and sawtooth. Mirrors `Boards/Parts/VRC6Sound.lean`.
use super::sound_tables::VRC6_STEP;
use crate::apu::Divider;

#[cfg_attr(test, derive(Debug))]
#[derive(Clone, PartialEq, Eq)]
struct Pulse {
    control: u8,
    period: u16,
    timer: u16,
    on: bool,
    step: u8,
}

#[cfg_attr(test, derive(Debug))]
#[derive(Clone, Default, PartialEq, Eq)]
struct Saw {
    rate: u8,
    period: u16,
    timer: u16,
    on: bool,
    step: u8,
    sum: u8,
}

#[cfg_attr(test, derive(Debug))]
#[derive(Clone, Default, PartialEq, Eq)]
pub(crate) struct Vrc6Sound {
    pulses: [Pulse; 2],
    saw: Saw,
    halted: bool,
    shift: u8,
}

impl Default for Pulse {
    fn default() -> Self {
        Self {
            control: 0,
            period: 0,
            timer: 0,
            on: false,
            step: 15,
        }
    }
}

fn low(period: &mut u16, v: u8) {
    *period = *period & 0xf00 | u16::from(v);
}

fn high(period: &mut u16, v: u8) {
    *period = *period & 0xff | u16::from(v & 15) << 8;
}

/// Count down from the timer and reload it from the period. Return the clocks.
fn divide(timer: &mut u16, period: u16, cycles: u32) -> u32 {
    let (clocks, left) = Divider {
        first: u32::from(*timer) + 1,
        every: u32::from(period) + 1,
    }
    .run(cycles);
    *timer = left as u16 - 1;
    clocks
}

impl Pulse {
    fn write(&mut self, reg: u32, v: u8) {
        match reg {
            0 => self.control = v,
            1 => low(&mut self.period, v),
            2 => {
                high(&mut self.period, v);
                self.on = v & 0x80 != 0;
                if !self.on {
                    self.step = 15;
                }
            }
            _ => {}
        }
    }

    fn advance(&mut self, shift: u8, cycles: u32) {
        let clocks = divide(&mut self.timer, self.period >> shift, cycles);
        if self.on {
            self.step = (u32::from(self.step).wrapping_sub(clocks) & 15) as u8;
        }
    }

    fn level(&self) -> u8 {
        let high = self.control & 0x80 != 0 || self.step <= self.control >> 4 & 7;
        if self.on && high {
            self.control & 15
        } else {
            0
        }
    }
}

impl Saw {
    fn write(&mut self, reg: u32, v: u8) {
        match reg {
            0 => self.rate = v & 63,
            1 => low(&mut self.period, v),
            2 => {
                high(&mut self.period, v);
                self.on = v & 0x80 != 0;
                if !self.on {
                    (self.step, self.sum) = (0, 0);
                }
            }
            _ => {}
        }
    }

    fn advance(&mut self, shift: u8, cycles: u32) {
        let clocks = divide(&mut self.timer, self.period >> shift, cycles);
        if !self.on {
            return;
        }
        // The sum grows on every other one of 14 steps, then starts over.
        let mut from = u32::from(self.step);
        let to = from + clocks;
        if to >= 14 {
            (from, self.sum) = (0, 0);
        }
        let to = to % 14;
        self.step = to as u8;
        let additions = (to / 2 - from / 2) as u8;
        self.sum = self.sum.wrapping_add(self.rate.wrapping_mul(additions));
    }
}

impl Vrc6Sound {
    /// Ports are the CPU addresses in the order of mapper 24.
    pub(crate) fn send(&mut self, port: u32, value: u32) {
        let (reg, v) = (port & 3, value as u8);
        match port >> 12 {
            9 if reg == 3 => {
                self.halted = v & 1 != 0;
                self.shift = match v & 6 {
                    0 => 0,
                    2 => 4,
                    _ => 8,
                };
            }
            9 => self.pulses[0].write(reg, v),
            10 => self.pulses[1].write(reg, v),
            11 => self.saw.write(reg, v),
            _ => {}
        }
    }

    pub(crate) fn advance(&mut self, cycles: u32) {
        if !self.halted {
            for pulse in &mut self.pulses {
                pulse.advance(self.shift, cycles);
            }
            self.saw.advance(self.shift, cycles);
        }
    }

    pub(crate) fn level(&self) -> i32 {
        let pulses = self.pulses.iter().map(Pulse::level).sum::<u8>();
        -VRC6_STEP * i32::from(pulses + (self.saw.sum >> 3))
    }
}

crate::state::state!(Pulse {
    control,
    period,
    timer,
    on,
    step
});
crate::state::state!(Saw {
    rate,
    period,
    timer,
    on,
    step,
    sum
});
crate::state::state!(Vrc6Sound {
    pulses,
    saw,
    halted,
    shift
});
