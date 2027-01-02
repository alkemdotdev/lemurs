//! Read one pinned sprite test through CPU RAM and the visible verdict.
//! The external cores cannot all expose nametable or pattern memory. They
//! must show the correct letters twice, at the exact position used in
//! SpriteDiagnostics.lean. The RGB path compares black/white shape only.
use anyhow::{Context, Result, bail, ensure};
use bench_nesemu::libretro::Retro;
use clap::Parser;
use lemurs_nes_accelerator::Machine;
use lemurs_nes_tetanes::Nes;
use sha2::{Digest, Sha256};
use std::{
    fs,
    io::{Read, Write},
    path::{Path, PathBuf},
    process::{Command, ExitCode, Stdio},
};

const MANIFEST: &str = include_str!("../../../../Tests/sprites.sha256");
const PIXELS: usize = 48 * 8;
const ROW: usize = 1 + PIXELS;

// Reproduce from the 16 original cartridge fonts with SpriteDiagnostics.md.
// The failure prefixes "FAILED" and "INTERN" identify FAILED: #n and INTERNAL ERROR.
const PASSED: &str = "a5e03be9daf906eaf240b20b327e866671159cebd1b7464d6afe9e57dec54b89";
const FAILED: &str = "2ec0422f3a8794b64e263ce0ae42316eed143b78c030978be0654733a05b3999";
const INTERNAL: &str = "9a821f3214e371b2b3adc92e87c32fe7873d6a3b3c5829ff816710b4da70cf69";

#[derive(Parser)]
struct Args {
    #[arg(long)]
    engine: String,
    /// Only use an explicitly selected trusted libretro library.
    #[arg(long, conflicts_with = "worker")]
    core: Option<PathBuf>,
    /// Trusted external diagnostic executable.
    #[arg(long)]
    worker: Option<PathBuf>,
    /// Keep verdicts separate from library stdout.
    #[arg(long)]
    out: PathBuf,
    root: PathBuf,
    name: String,
    #[arg(value_parser=clap::value_parser!(u32).range(1..=65511))]
    limit: u32,
}

#[derive(Debug, PartialEq)]
enum ResultCode {
    Pass(u32),
    Failed(u32, u8),
    Timeout,
}

fn observe(limit: u32, mut step: impl FnMut(&mut [u8; ROW]) -> Result<()>) -> Result<ResultCode> {
    let mut previous = None;
    let mut row = [0; ROW];
    for frame in 1..=limit {
        step(&mut row).with_context(|| format!("frame {frame}"))?;
        let code = row[0];
        let expected = match code {
            0 => INTERNAL,
            1 => PASSED,
            _ => FAILED,
        };
        let label = hex::encode(Sha256::digest(&row[1..]));
        if label != expected {
            previous = None;
        } else if previous == Some(code) {
            return Ok(if code == 1 {
                ResultCode::Pass(frame)
            } else {
                ResultCode::Failed(frame, code)
            });
        } else {
            previous = Some(code);
        }
    }
    Ok(ResultCode::Timeout)
}

// Match the dark and light portions of the label across RGB palettes.
// Reject colors that are neither dark nor light in all three channels.
fn ink(pixel: u32, format: &str) -> u8 {
    let high_bits = match format {
        "XRGB8888" => 0xc0c0c0,
        "RGB565" => 0xc618,
        "0RGB1555" => 0x6318,
        _ => return 0xff,
    };
    match pixel & high_bits {
        0 => 0x0f,
        bright if bright == high_bits => 0x30,
        _ => 0xff,
    }
}

fn external(exe: &Path, args: &Args, image: &[u8]) -> Result<ResultCode> {
    let description = Command::new(exe).arg("--describe").output()?;
    ensure!(
        description.status.success(),
        "worker failed to describe itself"
    );
    let info: serde_json::Value = serde_json::from_slice(&description.stdout)?;
    let name = info["name"].as_str().context("missing worker name")?;
    ensure!(
        name.split_whitespace()
            .next()
            .is_some_and(|n| n.eq_ignore_ascii_case(&args.engine)),
        "expected {}, got {name}",
        args.engine
    );
    // Give the child exactly the bytes checked against the manifest.
    let dir = tempfile::tempdir()?;
    let file = dir.path().join("sprite.nes");
    fs::write(&file, image)?;
    // Read just the observations needed for a verdict. A passing label
    // usually appears in under 150 frames of the 3,600-frame budget.
    let mut child = Command::new(exe)
        .arg(file)
        .arg(args.limit.to_string())
        .arg("--sprites")
        .stdout(Stdio::piped())
        .spawn()?;
    let stream = child.stdout.as_mut().expect("piped stdout");
    let verdict = observe(args.limit, |row| {
        stream
            .read_exact(row)
            .context("incomplete sprite observation")
    });
    match child.try_wait()? {
        Some(status) => ensure!(status.success(), "sprite worker exited with {status}"),
        None => {
            // Stop only this private worker after observing a conclusive
            // pair, the last frame, or a malformed observation.
            let _ = child.kill();
            child.wait()?;
        }
    }
    verdict
}

