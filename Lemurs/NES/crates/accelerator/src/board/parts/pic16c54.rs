//! Microchip's PIC16C54. Mirrors `Boards/Parts/PIC16C54.lean`, which explains the
//! ports, the choices and the clock, and names the data sheet.
#[cfg(test)]
mod tests;

/// The numbers of the registers that are no plain RAM.
const INDF: usize = 0;
const TMR0: usize = 1;
const PCL: usize = 2;
const STATUS: usize = 3;
const FSR: usize = 4;
const PORT_A: usize = 5;
const PORT_B: usize = 6;

/// Flags in STATUS.
const C: u8 = 1;
const DC: u8 = 2;
const Z: u8 = 4;
const PD: u8 = 8;
const TO: u8 = 16;

/// OPTION bits. The timer counts a pin, and the prescaler serves the watchdog.
const TIMER_COUNTS_PIN: u8 = 0x20;
const PRESCALER_AWAY: u8 = 8;

/// Nine bits.
const LAST: u16 = 0x1ff;
const ERASED: u16 = 0xfff;

#[cfg_attr(test, derive(Debug))]
#[derive(Clone, PartialEq, Eq)]
pub(super) struct Pic16C54 {
    /// 512 words, or none for an erased chip.
    program: Box<[u16]>,
    w: u8,
    /// The registers by their number. Both ports keep their output latch here.
    files: [u8; 32],
    pc: u16,
    stack: [u16; 2],
    option: u8,
    /// A 1 turns a pin into an input.
    tris: [u8; 2],
    prescaler: u8,
    /// Instructions until the timer counts again after a write.
    timer_rests: u8,
    /// Clocks of the current instruction that have passed.
    quarter: u8,
    /// The pins at the start of Q2.
    seen: u32,
    /// The next instruction was fetched from the wrong place, so it does not run.
    flush: bool,
    asleep: bool,
}

crate::state::state!(Pic16C54 {
    w, files, pc, stack, option, tris, prescaler, timer_rests, quarter, seen, flush, asleep;
    program
});

impl Default for Pic16C54 {
    fn default() -> Self {
        let mut files = [0; 32];
        files[STATUS] = TO | PD;
        Self {
            program: Box::default(),
            w: 0,
            files,
            pc: LAST,
            stack: [LAST; 2],
            option: 0x3f,
            tris: [0xf, 0xff],
            prescaler: 0,
            timer_rests: 0,
            quarter: 0,
            seen: 0,
            flush: false,
            asleep: false,
        }
    }
}

/// A result, the flags that it sets and their values.
struct Outcome {
    value: u8,
    sets: u8,
    flags: u8,
}

impl Outcome {
    fn plain(value: u8) -> Self {
        Self {
            value,
            sets: 0,
            flags: 0,
        }
    }

    /// Most results only show in Z.
    fn tested(value: u8) -> Self {
        Self {
            value,
            sets: Z,
            flags: if value == 0 { Z } else { 0 },
        }
    }

    fn sum(value: u8, digit: bool, whole: bool) -> Self {
        let zero = Self::tested(value).flags;
        let flags = zero | if digit { DC } else { 0 } | if whole { C } else { 0 };
        Self {
            value,
            sets: Z | DC | C,
            flags,
        }
    }

    fn rotated(value: u8, carry: u8) -> Self {
        Self {
            value,
            sets: C,
            flags: carry,
        }
    }
}

/// What the 14 instructions on a register make of it. `code` is bits 6 to 9.
fn compute(code: u16, x: u8, w: u8, carry: u8) -> Outcome {
    match code {
        2 => Outcome::sum(x.wrapping_sub(w), x & 15 >= w & 15, x >= w), // SUBWF
        3 => Outcome::tested(x.wrapping_sub(1)),                        // DECF
        4 => Outcome::tested(x | w),                                    // IORWF
        5 => Outcome::tested(x & w),                                    // ANDWF
        6 => Outcome::tested(x ^ w),                                    // XORWF
        7 => {
            let (sum, whole) = x.overflowing_add(w); // ADDWF
            Outcome::sum(sum, (x & 15) + (w & 15) > 15, whole)
        }
        8 => Outcome::tested(x),                            // MOVF
        9 => Outcome::tested(!x),                           // COMF
        10 => Outcome::tested(x.wrapping_add(1)),           // INCF
        11 => Outcome::plain(x.wrapping_sub(1)),            // DECFSZ
        12 => Outcome::rotated(x >> 1 | carry << 7, x & 1), // RRF
        13 => Outcome::rotated(x << 1 | carry, x >> 7),     // RLF
        14 => Outcome::plain(x.rotate_left(4)),             // SWAPF
        _ => Outcome::plain(x.wrapping_add(1)),             // INCFSZ
    }
}

impl Pic16C54 {
    /// Read the program from little-endian words, as in the extra ROM of an image.
    pub(super) fn with_program(rom: &[u8]) -> Self {
        let byte = |i: usize| rom.get(i).copied().unwrap_or(0xff);
        let word = |i: usize| u16::from_le_bytes([byte(2 * i), byte(2 * i + 1)]) & ERASED;
        Self {
            program: (0..512).map(word).collect(),
            ..Self::default()
        }
    }

    fn read(&self, f: usize) -> u8 {
        let file = self.files[f];
        // A read of a port sees the pins, also those that the chip drives.
        let pins = |tris: u8, seen: u8| file & !tris | seen & tris;
        match f {
            INDF => 0,
            PCL => self.pc as u8,
            FSR => file | 0xe0,
            PORT_A => pins(self.tris[0], self.seen as u8) & 15,
            PORT_B => pins(self.tris[1], (self.seen >> 4) as u8),
            _ => file,
        }
    }

