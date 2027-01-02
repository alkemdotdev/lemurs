//! Opt-in waveform state. The parent APU owns the CPU-visible counters,
//! DMA and interrupt behavior. This module follows APUChannels.lean and the
//! sampler in APU.lean, including the order of frame clocks and register writes.
use super::{Dmc, SOUNDS, Sound};
use crate::region::Region;

mod stretch;
pub(super) use stretch::LONGEST_STRETCH;

#[derive(Default, Clone, Debug, Eq, PartialEq)]
struct Envelope {
    control: u8,
    start: bool,
    divider: u8,
    decay: u8,
}

impl Envelope {
    fn clock(&mut self) {
        let period = self.control & 15;
        if self.start {
            self.start = false;
            self.divider = period;
            self.decay = 15;
        } else if self.divider > 0 {
            self.divider -= 1;
        } else {
            self.divider = period;
            if self.decay != 0 {
                self.decay -= 1;
            } else if self.control & 32 != 0 {
                self.decay = 15;
            }
        }
    }

    fn level(&self) -> u8 {
        if self.control & 16 == 0 {
            self.decay
        } else {
            self.control & 15
        }
    }
}

#[derive(Default, Clone, Debug, Eq, PartialEq)]
pub(crate) struct Pulse {
    envelope: Envelope,
    period: u16,
    timer: u16,
    phase: u8,
    sweep: u8,
    divider: u8,
    reload: bool,
}

impl Pulse {
    pub(crate) fn write(&mut self, reg: u16, v: u8) {
        match reg {
            0 => self.envelope.control = v,
            1 => {
                self.sweep = v;
                self.reload = true;
            }
            2 => low(&mut self.period, v),
            _ => {
                high(&mut self.period, v);
                self.phase = 0;
                self.envelope.start = true;
            }
        }
    }

    fn target(&self, first: bool) -> u16 {
        let delta = self.period >> (self.sweep & 7);
        if self.sweep & 8 == 0 {
            self.period + delta
        } else {
            self.period - delta - u16::from(first && self.period > delta)
        }
    }

    fn half(&mut self, first: bool) {
        if self.divider == 0
            && self.sweep & 128 != 0
            && self.sweep & 7 != 0
            && self.period >= 8
            && self.target(first) <= 0x7ff
        {
            self.period = self.target(first);
        }
        if self.divider == 0 || self.reload {
            self.divider = (self.sweep >> 4) & 7;
        } else {
            self.divider -= 1;
        }
        self.reload = false;
    }

    fn tick(&mut self) {
        if self.timer == 0 {
            self.timer = self.period;
            self.phase = (self.phase + 1) & 7;
        } else {
            self.timer -= 1;
        }
    }

    /// The level of the high steps. The low steps are always zero.
    fn volume(&self, first: bool, length: u8) -> u8 {
        if length == 0 || self.period < 8 || self.target(first) > 0x7ff {
            0
        } else {
            self.envelope.level()
        }
    }

    fn is_high(&self) -> bool {
        let duty = [0x02u8, 0x06, 0x1e, 0xf9][usize::from(self.envelope.control >> 6)];
        duty >> self.phase & 1 != 0
    }

    fn level(&self, first: bool, length: u8) -> u8 {
        if self.is_high() {
            self.volume(first, length)
        } else {
            0
        }
    }

    /// The level on a chip without a sweep unit, which no period silences.
    pub(crate) fn unswept_level(&self) -> u8 {
        if self.is_high() {
            self.envelope.level()
        } else {
            0
        }
    }

    pub(crate) fn clock_envelope(&mut self) {
        self.envelope.clock();
    }

    pub(crate) fn holds_length(&self) -> bool {
        self.envelope.control & 0x20 != 0
    }
}

#[derive(Default, Clone, Debug, Eq, PartialEq)]
struct Triangle {
    period: u16,
    timer: u16,
    phase: u8,
    control: u8,
    linear: u8,
    reload: bool,
}

