//! A cartridge image whose program tests its board from several places. The same
//! code lies in the console's RAM, in work RAM and in every 2 KiB of the program
//! ROM. Its jumps may lead to any copy, so it survives any bank switch.
use super::{BoardInfo, case::rng::Rng};

/// The homes of the code in RAM.
const CONSOLE: u16 = 0x0200;
const WORK: u16 = 0x7200;
/// The sections, by their offset in the code.
const NMI: u16 = 0x400;
const IRQ: u16 = 0x480;
const CODE: usize = 0x500;
/// The start-up code begins every 2 KiB, so it answers at $F800 in any bank.
const BLOCK: usize = 0x800;
/// The code inside a block.
const COPY: u16 = 0x80;
/// Zero page: where the main loop starts again, and a pointer for stores.
const AGAIN: u8 = 0xf0;
const POINTER: u8 = 0xf2;

/// Where a program runs.
#[derive(Clone, Copy, PartialEq)]
enum Home {
    /// Only in the console's RAM.
    Console,
    /// Anywhere. Each jump picks another copy.
    Anywhere,
}

struct Writer<'a> {
    rng: &'a mut Rng,
    marks: &'static [u16],
    home: Home,
    code: Vec<u8>,
    /// Offsets of constants that differ from bank to bank.
    tags: Vec<usize>,
    /// Where this section lies in the code.
    start: u16,
}

