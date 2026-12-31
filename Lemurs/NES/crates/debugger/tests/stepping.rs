use lemurs_nes_debugger::Core;
use lemurs_nes_tetanes::Nes;

fn cartridge() -> Vec<u8> {
    let mut rom = vec![0; 16 + 16384 + 8192];
    rom[..6].copy_from_slice(b"NES\x1a\x01\x01");
    let program = [
        0xa9, 1, 0x8d, 0x16, 0x40, 0xa9, 0, 0x8d, 0x16, 0x40, // strobe
        0xad, 0x16, 0x40, 0x29, 1, 0x85, 0, // read A on port one
        0xad, 0x17, 0x40, 0x29, 1, 0x85, 1, // read A on port two
        0xa9, 0x3f, 0x8d, 6, 0x20, 0xa9, 0, 0x8d, 6, 0x20, // point at $3F00
        0xa9, 0x16, 0x8d, 7, 0x20, // change the backdrop
        0x4c, 0, 0x80, // repeat
    ];
    rom[16..16 + program.len()].copy_from_slice(&program);
    rom[16 + 0x3ffc..16 + 0x3ffe].copy_from_slice(&0x8000_u16.to_le_bytes());
    rom
}

#[test]
fn inspection_and_resuming_match_uninterrupted_play() {
    let rom = cartridge();
    let mut direct = Core::new(&rom).unwrap();
    let mut split = direct.checkpoint();
    assert_eq!(split.frame(1, 0, 0x8002, -1), Ok(1));
    assert_eq!(split.registers().pc, 0x8002);
    assert_eq!(split.registers().a, 1);
    assert!(split.disassembly()[0].starts_with("$8002 $8D"));
    let early = split.rgba();
    assert_eq!(split.frame(1, 0, -1, 0), Ok(2));
    assert_eq!(split.peek(0), 1);
    assert_eq!(split.registers().frame, 0);
    let mut stepped = split.checkpoint();
    for _ in 0..15000 {
        stepped.instruction(1, 0).unwrap();
        if stepped.registers().frame == 1 {
            break;
        }
    }
    assert_eq!(direct.frame(1, 0, -1, -1), Ok(0));
    assert_eq!(split.frame(1, 0, -1, 0), Ok(0)); // same-value writes
    assert!(early != direct.rgba());
    for core in [split, stepped] {
        assert_eq!(core.registers(), direct.registers());
        assert_eq!(core.ram(), direct.ram());
        assert!(core.rgba() == direct.rgba());
    }
}

#[test]
fn both_controller_ports_and_the_native_replay_agree() {
    let rom = cartridge();
    let mut native = Nes::new(&rom).unwrap();
    let mut debug = Core::new(&rom).unwrap();
    for pad in [0, 1, 0x80, 0] {
        native.step(pad).unwrap();
        assert_eq!(debug.frame(pad, 0, -1, -1), Ok(0));
        assert_eq!(debug.ram(), native.wram());
        assert!(debug.rgba() == native.frame_buffer());
    }
    let mut other = debug.checkpoint();
    other.frame(0, 1, -1, -1).unwrap();
    assert_eq!(&other.ram()[..2], &[0, 1]);
    assert_eq!(&debug.ram()[..2], &[0, 0]);
    assert!(
        other
            .rgba()
            .as_chunks::<4>()
            .0
            .iter()
            .all(|pixel| pixel[3] == 255)
    );
}

#[test]
fn reject_invalid_breakpoints_before_stepping_and_truncated_or_oversized_images() {
    let mut rom = cartridge();
    let mut core = Core::new(&rom).unwrap();
    let start = core.registers();
    for (pc, watch) in [(-2, 0), (65536, -1), (-1, 2048), (-1, -2)] {
        assert!(core.frame(0, 0, pc, watch).is_err());
    }
    assert_eq!(core.registers(), start);
    assert!(Core::new(&rom[..rom.len() - 1]).is_err());
    assert!(Core::new(b"invalid").is_err());
    rom[7] = 8; // NES 2.0 high bank counts
    rom[9] = 3;
    assert!(Core::new(&rom).is_err_and(|e| e.contains("8 MiB")));
}
