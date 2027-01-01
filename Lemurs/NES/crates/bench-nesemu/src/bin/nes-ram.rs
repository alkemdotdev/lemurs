//! Run one pinned RAM diagnostic in a fresh native or libretro process.
use anyhow::{Result, ensure};
use bench_nesemu::libretro::Retro;
use clap::Parser;
use lemurs_nes_accelerator::{Machine, Output};
use lemurs_nes_tetanes::diagnostics;
use sha2::{Digest, Sha256};
use std::{
    fs,
    io::{Read, Write},
    path::PathBuf,
};

#[derive(Parser)]
struct Args {
    #[arg(long)]
    engine: String,
    /// Trusted native library built from the selected core's sources.
    #[arg(long)]
    core: Option<PathBuf>,
    image: PathBuf,
    #[arg(value_parser=clap::value_parser!(u32).range(1..))]
    limit: u32,
    // Keep the verdict separate from any messages the core writes to stdout.
    result: PathBuf,
}

struct Native(Machine);

impl diagnostics::Console for Native {
    fn step(&mut self) -> Result<(), String> {
        self.0.advance([0; 2], Output::State).map(|_| ())
    }

    fn peek(&mut self, address: u16) -> Option<u8> {
        self.0
            .cartridge_ram()
            .get(usize::from(address.checked_sub(0x6000)?))
            .copied()
    }

    fn reset(&mut self) -> bool {
        // A fresh boot cannot stand in for a hardware reset.
        false
    }
}

fn run(args: &Args, image: &[u8]) -> Result<String> {
    if matches!(args.engine.as_str(), "native" | "batched") {
        ensure!(
            args.core.is_none(),
            "native replay cannot use a libretro library"
        );
        // All pinned cartridges have ordinary iNES headers.
        if image[6] & 0xf0 != 0 || image[7] & 0xf0 != 0 {
            return Ok("unsupported-mapper\n".into());
        }
        let machine = if args.engine == "native" {
            Machine::load(image)
        } else {
            Machine::load_batched(image)
        }
        .map_err(anyhow::Error::msg)?;
        let result =
            diagnostics::run(&mut Native(machine), args.limit).map_err(anyhow::Error::msg)?;
        return Ok(result.worker_output());
    }
    let path = args
        .core
        .as_deref()
        .ok_or_else(|| anyhow::anyhow!("expected --core for libretro"))?;
    // SAFETY: only the explicitly supplied, trusted libretro core is loaded.
    let mut core = unsafe { Retro::load_diagnostic(path, image) }?;
    core.verify_engine(&args.engine)?;
    let result = diagnostics::run(&mut core, args.limit).map_err(anyhow::Error::msg)?;
    Ok(result.worker_output())
}

fn main() -> Result<()> {
    let args = Args::parse();
    let mut image = Vec::new();
    fs::File::open(&args.image)?
        .take(49169)
        .read_to_end(&mut image)?;
    let hash = hex::encode(Sha256::digest(&image));
    ensure!(
        include_str!("../../../../Tests/suites.sha256")
            .lines()
            .any(|line| line.starts_with(&hash)),
        "expected a pinned RAM diagnostic"
    );
    let result = run(&args, &image)?;
    fs::File::create_new(args.result)?.write_all(result.as_bytes())?;
    Ok(())
}
