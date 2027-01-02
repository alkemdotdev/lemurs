//! Color codes and emphasis to pixels. A row that looks like it did in the
//! last picture keeps its pixels.
use crate::options::Palette;
use lemurs_nes_accelerator::VideoChip;
use lemurs_nes_tetanes::Frame;

pub const WIDTH: usize = 256;
pub const HEIGHT: usize = 240;

type Rgb = [u8; 3];
/// 64 colors under each of the 8 emphasis settings.
pub type Colors = [Rgb; 512];

pub trait Pixel: Copy + Default + PartialEq {
    fn new(color: Rgb) -> Self;
}

impl Pixel for u32 {
    fn new([r, g, b]: Rgb) -> Self {
        u32::from_be_bytes([0, r, g, b])
    }
}

impl Pixel for u16 {
    fn new(color: Rgb) -> Self {
        let scale = |v: u8, max: u32| ((u32::from(v) * max + 127) / 255) as u16;
        scale(color[0], 31) << 11 | scale(color[1], 63) << 5 | scale(color[2], 31)
    }
}

pub struct Screen<P> {
    /// Two neighbors at a time, by emphasis and then by both color codes.
    pairs: Box<[[[P; 2]; 4096]]>,
    pixels: Vec<P>,
    colors: Vec<u8>,
    /// Out of date while `tint` names the emphasis of every pixel.
    emphasis: Vec<u8>,
    tint: Option<u8>,
}

impl<P: Pixel> Screen<P> {
    pub fn new(colors: &Colors) -> Self {
        let pair =
            |bank: usize, i: usize| [i & 63, i >> 6].map(|color| P::new(colors[bank << 6 | color]));
        Self {
            pairs: (0..8)
                .map(|bank| std::array::from_fn(|i| pair(bank, i)))
                .collect(),
            pixels: vec![P::default(); WIDTH * HEIGHT],
            // No color code is 255, so every row counts as new at first.
            colors: vec![u8::MAX; WIDTH * HEIGHT],
            emphasis: vec![u8::MAX; WIDTH * HEIGHT],
            tint: None,
        }
    }

    /// Every byte of `emphasis` must equal `tint` if there is one.
    pub fn show(&mut self, colors: &[u8], emphasis: &[u8], tint: Option<u8>) {
        if let Some(tint) = tint {
            return self.show_tinted(colors, tint);
        }
        if let Some(old) = self.tint.take() {
            self.emphasis.fill(old);
        }
        let old = (self.colors.as_chunks_mut::<WIDTH>().0.iter_mut())
            .zip(self.emphasis.as_chunks_mut::<WIDTH>().0);
        let new = (colors.as_chunks::<WIDTH>().0.iter()).zip(emphasis.as_chunks::<WIDTH>().0);
        let rows = self.pixels.as_chunks_mut::<WIDTH>().0.iter_mut();
        for ((row, old), new) in rows.zip(old).zip(new) {
            if old.0 == new.0 && old.1 == new.1 {
                continue;
            }
            (*old.0, *old.1) = (*new.0, *new.1);
            for ((p, color), e) in row.iter_mut().zip(new.0).zip(new.1) {
                *p = self.pairs[usize::from(e & 7)][usize::from(color & 63)][0];
            }
        }
    }

    /// Nearly every picture has one emphasis, so only its colors can differ.
    fn show_tinted(&mut self, colors: &[u8], tint: u8) {
        if self.tint != Some(tint) {
            self.tint = Some(tint);
            self.colors.fill(u8::MAX);
        }
        let pairs = &self.pairs[usize::from(tint & 7)];
        let old = self.colors.as_chunks_mut::<WIDTH>().0.iter_mut();
        let rows = self.pixels.as_chunks_mut::<WIDTH>().0.iter_mut();
        for ((row, old), new) in rows.zip(old).zip(colors.as_chunks::<WIDTH>().0) {
            if old != new {
                *old = *new;
                convert(row, new, pairs);
            }
        }
    }

    pub fn pixels(&self) -> &[P] {
        &self.pixels
    }
}

fn convert<P: Pixel>(row: &mut [P; WIDTH], colors: &[u8; WIDTH], pairs: &[[P; 2]; 4096]) {
    for (out, colors) in (row.as_chunks_mut::<8>().0.iter_mut()).zip(colors.as_chunks::<8>().0) {
        // Squeeze both colors of each pair into twelve bits.
        let word = u64::from_le_bytes(*colors);
        let index = word & 0x003f_003f_003f_003f | word >> 2 & 0x0fc0_0fc0_0fc0_0fc0;
        for (i, out) in out.as_chunks_mut::<2>().0.iter_mut().enumerate() {
            *out = pairs[(index >> (16 * i)) as usize & 4095];
        }
    }
}

