//! The registers of a UM6578 with their timer and transfers. Mirrors
//! `Lemurs/NES/Um6578.lean`, which explains the chip and cites the sources. The video
//! half is in `ppu/um6578.rs`, the memories in `board/um6578.rs` and the bus in
//! `bus/um6578.rs`.

/// A copy between the memories without the CPU.
#[cfg_attr(test, derive(Debug))]
#[derive(Clone, Default, PartialEq, Eq)]
struct Transfer {
    control: u8,
    page: u8,
    source: u16,
    target: u16,
    length: u16,
    running: bool,
    done: u16,
}

#[cfg_attr(test, derive(Debug))]
#[derive(Clone, Default, PartialEq, Eq)]
struct Timer {
    control: u8,
    preset: u8,
    count: u8,
    divider: u8,
}

#[cfg_attr(test, derive(Debug))]
#[derive(Clone, PartialEq, Eq)]
pub(crate) struct Chip {
    /// $2008
    pub(crate) select: u8,
    /// $2040 to $207F. While the chip is locked, the video chip keeps the first half.
    pub(crate) palette: [u8; 64],
    /// The mode that the bus and the palette follow.
    pub(crate) unlocked: bool,
    timing: u8,
    lines: u8,
    mask: u8,
    pending: u8,
    timer: Timer,
    transfer: Transfer,
    /// Eight pixels of the background from the top byte down, and the eight after them.
    /// Each holds a color number, and bit 7 if it is opaque.
    pub(crate) shown: u64,
    pub(crate) next: u64,
}

crate::state::state!(Timer {
    control,
    preset,
    count,
    divider
});
crate::state::state!(Transfer {
    control,
    page,
    source,
    target,
    length,
    running,
    done
});
crate::state::state!(Chip {
    select,
    palette,
    unlocked,
    timing,
    lines,
    mask,
    pending,
    timer,
    transfer,
    shown,
    next
});

/// Where the next byte of a transfer comes from.
#[derive(Clone, Copy)]
pub(crate) enum Place {
    Bus(u16),
    Rom(u32),
}

#[derive(Clone, Copy)]
pub(crate) struct Move {
    pub(crate) source: Place,
    pub(crate) target: u16,
    /// The target is on the CPU's bus.
    pub(crate) to_bus: bool,
    /// It takes every CPU cycle until the end, and not every second one.
    pub(crate) fast: bool,
}

impl Chip {
    pub(crate) fn new() -> Self {
        Self {
            select: 0,
            palette: [0; 64],
            unlocked: false,
            timing: 0,
            lines: 0xff,
            mask: 0xff,
            pending: 0,
            timer: Timer::default(),
            transfer: Transfer::default(),
            shown: 0,
            next: 0,
        }
    }

    pub(crate) fn irq(&self) -> bool {
        self.pending != 0
    }

    /// A clock of the CPU, or of the lines if `line` is true.
    pub(crate) fn tick(&mut self, line: bool) {
        let t = &mut self.timer;
        if t.control & 0xa0 != if line { 0xa0 } else { 0x80 } {
            return;
        }
        if t.divider < t.control & 7 {
            t.divider += 1;
            return;
        }
        t.divider = 0;
        if t.count != 0 {
            t.count -= 1;
            return;
        }
        if t.control & 0x40 != 0 {
            t.count = t.preset;
        } else {
            t.control &= 0x7f;
        }
        self.pending |= 0x80 & !self.mask;
    }

    pub(crate) fn read(&self, a: u16) -> Option<u8> {
        let t = &self.transfer;
        let [source, target, length] = [t.source, t.target, t.length].map(u16::to_le_bytes);
        Some(match a {
            0x4026 => self.lines,
            0x4032 => self.mask,
            0x4033 => self.pending,
            0x4034 => self.timer.control,
            0x4036 => self.timer.count,
            0x4048 => t.control & 0x7f | u8::from(t.running) << 7,
            0x4049 => t.page,
            0x404a | 0x404b => source[usize::from(a & 1)],
            0x404c | 0x404d => target[usize::from(a & 1)],
            0x404e | 0x404f => length[usize::from(a & 1)],
            _ => return None,
        })
    }

    pub(crate) fn write(&mut self, a: u16, v: u8) {
        let t = &mut self.transfer;
        let set = |word: &mut u16| {
            let mut bytes = word.to_le_bytes();
            bytes[usize::from(a & 1)] = v;
            *word = u16::from_le_bytes(bytes);
        };
        match a {
            0x4020 => self.timing = v,
            0x4026 => self.lines = v,
            0x4032 => {
                self.mask = v;
                self.pending &= !v;
            }
            0x4034 => self.timer.control = v,
            0x4035 => {
                self.timer = Timer {
                    control: self.timer.control,
                    preset: v,
                    count: v,
                    divider: 0,
                }
            }
            0x4048 => {
                t.control = v;
                t.running = v & 0x80 != 0;
                t.done = 0;
            }
            0x4049 => t.page = v,
            0x404a | 0x404b => set(&mut t.source),
            0x404c | 0x404d => set(&mut t.target),
            0x404e | 0x404f => set(&mut t.length),
            _ => {}
        }
    }

    /// The next byte, if a transfer runs and can use its bus.
    pub(crate) fn next_move(&self, video_is_free: bool) -> Option<Move> {
        let t = &self.transfer;
        if !t.running {
            return None;
        }
        let control = if self.timing & 0x80 != 0 {
            t.control
        } else {
            0
        };
        let to_bus = control & 0x20 != 0;
        if !to_bus && !video_is_free {
            return None;
        }
        let low = t.source.wrapping_add(t.done) & 0x7fff;
        let source = if t.source & 0x8000 == 0 {
            Place::Bus(low)
        } else {
            Place::Rom(u32::from(t.page & 31) << 15 | u32::from(low))
        };
        Some(Move {
            source,
            target: t.target.wrapping_add(t.done),
            to_bus,
            fast: control & 0x40 != 0,
        })
    }

    /// A byte has arrived. The length counts one byte less than it moves.
    pub(crate) fn finish_move(&mut self) {
        let t = &mut self.transfer;
        t.running = t.done != t.length & 0x7fff;
        t.done = t.done.wrapping_add(1);
    }
}
