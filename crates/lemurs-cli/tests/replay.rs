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
