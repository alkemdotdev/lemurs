mod support;
use serde_json::{Value, json};
use std::{fs, process::Command};
use support::{GAME, fixture};

#[test]
fn stage_grade_uses_the_manifest_and_resolves_paths_before_changing_directory() {
    let run = |commands: &str| {
        let temp = fixture(commands);
        let game = temp.path().join(GAME);
        fs::write(game.join("private image"), "").unwrap();
        let output = Command::new(env!("CARGO_BIN_EXE_lemurs"))
            .current_dir(&game)
            .args(["grade", "--rom", "private image", "--input", "private pads"])
            .output()
            .unwrap();
        assert!(!output.status.success());
        assert!(output.stdout.is_empty());
        let error = String::from_utf8(output.stderr).unwrap();
        assert!(!error.contains("private image") && !error.contains("private pads"));
        error
    };
    assert!(run("").contains("has no grader"));
    assert!(run(r#"stage = "--help""#).contains("stage"));
    assert!(run(r#"stage = "reply""#).contains("local file for --input"));
}

const VALID: &str = r#"{"game":"test/game","version":1,"category":"synthetic","clock":"power",
        "profile":"test","unit":"frames","objective":"minimize","value":4,
        "input_frames":5,"finish_frame":4,"extra":"preserved",
        "game_sha256":"ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad",
        "input_sha256":"2cf24dba5fb0a30e26e83b2ac5b9e29e1b161e5c1fa7425e73043362938b9824"}"#;

#[test]
fn successful_process_must_return_one_receipt_for_the_selected_game_and_files() {
    let temp = fixture(r#"stage = "reply""#);
    let root = temp.path().canonicalize().unwrap();
    let game = root.join(GAME);
    let grade = |reply: &str| {
        fs::write(root.join("reply.json"), reply).unwrap();
        Command::new(env!("CARGO_BIN_EXE_lemurs"))
            .current_dir(&game)
            .args(["grade", "--rom", "image", "--input", "pads"])
            .output()
            .unwrap()
    };

    let valid = VALID;
    let result = grade(valid);
    assert!(
        result.status.success(),
        "{}",
        String::from_utf8_lossy(&result.stderr)
    );
    assert_eq!(result.stdout, valid.as_bytes());
    assert_eq!(
        fs::read_to_string(root.join("arguments")).unwrap(),
        format!(
            "{}\n{}",
            game.join("image").display(),
            game.join("pads").display()
        )
    );
    for bad in [
        String::new(),
        "[]".into(),
        r#"{"game":"other/game","version":1}"#.into(),
        valid.replace("test/game", "other/game"),
        valid.replace("ba7816", "fa7816"),
        valid.replace("2cf24d", "1cf24d"),
        valid.replace("\"finish_frame\":4", "\"finish_frame\":6"),
        valid.replace("\"version\":1", "\"version\":0"),
        format!("{valid}\n{valid}"),
    ] {
        let result = grade(&bad);
        assert!(!result.status.success());
        assert!(result.stdout.is_empty());
        let error = String::from_utf8(result.stderr).unwrap();
        assert!(error.contains("invalid grade receipt"), "{error}");
        assert!(!error.contains("preserved"));
    }
}

fn candidate(adapter: &str, headless: bool) -> Value {
    let mut receipt: Value = serde_json::from_str(VALID).unwrap();
    receipt["revision"] = json!("world");
    receipt["rule_version"] = json!(1);
    receipt["timing"] = json!("NTSC");
    receipt["clock_id"] = json!("elapsed");
    receipt["engine"] = json!(adapter);
    receipt["headless"] = json!(headless);
    receipt
}

#[test]
fn grades_with_the_category_target_and_reports_the_selected_engines() {
    let temp = fixture("");
    let root = temp.path().canonicalize().unwrap();
    let game = root.join(GAME);
    let grade = |receipt: &Value, flags: &[&str]| {
        fs::write(root.join("reply.json"), receipt.to_string()).unwrap();
        Command::new(env!("CARGO_BIN_EXE_lemurs"))
            .current_dir(&game)
            .args([
                "grade",
                "--rom",
                "image",
                "--input",
                "pads",
                "--category",
                "synthetic",
            ])
            .args(flags)
            .output()
            .unwrap()
    };
    let args = format!(
        "{}\n--candidate\n{}\n--category\nsynthetic",
        game.join("image").display(),
        game.join("pads").display()
    );
    let reference = "lemurs-nes-lean";
    let native = "lemurs-nes-rust";
    let event_driven = "lemurs-nes-rust-event-driven";
    for (flags, engine_id, adapter, compare) in [
        (&[][..], reference, "lean", false),
        (&["--headless"][..], reference, "lean", false),
        (&["--engine", "lean"][..], reference, "lean", false),
        (&["--engine", "rust"][..], native, "native", false),
        (&["--engine", native][..], native, "native", false),
        (
            &["--engine", native, "--compare-with", reference][..],
            native,
            "compare",
            true,
        ),
        (
            &["--headless", "--engine", "compare-event-driven"][..],
            event_driven,
            "compare-event-driven",
            true,
        ),
    ] {
        let headless = flags.contains(&"--headless");
        let mut expected = candidate(adapter, headless);
        let result = grade(&expected, flags);
        assert!(
            result.status.success(),
            "{flags:?} {}",
            String::from_utf8_lossy(&result.stderr)
        );
        expected["engine_id"] = json!(engine_id);
        if compare {
            expected["comparison_engine_id"] = json!(reference);
        }
        assert_eq!(
            serde_json::from_slice::<Value>(&result.stdout).unwrap(),
            expected
        );
        let mut invocation = args.clone();
        invocation.push_str(&format!("\n--engine\n{adapter}"));
        if headless {
            invocation.push_str("\n--headless");
        }
        assert_eq!(
            fs::read_to_string(root.join("arguments")).unwrap(),
            invocation
        );
    }
    for (field, wrong) in [
        ("category", json!("other")),
        ("game", json!("other/game")),
        ("input_sha256", json!("0".repeat(64))),
        ("game_sha256", json!("0".repeat(64))),
        ("rule_version", json!(2)),
        ("revision", json!("other")),
        ("timing", json!("PAL")),
        ("clock_id", json!("movie")),
        ("unit", json!("ms")),
        ("objective", json!("maximize")),
        ("engine", json!("native")),
        ("engine_id", json!("lemurs-nes-rust")),
        ("comparison_engine_id", json!("lemurs-nes-lean")),
        ("headless", json!(true)),
    ] {
        let mut bad = candidate("lean", false);
        bad[field] = wrong;
        let result = grade(&bad, &[]);
        assert!(
            !result.status.success() && result.stdout.is_empty(),
            "{field}"
        );
        let error = String::from_utf8(result.stderr).unwrap();
        assert!(error.contains("invalid grade receipt"), "{field}: {error}");
        assert!(!error.contains("preserved"));
    }
}

#[test]
fn reject_unavailable_categories_and_engines_before_launching_the_grader() {
    let temp = fixture(r#"stage = "reply""#);
    for (flags, reason) in [
        (&["--headless"][..], "--category"),
        (&["--engine", "event-driven"][..], "--category"),
        (&["--category", "unknown"][..], "unknown category"),
        (&["--category", "manual"][..], "no grader"),
        (&["--category", "../other"][..], "expected a category ID"),
        (
            &["--category", "synthetic", "--engine", "other"][..],
            "unknown engine",
        ),
        (
            &["--category", "synthetic", "--engine", "ram-only"][..],
            "palette-indices",
        ),
        (
            &[
                "--category",
                "synthetic",
                "--engine",
                "rust",
                "--compare-with",
                "event-driven",
            ][..],
            "reference",
        ),
        (
            &[
                "--category",
                "synthetic",
                "--engine",
                "compare",
                "--compare-with",
                "lean",
            ][..],
            "one comparison",
        ),
    ] {
        let result = Command::new(env!("CARGO_BIN_EXE_lemurs"))
            .current_dir(temp.path())
            .args(["grade", "test/game", "--rom", "image", "--input", "pads"])
            .args(flags)
            .output()
            .unwrap();
        assert!(!result.status.success() && result.stdout.is_empty());
        let error = String::from_utf8(result.stderr).unwrap();
        assert!(error.contains(reason), "{flags:?} {error}");
    }
    assert!(!temp.path().join("arguments").exists());
}

#[test]
fn a_wrong_revision_fails_before_launching_the_grader() {
    let temp = fixture("");
    let game = temp.path().join(GAME);
    fs::write(game.join("image"), "wrong revision").unwrap();
    let result = Command::new(env!("CARGO_BIN_EXE_lemurs"))
        .current_dir(game)
        .args([
            "grade",
            "--rom",
            "image",
            "--input",
            "pads",
            "--category",
            "synthetic",
        ])
        .output()
        .unwrap();
    assert!(!result.status.success() && result.stdout.is_empty());
    let error = String::from_utf8(result.stderr).unwrap();
    assert!(error.contains("SHA-256"), "{error}");
    assert!(!temp.path().join("arguments").exists());
}

#[test]
fn cargo_grader_uses_the_same_engine_and_receipt_protocol_as_lake() {
    let temp = fixture("");
    let root = temp.path().canonicalize().unwrap();
    let game = root.join(GAME);
    let manifest = game.join("game.toml");
    let config = fs::read_to_string(&manifest).unwrap().replace(
        "runner = \"lake\"",
        "runner = \"cargo\"\npackage = \"example-grader\"",
    );
    fs::write(manifest, config).unwrap();
    fs::write(
        root.join("Cargo.toml"),
        r#"
[package]
name = "example-grader"
version = "0.1.0"
edition = "2024"

[[bin]]
name = "reply"
path = "reply.rs"
"#,
    )
    .unwrap();
    fs::write(
        root.join("reply.rs"),
        r#"
fn main() {
    let args: Vec<_> = std::env::args().skip(1).collect();
    std::fs::write("cargo-arguments", args.join("\n")).unwrap();
    print!("{}", std::fs::read_to_string("reply.json").unwrap());
}
"#,
    )
    .unwrap();
    assert!(
        Command::new(env!("CARGO"))
            .current_dir(&root)
            .args(["generate-lockfile", "--offline"])
            .status()
            .unwrap()
            .success()
    );
    let mut receipt = candidate("event-driven", true);
    fs::write(root.join("reply.json"), receipt.to_string()).unwrap();
    let out = Command::new(env!("CARGO_BIN_EXE_lemurs"))
        .current_dir(&game)
        .env("CARGO_TARGET_DIR", root.join("target"))
        .env("CARGO_NET_OFFLINE", "true")
        .args([
            "grade",
            "--rom",
            "image",
            "--input",
            "pads",
            "--category",
            "synthetic",
            "--engine",
            "lemurs-nes-rust-event-driven",
            "--headless",
        ])
        .output()
        .unwrap();
    assert!(
        out.status.success(),
        "{}",
        String::from_utf8_lossy(&out.stderr)
    );
    receipt["engine_id"] = json!("lemurs-nes-rust-event-driven");
    assert_eq!(
        serde_json::from_slice::<Value>(&out.stdout).unwrap(),
        receipt
    );
    assert_eq!(
        fs::read_to_string(root.join("cargo-arguments")).unwrap(),
        format!(
            "{}\n--candidate\n{}\n--category\nsynthetic\n--engine\nevent-driven\n--headless",
            game.join("image").display(),
            game.join("pads").display()
        )
    );
}
