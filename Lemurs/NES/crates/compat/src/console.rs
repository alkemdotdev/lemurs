//! The one place that starts a Lemurs machine, and the choices about its power
//! switch. Lemurs suggests a console for each image. An NES-001 ignores four
//! video registers until the first pre-render line. A Famicom accepts them at
//! once, so a program that writes them early only works there.
use anyhow::{Context, Result, ensure};
use lemurs_nes_accelerator::{Device, Machine, Options, Phase, Startup};
use std::str::FromStr;

/// The byte that fills work RAM at power on, in every emulator.
pub const RAM: u8 = 0;

/// The phase that Lemurs starts in unless told otherwise.
pub const USUAL_PHASE: Phase = Phase::ALL[0];

/// What may change at power on. None keeps the suggestion for the image.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub struct Power {
    pub startup: Option<Startup>,
    pub phase: Option<PhaseName>,
    /// Fill work RAM with this byte instead of [RAM].
    pub ram: Option<u8>,
    /// Plug in two standard pads, whatever the header names.
    pub pads: bool,
}

impl Power {
    pub fn startup(startup: Startup) -> Self {
        Self {
            startup: Some(startup),
            ..Self::default()
        }
    }

    pub fn phase(phase: PhaseName) -> Self {
        Self {
            phase: Some(phase),
            ..Self::default()
        }
    }

    pub fn ram(byte: u8) -> Self {
        Self {
            ram: Some(byte),
            ..Self::default()
        }
    }

    pub fn pads() -> Self {
        Self {
            pads: true,
            ..Self::default()
        }
    }

    /// The options that hand this choice to a worker process.
    pub fn arguments(&self) -> Vec<String> {
        let startup = self.startup.map(|s| format!("--startup={}", name(s)));
        let phase = self.phase.map(|phase| format!("--phase={phase}"));
        let ram = self.ram.map(|byte| format!("--ram={byte}"));
        let pads = self.pads.then(|| "--pads".into());
        [startup, phase, ram, pads].into_iter().flatten().collect()
    }
}

pub fn load(image: &[u8], event_driven: bool, power: Power) -> Result<Machine, String> {
    let suggested = Options::suggested(image)?;
    let options = Options {
        event_driven,
        audio: true,
        startup: power.startup.or(suggested.startup),
        phase: power.phase.map(|phase| phase.0),
        ram: Some(power.ram.unwrap_or(RAM)),
        ..suggested
    };
    let mut machine = Machine::load_with(image, &options)?;
    if let Some(devices) = special_devices(image).filter(|_| !power.pads) {
        machine.connect(devices)?;
    }
    Ok(machine)
}

/// The devices that the header names, unless they are two standard pads. The
/// script presses buttons in the first socket, so a gun there gives way to a pad.
pub fn special_devices(image: &[u8]) -> Option<[Device; 4]> {
    let standard = [Device::Pad, Device::Pad, Device::Empty, Device::Empty];
    let mut devices = Device::suggested(image)?;
    let mut probe = Machine::load_event_driven(image).ok()?;
    probe.connect(devices).ok()?;
    if probe.run_frame([0xff, 0]).is_err() {
        devices[0] = Device::Pad;
    }
    (devices != standard).then_some(devices)
}

/// The name that `--startup` accepts.
pub fn name(startup: Startup) -> &'static str {
    match startup {
        Startup::Nes001 => "nes001",
        Startup::Famicom => "famicom",
        Startup::Clone => "clone",
    }
}

/// The console to try next.
pub fn other(startup: Startup) -> Startup {
    match startup {
        Startup::Nes001 => Startup::Famicom,
        Startup::Famicom | Startup::Clone => Startup::Nes001,
    }
}

/// A phase as text, such as `1-get`: the dots that the video chip is ahead of
/// the CPU, and what the DMA unit may do on the first cycle.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct PhaseName(pub Phase);

impl PhaseName {
    /// Every phase except the one that Lemurs usually starts in.
    pub fn others() -> impl Iterator<Item = Self> {
        (Phase::ALL.into_iter().filter(|&phase| phase != USUAL_PHASE)).map(Self)
    }
}

impl std::fmt::Display for PhaseName {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        let Phase { dot, get_first } = self.0;
        write!(f, "{dot}-{}", if get_first { "get" } else { "put" })
    }
}

impl FromStr for PhaseName {
    type Err = anyhow::Error;

