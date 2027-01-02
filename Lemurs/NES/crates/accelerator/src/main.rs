//! Private frame transport. The Lean parent checks the cartridge, both
//! controller streams and the input rules, and owns the finish decision.
#![forbid(unsafe_code)]
use lemurs_nes_accelerator::{AREA, Machine, Options, Output};
use std::io::{self, BufWriter, IsTerminal, Read, Write};

#[derive(Clone, Copy)]
enum Protocol {
    FixedNrom,
    LengthPrefixed,
    LengthPrefixedSinglePad,
}

// Keep the legacy stream separate. Guessing from the first bytes of the image
// could consume part of a frame request as ROM data.
fn cartridge(input: &mut impl Read, protocol: Protocol) -> io::Result<Vec<u8>> {
    // Any cartridge that the loader takes. It validates the chips, the header and
    // the length before the CPU starts.
    const MIN: usize = 16 + 2048;
    const MAX: usize = 1 << 28;
    let size = match protocol {
        Protocol::FixedNrom => 40976,
        Protocol::LengthPrefixed | Protocol::LengthPrefixedSinglePad => {
            let mut length = [0; 4];
            input.read_exact(&mut length).map_err(|e| {
                io::Error::new(e.kind(), format!("reading 4-byte cartridge length: {e}"))
            })?;
            let n = u32::from_le_bytes(length) as usize;
            if !(MIN..=MAX).contains(&n) {
                return Err(io::Error::new(
                    io::ErrorKind::InvalidData,
                    format!("expected an image of {MIN} to {MAX} bytes, found {n} bytes"),
                ));
            }
            n
        }
    };
    let mut rom = vec![0; size];
    input
        .read_exact(&mut rom)
        .map_err(|e| io::Error::new(e.kind(), format!("reading {size}-byte cartridge: {e}")))?;
    if matches!(protocol, Protocol::FixedNrom) && (rom[6] >> 4 != 0 || rom[7] >> 4 != 0) {
        return Err(io::Error::new(
            io::ErrorKind::InvalidData,
            "--frames-v1 requires NROM-256",
        ));
    }
    Ok(rom)
}

fn serve(
    mut input: impl Read,
    output: impl Write,
    protocol: Protocol,
    mut options: Options,
) -> io::Result<()> {
    let rom = cartridge(&mut input, protocol)?;
    options.pad2_connected = !matches!(protocol, Protocol::LengthPrefixedSinglePad);
    let mut machine = Machine::load_with(&rom, &options).map_err(io::Error::other)?;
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
    let usage = || io::Error::other("use lemurs replay --movie with a native or comparison engine");
    if io::stdin().is_terminal() || io::stdout().is_terminal() {
        return Err(usage());
    }
    let (protocol, rest) = match args.split_first() {
        Some((version, rest)) if version == "--frames-v1" => (Protocol::FixedNrom, rest),
        Some((version, rest)) if version == "--frames-v2" => match rest {
            [options @ .., flag] if flag == "--no-pad2" => {
                (Protocol::LengthPrefixedSinglePad, options)
            }
            _ => (Protocol::LengthPrefixed, rest),
        },
        _ => return Err(usage()),
    };
    let mut options = Options::default();
    for flag in rest {
        match flag.split_once('=') {
            None if flag == "--event-driven" => options.event_driven = true,
            Some(("--region", name)) => {
                options.region = Some(name.parse().map_err(io::Error::other)?);
            }
            Some(("--startup", name)) => {
                options.startup = Some(name.parse().map_err(io::Error::other)?);
            }
            _ => return Err(usage()),
        }
    }
    serve(io::stdin().lock(), io::stdout().lock(), protocol, options)
}

#[cfg(test)]
mod tests {
    use super::*;
    use Protocol::{FixedNrom, LengthPrefixed};

    fn serve(
        input: impl Read,
        output: impl Write,
        protocol: Protocol,
        event_driven: bool,
    ) -> io::Result<()> {
        let options = Options {
            event_driven,
            ..Options::default()
        };
        super::serve(input, output, protocol, options)
    }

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
    fn branching_preserves_the_seed_and_matches_a_cold_replay() {
        let rom = image();
        for event_driven in [false, true] {
            let boot = || Machine::load_with_audio(&rom, event_driven).unwrap();
            let mut root = boot();
            root.advance([0, 0], Output::State).unwrap();
            let mut other = root.clone();
            assert_eq!(other.run_frame([1, 0]).unwrap().ram[0] & 1, 1);
            let mut cold = boot();
            cold.advance([0, 0], Output::State).unwrap();
            for pad in [[0, 0], [1, 0], [0, 0]] {
                let a = root.run_frame(pad).unwrap();
                let b = cold.run_frame(pad).unwrap();
                assert_eq!((a.cycles, a.scanline, a.dot), (b.cycles, b.scanline, b.dot));
                assert_eq!((a.pc, a.registers), (b.pc, b.registers));
                assert_eq!(a.ram, b.ram);
                assert_eq!(a.colors, b.colors);
                assert_eq!(a.emphasis, b.emphasis);
                assert_eq!(a.audio, b.audio);
            }
        }
    }

