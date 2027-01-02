//! Read the same trial data displayed on the benchmark history page.
//!
//! ```no_run
//! let history = lemurs_history::History::read(std::fs::File::open("history.json")?)?;
//! for run in &history.runs {
//!     for point in &run.measurements {
//!         if point.slower_in_all_rounds() {
//!             println!("Retest {} on {}", point.workload, run.revision);
//!         }
//!     }
//! }
//! # Ok::<(), std::io::Error>(())
//! ```

use serde::{Deserialize, Deserializer, Serialize};
use std::{
    collections::HashSet,
    io::{self, Read, Write},
};
use time::{OffsetDateTime, format_description::well_known::Rfc3339};

/// The same bound as the browser importer and archive reader.
pub const MAX_BYTES: usize = 8_000_000;
const MAX_INTEGER: u64 = (1 << 53) - 1;

#[derive(Debug, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct History {
    pub schema: u8,
    pub runs: Vec<Run>,
}

#[derive(Debug, Serialize, Deserialize, PartialEq, Eq)]
#[serde(deny_unknown_fields)]
pub struct Toolchains {
    pub lean: String,
    pub rust: String,
    pub cargo: String,
}

#[derive(Debug, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Run {
    pub revision: String,
    pub measured_at: String,
    #[serde(deserialize_with = "nullable")]
    pub title: Option<String>,
    #[serde(deserialize_with = "nullable")]
    pub run_id: Option<String>,
    #[serde(deserialize_with = "nullable")]
    pub asset: Option<String>,
    #[serde(deserialize_with = "nullable")]
    pub cpu: Option<String>,
    #[serde(deserialize_with = "nullable")]
    pub cpu_count: Option<u32>,
    pub runner: String,
    pub machine: String,
    pub system: String,
    #[serde(deserialize_with = "nullable")]
    pub image_version: Option<String>,
    pub toolchains: Toolchains,
    pub fingerprint: String,
    /// The exact other revision measured on this runner, when compatible.
    #[serde(deserialize_with = "nullable")]
    pub base: Option<String>,
    pub measurements: Vec<Measurement>,
}

#[derive(Debug, Serialize, Deserialize, Clone, Copy, PartialEq, Eq, Hash)]
#[serde(rename_all = "lowercase")]
pub enum Mode {
    Micro,
    Raw,
    Rgb,
    Av,
    State,
}

impl Mode {
    pub fn as_str(self) -> &'static str {
        match self {
            Self::Micro => "micro",
            Self::Raw => "raw",
            Self::Rgb => "rgb",
            Self::Av => "av",
            Self::State => "state",
        }
    }
}

#[derive(Debug, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Measurement {
    pub workload: String,
    pub label: String,
    pub engine: String,
    pub mode: Mode,
    #[serde(deserialize_with = "nullable")]
    pub frames: Option<u32>,
    #[serde(deserialize_with = "nullable")]
    pub rom_sha256: Option<String>,
    #[serde(deserialize_with = "nullable")]
    pub video_format: Option<String>,
    #[serde(deserialize_with = "nullable")]
    pub warmup: Option<u32>,
    /// Individual trial times in nanoseconds, in collection order.
    pub values: Vec<u64>,
    /// Paired samples for the same workload, taken on this same runner.
    #[serde(deserialize_with = "nullable")]
    pub baseline: Option<Vec<u64>>,
}

// Nullable fields must be explicit. Silently accepting a dropped CPU or
// baseline makes a corrupt export look like a legitimate unpaired result.
fn nullable<'de, T: Deserialize<'de>, D: Deserializer<'de>>(d: D) -> Result<Option<T>, D::Error> {
    Option::deserialize(d)
}

// The browser orders by the UTC instant at millisecond precision.
fn timestamp(s: &str) -> Option<i128> {
    if s.as_bytes().get(10) != Some(&b'T')
        || s.ends_with('z')
        || s.get(17..19) == Some("60")
        || s.split_once('.')
            .is_some_and(|(_, f)| f.bytes().take_while(u8::is_ascii_digit).count() > 9)
    {
        return None;
    }
    let instant = OffsetDateTime::parse(s, &Rfc3339).ok()?;
    Some(instant.unix_timestamp_nanos().div_euclid(1_000_000))
}

fn hex(s: &str, n: usize) -> bool {
    s.len() == n
        && s.bytes()
            .all(|b| b.is_ascii_hexdigit() && !b.is_ascii_uppercase())
}

fn text(s: &str) -> bool {
    s.trim() == s && !s.is_empty() && s.chars().count() <= 256 && !s.chars().any(char::is_control)
}

fn digits(s: &str) -> bool {
    !s.is_empty() && s.bytes().all(|c| c.is_ascii_digit())
}

