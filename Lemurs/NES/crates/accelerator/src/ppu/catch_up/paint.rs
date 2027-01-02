//! Eight pixels at a time, leftmost in the lowest byte of a 64-bit word.
use super::still::{Columns, Scene};
use crate::{
    board::{Board, Tiles},
    ppu::{Ppu, SPREAD},
};
use std::ops::Range;

/// One byte copied to all eight pixels.
const EACH: u64 = 0x0101_0101_0101_0101;

/// A color takes six bits. While a row is under construction, the other two
/// record a transparent background and a pixel that a sprite has claimed.
const CLEAR: u64 = 0x40 * EACH;
const CLAIMED: u64 = 0x80 * EACH;
pub(super) const COLOR: u8 = 0x3f;

/// The 33 tiles that can be in view, and a last one to absorb sprites that
/// hang over the right edge.
pub(super) type Row = [[u8; 8]; 34];

/// Store the colors of finished pixels.
#[inline(always)]
pub(in crate::ppu) fn copy_colors(out: &mut [u8], pixels: &[u8]) {
    for (out, pixel) in out.iter_mut().zip(pixels) {
        *out = pixel & COLOR;
    }
}

/// The same. Return whether any of them is new.
#[inline(always)]
pub(in crate::ppu) fn store_colors(out: &mut [u8], pixels: &[u8]) -> bool {
    let (out, last) = out.as_chunks_mut::<8>();
    let (pixels, rest) = pixels.as_chunks::<8>();
    let mut new = 0;
    for (out, pixels) in out.iter_mut().zip(pixels) {
        let colors = u64::from_le_bytes(*pixels) & (u64::from(COLOR) * EACH);
        new |= u64::from_le_bytes(*out) ^ colors;
        *out = colors.to_le_bytes();
    }
    for (out, pixel) in last.iter_mut().zip(rest) {
        let color = pixel & COLOR;
        new |= u64::from(*out ^ color);
        *out = color;
    }
    new != 0
}

/// The same for a whole row. Return the columns that have a new pixel. In a function of
/// its own, the compiler knows that the two rows never overlap and uses vector registers.
#[inline(never)]
pub(super) fn store_row(out: &mut [u8; 256], pixels: &[u8; 256]) -> Columns {
    const LANES: usize = 4;
    let out = out.as_chunks_mut::<8>().0.as_chunks_mut::<LANES>().0;
    let pixels = pixels.as_chunks::<8>().0.as_chunks::<LANES>().0;
    // Every fourth column shares a lane, so that the compiler can use vector registers.
    let mut lanes = [0; LANES];
    for (out, pixels) in out.iter_mut().zip(pixels) {
        for (lane, (out, pixels)) in lanes.iter_mut().zip(out.iter_mut().zip(pixels)) {
            let colors = u64::from_le_bytes(*pixels) & (u64::from(COLOR) * EACH);
            let differs = u64::from_le_bytes(*out) ^ colors;
            *out = colors.to_le_bytes();
            // Colors have six bits. So this reaches the top bit unless all are equal.
            *lane = *lane >> 1 | (differs + (u64::MAX >> 1)) & 1 << 63;
        }
    }
    let mut new = 0;
    for (first, lane) in lanes.iter().enumerate() {
        // The top byte holds the eight answers of this lane. Put three bits between them.
        let mut bits: u64 = lane >> 56;
        for (by, mask) in [(12, 0x000f_000f), (6, 0x0303_0303), (3, 0x1111_1111)] {
            bits = (bits | bits << by) & mask;
        }
        new |= bits << first;
    }
    new as Columns
}

/// $ff in each pixel where the plane has a one.
#[inline(always)]
pub(super) fn spread(plane: u8) -> u64 {
    SPREAD[usize::from(plane)]
}

/// The first `count` of eight pixels.
#[inline(always)]
pub(super) fn leading(count: usize) -> u64 {
    if count < 8 {
        !(u64::MAX << (8 * count))
    } else {
        u64::MAX
    }
}

/// Four colors, kept as the first one and three differences. The two planes of
/// a tile then choose between them without a lookup for each pixel. Lean
/// checks the identity beside the table of planes.
#[derive(Clone, Copy)]
pub(super) struct Colors([u64; 4]);

impl Colors {
    #[inline(always)]
    fn new([c0, c1, c2, c3]: [u64; 4]) -> Self {
        Self([c0, c0 ^ c1, c0 ^ c2, c0 ^ c1 ^ c2 ^ c3])
    }

    #[inline(always)]
    fn choose(&self, lo: u64, hi: u64) -> u64 {
        let [base, one, two, three] = self.0;
        base ^ (lo & one) ^ (hi & two) ^ (lo & hi & three)
    }
}

