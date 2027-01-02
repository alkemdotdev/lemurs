//! FCEUX movie rows are one-based. The neutral first row is the cold boot
//! marker, so row 2 supplies both ports for the first completed picture.
use lemurs_nes_accelerator::{Machine, Output};
use lemurs_nes_movie::{Region, fm2};
use lemurs_nes_tetanes::Frame;
#[cfg(target_arch = "wasm32")]
use wasm_bindgen::prelude::*;

const MAX_ROWS: usize = 100_000;
const CONFIRMATION_ROWS: usize = 900;

/// Check the entire file before exposing either controller to the caller.
#[cfg_attr(target_arch = "wasm32", wasm_bindgen)]
pub struct MovieInputs {
    pads: Vec<[u8; 2]>,
    connected: bool,
    checksum: [u8; 16],
}

#[cfg_attr(target_arch = "wasm32", wasm_bindgen)]
impl MovieInputs {
    #[cfg_attr(target_arch = "wasm32", wasm_bindgen(constructor))]
    pub fn new(movie: &[u8]) -> Result<Self, String> {
        if movie.len() > 4 * 1024 * 1024 {
            return Err("Choose an FM2 of 4 MiB or less.".into());
        }
        let movie = fm2::decode(movie)?;
        if !(2..=MAX_ROWS).contains(&movie.frames.len()) {
            return Err(format!("Expected 2 to {MAX_ROWS} FM2 rows."));
        }
        if movie.region != Region::Ntsc || !movie.ports[0] {
            return Err("Expected an NTSC movie with controller 1 connected.".into());
        }
        let mut checksum = None;
        for (key, value) in &movie.headers {
            match key.as_str() {
                "romChecksum" => checksum = Some(fm2::parse_checksum(value)?),
                "NewPPU" | "RAMInitOption" if value != "0" => {
                    return Err(format!("Unsupported FCEUX setting {key} {value}."));
                }
                _ => {}
            }
        }
        let first = movie.frames[0];
        if first.commands > 1 || first.pads != [0, 0] {
            return Err("FM2 row 1 must be neutral with no command or a reset.".into());
        }
        for (index, frame) in movie.frames.iter().enumerate().skip(1) {
            if frame.commands != 0 {
                return Err(format!(
                    "Unexpected command {} on FM2 row {}.",
                    frame.commands,
                    index + 1
                ));
            }
        }
        Ok(Self {
            pads: movie.frames.into_iter().map(|f| f.pads).collect(),
            connected: movie.ports[1],
            checksum: checksum.ok_or("Missing FM2 romChecksum.")?,
        })
    }

    pub fn length(&self) -> usize {
        self.pads.len()
    }

    /// One pair of input bytes per FM2 row, including the boot marker.
    pub fn inputs(&self) -> Vec<u8> {
        self.pads.as_flattened().to_vec()
    }

    #[cfg_attr(target_arch = "wasm32", wasm_bindgen(js_name = pad2Connected))]
    pub fn pad2_connected(&self) -> bool {
        self.connected
    }

    /// The movie's 16-byte payload checksum. The host verifies the cartridge.
    #[cfg_attr(target_arch = "wasm32", wasm_bindgen(js_name = romChecksum))]
    pub fn rom_checksum(&self) -> Vec<u8> {
        self.checksum.to_vec()
    }
}

/// An immutable input timeline. Each checkpoint includes the picture it
/// represents, so landing directly on one never shows a neighboring frame.
#[cfg_attr(target_arch = "wasm32", wasm_bindgen)]
pub struct MoviePlayer {
    movie: MovieInputs,
    current: Machine,
    row: usize,
    checkpoints: Vec<Machine>,
    stride: usize,
}

#[cfg_attr(target_arch = "wasm32", wasm_bindgen)]
impl MoviePlayer {
    #[cfg_attr(target_arch = "wasm32", wasm_bindgen(constructor))]
    pub fn new(rom: &[u8], movie: &[u8]) -> Result<Self, String> {
        let movie = MovieInputs::new(movie)?;
        let current = Machine::load_with_ports(rom, true, movie.connected)?;
        // Allow 120 KiB for the two pixel planes, 64 KiB for the CPU's address
        // space and 32 KiB for devices, CHR RAM and overhead in addition to a
        // full cartridge.
        let capacity = (32 * 1024 * 1024 / (rom.len() + 216 * 1024)).max(1);
        let stride = (movie.length() + CONFIRMATION_ROWS)
            .div_ceil(capacity)
            .max(60);
        Ok(Self {
            movie,
            checkpoints: vec![current.clone()],
            current,
            row: 1,
            stride,
        })
    }

