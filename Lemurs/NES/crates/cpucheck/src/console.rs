//! Boot the same bytes twice and compare live instruction boundaries.
use crate::{State, nrom::Nrom256};
use anyhow::{Context, Result, bail, ensure};
use clap::{Args, ValueEnum};
use lemurs_nes_tetanes::Nes;
use sha2::{Digest, Sha256};
use std::{
    fmt,
    io::{BufRead, BufReader, Write},
    path::{Path, PathBuf},
    process::{Command, Stdio},
};

#[derive(Args)]
pub struct Options {
    /// Local NTSC iNES image. Omit to run the built-in PPU latch probe.
    image: Option<PathBuf>,
    /// Maximum opcodes after reset.
    #[arg(long, default_value_t = 10_000, value_parser = clap::value_parser!(u32).range(1..=1_000_000))]
    steps: u32,
    /// Repeat to select fields. Always check CPU cycles and interrupt entry.
    #[arg(long = "field", value_enum, default_values = ["pc", "s", "a", "x", "y", "flags", "ppu"])]
    fields: Vec<Field>,
    /// Continue to the next matching boundary. A difference still fails the check.
    #[arg(long)]
    until_rejoin: bool,
    /// Leave the TetaNES master clock and initial frame parity unchanged.
    #[arg(long)]
    stock_phase: bool,
}

#[derive(Clone, Copy, Debug, ValueEnum)]
enum Field {
    Pc,
    #[value(alias = "sp")]
    S,
    A,
    X,
    Y,
    /// The six live flags (P & $CF).
    Flags,
    /// The entire status byte as displayed by each emulator.
    RawP,
    /// PPU scanline and dot.
    Ppu,
    /// PPU I/O data latch.
    Latch,
    /// Only the low five PPU latch bits returned by reads of $2002.
    LatchLow,
}

struct Boundary {
    cpu: State,
    cycles: u32,
    line: u16,
    dot: u16,
    latch: u8,
    entry: bool,
}

impl Boundary {
    fn decode(row: &str, step: u32) -> Result<Self> {
        // Require the two fixed-length JSON arrays from Instructions.emit.
        // Struct deserialization would also accept objects and ignore extra fields.
        type Registers = (u16, u8, u8, u8, u8, u8);
        type Row = (Registers, u32, u16, u16, u8, bool);
        let ((pc, s, a, x, y, p), cycles, line, dot, latch, entry) =
            serde_json::from_str::<Row>(row)
                .with_context(|| format!("invalid Lean boundary {step}"))?;
        ensure!(
            line < 262 && dot < 341,
            "invalid NTSC position {line}:{dot} at Lean boundary {step}"
        );
        if step == 0 {
            ensure!(
                (cycles, line, dot, entry) == (7, 0, 21, false),
                "expected Lean reset at cycle 7, PPU 0:21 without entry, got cycle {cycles}, PPU {line}:{dot}, entry={entry}"
            );
        }
        Ok(Self {
            cpu: State { pc, s, a, x, y, p },
            cycles,
            line,
            dot,
            latch,
            entry,
        })
    }

    fn read(nes: &Nes, entry: bool) -> Self {
        let r = nes.frame_end();
        Self {
            cpu: State {
                pc: r.pc,
                s: r.sp,
                a: r.a,
                x: r.x,
                y: r.y,
                p: r.p,
            },
            cycles: r.cycles,
            line: r.scanline,
            dot: r.dot,
            latch: nes.ppu_latch(),
            entry,
        }
    }

    fn value(&self, field: Field) -> u32 {
        match field {
            Field::Pc => self.cpu.pc.into(),
            Field::S => self.cpu.s.into(),
            Field::A => self.cpu.a.into(),
            Field::X => self.cpu.x.into(),
            Field::Y => self.cpu.y.into(),
            Field::Flags => (self.cpu.p & 0xcf).into(),
            Field::RawP => self.cpu.p.into(),
            Field::Ppu => (u32::from(self.line) << 16) | u32::from(self.dot),
            Field::Latch => self.latch.into(),
            Field::LatchLow => (self.latch & 0x1f).into(),
        }
    }
}

impl fmt::Display for Boundary {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        let State { pc, s, a, x, y, p } = self.cpu;
        write!(
            f,
            "cycle={} PPU={}:{} PC=${pc:04X} S=${s:02X} A=${a:02X} X=${x:02X} Y=${y:02X} P=${p:02X} flags=${:02X} latch=${:02X} entry={}",
            self.cycles,
            self.line,
            self.dot,
            p & 0xcf,
            self.latch,
            self.entry
        )
    }
}