/// An arcade chip sends its own colors. For a home console, `choice` decides and
/// `custom` holds the bytes of a .pal file. Without a valid one, use the default.
pub fn palette(chip: VideoChip, choice: Palette, custom: Option<&[u8]>) -> Colors {
    if chip.rgb(0, 0).is_some() {
        let color = |i: usize| chip.rgb((i & 63) as u8, (i >> 6) as u8);
        return std::array::from_fn(|i| color(i).expect("an RGB chip"));
    }
    match (choice, custom) {
        (Palette::Composite, _) => std::array::from_fn(composite),
        (Palette::Custom, Some(file)) if matches!(file.len(), 192 | 1536) => {
            let file = file.as_chunks::<3>().0;
            std::array::from_fn(|i| match file.get(i) {
                Some(&color) => color,
                // A file of 64 colors. Darken the channels that emphasis does not name.
                None => std::array::from_fn(|channel| {
                    let dim = i >> 6 & !(1 << channel) != 0;
                    let level = f32::from(file[i & 63][channel]);
                    (if dim { level * 0.816 } else { level }) as u8
                }),
            })
        }
        _ => {
            let table = Frame::NTSC_PALETTE.as_chunks::<3>().0;
            std::array::from_fn(|i| table[i])
        }
    }
}

/// Decode one period of the video signal. Voltages and phases come from
/// <https://www.nesdev.org/wiki/NTSC_video>.
fn composite(i: usize) -> Rgb {
    const LOW: [f32; 4] = [0.228, 0.312, 0.552, 0.880];
    const HIGH: [f32; 4] = [0.616, 0.840, 1.100, 1.100];
    const DIM_LOW: [f32; 4] = [0.192, 0.256, 0.448, 0.712];
    const DIM_HIGH: [f32; 4] = [0.500, 0.676, 0.896, 0.896];
    let (hue, level, emphasis) = (i & 15, i >> 4 & 3, i >> 6);
    // Colors $xE and $xF are black at every level.
    let level = if hue > 13 { 1 } else { level };
    let [mut y, mut u, mut v] = [0.; 3];
    for phase in 0..12 {
        let wave = |color: usize| (color + phase) % 12 < 6;
        let high = hue == 0 || (hue < 13 && wave(hue));
        let dim = hue < 14
            && ((emphasis & 1 != 0 && wave(0))
                || (emphasis & 2 != 0 && wave(4))
                || (emphasis & 4 != 0 && wave(8)));
        let volts = match (high, dim) {
            (false, false) => LOW[level],
            (false, true) => DIM_LOW[level],
            (true, false) => HIGH[level],
            (true, true) => DIM_HIGH[level],
        };
        let signal = (volts - LOW[1]) / (HIGH[3] - LOW[1]) / 12.;
        // A color is high for half a period around phase 2.5 - hue. Color 8 is the
        // reference burst at 180 degrees, and each later hue adds 30.
        let angle = (0.5 - phase as f32) * std::f32::consts::TAU / 12.;
        y += signal;
        u += signal * 2. * angle.cos();
        v += signal * 2. * angle.sin();
    }
    let rgb = [y + 1.140 * v, y - 0.395 * u - 0.581 * v, y + 2.032 * u];
    rgb.map(|c| (c.clamp(0., 1.) * 255.).round() as u8)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn reused_rows_equal_a_fresh_conversion() {
        let table = palette(VideoChip::Composite, Palette::Pixellate, None);
        let mut screen = Screen::<u32>::new(&table);
        let mut narrow = Screen::<u16>::new(&table);
        let mut seed = 1u32;
        let mut below = |n: usize| {
            seed = seed.wrapping_mul(1_664_525).wrapping_add(1_013_904_223);
            (seed >> 8) as usize % n
        };
        let (mut colors, mut emphasis) = (vec![15; 61440], vec![0; 61440]);
        for _ in 0..300 {
            let length = [0, 1, 9, 256, 4000][below(5)];
            let (start, value) = (below(61440 - length), below(64) as u8);
            if below(6) == 0 {
                emphasis.fill(value & 7);
            } else if below(2) == 0 {
                colors[start..start + length].fill(value);
            } else {
                emphasis[start..start + length].fill(value & 7);
            }
            // The engine may not know that a picture has one emphasis.
            let same = emphasis.iter().all(|&e| e == emphasis[0]);
            let tint = (same && below(4) != 0).then_some(emphasis[0]);
            screen.show(&colors, &emphasis, tint);
            narrow.show(&colors, &emphasis, tint);
            for i in 0..61440 {
                let color = table[usize::from(emphasis[i]) << 6 | usize::from(colors[i])];
                assert_eq!(screen.pixels()[i], u32::new(color), "pixel {i}");
                assert_eq!(narrow.pixels()[i], u16::new(color), "pixel {i}");
            }
        }
    }

    #[test]
    fn composite_colors_have_the_right_hue() {
        let table = palette(VideoChip::Composite, Palette::Composite, None);
        let strongest = |i: usize| (0..3).max_by_key(|&c| table[i][c]).unwrap();
        assert_eq!([0x16, 0x1a, 0x12].map(strongest), [0, 1, 2]);
        assert_eq!(table[0x0f], [0; 3]);
        assert_eq!(table[0x30], [255; 3]);
        assert!(table[0x10].iter().all(|&c| c.abs_diff(table[0x10][0]) <= 1));
    }

    #[test]
    fn a_custom_palette_needs_a_known_size() {
        let file: Vec<u8> = (0..192).map(|i| i as u8).collect();
        let table = palette(VideoChip::Composite, Palette::Custom, Some(&file));
        assert_eq!(table[1], [3, 4, 5]);
        let default = palette(VideoChip::Composite, Palette::Pixellate, None);
        assert!(palette(VideoChip::Composite, Palette::Custom, Some(&file[1..])) == default);
        assert!(palette(VideoChip::Composite, Palette::Custom, None) == default);
    }
}
