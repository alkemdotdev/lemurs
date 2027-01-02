//! The Lean console as a third engine. See Lemurs/NES/Accelerator/Reference.lean
//! for the other end of the pipe.
use super::{
    case::{Script, Step, board::Loader},
    engines::{self, Mismatch},
};
use lemurs_nes_accelerator::{Changes, Frame, Mmc3Chip, Output, Startup};
use std::{
    io::{self, BufReader, Read, Write},
    path::Path,
    process::{Child, ChildStdin, ChildStdout, Command, Stdio},
};

pub struct Lean {
    child: Child,
    input: ChildStdin,
    output: BufReader<ChildStdout>,
}

/// One reply. Each list keeps the order that the worker writes.
#[derive(Default)]
struct Picture {
    header: [u8; 19],
    ram: Vec<u8>,
    cartridge_ram: Vec<u8>,
    view: Vec<u8>,
    colors: Vec<u8>,
    emphasis: Vec<u8>,
    pcm: Vec<u8>,
    error: Vec<u8>,
}

impl Lean {
    /// Build the worker once, before any thread starts it.
    pub fn build() -> io::Result<()> {
        let status = Command::new("lake")
            .args(["build", "--quiet", "nes-reference"])
            .current_dir(root())
            .status()?;
        if status.success() {
            Ok(())
        } else {
            Err(io::Error::other("lake could not build nes-reference"))
        }
    }

    pub fn start() -> io::Result<Self> {
        let mut worker = Command::new(root().join(".lake/build/bin/nes-reference"));
        // Both sides have to draw the same boards that nobody built.
        if let Some(boards) = option_env!("LEMURS_SYNTHETIC") {
            worker.env("LEMURS_SYNTHETIC", boards);
        }
        let mut child = worker
            .stdin(Stdio::piped())
            .stdout(Stdio::piped())
            .spawn()?;
        let input = child.stdin.take().expect("a piped input");
        let output = BufReader::new(child.stdout.take().expect("a piped output"));
        Ok(Self {
            child,
            input,
            output,
        })
    }

    fn boot(&mut self, case: &Script) -> io::Result<()> {
        let chip = match case.loader {
            Loader::Chip(Mmc3Chip::SharpBC) => 1,
            Loader::Chip(Mmc3Chip::SharpA) => 2,
            Loader::Chip(Mmc3Chip::NecBC) => 3,
            Loader::Chip(Mmc3Chip::NecA) => 4,
            Loader::Chip(Mmc3Chip::McAcc) => 5,
            Loader::Chip(Mmc3Chip::Mmc6) => unreachable!("only a header selects MMC6"),
            _ => 0,
        };
        let pad2 = u8::from(case.loader != Loader::OnePad);
        let startup = match case.power.startup {
            None => 0,
            Some(Startup::Nes001) => 2,
            Some(Startup::Famicom) => 4,
            Some(Startup::Clone) => 6,
        };
        let phase = case
            .power
            .phase
            .map_or(0, |phase| 1 + phase.dot + 3 * u8::from(phase.get_first));
        let sound = u8::from(case.loader == Loader::Sound);
        self.input
            .write_all(&[1, chip, pad2 | startup | phase << 3, sound])?;
        self.input
            .write_all(&(case.rom.len() as u32).to_le_bytes())?;
        self.input.write_all(&case.rom)
    }

    fn picture(&mut self, step: &Step, reset: bool) -> io::Result<Picture> {
        let (first, end) = match step.output {
            Output::Full | Output::Changes => (0, 240),
            Output::State => (0, 0),
            Output::Rows { first, end } => (first, end),
        };
        let [one, two] = step.pads;
        let tag = if reset { 2 } else { 3 };
        let request = [tag, first as u8, end as u8, one, two];
        self.input.write_all(&request)?;
        self.input.flush()?;
        let mut picture = Picture::default();
        self.output.read_exact(&mut picture.header)?;
        for field in [
            &mut picture.ram,
            &mut picture.cartridge_ram,
            &mut picture.view,
            &mut picture.colors,
            &mut picture.emphasis,
            &mut picture.pcm,
            &mut picture.error,
        ] {
            let mut size = [0; 4];
            self.output.read_exact(&mut size)?;
            field.resize(u32::from_le_bytes(size) as usize, 0);
            self.output.read_exact(field)?;
        }
        Ok(picture)
    }

    /// Compare the scalar engine with Lean on every picture.
    pub fn compare(&mut self, case: &Script) -> io::Result<Option<Mismatch>> {
        self.boot(case)?;
        let mut scalar = case.load(false).map_err(io::Error::other)?;
        let names = ["Lean", "scalar"];
        let mut stuck = false;
        for (picture, step) in case.steps.iter().enumerate() {
            let reset = step.reset || stuck;
            if reset {
                scalar.soft_reset();
            }
            let expected = self.picture(step, reset)?;
            let actual = scalar.advance(step.pads, step.output);
            let error = String::from_utf8_lossy(&expected.error).into_owned();
            stuck = !error.is_empty();
            let detail = match actual {
                Ok(frame) if !stuck => expected.difference(&frame, case.loader == Loader::Sound),
                Err(found) if stuck && expected.same_error(&error, &found) => None,
                Ok(frame) => Some(format!(
                    "result: Lean {error}, scalar cycle {}",
                    frame.cycles
                )),
                Err(found) => Some(format!("result: Lean {error:?}, scalar {found}")),
            };
            let detail = detail
                .or_else(|| {
                    let ram = scalar.cartridge_ram();
                    engines::bytes("cartridge RAM", &expected.cartridge_ram, ram, names)
                })
                .or_else(|| {
                    let view = engines::view(&scalar);
                    engines::bytes("cartridge view", &expected.view, &view, names)
                });
            if let Some(detail) = detail {
                return Ok(Some(Mismatch { picture, detail }));
            }
        }
        Ok(None)
    }
}

impl Drop for Lean {
    fn drop(&mut self) {
        let _ = self.input.write_all(&[0]).and_then(|()| self.input.flush());
        let _ = self.child.wait();
    }
}

impl Picture {
    fn word(&self, at: usize) -> u16 {
        u16::from_le_bytes([self.header[at], self.header[at + 1]])
    }

    fn difference(&self, scalar: &Frame, sound: bool) -> Option<String> {
        let samples = self.pcm.as_chunks::<2>().0;
        let samples: Vec<_> = samples.iter().map(|&b| i16::from_le_bytes(b)).collect();
        let lean = Frame {
            cycles: u64::from_le_bytes(*self.header.first_chunk().unwrap()),
            scanline: self.word(8),
            dot: self.word(10),
            pc: self.word(12),
            registers: *self.header.last_chunk().unwrap(),
            ram: self.ram.as_slice().try_into().expect("2 KiB of RAM"),
            colors: &self.colors,
            emphasis: &self.emphasis,
            changes: Changes::default(),
            audio: if sound { &samples } else { &[] },
            tint: None,
        };
        engines::difference(&lean, scalar, ["Lean", "scalar"])
    }

    /// Lean names the cycle of a jam and Rust the address. Compare the address
    /// here. The next picture compares the cycles.
    fn same_error(&self, lean: &str, scalar: &str) -> bool {
        let at = format!("at ${:04x}", self.word(12).wrapping_sub(1));
        lean.starts_with("CPU jam") && scalar.starts_with("CPU jam") && scalar.ends_with(&at)
    }
}

fn root() -> &'static Path {
    Path::new(concat!(env!("CARGO_MANIFEST_DIR"), "/../../../.."))
}
