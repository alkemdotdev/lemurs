//! One interface over the two Lemurs engines and any libretro core.
use crate::calibration::{Calibration, Decoder};
use crate::console::{self, Power};
use crate::recording::{Digest, digest};
use anyhow::{Result, ensure};
use bench_nesemu::libretro::{Retro, Startup as CoreSettings};
use lemurs_nes_accelerator::{AREA, Machine, Region, Startup};
use std::{
    fmt,
    panic::{AssertUnwindSafe, catch_unwind},
    path::{Path, PathBuf},
};

/// Which emulator a worker process runs.
#[derive(Clone, Debug, PartialEq, Eq)]
pub enum Engine {
    Native,
    EventDriven,
    /// A trusted libretro library.
    Core(PathBuf),
}

impl Engine {
    /// A short name for reports. A core uses its file name without the
    /// `_libretro` ending.
    pub fn label(&self) -> String {
        match self {
            Self::Native => "native".into(),
            Self::EventDriven => "event-driven".into(),
            Self::Core(path) => {
                let stem = path.file_stem().unwrap_or_default().to_string_lossy();
                stem.trim_end_matches("_libretro").to_owned()
            }
        }
    }
}

/// The picture of one step and, on Lemurs, a digest of every other field.
pub struct Shown {
    pub colors: Vec<u8>,
    pub emphasis: Vec<u8>,
    pub state: Option<Digest>,
}

impl Default for Shown {
    fn default() -> Self {
        Self {
            colors: vec![0; AREA],
            emphasis: vec![0; AREA],
            state: None,
        }
    }
}

/// The step that broke and where the CPU was.
#[derive(Debug)]
pub struct Fault {
    pub pc: Option<u16>,
    pub reason: String,
    /// The CPU jammed. The next step finishes the picture, and the other
    /// chips go on as they do on a console.
    pub jam: bool,
}

impl fmt::Display for Fault {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.write_str(&self.reason)
    }
}

impl std::error::Error for Fault {}

pub trait Player {
    fn name(&self) -> String;
    /// False for a 50 frames/s console.
    fn ntsc(&self) -> bool;
    /// How a Lemurs machine powered on. Unknown for other emulators.
    fn startup(&self) -> Option<Startup> {
        None
    }
    /// Hold these buttons for one picture.
    fn step(&mut self, pad: u8, shown: &mut Shown) -> Result<(), Fault>;
    /// The CPU's 2 KiB of work RAM.
    fn ram(&self) -> Result<Vec<u8>>;
}

/// Start an engine, or say why it refuses the image.
///
/// # Safety
/// The caller must trust the library behind [Engine::Core].
pub unsafe fn start(
    engine: &Engine,
    image: &[u8],
    calibration: &Calibration,
    power: Power,
) -> Result<Box<dyn Player>> {
    Ok(match engine {
        Engine::Native => Box::new(Lemurs::load(image, false, power)?),
        Engine::EventDriven => Box::new(Lemurs::load(image, true, power)?),
        // SAFETY: forwarded from the caller.
        Engine::Core(path) => Box::new(unsafe { Core::load(path, image, calibration, power)? }),
    })
}

struct Lemurs {
    machine: Machine,
    event_driven: bool,
    pc: Option<u16>,
    jammed: bool,
}

impl Lemurs {
    fn load(image: &[u8], event_driven: bool, power: Power) -> Result<Self> {
        // Sound joins the state digest. Both engines must agree on it too.
        let load = || console::load(image, event_driven, power);
        let machine = catch_unwind(load).map_err(|cause| anyhow::anyhow!(panicked(&*cause)))?;
        Ok(Self {
            machine: machine.map_err(anyhow::Error::msg)?,
            event_driven,
            pc: None,
            jammed: false,
        })
    }
}

/// The text of a caught panic.
pub fn panicked(cause: &(dyn std::any::Any + Send)) -> String {
    let text = cause.downcast_ref::<String>().map(String::as_str);
    let text = text.or_else(|| cause.downcast_ref::<&str>().copied());
    format!("panic: {}", text.unwrap_or("unknown cause"))
}

/// The address in a message such as `CPU jam: opcode $02 at $8123`.
fn address(message: &str) -> Option<u16> {
    let (_, digits) = message.rsplit_once("at $")?;
    u16::from_str_radix(digits.get(..4)?, 16).ok()
}

impl Player for Lemurs {
    fn name(&self) -> String {
        let engine = if self.event_driven {
            "event-driven"
        } else {
            "native"
        };
        format!("Lemurs {engine}")
    }

    fn ntsc(&self) -> bool {
        self.machine.region() == Region::Ntsc
    }

    fn startup(&self) -> Option<Startup> {
        Some(self.machine.startup())
    }

