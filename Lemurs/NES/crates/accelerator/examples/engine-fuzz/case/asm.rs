//! A small 2A03 assembler. The generator, the reducer and the printed listing
//! share one opcode table.
use std::{collections::HashMap, fmt::Write};

/// Three letters and an addressing mode per opcode, in order from $00.
/// Lowercase marks an undocumented instruction.
const OPCODES: &str = "\
BRK- ORA( kil- slo( nopz ORAz ASLz sloz PHP- ORA# ASL- anc# nopa ORAa ASLa sloa \
BPLr ORA) kil- slo) nopx ORAx ASLx slox CLC- ORAY nop- sloY nopX ORAX ASLX sloX \
JSRa AND( kil- rla( BITz ANDz ROLz rlaz PLP- AND# ROL- anc# BITa ANDa ROLa rlaa \
BMIr AND) kil- rla) nopx ANDx ROLx rlax SEC- ANDY nop- rlaY nopX ANDX ROLX rlaX \
RTI- EOR( kil- sre( nopz EORz LSRz srez PHA- EOR# LSR- alr# JMPa EORa LSRa srea \
BVCr EOR) kil- sre) nopx EORx LSRx srex CLI- EORY nop- sreY nopX EORX LSRX sreX \
RTS- ADC( kil- rra( nopz ADCz RORz rraz PLA- ADC# ROR- arr# JMPi ADCa RORa rraa \
BVSr ADC) kil- rra) nopx ADCx RORx rrax SEI- ADCY nop- rraY nopX ADCX RORX rraX \
nop# STA( nop# sax( STYz STAz STXz saxz DEY- nop# TXA- ane# STYa STAa STXa saxa \
BCCr STA) kil- ahx) STYx STAx STXy saxy TYA- STAY TXS- tasY shyX STAX shxY ahxY \
LDY# LDA( LDX# lax( LDYz LDAz LDXz laxz TAY- LDA# TAX- lxa# LDYa LDAa LDXa laxa \
BCSr LDA) kil- lax) LDYx LDAx LDXy laxy CLV- LDAY TSX- lasY LDYX LDAX LDXY laxY \
CPY# CMP( nop# dcp( CPYz CMPz DECz dcpz INY- CMP# DEX- axs# CPYa CMPa DECa dcpa \
BNEr CMP) kil- dcp) nopx CMPx DECx dcpx CLD- CMPY nop- dcpY nopX CMPX DECX dcpX \
CPX# SBC( nop# isc( CPXz SBCz INCz iscz INX- SBC# NOP- sbc# CPXa SBCa INCa isca \
BEQr SBC) kil- isc) nopx SBCx INCx iscx SED- SBCY nop- iscY nopX SBCX INCX iscX ";

/// Cycles per opcode.
const CYCLES: &[u8; 256] = b"\
7628335532224466252844662427447766283355422244662528446624274477\
6628335532223466252844662427447766283355422254662528446624274477\
2626333322224444262644442525555526263333222244442525444424244444\
2628335522224466252844662427447726283355222244662528446624274477";

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Mode {
    Implied,
    Immediate,
    Zero,
    ZeroX,
    ZeroY,
    Absolute,
    AbsoluteX,
    AbsoluteY,
    Indirect,
    IndirectX,
    IndirectY,
    Relative,
}

impl Mode {
    /// Bytes per instruction, including the opcode.
    fn size(self) -> u16 {
        match self {
            Self::Implied => 1,
            Self::Absolute | Self::AbsoluteX | Self::AbsoluteY | Self::Indirect => 3,
            _ => 2,
        }
    }
}

pub fn describe(opcode: u8) -> (&'static str, Mode) {
    let cell = &OPCODES[usize::from(opcode) * 5..][..4];
    let mode = match cell.as_bytes()[3] {
        b'-' => Mode::Implied,
        b'#' => Mode::Immediate,
        b'z' => Mode::Zero,
        b'x' => Mode::ZeroX,
        b'y' => Mode::ZeroY,
        b'a' => Mode::Absolute,
        b'X' => Mode::AbsoluteX,
        b'Y' => Mode::AbsoluteY,
        b'i' => Mode::Indirect,
        b'(' => Mode::IndirectX,
        b')' => Mode::IndirectY,
        _ => Mode::Relative,
    };
    (&cell[..3], mode)
}

