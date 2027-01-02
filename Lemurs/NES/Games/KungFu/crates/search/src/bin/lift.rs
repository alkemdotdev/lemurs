//! Generate private C11 from mapped US program instructions. No cartridge
//! data arrays are emitted. Point the bus at the original pinned image.
//! Run at the repository root: lift IMAGE JOB [--map PATH] [--check].
#![forbid(unsafe_code)]
#[path = "lift/check.rs"]
mod check;
#[path = "lift/emit.rs"]
mod emit;
#[path = "disassemble/opcode.rs"]
mod opcode;
#[path = "disassemble/output.rs"]
mod output;

use lemurs_nes_cartridge::Cartridge;
use opcode::Mode;
use serde_json::Value;
use std::{
    collections::{BTreeMap, BTreeSet},
    env, fs,
    io::Write,
    path::Path,
};

type Result<T> = std::result::Result<T, Box<dyn std::error::Error>>;
const BASE: usize = 0x8000;
const MAP: &str = "Lemurs/NES/Games/KungFu/Decomp/Map.json";

#[derive(Clone, Copy, Debug)]
struct Instruction {
    pc: u16,
    op: &'static str,
    mode: Mode,
    operand: u16,
}

impl Instruction {
    fn decode(pc: u16, bytes: &[u8]) -> Result<Self> {
        let (op, mode) = opcode::decode(bytes[0])
            .ok_or_else(|| format!("unsupported instruction at ${pc:04X}"))?;
        let operand = match bytes.get(1..mode.width()) {
            Some([]) => 0,
            Some([lo]) => u16::from(*lo),
            Some([lo, hi]) => u16::from_le_bytes([*lo, *hi]),
            _ => return Err(format!("code range ends inside instruction at ${pc:04X}").into()),
        };
        Ok(Self {
            pc,
            op,
            mode,
            operand,
        })
    }

    fn next(self) -> u16 {
        self.pc.wrapping_add(self.mode.width() as u16)
    }

    fn target(self) -> Option<u16> {
        match self.mode {
            Mode::Rel => Some(self.next().wrapping_add_signed(self.operand as i8 as i16)),
            Mode::Abs if matches!(self.op, "JMP" | "JSR") => Some(self.operand),
            _ => None,
        }
    }

    fn ends_block(self) -> bool {
        self.mode == Mode::Rel || matches!(self.op, "JMP" | "JSR" | "BRK" | "RTS" | "RTI")
    }

    fn falls_through(self) -> bool {
        !matches!(self.op, "JMP" | "JSR" | "BRK" | "RTS" | "RTI")
    }
}

#[derive(Default)]
struct Program {
    blocks: Vec<Vec<Instruction>>,
    names: BTreeMap<u16, String>,
}

fn number(value: &Value, key: &str) -> Result<usize> {
    Ok(usize::try_from(value[key].as_u64().ok_or_else(|| {
        format!("expected unsigned map field {key}")
    })?)?)
}

impl Program {
    fn label(&mut self, pc: u16, item: &Value) {
        if let Some(name) = item["name"].as_str() {
            // A map can supply a human label but never executable C.
            let safe = name.replace(|c: char| !c.is_ascii_alphanumeric(), "_");
            self.names.insert(pc, format!("kf_{safe}_{pc:04X}"));
        }
    }

