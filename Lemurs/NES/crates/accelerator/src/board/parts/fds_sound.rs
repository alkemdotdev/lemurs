//! The Famicom Disk System's wavetable channel. Mirrors `Boards/Parts/FDSSound.lean`.
use super::sound_tables::FDS_WEIGHTS;

#[cfg_attr(test, derive(Debug))]
#[derive(Clone, PartialEq, Eq)]
struct Envelope {
    /// Off, rising and six bits of speed.
    control: u8,
    gain: u8,
    /// CPU cycles since the last step.
    elapsed: u32,
}

impl Default for Envelope {
    fn default() -> Self {
        Self {
            control: 0x80,
            gain: 0,
            elapsed: 0,
        }
    }
}

#[cfg_attr(test, derive(Debug))]
#[derive(Clone, PartialEq, Eq)]
pub(crate) struct FdsSound {
    wave: [u8; 64],
    table: [u8; 32],
    volume: Envelope,
    modulator: Envelope,
    /// $408A slows both envelopes. Zero stops them.
    speed: u8,
    pitch: u16,
    wave_halted: bool,
    envelopes_halted: bool,
    /// The top 6 of these 24 bits select the sample.
    position: u32,
    mod_pitch: u16,
    mod_halted: bool,
    mod_forced: bool,
    /// The top 5 of these 18 bits select the table entry.
    mod_position: u32,
    /// A signed number of 7 bits.
    counter: u8,
    /// Bit 1 of $4023.
    on: bool,
    writable: bool,
    master: u8,
    /// The volume that the output uses. It follows the gain at the first sample.
    loudness: u8,
    sample: u8,
    /// Divides the CPU clock by 16 for the units and by 32 for the volume.
    divider: u8,
    /// The output of the low-pass filter in 1/256 steps of the console's mixer.
    filtered: i32,
}

impl Default for FdsSound {
    fn default() -> Self {
        Self {
            wave: [0; 64],
            table: [0; 32],
            volume: Envelope::default(),
            modulator: Envelope::default(),
            speed: 0,
            pitch: 0,
            wave_halted: false,
            envelopes_halted: false,
            position: 0,
            mod_pitch: 0,
            mod_halted: false,
            mod_forced: false,
            mod_position: 0,
            counter: 0,
            on: true,
            writable: false,
            master: 0,
            loudness: 0,
            sample: 0,
            divider: 0,
            filtered: 0,
        }
    }
}

impl Envelope {
    fn write(&mut self, v: u8) {
        self.control = v;
        if v & 0x80 != 0 {
            self.gain = v & 63;
        }
        self.elapsed = 0;
    }

    fn off(&self) -> bool {
        self.control & 0x80 != 0
    }

    /// CPU cycles until the next step, at least one.
    fn rest(&self, speed: u8) -> u32 {
        let whole = 8 * (u32::from(self.control & 63) + 1) * (u32::from(speed) + 1);
        whole.saturating_sub(self.elapsed).max(1)
    }

    /// Return whether the envelope took a step. No more than one can fall due.
    fn advance(&mut self, cycles: u32, speed: u8) -> bool {
        if cycles < self.rest(speed) {
            self.elapsed += cycles;
            return false;
        }
        self.elapsed = 0;
        if self.control & 0x40 == 0 {
            self.gain = self.gain.saturating_sub(1);
        } else if self.gain < 32 {
            self.gain += 1;
        }
        true
    }
}

fn low(period: &mut u16, v: u8) {
    *period = *period & 0xf00 | u16::from(v);
}

fn high(period: &mut u16, v: u8) {
    *period = *period & 0xff | u16::from(v & 15) << 8;
}

impl FdsSound {
    /// Ports are the CPU addresses.
    pub(crate) fn send(&mut self, port: u32, value: u32) {
        self.write(port, value as u8);
        self.settle();
    }

    fn write(&mut self, port: u32, v: u8) {
        match port {
            0x4040..0x4080 => {
                if self.writable {
                    self.wave[(port - 0x4040) as usize] = v & 63;
                }
            }
            0x4023 => {
                self.on = v & 2 != 0;
                if !self.on {
                    self.volume = Envelope::default();
                    (self.loudness, self.position, self.counter) = (0, 0, 0);
                }
            }
            0x4080 if self.on => {
                self.volume.write(v);
                // Silence does not wait for the first sample.
                if v & 0xbf == 0x80 {
                    self.loudness = 0;
                }
            }
            0x4082 => low(&mut self.pitch, v),
            0x4083 => {
                high(&mut self.pitch, v);
                self.wave_halted = v & 0x80 != 0;
                self.envelopes_halted = v & 0x40 != 0;
                if self.wave_halted {
                    self.position = 0;
                }
                if self.envelopes_halted {
                    (self.volume.elapsed, self.modulator.elapsed) = (0, 0);
                }
            }
            0x4084 => self.modulator.write(v),
            0x4085 if self.on => self.counter = v & 127,
            0x4086 => low(&mut self.mod_pitch, v),
            0x4087 => {
                high(&mut self.mod_pitch, v);
                self.mod_halted = v & 0x80 != 0;
                self.mod_forced = v & 0x40 != 0;
                if self.mod_halted {
                    self.mod_position &= 0x3_e000;
                }
            }
            0x4088 if self.mod_halted => {
                self.table[(self.mod_position >> 13) as usize] = v & 7;
                self.mod_position = (self.mod_position + 0x2000) & 0x3_ffff;
            }
            0x4089 => (self.writable, self.master) = (v & 0x80 != 0, v & 3),
            0x408a => self.speed = v,
            _ => {}
        }
    }

