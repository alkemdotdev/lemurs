//! Keep the timers inside each worker. A cold boot can take a different
//! number of pictures, so synchronize on the cartridge's own interrupt.
use crate::{BASELINE, BATCHED, NATIVE, Sample, libretro::Retro};
use anyhow::{Context, Result, bail, ensure};
use lemurs_nes_accelerator::{Machine, Output};
use lemurs_nes_tetanes::{Headless, Nes};
use std::{hint::black_box, path::Path, time::Instant};

const WARM: u32 = 24;
const PAD_A: u8 = 1;

fn expected(n: u32) -> [u8; 6] {
    let n = u64::from(n);
    [
        n as u8,
        (n >> 8) as u8,
        0x4c,
        0x4d,
        PAD_A,
        (n * (n + 1) / 2 + 17 * n) as u8,
    ]
}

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
        video_format: format.to_owned(),
    })
}

pub fn worker(
    rom: &[u8],
    frames: u32,
    engine: &str,
    path: Option<&Path>,
    headless: bool,
) -> Result<Sample> {
    match (engine, path) {
        ("native" | "batched", None) => {
            let (machine, name) = if engine == "batched" {
                (Machine::load_batched(rom), BATCHED)
            } else {
                (Machine::load(rom), NATIVE)
            };
            let machine = machine.map_err(anyhow::Error::msg)?;
            if headless {
                run(NativeState(machine), name.into(), frames)
            } else {
                run(machine, name.into(), frames)
            }
        }
        ("tetanes", None) if headless => run(Headless::new(rom)?, BASELINE.into(), frames),
        ("tetanes", None) => run(Nes::new(rom)?, BASELINE.into(), frames),
        ("libretro", Some(file)) => {
            ensure!(!headless, "libretro requires full video");
            // SAFETY: only an explicit --core path supplied as trusted native code
            // reaches this worker. Load exactly one ABI-compatible core per process.
            let core = unsafe { Retro::load(file, rom) }?;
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
    fn headless_rejects_libretro_before_loading_a_library() {
        let error = worker(&[], 1, "libretro", Some(Path::new("unused")), true).unwrap_err();
        assert_eq!(error.to_string(), "libretro requires full video");
    }

    #[test]
    fn checks_counter_wrap_and_sampled_button() {
        assert_eq!(expected(24), [24, 0, 76, 77, 1, 196]);
        assert_eq!(expected(256), [0, 1, 76, 77, 1, 128]);
        assert_eq!(expected(65535), [255, 255, 76, 77, 1, 239]);
        assert!(snapshot(&[0; 5]).is_err());
    }
}
