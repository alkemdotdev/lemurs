use crate::movie::save_new;
use lemurs_nes_movie::{MAX_BYTES, fm2};
use lemurs_workspace::{SearchAction, SearchPlan, Workspace};
use serde_json::Value;
use sha2::{Digest, Sha256};
use std::{fs::File, io::Read, path::PathBuf};

type Result<T> = std::result::Result<T, Box<dyn std::error::Error>>;
const BUTTONS: &str = "A,B,Select,Start,Up,Down,Left,Right";

#[derive(clap::Args)]
pub struct Search {
    /// Game ID from lemurs list. Omit inside a game folder.
    game: Option<String>,
    /// Local cartridge file.
    #[arg(long)]
    rom: PathBuf,
    /// Reviewed seed FM2. The original is never overwritten.
    #[arg(long)]
    input: PathBuf,
    /// Category of the seed recording.
    #[arg(long)]
    category: String,
    /// First FM2 row to change, one-based and after Start.
    #[arg(long)]
    from_row: u32,
    /// Last FM2 row to change, inclusive and no later than victory.
    #[arg(long)]
    to_row: u32,
    /// Maximum number of proposals to test (1–4096).
    #[arg(long, value_parser = clap::value_parser!(u32).range(1..=4096))]
    budget: u32,
    /// Controller to edit.
    #[arg(long, default_value_t = 1, value_parser = clap::value_parser!(u8).range(1..=2))]
    port: u8,
    /// Comma-separated buttons. Try each in order before moving to the next row.
    #[arg(long, default_value = BUTTONS)]
    buttons: String,
    /// Remove one complete row instead of toggling a button.
    #[arg(long, conflicts_with_all = ["buttons", "port"])]
    delete_row: bool,
    /// Replay each proposal from power-on instead of using checkpoints.
    #[arg(long)]
    cold: bool,
    /// Create a new FM2 with the verified winner, retaining the seed on ties.
    #[arg(long, value_name = "FILE")]
    out: Option<PathBuf>,
}

impl Search {
    pub fn run(self) -> Result<()> {
        let cwd = std::env::current_dir()?;
        let workspace = Workspace::find(&cwd)?;
        let game = workspace.select(self.game.as_deref(), &cwd)?;
        if let Some(path) = &self.out
            && path.try_exists()?
        {
            return Err("choose a new file for --out".into());
        }
        let action = if self.delete_row {
            SearchAction::DeleteRow
        } else {
            SearchAction::Toggle {
                port: self.port,
                buttons: &self.buttons,
            }
        };
        let plan = SearchPlan {
            category: &self.category,
            from_row: self.from_row,
            to_row: self.to_row,
            budget: self.budget,
            action,
            cold: self.cold,
        };
        let mut report = workspace.search(&game, &self.rom, &self.input, plan)?;
        let change = checked_edit(plan, &report["edit"])?;
        if let Some(path) = self.out {
            let mut seed = Vec::new();
            File::open(self.input)?
                .take(MAX_BYTES as u64 + 1)
                .read_to_end(&mut seed)?;
            if seed.len() > MAX_BYTES || report["input_sha256"] != sha(&seed) {
                return Err("the seed changed before export".into());
            }
            let bytes = match change {
                None => seed,
                Some(edit) => apply(&seed, edit)?,
            };
            save_new(&path, &bytes).map_err(|e| format!("writing --out: {e}"))?;
            report["output_sha256"] = sha(&bytes).into();
        }
        println!("{report}");
        Ok(())
    }
}

fn sha(bytes: &[u8]) -> String {
    hex::encode(Sha256::digest(bytes))
}

enum Edit {
    Delete(usize),
    Toggle { index: usize, pad: usize, mask: u8 },
}

// Check the exact proposal order, including a budget cut partway through a row.
fn checked_edit(plan: SearchPlan<'_>, edit: &Value) -> Result<Option<Edit>> {
    if edit.is_null() {
        return Ok(None);
    }
    let row = edit["row"].as_u64().ok_or("expected a search edit row")?;
    if !(u64::from(plan.from_row)..=u64::from(plan.to_row)).contains(&row) {
        return Err("search edit outside the requested rows".into());
    }
    let index = row as usize - 1;
    let offset = row - u64::from(plan.from_row);
    let (proposal, change) = match plan.action {
        SearchAction::DeleteRow => {
            if edit["port"] != 0 || edit["button"] != "delete-row" || edit["mask"] != 0 {
                return Err("expected a row deletion".into());
            }
            (offset, Edit::Delete(index))
        }
        SearchAction::Toggle { port, buttons } => {
            let name = edit["button"].as_str().ok_or("expected a search button")?;
            let bit = BUTTONS
                .split(',')
                .position(|b| name.eq_ignore_ascii_case(b))
                .ok_or("unknown button in search edit")?;
            let mask = 1u8 << bit;
            if edit["port"] != port || edit["mask"] != mask {
                return Err("search edit has the wrong port or button mask".into());
            }
            let ordinal = buttons
                .split(',')
                .position(|b| name.eq_ignore_ascii_case(b))
                .ok_or("search edit uses an unrequested button")?;
            let proposal = offset * buttons.split(',').count() as u64 + ordinal as u64;
            (
                proposal,
                Edit::Toggle {
                    index,
                    pad: usize::from(port - 1),
                    mask,
                },
            )
        }
    };
    if proposal >= u64::from(plan.budget) {
        return Err("search edit exceeds the requested budget".into());
    }
    Ok(Some(change))
}

fn apply(seed: &[u8], edit: Edit) -> Result<Vec<u8>> {
    let mut movie = fm2::decode(seed)?;
    let outside = "search edit falls outside the seed";
    match edit {
        Edit::Delete(index) => {
            if index >= movie.frames.len() {
                return Err(outside.into());
            }
            movie.frames.remove(index);
        }
        Edit::Toggle { index, pad, mask } => {
            movie.frames.get_mut(index).ok_or(outside)?.pads[pad] ^= mask;
        }
    }
    let bytes = fm2::encode(&movie)?;
    if fm2::decode(&bytes)? != movie {
        return Err("FM2 export changed the proposed movie".into());
    }
    Ok(bytes)
}