/// The stuck opcodes. Only a reset leaves one.
pub fn jams(opcode: u8) -> bool {
    opcode & 0x9f == 0x02 || opcode & 0x1f == 0x12
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash)]
pub struct Label(pub u16);

/// An operand as written in the source. The name picks between forms that
/// share one spelling, such as a branch and a jump to a label.
#[derive(Clone, Copy, Debug)]
pub enum Arg {
    Not,
    Imm(u8),
    /// An immediate plus the number of the 8 KiB bank that holds it.
    Bank(u8),
    Zp(u8),
    ZpX(u8),
    ZpY(u8),
    Abs(u16),
    AbsX(u16),
    AbsY(u16),
    Ind(u16),
    IndX(u8),
    IndY(u8),
    To(Label),
    /// An address inside code that may move, for self-modifying programs.
    At(Label, u16),
    Low(Label),
    High(Label),
}

impl Arg {
    /// The operand bytes of an instruction that ends just before `next`.
    fn encode(self, mode: Mode, next: u16, symbols: &Symbols, bank: u8) -> Vec<u8> {
        let word = |value: u16| value.to_le_bytes().to_vec();
        match self {
            Self::Not => vec![],
            Self::Imm(v)
            | Self::Zp(v)
            | Self::ZpX(v)
            | Self::ZpY(v)
            | Self::IndX(v)
            | Self::IndY(v) => vec![v],
            Self::Bank(v) => vec![v.wrapping_add(bank)],
            Self::Abs(v) | Self::AbsX(v) | Self::AbsY(v) | Self::Ind(v) => word(v),
            Self::At(label, offset) => word(symbols[&label].wrapping_add(offset)),
            Self::Low(label) => vec![symbols[&label].to_le_bytes()[0]],
            Self::High(label) => vec![symbols[&label].to_le_bytes()[1]],
            Self::To(label) if mode == Mode::Absolute => word(symbols[&label]),
            Self::To(label) => {
                let delta = symbols[&label].wrapping_sub(next) as i16;
                vec![i8::try_from(delta).expect("a branch in range") as u8]
            }
        }
    }
}

#[derive(Clone, Copy, Debug)]
pub enum Line {
    Label(Label),
    Code(u8, Arg),
}

impl Line {
    pub fn new(name: &str, arg: Arg) -> Self {
        let mode = match arg {
            Arg::Not => Mode::Implied,
            Arg::Imm(_) | Arg::Bank(_) | Arg::Low(_) | Arg::High(_) => Mode::Immediate,
            Arg::Zp(_) => Mode::Zero,
            Arg::ZpX(_) => Mode::ZeroX,
            Arg::ZpY(_) => Mode::ZeroY,
            Arg::Abs(_) | Arg::At(..) => Mode::Absolute,
            Arg::AbsX(_) => Mode::AbsoluteX,
            Arg::AbsY(_) => Mode::AbsoluteY,
            Arg::Ind(_) => Mode::Indirect,
            Arg::IndX(_) => Mode::IndirectX,
            Arg::IndY(_) => Mode::IndirectY,
            Arg::To(_) if name == "JMP" || name == "JSR" => Mode::Absolute,
            Arg::To(_) => Mode::Relative,
        };
        let opcode = (0..=255)
            .find(|&op| describe(op) == (name, mode))
            .unwrap_or_else(|| panic!("no {mode:?} form of {name}"));
        Self::Code(opcode, arg)
    }

    pub fn size(&self) -> u16 {
        match self {
            Self::Label(_) => 0,
            Self::Code(op, _) => describe(*op).1.size(),
        }
    }

    pub fn is_wait(&self) -> bool {
        matches!(self, Self::Code(op, _) if describe(*op).0.eq_ignore_ascii_case("nop"))
    }

    /// Cycles without a page crossing or a taken branch.
    fn cycles(&self) -> u8 {
        match self {
            Self::Label(_) => 0,
            Self::Code(op, _) => CYCLES[usize::from(*op)] - b'0',
        }
    }