    #[test]
    fn ninth_read_distinguishes_an_empty_port_from_a_neutral_controller() {
        let mut rom = image();
        // Pulse $4016, read $4017 nine times, then save the last byte in RAM.
        let code = [
            0xa9, 1, 0x8d, 0x16, 0x40, 0xa9, 0, 0x8d, 0x16, 0x40, 0xa2, 9, 0xad, 0x17, 0x40, 0xca,
            0xd0, 0xfa, 0x85, 0, 0x4c, 0x14, 0x80,
        ];
        rom[16..16 + code.len()].copy_from_slice(&code);
        let mut bytes = (rom.len() as u32).to_le_bytes().to_vec();
        bytes.extend(rom);
        bytes.extend([3, 0, 0, 0]);
        let single = Protocol::LengthPrefixedSinglePad;
        for event_driven in [false, true] {
            for (protocol, expected) in [(LengthPrefixed, 0x41), (single, 0x40)] {
                let mut out = Vec::new();
                serve(&bytes[..], &mut out, protocol, event_driven).unwrap();
                assert_eq!(out[19], expected);
            }
        }
        let pad2 = bytes.len() - 2;
        bytes[pad2] = 1;
        let err = serve(&bytes[..], io::sink(), single, false).unwrap_err();
        assert_eq!(err.to_string(), "controller 2 is disconnected");
    }

    #[test]
    fn selecting_observations_does_not_skip_a_picture() {
        let mut full = image();
        full.extend([1, 1, 0, 1, 0, 0, 0]);
        let mut mixed = image();
        mixed.extend([2, 1, 0, 1, 0, 0, 0]);
        let mut both = Vec::new();
        let mut small = Vec::new();
        serve(&full[..], &mut both, FixedNrom, false).unwrap();
        serve(&mixed[..], &mut small, FixedNrom, true).unwrap();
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
        let wrong: [(&str, &[(usize, u8)]); 7] = [
            ("the first bytes are not NES and $1A", &[(0, 0)]),
            ("48 KiB of program in 32 KiB", &[(4, 3)]),
            ("16 KiB of patterns in 8 KiB", &[(5, 2)]),
            ("a trainer that the file lacks", &[(6, 4)]),
            ("an extended console", &[(7, 3)]),
            ("mapper 4095", &[(6, 0xf0), (7, 0xf8), (8, 0x0f)]),
            ("a PAL console", &[(9, 1)]),
        ];
        for (reason, bytes) in wrong {
            let mut rom = image();
            for &(addr, value) in bytes {
                rom[addr] = value;
            }
            assert!(Machine::load(&rom).is_err(), "{reason}");
        }
        for tail in [&[][..], &[1], &[1, 0], &[5], &[4, 1, 0, 0, 0]] {
            let mut bytes = image();
            bytes.extend_from_slice(tail);
            let mut out = Vec::new();
            assert!(serve(&bytes[..], &mut out, FixedNrom, false).is_err());
            assert!(out.is_empty());
        }
    }

    #[test]
    fn length_prefix_preserves_frame_boundaries_across_boards() {
        let commands = [1, 1, 0, 3, 0, 1, 4, 0, 8, 1, 0, 0];
        let mut old = image();
        old.extend(commands);
        let mut expected = Vec::new();
        serve(&old[..], &mut expected, FixedNrom, false).unwrap();
        for (mapper, chr_pages) in [(0, 1), (3, 4), (4, 0)] {
            let mut rom = image();
            rom[6] = mapper << 4;
            rom[5] = chr_pages;
            rom.resize(16 + 32768 + usize::from(chr_pages) * 8192, 0);
            let mut bytes = (rom.len() as u32).to_le_bytes().to_vec();
            bytes.extend(rom);
            bytes.extend(commands);
            for event_driven in [false, true] {
                let mut out = Vec::new();
                serve(&bytes[..], &mut out, LengthPrefixed, event_driven).unwrap();
                assert_eq!(
                    out, expected,
                    "mapper {mapper}, event-driven={event_driven}"
                );
            }
        }
    }

    #[test]
    fn largest_cnrom_includes_the_trainer_and_last_chr_bank() {
        // NES 2.0: 32 KiB PRG, 256 banks of CHR and 8 KiB WRAM.
        let mut transfer = 2_130_448u32.to_le_bytes().to_vec();
        transfer.extend_from_slice(b"NES\x1a");
        transfer.extend([2, 0, 0x34, 8, 0, 0x10, 7, 0, 0, 0, 0, 0]);
        transfer.resize(4 + 2_130_448, 0);
        transfer.push(0);
        serve(&transfer[..], io::sink(), LengthPrefixed, false).unwrap();
        let over = ((1u32 << 28) + 1).to_le_bytes();
        let error = cartridge(&mut &over[..], LengthPrefixed).unwrap_err();
        assert_eq!(error.kind(), io::ErrorKind::InvalidData);
    }

    #[test]
    fn malformed_images_never_produce_a_frame() {
        let mut rom = image();
        rom[6] = 0x40;
        assert!(serve(&rom[..], io::sink(), FixedNrom, false).is_err());
        let mut truncated = 40976u32.to_le_bytes().to_vec();
        truncated.extend_from_slice(&rom[..16]);
        let mut wrong = 40975u32.to_le_bytes().to_vec();
        wrong.extend(rom);
        wrong.extend([1, 0, 0, 0]);
        for bytes in [
            vec![1, 2, 3],
            2063u32.to_le_bytes().to_vec(),
            truncated,
            wrong,
        ] {
            let mut output = Vec::new();
            assert!(serve(&bytes[..], &mut output, LengthPrefixed, false).is_err());
            assert!(output.is_empty());
        }
    }
}
