//! Measure how an emulator draws each NES color and when its first picture
//! arrives. [cart::markers] shows every color with every emphasis in turn.
use crate::{
    cart,
    console::Power,
    player::{Engine, Shown, core_settings},
};
use anyhow::{Context, Result, ensure};
use bench_nesemu::libretro::Retro;
use serde::{Deserialize, Serialize};
use std::{collections::HashMap, path::Path};

/// 64 colors times 8 emphasis settings.
const CODES: usize = 512;
/// Enough steps to show every code twice after any plausible start.
const STEPS: u32 = 2 * CODES as u32 + 32;
/// The cores filter opposite directions, so the probe holds other buttons.
const PROBE: u32 = 15;

#[derive(Clone, Debug, Default, PartialEq, Serialize, Deserialize)]
pub struct Calibration {
    pub engine: String,
    /// Steps before the first vertical interrupt of an ordinary start.
    pub lead: u32,
    /// The packed pixel for each code. Bits 0 to 5 hold the color and bits 6
    /// to 8 the emphasis. Empty for Lemurs, which reports codes directly.
    pub pixels: Vec<u32>,
}

impl Calibration {
    /// # Safety
    /// The caller must trust the library behind [Engine::Core].
    pub unsafe fn measure(engine: &Engine) -> Result<Self> {
        let image = cart::markers();
        match engine {
            // SAFETY: forwarded from the caller.
            Engine::Core(path) => unsafe { Self::core(path, &image) },
            _ => {
                // SAFETY: this engine loads no library.
                let mut player = unsafe {
                    crate::player::start(engine, &image, &Self::default(), Power::default())?
                };
                let lead = lead(|pad| {
                    player.step(pad, &mut Shown::default())?;
                    player.ram()
                })?;
                Ok(Self {
                    engine: player.name(),
                    lead,
                    pixels: Vec::new(),
                })
            }
        }
    }

    unsafe fn core(path: &Path, image: &[u8]) -> Result<Self> {
        // SAFETY: forwarded from the caller.
        let mut retro = unsafe { Retro::load_with(path, image, &core_settings())? };
        // No core fills its RAM with this byte by itself.
        let start = [0xa5; 2048];
        retro.fill_ram(&start)?;
        let mut shown = Vec::new();
        let lead = lead(|pad| {
            shown.push(retro.run_with_picture(pad)?);
            Ok(retro.ram()?.to_vec())
        })?;
        ensure!(
            retro.ram()?[cart::UNTOUCHED] == start[cart::UNTOUCHED],
            "the core replaced the RAM that it was given"
        );
        // The picture of step lead + n shows code n. Check it a cycle later.
        let pixel = |n: usize| -> Result<u32> {
            let picture = &shown[lead as usize + n];
            let first = picture[0];
            ensure!(picture.iter().all(|&p| p == first), "code {n} is not flat");
            Ok(first)
        };
        let pixels = (0..CODES).map(pixel).collect::<Result<Vec<_>>>()?;
        for (n, &want) in pixels.iter().enumerate() {
            ensure!(pixel(n + CODES)? == want, "code {n} changed color");
        }
        Ok(Self {
            engine: retro.name(),
            lead,
            pixels,
        })
    }

    /// The lowest color that the emulator draws the same way. Every color
    /// maps to itself when the emulator reports raw color numbers.
    pub fn classes(&self) -> [u8; 64] {
        std::array::from_fn(|color| match self.pixels.get(color) {
            Some(pixel) => self.pixels.iter().position(|p| p == pixel).unwrap() as u8 & 63,
            None => color as u8,
        })
    }
}

/// Feed a changing pad and ask the cartridge which step each interrupt saw.
fn lead(mut step: impl FnMut(u8) -> Result<Vec<u8>>) -> Result<u32> {
    let mut ram = Vec::new();
    for n in 0..STEPS {
        ram = step((n % PROBE) as u8)?;
    }
    let served = cart::count(&ram);
    let lead = STEPS.checked_sub(served).context("too many interrupts")?;
    ensure!(
        (cart::LOG.len() as u32..STEPS).contains(&served) && lead < PROBE,
        "the calibration cartridge served {served} interrupts in {STEPS} frames"
    );
    for n in 0..cart::LOG.len() {
        let want = ((n as u32 + lead) % PROBE) as u8;
        let got = cart::logged(&ram, n);
        ensure!(
            got == want,
            "interrupt {n} read pad {got:#04x}, expected {want:#04x} at lead {lead}"
        );
    }
    Ok(lead)
}

