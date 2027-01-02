//! The Sunsoft 5B's three tones, noise and envelope. Mirrors
//! `Boards/Parts/Sunsoft5BSound.lean`.
use super::sound_tables::SUNSOFT5B_DAC;

#[cfg_attr(test, derive(Debug))]
#[derive(Clone, Default, PartialEq, Eq)]
struct Tone {
    period: u16,
    count: u16,
    high: bool,
    volume: u8,
}

#[cfg_attr(test, derive(Debug))]
#[derive(Clone, PartialEq, Eq)]
pub(crate) struct Sunsoft5BSound {
    select: u8,
    tones: [Tone; 3],
    disabled: u8,
    noise_period: u8,
    noise_count: u8,
    noise: u32,
    envelope_period: u16,
    envelope_count: u16,
    shape: u8,
    /// Steps since the shape was written. From 64 up, only the low 6 bits matter.
    ramp: u8,
    /// Divides the CPU clock by 16, and by 32 for the noise.
    divider: u8,
}

impl Default for Sunsoft5BSound {
    fn default() -> Self {
        Self {
            select: 0,
            tones: Default::default(),
            disabled: 0,
            noise_period: 0,
            noise_count: 0,
            noise: 1,
            envelope_period: 0,
            envelope_count: 0,
            shape: 0,
            ramp: 0,
            divider: 0,
        }
    }
}

impl Tone {
    /// The counter starts over once it reaches the period, however short.
    fn tick(&mut self) {
        self.count += 1;
        if self.count >= self.period {
            self.count = 0;
            self.high = !self.high;
        }
    }
}

impl Sunsoft5BSound {
    /// Port 0 selects a register and port 1 writes it.
    pub(crate) fn send(&mut self, port: u32, value: u32) {
        let v = value as u8;
        if port == 0 {
            self.select = v;
        }
        if port != 1 {
            return;
        }
        let low = |period: u16| period & 0xff00 | u16::from(v);
        let high = |period: u16, mask: u8| period & 0xff | u16::from(v & mask) << 8;
        match self.select {
            reg @ 0..6 => {
                let period = &mut self.tones[usize::from(reg / 2)].period;
                *period = if reg % 2 == 0 {
                    low(*period)
                } else {
                    high(*period, 15)
                };
            }
            6 => self.noise_period = v & 31,
            7 => self.disabled = v,
            reg @ 8..11 => self.tones[usize::from(reg - 8)].volume = v & 31,
            11 => self.envelope_period = low(self.envelope_period),
            12 => self.envelope_period = high(self.envelope_period, 255),
            13 => (self.shape, self.ramp, self.envelope_count) = (v & 15, 0, 0),
            _ => {}
        }
    }

    pub(crate) fn advance(&mut self, cycles: u32) {
        let passed = u32::from(self.divider) + cycles;
        for tick in u32::from(self.divider) / 16 + 1..=passed / 16 {
            for tone in &mut self.tones {
                tone.tick();
            }
            self.tick_envelope();
            if tick % 2 == 0 {
                self.tick_noise();
            }
        }
        self.divider = (passed % 32) as u8;
    }

    fn tick_envelope(&mut self) {
        // The period reaches the top of its type, so compare before adding.
        if self.envelope_count.wrapping_add(1) < self.envelope_period {
            self.envelope_count += 1;
            return;
        }
        self.envelope_count = 0;
        self.ramp = if self.ramp == 127 { 64 } else { self.ramp + 1 };
    }

    fn tick_noise(&mut self) {
        self.noise_count += 1;
        if self.noise_count >= self.noise_period {
            self.noise_count = 0;
            let bit = (self.noise >> 16 ^ self.noise >> 13) & 1;
            self.noise = (self.noise << 1 | bit) & 0x1_ffff;
        }
    }

    /// The envelope's 5-bit level.
    fn envelope(&self) -> u8 {
        let [goes, attack, alternate, hold] = [8, 4, 2, 1].map(|bit| self.shape & bit != 0);
        let ramp = self.ramp >> 5;
        let rising = match ramp {
            0 => attack,
            _ if !goes => return 0,
            _ if hold => return if attack != alternate { 31 } else { 0 },
            _ => attack != (alternate && ramp % 2 == 1),
        };
        if rising {
            self.ramp & 31
        } else {
            31 - (self.ramp & 31)
        }
    }

    pub(crate) fn level(&self) -> i32 {
        let noise = self.noise & 1 == 1;
        let mut sum = 0;
        for (i, tone) in self.tones.iter().enumerate() {
            let tone_heard = tone.high || self.disabled >> i & 1 == 1;
            let noise_heard = noise || self.disabled >> (i + 3) & 1 == 1;
            if tone_heard && noise_heard {
                let step = match tone.volume {
                    16.. => self.envelope(),
                    0 => 0,
                    volume => 2 * volume + 1,
                };
                sum += i32::from(SUNSOFT5B_DAC[usize::from(step)]);
            }
        }
        sum
    }
}

crate::state::state!(Tone {
    period,
    count,
    high,
    volume
});
crate::state::state!(Sunsoft5BSound {
    select,
    tones,
    disabled,
    noise_period,
    noise_count,
    noise,
    envelope_period,
    envelope_count,
    shape,
    ramp,
    divider,
});
