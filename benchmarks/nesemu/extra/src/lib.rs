//! One isolated process runs one synthetic cartridge on one upstream engine.
#![forbid(unsafe_code)]

use anyhow::{Context, Result, bail, ensure};
use monsoon_core::emulation::palette_util::RgbPalette;
use serde_json::json;
use std::{
    env, fs,
    hint::black_box,
    io::{self, Write},
    time::Instant,
};

const WARM: u32 = 24;
const AREA: usize = 256 * 240;
pub const RATE: u32 = 48_000;
pub const A: u8 = 1;
pub const START: u8 = 8;

#[derive(Default)]
pub struct Audio {
    frames: u64,
    peak: u16,
}

impl Audio {
    pub fn sample(&mut self, value: f32) -> Result<()> {
        ensure!(value.is_finite(), "non-finite audio sample");
        let pcm = (value * 32768.).round() as i16;
        self.peak = self.peak.max(pcm.unsigned_abs());
        self.frames += 1;
        Ok(())
    }
}

// Every pinned core writes its own color plane even without RGB conversion.
pub const DRAWS_FRAME: (&str, &str) = ("state", "This build always draws a frame.");

pub trait Engine: Sized {
    type Color: Copy + Into<usize> + Eq;
    const NAME: &'static str;
    const MODES: &'static [&'static str];
    const UNAVAILABLE: &'static [(&'static str, &'static str)] = &[];
    const MAPPERS: &'static [u8];
    fn boot(image: &mut [u8], sound: bool) -> Result<Self>;
    fn advance(&mut self, pad: u8, output: &mut Audio) -> Result<()>;
    fn pixels(&self) -> &[Self::Color];
    fn byte(&mut self, address: u16) -> u8;
    fn prepare_peek(&mut self) -> Result<()> {
        Ok(())
    }
    fn cartridge_ram(&mut self, address: u16) -> Option<u8>;
    fn reset(&mut self);
}

fn expected(n: u32) -> [u8; 6] {
    [
        n as u8,
        (n >> 8) as u8,
        b'L',
        b'M',
        A,
        (n * (n + 1) / 2 + n * 17) as u8,
    ]
}

fn measure<E: Engine>(mut core: E, count: u32, rgb: bool, sound: bool) -> Result<()> {
    let mut image = vec![0u32; AREA];
    // The cores provide 2C02 color indices. Apply the same 2C02G
    // display palette in the host for each RGB mode, inside the timer.
    let colors = RgbPalette::default()
        .colors
        .map(|bank| bank.map(|c| u32::from_be_bytes([0, c.r, c.g, c.b])));
    let palette = colors.as_flattened();
    let mut audio = Audio::default();
    let mut frame = |audio: &mut Audio| -> Result<[u8; 6]> {
        core.advance(A, audio)?;
        let pixels = core.pixels();
        ensure!(pixels.len() == AREA, "wrong number of pixels");
        if rgb {
            for (dest, src) in image.iter_mut().zip(pixels) {
                *dest = palette[(*src).into()];
            }
            black_box(&image);
        } else {
            black_box(pixels);
        }
        Ok(std::array::from_fn(|i| core.byte(i as u16)))
    };
    let mut warmup = 0;
    loop {
        warmup += 1;
        let got = frame(&mut audio)?;
        if got == expected(WARM) {
            break;
        }
        ensure!(
            warmup < 64,
            "expected interrupt 24 in 64 frames, last RAM {got:02x?}"
        );
    }
    ensure!(
        warmup >= WARM,
        "arrived at interrupt 24 after only {warmup} frames"
    );
    audio = Audio::default();
    let start = Instant::now();
    for n in WARM + 1..=WARM + count {
        let got = frame(&mut audio)?;
        let want = expected(n);
        ensure!(
            got == want,
            "interrupt {n}: expected {want:02x?}, got {got:02x?}"
        );
    }
    let elapsed = start.elapsed().as_nanos() as u64;
    let pixels = core.pixels();
    ensure!(pixels.iter().any(|p| *p != pixels[0]), "blank final image");
    ensure!(
        !rgb || image.iter().any(|p| *p != image[0]),
        "blank RGB output"
    );
    ensure!(
        (audio.frames > 0) == sound,
        "unexpected audio count {}",
        audio.frames
    );
    println!(
        "{}",
        json!({
            "name":E::NAME, "elapsed_ns":elapsed, "warmup":warmup,
            "width":256, "height":240, "video_format":if rgb {"XRGB8888"} else {"PPU"},
            "audio_frames":audio.frames, "audio_peak":audio.peak,
            "audio_rate_hz":if sound {RATE} else {0}
        })
    );
    Ok(())
}

// AccuracyCoin's scoring and stop conditions belong to the parent runner.
fn coin(mut core: impl Engine, limit: u32) -> Result<()> {
    let mut out = io::stdout().lock();
    for frame in 1..=limit {
        let pad = if (58..=59).contains(&frame) { START } else { 0 };
        core.advance(pad, &mut Audio::default())?;
        let mut row = [0u8; 154];
        for (i, address) in [0x35, 0x37, 0x38, 0x3f].into_iter().enumerate() {
            row[i] = core.byte(address);
        }
        let len = if row[0] == 0 && row[1] == 147 {
            for (i, byte) in row[4..].iter_mut().enumerate() {
                *byte = core.byte(0x403 + i as u16);
            }
            row.len()
        } else {
            4
        };
        serde_json::to_writer(&mut out, &row[..len])?;
        writeln!(out)?;
    }
    Ok(())
}

