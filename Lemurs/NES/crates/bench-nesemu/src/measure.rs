//! Keep the timers inside each worker. A cold boot can take a different
//! number of pictures, so synchronize on the cartridge's own interrupt.
use crate::{BASELINE, EVENT_DRIVEN, NATIVE, OutputMode, Sample, libretro::Retro};
use anyhow::{Context, Result, bail, ensure};
use bench_nesemu::markers::{PAD_A, WARM, expected};
use lemurs_nes_accelerator::{Machine, Output};
use lemurs_nes_tetanes::{Frame, Headless, Nes};
use std::{hint::black_box, path::Path, time::Instant};

fn snapshot(ram: &[u8]) -> Result<[u8; 6]> {
    Ok(*ram
        .first_chunk()
        .context("missing the first six bytes of CPU work RAM")?)
}

trait Engine {
    const STATE_ONLY: bool = false;
    fn advance(&mut self) -> Result<[u8; 6]>;
    fn video(&self) -> Result<(u32, u32)> {
        Ok(if Self::STATE_ONLY { (0, 0) } else { (256, 240) })
    }
    fn output(&self) -> (&'static str, f64) {
        (if Self::STATE_ONLY { "State" } else { "PPU" }, 0.)
    }
    fn audio(&self) -> u64 {
        0
    }
    fn reset_peak(&mut self) {}
    fn audio_peak(&self) -> u32 {
        0
    }
}

impl Engine for Nes {
    fn advance(&mut self) -> Result<[u8; 6]> {
        self.step(PAD_A)?;
        black_box(self.frame_buffer_raw());
        snapshot(self.wram())
    }
    fn video(&self) -> Result<(u32, u32)> {
        let p = self.frame_buffer_raw();
        ensure!(
            p.len() == 61440 && p.iter().any(|&x| x != p[0]),
            "blank or missing TetaNES video"
        );
        Ok((256, 240))
    }
}

impl Engine for Machine {
    fn advance(&mut self) -> Result<[u8; 6]> {
        let f = self.run_frame([PAD_A, 0]).map_err(anyhow::Error::msg)?;
        let bytes = snapshot(f.ram)?;
        if bytes == expected(WARM) {
            ensure!(
                f.colors.len() == 61440
                    && f.emphasis.len() == 61440
                    && f.colors.iter().any(|&x| x != f.colors[0]),
                "blank or missing native video"
            );
        }
        black_box(f);
        Ok(bytes)
    }
}

// For RGB benchmarks both Rust engines and TetaNES use the same Pixellate
// palette and keep a full opaque RGBA buffer. The conversion is timed.
fn check_rgb(frame: &Frame) -> Result<(u32, u32)> {
    let pixels = frame.rgba().as_chunks::<4>().0;
    ensure!(
        pixels.len() == 256 * 240 && pixels.iter().any(|&p| p != pixels[0]),
        "blank or incomplete RGB picture"
    );
    Ok((256, 240))
}

struct NativeRgb {
    machine: Machine,
    frame: Frame,
    sound: bool,
    samples: u64,
    peak: u32,
}

impl Engine for NativeRgb {
    fn advance(&mut self) -> Result<[u8; 6]> {
        let f = self
            .machine
            .advance([PAD_A, 0], Output::Changes)
            .map_err(anyhow::Error::msg)?;
        let new = f.changes;
        self.frame
            .render_changes(f.colors, f.emphasis, new.last, new.picture, new.rows)
            .map_err(anyhow::Error::msg)?;
        black_box(self.frame.rgba());
        ensure!(
            f.audio.is_empty() != self.sound,
            "unexpected native audio delivery"
        );
        if self.sound {
            self.samples += f.audio.len() as u64;
            let peak = f.audio.iter().map(|s| s.unsigned_abs()).max().unwrap_or(0);
            self.peak = self.peak.max(peak.into());
        }
        snapshot(f.ram)
    }
    fn video(&self) -> Result<(u32, u32)> {
        check_rgb(&self.frame)
    }
    fn output(&self) -> (&'static str, f64) {
        ("RGBA8888", if self.sound { 48_000. } else { 0. })
    }
    fn audio(&self) -> u64 {
        self.samples
    }
    fn audio_peak(&self) -> u32 {
        self.peak
    }
    fn reset_peak(&mut self) {
        self.peak = 0;
    }
}

