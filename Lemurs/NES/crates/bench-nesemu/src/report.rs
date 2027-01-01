//! Both views use the throughput of the median elapsed time. Taking a
//! median after converting to rates would disagree for an even sample count.
use crate::{BASELINE, BATCHED, Case, Entry, NATIVE, Report};
use anyhow::{Context, Result, ensure};
use std::fmt::Write;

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

fn median(entry: &Entry) -> f64 {
    median_twice(entry.samples.iter().map(|s| s.elapsed_ns).collect()) as f64 / 2.0
}

fn difference(speed: f64) -> String {
    let percent = (speed - 1.0).abs() * 100.0;
    if percent < 0.05 {
        return "Within 0.1%".into();
    }
    let change = if speed > 1.0 { "faster" } else { "slower" };
    format!("{percent:.1}% {change}")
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

// Never infer the reference from table position or fall back to real time.
struct Comparison {
    reference: f64,
    native: f64,
}

impl Comparison {
    fn new(r: &Report) -> Result<Self> {
        ensure!(
            r.baseline == BASELINE,
            "expected {BASELINE} as the benchmark baseline"
        );
        let find = |name: &str| -> Result<f64> {
            let mut entries = r
                .engines
                .iter()
                .filter(|e| e.kind == "native" && e.name == name);
            let entry = entries.next().with_context(|| format!("missing {name}"))?;
            ensure!(
                entries.next().is_none()
                    && !entry.samples.is_empty()
                    && entry.samples.len() == r.rounds as usize
                    && entry.samples.iter().all(|s| s.elapsed_ns > 0),
                "invalid or duplicate {name} measurements"
            );
            Ok(median(entry))
        };
        Ok(Self {
            reference: find(BASELINE)?,
            native: find(NATIVE)?,
        })
    }
    fn speed(&self) -> f64 {
        self.reference / self.native
    }
}

fn rate(report: &Report, time: f64) -> String {
    frames_per_second(f64::from(report.frames) * 1e9 / time)
}

fn describe_pixels<'a>(md: &mut String, reports: impl Iterator<Item = &'a Report>) {
    let total: u64 = reports
        .flat_map(|r| &r.engines)
        .filter(|e| e.name == crate::BLOODNES)
        .filter_map(|e| e.compared_frames.map(u64::from))
        .sum();
    if total > 0 {
        writeln!(md,"\nBloodNES matched Lean’s pixel color indices on {} before timing (up to 600 frames per video case).",count(total,"frame")).unwrap();
    }
}

pub fn summary(results: &[(Case, Report)]) -> Result<String> {
    if let [(case, r)] = results {
        return Ok(render(*case, r)?.0);
    }
    let mut md = format!(
        "# NES emulator speed\n\n**TL;DR** {BASELINE} sets the 1.00× baseline separately for each NTSC case.\n"
    );
    let (_, first) = results.first().context("missing cases")?;
    let columns = results
        .iter()
        .map(|(case, r)| {
            let label = match case {
                Case::Scroll => "Combined",
                Case::Background => "Background",
                Case::Sprites => "Sprites",
                Case::Headless => "Headless",
            };
            Ok((label, r, Comparison::new(r)?.reference))
        })
        .collect::<Result<Vec<_>>>()?;
    for (kind, title) in [
        ("native", "Raw NES pixels or state only"),
        ("libretro", "RGB + audio samples"),
    ] {
        let entries = first.engines.iter().filter(|e| e.kind == kind);
        if entries.clone().next().is_none() {
            continue;
        }
        write!(md, "\n## {title}\n\n| Engine |").unwrap();
        for (label, _, _) in &columns {
            write!(md, " {label} |").unwrap();
        }
        writeln!(md, "\n| --- |{}", " ---: |".repeat(columns.len())).unwrap();
        for entry in entries {
            write!(md, "| {} |", cell(short_name(entry))).unwrap();
            for (_, report, baseline) in &columns {
                if let Some(e) = report.engines.iter().find(|other| other.name == entry.name) {
                    ensure!(
                        e.sha256 == entry.sha256 && e.kind == kind,
                        "engine changed between cases: {}",
                        entry.name
                    );
                    let speed = relative(baseline / median(e));
                    if e.name == BATCHED {
                        write!(md, " **{speed}** |").unwrap();
                    } else {
                        write!(md, " {speed} |").unwrap();
                    }
                } else {
                    ensure!(
                        report.workload == "ntsc-headless-v1"
                            && (entry.kind == "libretro" || entry.name == crate::BLOODNES),
                        "missing measurement for {}",
                        entry.name
                    );
                    md.push_str(" — |");
                }
            }
            md.push('\n');
        }
    }
    writeln!(
        md,
        "\n{} · {} · {} per trial. A dash means the engine requires video.",
        cell(&first.cpu),
        count(first.rounds, "round"),
        count(first.frames, "frame")
    )
    .unwrap();
    describe_pixels(&mut md, results.iter().map(|(_, r)| r));
    Ok(md)
}

