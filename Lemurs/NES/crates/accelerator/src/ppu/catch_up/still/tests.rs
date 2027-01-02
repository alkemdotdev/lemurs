//! Small changes to a still picture, beside a chip that ticks every dot.
//!
//! `STILL_CASES=2000 STILL_SEED=1 cargo test --release small_changes` runs a
//! longer campaign. A failure names the seed that repeats it.
use super::super::programs::{Random, difference};
use crate::{Options, Region, Startup, board::Board, ppu::Ppu};

#[path = "../../../../examples/engine-fuzz/reader.rs"]
mod reader;
use reader::Reader;

/// An MMC3 with pattern RAM, so every input of a pixel can change. The picture
/// shows all four nametables and every palette. Every second row of tiles has the
/// same names, so some lines differ only in their palettes. Nine sprites share
/// their lines, so the chip hides the last one. Two others overlap, and the second
/// of them begins in the last column of the first.
fn busy(vertical: bool) -> Ppu {
    busy_on(Options::default(), vertical)
}

fn busy_on(console: Options, vertical: bool) -> Ppu {
    let mut image = vec![0; 16 + 32768];
    image[..7].copy_from_slice(b"NES\x1a\x02\x00\x40");
    image[6] |= u8::from(vertical);
    let mut p = Ppu::from_board(Board::load(&image, &console).unwrap());
    let mut r = Random::new(7);
    (0..0x2000).for_each(|i| p.board.ppu_write(i, r.byte()));
    for i in 0x2000..0x3000 {
        let repeats = i & 0x3ff < 0x3c0 && i & 0x3ff >= 0x40;
        let byte = if repeats {
            p.board.ppu_read(i - 0x40)
        } else {
            r.byte()
        };
        p.board.ppu_write(i, byte);
    }
    p.palette = std::array::from_fn(|i| (i * 2 + 1) as u8 & 63);
    for (i, sprite) in p.oam.as_chunks_mut::<4>().0.iter_mut().enumerate() {
        let (y, x) = if i < 9 { (60, 28 * i) } else { (3 * i + 50, 0) };
        let x = if i < 9 { x as u8 } else { r.byte() };
        *sprite = [y as u8, r.byte(), r.byte() & 0xe3, x];
    }
    for (sprite, x) in [(21, 84), (22, 90)] {
        (p.oam[4 * sprite], p.oam[4 * sprite + 3]) = (200, x);
    }
    p.warming = false;
    (p.scanline, p.dot, p.cycles) = (241, 5, 1000);
    (p.ctrl, p.mask, p.t) = (0x08, 0x1e, 32 * 12 + 15);
    p
}

/// A chip that ticks every dot, one that leaves still lines alone, and a reader
/// of its reports.
struct Pair {
    scalar: Ppu,
    event_driven: Ppu,
    reader: Reader,
}

impl Pair {
    fn new(chip: Ppu) -> Self {
        Self {
            scalar: chip.clone(),
            event_driven: chip,
            reader: Reader::default(),
        }
    }

    fn change(&mut self, change: impl Fn(&mut Ppu)) {
        change(&mut self.scalar);
        change(&mut self.event_driven);
    }

    /// Play on until the beam arrives somewhere.
    fn run<const VIDEO: bool>(&mut self, (line, dot): (u16, u16), what: &str) {
        let dots = self.scalar.dots_to(line.into(), dot.into());
        (0..dots).for_each(|_| self.scalar.tick::<VIDEO>());
        self.event_driven.catch_up::<VIDEO>(dots);
        if let Some(found) = difference(&self.scalar, &self.event_driven) {
            panic!("{what}, before line {line}, dot {dot}\n  {found}");
        }
    }

    /// Let both chips tick every dot.
    fn tick(&mut self, dots: u32) {
        for p in [&mut self.scalar, &mut self.event_driven] {
            (0..dots).for_each(|_| p.tick::<true>());
        }
    }