    fn jump(&mut self, to: u16) {
        self.pc = to;
        self.flush = true;
    }

    fn write(&mut self, f: usize, value: u8) {
        match f {
            INDF => {}
            TMR0 => {
                self.files[TMR0] = value;
                self.timer_rests = 3;
                if self.option & PRESCALER_AWAY == 0 {
                    self.prescaler = 0;
                }
            }
            // A jump into the lower half.
            PCL => self.jump(value.into()),
            STATUS => {
                let fixed = TO | PD;
                self.files[STATUS] = value & !fixed | self.files[STATUS] & fixed;
            }
            _ => self.files[f] = value,
        }
    }

    /// Store a result in register `f`, or in W. The flags of the same instruction win
    /// over a write to STATUS, which then reaches only the upper bits.
    fn store(&mut self, f: Option<usize>, result: &Outcome) {
        let old = self.files[STATUS];
        match f {
            None => self.w = result.value,
            Some(f) => self.write(f, result.value),
        }
        if result.sets != 0 {
            let flags = old & 7 & !result.sets | result.flags;
            self.files[STATUS] = self.files[STATUS] & 0xf8 | flags;
        }
    }

    fn skip_if(&mut self, skip: bool) {
        if skip {
            self.jump((self.pc + 1) & LAST);
        }
    }

    /// SLEEP or CLRWDT.
    fn restart(&mut self, asleep: bool) {
        self.asleep = asleep;
        let kept = self.files[STATUS] & !(TO | PD);
        self.files[STATUS] = kept | if asleep { TO } else { TO | PD };
        if self.option & PRESCALER_AWAY != 0 {
            self.prescaler = 0;
        }
    }

    /// Instructions without an operand in the upper bits.
    fn control(&mut self, word: u16) {
        match word {
            2 => self.option = self.w & 0x3f,
            3 => self.restart(true),
            4 => self.restart(false),
            5 => self.tris[0] = self.w & 15,
            6 => self.tris[1] = self.w,
            _ => {}
        }
    }

    /// Run one instruction. PC already names the next one.
    fn execute(&mut self, word: u16) {
        let k = word as u8;
        let f = match usize::from(word & 31) {
            // FSR names the register behind INDF.
            INDF => usize::from(self.files[FSR] & 31),
            f => f,
        };
        let to_file = (word & 0x20 != 0).then_some(f);
        let mask = 1u8 << (word >> 5 & 7);
        match word >> 8 {
            0..=3 => match (word >> 6, to_file) {
                (0, Some(f)) => self.write(f, self.w), // MOVWF
                (0, None) => self.control(word),
                (1, Some(_)) => self.store(to_file, &Outcome::tested(0)), // CLRF
                (1, None) if word == 0x40 => self.store(None, &Outcome::tested(0)), // CLRW
                (1, None) => {}
                (code, _) => {
                    let result = compute(code, self.read(f), self.w, self.files[STATUS] & C);
                    self.store(to_file, &result);
                    self.skip_if(matches!(code, 11 | 15) && result.value == 0);
                }
            },
            4 => self.write(f, self.read(f) & !mask), // BCF
            5 => self.write(f, self.read(f) | mask),  // BSF
            6 => self.skip_if(self.read(f) & mask == 0), // BTFSC
            7 => self.skip_if(self.read(f) & mask != 0), // BTFSS
            8 => {
                self.w = k; // RETLW
                let [to, below] = self.stack;
                self.stack = [below; 2];
                self.jump(to);
            }
            9 => {
                self.stack = [self.pc, self.stack[0]]; // CALL
                self.jump(k.into());
            }
            10 | 11 => self.jump(word & LAST), // GOTO
            12 => self.w = k,                  // MOVLW
            13 => self.store(None, &Outcome::tested(self.w | k)), // IORLW
            14 => self.store(None, &Outcome::tested(self.w & k)), // ANDLW
            _ => self.store(None, &Outcome::tested(self.w ^ k)), // XORLW
        }
    }

    /// The timer counts instructions, unless it follows its pin.
    fn count(&mut self) {
        if self.timer_rests != 0 {
            self.timer_rests -= 1;
        } else if self.option & TIMER_COUNTS_PIN == 0 {
            let carry = self.option & PRESCALER_AWAY != 0 || {
                let length = 2u16 << (self.option & 7);
                self.prescaler = self.prescaler.wrapping_add(1);
                u16::from(self.prescaler).is_multiple_of(length)
            };
            self.files[TMR0] = self.files[TMR0].wrapping_add(carry.into());
        }
    }

    /// The last clock of an instruction.
    fn finish(&mut self) {
        if self.asleep {
            return;
        }
        if self.flush {
            self.flush = false;
        } else {
            let word = self.program.get(usize::from(self.pc));
            let word = word.copied().unwrap_or(ERASED);
            self.pc = (self.pc + 1) & LAST;
            self.execute(word);
        }
        self.count();
    }

    /// One clock at OSC1, with these levels on the pins.
    fn clock(&mut self, pins: u32) {
        let quarter = self.quarter;
        self.quarter = (quarter + 1) & 3;
        match quarter {
            1 => self.seen = pins,
            3 => self.finish(),
            _ => {}
        }
    }

    pub(super) fn send(&mut self, port: u32, value: u32) {
        if port == 0 {
            self.clock(value);
        }
    }

    pub(super) fn ask(&self, _port: u32) -> u32 {
        let [a, b] = [0, 1].map(|i| u32::from(self.files[PORT_A + i] | self.tris[i]));
        a & 15 | b << 4
    }
}
