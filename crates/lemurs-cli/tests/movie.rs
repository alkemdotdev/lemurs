use std::process::{Command, Output};
use tempfile::TempDir;

const DEMO: &[u8] = include_bytes!("../../../Lemurs/NES/crates/movie/examples/two-pads.fm2");

fn movie(dir: &TempDir, args: &[&str]) -> Output {
    Command::new(env!("CARGO_BIN_EXE_lemurs"))
        .current_dir(dir.path())
        .arg("movie")
        .args(args)
        .output()
        .unwrap()
}

#[test]
fn inspect_only_prints_requested_data_and_fails_out_of_bounds() {
    let dir = TempDir::new().unwrap();
    std::fs::write(dir.path().join("private.FM2"), DEMO).unwrap();
    let output = movie(&dir, &["inspect", "private.FM2"]);
    let text = String::from_utf8(output.stdout).unwrap();
    assert!(output.status.success());
    assert!(
        text.contains("NTSC | 3 frames") && !text.contains("Example") && !text.contains("0x81")
    );
    let output = movie(
        &dir,
        &["inspect", "private.FM2", "--frame", "0", "--authors"],
    );
    let text = String::from_utf8(output.stdout).unwrap();
    assert!(output.status.success());
    assert!(text.contains("Example") && text.contains("Frame 0 | commands 0 | P1 0x81 | P2 0x0c"));
    for file in ["private.FM2", "private.unknown", "not-here.fm2"] {
        let output = movie(&dir, &["inspect", file, "--frame", "3"]);
        assert!(!output.status.success());
        assert!(output.stdout.is_empty());
        assert!(!String::from_utf8(output.stderr).unwrap().contains(file));
    }
}

#[test]
fn convert_across_formats_and_refuse_overwrites() {
    let dir = TempDir::new().unwrap();
    std::fs::write(dir.path().join("demo.fm2"), DEMO).unwrap();
    for (src, dst) in [
        ("demo.fm2", "edit.json"),
        ("edit.json", "old.fcm"),
        ("old.fcm", "new.fm2"),
        ("new.fm2", "two.bk2"),
        ("two.bk2", "two.json"),
    ] {
        let output = movie(&dir, &["convert", src, dst]);
        assert!(output.status.success(), "{output:?}");
        assert!(
            String::from_utf8(output.stdout)
                .unwrap()
                .contains("Verified 3 frames")
        );
        if dst == "old.fcm" {
            assert!(
                String::from_utf8(output.stderr)
                    .unwrap()
                    .contains("Metadata changed")
            );
        }
        let output = movie(&dir, &["inspect", dst, "--frame", "0", "--authors"]);
        let text = String::from_utf8(output.stdout).unwrap();
        assert!(
            text.contains("Example") && text.contains("0x81 | P2 0x0c"),
            "{text}"
        );
    }
    for (src, dst) in [
        ("demo.fm2", "demo.fm2"),
        ("two.json", "failed.fm2"),
        ("demo.fm2", "failed.txt"),
    ] {
        let output = movie(&dir, &["convert", src, dst]);
        assert!(!output.status.success(), "{output:?}");
        assert!(output.stdout.is_empty());
    }
    assert_eq!(std::fs::read(dir.path().join("demo.fm2")).unwrap(), DEMO);
    assert!(!dir.path().join("failed.fm2").exists());
    assert!(!dir.path().join("failed.txt").exists());
}

#[test]
fn converting_fcm_warns_even_when_the_decoded_headers_match() {
    let dir = TempDir::new().unwrap();
    let input = lemurs_nes_movie::fm2::decode(DEMO).unwrap();
    let mut bytes = lemurs_nes_movie::fcm::encode(&input).unwrap();
    // Simulate a reset start with four bytes of state before the log.
    bytes[8] = 2;
    let log = u32::from_le_bytes(bytes[28..32].try_into().unwrap());
    bytes[28..32].copy_from_slice(&(log + 4).to_le_bytes());
    bytes.splice(log as usize..log as usize, *b"test");
    std::fs::write(dir.path().join("original.fcm"), bytes).unwrap();
    for dst in ["round.fcm", "edit.json"] {
        let output = movie(&dir, &["convert", "original.fcm", dst]);
        assert!(output.status.success(), "{output:?}");
        let warning = String::from_utf8(output.stderr).unwrap();
        assert!(
            warning.contains("embedded state") && warning.contains("sync flags"),
            "{warning}"
        );
    }
    let original = lemurs_nes_movie::read(&dir.path().join("original.fcm")).unwrap();
    let round = lemurs_nes_movie::read(&dir.path().join("round.fcm")).unwrap();
    assert_eq!(original, round);
}