    /// Finish a picture and hand it to the reader.
    fn finish(&mut self, what: &str) {
        self.run::<true>((240, 0), what);
        let (colors, emphasis) = self.event_driven.planes().unwrap();
        let changes = self.event_driven.changes();
        let numbers = [changes.last, changes.picture];
        let wrong = self
            .reader
            .follow([colors, emphasis], numbers, changes.rows);
        assert_eq!(wrong, None, "{what}");
    }

    /// Play a whole picture. Return both of its planes.
    fn picture(&mut self, what: &str) -> [Vec<u8>; 2] {
        self.change(Ppu::prepare_changes);
        self.finish(what);
        let (colors, emphasis) = self.scalar.planes().unwrap();
        [colors, emphasis].map(<[u8]>::to_vec)
    }

    /// The rows that the last picture reports as new.
    fn reported(&self) -> Vec<usize> {
        let rows = self.event_driven.changes().rows;
        (0..rows.len()).filter(|&row| rows[row] != 0).collect()
    }

    /// Spoil the colors and play a picture. Return the columns of each row that
    /// the event-driven chip draws.
    fn drawn(self) -> Vec<Vec<usize>> {
        const SPOILED: u8 = 0x80;
        let mut p = self.event_driven;
        p.video.pixels.fill(SPOILED);
        p.prepare_changes();
        p.catch_up::<true>(p.dots_to(240, 0));
        let rows = p.video.pixels.chunks(256);
        let is_drawn = |row: &[u8], column: usize| row[8 * column] != SPOILED;
        rows.map(|row| (0..32).filter(|&column| is_drawn(row, column)).collect())
            .collect()
    }
}

