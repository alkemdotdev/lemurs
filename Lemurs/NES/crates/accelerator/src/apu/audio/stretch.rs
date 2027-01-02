//! Advance all five channels through CPU cycles in which they only count.
//! No frame clock, register write or sample fetch falls inside, so every
//! volume is fixed and a channel's level depends only on how often its
//! divider has clocked. Write down each change of level at the first 48kHz
//! sample that hears it. One pass over the samples then adds them up.
use super::{Audio, Dac, Noise, Pulse, Triangle};
use crate::{
    apu::{DUTY, Dmc, PULSE_MIX, SOUNDS, TND_MIX, TRIANGLE, divider::Divider},
    region::Region,
};

/// The most samples in one stretch. A quarter frame has 200, or 240 on PAL.
const SAMPLES: usize = 256;
/// The most CPU cycles that fit, wherever the sample clock starts. PAL has the
/// longest cycles.
pub(in crate::apu) const LONGEST_STRETCH: u32 = {
    let pal = &SOUNDS[Region::Pal as usize];
    SAMPLES as u32 * pal.sample_parts / pal.cycle_parts
};

/// Parts of the sample clock in a cycle and in a sample. They are constants in the
/// loops below, which divide by them.
const fn cycle_parts(region: Region) -> u32 {
    SOUNDS[region as usize].cycle_parts
}
const fn sample_parts(region: Region) -> u32 {
    SOUNDS[region as usize].sample_parts
}

impl Audio {
    /// Equal to that many rounds of `tick` and `sample`.
    pub(in crate::apu) fn advance(&mut self, cycles: u32, even: bool, lengths: [u8; 4], dmc: &Dmc) {
        use Region::{Dendy, Ntsc, Pal};
        match self.region {
            Ntsc => self
                .play::<{ cycle_parts(Ntsc) }, { sample_parts(Ntsc) }>(cycles, even, lengths, dmc),
            Pal => {
                self.play::<{ cycle_parts(Pal) }, { sample_parts(Pal) }>(cycles, even, lengths, dmc)
            }
            Dendy => self.play::<{ cycle_parts(Dendy) }, { sample_parts(Dendy) }>(
                cycles, even, lengths, dmc,
            ),
        }
    }

    fn play<const CYCLE_PARTS: u32, const SAMPLE_PARTS: u32>(
        &mut self,
        cycles: u32,
        even: bool,
        lengths: [u8; 4],
        dmc: &Dmc,
    ) {
        debug_assert!(cycles <= LONGEST_STRETCH);
        // Either gate stops the triangle's steps but not its divider.
        let moving = self.triangle.linear != 0 && lengths[2] != 0;
        let silent = self.dmc.silent && !dmc.full;
        let levels = self.dmc.run(cycles, dmc);
        let parts = self.phase + cycles * CYCLE_PARTS;
        let samples = (parts / SAMPLE_PARTS) as usize;
        if samples != 0 {
            let mut changes = [0; SAMPLES];
            let mut mixer = Mixer::<CYCLE_PARTS, SAMPLE_PARTS> {
                phase: self.phase,
                changes: &mut changes[..samples],
            };
            let volume = self.pulse1.volume(true, lengths[0]);
            self.pulse1.play(volume, even, &mut mixer);
            let volume = self.pulse2.volume(false, lengths[1]);
            self.pulse2.play(volume, even, &mut mixer);
            self.triangle.play(moving, &mut mixer);
            let volume = self.noise.volume(lengths[3]);
            self.noise.play(volume, even, &mut mixer);
            if silent {
                mixer.hold(DMC_PLACE, self.dmc.output);
            } else {
                mixer.add(DMC_PLACE, dmc.divider(), |clocks| {
                    levels[(clocks as usize).min(LAST_BITS)]
                });
            }
            self.samples.extend(mixer.samples());
        }
        self.phase = parts % SAMPLE_PARTS;
        self.pulse1.run(cycles, even);
        self.pulse2.run(cycles, even);
        self.triangle.run(cycles, moving);
        self.noise.run(cycles, even);
    }
}

/// How the level of the whole chip changes at each sample of a stretch. One
/// word holds every channel, placed like the indices of the two mixer tables.
struct Mixer<'a, const CYCLE_PARTS: u32, const SAMPLE_PARTS: u32> {
    /// The sample clock at the start of the stretch.
    phase: u32,
    changes: &'a mut [u32],
}