fn short_name(entry: &Entry) -> &str {
    if entry.name == crate::BLOODNES {
        return "BloodNES";
    }
    if entry.kind == "libretro"
        && let Some((name, version)) = entry.name.rsplit_once(' ')
        && (version.starts_with("(SVN)") || version.starts_with(|c: char| c.is_ascii_digit()))
    {
        return name;
    }
    &entry.name
}

pub fn render(case: Case, report: &Report) -> Result<(String, String)> {
    ensure!(
        report.workload == format!("ntsc-{}-v1", case.id()),
        "wrong measurements for {}",
        case.id()
    );
    let compare = Comparison::new(report)?;
    let (candidate, multiple) = if let Some(e) = report
        .engines
        .iter()
        .find(|e| e.name == BATCHED && e.kind == "native")
    {
        (BATCHED, compare.reference / median(e))
    } else {
        (NATIVE, compare.speed())
    };
    let speed = relative(multiple);
    let gap = difference(multiple);
    let title = format!("NES emulator speed · {}", case.title());
    let subtitle = format!("NTSC · Sound channels off · Baseline · {BASELINE} = 1.00×");
    let host = format!(
        "{} · {} · {} per trial",
        report.cpu,
        count(report.rounds, "round"),
        count(report.frames, "frame")
    );
    let mut md = format!(
        "# {title}\n\n**TL;DR** {candidate} ran at **{speed}** the speed of {BASELINE} ({gap}).\n\n{subtitle} · {}\n",
        cell(&host)
    );
    let mut details = String::from(
        "\n<details>\n<summary>Trial times and output settings</summary>\n\n| Engine | Trial | Warmup | Wall time | Video | Audio |\n| --- | ---: | ---: | ---: | --- | --- |\n",
    );

    // Signed distances from the baseline are proportional to log speed.
    let scale = report
        .engines
        .iter()
        .map(|e| (compare.reference / median(e)).log2().abs())
        .fold(1.0_f64, f64::max);
    let mut body = String::new();
    let mut y = 178;
    let raw = if case == Case::Headless {
        "State only"
    } else {
        "Raw pixels, no audio"
    };
    for (kind, group) in [("native", raw), ("libretro", "RGB + audio samples")] {
        let mut entries = report
            .engines
            .iter()
            .filter(|e| e.kind == kind)
            .collect::<Vec<_>>();
        if entries.is_empty() {
            continue;
        }
        // Put the reference first, then keep the candidate adjacent to it.
        entries.sort_by_key(|e| match e.name.as_str() {
            BASELINE => 0,
            BATCHED => 1,
            NATIVE => 2,
            _ => 3,
        });
        writeln!(
            md,
            "\n## {group}\n\n| Engine | vs TetaNES | Speed |\n| --- | ---: | ---: |"
        )
        .unwrap();
        let axis_top = y + 12;
        let bottom = y + 12 + entries.len() * 58;
        writeln!(body,r##"<g font-size="19" font-weight="700"><text x="36" y="{y}">{group}</text>
<text x="314" y="{y}">Slower</text><text x="670" y="{y}" text-anchor="end">Faster</text>
<text x="494" y="{y}" text-anchor="middle">1×</text>
<text x="832" y="{y}" text-anchor="end">vs TetaNES</text><text x="1044" y="{y}" text-anchor="end">Frames/s</text></g>
<path d="M36 {}H1044" stroke="#785946"/>"##,y+11).unwrap();
        for entry in entries {
            let t = median(entry);
            let ratio = compare.reference / t;
            let factor = relative(ratio);
            let name = cell(&entry.name);
            writeln!(md, "| {name} | **{factor}** | {} |", rate(report, t)).unwrap();
            for (i, s) in entry.samples.iter().enumerate() {
                let audio = if s.audio_frames == 0 {
                    "Off".into()
                } else {
                    format!(
                        "{} at {}Hz",
                        count(s.audio_frames, "audio frame"),
                        s.audio_rate_hz
                    )
                };
                writeln!(
                    details,
                    "| {name} | {} | {} | {}ns | {} | {audio} |",
                    i + 1,
                    count(s.warmup, "frame"),
                    grouped(s.elapsed_ns.into()),
                    cell(&s.video_format)
                )
                .unwrap();
            }
            let x = 494.0 + 174.0 * ratio.log2() / scale;
            let color = if entry.name == BASELINE {
                "#30221f"
            } else if ratio < 1.0 {
                "#832f20"
            } else {
                "#294f50"
            };
            let label = short_name(entry);
            let (a, b) = if label.len() > 22 {
                label.split_at(label.floor_char_boundary(20))
            } else {
                (label, "")
            };
            let size = if label.len() > 17 { 17 } else { 21 };
            let top = y + 12;
            y += 58;
            let mid = y - 17;
            let text_y = if b.is_empty() { mid + 7 } else { mid - 3 };
            if entry.name == candidate {
                writeln!(
                    body,
                    r##"<rect x="24" y="{top}" width="1032" height="58" fill="#edd6b4"/>"##
                )
                .unwrap();
            }
            let fps = frames_per_second(f64::from(report.frames) * 1e9 / t);
            let fps = fps.trim_end_matches(" frames/s");
            writeln!(body,r##"<text x="36" y="{text_y}" font-size="{size}" font-weight="700">{}<tspan x="36" dy="20">{}</tspan></text>
<path d="M314 {mid}H674" stroke="#30221f" opacity=".24"/>
<path d="M494 {mid}H{x:.2}" stroke="{color}" stroke-width="9"/>
<circle cx="{x:.2}" cy="{mid}" r="6" fill="{color}"/>
<text x="832" y="{}" text-anchor="end" fill="{color}" font-weight="700" font-size="24">{}</text>
<text x="1044" y="{}" text-anchor="end" font-size="21">{fps}</text>"##,
                xml(a),xml(b),mid+8,xml(&factor),mid+7).unwrap();
        }
        writeln!(
            body,
            r##"<path d="M494 {}V{bottom}" stroke="#30221f" stroke-width="2"/>"##,
            axis_top
        )
        .unwrap();
        y += 63;
    }
    describe_pixels(&mut md, std::iter::once(report));
    writeln!(
        md,
        "{details}\nCartridge SHA-256 `{}`\n\n</details>",
        report.rom_sha256
    )
    .unwrap();
    let h = y + 15;
    let title_size = if title.len() > 47 { 28 } else { 32 };
    let svg = format!(
        r##"<svg xmlns="http://www.w3.org/2000/svg" width="1080" height="{h}" viewBox="0 0 1080 {h}" role="img" aria-labelledby="title desc" font-family="Chivo,Arial,sans-serif" font-size="18" fill="#30221f">
<title id="title">{title}</title><desc id="desc">{subtitle}. {candidate} reached {} of the baseline speed, {gap}. Equal distances represent equal speed ratios.</desc>
<rect width="1080" height="{h}" fill="#d7bf9e"/><rect width="1080" height="124" fill="#211b19"/>
<g fill="#f0d6ad">
<text x="36" y="52" font-size="{title_size}" font-family="Fraunces,Georgia,serif" font-weight="700">{title}</text>
<text x="36" y="93" font-size="23">{subtitle}</text>
<text x="1044" y="46" text-anchor="end" font-size="21">{candidate}</text>
<text x="1044" y="93" text-anchor="end" font-weight="700" font-size="26">{} · {gap}</text></g>
<path d="M0 127H216" stroke-width="6" stroke="#c18f45"/><path d="M216 127H432" stroke-width="6" stroke="#b46233"/><path d="M432 127H648" stroke-width="6" stroke="#a54636"/><path d="M648 127H864" stroke-width="6" stroke="#793f49"/><path d="M864 127H1080" stroke-width="6" stroke="#425f65"/>
{body}
<text x="36" y="{}" font-size="17">{} · Median speed · Log scale</text>
</svg>
"##,
        xml(&speed),
        xml(&speed),
        y - 9,
        xml(&host)
    );
    Ok((md, svg))
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::Sample;

    fn entry(name: &str, times: &[u64]) -> Entry {
        Entry {
            name: name.into(),
            kind: "native".into(),
            samples: times
                .iter()
                .map(|&elapsed_ns| Sample {
                    elapsed_ns,
                    ..Default::default()
                })
                .collect(),
            ..Default::default()
        }
    }

    fn fixture() -> Report {
        Report {
            workload: "ntsc-scroll-v1".into(),
            baseline: BASELINE.into(),
            frames: 1,
            rounds: 2,
            cpu: "A & B".into(),
            engines: vec![
                entry(NATIVE, &[250_000, 750_000]),
                entry(BASELINE, &[750_000, 1_250_000]),
            ],
            ..Default::default()
        }
    }

    #[test]
    fn compares_unrounded_median_durations_by_name() {
        let mut data = fixture();
        let (md, svg) = render(Case::Scroll, &data).unwrap();
        assert!(md.contains("**2.00×** | 2,000.0 frames/s"));
        assert!(md.contains("750,000ns"));
        assert!(svg.contains("TetaNES 1.0.0 = 1.00×</text>"));
        assert!(svg.contains("2.00× · 100.0% faster</text>"));
        assert!(svg.contains("A &amp; B"));
        assert!(!svg.contains("10× goal"));
        data.engines.reverse();
        assert_eq!((md, svg), render(Case::Scroll, &data).unwrap());
        assert_eq!(median_twice(vec![1, 4, 2]), 4);
        assert_eq!(
            median_twice(vec![u64::MAX, u64::MAX]),
            2 * u128::from(u64::MAX)
        );
    }

    #[test]
    fn reports_slower_tied_and_faster_cases_separately() {
        let mut data = fixture();
        data.engines[0] = entry(NATIVE, &[2_000_000, 2_000_000]);
        data.workload = "ntsc-sprites-v1".into();
        let (_, svg) = render(Case::Sprites, &data).unwrap();
        assert!(svg.contains("0.50× · 50.0% slower"));
        data.engines[0] = entry(NATIVE, &[1_000_000, 1_000_000]);
        data.workload = "ntsc-headless-v1".into();
        let (_, svg) = render(Case::Headless, &data).unwrap();
        assert!(svg.contains("State only"));
        assert!(svg.contains("1.00× · Within 0.1%"));
        let all = summary(&[(Case::Scroll, fixture()), (Case::Headless, data)]).unwrap();
        assert!(all.contains("Combined | Headless"));
        assert!(all.contains("Lemurs native | 2.00× | 1.00×"));
    }

    #[test]
    fn never_substitute_a_different_reference() {
        let mut data = fixture();
        assert!(render(Case::Background, &data).is_err());
        data.engines[1].kind = "libretro".into();
        assert!(render(Case::Scroll, &data).is_err());
        data.engines.pop();
        assert!(render(Case::Scroll, &data).is_err());
        data.engines.push(entry(BASELINE, &[1, 1]));
        data.engines.push(entry(BASELINE, &[2, 2]));
        assert!(render(Case::Scroll, &data).is_err());
    }

    #[test]
    fn engine_names_cannot_inject_elements_or_cells() {
        assert_eq!(xml("A<B & C>"), "A&lt;B &amp; C&gt;");
        assert_eq!(cell("<b>|\n[link]"), "&#60;b&#62;&#124; &#91;link&#93;");
    }

    #[test]
    fn published_results_name_the_workload_and_match_each_case() {
        use clap::ValueEnum;
        let base = std::path::Path::new(env!("CARGO_MANIFEST_DIR"))
            .join("../../../../benchmarks/nesemu/example");
        for &case in Case::value_variants() {
            let folder = base.join(case.id());
            let r: Report =
                serde_json::from_slice(&std::fs::read(folder.join("raw.json")).unwrap()).unwrap();
            assert_eq!(r.workload, format!("ntsc-{}-v1", case.id()));
            assert!(!r.dirty);
            assert_eq!(r.engines.len(), if case == Case::Headless { 4 } else { 9 });
            let blood = r.engines.iter().find(|e| e.name == crate::BLOODNES);
            assert!(r.engines.iter().any(|e| e.name == BATCHED));
            if case == Case::Headless {
                assert!(blood.is_none());
            } else {
                assert_eq!(blood.unwrap().compared_frames, Some(r.frames.min(600)));
            }
            for entry in &r.engines {
                assert_eq!(entry.samples.len(), r.rounds as usize);
                assert!(
                    entry.samples.iter().all(|s| s.elapsed_ns > 0
                        && (s.video_format == "State") == (case == Case::Headless))
                );
            }
            let (md, svg) = render(case, &r).unwrap();
            assert_eq!(md.contains("BloodNES matched Lean"), case != Case::Headless);
            assert!(md.contains("vs TetaNES"));
            assert!(svg.contains(&format!(">NES emulator speed · {}</text>", case.title())));
            assert!(svg.contains(&format!(
                ">NTSC · Sound channels off · Baseline · {BASELINE} = 1.00×</text>"
            )));
            assert_eq!(
                svg,
                std::fs::read_to_string(folder.join("speed.svg")).unwrap()
            );
        }
    }
}
