//! Game A rules with no device, rendering or cartridge callbacks.
//! Each system sees the last completed picture and the next P1 sample.
//! A missing prediction leaves the field to the cartridge.

pub mod bonus;
pub mod boss;
pub mod corridor;
pub mod finish;
pub mod jump;
pub mod knife;
pub mod spawn;
pub mod walk;

pub type Ram = [u8; 2048];

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum Rule {
    Walk,
    Jump,
    Spawn,
    Knife,
    Boss,
    Bonus,
}

impl Rule {
    pub const ALL: [Self; 6] = [
        Self::Walk,
        Self::Jump,
        Self::Spawn,
        Self::Knife,
        Self::Boss,
        Self::Bonus,
    ];

    /// Emit the final value at each owned RAM address. No subsystem can see
    /// another's partially written output. Each applies the cartridge's call
    /// order internally when one action affects another in the same picture.
    pub fn predict(self, before: &Ram, pad: u8, emit: impl FnMut(usize, u8)) {
        match self {
            Self::Walk => walk::predict(before, pad, emit),
            Self::Jump => jump::predict(before, pad, emit),
            Self::Spawn => spawn::predict(before, pad, emit),
            Self::Knife => knife::predict(before, pad, emit),
            Self::Boss => boss::predict(before, pad, emit),
            Self::Bonus => bonus::predict(before, pad, emit),
        }
    }
}

/// Project a sparse next state for one step. The environment supplies unmodeled
/// fields. Preserve the input snapshot for all six rules, even across callbacks.
pub fn project(before: &Ram, pad: u8, mut emit: impl FnMut(Rule, usize, u8)) {
    for rule in Rule::ALL {
        rule.predict(before, pad, |address, byte| emit(rule, address, byte));
    }
}

/// Carry the automatic stair sequence forward without reading the cartridge
/// again. The previous RAM supplies a checkpoint on entry only. Gameplay and
/// partially observed states still depend on the environment between frames.
#[derive(Default, Clone)]
pub struct Forecast {
    tally: Option<Ram>,
}

impl Forecast {
    /// True means the bonus rules consumed their own state on this update.
    pub fn step(&mut self, before: &Ram, pad: u8, mut emit: impl FnMut(Rule, usize, u8)) -> bool {
        if !crate::legal_mask(pad) {
            self.tally = None;
            return false;
        }
        let mut closed = false;
        if self.tally.is_none() && before[0x51] == 3 {
            self.tally = Some(*before);
        }
        if let Some(tally) = self.tally.as_mut() {
            closed = bonus::update_tally(tally, |address, byte| emit(Rule::Bonus, address, byte));
            if !closed || tally[0x51] != 3 {
                self.tally = None;
            }
        }
        for rule in Rule::ALL {
            if !closed || rule != Rule::Bonus {
                rule.predict(before, pad, |address, byte| emit(rule, address, byte));
            }
        }
        closed
    }
}
