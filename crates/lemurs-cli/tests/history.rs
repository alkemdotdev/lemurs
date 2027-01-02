use lemurs_history::History;
use std::io::Write;
use std::process::{Command, Stdio};

fn command() -> Command {
    let mut cmd = Command::new(env!("CARGO_BIN_EXE_lemurs"));
    cmd.arg("history");
    cmd
}

#[test]
fn filtered_export_is_also_a_portable_input() {
    let out = command()
        .args([
            "--workload",
            "ntsc-scroll-v1",
            "--mode",
            "raw",
            "--engine",
            "Lemurs Lean",
        ])
        .output()
        .unwrap();
    assert!(
        out.status.success(),
        "{}",
        String::from_utf8_lossy(&out.stderr)
    );
    let selected = History::read(out.stdout.as_slice()).unwrap();
    assert!(!selected.runs.is_empty());
    assert!(
        selected
            .runs
            .iter()
            .all(|r| r.measurements.len() == 1 && r.measurements[0].workload == "ntsc-scroll-v1")
    );
    let mut reader = command()
        .args(["--input", "-", "--format", "csv"])
        .stdin(Stdio::piped())
        .stdout(Stdio::piped())
        .spawn()
        .unwrap();
    reader.stdin.take().unwrap().write_all(&out.stdout).unwrap();
    let report = reader.wait_with_output().unwrap();
    assert!(report.status.success());
    let csv = String::from_utf8(report.stdout).unwrap();
    let samples: usize = selected
        .runs
        .iter()
        .map(|r| r.measurements[0].values.len())
        .sum();
    assert_eq!(csv.lines().count(), 1 + samples);
    assert!(
        csv.lines()
            .skip(1)
            .all(|line| line.contains("\"ntsc-scroll-v1\",\"Lemurs Lean\",\"raw\""))
    );
}

#[test]
fn a_missing_selection_returns_an_error_without_partial_output() {
    let out = command()
        .args(["--workload", "no-such-workload"])
        .output()
        .unwrap();
    assert!(!out.status.success());
    assert!(out.stdout.is_empty());
    assert!(String::from_utf8_lossy(&out.stderr).contains("no matching benchmark trials"));
}
