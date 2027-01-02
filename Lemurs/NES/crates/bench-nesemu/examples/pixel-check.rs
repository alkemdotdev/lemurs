//! Compare each measured picture to the Lean console on a separate cold boot.
//! Accept only the original synthetic scenes, never arbitrary user cartridges.
use anyhow::{Context, Result, ensure};
use bench_nesemu::markers::{PAD_A, WARM, expected};
use clap::Parser;
use lemurs_nes_accelerator::{AREA, Machine};
use lemurs_nes_tetanes::Nes;
use serde::Serialize;
use sha2::{Digest, Sha256};
use std::{
    fs,
    path::{Path, PathBuf},
    process::Command,
};

#[path = "pixel-check/figure.rs"]
mod figure;

#[derive(Parser)]
struct Args {
    /// Create this directory and write results.json and edge.svg.
    #[arg(long)]
    out: PathBuf,
    /// Pictures to compare per scene, starting at interrupt 25.
    #[arg(long, default_value_t=600, value_parser=clap::value_parser!(u32).range(1..=600))]
    frames: u32,
}

#[derive(Debug, Serialize, PartialEq)]
struct First {
    frame: u32,
    x: usize,
    y: usize,
    lean: u8,
    actual: u8,
}

#[derive(Default, Serialize)]
struct Differences {
    frames: u32,
    pixels: u64,
    outside_last_column: u64,
    first: Option<First>,
}

impl Differences {
    fn check(&mut self, frame: u32, lean: &[u8], actual: &[u8]) -> Result<()> {
        ensure!(
            lean.len() == AREA && actual.len() == AREA,
            "incomplete color plane at frame {frame}"
        );
        if lean == actual {
            return Ok(());
        }
        self.frames += 1;
        for (i, (&a, &b)) in lean.iter().zip(actual).enumerate() {
            if a != b {
                self.pixels += 1;
                let x = i % 256;
                self.outside_last_column += u64::from(x != 255);
                self.first.get_or_insert(First {
                    frame,
                    x,
                    y: i / 256,
                    lean: a,
                    actual: b,
                });
            }
        }
        Ok(())
    }
}

#[derive(Serialize)]
struct Comparison {
    scene: String,
    rom_sha256: String,
    lean_colors_sha256: String,
    frames: u32,
    native: Differences,
    event_driven: Differences,
    tetanes: Differences,
}

fn warm(mut step: impl FnMut() -> Result<bool>) -> Result<()> {
    for _ in 0..64 {
        if step()? {
            return Ok(());
        }
    }
    anyhow::bail!("missing interrupt {WARM} after 64 pictures")
}

fn check_rust(mut machine: Machine, lean: &[u8]) -> Result<Differences> {
    warm(|| {
        let f = machine.run_frame([PAD_A, 0]).map_err(anyhow::Error::msg)?;
        Ok(f.ram[..6] == expected(WARM))
    })?;
    let mut diffs = Differences::default();
    for (n, want) in lean.as_chunks::<AREA>().0.iter().enumerate() {
        let frame = n as u32 + 1;
        let f = machine.run_frame([PAD_A, 0]).map_err(anyhow::Error::msg)?;
        ensure!(
            f.ram[..6] == expected(WARM + frame),
            "RAM out of sync at frame {frame}"
        );
        ensure!(
            f.emphasis.len() == AREA && f.emphasis.iter().all(|&e| e == 0),
            "unexpected emphasis at frame {frame}"
        );
        diffs.check(frame, want, f.colors)?;
    }
    Ok(diffs)
}

