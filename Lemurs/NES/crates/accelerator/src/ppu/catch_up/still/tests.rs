//! Small changes to a still picture, beside a chip that ticks every dot.
//!
//! `STILL_CASES=2000 STILL_SEED=1 cargo test --release small_changes` runs a
//! longer campaign. A failure names the seed that repeats it.
use super::super::programs::{Random, difference};
use crate::{Options, Region, Startup, board::Board, ppu::Ppu};

/// An MMC3 with pattern RAM, so every input of a pixel can change. The picture
/// shows all four nametables and every palette. Nine sprites share their lines,
/// so the chip hides the last one.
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
    (0x2000..0x3000).for_each(|i| p.board.ppu_write(i, r.byte()));
    p.palette = std::array::from_fn(|i| (i * 2 + 1) as u8 & 63);
    for (i, sprite) in p.oam.as_chunks_mut::<4>().0.iter_mut().enumerate() {
        let (y, x) = if i < 9 { (60, 28 * i) } else { (3 * i + 50, 0) };
        let x = if i < 9 { x as u8 } else { r.byte() };
        *sprite = [y as u8, r.byte(), r.byte() & 0xe3, x];
    }
    p.warming = false;
    (p.scanline, p.dot, p.cycles) = (241, 5, 1000);
    (p.ctrl, p.mask, p.t) = (0x08, 0x1e, 32 * 12 + 15);
    p
}

/// A chip that ticks every dot and one that leaves still lines alone.
#[derive(Clone)]
struct Pair {
    scalar: Ppu,
    event_driven: Ppu,
}

