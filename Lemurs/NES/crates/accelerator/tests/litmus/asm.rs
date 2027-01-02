//! A tiny 6502 assembler that counts cycles, so a scenario can place an
//! instruction on an exact CPU cycle of the boot timeline.
use std::collections::BTreeMap;

/// Cycles without a page crossing or a taken branch.
#[rustfmt::skip]
const CYCLES: [u8; 256] = [
    7,6,2,8,3,3,5,5,3,2,2,2,4,4,6,6, 2,5,2,8,4,4,6,6,2,4,2,7,4,4,7,7,
    6,6,2,8,3,3,5,5,4,2,2,2,4,4,6,6, 2,5,2,8,4,4,6,6,2,4,2,7,4,4,7,7,
    6,6,2,8,3,3,5,5,3,2,2,2,3,4,6,6, 2,5,2,8,4,4,6,6,2,4,2,7,4,4,7,7,
    6,6,2,8,3,3,5,5,4,2,2,2,5,4,6,6, 2,5,2,8,4,4,6,6,2,4,2,7,4,4,7,7,
    2,6,2,6,3,3,3,3,2,2,2,2,4,4,4,4, 2,6,2,6,4,4,4,4,2,5,2,5,5,5,5,5,
    2,6,2,6,3,3,3,3,2,2,2,2,4,4,4,4, 2,5,2,5,4,4,4,4,2,4,2,4,4,4,4,4,
    2,6,2,8,3,3,5,5,2,2,2,2,4,4,6,6, 2,5,2,8,4,4,6,6,2,4,2,7,4,4,7,7,
    2,6,2,8,3,3,5,5,2,2,2,2,4,4,6,6, 2,5,2,8,4,4,6,6,2,4,2,7,4,4,7,7,
];

#[derive(Clone, Copy)]
enum Fix {
    Abs,
    Rel,
    Low,
    High,
}

/// Code for one contiguous region. `cycle` is the CPU cycle on which the next
/// instruction fetches its opcode, counted from power-on like `Frame::cycles`.
pub struct Asm {
    org: u16,
    bytes: Vec<u8>,
    labels: BTreeMap<String, u16>,
    fixes: Vec<(usize, String, Fix)>,
    pub cycle: u64,
}

impl Asm {
    /// The seven reset reads precede the first instruction.
    pub fn boot(org: u16) -> Self {
        Self {
            org,
            bytes: vec![],
            labels: BTreeMap::new(),
            fixes: vec![],
            cycle: 7,
        }
    }

    pub fn pc(&self) -> u16 {
        self.org.wrapping_add(self.bytes.len() as u16)
    }

    /// One instruction with literal operands.
    pub fn i(&mut self, code: &[u8]) -> &mut Self {
        self.cycle += u64::from(CYCLES[usize::from(code[0])]);
        self.bytes.extend_from_slice(code);
        self
    }

    /// Bytes that the scenario never counts, such as data or a handler.
    pub fn raw(&mut self, code: &[u8]) -> &mut Self {
        self.bytes.extend_from_slice(code);
        self
    }

    pub fn label(&mut self, name: &str) -> &mut Self {
        let old = self.labels.insert(name.into(), self.pc());
        assert!(old.is_none(), "duplicate label {name}");
        self
    }

    pub fn abs(&mut self, op: u8, name: &str) -> &mut Self {
        self.fixes
            .push((self.bytes.len() + 1, name.into(), Fix::Abs));
        self.i(&[op, 0, 0])
    }

    pub fn rel(&mut self, op: u8, name: &str) -> &mut Self {
        self.fixes
            .push((self.bytes.len() + 1, name.into(), Fix::Rel));
        self.i(&[op, 0])
    }

    pub fn low(&mut self, op: u8, name: &str) -> &mut Self {
        self.fixes
            .push((self.bytes.len() + 1, name.into(), Fix::Low));
        self.i(&[op, 0])
    }

    pub fn high(&mut self, op: u8, name: &str) -> &mut Self {
        self.fixes
            .push((self.bytes.len() + 1, name.into(), Fix::High));
        self.i(&[op, 0])
    }

