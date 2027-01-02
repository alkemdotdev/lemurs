//! Synthetic cartridges and the one comparison every scenario uses.
use crate::asm::Asm;
use lemurs_nes_accelerator::{Changes, Frame, Machine, Output};
use std::collections::BTreeMap;

#[path = "../../examples/engine-fuzz/reader.rs"]
mod reader;
use reader::Reader;

/// Handlers append to page 4. Straight-line code logs to page 3.
pub const NMI_COUNT: u8 = 0x00;
pub const IRQ_COUNT: u8 = 0x01;
pub const TRACE: u8 = 0x02;

/// An NMI takes this many cycles from its entry through RTI.
pub const NMI_CYCLES: u64 = 108;

/// A bare RTI behind both handlers.
const RTI: u16 = 0xf100;

#[derive(Clone, Copy, PartialEq)]
pub enum Board {
    /// 32 KiB PRG ROM, 8 KiB CHR ROM and 8 KiB of work RAM at $6000.
    Nrom256,
    /// The same ROMs without a chip at $6000, declared by NES 2.0.
    NoWorkRam,
    /// 16 KiB PRG ROM mirrored at $8000 and $C000, with CHR RAM.
    ChrRam,
    /// The ROMs of `Nrom256` on an MMC3, whose banks start in order.
    Mmc3,
}

pub struct Cart {
    pub board: Board,
    prg: Vec<u8>,
    pub chr: Vec<u8>,
}

/// Bytes without a short period, so a wrong address shows.
fn noise(len: u32) -> Vec<u8> {
    let byte = |i: u32| (i.wrapping_mul(0x9e37_79b1) >> 24) as u8;
    (0..len).map(byte).collect()
}

impl Cart {
    /// All 512 tiles differ and most of their pixels are opaque.
    pub fn new() -> Self {
        let mut cart = Self {
            board: Board::Nrom256,
            prg: vec![0xea; 32768],
            chr: noise(8192),
        };
        cart.write(0xc000, &noise(4096)); // samples
        cart.handlers();
        cart
    }

    pub fn write(&mut self, addr: u16, bytes: &[u8]) {
        let at = usize::from(addr - 0x8000);
        self.prg[at..at + bytes.len()].copy_from_slice(bytes);
    }

    pub fn place(&mut self, asm: Asm) -> BTreeMap<String, u16> {
        let (org, bytes, labels) = asm.link();
        self.write(org, &bytes);
        labels
    }

    pub fn vectors(&mut self, nmi: u16, reset: u16, irq: u16) {
        for (at, v) in [(0xfffa, nmi), (0xfffc, reset), (0xfffe, irq)] {
            self.write(at, &v.to_le_bytes());
        }
    }

    /// Both handlers log a mark, the stacked status, the return address and X,
    /// then count themselves. IRQ also logs $4015, which acknowledges the frame
    /// counter, and silences the DMC interrupt through $4010.
    fn handlers(&mut self) {
        let mut a = Asm::boot(0xf000);
        for (name, mark, count) in [("nmi", 0x4eu8, NMI_COUNT), ("irq", 0x49, IRQ_COUNT)] {
            a.label(name);
            // PHA, TXA, PHA, TYA, PHA, TSX, LDY trace.
            a.raw(&[0x48, 0x8a, 0x48, 0x98, 0x48, 0xba, 0xa4, TRACE]);
            a.raw(&[0xa9, mark, 0x99, 0, 4, 0xc8]);
            for offset in [4u8, 5, 6, 2] {
                // LDA $0100+offset,X, STA $0400,Y, INY.
                a.raw(&[0xbd, offset, 1, 0x99, 0, 4, 0xc8]);
            }
            if name == "irq" {
                a.raw(&[0xad, 0x15, 0x40, 0x99, 0, 4, 0xc8]);
                a.raw(&[0xa9, 0x0f, 0x8d, 0x10, 0x40]);
            }
            a.raw(&[0x84, TRACE, 0xe6, count]);
            a.raw(&[0x68, 0xa8, 0x68, 0xaa, 0x68, 0x40]);
        }
        let labels = self.place(a);
        self.write(RTI, &[0x40]);
        self.vectors(labels["nmi"], 0x8000, labels["irq"]);
    }

