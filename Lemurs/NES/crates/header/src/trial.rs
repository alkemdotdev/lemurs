//! Boot an image for some seconds and write down what the run shows.
use lemurs_nes_accelerator::{AREA, Machine, Options, Output, watch::Notes};

/// Pictures between two that the trial looks at.
pub const STEP: u32 = 8;
const WIDTH: usize = 256;
/// A program that ran this many instructions from open space will not come back.
const LOST: u32 = 200;

/// Buttons as the console reads them, A in the lowest bit.
const A: u8 = 1;
const START: u8 = 8;
const RIGHT: u8 = 0x80;
const DOWN: u8 = 0x20;

/// Every trial plays the same inputs. Leave the title alone, press Start a few
/// times, then walk, jump and try the menus.
pub fn buttons(frame: u32) -> u8 {
    let start = if frame >= 120 && frame % 75 < 5 {
        START
    } else {
        0
    };
    if frame < 420 {
        return start;
    }
    let walk = match frame / 64 % 4 {
        0..=2 => RIGHT,
        _ => DOWN,
    };
    let jump = if frame % 40 < 12 { A } else { 0 };
    start | walk | jump
}

/// What one look at the screen shows.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Look {
    pub frame: u32,
    /// A digest of the picture and one of the console's RAM.
    pub picture: u64,
    pub ram: u64,
    pub colors: u32,
    /// How much more often the color changes on the edges of tiles than inside
    /// them. Around 1 for drawings, and high for tiles in a random order.
    pub seams: f32,
}

#[derive(Clone, Debug)]
pub struct Trial {
    /// Pictures that the run completed.
    pub frames: u32,
    /// Why the run ended early.
    pub stop: Option<String>,
    pub looks: Vec<Look>,
    pub notes: Notes,
    /// The last picture as color codes.
    pub last: Vec<u8>,
}

/// A sign that the program does not run.
#[derive(Clone, Debug, PartialEq, Eq)]
pub enum Trouble {
    /// The processor stopped, or the program left its memory.
    Stopped(String),
    /// Every picture has a single color.
    Blank,
    /// Neither the pictures nor the RAM change after the first third.
    Frozen,
}

impl std::fmt::Display for Trouble {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        match self {
            Self::Stopped(reason) => f.write_str(reason),
            Self::Blank => f.write_str("every picture stays blank"),
            Self::Frozen => f.write_str("the game freezes"),
        }
    }
}

impl Trial {
    pub fn trouble(&self) -> Option<Trouble> {
        if let Some(reason) = &self.stop {
            return Some(Trouble::Stopped(reason.clone()));
        }
        if self.looks.iter().all(|look| look.colors <= 1) {
            return Some(Trouble::Blank);
        }
        let third = self.looks.len() / 3;
        let still = |same: fn(&Look) -> u64| {
            let end = self.looks.last().map(same);
            self.looks
                .iter()
                .skip(third)
                .all(|look| Some(same(look)) == end)
        };
        (still(|look| look.picture) && still(|look| look.ram)).then_some(Trouble::Frozen)
    }

    /// The looks at the first pictures, to compare runs of different lengths.
    pub fn first(&self, frames: u32) -> Self {
        let looks = self.looks.iter().take_while(|look| look.frame < frames);
        Self {
            looks: looks.copied().collect(),
            ..self.clone()
        }
    }

    /// How many different pictures the looks found.
    pub fn pictures(&self) -> usize {
        let mut pictures: Vec<u64> = self.looks.iter().map(|look| look.picture).collect();
        pictures.sort_unstable();
        pictures.dedup();
        pictures.len()
    }

    /// The share of blank pictures.
    pub fn blank(&self) -> f64 {
        let blank = self.looks.iter().filter(|look| look.colors <= 1).count();
        blank as f64 / self.looks.len().max(1) as f64
    }