impl Triangle {
    fn tick(&mut self, length: bool) {
        if self.timer == 0 {
            self.timer = self.period;
            if self.linear != 0 && length {
                self.phase = (self.phase + 1) & 31;
            }
        } else {
            self.timer -= 1;
        }
    }

    fn quarter(&mut self) {
        if self.reload {
            self.linear = self.control & 127;
            self.reload = self.control & 128 != 0;
        } else {
            self.linear = self.linear.saturating_sub(1);
        }
    }

    // A stopped triangle holds its last DAC step.
    fn level(&self) -> u8 {
        if self.phase < 16 {
            15 - self.phase
        } else {
            self.phase - 16
        }
    }
}

#[derive(Default, Clone, Debug, Eq, PartialEq)]
struct Noise {
    envelope: Envelope,
    period: u16,
    timer: u16,
    shift: u16,
    mode: bool,
}

impl Noise {
    fn tick(&mut self) {
        if self.timer != 0 {
            self.timer -= 1;
            return;
        }
        let feedback = (self.shift ^ (self.shift >> self.tap())) & 1;
        self.shift = (self.shift >> 1) | (feedback << 14);
        self.timer = self.period / 2 - 1;
    }

    fn tap(&self) -> u32 {
        if self.mode { 6 } else { 1 }
    }

    /// The level while bit 0 of the shift register is clear.
    fn volume(&self, length: u8) -> u8 {
        if length != 0 {
            self.envelope.level()
        } else {
            0
        }
    }

    fn level(&self, length: u8) -> u8 {
        if self.shift & 1 == 0 {
            self.volume(length)
        } else {
            0
        }
    }
}

#[derive(Default, Clone, Debug, Eq, PartialEq)]
pub(super) struct Dac {
    pub(super) output: u8,
    pub(super) buffer: u8,
    silent: bool,
    shift: u8,
}

impl Dac {
    fn tick(&mut self, timing: &Dmc) {
        if timing.timer <= 1 {
            self.clock(timing.bits, timing.full && !timing.just_filled);
        }
    }

    /// Play one bit. The last bit of a byte takes the next one if it is ready.
    fn clock(&mut self, bits: u8, ready: bool) {
        // Select by value. Sample bits look random, so a branch on one often misses.
        let up = self.output + if self.output < 126 { 2 } else { 0 };
        let down = self.output - if self.output > 1 { 2 } else { 0 };
        let moved = if self.shift & 1 == 1 { up } else { down };
        self.output = if self.silent { self.output } else { moved };
        if bits == 1 {
            self.shift = self.buffer;
            self.silent = !ready;
        } else {
            self.shift >>= 1;
        }
    }
}

fn low(period: &mut u16, value: u8) {
    *period = (*period & 0x700) | u16::from(value);
}
fn high(period: &mut u16, value: u8) {
    *period = (*period & 255) | (u16::from(value & 7) << 8);
}

#[derive(Clone, Debug, Eq, PartialEq)]
pub(super) struct Audio {
    region: Region,
    sound: &'static Sound,
    pulse1: Pulse,
    pulse2: Pulse,
    triangle: Triangle,
    noise: Noise,
    pub(super) dmc: Dac,
    phase: u32,
    pub(super) samples: Vec<i16>,
}

impl Audio {
    pub(super) fn reset(&mut self) {
        self.triangle.phase = 0;
        self.dmc.output &= 1;
        self.dmc.shift = 0;
        self.dmc.buffer = 0;
        self.dmc.silent = true;
    }

    pub(super) fn new(region: Region, get_first: bool) -> Self {
        let sound = &SOUNDS[region as usize];
        let mut audio = Self {
            region,
            sound,
            pulse1: Pulse::default(),
            pulse2: Pulse::default(),
            triangle: Triangle {
                phase: 15,
                ..Default::default()
            },
            noise: Noise {
                shift: 1,
                period: sound.noise_periods[0],
                ..Default::default()
            },
            dmc: Dac {
                silent: true,
                ..Default::default()
            },
            phase: 0,
            samples: Vec::with_capacity(980),
        };
        // The alternate boot alignment clocks one APU edge before CPU cycle
        // zero. This changes waveform phase, not the sample clock.
        if !get_first {
            audio.timers(true, false);
        }
        audio
    }

