//! Disks that load, save and change sides.
use crate::{
    Event, Scenario, Step,
    asm::Asm,
    check,
    image::{File, SIDE, disk, file, side},
};
use lemurs_nes_accelerator::{Machine, Options};
use std::collections::BTreeMap;

const JSR: u8 = 0x20;
const JMP: u8 = 0x4c;
const BNE: u8 = 0xd0;
const BPL: u8 = 0x10;

/// A BIOS of our own, written from the register description. It copies every file
/// of side 1 to its address, saves file 0 with all bits flipped, loads the side
/// again and starts the program behind $DFFC.
fn bios() -> (Vec<u8>, BTreeMap<String, u16>) {
    let mut a = Asm::boot(0xe000);
    a.label("reset")
        .raw(&[0x78, 0xd8, 0xa2, 0xff, 0x9a, 0xa9, 0]);
    a.raw(&[0x8d, 0x23, 0x40, 0x8d, 0, 0x20, 0x8d, 1, 0x20, 0xa2, 0]);
    a.label("clear").raw(&[0x95, 0, 0xe8]).rel(BNE, "clear");
    // The sequencer of the sound chip would interrupt too.
    a.poke(0x4017, 0xc0)
        .poke(0x4023, 0x83)
        .poke(0x4025, 0x2e)
        .poke(0x4026, 0xff);
    // What the drive says before its motor turns.
    for (i, port) in [0x30, 0x32, 0x33].into_iter().enumerate() {
        a.raw(&[0xad, port, 0x40, 0x8d, 0x10 + i as u8, 7]);
    }
    a.label("warm1").raw(&[0x2c, 2, 0x20]).rel(BPL, "warm1");
    a.label("warm2").raw(&[0x2c, 2, 0x20]).rel(BPL, "warm2");
    a.abs(JSR, "load").raw(&[0xa5, 0x15, 0x8d, 0, 7]);
    a.abs(JSR, "save");
    a.abs(JSR, "load").raw(&[0xa5, 0x15, 0x8d, 1, 7]);
    a.raw(&[0x6c, 0xfc, 0xdf]);

    // Turn the disk and wait until its start is under the head.
    a.label("start").poke(0x4025, 0x2d);
    a.label("turn")
        .raw(&[0xad, 0x32, 0x40, 0x29, 2])
        .rel(BNE, "turn");
    a.raw(&[0xad, 0x33, 0x40, 0x8d, 0x13, 7, 0x60]);
    // About 5,000 cycles, or a quarter of the usual gap.
    a.label("gap").raw(&[0xa2, 4, 0xa0, 0]);
    a.label("idle")
        .raw(&[0x88])
        .rel(BNE, "idle")
        .raw(&[0xca])
        .rel(BNE, "idle");
    a.raw(&[0x60]);
    a.label("open")
        .abs(JSR, "gap")
        .poke(0x4025, 0x6d)
        .raw(&[0x60]);
    a.label("get").raw(&[0xad, 0x30, 0x40]).rel(BPL, "get");
    a.raw(&[0xad, 0x31, 0x40, 0x60]);
    a.label("put").raw(&[0x48]);
    a.label("full").raw(&[0xad, 0x30, 0x40]).rel(BPL, "full");
    a.raw(&[0x68, 0x8d, 0x24, 0x40, 0x60]);
    // Collect the error flags of every checksum in $15.
    a.label("close")
        .abs(JSR, "get")
        .poke(0x4025, 0x7d)
        .abs(JSR, "get");
    a.raw(&[0xad, 0x30, 0x40, 0x29, 0x50, 5, 0x15, 0x85, 0x15]);
    a.poke(0x4025, 0x2d).raw(&[0x60]);
    a.label("skip")
        .raw(&[0x86, 0x16])
        .abs(JSR, "open")
        .raw(&[0xa6, 0x16]);
    a.label("next")
        .abs(JSR, "get")
        .raw(&[0xca])
        .rel(BNE, "next")
        .abs(JMP, "close");
    // Z tells that a 16-bit count ran out.
    a.label("count")
        .raw(&[0xa5, 0x12, 0xd0, 2, 0xc6, 0x13, 0xc6, 0x12]);
    a.raw(&[0xa5, 0x12, 5, 0x13, 0x60]);

    a.label("load")
        .raw(&[0xa9, 0, 0x85, 0x15])
        .abs(JSR, "start");
    a.abs(JSR, "open").raw(&[0xa2, 0]);
    a.label("info")
        .abs(JSR, "get")
        .raw(&[0x9d, 0, 3, 0xe8, 0xe0, 56])
        .rel(BNE, "info");
    a.abs(JSR, "close")
        .abs(JSR, "open")
        .abs(JSR, "get")
        .abs(JSR, "get");
    a.raw(&[0x85, 0x14]).abs(JSR, "close");
    a.label("file").abs(JSR, "open").raw(&[0xa2, 0]);
    a.label("head")
        .abs(JSR, "get")
        .raw(&[0x9d, 0x40, 3, 0xe8, 0xe0, 16])
        .rel(BNE, "head");
    a.abs(JSR, "close");
    for (from, to) in [(0x4b, 0x10), (0x4c, 0x11), (0x4d, 0x12), (0x4e, 0x13)] {
        a.raw(&[0xad, from, 3, 0x85, to]);
    }
    a.abs(JSR, "open")
        .abs(JSR, "get")
        .raw(&[0xad, 0x4f, 3])
        .rel(BNE, "tiles");
    a.label("bytes")
        .abs(JSR, "get")
        .raw(&[0xa0, 0, 0x91, 0x10, 0xe6, 0x10, 0xd0, 2, 0xe6, 0x11]);
    a.abs(JSR, "count").rel(BNE, "bytes").abs(JMP, "done");
    a.label("tiles")
        .raw(&[0xa5, 0x11, 0x8d, 6, 0x20, 0xa5, 0x10, 0x8d, 6, 0x20]);
    a.label("tile")
        .abs(JSR, "get")
        .raw(&[0x8d, 7, 0x20])
        .abs(JSR, "count")
        .rel(BNE, "tile");
    a.label("done")
        .abs(JSR, "close")
        .raw(&[0xc6, 0x14, 0xf0, 3])
        .abs(JMP, "file");
    a.poke(0x4025, 0x2e).raw(&[0x60]);

    // Pass the header of file 0 and replace the 256 bytes behind it.
    a.label("save").abs(JSR, "start");
    for size in [56, 2, 16] {
        a.raw(&[0xa2, size]).abs(JSR, "skip");
    }
    a.poke(0x4025, 0x29).poke(0x4024, 0);
    (0..4).for_each(|_| _ = a.abs(JSR, "gap"));
    a.poke(0x4025, 0x69);
    a.raw(&[0xa9, 0x80])
        .abs(JSR, "put")
        .raw(&[0xa9, 4])
        .abs(JSR, "put")
        .raw(&[0xa0, 0]);
    a.label("flip")
        .raw(&[0xb9, 0, 0x70, 0x49, 0xff])
        .abs(JSR, "put")
        .raw(&[0xc8])
        .rel(BNE, "flip");
    a.abs(JSR, "put")
        .poke(0x4025, 0x79)
        .abs(JSR, "put")
        .abs(JSR, "put");
    a.poke(0x4025, 0x2e).raw(&[0x60]);

    a.label("nmi").raw(&[0x6c, 0xfa, 0xdf]);
    a.label("irq").raw(&[0x6c, 0xfe, 0xdf]);
    a.skip_to(0xfffa).word("nmi").word("reset").word("irq");
    let (_, rom, labels) = a.link();
    (rom, labels)
}

