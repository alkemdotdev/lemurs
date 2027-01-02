//! Both views use the throughput of the median elapsed time. Taking a
//! median after converting to rates would disagree for an even sample count.
mod plot;
mod streams;
#[cfg(test)]
mod tests;
use crate::{BASELINE, Case, Entry, OutputMode, Report, Status};
use anyhow::{Context, Result, ensure};
use clap::ValueEnum;
use std::fmt::Write;
pub use streams::render as render_streams;

fn median_twice(mut times: Vec<u64>) -> u128 {
    times.sort_unstable();
    let n = times.len();
    u128::from(times[(n - 1) / 2]) + u128::from(times[n / 2])
}

fn grouped(n: u128) -> String {
    let mut digits = n.to_string();
    for i in (1..=digits.len().saturating_sub(3)).rev().step_by(3) {
        digits.insert(i, ',');
    }
    digits
}

fn frames_per_second(rate: f64) -> String {
    let tenths = (rate * 10.0).round() as u128;
    format!("{}.{} frames/s", grouped(tenths / 10), tenths % 10)
}

fn xml(s: &str) -> String {
    s.replace('&', "&amp;")
        .replace('<', "&lt;")
        .replace('>', "&gt;")
}

// Keep upstream names in one plain-text table cell.
fn cell(s: &str) -> String {
    let mut result = String::new();
    for c in s.chars() {
        match c {
            '\r' | '\n' => result.push(' '),
            '&' | '<' | '>' | '|' | '\\' | '`' | '*' | '_' | '[' | ']' | '@' => {
                write!(result, "&#{};", c as u32).unwrap();
            }
            _ => result.push(c),
        }
    }
    result
}

fn count(n: impl Into<u64>, unit: &str) -> String {
    let n = n.into();
    let suffix = if n == 1 { "" } else { "s" };
    format!("{} {unit}{suffix}", grouped(n.into()))
}

fn relative(speed: f64) -> String {
    if speed < 0.005 {
        "<0.01×".into()
    } else if (speed - 1.0).abs() < 0.005 && (speed - 1.0).abs() >= 0.0005 {
        format!("{speed:.3}×")
    } else {
        format!("{speed:.2}×")
    }
}

fn status_label(s: Status) -> &'static str {
    match s {
        Status::Measured => "Measured",
        Status::Unsupported => "Unsupported",
        Status::Unavailable => "Unavailable",
        Status::Failed => "Failed",
        Status::Inconclusive => "Inconclusive",
    }
}

fn name_and_version(name: &str) -> (&str, &str) {
    // Keep the patch marker on the version line even for long build IDs.
    if let Some((project, rest)) = name.split_once(' ')
        && name.ends_with(" patched")
    {
        return (project, rest);
    }
    if let Some((project, version)) = name.rsplit_once(' ')
        && (version.starts_with("(SVN)") || version.starts_with(|c: char| c.is_ascii_digit()))
    {
        return (project, version);
    }
    (name, "")
}

struct Timing<'a> {
    engine: &'a Entry,
    ratio: f64,
    fps: f64,
    low: f64,
    high: f64,
}

impl Timing<'_> {
    fn range(&self) -> String {
        if self.engine.samples.len() == 1 {
            return String::new();
        }
        let slow = frames_per_second(self.low);
        let fast = frames_per_second(self.high);
        if slow == fast {
            fast
        } else {
            format!("{}–{fast}", slow.trim_end_matches(" frames/s"))
        }
    }
}

struct Comparison<'a> {
    measured: Vec<Timing<'a>>,
    omitted: Vec<&'a Entry>,
}

