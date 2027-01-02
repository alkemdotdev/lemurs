//! Predict first-tour ordinary enemy groups before the next picture.
//! See Physics/Spawns.lean. Formations come from the cartridge, so an
//! arrival with two legal edges has a known slot but an unknown side.

type Ram = [u8; 2048];

/// $833B shifts all eight bytes together, even when the clock is paused.
pub fn random_step(word: u64) -> u64 {
    let feedback = ((word >> 57) ^ (word >> 49)) & 1;
    (word >> 1) | (feedback << 63)
}

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub struct Delay {
    pub gap: u8,
    pub rest: u8,
}

impl Delay {
    /// $8319 ticks the gap first. At $A9BF a gap of zero can consume
    /// a rest tick in the very same update. None means a decision is due.
    pub fn wait(self, held: bool) -> Option<Self> {
        let gap = self.gap.saturating_sub(1);
        if held || gap > 0 {
            Some(Self { gap, ..self })
        } else {
            self.rest.checked_sub(1).map(|rest| Self { gap, rest })
        }
    }
}

/// Project the releases between $ACDF and $ACD4. As in the Lean check,
/// assume the only falls near the bottom are at terminal speed and
/// ordinary off-screen culls use the saved screen column.
fn vacant(ram: &Ram, i: usize) -> bool {
    let state = ram[0x80 + i];
    if state & 1 == 0 {
        return true;
    }
    let kind = ram[0x87 + i];
    if ram[0x4a0 + i] >= 128 {
        return ram[0x486 + i] >= 22 && ram[0xb0 + i].wrapping_add(4) >= 216;
    }
    let removable = kind < 2 || (kind == 10 && ram[0x3cf] == 0);
    removable && state & 4 == 0 && ram[0x9f + i] != 1 && (40..216).contains(&ram[0x8e + i])
}

