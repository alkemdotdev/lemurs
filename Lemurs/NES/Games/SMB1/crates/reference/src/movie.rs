//! Validate the entire recording before sending any row. Lean owns the startup
//! alignment and finish checks, so even the first reset reaches it unchanged.
use lemurs_nes_movie::{MAX_BYTES, Region, fm2};
use std::io::{self, BufWriter, Read, Write};

pub(super) fn decode(input: impl Read, output: impl Write) -> io::Result<()> {
    let mut bytes = Vec::new();
    input.take(MAX_BYTES as u64 + 1).read_to_end(&mut bytes)?;
    let movie = fm2::decode(&bytes).map_err(io::Error::other)?;
    if movie.region != Region::Ntsc {
        return Err(io::Error::other("expected NTSC movie timing, got PAL"));
    }
    if !movie.ports[0] {
        return Err(io::Error::other("expected a controller on port one"));
    }

    // Check the FM2 metadata against the World payload. Lean verifies the
    // actual image and payload independently against cartridge.json.
    const WORLD: [u8; 16] = 0x8e3630186e35d477231bf8fd50e54cdd_u128.to_be_bytes();
    for (key, value) in &movie.headers {
        match key.as_str() {
            "romChecksum" if fm2::parse_checksum(value).map_err(io::Error::other)? != WORLD => {
                return Err(io::Error::other(
                    "FM2 romChecksum differs from Super Mario Bros. (World)",
                ));
            }
            "NewPPU" | "RAMInitOption" if value != "0" => {
                return Err(io::Error::other(format!(
                    "unsupported FCEUX setting {key} {value}"
                )));
            }
            _ => {}
        }
    }

    // One connection byte, followed by command and both inputs per row.
    let mut output = BufWriter::new(output);
    output.write_all(&[u8::from(movie.ports[1])])?;
    for frame in movie.frames {
        output.write_all(&[frame.commands, frame.pads[0], frame.pads[1]])?;
    }
    output.flush()
}

#[cfg(test)]
mod tests {
    use super::*;

    fn sample() -> String {
        include_str!("../../../../../crates/movie/examples/two-pads.fm2")
            .replace("AAAAAAAAAAAAAAAAAAAAAA==", "jjYwGG411HcjG/j9UOVM3Q==")
    }

    #[test]
    fn keeps_the_reset_and_both_pads_in_order() {
        let raw = sample().replace("|0|R", "|1|........|........||\n|0|R");
        let mut bytes = Vec::new();
        decode(raw.as_bytes(), &mut bytes).unwrap();
        assert_eq!(bytes, [1, 1, 0, 0, 0, 0x81, 0x0c, 1, 0, 1, 2, 0, 0]);
    }

    #[test]
    fn preserves_an_empty_port_and_accepts_an_equivalent_checksum() {
        let raw = sample();
        let header = raw
            .split_once("\n|")
            .unwrap()
            .0
            .replace("port1 1", "port1 0")
            .replace(
                "base64:jjYwGG411HcjG/j9UOVM3Q==",
                "0x8e3630186e35d477231bf8fd50e54cdd",
            );
        let mut bytes = Vec::new();
        decode(
            format!("{header}\n|0|........|||\n|0|....T...|||").as_bytes(),
            &mut bytes,
        )
        .unwrap();
        assert_eq!(bytes, [0, 0, 0, 0, 0, 8, 0]);
    }

    #[test]
    fn no_partial_stream_on_invalid_or_incompatible_input() {
        let raw = sample();
        let header = raw.split_once("\n|").unwrap().0;
        let single = header.replace("port0 1", "port0 0");
        for (bad, reason) in [
            (format!("{raw}|0|"), "FM2 frame 3"),
            (sample().replace("palFlag 0", "palFlag 1"), "expected NTSC"),
            (format!("{single}\n|0||........||"), "port one"),
            (
                format!("{header}\nNewPPU 1\n|0|........|........||"),
                "NewPPU",
            ),
            (
                format!("{header}\nRAMInitOption 2\n|0|........|........||"),
                "RAMInitOption",
            ),
            (raw.replace("jjYwGG41", "jjYwGG42"), "romChecksum"),
        ] {
            let mut bytes = Vec::new();
            let err = decode(bad.as_bytes(), &mut bytes).unwrap_err();
            assert!(err.to_string().contains(reason), "{err}");
            assert!(bytes.is_empty());
        }
    }
}