#[path = "../../../../Lemurs/NES/crates/lemurs-tetanes/src/diagnostics.rs"]
mod diagnostics;

struct Probe<E>(E);
impl<E: Engine> diagnostics::Console for Probe<E> {
    fn step(&mut self) -> Result<(), String> {
        self.0
            .advance(0, &mut Audio::default())
            .and_then(|()| self.0.prepare_peek())
            .map_err(|e| e.to_string())
    }
    fn peek(&mut self, address: u16) -> Option<u8> {
        self.0.cartridge_ram(address)
    }
    fn reset(&mut self) -> bool {
        self.0.reset();
        true
    }
}

fn sprites(mut core: impl Engine, limit: u32) -> Result<()> {
    let mut out = io::stdout().lock();
    let mut status = [0u8; 385];
    for _ in 0..limit {
        core.advance(0, &mut Audio::default())?;
        status[0] = core.byte(0xf8);
        let image = core.pixels();
        ensure!(image.len() == AREA, "wrong number of pixels");
        for (row, destination) in status[1..].as_chunks_mut::<48>().0.iter_mut().enumerate() {
            let start = (48 + row) * 256 + 16;
            for (dst, src) in destination.iter_mut().zip(&image[start..start + 48]) {
                *dst = ((*src).into() & 63) as u8;
            }
        }
        out.write_all(&status)?;
        out.flush()?;
    }
    Ok(())
}

pub fn run<E: Engine>() -> Result<()> {
    let mut args = env::args_os().skip(1);
    let path = args.next().context("expected IMAGE COUNT [--rgb|--av]")?;
    if path == "--describe" {
        ensure!(args.next().is_none(), "--describe takes no arguments");
        let mut description = json!({"name":E::NAME,"modes":E::MODES});
        if !E::UNAVAILABLE.is_empty() {
            let reasons: std::collections::BTreeMap<_, _> =
                E::UNAVAILABLE.iter().copied().collect();
            description["unavailable"] = json!(reasons);
        }
        println!("{description}");
        return Ok(());
    }
    let frames: u32 = args
        .next()
        .and_then(|v| v.to_str()?.parse().ok())
        .context("invalid frame count")?;
    ensure!((1..=65511).contains(&frames), "expected 1–65511 frames");
    let flag = args.next();
    ensure!(args.next().is_none(), "too many arguments");
    let mode = match flag.as_deref().map(|f| f.to_str()) {
        None => "raw",
        Some(Some("--state")) => "state",
        Some(Some("--rgb")) => "rgb",
        Some(Some("--av")) => "av",
        Some(Some("--coin")) => "coin",
        Some(Some("--diagnostic")) => "diagnostic",
        Some(Some("--sprites")) => "sprites",
        _ => bail!("unsupported output mode"),
    };
    if let Some((_, reason)) = E::UNAVAILABLE.iter().find(|(id, _)| *id == mode) {
        bail!("{}: unsupported output mode {mode}. {reason}", E::NAME)
    }
    let mut rom = fs::read(path)?;
    ensure!(
        rom.len() >= 16 && &rom[..4] == b"NES\x1a",
        "invalid iNES header"
    );
    let image_size = 16 + usize::from(rom[4]) * 16384 + usize::from(rom[5]) * 8192;
    ensure!(
        rom[6] & 4 == 0 && rom.len() == image_size && rom[4] != 0,
        "invalid iNES payload"
    );
    // In particular, x-nes silently falls back to NROM on unknown mappers.
    let mapper = (rom[6] >> 4) | (rom[7] & 0xf0);
    if !E::MAPPERS.contains(&mapper) {
        if mode == "diagnostic" {
            println!("unsupported-mapper");
            return Ok(());
        }
        bail!("{} does not support mapper {mapper}", E::NAME);
    }
    if mode == "diagnostic" {
        let mut probe = Probe(E::boot(&mut rom, false)?);
        let verdict = diagnostics::run(&mut probe, frames).map_err(anyhow::Error::msg)?;
        print!("{}", verdict.worker_output());
        return Ok(());
    }
    if mode == "sprites" {
        return sprites(E::boot(&mut rom, false)?, frames);
    }
    ensure!(
        rom.len() == 40976 && rom[4] == 2 && rom[5] == 1 && mapper == 0 && rom[9] & 1 == 0,
        "expected NTSC NROM-256"
    );
    if mode == "coin" {
        return coin(E::boot(&mut rom, false)?, frames);
    }
    ensure!(
        E::MODES.contains(&mode),
        "{} does not support {mode}",
        E::NAME
    );
    let sound = mode == "av";
    measure(E::boot(&mut rom, sound)?, frames, mode != "raw", sound)
}
