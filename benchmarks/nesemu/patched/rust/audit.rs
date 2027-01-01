//! Check every execution against a stock build before timing. The stock
//! harness and instrumented worker share the same controller driver.
use super::*;
use std::io::Read;

const RAM: usize = 2048;
const BYTES: usize = RAM + 2 * AREA;

/// Work RAM and unconverted output indices, including emphasis bits.
fn capture(core: &mut impl Engine, row: &mut [u8]) -> Result<()> {
    core.read_ram(&mut row[..RAM]);
    let pixels = core.pixels();
    ensure!(pixels.len() == AREA, "wrong number of pixels");
    for (src, dst) in pixels.iter().zip(row[RAM..].chunks_exact_mut(2)) {
        dst.copy_from_slice(&u16::try_from((*src).into())?.to_le_bytes());
    }
    Ok(())
}

pub fn check<E: Engine>(rom: &mut [u8], frames: u32, stock: bool) -> Result<()> {
    // The reference build links the original registry crates. In the
    // instrumented build, keep a separate full-output positive control.
    let mut full = E::boot(&mut rom.to_vec(), true)?;
    let mut video = E::silent(&mut rom.to_vec(), true)?;
    let mut state = E::silent(rom, false)?;

    let mut input = io::stdin().lock();
    let mut out = io::stdout().lock();
    let mut want = vec![0; BYTES];
    let mut got = vec![0; BYTES];
    let mut full_audio = Audio::default();
    let mut silent = Audio::default();
    for frame in 1..=frames {
        full.advance(A, &mut full_audio)?;
        capture(&mut full, &mut got)?;
        if stock {
            out.write_all(&got)?;
            continue;
        }
        input.read_exact(&mut want)?;
        ensure!(got == want, "control diverged from stock on frame {frame}");
        video.advance(A, &mut silent)?;
        capture(&mut video, &mut got)?;
        ensure!(
            got == want,
            "silent video diverged from stock on frame {frame}"
        );
        state.advance(A, &mut silent)?;
        state.read_ram(&mut got[..RAM]);
        ensure!(
            got[..RAM] == want[..RAM],
            "state RAM diverged on frame {frame}"
        );
    }
    if !stock {
        let (pixels, samples) = full.audit();
        ensure!(pixels > 0, "inactive pixel counter");
        ensure!(
            E::NAME.starts_with("Monsoon ") || samples > 0,
            "inactive mix counter"
        );
        ensure!(
            state.audit() == (0, 0),
            "state wrote pixels or mixed audio: {:?}",
            state.audit()
        );
        ensure!(video.audit() == (pixels, 0), "silent video counts differ");
        ensure!(silent.frames == 0, "unexpected audio delivery");
        ensure!(input.read(&mut [0])? == 0, "extra reference frames");
        writeln!(
            out,
            "{}: {frames} frames matched; full {pixels} pixel writes, {samples} samples; video {pixels} and 0; state 0 and 0",
            E::NAME
        )?;
    }
    Ok(())
}
