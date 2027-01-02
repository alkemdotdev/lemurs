//! Programs that strobe and read the controller ports in every common way, and in
//! some that no game uses. Each read goes into a log in work RAM.
use crate::asm::Asm;
use lemurs_nes_accelerator::Device;

pub struct Rng(u64);

impl Rng {
    pub fn new(seed: u64) -> Self {
        Self(seed.wrapping_mul(0x9e37_79b9_7f4a_7c15) ^ 0x5851_f42d_4c95_7f2d)
    }

    pub fn next(&mut self) -> u64 {
        let next = self.0.wrapping_mul(6_364_136_223_846_793_005);
        self.0 = next.wrapping_add(1_442_695_040_888_963_407);
        self.0 ^ self.0 >> 29
    }

    pub fn below(&mut self, n: u64) -> u64 {
        (self.next() >> 20) % n
    }

    fn pick<T: Copy>(&mut self, all: &[T]) -> T {
        all[self.below(all.len() as u64) as usize]
    }
}

/// Zero page: the place in the log, a sum over all reads and a pointer to $4010.
struct Log {
    page: u8,
    index: u8,
    sum: u8,
}

const MAIN: Log = Log {
    page: 3,
    index: 0xf0,
    sum: 0xf1,
};
const NMI: Log = Log {
    page: 5,
    index: 0xf2,
    sum: 0xf3,
};
const POINTER: u8 = 0xf4;

struct Writer<'a> {
    rng: &'a mut Rng,
    asm: Asm,
    log: Log,
    gun: bool,
}

