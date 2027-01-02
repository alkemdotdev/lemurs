//! Save a machine between two pictures as bytes, and load it into the same game.
//!
//! One `pass` per type does both, so saving and loading cannot disagree. The
//! [`state!`] macro makes it from a list of fields. It takes the type apart without
//! `..`, so a new field does not compile until somebody decides where it belongs.
use crate::Machine;

/// Bytes on their way out of a machine or into it.
pub(crate) trait Tape {
    fn bytes(&mut self, bytes: &mut [u8]);
}

struct Save(Vec<u8>);

impl Tape for Save {
    #[inline]
    fn bytes(&mut self, bytes: &mut [u8]) {
        self.0.extend_from_slice(bytes);
    }
}

struct Load<'a>(&'a [u8]);

impl Tape for Load<'_> {
    #[inline]
    fn bytes(&mut self, bytes: &mut [u8]) {
        // `Machine::load_state` has checked the length. Zeros end a wrong one.
        let n = bytes.len().min(self.0.len());
        let (here, rest) = self.0.split_at(n);
        bytes[..n].copy_from_slice(here);
        bytes[n..].fill(0);
        self.0 = rest;
    }
}

/// A type always takes the same number of bytes in one machine.
pub(crate) trait State {
    fn pass(&mut self, tape: &mut impl Tape);
}

macro_rules! numbers {
    ($($number:ty)+) => {$(
        impl State for $number {
            #[inline]
            fn pass(&mut self, tape: &mut impl Tape) {
                let mut bytes = self.to_le_bytes();
                tape.bytes(&mut bytes);
                *self = Self::from_le_bytes(bytes);
            }
        }
    )+};
}
numbers!(u16 u32 u64 u128 i16 i32);

impl State for u8 {
    #[inline]
    fn pass(&mut self, tape: &mut impl Tape) {
        tape.bytes(std::slice::from_mut(self));
    }
}

impl State for bool {
    #[inline]
    fn pass(&mut self, tape: &mut impl Tape) {
        let mut byte = u8::from(*self);
        byte.pass(tape);
        *self = byte != 0;
    }
}

impl State for usize {
    fn pass(&mut self, tape: &mut impl Tape) {
        let mut wide = *self as u64;
        wide.pass(tape);
        *self = wide as usize;
    }
}

impl<T: State, const N: usize> State for [T; N] {
    fn pass(&mut self, tape: &mut impl Tape) {
        self.iter_mut().for_each(|item| item.pass(tape));
    }
}

/// A chip keeps its size, which the cartridge decides.
impl State for Box<[u8]> {
    fn pass(&mut self, tape: &mut impl Tape) {
        tape.bytes(self);
    }
}

impl<A: State, B: State> State for (A, B) {
    fn pass(&mut self, tape: &mut impl Tape) {
        self.0.pass(tape);
        self.1.pass(tape);
    }
}

impl<T: State> State for &mut T {
    fn pass(&mut self, tape: &mut impl Tape) {
        (**self).pass(tape);
    }
}

/// Nothing takes as much room as something, so that the size never changes.
impl<T: State + Filler> State for Option<T> {
    fn pass(&mut self, tape: &mut impl Tape) {
        let mut some = self.is_some();
        some.pass(tape);
        let mut value = self.take().unwrap_or(T::FILLER);
        value.pass(tape);
        *self = some.then_some(value);
    }
}

pub(crate) trait Filler {
    const FILLER: Self;
}

macro_rules! fillers {
    ($($t:ty = $value:expr),+ $(,)?) => {
        $(impl Filler for $t { const FILLER: Self = $value; })+
    };
}
fillers!(
    u8 = 0,
    u64 = 0,
    (u16, u8) = (0, 0),
    (u8, u8) = (0, 0),
    [u8; 20] = [0; 20]
);

/// `state!(Type { saved fields; fixed fields })`. The cartridge, the caller's options
/// or the saved fields decide a fixed one.
macro_rules! state {
    ($t:ty { $($saved:ident),* $(,)? $(; $($fixed:ident),* $(,)?)? }) => {
        impl $crate::state::State for $t {
            fn pass(&mut self, tape: &mut impl $crate::state::Tape) {
                let Self { $($saved,)* $($($fixed: _,)*)? } = self;
                $($crate::state::State::pass($saved, tape);)*
            }
        }
    };
}

