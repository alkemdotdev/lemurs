//! The one place that starts a Lemurs machine. An NES-001 ignores four video
//! registers until the first pre-render line. A Famicom accepts them at once,
//! so a program that writes them early only works there.
use lemurs_nes_accelerator::{Machine, Options, Startup};

/// Without a startup the engine picks the usual one for the board.
pub fn load(image: &[u8], event_driven: bool, startup: Option<Startup>) -> Result<Machine, String> {
    let options = Options {
        event_driven,
        audio: true,
        startup,
        ..Options::default()
    };
    Machine::load_with(image, &options)
}

/// The name that `--startup` accepts.
pub fn name(startup: Startup) -> &'static str {
    match startup {
        Startup::Nes001 => "nes001",
        Startup::Famicom => "famicom",
    }
}

/// The console to try next.
pub fn other(startup: Startup) -> Startup {
    match startup {
        Startup::Nes001 => Startup::Famicom,
        Startup::Famicom => Startup::Nes001,
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::cart;

    #[test]
    fn names_survive_the_command_line() {
        for startup in Startup::ALL {
            assert_eq!(name(startup).parse(), Ok(startup));
            assert_eq!(other(other(startup)), startup);
            let machine = load(&cart::markers(), true, Some(startup)).unwrap();
            assert_eq!(machine.startup(), startup);
        }
    }

    #[test]
    fn only_a_famicom_accepts_an_early_interrupt_enable() {
        // Skip the waits for two vertical blanks and enable interrupts at once.
        let mut image = cart::markers();
        image[16 + 0x1c..16 + 0x26].fill(0xea);
        for (startup, served) in [(Startup::Nes001, false), (Startup::Famicom, true)] {
            let mut machine = load(&image, true, Some(startup)).unwrap();
            for _ in 0..10 {
                machine.run_frame([0, 0]).unwrap();
            }
            assert_eq!(cart::count(machine.ram()) > 0, served);
        }
    }
}
