use lemurs_workspace::Workspace;
use std::path::PathBuf;

#[derive(clap::Args)]
pub struct Grade {
    game: Option<String>,
    /// Local cartridge file.
    #[arg(long)]
    rom: PathBuf,
    /// Recorded controller inputs in the game's format.
    #[arg(long)]
    input: PathBuf,
}

impl Grade {
    pub fn run(self) -> Result<(), lemurs_workspace::Error> {
        let cwd = std::env::current_dir()?;
        let workspace = Workspace::find(&cwd)?;
        let game = workspace.select(self.game.as_deref(), &cwd)?;
        let receipt = workspace.grade(&game, &self.rom, &self.input)?;
        print!("{receipt}");
        Ok(())
    }
}