/// Show a picture under a timer interrupt and change the mirroring. Load the next
/// disk that the player inserts, and then its first block once more by interrupt.
fn program(bios: &BTreeMap<String, u16>) -> (Vec<u8>, BTreeMap<String, u16>) {
    let mut a = Asm::boot(0x6000);
    let call = |a: &mut Asm, name: &str| {
        let [low, high] = bios[name].to_le_bytes();
        a.raw(&[JSR, low, high]);
    };
    // 1,235 cycles between two interrupts.
    a.label("main")
        .poke(0x4020, 0xd2)
        .poke(0x4021, 4)
        .poke(0x4022, 3);
    a.poke(0x2006, 0x3f).poke(0x2006, 0).raw(&[0xa2, 0]);
    a.label("color")
        .raw(&[0x8a, 0x69, 0x11, 0x8d, 7, 0x20, 0xe8, 0xe0, 16])
        .rel(BNE, "color");
    a.poke(0x2006, 0x20).poke(0x2006, 0).raw(&[0xa0, 8]);
    a.label("name")
        .raw(&[0x8a, 0x8d, 7, 0x20, 0xe8])
        .rel(BNE, "name");
    a.raw(&[0x88]).rel(BNE, "name");
    a.poke(0x2005, 0)
        .poke(0x2005, 0)
        .poke(0x2000, 0x80)
        .poke(0x2001, 0x0a)
        .raw(&[0x58]);
    a.label("loop")
        .raw(&[0xa5, 0, 0x4a, 0x29, 8, 9, 0x26, 0x8d, 0x25, 0x40]);
    a.raw(&[0xad, 0x32, 0x40, 0x29, 1, 0xcd, 0x21, 7])
        .rel(0xf0, "loop");
    a.raw(&[0x8d, 0x21, 7, 0xee, 0x22, 7, 0xc9, 0])
        .rel(BNE, "loop");
    call(&mut a, "load");
    a.raw(&[0xa5, 0x15, 0x8d, 2, 7]);
    a.poke(0x4022, 0).raw(&[0xe6, 0x30]);
    call(&mut a, "start");
    call(&mut a, "gap");
    a.poke(0x4025, 0xed);
    a.label("wait")
        .raw(&[0xa5, 0x31, 0xc9, 56])
        .rel(BNE, "wait");
    a.poke(0x4025, 0x2e).poke(0x0704, 0x5a);
    a.label("stop").abs(JMP, "stop");
    a.label("nmi").raw(&[0xe6, 0, 0x40]);
    a.label("irq").raw(&[0x48, 0xa5, 0x30]).rel(BNE, "block");
    a.raw(&[
        0xad, 0x30, 0x40, 0x29, 1, 0x18, 0x65, 1, 0x85, 1, 0x68, 0x40,
    ]);
    a.label("block").raw(&[
        0x8a, 0x48, 0xad, 0x31, 0x40, 0xa6, 0x31, 0x9d, 0, 4, 0xe6, 0x31,
    ]);
    a.raw(&[0x68, 0xaa, 0x68, 0x40]);
    let (_, code, labels) = a.link();
    (code, labels)
}