    pub fn length(&self) -> usize {
        self.movie.length()
    }

    pub fn row(&self) -> usize {
        self.row
    }

    /// Restore the closest already-computed boundary at or before the target.
    /// This does no emulation. A worker can finish the seek in short batches.
    #[cfg_attr(target_arch = "wasm32", wasm_bindgen(js_name = rewindTo))]
    pub fn rewind_to(&mut self, row: usize) -> Result<(), String> {
        let end = self.length() + CONFIRMATION_ROWS;
        if !(1..=end).contains(&row) {
            return Err(format!("Choose an FM2 row from 1 to {end}."));
        }
        let index = ((row - 1) / self.stride).min(self.checkpoints.len() - 1);
        let saved = index * self.stride + 1;
        if self.row > row || self.row < saved {
            self.current = self.checkpoints[index].clone();
            self.row = saved;
        }
        Ok(())
    }

    /// Play neutral input after the final row for ending confirmation only.
    #[cfg_attr(target_arch = "wasm32", wasm_bindgen(js_name = seekTo))]
    pub fn seek_to(&mut self, row: usize) -> Result<(), String> {
        self.rewind_to(row)?;
        while self.row < row {
            let next = self.row + 1;
            let pads = self.movie.pads.get(self.row).copied().unwrap_or_default();
            let save = self.row.is_multiple_of(self.stride);
            let output = if save || next == row {
                Output::Full
            } else {
                Output::State
            };
            if let Err(error) = self.current.advance(pads, output) {
                // Discard partial machine state. A failed step cannot become
                // a starting point for a later seek.
                let index = (self.row - 1) / self.stride;
                self.current = self.checkpoints[index].clone();
                self.row = index * self.stride + 1;
                return Err(format!("FM2 row {next}: {error}"));
            }
            self.row = next;
            if save {
                self.checkpoints.push(self.current.clone());
            }
        }
        Ok(())
    }

    /// Compare RAM at every aligned boundary, including both the current
    /// pair and the last row of the left movie. The right movie starts at
    /// its own cursor and advances by the same number of rows. Callers can
    /// scan a few rows at a time and cancel between calls. Return the left
    /// row of the first difference, leaving both players there, or `None`
    /// with both at the final boundary. A scan never changes the inputs.
    #[cfg_attr(target_arch = "wasm32", wasm_bindgen(js_name = firstRamDiff))]
    pub fn first_ram_diff(
        &mut self,
        other: &mut MoviePlayer,
        last: usize,
        address: Option<usize>,
    ) -> Result<Option<usize>, String> {
        if !(self.row..=self.length() + CONFIRMATION_ROWS).contains(&last)
            || last - self.row > other.length() + CONFIRMATION_ROWS - other.row
        {
            return Err("RAM scan exceeds the aligned movie range.".into());
        }
        if address.is_some_and(|a| a >= self.current.ram().len()) {
            return Err("Choose a work RAM address from $0000 to $07ff.".into());
        }
        loop {
            let left = self.current.ram();
            let right = other.current.ram();
            let differs = match address {
                Some(a) => left[a] != right[a],
                None => left != right,
            };
            if differs {
                return Ok(Some(self.row));
            }
            if self.row == last {
                return Ok(None);
            }
            self.seek_to(self.row + 1).map_err(|e| format!("A · {e}"))?;
            other
                .seek_to(other.row + 1)
                .map_err(|e| format!("B · {e}"))?;
        }
    }

    pub fn ram(&self) -> Vec<u8> {
        self.current.ram().to_vec()
    }

    /// The first row has no rendered pixels. Return an opaque black picture.
    pub fn rgba(&self) -> Result<Vec<u8>, String> {
        let mut picture = Frame::default();
        if let Some((colors, emphasis)) = self.current.last_video() {
            picture.render_planes(colors, emphasis)?;
        }
        Ok(picture.rgba().to_vec())
    }
}