    /// What the output takes over from the other units.
    fn settle(&mut self) {
        let index = (self.position >> 18) as usize;
        if index == 0 {
            self.loudness = self.volume.gain;
        }
        if !self.writable {
            self.sample = self.wave[index];
        }
    }

    /// The counter times the gain, modulo 4,096.
    fn product(&self) -> u32 {
        let bias = i32::from((self.counter << 1) as i8 >> 1);
        (bias * i32::from(self.modulator.gain)) as u32 & 0xfff
    }

    fn entry(&self) -> usize {
        self.table[(self.mod_position >> 13) as usize].into()
    }

    /// The answers include the bits that the open bus supplies.
    pub(crate) fn ask(&self, port: u32) -> u32 {
        match port {
            0x4040..0x4080 => {
                let index = if self.writable {
                    port - 0x4040
                } else {
                    self.position >> 18
                };
                0x40 | u32::from(self.wave[index as usize])
            }
            0x4090 => 0x40 | u32::from(self.volume.gain),
            0x4091 => self.position >> 12 & 0xff,
            0x4092 => 0x40 | u32::from(self.modulator.gain),
            0x4093 => self.mod_position >> 5 & 0x7f,
            0x4094 => self.product() >> 4,
            0x4095 => [0, 1, 2, 4, 12, 12, 14, 15][self.entry()],
            0x4096 if self.divider < self.loudness => 0x40 | u32::from(self.sample),
            0x4096 => 0x40,
            0x4097 => self.counter.into(),
            _ => 0,
        }
    }

    /// Jump from one event to the next. The program can read every unit.
    pub(crate) fn advance(&mut self, mut cycles: u32) {
        let envelopes_run =
            self.speed != 0 && !self.wave_halted && !self.envelopes_halted && self.on;
        while cycles != 0 {
            let mut run = cycles.min(16 - u32::from(self.divider % 16));
            if envelopes_run {
                for envelope in [&self.volume, &self.modulator] {
                    if !envelope.off() {
                        run = run.min(envelope.rest(self.speed));
                    }
                }
                if !self.volume.off() && self.volume.advance(run, self.speed) {
                    self.settle();
                }
                if !self.modulator.off() {
                    self.modulator.advance(run, self.speed);
                }
            }
            cycles -= run;
            self.divider = (self.divider + run as u8) % 32;
            if self.divider & 15 == 0 {
                self.tick_modulator();
                if !self.wave_halted && self.on {
                    self.position = (self.position + self.wave_pitch()) & 0xff_ffff;
                }
                self.settle();
                self.tick_filter();
            }
        }
    }

    fn tick_modulator(&mut self) {
        if self.mod_halted || self.wave_halted {
            return;
        }
        let low = (self.mod_position & 0xfff) + u32::from(self.mod_pitch);
        let carry = low > 0xfff || self.mod_forced;
        if carry {
            self.counter = match self.entry() {
                _ if !self.on => 0,
                4 => 0,
                entry => (self.counter + [0, 1, 2, 4, 0, 124, 126, 127][entry]) & 127,
            };
        }
        let high = (self.mod_position & 0x3_f000) + (u32::from(carry) << 12);
        self.mod_position = high & 0x3_f000 | low & 0xfff;
    }

    /// How far the waveform moves every 16 cycles. The chip rounds a positive
    /// product up and centers the factor on 64.
    fn wave_pitch(&self) -> u32 {
        let mut product = self.product();
        if product & 15 != 0 && product & 0x800 == 0 {
            product += 0x20;
        }
        (u32::from(self.pitch) * ((product + 0x400) >> 4 & 0xff)) & 0xf_ffff
    }

    /// The amplifier acts like a low-pass filter near 2 kHz.
    fn tick_filter(&mut self) {
        let target = i32::from(self.sample) * i32::from(self.loudness.min(32));
        let target = FDS_WEIGHTS[usize::from(self.master)] * target;
        self.filtered += ((target - self.filtered) * 27) >> 8;
    }

    pub(crate) fn level(&self) -> i32 {
        self.filtered >> 8
    }
}

crate::state::state!(Envelope {
    control,
    gain,
    elapsed
});
crate::state::state!(FdsSound {
    wave,
    table,
    volume,
    modulator,
    speed,
    pitch,
    wave_halted,
    envelopes_halted,
    position,
    mod_pitch,
    mod_halted,
    mod_forced,
    mod_position,
    counter,
    on,
    writable,
    master,
    loudness,
    sample,
    divider,
    filtered,
});
