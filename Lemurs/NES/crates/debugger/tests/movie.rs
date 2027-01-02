use lemurs_nes_accelerator::Machine;
use lemurs_nes_debugger::{MovieInputs, MoviePlayer};
use lemurs_nes_tetanes::Frame;

fn cartridge() -> Vec<u8> {
    let mut rom = vec![0; 40976];
    rom[..6].copy_from_slice(b"NES\x1a\x02\x01");
    let program = [
        0xa9, 1, 0x8d, 0x16, 0x40, 0xa9, 0, 0x8d, 0x16, 0x40, // strobe
        0xad, 0x16, 0x40, 0x29, 1, 0x85, 0, // first A
        0xad, 0x17, 0x40, 0x29, 1, 0x85, 1, // second A
        0x0a, 0x0a, 0x0a, 0x0a, 0x0a, 0x8d, 1, 0x20, // second A controls red emphasis
        0x4c, 0, 0x80,
    ];
    rom[16..16 + program.len()].copy_from_slice(&program);
    rom[16 + 0x7ffc..16 + 0x7ffe].copy_from_slice(&0x8000_u16.to_le_bytes());
    rom
}

fn movie(rows: &str) -> String {
    let (header, _) = include_str!("../../movie/examples/two-pads.fm2")
        .split_once("\n|")
        .unwrap();
    format!("{header}\n{rows}")
}

const RESET: &str = "|1|........|........||\n";
const BOTH: &str = "|0|.......A|.......A||\n";
const SECOND: &str = "|0|........|.......A||\n";

#[test]
fn both_controller_bytes_include_the_idle_row() {
    let bytes = movie(&format!("{RESET}|0|R......A|....TS..||"));
    let log = MovieInputs::new(bytes.as_bytes()).unwrap();
    assert_eq!(log.length(), 2);
    assert_eq!(log.inputs(), [0, 0, 0x81, 0x0c]);
    assert!(log.pad2_connected());
    assert_eq!(log.rom_checksum(), [0; 16]);
}

#[test]
fn the_empty_port_stays_empty_on_power_on() {
    let bytes = movie("|0|........|||\n|0|.......A|||").replace("port1 1", "port1 0");
    let log = MovieInputs::new(bytes.as_bytes()).unwrap();
    assert!(!log.pad2_connected());
    assert_eq!(log.inputs(), [0, 0, 1, 0]);
    let mut player = MoviePlayer::new(&cartridge(), bytes.as_bytes()).unwrap();
    player.seek_to(2).unwrap();
    assert_eq!(&player.ram()[..2], &[1, 0]);
}

#[test]
fn reject_incompatible_or_malformed_movies_before_playing() {
    let good = movie(&format!("{RESET}{SECOND}"));
    for (invalid, why) in [
        (good.replace("palFlag 0", "palFlag 1"), "NTSC"),
        (good.replace("palFlag 0", "NewPPU 1"), "NewPPU"),
        (
            good.replace("palFlag 0", "RAMInitOption 2"),
            "RAMInitOption",
        ),
        (good.replace("palFlag 0", "savestate x"), "savestate"),
        (
            movie("|0||........||\n|0||.......A||").replace("port0 1", "port0 0"),
            "controller 1",
        ),
        (movie(RESET), "rows"),
        (movie(&format!("{BOTH}{SECOND}")), "row 1"),
        (good.replace("|1|", "|2|"), "row 1"),
        (good.replace("|0|", "|1|"), "row 2"),
        (good + "|0|.......A|", "FM2 frame"),
    ] {
        assert!(
            MovieInputs::new(invalid.as_bytes()).is_err_and(|e| e.contains(why)),
            "{why}"
        );
    }
    assert!(MovieInputs::new(&vec![0; 4 * 1024 * 1024 + 1]).is_err());
    let mut long = movie(RESET);
    long.push_str(&SECOND.repeat(99_999));
    assert_eq!(MovieInputs::new(long.as_bytes()).unwrap().length(), 100_000);
    long.push_str(SECOND);
    assert!(MovieInputs::new(long.as_bytes()).is_err_and(|e| e.contains("100000")));
}