const TRIANGLE_PLACE: u32 = 0;
const NOISE_PLACE: u32 = 4;
const DMC_PLACE: u32 = 8;
const PULSE_PLACE: u32 = 16;

impl<const CYCLE_PARTS: u32, const SAMPLE_PARTS: u32> Mixer<'_, CYCLE_PARTS, SAMPLE_PARTS> {
    /// Add a channel that keeps its level.
    fn hold(&mut self, place: u32, level: u8) {
        self.changes[0] = self.changes[0].wrapping_add(u32::from(level) << place);
    }

    /// Add a channel, given its level after n clocks.
    fn add(&mut self, place: u32, divider: Divider, mut level: impl FnMut(u32) -> u8) {
        let mut last = 0;
        let mut hear = |change: &mut u32, clocks| {
            let next = u32::from(level(clocks)) << place;
            *change = change.wrapping_add(next.wrapping_sub(last));
            last = next;
        };
        hear(&mut self.changes[0], 0);
        let every = divider.every * CYCLE_PARTS;
        if every < SAMPLE_PARTS {
            // Many clocks pass between two samples.
            let mut clocks = Clocks::new::<CYCLE_PARTS, SAMPLE_PARTS>(divider, self.phase);
            for change in &mut *self.changes {
                hear(change, clocks.next_sample());
            }
            return;
        }
        // The first sample at or after the cycle of a clock hears it.
        let mut before = self.phase + (divider.first - 1) * CYCLE_PARTS;
        for clocks in 1.. {
            let Some(change) = self.changes.get_mut((before / SAMPLE_PARTS) as usize) else {
                return;
            };
            hear(change, clocks);
            before += every;
        }
    }

    fn samples(&self) -> impl Iterator<Item = i16> {
        let mut levels = 0u32;
        self.changes.iter().map(move |&change| {
            levels = levels.wrapping_add(change);
            let pulses = PULSE_MIX[(levels >> PULSE_PLACE) as usize];
            let others = TND_MIX[levels as usize & (TND_MIX.len() - 1)];
            ((pulses + others) >> 1) as i16
        })
    }
}

/// How often one divider has clocked by each sample instant, scaled up by
/// 2^FRACTION_BITS.
struct Clocks {
    scaled: i64,
    per_sample: i64,
}

const FRACTION_BITS: u32 = 48;

impl Clocks {
    /// Measure the divider in parts of the sample clock, then divide by its period
    /// through a reciprocal. Accelerator/ApuStretch.lean proves both steps, as
    /// long as dividend times divisor stays below 2^FRACTION_BITS.
    fn new<const CYCLE_PARTS: u32, const SAMPLE_PARTS: u32>(divider: Divider, phase: u32) -> Self {
        let cycle = i64::from(CYCLE_PARTS);
        let (first, every) = (i64::from(divider.first), i64::from(divider.every));
        let reciprocal = (1 << FRACTION_BITS) / (cycle * every) + 1;
        let to_sample = i64::from(SAMPLE_PARTS - phase);
        Self {
            scaled: (to_sample - 1 + cycle * (every - first + 1)) * reciprocal,
            per_sample: i64::from(SAMPLE_PARTS) * reciprocal,
        }
    }

    #[inline]
    fn next_sample(&mut self) -> u32 {
        let clocks = (self.scaled >> FRACTION_BITS).max(0);
        self.scaled += self.per_sample;
        clocks as u32
    }
}

/// The pulses and the noise count even cycles only. Describe such a divider in
/// CPU cycles. The next cycle already counts if it is even.
fn every_other(timer: u16, period: u16, even: bool) -> Divider {
    Divider {
        first: 2 * (u32::from(timer) + 1) - u32::from(even),
        every: 2 * u32::from(period),
    }
}

/// The timer that `every_other` describes with that many cycles left.
fn halve(left: u32, even: bool) -> u16 {
    ((left + u32::from(even)) / 2 - 1) as u16
}

impl Pulse {
    fn divider(&self, even: bool) -> Divider {
        every_other(self.timer, self.period + 1, even)
    }

    fn play<const C: u32, const S: u32>(&self, volume: u8, even: bool, mixer: &mut Mixer<C, S>) {
        if volume != 0 {
            let duty = DUTY[usize::from(self.envelope.control >> 6)];
            let wave = duty.rotate_right(u32::from(self.phase));
            mixer.add(PULSE_PLACE, self.divider(even), |clocks| {
                volume * (wave >> (clocks & 7) & 1)
            });
        }
    }

