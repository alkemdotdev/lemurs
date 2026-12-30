//! Drive the public CLI on the same cycle traces shown in the replay guide.
use std::path::Path;
use std::process::{Command, Output};

fn compare(options: &[&str]) -> Output {
    Command::new(env!("CARGO_BIN_EXE_lemurs"))
        .current_dir(Path::new(env!("CARGO_MANIFEST_DIR")).join("../lemurs-replay/examples"))
        .args(["compare", "reference.json", "candidate.json"])
        .args(options)
        .output()
        .unwrap()
}

fn reject(options: &[&str], cause: &str) {
    let result = compare(options);
    let error = String::from_utf8(result.stderr).unwrap();
    assert_eq!(result.status.code(), Some(1), "{options:?}: {error}");
    assert!(result.stdout.is_empty(), "{options:?}");
    assert!(error.contains(cause), "{options:?}: {error}");
}

#[test]
fn name_the_clock_channel_and_input_policy_in_the_success_message() {
    let result = compare(&["--level", "cycle", "--clock", "cpu/reset", "--field", "pc"]);
    assert!(result.status.success());
    assert!(result.stderr.is_empty());
    assert_eq!(
        String::from_utf8(result.stdout).unwrap().trim(),
        r#"Selected observations match. 2 cycles | clock "cpu/reset" | fields ["pc"] | input ignored"#
    );
}

#[test]
fn agreeing_rows_cannot_override_the_requested_clock_or_level() {
    reject(
        &["--field", "pc", "--clock", "ppu/reset"],
        r#"expected clock "ppu/reset", found "cpu/reset""#,
    );
    reject(
        &["--field", "pc", "--level", "instruction"],
        "expected instruction traces, found cycle",
    );
}

#[test]
fn report_the_first_mismatch_in_selected_channels() {
    let ram = "cycle 2: ram differs (reference 1, candidate 2) | inputs 0 vs 1";
    reject(&[], ram);
    reject(&["--field", "pc", "--field", "ram"], ram);
    reject(
        &["--field", "pc", "--input"],
        "cycle 2: input differs | inputs 0 vs 1",
    );
    reject(
        &["--field", "flags"],
        r#"cycle 1: required field "flags" missing from both rows"#,
    );
}

#[test]
fn reject_a_directory_before_reading_a_trace() {
    let directory = Path::new(env!("CARGO_MANIFEST_DIR")).join("../lemurs-replay/examples");
    let failure = Command::new(env!("CARGO_BIN_EXE_lemurs"))
        .current_dir(directory)
        .args(["compare", "reference.json", "."])
        .output()
        .unwrap();
    assert_eq!(failure.status.code(), Some(1));
    assert!(failure.stdout.is_empty());
    assert!(
        String::from_utf8(failure.stderr)
            .unwrap()
            .contains("candidate .: expected a regular trace file")
    );
}