#[test]
fn rewind_and_long_seeks_match_cold_scalar_video_ram_and_neutral_tail() {
    let rom = cartridge();
    let data = movie(&format!("{RESET}{}", format!("{BOTH}{SECOND}").repeat(64)));
    let mut player = MoviePlayer::new(&rom, data.as_bytes()).unwrap();
    assert_eq!((player.row(), player.length()), (1, 129));
    let black = player.rgba().unwrap();
    assert!(
        black
            .as_chunks::<4>()
            .0
            .iter()
            .all(|p| *p == [0, 0, 0, 255])
    );
    let mut scalar = Machine::load(&rom).unwrap();
    let mut expected = std::collections::BTreeMap::new();
    let mut picture = Frame::default();
    for row in 2..=131 {
        let pads = if row > 129 {
            [0, 0]
        } else {
            [u8::from(row % 2 == 0), 1]
        };
        let frame = scalar.run_frame(pads).unwrap();
        if [2, 60, 61, 62, 121, 129, 131].contains(&row) {
            picture.render_planes(frame.colors, frame.emphasis).unwrap();
            expected.insert(row, (frame.ram.to_vec(), picture.rgba().to_vec()));
        }
    }
    player.seek_to(131).unwrap();
    assert_eq!(&player.ram()[..2], &[0, 0]);
    assert_eq!(player.length(), 129);
    player.rewind_to(62).unwrap();
    assert_eq!(player.row(), 61);
    for row in [61, 62, 121, 60, 131, 129, 2, 121] {
        player.seek_to(row).unwrap();
        let (ram, pixels) = &expected[&row];
        assert_eq!(player.row(), row);
        assert!(player.ram() == *ram, "RAM on row {row}");
        assert!(player.rgba().unwrap() == *pixels, "picture on row {row}");
    }
    assert_ne!(expected[&129].1[..4], expected[&131].1[..4]);
    assert!(player.seek_to(0).is_err());
    assert!(player.seek_to(129 + 901).is_err());
    player.rewind_to(129 + 900).unwrap();
    assert_eq!(player.row(), 121);
    player.seek_to(1).unwrap();
    assert!(player.rgba().unwrap() == black);
    assert_eq!(player.ram(), Machine::load(&rom).unwrap().ram());
}

#[test]
fn a_failed_step_never_advances_or_reuses_a_damaged_machine() {
    let mut rom = cartridge();
    rom[16] = 2; // CPU jam
    let data = movie(&format!("{RESET}{BOTH}"));
    let mut player = MoviePlayer::new(&rom, data.as_bytes()).unwrap();
    let initial = player.ram();
    for _ in 0..2 {
        assert!(
            player
                .seek_to(2)
                .unwrap_err()
                .contains("FM2 row 2: CPU jam")
        );
        assert_eq!(player.row(), 1);
        assert_eq!(player.ram(), initial);
    }
}

#[test]
fn compare_uses_both_aligned_boundaries_and_stops_at_transient_differences() {
    let rom = cartridge();
    let mut a = MoviePlayer::new(
        &rom,
        movie(&format!("{RESET}{}", SECOND.repeat(150))).as_bytes(),
    )
    .unwrap();
    let rows = format!("{RESET}{}{BOTH}{}", SECOND.repeat(60), SECOND.repeat(100));
    let mut b = MoviePlayer::new(&rom, movie(&rows).as_bytes()).unwrap();
    // Input differs only on B row 62. Align A to the row three frames earlier.
    a.seek_to(57).unwrap();
    b.seek_to(60).unwrap();
    assert_eq!(a.first_ram_diff(&mut b, 58, None).unwrap(), None);
    assert_eq!((a.row(), b.row()), (58, 61));
    assert_eq!(a.first_ram_diff(&mut b, 59, None).unwrap(), Some(59));
    assert_eq!((a.row(), b.row()), (59, 62));
    assert_eq!(a.first_ram_diff(&mut b, 139, Some(0)).unwrap(), Some(59));
    assert_eq!(a.first_ram_diff(&mut b, 139, Some(1)).unwrap(), None);
    assert_eq!((a.row(), b.row()), (139, 142));
    // A whole scan finds the difference even though RAM has rejoined at the end.
    a.seek_to(1).unwrap();
    b.seek_to(1).unwrap();
    assert_eq!(a.first_ram_diff(&mut b, 150, None).unwrap(), Some(62));
    assert_eq!((a.row(), b.row()), (62, 62));
    assert_eq!(&b.ram()[..2], &[1, 1]);
    assert_ne!(a.ram(), b.ram());
    assert_eq!(a.first_ram_diff(&mut b, 62, Some(2047)).unwrap(), None);
}

#[test]
fn invalid_aligned_scans_are_rejected_before_advancing_either_player() {
    let rom = cartridge();
    let rows = movie(&format!("{RESET}{BOTH}"));
    let mut a = MoviePlayer::new(&rom, rows.as_bytes()).unwrap();
    let mut b = MoviePlayer::new(&rom, rows.as_bytes()).unwrap();
    b.seek_to(15).unwrap();
    assert!(a.first_ram_diff(&mut b, 0, None).is_err());
    assert!(a.first_ram_diff(&mut b, 2, Some(2048)).is_err());
    assert!(a.first_ram_diff(&mut b, 903, None).is_err());
    assert!(a.first_ram_diff(&mut b, 902, None).is_err());
    assert_eq!((a.row(), b.row()), (1, 15));
}
