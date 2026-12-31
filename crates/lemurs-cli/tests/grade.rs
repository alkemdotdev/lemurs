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

#[test]
fn successful_process_must_return_one_receipt_for_the_selected_game_and_files() {
    let temp = tempfile::tempdir().unwrap();
    let root = temp.path();
    let game = root.join("Lemurs/Synthetic/Games/Example");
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
def main : IO Unit := do IO.print (← IO.FS.readFile "reply.json")
"#,
    )
    .unwrap();
    fs::write(
        game.join("game.toml"),
        r#"
id = "test/game"
target = "model"
grader = "reply"
[[cases]]
request = {version = 1}
response = {version = 1}
"#,
    )
    .unwrap();
    fs::write(game.join("image"), "abc").unwrap();
    fs::write(game.join("pads"), "hello").unwrap();
    let grade = |reply: &str| {
        fs::write(root.join("reply.json"), reply).unwrap();
        Command::new(env!("CARGO_BIN_EXE_lemurs"))
            .current_dir(&game)
            .args(["grade", "--rom", "image", "--input", "pads"])
            .output()
            .unwrap()
    };

    let valid = r#"{"game":"test/game","version":1,"category":"synthetic","clock":"power",
        "profile":"test","unit":"frames","objective":"minimize","value":4,
        "input_frames":5,"finish_frame":4,"extra":"preserved",
        "game_sha256":"ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad",
        "input_sha256":"2cf24dba5fb0a30e26e83b2ac5b9e29e1b161e5c1fa7425e73043362938b9824"}"#;
    let result = grade(valid);
    assert!(
        result.status.success(),
        "{}",
        String::from_utf8_lossy(&result.stderr)
    );
    assert_eq!(result.stdout, valid.as_bytes());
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