/// Turns packed pixels back into color codes.
pub struct Decoder {
    codes: HashMap<u32, u16>,
}

impl Decoder {
    pub fn new(calibration: &Calibration) -> Result<Self> {
        ensure!(
            calibration.pixels.len() == CODES,
            "calibrate this core before playing an image"
        );
        // Keep the lowest code of each pixel, as Calibration::classes does.
        let pairs = calibration.pixels.iter().zip(0..CODES as u16).rev();
        Ok(Self {
            codes: pairs.map(|(&pixel, code)| (pixel, code)).collect(),
        })
    }

    pub fn decode(&self, pixels: &[u32], shown: &mut Shown) -> Result<()> {
        // Neighbors usually share a color, so look up each run once.
        let (mut last, mut code) = (None, 0);
        let planes = shown.colors.iter_mut().zip(&mut shown.emphasis);
        for (&pixel, (color, emphasis)) in pixels.iter().zip(planes) {
            if last != Some(pixel) {
                code = *(self.codes.get(&pixel))
                    .with_context(|| format!("pixel {pixel:#08x} is no calibrated color"))?;
                last = Some(pixel);
            }
            *color = code as u8 & 63;
            *emphasis = (code >> 6) as u8;
        }
        Ok(())
    }
}

/// Map a picture onto shared color classes before comparing it.
pub fn canonical(picture: &[u8], classes: &[u8; 64]) -> Vec<u8> {
    (picture
        .iter()
        .map(|&color| classes[usize::from(color & 63)]))
    .collect()
}

/// Classes that hold for both emulators.
pub fn shared_classes(a: &[u8; 64], b: &[u8; 64]) -> [u8; 64] {
    let mut classes: [u8; 64] = std::array::from_fn(|color| color as u8);
    // Joining two colors can join their groups, so repeat until it settles.
    loop {
        let before = classes;
        for color in 0..64 {
            for map in [a, b] {
                let (x, y) = (classes[color], classes[usize::from(map[color])]);
                let (low, high) = (x.min(y), x.max(y));
                for class in &mut classes {
                    if *class == high {
                        *class = low;
                    }
                }
            }
        }
        if classes == before {
            return classes;
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::recording::plain;
    use lemurs_nes_accelerator::AREA;

    #[test]
    fn both_lemurs_engines_start_together() {
        // SAFETY: these engines load no library.
        let measure = |engine| unsafe { Calibration::measure(&engine).unwrap() };
        let (native, event_driven) = (measure(Engine::Native), measure(Engine::EventDriven));
        assert_eq!(native.lead, event_driven.lead);
        assert!(native.pixels.is_empty());
        assert_eq!(native.classes()[63], 63);
    }

    #[test]
    fn colors_that_look_alike_share_a_class() {
        let mut calibration = Calibration {
            pixels: (0..CODES as u32).collect(),
            ..Calibration::default()
        };
        calibration.pixels[0x0f] = calibration.pixels[0x0d];
        let classes = calibration.classes();
        assert_eq!((classes[0x0f], classes[0x0e]), (0x0d, 0x0e));
        let decoder = Decoder::new(&calibration).unwrap();
        let mut shown = Shown::default();
        let mut pixels = vec![0x0d; AREA];
        pixels[1] = 5 << 6 | 0x21;
        decoder.decode(&pixels, &mut shown).unwrap();
        assert_eq!((shown.colors[0], shown.emphasis[0]), (0x0d, 0));
        assert_eq!((shown.colors[1], shown.emphasis[1]), (0x21, 5));
        assert!(!plain(&shown.colors));
        pixels[2] = 9999;
        assert!(decoder.decode(&pixels, &mut shown).is_err());
    }

    #[test]
    fn shared_classes_join_chains_from_both_sides() {
        let identity: [u8; 64] = std::array::from_fn(|i| i as u8);
        let (mut a, mut b) = (identity, identity);
        a[5] = 3;
        b[9] = 5;
        let shared = shared_classes(&a, &b);
        assert_eq!((shared[3], shared[5], shared[9]), (3, 3, 3));
        assert_eq!(shared_classes(&identity, &identity), identity);
        assert_eq!(canonical(&[9, 4], &shared), [3, 4]);
    }
}
