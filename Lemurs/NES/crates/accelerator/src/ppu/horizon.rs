//! How long the chip stays quiet if nobody touches a register.
//!
//! The CPU senses three things without reading: the end of a picture, the NMI
//! line and the cartridge interrupt. A program can also poll the flags in
//! $2002. A result of `n` means that the next `n - 1` ticks change nothing and
//! that tick `n` may.
use super::{Ppu, catch_up::SpritesByLine};
use crate::board::A12Counter;

mod status;

const LINE: u32 = 341;
/// The first sprite pattern address of a line.
const FIRST_UNIT: u16 = 261;

/// A line that the beam has yet to finish while rendering is on.
struct LineAhead {
    number: u16,
    /// The cycle of dot zero.
    start: u64,
    /// The first dot still to come. Dot zero presents an idle address.
    from: u16,
    /// The pattern tables of its eight sprite fetches, if they are certain.
    units: Option<u8>,
}

impl Ppu {
    /// Dots until the beam next arrives at `dot` of `line`. This counts a
    /// $2001 write that has yet to take effect.
    pub(crate) fn dots_to(&self, line: u32, dot: u32) -> u32 {
        let here = self.place();
        let there = self.place_of(line, dot);
        if there > here {
            return there - here;
        }
        // An odd picture is one dot shorter if rendering is on at the decision.
        // That falls on the way out of dot 339 of the pre-render line.
        let end = self.picture_dots();
        let short = self.ends_short() && here <= end - 2 && {
            let decision = self.cycles + u64::from(end - 2 - here);
            let pending = self.mask_at > self.cycles && self.mask_at <= decision;
            let mask = if pending {
                self.pending_mask
            } else {
                self.mask
            };
            mask & 0x18 != 0
        };
        end - here + there - u32::from(short)
    }

    /// Dots until the NMI line changes. It is high while $2000 enables it and
    /// the vertical blank flag is set.
    pub(crate) fn dots_to_nmi_change(&self) -> Option<u32> {
        if self.ctrl & 0x80 == 0 {
            return None;
        }
        Some(if self.status & 0x80 != 0 {
            self.dots_to(261, 1)
        } else if self.suppress {
            // Reading $2002 on dot 0 of line 241 cancels this picture's flag.
            self.dots_to(241, 0) + 1
        } else {
            self.dots_to(241, 1)
        })
    }

    /// Dots until the cartridge may raise its interrupt, never too many. The
    /// result is exact while the chip renders a picture with 8x8 sprites. With
    /// tall sprites it stops at the sprite fetches of the current line, whose
    /// pattern tables are still unknown. It never looks past the picture.
    pub(crate) fn dots_to_mapper_irq(&self) -> Option<u32> {
        if self.board.lockstep() {
            return Some(1);
        }
        let mut counter = self.board.armed_counter()?;
        if self.dots_before_effect() != u32::MAX {
            return Some(1);
        }
        let picture = self.dots_to(240, 0);
        if !self.rendering() {
            // Only the CPU moves the scroll position, which A12 follows. But the
            // dot that stopped rendering can have moved it once more, and the
            // chip shows that on line 240.
            return Some(picture);
        }
        // Two lines can depend on where A12 was before. Later ones cannot.
        let this = self.line_under_beam();
        let cycle = self.irq_on_line(&mut counter, &this).or_else(|| {
            let next = self.line_after(&this)?;
            self.irq_on_line(&mut counter, &next)
                .or_else(|| self.irq_on_later_lines(&counter, &next))
        });
        Some(cycle.map_or(picture, |cycle| (cycle - self.cycles) as u32))
    }

