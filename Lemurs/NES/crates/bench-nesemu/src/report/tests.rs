use super::*;
use crate::Sample;

fn entry(name: &str, mode: OutputMode, times: &[u64]) -> Entry {
    Entry {
        name: name.into(),
        kind: "native".into(),
        mode,
        samples: times
            .iter()
            .map(|&elapsed_ns| Sample {
                name: name.into(),
                elapsed_ns,
                ..Default::default()
            })
            .collect(),
        ..Default::default()
    }
}

fn fixture() -> Report {
    use OutputMode::*;
    Report {
        schema: 2,
        workload: "ntsc-scroll-v1".into(),
        baseline: BASELINE.into(),
        cpu: "A & B".into(),
        rounds: 2,
        frames: 1,
        engines: vec![
            entry("Candidate", Raw, &[250_000, 750_000]),
            entry(BASELINE, Raw, &[750_000, 1_250_000]),
            entry("Candidate", Rgb, &[2_000_000, 4_000_000]),
            entry(BASELINE, Rgb, &[1_500_000, 1_500_000]),
        ],
        ..Default::default()
    }
}

#[test]
fn ranks_by_unrounded_duration_and_displays_every_trial_in_the_range() {
    let mut r = fixture();
    let (md, svg) = render(Case::Scroll, OutputMode::Raw, &r).unwrap();
    assert!(md.contains("**2.00×** | 2,000.0 frames/s | 1,333.3–4,000.0 frames/s"));
    assert!(md.contains("750,000ns"));
    assert!(svg.contains("1,333.3–4,000.0 frames/s"));
    assert!(svg.contains("A &amp; B"));
    assert!(svg.find("Candidate · 2.00×").unwrap() < svg.find("TetaNES 1.0.0 · 1.00×").unwrap());
    r.engines.reverse();
    assert_eq!(
        (md, svg),
        render(Case::Scroll, OutputMode::Raw, &r).unwrap()
    );
    assert_eq!(median_twice(vec![1, 4, 2]), 4);
    assert_eq!(
        median_twice(vec![u64::MAX, u64::MAX]),
        2 * u128::from(u64::MAX)
    );
}

#[test]
fn requires_the_reference_from_the_same_workload_and_output() {
    let mut r = fixture();
    let (_, svg) = render(Case::Scroll, OutputMode::Rgb, &r).unwrap();
    assert!(svg.contains("Candidate · 0.50×"));
    assert!(render(Case::Background, OutputMode::Rgb, &r).is_err());
    r.engines[3].kind = "worker".into();
    assert!(render(Case::Scroll, OutputMode::Rgb, &r).is_err());
    r.engines.pop();
    assert!(render(Case::Scroll, OutputMode::Rgb, &r).is_err());
    r.engines.push(entry(BASELINE, OutputMode::Raw, &[1, 1]));
    assert!(render(Case::Scroll, OutputMode::Raw, &r).is_err());
}

