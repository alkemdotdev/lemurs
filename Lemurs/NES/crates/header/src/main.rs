//! Explain and repair the header of an NES image. `cargo lemurs nes` runs this.
use clap::{Parser, Subcommand};
use lemurs_nes_header::{
    image::Header,
    known::Known,
    repair::{Confidence, Hints, Report, repair},
};
use std::{error::Error, fs, io, path::PathBuf};

#[derive(Parser)]
#[command(name = "lemurs nes", about = "Work out the header of an NES image")]
struct Cli {
    #[command(subcommand)]
    command: Command,
}

#[derive(Subcommand)]
enum Command {
    /// Boot an image, say what its header gets wrong and how sure that is.
    Inspect {
        file: PathBuf,
        /// Write the image with the right header to a new file.
        #[arg(long, value_name = "FILE")]
        output: Option<PathBuf>,
        /// Write the image with the suggested header, which is only a guess.
        #[arg(long, requires = "output")]
        suggested: bool,
        /// Settle a case that stays unsure with this list of known images.
        #[arg(long, value_name = "FILE")]
        known: Option<PathBuf>,
    },
    /// Write a list of known images from files with good headers.
    Known {
        /// NES 2.0 images, or No-Intro DAT files with headers.
        #[arg(required = true)]
        sources: Vec<PathBuf>,
        /// Keep only the images that the runs get wrong or leave unsure.
        #[arg(long)]
        needed: bool,
        #[arg(long, value_name = "FILE")]
        output: PathBuf,
    },
}

fn explain(report: &Report) {
    let describe = |header: &Header| {
        let Header {
            board,
            wiring,
            region,
            ..
        } = header;
        format!("mapper {board}, name tables {wiring}, {region:?}")
    };
    println!("The header says {}.", describe(&report.before));
    for finding in &report.findings {
        println!("- {}", finding.0);
    }
    println!(
        "{}",
        match report.confidence {
            Confidence::Works => "The header works. Keep it.",
            Confidence::Repaired => "The runs prove an error.",
            Confidence::Listed => "A list of known images decided this. The runs did not.",
            Confidence::Unsure => "Not sure. The image stays as it is.",
        }
    );
    if report.changed() {
        println!("It needs {}.", describe(&report.after));
    }
    if let Some(other) = &report.suggestion {
        println!("A guess to try: {}.", describe(other));
    }
}

/// Create a file that does not exist yet.
fn create(path: &PathBuf, bytes: &[u8]) -> io::Result<()> {
    io::Write::write_all(&mut fs::File::create_new(path)?, bytes)
}

fn main() -> Result<(), Box<dyn Error>> {
    match Cli::parse().command {
        Command::Inspect {
            file,
            output,
            suggested,
            known,
        } => {
            let image = fs::read(&file)?;
            let claimed = Header::parse(&image)?;
            let list = known.map(fs::read_to_string).transpose()?;
            let list = list.map(|text| Known::from_text(&text)).transpose()?;
            let hints = Hints {
                known: list.and_then(|list| list.find(&image[16..], &claimed)),
                ..Hints::default()
            };
            let report = repair(&image, &hints, &mut None)?;
            explain(&report);
            if let Some(output) = output {
                let guess = report.suggested_image(&image).filter(|_| suggested);
                create(&output, guess.as_ref().unwrap_or(&report.image))?;
            }
        }
        Command::Known {
            sources,
            needed,
            output,
        } => {
            let mut known = Known::default();
            let mut shelf = None;
            for source in sources {
                let bytes = fs::read(&source)?;
                if bytes.starts_with(b"NES\x1a") {
                    let mut settled = || {
                        let report = repair(&bytes, &Hints::default(), &mut shelf);
                        report.is_ok_and(|r| !r.changed() && r.confidence != Confidence::Unsure)
                    };
                    if !needed || !settled() {
                        known.add(&bytes);
                    }
                } else {
                    known.add_dat(str::from_utf8(&bytes)?)?;
                }
            }
            let text = known.to_text();
            create(&output, text.as_bytes())?;
            println!("{} images, {} bytes", known.len(), text.len());
        }
    }
    Ok(())
}
