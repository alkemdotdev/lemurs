//! Diagnostic-only capture. Copy the requested crop while the core still owns
//! the frame. Keep the negotiated packed RGB layout and mask unused bits.
use super::{Retro, picture};
use anyhow::{Context, Result, ensure};

pub(super) struct Crop {
    x: usize,
    y: usize,
    width: usize,
    height: usize,
    pixels: Vec<u32>,
}

impl Crop {
    fn new(x: usize, y: usize, width: usize, height: usize) -> Result<Self> {
        ensure!(
            (1..=256).contains(&width)
                && x <= 256 - width
                && (1..=240).contains(&height)
                && y <= 240 - height,
            "crop must fit inside the 256 × 240 picture"
        );
        Ok(Self {
            x,
            y,
            width,
            height,
            pixels: Vec::with_capacity(width * height),
        })
    }

    pub(super) fn capture(&mut self, color: impl Fn(usize, usize) -> u32) {
        for y in self.y..self.y + self.height {
            for x in self.x..self.x + self.width {
                self.pixels.push(color(x, y));
            }
        }
    }
}

impl Retro {
    /// Run one diagnostic frame and return row-major packed pixels. Decode
    /// with video_format(). Normal measurements never request a crop.
    pub fn run_with_crop(
        &mut self,
        pad: u8,
        x: usize,
        y: usize,
        width: usize,
        height: usize,
    ) -> Result<Vec<u32>> {
        let crop = Crop::new(x, y, width, height)?;
        self.advance(pad, false, Some(Box::new(crop)))?;
        let crop = picture().crop.take().context("missing crop")?;
        ensure!(crop.pixels.len() == width * height, "incomplete crop");
        Ok(crop.pixels)
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::libretro::Video;

    #[test]
    fn crop_rejects_empty_outside_and_overflowing_rectangles() {
        assert!(Crop::new(255, 239, 1, 1).is_ok());
        assert!(Crop::new(0, 0, 0, 1).is_err());
        assert!(Crop::new(255, 239, 1, 2).is_err());
        assert!(Crop::new(usize::MAX, 0, 2, 2).is_err());
        assert!(Crop::new(0, 0, 1, usize::MAX).is_err());
    }

    #[test]
    fn crop_uses_row_pitch_and_ignores_unused_bits() {
        let mut frame = Video {
            crop: Some(Box::new(Crop::new(254, 238, 2, 2).unwrap())),
            ..Default::default()
        };
        let mut data = vec![0u16; 260 * 240];
        for y in 238..240 {
            data[y * 260 + 254] = 0x8000 | y as u16;
            data[y * 260 + 255] = 0xffff;
        }
        // SAFETY: 260 16-bit words per line, 240 complete lines.
        unsafe { frame.observe(data.as_ptr().cast(), 256, 240, 520) };
        assert_eq!(frame.crop.unwrap().pixels, [238, 0x7fff, 239, 0x7fff]);
    }
}
