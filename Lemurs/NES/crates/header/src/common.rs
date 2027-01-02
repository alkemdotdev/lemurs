//! How many published images use each mapper.
//!
//! When two boards explain a program equally well, the one with more games is the
//! better guess. The numbers say nothing about any single game. They count the
//! header fields of 4,469 entries in the No-Intro list of January 2026, without new
//! homebrew, rounded down to a power of two.

/// The exponent of two, and the mappers with at least that many images.
#[rustfmt::skip]
const COUNTS: [(u8, &[u16]); 9] = [
    (10, &[4]),
    (9, &[1]),
    (8, &[0, 2]),
    (7, &[3]),
    (6, &[7, 11, 206]),
    (5, &[5, 19, 71, 79, 176]),
    (4, &[16, 18, 23, 66, 69, 87, 90, 148, 150, 268]),
    (3, &[9, 25, 33, 58, 59, 64, 75, 80, 83, 86, 91, 115, 118, 121, 132, 141, 177, 178, 184, 185, 189, 196, 210, 215, 227, 232, 241, 242]),
    (2, &[32, 34, 36, 45, 48, 68, 112, 114, 116, 152, 157, 159, 165, 168, 173, 226]),
];

/// The logarithm of the chance that an image uses this mapper.
pub fn log_chance(mapper: u16) -> f64 {
    let exponent = COUNTS
        .iter()
        .find(|(_, mappers)| mappers.contains(&mapper))
        .map_or(0, |&(n, _)| n);
    f64::from(exponent) * std::f64::consts::LN_2 - 8.4
}