/// An enum without data, as its place in a list of all values.
macro_rules! state_enum {
    ($t:ty: $($name:ident),+ $(,)?) => {
        impl $crate::state::State for $t {
            fn pass(&mut self, tape: &mut impl $crate::state::Tape) {
                const ALL: &[$t] = &[$(<$t>::$name),+];
                let mut number = *self as u8;
                $crate::state::State::pass(&mut number, tape);
                if let Some(&value) = ALL.iter().find(|&&value| value as u8 == number) {
                    *self = value;
                }
            }
        }
    };
}
pub(crate) use {state, state_enum};

/// Change this whenever the meaning or the order of any saved field changes.
const VERSION: u32 = 3;
const MAGIC: [u8; 8] = *b"LEMUNES\0";
/// The magic, the version, flags, the body's size, the game and the body's digest.
const HEADER: usize = 8 + 4 + 4 + 8 + 8 + 8;

/// A fast digest against mix-ups and damage, not against an attacker.
pub(crate) fn digest(seed: u64, bytes: &[u8]) -> u64 {
    let mix = |h: u64, w: u64| (h ^ w).wrapping_mul(0x9e37_79b9_7f4a_7c15).rotate_left(29);
    let (words, rest) = bytes.as_chunks::<8>();
    let h = (words.iter()).fold(seed, |h, w| mix(h, u64::from_le_bytes(*w)));
    let mut last = [0; 8];
    last[..rest.len()].copy_from_slice(rest);
    mix(mix(h, u64::from_le_bytes(last)), bytes.len() as u64)
}

impl Machine {
    fn body(&mut self, tape: &mut impl Tape) {
        self.cpu.pass(tape);
        self.bus.pass(tape);
        let mut stuck = self.stuck.is_some();
        stuck.pass(tape);
        if stuck != self.stuck.is_some() {
            self.stuck = stuck.then(|| "the CPU had jammed before the state was saved".into());
        }
    }

    /// What else must match: the plugged devices and chips that a game changed.
    fn shape(&self) -> u32 {
        self.bus.shape()
    }

    /// Everything that decides how this game goes on, but not its ROM or the last picture.
    /// The size stays the same until a game first writes to a flash chip.
    ///
    /// Call this between two pictures. It changes nothing. A long copy of a UM6578 can end
    /// within the next picture. Once loaded, that picture lacks the lines drawn so far.
    pub fn save_state(&mut self) -> Vec<u8> {
        let mut tape = Save(Vec::with_capacity(32 * 1024));
        tape.0.resize(HEADER, 0);
        self.body(&mut tape);
        let (head, body) = tape.0.split_at_mut(HEADER);
        let mut fields = Save(Vec::with_capacity(HEADER));
        fields.bytes(&mut MAGIC.clone());
        { VERSION }.pass(&mut fields);
        self.shape().pass(&mut fields);
        (body.len() as u64).pass(&mut fields);
        { self.game }.pass(&mut fields);
        digest(self.shape().into(), body).pass(&mut fields);
        head.copy_from_slice(&fields.0);
        tape.0
    }

    /// Go back to a state of the same game. Bytes after the state do not matter. A state
    /// that does not fit is an error and changes nothing.
    pub fn load_state(&mut self, state: &[u8]) -> Result<(), String> {
        let (head, rest) = state
            .split_at_checked(HEADER)
            .ok_or("the state is too short")?;
        let (mut magic, mut version, mut shape) = ([0; 8], 0u32, 0u32);
        let (mut size, mut game, mut sum) = (0u64, 0u64, 0u64);
        let mut tape = Load(head);
        magic.pass(&mut tape);
        version.pass(&mut tape);
        shape.pass(&mut tape);
        for field in [&mut size, &mut game, &mut sum] {
            field.pass(&mut tape);
        }
        if magic != MAGIC {
            return Err("this is not a Lemurs NES state".into());
        }
        if version != VERSION {
            return Err(format!(
                "the state has version {version}, expected {VERSION}"
            ));
        }
        if game != self.game {
            return Err("the state belongs to another game or console region".into());
        }
        if shape | 3 != self.shape() | 3 {
            return Err("the state has other controllers".into());
        }
        let body = usize::try_from(size).ok().and_then(|size| rest.get(..size));
        let body = body.ok_or("the state is too short")?;
        if digest(shape.into(), body) != sum {
            return Err("the state is damaged".into());
        }
        self.bus.ppu.board.expect_changed_roms(shape & 3);
        self.body(&mut Load(body));
        self.bus.restored();
        Ok(())
    }
}

#[cfg(test)]
mod tests;