    fn from_str(text: &str) -> Result<Self> {
        let (dot, access) = text
            .split_once('-')
            .context("expected a phase like 1-get")?;
        let dot = dot.parse()?;
        ensure!(
            dot < 3 && matches!(access, "get" | "put"),
            "expected a dot from 0 to 2, then get or put"
        );
        let get_first = access == "get";
        Ok(Self(Phase { dot, get_first }))
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::cart;

    /// The marker cartridge without its waits for two vertical blanks.
    fn hasty() -> Vec<u8> {
        let mut image = cart::markers();
        image[16 + 0x1c..16 + 0x26].fill(0xea);
        image
    }

    #[test]
    fn names_survive_the_command_line() {
        for startup in Startup::ALL {
            assert_eq!(name(startup).parse(), Ok(startup));
            assert_ne!(other(startup), startup);
            let power = Power::startup(startup);
            let machine = load(&cart::markers(), true, power).unwrap();
            assert_eq!(machine.startup(), startup);
        }
        for phase in Phase::ALL.map(PhaseName) {
            assert_eq!(phase.to_string().parse::<PhaseName>().unwrap(), phase);
        }
        for bad in ["3-get", "1", "1-read", "-put"] {
            assert!(bad.parse::<PhaseName>().is_err());
        }
        assert_eq!(PhaseName::others().count(), Phase::ALL.len() - 1);
        let power = Power {
            startup: Some(Startup::Famicom),
            phase: Some("2-get".parse().unwrap()),
            ram: Some(255),
            pads: true,
        };
        assert_eq!(
            power.arguments(),
            ["--startup=famicom", "--phase=2-get", "--ram=255", "--pads"]
        );
        assert!(Power::default().arguments().is_empty());
    }

    #[test]
    fn an_early_interrupt_enable_needs_a_famicom_and_gets_one() {
        let image = hasty();
        let served = |power| {
            let mut machine = load(&image, true, power).unwrap();
            for _ in 0..10 {
                machine.run_frame([0, 0]).unwrap();
            }
            cart::count(machine.ram()) > 0
        };
        assert!(!served(Power::startup(Startup::Nes001)));
        assert!(served(Power::startup(Startup::Famicom)));
        assert!(served(Power::default()));
    }

    #[test]
    fn the_usual_phase_is_the_default_and_the_others_differ_from_it() {
        let boundaries = |power| {
            let mut machine = load(&cart::markers(), true, power).unwrap();
            let frame = machine.run_frame([0, 0]).unwrap();
            (frame.cycles, frame.scanline, frame.dot)
        };
        let usual = boundaries(Power::default());
        assert_eq!(boundaries(Power::phase(PhaseName(USUAL_PHASE))), usual);
        let ahead = Power::phase("1-put".parse().unwrap());
        assert_ne!(boundaries(ahead), usual);
    }

    /// Read the first port 24 times, like a program that looks for a Four Score.
    #[test]
    fn the_header_names_the_controllers_unless_pads_are_forced() {
        let mut image = cart::markers();
        // NES 2.0 with a Four Score as the default device.
        (image[7], image[15]) = (8, 2);
        assert_eq!(special_devices(&image).unwrap()[0], Device::FourScore);
        // LDX #1, STX $4016, DEX, STX $4016, LDX #24, then shift the bits into $10.
        let code = [
            0xa2, 1, 0x8e, 0x16, 0x40, 0xca, 0x8e, 0x16, 0x40, 0xa2, 24, //
            0xad, 0x16, 0x40, 0x4a, 0x26, 0x10, 0xca, 0xd0, 0xf7, 0x4c, 0x14, 0x80,
        ];
        image[16..16 + code.len()].copy_from_slice(&code);
        let last = |power| {
            let mut machine = load(&image, true, power).unwrap();
            machine.run_frame([1, 0]).unwrap();
            machine.ram()[0x10]
        };
        // The signature of the adapter, then the ones behind a plain pad.
        assert_eq!(last(Power::default()), 0b0001_0000);
        assert_eq!(last(Power::pads()), 0xff);
        (image[7], image[15]) = (8, 1);
        assert_eq!(special_devices(&image), None);
        // Whatever a header names, the script can press every button.
        for number in 0..0x80 {
            image[15] = number;
            let mut machine = load(&image, true, Power::default()).unwrap();
            assert!(machine.run_frame([0xff, 0]).is_ok(), "device {number}");
        }
    }

    #[test]
    fn work_ram_starts_with_the_chosen_byte() {
        let first = |power| load(&cart::markers(), false, power).unwrap().ram()[0x700];
        assert_eq!(first(Power::default()), RAM);
        assert_eq!(first(Power::ram(0xff)), 0xff);
    }
}
