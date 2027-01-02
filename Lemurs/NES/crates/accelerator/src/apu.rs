//! CPU-visible projection of Lemurs.NES.APU.
//! Length counters, IRQ and sample DMA affect the CPU. The mixer, envelope
//! levels, waveform phases and sample contents feed only the audio output.

mod advance;
mod audio;
mod divider;
use crate::region::Region;
use audio::Audio;
pub(crate) use audio::Pulse;
pub(crate) use divider::Divider;

const HALF: u8 = 1;
const RAISE: u8 = 2;
const WRAP: u8 = 4;
const PULSE: u8 = 8;
const QUARTER: u8 = 16;

include!(concat!(env!("OUT_DIR"), "/apu_generated.rs"));

/// What the top five bits of a fourth channel register load.
pub(crate) fn length(value: u8) -> u8 {
    LENGTHS[usize::from(value >> 3)]
}

/// The pulse half of the mixer for two levels with this sum.
pub(crate) fn pulse_mix(sum: u8) -> i32 {
    PULSE_MIX[usize::from(sum)].into()
}

/// What one region's sound chip does differently, from Lean.
#[derive(Debug, PartialEq, Eq)]
struct Sound {
    dmc_periods: [u16; 16],
    noise_periods: [u16; 16],
    frame_irq_step: u16,
    /// The phases that do more than count, in both modes.
    sequence_steps: [&'static [u16]; 2],
    /// Each CPU cycle adds the first number of parts to the 48 kHz sample clock. A
    /// sample is due at every multiple of the second.
    cycle_parts: u32,
    sample_parts: u32,
}

/// Sample fetch timing survives even when the sample byte is inaudible.
#[cfg_attr(test, derive(Debug))]
#[derive(Clone, Copy, PartialEq, Eq)]
struct Dmc {
    period: u16,
    timer: u16,
    bits: u8,
    start: u16,
    address: u16,
    size: u16,
    remaining: u16,
    load_delay: u8,
    abort_delay: u8,
    full: bool,
    just_filled: bool,
    finishing: bool,
    loop_sample: bool,
    irq_enabled: bool,
    pending: bool,
}

impl Dmc {
    /// The state after reset, when the CPU begins its seven reads on a get or on a put.
    fn new(sound: &Sound, get_first: bool) -> Self {
        Self {
            period: sound.dmc_periods[0],
            timer: TIMER_AFTER_RESET[usize::from(get_first)],
            bits: 8,
            start: 0xc000,
            address: 0xc000,
            size: 1,
            remaining: 0,
            load_delay: 0,
            abort_delay: 0,
            full: false,
            just_filled: false,
            finishing: false,
            loop_sample: false,
            irq_enabled: false,
            pending: false,
        }
    }

    fn restart(&mut self) {
        self.address = self.start;
        self.remaining = self.size;
    }

    fn enable(&mut self, on: bool, even: bool) {
        self.pending = false;
        if on {
            if self.remaining == 0 {
                self.restart();
                self.load_delay = if even { 4 } else { 3 };
            }
            return;
        }

        // Stopping just before a reload can leave a single halt. A fetch
        // already in flight must finish even after status reports zero.
        let delay = if even { 3 } else { 2 };
        if self.remaining != 0 && self.full && self.bits == 1 && self.timer == delay {
            self.abort_delay = delay as u8 + 1;
        }
        self.finishing |= self.remaining != 0
            && self.load_delay == 0
            && (!self.full || (self.bits == 1 && self.timer == 1));
        self.remaining = 0;
        self.load_delay = 0;
    }

