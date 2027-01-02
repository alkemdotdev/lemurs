//! A12 over many tile fetches at once.
//!
//! While rendering, the picture processor fetches a tile in eight dots. It
//! presents two nametable addresses, which hold A12 low, then two pattern
//! addresses, which hold A12 at the pattern table's number. Between two fetches
//! from the high table A12 is low for four dots, too short for the filter.
//! After a fetch from the low table it has been low for at least twelve dots,
//! so the next fetch from the high table always clocks the counter. An MC-ACC
//! counts the first of every eight falls instead, at the first dot of a tile.
use super::{A12Counter, Board, Mmc3Chip};

/// The pattern table of each tile fetch on one line, lowest bit first. 32
/// background tiles, eight sprites, then two tiles for the next line. The
/// last fetch starts at dot 337 and never reaches a pattern address.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub(crate) struct PatternTables(u64);

impl PatternTables {
    pub(crate) fn new(background: bool, sprites: u8) -> Self {
        let background = if background { 0x300_ffff_ffff } else { 0 };
        Self(background | (u64::from(sprites) << 32))
    }

    fn high(self, tile: u16) -> bool {
        self.0 >> tile & 1 != 0
    }

    /// The tiles whose first address makes A12 fall. Dot zero idles on the
    /// background's table, so the first tile follows that one.
    fn falls(self) -> u64 {
        (self.0 << 1) | (self.0 & 1)
    }

    /// The tiles whose fetch makes A12 rise after it was low for long enough.
    fn rises(self) -> u64 {
        self.0 & !self.falls()
    }
}

/// The tiles that clock the counter on one line, each at the same dot.
pub(crate) struct Clocks {
    pub(crate) tiles: u64,
    /// The dot within the tile, counted from one.
    pub(crate) dot: u8,
}

impl A12Counter {
    /// Present every address from dot `from` to dot `to` of a rendered line.
    /// Dot zero happens at `cycle` and belongs to the caller.
    pub(crate) fn present(&mut self, tables: PatternTables, from: u16, to: u16, cycle: u64) {
        // The first tile depends on what the address pins did before.
        let first = (from - 1) / 8;
        self.present_tile(tables, first, from, to, cycle);
        let last = (to - 1) / 8;
        if last == first {
            return;
        }
        if last > first + 1 {
            self.present_tiles(tables, first + 1, last, cycle);
        }
        self.present_tile(tables, last, from, to, cycle);
    }

    /// The addresses of one tile that fall between two dots.
    fn present_tile(&mut self, tables: PatternTables, tile: u16, from: u16, to: u16, cycle: u64) {
        for half in [0, 4] {
            // Each half presents two addresses on the same table.
            let start = 8 * tile + half;
            if let Some(dot) = [start + 1, start + 3]
                .into_iter()
                .find(|dot| (from..=to).contains(dot))
            {
                self.drive(half == 4 && tables.high(tile), cycle + u64::from(dot));
            }
        }
    }

    /// Whole tiles from `first` up to but not including `end`.
    fn present_tiles(&mut self, tables: PatternTables, first: u16, end: u16, cycle: u64) {
        self.present_tile(tables, first, 1, 340, cycle);
        let rest = (1u64 << end) - (2 << first);
        self.count(tables.rises() & rest, tables.falls() & rest, cycle);
        self.a12 = tables.high(end - 1);
    }

    /// A whole line, dot zero included, after another line that ended with
    /// the same background table.
    #[inline]
    fn present_line(&mut self, tables: PatternTables, cycle: u64) {
        self.count(tables.rises(), tables.falls(), cycle);
        self.a12 = false;
    }

    /// The first of every eight falls. Count all of them.
    #[cold]
    fn first_of_eight(&mut self, falls: u64) -> u64 {
        let (mut left, mut firsts) = (falls, 0);
        while left != 0 {
            if self.falls == 0 {
                firsts |= 1 << left.trailing_zeros();
            }
            self.falls = (self.falls + 1) & 7;
            left &= left - 1;
        }
        firsts
    }

