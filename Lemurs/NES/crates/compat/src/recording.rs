//! What one worker saw: a digest of every picture and the pictures around
//! each sampled moment. Colors are NES color codes 0 to 63.
//!
//! On the pipe a recording is one line of JSON followed by the raw pictures.
use anyhow::{Context, Result, ensure};
use lemurs_nes_accelerator::AREA;
use serde::{Deserialize, Serialize};
use sha2::{Digest as _, Sha256};
use std::{collections::HashMap, io::Write};

/// The first 64 bits of a SHA-256.
pub type Digest = u64;

pub fn digest(parts: &[&[u8]]) -> Digest {
    let mut hash = Sha256::new();
    for part in parts {
        hash.update(part);
    }
    let bytes: [u8; 32] = hash.finalize().into();
    u64::from_le_bytes(*bytes.first_chunk().expect("32 bytes"))
}

/// Why playback ended before the last frame.
#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum Stop {
    /// The engine refused the image, so no frame ran.
    Rejected { reason: String },
    /// Playback broke during this frame. The PC is the jammed instruction, or
    /// else the last completed boundary.
    Fault {
        frame: u32,
        pc: Option<u16>,
        reason: String,
    },
}

#[derive(Clone, Debug, Default, PartialEq, Serialize, Deserialize)]
pub struct Meta {
    pub engine: String,
    /// False for a 50 frames/s console.
    pub ntsc: bool,
    /// The console that Lemurs started as.
    pub startup: Option<String>,
    /// Steps before frame 0 of the input script.
    pub lead: u32,
    /// Color plane of every step.
    pub colors: Vec<Digest>,
    /// Emphasis plane of every step.
    pub emphasis: Vec<Digest>,
    /// CPU work RAM without the stack page, after every step.
    pub ram: Vec<Digest>,
    /// Every observable field of every step. Empty for other emulators.
    pub states: Vec<Digest>,
    pub stop: Option<Stop>,
    /// Digests of the pictures that follow, in order.
    pub kept: Vec<Digest>,
}

#[derive(Clone, Debug, Default, PartialEq)]
pub struct Recording {
    pub meta: Meta,
    pub pictures: HashMap<Digest, Vec<u8>>,
}

impl Recording {
    pub fn rejected(engine: String, reason: String) -> Self {
        Self {
            meta: Meta {
                engine,
                ntsc: true,
                stop: Some(Stop::Rejected { reason }),
                ..Meta::default()
            },
            ..Self::default()
        }
    }

    /// Played to the end and showed more than one color.
    pub fn healthy(&self) -> bool {
        self.meta.stop.is_none() && !self.blank()
    }

    /// Every sampled picture shows a single color.
    pub fn blank(&self) -> bool {
        self.pictures.values().all(|picture| plain(picture))
    }

    /// Number of script frames played.
    pub fn frames(&self) -> u32 {
        (self.meta.colors.len() as u32).saturating_sub(self.meta.lead)
    }

    /// The step that shows a script frame.
    fn step(&self, frame: i64) -> Option<usize> {
        usize::try_from(frame + i64::from(self.meta.lead)).ok()
    }

    pub fn color_digest(&self, frame: i64) -> Option<Digest> {
        self.meta.colors.get(self.step(frame)?).copied()
    }

    pub fn emphasis_digest(&self, frame: i64) -> Option<Digest> {
        self.meta.emphasis.get(self.step(frame)?).copied()
    }

    pub fn ram_digest(&self, frame: i64) -> Option<Digest> {
        self.meta.ram.get(self.step(frame)?).copied()
    }

    /// A kept picture at a script frame.
    pub fn picture(&self, frame: i64) -> Option<&[u8]> {
        let picture = self.pictures.get(&self.color_digest(frame)?)?;
        Some(picture)
    }

    pub fn write(&self, mut out: impl Write) -> Result<()> {
        serde_json::to_writer(&mut out, &self.meta)?;
        out.write_all(b"\n")?;
        for key in &self.meta.kept {
            out.write_all(&self.pictures[key])?;
        }
        out.flush()?;
        Ok(())
    }