#[test]
fn reports_gaps_without_assigning_a_speed() {
    let mut r = fixture();
    for status in [
        Status::Unsupported,
        Status::Unavailable,
        Status::Failed,
        Status::Inconclusive,
    ] {
        let mut e = entry(&format!("Omitted {status:?}"), OutputMode::Raw, &[]);
        e.invalidate(status, "No <value> | no time");
        r.engines.push(e);
    }
    let (md, svg) = render(Case::Scroll, OutputMode::Raw, &r).unwrap();
    assert_eq!(svg.matches("<circle ").count(), 2);
    assert_eq!(svg.matches("Omitted ").count(), 4);
    assert_eq!(svg.matches("No &lt;value&gt; | no time").count(), 4);
    for group in svg
        .split(r#"<g transform="translate(0,"#)
        .filter(|g| g.contains("Omitted "))
    {
        assert_eq!(group.matches("Omitted ").count(), 1);
        assert!(group.contains("No &lt;value&gt; | no time"));
        assert!(!group.contains("<circle "));
    }
    assert_eq!(md.matches("No &#60;value&#62; &#124; no time").count(), 4);
    assert_eq!(xml("A<B & C>"), "A&lt;B &amp; C&gt;");
    r.engines[4].samples.push(Sample::default());
    assert!(render(Case::Scroll, OutputMode::Raw, &r).is_err());
}

#[test]
fn summarizes_each_mode_and_rejects_core_changes_between_scenes() {
    let mut r = fixture();
    r.workload = "ntsc-sprites-v1".into();
    r.engines[0].invalidate(Status::Failed, "Lost sync");
    let mut results = [(Case::Scroll, fixture()), (Case::Sprites, r)];
    let summary = summary(&results).unwrap();
    assert!(summary.contains("| Candidate | 2.00× | Failed |"));
    assert!(summary.contains("| Candidate | 0.50× | 0.50× |"));
    results[1].1.engines[0].sha256 = "different".into();
    assert!(super::summary(&results).is_err());
}

#[test]
fn a_single_trial_has_no_range() {
    let mut r = fixture();
    r.rounds = 1;
    for e in &mut r.engines {
        e.samples.truncate(1);
    }
    let (md, svg) = render(Case::Scroll, OutputMode::Raw, &r).unwrap();
    assert!(md.contains("4,000.0 frames/s | — |"));
    assert!(svg.contains(">Speed</text>"));
    assert!(!svg.contains("Median and range"));
}

#[test]
fn every_published_chart_matches_the_recorded_trials() {
    let root = std::path::Path::new(env!("CARGO_MANIFEST_DIR"))
        .join("../../../../benchmarks/nesemu/example");
    let mut reports = Vec::new();
    for &case in Case::value_variants() {
        let folder = root.join(case.id());
        let r: Report =
            serde_json::from_slice(&std::fs::read(folder.join("raw.json")).unwrap()).unwrap();
        assert!(!r.dirty);
        for &mode in OutputMode::value_variants() {
            let (_, svg) = render(case, mode, &r).unwrap();
            assert!(svg.contains(&format!(">NES emulator speed · {}</text>", case.title())));
            assert!(svg.contains(&format!(">NTSC · {} · ", mode.title())));
            assert!(svg.contains(&format!("{BASELINE} = 1.00×</text>")));
            let entries = r.engines.iter().filter(|e| e.mode == mode);
            assert_eq!(entries.clone().count(), 13);
            for entry in entries {
                let project = name_and_version(&entry.name).0;
                assert_eq!(svg.matches(&format!(">{}</text>", xml(project))).count(), 1);
                if let Some(reason) = &entry.reason {
                    assert!(svg.contains(&xml(reason)));
                }
            }
            assert_eq!(
                svg,
                std::fs::read_to_string(folder.join(format!("{}.svg", mode.id()))).unwrap()
            );
        }
        reports.push((case, r));
    }
    summary(&reports).unwrap();
}

#[test]
fn published_throughput_charts_match_the_recorded_streams() {
    let root = std::path::Path::new(env!("CARGO_MANIFEST_DIR"))
        .join("../../../../benchmarks/nesemu/streams");
    for mode in [OutputMode::Av, OutputMode::State] {
        let folder = root.join(mode.id());
        let report: crate::throughput::Throughput =
            serde_json::from_slice(&std::fs::read(folder.join("streams.json")).unwrap()).unwrap();
        assert!(!report.dirty);
        let (_, svg) = render_streams(Case::Audio, mode, &report).unwrap();
        let published = std::fs::read_to_string(folder.join(format!("{}.svg", mode.id())));
        assert_eq!(svg, published.unwrap());
    }
}

#[test]
fn patched_plots_keep_the_baseline_and_only_the_requested_outputs() {
    let mut report = fixture();
    for entry in &mut report.engines {
        if entry.name == "Candidate" {
            entry.name = "Mesen 0.9.9 patched".into();
            entry.kind = "patched".into();
        }
    }
    let mut other = entry("Monsoon 0.2.5 patched", OutputMode::Raw, &[]);
    other.kind = "patched".into();
    other.invalidate(Status::Unavailable, "Outside this patch’s scope.");
    report.engines.push(other);
    let (md, chart) = render(Case::Scroll, OutputMode::Raw, &report).unwrap();
    assert!(md.contains("Mesen 0.9.9 patched"));
    assert!(chart.contains("Patched NES emulator speed"));
    assert!(chart.contains("TetaNES 1.0.0 = 1.00×"));
    assert!(!chart.contains("Monsoon"));
    report
        .engines
        .last_mut()
        .unwrap()
        .invalidate(Status::Failed, "Wrong RAM");
    let (_, chart) = render(Case::Scroll, OutputMode::Raw, &report).unwrap();
    assert!(chart.contains("Monsoon") && chart.contains("Wrong RAM"));
}

#[test]
fn published_patches_match_only_the_missing_stock_outputs() {
    let root =
        std::path::Path::new(env!("CARGO_MANIFEST_DIR")).join("../../../../benchmarks/nesemu");
    let mut covered = 0;
    for &case in Case::value_variants() {
        let folder = root.join("patched/example").join(case.id());
        let read = |path: &std::path::Path| -> Report {
            serde_json::from_slice(&std::fs::read(path).unwrap()).unwrap()
        };
        let stock = read(&root.join("example").join(case.id()).join("raw.json"));
        let patch = read(&folder.join("raw.json"));
        assert_eq!(patch.rom_sha256, stock.rom_sha256);
        assert_eq!((patch.frames, patch.rounds, patch.dirty), (240, 10, false));
        for &mode in OutputMode::value_variants() {
            let mut gaps: std::collections::HashSet<_> = stock
                .engines
                .iter()
                .filter(|e| e.mode == mode && e.status == Status::Unsupported)
                .map(|e| e.name.as_str())
                .collect();
            let (md, svg) = render(case, mode, &patch).unwrap();
            assert!(md.contains("Patched NES emulator speed"));
            assert_eq!(
                svg,
                std::fs::read_to_string(folder.join(format!("{}.svg", mode.id()))).unwrap()
            );
            let mut references = 0;
            for e in patch.engines.iter().filter(|e| e.mode == mode) {
                if e.name == BASELINE {
                    assert_eq!(e.kind, "native");
                    references += 1;
                } else {
                    assert_eq!(e.kind, "patched");
                    assert!(e.libretro_sha256.is_none());
                    if e.status == Status::Unavailable {
                        assert!(e.samples.is_empty());
                        continue;
                    }
                    let name = match (e.name.as_str(), mode) {
                        ("Monsoon 0.2.5 audio patched", OutputMode::Av) => "Monsoon 0.2.5",
                        (name, _) => name.strip_suffix(" patched").unwrap(),
                    };
                    assert!(gaps.remove(name), "unexpected {} {}", e.name, mode.id());
                    covered += 1;
                }
                assert_eq!(e.status, Status::Measured);
                assert_eq!(e.samples.len(), patch.rounds as usize);
            }
            assert_eq!(references, 1);
            assert!(gaps.is_empty(), "missing {gaps:?}");
        }
    }
    assert_eq!(covered, 105);
}
