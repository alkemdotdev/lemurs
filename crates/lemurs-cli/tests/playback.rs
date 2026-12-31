//! Exercise both the movie decoder and the real Lean console, without a game image.
use lemurs_replay::trace::Trace;
use serde_json::{Value, json};
use sha2::{Digest, Sha256};
use std::fs;
use std::path::Path;
use std::process::{Command, Output};

const FM2: &str = "version 3
emuVersion 20606
romFilename synthetic
romChecksum base64:AAAAAAAAAAAAAAAAAAAAAA==
guid 00000000-0000-4000-8000-000000000001
fourscore 0
port0 1
port1 1
port2 0
|0|........|.......A||
|0|.......A|........||
|1|........|.......A||
|2|........|........||
";

fn nrom() -> Vec<u8> {
    let mut image = vec![0; 16 + 16384];
    image[..5].copy_from_slice(b"NES\x1a\x01");
    let code = [
        0xe6, 2, // INC $02 counts entries through the reset vector
        0xa9, 1, 0x8d, 0x16, 0x40, // hold the strobe high to read live A
        0xad, 0x16, 0x40, 0x29, 1, 0x85, 0, // copy pad 1 bit 0 to $00
        0xad, 0x17, 0x40, 0x29, 1, 0x85, 1, // copy pad 2 bit 0 to $01
        0x4c, 7, 0x80, // keep sampling both ports
    ];
    image[16..16 + code.len()].copy_from_slice(&code);
    image[16 + 0x3ffd] = 0x80;
    image
}

fn run(dir: &Path, name: &str, trace: &str) -> Output {
    play(dir, name, trace, &[])
}

fn play(dir: &Path, name: &str, trace: &str, flags: &[&str]) -> Output {
    Command::new(env!("CARGO_BIN_EXE_lemurs"))
        .arg("playback")
        .arg(dir.join(name))
        .arg("--rom")
        .arg(dir.join("private.nes"))
        .arg("--trace")
        .arg(dir.join(trace))
        .args(flags)
        .output()
        .unwrap()
}

fn summary(result: Output) -> Value {
    assert!(
        result.status.success(),
        "{}",
        String::from_utf8_lossy(&result.stderr)
    );
    serde_json::from_slice(&result.stdout).unwrap()
}

#[test]
fn two_pads_and_both_reset_modes_have_distinct_effects() {
    let folder = tempfile::tempdir().unwrap();
    let dir = folder.path();
    fs::write(dir.join("private.nes"), nrom()).unwrap();
    fs::write(dir.join("test.fm2"), FM2).unwrap();
    let result = summary(run(dir, "test.fm2", "a.json"));
    assert_eq!(result["frames"], 4);
    assert_eq!(result["reset_commands"], 1);
    assert_eq!(result["power_commands"], 1);
    assert_eq!(result["elapsed_cycles"], 111_623);
    assert_eq!(result["machine_cycles"], 27_280);
    assert_eq!(result["rom_sha256"], hex::encode(Sha256::digest(nrom())));

    let bytes = fs::read(dir.join("a.json")).unwrap();
    let trace = Trace::from_json(&bytes).unwrap();
    trace
        .require_clock("nes/ntsc/power-on/240:0/instruction-end/v1")
        .unwrap();
    let document: Value = serde_json::from_slice(&bytes).unwrap();
    let expected = [[0, 1, 1], [1, 0, 1], [0, 1, 2], [0, 0, 1]];
    let mut ram = Sha256::new();
    for (i, values) in expected.iter().enumerate() {
        let mut snapshot = [0; 2048];
        snapshot[..3].copy_from_slice(values);
        let row = &document["rows"][i]["fields"];
        assert_eq!(row["ram_sha256"], hex::encode(Sha256::digest(snapshot)));
        assert_eq!(row["elapsed_cycles"], [27_280, 57_063, 84_343, 111_623][i]);
        ram.update(snapshot);
    }
    assert_eq!(result["ram_sha256"], hex::encode(ram.finalize()));
    assert_eq!(result["input_sha256"], document["rows"][3]["input"]);

    let movie = json!({
        "region": "ntsc", "ports": [true, true], "headers": [],
        "frames": [
            {"commands": 0, "pads": [0, 1]}, {"commands": 0, "pads": [1, 0]},
            {"commands": 1, "pads": [0, 1]}, {"commands": 2, "pads": [0, 0]}
        ]
    });
    fs::write(dir.join("movie.json"), movie.to_string()).unwrap();
    assert_eq!(summary(run(dir, "movie.json", "b.json")), result);
    let other = Trace::from_json(&fs::read(dir.join("b.json")).unwrap()).unwrap();
    assert_eq!(trace.compare(other, None, &[], true).unwrap(), None);
    assert!(!run(dir, "test.fm2", "a.json").status.success());
    assert_eq!(fs::read(dir.join("a.json")).unwrap(), bytes);
}

#[test]
fn never_report_a_partial_replay() {
    let folder = tempfile::tempdir().unwrap();
    let dir = folder.path();
    let mut jam = nrom();
    jam[16] = 0x02;
    fs::write(dir.join("private.nes"), jam).unwrap();
    for (recording, reason) in [
        (FM2.replace("|1|", "|3|"), "simultaneous reset and power"),
        (FM2.replace("port0 1", "palFlag 1\nport0 1"), "NTSC"),
        (FM2.replace("|1|", "|4|"), "unsupported command"),
        (FM2.replace("|1|", "|1|.|"), "FM2"),
        (FM2.to_string(), "frame 1: CPU jam"),
    ] {
        fs::write(dir.join("invalid.fm2"), recording).unwrap();
        let out = run(dir, "invalid.fm2", "partial.json");
        let error = String::from_utf8(out.stderr).unwrap();
        assert!(!out.status.success());
        assert!(error.contains(reason), "{error}");
        assert!(!error.contains(&*dir.to_string_lossy()));
        assert!(out.stdout.is_empty());
        assert!(!dir.join("partial.json").exists());
    }
}

#[test]
fn an_absent_pad_needs_an_explicit_substitution() {
    let folder = tempfile::tempdir().unwrap();
    let dir = folder.path();
    fs::write(dir.join("private.nes"), nrom()).unwrap();
    let movie = json!({
        "region": "ntsc", "ports": [true, false], "headers": [],
        "frames": [{"commands": 1, "pads": [1, 0]}]
    });
    fs::write(dir.join("one.json"), movie.to_string()).unwrap();
    let refusal = run(dir, "one.json", "trace.json");
    assert!(!refusal.status.success());
    assert!(String::from_utf8_lossy(&refusal.stderr).contains("--neutral-unplugged"));
    assert!(!dir.join("trace.json").exists());
    let result = summary(play(
        dir,
        "one.json",
        "trace.json",
        &["--neutral-unplugged"],
    ));
    assert_eq!(result["recorded_ports"], json!([true, false]));
    assert_eq!(result["effective_ports"], json!([true, true]));
    assert_eq!(result["reset_commands"], 1);
    // The first row applies reset after the console's seven power-on reads.
    assert_eq!(result["elapsed_cycles"], 27_287);
}
