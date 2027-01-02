//! Draw and list the throughput of many games at once.
use super::{
    BASELINE, Case, OutputMode, Status, cell, count, frames_per_second, grouped, name_and_version,
    plot, status_label, xml,
};
use crate::throughput::{CYCLES_PER_FRAME, Engine, Throughput};
use anyhow::{Context, Result};
use std::fmt::Write;

const HEADER: usize = 182;
const ROW: usize = 66;
const START: f64 = 284.;
const END: f64 = 560.;

/// Millions of emulated CPU cycles that one core finishes in a second.
fn megacycles(frames_per_second: f64) -> String {
    let tenths = (frames_per_second * CYCLES_PER_FRAME / 1e5).round() as u128;
    format!("{}.{}M", grouped(tenths / 10), tenths % 10)
}

fn whole(rate: f64) -> String {
    grouped(rate.round() as u128)
}

pub fn render(case: Case, mode: OutputMode, report: &Throughput) -> Result<(String, String)> {
    let rows = report.ranking(case, mode)?;
    let fastest = rows[0];
    let last = fastest.loads.last().context("missing streams")?;
    let games = count(last.streams, "game");
    let host = format!(
        "{} · {} · {} · {}",
        report.cpu,
        count(report.cores, "core"),
        count(report.threads, "thread"),
        count(report.rounds, "trial")
    );
    let title = format!("NES emulator throughput · {}", case.title());
    let subtitle = format!("NTSC · {} · {games} at once", mode.title());
    let mut md = format!(
        "# {title} · {}\n\n**TL;DR** {} played {games} at once at {} in total and {} NES CPU cycles/s per core.\n\n{subtitle} · {}\n\n| Engine |",
        mode.title(),
        cell(&fastest.name),
        frames_per_second(last.frames_per_second()),
        megacycles(last.per_core(report.cores)),
        cell(&host)
    );
    for load in &fastest.loads {
        write!(md, " {} |", count(load.streams, "stream")).unwrap();
    }
    md.push_str(" Per core | NES CPU cycles/s per core |\n| --- |");
    md.push_str(&" ---: |".repeat(fastest.loads.len() + 2));
    md.push('\n');
    for engine in &rows {
        write!(md, "| {} |", cell(&engine.name)).unwrap();
        for load in &engine.loads {
            write!(md, " {} |", frames_per_second(load.frames_per_second())).unwrap();
        }
        let share = engine.loads.last().map_or(0., |l| l.per_core(report.cores));
        writeln!(
            md,
            " {} | {} |",
            frames_per_second(share),
            megacycles(share)
        )
        .unwrap();
    }
    let omitted: Vec<_> = report
        .engines
        .iter()
        .filter(|e| e.mode == mode && e.status != Status::Measured)
        .collect();
    if !omitted.is_empty() {
        md.push_str("\n| Engine | Status | Reason |\n| --- | --- | --- |\n");
        for e in omitted {
            let reason = cell(e.reason.as_deref().unwrap_or_default());
            let status = status_label(e.status);
            writeln!(md, "| {} | {status} | {reason} |", cell(&e.name)).unwrap();
        }
    }
    writeln!(
        md,
        "\nEvery stream is one game in its own process. Speeds of simultaneous streams add up.\nCartridge SHA-256 {}",
        cell(&report.rom_sha256)
    )
    .unwrap();
    Ok((md, draw(&title, &subtitle, &host, &rows, report.cores)))
}