    #[inline]
    fn tick(&mut self) {
        self.load_delay = self.load_delay.saturating_sub(1);
        self.abort_delay = self.abort_delay.saturating_sub(1);
        if self.timer > 1 {
            self.timer -= 1;
        } else {
            self.timer = self.period;
            self.bits -= 1;
            if self.bits == 0 {
                self.bits = 8;
                // A simultaneous sample get misses this reload and stays buffered.
                self.full = self.just_filled;
            }
        }
        self.just_filled = false;
    }
}

#[cfg_attr(test, derive(Debug))]
#[derive(Clone, PartialEq, Eq)]
pub(crate) struct Apu {
    sound: &'static Sound,
    region: Region,
    pub(crate) even: bool,
    phase: u16,
    five_step: bool,
    next_five_step: bool,
    reset_delay: u8,
    inhibit: bool,
    frame_irq: bool,
    frame_hold: bool,
    lengths: [u8; 4],
    halted: [bool; 4],
    enabled: u8,
    channel_write: Option<(u16, u8)>,
    dmc: Dmc,
    audio: Option<Box<Audio>>,
}

impl Apu {
    #[cfg(test)]
    fn new(get_first: bool) -> Self {
        Self::for_region(Region::Ntsc, get_first)
    }

    pub(crate) fn for_region(region: Region, get_first: bool) -> Self {
        let sound = &SOUNDS[region as usize];
        Self {
            sound,
            region,
            even: get_first,
            phase: u16::from(!get_first),
            five_step: false,
            next_five_step: false,
            reset_delay: 0,
            inhibit: false,
            frame_irq: false,
            frame_hold: false,
            lengths: [0; 4],
            halted: [false; 4],
            enabled: 0,
            channel_write: None,
            dmc: Dmc::new(sound, get_first),
            audio: None,
        }
    }

    pub(crate) fn enable_audio(&mut self) {
        self.audio = Some(Box::new(Audio::new(self.region, self.even)));
    }

    pub(crate) fn has_audio(&self) -> bool {
        self.audio.is_some()
    }

    pub(crate) fn begin_frame(&mut self) {
        if let Some(audio) = &mut self.audio {
            audio.samples.clear();
        }
    }

    /// Add a source on the cartridge to the samples of the last `cycles`. The source
    /// moves on by the given cycles and returns its level then.
    pub(crate) fn mix_in(&mut self, cycles: u32, source: impl FnMut(u32) -> i32) {
        if let Some(audio) = &mut self.audio {
            audio.mix_in(cycles, source);
        }
    }

    pub(crate) fn samples(&self) -> &[i16] {
        self.audio.as_ref().map_or(&[], |a| a.samples.as_slice())
    }

    /// APU.softReset disables channels without resetting the DMA phase or
    /// the programmed DMC registers. The sequencer takes the requested mode
    /// and the DMC divider starts over.
    pub(crate) fn soft_reset(&mut self) {
        if let Some(audio) = &mut self.audio {
            audio.reset();
        }
        self.enabled = 0;
        self.lengths = [0; 4];
        self.phase = u16::from(!self.even);
        self.reset_delay = 0;
        self.five_step = self.next_five_step;
        self.frame_irq = false;
        self.frame_hold = false;
        self.channel_write = None;
        self.dmc = Dmc {
            period: self.dmc.period,
            start: self.dmc.start,
            size: self.dmc.size,
            loop_sample: self.dmc.loop_sample,
            irq_enabled: self.dmc.irq_enabled,
            ..Dmc::new(self.sound, self.even)
        };
    }

    #[inline]
    pub(crate) fn frame_irq(&self) -> bool {
        self.frame_irq
    }

    /// Start like a clone, which keeps this interrupt to itself until a write to $4017.
    pub(crate) fn mask_frame_interrupt(&mut self) {
        self.inhibit = true;
    }

    #[inline]
    pub(crate) fn irq(&self) -> bool {
        self.frame_irq || self.dmc.pending
    }

    #[inline]
    pub(crate) fn abort_halt(&self) -> bool {
        self.dmc.abort_delay == 1
    }

    #[inline]
    pub(crate) fn fetch(&self) -> Option<u16> {
        let d = &self.dmc;
        ((d.remaining != 0 || d.finishing) && !d.full && d.load_delay == 0).then_some(d.address)
    }

