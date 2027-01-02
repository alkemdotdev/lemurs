//! Synthetic cartridges for the Vs. System and the PlayChoice-10.
use crate::{Event, Scenario, Step, asm::Asm, check};
use lemurs_nes_accelerator::{Machine, VideoChip};

/// Where the program leaves what it read. Eight reads of each port, then $2002.
const PORTS: usize = 0x300;
const STATUS: usize = 0x310;

/// Show four name tables in turn while bit 2 of $4016 changes the pattern ROM.
/// `swapped` is for a 2C05, which has $2000 and $2001 the other way around.
fn program(swapped: bool) -> Vec<u8> {
    let (control, mask) = if swapped { (1, 0) } else { (0, 1) };
    let mut a = Asm::boot(0xe000);
    a.label("reset")
        .raw(&[0x78, 0xd8, 0xa2, 0xff, 0x9a])
        .poke(0x4017, 0xc0);
    a.raw(&[0xa9, 0, 0x85, 0, 0x85, 5]);
    a.label("warm1").raw(&[0x2c, 2, 0x20]).rel(0x10, "warm1");
    a.label("warm2").raw(&[0x2c, 2, 0x20]).rel(0x10, "warm2");
    a.poke(0x2006, 0x3f).poke(0x2006, 0).raw(&[0xa2, 0]);
    a.label("color")
        .raw(&[0x8a, 0x18, 0x69, 0x11, 0x8d, 7, 0x20, 0xe8, 0xe0, 32]);
    a.rel(0xd0, "color")
        .poke(0x2006, 0x20)
        .poke(0x2006, 0)
        .raw(&[0xa0, 0]);
    // A name is its table in the high bits and its column in the low ones.
    a.label("page")
        .raw(&[0x98, 0x0a, 0x0a, 0x0a, 0x0a, 0x85, 6, 0xa2, 0]);
    a.label("name")
        .raw(&[0x8a, 0x29, 15, 5, 6, 0x8d, 7, 0x20, 0xe8])
        .rel(0xd0, "name");
    a.raw(&[0xc8, 0xc0, 16]).rel(0xd0, "page");
    a.poke(0x2000 + control, 0x80).poke(0x2000 + mask, 0x0a);
    // A program can sense the flags only through $2002.
    a.label("loop")
        .raw(&[0xad, 2, 0x20, 0x8d, STATUS as u8, 3])
        .abs(0x4c, "loop");
    a.label("nmi")
        .raw(&[0xe6, 0, 0xa5, 0, 0x29, 4, 0x85, 5, 9, 1, 0x8d, 0x16, 0x40]);
    a.raw(&[0x29, 0xfe, 0x8d, 0x16, 0x40, 0xa2, 0]);
    a.label("read")
        .raw(&[0xad, 0x16, 0x40, 0x9d, 0, 3, 0xad, 0x17, 0x40, 0x9d, 8, 3]);
    a.raw(&[0xe8, 0xe0, 8]).rel(0xd0, "read");
    a.poke(0x2005, 0).poke(0x2005, 0);
    a.raw(&[
        0xa5,
        0,
        0x4a,
        0x4a,
        0x4a,
        0x29,
        3,
        9,
        0x80,
        0x8d,
        control as u8,
        0x20,
        0x40,
    ]);
    a.skip_to(0xfffa).word("nmi").word("reset").word("nmi");
    a.link().1
}

/// 32 KiB of program and two pattern ROMs. Byte 13 names the chip.
fn image(console: u8, chip: u8, device: u8) -> Vec<u8> {
    let mut rom = b"NES\x1a".to_vec();
    rom.extend([2, 2, 0x30, 0x68 | console, 0, 0, 5, 0, 0, chip, 0, device]);
    rom.resize(16 + 0x6000, 0xea);
    rom.extend(program(chip >= 8));
    // The second ROM has the patterns of the first with the planes swapped.
    rom.extend((0..8192u32).map(|i| (i * 73 + i / 16 * 31) as u8));
    rom.extend((0..8192u32).map(|i| ((i ^ 8) * 73 + (i ^ 8) / 16 * 31) as u8));
    rom
}

fn machines(rom: &[u8]) -> [Machine; 2] {
    [
        Machine::load(rom).unwrap(),
        Machine::load_event_driven(rom).unwrap(),
    ]
}

/// The eight reads of a port, one bit of a button in each.
fn expected(buttons: u8, lines: u8) -> [u8; 8] {
    std::array::from_fn(|i| lines | buttons >> i & 1)
}