fn valid_asset(path: &str, revision: &str) -> bool {
    let Some((batch, file)) = path
        .strip_prefix("benchmark-history-")
        .and_then(|p| p.split_once('/'))
    else {
        return false;
    };
    let Some(suffix) = file
        .strip_suffix(".json.gz")
        .and_then(|f| f.strip_prefix(revision))
    else {
        return false;
    };
    digits(batch)
        && !batch.starts_with('0')
        && (suffix.is_empty()
            || suffix
                .strip_prefix('-')
                .and_then(|p| p.split_once('-'))
                .is_some_and(|(run, attempt)| digits(run) && digits(attempt)))
}

fn invalid(reason: &str) -> io::Error {
    io::Error::new(io::ErrorKind::InvalidData, reason)
}

impl History {
    /// Check portable JSON, including selection exports that contain only one workload.
    pub fn read(source: impl Read) -> io::Result<Self> {
        let mut bytes = Vec::new();
        source.take(MAX_BYTES as u64 + 1).read_to_end(&mut bytes)?;
        if bytes.len() > MAX_BYTES {
            return Err(invalid("history exceeds 8 MB"));
        }
        let mut history: Self = serde_json::from_slice(&bytes).map_err(|e| {
            invalid(&format!(
                "invalid history JSON at line {}, column {}",
                e.line(),
                e.column()
            ))
        })?;
        history.validate()?;
        history
            .runs
            .sort_by_cached_key(|r| timestamp(&r.measured_at));
        Ok(history)
    }

    pub fn validate(&self) -> io::Result<()> {
        if self.schema != 1 || !(1..=128).contains(&self.runs.len()) {
            return Err(invalid("expected history schema 1 and 1–128 revisions"));
        }
        let mut seen = HashSet::new();
        for run in &self.runs {
            if !hex(&run.revision, 40)
                || !seen.insert(&run.revision)
                || run
                    .base
                    .as_ref()
                    .is_some_and(|s| !hex(s, 40) || *s == run.revision)
                || !hex(&run.fingerprint, 64)
                || run
                    .asset
                    .as_ref()
                    .is_some_and(|a| !valid_asset(a, &run.revision))
                || run
                    .run_id
                    .as_ref()
                    .is_some_and(|s| !digits(s) || s.len() > 20)
            {
                return Err(invalid("invalid or duplicate benchmark identity"));
            }
            let labels = [
                &run.system,
                &run.runner,
                &run.machine,
                &run.toolchains.lean,
                &run.toolchains.rust,
                &run.toolchains.cargo,
            ];
            if labels
                .into_iter()
                .chain(&run.cpu)
                .chain(&run.image_version)
                .any(|s| !text(s) || s.contains(['/', '\\']))
                || run.title.as_ref().is_some_and(|s| !text(s))
                || run.cpu_count == Some(0)
                || timestamp(&run.measured_at).is_none()
            {
                return Err(invalid("invalid benchmark host, tools or timestamp"));
            }
            if !(1..=1024).contains(&run.measurements.len()) {
                return Err(invalid("expected 1–1,024 measurements per revision"));
            }
            let mut entries = HashSet::new();
            for sample in &run.measurements {
                if !entries.insert((&sample.workload, &sample.engine, sample.mode))
                    || !sample.valid(run.base.is_some())
                {
                    return Err(invalid("invalid or repeated benchmark trials"));
                }
            }
        }
        Ok(())
    }

    /// Keep the selected measurements and their host and baseline context.
    pub fn retain(&mut self, mut include: impl FnMut(&Measurement) -> bool) {
        for run in &mut self.runs {
            run.measurements.retain(&mut include);
        }
        self.runs.retain(|run| !run.measurements.is_empty());
    }

    /// Write one row per trial. Neutralize spreadsheet formula prefixes in text.
    pub fn write_csv(&self, mut writer: impl Write) -> io::Result<()> {
        self.validate()?;
        writer.write_all(b"revision,measured_at,cpu,runner,machine,fingerprint,workload,engine,mode,frames,trial,elapsed_ns,base_revision,baseline_ns\r\n")?;
        for run in &self.runs {
            for m in &run.measurements {
                for (i, value) in m.values.iter().enumerate() {
                    let mut cols = vec![
                        run.revision.as_str(),
                        &run.measured_at,
                        run.cpu.as_deref().unwrap_or(""),
                        &run.runner,
                        &run.machine,
                        &run.fingerprint,
                        &m.workload,
                        &m.engine,
                        m.mode.as_str(),
                    ]
                    .into_iter()
                    .map(str::to_owned)
                    .collect::<Vec<_>>();
                    cols.extend([
                        m.frames.map(|v| v.to_string()).unwrap_or_default(),
                        (i + 1).to_string(),
                        value.to_string(),
                        run.base
                            .as_ref()
                            .filter(|_| m.baseline.is_some())
                            .cloned()
                            .unwrap_or_default(),
                        m.baseline
                            .as_ref()
                            .map(|v| v[i].to_string())
                            .unwrap_or_default(),
                    ]);
                    for (n, field) in cols.iter().enumerate() {
                        if n > 0 {
                            writer.write_all(b",")?
                        }
                        let guard = if field.starts_with(['=', '+', '-', '@']) {
                            "'"
                        } else {
                            ""
                        };
                        write!(writer, "\"{guard}{}\"", field.replace('"', "\"\""))?;
                    }
                    writer.write_all(b"\r\n")?;
                }
            }
        }
        Ok(())
    }
}