    pub(crate) fn supply(&mut self, value: u8) {
        if self.fetch().is_none() {
            return;
        }
        let d = &mut self.dmc;
        if let Some(audio) = &mut self.audio {
            audio.dmc.buffer = value;
        }
        d.full = true;
        d.just_filled = true;
        if d.finishing {
            d.finishing = false;
            return;
        }
        d.remaining -= 1;
        d.address = d.address.wrapping_add(1) | 0x8000;
        if d.remaining == 0 {
            if d.loop_sample {
                d.restart();
            } else {
                d.pending = d.irq_enabled;
                d.abort_delay = if d.size == 1 && d.bits == 1 && d.timer == 3 {
                    4
                } else {
                    0
                };
            }
        }
    }

    pub(crate) fn write(&mut self, addr: u16, value: u8) {
        let d = &mut self.dmc;
        match addr {
            0x4000..=0x400f => self.channel_write = Some((addr, value)),
            0x4010 => {
                d.period = self.sound.dmc_periods[usize::from(value & 15)];
                d.irq_enabled = value & 0x80 != 0;
                d.loop_sample = value & 0x40 != 0;
                d.pending &= d.irq_enabled;
            }
            0x4011 => {
                if let Some(audio) = &mut self.audio {
                    audio.dmc.output = value & 127;
                }
            }
            0x4012 => d.start = 0xc000 + u16::from(value) * 64,
            0x4013 => d.size = u16::from(value) * 16 + 1,
            0x4015 => {
                self.enabled = value & 15;
                for (i, counter) in self.lengths.iter_mut().enumerate() {
                    if value & (1 << i) == 0 {
                        *counter = 0;
                    }
                }
                d.enable(value & 0x10 != 0, self.even);
            }
            0x4017 => {
                self.inhibit = value & 0x40 != 0;
                self.frame_irq &= !self.inhibit;
                self.frame_hold &= !self.inhibit;
                self.next_five_step = value & 0x80 != 0;
                self.reset_delay = if self.even { 4 } else { 3 };
            }
            _ => {}
        }
    }

    /// What the sequencer does on this cycle besides counting.
    #[inline(always)]
    fn events(&self) -> u8 {
        if self.region == Region::Pal {
            events_2a07(self.phase, self.five_step)
        } else {
            events_2a03(self.phase, self.five_step)
        }
    }

    pub(crate) fn read_status(&mut self, open_bus: u8) -> u8 {
        let pulse = self.events() & PULSE != 0;
        let status = self.frame_irq || self.frame_hold || pulse;
        self.frame_irq = false;
        self.frame_hold = self.even && status;
        let mut bits = (open_bus & 0x20)
            | (u8::from(self.dmc.pending) << 7)
            | (u8::from(status) << 6)
            | (u8::from(self.dmc.remaining != 0) << 4);
        for (i, &counter) in self.lengths.iter().enumerate() {
            bits |= u8::from(counter != 0) << i;
        }
        bits
    }

    #[inline]
    pub(crate) fn tick(&mut self) {
        if self.audio.is_some() {
            self.clock::<true>();
        } else {
            self.clock::<false>();
        }
    }

    // Specialize the ordinary CPU path without waveform work. The triangle
    // timer sees the old length, while the sample sees the updated lengths.
    fn clock<const SOUND: bool>(&mut self) {
        let flags = self.events();
        let reset = self.reset_delay == 1;
        let half = flags & HALF != 0 || (reset && self.next_five_step);
        if SOUND && let Some(audio) = &mut self.audio {
            audio.tick(
                self.even,
                self.lengths[2] != 0,
                flags & QUARTER != 0 || half,
                half,
                &self.dmc,
                self.channel_write,
            );
        }
        self.phase = if reset || flags & WRAP != 0 {
            0
        } else {
            self.phase + 1
        };
        if reset {
            self.five_step = self.next_five_step;
        }
        self.reset_delay = self.reset_delay.saturating_sub(1);
        self.frame_irq |= !self.inhibit && flags & RAISE != 0;
        self.frame_hold &= self.even;
        self.even = !self.even;
        self.dmc.tick();
        if half || self.channel_write.is_some() {
            self.clock_lengths(half);
        }
        if SOUND && let Some(audio) = &mut self.audio {
            audio.sample(self.lengths);
        }
    }

