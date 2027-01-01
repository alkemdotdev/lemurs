//! A workload specifies the cartridge. Output is a separate dimension.
//! Keep every engine in the report even if it cannot produce that output.
use anyhow::{Result, ensure};
use clap::ValueEnum;
use serde::{Deserialize, Serialize};

#[derive(Debug, Clone, Copy, PartialEq, Eq, ValueEnum)]
pub enum Case {
    Scroll,
    Background,
    Sprites,
    Cpu,
    Dma,
    Palette,
    Audio,
}

impl Case {
    pub fn id(self) -> &'static str {
        match self {
            Self::Scroll => "scroll",
            Self::Background => "background",
            Self::Sprites => "sprites",
            Self::Cpu => "cpu",
            Self::Dma => "dma",
            Self::Palette => "palette",
            Self::Audio => "audio",
        }
    }
    pub fn title(self) -> &'static str {
        match self {
            Self::Scroll => "Scrolling with 64 sprites",
            Self::Background => "Scrolling background only",
            Self::Sprites => "64 moving sprites only",
            Self::Cpu => "CPU memory loop",
            Self::Dma => "Four sprite transfers per frame",
            Self::Palette => "Changing the color palette",
            Self::Audio => "Four active sound channels",
        }
    }
}

#[derive(Debug, Default, Copy, Clone, Eq, PartialEq, Hash, ValueEnum, Serialize, Deserialize)]
#[serde(rename_all = "lowercase")]
pub enum OutputMode {
    #[default]
    Raw,
    State,
    Rgb,
    Av,
}

impl OutputMode {
    pub fn id(self) -> &'static str {
        match self {
            Self::Raw => "raw",
            Self::State => "state",
            Self::Rgb => "rgb",
            Self::Av => "av",
        }
    }
    pub fn title(self) -> &'static str {
        match self {
            Self::Raw => "NES color codes",
            Self::State => "State only",
            Self::Rgb => "RGB video",
            Self::Av => "RGB + 48kHz audio",
        }
    }
}

#[derive(Debug, Default, Copy, Clone, Eq, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "lowercase")]
pub enum Status {
    #[default]
    Measured,
    Unsupported,
    Unavailable,
    Failed,
    Inconclusive,
}

#[derive(Debug, Default, Serialize, Deserialize)]
pub struct Sample {
    pub name: String,
    pub elapsed_ns: u64,
    pub warmup: u32,
    pub width: u32,
    pub height: u32,
    pub audio_frames: u64,
    pub audio_rate_hz: f64,
    #[serde(default)]
    pub audio_peak: u32,
    pub video_format: String,
}

#[derive(Default, Serialize, Deserialize)]
pub struct Entry {
    pub name: String,
    pub kind: String,
    pub sha256: String,
    /// Direct hosts identify the matching library built from the same objects.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub libretro_sha256: Option<String>,
    pub mode: OutputMode,
    pub status: Status,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub reason: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub compared_frames: Option<u32>,
    pub samples: Vec<Sample>,
}

#[derive(Default, Serialize, Deserialize)]
pub struct Report {
    pub schema: u32,
    #[serde(default)]
    pub native_audio: bool,
    pub workload: String,
    pub baseline: String,
    pub rom_sha256: String,
    pub frames: u32,
    pub rounds: u32,
    pub platform: String,
    pub cpu: String,
    pub commit: String,
    pub dirty: bool,
    pub unix_seconds: u64,
    pub rustc: String,
    pub lean: String,
    pub engines: Vec<Entry>,
}

impl Entry {
    pub fn invalidate(&mut self, status: Status, why: &str) {
        self.status = status;
        self.samples.clear();
        self.reason = Some(why.into());
        self.compared_frames = None;
    }

