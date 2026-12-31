//! Companion to SpriteEdges.lean. Boot its NROM and return the fifth frame.
use lemurs_nes_tetanes::Nes;
use std::io::{self, Read, Write};

fn main() -> Result<(), Box<dyn std::error::Error>> {
    let mut rom = [0; 16 + 16384 + 8192];
    let mut input = io::stdin().lock();
    input.read_exact(&mut rom)?;
    if input.read(&mut [0])? != 0 {
        return Err("expected one NROM-128 image".into());
    }
    let mut nes = Nes::new(&rom)?;
    for _ in 0..5 {
        nes.step(0)?;
    }
    let mut frame = Vec::with_capacity(1 + 256 * 240);
    frame.push(nes.peek(0x2002) & 0x40);
    for &pixel in nes.frame_buffer_raw() {
        if pixel > 63 {
            return Err("unexpected color emphasis".into());
        }
        frame.push(pixel as u8);
    }
    io::stdout().write_all(&frame)?;
    Ok(())
}
