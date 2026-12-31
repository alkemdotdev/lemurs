//! Keep cartridge bytes and the Lean console's frame buffers inside a private pipe.
use clap::Args;
use lemurs_nes_movie::{Movie, Region};
use lemurs_workspace::Workspace;
use serde_json::{Value, json};
use sha2::{Digest, Sha256};
use std::fs::File;
use std::io::{BufRead, BufReader, Read, Write};
use std::path::{Path, PathBuf};
use std::process::{Command, Stdio};
use tempfile::NamedTempFile;

const CLOCK: &str = "nes/ntsc/power-on/240:0/instruction-end/v1";
const PIXELS: usize = 256 * 240;
type Result<T> = std::result::Result<T, Box<dyn std::error::Error>>;

#[derive(Args)]
pub struct Playback {
    /// Recording accepted by the NES movie reader.
    recording: PathBuf,
    /// Local NES image. The summary identifies the exact bytes executed.
    #[arg(long)]
    rom: PathBuf,
    /// Create a new frame trace for lemurs compare. Keep it private.
    #[arg(long)]
    trace: Option<PathBuf>,
    /// Substitute a neutral standard pad for each disconnected port.
    #[arg(long)]
    neutral_unplugged: bool,
}

fn inputs(movie: &Movie, neutral_unplugged: bool) -> Result<Vec<[u8; 3]>> {
    movie.validate()?;
    if movie.region != Region::Ntsc {
        return Err("the Lean console requires an NTSC recording".into());
    }
    if movie.ports != [true, true] && !neutral_unplugged {
        return Err("the console has two standard pads. Use --neutral-unplugged to substitute a neutral pad for a disconnected port".into());
    }
    let mut rows = Vec::with_capacity(movie.frames.len());
    for (index, frame) in movie.frames.iter().enumerate() {
        if frame.commands > 2 {
            return Err(format!("input index {index}: simultaneous reset and power").into());
        }
        rows.push([frame.commands, frame.pads[0], frame.pads[1]]);
    }
    Ok(rows)
}

fn sha(bytes: &[u8]) -> String {
    hex::encode(Sha256::digest(bytes))
}

struct Timing {
    pc: u16,
    cycles: u64,
    scanline: u16,
    dot: u16,
}

fn timing(line: &str, number: usize) -> Option<Timing> {
    let mut parts = line.strip_suffix('\n')?.split(' ');
    if parts.next()?.parse::<usize>().ok()? != number {
        return None;
    }
    let row = Timing {
        pc: u16::from_str_radix(parts.next()?, 16).ok()?,
        cycles: parts.next()?.parse().ok()?,
        scanline: parts.next()?.parse().ok()?,
        dot: parts.next()?.parse().ok()?,
    };
    (parts.next().is_none() && (240..262).contains(&row.scanline) && row.dot <= 340).then_some(row)
}

/// Write digests to a private temporary file as each frame completes.
fn observe(
    mut reader: impl BufRead,
    rows: &[[u8; 3]],
    mut trace: Option<&mut NamedTempFile>,
) -> Result<Value> {
    if let Some(out) = &mut trace {
        write!(
            out,
            r#"{{"version":1,"level":"frame","clock":"{CLOCK}","rows":["#
        )?;
    }
    let mut ram = Sha256::new();
    let mut pixels = Sha256::new();
    let mut emphasis = Sha256::new();
    let mut clocks = Sha256::new();
    let mut prefix = Sha256::new();
    let mut cycles = 0;
    let mut prior_cycles = 0;
    let mut resets = 0;
    let mut powers = 0;
    let mut data = vec![0; 2048 + 2 * PIXELS];
    for (index, frame) in rows.iter().enumerate() {
        let number = index + 1;
        let mut line = String::new();
        reader.read_line(&mut line)?;
        let clock = timing(&line, number)
            .ok_or_else(|| format!("frame {number}: missing or invalid frame boundary"))?;
        match frame[0] {
            1 => resets += 1,
            2 => {
                powers += 1;
                prior_cycles += cycles;
                cycles = 0;
            }
            _ => {}
        }
        if clock.cycles <= cycles {
            return Err(format!("frame {number}: CPU clock did not advance").into());
        }
        cycles = clock.cycles;
        reader
            .read_exact(&mut data)
            .map_err(|_| format!("frame {number}: incomplete RAM or video"))?;
        let (work, video) = data.split_at(2048);
        let (colors, mask) = video.split_at(PIXELS);
        clocks.update(line);
        ram.update(work);
        pixels.update(colors);
        emphasis.update(mask);
        if let Some(out) = &mut trace {
            prefix.update(frame);
            if index > 0 {
                out.write_all(b",")?;
            }
            let row = json!({
                "input": hex::encode(prefix.clone().finalize()),
                "fields": {
                    "pc": clock.pc, "scanline": clock.scanline, "dot": clock.dot,
                    "machine_cycles": cycles, "elapsed_cycles": prior_cycles + cycles,
                    "ram_sha256": sha(work), "pixels_sha256": sha(colors),
                    "emphasis_sha256": sha(mask)
                }
            });
            out.write_all(&serde_json::to_vec(&row)?)?;
        }
    }
    if !reader.fill_buf()?.is_empty() {
        return Err("unexpected data after the last frame".into());
    }
    if let Some(out) = trace {
        out.write_all(b"]}\n")?;
    }
    Ok(json!({
        "clock": CLOCK, "frames": rows.len(), "elapsed_cycles": prior_cycles + cycles,
        "machine_cycles": cycles, "reset_commands": resets, "power_commands": powers,
        "input_sha256": sha(rows.as_flattened()), "timing_sha256": hex::encode(clocks.finalize()),
        "ram_sha256": hex::encode(ram.finalize()), "pixels_sha256": hex::encode(pixels.finalize()),
        "emphasis_sha256": hex::encode(emphasis.finalize())
    }))
}

