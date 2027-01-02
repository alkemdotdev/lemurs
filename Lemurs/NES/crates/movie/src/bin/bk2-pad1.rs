//! Private pipe for a Lean judge. Read a NesHawk BK2 from standard input and write
//! one byte per row for the first pad. Errors name a rule, never the movie's contents.
use lemurs_nes_movie::{Movie, Region, bk2};
use std::io::{self, IsTerminal, Read, Write};

const LIMIT: u64 = 32 * 1024 * 1024;

fn pad1(movie: &Movie) -> Result<Vec<u8>, String> {
    if movie.region != Region::Ntsc || movie.ports != [true, false] {
        return Err("expected NTSC with only the first pad connected".into());
    }
    if let Some(row) = movie.frames.iter().position(|f| f.commands != 0) {
        return Err(format!(
            "row {}: unexpected reset or power command",
            row + 1
        ));
    }
    Ok(movie.frames.iter().map(|f| f.pads[0]).collect())
}

fn main() -> Result<(), Box<dyn std::error::Error>> {
    if io::stdout().is_terminal() {
        return Err("use cargo lemurs replay".into());
    }
    let mut bytes = Vec::new();
    io::stdin().take(LIMIT + 1).read_to_end(&mut bytes)?;
    io::stdout().write_all(&pad1(&bk2::decode(&bytes)?)?)?;
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;
    use lemurs_nes_movie::Frame;

    fn movie() -> Movie {
        let frame = |pad| Frame {
            commands: 0,
            pads: [pad, 0],
        };
        Movie {
            region: Region::Ntsc,
            ports: [true, false],
            headers: vec![],
            frames: vec![frame(0), frame(0x81)],
        }
    }

    #[test]
    fn keeps_every_row_of_the_first_pad() {
        assert_eq!(pad1(&movie()).unwrap(), [0, 0x81]);
    }

    #[test]
    fn rejects_resets_second_pads_and_pal() {
        let mut reset = movie();
        reset.frames[1].commands = 1;
        assert!(pad1(&reset).unwrap_err().starts_with("row 2:"));
        let mut second = movie();
        second.ports[1] = true;
        assert!(pad1(&second).is_err());
        let mut pal = movie();
        pal.region = Region::Pal;
        assert!(pad1(&pal).is_err());
    }
}
