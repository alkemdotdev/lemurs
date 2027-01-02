//! Find out how a board wires the name tables from what the program draws.
//!
//! Play the image with a cartridge that has RAM for all four pages. Each page
//! then shows what the program wrote there last. A wiring that the program was
//! made for shows the same pictures. The wrong one lets a write to one page
//! replace a part of another page that is still on the screen.
use crate::{
    image::{Header, Wiring},
    trial::{STEP, buttons, digest},
};
use lemurs_nes_accelerator::{Machine, Options, Output};

/// Pixels that may differ before a picture counts as wrong. A program often
/// leaves a few tiles on the edge of the screen to chance.
const TOLERANCE: usize = 64;
/// The tiles on the screen.
const TILES: usize = 30 * 32;
/// A page with fewer kinds of tiles on the screen is cleared or stale.
const DRAWN: usize = 10;

/// How many pictures a wiring shows wrong.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub struct Tally {
    /// Pictures on which each page of the four was on the screen, and those on
    /// which it showed something that the program drew.
    pub shown: [u32; 4],
    pub drawn: [u32; 4],
    /// Pictures that all runs could compare.
    pub looks: u32,
    pub stacked: u32,
    pub side_by_side: u32,
    /// Kinds of tiles in the wrong parts, added up over those pictures: first as
    /// four pages show them, then as the wiring does.
    pub lost_stacked: [u32; 2],
    pub lost_side_by_side: [u32; 2],
    /// Pictures on which the two differ from each other.
    pub differ: u32,
    /// How much the differing pictures repeat one tile, in thousandths of the
    /// screen, added up over those pictures.
    pub empty_stacked: u32,
    pub empty_side_by_side: u32,
}

impl Tally {
    pub fn wrong(&self, wiring: Wiring) -> u32 {
        match wiring {
            Wiring::Stacked => self.stacked,
            Wiring::SideBySide => self.side_by_side,
            Wiring::Four => 0,
        }
    }
}

impl Tally {
    /// Why the other wiring has to be right, if the pictures prove it. The limits
    /// come from images with a known wiring. See README.md.
    pub fn reason_to_change(&self, wiring: Wiring) -> Option<&'static str> {
        let (own, lost, empty, other, filled, other_empty, pairs) = match wiring {
            Wiring::Four => return None,
            Wiring::Stacked => (
                self.stacked,
                self.lost_stacked,
                self.empty_stacked,
                self.side_by_side,
                self.lost_side_by_side,
                self.empty_side_by_side,
                [(0, 1), (2, 3)],
            ),
            Wiring::SideBySide => (
                self.side_by_side,
                self.lost_side_by_side,
                self.empty_side_by_side,
                self.stacked,
                self.lost_stacked,
                self.empty_stacked,
                [(0, 2), (1, 3)],
            ),
        };
        let mean = |sum: u32, count: u32| f64::from(sum) / f64::from(count.max(1));
        let share = |[four, wired]: [u32; 2]| f64::from(four) / f64::from(wired.max(1));
        if other == 0 && own >= 8 && 2 * own >= self.differ {
            let [four, wired] = lost.map(|sum| mean(sum, own));
            if four >= 12.0 && wired >= 5.0 && share(lost) >= 0.85 {
                return Some("one page overwrites what another one shows");
            }
            let both = pairs
                .iter()
                .map(|&(a, b)| self.drawn[a].min(self.drawn[b]))
                .max();
            let often = both.is_some_and(|both| 10 * both >= self.looks);
            let fuller = mean(other_empty, self.differ) <= mean(empty, self.differ) + 50.0;
            if often && fuller && four >= 12.0 && share(lost) >= 0.6 {
                return Some("the program draws on two pages that this wiring joins");
            }
        }
        // A program can also rely on the joined pages. The wrong wiring then
        // shows a page that nobody filled.
        let blank = mean(empty, self.differ) >= 950.0 && self.differ >= 25;
        if own == 0 && other >= 25 && blank && share(filled) <= 0.34 {
            return Some("the screen shows a page that the program never fills");
        }
        None
    }
}

struct Run {
    machine: Machine,
    colors: Vec<u8>,
    ram: [u8; 2048],
}

impl Run {
    fn new(image: &[u8], flags: u8, fill: u8) -> Result<Self, String> {
        let mut image = image.to_vec();
        image[6] = image[6] & !9 | flags;
        let options = Options {
            event_driven: true,
            ..Options::suggested(&image)?
        };
        let mut machine = Machine::load_with(&image, &options)?;
        machine.fill_name_tables(fill);
        Ok(Self {
            machine,
            colors: Vec::new(),
            ram: [0; 2048],
        })
    }