/// The palettes that an attribute byte gives to four neighboring tiles, in the
/// upper and in the lower two of its rows.
static PALETTES: [[[u8; 4]; 256]; 2] = {
    let mut palettes = [[[0; 4]; 256]; 2];
    let mut i = 0;
    while i < 512 {
        let (lower, byte) = (i >> 8, i & 255);
        let pairs = (byte >> (4 * lower)) as u8;
        let (left, right) = (pairs & 3, pairs >> 2 & 3);
        palettes[lower][byte] = [left, left, right, right];
        i += 1;
    }
    palettes
};

/// The palettes of one row of tiles.
#[inline(always)]
fn palettes(attributes: &[u8; 8], lower: bool) -> [u8; 32] {
    let palettes = &PALETTES[usize::from(lower)];
    let palettes = attributes.map(|byte| palettes[usize::from(byte)]);
    *palettes.as_flattened().as_array().expect("32 tiles")
}

#[test]
fn a_tile_gets_the_palette_of_its_quadrant() {
    for byte in 0..=255u8 {
        let attributes = std::array::from_fn(|i| byte.rotate_left(i as u32));
        for v in 0..0x80u16 {
            // The chip shifts the byte by this much. See `background_tick`.
            let quadrant = ((v >> 4) & 4) | (v & 2);
            let expected = attributes[usize::from(v & 31) / 4] >> quadrant & 3;
            let found = palettes(&attributes, v & 0x40 != 0)[usize::from(v & 31)];
            assert_eq!(found, expected, "byte {byte:02x}, scroll position {v:02x}");
        }
    }
}

/// The scroll position `tiles` tiles further right, at most one nametable.
#[inline(always)]
pub(super) fn right(v: u16, tiles: u16) -> u16 {
    let column = (v & 31) + tiles;
    ((v & !31) | (column & 31)) ^ ((column & 32) << 5)
}