impl Pair {
    fn new(chip: Ppu) -> Self {
        Self {
            scalar: chip.clone(),
            event_driven: chip,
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

    /// Finish a picture.
    fn finish(&mut self, what: &str) {
        self.run::<true>((240, 0), what);
    }

    /// Play a whole picture. Return both of its planes.
    fn picture(&mut self, what: &str) -> [Vec<u8>; 2] {
        self.change(Ppu::prepare_video);
        self.finish(what);
        let (colors, emphasis) = self.scalar.planes().unwrap();
        [colors, emphasis].map(<[u8]>::to_vec)
    }

    /// Spoil the colors and play a picture. Return the columns of each row that
    /// the event-driven chip draws.
    fn drawn(self) -> Vec<Vec<usize>> {
        const SPOILED: u8 = 0x80;
        let mut p = self.event_driven;
        p.video.pixels.fill(SPOILED);
        p.prepare_video();
        p.catch_up::<true>(p.dots_to(240, 0));
        let rows = p.video.pixels.chunks(256);
        let is_drawn = |row: &[u8], column: usize| row[8 * column] != SPOILED;
        rows.map(|row| (0..32).filter(|&column| is_drawn(row, column)).collect())
            .collect()
    }
}

type Change = (&'static str, fn(&mut Ppu));

/// Every input of a pixel, changed by itself. A second time undoes it.
const CHANGES: [Change; 41] = [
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
    ("a sprite uses another palette", |p| p.oam[4 * 16 + 2] ^= 1),
    ("a sprite steps behind", |p| p.oam[4 * 17 + 2] ^= 0x20),
    ("a sprite faces the other way", |p| {
        p.oam[4 * 18 + 2] ^= 0x40
    }),
    ("a sprite stands on its head", |p| p.oam[4 * 19 + 2] ^= 0x80),
    ("a sprite moves to the right", |p| p.oam[4 * 20 + 3] ^= 36),
    ("another sprite comes first", |p| {
        // They overlap, so the first one covers the second.
        let pair = p.oam[4 * 21..4 * 23].as_chunks_mut::<4>().0;
        pair.swap(0, 1);
        (pair[0][0], pair[1][0]) = (200, 200);
        (pair[0][3], pair[1][3]) = (100, 102);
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
            assert!(after == pair.picture(what), "{what}, a second time");
            pair.change(change);
            pair.picture(&format!("{what}, and back"));
            before != after
        });
        assert!(shows.contains(&true), "no pixel shows that {what}");
    }
}

#[test]
fn a_change_in_the_middle_of_a_picture_shows() {
    for (what, change) in CHANGES {
        let mut pair = Pair::new(busy(true));
        pair.picture(what);
        for place in [(63, 330), (165, 100), (20, 256)] {
            // The upper part follows in the next picture.
            pair.change(Ppu::prepare_video);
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
            pair.change(Ppu::prepare_video);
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
        pair.change(Ppu::prepare_video);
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
        pair.change(Ppu::prepare_video);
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

/// The scroll position picks one half of each attribute byte. When every row of the
/// background has the same names, nothing else tells two rows apart.
#[test]
fn equal_names_do_not_hide_other_palettes() {
    let mut pair = Pair::new(busy(false));
    pair.change(|p| {
        for table in 0..4 {
            (0..0x3c0).for_each(|i| p.board.ppu_write(0x2000 + 0x400 * table + i, i as u8 & 31));
        }
    });
    pair.picture("equal rows of names");
    pair.change(|p| p.t ^= 0x40);
    pair.picture("the same names with other palettes");
}

/// A sprite changes its palette. Its neighbor hangs over the right edge of the
/// columns that need drawing.
#[test]
fn a_neighbor_hangs_over_the_stale_columns() {
    let mut pair = Pair::new(busy(false));
    pair.change(|p| p.oam[4 * 21..4 * 23].copy_from_slice(&[98, 3, 0, 80, 98, 5, 1, 92]));
    pair.picture("two sprites");
    pair.change(|p| p.oam[4 * 21 + 2] ^= 1);
    pair.picture("one of them changes");
}

/// As many rows as before, but one line further down.
#[test]
fn rows_that_move_stand_for_other_lines() {
    let mut pair = Pair::new(busy(false));
    for first in [30, 30, 31] {
        pair.change(|p| p.prepare_rows(first, first + 70));
        pair.finish(&format!("rows from {first}"));
    }
}

/// Two sprites overlap. The one that comes first in sprite memory covers the other.
#[test]
fn overlapping_sprites_trade_places() {
    let mut pair = Pair::new(busy(false));
    pair.change(|p| p.oam[4 * 21..4 * 23].copy_from_slice(&[98, 3, 0, 90, 98, 5, 1, 93]));
    pair.picture("two sprites");
    pair.change(|p| p.oam[4 * 21..4 * 23].rotate_left(4));
    pair.picture("the other one comes first");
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
/// lines above. The ones below look like those of the last picture.
#[test]
fn lines_appear_again_on_a_cleared_screen() {
    let famicom = Options {
        startup: Some(Startup::Famicom),
        ..Options::default()
    };
    let mut pair = Pair::new(busy_on(famicom, false));
    for _ in 0..3 {
        pair.picture("a still picture");
    }
    pair.change(Ppu::prepare_video);
    pair.run::<true>((100, 50), "before the reset");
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
        // A picture without output still moves sprites and changes names.
        for _ in 0..i % 3 {
            pair.change(|p| p.oam[4 * 14] ^= 1 << i);
            pair.change(|p| flip(p, 0x2000 + 32 * 14 + 16 + i as u16));
            pair.run::<false>((240, 0), "no output");
        }
    }
}

#[test]
fn a_picture_goes_on_after_it_stopped_halfway() {
    for (what, change) in CHANGES {
        let mut pair = Pair::new(busy(true));
        pair.picture(what);
        // A machine that fails keeps what it has drawn. Its caller may go on.
        pair.change(Ppu::prepare_video);
        pair.run::<true>((100, 50), what);
        pair.change(change);
        pair.change(Ppu::prepare_video);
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
            pair.change(Ppu::prepare_video);
            pair.run::<true>((90, 200), "the original");
        }
        let mut copy = pair.clone();
        copy.change(|p| p.oam[4 * 14 + 3] ^= 0x40);
        pair.change(|p| flip(p, 0x2000 + 32 * 20 + 20));
        if halfway {
            pair.finish("the original");
            copy.finish("the copy");
        }
        for _ in 0..2 {
            copy.picture("the copy");
            pair.picture("the original");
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
            if video {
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