type Change = (&'static str, fn(&mut Ppu));

/// Every input of a pixel, changed by itself. A second time undoes it.
const CHANGES: [Change; 42] = [
    ("small sprites use the other table", |p| p.ctrl ^= 0x08),
    ("the background uses the other table", |p| p.ctrl ^= 0x10),
    ("sprites change their height", |p| p.ctrl ^= 0x20),
    ("the picture turns gray", |p| p.mask ^= 0x01),
    ("the background hides its left column", |p| p.mask ^= 0x02),
    ("sprites hide their left column", |p| p.mask ^= 0x04),
    ("the background is hidden", |p| p.mask ^= 0x08),
    ("sprites are hidden", |p| p.mask ^= 0x10),
    ("red is emphasized", |p| emphasize(p, 0x20)),
    ("green is emphasized", |p| emphasize(p, 0x40)),
    ("blue is emphasized", |p| emphasize(p, 0x80)),
    ("the picture scrolls by a pixel", |p| p.fine_x ^= 1),
    ("the picture scrolls by a tile", |p| p.t ^= 1),
    ("the picture scrolls by a line", |p| p.t ^= 0x1000),
    ("the picture scrolls by a row", |p| p.t ^= 0x20),
    ("the picture scrolls by two rows", |p| p.t ^= 0x40),
    ("left and right nametables swap", |p| p.t ^= 0x400),
    ("upper and lower nametables swap", |p| p.t ^= 0x800),
    ("the mirroring turns", |p| {
        let [left, right, ..] = p.board.nametables();
        let horizontal = left == right;
        p.board.cpu_write(0xa000, u8::from(!horizontal));
    }),
    ("the backdrop changes", |p| p.palette[0] ^= 16),
    ("the first color changes", |p| p.palette[1] ^= 16),
    ("the last background color changes", |p| p.palette[15] ^= 16),
    ("the first sprite color changes", |p| p.palette[17] ^= 16),
    ("the last sprite color changes", |p| p.palette[31] ^= 16),
    ("a name changes", |p| flip(p, 0x2000 + 32 * 14 + 20)),
    ("a name in the last column changes", |p| {
        flip(p, 0x2400 + 32 * 14 + 14)
    }),
    ("an attribute changes", |p| flip(p, 0x23c0 + 8 * 4 + 5)),
    ("the last attribute changes", |p| flip(p, 0x23ff)),
    ("a background pattern changes", |p| {
        let name = p.board.ppu_read(0x2000 + 32 * 14 + 21);
        flip(p, 16 * u16::from(name) + 3);
    }),
    ("a sprite pattern changes", |p| {
        flip(p, 0x1000 + 16 * u16::from(p.oam[4 * 16 + 1]) + 11)
    }),
    ("the background patterns switch banks", |p| bank(p, 1)),
    ("the sprite patterns switch banks", |p| bank(p, 4)),
    ("both halves of pattern memory swap", |p| {
        let usual = p.board.patterns().0[0] < 0x1000;
        p.board.cpu_write(0x8000, if usual { 0x80 } else { 0 });
    }),
    ("a sprite moves down", |p| p.oam[4 * 14] ^= 4),
    ("a sprite shows another tile", |p| p.oam[4 * 15 + 1] ^= 5),
    ("a sprite uses another palette", |p| p.oam[4 * 21 + 2] ^= 1),
    ("a sprite steps behind", |p| p.oam[4 * 17 + 2] ^= 0x20),
    ("a sprite faces the other way", |p| {
        p.oam[4 * 18 + 2] ^= 0x40
    }),
    ("a sprite stands on its head", |p| p.oam[4 * 19 + 2] ^= 0x80),
    ("a sprite moves to the right", |p| p.oam[4 * 20 + 3] ^= 36),
    ("another sprite comes first", |p| {
        p.oam[4 * 21..4 * 23].rotate_left(4)
    }),
    ("a sprite leaves a crowded line", |p| p.oam[4 * 2] ^= 0x80),
];

/// Let a new emphasis land.
fn emphasize(p: &mut Ppu, bits: u8) {
    p.pending_mask = p.mask ^ bits;
    p.apply_mask();
}

fn flip(p: &mut Ppu, address: u16) {
    let byte = p.board.ppu_read(address);
    p.board.ppu_write(address, !byte);
}

/// Point a bank register of the board somewhere else, or back.
fn bank(p: &mut Ppu, register: u8) {
    let window = [0, 2, 4, 5, 6, 7][usize::from(register)];
    let usual = p.board.patterns().0[window] >> 10 == window as u32;
    p.board.cpu_write(0x8000, register);
    let bank = if usual { window ^ 2 } else { window };
    p.board.cpu_write(0x8001, bank as u8);
}

#[test]
fn a_change_between_two_pictures_shows() {
    for (what, change) in CHANGES {
        let shows = [false, true].map(|vertical| {
            let mut pair = Pair::new(busy(vertical));
            pair.picture(what);
            let before = pair.picture(what);
            pair.change(change);
            let after = pair.picture(what);
            // The reader has seen that no new row is missing. None is too many either,
            // unless the emphasis changes everywhere.
            if before[1] == after[1] {
                let rows = before[0].chunks(256).zip(after[0].chunks(256));
                let new = rows.enumerate().filter(|(_, (old, new))| old != new);
                let new: Vec<_> = new.map(|(row, _)| row).collect();
                assert_eq!(pair.reported(), new, "{what}");
            }
            assert!(after == pair.picture(what), "{what}, a second time");
            assert!(pair.reported().is_empty(), "{what}, a second time");
            pair.change(change);
            pair.picture(&format!("{what}, and back"));
            before != after
        });
        assert!(shows.contains(&true), "no pixel shows that {what}");
    }
}

/// An address lands two dots after its write. The beam draws those dots by itself
/// and leaves a gap in the report. Only the column with the gap may count as new.
#[test]
fn a_write_in_the_middle_of_a_line_costs_one_column() {
    let mut pair = Pair::new(busy(false));
    for _ in 0..3 {
        pair.change(Ppu::prepare_changes);
        for line in [30, 31, 90] {
            pair.run::<true>((line, 80), "a write");
            pair.change(|p| {
                p.cpu_write(0x2006, 0x20);
                p.cpu_write(0x2006, 0x45);
            });
        }
        pair.finish("three writes");
    }
    assert_eq!(pair.reported(), [30, 31, 90]);
    assert_eq!(pair.event_driven.changes().rows[30], 1 << 10);
}

/// Near a deadline the bus ticks every dot, and the report hears nothing of them.
#[test]
fn single_dots_anywhere_in_a_line_count_as_new() {
    let mut pair = Pair::new(busy(false));
    for picture in 0..3 {
        // Another backdrop, so every row has new pixels from its left to its right edge.
        pair.change(|p| p.palette[0] = picture);
        pair.change(Ppu::prepare_changes);
        for (line, dots) in [(40, 0..30), (50, 100..130), (60, 200..260), (70, 0..900)] {
            pair.run::<true>((line, dots.start), "before the dots");
            pair.tick(dots.len() as u32);
        }
        pair.finish("single dots");
    }
}

#[test]
fn a_change_in_the_middle_of_a_picture_shows() {
    for (what, change) in CHANGES {
        let mut pair = Pair::new(busy(true));
        pair.picture(what);
        for place in [(63, 330), (165, 100), (20, 256)] {
            // The upper part follows in the next picture.
            pair.change(Ppu::prepare_changes);
            pair.run::<true>(place, what);
            pair.change(change);
            pair.finish(what);
            pair.picture(what);
        }
    }
}

#[test]
fn both_sides_of_a_split_can_stay_still() {
    for (what, change) in CHANGES {
        let mut pair = Pair::new(busy(false));
        for _ in 0..3 {
            pair.change(Ppu::prepare_changes);
            pair.run::<true>((128, 300), what);
            pair.change(change);
            pair.finish(what);
            pair.change(change);
        }
    }
}

/// When a split goes away, the band above it also covers the lines below.
#[test]
fn a_band_grows_down_to_the_last_line() {
    let mut pair = Pair::new(busy(false));
    for _ in 0..2 {
        pair.change(Ppu::prepare_changes);
        pair.run::<true>((235, 300), "above the split");
        pair.change(|p| p.palette[0] ^= 16);
        pair.finish("below the split");
        pair.change(|p| p.palette[0] ^= 16);
    }
    pair.picture("without the split");
}

#[test]
fn a_picture_can_have_more_setups_than_the_renderer_remembers() {
    let mut pair = Pair::new(busy(false));
    pair.picture("one setup");
    for color in 0..3 {
        pair.change(Ppu::prepare_changes);
        for line in 1..8 {
            pair.run::<true>((30 * line, 300), "seven setups");
            pair.change(|p| p.palette[0] = (8 * color + line) as u8);
        }
        pair.finish("seven setups");
    }
}

#[test]
fn only_stale_columns_are_drawn() {
    // The beam draws the first line by itself, and maybe the last one. Crowded
    // lines never rest, and neither do their rows of tiles.
    let by_lines = |row: &usize| (1..239).contains(row) && !(56..72).contains(row);
    for moves in [false, true] {
        let mut pair = Pair::new(busy(false));
        let sprite = 4 * 21;
        for _ in 0..2 {
            pair.change(|p| p.oam[sprite..sprite + 4].copy_from_slice(&[98, 3, 0, 90]));
            pair.picture("a still picture");
        }
        if moves {
            pair.change(|p| p.oam[sprite + 3] = 82);
        }
        let drawn = pair.drawn();
        for row in (0..240).filter(by_lines) {
            // The sprite stands on lines 99 to 106 and crosses two rows of tiles.
            let moved = moves && (96..112).contains(&row);
            let columns: &[usize] = if moved { &[10, 11, 12] } else { &[] };
            assert_eq!(drawn[row], columns, "row {row}");
        }
    }
}

/// The border appears after the last dot, but the chip goes on with what it covers.
#[test]
fn a_border_hides_no_color_from_the_next_picture() {
    let pal = Options {
        region: Some(Region::Pal),
        ..Options::default()
    };
    let mut pair = Pair::new(busy_on(pal, false));
    for rows in [0..240, 0..240, 0..30, 200..240, 0..240] {
        pair.change(|p| p.prepare_rows(rows.start, rows.end));
        pair.finish(&format!("rows {rows:?}"));
        pair.change(Ppu::draw_border);
    }
}

/// A Famicom goes on in the middle of a picture after a reset, which clears the
/// screen. The lines below look like those of the last picture, or the background
/// gives way to the very color that the screen was cleared with.
#[test]
fn lines_appear_again_on_a_cleared_screen() {
    let famicom = Options {
        startup: Some(Startup::Famicom),
        ..Options::default()
    };
    for (video, hides) in [(true, false), (false, false), (true, true), (false, true)] {
        let mut pair = Pair::new(busy_on(famicom, false));
        for _ in 0..3 {
            pair.picture("a still picture");
        }
        if video {
            pair.change(Ppu::prepare_changes);
            pair.run::<true>((100, 50), "before the reset");
        } else {
            pair.run::<false>((100, 50), "before the reset");
        }
        if hides {
            pair.change(|p| (p.palette[0], p.mask) = (0, 0x10));
        }
        pair.picture("after the reset");
    }
}

/// A reset draws its first dots aside. Then two whole rows replace those of the last
/// picture, so nobody can tell any more which of their pixels are new.
#[test]
fn a_reset_leaves_nothing_to_compare_with() {
    let mut pair = Pair::new(busy(false));
    pair.picture("before the reset");
    pair.change(|p| {
        p.soft_reset();
        p.palette[0] = 0;
        p.begin_head();
    });
    pair.run::<true>((0, 21), "the reset");
    pair.change(Ppu::end_head);
    pair.picture("after the reset");
}

/// A state can carry any clock, even one on which the lines in the planes would pass
/// for those of the picture before.
#[test]
fn a_loaded_state_trusts_no_line() {
    let start = busy(false);
    let mut pair = Pair::new(start.clone());
    for _ in 0..3 {
        pair.picture("before loading");
    }
    let frame = pair.scalar.frame;
    pair.change(|p| {
        let mut loaded = start.clone();
        (loaded.frame, loaded.palette[0]) = (frame, loaded.palette[0] ^ 16);
        // Loading keeps the planes and what belongs to them.
        std::mem::swap(&mut loaded.video, &mut p.video);
        loaded.restored();
        *p = loaded;
    });
    pair.picture("after loading");
}

#[test]
fn a_picture_drawn_dot_by_dot_hides_the_one_before() {
    for reset in [false, true] {
        let mut pair = Pair::new(busy(false));
        pair.picture("a still picture");
        pair.picture("a still picture");
        pair.change(|p| p.cpu_write(0x2001, 0));
        pair.picture("a blank picture");
        pair.change(|p| p.cpu_write(0x2001, 0x1e));
        if reset {
            // The beam starts over, but the picture keeps its number.
            pair.change(|p| {
                p.soft_reset();
                (p.warming, p.ctrl, p.mask) = (false, 0x08, 0x1e);
                (p.t, p.v) = (32 * 12 + 15, 32 * 12 + 15);
            });
        }
        pair.picture("the picture comes back");
    }
}

#[test]
fn other_rows_and_pictures_without_output_come_in_between() {
    let mut pair = Pair::new(busy(false));
    for (i, rows) in [0..240, 30..100, 31..101, 0..240, 200..240, 0..240]
        .into_iter()
        .enumerate()
    {
        for _ in 0..2 {
            pair.change(|p| p.prepare_rows(rows.start, rows.end));
            pair.finish(&format!("rows {rows:?}"));
        }
        // A picture without output still moves sprites and changes names. None comes
        // before the rows that move by one line.
        for _ in 0..(i + 2) % 3 {
            pair.change(|p| p.oam[4 * 14] ^= 1 << i);
            pair.change(|p| flip(p, 0x2000 + 32 * 14 + 16 + i as u16));
            pair.run::<false>((240, 0), "no output");
        }
    }
}

#[test]
fn a_picture_without_a_report_breaks_the_chain() {
    let mut pair = Pair::new(busy(false));
    pair.picture("reported");
    let first = pair.event_driven.changes().picture;
    pair.picture("reported next");
    assert_eq!(pair.event_driven.changes().last, first);
    // The reader never hears of this one, so the next report starts over.
    pair.change(|p| flip(p, 0x2000 + 32 * 14 + 20));
    pair.change(Ppu::prepare_video);
    pair.finish("plain");
    assert!(pair.event_driven.changes().rows.is_empty());
    pair.picture("reported again");
    assert_eq!(pair.event_driven.changes().last, 0);
}

#[test]
fn a_picture_goes_on_after_it_stopped_halfway() {
    for (what, change) in CHANGES {
        let mut pair = Pair::new(busy(true));
        pair.picture(what);
        // A machine that fails keeps what it has drawn. Its caller may go on.
        pair.change(Ppu::prepare_changes);
        pair.run::<true>((100, 50), what);
        pair.change(change);
        pair.change(Ppu::prepare_changes);
        pair.finish(what);
        pair.picture(what);
    }
}

#[test]
fn a_copy_and_its_original_go_their_own_ways() {
    for halfway in [false, true] {
        let mut pair = Pair::new(busy(false));
        pair.picture("the original");
        pair.picture("the original");
        if halfway {
            pair.change(Ppu::prepare_changes);
            pair.run::<true>((90, 200), "the original");
        }
        let mut copy = Pair {
            scalar: pair.scalar.clone(),
            event_driven: pair.event_driven.clone(),
            reader: pair.reader.clone(),
        };
        copy.change(|p| p.oam[4 * 14 + 3] ^= 0x40);
        pair.change(|p| flip(p, 0x2000 + 32 * 20 + 20));
        if halfway {
            pair.finish("the original");
            copy.finish("the copy");
        }
        for _ in 0..2 {
            // One reader can look at both in turn.
            copy.picture("the copy");
            std::mem::swap(&mut copy.reader, &mut pair.reader);
            pair.picture("the original");
            std::mem::swap(&mut copy.reader, &mut pair.reader);
        }
    }
}

fn setting(name: &str, default: u64) -> u64 {
    std::env::var(name).map_or(default, |text| text.parse().expect("a number"))
}

/// Play pictures with few changes, at any time and with any kind of output.
#[test]
fn small_changes_match_single_dots() {
    // The beam starts a picture on line 240.
    let way = |(line, dot)| u32::from((line + 22) % 262) * 341 + u32::from(dot);
    let first = setting("STILL_SEED", 1);
    for seed in first..first + setting("STILL_CASES", 12) {
        let mut r = Random::new(seed);
        let mut pair = Pair::new(busy(r.below(2) == 0));
        let (mut first, mut end) = (0, 240);
        for picture in 0..24 {
            let what = format!("seed {seed}, picture {picture}");
            let video = r.below(8) != 0;
            if r.below(3) == 0 {
                (first, end) = (0, 240);
            } else if r.below(8) == 0 {
                first = r.below(200) as u16;
                end = first + 1 + r.below(240 - u32::from(first)) as u16;
            }
            if video && (first, end) == (0, 240) && r.below(6) != 0 {
                pair.change(Ppu::prepare_changes);
            } else if video {
                pair.change(|p| p.prepare_rows(first, end));
            }
            for _ in 0..r.below(3) {
                let place = (r.below(262) as u16, r.below(340) as u16);
                let here = (pair.scalar.scanline, pair.scalar.dot);
                if way(place) > way(here) && video {
                    pair.run::<true>(place, &what);
                } else if way(place) > way(here) {
                    pair.run::<false>(place, &what);
                }
                let (_, change) = CHANGES[r.below(CHANGES.len() as u32) as usize];
                pair.change(change);
                if video && r.below(4) == 0 {
                    let left = pair.scalar.dots_to(240, 0);
                    pair.tick(r.below(700).min(left - 1));
                }
            }
            if video {
                pair.finish(&what);
            } else {
                pair.run::<false>((240, 0), &what);
            }
            match r.below(24) {
                0 => pair.event_driven = pair.event_driven.clone(),
                1 => pair.change(|p| {
                    let (ctrl, mask, t) = (p.ctrl, p.mask, p.t);
                    p.soft_reset();
                    (p.warming, p.ctrl, p.mask, p.t, p.v) = (false, ctrl, mask, t, t);
                }),
                _ => {}
            }
        }
    }
}
