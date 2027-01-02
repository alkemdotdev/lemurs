//! A fresh, deterministic TetaNES instance for frame-by-frame NES replay.
pub mod diagnostics;
mod frame_end;
mod instruction;
pub use frame_end::FrameEnd;
use std::io::Cursor;
use tetanes_core::{
    common::NesRegion,
    control_deck::{Clocked, Config, ControlDeck, HeadlessMode},
    input::{JoypadBtnState, Player},
    prelude::RamState,
    video::VideoFilter,
};

/// A frame failed or the core did not report a completed display frame.
#[derive(Debug)]
pub enum StepError {
    Core(tetanes_core::control_deck::Error),
    Incomplete(Clocked),
}
impl std::fmt::Display for StepError {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        match self {
            Self::Core(e) => write!(f, "{e}"),
            Self::Incomplete(state) => write!(f, "incomplete frame: {state:?}"),
        }
    }
}
impl std::error::Error for StepError {}

/// Reusable video output. TetaNES writes RGB and expects the initial alpha to stay opaque.
#[derive(Default)]
pub struct Frame {
    pixels: tetanes_core::video::Frame,
    /// The number of the picture that `pixels` shows. Zero when unknown.
    shown: u64,
}

const WIDTH: usize = 256;

/// One byte copied to eight pixels.
const EACH: u64 = 0x0101_0101_0101_0101;

/// Two neighboring opaque pixels.
type Pair = [[u8; 4]; 2];

/// Every pair of the 64 colors under each of the 8 emphasis settings. The left
/// color takes the low six bits of the index.
static PAIRS: [[Pair; 4096]; 8] = {
    let triples = Frame::NTSC_PALETTE.as_chunks::<3>().0;
    let mut pairs = [[[[u8::MAX; 4]; 2]; 4096]; 8];
    let mut i = 0;
    while i < 8 * 4096 {
        let bank = i >> 12;
        let [r, g, b] = triples[bank << 6 | i & 63];
        pairs[bank][i & 4095][0] = [r, g, b, u8::MAX];
        let [r, g, b] = triples[bank << 6 | i >> 6 & 63];
        pairs[bank][i & 4095][1] = [r, g, b, u8::MAX];
        i += 1;
    }
    pairs
};

impl Frame {
    /// TetaNES Pixellate RGB triples indexed by the 6-bit color and 3 emphasis bits.
    pub const NTSC_PALETTE: &'static [u8] = tetanes_core::ppu::Ppu::NTSC_PALETTE;

    /// Convert separate color and emphasis planes using the same palette as the deck.
    /// To convert many pictures in a row, ask the machine what is new in each of them
    /// and call `render_changes`.
    pub fn render_planes(&mut self, colors: &[u8], emphasis: &[u8]) -> Result<(), &'static str> {
        self.render_changes(colors, emphasis, 0, 0, &[u32::MAX; 240])
    }

    /// Convert the planes of a machine that numbers its pictures. If this frame
    /// shows picture `last`, convert only what the machine reports as new in each
    /// of the `rows`. One bit stands for eight pixels, leftmost lowest.
    pub fn render_changes(
        &mut self,
        colors: &[u8],
        emphasis: &[u8],
        last: u64,
        picture: u64,
        rows: &[u32],
    ) -> Result<(), &'static str> {
        let pixels = self.pixels.as_array_mut().as_chunks_mut::<4>().0;
        if [colors.len(), emphasis.len(), WIDTH * rows.len()] != [pixels.len(); 3] {
            return Err("expected one color and emphasis byte per 256 × 240 pixel");
        }
        let known = last != 0 && last == self.shown;
        // A refused picture leaves a mixture of two.
        self.shown = 0;
        for (y, &new) in rows.iter().enumerate() {
            let new = if known { new } else { u32::MAX };
            if new == 0 {
                continue;
            }
            let row = WIDTH * y..WIDTH * (y + 1);
            let (pixels, colors) = (&mut pixels[row.clone()], &colors[row.clone()]);
            let banks = &emphasis[row];
            if new.count_ones() < 16 && show_cells(new, pixels, colors, banks)? {
                continue;
            }
            // Many neighbors take less time together. Convert all from the first to the last.
            let (left, right) = (8 * new.trailing_zeros(), 8 * new.leading_zeros());
            let here = left as usize..WIDTH - right as usize;
            let (row, colors) = (&mut pixels[here.clone()], &colors[here.clone()]);
            let banks = &banks[here];
            let used = colors.iter().fold(0, |bits, color| bits | color);
            let changed = (banks.iter()).fold(0, |bits, bank| bits | (bank ^ banks[0]));
            if used >= 64 || (banks[0] | changed) >= 8 {
                return Err(WRONG);
            }
            if changed == 0 {
                show(row, colors, banks[0]);
                continue;
            }
            // A register write changed the emphasis in the middle of this row.
            let mut start = 0;
            for run in banks.chunk_by(|left, right| left == right) {
                let here = start..start + run.len();
                show(&mut row[here.clone()], &colors[here.clone()], run[0]);
                start = here.end;
            }
        }
        self.shown = picture;
        Ok(())
    }

    pub fn rgba(&self) -> &[u8] {
        self.pixels.as_slice()
    }
}

