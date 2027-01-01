//! Verify the executable protocol without a ROM download or a Lean build.
use serde_json::Value;
use std::process::Command;

const CORES: [(&str, &str, &[&str]); 4] = [
    (
        env!("CARGO_BIN_EXE_bench-xnes"),
        "x-nes 0.1.2",
        &["raw", "rgb", "av"],
    ),
    (
        env!("CARGO_BIN_EXE_bench-monsoon"),
        "Monsoon 0.2.5",
        &["raw", "rgb"],
    ),
    (env!("CARGO_BIN_EXE_bench-yane"), "YANE 1.1.11", &["av"]),
    (
        env!("CARGO_BIN_EXE_bench-nes-sim"),
        "nes-sim 0.4.0",
        &["av"],
    ),
];

#[test]
fn each_binary_names_the_build_and_its_output_modes() {
    for (worker, name, modes) in CORES {
        let output = Command::new(worker).arg("--describe").output().unwrap();
        assert!(output.status.success(), "{name}");
        let info: Value = serde_json::from_slice(&output.stdout).unwrap();
        assert_eq!(info["name"], name);
        assert_eq!(info["modes"], serde_json::json!(modes));
        let reasons = info["unavailable"].as_object().unwrap();
        let all_modes = ["raw", "state", "rgb", "av"];
        assert_eq!(modes.len() + reasons.len(), all_modes.len());
        for mode in all_modes {
            assert_ne!(modes.contains(&mode), reasons.contains_key(mode));
            if let Some(reason) = reasons.get(mode) {
                let text = reason.as_str().unwrap();
                assert!(!text.trim().is_empty() && text.len() <= 64);
                let mut cmd = Command::new(worker);
                cmd.args(["Cargo.toml", "1"]);
                if mode != "raw" {
                    cmd.arg(format!("--{mode}"));
                }
                let output = cmd.output().unwrap();
                assert!(
                    !output.status.success() && output.stdout.is_empty(),
                    "{name} {mode}"
                );
                assert!(String::from_utf8_lossy(&output.stderr).contains(text));
            }
        }
    }
}

#[test]
fn errors_never_emit_a_time() {
    for (worker, name, _) in CORES {
        for (args, reason) in [
            (&["Cargo.toml", "0"][..], "frame"),
            (&["Cargo.toml", "65512"], "frame"),
            (&["Cargo.toml", "1", "--coin"], "header"),
            (&["Cargo.toml", "1", "--state"], "unsupported"),
            (&["--describe", "1"], "arguments"),
        ] {
            let output = Command::new(worker).args(args).output().unwrap();
            assert!(
                !output.status.success() && output.stdout.is_empty(),
                "{name} {args:?}"
            );
            assert!(
                String::from_utf8_lossy(&output.stderr).contains(reason),
                "{name} {args:?}"
            );
        }
    }
}