fn new_file(id: u8, name: &'static str, address: u16, kind: u8, data: Vec<u8>) -> File {
    File {
        id,
        name,
        address,
        kind,
        data,
    }
}

fn machines(bios: &[u8], image: &[u8]) -> [Machine; 2] {
    [false, true].map(|event_driven| {
        let options = Options {
            event_driven,
            ..Options::default()
        };
        Machine::load_disk(bios, image, &options).unwrap()
    })
}

#[test]
fn a_program_loads_saves_and_reads_the_second_side() {
    let (bios, entries) = bios();
    let (code, labels) = program(&entries);
    let data: Vec<u8> = (0..=255u8).map(|i| i.wrapping_mul(7)).collect();
    let vectors = ["nmi", "main", "irq"]
        .map(|name| labels[name].to_le_bytes())
        .concat();
    let tiles = (0..1024u32).map(|i| (i * 73 + i / 16 * 31) as u8).collect();
    let second = side(1, 15, &[new_file(0, "OTHER", 0xa100, 0, vec![0x5a; 300])]);
    let image = disk(&[
        side(
            0,
            15,
            &[
                new_file(0, "DATA", 0x7000, 0, data.clone()),
                new_file(1, "PROGRAM", 0x6000, 0, code),
                new_file(2, "VECTORS", 0xdffa, 0, vectors),
                new_file(3, "TILES", 0, 1, tiles),
            ],
        ),
        second.clone(),
    ]);
    let mut script = vec![Step::default(); 400];
    script[230].events = vec![Event::Side(0)];
    script[240].events = vec![Event::Side(2)];
    let files = vec![("fds", image.clone()), ("bios", bios.clone())];
    let scenario = Scenario {
        name: "disk",
        files,
        script,
    };
    let (run, machine) = check(&scenario, machines(&bios, &image));
    let pictures: Vec<_> = run.iter().map(|seen| seen.as_ref().unwrap()).collect();
    let first = |done: &dyn Fn(&[u8]) -> bool| pictures.iter().position(|seen| done(&seen.ram));
    println!(
        "running after {:?}, finished after {:?}",
        first(&|r| r[0] != 0),
        first(&|r| r[0x704] == 0x5a)
    );
    let last = pictures.last().unwrap();
    // The checksums of every block were good, also after saving.
    assert_eq!(last.ram[0x700..0x705], [0, 0, 0, 0, 0x5a]);
    // $4030, $4032 and $4033 with the motor off, and $4033 while it turns.
    assert_eq!(last.ram[0x710..0x714], [0x08, 0x42, 0x7f, 0xff]);
    assert_eq!(last.ram[0x721..0x723], [0, 2], "the drive was empty once");
    let flipped: Vec<u8> = data.iter().map(|b| !b).collect();
    assert!(last.wram[0x1000..0x1100] == flipped);
    assert!(last.wram[0x4100..0x422c] == [0x5a; 300]);
    assert!(
        last.ram[0x400..0x438] == second[..56],
        "the block that came by interrupt"
    );
    let saved = machine.disk_image().unwrap();
    assert_eq!(file(&saved, 0, 0), flipped);
    assert!((1..4).all(|n| file(&saved, 0, n) == file(&image, 0, n)));
    assert!(saved[16 + SIDE..] == second);
    // 29,780.5 cycles in a picture hold 24 or 25 interrupts.
    let counts = pictures[220].ram[1].wrapping_sub(pictures[210].ram[1]);
    assert_eq!(counts, 241, "interrupts in 10 pictures");
}