struct TetaRgb {
    nes: Nes,
    frame: Frame,
    audio_rate: f64,
    samples: u64,
    peak: u32,
}

// TetaNES supplies normalized mono samples. Scale to signed PCM before
// taking the magnitude so i16::MIN counts as a peak of 32,768.
fn pcm_peak(samples: &[f32]) -> Result<u32> {
    let mut peak = 0;
    for &s in samples {
        ensure!(s.is_finite(), "non-finite TetaNES audio sample");
        let pcm = (s * 32768.).round() as i16;
        peak = peak.max(u32::from(pcm.unsigned_abs()));
    }
    Ok(peak)
}

impl Engine for TetaRgb {
    fn advance(&mut self) -> Result<[u8; 6]> {
        self.nes.step(PAD_A)?;
        self.nes.frame_buffer_into(&mut self.frame);
        black_box(self.frame.rgba());
        let samples = self.nes.audio_samples();
        ensure!(
            samples.is_empty() == (self.audio_rate == 0.),
            "unexpected TetaNES audio output"
        );
        self.samples += samples.len() as u64;
        self.peak = self.peak.max(pcm_peak(samples)?);
        snapshot(self.nes.wram())
    }
    fn video(&self) -> Result<(u32, u32)> {
        check_rgb(&self.frame)
    }
    fn output(&self) -> (&'static str, f64) {
        ("RGBA8888", self.audio_rate)
    }
    fn audio(&self) -> u64 {
        self.samples
    }
    fn reset_peak(&mut self) {
        self.peak = 0;
    }
    fn audio_peak(&self) -> u32 {
        self.peak
    }
}

struct NativeState(Machine);

impl Engine for NativeState {
    const STATE_ONLY: bool = true;

    fn advance(&mut self) -> Result<[u8; 6]> {
        let f = self
            .0
            .advance([PAD_A, 0], Output::State)
            .map_err(anyhow::Error::msg)?;
        ensure!(
            f.colors.is_empty() && f.emphasis.is_empty(),
            "native state-only replay returned video"
        );
        snapshot(f.ram)
    }
}

impl Engine for Headless {
    const STATE_ONLY: bool = true;

    fn advance(&mut self) -> Result<[u8; 6]> {
        ensure!(self.output_disabled(), "TetaNES headless mode is inactive");
        snapshot(self.step(PAD_A)?)
    }
}

impl Engine for Retro {
    fn advance(&mut self) -> Result<[u8; 6]> {
        self.run(PAD_A)?;
        snapshot(self.ram()?)
    }
    fn video(&self) -> Result<(u32, u32)> {
        Retro::video(self)
    }
    fn output(&self) -> (&'static str, f64) {
        (self.video_format(), self.audio_rate())
    }
    fn audio(&self) -> u64 {
        self.audio_frames()
    }
    fn reset_peak(&mut self) {
        Retro::reset_peak(self);
    }
    fn audio_peak(&self) -> u32 {
        Retro::audio_peak(self)
    }
}

fn run(mut core: impl Engine, name: String, frames: u32) -> Result<Sample> {
    let mut warmup = 0;
    loop {
        warmup += 1;
        let got = core.advance()?;
        if got == expected(WARM) {
            break;
        }
        if warmup == 64 {
            bail!("did not reach interrupt {WARM} in 64 pictures, last RAM signature {got:02x?}")
        }
    }
    let audio = core.audio();
    core.reset_peak();
    let start = Instant::now();
    for n in WARM + 1..=WARM + frames {
        let got = core.advance()?;
        let want = expected(n);
        ensure!(
            got == want,
            "interrupt {n}: expected {want:02x?}, got {got:02x?}"
        );
    }
    let elapsed_ns = start.elapsed().as_nanos().try_into()?;
    let audio_frames = core
        .audio()
        .checked_sub(audio)
        .context("audio clock went backwards")?;
    let (width, height) = core.video()?;
    let (format, audio_rate_hz) = core.output();
    Ok(Sample {
        name,
        warmup,
        elapsed_ns,
        width,
        height,
        audio_frames,
        audio_rate_hz,
        audio_peak: core.audio_peak(),
        video_format: format.to_owned(),
    })
}