fn raw(row: &mut [u8; ROW], ram: &[u8], color: impl Fn(usize) -> u8) {
    row[0] = ram[0xf8];
    for (y, dst) in row[1..].as_chunks_mut::<48>().0.iter_mut().enumerate() {
        let start = (48 + y) * 256 + 16;
        for (x, out) in dst.iter_mut().enumerate() {
            *out = color(start + x);
        }
    }
}

fn run(args: &Args) -> Result<ResultCode> {
    let digest = MANIFEST
        .lines()
        .filter_map(|line| line.split_once("  "))
        .find_map(|(hash, name)| (name == args.name).then_some(hash))
        .context("unknown sprite diagnostic")?;
    let mut image = Vec::new();
    fs::File::open(args.root.join(&args.name))?
        .take(16401)
        .read_to_end(&mut image)?;
    ensure!(
        hex::encode(Sha256::digest(&image)) == digest,
        "diagnostic SHA-256 mismatch"
    );
    match (&args.core, &args.worker, args.engine.as_str()) {
        (None, None, engine @ ("native" | "event-driven")) => {
            let mut machine = if engine == "native" {
                Machine::load(&image)
            } else {
                Machine::load_event_driven(&image)
            }
            .map_err(anyhow::Error::msg)?;
            observe(args.limit, |row| {
                let f = machine.run_frame([0; 2]).map_err(anyhow::Error::msg)?;
                raw(row, f.ram, |i| {
                    if f.emphasis[i] == 0 {
                        f.colors[i]
                    } else {
                        0xff
                    }
                });
                Ok(())
            })
        }
        (None, None, "tetanes") => {
            let mut nes = Nes::new(&image)?;
            observe(args.limit, |row| {
                nes.step(0)?;
                let pixels = nes.frame_buffer_raw();
                ensure!(pixels.len() == 256 * 240, "missing TetaNES picture");
                raw(row, nes.wram(), |i| u8::try_from(pixels[i]).unwrap_or(0xff));
                Ok(())
            })
        }
        (Some(path), None, _) => {
            // SAFETY: explicitly selected, trusted native core in a fresh process.
            let mut nes = unsafe { Retro::load(path, &image) }?;
            nes.verify_engine(&args.engine)?;
            observe(args.limit, |row| {
                let pixels = nes.run_with_crop(0, 16, 48, 48, 8)?;
                row[0] = nes.ram()?[0xf8];
                for (out, pixel) in row[1..].iter_mut().zip(pixels) {
                    *out = ink(pixel, nes.video_format());
                }
                Ok(())
            })
        }
        (None, Some(exe), "x-nes" | "yane" | "monsoon" | "nes-sim" | "bloodnes") => {
            external(exe, args, &image)
        }
        _ => bail!("expected a built-in engine, libretro core or sprite worker"),
    }
}

fn main() -> Result<ExitCode> {
    let args = Args::parse();
    let name = &args.name;
    let (status, line) = match run(&args)? {
        ResultCode::Pass(frame) => (
            ExitCode::SUCCESS,
            format!("PASS {name} {frame}f code=$01 PASSED 384 pixels checked"),
        ),
        ResultCode::Failed(frame, code) => (
            ExitCode::FAILURE,
            format!("FAIL {name} {frame}f code={code} FAILED"),
        ),
        ResultCode::Timeout => (
            ExitCode::FAILURE,
            format!("FAIL {name} timeout {}f", args.limit),
        ),
    };
    writeln!(fs::File::create_new(args.out)?, "{line}")?;
    Ok(status)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn normalize_only_dark_and_light_rgb() {
        for (format, white, red) in [
            ("RGB565", 0xffff, 0xf800),
            ("0RGB1555", 0x7fff, 0x7c00),
            ("XRGB8888", 0xfdfefe, 0xff0000),
        ] {
            assert_eq!(ink(0, format), 0x0f);
            assert_eq!(ink(white, format), 0x30);
            assert_eq!(ink(red, format), 0xff);
        }
        assert_eq!(ink(0, "unknown"), 0xff);
    }

    #[test]
    fn raw_crop_checks_the_exact_edges_and_status_byte() {
        let mut ram = [0; 2048];
        ram[0xf8] = 1;
        let mut row = [0; ROW];
        raw(&mut row, &ram, |i| match (i / 256, i % 256) {
            (48, 16) => 1,
            (48, 64) => 2,
            (49, 16) => 3,
            (55, 63) => 4,
            _ => 0,
        });
        assert_eq!((row[0], row[1], row[49], row[384]), (1, 1, 3, 4));
        assert!(!row.contains(&2));
    }

    #[test]
    fn a_success_byte_without_letters_never_passes() {
        assert_eq!(
            observe(3, |row| {
                row.fill(0x0f);
                row[0] = 1;
                Ok(())
            })
            .unwrap(),
            ResultCode::Timeout
        );
    }
}
