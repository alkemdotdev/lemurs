//! Private binary pipe to LeanReplay. One fresh emulator per trial.
//! Input is a verified iNES image and 365 pad bytes. Output is all work
//! RAM rows, then palette rows, then the aligned ASCII register trace.
//! Movie mode only decodes FM2 into command and pad bytes for Lean.
//! Never write captures or recordings to the terminal.
use lemurs_nes_tetanes::Nes;
use lemurs_replay::{Decision, Outcome, replay};
use std::io::{self, IsTerminal, Read, Write};

mod movie;
mod stage;

const ROM: usize = 40_976;
const FRAMES: usize = 365;
const RAM: usize = 2_048;
const PIXELS: usize = 256 * 240;

fn request(input: impl Read) -> io::Result<Vec<u8>> {
    let mut buf = Vec::with_capacity(ROM + FRAMES + 1);
    input
        .take((ROM + FRAMES + 1) as u64)
        .read_to_end(&mut buf)?;
    if buf.len() != ROM + FRAMES {
        return Err(io::Error::new(
            io::ErrorKind::InvalidData,
            "expected one cartridge and 365 controller bytes",
        ));
    }
    Ok(buf)
}

fn run(input: impl Read, output: impl Write) -> io::Result<()> {
    let bytes = request(input)?;
    let (image, pads) = bytes.split_at(ROM);
    capture(image, pads, output)
}

fn capture(image: &[u8], pads: &[u8], mut output: impl Write) -> io::Result<()> {
    let mut ram = Vec::with_capacity(pads.len() * RAM);
    let mut pixels = Vec::with_capacity(pads.len() * PIXELS);
    let mut registers = Vec::new();
    let result = replay(
        || Nes::new_aligned(image),
        pads.iter().copied(),
        Nes::step,
        |nes, number| {
            let frame = nes.frame_buffer_raw();
            if frame.len() != PIXELS || nes.wram().len() != RAM {
                return Err("incomplete RAM or picture");
            }
            if frame.iter().any(|&c| c >= 64) {
                return Err("unexpected color emphasis");
            }
            ram.extend_from_slice(nes.wram());
            pixels.extend(frame.iter().map(|&c| c as u8));
            let r = nes.frame_end();
            writeln!(
                registers,
                "{number} {:04x} {} {} {} {} {} {} {} {}",
                r.pc, r.cycles, r.scanline, r.dot, r.a, r.x, r.y, r.p, r.sp
            )
            .map_err(|_| "register trace write failed")?;
            Ok(Decision::<()>::Continue)
        },
    )
    .map_err(|e| io::Error::other(e.to_string()))?;
    if result
        != (Outcome::Exhausted {
            frames: pads.len() as u64,
        })
    {
        return Err(io::Error::other("incomplete reference trial"));
    }
    output.write_all(&ram)?;
    output.write_all(&pixels)?;
    output.write_all(&registers)?;
    output.flush()
}

fn main() -> io::Result<()> {
    if io::stdin().is_terminal() || io::stdout().is_terminal() {
        return Err(io::Error::other("use cargo lemurs replay --cross-check"));
    }
    match std::env::args().skip(1).collect::<Vec<_>>().as_slice() {
        [] => run(io::stdin().lock(), io::stdout().lock()),
        [mode] if mode == "--stage" => stage::run(io::stdin().lock(), io::stdout().lock()),
        [mode] if mode == "--decode-fm2" => movie::decode(io::stdin().lock(), io::stdout().lock()),
        _ => Err(io::Error::other("unknown reference mode")),
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn register_rows_follow_the_last_pixel_of_the_last_frame() {
        // Original NROM loop. Set A, X, Y and SP once, then jump in place.
        let mut rom = vec![0; ROM];
        rom[..6].copy_from_slice(b"NES\x1a\x02\x01");
        rom[16..26].copy_from_slice(&[0xa9, 0xab, 0xa2, 0x43, 0xa0, 0x80, 0x9a, 0x4c, 7, 0x80]);
        rom[16 + 0x7ffd] = 0x80;
        let mut data = Vec::new();
        capture(&rom, &[0, 0], &mut data).unwrap();
        let rows = std::str::from_utf8(&data[2 * (RAM + PIXELS)..]).unwrap();
        assert_eq!(
            rows,
            "1 8007 27282 240 6 171 67 128 164 67\n2 8007 57063 240 7 171 67 128 164 67\n"
        );
    }

    #[test]
    fn incomplete_or_extra_input_never_emits_a_capture() {
        for n in [0, ROM, ROM + FRAMES - 1, ROM + FRAMES + 1] {
            let mut sink = Vec::new();
            assert!(run(io::repeat(0).take(n as u64), &mut sink).is_err());
            assert!(sink.is_empty());
        }
    }

    #[test]
    fn a_failed_boot_never_emits_a_capture() {
        let mut sink = Vec::new();
        assert!(run(io::repeat(0).take((ROM + FRAMES) as u64), &mut sink).is_err());
        assert!(sink.is_empty());
    }
}
