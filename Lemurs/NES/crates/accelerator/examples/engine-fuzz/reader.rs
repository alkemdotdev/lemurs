//! A reader that copies only what a picture reports as new. The unit tests and
//! the litmus cartridges share it.

/// Copies of the color and the emphasis plane, and the picture they show.
#[derive(Clone, Default)]
pub struct Reader {
    picture: u64,
    planes: [Vec<u8>; 2],
}

impl Reader {
    /// Copy the new columns of each row, or everything if the last picture is not
    /// the one at hand. Name a pixel that changed without notice.
    pub fn follow(
        &mut self,
        planes: [&[u8]; 2],
        [last, picture]: [u64; 2],
        rows: &[u32],
    ) -> Option<String> {
        if rows.is_empty() {
            // This picture had no output.
            return None;
        }
        if last == 0 || last != self.picture {
            self.planes = planes.map(<[u8]>::to_vec);
        }
        self.picture = picture;
        let names = ["color", "emphasis"];
        for ((copy, plane), name) in self.planes.iter_mut().zip(planes).zip(names) {
            for (i, (copy, group)) in copy.chunks_mut(8).zip(plane.chunks(8)).enumerate() {
                let (row, column) = (i / 32, i % 32);
                if rows[row] >> column & 1 != 0 {
                    copy.copy_from_slice(group);
                } else if let Some(x) = (0..8).find(|&x| copy[x] != group[x]) {
                    let x = 8 * column + x;
                    return Some(format!("{name} at x {x}, kept row {row}, is new"));
                }
            }
        }
        None
    }
}
