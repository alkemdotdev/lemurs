use clap::{Parser, Subcommand};
use lemurs_workspace::Workspace;

#[derive(Parser)]
#[command(name = "lemurs", about = "Run the Lean model checks for a Lemurs game")]
struct Cli {
    #[command(subcommand)]
    command: Command,
}

#[derive(Subcommand)]
enum Command {
    /// List game IDs available in this checkout.
    List,
    /// Check an explicit game, or infer it from the current folder.
    Check { game: Option<String> },
}

fn main() -> std::process::ExitCode {
    match run() {
        Ok(()) => std::process::ExitCode::SUCCESS,
        Err(error) => {
            eprintln!("lemurs: {error}");
            std::process::ExitCode::FAILURE
        }
    }
}

fn run() -> Result<(), Box<dyn std::error::Error>> {
    let cli = Cli::parse();
    let cwd = std::env::current_dir()?;
    let workspace = Workspace::find(&cwd)?;
    match cli.command {
        Command::List => {
            for game in workspace.games()? {
                println!("{}", game.id);
            }
        }
        Command::Check { game } => {
            let game = workspace.select(game.as_deref(), &cwd)?;
            workspace.check(&game)?;
            println!("{}: {} cases passed", game.id, game.case_count());
        }
    }
    Ok(())
}