impl<'a> Comparison<'a> {
    fn new(case: Case, mode: OutputMode, report: &'a Report) -> Result<Self> {
        ensure!(
            report.schema == 2 && report.workload == format!("ntsc-{}-v1", case.id()),
            "wrong measurements for {}",
            case.id()
        );
        ensure!(
            report.baseline == BASELINE && report.frames > 0 && report.rounds > 0,
            "expected positive counts and the {BASELINE} baseline"
        );
        let mut rows = report
            .engines
            .iter()
            .filter(|e| e.mode == mode && !(e.kind == "patched" && e.status == Status::Unavailable))
            .collect::<Vec<_>>();
        rows.sort_by_key(|e| &e.name);
        ensure!(
            rows.windows(2).all(|w| w[0].name != w[1].name),
            "duplicate engine in {}",
            mode.id()
        );
        let mut omitted = Vec::new();
        let mut timings = Vec::new();
        for e in rows {
            if e.status != Status::Measured {
                ensure!(
                    e.samples.is_empty() && e.reason.as_ref().is_some_and(|s| !s.trim().is_empty()),
                    "expected a reason and no timing for {}",
                    e.name
                );
                omitted.push(e);
                continue;
            }
            let times: Vec<_> = e.samples.iter().map(|s| s.elapsed_ns).collect();
            ensure!(
                times.len() == report.rounds as usize && !times.contains(&0),
                "invalid or missing trial for {}",
                e.name
            );
            timings.push((e, median_twice(times)));
        }
        // Compare elapsed times within this mode only. A failed reference
        // cannot set a scale, even when the same core passed another mode.
        let reference = timings
            .iter()
            .find(|(e, _)| e.name == BASELINE && e.kind == "native")
            .with_context(|| format!("missing {BASELINE} for {} / {}", case.id(), mode.id()))?
            .1;
        timings.sort_by_key(|(_, time)| *time);
        let numerator = f64::from(report.frames) * 1e9;
        let measured = timings
            .into_iter()
            .map(|(engine, time)| {
                let fps = 2.0 * numerator / time as f64;
                let (low, high) = engine
                    .samples
                    .iter()
                    .map(|s| numerator / s.elapsed_ns as f64)
                    .fold((fps, fps), |(lo, hi), f| (lo.min(f), hi.max(f)));
                Timing {
                    engine,
                    ratio: reference as f64 / time as f64,
                    fps,
                    low,
                    high,
                }
            })
            .collect();
        Ok(Self { measured, omitted })
    }

    fn cells(&self) -> impl Iterator<Item = (&'a Entry, String)> + '_ {
        self.measured
            .iter()
            .map(|t| (t.engine, relative(t.ratio)))
            .chain(
                self.omitted
                    .iter()
                    .map(|&e| (e, status_label(e.status).to_owned())),
            )
    }
}

fn setup(r: &Report) -> String {
    format!(
        "{} · {} · {} per trial",
        r.cpu,
        count(r.rounds, "trial"),
        count(r.frames, "frame")
    )
}

pub fn summary(results: &[(Case, Report)]) -> Result<String> {
    let (_, first) = results.first().context("missing cases")?;
    if let [(case, r)] = results
        && let Some(first) = r.engines.first()
        && r.engines.iter().all(|entry| entry.mode == first.mode)
    {
        return Ok(render(*case, first.mode, r)?.0);
    }
    let prefix = if first.engines.iter().any(|e| e.kind == "patched") {
        "Patched NES"
    } else {
        "NES"
    };
    let mut md = format!(
        "# {prefix} emulator speed\n\n**TL;DR** {BASELINE} sets the 1.00× baseline separately for each NTSC workload and output mode.\n\n{}\n",
        cell(&setup(first))
    );
    ensure!(!first.engines.is_empty(), "no engines to report");
    for &mode in OutputMode::value_variants() {
        if !first.engines.iter().any(|e| e.mode == mode) {
            continue;
        }
        let columns = results
            .iter()
            .map(|(case, r)| {
                ensure!(
                    (r.rounds, r.frames, &r.cpu) == (first.rounds, first.frames, &first.cpu)
                        && r.engines.len() == first.engines.len(),
                    "inconsistent setup for {}",
                    case.id()
                );
                Comparison::new(*case, mode, r)
            })
            .collect::<Result<Vec<_>>>()?;
        write!(md, "\n## {}\n\n| Engine |", mode.title()).unwrap();
        for (case, _) in results {
            let label = match case {
                Case::Scroll => "Combined",
                Case::Background => "Background",
                Case::Sprites => "Sprites",
                Case::Cpu => "CPU",
                Case::Dma => "Sprite DMA",
                Case::Palette => "Palette",
                Case::Audio => "Audio",
            };
            write!(md, " {label} |").unwrap();
        }
        writeln!(md, "\n| --- |{}", " ---: |".repeat(columns.len())).unwrap();
        for (entry, _) in columns[0].cells() {
            write!(md, "| {} |", cell(&entry.name)).unwrap();
            for col in &columns {
                let (_, value) = col
                    .cells()
                    .find(|(e, _)| {
                        e.name == entry.name && e.kind == entry.kind && e.sha256 == entry.sha256
                    })
                    .with_context(|| {
                        format!("missing or changed {} in {}", entry.name, mode.id())
                    })?;
                write!(md, " {value} |").unwrap();
            }
            md.push('\n');
        }
    }
    pixel_counts(&mut md, results.iter().flat_map(|(_, r)| &r.engines));
    Ok(md)
}

fn pixel_counts<'a>(md: &mut String, entries: impl Iterator<Item = &'a Entry>) {
    let mut counts = std::collections::BTreeMap::new();
    for entry in entries {
        if let Some(n) = entry.compared_frames {
            *counts.entry(&entry.name).or_insert(0u64) += u64::from(n);
        }
    }
    for (name, total) in counts {
        writeln!(
            md,
            "\n{} matched Lean’s pixel color indices on {} before timing.",
            cell(name_and_version(name).0),
            count(total, "frame")
        )
        .unwrap();
    }
}