    fn step(&mut self, pad: u8, shown: &mut Shown) -> Result<(), Fault> {
        let (machine, jammed) = (&mut self.machine, self.jammed);
        let run = move || {
            let machine = machine;
            if jammed {
                machine.run_jammed()
            } else {
                machine.run_frame([pad, 0])
            }
        };
        let result = catch_unwind(AssertUnwindSafe(run));
        let frame = match result.unwrap_or_else(|cause| Err(panicked(&*cause))) {
            Ok(frame) => frame,
            Err(reason) => {
                self.jammed = reason.starts_with("CPU jam");
                return Err(Fault {
                    pc: address(&reason).or(self.pc),
                    reason,
                    jam: self.jammed,
                });
            }
        };
        self.pc = Some(frame.pc);
        shown.colors.copy_from_slice(frame.colors);
        shown.emphasis.copy_from_slice(frame.emphasis);
        let sound: Vec<u8> = frame.audio.iter().flat_map(|s| s.to_le_bytes()).collect();
        let fields = digest(&[
            &frame.cycles.to_le_bytes(),
            &frame.scanline.to_le_bytes(),
            &frame.dot.to_le_bytes(),
            &frame.pc.to_le_bytes(),
            &frame.registers,
            frame.ram,
            frame.colors,
            frame.emphasis,
            &sound,
        ]);
        shown.state = Some(digest(&[
            &fields.to_le_bytes(),
            self.machine.cartridge_ram(),
        ]));
        Ok(())
    }

    fn ram(&self) -> Result<Vec<u8>> {
        Ok(self.machine.ram().to_vec())
    }
}

struct Core {
    retro: Retro,
    decoder: Decoder,
}

/// Ask for color numbers instead of a display palette, zeroed memories and
/// the plain picture. A core ignores the keys of the others.
pub fn core_settings() -> CoreSettings {
    let options = [
        ("mesen_palette", "Raw"),
        ("mesen_hdpacks", "disabled"),
        ("mesen_overscan_left", "None"),
        ("mesen_overscan_right", "None"),
        ("mesen_overscan_up", "None"),
        ("mesen_overscan_down", "None"),
        ("fceumm_palette", "raw"),
        ("fceumm_hdpacks", "disabled"),
        ("fceumm_ramstate", "fill $00"),
        ("nestopia_palette", "raw"),
        ("nestopia_ram_power_state", "0x00"),
    ];
    CoreSettings {
        options: options.map(|(k, v)| (k.into(), v.into())).into(),
        any_region: true,
    }
}

impl Core {
    /// # Safety
    /// As for [Retro::load].
    unsafe fn load(
        path: &Path,
        image: &[u8],
        calibration: &Calibration,
        power: Power,
    ) -> Result<Self> {
        // SAFETY: forwarded from the caller.
        let mut retro = unsafe { Retro::load_with(path, image, &core_settings())? };
        retro.fill_ram(&[power.ram.unwrap_or(console::RAM); 2048])?;
        Ok(Self {
            retro,
            decoder: Decoder::new(calibration)?,
        })
    }
}

impl Player for Core {
    fn name(&self) -> String {
        self.retro.name()
    }

    fn ntsc(&self) -> bool {
        self.retro.ntsc()
    }

    fn step(&mut self, pad: u8, shown: &mut Shown) -> Result<(), Fault> {
        let mut run = || -> Result<()> {
            let pixels = self.retro.run_with_picture(pad)?;
            ensure!(pixels.len() == AREA, "incomplete picture");
            self.decoder.decode(&pixels, shown)
        };
        run().map_err(|error| Fault {
            pc: None,
            reason: error.to_string(),
            jam: false,
        })
    }

    fn ram(&self) -> Result<Vec<u8>> {
        Ok(self.retro.ram()?.to_vec())
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn labels_and_fault_addresses_come_from_plain_text() {
        let core = Engine::Core("/somewhere/mesen_libretro.dylib".into());
        assert_eq!(core.label(), "mesen");
        assert_eq!(address("CPU jam: opcode $02 at $8123"), Some(0x8123));
        assert_eq!(address("DMA failed to finish"), None);
        assert_eq!(address("at $12"), None);
    }

    #[test]
    fn a_jam_reports_its_instruction() {
        let mut image = crate::cart::markers();
        image[16] = 0x02;
        let mut player = Lemurs::load(&image, false, Power::default()).unwrap();
        let fault = player.step(0, &mut Shown::default()).unwrap_err();
        assert_eq!(fault.pc, Some(0x8000));
        assert!(fault.jam && fault.reason.contains("jam"));
        // The picture chip draws on without the CPU.
        let mut shown = Shown::default();
        player.step(0, &mut shown).unwrap();
        assert!(crate::recording::plain(&shown.colors));
        image[4] = 0;
        assert!(Lemurs::load(&image, true, Power::default()).is_err());
    }
}
