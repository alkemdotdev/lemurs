//! Local-only verification. A proposal never stages, commits or publishes anything.
use lemurs_workspace::{Review, VerifiedRun, Workspace};
use std::{
    fs,
    io::Write,
    path::{Path, PathBuf},
};
use tempfile::NamedTempFile;

type Result<T> = std::result::Result<T, Box<dyn std::error::Error>>;

#[derive(clap::Args)]
pub struct Verify {
    /// JSON produced by a full-game "lemurs grade --category" run.
    receipt: PathBuf,
    /// Cartridge for both power-on replays.
    #[arg(long)]
    rom: PathBuf,
    /// Exact recording that produced the grade.
    #[arg(long)]
    input: PathBuf,
    /// Print a machine-readable report instead of the summary.
    #[arg(long)]
    json: bool,
}

#[derive(clap::Args)]
pub struct Submit {
    #[command(flatten)]
    check: Verify,
    /// Review TOML with attribution, eligibility and public sources.
    #[arg(long, value_name = "FILE")]
    metadata: PathBuf,
    /// Save the proposed runs.json to a new file. Omit to preview only.
    #[arg(long, value_name = "FILE")]
    out: Option<PathBuf>,
}

impl Verify {
    fn check(&self, workspace: &Workspace) -> Result<VerifiedRun> {
        let receipt =
            fs::read_to_string(&self.receipt).map_err(|_| "cannot read candidate receipt")?;
        Ok(workspace.verify(&receipt, &self.rom, &self.input)?)
    }

    pub fn run(self) -> Result<()> {
        let verified = self.check(&Workspace::find(&std::env::current_dir()?)?)?;
        if self.json {
            println!("{}", serde_json::to_string(&verified)?);
        } else {
            summary(&verified);
        }
        Ok(())
    }
}

fn summary(v: &VerifiedRun) {
    println!(
        "{} · {} · {} frames ({}ms)",
        v.game(),
        v.category(),
        v.frames(),
        v.milliseconds()
    );
    println!(
        "Two cold replays matched at frame {}. Reference engine: {}.",
        v.finishes()[0],
        v.reference_engine()
    );
}

fn write_new(path: &Path, ledger: &str) -> Result<()> {
    let mut temp = NamedTempFile::new_in(path.parent().unwrap_or_else(|| Path::new(".")))?;
    temp.write_all(ledger.as_bytes())?;
    temp.persist_noclobber(path)
        .map_err(|_| "cannot save proposal; choose an unused --out file")?;
    Ok(())
}

impl Submit {
    pub fn run(self) -> Result<()> {
        if let Some(out) = &self.out
            && out.try_exists()?
        {
            return Err("choose a new file for --out".into());
        }
        let workspace = Workspace::find(&std::env::current_dir()?)?;
        let review = Review::from_toml(
            &fs::read_to_string(&self.metadata).map_err(|_| "cannot read --metadata file")?,
        )?;
        let verified = self.check.check(&workspace)?;
        let proposal = workspace.submission(&verified, &review)?;
        if let Some(out) = &self.out {
            write_new(out, &proposal.ledger)?;
        }
        if self.check.json {
            println!(
                "{}",
                serde_json::json!({"status":"proposal","verification":verified,
                "run":proposal.run,"written":self.out.is_some()})
            );
        } else {
            summary(&verified);
            println!(
                "Proposed row {} by {}",
                review.id,
                review.authors.join(", ")
            );
            println!("{}", serde_json::to_string_pretty(&proposal.run)?);
            if self.out.is_some() {
                println!("Saved a proposed ledger. Review its diff against the game's runs.json.");
            } else {
                println!("Preview only. Use --out FILE to save a proposed runs.json.");
            }
        }
        Ok(())
    }
}
