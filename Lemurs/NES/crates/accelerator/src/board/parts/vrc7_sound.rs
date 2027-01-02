//! The Konami VRC7's six FM channels. Mirrors `Boards/Parts/VRC7Sound.lean`, which
//! names the sources of every rule.
use super::sound_tables::{
    VRC7_GAIN, VRC7_INSTRUMENTS, VRC7_KEY_LEVELS, VRC7_LOG_SINE, VRC7_MULTIPLES, VRC7_POWER,
};
use crate::apu::Divider;

/// Which of eight turns move the envelope, by the low two bits of its rate.
const TURNS: [u8; 4] = [0xaa, 0xba, 0xee, 0xfe];

/// A new note first fades out the old one. Key off releases the carrier from any
/// stage, so it needs no stage of its own.
#[derive(Clone, Copy, Default, PartialEq, Eq)]
#[cfg_attr(test, derive(Debug))]
enum Stage {
    #[default]
    Damp,
    Attack,
    Decay,
    Sustain,
}

#[cfg_attr(test, derive(Debug))]
#[derive(Clone, PartialEq, Eq)]
struct Operator {
    /// The top 10 of 19 bits select one of 1,024 steps through a sine.
    phase: u32,
    stage: Stage,
    /// The envelope's attenuation in 127 steps of 0.375 dB.
    fade: u32,
}

impl Default for Operator {
    fn default() -> Self {
        Self {
            phase: 0,
            stage: Stage::Damp,
            fade: 127,
        }
    }
}

#[cfg_attr(test, derive(Debug))]
#[derive(Clone, Default, PartialEq, Eq)]
struct Channel {
    /// The registers $10, $20 and $30 of this channel.
    low: u8,
    control: u8,
    voice: u8,
    modulator: Operator,
    carrier: Operator,
    /// The modulator's last two outputs bend its own phase.
    last: i32,
    before: i32,
    output: i32,
}

#[cfg_attr(test, derive(Debug))]
#[derive(Clone, PartialEq, Eq)]
pub(crate) struct Vrc7Sound {
    select: u8,
    custom: [u8; 8],
    held: bool,
    channels: [Channel; 6],
    /// CPU cycles until the next sample.
    wait: u8,
    clock: Clock,
}

/// What all operators share.
#[cfg_attr(test, derive(Debug))]
#[derive(Clone, Default, PartialEq, Eq)]
struct Clock {
    test: u8,
    /// Samples since power-on, which time the envelopes.
    time: u32,
    /// Samples in the current period of each oscillator, 13,440 and 8,192 long.
    tremolo: u32,
    vibrato: u32,
}

impl Default for Vrc7Sound {
    fn default() -> Self {
        Self {
            select: 0,
            custom: [0; 8],
            held: false,
            channels: Default::default(),
            wait: 35,
            clock: Clock::default(),
        }
    }
}

/// What an operator takes from its channel and its instrument.
struct Setting {
    /// Tremolo, vibrato, sustain, key rate scaling and the frequency factor.
    flags: u8,
    /// The attenuation that the envelope adds to.
    base: u32,
    /// Attack and decay, then the level that ends the decay and the release.
    rates: u8,
    tail: u8,
    /// The negative half of the sine is silent.
    half: bool,
    frequency: u32,
    octave: u32,
}

impl Setting {
    /// An envelope's rate from 0 to 63. Higher notes run faster.
    fn rate(&self, nibble: u8) -> u32 {
        if nibble == 0 {
            return 0;
        }
        let key = self.octave << 1 | self.frequency >> 8;
        let key = if self.flags & 0x10 != 0 {
            key
        } else {
            key >> 2
        };
        (u32::from(nibble) * 4 + key).min(63)
    }

    fn attack(&self) -> u32 {
        self.rate(self.rates >> 4)
    }

    /// How far the phase moves in one sample, with up to 14 cents of vibrato.
    fn stride(&self, vibrato: u32) -> u32 {
        let depth = self.frequency >> 6;
        let swing = match vibrato >> 10 & 3 {
            0 => 0,
            2 => depth,
            _ => depth >> 1,
        };
        let twice = 2 * self.frequency;
        let bent = match (self.flags & 0x40, vibrato & 0x1000) {
            (0, _) => twice,
            (_, 0) => twice + swing,
            _ => twice - swing,
        };
        (bent * VRC7_MULTIPLES[usize::from(self.flags & 15)]) << self.octave >> 2
    }
}

fn turn(rate: u32, place: u32) -> u32 {
    u32::from(TURNS[(rate & 3) as usize]) >> (place & 7) & 1
}

/// The fast rates take their turns at this pace instead.
fn fast_turn(rate: u32, time: u32) -> u32 {
    turn(rate, (time & 12) >> 1)
}