    /// NOPs that take the same time, and the same space where some exist.
    /// Empty for a jump or branch.
    pub fn as_wait(&self) -> Vec<Self> {
        let Self::Code(op, _) = *self else {
            return vec![];
        };
        let (name, mode) = describe(op);
        if mode == Mode::Relative || matches!(name, "JMP" | "JSR" | "RTS" | "RTI" | "BRK" | "kil") {
            return vec![];
        }
        let one = |name, arg| vec![Self::new(name, arg)];
        match (self.size(), self.cycles()) {
            (2, 2) => one("nop", Arg::Imm(0)),
            (2, 4) => one("nop", Arg::ZpX(0)),
            (3, 4) => one("nop", Arg::Abs(0)),
            (_, cycles) => {
                let mut wait = vec![Self::new("NOP", Arg::Not); usize::from(cycles / 2)];
                if cycles % 2 == 1 {
                    wait[0] = Self::new("nop", Arg::Zp(0));
                }
                wait
            }
        }
    }
}

/// Code stored at `origin` in program memory and executed at `runs_at`. The
/// addresses differ for a routine that the program copies into RAM.
#[derive(Clone, Debug)]
pub struct Section {
    pub name: &'static str,
    pub origin: u16,
    pub runs_at: u16,
    /// Repeat the code at the same offset of each 8 KiB bank.
    pub every_bank: bool,
    pub lines: Vec<Line>,
}

pub type Symbols = HashMap<Label, u16>;

impl Section {
    pub fn size(&self) -> u16 {
        self.lines.iter().map(Line::size).sum()
    }

    pub fn define(&self, symbols: &mut Symbols) {
        let mut pc = self.runs_at;
        for line in &self.lines {
            if let Line::Label(label) = line {
                symbols.insert(*label, pc);
            }
            pc = pc.wrapping_add(line.size());
        }
    }

    pub fn assemble(&self, symbols: &Symbols, bank: u8) -> Vec<u8> {
        let mut out = vec![];
        let mut next = self.runs_at;
        for line in &self.lines {
            next = next.wrapping_add(line.size());
            if let Line::Code(op, arg) = *line {
                out.push(op);
                out.extend(arg.encode(describe(op).1, next, symbols, bank));
            }
        }
        out
    }

    /// One instruction per line with its address and bytes, as in bank 0. Runs
    /// of waits share a line.
    pub fn listing(&self, symbols: &Symbols) -> String {
        let bytes = self.assemble(symbols, 0);
        let mut text = self.name.to_string();
        if self.every_bank {
            text += ", in every 8 KiB bank";
        } else if self.origin != self.runs_at {
            write!(text, ", copied from ${:04X}", self.origin).unwrap();
        }
        text += "\n";
        let mut pc = self.runs_at;
        let mut rest = bytes.as_slice();
        let mut waits = 0;
        for line in self.lines.iter().filter(|line| line.size() > 0) {
            let (raw, tail) = rest.split_at(line.size().into());
            if line.is_wait() {
                waits += u32::from(line.cycles());
            } else if waits > 0 {
                writeln!(text, "         {waits} cycles of NOPs").unwrap();
                waits = 0;
            }
            let hex: Vec<_> = raw.iter().map(|b| format!("{b:02X}")).collect();
            let source = match line {
                Line::Code(_, Arg::Bank(_)) => instruction(pc, raw) + " + bank",
                _ => instruction(pc, raw),
            };
            if waits == 0 {
                writeln!(text, "  ${pc:04X}  {:<9} {source}", hex.join(" ")).unwrap();
            }
            pc = pc.wrapping_add(line.size());
            rest = tail;
        }
        text
    }
}

fn instruction(pc: u16, raw: &[u8]) -> String {
    let (name, mode) = describe(raw[0]);
    let low = raw.get(1).copied().unwrap_or(0);
    let word = u16::from_le_bytes([low, raw.get(2).copied().unwrap_or(0)]);
    let operand = match mode {
        Mode::Implied => String::new(),
        Mode::Immediate => format!(" #${low:02X}"),
        Mode::Zero => format!(" ${low:02X}"),
        Mode::ZeroX => format!(" ${low:02X},X"),
        Mode::ZeroY => format!(" ${low:02X},Y"),
        Mode::Absolute => format!(" ${word:04X}"),
        Mode::AbsoluteX => format!(" ${word:04X},X"),
        Mode::AbsoluteY => format!(" ${word:04X},Y"),
        Mode::Indirect => format!(" (${word:04X})"),
        Mode::IndirectX => format!(" (${low:02X},X)"),
        Mode::IndirectY => format!(" (${low:02X}),Y"),
        Mode::Relative => {
            let target = pc.wrapping_add(2).wrapping_add_signed(i16::from(low as i8));
            format!(" ${target:04X}")
        }
    };
    format!("{}{operand}", name.to_uppercase())
}