impl Writer<'_> {
    fn bytes(&mut self, bytes: &[u8]) {
        self.code.extend(bytes);
    }

    fn absolute(&mut self, opcode: u8, addr: u16) {
        let [low, high] = addr.to_le_bytes();
        self.bytes(&[opcode, low, high]);
    }

    /// LDA #value, STA addr.
    fn store(&mut self, addr: u16, value: u8) {
        self.bytes(&[0xa9, value]);
        self.absolute(0x8d, addr);
    }

    /// Keep A where the next picture shows it.
    fn keep(&mut self) {
        let slot = 0x0780 + self.rng.below(0x70) as u16;
        self.absolute(0x8d, slot);
    }

    /// An address on the cartridge, mostly near one that the board decodes.
    fn address(&mut self) -> u16 {
        if !self.marks.is_empty() && !self.rng.one_in(4) {
            let noise = self.rng.pick(&[0, 0, 0, 1, 2, 3, 4, 8, 0x10, 0x100]);
            return self.rng.pick(self.marks).saturating_add(noise);
        }
        let start = self
            .rng
            .pick(&[0x4020, 0x5000, 0x6000, 0x8000, 0xa000, 0xc000, 0xe000]);
        start + self.rng.below(0x1000) as u16
    }

    /// Go on in another copy of the code if the next instruction is there.
    fn hop(&mut self) {
        let window = 0x8000 + 0x800 * self.rng.pick(&[0, 3, 7, 11, 12, 14, 15, 15]);
        let base = self
            .rng
            .pick(&[CONSOLE, WORK, window + COPY, window + COPY]);
        // LDA there, CMP #NOP, BNE over the jump, JMP there, NOP.
        let there = base + self.start + self.code.len() as u16 + 10;
        self.absolute(0xad, there);
        self.bytes(&[0xc9, 0xea, 0xd0, 3]);
        self.absolute(0x4c, there);
        self.bytes(&[0xea]);
    }

    /// An instruction that begins in one window and ends in the next one. The
    /// start-up code follows, so the program begins again.
    fn cross(&mut self) {
        if self.rng.one_in(2) {
            // Any absolute instruction at the end of the work RAM.
            let opcode = self.rng.pick(&[0x8d, 0xad, 0xee]);
            self.store(0x7fff, opcode);
            self.absolute(0x4c, 0x7fff);
        } else {
            let window = self.rng.below(15) as u16;
            self.absolute(0x4c, 0x87ff + 0x800 * window);
        }
    }

    fn step(&mut self) {
        let (value, other) = (self.rng.byte(), self.rng.byte());
        let addr = self.address();
        match self.rng.below(40) {
            0..12 => self.store(addr, value),
            12 => {
                // Each of these writes twice.
                let opcode = self
                    .rng
                    .pick(&[0xee, 0xce, 0x0e, 0x4e, 0x2e, 0x6e, 0xef, 0xcf]);
                self.absolute(opcode, addr);
            }
            13 => {
                self.bytes(&[0xa2, value]); // LDX
                let opcode = self.rng.pick(&[0x9d, 0x9d, 0xfe, 0xbd]); // STA, INC, LDA
                self.absolute(opcode, addr);
            }
            14..18 => {
                self.absolute(0xad, addr); // LDA
                self.keep();
            }
            18 => self.store(0x2000, value | 0x80),
            19 => self.store(0x2001, value | [0x18, 0x18, 8, 0][usize::from(other & 3)]),
            20 => {
                self.store(0x2005, value);
                self.store(0x2005, other);
            }
            21 | 22 => {
                let target = self.rng.below(0x4000) as u16;
                self.store(0x2006, (target >> 8) as u8);
                self.store(0x2006, target as u8);
                if self.rng.one_in(2) {
                    self.store(0x2007, value);
                    self.store(0x2007, !value);
                } else {
                    self.absolute(0xad, 0x2007);
                    self.absolute(0xad, 0x2007);
                    self.keep();
                }
            }
            23 => self.absolute(0xad, 0x2002),
            24 | 25 => {
                let page = self
                    .rng
                    .pick(&[2, 7, 0x50, 0x60, 0x72, 0x80, 0xa0, 0xc0, 0xff]);
                let page = if other < 64 { (addr >> 8) as u8 } else { page };
                self.store(0x4014, page);
                if self.rng.one_in(2) {
                    // The board may have seen the transfer.
                    self.absolute(0xad, addr);
                    self.keep();
                }
            }
            26 => {
                let irq = if other & 0xc0 == 0 { 0x80 } else { 0 };
                self.store(0x4010, value & 15 | [0x40, 0][usize::from(irq != 0)] | irq);
                self.store(0x4012, other);
                self.store(0x4015, [0x10, 0x1f, 0, 0][usize::from(other & 3)]);
            }
            27 => self.absolute(0xad, 0x4015 + u16::from(other % 3)),
            28 => self.bytes(&[if other < 170 { 0x58 } else { 0x78 }]), // CLI or SEI
            29 => {
                // LDA #low, STA, LDA #high, STA, LDY #n, STA or LDA (pointer),Y.
                let [low, high] = addr.to_le_bytes();
                self.bytes(&[0xa9, low, 0x85, POINTER, 0xa9, high, 0x85, POINTER + 1]);
                self.bytes(&[0xa0, value, if other < 128 { 0x91 } else { 0xb1 }, POINTER]);
            }
            30 => {
                // LDX #n, LDA addr, DEX, BNE: ask again and again.
                self.bytes(&[0xa2, value & 31 | 1]);
                self.absolute(0xad, addr);
                self.bytes(&[0xca, 0xd0, 0xfa]);
                self.keep();
            }
            31 if self.home == Home::Anywhere => {
                self.tags.push(self.code.len() + 1);
                self.bytes(&[0xa9, 0]); // LDA with a byte that names the bank
                self.keep();
            }
            32..36 if self.home == Home::Anywhere => self.hop(),
            36 if self.home == Home::Anywhere && self.rng.one_in(8) => self.cross(),
            // LDX #n, DEX, BNE. Long enough for a counter to run out.
            _ => self.bytes(&[0xa2, value, 0xca, 0xd0, 0xfd]),
        }
    }

    /// Fill up to `length` bytes with steps, then jump or return.
    fn finish(&mut self, length: usize, end: &[u8]) {
        while self.code.len() + 24 < length {
            self.step();
        }
        self.bytes(end);
        self.code.resize(length, 0xea);
    }
}

/// The code and the offsets of its tags.
struct Code {
    bytes: Vec<u8>,
    tags: Vec<usize>,
    /// The offset at which the main loop starts again.
    again: u16,
}

