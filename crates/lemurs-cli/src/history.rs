use clap::{Args, ValueEnum};
use lemurs_history::History;
use lemurs_workspace::Workspace;
use std::{
    fs::File,
    io::{self, Write},
    path::PathBuf,
};

#[derive(Clone, Copy, ValueEnum)]
enum Format {
    Json,
    Csv,
}

#[derive(Args)]
pub struct HistoryArgs {
    /// Portable history JSON, or "-" for stdin. Omit to read the repository snapshot.
    #[arg(long, value_name = "FILE")]
    input: Option<PathBuf>,
    /// Keep one workload ID, for example frame_ns or ntsc-scroll-v1.
    #[arg(long)]
    workload: Option<String>,
    /// Keep an exact engine name, for example "Lemurs Lean".
    #[arg(long)]
    engine: Option<String>,
    /// Keep one exact CPU model from the recorded environment.
    #[arg(long)]
    cpu: Option<String>,
    /// Filter by the output an engine produced.
    #[arg(long, value_parser=["micro","raw","rgb","av","state"])]
    mode: Option<String>,
    /// Write portable JSON or a CSV row for each measured trial.
    #[arg(long, value_enum, default_value = "json")]
    format: Format,
}

impl HistoryArgs {
    pub fn run(self) -> Result<(), Box<dyn std::error::Error>> {
        let mut history = match self.input {
            Some(file) if file.as_os_str() == "-" => History::read(io::stdin().lock())?,
            Some(file) => History::read(File::open(file)?)?,
            None => {
                let root = Workspace::find(&std::env::current_dir()?)?;
                History::read(File::open(
                    root.root().join("site/src/lib/benchmark-history.json"),
                )?)?
            }
        };
        if let Some(cpu) = self.cpu {
            history.runs.retain(|r| r.cpu.as_ref() == Some(&cpu));
        }
        history.retain(|m| {
            self.workload.as_ref().is_none_or(|v| m.workload == *v)
                && self.engine.as_ref().is_none_or(|v| m.engine == *v)
                && self.mode.as_ref().is_none_or(|v| m.mode.as_str() == v)
        });
        if history.runs.is_empty() {
            return Err("no matching benchmark trials".into());
        }
        let mut out = io::BufWriter::new(io::stdout().lock());
        match self.format {
            Format::Json => {
                serde_json::to_writer(&mut out, &history)?;
                writeln!(out)?;
            }
            Format::Csv => history.write_csv(&mut out)?,
        }
        out.flush()?;
        Ok(())
    }
}
