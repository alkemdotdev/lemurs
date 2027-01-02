//! What is new in a picture.
//!
//! A reader that turns the planes into RGBA needs only the pixels that changed
//! since the last picture. If it asks, the renderer compares them on their way
//! into the plane. Until all pixels of a row have been compared, the whole row
//! counts as new.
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
    pub(super) last: u64,
    /// Zero while nobody asks for changes.
    pub(super) picture: u64,
    /// Numbers that no other machine in this process hands out.
    free: Range<u64>,
    /// The new columns of each row.
    pub(super) rows: Vec<Columns>,
    /// A row that is drawn in pieces, how many of its pixels have been compared,
    /// and the new columns among them.
    row: usize,
    compared: usize,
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
        self.compared = 0;
    }

    /// Some pixels of a row have been compared, from left to right. Once that is
    /// true of all of them, trust the result. A dot that the beam drew by itself
    /// leaves a gap.
    fn compare(&mut self, row: usize, pixels: Range<usize>, new: bool) {
        if pixels.start == 0 || row != self.row {
            (self.row, self.compared, self.new) = (row, 0, 0);
        }
        if pixels.start != self.compared {
            return;
        }
        if new {
            self.new |= ALL << (pixels.start / 8) & ALL >> (31 - (pixels.end - 1) / 8);
        }
        self.compared = pixels.end;
        if self.compared == 256 {
            self.rows[row] = self.new;
        }
    }
}

impl Video {
    /// Store finished pixels of a row from `x` on, and the emphasis that all of
    /// them have.
    pub(super) fn store(&mut self, row: usize, x: usize, pixels: &[u8], emphasis: u8) {
        let here = 256 * row + x..256 * row + x + pixels.len();
        let out = &mut self.pixels[here.clone()];
        if self.tint.is_none() {
            // Every one of them can look different now.
            copy_colors(out, pixels);
            self.emphasis[here].fill(emphasis);
        } else if self.log.0.picture == 0 {
            copy_colors(out, pixels);
        } else {
            let new = store_colors(out, pixels);
            self.log.0.compare(row, x..x + pixels.len(), new);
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
            pixels: vec![0; 4 * 256].into(),
            tint: Some(0),
            ..Video::default()
        };
        video.log.0.begin(0);
        video
    }

    #[test]
    fn a_row_stays_new_until_each_pixel_has_been_compared() {
        let mut video = video();
        let black = [0; 256];
        video.store(0, 0, &black, 0);
        // Two pieces, and one different pixel in the second.
        video.store(1, 0, &black[..100], 0);
        video.store(1, 100, &[&[7], &black[101..]].concat(), 0);
        // A dot is missing between two pieces.
        video.store(2, 0, &black[..100], 0);
        video.store(2, 101, &black[101..], 0);
        // The first piece belongs to another row.
        video.store(2, 0, &black[..100], 0);
        video.store(3, 100, &black[100..], 0);
        let last = ALL << 12;
        assert_eq!(video.changes().rows[..4], [0, last, ALL, ALL]);
        // The first piece belongs to another picture.
        video.store(3, 0, &black[..100], 0);
        video.log.0.begin(1);
        video.store(3, 100, &black[100..], 0);
        assert_eq!(video.changes().rows, [ALL; 240]);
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
        let mut numbers = std::collections::BTreeSet::from([0]);
        for _ in 0..3 {
            let mut log = Log::default();
            for _ in 0..3000 {
                log.begin(log.picture);
                assert!(numbers.insert(log.picture), "{} is taken", log.picture);
            }
        }
    }
}
