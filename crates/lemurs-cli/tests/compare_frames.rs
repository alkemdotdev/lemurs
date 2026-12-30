//! Verify the public frame comparison outside the root checkout.
use std::path::Path;
use std::process::{Command, Output};

fn compare(fields: &[&str]) -> Output {
    let mut cmd = Command::new(env!("CARGO_BIN_EXE_lemurs"));
    cmd.current_dir(Path::new(env!("CARGO_MANIFEST_DIR")).join("../lemurs-replay/examples"))
        .args(["compare", "frames-a.json", "frames-b.json"]);
    for field in fields {
        cmd.args(["--field", field]);
    }
    cmd.output().unwrap()
}

#[test]
fn matching_fields_report_the_scope_even_if_inputs_differ() {
    let result = compare(&["y"]);
    let message = String::from_utf8(result.stdout).unwrap();
    assert!(result.status.success() && result.stderr.is_empty());
    for note in ["2 frames", r#"fields ["y"]"#, "input ignored"] {
        assert!(message.contains(note), "{message}");
    }
}

#[test]
fn mismatches_and_absent_or_invalid_fields_fail() {
    for (fields, cause) in [
        (
            &[][..],
            "frame 2: x differs (reference 3, candidate 5) | inputs 0 vs 128",
        ),
        (&["missing"][..], "missing from both rows"),
        (&["y", "y"][..], "duplicate"),
        (&[" y"][..], "invalid"),
    ] {
        let result = compare(fields);
        let error = String::from_utf8(result.stderr).unwrap();
        assert_eq!(result.status.code(), Some(1), "{fields:?}: {error}");
        assert!(result.stdout.is_empty());
        assert!(error.contains(cause), "{fields:?}: {error}");
    }
}
