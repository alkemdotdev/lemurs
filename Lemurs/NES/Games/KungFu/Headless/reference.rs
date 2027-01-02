//! Independent NES reference for differential tests. This runs in a separate
//! process from the headless game. The caller pins the US image and input.
//! Accept ungraded controller bytes too, so menus and pauses are testable.
#![forbid(unsafe_code)]

use lemurs_nes_accelerator::{Machine, Output};
use std::io::{self, BufWriter, IsTerminal, Write};
use std::{env, fs};

fn main() -> Result<(), Box<dyn std::error::Error>> {
    let args: Vec<_> = env::args_os().skip(1).collect();
    let [image, input] = &args[..] else {
        return Err("usage: reference IMAGE PADS > private.ram".into());
    };
    if io::stdout().is_terminal() {
        return Err("redirect the private binary trace to a pipe or file".into());
    }
    let pads = fs::read(input)?;
    if pads.is_empty() {
        return Err("expected at least one controller row".into());
    }
    let mut machine = Machine::load_with_ports(&fs::read(image)?, true, true)?;
    // A quickerNES input stream starts on NES picture 3. Keep P2 neutral.
    for _ in 0..2 {
        machine.advance([0, 0], Output::State)?;
    }
    let mut sink = BufWriter::new(io::stdout().lock());
    for (i, pad) in pads.into_iter().enumerate() {
        let frame = machine
            .advance([pad, 0], Output::State)
            .map_err(|e| format!("row {}: {e}", i + 1))?;
        sink.write_all(frame.ram)?;
    }
    sink.flush()?;
    Ok(())
}
