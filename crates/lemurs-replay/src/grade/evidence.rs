use std::num::NonZeroU64;
use thiserror::Error;

#[derive(Debug, PartialEq, Eq, Error)]
pub enum EvidenceError {
    #[error("cannot read {bytes} bytes at offset {offset} in {len} bytes")]
    Memory {
        offset: usize,
        bytes: usize,
        len: usize,
    },
    #[error("invalid crop {region:?} for {len} pixels at {stride} pixels per row")]
    Crop {
        region: Region,
        len: usize,
        stride: usize,
    },
    #[error("{source_name} reports {observed}, expected {expected}")]
    Conflict {
        source_name: &'static str,
        expected: bool,
        observed: bool,
    },
}

/// Read contiguous bytes without wrapping, padding or picking a byte order.
pub fn read<const N: usize>(memory: &[u8], offset: usize) -> Result<[u8; N], EvidenceError> {
    memory
        .get(offset..)
        .and_then(|tail| tail.first_chunk::<N>())
        .filter(|_| N > 0)
        .copied()
        .ok_or(EvidenceError::Memory {
            offset,
            bytes: N,
            len: memory.len(),
        })
}

/// A nonempty rectangle in native pixel coordinates measured from the top left.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct Region {
    pub x: usize,
    pub y: usize,
    pub width: usize,
    pub height: usize,
}

impl Region {
    /// Borrow pixels in row order. One element is one whole pixel, e.g.
    /// `[u8; 4]` for RGBA or `u16` for a raw palette value with emphasis.
    pub fn pixels<P>(
        self,
        pixels: &[P],
        stride: usize,
    ) -> Result<impl Iterator<Item = &P>, EvidenceError> {
        let fits = |start: usize, length: usize, bound: usize| {
            length > 0 && start.checked_add(length).is_some_and(|end| end <= bound)
        };
        if stride == 0
            || !pixels.len().is_multiple_of(stride)
            || !fits(self.x, self.width, stride)
            || !fits(self.y, self.height, pixels.len() / stride)
        {
            return Err(EvidenceError::Crop {
                region: self,
                len: pixels.len(),
                stride,
            });
        }
        Ok(pixels
            .chunks_exact(stride)
            .skip(self.y)
            .take(self.height)
            .flat_map(move |row| &row[self.x..self.x + self.width]))
    }
}

/// Require another observation of the same event on both hits and misses.
pub fn agree(
    source_name: &'static str,
    expected: bool,
    observed: bool,
) -> Result<bool, EvidenceError> {
    if expected != observed {
        return Err(EvidenceError::Conflict {
            source_name,
            expected,
            observed,
        });
    }
    Ok(expected)
}

/// Call once per completed frame. A miss resets the streak.
#[derive(Debug)]
pub struct Consecutive {
    required: NonZeroU64,
    count: u64,
}

impl Consecutive {
    pub fn new(required: NonZeroU64) -> Self {
        Self { required, count: 0 }
    }

    pub fn observe(&mut self, hit: bool) -> bool {
        self.count = if hit { self.count.saturating_add(1) } else { 0 };
        self.count >= self.required.get()
    }
}
