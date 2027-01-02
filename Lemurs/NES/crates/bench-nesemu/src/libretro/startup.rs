//! Settings for hosts that compare pictures. Timed runs use the defaults.
use super::Retro;
use anyhow::{Context, Result, ensure};
use std::{collections::HashMap, ffi::CString};

/// What to ask of a core before it loads a cartridge.
#[derive(Clone, Debug, Default)]
pub struct Startup {
    /// Core options that replace the host's own choice, as (key, value).
    pub options: Vec<(String, String)>,
    /// Accept the 50 frames/s consoles too.
    pub any_region: bool,
}

impl Startup {
    pub(super) fn options(&self) -> Result<HashMap<Vec<u8>, CString>> {
        self.options
            .iter()
            .map(|(key, value)| {
                let value = CString::new(value.as_str()).context("core option holds a NUL")?;
                Ok((key.clone().into_bytes(), value))
            })
            .collect()
    }
}

impl Retro {
    /// Write the CPU's work RAM before the first frame, so that two emulators
    /// start from the same bytes.
    pub fn fill_ram(&mut self, bytes: &[u8; 2048]) -> Result<()> {
        ensure!(self.fresh(), "fill RAM before starting playback");
        ensure!(self.ram()?.len() == bytes.len(), "unexpected RAM size");
        // SAFETY: ram() checked the address and the length. libretro defines
        // this block as writable. &mut self rules out a live borrow of it.
        unsafe {
            (self.memory)(2)
                .cast_mut()
                .copy_from_nonoverlapping(bytes.as_ptr(), bytes.len());
        }
        Ok(())
    }

    /// Run one frame and return its 256 × 240 packed pixels.
    pub fn run_with_picture(&mut self, pad: u8) -> Result<Vec<u32>> {
        self.frame_number = self.frame_number.saturating_add(1);
        self.run_with_crop(pad, 0, 0, 256, 240)
    }

    /// Whether the core refreshes near 60 frames/s.
    pub fn ntsc(&self) -> bool {
        self.fps > 55.0
    }

    fn fresh(&self) -> bool {
        self.frame_number == 0
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn options_reach_the_core_as_c_strings() {
        let choose = |value: &str| Startup {
            options: vec![("nestopia_palette".into(), value.into())],
            any_region: false,
        };
        let options = choose("raw").options().unwrap();
        assert_eq!(options[b"nestopia_palette".as_slice()].as_c_str(), c"raw");
        assert!(choose("r\0w").options().is_err());
    }
}
