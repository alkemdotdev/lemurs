//! Light guns. Mirrors `Ports/Gun.lean` and `Ports/Light.lean`.
use super::table::{Buttons, HOLD, HYPER_SHOT_PAD, SPOT_RADIUS, VS_ZAPPER};
use crate::ppu::Ppu;

#[cfg_attr(test, derive(Debug))]
#[derive(Clone, Copy, PartialEq, Eq)]
pub(super) enum Kind {
    Zapper,
    HyperShot,
    Vs,
}

#[cfg_attr(test, derive(Debug))]
#[derive(Clone, PartialEq, Eq)]
pub(super) struct Gun {
    pub(super) kind: Kind,
    pub(super) aim: Option<(u8, u8)>,
    pub(super) trigger: bool,
    /// The pad in the Hyper Shot or the shift register in the Vs. Zapper.
    pub(super) serial: Buttons,
    /// The sensor is on before this dot of the video chip.
    lit_until: u64,
}

impl Gun {
    pub(super) fn new(kind: Kind) -> Self {
        let table = match kind {
            Kind::Vs => &VS_ZAPPER,
            _ => &HYPER_SHOT_PAD,
        };
        Self {
            kind,
            aim: None,
            trigger: false,
            serial: Buttons::new(table),
            lit_until: 0,
        }
    }

    /// Look at the pixels near the target that the beam drew after dot `since`.
    pub(super) fn sense(&mut self, ppu: &Ppu, since: u64) {
        let Some((x, y)) = self.aim else { return };
        let around = |n: u8, last: u8| {
            n.saturating_sub(SPOT_RADIUS)..=n.saturating_add(SPOT_RADIUS).min(last)
        };
        for y in around(y, 239) {
            for x in around(x, 255) {
                let Some((color, dot)) = ppu.drawn(x, y) else {
                    continue;
                };
                if dot > since {
                    let lines = u64::from(HOLD[usize::from(color & 63)]);
                    self.lit_until = self.lit_until.max(dot + 341 * lines);
                }
            }
        }
    }

    pub(super) fn lit(&self, dot: u64) -> bool {
        dot < self.lit_until
    }

    pub(super) fn lines(&self, socket: usize, port: usize, pins: u8, lit: bool) -> u8 {
        let wires = u8::from(!lit) << 3 | u8::from(self.trigger) << 4;
        let here = port == if socket == 2 { 1 } else { socket };
        match self.kind {
            Kind::Zapper if here => wires,
            Kind::Zapper => 0,
            Kind::HyperShot if here => wires,
            Kind::HyperShot => self.serial.lines(socket, port, pins),
            Kind::Vs => {
                let seventh = port == 0 && pins & 1 == 0 && self.serial.reads[0] == 6;
                self.serial.lines(socket, port, pins) | u8::from(seventh && lit)
            }
        }
    }
}

crate::state::state!(Gun { aim, trigger, serial, lit_until; kind });