    fn step(&mut self, n: u32) -> Result<(), String> {
        let output = if n % STEP == STEP - 1 {
            Output::Full
        } else {
            Output::State
        };
        let frame = self.machine.advance([buttons(n), 0], output)?;
        self.colors.clear();
        self.colors.extend_from_slice(frame.colors);
        self.ram = *frame.ram;
        Ok(())
    }
}

impl Run {
    /// How many different tiles one page puts on the screen. Draw the next
    /// picture with the page inverted to see where it is.
    fn kinds_of_tiles(&self, page: usize, n: u32) -> Result<usize, String> {
        let pads = [buttons(n + 1), 0];
        let (mut plain, mut disturbed) = (self.machine.clone(), self.machine.clone());
        disturbed.disturb_name_table(page);
        let picture = plain.advance(pads, Output::Full)?.colors.to_vec();
        let other = disturbed.advance(pads, Output::Full)?.colors;
        Ok(kinds_where_different(&picture, other)[0] as usize)
    }
}

/// How many different tiles each of two pictures shows where they differ.
fn kinds_where_different(a: &[u8], b: &[u8]) -> [u32; 2] {
    let differ: Vec<usize> = (0..TILES).filter(|&i| tile(a, i) != tile(b, i)).collect();
    [a, b].map(|picture| {
        let digests = differ
            .iter()
            .map(|&i| digest(tile(picture, i).as_flattened()));
        let mut kinds: Vec<u64> = digests.collect();
        kinds.sort_unstable();
        kinds.dedup();
        kinds.len() as u32
    })
}

fn add(sums: &mut [u32; 2], counts: [u32; 2]) {
    sums[0] += counts[0];
    sums[1] += counts[1];
}

/// Compare the pictures of both wirings with those of four pages.
pub fn compare(image: &[u8], frames: u32) -> Result<Tally, String> {
    let [mut stacked, mut beside] = [Run::new(image, 0, 0)?, Run::new(image, 1, 0)?];
    let mut tally = Tally::default();
    // Most boards arrange the pages themselves, and then the two never differ.
    let mut started = None;
    for n in 0..frames {
        stacked.step(n)?;
        beside.step(n)?;
        if stacked.colors != beside.colors {
            started = Some(n);
            break;
        }
    }
    if started.is_none() {
        tally.looks = frames / STEP;
        return Ok(tally);
    }
    let vertical = Header::parse(image).is_ok_and(|header| header.vertical);
    let mut runs = [
        Run::new(image, 0, 0)?,
        Run::new(image, 1, 0)?,
        Run::new(image, 8 | u8::from(vertical), 0)?,
        Run::new(image, 8 | u8::from(vertical), 0xff)?,
    ];
    for n in 0..frames {
        for run in &mut runs {
            run.step(n)?;
        }
        let [stacked, beside, four, filled] = &runs;
        // A program that reads the name tables back can take another path. Its
        // pictures say nothing from then on.
        if runs.iter().any(|run| run.ram != four.ram) {
            break;
        }
        if four.colors.is_empty() {
            continue;
        }
        let wrong = |run: &Run| {
            let pixels = run.colors.iter().zip(&four.colors).zip(&filled.colors);
            pixels.filter(|((a, b), c)| b == c && a != b).count() > TOLERANCE
        };
        for page in 0..4 {
            let kinds = four.kinds_of_tiles(page, n)?;
            tally.shown[page] += u32::from(kinds > 0);
            tally.drawn[page] += u32::from(kinds >= DRAWN);
        }
        tally.looks += 1;
        if wrong(stacked) {
            tally.stacked += 1;
            add(
                &mut tally.lost_stacked,
                kinds_where_different(&four.colors, &stacked.colors),
            );
        }
        if wrong(beside) {
            tally.side_by_side += 1;
            add(
                &mut tally.lost_side_by_side,
                kinds_where_different(&four.colors, &beside.colors),
            );
        }
        tally.differ += u32::from(stacked.colors != beside.colors);
        if stacked.colors != beside.colors {
            tally.empty_stacked += emptiness(&stacked.colors);
            tally.empty_side_by_side += emptiness(&beside.colors);
        }
    }
    Ok(tally)
}

/// One tile of the screen, counted from the top left.
fn tile(picture: &[u8], i: usize) -> [[u8; 8]; 8] {
    let corner = i / 32 * 8 * 256 + i % 32 * 8;
    std::array::from_fn(|y| std::array::from_fn(|x| picture[corner + y * 256 + x]))
}

/// The share of the screen that repeats the most common tile, in thousandths. A
/// page that the program never filled repeats one tile, which need not be blank.
fn emptiness(picture: &[u8]) -> u32 {
    let mut tiles: Vec<u64> = (0..TILES)
        .map(|i| digest(tile(picture, i).as_flattened()))
        .collect();
    tiles.sort_unstable();
    let most = tiles.chunk_by(|a, b| a == b).map(<[u64]>::len).max();
    (most.unwrap_or(0) * 1000 / TILES) as u32
}