impl Code {
    fn section(
        &mut self,
        rng: &mut Rng,
        board: &BoardInfo,
        home: Home,
        body: impl FnOnce(&mut Writer),
    ) {
        let start = self.bytes.len();
        let mut writer = Writer {
            rng,
            marks: board.marks,
            home,
            code: Vec::new(),
            tags: Vec::new(),
            start: start as u16,
        };
        body(&mut writer);
        self.bytes.extend(writer.code);
        self.tags.extend(writer.tags.iter().map(|at| start + at));
    }

    fn new(rng: &mut Rng, board: &BoardInfo, home: Home) -> Self {
        let mut code = Self {
            bytes: Vec::new(),
            tags: Vec::new(),
            again: 0,
        };
        let mut again = 0;
        code.section(rng, board, home, |w| {
            // Two blanks, then a palette.
            w.bytes(&[0x2c, 2, 0x20, 0x10, 0xfb, 0x2c, 2, 0x20, 0x10, 0xfb]);
            w.store(0x2006, 0x3f);
            w.store(0x2006, 0);
            w.bytes(&[0xa2, 32, 0x8a, 0x8d, 7, 0x20, 0xca, 0xd0, 0xf9]);
            w.store(0x2000, 0x80);
            w.store(0x2001, 0x1e);
            again = w.code.len() as u16;
            w.finish(NMI.into(), &[0x58, 0x6c, AGAIN, 0]);
        });
        code.again = again;
        // Each handler counts and touches the board. Every 16th IRQ masks further
        // ones on the stack, in case nothing silences the board.
        code.section(rng, board, home, |w| {
            w.bytes(&[0x48, 0x8a, 0x48, 0x98, 0x48, 0xe6, 0x10]);
            for _ in 0..3 {
                let (addr, value) = (w.address(), w.rng.byte());
                w.store(addr, value);
            }
            w.finish((IRQ - NMI).into(), &[0x68, 0xa8, 0x68, 0xaa, 0x68, 0x40]);
        });
        code.section(rng, board, home, |w| {
            w.bytes(&[0x48, 0x8a, 0x48, 0xe6, 0x11, 0xad, 0x15, 0x40]);
            // TSX, LDA $0103,X, ORA #4, STA $0103,X every 16th time.
            w.bytes(&[
                0xa5, 0x11, 0x29, 15, 0xd0, 9, 0xba, 0xbd, 3, 1, 9, 4, 0x9d, 3, 1,
            ]);
            for _ in 0..4 {
                let (addr, value) = (w.address(), w.rng.byte());
                w.store(addr, value);
            }
            w.bytes(&[0x68, 0xaa, 0x68, 0x40]);
            w.code.resize(0x80, 0xea);
        });
        assert_eq!(code.bytes.len(), CODE);
        code
    }
}

/// Copy the code to RAM, twice if it runs anywhere, and start it.
fn boot(again: u16, home: Home) -> Vec<u8> {
    let [low, high] = (0xf800 + COPY).to_le_bytes();
    // SEI, CLD, LDX #$FF, TXS, LDA #$40, STA $4017.
    let mut boot = vec![0x78, 0xd8, 0xa2, 0xff, 0x9a, 0xa9, 0x40, 0x8d, 0x17, 0x40];
    let [first, second] = (CONSOLE + again).to_le_bytes();
    boot.extend([
        0xa9,
        first,
        0x85,
        AGAIN,
        0xa9,
        second,
        0x85,
        AGAIN + 1,
        0xa2,
        0,
    ]);
    let top = boot.len() as u8;
    for page in 0..(CODE >> 8) as u8 {
        boot.extend([0xbd, low, high + page]);
        boot.extend([0x9d, 0, (CONSOLE >> 8) as u8 + page]);
        if home == Home::Anywhere {
            boot.extend([0x9d, 0, (WORK >> 8) as u8 + page]);
        }
    }
    // INX, then BNE back to the first copy.
    let back = top.wrapping_sub(boot.len() as u8 + 3);
    boot.extend([0xe8, 0xd0, back, 0x4c, 0, (CONSOLE >> 8) as u8]);
    assert!(boot.len() <= COPY.into());
    boot
}