    fn timers(&mut self, even: bool, tri_length: bool) {
        self.triangle.tick(tri_length);
        if even {
            self.pulse1.tick();
            self.pulse2.tick();
            self.noise.tick();
        }
    }

    pub(super) fn tick(
        &mut self,
        even: bool,
        tri_length: bool,
        quarter: bool,
        half: bool,
        dmc: &Dmc,
        write: Option<(u16, u8)>,
    ) {
        self.timers(even, tri_length);
        self.dmc.tick(dmc);
        if quarter {
            self.pulse1.envelope.clock();
            self.pulse2.envelope.clock();
            self.noise.envelope.clock();
            self.triangle.quarter();
        }
        if half {
            self.pulse1.half(true);
            self.pulse2.half(false);
        }
        if let Some((addr, v)) = write {
            match addr {
                0x4000..=0x4003 => self.pulse1.write(addr & 3, v),
                0x4004..=0x4007 => self.pulse2.write(addr & 3, v),
                0x4008 => self.triangle.control = v,
                0x400a => low(&mut self.triangle.period, v),
                0x400b => {
                    high(&mut self.triangle.period, v);
                    self.triangle.reload = true;
                }
                0x400c => self.noise.envelope.control = v,
                0x400e => {
                    self.noise.mode = v & 128 != 0;
                    self.noise.period = self.sound.noise_periods[usize::from(v & 15)];
                }
                0x400f => self.noise.envelope.start = true,
                _ => {}
            }
        }
    }

    pub(super) fn sample(&mut self, lengths: [u8; 4]) {
        // A sample sees updated length gates and any write latched on this cycle.
        self.phase += self.sound.cycle_parts;
        if self.phase >= self.sound.sample_parts {
            self.phase -= self.sound.sample_parts;
            self.samples.push(self.output(lengths));
        }
    }

    #[inline]
    fn output(&self, lengths: [u8; 4]) -> i16 {
        mix(
            self.pulse1.level(true, lengths[0]) + self.pulse2.level(false, lengths[1]),
            self.triangle.level(),
            self.noise.level(lengths[3]),
            self.dmc.output,
        )
    }
}

impl Audio {
    /// Take one pulse from another state, except for its period. Both states have just
    /// passed the same cycle, which may have ended with a sample.
    pub(super) fn keep_pulse(&mut self, second: bool, old: Self, lengths: [u8; 4]) {
        let sampled = self.phase < self.sound.cycle_parts;
        let (new, old) = if second {
            (&mut self.pulse2, old.pulse2)
        } else {
            (&mut self.pulse1, old.pulse1)
        };
        *new = Pulse {
            period: new.period,
            ..old
        };
        if sampled {
            self.samples.pop();
            self.samples.push(self.output(lengths));
        }
    }

    /// Add the level of a source after each of the last `cycles` that took a sample.
    pub(super) fn mix_in(&mut self, cycles: u32, mut source: impl FnMut(u32) -> i32) {
        let Sound {
            cycle_parts,
            sample_parts,
            ..
        } = *self.sound;
        // Turn the sample clock back to find the samples again.
        let parts = cycles * cycle_parts;
        let start = (self.phase + sample_parts - parts % sample_parts) % sample_parts;
        let count = ((start + parts) / sample_parts) as usize;
        let first = self.samples.len() - count;
        let (mut passed, mut due) = (0, sample_parts - start);
        for sample in &mut self.samples[first..] {
            let cycle = due.div_ceil(cycle_parts);
            *sample = blend(*sample, source(cycle - passed));
            passed = cycle;
            due += sample_parts;
        }
        source(cycles - passed);
    }
}

