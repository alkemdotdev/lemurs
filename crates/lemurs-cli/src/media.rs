use clap::Subcommand;
use lemurs_media::{
    catalog::{self, Catalog, Inventory, Kind, Size},
    image, inspect_flac,
};
use lemurs_workspace::Workspace;
use std::{error::Error, path::PathBuf};

#[derive(Subcommand)]
pub enum Media {
    /// Check credits, duplicates, source formats and reference pixels.
    Check {
        /// Compare PNG conversions and reject relabeling a pinned image as artwork.
        #[arg(long)]
        base: Option<String>,
    },
    /// Show file counts and sizes, optionally compared with a Git revision.
    Stats {
        /// Git revision to compare with the current files.
        #[arg(long)]
        base: Option<String>,
    },
    /// Show image dimensions, WebP compression or FLAC sample details.
    Inspect {
        /// Local image or FLAC file.
        file: PathBuf,
    },
    /// Compare image pixels, including the hidden colors under zero alpha.
    Compare {
        /// Source image.
        original: PathBuf,
        /// Image to compare against the source.
        candidate: PathBuf,
    },
    /// Write a new lossless WebP from a PNG or lossless WebP. Requires cwebp.
    Optimize {
        /// Source PNG or lossless WebP.
        input: PathBuf,
        /// New WebP destination.
        output: PathBuf,
        /// Use encoder effort 6 instead of 9. Both preserve the same pixels.
        #[arg(long)]
        fast: bool,
    },
}

impl Media {
    pub fn run(self) -> Result<(), Box<dyn Error>> {
        match self {
            Self::Check { base } => {
                let workspace = Workspace::find(&std::env::current_dir()?)?;
                let catalog = Catalog::discover(workspace.root())?;
                let checked = catalog.check()?;
                if let Some(revision) = base {
                    let count = catalog.check_conversions(&revision)?;
                    println!("Verified {count} PNG to WebP conversions against {revision}.");
                }
                println!(
                    "Checked {} media files ({} bytes).",
                    checked.total().count,
                    checked.total().bytes
                );
            }
            Self::Stats { base } => {
                let workspace = Workspace::find(&std::env::current_dir()?)?;
                let root = workspace.root();
                let current = Catalog::discover(root)?.stats()?;
                let before = base
                    .as_deref()
                    .map(|rev| catalog::at_revision(root, rev))
                    .transpose()?;
                report(&current, before.as_ref());
            }
            Self::Inspect { file }
                if file
                    .extension()
                    .is_some_and(|ext| ext.eq_ignore_ascii_case("flac")) =>
            {
                let audio = inspect_flac(&file)?;
                println!(
                    "{}Hz · {} channels · {} bits per sample · {} samples per channel\nPCM SHA-256  {}",
                    audio.sample_rate,
                    audio.channels,
                    audio.bits_per_sample,
                    audio.samples_per_channel,
                    audio.pcm_sha256
                );
            }
            Self::Inspect { file }
                if file
                    .extension()
                    .is_some_and(|ext| ext.eq_ignore_ascii_case("webp")) =>
            {
                let (img, encoding) = image::inspect_webp(&file)?;
                match encoding {
                    image::WebpEncoding::Lossy => println!(
                        "Lossy WebP · {} × {} pixels · artwork only",
                        img.width, img.height
                    ),
                    image::WebpEncoding::Lossless => {
                        println!("Lossless WebP");
                        describe(&img);
                    }
                }
            }
            Self::Inspect { file } => describe(&image::inspect(&file)?),
            Self::Compare {
                original,
                candidate,
            } => {
                let result = image::compare(&original, &candidate)?;
                println!("All pixels and ICC profiles match.");
                describe(&result);
            }
            Self::Optimize {
                input,
                output,
                fast,
            } => {
                let size = input.metadata()?.len();
                let result = image::optimize(&input, &output, fast)?;
                println!(
                    "{} · {} bytes → {} bytes · verified",
                    output.display(),
                    size,
                    output.metadata()?.len()
                );
                describe(&result);
            }
        }
        Ok(())
    }
}

fn describe(img: &image::Image) {
    println!(
        "{} × {} pixels\nRGBA SHA-256  {}",
        img.width, img.height, img.rgba_sha256
    );
    if let Some(icc) = &img.icc_sha256 {
        println!("ICC SHA-256   {icc}");
    }
}

fn report(current: &Inventory, before: Option<&Inventory>) {
    if before.is_some() {
        println!("| Media | Files | Before | Now | Change |\n| --- | ---: | ---: | ---: | ---: |");
    } else {
        println!("| Media | Files | Size |\n| --- | ---: | ---: |");
    }
    let row = |label: &str, now: Size, old: Option<Size>| {
        if let Some(old) = old {
            let delta = i128::from(now.bytes) - i128::from(old.bytes);
            println!(
                "| {label} | {} | {}B | {}B | {delta:+}B |",
                now.count, old.bytes, now.bytes
            );
        } else {
            println!("| {label} | {} | {}B |", now.count, now.bytes);
        }
    };
    for kind in [
        Kind::Raster,
        Kind::Vector,
        Kind::Font,
        Kind::Audio,
        Kind::Video,
    ] {
        let now = current.0.get(&kind).copied().unwrap_or_default();
        let old = before.map(|b| b.0.get(&kind).copied().unwrap_or_default());
        if now.count > 0 || old.is_some_and(|s| s.count > 0) {
            row(&format!("{kind:?}"), now, old);
        }
    }
    row("Total", current.total(), before.map(Inventory::total));
}