    /// The address of a label as data.
    #[allow(dead_code, reason = "only the disk test needs it")]
    pub fn word(&mut self, name: &str) -> &mut Self {
        self.fixes.push((self.bytes.len(), name.into(), Fix::Abs));
        self.raw(&[0, 0])
    }

    /// LDA #value, STA addr.
    pub fn poke(&mut self, addr: u16, value: u8) -> &mut Self {
        let [lo, hi] = addr.to_le_bytes();
        self.i(&[0xa9, value]).i(&[0x8d, lo, hi])
    }

    /// Fill with NOP bytes that the program must jump over.
    pub fn skip_to(&mut self, addr: u16) -> &mut Self {
        assert!(
            addr >= self.pc(),
            "${addr:04x} is behind ${:04x}",
            self.pc()
        );
        self.bytes.resize(usize::from(addr - self.org), 0xea);
        self
    }

    /// Continue on the next page after a three-cycle jump.
    pub fn skip_to_page(&mut self) -> &mut Self {
        let page = ((self.pc() + 3) | 0xff) + 1;
        let [lo, hi] = page.to_le_bytes();
        self.i(&[0x4c, lo, hi]).skip_to(page)
    }

    /// Keep the next `size` bytes inside one page, so short loops have a fixed length.
    fn same_page(&mut self, size: u16) {
        while self.pc() >> 8 != (self.pc() + size) >> 8 {
            self.i(&[0xea]);
        }
    }

    /// Spend exactly `n` cycles. Long waits clobber X, Y, N and Z.
    pub fn wait(&mut self, n: u64) -> &mut Self {
        let end = self.cycle + n;
        while self.cycle + 1400 < end {
            self.same_page(12);
            let rounds = ((end - self.cycle - 60) / 1286).min(255);
            // LDY #rounds, LDX #0, DEX, BNE, DEY, BNE.
            self.raw(&[
                0xa0,
                rounds as u8,
                0xa2,
                0,
                0xca,
                0xd0,
                0xfd,
                0x88,
                0xd0,
                0xf8,
            ]);
            self.cycle += 1286 * rounds + 1;
        }
        while self.cycle + 60 < end {
            self.same_page(8);
            let laps = ((end - self.cycle - 30) / 5).min(255);
            self.raw(&[0xa2, laps as u8, 0xca, 0xd0, 0xfd]);
            self.cycle += 5 * laps + 1;
        }
        let left = end.checked_sub(self.cycle).expect("wait is too short");
        assert!(left != 1, "cannot wait one cycle");
        if left % 2 == 1 {
            // JMP to the next instruction takes three cycles and keeps every flag.
            let [lo, hi] = (self.pc() + 3).to_le_bytes();
            self.i(&[0x4c, lo, hi]);
        }
        while self.cycle < end {
            self.i(&[0xea]);
        }
        assert_eq!(self.cycle, end);
        self
    }

    /// Start the next instruction on this CPU cycle.
    pub fn until(&mut self, cycle: u64) -> &mut Self {
        let n = cycle
            .checked_sub(self.cycle)
            .unwrap_or_else(|| panic!("cycle {cycle} is before {}", self.cycle));
        if n == 0 { self } else { self.wait(n) }
    }

    pub fn address(&self, name: &str) -> u16 {
        *self
            .labels
            .get(name)
            .unwrap_or_else(|| panic!("no label {name}"))
    }

    pub fn link(mut self) -> (u16, Vec<u8>, BTreeMap<String, u16>) {
        for (at, name, kind) in std::mem::take(&mut self.fixes) {
            let target = self.address(&name);
            match kind {
                Fix::Abs => self.bytes[at..at + 2].copy_from_slice(&target.to_le_bytes()),
                Fix::Low => self.bytes[at] = target as u8,
                Fix::High => self.bytes[at] = (target >> 8) as u8,
                Fix::Rel => {
                    let next = self.org.wrapping_add(at as u16 + 1);
                    let delta = target.wrapping_sub(next) as i16;
                    self.bytes[at] = i8::try_from(delta)
                        .unwrap_or_else(|_| panic!("{name} is out of branch range"))
                        as u8;
                }
            }
        }
        (self.org, self.bytes, self.labels)
    }
}
