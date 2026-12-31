//! Capture the latch diagnostic with the pinned, unmodified emulator.
use lemurs_nes_tetanes::Nes;
use std::{env, error::Error, fs};

fn capture(nes: &Nes) -> Result<Vec<u8>, Box<dyn Error>> {
    let mut result = nes.wram()[..8].to_vec();
    for &code in nes.frame_buffer_raw() {
        if code > 0x3f {
            return Err("unexpected color emphasis".into());
        }
        result.push(code as u8);
    }
    Ok(result)
}

fn main() -> Result<(), Box<dyn Error>> {
    let [image, output]: [_; 2] = env::args_os()
        .skip(1)
        .collect::<Vec<_>>()
        .try_into()
        .map_err(|_| "expected latch.nes output.bin")?;
    let mut nes = Nes::new(&fs::read(image)?)?;
    for _ in 0..8 {
        nes.step(0)?;
    }
    let screen = capture(&nes)?;
    nes.step(0)?;
    if capture(&nes)? != screen {
        return Err("display changed after frame 8".into());
    }
    fs::write(output, screen)?;
    Ok(())
}
