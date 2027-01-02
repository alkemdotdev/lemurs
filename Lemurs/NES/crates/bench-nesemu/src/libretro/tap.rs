//! Diagnostic-only taps. Timed runs never turn on the recorder.
use super::Retro;
use anyhow::{Result, ensure};
use std::sync::{
    Mutex,
    atomic::{AtomicBool, Ordering::Relaxed},
};

static ACTIVE: AtomicBool = AtomicBool::new(false);
static SAMPLES: Mutex<Vec<i16>> = Mutex::new(Vec::new());

/// Keep the left channel. The pinned cores play the same mono mix on both.
pub(super) fn record(stereo: &[i16]) {
    if ACTIVE.load(Relaxed) {
        let mut samples = SAMPLES.lock().unwrap_or_else(|e| e.into_inner());
        samples.extend(stereo.iter().step_by(2));
    }
}

/// Cores choose a loader from the extension. A disk image starts with the
/// FDS container tag or the disk's own block 1.
pub(super) fn file_name(image: &[u8]) -> &'static str {
    if image.starts_with(b"FDS\x1a") || image.starts_with(b"\x01*NINTENDO-HVC*") {
        "benchmark.fds"
    } else {
        "benchmark.nes"
    }
}

impl Retro {
    /// Record every sample from now on.
    pub fn record_audio(&mut self) -> Result<()> {
        ensure!(!ACTIVE.swap(true, Relaxed), "already recording");
        Ok(())
    }

    /// Take the mono samples recorded so far.
    pub fn take_audio(&mut self) -> Vec<i16> {
        std::mem::take(&mut *SAMPLES.lock().unwrap_or_else(|e| e.into_inner()))
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn the_container_selects_the_loader() {
        assert_eq!(file_name(b"FDS\x1a\x01"), "benchmark.fds");
        assert_eq!(file_name(b"\x01*NINTENDO-HVC*"), "benchmark.fds");
        assert_eq!(file_name(b"NES\x1a"), "benchmark.nes");
    }
}