/// The last 8 KiB of program ROM in a dump, which may have an iNES header.
fn users_bios() -> Option<Vec<u8>> {
    let dump = std::fs::read(std::env::var_os("FDS_BIOS")?).expect("a readable FDS_BIOS");
    let end = if dump.starts_with(b"NES\x1a") {
        16 + 16384 * usize::from(dump[4])
    } else {
        dump.len()
    };
    Some(dump[end - 8192..end].to_vec())
}

/// Load, save, load again and append through the entry points of the real BIOS, then ask
/// for the other side. Its error numbers go to $0700, $0702, $0703, $0705 and $0707.
/// https://www.nesdev.org/wiki/FDS_BIOS#Disk_access_routines
fn bios_caller() -> Vec<u8> {
    let mut a = Asm::boot(0x6000);
    // No interrupt from the picture processor during a transfer.
    a.raw(&[0xa9, 0, 0x85, 0xff, 0x8d, 0, 0x20]);
    let call = |a: &mut Asm, entry: u16, id: &str, list: &str, result: u8| {
        let [low, high] = entry.to_le_bytes();
        // Both pointers follow the call.
        a.raw(&[JSR, low, high]).word(id).word(list);
        a.raw(&[0x8d, result, 7]);
    };
    call(&mut a, 0xe1f8, "side a", "level", 0);
    a.raw(&[0x8c, 1, 7, 0xa9, 5]);
    call(&mut a, 0xe239, "side a", "save", 2);
    call(&mut a, 0xe1f8, "side a", "saved", 3);
    call(&mut a, 0xe237, "side a", "append", 7);
    a.poke(0x0704, 1);
    a.label("full")
        .raw(&[0xad, 0x32, 0x40, 0x4a])
        .rel(0x90, "full");
    a.label("empty")
        .raw(&[0xad, 0x32, 0x40, 0x4a])
        .rel(0xb0, "empty");
    call(&mut a, 0xe1f8, "side b", "other", 5);
    a.poke(0x0706, 0xa5);
    a.label("stop").abs(JMP, "stop");
    for (name, number) in [("side a", 0), ("side b", 1)] {
        a.label(name).raw(b"\xffLMR ").raw(&[0, number, 0, 0, 0]);
    }
    a.label("level").raw(&[0x20, 0xff]);
    a.label("saved").raw(&[0x30, 0xff]);
    a.label("other").raw(&[0x40, 0xff]);
    // Save 16 bytes of the level in the place of file 5. They load to $7800.
    a.label("save")
        .raw(b"\x30SAVEDATA")
        .raw(&[0, 0x78, 16, 0, 0, 0, 0x70, 0]);
    // Add a file with the next 40 bytes of the level.
    a.label("append").raw(b"\x31APPENDED");
    a.raw(&[0, 0x7a, 40, 0, 0, 0x10, 0x70, 0]);
    a.link().1
}

