//! Mapper 329 takes the keyboard of an IBM PC/XT. Each key interrupts.
use lemurs_nes_accelerator::Machine;

/// A program that stores each scan code from $0300 up.
fn listener() -> Vec<u8> {
    // SEI, CLD, LDX #$FF, TXS, LDA #$40, STA $4017, LDA #0, STA $01, CLI, JMP $800F.
    let main = [
        0x78, 0xd8, 0xa2, 0xff, 0x9a, 0xa9, 0x40, 0x8d, 0x17, 0x40, 0xa9, 0, 0x85, 1, 0x58, 0x4c,
        0x0f, 0x80,
    ];
    // PHA, the low half from $5000, the high half from $5001, STA $0300,X, then $5002.
    let interrupt = [
        0x48, 0xad, 0, 0x50, 0x29, 0x0f, 0x85, 0, 0xad, 1, 0x50, 0x0a, 0x0a, 0x0a, 0x0a, 5, 0,
        0xa6, 1, 0x9d, 0, 3, 0xe6, 1, 0xad, 2, 0x50, 0x68, 0x40,
    ];
    let mut prg = vec![0xea; 0x8000];
    prg[..main.len()].copy_from_slice(&main);
    prg[0x100..][..interrupt.len()].copy_from_slice(&interrupt);
    prg[0x7ffa..].copy_from_slice(&[0, 0x80, 0, 0x80, 0, 0x81]);
    let mut image = b"NES\x1a\x02\x01\x90\x48\x01\0\x07\0\0\0\0\0".to_vec();
    image.extend(prg);
    image.resize(image.len() + 0x2000, 0);
    image
}

#[test]
fn a_program_reads_every_key_that_moves() {
    let codes = [0x1e, 0x9e, 0x01, 0x81, 0x39, 0xb9, 0x00, 0xff];
    let [native, event_driven] = [Machine::load, Machine::load_event_driven].map(|load| {
        let mut machine = load(&listener()).unwrap();
        machine.run_frame([0, 0]).unwrap();
        for code in codes {
            machine.type_key(code).unwrap();
            machine.run_frame([0, 0]).unwrap();
        }
        let frame = machine.run_frame([0, 0]).unwrap();
        assert_eq!(frame.ram[1], codes.len() as u8);
        assert_eq!(frame.ram[0x300..][..codes.len()], codes);
        (frame.cycles, frame.pc, frame.registers, frame.ram.to_vec())
    });
    assert_eq!(native, event_driven);
}

#[test]
fn a_cartridge_without_a_socket_says_so() {
    let mut image = listener();
    // NROM has the same windows.
    image[6..9].copy_from_slice(&[0, 8, 0]);
    let error = Machine::load(&image).unwrap().type_key(0x1e).unwrap_err();
    assert_eq!(error, "NROM has no keyboard");
}
