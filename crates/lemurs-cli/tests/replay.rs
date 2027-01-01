//! No cartridge is required. Check errors before a replay starts.
use std::process::Command;

fn rejects(cwd: &str, args: &[&str], reason: &str) {
    let root = std::path::Path::new(env!("CARGO_MANIFEST_DIR")).join("../..");
    let out = Command::new(env!("CARGO_BIN_EXE_lemurs"))
        .current_dir(root.join(cwd))
        .args(args)
        .output()
        .unwrap();
    let err = String::from_utf8(out.stderr).unwrap();
    assert!(!out.status.success(), "unexpected replay success");
    assert!(out.stdout.is_empty());
    assert!(err.contains(reason), "{err:?}");
    assert!(!err.contains("private-missing"), "{err:?}");
}

#[test]
fn preserves_game_selection_and_private_paths() {
    rejects(
        ".",
        &["replay", "toy/dash", "--rom", "private-missing"],
        "has no cartridge replay",
    );
    rejects(
        "Lemurs/NES/Games/SMB1",
        &["replay", "--rom", "private-missing"],
        "local cartridge file",
    );
    rejects(
        ".",
        &["replay", "nes/smb1", "--rom", "Lemurs"],
        "local cartridge file",
    );
    rejects(
        ".",
        &[
            "replay",
            "nes/smb1",
            "--rom",
            "Lemurs.lean",
            "--compare",
            "private-missing",
        ],
        "reference directory",
    );
}

#[test]
fn requires_a_single_reference_mode() {
    rejects(
        ".",
        &[
            "replay",
            "nes/smb1",
            "--rom",
            "Lemurs.lean",
            "--cross-check",
            "--compare",
            ".",
        ],
        "cannot be used with",
    );
}

#[test]
fn movie_rejects_non_files_and_other_reference_modes() {
    let args = ["replay", "nes/smb1", "--rom", "Lemurs.lean", "--movie"];
    for path in ["private-missing", "Lemurs"] {
        rejects(
            ".",
            &[&args[..], &[path]].concat(),
            "local file for --movie",
        );
    }
    for flags in [&["--cross-check"][..], &["--compare", "."]] {
        rejects(
            ".",
            &[&args[..], &["Cargo.toml"], flags].concat(),
            "cannot be used with",
        );
    }
}

#[test]
fn engine_requires_a_movie_and_a_known_engine() {
    let args = ["replay", "nes/smb1", "--rom", "Lemurs.lean"];
    rejects(
        ".",
        &[&args[..], &["--engine", "native"]].concat(),
        "--movie",
    );
    rejects(
        ".",
        &[&args[..], &["--movie", "Cargo.toml", "--engine", "unknown"]].concat(),
        "expected lean, native, batched, compare or compare-batched",
    );
    for flags in [&["--cross-check"][..], &["--compare", "."]] {
        rejects(
            ".",
            &[
                &args[..],
                &["--movie", "Cargo.toml", "--engine", "compare"],
                flags,
            ]
            .concat(),
            "cannot be used with",
        );
    }
}

#[cfg(unix)]
#[test]
fn replay_movie_resolves_both_paths_before_running_the_game_target() {
    use std::{fs, os::unix::fs::PermissionsExt};

    let temp = tempfile::tempdir().unwrap();
    let root = temp.path().canonicalize().unwrap();
    let game = root.join("Lemurs/Synthetic/Games/Example");
    fs::create_dir_all(&game).unwrap();
    for name in ["Cargo.toml", "lakefile.toml"] {
        fs::write(root.join(name), "").unwrap();
    }
    fs::write(
        game.join("game.toml"),
        r#"
id = "test/game"
target = "model"
replay = "example-replay"
[[cases]]
request = {version = 1}
response = {version = 1}
"#,
    )
    .unwrap();
    fs::write(game.join("local image"), "").unwrap();
    fs::write(game.join("local movie"), "").unwrap();
    let lake = root.join("lake");
    fs::write(&lake, "#!/bin/sh\npwd -P\nprintf '%s\\n' \"$@\"\n").unwrap();
    fs::set_permissions(&lake, fs::Permissions::from_mode(0o700)).unwrap();
    let expected = format!(
        "{}\nexe\nexample-replay\n{}/local image\n--movie\n{}/local movie\n",
        root.display(),
        game.display(),
        game.display()
    );
    let check = |engine: Option<&str>, profile: bool, headless: bool| {
        let mut replay = Command::new(env!("CARGO_BIN_EXE_lemurs"));
        replay.current_dir(&game).env("PATH", &root).args([
            "replay",
            "--rom",
            "local image",
            "--movie",
            "local movie",
        ]);
        // Deliberately pass options out of order to check the Lake interface.
        if headless {
            replay.arg("--headless");
        }
        if profile {
            replay.args(["--profile", "run.json"]);
        }
        let mut args = expected.clone();
        if let Some(engine) = engine {
            replay.args(["--engine", engine]);
            args.push_str(&format!("--engine\n{engine}\n"));
        }
        if profile {
            args.push_str(&format!("--profile\n{}/run.json\n", game.display()));
        }
        if headless {
            args.push_str("--headless\n");
        }
        let out = replay.output().unwrap();
        assert!(
            out.status.success(),
            "{}",
            String::from_utf8_lossy(&out.stderr)
        );
        assert_eq!(String::from_utf8(out.stdout).unwrap(), args);
    };
    for engine in [
        None,
        Some("lean"),
        Some("native"),
        Some("batched"),
        Some("compare"),
        Some("compare-batched"),
    ] {
        for profile in [false, true] {
            check(engine, profile, false);
            check(engine, profile, true);
        }
    }
}

#[test]
fn headless_requires_a_movie() {
    rejects(
        ".",
        &["replay", "nes/smb1", "--rom", "Lemurs.lean", "--headless"],
        "--movie",
    );
}

#[test]
fn profiles_require_a_movie_and_new_output() {
    let args = [
        "replay",
        "nes/smb1",
        "--rom",
        "Lemurs.lean",
        "--profile",
        "Cargo.toml",
    ];
    rejects(".", &args, "--movie");
    rejects(
        ".",
        &[&args[..], &["--movie", "Cargo.toml"]].concat(),
        "new file for --profile",
    );
}