#[test]
fn the_users_bios_loads_saves_and_changes_sides() {
    let Some(bios) = users_bios() else {
        eprintln!("skipped: set FDS_BIOS to a dump of your own");
        return;
    };
    let level: Vec<u8> = (0..1000u32).map(|i| (i * 7 + i / 256) as u8).collect();
    let image = disk(&[
        side(
            0,
            15,
            &[
                // The BIOS wants to see its own license text on the screen.
                new_file(
                    0,
                    "KYODAKU-",
                    0x2800,
                    2,
                    bios[0x0d37..0x0d37 + 224].to_vec(),
                ),
                new_file(1, "PROGRAM", 0x6000, 0, bios_caller()),
                new_file(2, "VECTORS", 0xdff6, 0, [[0x00, 0x60]; 5].concat()),
                new_file(
                    3,
                    "TILES",
                    0x0000,
                    1,
                    (0..4096u32).map(|i| (i * 5) as u8).collect(),
                ),
                new_file(0x20, "LEVEL", 0x7000, 0, level.clone()),
                new_file(0x30, "SAVEDATA", 0x7800, 0, vec![0; 16]),
            ],
        ),
        side(
            1,
            15,
            &[new_file(0x40, "OTHER", 0x7900, 0, vec![0x5a; 300])],
        ),
    ]);
    let mut script = vec![Step::default(); 1500];
    script[1300].events = vec![Event::Side(0)];
    script[1320].events = vec![Event::Side(2)];
    let scenario = Scenario {
        name: "users-bios",
        files: vec![],
        script,
    };
    // Lean would need the BIOS as a file, so it does not take part.
    let (run, machine) = crate::check_engines(&scenario, machines(&bios, &image));
    let last = run.last().unwrap().as_ref().unwrap();
    // Picture of the swap, then the results.
    let asked = run
        .iter()
        .position(|seen| seen.as_ref().unwrap().ram[0x704] == 1);
    println!("the program asks for side 2 after {asked:?} pictures");
    assert_eq!(last.ram[0x700..0x708], [0, 1, 0, 0, 1, 0, 0xa5, 0]);
    assert!(last.wram[0x1000..0x13e8] == level[..]);
    assert!(last.wram[0x1800..0x1810] == level[..16]);
    assert!(last.wram[0x1900..][..300] == [0x5a; 300]);
    let saved = machine.disk_image().unwrap();
    assert_eq!(file(&saved, 0, 5), level[..16]);
    assert_eq!(file(&saved, 0, 6), level[16..56]);
    assert_eq!(saved[16 + 57], 7, "files on side 1");
    assert!((0..5).all(|n| file(&saved, 0, n) == file(&image, 0, n)));
}

/// Mapper 413 keeps recorded sound in an extra ROM, where a drive has its disk.
#[test]
fn a_cartridge_with_an_extra_rom_has_no_disk() {
    let mut rom = b"NES\x1a\x02\x01\xd0\x98\x01\0\0\0\0\0\x01\0".to_vec();
    // As many bytes as the tracks of two sides.
    rom.resize(16 + 32768 + 8192 + 2 * 0x13000, 0x80);
    let mut machine = Machine::load(&rom).unwrap();
    assert_eq!(machine.disk_sides(), 0);
    for side in 0..2 {
        let error = machine.insert_side(side).unwrap_err();
        assert!(error.ends_with("has no disk drive"), "{error}");
    }
    let error = machine.disk_image().unwrap_err();
    assert!(error.ends_with("has no disk drive"), "{error}");
}

#[test]
fn a_side_that_the_disk_lacks_is_an_error() {
    let image = disk(&[side(0, 15, &[])]);
    let mut machine = Machine::load_disk(&[0; 8192], &image, &Options::default()).unwrap();
    assert_eq!(machine.disk_sides(), 1);
    machine.insert_side(0).unwrap();
    assert_eq!(
        machine.insert_side(2).unwrap_err(),
        "expected a side from 0 to 1, found 2"
    );
    assert!(machine.disk_image().unwrap() == image);
    assert_eq!(
        Machine::load_disk(&[0; 8191], &image, &Options::default())
            .err()
            .unwrap(),
        "expected 8192 bytes of Disk System BIOS, found 8191 bytes"
    );
}
