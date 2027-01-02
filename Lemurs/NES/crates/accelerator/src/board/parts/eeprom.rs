//! Serial EEPROMs. Mirrors `Boards/Parts/Eeprom.lean`, which explains the ports
//! and names the data sheets.
use crate::state::{State, Tape};

const PAGE: usize = 4;

/// What the chip does with the current byte.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
enum Phase {
    #[default]
    Standby,
    /// Compare the device address, X24C02 only.
    Device,
    Word,
    Write,
    Read,
}

#[cfg_attr(test, derive(Debug))]
#[derive(Clone, PartialEq, Eq)]
struct Chip {
    /// 128 bytes for an X24C01, 256 bytes for an X24C02, none for an empty socket.
    memory: Box<[u8]>,
    /// The levels that the chip saw last. An idle bus is high.
    scl: bool,
    sda: bool,
    /// The chip pulls SDA low.
    pulls: bool,
    phase: Phase,
    /// Times that SCL rose in this byte. The ninth one belongs to the acknowledge.
    clocks: u8,
    shift: u8,
    address: u8,
    /// Bytes of one page that wait for the stop condition.
    page: [Option<u8>; PAGE],
}

impl Chip {
    /// An erased chip of one of the two types.
    fn new(kind: u32) -> Self {
        let size = match kind {
            1 => 128,
            2 => 256,
            _ => 0,
        };
        Self {
            memory: vec![0xff; size].into(),
            scl: true,
            sda: true,
            pulls: false,
            phase: Phase::Standby,
            clocks: 0,
            shift: 0,
            address: 0,
            page: [None; PAGE],
        }
    }

    /// The X24C02 has a device address.
    fn addressed(&self) -> bool {
        self.memory.len() == 256
    }

    fn enter(&mut self, phase: Phase) {
        self.phase = phase;
        self.clocks = 0;
        self.pulls = false;
        self.page = [None; PAGE];
    }

    /// Program the page if the last byte was acknowledged. The clock that carries
    /// the stop condition is the first one after that.
    fn stop(&mut self) {
        if self.clocks == 1 {
            let first = usize::from(self.address) / PAGE * PAGE;
            for (i, byte) in self.page.into_iter().enumerate() {
                if let Some(byte) = byte {
                    self.memory[first + i] = byte;
                }
            }
        }
        self.enter(Phase::Standby);
    }

    /// SCL rises. The receiver samples SDA.
    fn rise(&mut self, sda: bool) {
        if self.phase == Phase::Standby {
            return;
        }
        self.clocks += 1;
        if self.phase == Phase::Read {
            // Without an acknowledge the chip stops sending.
            if self.clocks == 9 && sda {
                self.phase = Phase::Standby;
            }
        } else if self.clocks < 9 {
            self.shift = self.shift << 1 | u8::from(sda);
        }
    }

    /// Acknowledge the eight bits that arrived and decide what the next ones mean.
    fn receive(&mut self) {
        let byte = self.shift;
        let reads = byte & 1 != 0;
        self.phase = match self.phase {
            Phase::Device if byte >> 1 != 0x50 => {
                self.phase = Phase::Standby;
                return;
            }
            Phase::Device if reads => Phase::Read,
            Phase::Device => Phase::Word,
            Phase::Word if self.addressed() => {
                self.address = byte;
                Phase::Write
            }
            Phase::Word => {
                self.address = byte >> 1;
                if reads { Phase::Read } else { Phase::Write }
            }
            _ => {
                let low = self.address % PAGE as u8;
                self.page[usize::from(low)] = Some(byte);
                self.address = self.address - low + (low + 1) % PAGE as u8;
                Phase::Write
            }
        };
        self.pulls = true;
    }

    /// SCL falls. The transmitter changes SDA.
    fn fall(&mut self) {
        match (self.phase, self.clocks) {
            (Phase::Standby, _) | (_, 0) => {}
            // Let go of SDA, so that the board can acknowledge.
            (Phase::Read, 8) => {
                self.pulls = false;
                self.address = self.address.wrapping_add(1) & (self.memory.len() - 1) as u8;
            }
            (Phase::Read, clocks) => {
                self.shift = if clocks == 9 {
                    self.clocks = 0;
                    self.memory[usize::from(self.address)]
                } else {
                    self.shift << 1
                };
                self.pulls = self.shift < 0x80;
            }
            (_, 8) => self.receive(),
            (_, 9) => {
                self.clocks = 0;
                self.pulls = false;
            }
            _ => {}
        }
    }

    /// Show the chip the levels on both wires.
    fn see(&mut self, scl: bool, sda: bool) {
        if self.memory.is_empty() {
            return;
        }
        let before = (self.scl, self.sda);
        (self.scl, self.sda) = (scl, sda);
        match (before.0, scl) {
            (true, true) if before.1 == sda => {}
            (true, true) if sda => self.stop(),
            (true, true) => self.enter(if self.addressed() {
                Phase::Device
            } else {
                Phase::Word
            }),
            (false, true) => self.rise(sda),
            (true, false) => self.fall(),
            (false, false) => {}
        }
    }
}

/// Up to two chips that share SDA and have a clock each.
#[cfg_attr(test, derive(Debug))]
#[derive(Clone, PartialEq, Eq)]
pub(crate) struct Eeprom {
    chips: [Chip; 2],
    /// The level that the board puts on SDA.
    sda: bool,
}

impl Default for Eeprom {
    fn default() -> Self {
        Self {
            chips: [Chip::new(0), Chip::new(0)],
            sda: true,
        }
    }
}

impl Eeprom {
    /// The level on SDA, high unless somebody pulls it low.
    fn line(&self) -> bool {
        self.sda && self.chips.iter().all(|chip| !chip.pulls)
    }

    pub(crate) fn send(&mut self, port: u32, value: u32) {
        match port {
            0 => {
                *self = Self {
                    chips: [Chip::new(value & 3), Chip::new(value >> 2 & 3)],
                    sda: true,
                }
            }
            1 => {
                self.sda = value & 1 != 0;
                let sda = self.line();
                for (i, chip) in self.chips.iter_mut().enumerate() {
                    chip.see(value >> (1 + i) & 1 != 0, sda);
                }
            }
            _ => {}
        }
    }

    pub(crate) fn ask(&self, _port: u32) -> u32 {
        self.line().into()
    }

    /// Nothing here counts time.
    pub(crate) fn tick(&mut self) {}
}

crate::state::state_enum!(Phase: Standby, Device, Word, Write, Read);
impl State for Chip {
    fn pass(&mut self, tape: &mut impl Tape) {
        let Self {
            memory,
            scl,
            sda,
            pulls,
            phase,
            clocks,
            shift,
            address,
            page,
        } = self;
        // Every known board chooses its chips at power-on. One that does so later has
        // another size in its state.
        let mut size = memory.len();
        size.pass(tape);
        if size != memory.len() {
            *memory = vec![0; size].into();
        }
        memory.pass(tape);
        ((scl, sda), (pulls, phase)).pass(tape);
        ((clocks, shift), (address, page)).pass(tape);
    }
}
crate::state::state!(Eeprom { chips, sda });