fn compare(lean: &Path, scene: &str, frames: u32, out: &Path) -> Result<Comparison> {
    let dir = tempfile::tempdir()?;
    let image = dir.path().join("image.nes");
    let pixels = dir.path().join("colors");
    ensure!(
        Command::new(lean)
            .args(["image", scene])
            .arg(&image)
            .status()?
            .success(),
        "could not generate scene"
    );
    ensure!(
        Command::new(lean)
            .args(["pixels", scene, &frames.to_string()])
            .arg(&pixels)
            .status()?
            .success(),
        "could not generate reference pixels"
    );
    let rom = fs::read(image)?;
    let colors = fs::read(pixels)?;
    ensure!(
        colors.len() == frames as usize * AREA && colors.iter().all(|&p| p < 64),
        "invalid Lean color plane"
    );
    let mut nes = Nes::new(&rom)?;
    warm(|| {
        nes.step(PAD_A)?;
        Ok(nes.wram()[..6] == expected(WARM))
    })?;
    let mut tetanes = Differences::default();
    let mut actual = vec![0; AREA];
    for (n, want) in colors.as_chunks::<AREA>().0.iter().enumerate() {
        let frame = n as u32 + 1;
        nes.step(PAD_A)?;
        ensure!(
            nes.wram()[..6] == expected(WARM + frame),
            "TetaNES RAM out of sync at frame {frame}"
        );
        let raw = nes.frame_buffer_raw();
        ensure!(
            raw.len() == AREA && raw.iter().all(|&v| v < 64),
            "invalid TetaNES colors or unexpected emphasis at frame {frame}"
        );
        for (a, &value) in actual.iter_mut().zip(raw) {
            *a = value as u8;
        }
        tetanes.check(frame, want, &actual)?;
        if scene == "scroll" && frame == 1 {
            fs::write(out.join("edge.svg"), figure::render(want, &actual))?;
        }
    }
    let native = check_rust(Machine::load(&rom).map_err(anyhow::Error::msg)?, &colors)
        .context("Lemurs native")?;
    let event_driven = check_rust(
        Machine::load_event_driven(&rom).map_err(anyhow::Error::msg)?,
        &colors,
    )
    .context("Lemurs event-driven")?;
    Ok(Comparison {
        scene: scene.into(),
        rom_sha256: hex::encode(Sha256::digest(&rom)),
        lean_colors_sha256: hex::encode(Sha256::digest(&colors)),
        frames,
        native,
        event_driven,
        tetanes,
    })
}

fn main() -> Result<()> {
    let args = Args::parse();
    let root = Path::new(env!("CARGO_MANIFEST_DIR")).join("../../../..");
    ensure!(!args.out.try_exists()?, "choose a new output directory");
    ensure!(
        Command::new("lake")
            .current_dir(&root)
            .args(["--quiet", "build", "bench-nesemu-lean"])
            .status()?
            .success(),
        "Lean benchmark build failed"
    );
    let lean = root
        .join(".lake/build/bin")
        .join(format!("bench-nesemu-lean{}", std::env::consts::EXE_SUFFIX));
    fs::create_dir(&args.out)?;
    let mut results = Vec::new();
    for scene in [
        "scroll",
        "background",
        "sprites",
        "cpu",
        "dma",
        "palette",
        "audio",
    ] {
        let result = compare(&lean, scene, args.frames, &args.out)
            .with_context(|| format!("checking {scene}"))?;
        println!(
            "{scene}: differing pixels vs Lean — native {}, event-driven {}, TetaNES {}",
            result.native.pixels, result.event_driven.pixels, result.tetanes.pixels
        );
        results.push(result);
    }
    fs::write(
        args.out.join("results.json"),
        serde_json::to_string_pretty(&results)? + "\n",
    )?;
    ensure!(
        results
            .iter()
            .all(|r| r.native.pixels == 0 && r.event_driven.pixels == 0),
        "Lemurs differs from Lean, inspect results.json"
    );
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn first_difference_preserves_the_right_edge_and_reports_other_columns() {
        let mut d = Differences::default();
        let expected = vec![15; AREA];
        let mut actual = expected.clone();
        d.check(1, &expected, &actual).unwrap();
        actual[43 * 256 + 255] = 20;
        actual[AREA - 1] = 4;
        d.check(2, &expected, &actual).unwrap();
        assert_eq!((d.frames, d.pixels, d.outside_last_column), (1, 2, 0));
        actual[0] = 2;
        d.check(3, &expected, &actual).unwrap();
        assert_eq!((d.frames, d.pixels, d.outside_last_column), (2, 5, 1));
        assert_eq!(
            d.first,
            Some(First {
                frame: 2,
                x: 255,
                y: 43,
                lean: 15,
                actual: 20
            })
        );
        assert!(d.check(4, &expected, &actual[1..]).is_err());
    }
}