pub fn worker(
    rom: &[u8],
    frames: u32,
    engine: &str,
    path: Option<&Path>,
    mode: OutputMode,
) -> Result<Sample> {
    match (engine, path) {
        ("native" | "event-driven", None) => {
            let event_driven = engine == "event-driven";
            let name = if event_driven { EVENT_DRIVEN } else { NATIVE };
            let sound = mode == OutputMode::Av;
            let machine = if sound {
                Machine::load_with_audio(rom, event_driven)
            } else if event_driven {
                Machine::load_event_driven(rom)
            } else {
                Machine::load(rom)
            }
            .map_err(anyhow::Error::msg)?;
            match mode {
                OutputMode::State => run(NativeState(machine), name.into(), frames),
                OutputMode::Raw => run(machine, name.into(), frames),
                OutputMode::Rgb | OutputMode::Av => run(
                    NativeRgb {
                        machine,
                        frame: Frame::default(),
                        sound,
                        samples: 0,
                        peak: 0,
                    },
                    name.into(),
                    frames,
                ),
            }
        }
        ("tetanes", None) => match mode {
            OutputMode::State => run(Headless::new(rom)?, BASELINE.into(), frames),
            OutputMode::Raw => run(Nes::new(rom)?, BASELINE.into(), frames),
            OutputMode::Rgb | OutputMode::Av => {
                let (nes, audio_rate) = if mode == OutputMode::Av {
                    (Nes::with_audio(rom)?, f64::from(Nes::AUDIO_RATE_HZ))
                } else {
                    (Nes::new(rom)?, 0.)
                };
                run(
                    TetaRgb {
                        nes,
                        audio_rate,
                        frame: Frame::default(),
                        samples: 0,
                        peak: 0,
                    },
                    BASELINE.into(),
                    frames,
                )
            }
        },
        ("libretro", Some(file)) => {
            ensure!(
                mode != OutputMode::Raw,
                "libretro does not expose raw NES color codes"
            );
            // SAFETY: only an explicit --core path supplied as trusted native code
            // reaches this worker. Load exactly one ABI-compatible core per process.
            let mut core = unsafe { Retro::load(file, rom) }?;
            core.set_output(mode != OutputMode::State, mode == OutputMode::Av)?;
            let name = core.name();
            let hz = core.fps();
            ensure!(
                (59.9..60.3).contains(&hz),
                "{name} reported {hz} frames/s, expected NTSC"
            );
            run(core, name, frames)
        }
        _ => bail!("invalid engine or core path"),
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    struct Fake {
        n: u32,
        miss: u32,
    }
    impl Engine for Fake {
        fn advance(&mut self) -> Result<[u8; 6]> {
            self.n += 1;
            let mut r = expected(self.n);
            if self.n == self.miss {
                r[5] ^= 1;
            }
            Ok(r)
        }
    }
    /// A program whose background scrolls in every eighth picture, while a sprite
    /// moves in each one.
    fn cartridge() -> Vec<u8> {
        #[rustfmt::skip]
        let reset = [
            0x2c, 2, 0x20, 0x10, 0xfb, 0x2c, 2, 0x20, 0x10, 0xfb, // two vertical blanks
            0xa9, 0x3f, 0x8d, 6, 0x20, 0xa9, 0, 0x8d, 6, 0x20, 0xaa, // $3F00, X = 0
            0x8a, 0x8d, 7, 0x20, 0xe8, 0xe0, 32, 0xd0, 0xf7, // 32 colors
            0xa9, 0x20, 0x8d, 6, 0x20, 0xa9, 0, 0x8d, 6, 0x20, 0xa0, 8, 0xaa, // $2000
            0x8a, 0x8d, 7, 0x20, 0xe8, 0xd0, 0xf9, 0x88, 0xd0, 0xf6, // names
            0xa9, 0x80, 0x8d, 0, 0x20, 0xa9, 0x1e, 0x8d, 1, 0x20, // interrupt, picture
            0x4c, 0x36, 0x80,
        ];
        #[rustfmt::skip]
        let nmi = [
            0xe6, 0, 0xa5, 0, 0x8d, 3, 2, // count, sprite X
            0x4a, 0x4a, 0x4a, 0x8d, 5, 0x20, 0xa9, 0, 0x8d, 5, 0x20, // scroll
            0xa9, 100, 0x8d, 0, 2, 0xa9, 2, 0x8d, 0x14, 0x40, 0x40, // sprite Y, transfer
        ];
        let mut rom = vec![0; 16 + 32768];
        rom[..7].copy_from_slice(b"NES\x1a\x02\x01\x01");
        rom[16..16 + reset.len()].copy_from_slice(&reset);
        rom[16 + 0x1000..16 + 0x1000 + nmi.len()].copy_from_slice(&nmi);
        rom[16 + 0x7ffa..].copy_from_slice(&[0, 0x90, 0, 0x80, 0, 0x80]);
        rom.extend((0..8192u32).map(|i| (i * 37 / 4) as u8));
        rom
    }

    #[test]
    fn rgb_from_the_reported_changes_matches_a_full_conversion() {
        let rom = cartridge();
        for event_driven in [false, true] {
            let mut rgb = NativeRgb {
                machine: Machine::load_with_ports(&rom, event_driven, true).unwrap(),
                frame: Frame::default(),
                sound: false,
                samples: 0,
                peak: 0,
            };
            let mut machine = Machine::load(&rom).unwrap();
            let mut pictures = std::collections::BTreeSet::new();
            for picture in 0..40 {
                rgb.advance().unwrap();
                let f = machine.run_frame([PAD_A, 0]).unwrap();
                let mut whole = Frame::default();
                whole.render_planes(f.colors, f.emphasis).unwrap();
                assert!(rgb.frame.rgba() == whole.rgba(), "picture {picture}");
                pictures.insert(f.colors.to_vec());
            }
            assert!(pictures.len() > 30, "the sprite stands still");
        }
    }

    #[test]
    fn checks_every_frame_including_the_middle_and_the_final_frame() {
        for miss in [25, 27, 29] {
            let err = run(Fake { n: 0, miss }, "test".into(), 5).unwrap_err();
            assert!(err.to_string().contains(&format!("interrupt {miss}:")));
        }
        assert!(run(Fake { n: 0, miss: 24 }, "test".into(), 5).is_err());
        assert_eq!(
            run(Fake { n: 0, miss: 0 }, "test".into(), 300)
                .unwrap()
                .warmup,
            24
        );
    }
    #[test]
    fn unsupported_output_rejects_libretro_before_loading_a_library() {
        let error = worker(
            &[],
            1,
            "libretro",
            Some(Path::new("unused")),
            OutputMode::Raw,
        )
        .unwrap_err();
        assert_eq!(
            error.to_string(),
            "libretro does not expose raw NES color codes"
        );
    }

    #[test]
    fn normalized_audio_peak_tracks_both_polarities_and_rejects_nan() {
        assert_eq!(pcm_peak(&[0., 0.]).unwrap(), 0);
        assert_eq!(pcm_peak(&[0.25, -0.5, 0.]).unwrap(), 16384);
        assert_eq!(pcm_peak(&[1.]).unwrap(), 32767);
        assert_eq!(pcm_peak(&[1., -1.]).unwrap(), 32768);
        assert!(pcm_peak(&[f32::NAN]).is_err());
    }

    #[test]
    fn checks_counter_wrap_and_sampled_button() {
        assert_eq!(expected(24), [24, 0, 76, 77, 1, 196]);
        assert_eq!(expected(256), [0, 1, 76, 77, 1, 128]);
        assert_eq!(expected(65535), [255, 255, 76, 77, 1, 239]);
        assert!(snapshot(&[0; 5]).is_err());
    }
}