    /// Point IRQ and BRK at a bare RTI, for scenarios that only study timing.
    pub fn quiet_irq(&mut self) {
        self.write(0xfffe, &RTI.to_le_bytes());
    }

    pub fn rom(&self) -> Vec<u8> {
        let mut rom = vec![0u8; 16];
        rom[..4].copy_from_slice(b"NES\x1a");
        rom[6] = 1; // vertical mirroring
        match self.board {
            Board::Nrom256 => (rom[4], rom[5]) = (2, 1),
            Board::NoWorkRam => (rom[4], rom[5], rom[7]) = (2, 1, 8),
            Board::ChrRam => rom[4] = 1,
            Board::Mmc3 => (rom[4], rom[5], rom[6]) = (2, 1, 0x41),
        }
        if self.board == Board::ChrRam {
            // The upper half holds the vectors and handlers. Boot code goes there too.
            rom.extend_from_slice(&self.prg[16384..]);
        } else {
            rom.extend_from_slice(&self.prg);
            rom.extend_from_slice(&self.chr);
        }
        rom
    }
}

#[derive(Clone, Copy)]
pub struct Picture {
    pub pads: [u8; 2],
    pub reset: bool,
    pub output: Output,
}

pub struct Scenario {
    pub name: String,
    pub rom: Vec<u8>,
    pub script: Vec<Picture>,
}

impl Scenario {
    pub fn new(name: impl Into<String>, cart: &Cart, pictures: usize) -> Self {
        let picture = Picture {
            pads: [0x41, 0x82],
            reset: false,
            output: Output::Full,
        };
        Self {
            name: name.into(),
            rom: cart.rom(),
            script: vec![picture; pictures],
        }
    }
}

/// Everything a caller can see after one picture.
#[derive(Clone, PartialEq)]
pub struct Seen {
    pub cycles: u64,
    pub scanline: u16,
    pub dot: u16,
    pub pc: u16,
    pub registers: [u8; 5],
    pub ram: Vec<u8>,
    pub wram: Vec<u8>,
    pub colors: Vec<u8>,
    pub emphasis: Vec<u8>,
    pub audio: Vec<i16>,
}

pub fn digest(bytes: &[u8]) -> u64 {
    bytes.iter().fold(0xcbf29ce484222325, |h, &b| {
        (h ^ u64::from(b)).wrapping_mul(0x100000001b3)
    })
}

impl Seen {
    /// The same line as Lemurs/NES/Litmus.lean prints for the reference.
    pub fn line(&self, name: &str, n: usize) -> String {
        let [a, x, y, sp, p] = self.registers;
        format!(
            "{name} {n} {} {} {} {} {a} {x} {y} {sp} {p} {} {} {} {} {}/{}",
            self.cycles,
            self.scanline,
            self.dot,
            self.pc,
            digest(&self.ram),
            digest(&self.wram),
            digest(&self.colors),
            digest(&self.emphasis),
            self.ram[0],
            self.ram[1]
        )
    }

    /// Name the first difference and what each engine shows there.
    fn difference(&self, event_driven: &Self) -> Option<String> {
        let (a, b) = (self, event_driven);
        let field = |names: &'static [&str]| |i: usize| names[i].to_string();
        let byte = |name: &'static str| move |i| format!("{name} byte ${i:04X}");
        let pixel =
            |name: &'static str| move |i| format!("{name} at x {}, row {}", i % 256, i / 256);
        let sample = |i| format!("sample {i}");
        let hex = |v: &u8| format!("${v:02X}");
        let clock = |s: &Self| [s.cycles, s.scanline.into(), s.dot.into()];
        let clocks = field(&["CPU cycles", "scanline", "dot"]);
        let registers = field(&["A", "X", "Y", "SP", "P"]);
        first(&clock(a), &clock(b), clocks, u64::to_string)
            .or_else(|| first(&a.ram, &b.ram, byte("RAM"), hex))
            .or_else(|| first(&[a.pc], &[b.pc], field(&["PC"]), |v| format!("${v:04X}")))
            .or_else(|| first(&a.registers, &b.registers, registers, hex))
            .or_else(|| first(&a.wram, &b.wram, byte("work RAM"), hex))
            .or_else(|| first(&a.colors, &b.colors, pixel("color"), hex))
            .or_else(|| first(&a.emphasis, &b.emphasis, pixel("emphasis"), hex))
            .or_else(|| first(&a.audio, &b.audio, sample, i16::to_string))
    }
}

