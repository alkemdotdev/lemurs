//! Timing projection of Model.lean's Bonus.events on uninterrupted Game A stairs.
//! No draw calls, controller rows, CPU state or resumable checkpoints.
type Ram = [u8; 2048];

#[derive(Debug, PartialEq, Eq)]
pub struct Entry {
    floor: u8,
    phase: u8,
    health: u8,
    timer: u16,
    fraction: u8,
}

impl Entry {
    /// Call only on a transition from mode 2 to mode 3 on the same floor.
    /// Unusual contact, display digits or position must take the replay path.
    pub fn read(ram: &Ram) -> Option<Self> {
        let floor = ram[0x5f].checked_add(1)?;
        let x = u16::from_le_bytes([ram[0xd4], ram[0xe5]]);
        if !(1..=4).contains(&floor)
            || (ram[0x50], ram[0x51]) != (1, 3)
            || ram[0x4a5] < 240
            || x != if floor.is_multiple_of(2) { 1712 } else { 80 }
            || ram[0x4a6] > 48
            || ram[0x20] > 10
        {
            return None;
        }
        let mut timer = 0u16;
        for &digit in &ram[0x390..0x394] {
            if digit > 9 {
                return None;
            }
            timer = 10 * timer + u16::from(digit);
        }
        (timer > 0).then_some(Self {
            floor,
            phase: ram[0x20],
            health: ram[0x4a6],
            timer,
            fraction: ram[0x49d], // The stair actor. Walking uses $049E.
        })
    }

    /// Offsets relative to the first update after entry (or that update itself).
    /// Both 11-frame roundings have the SAME origin.
    pub fn load_after(&self) -> usize {
        let odd = self.floor % 2 == 1;
        let walk = (if odd { 74 } else { 72 }) - usize::from(self.fraction >= 128);
        let bonus = 102 + walk + 1 + 220;
        let first_health = align(bonus) + 254;
        let timer_end =
            first_health + 2 * usize::from(self.health.max(1)) + (usize::from(self.timer) + 8) / 8;
        usize::from(self.phase) + align(timer_end) + 68 + if odd { 0 } else { 500 }
    }
}

fn align(frames: usize) -> usize {
    frames.next_multiple_of(11)
}

#[cfg(test)]
mod tests {
    use super::*;

    fn sample() -> Ram {
        let mut r = [0; 2048];
        r[0x50] = 1;
        r[0x51] = 3;
        r[0x5f] = 2;
        r[0xd4] = 80;
        r[0x4a5] = 255;
        r[0x4a6] = 1;
        r[0x49d] = 192;
        r[0x390..0x394].copy_from_slice(&[1, 5, 4, 7]);
        r
    }

    #[test]
    fn follows_the_stair_actor_and_handles_zero_health() {
        let mut r = sample();
        for (actor, walk, hp, next) in [
            (192, 64, 1, 8444),
            (128, 0, 0, 8444),
            (127, 192, 1, 8455),
            (64, 192, 1, 8455),
        ] {
            r[0x49d] = actor;
            r[0x49e] = walk;
            r[0x4a6] = hp;
            assert_eq!(7529 + Entry::read(&r).unwrap().load_after(), next);
        }
    }
    #[test]
    fn rejects_unusual_transitions() {
        for (addr, val) in [
            (0x4a6, 255),
            (0x4a6, 49),
            (0x5f, 4),
            (0x5f, 255),
            (0x51, 2),
            (0x50, 0),
            (0xd4, 84),
            (0x390, 10),
            (0x20, 11),
            (0x4a5, 48),
        ] {
            let mut r = sample();
            r[addr] = val;
            assert_eq!(Entry::read(&r), None, "offset ${addr:04X}");
        }
        let mut r = sample();
        r[0x390..0x394].fill(0);
        assert_eq!(Entry::read(&r), None);
    }
    #[test]
    fn matches_the_full_recorded_bonus_table() {
        let mut count = 0;
        for line in include_str!("../../../../../bonus.csv").lines().skip(1) {
            let v: Vec<usize> = line.split(',').map(|s| s.parse().unwrap()).collect();
            let mut r = sample();
            r[0x5f] = u8::try_from(v[0] - 1).unwrap();
            [r[0xd4], r[0xe5]] = if v[0] % 2 == 1 { 80_u16 } else { 1712_u16 }.to_le_bytes();
            r[0x20] = v[2].try_into().unwrap();
            r[0x4a6] = v[3].try_into().unwrap();
            for (d, p) in r[0x390..0x394].iter_mut().zip([1000, 100, 10, 1]) {
                *d = (v[4] / p % 10) as u8;
            }
            r[0x49d] = v[5].try_into().unwrap();
            assert_eq!(
                v[1] + Entry::read(&r).unwrap().load_after(),
                v[13],
                "at row {line}"
            );
            count += v[14];
        }
        assert_eq!(count, 598);
    }
}