const WRONG: &str = "expected a 6-bit NES color and 3-bit emphasis";

/// Convert only the new cells of eight pixels in a row. Return false if the emphasis
/// changes inside one of them.
#[inline(always)]
fn show_cells(
    new: u32,
    pixels: &mut [[u8; 4]],
    colors: &[u8],
    emphasis: &[u8],
) -> Result<bool, &'static str> {
    let pixels = pixels.as_chunks_mut::<8>().0;
    let [colors, banks] = [colors, emphasis].map(|row| row.as_chunks::<8>().0);
    let (mut left, mut wrong, mut mixed) = (new, 0, false);
    while left != 0 {
        let column = left.trailing_zeros() as usize;
        left &= left - 1;
        let [color, bank] = [colors[column], banks[column]].map(u64::from_le_bytes);
        wrong |= color & (0xc0 * EACH) | bank & (0xf8 * EACH);
        mixed |= bank != (bank & 7) * EACH;
        show_eight(&mut pixels[column], color, &PAIRS[(bank & 7) as usize]);
    }
    if wrong != 0 { Err(WRONG) } else { Ok(!mixed) }
}

/// Look up eight 6-bit colors, two at a time.
#[inline(always)]
fn show_eight(pixels: &mut [[u8; 4]; 8], colors: u64, pairs: &[Pair; 4096]) {
    // Squeeze both colors of each pair into twelve bits.
    let index = colors & 0x003f_003f_003f_003f | colors >> 2 & 0x0fc0_0fc0_0fc0_0fc0;
    for (i, pair) in pixels.as_chunks_mut::<2>().0.iter_mut().enumerate() {
        *pair = pairs[(index >> (16 * i)) as usize & 4095];
    }
}

/// Look up the pixels of some 6-bit colors.
fn show(pixels: &mut [[u8; 4]], colors: &[u8], emphasis: u8) {
    let pairs = &PAIRS[usize::from(emphasis)];
    let (pixels, last) = pixels.as_chunks_mut::<8>();
    let (colors, rest) = colors.as_chunks::<8>();
    for (pixels, colors) in pixels.iter_mut().zip(colors) {
        show_eight(pixels, u64::from_le_bytes(*colors), pairs);
    }
    for (pixel, color) in last.iter_mut().zip(rest) {
        *pixel = pairs[usize::from(*color)][0];
    }
}

/// A cold-loaded NES with zero RAM, NTSC timing and Pixellate video. Audio is opt-in.
#[derive(Clone)]
pub struct Nes(ControlDeck);

impl Nes {
    /// Load a cartridge into a fresh machine without persistent SRAM.
    pub fn new(rom: &[u8]) -> Result<Self, tetanes_core::control_deck::Error> {
        Self::load(rom, HeadlessMode::NO_AUDIO)
    }

    /// Sample rate of the optional mono output.
    pub const AUDIO_RATE_HZ: u32 = 48_000;

    /// Use the same power-on state as new() with the audio mixer enabled.
    pub fn with_audio(rom: &[u8]) -> Result<Self, tetanes_core::control_deck::Error> {
        let mut nes = Self::load(rom, HeadlessMode::empty())?;
        nes.0.set_sample_rate(Self::AUDIO_RATE_HZ as f32);
        Ok(nes)
    }