/// Steps of 0.375 dB that a decay or release takes at this time.
fn falls(rate: u32, time: u32) -> u32 {
    match rate >> 2 {
        0 => 0,
        group @ 1..13 => {
            let shift = 13 - group;
            if time & ((1 << shift) - 1) != 0 {
                0
            } else {
                turn(rate, time >> shift)
            }
        }
        13 => turn(rate, (time & 12) >> 1 | time & 1),
        14 => 1 + fast_turn(rate, time),
        _ => 2,
    }
}

/// The attack moves by a share of the distance.
fn rises(rate: u32, time: u32, fade: u32) -> u32 {
    if fade == 0 {
        return 0;
    }
    match rate >> 2 {
        0 | 15 => fade,
        group @ 1..12 => {
            let shift = 13 - group;
            if time & ((1 << shift) - 1) & !3 != 0 || turn(rate, time >> shift) == 0 {
                fade
            } else {
                fade - (fade >> 4) - 1
            }
        }
        group => fade - (fade >> (16 - group - fast_turn(rate, time))) - 1,
    }
}

/// The sine of a position among 1,024 steps, as a one's complement number of 12 bits.
fn wave(half: bool, position: u32, attenuation: u32) -> i32 {
    let quarter = if position & 256 != 0 {
        !position & 255
    } else {
        position & 255
    };
    let negative = position & 512 != 0;
    let depth = if half && negative {
        0xfff
    } else {
        u32::from(VRC7_LOG_SINE[quarter as usize]) + 16 * attenuation
    };
    let size = (u32::from(VRC7_POWER[(!depth & 255) as usize]) + 1024) << 1 >> (depth >> 8);
    if negative {
        !(size as i32)
    } else {
        size as i32
    }
}

impl Operator {
    /// A note starts once the carrier has faded out.
    fn start(&mut self, setting: &Setting) {
        self.phase = 0;
        if setting.attack() >= 60 {
            (self.stage, self.fade) = (Stage::Decay, 0);
        } else {
            self.stage = Stage::Attack;
        }
    }

    /// Choose the stage, then move the envelope. `released` is the rate after key
    /// off, which only the carrier has.
    fn fade_step(&mut self, setting: &Setting, time: u32, released: Option<u8>) {
        self.stage = match self.stage {
            Stage::Attack if self.fade == 0 => Stage::Decay,
            Stage::Decay if self.fade >> 3 == u32::from(setting.tail >> 4) => Stage::Sustain,
            stage => stage,
        };
        let falling = match (released, self.stage) {
            (Some(nibble), _) => nibble,
            (None, Stage::Damp) => 12,
            (None, Stage::Attack) => {
                self.fade = rises(setting.attack(), time, self.fade);
                return;
            }
            (None, Stage::Decay) => setting.rates & 15,
            (None, Stage::Sustain) if setting.flags & 0x20 != 0 => return,
            (None, Stage::Sustain) => setting.tail & 15,
        };
        self.fade = (self.fade + falls(setting.rate(falling), time)).min(127);
    }

    fn advance(&mut self, setting: &Setting, clock: &Clock) {
        self.phase = if clock.test & 4 != 0 {
            0
        } else {
            (self.phase + setting.stride(clock.vibrato)) & 0x7_ffff
        };
    }

    /// From 124 up, the envelope turns the operator off.
    fn sound(&self, setting: &Setting, clock: &Clock, bend: i32) -> i32 {
        let fade = if clock.test & 1 != 0 { 0 } else { self.fade };
        if fade >= 124 {
            return 0;
        }
        let tremolo = if setting.flags & 0x80 != 0 {
            clock.tremolo_level()
        } else {
            0
        };
        let position = (self.phase >> 9).wrapping_add(bend as u32) & 1023;
        wave(
            setting.half,
            position,
            (setting.base + fade + tremolo).min(127),
        )
    }
}

impl Clock {
    fn advance(&mut self, held: bool) {
        self.time = self.time.wrapping_add(1);
        let advance = |t: u32, fast: u32, period: u32| {
            if self.test & 2 != 0 {
                0
            } else {
                (t + if self.test & 8 != 0 { fast } else { 1 }) % period
            }
        };
        self.vibrato = advance(self.vibrato, 1024, 8192);
        self.tremolo = if held {
            0
        } else {
            advance(self.tremolo, 64, 13440)
        };
    }

    /// The tremolo's attenuation, a triangle from 0 to 13 and back.
    fn tremolo_level(&self) -> u32 {
        let level = match self.tremolo >> 6 {
            0..7 => 0,
            t @ 7..107 => 1 + (t - 7) / 4,
            107..110 => 26,
            t => 25 - (t - 110) / 4,
        };
        level >> 1
    }
}

