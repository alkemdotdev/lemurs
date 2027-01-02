//! Differential checker for the game rules. The original Lean grader owns ranking.
#![forbid(unsafe_code)]

use lemurs_nes_accelerator::{Frame, Machine, Output};
use lemurs_nes_kungfu_search::{
    STARTUP_PICTURES,
    frame::{Forecast, Ram, Rule, finish::Judge},
    load,
};
use sha2::{Digest, Sha256};
use std::{env, path::Path};

#[derive(Clone, Copy, PartialEq)]
enum Mode {
    Verify,
    Video,
    State,
}

fn compare_plane(label: &str, expected: &[u8], actual: &[u8]) -> Result<(), String> {
    if expected.len() != actual.len() {
        return Err(format!(
            "{label} length: expected {}, saw {}",
            expected.len(),
            actual.len()
        ));
    }
    if expected != actual {
        let i = expected
            .iter()
            .zip(actual)
            .position(|(x, y)| x != y)
            .unwrap();
        return Err(format!(
            "{label} x={} y={}: expected {}, saw {}",
            i % 256,
            i / 256,
            expected[i],
            actual[i]
        ));
    }
    Ok(())
}

fn compare(expected: &Frame<'_>, actual: &Frame<'_>, video: bool) -> Result<(), String> {
    if expected.ram != actual.ram {
        let i = (0..2048)
            .find(|&i| expected.ram[i] != actual.ram[i])
            .unwrap();
        return Err(format!(
            "RAM ${i:04X}: expected {}, saw {}",
            expected.ram[i], actual.ram[i]
        ));
    }
    let boundary = |f: &Frame<'_>| (f.cycles, f.scanline, f.dot, f.pc, f.registers);
    if boundary(expected) != boundary(actual) {
        return Err(format!(
            "CPU/video boundary: expected {:?}, saw {:?}",
            boundary(expected),
            boundary(actual)
        ));
    }
    if video {
        compare_plane("palette", expected.colors, actual.colors)?;
        compare_plane("emphasis", expected.emphasis, actual.emphasis)?;
    } else if !actual.colors.is_empty() || !actual.emphasis.is_empty() {
        return Err("state request returned video".into());
    }
    Ok(())
}

#[derive(Default, Clone, Copy)]
struct Count {
    frames: usize,
    predictions: usize,
    changed: usize,
}

#[derive(Default)]
struct Coverage {
    model: Forecast,
    tally_steps: usize,
    by_rule: [Count; Rule::ALL.len()],
    frames: usize,
}

impl Coverage {
    fn check(&mut self, before: &Ram, pad: u8, after: &Ram) -> Result<(), String> {
        let mut active = [false; Rule::ALL.len()];
        let mut first = None;
        let tally = self.model.step(before, pad, |rule, addr, predicted| {
            let actual = after[addr];
            if first.is_none() && predicted != actual {
                first = Some(format!("{rule:?} ${addr:04X}: expected {predicted}, saw {actual}, prior {}, P1 ${pad:02X}", before[addr]));
            }
            active[rule as usize] = true;
            let c = &mut self.by_rule[rule as usize];
            c.predictions += 1;
            c.changed += usize::from(actual != before[addr]);
        });
        self.tally_steps += usize::from(tally);
        if let Some(error) = first {
            return Err(error);
        }
        self.frames += usize::from(active.contains(&true));
        for (used, c) in active.into_iter().zip(&mut self.by_rule) {
            c.frames += usize::from(used);
        }
        Ok(())
    }

    fn report(&self) {
        println!("{} automatic stair updates", self.tally_steps);
        println!("Rules active on {} rows", self.frames);
        for (rule, c) in Rule::ALL.into_iter().zip(self.by_rule) {
            println!(
                "{rule:?}: {} rows, {} predictions, {} changed",
                c.frames, c.predictions, c.changed
            );
        }
    }
}

// The scalar machine always draws. The third machine omits everything except
// a periodic restart of video and the final exit window.
struct Witness {
    scalar: Machine,
    intermittent: Machine,
    resumes: usize,
    last_video: bool,
}

