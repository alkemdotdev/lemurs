use lemurs_workspace::{Candidate, Workspace};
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
    /// Grade a full game in this category. Omit for the game's default grader.
    #[arg(long, value_name = "NAME")]
    category: Option<String>,
    /// Select an engine ID or alias listed by "lemurs engines".
    #[arg(long, requires = "category")]
    engine: Option<String>,
    /// Check every requested observation against the reference engine.
    #[arg(long, requires = "engine")]
    compare_with: Option<String>,
    /// Keep only the pictures or rows the full-game finish check needs.
    #[arg(long, requires = "category")]
    headless: bool,
}

impl Grade {
    pub fn run(self) -> Result<(), lemurs_workspace::Error> {
        let cwd = std::env::current_dir()?;
        let workspace = Workspace::find(&cwd)?;
        let game = workspace.select(self.game.as_deref(), &cwd)?;
        let receipt = match self.category.as_deref() {
            None => workspace.grade(&game, &self.rom, &self.input)?,
            Some(category) => workspace.grade_candidate(
                &game,
                &self.rom,
                &self.input,
                Candidate {
                    category,
                    engine: self.engine.as_deref(),
                    compare_with: self.compare_with.as_deref(),
                    headless: self.headless,
                },
            )?,
        };
        print!("{receipt}");
        Ok(())
    }
}