impl Playback {
    pub fn run(self) -> Result<()> {
        let movie = lemurs_nes_movie::read(&self.recording)
            .map_err(|error| format!("movie (zero-based indices): {error}"))?;
        let rows = inputs(&movie, self.neutral_unplugged)?;
        if !self.rom.is_file() {
            return Err("expected a regular local cartridge file".into());
        }
        // The largest supported CHR chip is 2 MiB, the largest PRG chip 512 KiB.
        let mut rom = Vec::new();
        File::open(self.rom)?
            .take(3 * 1024 * 1024 + 1)
            .read_to_end(&mut rom)?;
        if rom.len() > 3 * 1024 * 1024 {
            return Err("cartridge exceeds supported board sizes".into());
        }
        let mut trace = self
            .trace
            .as_ref()
            .map(|path| NamedTempFile::new_in(path.parent().unwrap_or(Path::new("."))))
            .transpose()?;
        let mut summary = replay(&rom, &rows, trace.as_mut())?;
        summary["rom_sha256"] = sha(&rom).into();
        summary["recorded_ports"] = movie.ports.into();
        summary["effective_ports"] = [true, true].into();
        if let (Some(path), Some(trace)) = (self.trace, trace) {
            trace.persist_noclobber(path).map_err(|error| error.error)?;
        }
        println!("{}", serde_json::to_string_pretty(&summary)?);
        Ok(())
    }
}

fn replay(rom: &[u8], rows: &[[u8; 3]], trace: Option<&mut NamedTempFile>) -> Result<Value> {
    let workspace = Workspace::find(&std::env::current_dir()?)?;
    if !Command::new("lake")
        .current_dir(workspace.root())
        .args(["build", "nes-playback"])
        .stdout(Stdio::null())
        .status()?
        .success()
    {
        return Err("failed to build the Lean console. Run lake build nes-playback".into());
    }
    let mut child = Command::new(workspace.root().join(".lake/build/bin/nes-playback"))
        .arg("--pipe-v1")
        .arg(rom.len().to_string())
        .arg(rows.len().to_string())
        .stdin(Stdio::piped())
        .stdout(Stdio::piped())
        .spawn()?;
    // Lean reads the complete request before writing any output. Close the
    // pipes and reap the child on short writes and malformed replies too.
    let result = (|| {
        let mut input = child.stdin.take().unwrap();
        input.write_all(rom)?;
        input.write_all(rows.as_flattened())?;
        drop(input);
        observe(BufReader::new(child.stdout.take().unwrap()), rows, trace)
    })();
    if !child.wait()?.success() {
        return Err("Lean playback failed".into());
    }
    result
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn reject_incomplete_out_of_order_or_surplus_observations() {
        let mut row = b"1 800a 27280 240 0\n".to_vec();
        row.resize(row.len() + 2048 + PIXELS * 2, 0);
        let read = |data: &[u8]| observe(data, &[[0, 0, 0]], None);
        assert!(read(&row).is_ok());
        assert!(read(&row[..row.len() - 1]).is_err());
        row[0] = b'2';
        assert!(read(&row).is_err());
        row[0] = b'1';
        row.push(0);
        assert!(read(&row).is_err());
    }
}
