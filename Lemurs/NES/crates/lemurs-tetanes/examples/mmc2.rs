//! Replay the synthetic image emitted by Tests/MMC2.lean and compare the fourth frame.
use lemurs_nes_tetanes::Nes;
use sha2::{Digest, Sha256};
use std::io::{self, Read};

const IMAGE: usize = 16 + 2 * 131_072;
const SAMPLES: usize = 22;
const PIXELS: usize = 256 * 240;
const SHA256: &str = "7637c5c1d7504a9af66a703dbe98185a8de5002f22c354aee17870f4d58f803d";

// Pin each disagreement (RAM address, Lean, TetaNES). The address-only
// control at $05 isolates the same effect as the six triggering reads.
const DIFFERENCES: &[(usize, u8, u8)] = &[
    (5, 1, 2),
    (6, 1, 2),
    (10, 2, 1),
    (14, 3, 31),
    (16, 31, 3),
    (18, 3, 31),
    (20, 31, 3),
];

fn main() -> Result<(), String> {
    const LEN: usize = IMAGE + SAMPLES + PIXELS;
    let mut data = Vec::new();
    io::stdin()
        .take(LEN as u64 + 1)
        .read_to_end(&mut data)
        .map_err(|e| e.to_string())?;
    if data.len() != LEN {
        return Err(format!(
            "expected {LEN} bytes from MMC2.lean, got {}",
            data.len()
        ));
    }
    let (rom, trace) = data.split_at(IMAGE);
    let hash: String = Sha256::digest(rom)
        .iter()
        .map(|b| format!("{b:02x}"))
        .collect();
    if hash != SHA256 {
        return Err("expected the synthetic MMC2 image".into());
    }
    let (samples, pixels) = trace.split_at(SAMPLES);
    let mut nes = Nes::new(rom).map_err(|e| e.to_string())?;
    for _ in 0..4 {
        nes.step(0).map_err(|e| e.to_string())?;
    }
    let mut differences = DIFFERENCES.iter().copied().peekable();
    for (i, &expected) in samples.iter().enumerate() {
        let actual = nes.peek(i as u16);
        let known = differences.next_if(|d| d.0 == i);
        let observed = (actual != expected).then_some((i, expected, actual));
        if observed != known {
            return Err(format!(
                "frame 4 RAM ${i:04X}: Lean {expected}, TetaNES {actual}, expected difference {known:?}"
            ));
        }
        if observed.is_some() {
            println!("frame 4 RAM ${i:04X}: Lean {expected}, TetaNES {actual}");
        }
    }
    let frame = nes.frame_buffer_raw();
    if frame.len() != PIXELS {
        return Err(format!("expected {PIXELS} pixels, got {}", frame.len()));
    }
    for (i, (&expected, &actual)) in pixels.iter().zip(frame).enumerate() {
        if actual != u16::from(expected) {
            return Err(format!(
                "frame 4 pixel ({}, {}): Lean {expected}, TetaNES {actual}",
                i % 256,
                i / 256
            ));
        }
    }
    println!(
        "MMC2 frame 4: {}/{} bank samples matched, {} differences, {PIXELS} pixels matched",
        SAMPLES - DIFFERENCES.len(),
        SAMPLES,
        DIFFERENCES.len()
    );
    Ok(())
}
