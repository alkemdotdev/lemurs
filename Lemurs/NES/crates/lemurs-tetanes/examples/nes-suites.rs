//! Run pinned NTSC diagnostics that implement blargg's $6000 protocol.
use lemurs_nes_tetanes::Nes;
use sha2::{Digest, Sha256};
use std::{env, fs, io::Read, path::Path, process::ExitCode};

const CASES: &str = include_str!("../../../Tests/suites.sha256");
const MAX_BYTES: u64 = 49_168;
const LIMIT: u32 = 3600;
// Seven additional complete NTSC frames exceed the requested 100ms.
const RESET_DELAY: u32 = 7;

#[derive(Debug, Default, PartialEq)]
enum Phase {
    #[default]
    Starting,
    Running,
    Waiting(u32),
    Restarting,
}

#[derive(Debug, PartialEq)]
enum Action {
    Continue,
    Reset,
    Finish(u8),
}

impl Phase {
    fn observe(&mut self, frame: u32, header: [u8; 4]) -> Result<Action, &'static str> {
        use Phase::*;
        let [code, 0xde, 0xb0, 0x61] = header else {
            return match self {
                Starting | Restarting => Ok(Action::Continue),
                _ => Err("lost signature"),
            };
        };
        match (&*self, code) {
            (Starting | Restarting, 0x80) => *self = Running,
            // A soft reset can leave the previous $81 visible for several frames.
            (Restarting, 0x81) | (Running, 0x80) => (),
            (Running, 0x81) => {
                *self = Waiting(
                    frame
                        .checked_add(RESET_DELAY)
                        .ok_or("reset frame overflow")?,
                )
            }
            (Waiting(due), 0x81) => {
                if frame >= *due {
                    *self = Restarting;
                    return Ok(Action::Reset);
                }
            }
            (Running, 0..=0x7f) => return Ok(Action::Finish(code)),
            _ => return Err("invalid status transition"),
        }
        Ok(Action::Continue)
    }
}

fn message(nes: &Nes) -> Result<String, &'static str> {
    let mut bytes = Vec::new();
    for address in 0x6004..0x8000 {
        let byte = nes.peek(address);
        if byte == 0 {
            return std::str::from_utf8(&bytes)
                .map(|s| s.trim_ascii().to_owned())
                .map_err(|_| "invalid UTF-8 text");
        }
        bytes.push(byte);
    }
    Err("unterminated text")
}

fn run(rom: &[u8], limit: u32, expected_resets: u32) -> Result<String, String> {
    let mut nes = Nes::new(rom).map_err(|e| e.to_string())?;
    let mut phase = Phase::Starting;
    let mut resets = 0;
    for frame in 1..=limit {
        nes.step(0).map_err(|e| format!("frame {frame}: {e}"))?;
        let header = [0x6000, 0x6001, 0x6002, 0x6003].map(|a| nes.peek(a));
        match phase
            .observe(frame, header)
            .map_err(|e| format!("frame {frame}: {e} {header:02x?}"))?
        {
            Action::Continue => (),
            Action::Reset => {
                nes.soft_reset();
                resets += 1;
            }
            Action::Finish(code) => {
                let summary = format!("{frame}f resets={resets} code=${code:02X}");
                let text = message(&nes).map_err(|reason| format!("{summary} {reason}"))?;
                if code != 0 || text.rsplit('\n').next() != Some("Passed") {
                    return Err(format!("{summary} {text:?}"));
                }
                if resets != expected_resets {
                    return Err(format!("{summary} expected {expected_resets} resets"));
                }
                return Ok(summary);
            }
        }
    }
    let progress = match phase {
        Phase::Starting => "no running signature",
        Phase::Running => "running",
        Phase::Waiting(_) => "waiting for reset",
        Phase::Restarting => "waiting for restart",
    };
    Err(format!("timeout {limit}f resets={resets} {progress}"))
}

fn sha256(bytes: &[u8]) -> String {
    Sha256::digest(bytes)
        .iter()
        .map(|byte| format!("{byte:02x}"))
        .collect()
}

/// Read and verify the very same bounded bytes that will enter TetaNES.
fn read_image(input: impl Read, expected: &str) -> Result<Vec<u8>, &'static str> {
    let mut bytes = Vec::new();
    input
        .take(MAX_BYTES + 1)
        .read_to_end(&mut bytes)
        .map_err(|_| "failed to read or hash diagnostic")?;
    if bytes.len() as u64 > MAX_BYTES {
        return Err("failed to read or hash diagnostic: oversized image");
    }
    if sha256(&bytes) != expected {
        return Err("diagnostic SHA-256 mismatch");
    }
    Ok(bytes)
}

fn one(root: &Path, name: &str, expected: &str, limit: u32) -> Result<String, String> {
    let file = root.join(name);
    if !file.is_file() {
        return Err("failed to read or hash diagnostic: expected a regular file".to_owned());
    }
    let file = fs::File::open(file).map_err(|_| "failed to read or hash diagnostic")?;
    let rom = read_image(file, expected)?;
    let expected_resets = match name {
        "apu_reset/4017_written.nes" => 2,
        s if s.starts_with("apu_reset/") || s.starts_with("cpu_reset/") => 1,
        _ => 0,
    };
    run(&rom, limit, expected_resets)
}

fn cases() -> impl Iterator<Item = (&'static str, &'static str)> {
    CASES
        .lines()
        .map(|line| line.split_once("  ").expect("checked manifest"))
}