/// What the background shows while no register and no memory changes.
pub(super) struct Background<'a> {
    patterns: [&'a Tiles; 4],
    nametables: [&'a [u8; 1024]; 4],
    colors: &'a [Colors; 4],
}

impl<'a> Background<'a> {
    #[inline(always)]
    pub(super) fn new(board: &'a Board, high_table: bool, colors: &'a [Colors; 4]) -> Self {
        Self {
            patterns: board.pattern_table(high_table),
            nametables: board.nametables(),
            colors,
        }
    }

    /// What lines from `v` on show with the setup that appeared on dot `setup`.
    #[inline(always)]
    pub(super) fn scene(&self, setup: u64, v: u16, fine_x: u8) -> Scene {
        let tiles = [v, v ^ 0x400].map(|v| {
            let page = self.nametables[usize::from(v >> 10) & 3];
            let names = page.as_chunks().0[usize::from(v >> 5) & 31];
            (names, page[0x3c0..].as_chunks().0[usize::from(v >> 7) & 7])
        });
        Scene {
            setup,
            v,
            fine_x,
            tiles,
        }
    }

    /// Visit the tiles in `columns` of one row of tiles. `v` points at the
    /// first. Name the column, the tile and its palette.
    #[inline(always)]
    fn each_tile(&self, mut v: u16, columns: Range<usize>, mut visit: impl FnMut(usize, u8, u8)) {
        let mut column = columns.start;
        while column < columns.end {
            let page = self.nametables[usize::from(v >> 10) & 3];
            let names = &page.as_chunks::<32>().0[usize::from(v >> 5) & 31];
            let attributes = &page[0x3c0..].as_chunks::<8>().0[usize::from(v >> 7) & 7];
            let palettes = palettes(attributes, v & 0x40 != 0);
            let first = usize::from(v & 31);
            let tiles = names[first..].iter().zip(&palettes[first..]);
            for (&name, &palette) in tiles.take(columns.end - column) {
                visit(column, name, palette);
                column += 1;
            }
            // Go on at the left edge of the horizontal neighbor.
            v = (v & !31) ^ 0x400;
        }
    }

    /// Eight pixels of one row of a tile.
    #[inline(always)]
    fn pixels(&self, name: u8, palette: u8, y: usize) -> u64 {
        let tile = &self.patterns[usize::from(name >> 6)][usize::from(name & 63)];
        self.colors[usize::from(palette & 3)].choose(spread(tile[y & 7]), spread(tile[y & 7 | 8]))
    }

    /// Paint `columns` of the line that starts at `v`.
    pub(super) fn paint_line(&self, v: u16, columns: Range<usize>, row: &mut Row) {
        let y = usize::from(v >> 12);
        self.each_tile(v, columns, |column, name, palette| {
            row[column] = self.pixels(name, palette, y).to_le_bytes();
        });
    }

    /// Paint some of the 33 `columns` of lines that cross one row of tiles. `v`
    /// starts the first line.
    pub(super) fn paint_lines(
        &self,
        v: u16,
        columns: Range<usize>,
        rows: &mut [Row],
        known: &mut TileSheet,
    ) {
        let first = usize::from(v >> 12);
        let v = right(v, columns.start as u16);
        if let Some(rows) = rows.as_mut_array::<8>() {
            self.each_tile(v, columns, |column, name, palette| {
                let tile = known.tile(self, name, palette);
                for (row, pixels) in rows.iter_mut().zip(tile) {
                    row[column] = pixels.to_le_bytes();
                }
            });
        } else {
            self.each_tile(v, columns, |column, name, palette| {
                let tile = known.tile(self, name, palette);
                for (row, pixels) in rows.iter_mut().zip(&tile[first..]) {
                    row[column] = pixels.to_le_bytes();
                }
            });
        }
    }

    /// One tile from the shift registers. Turning rendering on between two
    /// tiles can leave more than one palette in it.
    pub(super) fn shifted(&self, planes: [u8; 2], attributes: [u8; 2]) -> [u8; 8] {
        let [lo, hi] = planes.map(spread);
        let [attr_lo, attr_hi] = attributes.map(spread);
        Colors::new(self.colors.map(|colors| colors.choose(lo, hi)))
            .choose(attr_lo, attr_hi)
            .to_le_bytes()
    }
}

/// What all lines between two register changes share. Besides this, a line
/// depends on the scroll position, on the names and attributes behind it and on
/// its sprites.
#[derive(PartialEq)]
pub(super) struct Setup {
    /// The bits of both registers that concern a pixel.
    ctrl: u8,
    mask: u8,
    palette: [u8; 32],
    patterns: ([u32; 8], u64),
}

/// The tiles that one setup has painted.
pub(super) struct Sheets {
    setup: Setup,
    /// The dot on which the setup appeared. It can serve as a name, because only
    /// one appears at a time.
    pub(super) since: u64,
    pub(super) tiles: TileSheet,
    pub(super) sprites: SpriteSheet,
}

/// Painted tiles of the last few setups, the latest first. Most pictures repeat
/// the tiles of the one before. One with a split also returns to its setups.
#[derive(Default)]
pub(in crate::ppu) struct Painted(Vec<Sheets>);

impl Painted {
    const SETUPS: usize = 4;

    /// The sheets of a setup. One that appears `now` takes over those that have
    /// rested the longest.
    pub(super) fn sheets(&mut self, setup: Setup, now: u64) -> &mut Sheets {
        let sheets = &mut self.0;
        let known = sheets.iter().position(|sheets| sheets.setup == setup);
        let place = known.unwrap_or_else(|| {
            if sheets.len() < Self::SETUPS {
                sheets.push(Sheets {
                    setup,
                    since: now,
                    tiles: TileSheet::new(),
                    sprites: SpriteSheet::new(),
                });
            } else if let Some(oldest) = sheets.last_mut() {
                (oldest.setup, oldest.since) = (setup, now);
                oldest.tiles.forget();
                oldest.sprites.forget();
            }
            sheets.len() - 1
        });
        sheets[..=place].rotate_right(1);
        &mut sheets[0]
    }
}

/// An array on the heap that never visits the stack.
fn boxed<T: Clone, const N: usize>(value: T) -> Box<[T; N]> {
    let values: Box<[T]> = vec![value; N].into();
    values.try_into().ok().expect("N values")
}

/// Every tile of one pattern table in each of the four palettes.
pub(super) struct TileSheet {
    known: Box<[bool; 1024]>,
    tiles: Box<[[u64; 8]; 1024]>,
}

impl TileSheet {
    fn new() -> Self {
        Self {
            known: boxed(false),
            tiles: boxed([0; 8]),
        }
    }

    fn forget(&mut self) {
        self.known.fill(false);
    }

    /// The eight rows of a tile.
    #[inline(always)]
    fn tile(&mut self, background: &Background<'_>, name: u8, palette: u8) -> &[u64; 8] {
        let place = usize::from(palette & 3) << 8 | usize::from(name);
        if !self.known[place] {
            self.known[place] = true;
            self.tiles[place] = std::array::from_fn(|y| background.pixels(name, palette, y));
        }
        &self.tiles[place]
    }
}

/// Eight pixels of a sprite, leftmost in the lowest byte.
#[derive(Clone, Copy)]
pub(super) struct Strip {
    color: u64,
    /// $ff in each pixel that the sprite does not leave open.
    opaque: u64,
}

impl Strip {
    #[inline(always)]
    pub(super) fn new(lo: u64, hi: u64, colors: &Colors) -> Self {
        Self {
            color: colors.choose(lo, hi),
            opaque: lo | hi,
        }
    }

    /// Lay the strip over a row at `x`, or behind its background. Only `allowed`
    /// pixels can show or hide other sprites. Return the ones that meet an
    /// opaque background.
    #[inline(always)]
    pub(super) fn cover(&self, row: &mut [u8; 264], x: usize, behind: bool, allowed: u64) -> u64 {
        let pixels: &mut [u8; 8] = row[x..x + 8].as_mut_array().expect("eight pixels");
        let under = u64::from_le_bytes(*pixels);
        let claimed = ((under & CLAIMED) >> 7) * 0xff;
        let clear = ((under & CLEAR) >> 6) * 0xff;
        // The first opaque sprite claims a pixel even if the background hides it.
        let opaque = self.opaque & allowed & !claimed;
        let shown = if behind { opaque & clear } else { opaque };
        *pixels = ((under & !shown) | (self.color & shown) | (opaque & CLAIMED)).to_le_bytes();
        opaque & !clear
    }
}

/// Sprite tiles as they were last shown, in color and already flipped.
pub(super) struct SpriteSheet {
    keys: Box<[u16; 256]>,
    tiles: Box<[[Strip; 8]; 256]>,
}

impl SpriteSheet {
    const UNKNOWN: u16 = u16::MAX;

    fn new() -> Self {
        let strip = Strip {
            color: 0,
            opaque: 0,
        };
        Self {
            keys: boxed(Self::UNKNOWN),
            tiles: boxed([strip; 8]),
        }
    }

    fn forget(&mut self) {
        self.keys.fill(Self::UNKNOWN);
    }

    /// The rows of a tile with the palette and the flips of an attribute byte.
    /// Paint it unless it is still there.
    #[inline(always)]
    pub(super) fn tile(&mut self, ppu: &Ppu, high: bool, name: u8, attr: u8) -> &[Strip; 8] {
        let style = attr >> 6 << 2 | attr & 3 | if high { 16 } else { 0 };
        let key = u16::from(style) << 8 | u16::from(name);
        let place = usize::from(name ^ style << 1);
        if self.keys[place] != key {
            self.keys[place] = key;
            self.tiles[place] = ppu.paint_sprite(high, name, attr);
        }
        &self.tiles[place]
    }
}

/// Both planes of a row of a sprite's tile, flipped from left to right if its
/// attribute byte says so.
#[inline(always)]
pub(super) fn sprite_planes(tile: &[u8; 16], y: usize, attr: u8) -> [u64; 2] {
    [y & 7, y & 7 | 8].map(|byte| {
        let pixels = spread(tile[byte]);
        if attr & 0x40 == 0 {
            pixels
        } else {
            pixels.swap_bytes()
        }
    })
}

impl Ppu {
    pub(super) fn setup(&self) -> Setup {
        Setup {
            ctrl: self.ctrl & 0x38,
            mask: self.mask & 0x1f,
            palette: self.palette,
            patterns: self.board.patterns(),
        }
    }

    /// A palette entry as the mask register lets it through.
    #[inline(always)]
    fn color(&self, index: usize) -> u64 {
        let shown = if self.mask & 1 == 0 { 0x3f } else { 0x30 };
        u64::from(self.palette[index & 31] & shown) * EACH
    }

    /// Eight pixels without background.
    pub(super) fn backdrop(&self) -> [u8; 8] {
        (self.color(0) | CLEAR).to_le_bytes()
    }

    /// The four background palettes. Color zero of each is the backdrop.
    #[inline]
    pub(super) fn background_colors(&self) -> [Colors; 4] {
        let backdrop = self.color(0) | CLEAR;
        let group = |first: usize| {
            let [one, two, three] = [1, 2, 3].map(|i| self.color(first + i));
            Colors::new([backdrop, one, two, three])
        };
        [group(0), group(4), group(8), group(12)]
    }

    /// A tile of a sprite in color and already flipped.
    #[cold]
    fn paint_sprite(&self, high: bool, name: u8, attr: u8) -> [Strip; 8] {
        let colors = self.sprite_colors(4 | attr & 3);
        let tile = self.board.tile(high, name);
        let turn = if attr & 0x80 == 0 { 0 } else { 7 };
        std::array::from_fn(|y| {
            let [lo, hi] = sprite_planes(tile, y ^ turn, attr);
            Strip::new(lo, hi, &colors)
        })
    }

    /// Any group of four palette entries for a sprite. Groups 4 to 7 are its own.
    pub(super) fn sprite_colors(&self, group: u8) -> Colors {
        let first = usize::from(group) * 4;
        let [one, two, three] = [1, 2, 3].map(|i| self.color(first + i));
        Colors::new([0, one, two, three])
    }
}