/// A size in the notation of NES 2.0: bytes 4 or 5, and its half of byte 9.
type Size = (u8, u8);

/// Chips in the usual sizes, or in sizes that leave no address line alone.
fn chips(rng: &mut Rng) -> (Size, Size, u8, u8) {
    let odd = |exponent: u8, multiplier: u8| (exponent << 2 | multiplier, 15);
    let usual = |units| (units, 0);
    if rng.one_in(4) {
        let prg = rng.pick(&[
            odd(11, 0),
            odd(11, 1),
            odd(12, 2),
            odd(13, 3),
            usual(3),
            usual(5),
        ]);
        let chr = rng.pick(&[
            usual(0),
            odd(10, 0),
            odd(10, 1),
            odd(11, 2),
            usual(3),
            usual(7),
        ]);
        let work = rng.pick(&[0, 1, 2, 5, 6, 0x15, 0x67, 0x78]);
        // Without a ROM the patterns need some RAM.
        let ram = rng.pick(&[1, 2, 3, 4, 5, 6, 0x14, 0x56, 0x76]);
        let ram = if chr.0 != 0 && rng.one_in(2) { 0 } else { ram };
        return (prg, chr, work, ram);
    }
    let (prg, chr, work, ram) = rng.pick(&[
        (8u8, 16u8, 7u8, 0u8),
        (16, 32, 7, 0),
        (32, 0, 9, 7),
        (8, 16, 9, 7),
        (2, 1, 0, 0),
        (64, 64, 7, 9),
    ]);
    (usual(prg), usual(chr), work, ram)
}

fn bytes_of((low, high): Size, unit: usize) -> usize {
    if high == 15 {
        (1 << (low >> 2)) * usize::from(2 * (low & 3) + 1)
    } else {
        usize::from(low) * unit
    }
}

pub fn image(rng: &mut Rng, board: &BoardInfo, submapper: u8) -> Vec<u8> {
    let home = rng.pick(&[Home::Console, Home::Anywhere, Home::Anywhere]);
    let code = Code::new(rng, board, home);
    let (prg, chr, work, chr_ram) = chips(rng);
    let flags = (board.mapper as u8 & 15) << 4
        | u8::from(rng.one_in(2))
        | if rng.one_in(8) { 8 } else { 0 };
    let mut image = b"NES\x1a".to_vec();
    image.extend([
        prg.0,
        chr.0,
        flags,
        board.mapper as u8 & 0xf0 | 8,
        (board.mapper >> 8) as u8 | submapper << 4,
        chr.1 << 4 | prg.1,
        work,
        chr_ram,
    ]);
    image.resize(16, 0);
    let start = image.len();
    image.extend(rng.bytes(bytes_of(prg, 0x4000)));
    let boot = boot(code.again, home);
    let handlers = match home {
        Home::Anywhere if rng.one_in(2) => 0xf800 + COPY,
        _ => CONSOLE,
    };
    for block in image[start..].as_chunks_mut::<BLOCK>().0 {
        block[..boot.len()].copy_from_slice(&boot);
        let here = &mut block[COPY.into()..][..CODE];
        let tags: Vec<u8> = code.tags.iter().map(|&at| here[at]).collect();
        here.copy_from_slice(&code.bytes);
        for (&at, tag) in code.tags.iter().zip(tags) {
            here[at] = tag;
        }
        for (i, vector) in [handlers + NMI, 0xf800, handlers + IRQ]
            .into_iter()
            .enumerate()
        {
            let at = BLOCK - 6 + 2 * i;
            block[at..at + 2].copy_from_slice(&vector.to_le_bytes());
        }
    }
    image.extend(rng.bytes(bytes_of(chr, 0x2000)));
    if board.needs_extra_rom {
        // Byte 14 counts these ROMs.
        image[14] = 1;
        image.extend(rng.bytes(0x400));
    }
    image
}
