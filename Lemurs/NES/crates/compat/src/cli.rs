//! Commands for people and for the worker processes of a sweep. Only the
//! private report names an image file.
use crate::{
    calibration::Calibration,
    compare::{WINDOW, describe},
    console::{PhaseName, Power},
    index::{Entry, Index},
    play::{self, Plan},
    player::Engine,
    recording::Recording,
    report::{self, Report},
    schedule::{self, FRAMES, MOMENTS},
    selfcheck, sheet,
    sweep::{self, Selection, Workers},
    trace::Trace,
    triage,
};
use anyhow::{Context, Result, bail};
use clap::{Args, Parser, Subcommand, ValueEnum};
use lemurs_nes_accelerator::Startup;
use serde::Serialize;
use std::{
    fs,
    io::{self, Write},
    path::{Path, PathBuf},
    time::Duration,
};

#[derive(Parser)]
#[command(about = "Compare how Lemurs and independent emulators play local NES images")]
struct Cli {
    #[command(subcommand)]
    command: Task,
}

#[derive(Subcommand)]
enum Task {
    /// List the images below some directories in a private index.
    Index {
        #[arg(required = true)]
        directories: Vec<PathBuf>,
        #[arg(long)]
        out: PathBuf,
    },
    /// Play every selected image on every engine. Run again to resume.
    Sweep(SweepArgs),
    /// Keep the matches of an older sweep and play its other images again
    /// with this build. Writes a complete new sweep. Run again to resume.
    Recheck {
        /// The older sweep. It may still run.
        #[arg(long)]
        from: PathBuf,
        #[command(flatten)]
        play: PlayArgs,
    },
    /// Print the verdict counts of a sweep, without digests or names.
    Report {
        #[arg(long)]
        sweep: PathBuf,
        /// Also write the counts as JSON.
        #[arg(long)]
        json: Option<PathBuf>,
        /// Write the images to look at, with digests and file names.
        #[arg(long)]
        private: Option<PathBuf>,
        /// Write the images that need one kind of console, with file names.
        #[arg(long)]
        consoles: Option<PathBuf>,
    },
    /// Print the images without a match in groups, the likeliest engine
    /// faults first. Names an example of each group by its digest.
    Triage {
        #[arg(long)]
        sweep: PathBuf,
        /// Print this many groups and count the rest.
        #[arg(long, default_value_t = 20)]
        top: usize,
        /// Write every group with its images and their file names.
        #[arg(long)]
        private: Option<PathBuf>,
    },
    /// Draw one image on every engine as a private PNG and print where each
    /// reference differs from native playback.
    Show {
        #[command(flatten)]
        image: ImageArgs,
        /// Sampled frames to show.
        #[arg(long, value_delimiter = ',', default_value = "50,115,215,315,475,700")]
        at: Vec<u32>,
        #[arg(long)]
        out: PathBuf,
    },
    /// Find the first lasting work RAM difference between native playback and
    /// each reference.
    Diverge {
        #[command(flatten)]
        image: ImageArgs,
        /// Frames in a row that a byte must differ.
        #[arg(long, default_value_t = 8)]
        hold: usize,
    },
    /// Compare native and event-driven playback in every frame field.
    SelfCheck {
        #[arg(long)]
        image: PathBuf,
        #[arg(long, default_value_t = FRAMES)]
        frames: u32,
        #[arg(long)]
        json: bool,
    },
    /// Measure one engine's colors and start. Prints JSON.
    Calibrate {
        #[command(flatten)]
        engine: EngineArgs,
    },
    /// Play one image on one engine. Writes a recording to standard output.
    Play(WorkerArgs),
    /// Play one image on one engine. Writes its work RAM after each step.
    Ram(WorkerArgs),
}

#[derive(Args)]
struct SweepArgs {
    #[command(flatten)]
    play: PlayArgs,
    /// Mapper numbers, separated by commas. Every mapper by default.
    #[arg(long, value_delimiter = ',')]
    mapper: Vec<u16>,
    /// Play every nth selected image.
    #[arg(long, default_value_t = 1)]
    every: usize,
}

/// Where to read images and how to play them.
#[derive(Args)]
struct PlayArgs {
    #[arg(long)]
    index: PathBuf,
    /// Private directory for results.
    #[arg(long)]
    out: PathBuf,
    /// A trusted libretro library. Repeat for each reference.
    #[arg(long = "core")]
    cores: Vec<PathBuf>,
    #[arg(long, default_value_t = 4)]
    jobs: usize,
    /// Seconds that one image may take on one engine. This is wall time, so
    /// leave room for a busy machine.
    #[arg(long, default_value_t = 120)]
    limit: u64,
}

