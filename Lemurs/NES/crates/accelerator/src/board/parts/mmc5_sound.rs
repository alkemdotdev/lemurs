//! The MMC5's two pulses and sample port. Mirrors `Boards/Parts/MMC5Sound.lean`.
use super::sound_tables::{MMC5_FRAME, MMC5_SAMPLE_STEP};
use crate::apu::{self, Pulse};

#[cfg_attr(test, derive(Debug))]
#[derive(Clone, PartialEq, Eq)]
pub(crate) struct Mmc5Sound {
    pulses: [Pulse; 2],
    lengths: [u8; 2],
    enabled: u8,
    even: bool,
    /// CPU cycles since the last clock of the envelopes and length counters.
    frame: u32,
    sample: u8,
}

impl Default for Mmc5Sound {
    fn default() -> Self {
        Self {
            pulses: Default::default(),
            lengths: [0; 2],
            enabled: 0,
            even: true,
            frame: 0,
            sample: 128,
        }
    }
}

impl Mmc5Sound {
    /// Ports are the CPU addresses.
    pub(crate) fn send(&mut self, port: u32, value: u32) {
        let v = value as u8;
        match port {
            // There is no sweep unit behind $5001 and $5005.
            0x5001 | 0x5005 => {}
            0x5000..=0x5007 => {
                let i = usize::from(port >= 0x5004);
                self.pulses[i].write(port as u16 & 3, v);
                if port & 3 == 3 && self.enabled & (1 << i) != 0 {
                    self.lengths[i] = apu::length(v);
                }
            }
            0x5011 if v != 0 => self.sample = v,
            0x5015 => {
                self.enabled = v & 3;
                for (i, length) in self.lengths.iter_mut().enumerate() {
                    if v & (1 << i) == 0 {
                        *length = 0;
                    }
                }
            }
            _ => {}
        }
    }

    /// $5015 tells which length counters still run.
    pub(crate) fn ask(&self, port: u32) -> u32 {
        if port == 0x5015 {
            u32::from(self.lengths[0] != 0) | u32::from(self.lengths[1] != 0) << 1
        } else {
            0
        }
    }

    /// The program can only see the length counters.
    pub(crate) fn advance(&mut self, mut cycles: u32, audible: bool) {
        while cycles != 0 {
            let run = cycles.min(MMC5_FRAME - self.frame);
            if audible {
                for pulse in &mut self.pulses {
                    pulse.run(run, self.even);
                }
            }
            self.even ^= run % 2 == 1;
            self.frame += run;
            cycles -= run;
            if self.frame == MMC5_FRAME {
                self.frame = 0;
                for (pulse, length) in self.pulses.iter_mut().zip(&mut self.lengths) {
                    if !pulse.holds_length() {
                        *length = length.saturating_sub(1);
                    }
                    pulse.clock_envelope();
                }
            }
        }
    }

    pub(crate) fn level(&self) -> i32 {
        let sum = (self.pulses.iter().zip(self.lengths))
            .map(|(pulse, length)| {
                if length == 0 {
                    0
                } else {
                    pulse.unswept_level()
                }
            })
            .sum();
        MMC5_SAMPLE_STEP * (128 - i32::from(self.sample)) - apu::pulse_mix(sum)
    }
}

crate::state::state!(Mmc5Sound {
    pulses,
    lengths,
    enabled,
    even,
    frame,
    sample
});
