use std::{fs, process::Command};

#[test]
fn grade_uses_the_game_marker_and_resolves_paths_before_changing_directory() {
    let temp = tempfile::tempdir().unwrap();
    let game = temp.path().join("Lemurs/Synthetic/Games/Example");
    fs::create_dir_all(&game).unwrap();
    for name in ["Cargo.toml", "lakefile.toml"] {
        fs::write(temp.path().join(name), "").unwrap();
    }
    fs::write(game.join("private image"), "").unwrap();
    let run = |grader: &str| {
        fs::write(
            game.join("game.toml"),
            format!(
                "id = \"test/game\"\ntarget = \"model\"\n{grader}\n[[cases]]\nrequest = {{version=1}}\nresponse = {{version=1}}"
            ),
        )
        .unwrap();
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
    assert!(run("grader = \"--help\"").contains("invalid marker"));
    assert!(run("grader = \"test-grade\"").contains("local file for --input"));
}

const GAME: &str = "Lemurs/Synthetic/Games/Example";
const VALID: &str = r#"{"game":"test/game","version":1,"category":"synthetic","clock":"power",
        "profile":"test","unit":"frames","objective":"minimize","value":4,
        "input_frames":5,"finish_frame":4,"extra":"preserved",
        "game_sha256":"ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad",
        "input_sha256":"2cf24dba5fb0a30e26e83b2ac5b9e29e1b161e5c1fa7425e73043362938b9824"}"#;

fn fixture(marker: &str) -> tempfile::TempDir {
    let temp = tempfile::tempdir().unwrap();
    let root = temp.path();
    let game = root.join(GAME);
    fs::create_dir_all(&game).unwrap();
    fs::write(root.join("Cargo.toml"), "").unwrap();
    fs::write(
        root.join("lean-toolchain"),
        include_str!("../../../lean-toolchain"),
    )
    .unwrap();
    fs::write(
        root.join("lakefile.toml"),
        r#"
name = "fixture"

[[lean_exe]]
name = "reply"
root = "Reply"
"#,
    )
    .unwrap();
    fs::write(
        root.join("Reply.lean"),
        r#"
def main (args : List String) : IO Unit := do
  IO.FS.writeFile "arguments" (String.intercalate "\n" args)
  IO.print (← IO.FS.readFile "reply.json")
"#,
    )
    .unwrap();
    fs::write(
        game.join("game.toml"),
        r#"
id = "test/game"
target = "model"
MARKER
[[cases]]
request = {version = 1}
response = {version = 1}
"#
        .replace("MARKER", marker),
    )
    .unwrap();
    fs::write(game.join("image"), "abc").unwrap();
    fs::write(game.join("pads"), "hello").unwrap();
    temp
}

#[test]
fn successful_process_must_return_one_receipt_for_the_selected_game_and_files() {
    let temp = fixture(r#"grader = "reply""#);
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

#[test]
fn a_category_uses_the_replay_target_and_checks_the_returned_category() {
    let temp = fixture(r#"replay = "reply""#);
    let root = temp.path().canonicalize().unwrap();
    let game = root.join(GAME);
    let grade = |receipt: &str, flags: &[&str]| {
        fs::write(root.join("reply.json"), receipt).unwrap();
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
    for (flags, suffix) in [
        (&[][..], ""),
        (&["--headless"][..], "\n--headless"),
        (&["--engine", "lean"][..], "\n--engine\nlean"),
        (
            &["--headless", "--engine", "compare-batched"][..],
            "\n--engine\ncompare-batched\n--headless",
        ),
    ] {
        let result = grade(VALID, flags);
        assert!(
            result.status.success(),
            "{}",
            String::from_utf8_lossy(&result.stderr)
        );
        assert_eq!(result.stdout, VALID.as_bytes());
        assert_eq!(
            fs::read_to_string(root.join("arguments")).unwrap(),
            args.clone() + suffix
        );
    }
    for (bad, reason) in [
        (VALID.replace("synthetic", "other"), "wrong category"),
        (VALID.replace("test/game", "other/game"), "wrong game"),
        (VALID.replace("2cf24d", "1cf24d"), "SHA-256 mismatch"),
        (VALID.replace("ba7816", "fa7816"), "SHA-256 mismatch"),
    ] {
        let result = grade(&bad, &[]);
        assert!(!result.status.success() && result.stdout.is_empty());
        let error = String::from_utf8(result.stderr).unwrap();
        assert!(error.contains(reason), "{error}");
        assert!(!error.contains("preserved"));
    }
}

#[test]
fn full_game_options_require_a_category_and_a_valid_engine() {
    let temp = fixture(r#"grader = "reply""#);
    for (flags, reason) in [
        (&["--headless"][..], "--category"),
        (&["--engine", "batched"][..], "--category"),
        (
            &["--category", "unknown", "--engine", "other"][..],
            "expected lean",
        ),
        (&["--category", "../other"][..], "expected a category ID"),
        (&["--category", "synthetic"][..], "has no cartridge replay"),
    ] {
        let result = Command::new(env!("CARGO_BIN_EXE_lemurs"))
            .current_dir(temp.path())
            .args(["grade", "test/game", "--rom", "image", "--input", "pads"])
            .args(flags)
            .output()
            .unwrap();
        assert!(!result.status.success() && result.stdout.is_empty());
        let error = String::from_utf8(result.stderr).unwrap();
        assert!(error.contains(reason), "{error}");
    }
}
