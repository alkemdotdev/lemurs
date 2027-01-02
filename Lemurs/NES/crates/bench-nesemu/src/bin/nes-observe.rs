//! Run one cartridge for a fixed number of frames and write what it showed.
//! This program never decides a verdict. infra/nes_boards.py reads the
//! observation and applies the rule from the manifest, so every engine
//! answers to the same rule.
use anyhow::{Context, Result, bail, ensure};
use bench_nesemu::libretro::{Retro, Startup};
use clap::Parser;
use lemurs_nes_accelerator::{Machine, Options, Region};
use lemurs_nes_tetanes::diagnostics::Console;
use serde::Serialize;
use sha2::{Digest, Sha256};
use std::{fs, io::Write, path::PathBuf};

/// Largest pinned image: 2 MiB of PRG ROM, 1 MiB of CHR ROM and headers.
const LIMIT: u64 = 3 << 20;
const PICTURE: usize = 256 * 240;

#[derive(Parser)]
struct Args {
    /// native, event-driven, or the first word of the libretro core's name.
    #[arg(long)]
    engine: String,
    /// Trusted libretro library.
    #[arg(long)]
    core: Option<PathBuf>,
    /// Core option as key=value. Repeat for more.
    #[arg(long, value_parser = pair)]
    option: Vec<(String, String)>,
    /// Let a libretro core pick a console with 50 frames/s.
    #[arg(long)]
    any_region: bool,
    /// Console of a native engine: ntsc, pal or dendy.
    #[arg(long, default_value = "ntsc")]
    region: Region,
    /// Presses on controller 1, as FRAME:BUTTONS:HOLD separated by commas.
    /// BUTTONS is the hexadecimal pad byte, with A = 01 and Start = 08.
    #[arg(long, default_value = "", value_parser = script)]
    pads: Pads,
    /// Press the console's reset button before these frames.
    #[arg(long, value_delimiter = ',')]
    reset: Vec<u32>,
    /// Record mono audio as raw little-endian 16-bit samples.
    #[arg(long)]
    audio: Option<PathBuf>,
    #[arg(long)]
    sha256: String,
    image: PathBuf,
    #[arg(value_parser = clap::value_parser!(u32).range(2..=36000))]
    frames: u32,
    out: PathBuf,
}

fn pair(text: &str) -> Result<(String, String)> {
    let (key, value) = text.split_once('=').context("expected key=value")?;
    Ok((key.into(), value.into()))
}

#[derive(Clone, Debug, Default, PartialEq)]
struct Pads(Vec<(u32, u8, u32)>);

fn script(text: &str) -> Result<Pads> {
    let mut presses = Vec::new();
    for press in text.split(',').filter(|p| !p.is_empty()) {
        let [first, buttons, hold] = press.split(':').collect::<Vec<_>>()[..] else {
            bail!("expected FRAME:BUTTONS:HOLD, got {press}");
        };
        let (first, hold) = (first.parse::<u32>()?, hold.parse::<u32>()?);
        ensure!(first > 0 && hold > 0, "frames start at 1 and holds last 1");
        presses.push((first, u8::from_str_radix(buttons, 16)?, hold));
    }
    Ok(Pads(presses))
}

impl Pads {
    fn at(&self, frame: u32) -> u8 {
        self.0
            .iter()
            .filter(|(first, _, hold)| (*first..first.saturating_add(*hold)).contains(&frame))
            .fold(0, |pad, (_, buttons, _)| pad | buttons)
    }
}

#[derive(Serialize)]
struct Observation {
    engine: String,
    outcome: &'static str,
    #[serde(skip_serializing_if = "Option::is_none")]
    reason: Option<String>,
    frames: u32,
    fps: f64,
    /// 2 KiB of CPU RAM after the last frame.
    ram: String,
    /// Each change of $6000, as [frame, byte]. Empty if the engine hides it.
    status: Vec<(u32, u8)>,
    /// One byte per pixel: the order in which colors first appear.
    picture: String,
    colors: usize,
    /// The first frame from which the picture never changed again.
    still_since: u32,
    audio_rate: f64,
}

/// What a single frame of any engine looks like to this program.
struct Sample {
    ram: [u8; 2048],
    status: Option<u8>,
    picture: Vec<u32>,
}

trait Engine {
    fn frame(&mut self, pad: u8) -> Result<Sample>;
    fn reset(&mut self) -> Result<()>;
    fn fps(&self) -> f64;
    fn audio(&mut self) -> (f64, Vec<i16>);
}

