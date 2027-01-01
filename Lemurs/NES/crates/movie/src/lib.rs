//! NES power-on movies with one input sample per recorded frame.
//!
//! A row describes the start of a frame. It supplies no CPU-cycle timestamp,
//! lag marker or finish condition.
//!
//! ```
//! use lemurs_nes_movie::{Format, fm2};
//!
//! let movie = fm2::decode(include_bytes!("../examples/two-pads.fm2"))?;
//! assert_eq!(movie.frames[0].pads, [0x81, 0x0c]);
//! let json = Format::Json.encode(&movie)?;
//! assert_eq!(Format::Json.decode(&json)?, movie);
//! # Ok::<(), String>(())
//! ```

pub mod bk2;
mod checksum;
pub mod fcm;
pub mod fm2;

pub use bk2::decode_quicknes;

use serde::{Deserialize, Serialize};
use std::{fs::File, io::Read, path::Path};

pub const MAX_FRAMES: usize = 1_000_000;
pub const MAX_BYTES: usize = 128 * 1024 * 1024;
const MAX_HEADERS: usize = 4096;
const MAX_HEADER_BYTES: usize = 1024 * 1024;

#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "lowercase")]
pub enum Region {
    Ntsc,
    Pal,
}

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Frame {
    /// FM2 flags at the start of this frame. Bit 0 resets and bit 1 powers on.
    pub commands: u8,
    /// A, B, Select, Start, Up, Down, Left, Right from bit 0 to bit 7.
    pub pads: [u8; 2],
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Movie {
    pub region: Region,
    /// True for a connected standard gamepad.
    pub ports: [bool; 2],
    /// Ordered source metadata. Repeated `author` values retain credit order.
    #[serde(deserialize_with = "bounded::<_, _, MAX_HEADERS>")]
    pub headers: Vec<(String, String)>,
    #[serde(deserialize_with = "bounded::<_, _, MAX_FRAMES>")]
    pub frames: Vec<Frame>,
}

// Stop before a compact JSON array can expand into millions of headers.
fn bounded<'de, D, T, const LIMIT: usize>(de: D) -> Result<Vec<T>, D::Error>
where
    D: serde::Deserializer<'de>,
    T: Deserialize<'de>,
{
    struct Rows<T, const N: usize>(std::marker::PhantomData<T>);

    impl<'de, T: Deserialize<'de>, const N: usize> serde::de::Visitor<'de> for Rows<T, N> {
        type Value = Vec<T>;

        fn expecting(&self, f: &mut std::fmt::Formatter) -> std::fmt::Result {
            write!(f, "an array of at most {N} entries")
        }

        fn visit_seq<A: serde::de::SeqAccess<'de>>(self, mut seq: A) -> Result<Vec<T>, A::Error> {
            let mut rows = Vec::new();
            while let Some(row) = seq.next_element()? {
                if rows.len() == N {
                    return Err(serde::de::Error::invalid_length(N + 1, &self));
                }
                rows.push(row);
            }
            Ok(rows)
        }
    }
    de.deserialize_seq(Rows::<T, LIMIT>(std::marker::PhantomData))
}

impl Movie {
    /// Check invariants after editing and before encoding or replaying.
    pub fn validate(&self) -> Result<(), String> {
        if self.frames.is_empty() || self.frames.len() > MAX_FRAMES {
            return Err(format!(
                "expected 1..={MAX_FRAMES} frames, got {}",
                self.frames.len()
            ));
        }
        if self.headers.len() > MAX_HEADERS {
            return Err(format!("movie exceeds {MAX_HEADERS} headers"));
        }
        let mut bytes = 0;
        for (index, (key, value)) in self.headers.iter().enumerate() {
            if key.is_empty()
                || key.contains(char::is_control)
                || value.contains(['\n', '\r', '\0'])
            {
                return Err(format!("invalid movie header at index {index}"));
            }
            if matches!(
                key.as_str(),
                "version"
                    | "palFlag"
                    | "fourscore"
                    | "microphone"
                    | "port0"
                    | "port1"
                    | "port2"
                    | "FDS"
                    | "binary"
                    | "length"
                    | "savestate"
                    | "saveram"
            ) {
                return Err(format!("header {key} cannot override movie settings"));
            }
            bytes += key.len() + value.len();
            if bytes > MAX_HEADER_BYTES {
                return Err(format!("movie headers exceed {MAX_HEADER_BYTES} bytes"));
            }
        }
        for (index, frame) in self.frames.iter().enumerate() {
            if frame.commands & !3 != 0 {
                return Err(format!(
                    "frame {index}: unsupported command flags {:#04x}",
                    frame.commands
                ));
            }
            for (port, connected) in self.ports.iter().enumerate() {
                if !connected && frame.pads[port] != 0 {
                    return Err(format!("frame {index}: input on disconnected port {port}"));
                }
            }
        }
        Ok(())
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Format {
    Bk2,
    Fcm,
    Fm2,
    Json,
}

impl Format {
    pub fn from_path(path: &Path) -> Result<Self, String> {
        let extension = path
            .extension()
            .and_then(|name| name.to_str())
            .unwrap_or("");
        match extension.to_ascii_lowercase().as_str() {
            "bk2" => Ok(Self::Bk2),
            "fcm" => Ok(Self::Fcm),
            "fm2" => Ok(Self::Fm2),
            "json" => Ok(Self::Json),
            _ => Err("expected .bk2, .fcm, .fm2 or .json".into()),
        }
    }

    pub fn decode(self, bytes: &[u8]) -> Result<Movie, String> {
        if bytes.len() > MAX_BYTES {
            return Err(format!("movie exceeds {MAX_BYTES} bytes"));
        }
        match self {
            Self::Bk2 => bk2::decode(bytes),
            Self::Fcm => fcm::decode(bytes),
            Self::Fm2 => fm2::decode(bytes),
            Self::Json => {
                let movie: Movie = serde_json::from_slice(bytes).map_err(|e| e.to_string())?;
                movie.validate()?;
                Ok(movie)
            }
        }
    }

    pub fn encode(self, movie: &Movie) -> Result<Vec<u8>, String> {
        match self {
            Self::Bk2 => bk2::encode(movie),
            Self::Fcm => fcm::encode(movie),
            Self::Fm2 => fm2::encode(movie),
            Self::Json => {
                movie.validate()?;
                let mut bytes = serde_json::to_vec_pretty(movie).map_err(|e| e.to_string())?;
                bytes.push(b'\n');
                Ok(bytes)
            }
        }
    }
}

/// Read a local movie, choosing the decoder by file extension.
pub fn read(path: &Path) -> Result<Movie, String> {
    let format = Format::from_path(path)?;
    let context = |e: std::io::Error| format!("reading movie: {e}");
    let metadata = path.metadata().map_err(context)?;
    if !metadata.is_file() || metadata.len() > MAX_BYTES as u64 {
        return Err(format!(
            "expected a regular movie file up to {MAX_BYTES} bytes"
        ));
    }
    let mut bytes = Vec::new();
    File::open(path)
        .map_err(context)?
        .take(MAX_BYTES as u64 + 1)
        .read_to_end(&mut bytes)
        .map_err(context)?;
    format.decode(&bytes)
}
