//! Load every file that Lean loaded and say the same about it. See
//! `Accelerator/Loader.lean`. Then load damaged files of all kinds.
use super::super::{Board, Memory, disk, table, vectors::pattern};
use crate::Machine;

const CASES: &[u8] = include_bytes!(concat!(env!("OUT_DIR"), "/loader_vectors.bin"));

/// Reads what Lean wrote.
struct Cases(&'static [u8]);

impl Cases {
    /// Cartridges, then disks.
    fn parts() -> [Self; 2] {
        let mut all = Self(CASES);
        let first = all.sized();
        [Self(first), all]
    }

    fn bytes(&mut self, count: usize) -> &'static [u8] {
        let (bytes, rest) = self.0.split_at(count);
        self.0 = rest;
        bytes
    }

    fn word(&mut self) -> usize {
        u32::from_le_bytes(self.bytes(4).try_into().unwrap()) as usize
    }

    fn sized(&mut self) -> &'static [u8] {
        let count = self.word();
        self.bytes(count)
    }

    fn answer(&mut self) -> &'static str {
        std::str::from_utf8(self.sized()).unwrap()
    }
}

fn mix(sum: u32, n: u32) -> u32 {
    (sum ^ n).wrapping_mul(16_777_619)
}

fn sum(chip: &[u8]) -> u32 {
    chip.iter().fold(2_166_136_261, |s, &b| mix(s, b.into()))
}

/// Every decision of the loader in one line, as `Loader.describe` in Lean.
fn describe(board: &Board) -> String {
    let pins = board.pins();
    let wires = [
        (pins.vertical, "vertical"),
        (pins.four_screen, "four-screen"),
        (pins.battery, "battery"),
        (pins.trainer, "trainer"),
        (pins.arcade, "arcade"),
        (pins.crossed, "crossed"),
    ];
    let chips = [
        (Memory::Prg, "prg"),
        (Memory::Work, "work"),
        (Memory::Chr, "chr"),
        (Memory::ChrRam, "chr-ram"),
        (Memory::Names, "names"),
        (Memory::Inner, "inner"),
        (Memory::Disk, "extra"),
    ];
    let mut words = vec![board.wiring.name.to_owned()];
    words.extend(wires.iter().filter(|w| w.0).map(|w| w.1.to_owned()));
    words.push(format!("video={}", board.video as u8));
    words.push(format!("console={}", board.console as u8));
    for (memory, name) in chips {
        let chip = &board.chips.bytes[memory as usize];
        if !chip.is_empty() {
            words.push(format!("{name}={}:{}", chip.len(), sum(chip)));
        }
    }
    let slots = board.map.cpu.iter().chain(&board.map.ppu);
    let maps = slots.fold(2_166_136_261, |sum, slot| mix(sum, slot.0));
    words.push(format!("maps={maps}"));
    words.join(" ")
}

fn say(answer: Result<String, String>) -> String {
    answer.unwrap_or_else(|e| format!("refused: {e}"))
}

/// The header, then the noise of `pattern`, cut to a size.
fn file(header: &[u8], size: usize) -> Vec<u8> {
    let noise = pattern(size.saturating_sub(16));
    header.iter().copied().chain(noise).take(size).collect()
}

#[test]
fn both_loaders_accept_the_same_files_and_wire_the_same_board() {
    let [mut cases, _] = Cases::parts();
    let (mut loaded, mut refused) = (0, 0);
    while !cases.0.is_empty() {
        let (header, size, lean) = (cases.bytes(16), cases.word(), cases.answer());
        let rust = say(Board::parse(&file(header, size)).map(|board| describe(&board)));
        assert_eq!(rust, lean, "{size} bytes that start with {header:02x?}");
        if lean.starts_with("refused") {
            refused += 1;
        } else {
            loaded += 1;
        }
    }
    assert!(
        loaded > 500 && refused > 500,
        "{loaded} loaded, {refused} refused"
    );
}

/// The head of the drive leaves bytes anywhere on a track, also between blocks.
#[test]
fn both_loaders_read_and_save_the_same_disks() {
    let [_, mut cases] = Cases::parts();
    for case in 0.. {
        if cases.0.is_empty() {
            assert!(case > 20, "{case} disks");
            break;
        }
        let tracks = disk::tracks(cases.sized());
        let marks: Vec<_> = (0..cases.word())
            .map(|_| (cases.word(), cases.bytes(1)[0]))
            .collect();
        let rust = say(tracks.and_then(|mut tracks| {
            let before = sum(&tracks);
            for (at, byte) in marks {
                tracks[at] = byte;
            }
            let saved = disk::image(&tracks)?;
            Ok(format!("tracks={before} saved={}", sum(&saved)))
        }));
        assert_eq!(rust, cases.answer(), "disk {case}");
    }
}

