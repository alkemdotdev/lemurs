mod support;

use serde_json::{Value, json};
use std::{fs, path::Path, process::Command};
use support::{GAME, fixture};

fn list(root: &Path) -> std::process::Output {
    Command::new(env!("CARGO_BIN_EXE_lemurs"))
        .args(["list", "--json"])
        .current_dir(root)
        .output()
        .unwrap()
}

#[test]
fn registry_separates_approved_slugs_from_folders_titles_and_display_order() {
    let tmp = fixture("");
    let root = tmp.path();
    let local = root.join(GAME).join("game.toml");
    fs::write(
        &local,
        format!(
            "{}\n[site]\npage='custom'\ncategory_order=['synthetic','manual']\n",
            fs::read_to_string(&local).unwrap().replace(
                "display_name = \"Example\"",
                "display_name = \"Édition 2\"\nsummary = \"A sample.\""
            )
        ),
    )
    .unwrap();
    let listing = list(root);
    assert!(
        listing.status.success(),
        "{}",
        String::from_utf8_lossy(&listing.stderr)
    );
    let catalog: Value = serde_json::from_slice(&listing.stdout).unwrap();
    let game = &catalog["platforms"]["test"]["games"]["game"];
    assert_eq!(game["display_name"], "Édition 2");
    assert_eq!(game["directory"], GAME);
    assert_eq!(game["id"], "test/game");
    assert_eq!(game["site"]["category_order"][0], "synthetic");
    assert!(game.get("cases").is_none());
    assert!(
        !String::from_utf8(listing.stdout)
            .unwrap()
            .contains(root.to_str().unwrap())
    );
}

#[test]
fn malformed_registrations_fail_before_any_partial_export() {
    let tmp = fixture("");
    for (path, change, reason) in [
        (
            "Lemurs/platforms.toml",
            "\n[platforms.alias]\nmanifest='Synthetic/platform.toml'",
            "repeated manifest",
        ),
        (
            "Lemurs/Synthetic/platform.toml",
            "\n[games.bad]\nmanifest='Games/../game.toml'",
            "invalid game.toml path",
        ),
        (
            "Lemurs/Synthetic/platform.toml",
            "\n[games.bad--slug]\nmanifest='Games/Example/game.toml'",
            "invalid game slug",
        ),
        (
            "Lemurs/Synthetic/platform.toml",
            "\n[engines.other]\ndisplay_name='Other'\nadapter='rust'\nprovides=[]",
            "ambiguous engine",
        ),
        (
            "Lemurs/Synthetic/platform.toml",
            "\n[games.game]\nmanifest='Games/Example/game.toml'",
            "duplicate",
        ),
    ] {
        let file = tmp.path().join(path);
        let original = fs::read_to_string(&file).unwrap();
        fs::write(&file, format!("{original}{change}")).unwrap();
        reject(tmp.path(), reason);
        fs::write(file, original).unwrap();
    }
    let file = tmp.path().join(GAME).join("game.toml");
    let original = fs::read_to_string(&file).unwrap();
    for (a, b, reason) in [
        (
            "grader = \"full-game\"",
            "grader = \"absent\"",
            "unknown grader",
        ),
        (
            "revision = \"world\"",
            "revision = \"other\"",
            "unknown revision",
        ),
        ("rule_version = 1", "rule_version = 0", "rule_version"),
        (
            "target = \"reply\"",
            "target = \"absent\"",
            "invalid Lake target",
        ),
    ] {
        assert!(original.contains(a));
        fs::write(&file, original.replace(a, b)).unwrap();
        reject(tmp.path(), reason);
    }
    for order in ["['manual']", "['manual','unknown']", "['manual','manual']"] {
        fs::write(
            &file,
            format!(
                "summary='Example.'\n{original}\n[site]\npage='custom'\ncategory_order={order}"
            ),
        )
        .unwrap();
        reject(tmp.path(), "category_order");
    }
}

fn reject(root: &Path, reason: &str) {
    let result = list(root);
    assert!(
        !result.status.success() && result.stdout.is_empty(),
        "{reason}"
    );
    let msg = String::from_utf8_lossy(&result.stderr);
    assert!(msg.contains(reason), "{msg}");
}

#[test]
fn nes_comparison_receipts_identify_the_engine_that_frame_replay_runs() {
    // The Lean adapter has two distinct comparison modes. A registry change
    // must not silently label native observations as fast or vice versa.
    let root = Path::new(env!("CARGO_MANIFEST_DIR")).join("../..");
    let out = list(&root);
    assert!(
        out.status.success(),
        "{}",
        String::from_utf8_lossy(&out.stderr)
    );
    let catalog: Value = serde_json::from_slice(&out.stdout).unwrap();
    let nes = &catalog["platforms"]["nes"];
    assert_eq!(nes["replay"]["reference"], "lemurs-nes-lean");
    assert_eq!(nes["engines"]["lemurs-nes-lean"]["adapter"], "lean");
    for (id, adapter, mode) in [
        ("lemurs-nes-rust", "native", "compare"),
        ("lemurs-nes-rust-fast", "fast", "compare-fast"),
    ] {
        assert_eq!(nes["engines"][id]["adapter"], adapter);
        assert_eq!(nes["engines"][id]["compare"], mode);
    }
    let old = json!(["batched", "lemurs-nes-rust-batched"]);
    assert_eq!(nes["engines"]["lemurs-nes-rust-fast"]["aliases"], old);
}
