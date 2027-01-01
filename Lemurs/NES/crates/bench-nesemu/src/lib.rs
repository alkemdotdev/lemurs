//! Shared host for NES benchmarks and diagnostic cartridges.
pub mod libretro;

/// Controller and RAM signature shared by speed trials and untimed pixel checks.
pub mod markers {
    pub const WARM: u32 = 24;
    pub const PAD_A: u8 = 1;

    pub fn expected(n: u32) -> [u8; 6] {
        let n = u64::from(n);
        [
            n as u8,
            (n >> 8) as u8,
            0x4c,
            0x4d,
            PAD_A,
            (n * (n + 1) / 2 + 17 * n) as u8,
        ]
    }
}
