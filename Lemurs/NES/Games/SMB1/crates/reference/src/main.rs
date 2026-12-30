//! Private binary pipe to LeanReplay. One fresh emulator per trial.
//! Input is a verified iNES image and 365 pad bytes. Output is all work
//! RAM rows, then all palette rows. Never write captures to the terminal.
use lemurs_nes_tetanes::Nes;
use lemurs_replay::{Decision, Outcome, replay};
use std::io::{self, IsTerminal, Read, Write};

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

fn run(input: impl Read, mut output: impl Write) -> io::Result<()> {
    let bytes = request(input)?;
    let (image, pads) = bytes.split_at(ROM);
    let mut ram = Vec::with_capacity(FRAMES * RAM);
    let mut pixels = Vec::with_capacity(FRAMES * PIXELS);
    let result = replay(
        || Nes::new(image),
        pads.iter().copied(),
        Nes::step,
        |nes, _| {
            let frame = nes.frame_buffer_raw();
            if frame.len() != PIXELS || nes.wram().len() != RAM {
                return Err("incomplete RAM or picture");
            }
            if frame.iter().any(|&c| c >= 64) {
                return Err("unexpected color emphasis");
            }
            ram.extend_from_slice(nes.wram());
            pixels.extend(frame.iter().map(|&c| c as u8));
            Ok(Decision::<()>::Continue)
        },
    )
    .map_err(|e| io::Error::other(e.to_string()))?;
    if result
        != (Outcome::Exhausted {
            frames: FRAMES as u64,
        })
    {
        return Err(io::Error::other("incomplete reference trial"));
    }
    output.write_all(&ram)?;
    output.write_all(&pixels)?;
    output.flush()
}

fn main() -> io::Result<()> {
    if io::stdin().is_terminal() || io::stdout().is_terminal() {
        return Err(io::Error::other("use cargo lemurs replay --cross-check"));
    }
    run(io::stdin().lock(), io::stdout().lock())
}

#[cfg(test)]
mod tests {
    use super::*;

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
        assert!(run(io::repeat(0), &mut sink).is_err());
        assert!(sink.is_empty());
    }
}
