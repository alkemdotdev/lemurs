//! What is new in a picture.
//!
//! A reader that turns the planes into RGBA needs only the pixels that changed
//! since the last picture. If it asks, the renderer compares them on their way
//! into the plane. Pixels that nobody has compared count as new.
use super::{
    Video,
    catch_up::{ALL, Columns, copy_colors, store_colors},
};
use std::{
    ops::Range,
    sync::atomic::{AtomicU64, Ordering},
};

/// How the planes differ from the last picture, if `Output::Changes` asked for
/// it. Every such picture has a number of its own, even among several machines.
#[derive(Clone, Copy, Debug, Default)]
pub struct Changes<'a> {
    /// The number of the last picture. Zero stands for an unknown one.
    pub last: u64,
    pub picture: u64,
    /// Where each row can differ. One bit stands for eight pixels, leftmost
    /// lowest.
    pub rows: &'a [u32],
}

/// What has been compared so far.
#[derive(Default)]
pub(super) struct Log {
    last: u64,
    /// Zero while nobody asks for changes.
    pub(super) picture: u64,
    /// Numbers that no other machine in this process hands out.
    free: Range<u64>,
    /// The new columns of each row.
    pub(super) rows: Vec<Columns>,
    /// A row that is drawn in pieces, how many of its pixels are behind the beam,
    /// and the new columns among them.
    row: usize,
    done: usize,
    new: Columns,
}

impl Log {
    /// Begin a picture of 240 rows that come after picture `last`.
    pub(super) fn begin(&mut self, last: u64) {
        static NEXT: AtomicU64 = AtomicU64::new(1);
        const MANY: u64 = 1 << 10;
        self.last = last;
        self.picture = self.free.next().unwrap_or_else(|| {
            let first = NEXT.fetch_add(MANY, Ordering::Relaxed);
            self.free = first + 1..first + MANY;
            first
        });
        self.rows.clear();
        self.rows.resize(240, ALL);
        (self.done, self.new) = (0, 0);
    }

    /// The next piece of a row, from left to right, and whether it has a new pixel.
    /// The beam draws some dots by itself and tells nobody, so a gap counts as new.
    /// So does the whole row until its last pixel has been compared.
    fn compare(&mut self, row: usize, piece: Range<usize>, is_new: bool) {
        if row != self.row {
            (self.row, self.done, self.new) = (row, 0, 0);
        }
        let end = if is_new { piece.end } else { piece.start };
        if self.done < end {
            self.new |= ALL << (self.done / 8) & ALL >> (31 - (end - 1) / 8);
        }
        self.done = piece.end;
        if self.done == 256 {
            self.rows[row] = self.new;
        }
    }
}

impl Video {
    /// Store finished pixels of a row from `x` on, and the emphasis that all of
    /// them have.
    #[inline(always)]
    pub(super) fn store(&mut self, row: usize, x: usize, pixels: &[u8], emphasis: u8) {
        let here = 256 * row + x..256 * row + x + pixels.len();
        let out = &mut self.pixels[here.clone()];
        if self.tint.is_none() {
            // Every one of them can look different now, so the row stays new.
            copy_colors(out, pixels);
            self.emphasis[here].fill(emphasis);
        } else if self.log.0.picture == 0 {
            copy_colors(out, pixels);
        } else {
            let is_new = store_colors(out, pixels);
            self.log.0.compare(row, x..x + pixels.len(), is_new);
        }
    }

    pub(super) fn changes(&self) -> Changes<'_> {
        let log = &self.log.0;
        if log.picture == 0 {
            return Changes::default();
        }
        Changes {
            last: log.last,
            picture: log.picture,
            rows: &log.rows,
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    /// Some black rows and a picture of which nothing is known.
    fn video() -> Video {
        let mut video = Video {
            pixels: vec![0; 5 * 256].into(),
            tint: Some(0),
            ..Video::default()
        };
        video.log.0.begin(0);
        video
    }

    #[test]
    fn pixels_count_as_new_until_they_have_been_compared() {
        let mut video = video();
        let black = [0; 256];
        video.store(0, 0, &black, 0);
        // Two pieces, and one different pixel in the second.
        video.store(1, 0, &black[..100], 0);
        video.store(1, 100, &[&[7], &black[101..]].concat(), 0);
        // A dot is missing between two pieces, and two at the left edge.
        video.store(2, 0, &black[..100], 0);
        video.store(2, 101, &black[101..], 0);
        video.store(3, 2, &black[2..], 0);
        // The last pixel is missing.
        video.store(4, 0, &black[..255], 0);
        let expected = [0, ALL << 12, 1 << 12, 1, ALL];
        assert_eq!(video.changes().rows[..5], expected);
        // The left half of the row belongs to the last picture.
        video.log.0.begin(1);
        video.store(4, 128, &black[128..], 0);
        assert_eq!(video.changes().rows[3..5], [ALL, 0xffff]);
    }

    #[test]
    fn an_unknown_emphasis_makes_every_pixel_new() {
        let mut video = video();
        video.emphasis = video.pixels.clone();
        video.tint = None;
        video.store(0, 0, &[0; 256], 5);
        assert_eq!(video.changes().rows[0], ALL);
        assert!(video.emphasis[..256].iter().all(|&byte| byte == 5));
    }

    #[test]
    fn no_two_pictures_share_a_number() {
        let machine = || {
            let mut log = Log::default();
            let mut next = || {
                log.begin(log.picture);
                log.picture
            };
            (0..3000).map(|_| next()).collect::<Vec<_>>()
        };
        let numbers = std::thread::scope(|threads| {
            let machines = [(); 3].map(|()| threads.spawn(machine));
            machines.map(|machine| machine.join().unwrap())
        });
        let different = std::collections::BTreeSet::from_iter(numbers.concat());
        assert!(!different.contains(&0));
        assert_eq!(different.len(), 9000);
    }
}