    /// The median of the seams on pictures with something to see.
    pub fn seams(&self) -> f64 {
        let drawn = self.looks.iter().filter(|look| look.colors > 2);
        let mut seams: Vec<f32> = drawn.map(|look| look.seams).collect();
        seams.sort_by(f32::total_cmp);
        seams.get(seams.len() / 2).copied().unwrap_or(3.0).into()
    }

    /// Two runs with equal digests showed the same pictures.
    pub fn digest(&self) -> u64 {
        let pictures = self
            .looks
            .iter()
            .flat_map(|look| look.picture.to_le_bytes());
        digest(&pictures.collect::<Vec<u8>>())
    }
}

/// FNV-1a over eight bytes at a time.
pub fn digest(bytes: &[u8]) -> u64 {
    let (words, rest) = bytes.as_chunks::<8>();
    let mix = |h: u64, word: u64| {
        (h ^ word)
            .wrapping_mul(0x0000_0100_0000_01b3)
            .rotate_left(23)
    };
    let h = words
        .iter()
        .fold(0xcbf2_9ce4_8422_2325, |h, &w| mix(h, u64::from_le_bytes(w)));
    rest.iter().fold(h, |h, &b| mix(h, b.into()))
}

/// Color changes between neighbors, counted by the position of the second one
/// in its tile. The busiest position against the mean of the others.
fn seams(picture: &[u8]) -> f32 {
    let mut across = [0u32; 8];
    let mut down = [0u32; 8];
    for (y, row) in picture.as_chunks::<WIDTH>().0.iter().enumerate() {
        for x in 8..WIDTH {
            across[x % 8] += u32::from(row[x] != row[x - 1]);
        }
        if y >= 8 {
            let above = &picture[(y - 1) * WIDTH..][..WIDTH];
            down[y % 8] += row
                .iter()
                .zip(above)
                .map(|(a, b)| u32::from(a != b))
                .sum::<u32>();
        }
    }
    let ratio = |counts: [u32; 8]| {
        let most = counts.iter().copied().max().unwrap_or(0);
        let rest = counts.iter().sum::<u32>() - most;
        // Too few edges say nothing.
        if rest < 700 {
            1.0
        } else {
            most as f32 * 7.0 / rest as f32
        }
    };
    (ratio(across) * ratio(down)).sqrt()
}

fn look(frame: u32, colors: &[u8], ram: &[u8]) -> Look {
    let seen = colors.iter().fold(0u64, |seen, &c| seen | 1 << (c & 63));
    Look {
        frame,
        picture: digest(colors),
        ram: digest(ram),
        colors: seen.count_ones(),
        seams: seams(colors),
    }
}

/// Play `frames` pictures on the console that the engine suggests. An image that
/// it rejects gives its reason.
pub fn run(image: &[u8], frames: u32) -> Result<Trial, String> {
    let options = Options {
        event_driven: true,
        ..Options::suggested(image)?
    };
    let mut machine = Machine::load_with(image, &options)?;
    machine.watch();
    let mut trial = Trial {
        frames: 0,
        stop: None,
        looks: Vec::with_capacity((frames / STEP) as usize),
        notes: Notes::default(),
        last: vec![15; AREA],
    };
    while trial.frames < frames {
        let n = trial.frames;
        let shown = n % STEP == STEP - 1;
        let output = if shown { Output::Full } else { Output::State };
        match machine.advance([buttons(n), 0], output) {
            Ok(frame) if shown => {
                trial.looks.push(look(n, frame.colors, frame.ram));
                trial.last.copy_from_slice(frame.colors);
            }
            Ok(_) => {}
            Err(reason) => {
                trial.stop = Some(reason);
                break;
            }
        }
        trial.frames += 1;
        if machine.notes().is_some_and(|notes| notes.wild_steps > LOST) {
            trial.stop = Some("the program runs where no memory answers".into());
            break;
        }
    }
    trial.notes = machine.notes().cloned().unwrap_or_default();
    Ok(trial)
}
