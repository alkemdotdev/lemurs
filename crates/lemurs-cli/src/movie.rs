use clap::Subcommand;
use lemurs_nes_movie::{Format, Movie, Region, read};
use std::io::Write;
use std::path::{Path, PathBuf};

#[derive(Subcommand)]
pub enum MovieCommand {
    /// Show timing, ports and command counts for .fm2, .fcm, .bk2 or .json.
    Inspect {
        /// Local movie in FM2, FCM, BK2 or JSON format.
        input: PathBuf,
        /// Include the input at this zero-based frame index.
        #[arg(long)]
        frame: Option<usize>,
        /// Include author credits stored in this recording.
        #[arg(long)]
        authors: bool,
    },
    /// Convert by extension and verify every input before creating a new file.
    Convert {
        /// Local movie in FM2, FCM, BK2 or JSON format.
        input: PathBuf,
        /// New .fm2, .fcm, .bk2 or .json file. JSON retains the decoded headers.
        output: PathBuf,
    },
}

impl MovieCommand {
    pub fn run(self) -> Result<(), Box<dyn std::error::Error>> {
        match self {
            Self::Inspect {
                input,
                frame,
                authors,
            } => inspect(&read(&input)?, frame, authors)?,
            Self::Convert { input, output } => {
                let source = Format::from_path(&input)?;
                let movie = read(&input)?;
                let format = Format::from_path(&output)?;
                let bytes = format.encode(&movie)?;
                let decoded = format.decode(&bytes)?;
                verify(&movie, &decoded)?;
                save_new(&output, &bytes).map_err(|e| format!("writing movie: {e}"))?;
                // Some source data has no counterpart in the decoded headers.
                // A comparison alone would miss it even on same-format exports.
                match source {
                    Format::Fcm => eprintln!(
                        "Keep the original FCM. Conversion omits embedded state and normalizes startup and sync flags."
                    ),
                    Format::Bk2 => eprintln!(
                        "Keep the original BK2. Conversion omits archive version stamps and normalizes the input log."
                    ),
                    Format::Fm2 | Format::Json => {}
                }
                if movie.headers != decoded.headers {
                    eprintln!("Metadata changed. JSON retains the decoded headers.");
                }
                println!(
                    "Verified {}, both ports, commands and region.",
                    frame_count(&movie)
                );
            }
        }
        Ok(())
    }
}

fn frame_count(movie: &Movie) -> String {
    let count = movie.frames.len();
    let suffix = if count == 1 { "" } else { "s" };
    format!("{count} frame{suffix}")
}

fn inspect(movie: &Movie, index: Option<usize>, authors: bool) -> Result<(), String> {
    let count = movie.frames.len();
    if let Some(i) = index
        && i >= count
    {
        return Err(format!("frame {i} outside recording (indices 0..{count})"));
    }
    let region = match movie.region {
        Region::Ntsc => "NTSC",
        Region::Pal => "PAL",
    };
    let [p1, p2] = movie.ports.map(|on| if on { "pad" } else { "none" });
    let flags = |mask| {
        movie
            .frames
            .iter()
            .filter(|f| f.commands & mask != 0)
            .count()
    };
    println!(
        "NES {region} | {} | port 0 {p1} | port 1 {p2}",
        frame_count(movie)
    );
    println!(
        "Reset flags {} | power flags {} | headers {}",
        flags(1),
        flags(2),
        movie.headers.len()
    );
    for (key, value) in &movie.headers {
        if authors && key == "author" {
            println!("Author {value:?}");
        }
    }
    if let Some(i) = index {
        let row = movie.frames[i];
        println!(
            "Frame {i} | commands {} | P1 {:#04x} | P2 {:#04x}",
            row.commands, row.pads[0], row.pads[1]
        );
    }
    Ok(())
}

fn verify(source: &Movie, result: &Movie) -> Result<(), String> {
    if source.region != result.region || source.ports != result.ports {
        return Err("conversion changed region or connected ports".into());
    }
    for (i, (a, b)) in source.frames.iter().zip(&result.frames).enumerate() {
        if a != b {
            return Err(format!(
                "conversion changed frame {i}: expected {a:?}, got {b:?}"
            ));
        }
    }
    if source.frames.len() != result.frames.len() {
        return Err(format!(
            "conversion changed frame count: expected {}, got {}",
            source.frames.len(),
            result.frames.len()
        ));
    }
    Ok(())
}

pub(super) fn save_new(path: &Path, bytes: &[u8]) -> std::io::Result<()> {
    let mut temp = tempfile::NamedTempFile::new_in(path.parent().unwrap_or(Path::new(".")))?;
    temp.write_all(bytes)?;
    temp.persist_noclobber(path)?;
    Ok(())
}