pub fn render(case: Case, mode: OutputMode, report: &Report) -> Result<(String, String)> {
    let data = Comparison::new(case, mode, report)?;
    let prefix = if report.engines.iter().any(|e| e.kind == "patched") {
        "Patched NES"
    } else {
        "NES"
    };
    let title = format!("{prefix} emulator speed · {}", case.title());
    let channels = if case == Case::Audio {
        "2 pulse channels, triangle and noise"
    } else {
        "Sound channels off"
    };
    let subtitle = format!("NTSC · {} · {channels} · {BASELINE} = 1.00×", mode.title());
    let fastest = &data.measured[0];
    let finding = if fastest.engine.name == BASELINE {
        format!(
            "{BASELINE} set the baseline at {}",
            frames_per_second(fastest.fps)
        )
    } else {
        format!(
            "{} reached {} at {} the speed of {BASELINE}",
            cell(&fastest.engine.name),
            frames_per_second(fastest.fps),
            relative(fastest.ratio)
        )
    };
    let mut md = format!(
        "# {title} · {}\n\n**TL;DR** {finding}.\n\n{subtitle} · {}\n\n| Engine | vs. TetaNES | Median | Slowest to fastest |\n| --- | ---: | ---: | ---: |\n",
        mode.title(),
        cell(&setup(report))
    );
    let mut details = String::from(
        "\n<details>\n<summary>Trial times and output settings</summary>\n\n| Engine | Trial | Warmup | Wall time | Video | Audio | Peak magnitude |\n| --- | ---: | ---: | ---: | --- | --- | ---: |\n",
    );
    for t in &data.measured {
        let name = cell(&t.engine.name);
        let range = t.range();
        writeln!(
            md,
            "| {name} | **{}** | {} | {} |",
            relative(t.ratio),
            frames_per_second(t.fps),
            if range.is_empty() { "—" } else { &range }
        )
        .unwrap();
        for (i, s) in t.engine.samples.iter().enumerate() {
            let (audio, peak) = if s.audio_frames == 0 {
                ("Off".to_string(), "—".to_string())
            } else {
                (
                    format!(
                        "{} at {}Hz",
                        count(s.audio_frames, "audio frame"),
                        s.audio_rate_hz
                    ),
                    s.audio_peak.to_string(),
                )
            };
            writeln!(
                details,
                "| {name} | {} | {} | {}ns | {} | {audio} | {peak} |",
                i + 1,
                count(s.warmup, "frame"),
                grouped(s.elapsed_ns.into()),
                cell(&s.video_format)
            )
            .unwrap();
        }
    }
    if !data.omitted.is_empty() {
        md.push_str("\n| Engine | Status | Reason |\n| --- | --- | --- |\n");
        for e in &data.omitted {
            writeln!(
                md,
                "| {} | {} | {} |",
                cell(&e.name),
                status_label(e.status),
                cell(e.reason.as_deref().unwrap_or_default())
            )
            .unwrap();
        }
    }
    pixel_counts(&mut md, data.measured.iter().map(|t| t.engine));
    writeln!(
        md,
        "{details}\nCartridge SHA-256 {}\n\n</details>",
        cell(&report.rom_sha256)
    )
    .unwrap();
    let svg = plot::draw(&title, &subtitle, report, &data);
    Ok((md, svg))
}