    fn parse(prg: &[u8], map: &Value) -> Result<Self> {
        let mut program = Program::default();
        let mut starts = BTreeSet::new();
        let mut code = Vec::new();
        let mut cursor = BASE;
        for item in map["ranges"].as_array().ok_or("missing map ranges")? {
            let lo = number(item, "start")?;
            let hi = number(item, "end")?;
            if lo != cursor || hi <= lo || hi > 0x10000 {
                return Err(format!(
                    "expected nonempty range at ${cursor:04X}, got ${lo:04X}..${hi:04X}"
                )
                .into());
            }
            cursor = hi;
            program.label(lo as u16, item);
            let bytes = &prg[lo - BASE..hi - BASE];
            match item["kind"].as_str() {
                Some("code") => {
                    starts.insert(lo as u16);
                    let mut pc = lo;
                    while pc < hi {
                        let ins = Instruction::decode(pc as u16, &bytes[pc - lo..])?;
                        if let Some(target) = ins.target() {
                            starts.insert(target);
                        }
                        pc += ins.mode.width();
                        code.push(ins);
                    }
                }
                Some(kind @ ("pointers" | "split")) => {
                    if !bytes.len().is_multiple_of(2) {
                        return Err(format!("odd pointer table at ${lo:04X}").into());
                    }
                    let half = bytes.len() / 2;
                    for i in 0..half {
                        let (a, b) = if kind == "split" {
                            (i, i + half)
                        } else {
                            (i * 2, i * 2 + 1)
                        };
                        starts.insert(u16::from_le_bytes([bytes[a], bytes[b]]));
                    }
                }
                Some("data" | "padding" | "audio" | "unknown") => {}
                _ => return Err(format!("unknown range type at ${lo:04X}").into()),
            }
        }
        if cursor != 0x10000 || code.is_empty() {
            return Err("expected a complete 32 KiB PRG map containing code".into());
        }
        if let Some(labels) = map.get("labels") {
            for item in labels.as_array().ok_or("expected labels array")? {
                program.label(u16::try_from(number(item, "address")?)?, item);
            }
        }
        starts.extend(program.names.keys().copied());
        let mut block = Vec::new();
        for ins in code {
            if !block.is_empty() && starts.contains(&ins.pc) {
                program.blocks.push(std::mem::take(&mut block));
            }
            block.push(ins);
            if ins.ends_block() {
                program.blocks.push(std::mem::take(&mut block));
            }
        }
        if !block.is_empty() {
            program.blocks.push(block);
        }
        Ok(program)
    }

    fn report(&self) {
        let entries: BTreeSet<_> = self.blocks.iter().map(|b| b[0].pc).collect();
        let mut unresolved = Vec::new();
        let mut indirect = 0;
        for block in &self.blocks {
            let last = *block.last().unwrap();
            indirect += usize::from(last.mode == Mode::Ind);
            for dest in [last.target(), last.falls_through().then(|| last.next())]
                .into_iter()
                .flatten()
            {
                if !entries.contains(&dest) {
                    unresolved.push((last.pc, dest));
                }
            }
        }
        let instructions: usize = self.blocks.iter().map(Vec::len).sum();
        println!(
            "{instructions} instructions in {} blocks, {indirect} indirect jumps, {} unresolved direct or fallthrough edges",
            self.blocks.len(),
            unresolved.len()
        );
        for (from, to) in unresolved {
            println!("unmapped edge ${from:04X} -> ${to:04X}");
        }
    }
}

fn main() -> Result<()> {
    let usage = "usage: lift IMAGE JOB [--map PATH] [--check]";
    let mut args = env::args().skip(1);
    let image = args.next().ok_or(usage)?;
    let job = args.next().ok_or(usage)?;
    if job.is_empty() || !job.bytes().all(|c| c.is_ascii_alphanumeric() || c == b'-') {
        return Err("expected job name with letters, digits or hyphens".into());
    }
    let mut path = MAP.to_owned();
    let mut verify = false;
    while let Some(arg) = args.next() {
        match arg.as_str() {
            "--map" => path = args.next().ok_or(usage)?,
            "--check" => verify = true,
            _ => return Err(usage.into()),
        }
    }
    let cartridge: Cartridge = serde_json::from_str(include_str!("../../../../cartridge.json"))?;
    let image = cartridge.load(Path::new(&image))?;
    let prg = &image[16..16 + BASE];
    let map = serde_json::from_slice(&fs::read(path)?)?;
    let program = Program::parse(prg, &map)?;
    let dir = Path::new(".local/kungfu").join(job).join("lift");
    output::new_directory(&dir)?;
    let mut file = fs::File::create_new(dir.join("kungfu.c"))?;
    file.write_all(program.source().as_bytes())?;
    program.report();
    if verify {
        check::run(&dir, &program, &image)?;
    }
    Ok(())
}
