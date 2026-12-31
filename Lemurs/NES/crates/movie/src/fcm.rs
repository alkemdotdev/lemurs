//! FCE Ultra v2 movies, following the [FCEUX 2.7.0 converter](https://github.com/TASEmulators/fceux/blob/fceux-2.7.0/src/oldmovie.cpp).
//!
//! Decode reset and power-on starts with two gamepads. The converter ignores
//! embedded states for these starts. Export targets that converter, omits
//! state data and writes reset as an explicit command on a power-on movie.
//! The original recording's sync settings and emulator state cannot be inferred
//! from the frame log.
//!
//! A [timestamp](https://fceux.com/web/help/fcm.html) counts frames since the
//! preceding event. For example, `00 07 27 02 A0 01` toggles A and Right on
//! together, releases Right after two frames, then ends after one more frame.
//! The resulting first-pad masks are `81 81 01` in hexadecimal.

use crate::checksum::parse_checksum;
use crate::{Frame, MAX_BYTES, MAX_FRAMES, MAX_HEADER_BYTES, Movie, Region};
use base64::{Engine as _, engine::general_purpose::STANDARD};

const HEADER_SIZE: usize = 52;
const FROM_RESET: u32 = 2;
const PAL: u32 = 4;
const FROM_POWER: u32 = 8;
const NO_SYNC_HACK: u32 = 16;
const DUMMY: u8 = 0x80;

/// Import a complete FCM stream. Require its final timestamp to agree with
/// the declared length, even if a permissive reader would stop earlier.
pub fn decode(bytes: &[u8]) -> Result<Movie, String> {
    if !(HEADER_SIZE..=MAX_BYTES).contains(&bytes.len()) || &bytes[..4] != b"FCM\x1a" {
        return Err(format!(
            "invalid FCM signature or file length ({} bytes)",
            bytes.len()
        ));
    }
    let word = |i| u32::from_le_bytes(bytes[i..i + 4].try_into().unwrap());
    if word(4) != 2 {
        return Err(format!("expected FCM version 2, got {}", word(4)));
    }
    let flags = word(8);
    let start = flags & !(PAL | NO_SYNC_HACK);
    if !matches!(start, FROM_RESET | FROM_POWER) {
        return Err(format!("unsupported FCM start or flags {flags:#x}"));
    }
    let count = word(12) as usize;
    if !(1..=MAX_FRAMES).contains(&count) {
        return Err(format!("expected 1..={MAX_FRAMES} FCM frames, got {count}"));
    }
    let size = word(20) as usize;
    let state = word(24) as usize;
    let input = word(28) as usize;
    if !(HEADER_SIZE..=input).contains(&state) || input > bytes.len() {
        return Err(format!(
            "invalid FCM offsets (state {state}, input {input})"
        ));
    }
    if size != bytes.len() - input {
        return Err(format!(
            "FCM declares {size} input bytes, found {}",
            bytes.len() - input
        ));
    }
    let mut metadata = &bytes[HEADER_SIZE..state];
    let name = read_string(&mut metadata, "ROM name")?;
    let author = read_string(&mut metadata, "author")?;
    if metadata.iter().any(|&b| b != 0) {
        return Err("nonzero padding after FCM author".into());
    }
    let movie = Movie {
        region: if flags & PAL != 0 {
            Region::Pal
        } else {
            Region::Ntsc
        },
        ports: [true; 2],
        headers: vec![
            ("emuVersion".into(), word(48).to_string()),
            ("rerecordCount".into(), word(16).to_string()),
            ("romFilename".into(), name.into()),
            (
                "romChecksum".into(),
                format!("base64:{}", STANDARD.encode(&bytes[32..48])),
            ),
            ("author".into(), author.into()),
        ],
        frames: decode_events(&bytes[input..], count, start == FROM_RESET)?,
    };
    movie.validate()?;
    Ok(movie)
}

fn read_string<'a>(bytes: &mut &'a [u8], field: &str) -> Result<&'a str, String> {
    let length = bytes
        .iter()
        .position(|&b| b == 0)
        .ok_or_else(|| format!("missing terminator for FCM {field}"))?;
    if length > MAX_HEADER_BYTES {
        return Err(format!("FCM {field} exceeds {MAX_HEADER_BYTES} bytes"));
    }
    let (text, rest) = bytes.split_at(length);
    *bytes = &rest[1..];
    std::str::from_utf8(text).map_err(|_| format!("invalid UTF-8 in FCM {field}"))
}

