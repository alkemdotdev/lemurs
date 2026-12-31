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
    if movie.ports != [true, true] {
        return Err(io::Error::other("expected two connected standard pads"));
    }

    let mut output = BufWriter::new(output);
    for frame in movie.frames {
        output.write_all(&[frame.commands, frame.pads[0], frame.pads[1]])?;
    }
    output.flush()
}

#[cfg(test)]
mod tests {
    use super::*;

    const SAMPLE: &str = include_str!("../../../../../crates/movie/examples/two-pads.fm2");

    #[test]
    fn keeps_the_reset_and_both_pads_in_order() {
        let raw = SAMPLE.replace("|0|R", "|1|........|........||\n|0|R");
        let mut bytes = Vec::new();
        decode(raw.as_bytes(), &mut bytes).unwrap();
        assert_eq!(bytes, [1, 0, 0, 0, 0x81, 0x0c, 1, 0, 1, 2, 0, 0]);
    }

    #[test]
    fn no_partial_stream_on_invalid_or_incompatible_input() {
        let header = SAMPLE.split_once("\n|").unwrap().0;
        let single = header.replace("port1 1", "port1 0");
        for (bad, reason) in [
            (format!("{SAMPLE}|0|"), "FM2 frame 3"),
            (SAMPLE.replace("palFlag 0", "palFlag 1"), "expected NTSC"),
            (
                format!("{single}\n|0|........|||"),
                "two connected standard pads",
            ),
        ] {
            let mut bytes = Vec::new();
            let err = decode(bad.as_bytes(), &mut bytes).unwrap_err();
            assert!(err.to_string().contains(reason), "{err}");
            assert!(bytes.is_empty());
        }
    }
}