    pub fn record(&mut self, s: Sample, case: Case, frames: u32) -> Result<()> {
        ensure!(
            self.status == Status::Measured && self.name == s.name,
            "worker identity or status changed: expected {}, received {}",
            self.name,
            s.name
        );
        ensure!(
            s.elapsed_ns > 0 && (24..=64).contains(&s.warmup),
            "invalid time or start frame"
        );
        let dimensions = if self.mode == OutputMode::State {
            (0, 0)
        } else {
            (256, 240)
        };
        let valid = match self.mode {
            OutputMode::State => s.video_format == "State",
            OutputMode::Raw => s.video_format == "PPU",
            OutputMode::Rgb | OutputMode::Av => matches!(
                s.video_format.as_str(),
                "RGB565" | "RGB888" | "0RGB1555" | "XRGB8888" | "RGBA8888"
            ),
        };
        ensure!(
            (s.width, s.height) == dimensions && valid,
            "expected {}, got {} at {}×{}",
            self.mode.title(),
            s.video_format,
            s.width,
            s.height
        );
        if self.mode == OutputMode::Av {
            // 48 kHz at NTSC frame rate averages 798.7 samples/frame.
            // A core can carry a partial buffer across the timed boundary.
            let target = u64::from(frames) * 799;
            ensure!(
                s.audio_rate_hz == 48000.0
                    && s.audio_frames > 0
                    && s.audio_frames.abs_diff(target) <= target / 100 + 1024,
                "expected 48kHz audio, got {} samples at {}Hz",
                s.audio_frames,
                s.audio_rate_hz
            );
            ensure!(
                s.audio_peak <= 32768 && ((case == Case::Audio) == (s.audio_peak > 0)),
                "unexpected audio peak {} on {}",
                s.audio_peak,
                case.id()
            );
        } else {
            ensure!(
                s.audio_frames == 0 && s.audio_rate_hz == 0.0 && s.audio_peak == 0,
                "audio present in a video-only or state-only trial"
            );
        }
        if let Some(previous) = self.samples.first() {
            ensure!(
                s.warmup == previous.warmup && s.video_format == previous.video_format,
                "output or boot alignment changed between trials"
            );
        }
        self.samples.push(s);
        Ok(())
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn audio(peak: u32) -> Sample {
        Sample {
            name: "Probe".into(),
            elapsed_ns: 100,
            warmup: 28,
            width: 256,
            height: 240,
            audio_frames: 479210,
            audio_rate_hz: 48000.,
            audio_peak: peak,
            video_format: "RGB565".into(),
        }
    }

    fn entry(mode: OutputMode) -> Entry {
        Entry {
            name: "Probe".into(),
            mode,
            ..Default::default()
        }
    }

    #[test]
    fn signal_requires_both_positive_and_negative_controls() {
        let mut av = entry(OutputMode::Av);
        assert!(av.record(audio(0), Case::Audio, 600).is_err());
        assert!(av.record(audio(1), Case::Scroll, 600).is_err());
        assert!(av.record(audio(32769), Case::Audio, 600).is_err());
        av.record(audio(32768), Case::Audio, 600).unwrap();
        assert_eq!(av.samples.len(), 1);
        entry(OutputMode::Av)
            .record(audio(0), Case::Scroll, 600)
            .unwrap();
    }

    #[test]
    fn rejects_wrong_work_or_incomplete_audio() {
        for s in [
            Sample {
                audio_rate_hz: 44100.,
                ..audio(0)
            },
            Sample {
                audio_frames: 42,
                ..audio(0)
            },
            Sample {
                video_format: "PPU".into(),
                ..audio(0)
            },
            Sample {
                width: 0,
                ..audio(0)
            },
        ] {
            assert!(entry(OutputMode::Av).record(s, Case::Scroll, 600).is_err());
        }
        for mode in [OutputMode::Rgb, OutputMode::Raw, OutputMode::State] {
            assert!(entry(mode).record(audio(0), Case::Scroll, 600).is_err());
        }
    }

    #[test]
    fn failed_repeats_cannot_contribute_a_partial_score() {
        let mut av = entry(OutputMode::Av);
        av.record(audio(0), Case::Scroll, 600).unwrap();
        let err = av
            .record(
                Sample {
                    warmup: 30,
                    ..audio(0)
                },
                Case::Scroll,
                600,
            )
            .unwrap_err();
        av.invalidate(Status::Failed, &err.to_string());
        assert!(av.samples.is_empty());
        assert!(av.reason.is_some());
        assert!(av.record(audio(0), Case::Scroll, 600).is_err());
    }
}
