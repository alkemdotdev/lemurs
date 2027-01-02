//! The console that an image asks for. Mirrors `Lemurs/NES/Region.lean`, which
//! lists the differences and their sources.
use std::str::FromStr;

/// The variants index the generated tables.
#[derive(Debug, Clone, Copy, Default, PartialEq, Eq)]
pub enum Region {
    /// A 2A03 and a 2C02.
    #[default]
    Ntsc,
    /// A 2A07 and a 2C07.
    Pal,
    /// A famiclone that plays NTSC games on a 50 Hz television.
    Dendy,
}

impl Region {
    pub const ALL: [Self; 3] = [Self::Ntsc, Self::Pal, Self::Dendy];

    /// Byte 12 of NES 2.0. A game for several regions starts on an NTSC console.
    pub(crate) fn from_timing(byte: u8) -> Self {
        match byte & 3 {
            1 => Self::Pal,
            3 => Self::Dendy,
            _ => Self::Ntsc,
        }
    }

    /// CPU cycles in the longest picture, rounded up.
    #[cfg(test)]
    pub(crate) fn picture_cycles(self) -> u32 {
        match self {
            Self::Ntsc => 29_781,
            Self::Pal => 33_248,
            Self::Dendy => 35_464,
        }
    }
}

impl FromStr for Region {
    type Err = String;

    fn from_str(text: &str) -> Result<Self, String> {
        match text {
            "ntsc" => Ok(Self::Ntsc),
            "pal" => Ok(Self::Pal),
            "dendy" => Ok(Self::Dendy),
            _ => Err(format!(
                "unknown region '{text}', expected ntsc, pal or dendy"
            )),
        }
    }
}

/// How the dots of the video chip fall into CPU cycles. A cycle lasts three dots.
/// On PAL every fifth one lasts four, so five of them take 16.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub(crate) struct Ratio {
    pal: bool,
}

impl Ratio {
    pub(crate) fn new(region: Region) -> Self {
        Self {
            pal: region == Region::Pal,
        }
    }

    /// Whether every cycle lasts three dots.
    #[inline(always)]
    pub(crate) fn is_even(self) -> bool {
        !self.pal
    }

    /// Whether cycle `cycle` lasts four dots. Two come before its bus access.
    #[inline(always)]
    pub(crate) fn has_fourth_dot(self, cycle: u64) -> bool {
        self.pal && cycle % 5 == 4
    }

    /// Fourth dots in the first `cycles` cycles.
    #[inline(always)]
    pub(crate) fn fourth_dots(self, cycles: u64) -> u64 {
        if self.pal { cycles / 5 } else { 0 }
    }

    /// The most dots in one cycle.
    pub(crate) fn longest_cycle(self) -> u32 {
        if self.pal { 4 } else { 3 }
    }

    /// Dots in the next `cycles` cycles from the start of cycle `from`.
    #[inline(always)]
    pub(crate) fn dots_in(self, from: u64, cycles: u32) -> u32 {
        if self.pal {
            3 * cycles + ((from % 5) as u32 + cycles) / 5
        } else {
            3 * cycles
        }
    }

    /// Whole cycles that fit into the next `dots` dots from the start of cycle
    /// `from`.
    #[inline(always)]
    pub(crate) fn cycles_in(self, from: u64, dots: u32) -> u32 {
        if self.pal {
            let done = from % 5;
            ((5 * (u64::from(dots) + 3 * done) + 4) / 16 - done) as u32
        } else {
            dots / 3
        }
    }

    /// Falling edges of M2 after dot `from`, up to dot `to`. Dots count from the
    /// start of cycle zero.
    #[inline]
    pub(crate) fn edges(self, from: u64, to: u64) -> u64 {
        if self.pal {
            ((5 * to + 4) / 16).saturating_sub((5 * from + 4) / 16)
        } else {
            (to / 3).saturating_sub(from / 3)
        }
    }

    /// Cycles after which the pattern of dots repeats.
    pub(crate) fn pattern(self) -> u32 {
        if self.pal { 5 } else { 1 }
    }
}

impl Default for Ratio {
    fn default() -> Self {
        Self::new(Region::Ntsc)
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn whole_spans_agree_with_single_cycles() {
        for region in Region::ALL {
            let ratio = Ratio::new(region);
            for from in 0..10 {
                let mut dots = 0;
                for cycles in 0..40 {
                    assert_eq!(ratio.dots_in(from, cycles), dots, "{region:?} {from}");
                    let cycle = from + u64::from(cycles);
                    let next = 3 + u32::from(ratio.has_fourth_dot(cycle));
                    assert!(next <= ratio.longest_cycle());
                    let fourth = ratio.fourth_dots(cycle) - ratio.fourth_dots(from);
                    assert_eq!(u64::from(dots), 3 * u64::from(cycles) + fourth);
                    for extra in 0..next {
                        let fit = ratio.cycles_in(from, dots + extra);
                        assert_eq!(fit, cycles, "{region:?}, {from} + {dots} + {extra} dots");
                    }
                    dots += next;
                }
            }
            // An edge ends each cycle.
            for dot in 0..200 {
                let fit = u64::from(ratio.cycles_in(0, dot));
                assert_eq!(ratio.edges(0, dot.into()), fit, "{region:?} dot {dot}");
            }
        }
    }

    #[test]
    fn two_pictures_last_as_long_as_the_reference_chart_says() {
        // https://www.nesdev.org/wiki/Cycle_reference_chart
        for (region, dots, cycles) in [
            (Region::Ntsc, 2 * 341 * 262 - 1, 59_561),
            (Region::Pal, 2 * 341 * 312, 66_495),
            (Region::Dendy, 2 * 341 * 312, 70_928),
        ] {
            assert_eq!(Ratio::new(region).cycles_in(0, dots), cycles);
            assert_eq!(region.picture_cycles(), cycles.div_ceil(2));
        }
    }
}