fn draw(title: &str, subtitle: &str, host: &str, rows: &[&Engine], cores: u32) -> String {
    let total = |e: &Engine| e.loads.last().map_or(0., |l| l.frames_per_second());
    let scale = (END - START) / total(rows[0]);
    let baseline = rows
        .iter()
        .find(|e| e.name == BASELINE)
        .map_or(0., |&e| total(e));
    let mut body = String::new();
    for (i, engine) in rows.iter().enumerate() {
        let y = HEADER + i * ROW;
        let (project, version) = name_and_version(&engine.name);
        let speed = total(engine);
        let share = engine.loads.last().map_or(0., |l| l.per_core(cores));
        let color = if engine.name == BASELINE {
            writeln!(
                body,
                r##"<rect x="18" y="{y}" width="1084" height="{ROW}" fill="#edd6b4"/>"##
            )
            .unwrap();
            "#30221f"
        } else if speed < baseline {
            "#8b3326"
        } else {
            "#214f50"
        };
        let name_y = if version.is_empty() { 41 } else { 34 };
        let font = if project.len() > 20 { 17 } else { 22 };
        writeln!(
            body,
            r##"<path d="M18 {y}H1102" stroke="#b49a7b"/>
<g transform="translate(0,{y})">
<text x="34" y="{name_y}" font-size="{font}" font-weight="700">{}</text>
<text x="34" y="54" font-size="16" fill="#594135">{}</text>
<rect x="{START}" y="22" width="{:.2}" height="22" fill="{color}"/>
<g text-anchor="end" font-size="22">
<text x="716" y="41" font-weight="700">{}</text>
<text x="872" y="41">{}</text>
<text x="1086" y="41" fill="{color}" font-weight="700">{}</text>
</g></g>"##,
            xml(project),
            xml(version),
            (speed * scale).max(3.),
            whole(speed),
            whole(share),
            megacycles(share)
        )
        .unwrap();
    }
    let bottom = HEADER + rows.len() * ROW;
    writeln!(
        body,
        r##"<path d="M18 {bottom}H1102" stroke="#785946" stroke-width="2"/>"##
    )
    .unwrap();
    plot::sheet(&plot::Sheet {
        title,
        subtitle,
        about: "Bars show the frames per second of all streams together.",
        columns: r#"<text x="34" y="161">Emulator</text>
<text x="716" y="161" text-anchor="end">Total frames/s</text>
<text x="872" y="161" text-anchor="end">Per core</text>
<text x="1086" y="161" text-anchor="end">NES cycles/s/core</text>"#,
        body: &body,
        footer: bottom + 10,
        host,
        note: "Every stream is one game in its own process. NES cycles are CPU cycles, 29,780.5 per frame.",
    })
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::throughput::Load;

    fn engine(name: &str, speeds: [u64; 2]) -> Engine {
        let load = |streams: u32, speed: u64| Load {
            streams,
            frames: 1_000,
            trials_ns: vec![vec![1_000_000_000_000 / speed; streams as usize]],
        };
        Engine {
            name: name.into(),
            sha256: "0".repeat(64),
            mode: OutputMode::Av,
            status: Status::Measured,
            reason: None,
            loads: vec![load(1, speeds[0]), load(4, speeds[1])],
        }
    }

    fn report() -> Throughput {
        Throughput {
            schema: 1,
            workload: "ntsc-audio-v1".into(),
            rom_sha256: "1".repeat(64),
            platform: "test".into(),
            cpu: "Test CPU".into(),
            cores: 2,
            threads: 4,
            rounds: 1,
            commit: String::new(),
            dirty: false,
            unix_seconds: 1,
            rustc: String::new(),
            lean: String::new(),
            engines: vec![
                engine(BASELINE, [1_000, 500]),
                engine("Lemurs event-driven", [50_000, 20_000]),
                Engine {
                    status: Status::Unsupported,
                    reason: Some("No sound".into()),
                    loads: vec![],
                    ..engine("Monsoon 0.2.5", [1, 1])
                },
            ],
        }
    }

    #[test]
    fn reports_the_total_the_share_per_core_and_nes_cycles() {
        let (md, svg) = render(Case::Audio, OutputMode::Av, &report()).unwrap();
        // Four streams at 20,000 frames/s share two cores.
        for text in [
            "Lemurs event-driven played 4 games at once at 80,000.0 frames/s in total",
            "| Engine | 1 stream | 4 streams | Per core | NES CPU cycles/s per core |",
            "| Lemurs event-driven | 50,000.0 frames/s | 80,000.0 frames/s | 40,000.0 frames/s | 1,191.2M |",
            "| TetaNES 1.0.0 | 1,000.0 frames/s | 2,000.0 frames/s | 1,000.0 frames/s | 29.8M |",
            "| Monsoon 0.2.5 | Unsupported | No sound |",
            "Test CPU · 2 cores · 4 threads · 1 trial",
        ] {
            assert!(md.contains(text), "missing {text} in\n{md}");
        }
        for text in ["4 games at once", "80,000", "40,000", "1,191.2M", "2 cores"] {
            assert!(svg.contains(text), "missing {text}");
        }
        assert!(svg.find("Lemurs event-driven").unwrap() < svg.find("TetaNES").unwrap());
    }

    #[test]
    fn rejects_missing_streams_and_a_missing_baseline() {
        let mut missing = report();
        missing.engines[1].loads[1].trials_ns[0].pop();
        assert!(render(Case::Audio, OutputMode::Av, &missing).is_err());
        let mut alone = report();
        alone.engines.remove(0);
        assert!(render(Case::Audio, OutputMode::Av, &alone).is_err());
        assert!(render(Case::Scroll, OutputMode::Av, &report()).is_err());
    }
}
