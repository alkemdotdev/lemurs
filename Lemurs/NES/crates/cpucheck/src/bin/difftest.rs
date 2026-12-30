//! Differential checks deliberately keep the expected answer out of the Lean input.
use anyhow::{Result, ensure};
use clap::{Parser, Subcommand};
use lemurs_nes_cpucheck::{
    programs,
    vectors::{self, Corpus, Field, Level},
};
use std::path::PathBuf;

#[derive(Parser)]
#[command(about = "Check Lean CPU traces against independent references")]
struct Args {
    #[command(subcommand)]
    command: Check,
    /// Path to the executable produced by lake build mos6502-oracle.
    #[arg(long, default_value = ".lake/build/bin/mos6502-oracle")]
    oracle: PathBuf,
}
#[derive(Subcommand)]
enum Check {
    /// One recorded cycle-by-cycle test for every opcode on each chip.
    Smoke,
    /// Run pinned SingleStepTests v1 files from an external directory.
    Vectors {
        /// Directory containing the profile folders, relative to the current directory.
        #[arg(default_value = ".local/vectors")]
        directory: PathBuf,
        /// Download missing selected files with curl. Reuse only verified files.
        #[arg(long)]
        fetch: bool,
        #[arg(long,default_value="both",value_parser=["6502","nes6502","both"])]
        profile: String,
        /// Two hexadecimal digits, e.g. 6c.
        #[arg(long,value_parser=parse_opcode)]
        opcode: Option<u8>,
        #[arg(long, value_enum, default_value = "cycle")]
        level: Level,
        /// Compare only this field (repeatable). Halt status is always checked.
        #[arg(long = "field", value_enum)]
        fields: Vec<Field>,
        #[arg(long, default_value_t = 4)]
        jobs: usize,
    },
    /// Compare deterministic NES programs against TetaNES after each instruction.
    Random {
        #[arg(long, default_value_t = 0)]
        seed: u64,
        #[arg(long, default_value_t = 16)]
        programs: usize,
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
    let oracle = &args.oracle;
    match args.command {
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
