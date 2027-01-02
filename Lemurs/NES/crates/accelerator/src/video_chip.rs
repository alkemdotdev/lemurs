//! The picture processors of arcade machines. Lean describes them in
//! `Lemurs/NES/VideoChip.lean` and `nes-codegen` prints their palettes.
use crate::board::{VIDEO_CHIPS, VideoWiring};

/// A picture stores the 6-bit code from palette memory for every chip. Ask `rgb`
/// for the color that the chip makes of it.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
#[repr(u8)]
pub enum VideoChip {
    /// The 2C02 of a home console, which sends a composite signal.
    #[default]
    Composite,
    /// The PlayChoice-10 and some Vs. games.
    Rgb2C03,
    /// Four versions of the 2C04 have the same colors in a different order.
    Rgb2C04V1,
    Rgb2C04V2,
    Rgb2C04V3,
    Rgb2C04V4,
    /// The 2C05 swaps $2000 and $2001. All versions but the first sign $2002.
    Rgb2C05V1,
    Rgb2C05V2,
    Rgb2C05V3,
    Rgb2C05V4,
}

impl VideoChip {
    /// The chip that the low half of byte 13 names for a Vs. System.
    pub(crate) fn of_vs(number: u8) -> Option<Self> {
        Some(match number {
            0 => Self::Rgb2C03,
            2 => Self::Rgb2C04V1,
            3 => Self::Rgb2C04V2,
            4 => Self::Rgb2C04V3,
            5 => Self::Rgb2C04V4,
            8 => Self::Rgb2C05V1,
            9 => Self::Rgb2C05V2,
            10 => Self::Rgb2C05V3,
            11 => Self::Rgb2C05V4,
            _ => return None,
        })
    }

    #[inline]
    pub(crate) fn wiring(self) -> &'static VideoWiring {
        &VIDEO_CHIPS[self as usize]
    }

    /// Red, green and blue for a code of `Frame::colors` and the `Frame::emphasis`
    /// of the same pixel. `None` for a 2C02, whose colors depend on the television.
    /// On these chips an emphasis bit turns its own output fully on.
    pub fn rgb(self, code: u8, emphasis: u8) -> Option<[u8; 3]> {
        let wiring = self.wiring();
        let color = wiring.colors[usize::from(code & 63)];
        wiring.rgb.then(|| {
            [(6, 1), (3, 2), (0, 4)].map(|(shift, bit)| {
                if emphasis & bit != 0 {
                    255
                } else {
                    (255 * (color >> shift & 7) / 7) as u8
                }
            })
        })
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn colors_follow_the_documented_tables() {
        assert_eq!(VideoChip::Composite.rgb(0x16, 0), None);
        assert_eq!(VideoChip::Rgb2C03.rgb(0x16, 0), Some([255, 0, 0]));
        assert_eq!(VideoChip::Rgb2C04V1.rgb(0x00, 0), Some([255, 182, 182]));
        assert_eq!(VideoChip::Rgb2C04V4.rgb(0x3f, 0), Some([36, 72, 0]));
        assert_eq!(VideoChip::Rgb2C05V2.rgb(0x0f, 2), Some([0, 255, 0]));
        assert_eq!(VideoChip::Rgb2C05V2.wiring().signature, 0x3d);
    }
}