fn decode_events(mut input: &[u8], count: usize, reset: bool) -> Result<Vec<Frame>, String> {
    let mut frames = Vec::with_capacity(count);
    let mut pads = [0; 2];
    let mut command = None;
    let size = input.len();
    while let Some((&tag, rest)) = input.split_first() {
        let offset = size - input.len();
        input = rest;
        let width = (tag >> 5) & 3;
        let mut delta = 0usize;
        for byte in 0..width {
            let b = input
                .split_off_first()
                .ok_or_else(|| format!("truncated FCM delta at input byte {offset}"))?;
            delta |= usize::from(*b) << (8 * byte);
        }
        // FCEUX also reads a missing high byte for pre-0.98.11 recordings.
        if matches!(width, 1 | 2) && delta == 0 {
            let b = input
                .split_off_first()
                .ok_or_else(|| format!("truncated legacy FCM delta at input byte {offset}"))?;
            delta = usize::from(*b) << (8 * width);
        }
        let index = frames.len() + delta;
        if index > count {
            return Err(format!("FCM event at frame {index} exceeds {count} frames"));
        }
        if delta != 0 {
            // The first explicit command overrides an implicit reset, just
            // as in FCEUX. Subsequent frames never inherit a command.
            let initial = u8::from(reset && frames.is_empty());
            frames.push(Frame {
                commands: command.take().unwrap_or(initial),
                pads,
            });
            frames.resize(index, Frame { commands: 0, pads });
        }
        let event = tag & 0x9f;
        if index == count {
            if event != DUMMY || !input.is_empty() {
                return Err(format!("expected only a final FCM dummy at frame {count}"));
            }
            return Ok(frames);
        }
        match event {
            DUMMY => {}
            0x81 | 0x82 => {
                if command.replace(event & 3).is_some() {
                    return Err(format!("multiple FCM commands at frame {index}"));
                }
            }
            0..=15 => pads[usize::from(event >> 3)] ^= 1 << (event & 7),
            _ => {
                return Err(format!(
                    "unsupported FCM event {event:#04x} at frame {index}"
                ));
            }
        }
    }
    Err(format!("missing final FCM dummy at frame {count}"))
}

/// Encode two connected gamepads for FCEUX conversion. Supply `emuVersion`
/// and the original 16-byte `romChecksum` as an FM2 `base64:` or `0x` value.
pub fn encode(movie: &Movie) -> Result<Vec<u8>, String> {
    movie.validate()?;
    if movie.ports != [true; 2] {
        return Err("FCM requires two connected gamepads".into());
    }
    let field = |key: &str| {
        let mut values = movie.headers.iter().filter(|(k, _)| k == key);
        let value = values.next().map(|(_, v)| v.as_str());
        if values.next().is_some() {
            return Err(format!("duplicate FCM {key}"));
        }
        Ok(value)
    };
    let version: u32 = field("emuVersion")?
        .ok_or("FCM requires emuVersion")?
        .parse()
        .map_err(|_| "invalid FCM emuVersion")?;
    let checksum = parse_checksum(field("romChecksum")?.ok_or("FCM requires romChecksum")?)?;
    let rerecords: u32 = field("rerecordCount")?
        .unwrap_or("0")
        .parse()
        .map_err(|_| "invalid FCM rerecordCount")?;
    let flags = FROM_POWER | NO_SYNC_HACK | if movie.region == Region::Pal { PAL } else { 0 };
    let count = movie.frames.len();
    let mut bytes = Vec::from(*b"FCM\x1a");
    for word in [2, flags, count as u32, rerecords, 0, 0, 0] {
        bytes.extend(word.to_le_bytes());
    }
    bytes.extend(checksum);
    bytes.extend(version.to_le_bytes());
    bytes.extend(field("romFilename")?.unwrap_or_default().as_bytes());
    bytes.push(0);
    let authors = movie
        .headers
        .iter()
        .filter(|(key, _)| key == "author")
        .map(|(_, v)| v.as_str())
        .collect::<Vec<_>>()
        .join(", ");
    bytes.extend(authors.as_bytes());
    bytes.push(0);
    bytes.resize(bytes.len().next_multiple_of(4), 0);
    let start = bytes.len();
    bytes[24..28].copy_from_slice(&(start as u32).to_le_bytes());
    bytes[28..32].copy_from_slice(&(start as u32).to_le_bytes());

    let mut previous = [0; 2];
    let mut last = 0;
    for (index, frame) in movie.frames.iter().enumerate() {
        if frame.commands == 3 {
            return Err(format!(
                "FCM cannot combine reset and power at frame {index}"
            ));
        }
        if frame.commands != 0 {
            write_event(&mut bytes, index - last, DUMMY | frame.commands);
            last = index;
        }
        for (port, pad) in previous.iter_mut().enumerate() {
            let mut changes = *pad ^ frame.pads[port];
            while changes != 0 {
                let event = (port as u8) << 3 | changes.trailing_zeros() as u8;
                write_event(&mut bytes, index - last, event);
                last = index;
                changes &= changes - 1;
            }
            *pad = frame.pads[port];
        }
    }
    write_event(&mut bytes, count - last, DUMMY);
    let size = bytes.len() - start;
    bytes[20..24].copy_from_slice(&(size as u32).to_le_bytes());
    Ok(bytes)
}

fn write_event(bytes: &mut Vec<u8>, delta: usize, event: u8) {
    // MAX_FRAMES fits in the three timestamp bytes reserved by FCM.
    let width = (usize::BITS - delta.leading_zeros()).div_ceil(8) as u8;
    bytes.push(event | (width << 5));
    bytes.extend(&delta.to_le_bytes()[..usize::from(width)]);
}
