mod media;

use clap::{Parser, Subcommand};
use lemurs_workspace::Workspace;

#[derive(Parser)]
#[command(
    name = "lemurs",
    about = "Check game models, compare observations and verify media"
)]
struct Cli {
    #[command(subcommand)]
    command: Command,
}

#[derive(Subcommand)]
enum Command {
    /// Compare CPU cycles or generated NES programs. See "lemurs difftest --help".
    #[command(disable_help_flag = true)]
    Difftest {
        #[arg(trailing_var_arg = true, allow_hyphen_values = true)]
        args: Vec<std::ffi::OsString>,
    },
    /// Inspect, compare, optimize and verify project media.
    #[command(subcommand)]
    Media(media::Media),
    /// List game IDs available in this checkout.
    List,
    /// Check an explicit game, or infer it from the current folder.
    Check { game: Option<String> },
    /// Identify an exact supported NES cartridge image.
    Identify { path: std::path::PathBuf },
}

fn main() -> std::process::ExitCode {
    match run() {
        Ok(()) => std::process::ExitCode::SUCCESS,
        Err(error) => {
            eprintln!("lemurs: {error:#}");
            std::process::ExitCode::FAILURE
        }
    }
}

fn run() -> Result<(), Box<dyn std::error::Error>> {
    let cli = Cli::parse();
    match cli.command {
        Command::Difftest { args } => {
            use std::process::Command;
            let workspace = Workspace::find(&std::env::current_dir()?)?;
            if !args.iter().any(|arg| arg == "--help" || arg == "-h")
                && !Command::new("lake")
                    .current_dir(workspace.root())
                    .args(["build", "mos6502-oracle"])
                    .status()?
                    .success()
            {
                return Err("failed to build the CPU model".into());
            }
            // Leave the working directory intact so relative fixture paths keep their meaning.
            let oracle = workspace.root().join(".lake/build/bin/mos6502-oracle");
            let result = Command::new("cargo")
                .args([
                    "run",
                    "--locked",
                    "--quiet",
                    "--release",
                    "-p",
                    "lemurs-nes-cpucheck",
                    "--bin",
                    "difftest",
                    "--",
                    "--oracle",
                ])
                .arg(oracle)
                .args(args)
                .status()?;
            if !result.success() {
                return Err("CPU comparison failed".into());
            }
        }
        Command::Media(command) => command.run()?,
        Command::List => {
            let workspace = Workspace::find(&std::env::current_dir()?)?;
            for game in workspace.games()? {
                println!("{}", game.id);
            }
        }
        Command::Check { game } => {
            let cwd = std::env::current_dir()?;
            let workspace = Workspace::find(&cwd)?;
            let game = workspace.select(game.as_deref(), &cwd)?;
            workspace.check(&game)?;
            println!("{}: {} cases passed", game.id, game.case_count());
        }
        Command::Identify { path } => {
            let workspace = Workspace::find(&std::env::current_dir()?)?;
            let game = lemurs_nes_cartridge::identify_file(
                &path,
                &workspace.root().join("Lemurs/NES/Games"),
            )?;
            println!("{}: exact file match (mapper {})", game.name, game.mapper);
        }
    }
    Ok(())
}
