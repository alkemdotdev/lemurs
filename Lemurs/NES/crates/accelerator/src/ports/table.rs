//! Devices that a table describes. Mirrors `Ports/Table.lean`, whose tables Lean
//! prints into the build directory.
use super::Device;

/// A button behind a gate. It counts while the chosen OUT pins have `level`.
#[cfg_attr(test, derive(Debug))]
#[derive(PartialEq, Eq)]
struct Term {
    button: u8,
    mask: u8,
    level: u8,
}

/// One bit: 1 if any of these buttons is held, or the opposite.
#[cfg_attr(test, derive(Debug))]
#[derive(PartialEq, Eq)]
struct Source {
    terms: &'static [Term],
    inverted: bool,
}

const LOW: Source = Source {
    terms: &[],
    inverted: false,
};
const HIGH: Source = Source {
    terms: &[],
    inverted: true,
};

impl Source {
    fn value(&self, held: u32, pins: u8) -> bool {
        let on = |t: &Term| pins & t.mask == t.level && held >> t.button & 1 != 0;
        self.terms.iter().any(on) != self.inverted
    }
}

/// The register that reads a wire. `Own` belongs to the socket.
#[cfg_attr(test, derive(Debug))]
#[derive(Clone, Copy, PartialEq, Eq)]
enum At {
    Own,
    First,
    Second,
}

#[cfg_attr(test, derive(Debug))]
#[derive(PartialEq, Eq)]
struct Wire {
    port: At,
    line: u8,
    /// One bit for each read after the strobe, then `rest`.
    bits: &'static [Source],
    rest: Source,
    /// Shows the buttons that were held when OUT0 fell.
    latched: bool,
}

#[cfg_attr(test, derive(Debug))]
#[derive(PartialEq, Eq)]
pub(super) struct Table {
    pub(super) names: &'static [&'static str],
    wires: &'static [Wire],
}

include!(concat!(env!("OUT_DIR"), "/ports_generated.rs"));

#[cfg_attr(test, derive(Debug))]
#[derive(Clone, PartialEq, Eq)]
pub(super) struct Buttons {
    pub(super) table: &'static Table,
    pub(super) held: u32,
    latched: u32,
    /// The OUT pins when OUT0 was last high.
    row: u8,
    /// Reads of $4016 and $4017 since the strobe.
    pub(super) reads: [u8; 2],
}

impl Buttons {
    pub(super) fn new(table: &'static Table) -> Self {
        Self {
            table,
            held: 0,
            latched: 0,
            row: 0,
            reads: [0; 2],
        }
    }

    pub(super) fn lines(&self, socket: usize, port: usize, pins: u8) -> u8 {
        let strobe = pins & 1 != 0;
        let count = if strobe { 0 } else { self.reads[port] };
        let mut lines = 0;
        for wire in self.table.wires {
            let (at, line) = match wire.port {
                At::Own => (socket & 1, wire.line + u8::from(socket >= 2)),
                At::First => (0, wire.line),
                At::Second => (1, wire.line),
            };
            if at != port {
                continue;
            }
            let source = wire.bits.get(usize::from(count)).unwrap_or(&wire.rest);
            let value = if strobe || !wire.latched {
                source.value(self.held, pins)
            } else {
                source.value(self.latched, self.row)
            };
            lines |= u8::from(value) << line;
        }
        lines
    }

    pub(super) fn drive(&mut self, old: u8, new: u8) {
        if old & 1 != 0 && new & 1 == 0 {
            self.latched = self.held;
            self.row = old;
            self.reads = [0; 2];
        }
    }

    pub(super) fn clock(&mut self, port: usize, pins: u8) {
        if pins & 1 == 0 {
            self.reads[port] = self.reads[port].saturating_add(1);
        }
    }
}

crate::state::state!(Buttons { held, latched, row, reads; table });