    /// The tiles that clock this chip on a line between two others. An MC-ACC
    /// also counts the falls of that line.
    #[inline]
    pub(crate) fn clocks_on_line(&mut self, tables: PatternTables) -> Clocks {
        if self.chip() == Mmc3Chip::McAcc {
            Clocks {
                tiles: self.first_of_eight(tables.falls()),
                dot: 1,
            }
        } else {
            Clocks {
                tiles: tables.rises(),
                dot: 5,
            }
        }
    }

    /// Whether lines with these tables all clock the counter at the same tiles.
    #[inline]
    pub(crate) fn repeats(&self, tables: PatternTables) -> bool {
        self.chip() != Mmc3Chip::McAcc || tables.falls().count_ones().is_multiple_of(8)
    }

    /// Clock the counter once for each tile in `rises`, or on an MC-ACC for
    /// every eighth tile in `falls`. Remember when A12 fell last, at the first
    /// dot of a tile in `falls`.
    #[inline]
    fn count(&mut self, rises: u64, falls: u64, cycle: u64) {
        let clocks = if self.chip() == Mmc3Chip::McAcc {
            self.first_of_eight(falls)
        } else {
            rises
        };
        for _ in 0..clocks.count_ones() {
            self.clock();
        }
        if let Some(tile) = falls.checked_ilog2() {
            self.low_since = cycle + u64::from(8 * tile + 1);
        }
    }

    pub(crate) fn drive(&mut self, high: bool, cycle: u64) {
        self.observe(u16::from(high) << 12, cycle);
    }

    /// Present addresses like `present`. Return the dot that raises the
    /// interrupt, if one does.
    pub(crate) fn dot_of_irq(
        &mut self,
        tables: PatternTables,
        from: u16,
        to: u16,
        cycle: u64,
    ) -> Option<u16> {
        let mut replay = self.clone();
        self.present(tables, from, to, cycle);
        if !self.pending {
            return None;
        }
        let tile = ((from - 1) / 8..=(to - 1) / 8).find(|&tile| {
            replay.present_tile(tables, tile, from, to, cycle);
            replay.pending
        })?;
        // A12 rises on the first pattern address of a tile that lies in the span. An
        // MC-ACC counts the fall instead, mostly on the first name table address. If
        // the span begins behind that one, A12 falls on the next odd dot.
        let falls = self.chip() == Mmc3Chip::McAcc;
        let first = 8 * tile + if falls { 1 } else { 5 };
        Some(first.max(from | 1))
    }

    /// Clocks until the interrupt rises, or `None` if the counter rests at
    /// zero on a chip that waits for a transition.
    pub(crate) fn clocks_to_irq(&self) -> Option<u32> {
        if self.counter != 0 && !self.reload {
            return Some(self.counter.into());
        }
        // The next clock loads the latch instead of counting down.
        let rests = self.latch == 0 && self.counter == 0 && !self.chip().interrupts_at_zero();
        (!rests).then(|| 1 + u32::from(self.latch))
    }

    pub(crate) fn irq(&self) -> bool {
        self.pending
    }
}

impl Board {
    /// The addresses that a rendered line presents from dot `from` to dot `to`,
    /// both after dot zero, which happens at `cycle`.
    #[inline]
    pub(crate) fn present(&mut self, tables: PatternTables, from: u16, to: u16, cycle: u64) {
        if self.counts_a12 {
            self.parts.a12.present(tables, from, to, cycle);
        }
    }

    /// A whole rendered line from dot zero, which happens at `cycle`. It
    /// follows a line with the same background table.
    #[inline]
    pub(crate) fn present_line(&mut self, tables: PatternTables, cycle: u64) {
        if self.counts_a12 {
            self.parts.a12.present_line(tables, cycle);
        }
    }

    /// A copy of the counter to run ahead with, if its interrupt can still rise.
    pub(crate) fn armed_counter(&self) -> Option<A12Counter> {
        let counter = &self.parts.a12;
        (self.counts_a12 && counter.enabled && !counter.pending).then(|| counter.clone())
    }
}