    pub fn read(bytes: &[u8]) -> Result<Self> {
        let end = bytes.iter().position(|&b| b == b'\n');
        let (meta, rest) = bytes.split_at(end.context("recording has no first line")?);
        let meta: Meta = serde_json::from_slice(meta).context("invalid recording")?;
        let (pictures, tail) = rest[1..].as_chunks::<AREA>();
        ensure!(
            tail.is_empty() && pictures.len() == meta.kept.len(),
            "expected {} pictures, got {} and {} more bytes",
            meta.kept.len(),
            pictures.len(),
            tail.len()
        );
        let pairs = meta.kept.iter().zip(pictures);
        let pictures = pairs.map(|(&key, p)| (key, p.to_vec())).collect();
        Ok(Self { meta, pictures })
    }
}

/// Give pixels that only Lemurs models the color of their neighbor, in the
/// pictures of every emulator. The reference cores draw neither of these.
///
/// - Stale secondary OAM leaves a sprite row for line 0. Tile $FF then shows
///   at X = 255 and, on a short frame, at X = 0. PPUSpritePipelineTests.lean
///   covers it.
/// - A 50 frames/s picture chip blanks line 0 and two columns on each side.
pub fn hide_unshared(picture: &mut [u8], ntsc: bool) {
    let (lines, _) = picture.as_chunks_mut::<256>();
    if ntsc {
        lines[0][0] = lines[0][1];
        lines[0][255] = lines[0][254];
        return;
    }
    lines[0] = lines[1];
    for line in lines {
        let (left, right) = (line[2], line[253]);
        line[..2].fill(left);
        line[254..].fill(right);
    }
}

/// True when the whole picture shows a single color.
pub fn plain(picture: &[u8]) -> bool {
    picture.iter().all(|&color| color == picture[0])
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn only_the_two_corner_pixels_are_hidden_at_60_frames() {
        let mut picture: Vec<u8> = (0..AREA).map(|i| (i % 64) as u8).collect();
        let before = picture.clone();
        hide_unshared(&mut picture, true);
        assert_eq!((picture[0], picture[255]), (1, 62));
        assert_eq!(picture[1..255], before[1..255]);
        assert_eq!(picture[256..], before[256..]);
    }

    #[test]
    fn a_50_frames_border_disappears_and_leaves_a_dark_screen_plain() {
        let mut framed = vec![0x21; AREA];
        framed[..256].fill(0x0e);
        for line in framed.as_chunks_mut::<256>().0 {
            line[..2].fill(0x0e);
            line[254..].fill(0x0e);
        }
        assert!(!plain(&framed));
        // The drawn area keeps its own pixels.
        framed[5 * 256 + 2] = 0x30;
        hide_unshared(&mut framed, false);
        assert_eq!(framed[5 * 256..5 * 256 + 4], [0x30, 0x30, 0x30, 0x21]);
        framed[5 * 256..5 * 256 + 3].fill(0x21);
        assert!(plain(&framed));
    }

    #[test]
    fn a_recording_survives_the_pipe_and_a_short_one_does_not() {
        let picture = vec![7; AREA];
        let key = digest(&[&picture]);
        let recording = Recording {
            meta: Meta {
                engine: "test".into(),
                lead: 1,
                colors: vec![1, key],
                emphasis: vec![2, 3],
                kept: vec![key],
                ..Meta::default()
            },
            pictures: HashMap::from([(key, picture)]),
        };
        let mut bytes = Vec::new();
        recording.write(&mut bytes).unwrap();
        let read = Recording::read(&bytes).unwrap();
        assert_eq!(read, recording);
        assert_eq!(read.frames(), 1);
        assert!(plain(read.picture(0).unwrap()));
        assert!(read.picture(-1).is_none() && read.picture(1).is_none());
        assert!(read.color_digest(-2).is_none());
        assert!(Recording::read(&bytes[..bytes.len() - 1]).is_err());
        assert!(Recording::read(b"{}").is_err());
    }
}