impl Witness {
    fn check(&mut self, pads: [u8; 2], row: usize, fast: &Frame<'_>) -> Result<(), String> {
        let reference = self.scalar.run_frame(pads)?;
        compare(&reference, fast, true)?;
        let video = row.is_multiple_of(257) || (fast.ram[0x5f] == 4 && fast.ram[0x51] == 3);
        let output = if video { Output::Full } else { Output::State };
        let sampled = self.intermittent.advance(pads, output)?;
        compare(&reference, &sampled, video)?;
        self.resumes += usize::from(!self.last_video && video && row > 0);
        self.last_video = video;
        Ok(())
    }
}

fn run(image: &[u8], pads: &[u8], mode: Mode) -> Result<(), String> {
    let event_driven = || Machine::load_with_ports(image, true, true);
    let mut fast = event_driven()?;
    let mut witness = if mode == Mode::Verify {
        Some(Witness {
            scalar: Machine::load(image)?,
            intermittent: event_driven()?,
            resumes: 0,
            last_video: false,
        })
    } else {
        None
    };
    let mut rendered = Judge::default();
    let mut candidate = Judge::default();
    let mut coverage = Coverage::default();
    let mut clear = None;
    let mut started = false;
    let video = mode != Mode::State;
    let output = if video { Output::Full } else { Output::State };
    let mut digest = Sha256::new();
    let mut last = 0;
    for picture in 1..=STARTUP_PICTURES + pads.len() + 1200 {
        let row = picture.saturating_sub(STARTUP_PICTURES);
        let label = |e| format!("picture {picture}, input row {row}: {e}");
        let pad = row
            .checked_sub(1)
            .and_then(|i| pads.get(i))
            .copied()
            .unwrap_or(0);
        let before = *fast.ram();
        let f = fast.advance([pad, 0], output).map_err(label)?;
        if let Some(w) = &mut witness {
            w.check([pad, 0], row, &f).map_err(label)?;
        }
        if video {
            digest.update(f.colors);
            digest.update(f.emphasis);
        } else if !f.colors.is_empty() || !f.emphasis.is_empty() {
            return Err(label(
                "state-only output unexpectedly contained pixels".to_string(),
            ));
        }
        if row == 0 {
            continue;
        }
        last = row;
        if started && clear.is_none() {
            coverage.check(&before, pad, f.ram).map_err(label)?;
        }
        started |= pad == 8;
        if clear.is_none() {
            let projected = candidate.step(row, pad, f.ram, None).map_err(label)?;
            if video {
                let visible = rendered
                    .step(row, pad, f.ram, Some(f.colors))
                    .map_err(label)?;
                if projected != visible {
                    return Err(label(format!(
                        "provisional clear {projected:?}, visible {visible:?}"
                    )));
                }
            }
            clear = projected;
        }
        if clear.is_some() && row >= pads.len() {
            break;
        }
    }
    coverage.report();
    let clear = clear.ok_or("no first clear confirmed before the end of the neutral tail")?;
    println!("P1 SHA-256 {}", hex::encode(Sha256::digest(pads)));
    println!("{} pictures, {} rows", last + STARTUP_PICTURES, last);
    if video {
        println!(
            "Palette and emphasis SHA-256 {}",
            hex::encode(digest.finalize())
        );
    }
    if let Some(w) = witness {
        println!(
            "Scalar and event-driven match, {} returns to video",
            w.resumes
        );
    }
    let verdict = if video { "Visible" } else { "Provisional RAM" };
    println!(
        "{verdict} clear: start {}, finish {}, rescue {}, elapsed {} frames",
        clear.start,
        clear.finish,
        clear.rescue,
        clear.finish - clear.start
    );
    Ok(())
}