    /// The rest of the current line, or the pre-render line that follows
    /// vertical blank.
    fn line_under_beam(&self) -> LineAhead {
        let blank = (240..261).contains(&self.scanline);
        let (number, from) = if blank {
            (261, 1)
        } else {
            (self.scanline, self.dot + 1)
        };
        // Tall sprites choose their own tables. A visible line is still looking
        // for its sprites. The pre-render line keeps the last ones, unless its
        // first dot copies part of them.
        let units = &self.sprites;
        let certain = self.ctrl & 0x20 == 0
            || match from {
                1 => number == 261 && self.oam_addr >> 3 == self.frozen_oam_row,
                2..=256 => number == 261,
                257..=320 => units.in_step(from - 1) && units.holds_own_tile(from - 1),
                _ => true,
            };
        LineAhead {
            number,
            start: if blank {
                self.cycles + u64::from(self.dots_to(261, 0))
            } else {
                self.cycles - u64::from(self.dot)
            },
            from,
            units: certain.then(|| self.unit_tables()),
        }
    }

    /// The line after the one under the beam, unless the picture ends there.
    fn line_after(&self, this: &LineAhead) -> Option<LineAhead> {
        // After an odd pre-render line the picture starts without an idle
        // address, and one dot early unless rendering began on that very dot.
        let odd = this.number == 261 && self.ends_short();
        let short = odd && (self.scanline, self.dot) != (261, 340);
        let number = if this.number == 261 {
            0
        } else {
            this.number + 1
        };
        // Evaluation starts at the first sprite once the fetches are over.
        let rewound = this.from <= 320 || (self.oam_addr == 0 && self.sprites.addr == 0);
        let units = if self.ctrl & 0x20 == 0 {
            Some(self.unit_tables())
        } else {
            rewound.then(|| self.tables_of(self.sprites_in_range(number, 0, 64)))
        };
        (number != 240).then_some(LineAhead {
            number,
            start: this.start + u64::from(LINE) - u64::from(short),
            from: u16::from(odd),
            units,
        })
    }

    /// The cycle on which a line may raise the interrupt. Follow A12 address
    /// by address and stop before the first one that is not certain.
    fn irq_on_line(&self, counter: &mut A12Counter, line: &LineAhead) -> Option<u64> {
        if line.from == 0 {
            counter.drive(self.ctrl & 16 != 0, line.start);
            if counter.irq() {
                return Some(line.start);
            }
        }
        let from = line.from.max(1);
        let (units, end) = match line.units {
            Some(units) => (units, 340),
            None => (0, FIRST_UNIT - 1),
        };
        let dot = if from <= end {
            counter.dot_of_irq(self.pattern_tables(units), from, end, line.start)
        } else {
            None
        };
        let uncertain = line.units.is_none().then(|| FIRST_UNIT.max(from));
        Some(line.start + u64::from(dot.or(uncertain)?))
    }

    /// The cycle on which a later line of the picture raises the interrupt.
    /// Most chips count the same few tiles on each of them.
    fn irq_on_later_lines(&self, counter: &A12Counter, line: &LineAhead) -> Option<u64> {
        let mut left = counter.clocks_to_irq()?;
        let mut counter = counter.clone();
        let mut number = line.number + 1;
        let tall = self.ctrl & 0x20 != 0;
        let small = self.pattern_tables(self.tables_of(0));
        if !tall && counter.repeats(small) {
            // Small sprites clock every line alike, once or not at all.
            if counter.clocks_on_line(small).tiles == 0 {
                return None;
            }
            number += (left - 1) as u16;
            left = 1;
        }
        let sprites: Option<SpritesByLine> = tall.then(|| self.sprites_by_line(number..240));
        while number < 240 {
            let next = usize::from(number) + 1;
            let found = sprites.as_ref().map_or(0, |by_line| by_line[next]);
            let mut clocks = counter.clocks_on_line(self.pattern_tables(self.tables_of(found)));
            if clocks.tiles.count_ones() >= left {
                for _ in 1..left {
                    clocks.tiles &= clocks.tiles - 1;
                }
                let start = line.start + u64::from(LINE) * u64::from(number - line.number);
                let dot = 8 * clocks.tiles.trailing_zeros() + u32::from(clocks.dot);
                return Some(start + u64::from(dot));
            }
            left -= clocks.tiles.count_ones();
            number += 1;
        }
        None
    }
}
