//! The Namco 163's wavetable channels and their RAM. Mirrors
//! `Boards/Parts/Namco163Sound.lean`.
use super::sound_tables::NAMCO163_GAINS;
use crate::apu::Divider;

#[cfg_attr(test, derive(Debug))]
#[derive(Clone, PartialEq, Eq)]
pub(crate) struct Namco163Sound {
    ram: [u8; 128],
    address: u8,
    steps: bool,
    halted: bool,
    /// CPU cycles until the next channel update.
    wait: u8,
    /// The channel to update next, 7 for the one whose registers start at $78.
    channel: u8,
    outputs: [i16; 8],
    gain: i32,
}

impl Default for Namco163Sound {
    fn default() -> Self {
        Self {
            ram: [0; 128],
            address: 0,
            steps: false,
            halted: false,
            wait: 14,
            channel: 7,
            outputs: [0; 8],
            gain: NAMCO163_GAINS[0],
        }
    }
}

impl Namco163Sound {
    /// Ports 0 and 1 select an address and write there. Port 2 follows a CPU read,
    /// port 3 halts the sound and port 4 takes the submapper.
    pub(crate) fn send(&mut self, port: u32, value: u32) {
        let v = value as u8;
        match port {
            0 => (self.address, self.steps) = (v & 127, v & 128 != 0),
            1 => {
                self.ram[usize::from(self.address)] = v;
                self.step();
            }
            2 => self.step(),
            3 => self.halted = v & 1 != 0,
            4 => {
                let gain = NAMCO163_GAINS.get(value as usize);
                self.gain = *gain.unwrap_or(&NAMCO163_GAINS[0]);
            }
            _ => {}
        }
    }

    fn step(&mut self) {
        if self.steps && self.address < 127 {
            self.address += 1;
        }
    }

    /// Port 1 reads the RAM without a step.
    pub(crate) fn ask(&self, port: u32) -> u32 {
        if port == 1 {
            self.ram[usize::from(self.address)].into()
        } else {
            0
        }
    }

    /// How many channels share the output, from the last one down.
    fn active(&self) -> u8 {
        (self.ram[0x7f] >> 4 & 7) + 1
    }

    /// Advance the phase in RAM by some updates. Return the waveform position.
    fn turn(&mut self, channel: u8, updates: u32) -> u8 {
        let base = 64 + 8 * usize::from(channel);
        let r: &mut [u8; 8] = (&mut self.ram[base..base + 8]).try_into().unwrap();
        let frequency = u32::from_le_bytes([r[0], r[2], r[4] & 3, 0]);
        let phase = u32::from_le_bytes([r[1], r[3], r[5], 0]);
        let length = (256 - u32::from(r[4] & 0xfc)) << 16;
        let moved = u64::from(phase) + u64::from(frequency) * u64::from(updates);
        let phase = (moved % u64::from(length)) as u32;
        [r[1], r[3], r[5], _] = phase.to_le_bytes();
        r[5].wrapping_add(r[6])
    }

    /// Move one channel and hold its new output.
    fn update(&mut self) {
        let at = self.turn(self.channel, 1);
        let pair = self.ram[usize::from(at >> 1)];
        let sample = if at & 1 == 1 { pair >> 4 } else { pair & 15 };
        let volume = self.ram[64 + 8 * usize::from(self.channel) + 7] & 15;
        self.outputs[usize::from(self.channel)] = (i16::from(sample) - 8) * i16::from(volume);
        self.channel = if self.channel + self.active() <= 8 {
            7
        } else {
            self.channel - 1
        };
    }

    /// A halted chip leaves its RAM to the program.
    pub(crate) fn advance(&mut self, cycles: u32) {
        if self.halted {
            return;
        }
        let (mut updates, left) = Divider {
            first: u32::from(self.wait) + 1,
            every: 15,
        }
        .run(cycles);
        self.wait = left as u8 - 1;
        // Take whole rounds at once. The last one replaces every output, so play
        // it one by one. It starts on an active channel.
        let active = self.active();
        while updates != 0 && self.channel + active < 8 {
            self.update();
            updates -= 1;
        }
        let rounds = (updates / u32::from(active)).saturating_sub(1);
        if rounds != 0 {
            for channel in 8 - active..8 {
                self.turn(channel, rounds);
            }
            updates -= rounds * u32::from(active);
        }
        for _ in 0..updates {
            self.update();
        }
    }

    /// The mean of the channels that take turns at the output.
    pub(crate) fn level(&self) -> i32 {
        if self.halted {
            return 0;
        }
        let active = self.active();
        let heard = &self.outputs[usize::from(8 - active)..];
        self.gain * heard.iter().map(|&x| i32::from(x)).sum::<i32>() / i32::from(active)
    }
}

crate::state::state!(Namco163Sound {
    ram,
    address,
    steps,
    halted,
    wait,
    channel,
    outputs,
    gain
});
