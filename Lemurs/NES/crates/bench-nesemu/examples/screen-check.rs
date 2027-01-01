//! Reproduce the secondary screen evidence without changing a RAM verdict.
use anyhow::{Context, Result, ensure};
use bench_nesemu::libretro::Retro;
use clap::Parser;
use serde::Deserialize;
use sha2::{Digest, Sha256};
use std::{
    collections::{BTreeSet, HashMap},
    env, fs,
    path::PathBuf,
    process::Command,
};

#[derive(Parser)]
struct Args {
    /// Directory with the trusted libretro cores from the reference build.
    #[arg(long)]
    cores: PathBuf,
    /// Directory of unmodified public diagnostic cartridges.
    #[arg(long)]
    roms: PathBuf,
    /// Each (engine, cartridge, frame) probe owns its process.
    #[arg(long, hide = true)]
    probe: Option<usize>,
}

#[derive(Deserialize)]
struct Evidence {
    core_sha256: HashMap<String, String>,
    reference_failure_rom: String,
    reference_failure_rom_sha256: String,
    reference_failure_label_sha256: String,
    cases: Vec<Observation>,
}

#[derive(Deserialize)]
struct Observation {
    engine: String,
    rom: String,
    rom_sha256: String,
    first_target_frame: u32,
    screen_sha256: String,
    reference_engine: String,
    reference_frame: u32,
    reference_screen_sha256: String,
    visual_observation: String,
}

#[derive(Ord, PartialOrd, Eq, PartialEq)]
struct Probe<'a> {
    engine: &'a str,
    rom: &'a str,
    rom_sha256: &'a str,
    frame: u32,
    screen: Option<&'a str>,
    failure: bool,
}

fn digest(data: &[u8]) -> String {
    hex::encode(Sha256::digest(data))
}

impl Probe<'_> {
    fn run(&self, args: &Args, evidence: &Evidence) -> Result<()> {
        let image = fs::read(args.roms.join(self.rom))?;
        ensure!(
            digest(&image) == self.rom_sha256,
            "wrong cartridge revision"
        );
        let lib = args.cores.join(format!(
            "{}_libretro.{}",
            self.engine,
            env::consts::DLL_EXTENSION
        ));
        ensure!(
            Some(&digest(&fs::read(&lib)?)) == evidence.core_sha256.get(self.engine),
            "expected the recorded core build"
        );
        // SAFETY: use the caller's trusted library only after verifying the pinned digest.
        let mut core = unsafe { Retro::load_diagnostic(&lib, &image) }?;
        core.verify_engine(self.engine)?;
        ensure!((2..=3600).contains(&self.frame), "invalid screen interval");
        for _ in 2..self.frame {
            core.run_diagnostic(0)?;
        }
        let mut previous = None;
        for _ in 0..2 {
            let rgb = core.run_with_crop(0, 0, 0, 256, 240)?;
            let low = *rgb.iter().min().context("no video")?;
            let mask = rgb.iter().map(|v| u8::from(*v != low)).collect::<Vec<_>>();
            ensure!(mask.contains(&1), "blank screen");
            ensure!(
                previous.as_ref().is_none_or(|last| last == &mask),
                "unstable screen"
            );
            if let Some(want) = self.screen {
                ensure!(digest(&mask) == want, "unexpected screen");
            }
            if self.failure {
                let word = mask
                    .as_chunks::<256>()
                    .0
                    .iter()
                    .skip(216)
                    .take(8)
                    .flat_map(|line| line[8..56].iter().copied())
                    .collect::<Vec<_>>();
                ensure!(
                    digest(&word) == evidence.reference_failure_label_sha256,
                    "wrong failure label"
                );
            }
            previous = Some(mask);
        }
        Ok(())
    }
}

fn main() -> Result<()> {
    let args = Args::parse();
    let data: Evidence = serde_json::from_str(include_str!(
        "../../../../../benchmarks/nesemu/screens/observations.json"
    ))?;
    let mut probes = BTreeSet::new();
    probes.insert(Probe {
        engine: "quicknes",
        rom: &data.reference_failure_rom,
        rom_sha256: &data.reference_failure_rom_sha256,
        frame: 550,
        screen: None,
        failure: true,
    });
    for c in &data.cases {
        let failure = c.visual_observation == "matches failure label";
        ensure!(
            (c.screen_sha256 == c.reference_screen_sha256) == !failure
                && (failure || c.visual_observation == "matches RAM-pass screen"),
            "inconsistent comparison"
        );
        probes.insert(Probe {
            engine: &c.reference_engine,
            rom: &c.rom,
            rom_sha256: &c.rom_sha256,
            frame: c.reference_frame,
            screen: Some(&c.reference_screen_sha256),
            failure: false,
        });
        for frame in [c.first_target_frame, 3600] {
            probes.insert(Probe {
                engine: &c.engine,
                rom: &c.rom,
                rom_sha256: &c.rom_sha256,
                frame,
                screen: Some(&c.screen_sha256),
                failure,
            });
        }
    }
    if let Some(i) = args.probe {
        return probes
            .iter()
            .nth(i)
            .context("unknown probe")?
            .run(&args, &data);
    }
    for (i, p) in probes.iter().enumerate() {
        let status = Command::new(env::current_exe()?)
            .arg("--cores")
            .arg(&args.cores)
            .arg("--roms")
            .arg(&args.roms)
            .arg("--probe")
            .arg(i.to_string())
            .status()?;
        ensure!(
            status.success(),
            "{} {} frame {}: {status}",
            p.engine,
            p.rom,
            p.frame
        );
    }
    println!(
        "Reproduced {} screen observations in {} cold boots.",
        data.cases.len(),
        probes.len()
    );
    Ok(())
}