fn boss_holds(ram: &Ram) -> bool {
    let boss_x = u16::from_le_bytes([ram[0x93], ram[0xa4]]);
    ram[0x39b] != 0 || (ram[0x7e] != 0 && (208..560).contains(&boss_x) && !vacant(ram, 5))
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
enum Edge {
    Left,
    Right,
    Either,
}

/// Select a side only if camera limits or an existing knife thrower
/// force the result regardless of Thomas's facing and the side table.
fn available_edge(scroll: u16, east: bool, reserved: u8) -> Option<Edge> {
    let (left_start, right_end) = if east { (160, 960) } else { (640, 1376) };
    let left = scroll >= left_start && reserved & 2 == 0;
    let right = scroll < right_end && reserved & 1 == 0;
    match (left, right) {
        (true, true) => Some(Edge::Either),
        (true, false) => Some(Edge::Left),
        (false, true) => Some(Edge::Right),
        (false, false) => None,
    }
}

fn arrival(ram: &Ram, scroll: u16) -> Option<(usize, Edge)> {
    let last = usize::from(ram[0x387]);
    if ram[0x9f + last] != 1 && !vacant(ram, last) {
        return None;
    }
    let slot = (0..4).rev().find(|&i| vacant(ram, i))?;
    let edge = available_edge(scroll, ram[0x372] != 0, ram[0x380])?;
    Some((slot, edge))
}

/// Predict the fixed parts of an arrival ($AA73). The cartridge decides
/// the ordinary fighter's species and delay. The thrower counter can
/// override the species independently at $AB20.
fn place(ram: &Ram, scroll: u16, slot: usize, edge: Edge, mut emit: impl FnMut(usize, u8)) {
    let remaining = ram[0x75] - 1;
    emit(0x75, remaining);
    if remaining != 0 {
        emit(0x4a, 0);
    }
    emit(0x387, slot as u8);
    emit(0xb0 + slot, 135);
    let (facing, world_x) = match edge {
        Edge::Left => (1, scroll - 10),
        Edge::Right => (0, scroll + 266),
        Edge::Either => return,
    };
    emit(0xc0 + slot, facing);
    let [low, high] = world_x.to_le_bytes();
    emit(0xce + slot, low);
    emit(0xdf + slot, high);

    if ram[0x5f] != 4 || scroll >= 512 {
        let counter = 0x37e + usize::from(facing);
        if ram[counter] == 1 {
            emit(counter, ram[0x3aa]);
            emit(0x87 + slot, 2);
        } else {
            emit(counter, ram[counter].wrapping_sub(1));
        }
    }
}

pub fn predict(ram: &Ram, pad: u8, mut emit: impl FnMut(usize, u8)) {
    // Display-off scripts can reseed the shift register during initialization.
    if ram[0x50] != 1 || !(1..=6).contains(&ram[0x51]) {
        return;
    }
    let word = u64::from_be_bytes(ram[0x18..0x20].try_into().unwrap());
    for (i, value) in random_step(word).to_be_bytes().into_iter().enumerate() {
        emit(0x18 + i, value);
    }

    if ram[0x51] != 2
        || ram[0x5a..0x5c] != [0x3e, 0xa9]
        || ram[0x5f] >= 5
        || ram[0x5e] != 0
        || ram[0x4a6] >= 128
        || ram[0x537] != 0
        || pad & 12 != 0
        || ram[0x366] != 0
        || ram[0x367] != 0
    {
        return;
    }
    let delay = Delay {
        gap: ram[0x33],
        rest: ram[0x4a],
    };
    // $A76B drains 1 HP before $A936. A stationary Thomas at zero
    // health dies on this tick. The gap has already advanced but the
    // call that would have consumed one rest tick is skipped.
    let lethal_grab =
        ram[0x4a6] == 0 && ram[0x2a] <= 1 && ram[0x373] | ram[0x374] != 0 && ram[0x6c] != 2;
    if lethal_grab && ram[0x67] != 0 {
        // A simultaneous stair attempt can bypass the drain.
        return;
    }
    if let Some(wait) = delay.wait(lethal_grab || boss_holds(ram)) {
        emit(0x33, wait.gap);
        emit(0x4a, wait.rest);
        emit(0x75, ram[0x75]);
        emit(0x76, ram[0x76]);
        emit(0x77, ram[0x77]);
        return;
    }
    if ram[0x75] == 0 {
        // $A9CA may arm a new group, never dispatch it on this tick.
        emit(0x33, 0);
        emit(0x4a, 0);
        return;
    }
    emit(0x76, ram[0x76]);
    emit(0x77, ram[0x77]);
    // A previous arrival from the ordinary scheduler always names slot 0–3.
    if ram[0x387] >= 4 {
        return;
    }
    let Some((_, delta, _)) = super::walk::projection(ram) else {
        return;
    };
    let scroll = u16::from_le_bytes([ram[0x12], ram[0x65]]).wrapping_add_signed(-i16::from(delta));
    if let Some((slot, edge)) = arrival(ram, scroll) {
        place(ram, scroll, slot, edge, emit);
    } else {
        emit(0x33, 0);
        emit(0x4a, 0);
        emit(0x75, ram[0x75]);
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn shift_carries_across_bytes_and_takes_the_xor() {
        let step = |a, b| random_step(u64::from_be_bytes([a, b, 0, 1, 0, 0, 0, 0])).to_be_bytes();
        assert_eq!(step(3, 0), [0x81, 0x80, 0, 0, 0x80, 0, 0, 0]);
        assert_eq!(step(3, 2), [1, 0x81, 0, 0, 0x80, 0, 0, 0]);
    }

    #[test]
    fn the_last_gap_tick_also_spends_the_first_rest_tick() {
        let before = Delay { gap: 1, rest: 2 };
        assert_eq!(before.wait(false), Some(Delay { gap: 0, rest: 1 }));
        assert_eq!(before.wait(true), Some(Delay { gap: 0, rest: 2 }));
        assert_eq!(Delay { gap: 1, rest: 0 }.wait(false), None);
        assert_eq!(Delay::default().wait(true), Some(Delay::default()));
    }

    #[test]
    fn lethal_grab_skips_the_rest_tick_but_zero_health_alone_does_not() {
        let mut ram = [0; 2048];
        ram[0x50] = 1;
        ram[0x51] = 2;
        ram[0x5a..0x5c].copy_from_slice(&[0x3e, 0xa9]);
        ram[0x6c] = 1;
        ram[0x2a] = 1;
        ram[0x33] = 1;
        ram[0x4a] = 99;
        for (grabbers, rest) in [(2, 99), (0, 98)] {
            ram[0x373] = grabbers;
            let mut after = ram;
            predict(&ram, 128, |a, v| after[a] = v);
            assert_eq!((after[0x33], after[0x4a]), (0, rest));
        }
    }

    #[test]
    fn the_new_fighter_can_take_the_falling_fighters_slot() {
        let mut ram = [0; 2048];
        ram[0x83] = 1;
        ram[0x4a3] = 255;
        ram[0x489] = 23;
        ram[0xb3] = 211;
        assert_eq!(arrival(&ram, 800), Some((2, Edge::Either)));
        ram[0xb3] = 212;
        assert_eq!(arrival(&ram, 800), Some((3, Edge::Either)));
        ram[0x80..0x84].fill(1);
        ram[0x4a3] = 0;
        assert_eq!(arrival(&ram, 800), None);
    }

    #[test]
    fn the_camera_and_throwers_can_force_or_close_an_edge() {
        assert_eq!(available_edge(639, false, 0), Some(Edge::Right));
        assert_eq!(available_edge(640, false, 0), Some(Edge::Either));
        assert_eq!(available_edge(640, false, 1), Some(Edge::Left));
        assert_eq!(available_edge(640, false, 3), None);
        assert_eq!(available_edge(960, true, 0), Some(Edge::Left));
        assert_eq!(available_edge(960, true, 2), None);
    }

    #[test]
    fn ambiguous_placement_has_no_invented_facing_or_position() {
        let mut ram = [0; 2048];
        ram[0x75] = 2;
        let mut writes = vec![];
        place(&ram, 800, 3, Edge::Either, |a, v| writes.push((a, v)));
        assert_eq!(writes, [(0x75, 1), (0x4a, 0), (0x387, 3), (0xb3, 135)]);
    }

    #[test]
    fn right_thrower_counter_expires_except_near_the_last_stairs() {
        let mut ram = [0; 2048];
        ram[0x75] = 1;
        ram[0x5f] = 4;
        ram[0x37e] = 1;
        ram[0x3aa] = 12;
        let fields = |scroll| {
            let mut writes = vec![];
            place(&ram, scroll, 1, Edge::Right, |a, v| writes.push((a, v)));
            writes
        };
        let high = fields(512);
        assert!(high.contains(&(0x37e, 12)));
        assert!(high.contains(&(0x88, 2)));
        assert!(!fields(511).iter().any(|&(a, _)| a == 0x37e || a == 0x88));
    }
}
