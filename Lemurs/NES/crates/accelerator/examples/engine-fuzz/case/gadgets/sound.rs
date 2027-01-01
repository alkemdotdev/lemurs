//! Channels, samples and the frame sequencer.
use super::super::asm::Arg::*;
use super::{NMIS, Writer};

impl Writer<'_> {
    pub fn sound_value(&mut self, register: u16) -> u8 {
        let random = self.rng.byte();
        match register {
            // Half of the voices hold an audible level. Others fade quickly.
            0x4000 | 0x4004 | 0x400c => match self.rng.below(4) {
                0 | 1 => random | 0x18,
                2 => random & 0xe3,
                _ => random,
            },
            // The shortest periods are silent.
            0x4002 | 0x4006 | 0x400a if random & 3 == 0 => random >> 5,
            // Short lengths expire while somebody is looking.
            0x4003 | 0x4007 | 0x400b | 0x400f => match self.rng.below(4) {
                0 => 0x18 | random & 7,
                1 => 0x18,
                2 => random & 0xf8,
                _ => random,
            },
            0x4010 => random & self.rng.pick(&[0xff, 0x4f, 0x8f, 0xcf]),
            0x4013 if random & 7 != 0 => random >> 5,
            0x4015 if random & 3 != 0 => random | 0x0f,
            0x4017 => random & 0xc0,
            _ => random,
        }
    }

    /// Start every channel once. Without sound fragments nobody disturbs them.
    pub fn start_voices(&mut self) {
        self.store(0x4015, 0x0f);
        for register in 0x4000..0x4010 {
            let value = self.sound_value(register);
            self.store(register, value);
        }
    }

    pub fn sound(&mut self) {
        for _ in 0..self.rng.range(1..=8) {
            let register = match self.rng.below(8) {
                0 => 0x4015,
                1 => 0x4011,
                _ => 0x4000 + self.rng.below(16) as u16,
            };
            let value = self.sound_value(register);
            self.store(register, value);
        }
    }

    pub fn sample(&mut self) {
        let mode = self.rng.pick(&[0, 0x40, 0x40, 0x80, 0xc0]);
        let rate = self.rng.pick(&[15, 15, 14]).min(self.rng.byte() | 8) & 15;
        let rate = if self.rng.one_in(2) {
            self.rng.byte() & 15
        } else {
            rate
        };
        self.store(0x4010, mode | rate);
        let start = self.rng.byte();
        self.store(0x4012, start);
        let size = self.sound_value(0x4013);
        self.store(0x4013, size);
        if self.rng.one_in(4) {
            self.store(0x4015, 0);
        }
        self.store(0x4015, 0x1f);
    }

    /// Restart and stop a short sample. The stop can land on the few cycles
    /// around a fetch where a halt or a whole transfer still happens.
    pub fn stop_sample(&mut self) {
        let rate = self.rng.pick(&[15, 15, 14, 12, 8]);
        self.store(0x4010, rate);
        let size = self.rng.below(2) as u8;
        self.store(0x4013, size);
        let count = self.rng.range(10..=80) as u8;
        let pauses = [self.rng.below(30) as u8, self.rng.below(20) as u8];
        self.repeat(count, |w| {
            for (pause, enable) in pauses.into_iter().zip([0x1f, 0x0f]) {
                w.op("LDA", Imm(enable));
                w.op("STA", Abs(0x4015));
                if pause > 0 {
                    w.spin(pause);
                }
                if w.rng.one_in(2) {
                    w.filler();
                }
            }
        });
        self.sound_status();
    }

    /// Let a short sample end while I hides its interrupt. Three registers
    /// then clear the flag and a fourth does not.
    pub fn end_sample(&mut self) {
        self.op("SEI", Not);
        for (register, value) in [(0x4010, 0x8f), (0x4013, 0), (0x4015, 0x1f)] {
            self.store(register, value);
        }
        let cycles = self.rng.range(300..=900);
        self.pause(cycles);
        let (register, value) = self.rng.pick(&[
            (0x4010, 0x0f),
            (0x4015, 0x0f),
            (0x4015, 0x1f),
            (0x4017, 0x40),
        ]);
        self.store(register, value);
        self.load(0x4015);
        self.observe();
        if self.rng.one_in(2) {
            self.op("CLI", Not);
        }
    }

    pub fn sequencer(&mut self) {
        let mode = self.rng.pick(&[0, 0, 0x40, 0x80, 0xc0]);
        self.store(0x4017, mode);
        if self.rng.one_in(3) {
            let name = self.rng.pick(&["CLI", "SEI"]);
            self.op(name, Not);
        }
    }

    pub fn sound_status(&mut self) {
        if self.rng.one_in(3) {
            // These forms read twice on consecutive cycles. A flag that the
            // first read clears can show up again in the second.
            let name = self.rng.pick(&["ASL", "ROL", "LSR", "INC", "rla"]);
            self.op("LDX", Imm(0x15));
            self.op(name, AbsX(0x4000));
            self.observe_flags();
        }
        let count = self.rng.pick(&[1, 1, 2, 30, 120]);
        self.repeat(count, |w| {
            w.load(0x4015);
            w.observe();
        });
    }

    /// Restart the sequencer, then touch a channel on one of the few cycles
    /// around a later clock. What remains of its length shows who came first.
    pub fn race_sequencer(&mut self) {
        let channel = self.rng.below(4) as u16;
        // Lengths of 2, 4, 6 or 8 half frames.
        let lengths = [0x18, 0x28, 0x38, 0x48];
        let [first, second] = [self.rng.pick(&lengths), self.rng.pick(&lengths)];
        self.store(0x4015, 0x0f);
        self.store(0x4000 + 4 * channel, 0x1f);
        self.store(0x4003 + 4 * channel, first);
        let mode = self.rng.pick(&[0, 0x40, 0x80, 0xc0]);
        self.op("LDA", Imm(mode));
        self.op("STA", Abs(0x4017));
        let clock = self.rng.pick(&[7_456, 14_912, 14_912, 14_912, 29_828]);
        let early = self.rng.below(24);
        self.pause(clock - early);
        match self.rng.below(5) {
            0 | 1 => self.store(0x4003 + 4 * channel, second),
            2 => {
                // Halt the counter for a moment, then let it run out.
                self.store(0x4000 + 4 * channel, 0xff);
                self.filler();
                self.store(0x4000 + 4 * channel, 0x1f);
            }
            3 => self.store(0x4015, 0),
            _ => self.sound_status(),
        }
        self.count_length(channel);
    }

    /// Time a note, sometimes after the program slept through a few pictures
    /// with every channel off and the sequencer's interrupt masked.
    pub fn time_length(&mut self) {
        if self.waits && self.rng.one_in(2) {
            self.store(0x4015, 0);
            let mode = self.rng.pick(&[0x40, 0xc0]);
            self.store(0x4017, mode);
            self.repeat(3, |w| w.wait_for_interrupt());
        }
        self.time_note();
    }

    fn time_note(&mut self) {
        let channel = self.rng.below(4) as u16;
        self.store(0x4015, 0x0f);
        self.store(0x4000 + 4 * channel, 0x1f);
        let length = self.sound_value(0x4003);
        self.store(0x4003 + 4 * channel, length);
        self.count_length(channel);
    }

    /// A silent program plays one note, late in the case. Its length shows
    /// where the sequencer went in the meantime.
    pub fn break_silence(&mut self) {
        let [play, over] = [self.label(), self.label()];
        let picture = self.rng.range(4..=40) as u8;
        self.op("LDA", Zp(NMIS));
        self.op("CMP", Imm(picture));
        self.op("BEQ", To(play));
        self.op("JMP", To(over));
        self.place(play);
        self.time_note();
        self.place(over);
    }

    /// Count laps until a length counter runs out.
    fn count_length(&mut self, channel: u16) {
        self.op("LDX", Imm(0));
        let value = self.rng.range(1..=12) as u8;
        self.op("LDY", Imm(value));
        let out = self.label();
        let top = self.here();
        self.op("LDA", Abs(0x4015));
        self.op("AND", Imm(1 << channel));
        self.op("BEQ", To(out));
        self.op("DEX", Not);
        self.op("BNE", To(top));
        self.op("DEY", Not);
        self.op("BNE", To(top));
        self.place(out);
        self.op("TXA", Not);
        self.observe();
    }
}
