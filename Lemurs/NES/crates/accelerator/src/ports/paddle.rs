//! The Arkanoid controller. Mirrors `Ports/Paddle.lean`.

/// CPU cycles for each count.
const COUNT_CYCLES: u64 = 24;

#[cfg_attr(test, derive(Debug))]
#[derive(Clone, Copy, Default, PartialEq, Eq)]
pub(super) struct Paddle {
    pub(super) position: u16,
    pub(super) fire: bool,
    /// The cycle on which the conversion in progress ends.
    ends: Option<u64>,
    /// OUT0 held the counter at zero until this cycle.
    cleared: u64,
    count: u64,
    shift: u8,
}

impl Paddle {
    /// Finish a conversion whose time has come. It cannot end while OUT0 is high.
    fn settle(&mut self, pins: u8, now: u64) {
        if let Some(ends) = self.ends.filter(|&ends| pins & 1 == 0 && now >= ends) {
            self.ends = None;
            self.count = ends.saturating_sub(self.cleared) / COUNT_CYCLES;
            self.shift = (self.count >> 1) as u8;
        }
    }

    pub(super) fn drive(&mut self, old: u8, new: u8, now: u64) {
        self.settle(old, now);
        match (old & 1, new & 1) {
            (0, 1) if self.ends.is_none() => {
                self.ends = Some(now + COUNT_CYCLES * (u64::from(self.position) + 1));
            }
            (1, 0) => self.cleared = now,
            _ => {}
        }
    }

    /// Bit 0 of the counter, which moves during a conversion.
    fn serial_in(&self, pins: u8, now: u64) -> bool {
        let count = match self.ends {
            None => self.count,
            Some(_) if pins & 1 == 0 => (now - self.cleared) / COUNT_CYCLES,
            Some(_) => 0,
        };
        count & 1 != 0
    }

    pub(super) fn clock(&mut self, pins: u8, now: u64) {
        self.settle(pins, now);
        self.shift = self.shift << 1 | u8::from(self.serial_in(pins, now));
    }

    /// The port and the line of the knob and of the button in each socket.
    fn wiring(socket: usize) -> [(usize, u8); 2] {
        match socket {
            0 => [(0, 4), (0, 3)],
            1 => [(1, 4), (1, 3)],
            2 => [(1, 1), (0, 1)],
            _ => [(1, 4), (1, 3)],
        }
    }

    pub(super) fn knob_port(socket: usize) -> usize {
        Self::wiring(socket)[0].0
    }

    pub(super) fn lines(&self, socket: usize, port: usize, pins: u8, now: u64) -> u8 {
        let mut settled = *self;
        settled.settle(pins, now);
        let values = [settled.shift & 0x80 == 0, settled.fire];
        let wires = Self::wiring(socket).into_iter().zip(values);
        wires.fold(0, |lines, ((at, line), value)| {
            lines | u8::from(at == port && value) << line
        })
    }
}

crate::state::state!(Paddle {
    position,
    fire,
    ends,
    cleared,
    count,
    shift
});
