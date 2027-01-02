//! Compare the CPU's work RAM of Lemurs and one reference after each frame.
//! A picture shows that a game went another way. The RAM often shows where.
use anyhow::{Result, ensure};

pub const RAM: usize = 2048;

/// The stack holds return addresses of whatever ran at the boundary.
const STACK: std::ops::Range<usize> = 0x100..0x200;

/// A frame after which some bytes differ and stay different.
#[derive(Debug, PartialEq, Eq)]
pub struct Divergence {
    pub frame: u32,
    /// Address, Lemurs value, reference value.
    pub bytes: Vec<(usize, u8, u8)>,
}

/// The work RAM after every step, starting at script frame 0.
pub struct Trace<'a> {
    frames: &'a [[u8; RAM]],
}

impl<'a> Trace<'a> {
    pub fn new(bytes: &'a [u8], lead: u32) -> Result<Self> {
        let (steps, rest) = bytes.as_chunks();
        ensure!(
            rest.is_empty() && steps.len() > lead as usize,
            "incomplete work RAM trace"
        );
        Ok(Self {
            frames: &steps[lead as usize..],
        })
    }

    fn differ(&self, other: &Trace, frame: usize, address: usize) -> bool {
        self.frames[frame][address] != other.frames[frame][address]
    }

    /// Find the first bytes that differ for `hold` frames in a row. Emulators
    /// cut frames at slightly different cycles, so a byte that only changes
    /// late shows up as a difference for one frame.
    pub fn diverge(&self, other: &Trace, hold: usize) -> Option<Divergence> {
        let last = self.frames.len().min(other.frames.len());
        (0..last.saturating_sub(hold)).find_map(|frame| {
            let lasting = |&address: &usize| {
                !STACK.contains(&address)
                    && (frame..frame + hold).all(|at| self.differ(other, at, address))
            };
            let value = |address| {
                let [a, b] = [self, other].map(|trace| trace.frames[frame][address]);
                (address, a, b)
            };
            let bytes: Vec<_> = (0..RAM).filter(lasting).map(value).collect();
            (!bytes.is_empty()).then_some(Divergence {
                frame: frame as u32,
                bytes,
            })
        })
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn only_a_lasting_difference_outside_the_stack_counts() {
        let mut a = vec![[0u8; RAM]; 20];
        let b = vec![[0u8; RAM]; 21];
        // The reference needs one more step to reach frame 0.
        a[3][0x10] = 1;
        for frame in &mut a[5..] {
            frame[0x1f0] = 9;
        }
        for frame in &mut a[8..] {
            frame[0x20] = 7;
        }
        let (a, b) = (a.as_flattened(), b.as_flattened());
        let (a, b) = (Trace::new(a, 0).unwrap(), Trace::new(b, 1).unwrap());
        let found = a.diverge(&b, 3).unwrap();
        assert_eq!((found.frame, &found.bytes[..]), (8, &[(0x20, 7, 0)][..]));
        assert!(b.diverge(&b, 3).is_none());
        assert!(Trace::new(&[0; 100], 0).is_err());
    }
}