impl Writer<'_> {
    /// Keep the byte in A. The sum survives when the log wraps around.
    fn note(&mut self) {
        let Log { page, index, sum } = self.log;
        self.asm.raw(&[0xa6, index, 0x9d, 0, page, 0xe6, index]);
        self.asm.raw(&[0x45, sum, 0x2a, 0x69, 0x35, 0x85, sum]);
    }

    fn port(&mut self) -> u8 {
        0x16 + self.rng.below(2) as u8
    }

    /// Read a port. Some forms read it twice or read another address first.
    fn read(&mut self, port: u8) {
        match self.rng.below(8) {
            0 => self.asm.raw(&[0xa2, port, 0xbd, 0, 0x40]),
            1 => self
                .asm
                .raw(&[0xa2, 0x20, 0xbd, port.wrapping_sub(0x20), 0x3f]),
            2 => self.asm.raw(&[0xa0, port - 0x10, 0xb1, POINTER]),
            3 => self.asm.raw(&[0xad, port, 0x40, 0xad, port, 0x40]),
            4 => self.asm.raw(&[0xa9, 0, 0x0d, port, 0x40]),
            _ => self.asm.raw(&[0xad, port, 0x40]),
        };
        self.note();
    }

    fn write(&mut self, value: u8) {
        self.asm.raw(&[0xa9, value, 0x8d, 0x16, 0x40]);
    }

    /// Up to about one and a half pictures.
    fn wait(&mut self, long: bool) {
        let x = self.rng.below(256) as u8;
        if long {
            let y = 1 + self.rng.below(32) as u8;
            self.asm
                .raw(&[0xa0, y, 0xa2, x, 0xca, 0xd0, 0xfd, 0x88, 0xd0, 0xfa]);
        } else {
            self.asm.raw(&[0xa2, x, 0xca, 0xd0, 0xfd]);
        }
    }

    /// Strobe and read a report, as almost every game does.
    fn report(&mut self) {
        let rows = self.rng.pick(&[0, 0, 0, 2, 4, 6]);
        self.write(rows | 1);
        if self.rng.below(6) == 0 {
            let port = self.port();
            self.read(port);
        }
        self.write(rows);
        let count = self.rng.pick(&[1, 3, 8, 8, 9, 16, 18, 24, 33]);
        let both = self.rng.below(3) == 0;
        let port = self.port();
        for _ in 0..count {
            self.read(port);
            if both {
                self.read(port ^ 1);
            }
        }
    }

    /// The same in a loop whose two reads may fall on one DMC sample.
    fn quick_report(&mut self) {
        self.write(1);
        self.write(0);
        let count = self.rng.pick(&[8, 16, 24, 32]);
        let port = self.port();
        // LDX #count, LDA port, LSR, ROL $10, LSR, ROL $11, DEX, BNE.
        self.asm
            .raw(&[0xa2, count, 0xad, port, 0x40, 0x4a, 0x26, 0x10]);
        self.asm.raw(&[0x4a, 0x26, 0x11, 0xca, 0xd0, 0xf4]);
        for cell in [0x10, 0x11] {
            self.asm.raw(&[0xa5, cell]);
            self.note();
        }
    }

    /// Rows of a keyboard, a tablet's handshake or the clock of a Turbo File.
    fn scan(&mut self) {
        let (start, pair): (&[u8], [u8; 2]) = self.rng.pick(&[
            (&[5], [4, 6]),
            (&[0, 1], [3, 1]),
            (&[2, 1], [0, 1]),
            (&[0, 2], [7, 3]),
        ]);
        for &value in start {
            self.write(value);
        }
        for _ in 0..self.rng.pick(&[3, 9, 11, 18]) {
            for value in pair {
                self.write(value);
                self.read(0x17);
            }
        }
    }

    /// Count how often a gun sees the dark, or wait for the light to come and go.
    fn watch(&mut self) {
        let port = if self.rng.below(4) == 0 { 0x16 } else { 0x17 };
        if self.rng.below(2) == 0 {
            // LDX #0, LDA port, AND #8, INX, BEQ out, CMP #0, BNE or BEQ back.
            for branch in [0xd0, 0xf0] {
                self.asm.raw(&[0xa2, 0, 0xad, port, 0x40, 0x29, 8, 0xe8]);
                self.asm.raw(&[0xf0, 4, 0xc9, 0, branch, 0xf4, 0x8a]);
                self.note();
            }
            return;
        }
        if self.rng.below(2) == 0 {
            // LDX #0, LDY #n, LDA port, AND #8, BEQ +1, INX, DEY, BNE, TXA.
            let n = self.rng.below(256) as u8;
            self.asm.raw(&[0xa2, 0, 0xa0, n, 0xad, port, 0x40, 0x29, 8]);
            self.asm.raw(&[0xf0, 1, 0xe8, 0x88, 0xd0, 0xf5, 0x8a]);
        } else {
            // LDY #0, LDA port, AND #8, BEQ +3, DEY, BNE, TYA.
            self.asm.raw(&[0xa0, 0, 0xad, port, 0x40, 0x29, 8]);
            self.asm.raw(&[0xf0, 3, 0x88, 0xd0, 0xf6, 0x98]);
        }
        self.note();
    }

    /// Change a color, the mask or the picture in the middle of it all.
    fn video(&mut self) {
        let color = self
            .rng
            .pick(&[0x30, 0x20, 0x10, 0, 0x0f, 0x16, 0x2d, 0x3c]);
        match self.rng.below(4) {
            0 => {
                let mask = self.rng.pick(&[0x1e, 0x08, 0x10, 0, 0x1f, 0xfe]);
                self.asm.raw(&[0xa9, mask, 0x8d, 1, 0x20]);
            }
            1 => {
                self.asm.raw(&[0xa9, 0x3f, 0x8d, 6, 0x20]);
                self.asm
                    .raw(&[0xa9, self.rng.below(32) as u8, 0x8d, 6, 0x20]);
                self.asm.raw(&[0xa9, color, 0x8d, 7, 0x20]);
            }
            2 => {
                // BIT $2002, BPL.
                self.asm.raw(&[0x2c, 2, 0x20, 0x10, 0xfb]);
            }
            _ => {
                self.asm.raw(&[
                    0xa9,
                    self.rng.below(256) as u8,
                    0x8d,
                    5,
                    0x20,
                    0x8d,
                    5,
                    0x20,
                ]);
            }
        }
    }

    fn gadget(&mut self) {
        match self.rng.below(20) {
            0..=3 => self.report(),
            4..=6 => self.quick_report(),
            7 | 8 => self.scan(),
            9 | 10 if self.gun => self.watch(),
            9 => {
                let value = self.rng.below(256) as u8;
                self.write(value);
            }
            10 => {
                // INC, DEC and ASL write the port twice.
                let op = self.rng.pick(&[0xee, 0xce, 0x0e]);
                self.asm.raw(&[op, 0x16, 0x40]);
            }
            11 | 12 => {
                for _ in 0..=self.rng.below(5) {
                    let port = self.port();
                    self.read(port);
                }
            }
            13 => {
                let page = self.rng.pick(&[2, 2, 0x40, 0x80]);
                self.asm.raw(&[0xa9, page, 0x8d, 0x14, 0x40]);
            }
            14 => self.wait(true),
            15 | 16 => self.wait(false),
            _ => self.video(),
        }
    }
}

fn nrom(code: &[u8], nmi: u16, filler: Vec<u8>, chr: Vec<u8>) -> Vec<u8> {
    let mut prg = filler;
    prg[..code.len()].copy_from_slice(code);
    prg[0x7ffa..0x7ffc].copy_from_slice(&nmi.to_le_bytes());
    prg[0x7ffc..0x7ffe].copy_from_slice(&0x8000u16.to_le_bytes());
    let mut rom = b"NES\x1a\x02\x01\x01".to_vec();
    rom.resize(16, 0);
    rom.extend(prg);
    rom.extend(chr);
    rom
}

