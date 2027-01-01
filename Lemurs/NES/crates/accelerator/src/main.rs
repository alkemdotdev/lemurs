//! Private frame transport. The Lean parent checks the cartridge, both
//! controller streams and the input rules, and owns the finish decision.
#![forbid(unsafe_code)]
use lemurs_nes_accelerator::{AREA, Machine, Output};
use std::io::{self, BufWriter, IsTerminal, Read, Write};

fn serve(mut input: impl Read, output: impl Write, batched: bool) -> io::Result<()> {
    let mut rom = vec![0; 40976];
    input.read_exact(&mut rom)?;
    let mut machine = if batched {
        Machine::load_batched(&rom)
    } else {
        Machine::load(&rom)
    }
    .map_err(io::Error::other)?;
    let mut out = BufWriter::with_capacity(19 + 2048 + AREA * 2, output);
    loop {
        let mut tag = [0; 1];
        input.read_exact(&mut tag)?;
        let output = match tag[0] {
            0 => return Ok(()),
            1 | 2 => Output::Full,
            3 => Output::State,
            4 => {
                let mut region = [0; 2];
                input.read_exact(&mut region)?;
                Output::Rows {
                    first: region[0].into(),
                    end: region[1].into(),
                }
            }
            _ => return Err(io::Error::other("invalid native frame request")),
        };
        let mut pads = [0; 2];
        input.read_exact(&mut pads)?;
        let f = machine.advance(pads, output).map_err(io::Error::other)?;
        out.write_all(&f.cycles.to_le_bytes())?;
        out.write_all(&f.scanline.to_le_bytes())?;
        out.write_all(&f.dot.to_le_bytes())?;
        out.write_all(&f.pc.to_le_bytes())?;
        out.write_all(&f.registers)?;
        out.write_all(f.ram)?;
        // Tag 2 renders the entire picture but avoids the 120 KiB copy.
        if matches!(tag[0], 1 | 4) {
            out.write_all(f.colors)?;
            out.write_all(f.emphasis)?;
        }
        out.flush()?;
    }
}

fn main() -> io::Result<()> {
    let args = std::env::args().skip(1).collect::<Vec<_>>();
    let batched = args == ["--frames-v1", "--batched"];
    if (!batched && args != ["--frames-v1"])
        || io::stdin().is_terminal()
        || io::stdout().is_terminal()
    {
        return Err(io::Error::other(
            "use lemurs replay --movie with a native or comparison engine",
        ));
    }
    serve(io::stdin().lock(), io::stdout().lock(), batched)
}

#[cfg(test)]
mod tests {
    use super::*;

    // A synthetic program copies the first button to zero page and loops.
    fn image() -> Vec<u8> {
        let mut cart = vec![0u8; 40976];
        cart[..6].copy_from_slice(b"NES\x1a\x02\x01");
        let code = [
            0xa9, 1, 0x8d, 0x16, 0x40, 0xad, 0x16, 0x40, 0x85, 0, 0x4c, 5, 0x80,
        ];
        cart[16..16 + code.len()].copy_from_slice(&code);
        cart[16 + 0x7ffd] = 0x80;
        cart
    }

    #[test]
    fn selecting_observations_does_not_skip_a_picture() {
        let mut full = image();
        full.extend([1, 1, 0, 1, 0, 0, 0]);
        let mut mixed = image();
        mixed.extend([2, 1, 0, 1, 0, 0, 0]);
        let mut both = Vec::new();
        let mut small = Vec::new();
        serve(&full[..], &mut both, false).unwrap();
        serve(&mixed[..], &mut small, true).unwrap();
        let state = 19 + 2048;
        let frame = state + 2 * AREA;
        assert_eq!(both.len(), frame * 2);
        assert_eq!(small.len(), state + frame);
        assert_eq!(both[..state], small[..state]);
        assert_eq!(both[frame..], small[state..]);
        assert_eq!(both[19] & 1, 1);
        assert_eq!(both[frame + 19] & 1, 0);
    }

    #[test]
    fn fail_closed_on_a_wrong_board_or_a_truncated_request() {
        for (addr, value) in [(0, 0), (4, 1), (5, 0), (6, 4), (6, 16), (7, 1), (9, 1)] {
            let mut rom = image();
            rom[addr] = value;
            assert!(Machine::load(&rom).is_err());
        }
        for tail in [&[][..], &[1], &[1, 0], &[5], &[4, 1, 0, 0, 0]] {
            let mut bytes = image();
            bytes.extend_from_slice(tail);
            let mut out = Vec::new();
            assert!(serve(&bytes[..], &mut out, false).is_err());
            assert!(out.is_empty());
        }
    }
}