// Keep this path independent of the CPU and video engines. Only immutable,
// previously audited pad/RAM pairs can contribute to the reported counts.
fn trace(pads_path: &Path, ram_path: &Path) -> Result<(), String> {
    use std::{fs::File, io::Read};
    let read = |path: &Path, limit: usize| -> Result<Vec<u8>, String> {
        let mut bytes = Vec::new();
        File::open(path)
            .and_then(|file| file.take(limit as u64 + 1).read_to_end(&mut bytes))
            .map_err(|e| e.to_string())?;
        if bytes.len() > limit {
            return Err("trace exceeds input size limit".into());
        }
        Ok(bytes)
    };
    let pads = read(pads_path, lemurs_nes_movie::MAX_FRAMES)?;
    let (_, pads) = lemurs_nes_kungfu_search::decode("pads", &pads)?;
    let digest = hex::encode(Sha256::digest(&pads));
    let entries: serde_json::Map<String, serde_json::Value> =
        serde_json::from_str(include_str!("../../../../splits.json")).map_err(|e| e.to_string())?;
    let record = entries
        .values()
        .find(|r| r["padsSha256"] == digest)
        .ok_or("unknown P1 digest in splits.json")?;
    let expected_len = pads.len() * 2048;
    let bytes = read(ram_path, expected_len)?;
    if bytes.len() != expected_len || record["ramSha256"] != hex::encode(Sha256::digest(&bytes)) {
        return Err("expected the pinned post-frame RAM for this P1 stream".into());
    }
    let mut coverage = Coverage::default();
    let mut candidate = Judge::default();
    let mut prev = None;
    for (i, (pad, ram)) in pads
        .into_iter()
        .zip(bytes.as_chunks::<2048>().0)
        .enumerate()
    {
        let row = i + 1;
        if let Some(before) = prev {
            coverage
                .check(before, pad, ram)
                .map_err(|e| format!("input row {row}: {e}"))?;
        }
        if pad == 8 || prev.is_some() {
            prev = Some(ram);
        }
        if let Some(clear) = candidate.step(row, pad, ram, None)? {
            if record["ready"][0] != clear.start
                || record["finish"] != clear.finish
                || record["rescue"] != clear.rescue
            {
                return Err(format!("RAM events disagree with splits.json: {clear:?}"));
            }
            coverage.report();
            println!("Pinned P1 SHA-256 {digest}");
            println!(
                "Provisional RAM clear: start {}, finish {}, rescue {}, elapsed {} frames",
                clear.start,
                clear.finish,
                clear.rescue,
                clear.finish - clear.start
            );
            return Ok(());
        }
    }
    Err("no first clear on the pinned trace".into())
}

fn main() -> Result<(), String> {
    let args: Vec<_> = env::args().skip(1).collect();
    let usage = "usage: frame-check IMAGE MOVIE (--verify | --video | --state) or frame-check --trace PADS RAM";
    let [image, movie, mode] = args.as_slice() else {
        return Err(usage.into());
    };
    if image == "--trace" {
        return trace(Path::new(movie), Path::new(mode));
    }
    let mode = match mode.as_str() {
        "--verify" => Mode::Verify,
        "--video" => Mode::Video,
        "--state" => Mode::State,
        _ => return Err(usage.into()),
    };
    let (rom, pads) = load(Path::new(image), Path::new(movie))?;
    run(&rom, &pads, mode)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn first_pixel_mismatch_reports_native_location() {
        let a = [0; 512];
        let mut b = a;
        b[257] = 2;
        assert_eq!(
            compare_plane("palette", &a, &b).unwrap_err(),
            "palette x=1 y=1: expected 0, saw 2"
        );
    }

    #[test]
    fn wrong_stair_fraction_fails_even_when_position_matches() {
        let mut before = [0; 2048];
        before[0x50] = 1;
        before[0x51] = 2;
        before[0x67] = 2;
        before[0xd4] = 81;
        before[0x12] = 64;
        before[0x64] = 111;
        before[0x49e] = 224;
        before[0x4a6] = 48;
        before[0x390] = 1;
        let mut after = before;
        lemurs_nes_kungfu_search::frame::project(&before, 64, |_, addr, byte| after[addr] = byte);
        assert_eq!(after[0xd4], 80);
        assert_eq!(after[0x51], 3);
        Coverage::default().check(&before, 64, &after).unwrap();
        after[0x49e] = 1;
        let err = Coverage::default().check(&before, 64, &after).unwrap_err();
        assert!(err.contains("Walk $049E: expected 0, saw 1"), "{err}");
    }
}
