//! Draw the same moments from several engines as one PNG, for private review.
//! Each engine has a row and each moment a column.
use crate::recording::Recording;
use anyhow::Result;
use std::{fs::File, io::BufWriter, path::Path};

const WIDTH: usize = 256;
const HEIGHT: usize = 240;
const GAP: usize = 4;
/// Marks a moment that an engine never reached.
const MISSING: [u8; 3] = [255, 0, 255];
const BACKGROUND: [u8; 3] = [96, 96, 96];

/// Usual display colors for the 64 codes. They only help the reader.
const PALETTE: [u32; 64] = [
    0x626262, 0x001fb2, 0x2404c8, 0x5200b2, 0x730076, 0x800024, 0x730b00, 0x522800, 0x244400,
    0x005700, 0x005c00, 0x005324, 0x003c76, 0x000000, 0x000000, 0x000000, 0xababab, 0x0d57ff,
    0x4b30ff, 0x8a13ff, 0xbc08d6, 0xd21269, 0xc72e00, 0x9d5400, 0x607b00, 0x209800, 0x00a300,
    0x009942, 0x007db4, 0x000000, 0x000000, 0x000000, 0xffffff, 0x53aeff, 0x9085ff, 0xd365ff,
    0xff57ff, 0xff5dcf, 0xff7757, 0xfa9e00, 0xbdc700, 0x7ae700, 0x43f611, 0x26ef7e, 0x2cd5f6,
    0x4e4e4e, 0x000000, 0x000000, 0xffffff, 0xb6e1ff, 0xced1ff, 0xe9c3ff, 0xffbcff, 0xffbdf4,
    0xffc6c3, 0xffd59a, 0xe9e681, 0xcef481, 0xb6fb9a, 0xa9fac3, 0xa9f0f4, 0xb8b8b8, 0x000000,
    0x000000,
];

/// Show these script frames of each recording.
pub fn write(path: &Path, rows: &[&Recording], at: &[u32]) -> Result<()> {
    let width = at.len() * (WIDTH + GAP) + GAP;
    let height = rows.len() * (HEIGHT + GAP) + GAP;
    let mut pixels = BACKGROUND.repeat(width * height);
    for (row, recording) in rows.iter().enumerate() {
        for (column, &frame) in at.iter().enumerate() {
            let (left, top) = (GAP + column * (WIDTH + GAP), GAP + row * (HEIGHT + GAP));
            let picture = recording.picture(i64::from(frame));
            for y in 0..HEIGHT {
                for x in 0..WIDTH {
                    let color = picture.map_or(MISSING, |picture| {
                        let [_, r, g, b] =
                            PALETTE[usize::from(picture[y * WIDTH + x] & 63)].to_be_bytes();
                        [r, g, b]
                    });
                    let start = ((top + y) * width + left + x) * 3;
                    pixels[start..start + 3].copy_from_slice(&color);
                }
            }
        }
    }
    let file = BufWriter::new(File::create(path)?);
    let mut encoder = png::Encoder::new(file, width as u32, height as u32);
    encoder.set_color(png::ColorType::Rgb);
    encoder.set_depth(png::BitDepth::Eight);
    encoder.write_header()?.write_image_data(&pixels)?;
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::recording::{Meta, digest};
    use std::collections::HashMap;

    #[test]
    fn a_missing_moment_is_marked_instead_of_left_out() {
        let picture = vec![0x20; WIDTH * HEIGHT];
        let key = digest(&[&picture]);
        let recording = Recording {
            meta: Meta {
                colors: vec![key],
                ..Meta::default()
            },
            pictures: HashMap::from([(key, picture)]),
        };
        let dir = tempfile::tempdir().unwrap();
        let path = dir.path().join("sheet.png");
        write(&path, &[&recording], &[0, 5]).unwrap();
        let decoder = png::Decoder::new(std::io::BufReader::new(File::open(path).unwrap()));
        let mut reader = decoder.read_info().unwrap();
        let mut pixels = vec![0; reader.output_buffer_size().unwrap()];
        let info = reader.next_frame(&mut pixels).unwrap();
        assert_eq!((info.width, info.height), (524, 248));
        let at = |x: usize, y: usize| &pixels[(y * 524 + x) * 3..][..3];
        assert_eq!(at(0, 0), BACKGROUND);
        assert_eq!(at(4, 4), [255, 255, 255]);
        assert_eq!(at(264, 4), MISSING);
    }
}