impl PlayArgs {
    fn open(&self) -> Result<(Index, Workers)> {
        let index = Index::load(&self.index)?;
        let limit = Duration::from_secs(self.limit);
        Ok((index, Workers::prepare(&self.out, &self.cores, limit)?))
    }
}

/// One image of an index and the engines to play it on.
#[derive(Args)]
struct ImageArgs {
    #[arg(long)]
    index: PathBuf,
    /// A sweep of this build with the same libraries, or a new directory.
    #[arg(long)]
    sweep: PathBuf,
    /// A trusted libretro library. Repeat for each reference.
    #[arg(long = "core")]
    cores: Vec<PathBuf>,
    /// The first digits of the image's SHA-256.
    #[arg(long)]
    sha: String,
}

impl ImageArgs {
    fn open(&self) -> Result<(Workers, Entry)> {
        let limit = Duration::from_secs(120);
        let workers = Workers::prepare(&self.sweep, &self.cores, limit)?;
        let entry = Index::load(&self.index)?.find(&self.sha)?.clone();
        Ok((workers, entry))
    }
}

#[derive(Clone, Copy, ValueEnum)]
enum Own {
    Native,
    EventDriven,
}

#[derive(Args)]
#[group(required = true, multiple = false)]
struct EngineArgs {
    #[arg(long)]
    engine: Option<Own>,
    /// A trusted libretro library.
    #[arg(long)]
    core: Option<PathBuf>,
}

impl EngineArgs {
    fn engine(self) -> Result<Engine> {
        Ok(match (self.engine, self.core) {
            (Some(Own::Native), None) => Engine::Native,
            (Some(Own::EventDriven), None) => Engine::EventDriven,
            (None, Some(path)) => Engine::Core(path),
            _ => bail!("name one engine or one core"),
        })
    }
}

#[derive(Args)]
struct WorkerArgs {
    #[command(flatten)]
    engine: EngineArgs,
    #[arg(long)]
    image: PathBuf,
    #[arg(long)]
    calibration: PathBuf,
    /// Start the input script this many frames later.
    #[arg(long, default_value_t = 0, allow_negative_numbers = true)]
    shift: i32,
    /// Start Lemurs as an nes001 or a famicom instead of its suggestion.
    #[arg(long)]
    startup: Option<Startup>,
    /// Start Lemurs in this phase, such as 1-get.
    #[arg(long)]
    phase: Option<PhaseName>,
    /// Fill work RAM with this byte.
    #[arg(long)]
    ram: Option<u8>,
    /// Plug in two standard pads instead of what the header names.
    #[arg(long)]
    pads: bool,
}

pub fn run() -> Result<()> {
    match Cli::parse().command {
        Task::Index { directories, out } => index(&directories, &out),
        Task::Sweep(args) => {
            let (index, workers) = args.play.open()?;
            let selection = Selection {
                mappers: args.mapper,
                every: args.every,
            };
            let PlayArgs { out, jobs, .. } = args.play;
            sweep::sweep(&out, &index, &selection, &workers, jobs)
        }
        Task::Recheck { from, play } => {
            let (index, workers) = play.open()?;
            sweep::recheck(&from, &play.out, &index, &workers, play.jobs)
        }
        Task::Triage {
            sweep,
            top,
            private,
        } => {
            let groups = triage::groups(&sweep::load(&sweep)?);
            print!("{}", triage::table(&groups, top));
            save(private, &groups)
        }
        Task::Report {
            sweep,
            json,
            private,
            consoles,
        } => {
            let outcomes = sweep::load(&sweep)?;
            let report = Report::of(&outcomes);
            print!("{}", report.tables());
            save(json, &report)?;
            save(private, &report::leads(&outcomes))?;
            save(consoles, &report::console_cases(&outcomes))
        }
        Task::Show { image, at, out } => show(&image, &at, &out),
        Task::Diverge { image, hold } => diverge(&image, hold),
        Task::SelfCheck {
            image,
            frames,
            json,
        } => self_check(&image, frames, json),
        Task::Calibrate { engine } => {
            // SAFETY: the user names only trusted cores.
            let calibration = unsafe { Calibration::measure(&engine.engine()?)? };
            Ok(serde_json::to_writer(io::stdout(), &calibration)?)
        }
        Task::Play(args) => work(args, false),
        Task::Ram(args) => work(args, true),
    }
}

fn index(directories: &[PathBuf], out: &Path) -> Result<()> {
    let index = Index::scan(directories)?;
    index.save(out)?;
    println!(
        "{} images, {} copies, {} files with an unreadable header",
        index.images.len(),
        index.duplicates,
        index.unreadable.values().sum::<u32>()
    );
    Ok(())
}

/// Write a report to the file that an option names.
fn save(path: Option<PathBuf>, value: &impl Serialize) -> Result<()> {
    if let Some(path) = path {
        fs::write(path, serde_json::to_vec_pretty(value)?)?;
    }
    Ok(())
}

