mod grade;
mod history;
mod media;
mod movie;
mod playback;
mod search;
mod submission;

use clap::{Parser, Subcommand};
use lemurs_replay::trace::{Level, Trace};
use lemurs_workspace::{ReplayOptions, Workspace};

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
    /// Compare full-frame performance on the same NTSC benchmark cartridge.
    #[command(name = "bench-nesemu", disable_help_flag = true)]
    BenchNesemu {
        #[arg(trailing_var_arg = true, allow_hyphen_values = true)]
        args: Vec<std::ffi::OsString>,
    },
    /// Compare CPU cycles, generated programs or an NES cartridge. See "lemurs difftest --help".
    #[command(disable_help_flag = true)]
    Difftest {
        #[arg(trailing_var_arg = true, allow_hyphen_values = true)]
        args: Vec<std::ffi::OsString>,
    },
    /// Read, filter and export checked benchmark trials.
    History(history::HistoryArgs),
    /// Inspect, compare, optimize and verify project media.
    #[command(subcommand)]
    Media(media::Media),
    /// Explain or repair the header of an NES image. See "lemurs nes --help".
    #[command(disable_help_flag = true)]
    Nes {
        #[arg(trailing_var_arg = true, allow_hyphen_values = true)]
        args: Vec<std::ffi::OsString>,
    },
    /// Inspect and convert NES input movies without a game image.
    #[command(subcommand)]
    Movie(movie::MovieCommand),
    /// Replay a local image with the selected game's rules.
    Replay {
        /// Game ID from lemurs list. Omit inside a game folder.
        game: Option<String>,
        /// Local cartridge file. A relative path starts in your current directory.
        #[arg(long)]
        rom: std::path::PathBuf,
        /// Run an independent emulator on this recording as well.
        #[arg(long, conflicts_with = "compare")]
        cross_check: bool,
        /// Directory of independent RAM and pixel traces, when available.
        #[arg(long)]
        compare: Option<std::path::PathBuf>,
        /// Replay a local movie using the selected game's input and timing rules.
        #[arg(long, value_name = "FILE", conflicts_with_all = ["cross_check", "compare"])]
        movie: Option<std::path::PathBuf>,
        /// Choose an engine for --movie by ID or alias. Defaults to the reference.
        #[arg(long, requires = "movie")]
        engine: Option<String>,
        /// Compare the selected --engine against the reference at each frame.
        #[arg(long, requires = "engine")]
        compare_with: Option<String>,
        /// With --movie, write replay and judging costs per batch to a new file.
        #[arg(long, requires = "movie", value_name = "FILE")]
        profile: Option<std::path::PathBuf>,
        /// With --movie, keep only the picture rows the finish check needs.
        #[arg(long, requires = "movie")]
        headless: bool,
    },
    /// Grade a local recording from power-on with the selected game’s rules.
    Grade(grade::Grade),
    /// Reproduce a grade from power-on with its engine and the platform reference.
    Verify(submission::Verify),
    /// Verify a grade and preview a local run proposal for human review.
    Submit(submission::Submit),
    /// Try single-button edits or row deletions in a reviewed NES recording.
    Search(search::Search),
    /// List game IDs available in this checkout.
    List {
        /// Export the complete platform and game registry, including site-only games.
        #[arg(long)]
        json: bool,
    },
    /// List engines, aliases and observations for each platform.
    Engines {
        /// Limit results to one platform, such as nes.
        platform: Option<String>,
    },
    /// Check an explicit game, or infer it from the current folder.
    Check {
        /// Game ID from lemurs list. Omit inside a game folder.
        game: Option<String>,
    },
    /// Compare JSON traces at the same level and clock (bare arrays are frames).
    Compare {
        /// Expected observations in JSON.
        reference: std::path::PathBuf,
        /// Trace to compare against the reference.
        candidate: std::path::PathBuf,
        /// Require this sampling level (cycle, instruction or frame).
        #[arg(long)]
        level: Option<Level>,
        /// Require this exact clock and origin, e.g. cpu/reset. Reject legacy arrays.
        #[arg(long)]
        clock: Option<String>,
        /// Also require the raw input to match on each row.
        #[arg(long)]
        input: bool,
        /// Compare only these field names (repeatable, defaults to all).
        #[arg(long = "field")]
        fields: Vec<String>,
    },
    /// Play an NTSC recording on the Lean NES from power-on.
    Playback(playback::Playback),
    /// Identify an exact supported NES cartridge image.
    Identify {
        /// Local NES cartridge file.
        path: std::path::PathBuf,
    },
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
        Command::BenchNesemu { args } => {
            let status = std::process::Command::new("cargo")
                .args([
                    "run",
                    "--release",
                    "--quiet",
                    "--locked",
                    "-p",
                    "bench-nesemu",
                    "--",
                ])
                .args(args)
                .status()?;
            if !status.success() {
                return Err("NES benchmark failed".into());
            }
        }
        Command::Difftest { args } => {
            use std::process::Command;
            let workspace = Workspace::find(&std::env::current_dir()?)?;
            let target = if args.first().is_some_and(|arg| arg == "console") {
                "nes-instructions"
            } else {
                "mos6502-oracle"
            };
            if !args.iter().any(|arg| arg == "--help" || arg == "-h")
                && !Command::new("lake")
                    .current_dir(workspace.root())
                    .args(["build", target])
                    .status()?
                    .success()
            {
                return Err("failed to build the Lean model".into());
            }
            // Leave the working directory intact so relative fixture paths keep their meaning.
            let oracle = workspace.root().join(".lake/build/bin").join(target);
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
                return Err("differential check failed".into());
            }
        }
        Command::History(args) => args.run()?,
        Command::Media(command) => command.run()?,
        Command::Movie(command) => command.run()?,
        Command::Nes { args } => {
            let status = std::process::Command::new("cargo")
                .args(["run", "--release", "--quiet", "--locked"])
                .args(["-p", "lemurs-nes-header", "--"])
                .args(args)
                .status()?;
            if !status.success() {
                return Err("NES header check failed".into());
            }
        }
        Command::Replay {
            game,
            rom,
            compare,
            cross_check,
            movie,
            engine,
            compare_with,
            profile,
            headless,
        } => {
            let cwd = std::env::current_dir()?;
            let workspace = Workspace::find(&cwd)?;
            let game = workspace.select(game.as_deref(), &cwd)?;
            if let Some(movie) = movie {
                workspace.replay_movie_with_options(
                    &game,
                    &rom,
                    &movie,
                    ReplayOptions {
                        engine: engine.as_deref(),
                        compare_with: compare_with.as_deref(),
                        profile: profile.as_deref(),
                        headless,
                    },
                )?;
                return Ok(());
            }
            let mode = if cross_check {
                lemurs_workspace::Reference::Fresh
            } else if let Some(dir) = compare.as_deref() {
                lemurs_workspace::Reference::Files(dir)
            } else {
                lemurs_workspace::Reference::Stored
            };
            workspace.replay(&game, &rom, mode)?;
        }
        Command::Grade(args) => args.run()?,
        Command::Verify(args) => args.run()?,
        Command::Submit(args) => args.run()?,
        Command::Search(args) => args.run()?,
        Command::List { json } => {
            let workspace = Workspace::find(&std::env::current_dir()?)?;
            if json {
                println!("{}", serde_json::to_string_pretty(&workspace.registry()?)?);
            } else {
                for game in workspace.games()? {
                    println!("{}", game.id);
                }
            }
        }
        Command::Engines { platform } => {
            let catalog = Workspace::find(&std::env::current_dir()?)?.registry()?;
            if let Some(name) = &platform
                && !catalog.platforms.contains_key(name)
            {
                return Err(format!("unknown platform '{name}'").into());
            }
            for (name, p) in &catalog.platforms {
                if platform.as_ref().is_some_and(|chosen| chosen != name) {
                    continue;
                }
                let Some(default) = &p.playback.replay else {
                    println!("{name}: no replay engines");
                    continue;
                };
                println!("{} ({name})", p.display_name);
                for (id, e) in &p.playback.engines {
                    let aliases = std::iter::once(e.adapter.as_str())
                        .chain(e.aliases.iter().map(String::as_str))
                        .collect::<Vec<_>>()
                        .join(", ");
                    let reference = if *id == default.reference {
                        " [reference]"
                    } else {
                        ""
                    };
                    println!("  {id}{reference} ({aliases})   {}", e.provides.join(", "));
                }
            }
        }
        Command::Check { game } => {
            let cwd = std::env::current_dir()?;
            let workspace = Workspace::find(&cwd)?;
            let game = workspace.select(game.as_deref(), &cwd)?;
            workspace.check(&game)?;
            println!("{}: {} cases passed", game.id, game.case_count());
        }
        Command::Compare {
            reference,
            candidate,
            level,
            clock,
            input,
            fields,
        } => {
            let read = |side: &str, path: std::path::PathBuf| {
                let source = format!("{side} {}", path.display());
                if !path
                    .metadata()
                    .map_err(|e| format!("{source}: {e}"))?
                    .is_file()
                {
                    return Err(format!("{source}: expected a regular trace file"));
                }
                let bytes = std::fs::read(&path).map_err(|e| format!("{source}: {e}"))?;
                Trace::from_json(&bytes).map_err(|e| format!("{source}: {e}"))
            };
            let reference = read("reference", reference)?;
            let candidate = read("candidate", candidate)?;
            if let Some(expected) = clock {
                reference.require_clock(&expected)?;
            }
            let origin = reference.clock_label();
            let unit = reference.level();
            let count = reference.row_count();
            let fields: Vec<_> = fields.iter().map(String::as_str).collect();
            if let Some(difference) = reference.compare(candidate, level, &fields, input)? {
                return Err(difference.to_string().into());
            }
            let suffix = if count == 1 { "" } else { "s" };
            let scope = if fields.is_empty() {
                "all fields".into()
            } else {
                format!("fields {fields:?}")
            };
            let inputs = if input { "checked" } else { "ignored" };
            println!(
                "Selected observations match. {count} {unit}{suffix} | clock {origin} | {scope} | input {inputs}"
            );
        }
        Command::Playback(command) => command.run()?,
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

#[cfg(test)]
#[path = "../../../infra/cli_reference.rs"]
mod cli_reference;

#[test]
fn cli_reference_matches_the_parser() {
    use clap::CommandFactory;
    cli_reference::check(Cli::command(), "lemurs");
}
