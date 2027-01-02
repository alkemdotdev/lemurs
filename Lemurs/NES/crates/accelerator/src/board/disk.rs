//! The track of a Famicom disk. Mirrors `Boards/DiskTrack.lean`, which explains
//! the cells and the gaps. https://www.nesdev.org/wiki/FDS_disk_format
use std::ops::Range;

/// One side in a `.fds` file.
const SIDE: usize = 65500;
/// Cells on one side.
pub(super) const TRACK: usize = 0x13000;
const LEAD_IN: usize = 3538;
const GAP: usize = 122;
const SHORT_GAP: usize = 60;
/// Cells after a block that may hold the end of an older one.
const SETTLE: usize = 48;
/// The bit that ends a gap.
const MARK: u8 = 0x80;
const MAGIC: &[u8] = b"FDS\x1a";

/// CRC-16/KERMIT over one byte.
fn crc(sum: u16, byte: u8) -> u16 {
    (0..8).fold(sum ^ u16::from(byte), |c, _| {
        if c & 1 != 0 { c >> 1 ^ 0x8408 } else { c >> 1 }
    })
}

/// The checksum of a block and of the bit before it.
fn checksum(block: &[u8]) -> u16 {
    block.iter().fold(crc(0, MARK), |sum, &b| crc(sum, b))
}

fn byte(bytes: &[u8], at: usize) -> u8 {
    bytes.get(at).copied().unwrap_or(0)
}

/// One past the last byte that is not zero.
fn used(bytes: &[u8]) -> usize {
    bytes.iter().rposition(|&b| b != 0).map_or(0, |i| i + 1)
}

/// Where the blocks lie in some bytes, read from the start.
#[derive(Default)]
struct Cursor {
    /// The code of the block before, or zero.
    before: u8,
    /// The size of the file that the last header announced.
    file: usize,
}

impl Cursor {
    /// The size of the block here, if its code may come next.
    fn size(&self, bytes: &[u8], at: usize) -> Option<usize> {
        match (self.before, byte(bytes, at)) {
            (0, 1) => Some(56),
            (1, 2) => Some(2),
            (2 | 4, 3) => Some(16),
            (3, 4) => Some(1 + self.file),
            _ => None,
        }
    }

    fn pass(&mut self, bytes: &[u8], at: usize) {
        self.before = byte(bytes, at);
        if self.before == 3 {
            let size = [byte(bytes, at + 13), byte(bytes, at + 14)];
            self.file = u16::from_le_bytes(size).into();
        }
    }
}

/// Every block of a side. Bytes that do not follow the standard format make one more.
fn blocks(side: &[u8]) -> Vec<Range<usize>> {
    let stop = used(side);
    let (mut out, mut at) = (Vec::new(), 0);
    let mut cursor = Cursor::default();
    while at < stop {
        let Some(size) = cursor.size(side, at).filter(|n| at + n <= side.len()) else {
            break;
        };
        out.push(at..at + size);
        cursor.pass(side, at);
        at += size;
    }
    if at < stop {
        // A block that ends in its own checksum sums up to zero, and so does
        // every longer one.
        let mut last = stop;
        while last < side.len() && (1..0x100).contains(&checksum(&side[at..last])) {
            last += 1;
        }
        out.push(at..last);
    }
    out
}

fn track(side: &[u8]) -> Result<Vec<u8>, String> {
    let blocks = blocks(side);
    let size = |gap| LEAD_IN + blocks.iter().map(|b| b.len() + 3 + gap).sum::<usize>();
    let gap = if size(GAP) <= TRACK { GAP } else { SHORT_GAP };
    if size(gap) > TRACK {
        return Err("the files of a disk side do not fit on its track".into());
    }
    let mut out = vec![0; LEAD_IN];
    for block in blocks {
        let data = &side[block];
        out.push(MARK);
        out.extend(data);
        out.extend(checksum(data).to_le_bytes());
        out.resize(out.len() + gap, 0);
    }
    out.resize(TRACK, 0);
    Ok(out)
}

/// The sides of a `.fds` file with or without its 16-byte header, as tracks.
pub(super) fn tracks(image: &[u8]) -> Result<Box<[u8]>, String> {
    let data = if image.starts_with(MAGIC) {
        image.get(16..).unwrap_or_default()
    } else {
        image
    };
    let sides = data.len() / SIDE;
    if data.len() % SIDE != 0 || !(1..=255).contains(&sides) {
        return Err(format!(
            "expected from 1 to 255 disk sides of {SIDE} bytes, found {} bytes",
            data.len()
        ));
    }
    let tracks = data
        .chunks(SIDE)
        .map(track)
        .collect::<Result<Vec<_>, _>>()?;
    Ok(tracks.concat().into())
}

/// Read one track back into the layout of a `.fds` file. Stop at the first thing
/// that the drive could not read as a block.
fn side(track: &[u8]) -> Result<Vec<u8>, String> {
    let stop = used(track);
    let (mut out, mut at) = (Vec::with_capacity(SIDE), 0);
    let mut cursor = Cursor::default();
    while at < stop {
        if track[at] == 0 {
            at += 1;
            continue;
        }
        if track[at] != MARK {
            break;
        }
        let first = at + 1;
        let Some(size) = cursor.size(track, first) else {
            // The last two bytes on the track have to be the checksum of this block.
            if stop >= first + 3 && checksum(&track[first..stop]) == 0 {
                out.extend(&track[first..stop - 2]);
            }
            break;
        };
        if first + size + 2 > track.len() {
            break;
        }
        out.extend(&track[first..first + size]);
        cursor.pass(track, first);
        at = first + size + 2 + SETTLE;
    }
    if out.is_empty() && stop != 0 {
        return Err("a disk side has data, but no block that the drive could read".into());
    }
    if out.len() > SIDE {
        return Err("the files of a disk side do not fit in a .fds file".into());
    }
    out.resize(SIDE, 0);
    Ok(out)
}

