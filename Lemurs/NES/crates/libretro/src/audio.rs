//! Mono DAC levels to filtered stereo.
//!
//! An NES sends its sound through a high-pass filter at 90 Hz, one at 440 Hz and a
//! low-pass filter at 14 kHz (<https://www.nesdev.org/wiki/APU_Mixer>). Each output depends
//! on the one before it, which would leave vector units idle. So `Filter` computes eight
//! outputs at once from eight inputs and the state before them.
use std::f64::consts::TAU;

pub const RATE: f64 = 48_000.;
const BLOCK: usize = 8;
type Lanes = [f32; BLOCK];

/// The last input of each high-pass filter and the last output of all three.
const STATE: usize = 4;

/// Bytes that `Filter::save` needs: the state, the waiting samples and their number.
pub const SAVED: usize = 4 * STATE + 2 * (BLOCK - 1) + 1;

/// One sample at a time. This defines the filter.
fn step(state: &mut [f64; STATE], x: f64) -> f64 {
    let keep = |hz: f64| 1. / (1. + TAU * hz / RATE);
    let low = 1. - keep(14_000.);
    let [x0, a, b, c] = *state;
    let a1 = keep(90.) * (a + x - x0);
    let b1 = keep(440.) * (b + a1 - a);
    let c1 = c + low * (b1 - c);
    *state = [x, a1, b1, c1];
    c1
}

pub struct Filter {
    /// What a unit of each input adds to the outputs, and to the state after a block.
    input: [(Lanes, [f32; STATE]); BLOCK],
    /// The same for a unit of each state variable before the block.
    memory: [(Lanes, [f32; STATE]); STATE],
    state: [f32; STATE],
    /// Inputs that do not fill a block wait here.
    waiting: Vec<i16>,
}

impl Default for Filter {
    fn default() -> Self {
        let respond = |mut state: [f64; STATE], pulse: Option<usize>| {
            let out = std::array::from_fn(|i| {
                step(&mut state, if pulse == Some(i) { 1. } else { 0. }) as f32
            });
            (out, state.map(|s| s as f32))
        };
        Self {
            input: std::array::from_fn(|i| respond([0.; STATE], Some(i))),
            memory: std::array::from_fn(|i| {
                respond(std::array::from_fn(|j| f64::from(u8::from(i == j))), None)
            }),
            state: [0.; STATE],
            waiting: Vec::with_capacity(BLOCK),
        }
    }
}

impl Filter {
    /// What the next output depends on, so that sound goes on without a click after a
    /// state loads.
    pub fn save(&self) -> [u8; SAVED] {
        let mut out = [0; SAVED];
        for (to, x) in out[..4 * STATE]
            .as_chunks_mut()
            .0
            .iter_mut()
            .zip(self.state)
        {
            *to = x.to_le_bytes();
        }
        for (to, x) in out[4 * STATE..]
            .as_chunks_mut()
            .0
            .iter_mut()
            .zip(&self.waiting)
        {
            *to = x.to_le_bytes();
        }
        out[SAVED - 1] = self.waiting.len() as u8;
        out
    }

    pub fn load(&mut self, saved: &[u8; SAVED]) {
        for (x, from) in self.state.iter_mut().zip(saved[..4 * STATE].as_chunks().0) {
            *x = f32::from_le_bytes(*from);
        }
        let count = usize::from(saved[SAVED - 1]).min(BLOCK - 1);
        let waiting = &saved[4 * STATE..].as_chunks().0[..count];
        self.waiting.clear();
        self.waiting
            .extend(waiting.iter().map(|x| i16::from_le_bytes(*x)));
    }

    /// Append stereo frames. Up to seven samples wait for the next call.
    pub fn run(&mut self, samples: &[i16], out: &mut Vec<[i16; 2]>) {
        let missing = (BLOCK - self.waiting.len()).min(samples.len());
        let (first, rest) = samples.split_at(missing);
        self.waiting.extend_from_slice(first);
        let Some(first) = self.waiting.first_chunk().copied() else {
            return;
        };
        let (blocks, rest) = rest.as_chunks();
        let start = out.len();
        out.resize(start + BLOCK * (1 + blocks.len()), [0; 2]);
        let places = out[start..].as_chunks_mut().0;
        for (place, block) in places.iter_mut().zip([&first].into_iter().chain(blocks)) {
            self.block(block, place);
        }
        self.waiting.clear();
        self.waiting.extend_from_slice(rest);
    }

    #[inline]
    fn block(&mut self, samples: &[i16; BLOCK], out: &mut [[i16; 2]; BLOCK]) {
        let mut sum = [0f32; BLOCK];
        let mut next = [0f32; STATE];
        let inputs = samples.map(f32::from).into_iter().zip(&self.input);
        for (x, (lanes, state)) in inputs.chain(self.state.into_iter().zip(&self.memory)) {
            for i in 0..BLOCK {
                sum[i] += x * lanes[i];
            }
            for i in 0..STATE {
                next[i] += x * state[i];
            }
        }
        self.state = next;
        // At this size a float has no fraction bits left. Its low bits are the
        // rounded sample, which vector units can take without a slow conversion.
        const WHOLE: f32 = (3 << 22) as f32;
        let rounded = sum.map(|y| (y.clamp(-32_768., 32_767.) + WHOLE).to_bits() as i16);
        for (place, y) in out.iter_mut().zip(rounded) {
            *place = [y; 2];
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn blocks_match_single_steps_for_any_split() {
        let input: Vec<i16> = (0..9_000u32)
            .map(|i| (i.wrapping_mul(2_654_435_761) >> 17) as i16)
            .collect();
        let mut state = [0.; STATE];
        let expected: Vec<f64> = input.iter().map(|&x| step(&mut state, x.into())).collect();
        let (mut filter, mut out, mut at) = (Filter::default(), vec![], 0);
        for n in [0, 1, 6, 1, 7, 8, 9, 800, 801, 3].into_iter().cycle() {
            let end = (at + n).min(input.len());
            filter.run(&input[at..end], &mut out);
            at = end;
            if at == input.len() {
                break;
            }
        }
        assert!(out.len() + BLOCK > input.len());
        for (i, ([left, right], y)) in out.iter().zip(&expected).enumerate() {
            assert!(
                left == right && (f64::from(*left) - y).abs() < 2.,
                "sample {i}"
            );
        }
    }

    #[test]
    fn a_constant_level_fades_to_silence() {
        let (mut filter, mut out) = (Filter::default(), vec![]);
        filter.run(&[20_000; 48_000], &mut out);
        assert!(out[..8].iter().any(|s| s[0] > 5_000));
        assert_eq!(out.last(), Some(&[0, 0]));
    }
}
