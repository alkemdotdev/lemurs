//! Private pipe for Lean. Byte 0 counts neutral startup pictures, followed
//! by one byte per P1 row. No movie metadata or controller bytes go to logs.
use lemurs_nes_kungfu_search::{MAX_BYTES, decode};
use std::io::{self, IsTerminal, Read, Write};

fn main() -> Result<(), Box<dyn std::error::Error>> {
    let format = std::env::args().nth(1).ok_or("expected input format")?;
    if io::stdout().is_terminal() {
        return Err("use cargo lemurs replay nes/kungfu".into());
    }
    let mut bytes = Vec::new();
    io::stdin().take(MAX_BYTES + 1).read_to_end(&mut bytes)?;
    let (startup, pads) = decode(&format, &bytes)?;
    let mut out = io::stdout().lock();
    out.write_all(&[u8::try_from(startup)?])?;
    out.write_all(&pads)?;
    Ok(())
}