/// Every side as a `.fds` file with its header.
pub(super) fn image(tracks: &[u8]) -> Result<Vec<u8>, String> {
    let sides = tracks.chunks(TRACK);
    let mut out = MAGIC.to_vec();
    out.push(sides.len() as u8);
    out.resize(16, 0);
    for track in sides {
        out.extend(side(track)?);
    }
    Ok(out)
}

#[cfg(test)]
mod tests {
    use super::*;

    /// Files of many sizes with noise in them, and sometimes a block of no known kind.
    fn noise(seed: u32) -> Vec<u8> {
        let mut state = seed.wrapping_mul(0x9e37_79b9) | 1;
        let mut next = move |below: u32| {
            state ^= state << 13;
            state ^= state >> 17;
            state ^= state << 5;
            state % below
        };
        let files = next(12);
        let mut side = vec![1];
        side.extend((0..55).map(|_| next(256) as u8));
        side.extend([2, files as u8]);
        for _ in 0..files {
            let size = next(4000) as u16;
            let [low, high] = size.to_le_bytes();
            side.push(3);
            side.extend((0..12).map(|_| next(256) as u8));
            side.extend([low, high, next(3) as u8, 4]);
            side.extend((0..size).map(|_| next(256) as u8));
        }
        if seed.is_multiple_of(3) {
            side.push(0x12);
            side.extend((0..next(900)).map(|_| next(256) as u8));
        }
        side.resize(SIDE, 0);
        side
    }

    #[test]
    fn a_disk_returns_byte_for_byte() {
        for seed in 1..200 {
            let mut image = MAGIC.to_vec();
            image.extend([2, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0]);
            image.extend(noise(seed));
            image.extend(noise(seed + 1000));
            let tracks = tracks(&image).unwrap();
            assert_eq!(tracks.len(), 2 * TRACK);
            assert!(super::image(&tracks).unwrap() == image, "seed {seed}");
        }
    }

    #[test]
    fn a_full_side_with_many_files_uses_the_shortest_gaps() {
        let mut side = vec![0; SIDE];
        side[0] = 1;
        side[56..58].copy_from_slice(&[2, 60]);
        let mut at = 58;
        for _ in 0..60 {
            let size = (SIDE - 58) / 60 - 17;
            side[at] = 3;
            side[at + 13..at + 15].copy_from_slice(&(size as u16).to_le_bytes());
            side[at + 16..at + 17 + size].fill(4);
            at += 17 + size;
        }
        let track = track(&side).unwrap();
        // Block 2 starts 60 cells after the checksum of block 1.
        assert_eq!(track[LEAD_IN + 59 + 60..][..3], [MARK, 2, 60]);
        assert!(super::side(&track).unwrap() == side);
    }

    /// A side with one block of no known kind.
    fn strange(block: &[u8]) -> Vec<u8> {
        let mut side = block.to_vec();
        side.resize(SIDE, 0);
        side
    }

    /// Each byte of padding costs a checksum over the whole block, so their number
    /// bounds the work.
    #[test]
    fn a_strange_block_needs_at_most_one_byte_of_padding() {
        let mut low = 0;
        for end in 0..=u16::MAX {
            let [x, y] = end.to_le_bytes();
            let block = [0x12, 0x34, x, y | 1];
            if !(1..0x100).contains(&checksum(&block)) {
                continue;
            }
            low += 1;
            let side = strange(&block);
            assert_eq!(blocks(&side).last().unwrap().end, 5);
            assert!(super::side(&track(&side).unwrap()).unwrap() == side);
        }
        assert!(low > 200, "{low} checksums end in a zero");
    }

    /// Some dumps keep the checksum that the format leaves out. On the track it looks
    /// like the checksum itself, so saving the disk drops it.
    #[test]
    fn a_block_that_ends_in_its_own_checksum_needs_no_padding() {
        let block: Vec<u8> = (0..1000).map(|i| (i * 7) as u8 | 0x10).collect();
        let sum = checksum(&block).to_le_bytes();
        let side = strange(&[&block[..], &sum].concat());
        assert_eq!(blocks(&side).last().unwrap().end, 1002);
        assert!(super::side(&track(&side).unwrap()).unwrap() == strange(&block));
    }

    #[test]
    fn a_damaged_file_is_refused() {
        for size in [0, 1, 65499, 65501, 16 + 65500, 65536, 256 * SIDE] {
            let error = tracks(&vec![1; size]).unwrap_err();
            let found =
                format!("expected from 1 to 255 disk sides of 65500 bytes, found {size} bytes");
            assert_eq!(error, found);
        }
        // Only a header, then a header that lost the end of its side.
        for size in [4, 15, 16, 16 + 65499] {
            let mut image = vec![0; size];
            image[..4].copy_from_slice(MAGIC);
            assert!(tracks(&image).is_err(), "{size} bytes");
        }
    }
}