impl Options {
    pub fn run(&self, oracle: &Path) -> Result<()> {
        let rom = if let Some(image) = &self.image {
            std::fs::read(image).context("read iNES image")?
        } else {
            Nrom256::latch_probe(0x10)
                .map_err(anyhow::Error::msg)?
                .into_image()
        };
        let mut nes = if self.stock_phase {
            Nes::new(&rom)
        } else {
            Nes::new_aligned(&rom)
        }
        .context("TetaNES load")?;
        println!(
            "sha256={} NTSC reset pads=0,0 TetaNES=1.0.0 phase={} steps={} fields={:?} + cycles,entry",
            hex::encode(Sha256::digest(&rom)),
            if self.stock_phase { "stock" } else { "aligned" },
            self.steps,
            self.fields
        );
        let mut child = Command::new(oracle)
            .arg(self.steps.to_string())
            .stdin(Stdio::piped())
            .stdout(Stdio::piped())
            .spawn()
            .context("start Lean (lake build nes-instructions)")?;
        let result: Result<(u32, u32)> = (|| {
            child.stdin.take().context("Lean stdin")?.write_all(&rom)?;
            let mut rows = BufReader::new(child.stdout.take().context("Lean stdout")?);
            let counts = self.compare(&mut nes, &mut rows)?;
            ensure!(rows.fill_buf()?.is_empty(), "unexpected extra Lean rows");
            Ok(counts)
        })();
        if result.is_err() {
            // The reader may have stopped at the first mismatch. Reap the producer
            // without waiting for it to finish the rest of a long trace.
            let _ = child.kill();
        }
        let status = child.wait()?;
        let (entries, cycles) = result?;
        ensure!(status.success(), "Lean failed ({status})");
        println!(
            "matched {} instructions, interrupt entries={entries}, {cycles} CPU cycles since reset",
            self.steps
        );
        Ok(())
    }

    fn compare(&self, nes: &mut Nes, rows: &mut impl BufRead) -> Result<(u32, u32)> {
        let mut line = String::new();
        let mut read = |step: u32| -> Result<Boundary> {
            line.clear();
            ensure!(
                rows.read_line(&mut line)? != 0,
                "missing Lean boundary {step}"
            );
            Boundary::decode(&line, step)
        };
        let mut lean = read(0)?;
        let mut teta = Boundary::read(nes, false);
        println!("reset Lean    {lean}\nreset TetaNES {teta}");
        // The TetaNES adjustment takes effect on the next CPU access.
        // Require the known reset positions before comparing dots directly.
        ensure!(
            lean.cycles == teta.cycles
                && (teta.line, teta.dot) == (0, 20)
                && self
                    .fields
                    .iter()
                    .all(|&f| matches!(f, Field::Ppu) || lean.value(f) == teta.value(f)),
            "reset state differs"
        );
        let mut first = None;
        let mut entries = 0;
        for step in 1..=self.steps {
            let pc = teta.cpu.pc;
            let load = (nes.peek(pc) == 0xad).then(|| {
                u16::from_le_bytes([nes.peek(pc.wrapping_add(1)), nes.peek(pc.wrapping_add(2))])
            });
            let next = read(step)?;
            let entry = nes
                .step_instruction()
                .with_context(|| format!("TetaNES step {step} at ${pc:04X}"))?;
            let reference = Boundary::read(nes, entry);
            entries += u32::from(entry);
            let aligned = next.cycles == reference.cycles && next.entry == reference.entry;
            let differs = |field: &Field| next.value(*field) != reference.value(*field);
            let equal = aligned && !self.fields.iter().any(differs);
            let event = match (first, equal) {
                (None, false) => Some("first difference"),
                (Some(_), true) => Some("rejoin"),
                (Some(_), false) if !aligned => Some("lost alignment"),
                _ => None,
            };
            if let Some(event) = event {
                let fields: Vec<_> = self.fields.iter().filter(|f| differs(f)).collect();
                println!("{event} step={step} fields={fields:?}");
                println!("before Lean    {lean}\nbefore TetaNES {teta}");
                if let Some(port @ 0x2000..=0x3fff) = load {
                    println!(
                        "TetaNES peek: LDA ${port:04X} (PPU port ${:04X})",
                        0x2000 | (port & 7)
                    );
                }
                println!("after  Lean    {next}\nafter  TetaNES {reference}");
                ensure!(
                    aligned,
                    "CPU clock or interrupt entry differs at step {step}"
                );
                if let Some(start) = first {
                    bail!("selected fields differed at step {start} and rejoined at step {step}");
                }
                ensure!(self.until_rejoin, "selected fields differ at step {step}");
                first = Some(step);
            }
            lean = next;
            teta = reference;
        }
        if let Some(start) = first {
            bail!(
                "difference at step {start}, no rejoin through step {}",
                self.steps
            );
        }
        Ok((entries, lean.cycles))
    }
}

#[cfg(test)]
mod tests {
    use super::Boundary;

    #[test]
    fn lean_rows_require_the_exact_shape_and_ntsc_position() {
        let reset = "[[32768,253,0,0,0,36],7,0,21,0,false]";
        assert!(Boundary::decode(reset, 0).is_ok());
        assert!(Boundary::decode(&reset.replace(",21,", ",20,"), 0).is_err());
        assert!(Boundary::decode(&reset.replace(",7,", ",8,"), 0).is_err());
        assert!(Boundary::decode(&reset.replace("false", "true"), 0).is_err());
        let row = "[[32770,253,16,0,0,36],9,261,340,0,false]";
        assert!(Boundary::decode(row, 1).is_ok());
        assert!(Boundary::decode(&row.replace(",261,", ",262,"), 1).is_err());
        assert!(Boundary::decode(&row.replace(",340,", ",341,"), 1).is_err());
        assert!(Boundary::decode(&row.replace("false]", "false,true]"), 1).is_err());
        let extra = r#"{"cpu":[32770,253,16,0,0,36],"cycles":9,"line":0,"dot":27,"latch":0,"entry":false,"jammed":true}"#;
        assert!(Boundary::decode(extra, 1).is_err());
    }
}
