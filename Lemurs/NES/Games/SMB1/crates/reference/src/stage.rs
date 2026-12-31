//! Stage mode streams one complete post-frame RAM and palette pair at a time.
use super::{Nes, PIXELS, RAM, ROM};
use std::io::{self, Read, Write};

const LIMIT: usize = 4096;

pub(super) fn run(input: impl Read, mut output: impl Write) -> io::Result<()> {
    let mut bytes = Vec::new();
    input
        .take((ROM + LIMIT + 1) as u64)
        .read_to_end(&mut bytes)?;
    if !(ROM + 1..=ROM + LIMIT).contains(&bytes.len()) {
        return Err(io::Error::other(
            "expected one cartridge and 1 to 4096 pad bytes",
        ));
    }
    let (image, pads) = bytes.split_at(ROM);
    let mut nes = Nes::new(image).map_err(|e| io::Error::other(e.to_string()))?;
    let mut pixels = Vec::with_capacity(PIXELS);
    for (index, &pad) in pads.iter().enumerate() {
        let frame = index + 1;
        nes.step(pad)
            .map_err(|e| io::Error::other(format!("frame {frame}: {e}")))?;
        let raw = nes.frame_buffer_raw();
        if raw.len() != PIXELS || nes.wram().len() != RAM || raw.iter().any(|&c| c >= 64) {
            return Err(io::Error::other(format!(
                "frame {frame}: incomplete frame or color emphasis"
            )));
        }
        pixels.clear();
        pixels.extend(raw.iter().map(|&c| c as u8));
        output.write_all(nes.wram())?;
        output.write_all(&pixels)?;
    }
    output.flush()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn one_interleaved_row_per_input_from_a_cold_boot() {
        // Synthetic mapper 0 cartridge. Strobe port one and mirror A into $00.
        let mut request = vec![0; ROM];
        request[..6].copy_from_slice(b"NES\x1a\x02\x01");
        let program = [
            0xa9, 1, 0x8d, 0x16, 0x40, 0xad, 0x16, 0x40, 0x29, 1, 0x85, 0, 0x4c, 5, 0x80,
        ];
        request[16..16 + program.len()].copy_from_slice(&program);
        request[16 + 0x7ffd] = 0x80;
        request.extend([0, 1, 0]);
        let mut capture = Vec::new();
        run(&request[..], &mut capture).unwrap();
        assert_eq!(capture.len(), 3 * (RAM + PIXELS));
        for (row, expected) in capture
            .as_chunks::<{ RAM + PIXELS }>()
            .0
            .iter()
            .zip([0, 1, 0])
        {
            assert_eq!(row[0], expected);
            assert!(row[RAM..].iter().all(|&c| c < 64));
        }
    }

    #[test]
    fn invalid_requests_produce_no_capture() {
        for n in [0, ROM, ROM + 1, ROM + LIMIT + 1] {
            let mut sink = Vec::new();
            assert!(run(io::repeat(0).take(n as u64), &mut sink).is_err());
            assert!(sink.is_empty());
        }
    }
}