/// Mirrors `APU.blend`. The console's half of the sum has lost its lowest bit.
fn blend(console: i16, cartridge: i32) -> i16 {
    let sum = i32::from(console) + (cartridge >> 1);
    sum.clamp(i16::MIN.into(), i16::MAX.into()) as i16
}

// APU.Channels.mix rounds each DAC group before scaling the sum to mono PCM.
// Whole stretches look both groups up in generated tables. Single ticks keep
// the formula, so that comparing the two also checks the tables.
fn mix(pulse: u8, triangle: u8, noise: u8, dmc: u8) -> i16 {
    let p = u64::from(pulse);
    let pd = 20 * (8128 + 100 * p);
    let pulse = (9588 * 13107 * p + pd / 2) / pd;
    let tnd = u64::from(triangle) * (12241 * 22638)
        + u64::from(noise) * (8227 * 22638)
        + u64::from(dmc) * (8227 * 12241);
    let td = 20 * (8227 * 12241 * 22638 + 100 * tnd);
    ((pulse + (15979 * 13107 * tnd + td / 2) / td) >> 1) as i16
}

#[cfg(test)]
impl Audio {
    /// Name what a wait has to get right about the channels.
    pub(super) fn classify(
        &self,
        lengths: [u8; 4],
        cycles: u32,
        mut note: impl FnMut(&'static str, bool),
    ) {
        let pulses = [
            self.pulse1.volume(true, lengths[0]),
            self.pulse2.volume(false, lengths[1]),
        ];
        let noise = self.noise.volume(lengths[3]) != 0 && cycles > 1000;
        let moving = self.triangle.linear != 0 && lengths[2] != 0;
        note("one pulse", (pulses[0] != 0) != (pulses[1] != 0));
        note("both pulses", pulses[0] != 0 && pulses[1] != 0);
        note(
            "timer above its period",
            self.pulse1.timer > self.pulse1.period,
        );
        note(
            "triangle faster than a sample",
            moving && self.triangle.period < 36,
        );
        note(
            "triangle slower than a sample",
            moving && self.triangle.period >= 37,
        );
        note("triangle held", !moving && self.triangle.phase != 15);
        note(
            "noise faster than a sample",
            noise && self.noise.period < 36,
        );
        note(
            "noise slower than a sample",
            noise && self.noise.period >= 37,
        );
        note("short noise", noise && self.noise.mode);
        note("sample bits playing", !self.dmc.silent);
    }
}

crate::state::state!(Envelope {
    control,
    start,
    divider,
    decay
});
crate::state::state!(Pulse {
    envelope,
    period,
    timer,
    phase,
    sweep,
    divider,
    reload
});
crate::state::state!(Triangle {
    period,
    timer,
    phase,
    control,
    linear,
    reload
});
crate::state::state!(Noise {
    envelope,
    period,
    timer,
    shift,
    mode
});
crate::state::state!(Dac {
    output,
    buffer,
    silent,
    shift
});
// The samples belong to the picture that has ended.
crate::state::state!(Audio { pulse1, pulse2, triangle, noise, dmc, phase; region, sound, samples });

#[cfg(test)]
mod tests {
    use super::super::*;

    /// Mirror Accelerator/Apu.lean's seeded input and return the PCM words.
    /// With whole waits, advance only when an access or a predicted fetch is due.
    fn play(region: Region, get_first: bool, spread: u32, whole_waits: bool) -> Vec<i16> {
        let mut apu = Apu::for_region(region, get_first);
        apu.enable_audio();
        let mut seed = 71329u32;
        let (mut waited, mut halt) = (0, None);
        for _ in 0..3 * 13125 {
            seed = seed.wrapping_mul(1664525).wrapping_add(1013904223);
            let value = (seed >> 16) as u8;
            let access = seed % spread;
            if !whole_waits || access < 24 || halt.is_some_and(|at| at <= waited) {
                apu.advance(waited);
                waited = 0;
                match access {
                    0..20 => apu.write(0x4000 + ((seed >> 8) % 24) as u16, value),
                    20..24 => {
                        apu.read_status(value);
                    }
                    _ if apu.fetch().is_some() => apu.supply(value),
                    _ => {}
                }
                halt = apu.cycles_to_halt();
            }
            if whole_waits {
                waited += 1;
            } else {
                apu.tick();
            }
        }
        apu.advance(waited);
        apu.samples().to_vec()
    }

