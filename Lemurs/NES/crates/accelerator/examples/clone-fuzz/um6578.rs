//! Random programs for the enhanced mode of a UM6578. They write to every register and
//! log what they read, from straight code and from both interrupt handlers.
use super::case::rng::Rng;

/// The code stays in the last 8 KiB, whose banks never move.
const CODE: u16 = 0xe000;
const NMI: u16 = 0xf800;
const IRQ: u16 = 0xfc00;
const END: u16 = 0xfff0;
/// Reads go to a page of RAM through a pointer that wraps.
const LOG: u16 = 0x0300;
const LOG_AT: u8 = 0x10;

struct Code {
    bytes: Vec<u8>,
    origin: u16,
}

impl Code {
    fn at(origin: u16) -> Self {
        Self {
            bytes: Vec::new(),
            origin,
        }
    }

    fn here(&self) -> u16 {
        self.origin + self.bytes.len() as u16
    }

    fn raw(&mut self, bytes: &[u8]) {
        self.bytes.extend(bytes);
    }

    fn with_address(&mut self, op: u8, a: u16) {
        self.bytes.push(op);
        self.bytes.extend(a.to_le_bytes());
    }

    fn store(&mut self, a: u16, v: u8) {
        self.raw(&[0xa9, v]);
        self.with_address(0x8d, a);
    }

    fn log(&mut self, a: u16) {
        self.with_address(0xad, a);
        // LDX pointer, STA log,X, INC pointer
        self.raw(&[0xa6, LOG_AT]);
        self.with_address(0x9d, LOG);
        self.raw(&[0xe6, LOG_AT]);
    }

    /// $65 and $76 with `gap` between the two writes.
    fn unlock(&mut self, keys: [u8; 2], gap: &[u8]) {
        self.raw(&[0xa9, keys[0], 0xa2, keys[1]]);
        self.with_address(0x8d, 0x4031);
        self.raw(gap);
        self.with_address(0x8e, 0x4031);
    }
}

/// An address that a transfer or a store may change without breaking the program.
fn harmless(rng: &mut Rng) -> u16 {
    let (first, size) = rng.pick(&[
        (0x0400, 0x300),
        (0x0800, 0x1000),
        (0x2040, 0x40),
        (0x5000, 0x800),
        (0x6000, 0x1f00),
    ]);
    first + rng.below(size) as u16
}

fn video(rng: &mut Rng) -> u16 {
    match rng.below(5) {
        0 | 1 => rng.below(0x2800) as u16,
        2 | 3 => 0x8000 + rng.below(0x8000) as u16,
        _ => rng.below(0x10000) as u16,
    }
}

fn transfer(rng: &mut Rng, code: &mut Code) {
    let to_bus = rng.one_in(3);
    let source = match rng.below(3) {
        0 => 0x8000 + rng.below(0x8000) as u16,
        1 => rng.pick(&[0x2000u16, 0x4020, 0x2040, 0x4040]) + rng.below(16) as u16,
        _ => harmless(rng),
    };
    let target = if to_bus { harmless(rng) } else { video(rng) };
    // A long copy to the CPU's bus would reach the program's own variables.
    let length = match rng.below(4) {
        0 if !to_bus => rng.pick(&[0x1000, 0x3000, 0x8000, 0xffff]) - rng.below(0x1000) as u16,
        1 => rng.below(3) as u16,
        _ => rng.below(60) as u16,
    };
    code.store(0x4049, rng.byte());
    for (i, word) in [source, target, length].into_iter().enumerate() {
        let [low, high] = word.to_le_bytes();
        code.store(0x404a + 2 * i as u16, low);
        code.store(0x404b + 2 * i as u16, high);
    }
    let speed = rng.pick(&[0, 0x40]);
    code.store(0x4048, 0x80 | speed | if to_bus { 0x20 } else { 0 });
}

fn gadget(rng: &mut Rng, code: &mut Code) {
    match rng.below(25) {
        0 => code.store(0x2000, rng.byte() | 0x80),
        1 => code.store(0x2001, rng.pick(&[0, 0x1e, 0x18, 0x08, 0x1f, 0xfe])),
        2 | 3 => code.store(
            0x2008,
            rng.pick(&[0x00, 0x01, 0x80, 0x81, 0x84, 0x8d, 0x0c]),
        ),
        4 => code.store(0x2040 + rng.below(64) as u16, rng.byte()),
        5 => {
            code.store(0x2005, rng.byte());
            code.store(0x2005, rng.byte());
        }
        6 | 7 => {
            let [low, high] = video(rng).to_le_bytes();
            code.store(0x2006, high);
            code.store(0x2006, low);
            for _ in 0..rng.below(4) {
                if rng.one_in(2) {
                    code.store(0x2007, rng.byte());
                } else {
                    code.log(0x2007);
                }
            }
        }
        8..=10 => transfer(rng, code),
        11 => code.log(0x4048),
        // The timer, with lines, cycles, repeats and single runs.
        12 => {
            code.store(0x4035, rng.pick(&[0, 1, 20, 200]));
            code.store(0x4034, rng.byte() | 0x80);
        }
        13 => code.store(0x4032, rng.pick(&[0x7f, 0x7f, 0xff])),
        14 => code.raw(&[rng.pick(&[0x58, 0x58, 0x78])]),
        15 => code.store(0x4020, rng.pick(&[0x80, 0x80, 0x80, 0])),
        // Banks below the program.
        16 => {
            let bank = 0x4040 + rng.below(6) as u16;
            code.store(bank, rng.byte());
            code.log(bank);
            code.log(0x8000 + rng.below(0x6000) as u16);
        }
        17 => {
            let a = harmless(rng);
            code.store(a, rng.byte());
            code.log(a);
        }
        18 => {
            let a = rng.pick(&[0x4016, 0x4017, 0x2002, 0x4015, 0x4033, 0x4036, 0x4026]);
            code.log(a);
        }
        19 => code.log(0x2000 + rng.below(0x100) as u16),
        20 => code.log(0x4018 + rng.below(0x400) as u16),
        21 => code.store(0x4014, rng.pick(&[4, 9, 0x50, 0x70])),
        22 => {
            let a = rng.pick(&[
                0x4000, 0x4002, 0x4003, 0x4004, 0x4006, 0x4007, 0x400b, 0x4010, 0x4012, 0x4013,
                0x4015, 0x4016, 0x4026, 0x4027, 0x4300,
            ]);
            code.store(a, rng.byte());
        }
        // The SB-2000 resets its chip on $55.
        23 if rng.one_in(8) => code.store(0x4301, rng.pick(&[0x55, 0x54])),
        // LDY #n, wait: DEY, BNE wait
        _ => code.raw(&[0xa0, rng.byte(), 0x88, 0xd0, 0xfd]),
    }
}

