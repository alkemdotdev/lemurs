use lemurs_history::{History, Mode};
use std::io::ErrorKind;

fn archive() -> History {
    History::read(include_bytes!("../../../site/src/lib/benchmark-history.json").as_slice())
        .unwrap()
}

#[test]
fn the_website_snapshot_round_trips_with_all_paired_trials() {
    let original = archive();
    let bytes = serde_json::to_vec(&original).unwrap();
    let mut loaded = History::read(bytes.as_slice()).unwrap();
    assert_eq!(loaded.runs.len(), original.runs.len());
    let count = loaded.runs.len();
    loaded.retain(|m| m.workload == "frame_ns");
    assert_eq!(loaded.runs.len(), count);
    let mut csv = Vec::new();
    loaded.write_csv(&mut csv).unwrap();
    assert_eq!(
        String::from_utf8(csv).unwrap().lines().count(),
        1 + count * 33
    );
    for run in &loaded.runs {
        let m = &run.measurements[0];
        assert_eq!(m.mode, Mode::Micro);
        assert_eq!(m.baseline.is_some(), run.base.is_some());
        assert!(m.median_ns().unwrap() > 0.);
    }
}

#[test]
fn different_cpus_or_unequal_outputs_do_not_compare() {
    let mut a = archive();
    let r = a.runs.iter_mut().find(|r| r.cpu.is_some()).unwrap();
    let mut b: lemurs_history::Run =
        serde_json::from_value(serde_json::to_value(&*r).unwrap()).unwrap();
    assert!(r.same_environment(&b));
    b.cpu = Some("different CPU".into());
    assert!(!r.same_environment(&b));
    r.cpu = None;
    b.cpu = None;
    assert!(!r.same_environment(&b));
    let m = r
        .measurements
        .iter()
        .position(|m| m.mode == Mode::Raw)
        .unwrap();
    assert!(r.measurements[m].same_workload(&b.measurements[m]));
    b.measurements[m].frames = Some(1024);
    assert!(!r.measurements[m].same_workload(&b.measurements[m]));
}

#[test]
fn only_three_slower_rounds_flag_a_retest() {
    let mut history = archive();
    let sample = &mut history.runs[0].measurements[0];
    sample.values = vec![2; 33];
    sample.baseline = Some(vec![1; 33]);
    assert!(sample.slower_in_all_rounds());
    sample.values[11..22].fill(1);
    assert!(!sample.slower_in_all_rounds());
    sample.baseline = None;
    assert!(!sample.slower_in_all_rounds());
}

#[test]
fn malformed_inputs_and_spreadsheet_formulas_are_handled_before_output() {
    let mut history = archive();
    history.runs.truncate(1);
    history.runs[0].measurements.truncate(1);
    history.runs[0].runner = "=SUM(1,2)".into();
    let mut out = Vec::new();
    history.write_csv(&mut out).unwrap();
    assert!(String::from_utf8(out).unwrap().contains("\"'=SUM(1,2)\""));
    history.runs[0].measurements[0].values[4] = 0;
    let mut out = Vec::new();
    assert_eq!(
        history.write_csv(&mut out).unwrap_err().kind(),
        ErrorKind::InvalidData
    );
    assert!(out.is_empty());
    history.runs[0].measurements[0].values[4] = 1;
    history.runs[0].asset = Some("benchmark-history-1/../unrelated".into());
    assert!(history.validate().is_err());
    history.runs[0].asset = None;
    history.runs[0].measurements[0].baseline = Some(vec![1; 10]);
    assert!(history.validate().is_err());
}

#[test]
fn imports_require_matching_micro_engines_and_explicit_nullable_metadata() {
    let mut history = archive();
    history.runs.truncate(1);
    history.runs[0].measurements.truncate(1);
    let sample = serde_json::to_value(history).unwrap();
    let reject = |bad: &serde_json::Value| {
        let bytes = serde_json::to_vec(bad).unwrap();
        assert!(History::read(bytes.as_slice()).is_err());
    };
    for (field, value) in [
        ("measured_at", serde_json::json!("2026-12-31 12:00:00Z")),
        ("cpu_count", serde_json::json!(1u64 << 32)),
        ("title", serde_json::json!(" ")),
    ] {
        let mut bad = sample.clone();
        bad["runs"][0][field] = value;
        reject(&bad);
    }
    let mut missing = sample.clone();
    missing["runs"][0].as_object_mut().unwrap().remove("cpu");
    reject(&missing);
    let mut bad_engine = sample;
    bad_engine["runs"][0]["measurements"][0]["engine"] = "TetaNES 1.0.0".into();
    reject(&bad_engine);
}

#[test]
fn imported_runs_sort_by_instant_before_table_or_csv_export() {
    let mut history = archive();
    history.runs.truncate(2);
    history.runs[0].measured_at = "2027-01-02T01:00:00+02:00".into();
    history.runs[1].measured_at = "2027-01-02T00:00:00Z".into();
    let mut expected = vec![];
    history.write_csv(&mut expected).unwrap();
    history.runs.reverse();
    let bytes = serde_json::to_vec(&history).unwrap();
    let sorted = History::read(bytes.as_slice()).unwrap();
    let mut actual = vec![];
    sorted.write_csv(&mut actual).unwrap();
    assert_eq!(actual, expected);
}
