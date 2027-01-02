//! The devices that a board can carry. Mirrors `Boards/Parts.lean`.
pub(crate) mod a12_counter;
mod eeprom;
mod fds_sound;
mod mmc5_sound;
mod namco163_sound;
mod pic16c54;
#[cfg(test)]
mod sound_tests;
mod sunsoft5b_sound;
mod vrc6_sound;
mod vrc7_sound;

mod sound_tables {
    include!(concat!(env!("OUT_DIR"), "/sound_generated.rs"));
}

pub(crate) use a12_counter::A12Counter;
use eeprom::Eeprom;
use fds_sound::FdsSound;
use mmc5_sound::Mmc5Sound;
use namco163_sound::Namco163Sound;
use pic16c54::Pic16C54;
use sunsoft5b_sound::Sunsoft5BSound;
use vrc6_sound::Vrc6Sound;
use vrc7_sound::Vrc7Sound;

use crate::state::{State, Tape};

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub(crate) enum Part {
    A12Counter,
    Eeprom,
    Mmc5Sound,
    Vrc6Sound,
    Vrc7Sound,
    Namco163Sound,
    Sunsoft5BSound,
    FdsSound,
    Pic16C54,
}

impl Part {
    /// Whether time changes anything that the program or a listener can notice.
    pub(super) fn needs_clock(self, audible: bool) -> bool {
        match self {
            // The board clocks the microcontroller itself, with the CPU's address.
            Part::A12Counter | Part::Pic16C54 => false,
            Part::Eeprom | Part::Mmc5Sound | Part::Namco163Sound | Part::FdsSound => true,
            // The program cannot read these chips.
            Part::Vrc6Sound | Part::Vrc7Sound | Part::Sunsoft5BSound => audible,
        }
    }

    pub(super) fn makes_sound(self) -> bool {
        !matches!(self, Part::A12Counter | Part::Eeprom | Part::Pic16C54)
    }
}

/// What a board last told a part: the part, its port and the value.
pub(crate) type Sent = (Part, u32, u32);

/// Every part exists on every board. A board only reaches those that it names.
#[cfg_attr(test, derive(Debug))]
#[derive(Clone, Default)]
pub(crate) struct Parts {
    pub(crate) a12: A12Counter,
    eeprom: Eeprom,
    mmc5: Mmc5Sound,
    vrc6: Vrc6Sound,
    vrc7: Vrc7Sound,
    namco163: Namco163Sound,
    sunsoft5b: Sunsoft5BSound,
    fds: FdsSound,
    /// Only on a board that names it, so that no other board gets larger.
    pic: Option<Box<Pic16C54>>,
    /// For tools that ask what a write does.
    pub(super) sent: Option<Sent>,
}

impl PartialEq for Parts {
    fn eq(&self, other: &Self) -> bool {
        // Name every field, so that nobody can add one without a decision.
        let Self {
            a12,
            eeprom,
            mmc5,
            vrc6,
            vrc7,
            namco163,
            sunsoft5b,
            fds,
            pic,
            sent: _, // no chip remembers it
        } = other;
        self.a12 == *a12
            && self.eeprom == *eeprom
            && self.mmc5 == *mmc5
            && self.vrc6 == *vrc6
            && self.vrc7 == *vrc7
            && self.namco163 == *namco163
            && self.sunsoft5b == *sunsoft5b
            && self.fds == *fds
            && self.pic == *pic
    }
}

impl Eq for Parts {}

impl Parts {
    /// Hand the extra ROM of the image to a part that holds it.
    pub(super) fn install(&mut self, named: &[Part], rom: &[u8]) {
        if named.contains(&Part::Pic16C54) {
            self.pic = Some(Pic16C54::with_program(rom).into());
        }
    }

    pub(super) fn send(&mut self, part: Part, port: u32, value: u32) {
        self.sent = Some((part, port, value));
        match part {
            Part::A12Counter => self.a12.send(port, value),
            Part::Eeprom => self.eeprom.send(port, value),
            Part::Mmc5Sound => self.mmc5.send(port, value),
            Part::Vrc6Sound => self.vrc6.send(port, value),
            Part::Vrc7Sound => self.vrc7.send(port, value),
            Part::Namco163Sound => self.namco163.send(port, value),
            Part::Sunsoft5BSound => self.sunsoft5b.send(port, value),
            Part::FdsSound => self.fds.send(port, value),
            Part::Pic16C54 => {
                if let Some(pic) = &mut self.pic {
                    pic.send(port, value);
                }
            }
        }
    }

    pub(super) fn ask(&self, part: Part, port: u32) -> u32 {
        match part {
            Part::A12Counter => u32::from(self.a12.pending),
            Part::Eeprom => self.eeprom.ask(port),
            Part::Mmc5Sound => self.mmc5.ask(port),
            Part::Namco163Sound => self.namco163.ask(port),
            Part::FdsSound => self.fds.ask(port),
            Part::Pic16C54 => self.pic.as_ref().map_or(0, |pic| pic.ask(port)),
            // The program can only write these chips.
            Part::Vrc6Sound | Part::Vrc7Sound | Part::Sunsoft5BSound => 0,
        }
    }

    /// Advance one part by some CPU cycles. The A12 counter follows the PPU, and the
    /// microcontroller the CPU's address.
    pub(super) fn advance(&mut self, part: Part, cycles: u32, audible: bool) {
        match part {
            Part::A12Counter | Part::Pic16C54 => {}
            Part::Eeprom => (0..cycles).for_each(|_| self.eeprom.tick()),
            Part::Mmc5Sound => self.mmc5.advance(cycles, audible),
            Part::Vrc6Sound => self.vrc6.advance(cycles),
            Part::Vrc7Sound => self.vrc7.advance(cycles),
            Part::Namco163Sound => self.namco163.advance(cycles),
            Part::Sunsoft5BSound => self.sunsoft5b.advance(cycles),
            Part::FdsSound => self.fds.advance(cycles),
        }
    }

    /// What one sound chip adds to the console's mixer.
    pub(super) fn level(&self, part: Part) -> i32 {
        match part {
            Part::A12Counter | Part::Eeprom | Part::Pic16C54 => 0,
            Part::Mmc5Sound => self.mmc5.level(),
            Part::Vrc6Sound => self.vrc6.level(),
            Part::Vrc7Sound => self.vrc7.level(),
            Part::Namco163Sound => self.namco163.level(),
            Part::Sunsoft5BSound => self.sunsoft5b.level(),
            Part::FdsSound => self.fds.level(),
        }
    }
}

impl State for Parts {
    fn pass(&mut self, tape: &mut impl Tape) {
        // `sent` only serves tools.
        let Self {
            a12,
            eeprom,
            mmc5,
            vrc6,
            vrc7,
            namco163,
            sunsoft5b,
            fds,
            pic,
            sent: _,
        } = self;
        ((a12, eeprom), (mmc5, vrc6)).pass(tape);
        ((vrc7, namco163), (sunsoft5b, fds)).pass(tape);
        // The board decides whether it has one.
        if let Some(pic) = pic {
            pic.pass(tape);
        }
    }
}