    /// Samples of the most recent frame. Empty when audio mixing is disabled.
    pub fn audio_samples(&self) -> &[f32] {
        self.0.audio_samples()
    }

    fn load(rom: &[u8], mode: HeadlessMode) -> Result<Self, tetanes_core::control_deck::Error> {
        let mut deck = ControlDeck::with_config(
            Config::default()
                .with_sram_dir(None)
                .with_region(NesRegion::Ntsc)
                .with_ram_state(RamState::AllZeros)
                .with_headless_mode(mode)
                .with_filter(VideoFilter::Pixellate),
        );
        deck.load_rom("cartridge", &mut Cursor::new(rom))?;
        Ok(Self(deck))
    }

    /// Continue from the same cold start with low-level debugger controls.
    pub fn into_deck(self) -> ControlDeck {
        self.0
    }

    /// Apply raw port-one buttons for one complete frame; port two is neutral.
    pub fn step(&mut self, port1: u8) -> Result<(), StepError> {
        self.0.joypad_mut(Player::One).buttons = JoypadBtnState::from_bits_retain(port1.into());
        self.0.joypad_mut(Player::Two).buttons = JoypadBtnState::empty();
        match self.0.clock_frame().map_err(StepError::Core)? {
            Clocked::Complete => Ok(()),
            other => Err(StepError::Incomplete(other)),
        }
    }

    /// Inspect the CPU address space without advancing the machine or triggering reads.
    pub fn peek(&self, address: u16) -> u8 {
        self.0.bus().peek(address)
    }

    /// Press Reset without loading a new cartridge or clearing RAM.
    pub fn soft_reset(&mut self) {
        self.0.reset(tetanes_core::common::ResetKind::Soft);
    }

    /// Borrow the internal work RAM after the most recent completed frame.
    pub fn wram(&self) -> &[u8] {
        self.0.wram()
    }

    /// Borrow the 256×240 PPU values before RGB conversion. Upper bits
    /// can carry color emphasis. Preserve them when comparing raw output.
    pub fn frame_buffer_raw(&self) -> &[u16] {
        self.0.frame_buffer_raw()
    }

    /// Copy the current pixels into a reusable buffer from a read-only validator.
    pub fn frame_buffer_into(&self, output: &mut Frame) {
        output.shown = 0;
        self.0.frame_buffer_into(output.pixels.as_array_mut());
    }

    /// Render and borrow the current RGBA frame only when requested.
    pub fn frame_buffer(&mut self) -> &[u8] {
        self.0.frame_buffer()
    }
}

impl diagnostics::Console for Nes {
    fn step(&mut self) -> Result<(), String> {
        self.step(0).map_err(|e| e.to_string())
    }

    fn peek(&mut self, address: u16) -> Option<u8> {
        Some(Nes::peek(self, address))
    }

    fn reset(&mut self) -> bool {
        self.soft_reset();
        true
    }
}

/// State-only playback. TetaNES keeps a backing buffer even when it skips
/// drawing. Never expose those stale pixels as a completed frame.
pub struct Headless {
    nes: Nes,
}

impl Headless {
    pub fn new(rom: &[u8]) -> Result<Self, tetanes_core::control_deck::Error> {
        let nes = Nes::load(rom, HeadlessMode::NO_VIDEO | HeadlessMode::NO_AUDIO)?;
        Ok(Self { nes })
    }

    /// Advance a full frame and return only CPU work RAM.
    pub fn step(&mut self, port1: u8) -> Result<&[u8], StepError> {
        self.nes.step(port1)?;
        Ok(self.nes.wram())
    }