struct Native {
    machine: Machine,
    samples: Vec<i16>,
    record: bool,
}

impl Engine for Native {
    fn frame(&mut self, pad: u8) -> Result<Sample> {
        let frame = self
            .machine
            .run_frame([pad, 0])
            .map_err(anyhow::Error::msg)?;
        if self.record {
            self.samples.extend_from_slice(frame.audio);
        }
        let picture = frame
            .colors
            .iter()
            .zip(frame.emphasis)
            .map(|(c, e)| {
                if BLACKS.contains(c) {
                    0x0f
                } else {
                    u32::from(*c) | u32::from(*e) << 8
                }
            })
            .collect();
        let ram = *frame.ram;
        Ok(Sample {
            ram,
            status: self.machine.peek_cartridge(0x6000),
            picture,
        })
    }
    fn reset(&mut self) -> Result<()> {
        self.machine.soft_reset();
        Ok(())
    }
    fn fps(&self) -> f64 {
        match self.machine.region() {
            Region::Ntsc => 60.0988,
            Region::Pal | Region::Dendy => 50.007,
        }
    }
    fn audio(&mut self) -> (f64, Vec<i16>) {
        (48000.0, std::mem::take(&mut self.samples))
    }
}

struct Core(Retro);

impl Engine for Core {
    fn frame(&mut self, pad: u8) -> Result<Sample> {
        let mut picture = self.0.run_with_crop(pad, 0, 0, 256, 240)?;
        let format = self.0.video_format();
        for pixel in &mut picture {
            if dark(*pixel, format) {
                *pixel = 0;
            }
        }
        Ok(Sample {
            ram: self.0.ram()?.try_into()?,
            status: self.0.peek(0x6000),
            picture,
        })
    }
    fn reset(&mut self) -> Result<()> {
        Retro::reset(&mut self.0)
    }
    fn fps(&self) -> f64 {
        self.0.fps()
    }
    fn audio(&mut self) -> (f64, Vec<i16>) {
        (self.0.audio_rate(), self.0.take_audio())
    }
}

/// The video chip has ten ways to show black. RGB cores cannot tell them
/// apart, so count them as one color.
const BLACKS: [u8; 10] = [0x0d, 0x0e, 0x0f, 0x1d, 0x1e, 0x1f, 0x2e, 0x2f, 0x3e, 0x3f];

fn dark(pixel: u32, format: &str) -> bool {
    let (r, g, b) = match format {
        "XRGB8888" => (pixel >> 16 & 0xff, pixel >> 8 & 0xff, pixel & 0xff),
        "RGB565" => (pixel >> 11 << 3, (pixel >> 5 & 63) << 2, (pixel & 31) << 3),
        _ => (
            (pixel >> 10 & 31) << 3,
            (pixel >> 5 & 31) << 3,
            (pixel & 31) << 3,
        ),
    };
    r.max(g).max(b) < 0x18
}

/// Number colors by first appearance, so RGB and palette engines agree.
fn index(picture: &[u32]) -> (Vec<u8>, usize) {
    let mut seen: Vec<u32> = Vec::new();
    let pixels = picture
        .iter()
        .map(|color| {
            let at = seen.iter().position(|c| c == color).unwrap_or_else(|| {
                seen.push(*color);
                seen.len() - 1
            });
            u8::try_from(at).unwrap_or(u8::MAX)
        })
        .collect();
    (pixels, seen.len())
}

fn observe(engine: &mut dyn Engine, args: &Args) -> Result<Observation> {
    let mut last: Option<Sample> = None;
    let mut status: Vec<(u32, u8)> = Vec::new();
    let mut still_since = 1;
    for frame in 1..=args.frames {
        if args.reset.contains(&frame) {
            engine.reset()?;
        }
        let sample = engine
            .frame(args.pads.at(frame))
            .with_context(|| format!("frame {frame}"))?;
        if let Some(byte) = sample.status {
            // A program can write here every frame. Keep the first 64 changes.
            if status.last().is_none_or(|(_, b)| *b != byte) && status.len() < 64 {
                status.push((frame, byte));
            }
        }
        if last.as_ref().is_none_or(|s| s.picture != sample.picture) {
            still_since = frame;
        }
        last = Some(sample);
    }
    let last = last.context("no frames")?;
    ensure!(last.picture.len() == PICTURE, "incomplete picture");
    let (picture, colors) = index(&last.picture);
    let (audio_rate, samples) = engine.audio();
    if let Some(path) = &args.audio {
        let bytes: Vec<u8> = samples.iter().flat_map(|s| s.to_le_bytes()).collect();
        fs::File::create_new(path)?.write_all(&bytes)?;
    }
    Ok(Observation {
        engine: args.engine.clone(),
        outcome: "observed",
        reason: None,
        frames: args.frames,
        fps: engine.fps(),
        ram: hex::encode(last.ram),
        status,
        picture: hex::encode(picture),
        colors,
        still_since,
        audio_rate,
    })
}