    #[test]
    fn matches_lean_after_reads_writes_and_sample_dma() {
        // Each array comes from the Lean model and is absent from the release binary.
        use Region::{Dendy, Ntsc, Pal};
        for (region, get_first, spread, expected) in [
            (Ntsc, true, 100, &GET_AUDIO[..]),
            (Ntsc, false, 100, &PUT_AUDIO),
            (Ntsc, true, 2000, &GET_SPARSE_AUDIO),
            (Ntsc, false, 2000, &PUT_SPARSE_AUDIO),
            (Pal, true, 100, &PAL_AUDIO),
            (Pal, false, 2000, &PAL_SPARSE_AUDIO),
            (Dendy, false, 2000, &DENDY_SPARSE_AUDIO),
        ] {
            for whole_waits in [false, true] {
                let samples = play(region, get_first, spread, whole_waits);
                let case = format!("{region:?}, get first {get_first}, whole waits {whole_waits}");
                assert_eq!(samples.len(), expected.len(), "{case}");
                for (i, (sample, want)) in samples.iter().zip(expected).enumerate() {
                    assert_eq!(sample, want, "{case}, one access in {spread}, sample {i}");
                }
            }
        }
    }

    /// A source whose level is its own age in cycles shows when each sample hears it.
    #[test]
    fn a_source_on_the_cartridge_joins_each_sample_on_its_own_cycle() {
        let play = |steps: &[u32]| {
            let mut apu = Apu::new(true);
            apu.enable_audio();
            let mut age = 0;
            for &cycles in steps.iter().cycle().take_while({
                let mut left = 13125;
                move |&&cycles| {
                    let more = left != 0;
                    left -= cycles.min(left);
                    more
                }
            }) {
                apu.advance(cycles);
                apu.mix_in(cycles, |cycles| {
                    age += cycles;
                    2 * age as i32
                });
            }
            assert_eq!(age, 13125);
            apu.samples().to_vec()
        };
        // The silent console adds nothing. Sample n falls due after 13125 n / 352 cycles.
        let expected: Vec<i16> = (1..=352u32)
            .map(|n| (13125 * n).div_ceil(352) as i16)
            .collect();
        for steps in [&[1][..], &[25], &[7, 100, 1, 17], &[13125]] {
            assert_eq!(play(steps), expected, "steps of {steps:?} cycles");
        }
    }

    #[test]
    fn both_sources_share_a_sample_and_stop_at_its_limits() {
        for (console, cartridge, sum) in [
            (100, 0, 100),
            (100, 7, 103),
            (100, -7, 96),
            (0, -65_536, -32_768),
            (0, -90_000, -32_768),
            (20_000, 70_000, 32_767),
        ] {
            assert_eq!(super::blend(console, cartridge), sum);
        }
    }

    #[test]
    fn a_wait_keeps_sampling_and_preserves_fraction_at_frame_boundary() {
        let mut apu = Apu::new(false);
        apu.enable_audio();
        apu.inhibit = true;
        apu.write(0x4011, 64);
        apu.advance(37);
        assert!(apu.samples().is_empty());
        apu.begin_frame();
        apu.advance(13125 - 37);
        assert_eq!(apu.samples().len(), 352);
        assert!(
            apu.samples()
                .iter()
                .all(|&v| v > 0 && v == apu.samples()[0])
        );
        apu.begin_frame();
        assert!(apu.samples().is_empty());
    }
}