/// Both values at the first position that differs or that only one engine has.
fn first<T: PartialEq>(
    scalar: &[T],
    event_driven: &[T],
    place: impl Fn(usize) -> String,
    show: impl Fn(&T) -> String,
) -> Option<String> {
    if scalar == event_driven {
        return None;
    }
    let i = (0usize..).find(|&i| scalar.get(i) != event_driven.get(i))?;
    let value = |side: &[T]| side.get(i).map_or("nothing".into(), &show);
    let (a, b) = (value(scalar), value(event_driven));
    Some(format!("{}: scalar {a}, event-driven {b}", place(i)))
}

pub type Run = Vec<Result<Seen, String>>;

/// A caller that takes every picture of a machine, most of them with a report of
/// what is new. A reader of the reports has to end up with the same planes.
#[derive(Default)]
pub struct Viewer {
    pictures: usize,
    reader: Reader,
}

impl Viewer {
    /// Ask for a report with three of four whole pictures.
    pub fn output(&self, output: Output) -> Output {
        match output {
            Output::Full if self.pictures % 4 != 3 => Output::Changes,
            other => other,
        }
    }

    /// What a caller can see after a picture, besides the cartridge RAM.
    pub fn see(&mut self, frame: &Frame) -> Seen {
        self.pictures += 1;
        let Changes {
            last,
            picture,
            rows,
        } = frame.changes;
        let planes = [frame.colors, frame.emphasis];
        assert_eq!(self.reader.follow(planes, [last, picture], rows), None);
        Seen {
            cycles: frame.cycles,
            scanline: frame.scanline,
            dot: frame.dot,
            pc: frame.pc,
            registers: frame.registers,
            ram: frame.ram.to_vec(),
            wram: vec![],
            colors: frame.colors.to_vec(),
            emphasis: frame.emphasis.to_vec(),
            audio: frame.audio.to_vec(),
        }
    }

    /// Play one picture.
    pub fn picture(&mut self, m: &mut Machine, p: &Picture) -> Result<Seen, String> {
        if p.reset {
            m.soft_reset();
        }
        let output = self.output(p.output);
        let mut seen = self.see(&m.advance(p.pads, output)?);
        seen.wram = m.cartridge_ram().to_vec();
        Ok(seen)
    }
}

/// Play the whole script. Keep going after an error, as a caller could.
pub fn play(mut m: Machine, script: &[Picture]) -> Run {
    let mut viewer = Viewer::default();
    (script.iter()).map(|p| viewer.picture(&mut m, p)).collect()
}

pub fn same(name: &str, expected: &Run, actual: &Run) -> Result<(), String> {
    for (n, (e, a)) in expected.iter().zip(actual).enumerate() {
        let why = match (e, a) {
            (Ok(e), Ok(a)) => e.difference(a),
            (Err(e), Err(a)) => {
                (e != a).then(|| format!("error: scalar {e:?}, event-driven {a:?}"))
            }
            (Ok(_), Err(a)) => Some(format!("error: scalar none, event-driven {a:?}")),
            (Err(e), Ok(_)) => Some(format!("error: scalar {e:?}, event-driven none")),
        };
        if let Some(why) = why {
            return Err(format!("{name}, picture {}, {why}", n + 1));
        }
    }
    Ok(())
}