fn play(name: &'static str, rom: Vec<u8>, sticks: [u8; 2], signature: Option<u8>) -> Vec<Vec<u8>> {
    let pads = [0b1010_0101, 0b0110_0001];
    let mut script = vec![
        Step {
            pads,
            events: vec![]
        };
        48
    ];
    script[10].events = vec![Event::Switches(0b1000_0101)];
    script[16].events = vec![Event::Panel([true, false], false)];
    script[20].events = vec![Event::Panel([false, true], true)];
    script[24].events = vec![Event::Panel([false, false], false)];
    let machines = machines(&rom);
    let scenario = Scenario {
        name,
        files: vec![("nes", rom)],
        script,
    };
    let (run, _) = check(&scenario, machines);
    let pictures: Vec<_> = run.into_iter().map(|seen| seen.unwrap()).collect();
    // Switches 1 and 2 are D3 and D4 of $4016, and 3 to 8 are D2 to D7 of $4017.
    for (picture, right, left) in [
        (9, 0, 0),
        (15, 0x08, 0x84),
        (19, 0x28, 0x84),
        (23, 0x4c, 0x84),
        (40, 0x08, 0x84),
    ] {
        let ram = &pictures[picture].ram;
        assert_eq!(
            ram[PORTS..][..8],
            expected(pads[usize::from(sticks[0])], right),
            "{picture}"
        );
        assert_eq!(
            ram[PORTS + 8..][..8],
            expected(pads[usize::from(sticks[1])], left),
            "{picture}"
        );
        if let Some(signature) = signature {
            assert_eq!(ram[STATUS] & signature, signature);
            assert_eq!(ram[STATUS] & 0x1f, signature & 0x1f);
        }
    }
    // The program saw its interrupts, and no picture lost a dot.
    assert!(pictures[20].ram[0] > 10);
    let lengths = pictures[30..40].windows(2).map(|p| {
        let dots = |p: &crate::cart::Seen| {
            3 * p.cycles - u64::from(p.scanline - 240) * 341 - u64::from(p.dot)
        };
        dots(&p[1]) - dots(&p[0])
    });
    assert!(
        lengths.into_iter().all(|n| n == 262 * 341),
        "an RGB chip never skips a dot"
    );
    pictures.into_iter().map(|p| p.colors).collect()
}

#[test]
fn a_vs_program_reads_coins_switches_and_both_sticks() {
    let colors = play("vs-2c04", image(1, 2, 4), [0, 1], None);
    // All four name tables differ, and so do both pattern ROMs.
    let shown: std::collections::BTreeSet<_> = colors[30..46].iter().collect();
    assert!(shown.len() >= 4, "{} different pictures", shown.len());
    let machine = Machine::load(&image(1, 2, 4)).unwrap();
    assert_eq!(machine.video_chip(), VideoChip::Rgb2C04V1);
    assert_eq!(machine.video_chip().rgb(0x12, 0), Some([109, 36, 0]));
}

#[test]
fn a_2c05_swaps_two_registers_and_signs_the_status() {
    play("vs-2c05-2", image(1, 9, 5), [1, 0], Some(0x3d));
    play("vs-2c05-4", image(1, 11, 4), [0, 1], Some(0x1b));
}

#[test]
fn other_consoles_load_or_say_what_is_missing() {
    let chip = |rom: &[u8]| Machine::load(rom).map(|m| m.video_chip());
    let error = |rom: &[u8]| chip(rom).unwrap_err();
    assert_eq!(chip(&image(1, 5, 0)), Ok(VideoChip::Rgb2C04V4));
    assert!(error(&image(1, 0x50, 0)).contains("two consoles"));
    assert!(error(&image(1, 0x10, 0)).contains("protection 1"));
    assert!(error(&image(1, 6, 0)).contains("video chip"));
    assert!(error(&image(3, 11, 0)).contains("no UM6578 console uses mapper 99"));
    // A PlayChoice-10 image may end with the instructions and a PROM.
    let mut rom = image(2, 0, 0);
    rom[14] = 3;
    rom.extend([0; 8192 + 32]);
    assert_eq!(chip(&rom), Ok(VideoChip::Rgb2C03));
    rom[14] = 0;
    assert_eq!(chip(&rom), Ok(VideoChip::Rgb2C03));
    // Old headers name neither the chip nor always the console.
    let mut old = image(0, 0, 0);
    (old[7], old[10]) = (0x60, 0);
    assert_eq!(chip(&old), Ok(VideoChip::Rgb2C03));
    assert_eq!(Machine::load(&old).unwrap().cartridge_ram().len(), 2048);
    let mut machine = Machine::load(&old).unwrap();
    machine.set_video_chip(VideoChip::Rgb2C04V4);
    assert_eq!(machine.video_chip(), VideoChip::Rgb2C04V4);
}
