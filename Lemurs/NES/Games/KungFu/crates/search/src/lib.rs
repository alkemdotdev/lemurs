//! Game A input rules for local replay and search. Never rewrite a source row.

#[cfg(feature = "tools")]
pub mod frame;
use lemurs_nes_cartridge::Cartridge;
use lemurs_nes_movie::{Movie, Region, decode_quicknes, fm2};
use std::{fs::File, io::Read, path::Path};

/// The first quickerNES row is picture 3 on the Lemurs NTSC profile.
/// The two earlier pictures receive neutral input, including on lag frames.
pub const STARTUP_PICTURES: usize = 2;
pub const MAX_BYTES: u64 = 32 * 1024 * 1024;

fn one_player(movie: Movie, key: &str, id: &str) -> Result<Vec<u8>, String> {
    if !movie.ports[0] || movie.region != Region::Ntsc {
        return Err("expected NTSC with P1 connected".into());
    }
    if !movie.headers.iter().any(|(k, v)| k == key && v == id) {
        return Err(format!("expected Kung Fu {key} {id}"));
    }
    movie
        .frames
        .iter()
        .enumerate()
        .map(|(i, frame)| {
            if frame.commands != 0 || frame.pads[1] != 0 {
                return Err(format!(
                    "row {}: unexpected console command or P2 input",
                    i + 1
                ));
            }
            Ok(frame.pads[0])
        })
        .collect()
}

/// Search uses the original one-based quickerNES timeline. A .pads file is
/// an explicit raw P1 stream on that same clock. FM2 has its own power-on origin.
pub fn decode(format: &str, data: &[u8]) -> Result<(usize, Vec<u8>), String> {
    let (startup, pads) = match format {
        "bk2" => (
            STARTUP_PICTURES,
            one_player(
                decode_quicknes(data)?,
                "bk2.header.SHA1",
                "C054A885FB9B00D3F6797A35BA5579F2896A254A",
            )?,
        ),
        "pads" => (STARTUP_PICTURES, data.to_vec()),
        "fm2" => (
            0,
            one_player(
                fm2::decode(data)?,
                "romChecksum",
                "base64:CLIdd0sq2u1UgPapQcV25A==",
            )?,
        ),
        _ => return Err("expected .bk2, .pads or power-on .fm2".into()),
    };
    validate(&pads)?;
    Ok((startup, pads))
}

/// The 36 combinations after Start: three choices per axis and two per attack.
pub fn legal_mask(p: u8) -> bool {
    p & 12 == 0 && p & 48 != 48 && p & 192 != 192
}

fn validate(pads: &[u8]) -> Result<(), String> {
    if pads.len() > lemurs_nes_movie::MAX_FRAMES {
        return Err("more than 1,000,000 rows".into());
    }
    let start = pads.iter().position(|&p| p != 0).ok_or("no Start press")?;
    if pads[start] != 8 {
        return Err(format!(
            "row {}: press Start alone for 1P Game A",
            start + 1
        ));
    }
    for (i, p) in pads.iter().enumerate().skip(start + 1) {
        if !legal_mask(*p) {
            return Err(format!(
                "row {}: unexpected Start, Select or opposing directions",
                i + 1
            ));
        }
    }
    Ok(())
}

pub fn load(rom: &Path, movie: &Path) -> Result<(Vec<u8>, Vec<u8>), String> {
    let id: Cartridge =
        serde_json::from_str(include_str!("../../../cartridge.json")).map_err(|e| e.to_string())?;
    let image = id.load(rom).map_err(|e| e.to_string())?;
    let format = movie.extension().and_then(|s| s.to_str()).unwrap_or("");
    if !matches!(format, "pads" | "bk2") {
        return Err("search expects quickerNES .bk2 or .pads".into());
    }
    let mut bytes = Vec::new();
    File::open(movie)
        .and_then(|f| f.take(MAX_BYTES + 1).read_to_end(&mut bytes))
        .map_err(|e| e.to_string())?;
    let (_, pads) = decode(format, &bytes)?;
    Ok((image, pads))
}

#[cfg(test)]
mod tests {
    use super::*;
    use lemurs_nes_movie::Frame;

    #[test]
    fn legal_search_space_and_first_bad_row() {
        let legal: Vec<_> = (0..=255)
            .filter(|&p| validate(&[0, 8, p]).is_ok())
            .collect();
        assert_eq!(legal.len(), 36);
        assert_eq!(
            decode("pads", &[0, 8, 0, 65, 130]).unwrap(),
            (2, vec![0, 8, 0, 65, 130])
        );
        for pads in [
            &[][..],
            &[0, 0],
            &[4, 8],
            &[9],
            &[8, 8],
            &[8, 4],
            &[8, 48],
            &[8, 192],
        ] {
            assert!(decode("pads", pads).is_err());
        }
        assert!(validate(&[8, 0, 192, 48]).unwrap_err().contains("row 3:"));
    }

    #[test]
    fn require_matching_revision_and_no_console_or_second_player_actions() {
        let mut m = Movie {
            region: Region::Ntsc,
            ports: [true, true],
            headers: vec![("id".into(), "game".into())],
            frames: vec![Frame {
                commands: 0,
                pads: [8, 0],
            }],
        };
        assert_eq!(one_player(m.clone(), "id", "game").unwrap(), vec![8]);
        assert!(one_player(m.clone(), "id", "other").is_err());
        m.frames[0].pads[1] = 1;
        assert!(one_player(m.clone(), "id", "game").is_err());
        m.frames[0].pads[1] = 0;
        m.frames[0].commands = 1;
        assert!(one_player(m, "id", "game").is_err());
    }
}