fn main() -> ExitCode {
    let args: Vec<_> = env::args_os().skip(1).collect();
    let [root, requested, rest @ ..] = args.as_slice() else {
        eprintln!("usage: nes-suites ROOT exact/relative/path.nes [maxFrames]");
        return ExitCode::from(2);
    };
    let Some((hash, name)) = cases().find(|(_, path)| requested == *path) else {
        eprintln!("expected one exact path from suites.sha256");
        return ExitCode::from(2);
    };
    let limit = match rest {
        [] => Some(LIMIT),
        [s] => s.to_str().and_then(|s| s.parse::<u32>().ok()),
        _ => None,
    };
    let Some(limit) = limit.filter(|n| *n > 0) else {
        eprintln!("expected one positive frame limit");
        return ExitCode::from(2);
    };
    match one(Path::new(root), name, hash, limit) {
        Ok(report) => {
            println!("PASS {name} {report}");
            ExitCode::SUCCESS
        }
        Err(report) => {
            println!("FAIL {name} {report}");
            ExitCode::FAILURE
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn manifest_pins_distinct_diagnostics() {
        let mut names = std::collections::BTreeSet::new();
        for (digest, name) in cases() {
            assert_eq!(digest.len(), 64);
            assert!(digest.bytes().all(|b| b.is_ascii_hexdigit()));
            assert!(name.ends_with(".nes"));
            assert!(
                Path::new(name)
                    .components()
                    .all(|c| matches!(c, std::path::Component::Normal(_)))
            );
            assert!(names.insert(name));
        }
        assert_eq!(names.len(), 68);
    }

    #[test]
    fn verify_inputs_before_boot() {
        let bytes = b"synthetic input";
        let digest = sha256(bytes);
        assert_eq!(read_image(&bytes[..], &digest).unwrap(), bytes);
        assert_eq!(
            read_image(&b"synthetic Input"[..], &digest).unwrap_err(),
            "diagnostic SHA-256 mismatch"
        );
        let large = vec![0; MAX_BYTES as usize + 1];
        let digest = sha256(&large);
        assert!(
            read_image(large.as_slice(), &digest)
                .unwrap_err()
                .contains("oversized")
        );
    }

    const RUN: [u8; 4] = [0x80, 0xde, 0xb0, 0x61];
    const REQUEST: [u8; 4] = [0x81, 0xde, 0xb0, 0x61];
    const DONE: [u8; 4] = [0, 0xde, 0xb0, 0x61];

    #[test]
    fn no_pass_without_an_unbroken_handshake() {
        let mut phase = Phase::Starting;
        assert_eq!(phase.observe(1, [0; 4]), Ok(Action::Continue));
        assert!(phase.observe(2, DONE).is_err());
        phase.observe(3, RUN).unwrap();
        assert!(phase.observe(4, [0; 4]).is_err());
        assert!(phase.observe(5, [0x82, 0xde, 0xb0, 0x61]).is_err());
        phase.observe(6, REQUEST).unwrap();
        assert!(phase.observe(7, DONE).is_err());
    }

    #[test]
    fn delay_reset_and_ignore_stale_requests_until_a_fresh_start() {
        let mut phase = Phase::Running;
        for frame in 1..=7 {
            assert_eq!(phase.observe(frame, REQUEST), Ok(Action::Continue));
        }
        assert_eq!(phase.observe(8, REQUEST), Ok(Action::Reset));
        assert_eq!(phase.observe(20, REQUEST), Ok(Action::Continue));
        assert!(phase.observe(21, DONE).is_err());
        phase.observe(22, RUN).unwrap();
        assert_eq!(phase.observe(23, DONE), Ok(Action::Finish(0)));
    }

    // Original NROM. Publish the header, spin for >1 frame, publish the result and loop.
    fn cartridge(code: u8, text: &[u8]) -> Vec<u8> {
        let mut rom = vec![0; 16 + 16384 + 8192];
        rom[..6].copy_from_slice(b"NES\x1a\x01\x01");
        let mut program = Vec::new();
        for (offset, value) in RUN.iter().chain(text).enumerate() {
            program.extend([0xa9, *value, 0x8d, offset as u8, 0x60]);
        }
        // LDY #32 / LDX #0 / DEX / BNE -3 / DEY / BNE -6
        program.extend([0xa0, 32, 0xa2, 0, 0xca, 0xd0, 0xfd, 0x88, 0xd0, 0xfa]);
        program.extend([0xa9, code, 0x8d, 0, 0x60]);
        program.extend([0x4c, program.len() as u8, 0x80]);
        rom[16..16 + program.len()].copy_from_slice(&program);
        rom[16 + 0x3ffd] = 0x80;
        rom
    }

    #[test]
    fn check_real_frames_status_text_budget_and_required_resets() {
        let rom = cartridge(0, b"Passed\n");
        assert!(run(&rom, 5, 0).is_ok());
        assert!(
            run(&cartridge(0, b"\xff\nPassed"), 5, 0)
                .unwrap_err()
                .contains("invalid UTF-8")
        );
        assert!(run(&cartridge(0, b"Passed\nDone"), 5, 0).is_err());
        assert!(run(&cartridge(0, b"Passed\xc2\xa0"), 5, 0).is_err());
        assert!(run(&rom, 1, 0).unwrap_err().contains("timeout"));
        assert!(run(&rom, 5, 1).unwrap_err().contains("expected 1"));
        assert!(
            run(&cartridge(2, b"Passed"), 5, 0)
                .unwrap_err()
                .contains("$02")
        );
        assert!(
            run(&cartridge(0, b"Done"), 5, 0)
                .unwrap_err()
                .contains("Done")
        );
    }
}