impl Run {
    /// Identical runner labels alone do not identify a CPU. Older captures
    /// with no CPU model are useful only for within-run comparisons.
    pub fn same_environment(&self, other: &Self) -> bool {
        self.cpu.is_some()
            && self.cpu == other.cpu
            && self.cpu_count == other.cpu_count
            && self.system == other.system
            && self.machine == other.machine
            && self.runner == other.runner
            && self.image_version == other.image_version
            && self.toolchains == other.toolchains
            && self.fingerprint == other.fingerprint
    }
}

impl Measurement {
    fn valid(&self, paired: bool) -> bool {
        if [&self.engine, &self.label, &self.workload]
            .into_iter()
            .any(|s| !text(s) || s.contains(['/', '\\']))
            || self
                .values
                .iter()
                .chain(self.baseline.iter().flatten())
                .any(|&n| n == 0 || n > MAX_INTEGER)
        {
            return false;
        }
        if self.mode == Mode::Micro {
            let expected = match self.workload.as_str() {
                "full_ns" | "specialized_ns" | "frame_ns" | "cpu_ns" | "ppu_ns" => "Lean",
                "parse_ns" | "compare_ns" => "Rust",
                _ => return false,
            };
            return self.engine == expected
                && self.frames.is_none()
                && self.rom_sha256.is_none()
                && self.video_format.is_none()
                && self.warmup.is_none()
                && self.values.len() == 33
                && self.baseline.as_ref().map(Vec::len) == paired.then_some(33);
        }
        matches!(
            self.workload.as_str(),
            "ntsc-scroll-v1"
                | "ntsc-background-v1"
                | "ntsc-sprites-v1"
                | "ntsc-headless-v1"
                | "ntsc-cpu-v1"
                | "ntsc-dma-v1"
                | "ntsc-palette-v1"
                | "ntsc-audio-v1"
        ) && matches!(self.frames, Some(1..=65511))
            && matches!(self.warmup, Some(24..=64))
            && self.rom_sha256.as_ref().is_some_and(|s| hex(s, 64))
            && self.baseline.is_none()
            && (1..=31).contains(&self.values.len())
            && matches!(
                (self.mode, self.video_format.as_deref()),
                (Mode::State, Some("State"))
                    | (Mode::Raw, Some("PPU"))
                    | (
                        Mode::Av | Mode::Rgb,
                        Some("RGB565" | "0RGB1555" | "XRGB8888" | "RGBA8888" | "RGB888")
                    )
            )
    }

    /// Match the hardware and toolchains with [Run::same_environment] before
    /// comparing different captures of the same workload.
    pub fn same_workload(&self, other: &Self) -> bool {
        self.workload == other.workload
            && self.mode == other.mode
            && self.engine == other.engine
            && self.frames == other.frames
            && self.rom_sha256 == other.rom_sha256
            && self.video_format == other.video_format
            && self.warmup == other.warmup
            && self.values.len() == other.values.len()
    }

    /// Median wall time per sample in host nanoseconds.
    pub fn median_ns(&self) -> Option<f64> {
        median(&self.values)
    }

    /// A timing change is advisory. Flag a retest only for a slower median
    /// in all three paired rounds of eleven trials, as in infra/benchmarks.py.
    pub fn slower_in_all_rounds(&self) -> bool {
        self.baseline.as_ref().is_some_and(|base| {
            self.values.len() == 33
                && base.len() == 33
                && self
                    .values
                    .as_chunks::<11>()
                    .0
                    .iter()
                    .zip(base.as_chunks::<11>().0)
                    .all(|(a, b)| median(a) > median(b))
        })
    }
}

fn median(samples: &[u64]) -> Option<f64> {
    if samples.is_empty() {
        return None;
    }
    let mut numbers = samples.to_vec();
    numbers.sort_unstable();
    Some((numbers[(numbers.len() - 1) / 2] as f64 + numbers[numbers.len() / 2] as f64) / 2.)
}