    pub(crate) fn run(&mut self, cycles: u32, even: bool) {
        let (clocks, left) = self.divider(even).run(cycles);
        self.timer = halve(left, even ^ !cycles.is_multiple_of(2));
        self.phase = (u32::from(self.phase) + clocks) as u8 & 7;
    }
}

impl Triangle {
    fn divider(&self) -> Divider {
        Divider {
            first: u32::from(self.timer) + 1,
            every: u32::from(self.period) + 1,
        }
    }

    fn play<const C: u32, const S: u32>(&self, moving: bool, mixer: &mut Mixer<C, S>) {
        if moving {
            let phase = u32::from(self.phase);
            mixer.add(TRIANGLE_PLACE, self.divider(), |clocks| {
                TRIANGLE[(phase + clocks) as usize & 31]
            });
        } else {
            mixer.hold(TRIANGLE_PLACE, self.level());
        }
    }

    fn run(&mut self, cycles: u32, moving: bool) {
        let (clocks, left) = self.divider().run(cycles);
        self.timer = left as u16 - 1;
        if moving {
            self.phase = (u32::from(self.phase) + clocks) as u8 & 31;
        }
    }
}

impl Noise {
    fn divider(&self, even: bool) -> Divider {
        every_other(self.timer, self.period / 2, even)
    }

    fn play<const C: u32, const S: u32>(&self, volume: u8, even: bool, mixer: &mut Mixer<C, S>) {
        if volume != 0 {
            let mut shift = ShiftRegister::new(self);
            mixer.add(NOISE_PLACE, self.divider(even), |clocks| {
                volume * (1 - (shift.after(clocks) & 1) as u8)
            });
        }
    }

    fn run(&mut self, cycles: u32, even: bool) {
        let (clocks, left) = self.divider(even).run(cycles);
        self.timer = halve(left, even ^ !cycles.is_multiple_of(2));
        if clocks != 0 {
            self.shift = ShiftRegister::new(self).after(clocks);
        }
    }
}

/// The next 64 bits that the noise register shifts out.
struct ShiftRegister {
    window: u64,
    passed: u32,
    tap: u32,
}

impl ShiftRegister {
    /// The register holds 15 of them. Each later bit is the sum of the bits 15
    /// and 15 - tap places before it.
    fn new(noise: &Noise) -> Self {
        let tap = noise.tap();
        let mut window = u64::from(noise.shift);
        for known in (15..64).step_by(9) {
            window |= ((window ^ window >> tap) >> (known - 15) & 0x1ff) << known;
        }
        Self {
            window,
            passed: 0,
            tap,
        }
    }

    /// The register after this many clocks. Never ask for fewer than last time.
    #[inline]
    fn after(&mut self, clocks: u32) -> u16 {
        while clocks - self.passed >= 32 {
            // Adding the rule to itself, moved by its own distances, cancels the
            // middle terms and doubles both. Twice gives 60 and 60 - 4 * tap.
            let next = (self.window ^ self.window >> (4 * self.tap)) >> 4;
            self.window = self.window >> 32 | next << 32;
            self.passed += 32;
        }
        (self.window >> (clocks - self.passed)) as u16 & 0x7fff
    }
}

/// The rest of one byte and a buffered one. Without a fetch, silence follows.
const LAST_BITS: usize = 16;

impl Dac {
    /// Return the level after each of the clocks that can still change it.
    fn run(&mut self, cycles: u32, timing: &Dmc) -> [u8; LAST_BITS + 1] {
        let (mut clocks, _) = timing.divider().run(cycles);
        let (mut bits, mut ready) = (timing.bits, timing.full);
        let mut levels = [self.output; LAST_BITS + 1];
        if !self.silent || ready {
            for level in levels.iter_mut().skip(1).take(clocks as usize) {
                self.clock(bits, ready);
                *level = self.output;
                ready &= bits != 1;
                bits = if bits == 1 { 8 } else { bits - 1 };
                clocks -= 1;
            }
        }
        // A silent unit keeps shifting and reloads the same old byte.
        self.shift = match clocks.checked_sub(u32::from(bits)) {
            None => self.shift >> clocks,
            Some(rest) => self.buffer >> (rest % 8),
        };
        levels
    }
}