    fn clock_lengths(&mut self, half: bool) {
        // Decide collisions using the old length. The old halt flag also
        // controls this tick when the CPU writes a control register.
        let old = self.lengths;
        if half {
            for (length, halted) in self.lengths.iter_mut().zip(self.halted) {
                if !halted {
                    *length = length.saturating_sub(1);
                }
            }
        }
        if let Some((addr, value)) = self.channel_write.take() {
            let channel = usize::from((addr >> 2) & 3);
            match addr & 3 {
                0 => self.halted[channel] = value & if channel == 2 { 0x80 } else { 0x20 } != 0,
                3 if self.enabled & (1 << channel) != 0 && (!half || old[channel] == 0) => {
                    self.lengths[channel] = LENGTHS[usize::from(value >> 3)];
                }
                _ => {}
            }
        }
    }
}

crate::state::state!(Dmc {
    period,
    timer,
    bits,
    start,
    address,
    size,
    remaining,
    load_delay,
    abort_delay,
    full,
    just_filled,
    finishing,
    loop_sample,
    irq_enabled,
    pending,
});

impl crate::state::State for Apu {
    fn pass(&mut self, tape: &mut impl crate::state::Tape) {
        // The region decides the first two. The caller decides whether there is sound.
        let Self {
            sound: _,
            region: _,
            even,
            phase,
            five_step,
            next_five_step,
            reset_delay,
            inhibit,
            frame_irq,
            frame_hold,
            lengths,
            halted,
            enabled,
            channel_write,
            dmc,
            audio,
        } = self;
        ((even, phase), (five_step, next_five_step)).pass(tape);
        ((reset_delay, inhibit), (frame_irq, frame_hold)).pass(tape);
        ((lengths, halted), (enabled, channel_write)).pass(tape);
        dmc.pass(tape);
        if let Some(audio) = audio {
            audio.pass(tape);
        }
    }
}

#[cfg(test)]
mod advance_tests;
#[cfg(test)]
mod catch_up_tests;

#[cfg(test)]
mod tests {
    use super::*;

    fn advance(s: &mut Apu, cycles: usize) {
        for _ in 0..cycles {
            s.tick();
        }
    }

    #[test]
    fn reset_preserves_dmc_programming_and_dma_phase() {
        for even in [false, true] {
            let mut a = Apu::new(even);
            a.write(0x4010, 0xcf);
            a.write(0x4012, 2);
            a.write(0x4013, 4);
            a.write(0x4015, 31);
            a.write(0x4017, 0x80);
            a.frame_irq = true;
            a.frame_hold = true;
            a.lengths = [2; 4];
            advance(&mut a, 2);
            a.soft_reset();
            assert_eq!((a.even, a.phase), (even, u16::from(!even)));
            assert!(a.five_step && !a.irq());
            assert_eq!(a.read_status(0), 0);
            assert_eq!(a.dmc.timer, TIMER_AFTER_RESET[usize::from(even)]);
            assert_eq!(a.dmc.period, 54);
            assert_eq!((a.dmc.start, a.dmc.size), (0xc080, 65));
            assert!(a.dmc.irq_enabled && a.dmc.loop_sample);
            assert_eq!(a.fetch(), None);
        }
    }

    #[test]
    fn both_boot_phases_fetch_on_the_second_get() {
        for (get_first, delay) in [(true, 4), (false, 3)] {
            let mut s = Apu::new(get_first);
            let timer = s.dmc.timer;
            s.write(0x4010, 0x8f);
            s.write(0x4015, 16);
            advance(&mut s, delay - 1);
            assert_eq!(s.fetch(), None);
            s.tick();
            assert!(s.even);
            assert_eq!(s.phase, 4);
            assert_eq!(s.dmc.timer, timer - delay as u16);
            assert_eq!(s.fetch(), Some(0xc000));
            s.supply(0x55);
            s.tick();
            assert_eq!(s.read_status(0xff), 0xa0);
            assert!(s.irq());
            s.write(0x4010, 0x0f);
            assert!(!s.irq());
        }
    }