impl Channel {
    fn keyed(&self) -> bool {
        self.control & 0x10 != 0
    }

    fn set_control(&mut self, v: u8) {
        if v & 0x10 != 0 && !self.keyed() {
            (self.modulator.stage, self.carrier.stage) = (Stage::Damp, Stage::Damp);
        }
        self.control = v;
    }

    fn settings(&self, patch: &[u8; 8]) -> [Setting; 2] {
        let control = u32::from(self.control);
        let frequency = (control & 1) << 8 | u32::from(self.low);
        let octave = control >> 1 & 7;
        let key_level = (VRC7_KEY_LEVELS[(frequency >> 5) as usize] + 16 * octave).max(112) - 112;
        let bases = [2 * u32::from(patch[2] & 63), 8 * u32::from(self.voice & 15)];
        std::array::from_fn(|i| Setting {
            flags: patch[i],
            base: bases[i]
                + match patch[2 + i] >> 6 {
                    0 => 0,
                    bits => key_level >> (3 - bits),
                },
            rates: patch[4 + i],
            tail: patch[6 + i],
            half: patch[3] & 8 << i != 0,
            frequency,
            octave,
        })
    }

    fn play(&mut self, custom: &[u8; 8], clock: &Clock) {
        let patch = match self.voice >> 4 {
            0 => custom,
            instrument => &VRC7_INSTRUMENTS.as_chunks().0[usize::from(instrument) - 1],
        };
        let [modulator, carrier] = self.settings(patch);
        if self.keyed() && self.carrier.stage == Stage::Damp && self.carrier.fade >= 124 {
            self.modulator.start(&modulator);
            self.carrier.start(&carrier);
        }
        let released = match self.control & 0x30 {
            _ if self.keyed() => None,
            0x20 => Some(5),
            _ if carrier.flags & 0x20 != 0 => Some(carrier.tail & 15),
            _ => Some(7),
        };
        // The modulator ignores key off. Its phase lags the carrier's by one sample.
        self.modulator.fade_step(&modulator, clock.time, None);
        self.carrier.fade_step(&carrier, clock.time, released);
        self.carrier.advance(&carrier, clock);
        let bend = match patch[3] & 7 {
            0 => 0,
            feedback => (self.last + self.before) >> (8 - feedback),
        };
        self.before = self.last;
        self.last = self.modulator.sound(&modulator, clock, bend) >> 1;
        self.modulator.advance(&modulator, clock);
        self.output = self.carrier.sound(&carrier, clock, 2 * self.last) >> 4;
    }
}

impl Vrc7Sound {
    /// Port 0 selects a register, port 1 writes it and port 2 drives the reset pin.
    pub(crate) fn send(&mut self, port: u32, value: u32) {
        match port {
            0 if !self.held => self.select = value as u8,
            1 if !self.held => self.write(value as u8),
            2 if value == 0 => self.held = false,
            2 => {
                *self = Self {
                    held: true,
                    wait: self.wait,
                    clock: Clock {
                        test: 0,
                        tremolo: 0,
                        ..self.clock
                    },
                    ..Self::default()
                }
            }
            _ => {}
        }
    }

    fn write(&mut self, v: u8) {
        let i = usize::from(self.select & 15);
        match self.select {
            0..8 => self.custom[i] = v,
            15 => self.clock.test = v & 15,
            _ if i >= 6 => {}
            0x10..0x20 => self.channels[i].low = v,
            0x20..0x30 => self.channels[i].set_control(v),
            0x30..0x40 => self.channels[i].voice = v,
            _ => {}
        }
    }

    pub(crate) fn advance(&mut self, cycles: u32) {
        let (samples, left) = Divider {
            first: u32::from(self.wait) + 1,
            every: 36,
        }
        .run(cycles);
        self.wait = left as u8 - 1;
        for _ in 0..samples {
            self.clock.advance(self.held);
            if !self.held {
                for channel in &mut self.channels {
                    channel.play(&self.custom, &self.clock);
                }
            }
        }
    }

    /// The amplifier clips two channels at full volume.
    pub(crate) fn level(&self) -> i32 {
        let sum: i32 = self.channels.iter().map(|channel| channel.output).sum();
        VRC7_GAIN * sum.clamp(-510, 510)
    }
}

crate::state::state_enum!(Stage: Damp, Attack, Decay, Sustain);
crate::state::state!(Operator { phase, stage, fade });
crate::state::state!(Channel {
    low,
    control,
    voice,
    modulator,
    carrier,
    last,
    before,
    output
});
crate::state::state!(Clock {
    test,
    time,
    tremolo,
    vibrato
});
crate::state::state!(Vrc7Sound {
    select,
    custom,
    held,
    channels,
    wait,
    clock
});
