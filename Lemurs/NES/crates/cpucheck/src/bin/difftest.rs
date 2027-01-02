//! Differential checks deliberately keep the expected answer out of the Lean input.
use anyhow::{Result, ensure};
use clap::{Parser, Subcommand};
use lemurs_nes_cpucheck::{
    console, programs,
    vectors::{self, Corpus, Field, Level},
};
use std::path::PathBuf;

#[derive(Parser)]
#[command(about = "Check Lean CPU and console traces against independent references")]
struct Args {
    #[command(subcommand)]
    command: Check,
    /// Override the Lean executable (nes-instructions for console, mos6502-oracle otherwise).
    #[arg(long)]
    oracle: Option<PathBuf>,
}
#[derive(Subcommand)]
enum Check {
    /// Check one bus trace for every opcode on each chip.
    Smoke,
    /// Run pinned SingleStepTests v1 files from an external directory.
    Vectors {
        /// Directory containing the profile folders, relative to the current directory.
        #[arg(default_value = ".local/vectors")]
        directory: PathBuf,
        /// Download missing selected files with curl. Reuse only verified files.
        #[arg(long)]
        fetch: bool,
        /// Select the chip profile to check.
        #[arg(long,default_value="both",value_parser=["6502","nes6502","both"])]
        profile: String,
        /// Two hexadecimal digits, e.g. 6c.
        #[arg(long,value_parser=parse_opcode)]
        opcode: Option<u8>,
        /// Compare each instruction or each bus cycle.
        #[arg(long, value_enum, default_value = "cycle")]
        level: Level,
        /// Compare only this field (repeatable). Halt status is always checked.
        #[arg(long = "field", value_enum)]
        fields: Vec<Field>,
        /// Number of parallel workers, from 1 to 32.
        #[arg(long, default_value_t = 4)]
        jobs: usize,
    },
    /// Boot an NES image in Lean and TetaNES and compare after each instruction.
    Console(console::Options),
    /// Compare deterministic NES programs against TetaNES after each instruction.
    Random {
        /// Reuse a seed to repeat the same generated programs.
        #[arg(long, default_value_t = 0)]
        seed: u64,
        /// Number of programs to generate.
        #[arg(long, default_value_t = 16)]
        programs: usize,
        /// Number of steps per program.
        #[arg(long, default_value_t = 128)]
        steps: usize,
        /// Choose pc, s, a, x, y, p, c, z, i, d, v, n, cycles or ram (repeatable).
        #[arg(long = "field")]
        fields: Vec<String>,
    },
}

fn parse_opcode(s: &str) -> Result<u8, String> {
    if s.len() != 2 || !s.bytes().all(|c| c.is_ascii_hexdigit()) {
        return Err("use a two-digit hex opcode".into());
    }
    u8::from_str_radix(s, 16).map_err(|e| e.to_string())
}
fn main() -> Result<()> {
    let args = Args::parse();
    let default = if matches!(args.command, Check::Console(_)) {
        ".lake/build/bin/nes-instructions"
    } else {
        ".lake/build/bin/mos6502-oracle"
    };
    let oracle = args.oracle.as_deref().unwrap_or(default.as_ref());
    match args.command {
        Check::Console(options) => options.run(oracle),
        Check::Smoke => vectors::smoke(oracle),
        Check::Vectors {
            directory,
            fetch,
            profile,
            opcode,
            level,
            fields,
            jobs,
        } => {
            ensure!((1..=32).contains(&jobs), "expected 1..32 workers");
            let source = if fetch {
                Corpus::FetchMissing(&directory)
            } else {
                Corpus::Local(&directory)
            };
            rayon::ThreadPoolBuilder::new()
                .num_threads(jobs)
                .build()?
                .install(|| vectors::suite(oracle, source, &profile, opcode, level, fields))
        }
        Check::Random {
            seed,
            programs: count,
            steps,
            fields,
        } => programs::check(oracle, seed, count, steps, &fields),
    }
}

#[cfg(test)]
#[path = "../../../../../../infra/cli_reference.rs"]
mod cli_reference;

#[test]
fn cli_reference_matches_the_parser() {
    use clap::CommandFactory;
    // The wrapper has already supplied the oracle executable.
    let command = Args::command()
        .mut_arg("oracle", |arg| arg.hide(true))
        // Private cache paths never go in the public bundle.
        .mut_subcommand("vectors", |cmd| {
            cmd.mut_arg("directory", |a| a.hide_default_value(true))
        });
    cli_reference::check(command, "lemurs difftest");
}
