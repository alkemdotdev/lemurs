//! Both views use the throughput of the median elapsed time. Taking a
//! median after converting to rates would disagree for an even sample count.
use crate::Report;
use std::fmt::Write;

const NTSC: f64 = 39_375_000.0 / 655_171.0;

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

fn ns(double: u128) -> String {
    let whole = grouped(double / 2);
    if double % 2 == 1 {
        format!("{whole}.5ns")
    } else {
        format!("{whole}ns")
    }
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

/// Only complete, checked trials enter the report.
pub fn render(report: &Report) -> (String, String) {
    let frames = count(report.frames, "frame");
    let rounds = count(report.rounds, "round");
    let host = format!("{} · {}", report.cpu, report.platform);
    let mut md = format!(
        "# NTSC NES emulator speed\n\n**TL;DR** Each engine runs the same cartridge from interrupt 24 and checks progress on every timed frame.\n\n{} · {rounds} · {frames} per trial\n\nCompare engines within each output group. Speed uses the median wall time and the nominal NTSC rate of {NTSC:.3} frames/s.\n",
        cell(&host)
    );
    let mut details = String::from(
        "\n<details>\n<summary>Individual trials</summary>\n\n| Engine | Round | Warmup | Wall time | Audio output |\n| --- | ---: | ---: | ---: | ---: |\n",
    );
    let rate = |time_ns: f64| f64::from(report.frames) * 1e9 / time_ns;
    // The reference and fast cores can be two orders of magnitude apart.
    // Equal horizontal distances represent equal speed ratios.
    let (mut low, mut high) = (1.0_f64, 10.0_f64);
    for sample in report.engines.iter().flat_map(|e| &e.samples) {
        let multiple = rate(sample.elapsed_ns as f64) / NTSC;
        low = low.min(multiple);
        high = high.max(multiple);
    }
    let x = |multiple: f64| 305.0 + 525.0 * (multiple / low).ln() / (high / low).ln();
    let mut body = String::new();
    let mut y = 145;
    for (kind, title, color) in [
        ("native", "Raw NES pixels · No audio output", "#34565b"),
        (
            "libretro",
            "Libretro · RGB video and core audio callbacks",
            "#792f24",
        ),
    ] {
        let mut engines = report.engines.iter().filter(|e| e.kind == kind).peekable();
        if engines.peek().is_none() {
            continue;
        }
        writeln!(md, "\n## {title}\n\n| Engine | Video | Median time | Speed | NTSC |\n| --- | ---: | ---: | ---: | ---: |").unwrap();
        writeln!(
            body,
            r#"<text x="36" y="{y}" font-size="21" font-weight="700" fill="{color}">{title}</text>"#
        )
        .unwrap();
        y += 34;
        writeln!(body, r#"<text x="36" y="{y}">Engine</text><text x="1044" y="{y}" text-anchor="end">Median speed</text>"#).unwrap();
        let bottom = y + 9 + engines.clone().count() * 66;
        for tick in [0.01, 0.1, 1., 3., 10., 30., 100., 300., 1000., 3000.] {
            if tick < low || tick > high {
                continue;
            }
            let pos = x(tick);
            let (ink, opacity, label) = if tick == 10.0 {
                ("#792f24", 1.0, "10× goal".to_owned())
            } else {
                ("#30221f", 0.25, format!("{tick}×"))
            };
            writeln!(body, r#"<text x="{pos:.2}" y="{y}" text-anchor="middle" fill="{ink}">{label}</text>
<path d="M{pos:.2} {}V{bottom}" stroke="{ink}" opacity="{opacity}" stroke-dasharray="4 4" stroke-width="2"/>"#, y+9).unwrap();
        }
        for entry in engines {
            let name = cell(&entry.name);
            let first = &entry.samples[0];
            let median = median_twice(entry.samples.iter().map(|s| s.elapsed_ns).collect());
            let fps = rate(median as f64 / 2.0);
            let speed = fps / NTSC;
            let throughput = frames_per_second(fps);
            let pixels = format!(
                "{} px × {} px {}",
                first.width,
                first.height,
                cell(&first.video_format)
            );
            writeln!(
                md,
                "| {name} | {pixels} | {} | {throughput} | {speed:.2}× |",
                ns(median)
            )
            .unwrap();
            y += 44;
            let name_size = if entry.name.len() <= 16 { 19 } else { 16 };
            let (one, two) = if entry.name.len() > 20 {
                let cut = entry.name.floor_char_boundary(20);
                let split = entry.name[..cut]
                    .rfind(' ')
                    .filter(|&i| entry.name.len() - i <= 22)
                    .unwrap_or(cut);
                entry.name.split_at(split)
            } else {
                (entry.name.as_str(), "")
            };
            let label_y = if two.is_empty() { y + 5 } else { y - 6 };
            writeln!(body, r#"<text x="36" y="{label_y}" font-size="{name_size}" font-weight="700">{}<tspan x="36" dy="20">{}</tspan></text>"#, xml(one), xml(two.trim_start())).unwrap();
            writeln!(
                body,
                r##"<path d="M295 {y}H840" stroke="#30221f" opacity="0.25"/>"##
            )
            .unwrap();
            for (i, sample) in entry.samples.iter().enumerate() {
                let audio = if sample.audio_frames == 0 {
                    "Off".to_owned()
                } else {
                    format!(
                        "{} at {}Hz",
                        count(sample.audio_frames, "audio frame"),
                        sample.audio_rate_hz
                    )
                };
                writeln!(
                    details,
                    "| {name} | {} | {} | {}ns | {audio} |",
                    i + 1,
                    count(sample.warmup, "frame"),
                    grouped(sample.elapsed_ns.into())
                )
                .unwrap();
                let xpos = x(rate(sample.elapsed_ns as f64) / NTSC);
                writeln!(
                    body,
                    r#"<circle cx="{xpos:.2}" cy="{}" r="5" fill="{color}"/>"#,
                    y + 9
                )
                .unwrap();
            }
            let mx = x(speed);
            writeln!(body, r#"<path d="M{mx:.2} {}l7 7-7 7-7-7Z" fill="{color}"/>
<text x="1044" y="{}" text-anchor="end" font-size="24" font-weight="700" fill="{color}">{speed:.2}×</text>
<text x="1044" y="{}" text-anchor="end">{throughput}</text>"#, y-16, y-3, y+19).unwrap();
            y += 22;
        }
        y += 54;
    }
    writeln!(
        md,
        "{details}\nCartridge SHA-256 `{}`\n\n</details>",
        report.rom_sha256
    )
    .unwrap();
    let h = y + 35;
    let svg = format!(
        r##"<svg xmlns="http://www.w3.org/2000/svg" width="1080" height="{h}" viewBox="0 0 1080 {h}" role="img" aria-labelledby="heading desc" font-family="Chivo,Arial,sans-serif" font-size="17" fill="#30221f">
<title id="heading">NTSC NES emulator speed</title><desc id="desc">Speed relative to NTSC for each engine. Video conversion and audio output affect the cost.</desc>
<rect width="1080" height="{h}" fill="#d7bf9e"/><rect width="1080" height="110" fill="#211b19"/>
<text x="36" y="52" fill="#f0d6ad" font-family="Fraunces,Georgia,serif" font-weight="700" font-size="38">NTSC NES emulator speed</text>
<text x="36" y="88" fill="#f0d6ad" font-size="19">{} · {rounds} · {frames} per trial</text>
<path d="M0 113H216" stroke-width="6" stroke="#c18f45"/><path d="M216 113H432" stroke-width="6" stroke="#b46233"/><path d="M432 113H648" stroke-width="6" stroke="#a54636"/><path d="M648 113H864" stroke-width="6" stroke="#793f49"/><path d="M864 113H1080" stroke-width="6" stroke="#425f65"/>
{body}
<text x="36" y="{y}">Dots show trials. Diamonds use median wall time. Equal spacing means equal speed ratios. NTSC ≈ 60.1 frames/s.</text>
</svg>
"##,
        xml(&host)
    );
    (md, svg)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn published_comparison_uses_the_checked_samples() {
        let raw = include_str!("../../../../../benchmarks/nesemu/example/raw.json");
        let report: Report = serde_json::from_str(raw).unwrap();
        assert_eq!(report.rounds, 7);
        assert_eq!(report.frames, 1200);
        assert_eq!(report.engines.len(), 7);
        assert!(!report.dirty);
        for entry in &report.engines {
            assert_eq!(entry.samples.len(), report.rounds as usize);
            assert!(
                entry
                    .samples
                    .iter()
                    .all(|sample| sample.elapsed_ns > 0
                        && (sample.width, sample.height) == (256, 240))
            );
        }
        assert_eq!(
            render(&report).1,
            include_str!("../../../../../benchmarks/nesemu/example/speed.svg")
        );
    }

    #[test]
    fn exact_median_even_odd_and_single() {
        assert_eq!(ns(median_twice(vec![1])), "1ns");
        assert_eq!(ns(median_twice(vec![45, 1, 12])), "12ns");
        assert_eq!(ns(median_twice(vec![8, 2, 9, 3])), "5.5ns");
        assert_eq!(
            ns(median_twice(vec![u64::MAX, u64::MAX])),
            "18,446,744,073,709,551,615ns"
        );
    }

    #[test]
    fn speed_uses_median_duration_and_every_trial_is_visible() {
        let report = Report {
            frames: 1,
            rounds: 2,
            platform: "A & B".to_string(),
            engines: vec![crate::Entry {
                name: "<test>".to_string(),
                kind: "native".to_string(),
                samples: [250_000, 750_000]
                    .into_iter()
                    .map(|elapsed_ns| crate::Sample {
                        elapsed_ns,
                        width: 256,
                        height: 240,
                        ..Default::default()
                    })
                    .collect(),
                ..Default::default()
            }],
            ..Default::default()
        };
        let (md, svg) = render(&report);
        assert!(md.contains("500,000ns | 2,000.0 frames/s"));
        assert!(md.contains("750,000ns"));
        assert!(md.contains("1 frame per trial"));
        assert!(!md.contains("Libretro"));
        assert!(svg.contains("2,000.0 frames/s"));
        assert!(svg.contains("A &amp; B"));
        assert!(svg.contains("&lt;test&gt;"));
        assert_eq!(svg.matches("<circle ").count(), 2);
        assert_eq!((md, svg), render(&report));
    }

    #[test]
    fn engine_names_cannot_inject_elements_or_cells() {
        assert_eq!(xml("A<B & C>"), "A&lt;B &amp; C&gt;");
        assert_eq!(cell("<b>|\n[link]"), "&#60;b&#62;&#124; &#91;link&#93;");
    }
}