/// The engine refused the board or the region. Nothing ran.
fn unsupported(args: &Args, reason: String) -> Observation {
    Observation {
        engine: args.engine.clone(),
        outcome: "unsupported",
        reason: Some(reason),
        frames: 0,
        fps: 0.0,
        ram: String::new(),
        status: Vec::new(),
        picture: String::new(),
        colors: 0,
        still_since: 0,
        audio_rate: 0.0,
    }
}

fn run(args: &Args, image: &[u8]) -> Result<Observation> {
    if let Some(path) = &args.core {
        let startup = Startup {
            options: args.option.clone(),
            any_region: args.any_region,
        };
        // SAFETY: only an explicitly selected, trusted libretro core is loaded.
        let core = unsafe { Retro::load_observer(path, image, &startup) };
        let mut core = match core {
            Ok(core) => core,
            // The core ran its loader and declined. Report any other error.
            Err(e) if e.to_string().contains("rejected the benchmark cartridge") => {
                return Ok(unsupported(args, e.to_string()));
            }
            Err(e) => return Err(e),
        };
        core.verify_engine(&args.engine)?;
        if args.audio.is_some() {
            core.record_audio()?;
        }
        return observe(&mut Core(core), args);
    }
    ensure!(
        args.option.is_empty() && !args.any_region,
        "a native engine takes --region and no core options"
    );
    let event_driven = match args.engine.as_str() {
        "native" => false,
        "event-driven" => true,
        _ => bail!("expected native, event-driven or a libretro core"),
    };
    let options = Options {
        event_driven,
        audio: args.audio.is_some(),
        region: Some(args.region),
        ..Options::default()
    };
    match Machine::load_with(image, &options) {
        Ok(machine) => observe(
            &mut Native {
                machine,
                samples: Vec::new(),
                record: args.audio.is_some(),
            },
            args,
        ),
        Err(reason) => Ok(unsupported(args, reason)),
    }
}

fn main() -> Result<()> {
    let args = Args::parse();
    ensure!(
        fs::metadata(&args.image)?.len() <= LIMIT,
        "image exceeds {LIMIT} bytes"
    );
    let image = fs::read(&args.image)?;
    ensure!(
        hex::encode(Sha256::digest(&image)) == args.sha256,
        "image SHA-256 mismatch"
    );
    let observation = run(&args, &image)?;
    // Cores print to stdout. The observation has its own new file.
    let mut file = fs::File::create_new(&args.out)?;
    serde_json::to_writer(&mut file, &observation)?;
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn presses_start_and_end_on_the_named_frames() {
        let pads = script("60:08:2,61:01:1").unwrap();
        assert_eq!([59, 60, 61, 62].map(|f| pads.at(f)), [0, 8, 9, 0]);
        assert!(script("").unwrap().0.is_empty());
        for bad in ["60", "60:08", "0:08:1", "60:08:0", "60:108:1", "x:1:1"] {
            assert!(script(bad).is_err(), "{bad}");
        }
    }

    #[test]
    fn colors_are_numbered_by_first_appearance() {
        assert_eq!(index(&[7, 7, 3, 7, 9]), (vec![0, 0, 1, 0, 2], 3));
        assert_eq!(
            index(&[0xffffff, 0, 0xffffff]).0,
            index(&[0x30, 0xf, 0x30]).0
        );
    }

    #[test]
    fn near_blacks_count_as_black_in_every_pixel_format() {
        for (format, black, blue) in [
            ("XRGB8888", 0x050505, 0x000096),
            ("RGB565", 0x0841, 0x0012),
            ("0RGB1555", 0x0421, 0x0012),
        ] {
            assert!(dark(0, format) && dark(black, format) && !dark(blue, format));
        }
    }
}