/// Play one image natively, then on each reference with the script moved so
/// that the games line up.
fn record_all(workers: &Workers, image: &Path) -> Result<Vec<(Engine, Recording, i32)>> {
    let lost = |engine: &Engine, failure| anyhow::anyhow!("{}: {failure:?}", engine.label());
    let native = (workers.record(&Engine::Native, image, 0, Power::default()))
        .map_err(|failure| lost(&Engine::Native, failure))?;
    let mut all = Vec::new();
    for engine in workers.references() {
        let (recording, shift) = workers.record_aligned(engine, image, &native);
        let recording = recording.map_err(|failure| lost(engine, failure))?;
        all.push((engine.clone(), recording, shift));
    }
    all.insert(0, (Engine::Native, native, 0));
    Ok(all)
}

fn show(image: &ImageArgs, at: &[u32], out: &Path) -> Result<()> {
    if let Some(frame) = at.iter().find(|frame| !MOMENTS.contains(frame)) {
        bail!("frame {frame} is not sampled, choose from {MOMENTS:?}");
    }
    let (workers, entry) = image.open()?;
    let all = record_all(&workers, &entry.path)?;
    let native = &all[0].1;
    for (row, (engine, recording, shift)) in all.iter().enumerate() {
        println!("row {}: {}, shift {shift}", row + 1, engine.label());
        if *engine == Engine::Native {
            continue;
        }
        for &frame in at {
            let frame = i64::from(frame);
            let pair = native.picture(frame).zip(recording.picture(frame));
            let text = match pair.map(|(ours, theirs)| describe(ours, theirs)) {
                None => "one of them has no picture".into(),
                Some(None) => "same picture".into(),
                Some(Some(text)) => text,
            };
            println!("  frame {frame}: {text}");
        }
    }
    let rows: Vec<_> = all.iter().map(|(_, recording, _)| recording).collect();
    sheet::write(out, &rows, at)
}

fn diverge(image: &ImageArgs, hold: usize) -> Result<()> {
    let (workers, entry) = image.open()?;
    let (bytes, lead) = workers.ram(&Engine::Native, &entry.path, 0)?;
    let native = Trace::new(&bytes, lead)?;
    for (engine, _, shift) in record_all(&workers, &entry.path)?.iter().skip(1) {
        let (bytes, lead) = workers.ram(engine, &entry.path, -shift)?;
        let name = engine.label();
        let Some(found) = native.diverge(&Trace::new(&bytes, lead)?, hold) else {
            println!("{name}, shift {shift}: no lasting difference");
            continue;
        };
        println!(
            "{name}, shift {shift}: frame {}, {} bytes differ",
            found.frame,
            found.bytes.len()
        );
        for (address, ours, theirs) in found.bytes.iter().take(12) {
            println!("  ${address:04x}: Lemurs ${ours:02x}, {name} ${theirs:02x}");
        }
    }
    Ok(())
}

fn self_check(image: &Path, frames: u32, json: bool) -> Result<()> {
    let image = fs::read(image).context("cannot read the image")?;
    // SAFETY: this engine loads no library.
    let lead = unsafe { Calibration::measure(&Engine::Native)? }.lead;
    let found = selfcheck::check(&image, lead + frames, lead);
    if json {
        serde_json::to_writer(io::stdout(), &found)?;
    } else if let Some(found) = found {
        bail!("step {}: {}", found.step, found.detail);
    } else {
        println!("native and event-driven agree for {frames} frames");
    }
    Ok(())
}

/// The body of a worker process.
fn work(args: WorkerArgs, ram: bool) -> Result<()> {
    let image = fs::read(&args.image).context("cannot read the image")?;
    let calibration: Calibration = serde_json::from_slice(&fs::read(&args.calibration)?)?;
    let engine = args.engine.engine()?;
    let plan = Plan {
        frames: schedule::FRAMES,
        moments: MOMENTS.to_vec(),
        window: match engine {
            Engine::Core(_) => WINDOW,
            _ => 0,
        },
        lead: calibration.lead.saturating_add_signed(args.shift),
        power: Power {
            startup: args.startup,
            phase: args.phase,
            ram: args.ram,
            pads: args.pads,
        },
    };
    // The parent reads a fault from the recording, not from a trace.
    std::panic::set_hook(Box::new(|_| {}));
    let mut out = io::stdout().lock();
    if ram {
        // SAFETY: the user names only trusted cores.
        let bytes = unsafe { play::ram(&engine, &image, &calibration, &plan)? };
        out.write_all(&bytes)?;
    } else {
        // SAFETY: the user names only trusted cores.
        let recording = unsafe { play::play(&engine, &image, &calibration, &plan) };
        recording.write(out)?;
    }
    Ok(())
}
