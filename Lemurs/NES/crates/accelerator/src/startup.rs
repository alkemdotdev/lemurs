//! What the power switch and the reset button do. Mirrors `Lemurs/NES/Startup.lean`.
use crate::{Machine, Options, Output, bus::Cycles, region::Region};
use std::str::FromStr;

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Startup {
    /// A reset restarts the CPU and the video chip together. Writes to $2000,
    /// $2001, $2005 and $2006 then wait for the first pre-render line.
    Nes001,
    /// The video chip is ready before the CPU, and a reset leaves it alone.
    Famicom,
    /// A Famicom whose frame interrupt stays masked until a program writes $4017.
    Clone,
}

/// Frame interrupts in a row that nobody acknowledged. A prototype of Block Out gets
/// over 334 of them. Two pirate games take 72 in every picture and stay blank.
const UNANSWERED: u32 = 500;

/// How the clocks of the chips line up when the power comes on. Real consoles start
/// in any of these phases. A program that counts idle cycles, such as one that
/// stirs its random numbers while it waits, then takes another path.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct Phase {
    /// Dots that the video chip is ahead of the first CPU cycle, from 0 to 2.
    pub dot: u8,
    /// Whether the DMA unit could read on that cycle. It reads on every second one.
    pub get_first: bool,
}

impl Phase {
    pub const ALL: [Self; 6] = {
        let mut all = [Self {
            dot: 0,
            get_first: false,
        }; 6];
        let mut i = 0;
        while i < 6 {
            all[i].dot = i as u8 % 3;
            all[i].get_first = i >= 3;
            i += 1;
        }
        all
    };
}

impl Startup {
    pub const ALL: [Self; 3] = [Self::Nes001, Self::Famicom, Self::Clone];

    /// The usual console of a region. The one for a Dendy is inferred, not
    /// documented. Startup.lean gives the evidence.
    pub(crate) fn of_region(region: Region) -> Self {
        match region {
            Region::Dendy => Self::Famicom,
            Region::Ntsc | Region::Pal => Self::Nes001,
        }
    }

    /// Choose the console that the program was written for. No header names it.
    ///
    /// Some programs set up the video chip right after the power switch. A Famicom
    /// obeys. An NES-001 ignores them until its first pre-render line, and some then
    /// stay blank. So this plays two pictures on an NES-001 and asks whether a write
    /// got lost. A program that waits for the chip runs on both.
    ///
    /// Others enable interrupts and never acknowledge the one that the sound chip
    /// raises in each picture. A genuine console then runs little but their handler.
    /// They were written for a clone that keeps this interrupt masked.
    pub fn suggested(image: &[u8], options: &Options) -> Result<Self, String> {
        let usual = Options {
            startup: None,
            ..*options
        };
        let mut machine = Machine::load_with(image, &usual)?;
        if machine.startup() == Self::Nes001 {
            for _ in 0..2 {
                // A program that crashes this early has shown what it does.
                if machine.advance([0; 2], Output::State).is_err() {
                    break;
                }
            }
        }
        let startup = if machine.bus.ppu.lost_write {
            Self::Famicom
        } else {
            machine.startup()
        };
        let given = Options {
            startup: Some(startup),
            ..*options
        };
        let drowns = Machine::load_with(image, &given)?.drowns_in_interrupts();
        Ok(if drowns { Self::Clone } else { startup })
    }
}

impl Machine {
    /// Play some pictures on the scalar engine, which shows every interrupt.
    fn drowns_in_interrupts(&mut self) -> bool {
        let Self { cpu, bus, .. } = self;
        let end = bus.completed() + 14;
        let mut unanswered = 0;
        while bus.completed() < end {
            if !bus.apu.frame_irq() {
                unanswered = 0;
            } else if bus.enters_frame_interrupt() {
                unanswered += 1;
                if unanswered > UNANSWERED {
                    return true;
                }
            }
            let (old, interrupt) = (cpu.p, bus.interrupt());
            bus.begin(interrupt);
            let step = Self::step(cpu, &mut Cycles::<false>(bus), interrupt);
            // A program that crashes this early has shown what it does.
            if step.and_then(|()| bus.end(old, cpu.p)).is_err() {
                return false;
            }
        }
        false
    }
}

impl FromStr for Startup {
    type Err = String;

    fn from_str(text: &str) -> Result<Self, String> {
        match text {
            "nes001" => Ok(Self::Nes001),
            "famicom" => Ok(Self::Famicom),
            "clone" => Ok(Self::Clone),
            _ => Err(format!(
                "unknown startup '{text}', expected nes001, famicom or clone"
            )),
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    /// Run some code from $8000 and then loop.
    fn image(code: &[u8]) -> Vec<u8> {
        let mut image = b"NES\x1a\x02\x01\0\0\0\0\0\0\0\0\0\0".to_vec();
        image.extend(code);
        let here = 0x8000 + code.len() as u16;
        image.push(0x4c);
        image.extend(here.to_le_bytes());
        image.resize(16 + 0x7ffc, 0);
        image.extend([0, 0x80, 0, 0x80]);
        image.resize(16 + 0x8000 + 0x2000, 0);
        image
    }

    #[test]
    fn a_program_that_never_waits_for_the_video_chip_gets_a_famicom() {
        // LDA #value, STA $2000
        let at_once = |value| image(&[0xa9, value, 0x8d, 0, 0x20]);
        // Two rounds of BIT $2002, BPL before the same write.
        let wait = [0x2c, 2, 0x20, 0x10, 0xfb];
        let patient = image(&[&wait[..], &wait, &[0xa9, 0x80, 0x8d, 0, 0x20]].concat());
        let suggest = |image: &[u8], options| Startup::suggested(image, &options).unwrap();
        for event_driven in [false, true] {
            let options = Options {
                event_driven,
                ..Options::default()
            };
            assert_eq!(suggest(&at_once(0x80), options), Startup::Famicom);
            // A zero asks for what the chip does anyway.
            assert_eq!(suggest(&at_once(0), options), Startup::Nes001);
            assert_eq!(suggest(&patient, options), Startup::Nes001);
        }
        let options = Options::suggested(&at_once(0x80)).unwrap();
        assert_eq!(options.startup, Some(Startup::Famicom));
        let machine = Machine::load_with(&at_once(0x80), &options).unwrap();
        assert_eq!(machine.ram(), &[0; 2048]);
        assert_ne!(Machine::load(&patient).unwrap().ram(), &[0; 2048]);
        // Enable interrupts and wait. This handler never looks at $4015.
        let mut storm = image(&[0x58]);
        let handler = 16 + 0x100;
        storm[handler] = 0x40;
        storm[16 + 0x7ffe..16 + 0x8000].copy_from_slice(&[0, 0x81]);
        assert_eq!(suggest(&storm, options), Startup::Clone);
        // LDA $4015, RTI
        storm[handler..handler + 4].copy_from_slice(&[0xad, 0x15, 0x40, 0x40]);
        assert_eq!(suggest(&storm, options), Startup::Nes001);
        // A Dendy starts like a Famicom whatever the program does.
        let dendy = Options {
            region: Some(Region::Dendy),
            ..Options::default()
        };
        assert_eq!(suggest(&patient, dendy), Startup::Famicom);
    }
}
