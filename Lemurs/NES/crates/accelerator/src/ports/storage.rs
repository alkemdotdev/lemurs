//! Devices that keep or send data. Mirrors `Ports/Storage.lean`.

#[cfg_attr(test, derive(Debug))]
#[derive(Clone, PartialEq, Eq)]
pub(super) struct TurboFile {
    /// 8 KiB, the lowest bit of each byte first.
    pub(super) bytes: Box<[u8]>,
    /// The current bit.
    position: u16,
}

impl TurboFile {
    pub(super) fn new() -> Self {
        Self {
            bytes: vec![0; 8192].into(),
            position: 0,
        }
    }

    pub(super) fn drive(&mut self, old: u8, new: u8) {
        if new & 2 == 0 {
            self.position = 0;
        } else if old & 4 == 0 && new & 4 != 0 {
            let byte = &mut self.bytes[usize::from(self.position / 8)];
            let bit = self.position % 8;
            *byte = *byte & !(1 << bit) | (new & 1) << bit;
        } else if old & 4 != 0 && new & 4 == 0 {
            self.position = self.position.wrapping_add(1);
        }
    }

    pub(super) fn lines(&self, port: usize) -> u8 {
        let byte = self.bytes[usize::from(self.position / 8)];
        (u8::from(port == 1) & byte >> (self.position % 8)) << 2
    }
}

/// Two serial EEPROMs with 128 words each.
#[cfg_attr(test, derive(Debug))]
#[derive(Clone, PartialEq, Eq)]
pub(super) struct BattleBox {
    /// Byte `4 * word + 2 * half + chip`.
    pub(super) bytes: Box<[u8]>,
    chip: usize,
    data: bool,
    /// The last bits since the chip was selected, and how many there were.
    bits: u32,
    count: u8,
    word: usize,
    operation: u8,
    writable: bool,
    output: bool,
}

impl BattleBox {
    pub(super) fn new() -> Self {
        Self {
            bytes: vec![0xff; 512].into(),
            chip: 0,
            data: false,
            bits: 0,
            count: 0,
            word: 0,
            operation: 0,
            writable: false,
            output: true,
        }
    }

    fn place(&self, half: usize) -> usize {
        4 * self.word + 2 * half + self.chip
    }

    fn store(&mut self, half: usize) {
        if self.operation == 6 && self.writable {
            let place = self.place(half);
            self.bytes[place] = self.bits as u8;
        }
    }

    fn start(&mut self) {
        self.operation = (self.bits >> 4) as u8 & 15;
        match self.operation {
            9 => self.writable = true,
            13 => self.writable = false,
            3 if self.writable => {
                let chip = self.bytes.iter_mut().skip(self.chip).step_by(2);
                chip.for_each(|byte| *byte = 0xff);
            }
            _ => {}
        }
    }

    /// The chips take a bit when the clock rises and show one when it falls.
    pub(super) fn drive(&mut self, old: u8, new: u8) {
        match (old & 1, new & 1) {
            (0, 1) => {
                self.bits = self.bits << 1 | u32::from(self.data);
                self.count = (self.count + 1).min(48);
                match self.count {
                    8 => self.word = (self.bits >> 1) as usize & 127,
                    16 => self.start(),
                    24 => self.store(0),
                    32 => self.store(1),
                    _ => {}
                }
            }
            (1, 0) => {
                self.output = match self.count {
                    shown @ 16..32 if self.operation == 8 => {
                        let shown = usize::from(shown - 16);
                        self.bytes[self.place(shown / 8)] >> (7 - shown % 8) & 1 != 0
                    }
                    _ => true,
                };
            }
            _ => {}
        }
    }

    /// Each read of $4017 flips the data and, while OUT0 is high, the chip.
    pub(super) fn clock(&mut self, port: usize, pins: u8) {
        if port == 0 {
            return;
        }
        self.data = !self.data;
        if pins & 1 != 0 {
            self.chip ^= 1;
            (self.count, self.operation) = (0, 0);
        }
    }

    pub(super) fn lines(&self, port: usize) -> u8 {
        if port == 0 {
            return 0;
        }
        u8::from(!self.output) << 3 | u8::from(self.data) << 4
    }
}

/// Twenty characters at 1,200 baud.
#[cfg_attr(test, derive(Debug))]
#[derive(Clone, Default, PartialEq, Eq)]
pub(super) struct Barcode {
    text: Option<[u8; 20]>,
    start: u64,
}

impl Barcode {
    pub(super) fn send(text: [u8; 20], start: u64) -> Self {
        Self {
            text: Some(text),
            start,
        }
    }

    pub(super) fn lines(&self, port: usize, now: u64) -> u8 {
        const CPU_RATE: u64 = 1_789_773;
        let bit = (now - self.start) * 1200 / CPU_RATE;
        let Some(text) = self.text.filter(|_| port == 1 && bit < 200) else {
            return 0;
        };
        let byte = text[bit as usize / 10];
        let value = match bit % 10 {
            0 => true,
            9 => false,
            i => byte >> (i - 1) & 1 == 0,
        };
        u8::from(value) << 2
    }
}

crate::state::state!(TurboFile { bytes, position });
crate::state::state!(BattleBox {
    bytes,
    chip,
    data,
    bits,
    count,
    word,
    operation,
    writable,
    output
});
crate::state::state!(Barcode { text, start });