    #[test]
    fn inhibited_frame_counter_pulses_without_asserting_irq() {
        for inhibit in [false, true] {
            let mut s = Apu::new(true);
            s.inhibit = inhibit;
            advance(&mut s, 29827);
            let mut status = [0; 4];
            for (i, byte) in status.iter_mut().enumerate() {
                assert_eq!(s.irq(), !inhibit && i != 0);
                *byte = s.read_status(0);
                assert!(!s.irq());
                s.tick();
            }
            assert_eq!(status, [0, 64, 64, if inhibit { 0 } else { 64 }]);
            assert_eq!(s.phase, 1);
        }
    }

    #[test]
    fn half_frame_uses_old_length_and_control() {
        let mut s = Apu::new(true);
        s.write(0x4015, 15);
        s.lengths = [1, 0, 1, 1];
        s.phase = 14912;
        let mut halt = s.clone();
        halt.write(0x4008, 0x80);
        halt.tick();
        assert_eq!(halt.lengths[2], 0);
        assert!(halt.halted[2]);

        let mut blocked = s.clone();
        blocked.write(0x4003, 0x18);
        blocked.tick();
        assert_eq!(blocked.lengths[0], 0);

        s.write(0x4007, 0x18);
        s.tick();
        assert_eq!(s.lengths, [0, 2, 0, 0]);
        s.write(0x4017, 0x80);
        advance(&mut s, 2);
        assert_eq!(s.lengths[1], 2);
        s.tick();
        assert_eq!(s.lengths[1], 1);
        assert!(s.five_step);
        assert_eq!(s.phase, 0);
    }

    #[test]
    fn sample_get_on_shifter_reload_stays_buffered() {
        let mut s = Apu::new(true);
        s.dmc.timer = 1;
        s.dmc.bits = 1;
        s.dmc.remaining = 2;
        s.dmc.address = 0xffff;
        s.supply(0);
        s.tick();
        assert!(s.dmc.full);
        assert_eq!(s.fetch(), None);
        let byte = 8 * usize::from(s.sound.dmc_periods[0]);
        advance(&mut s, byte);
        assert_eq!(s.fetch(), Some(0x8000));
        s.write(0x4010, 0xc0);
        s.write(0x4012, 1);
        s.write(0x4013, 2);
        s.supply(0x55);
        assert_eq!(s.dmc.address, 0xc040);
        assert_eq!(s.dmc.remaining, 33);
        assert!(!s.irq());
    }

    #[test]
    fn stop_before_reload_allows_one_halt_but_no_fetch() {
        for explicit in [false, true] {
            let mut s = Apu::new(true);
            s.dmc.timer = 3;
            s.dmc.bits = 1;
            s.dmc.remaining = 1;
            if explicit {
                s.dmc.full = true;
                s.write(0x4015, 0);
            } else {
                s.supply(0);
            }
            advance(&mut s, 3);
            assert!(s.abort_halt());
            assert_eq!(s.fetch(), None);
            s.tick();
            assert!(!s.abort_halt());
        }
    }

    #[test]
    fn stop_on_reload_finishes_without_loop_or_irq() {
        let mut s = Apu::new(true);
        s.dmc.full = true;
        s.dmc.timer = 1;
        s.dmc.bits = 1;
        s.dmc.remaining = 1;
        s.write(0x4010, 0xc0);
        s.write(0x4015, 0);
        s.tick();
        assert_eq!(s.read_status(0), 0);
        assert_eq!(s.fetch(), Some(0xc000));
        s.supply(0);
        s.tick();
        assert_eq!(s.fetch(), None);
        assert_eq!(s.dmc.remaining, 0);
        assert!(!s.irq());
    }
}