fn fill(rng: &mut Rng, code: &mut Code, until: u16) {
    while code.here() < until {
        gadget(rng, code);
    }
}

pub fn image(rng: &mut Rng) -> Vec<u8> {
    let mapper: u16 = rng.pick(&[405, 405, 600, 601, 602]);
    // 256 KiB or 2 MiB of program, and 8 KiB or 512 KiB of RAM.
    let (banks, work) = match mapper {
        600 | 601 => (128, 7),
        602 => (32, 13),
        _ => (16, 7),
    };
    let patterns = match mapper {
        602 => 12,
        _ => rng.pick(&[9, 9, 9, 7, 0]),
    };
    let [low, high] = mapper.to_le_bytes();
    let mut rom = b"NES\x1a".to_vec();
    rom.extend([
        banks,
        0,
        low << 4 | rng.pick(&[0, 1]),
        low & 0xf0 | 0x0b,
        high,
        0,
    ]);
    rom.extend([work, patterns, rng.pick(&[0, 0, 1, 3]), 11, 0, 0]);
    let mut program = rng.bytes(usize::from(banks) * 16384);

    let mut main = Code::at(CODE);
    main.raw(&[0x78, 0xd8, 0xa2, 0xff, 0x9a]);
    // Most programs unlock the chip at once. Some try a wrong way first.
    let wrong = [0xa9, 0];
    match rng.below(6) {
        0 => main.unlock([0x65, 0x76], &wrong),
        1 => main.unlock([0x76, 0x65], &[]),
        _ => {}
    }
    let (early, late) = (rng.below(3) == 0, rng.one_in(8));
    if early {
        fill(rng, &mut main, CODE + 0x80);
    }
    if !late {
        main.unlock([0x65, 0x76], &[]);
    }
    main.store(0x4020, 0x80);
    main.store(0x2000, 0x80);
    let again = main.here();
    fill(rng, &mut main, NMI - 0x300);
    if late {
        main.unlock([0x65, 0x76], &[]);
    }
    main.with_address(0x4c, again);

    // Both handlers save A and X. PHA, TXA, PHA ... PLA, TAX, PLA, RTI
    let enter = [0x48, 0x8a, 0x48];
    let leave = [0x68, 0xaa, 0x68, 0x40];
    let mut nmi = Code::at(NMI);
    nmi.raw(&enter);
    nmi.log(0x2002);
    for _ in 0..rng.below(6) {
        gadget_without_loops(rng, &mut nmi);
    }
    nmi.raw(&leave);
    let mut irq = Code::at(IRQ);
    irq.raw(&enter);
    irq.log(0x4033);
    irq.log(0x4015);
    irq.store(0x4032, 0xff);
    if rng.one_in(2) {
        gadget_without_loops(rng, &mut irq);
    }
    irq.store(0x4032, 0x7f);
    irq.raw(&leave);

    // The code lies where banks 6 and 7 show it at power-on, in every 1 MiB.
    for start in (0..program.len()).step_by(1 << 20) {
        for code in [&main, &nmi, &irq] {
            assert!(code.here() < END);
            let at = start + usize::from(code.origin - 0x8000);
            program[at..at + code.bytes.len()].copy_from_slice(&code.bytes);
        }
        for (at, vector) in [(0x7ffau16, NMI), (0x7ffc, CODE), (0x7ffe, IRQ)] {
            let at = start + usize::from(at);
            program[at..at + 2].copy_from_slice(&vector.to_le_bytes());
        }
    }
    rom.extend(program);
    rom
}

/// Handlers keep the interrupt flag and waste no time in loops.
fn gadget_without_loops(rng: &mut Rng, code: &mut Code) {
    let mut one = Code::at(code.here());
    loop {
        one.bytes.clear();
        gadget(rng, &mut one);
        if one.bytes.len() > 1 && one.bytes[0] != 0xa0 {
            break;
        }
    }
    code.raw(&one.bytes);
}