/// The RAM that the largest shift counts ask for, 2 MiB four times, and what boards
/// add on their own.
const MOST_RAM: usize = 9 << 20;

struct Random(u64);

impl Random {
    fn below(&mut self, n: usize) -> usize {
        let seed = self.0.wrapping_mul(6_364_136_223_846_793_005);
        self.0 = seed.wrapping_add(1_442_695_040_888_963_407);
        (self.0 >> 33) as usize % n
    }

    fn byte(&mut self) -> u8 {
        self.below(256) as u8
    }

    fn pick<T: Copy>(&mut self, list: &[T]) -> T {
        list[self.below(list.len())]
    }

    /// A file that starts like a cartridge. Half of the headers name a real board,
    /// small chips in either notation and any RAM.
    fn damaged(&mut self) -> Vec<u8> {
        let mut h = [0; 16].map(|_: u8| self.byte());
        h[..6].copy_from_slice(b"NES\x1a\x01\x01");
        if self.below(2) == 0 {
            let board = &table::BOARDS[self.below(table::BOARDS.len())];
            let [low, high] = board.mapper.to_le_bytes();
            h[6] = h[6] & 15 | low << 4;
            h[7] = low & 0xf0 | self.pick(&[8, 8, 8, 9, 10]);
            h[8] = high | self.pick(board.submappers) << 4;
            h[9] = self.pick(&[0, 0x0f, 0xf0, 0xff]);
            for (at, notation) in [(4, h[9] & 15), (5, h[9] >> 4)] {
                // From 2^10 bytes up, times 1, 3, 5 or 7.
                h[at] = if notation == 15 {
                    40 + self.below(24)
                } else {
                    self.below(4)
                } as u8;
            }
            h[12..].fill(0);
        }
        let size = self.pick(&[16, 24592, 40976, 41488, 65552, 131_600, 262_160]);
        file(&h, size)
    }
}

/// A 16-byte file can ask for 2^66 bytes. It gets none.
#[test]
fn no_file_makes_the_loader_panic_or_take_more_memory_than_it_has() {
    let mut random = Random(1);
    let mut loaded = 0;
    for case in 0..3000 {
        let image = if case % 8 == 0 {
            (0..random.below(40)).map(|_| random.byte()).collect()
        } else {
            random.damaged()
        };
        let Ok(board) = Board::parse(&image) else {
            continue;
        };
        loaded += 1;
        let about = || format!("case {case}, {:02x?}", &image[..16]);
        let size: usize = board.chips.bytes.iter().map(|chip| chip.len()).sum();
        assert!(size <= image.len() + MOST_RAM, "{size} bytes, {}", about());
        // Odd chip sizes reach the windows of both engines. Noise soon jams the CPU.
        let [scalar, event_driven] = [false, true].map(|event_driven| {
            let mut machine = Machine::load_with_ports(&image, event_driven, true).unwrap();
            let picture = machine.run_frame([0, 0]);
            picture.map(|f| (f.cycles, f.pc, sum(f.ram), sum(f.colors)))
        });
        assert_eq!(scalar, event_driven, "{}", about());
    }
    assert!(loaded > 500, "{loaded} files loaded");
}

/// RAM of 128 and 512 bytes once sent the end of a trainer past the chip.
#[test]
fn a_trainer_lands_where_a_program_would_store_it() {
    let trainer: [u8; 512] = std::array::from_fn(|i| (i * 7 / 3) as u8);
    for shifts in 0..=255 {
        let header = [*b"NES\x1a\x01\x01\x04\x08", [0, 0, shifts, 0, 0, 0, 0, 1]].concat();
        let mut image = file(&header, 16 + 512 + 16384 + 8192);
        image[16..528].copy_from_slice(&trainer);
        let board = Board::parse(&image).unwrap();
        let size = board.ram().len();
        let mut expected = vec![0; size];
        for (i, &byte) in trainer.iter().enumerate().filter(|_| size != 0) {
            // Small chips repeat from $6000 up, and the trainer starts at $7000.
            expected[(0x1000 + i) % size] = byte;
        }
        assert_eq!(board.ram(), expected, "{shifts:#04x}");
        if size.is_power_of_two() && size >= 2048 {
            let seen: Vec<u8> = (0x7000..0x7200).map(|a| board.cpu_read(a, 0)).collect();
            assert_eq!(seen, trainer, "{shifts:#04x}");
        }
    }
}

/// No Lean case is this large. The pages of zeros stay untouched.
#[test]
fn a_file_over_the_limit_is_refused() {
    let mut image = vec![0; super::LARGEST + 1];
    image[..8].copy_from_slice(b"NES\x1a\x01\x01\x00\x08");
    let error = Board::parse(&image).err().unwrap();
    assert_eq!(error, "expected at most 268435456 bytes, found 268435457");
}