/// Read the gun's light into $02 right after the reset. Then show white forever.
pub fn white_screen() -> Vec<u8> {
    let mut a = Asm::boot(0x8000);
    a.raw(&[0xad, 0x17, 0x40, 0x29, 8, 0x85, 2]);
    for _ in 0..2 {
        a.raw(&[0x2c, 2, 0x20, 0x10, 0xfb]);
    }
    a.raw(&[0xa9, 0x3f, 0x8d, 6, 0x20, 0xa9, 0, 0x8d, 6, 0x20]);
    a.raw(&[0xa9, 0x30, 0x8d, 7, 0x20]);
    a.raw(&[0xa9, 0, 0x8d, 6, 0x20, 0x8d, 6, 0x20]);
    a.label("rest").abs(0x4c, "rest");
    nrom(&a.link().1, 0x8000, vec![0; 0x8000], vec![0; 0x2000])
}

/// An NROM cartridge. About half of them play samples the whole time, from
/// addresses whose low bits also select a controller port.
pub fn rom(rng: &mut Rng, devices: [Device; 4]) -> Vec<u8> {
    use Device::{BandaiHyperShot, PatrolmanGun, VsZapper, Zapper};
    let gun = devices
        .iter()
        .any(|d| matches!(d, Zapper | BandaiHyperShot | VsZapper | PatrolmanGun));
    let prg: Vec<u8> = (0..0x8000).map(|_| rng.next() as u8).collect();
    let chr: Vec<u8> = (0..0x2000).map(|_| rng.next() as u8).collect();
    let samples = rng.below(2) == 0;
    let (rate, place) = (rng.below(16) as u8, rng.below(64) as u8);
    let nmi = rng.below(3) != 0;
    let gadgets = 12 + rng.below(40);
    let mask = rng.pick(&[0x1e, 0x1e, 0x0a, 0]);

    let mut w = Writer {
        rng,
        asm: Asm::boot(0x8000),
        log: MAIN,
        gun,
    };
    w.asm.raw(&[0x78, 0xd8, 0xa2, 0xff, 0x9a]);
    w.asm
        .raw(&[0xa9, 0x10, 0x85, POINTER, 0xa9, 0x40, 0x85, POINTER + 1]);
    for _ in 0..3 {
        // The beam has just started again if the player pressed reset.
        w.read(0x17);
    }
    for _ in 0..2 {
        w.asm.raw(&[0x2c, 2, 0x20, 0x10, 0xfb]);
    }
    // Fill the palette and both nametables from program memory.
    w.asm
        .raw(&[0xa9, 0x3f, 0x8d, 6, 0x20, 0xa9, 0, 0x8d, 6, 0x20, 0xa2, 0]);
    w.asm
        .raw(&[0xbd, 0, 0xe0, 0x8d, 7, 0x20, 0xe8, 0xe0, 32, 0xd0, 0xf5]);
    w.asm.raw(&[
        0xa9, 0x20, 0x8d, 6, 0x20, 0xa9, 0, 0x8d, 6, 0x20, 0xa0, 8, 0xaa,
    ]);
    w.asm.raw(&[
        0xbd, 0, 0xe1, 0x8d, 7, 0x20, 0xe8, 0xd0, 0xf7, 0x88, 0xd0, 0xf4,
    ]);
    w.asm.raw(&[0xa9, mask, 0x8d, 1, 0x20]);
    w.asm
        .raw(&[0xa9, if nmi { 0x90 } else { 0x10 }, 0x8d, 0, 0x20]);
    if samples {
        // A looping sample of 241 bytes.
        for (register, value) in [(0x10, 0x40 | rate), (0x12, place), (0x13, 15), (0x15, 0x10)] {
            w.asm.raw(&[0xa9, value, 0x8d, register, 0x40]);
        }
    }
    w.asm.label("main");
    for _ in 0..gadgets {
        w.gadget();
    }
    w.asm.abs(0x4c, "main");
    w.asm.label("nmi").raw(&[0x48, 0x8a, 0x48, 0x98, 0x48]);
    w.log = NMI;
    for _ in 0..w.rng.below(4) {
        match w.rng.below(3) {
            0 => w.report(),
            1 => w.quick_report(),
            _ => {
                let port = w.port();
                w.read(port);
            }
        }
    }
    w.asm.raw(&[0x68, 0xa8, 0x68, 0xaa, 0x68, 0x40]);
    let (_, code, labels) = w.asm.link();
    assert!(code.len() < 0x4000, "the samples start at $C000");
    nrom(&code, labels["nmi"], prg, chr)
}