    /// Check the active PPU and audio mixer flags after loading the cartridge.
    pub fn output_disabled(&self) -> bool {
        let bus = self.nes.0.bus();
        bus.ppu.skip_rendering && bus.apu.skip_mixing
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    // Original NROM program: poll port one A and increment a byte continuously.
    fn cartridge() -> Vec<u8> {
        let mut rom = vec![0; 16 + 16384 + 8192];
        rom[..6].copy_from_slice(b"NES\x1a\x01\x01");
        let program = [
            0xa9, 1, 0x8d, 0x16, 0x40, 0xa9, 0, 0x8d, 0x16, 0x40, 0xad, 0x16, 0x40, 0x29, 1, 0x85,
            1, 0xe6, 0, 0x4c, 0, 0x80,
        ];
        rom[16..16 + program.len()].copy_from_slice(&program);
        for offset in [0x3ffa, 0x3ffc, 0x3ffe] {
            rom[16 + offset..16 + offset + 2].copy_from_slice(&[0x00, 0x80]);
        }
        rom
    }
    #[test]
    fn split_planes_match_pixellate_for_all_512_colors() {
        let raw = std::array::from_fn(|i| (i % 512) as u16);
        let mut reference = Frame::default();
        tetanes_core::video::Video::decode_buffer(&raw, reference.pixels.as_array_mut());
        let mut colors = raw.iter().map(|p| (p & 63) as u8).collect::<Vec<_>>();
        let mut banks = raw.iter().map(|p| (p >> 6) as u8).collect::<Vec<_>>();
        let mut out = Frame::default();
        out.render_planes(&colors, &banks).unwrap();
        assert!(out.rgba() == reference.rgba());
        assert!(out.render_planes(&colors[1..], &banks).is_err());
        assert!(out.render_planes(&colors, &banks[1..]).is_err());
        colors[0] = 64;
        assert!(out.render_planes(&colors, &banks).is_err());
        colors[0] = 0;
        banks[0] = 8;
        assert!(out.render_planes(&colors, &banks).is_err());
    }

    #[test]
    fn rows_of_one_emphasis_match_pixellate_for_every_pair_of_colors() {
        let mut reference = Frame::default();
        let mut out = Frame::default();
        for bank in 0..8 {
            let color = |i: usize| if i & 1 == 0 { i >> 1 } else { i >> 7 } as u16 & 63;
            let raw = std::array::from_fn(|i| color(i) | bank << 6);
            tetanes_core::video::Video::decode_buffer(&raw, reference.pixels.as_array_mut());
            let colors = raw.map(|p| (p & 63) as u8);
            let mut banks = raw.map(|p| (p >> 6) as u8);
            out.render_planes(&colors, &banks).unwrap();
            assert!(out.rgba() == reference.rgba(), "emphasis {bank}");
            banks[300] = bank as u8 | 8;
            assert!(out.render_planes(&colors, &banks).is_err());
        }
    }

    #[test]
    fn a_reused_frame_shows_every_picture_like_a_new_one() {
        let mut seed = 1u32;
        let mut below = |n: usize| {
            seed = seed.wrapping_mul(1_664_525).wrapping_add(1_013_904_223);
            (seed >> 8) as usize % n
        };
        let mut planes = [vec![0x0f; 256 * 240], vec![0; 256 * 240]];
        let mut reused = Frame::default();
        for picture in 1..600 {
            // Change single pixels, pieces of a row and whole pictures in either plane.
            let old = planes.clone();
            let (length, color) = ([1, 9, 256, 4000, 0][below(5)], below(64) as u8);
            let start = below(256 * 240 - length);
            let plane = below(2);
            let color = if plane == 0 { color } else { color & 7 };
            planes[plane][start..start + length].fill(color);
            let is_new = |i: usize| {
                let group = 8 * i..8 * i + 8;
                old.iter()
                    .zip(&planes)
                    .any(|(old, new)| old[group.clone()] != new[group.clone()])
            };
            let mut rows = vec![0; 240];
            for i in (0..32 * 240).filter(|&i| is_new(i)) {
                rows[i / 32] |= 1 << (i % 32);
            }
            let [colors, banks] = &planes;
            let last = picture - 1;
            if picture % 5 == 4 {
                // Nobody looks at this picture, so the next one is all new.
                continue;
            }
            // A refused picture and one from the deck must not count as shown.
            if picture % 7 == 3 {
                let (mut wrong, at) = (colors.clone(), below(colors.len()));
                wrong[..at].fill(color);
                wrong[at] = 64;
                // Refused once, it must be refused again.
                for _ in 0..2 {
                    let all = [u32::MAX; 240];
                    let result = reused.render_changes(&wrong, banks, last, picture, &all);
                    assert!(result.is_err());
                }
            }
            if picture % 50 == 22 {
                Nes::new(&cartridge())
                    .unwrap()
                    .frame_buffer_into(&mut reused);
            }
            let result = reused.render_changes(colors, banks, last, picture, &rows);
            assert_eq!(result, Ok(()));
            let mut fresh = Frame::default();
            fresh.render_planes(colors, banks).unwrap();
            assert!(reused.rgba() == fresh.rgba(), "picture {picture}");
        }
    }

    #[test]
    fn a_frame_converts_only_the_reported_pixels_of_the_next_picture() {
        let (dark, bright, banks) = ([0x0f; 256 * 240], [0x30; 256 * 240], [0; 256 * 240]);
        let mut rows = [0; 240];
        rows[7] = 1 << 3 | 1 << 5;
        let (mut old, mut new) = (Frame::default(), Frame::default());
        old.render_planes(&dark, &banks).unwrap();
        new.render_planes(&bright, &banks).unwrap();
        let reported = |i: usize| i / 256 == 7 && matches!(i % 256 / 8, 3 | 5);
        // Picture 2 follows 1. Neither 0 nor 4 is the picture at hand.
        for (last, all) in [(1, false), (0, true), (4, true)] {
            let mut frame = Frame::default();
            let everything = [u32::MAX; 240];
            frame
                .render_changes(&dark, &banks, 0, 1, &everything)
                .unwrap();
            frame
                .render_changes(&bright, &banks, last, 2, &rows)
                .unwrap();
            for (i, pixel) in frame.rgba().chunks(4).enumerate() {
                let source = if all || reported(i) { &new } else { &old };
                assert_eq!(pixel, &source.rgba()[4 * i..4 * i + 4], "pixel {i}");
            }
        }
        assert!(new.render_changes(&dark, &banks, 0, 1, &rows[1..]).is_err());
    }

    #[test]
    fn audio_is_opt_in_and_reports_one_frame_at_a_time() {
        let rom = cartridge();
        let mut muted = Nes::new(&rom).unwrap();
        let mut audible = Nes::with_audio(&rom).unwrap();
        let mut samples = 0;
        for pad in [0, 1, 128, 0] {
            muted.step(pad).unwrap();
            audible.step(pad).unwrap();
            assert!(muted.audio_samples().is_empty());
            // The first picture starts partway through a frame. Use the
            // CPU clock to account for that and fractional samples.
            samples += audible.audio_samples().len();
            let ideal = audible.frame_end().cycles as f64 * f64::from(Nes::AUDIO_RATE_HZ)
                / f64::from(audible.0.clock_rate());
            assert!(
                (samples as f64 - ideal).abs() < 2.,
                "{samples} samples, expected {ideal}"
            );
            assert_eq!(muted.wram(), audible.wram());
            assert!(muted.frame_buffer_raw() == audible.frame_buffer_raw());
            assert_eq!(muted.frame_end(), audible.frame_end());
        }
    }

    #[test]
    fn headless_keeps_the_same_controller_clock_and_ram() {
        let rom = cartridge();
        let mut video = Nes::new(&rom).unwrap();
        let mut state = Headless::new(&rom).unwrap();
        assert!(state.output_disabled());
        for pad in [0, 1, 1, 0] {
            video.step(pad).unwrap();
            assert_eq!(state.step(pad).unwrap(), video.wram());
            assert_eq!(state.nes.frame_end(), video.frame_end());
        }
        assert!(state.output_disabled());
    }

    #[test]
    fn long_instruction_runs_preserve_dma_timing_and_clock_phase() {
        let mut rom = cartridge();
        // LDA #2 / STA $4014 three times / JMP $8002. The first DMA
        // would cross u32::MAX if stepping retained the old clock origin.
        rom[16..30].copy_from_slice(&[
            0xa9, 2, 0x8d, 0x14, 0x40, 0x8d, 0x14, 0x40, 0x8d, 0x14, 0x40, 0x4c, 2, 0x80,
        ]);
        for boot in [Nes::new, Nes::new_aligned] {
            let mut control = boot(&rom).unwrap();
            let mut late = boot(&rom).unwrap();
            let bus = late.0.bus_mut();
            bus.cpu.master_clock += 0xffff_f000;
            bus.ppu.master_clock += 0xffff_f000;

            for _ in 0..12 {
                control.0.clock_instr().unwrap();
                assert!(!late.step_instruction().unwrap());
                // Fail before entering a wrapping PPU loop if the guard is removed.
                let a = late.0.bus();
                let b = control.0.bus();
                assert!(a.ppu.master_clock < 0xffff_f000);
                assert_eq!(late.frame_end(), control.frame_end());
                assert_eq!(
                    a.cpu.master_clock - a.ppu.master_clock,
                    b.cpu.master_clock - b.ppu.master_clock
                );
                assert_eq!(a.apu.master_clock, b.apu.master_clock);
                assert_eq!(a.apu.cpu_cycle, b.apu.cpu_cycle);
            }
            assert!(late.frame_end().cycles > 4096);
        }
    }

    #[test]
    fn alignment_only_shifts_phase_and_parity_at_boot() {
        let rom = cartridge();
        let base = Nes::new(&rom).unwrap();
        let mut aligned = Nes::new_aligned(&rom).unwrap();
        assert_eq!(base.frame_end(), aligned.frame_end());
        assert_eq!(
            aligned.0.bus().cpu.master_clock,
            base.0.bus().cpu.master_clock + 1
        );
        assert_eq!(aligned.0.frame_number_raw(), base.0.frame_number_raw() + 1);
        aligned.step(1).unwrap();
        let end = aligned.frame_end();
        assert_eq!(end.scanline, 240);
        assert_eq!(end.p, aligned.0.bus().cpu.status.bits());
        assert_eq!(end, aligned.frame_end());
    }

    #[test]
    fn a_read_only_validator_can_inspect_pixels_at_the_first_pressed_frame() {
        use lemurs_replay::{Decision, Outcome, replay};
        use std::convert::Infallible;
        let rom = cartridge();
        let mut frame = Frame::default();
        let mut inputs = [0, 1, 128].into_iter();
        let result = replay(
            || Nes::new(&rom),
            &mut inputs,
            Nes::step,
            |nes: &Nes, number| {
                let raw = nes.frame_buffer_raw();
                assert_eq!(raw.len(), 256 * 240);
                nes.frame_buffer_into(&mut frame);
                assert_eq!(frame.rgba().len(), raw.len() * 4);
                assert!(
                    frame
                        .rgba()
                        .as_chunks::<4>()
                        .0
                        .iter()
                        .all(|px| px[3] == 255)
                );
                Ok::<_, Infallible>(if nes.wram()[1] == 1 {
                    Decision::Finish(number)
                } else {
                    Decision::Continue
                })
            },
        )
        .unwrap();
        assert_eq!(
            result,
            Outcome::Finished {
                frames: 2,
                score: 2
            }
        );
        assert_eq!(inputs.next(), Some(128));
    }

    #[test]
    fn fresh_machines_reproduce_frames_and_reject_invalid_rom() {
        assert!(Nes::new(b"not a cartridge").is_err());
        let rom = cartridge();
        let mut a = Nes::new(&rom).unwrap();
        let mut b = Nes::new(&rom).unwrap();
        assert_eq!(a.wram(), b.wram());
        let mut out = Frame::default();
        for input in [0, 128, 1, 0] {
            a.step(input).unwrap();
            b.step(input).unwrap();
            assert_eq!(a.wram(), b.wram());
            assert!(a.frame_buffer_raw() == b.frame_buffer_raw());
            a.frame_buffer_into(&mut out);
            assert!(out.rgba() == b.frame_buffer());
            assert_eq!(a.frame_buffer(), b.frame_buffer());
        }
        assert_ne!(a.wram()[0], 0);
        assert_eq!(a.frame_buffer().len(), 256 * 240 * 4);
        a.step(1).unwrap();
        b.step(0).unwrap();
        assert_eq!(a.wram()[1], 1);
        assert_eq!(b.wram()[1], 0);
    }
}
