//! Rebuild a local US image with ca65 and ld65. Code and pointers must
//! assemble from symbols. Opaque spans stay in a separate private file.
//! A match checks the encoding, not whether a routine can execute.
#![forbid(unsafe_code)]
#[path = "disassemble/opcode.rs"]
mod opcode;
#[path = "disassemble/output.rs"]
mod output;
use output::new_directory;
#[cfg(test)]
#[path = "disassemble/tests.rs"]
mod tests;

use lemurs_nes_cartridge::Cartridge;
use opcode::{Mode, decode};
use serde_json::{Value, json};
use sha2::{Digest, Sha256};
use std::{collections::BTreeMap, env, error::Error, fmt::Write, fs, path::Path, process::Command};

type Result<T> = std::result::Result<T, Box<dyn Error>>;
const BASE: usize = 0x8000;
const END: usize = 0x10000;
const HEADER: usize = 16;
const CHR: usize = 8192;
const LAYOUT: &str = r#"MEMORY {
    HEADER: start = 0, size = 16, file = %O;
    PRG: start = $8000, size = $8000, file = %O;
    CHR: start = 0, size = $2000, file = %O;
}
SEGMENTS {
    HEADER: load = HEADER, type = ro;
    CODE: load = PRG, type = ro;
    CHR: load = CHR, type = ro;
}
"#;

#[derive(Debug, Clone, Copy)]
enum Item {
    Instruction(&'static str, Mode, usize),
    Word(usize),
    Low(usize),
    High(usize),
    Padding(usize, u8),
    Asset(usize),
}

impl Item {
    fn width(self) -> usize {
        match self {
            Self::Instruction(_, mode, _) => mode.width(),
            Self::Word(_) => 2,
            Self::Low(_) | Self::High(_) => 1,
            Self::Asset(n) | Self::Padding(n, _) => n,
        }
    }

    fn reference(self) -> Option<usize> {
        match self {
            Self::Asset(_)
            | Self::Padding(..)
            | Self::Instruction(_, Mode::Imp | Mode::Acc | Mode::Imm, _) => None,
            Self::Instruction(_, _, addr)
            | Self::Word(addr)
            | Self::Low(addr)
            | Self::High(addr) => Some(addr),
        }
    }
}

fn instruction(pc: usize, remaining: &[u8]) -> Result<Item> {
    let (name, mode) =
        decode(remaining[0]).ok_or_else(|| format!("unsupported opcode at ${pc:04X}"))?;
    let data = remaining
        .get(..mode.width())
        .ok_or_else(|| format!("{name} at ${pc:04X} crosses range end"))?;
    let operand = match data {
        [_, lo, hi] => u16::from_le_bytes([*lo, *hi]) as usize,
        [_, offset] if mode == Mode::Rel => {
            (pc + 2).wrapping_add_signed(*offset as i8 as isize) & 0xffff
        }
        [_, byte] => *byte as usize,
        _ => 0,
    };
    Ok(Item::Instruction(name, mode, operand))
}

#[derive(Default)]
struct Program {
    items: BTreeMap<usize, Item>,
    labels: BTreeMap<usize, Vec<String>>,
    bytes: BTreeMap<String, usize>,
    ranges: BTreeMap<usize, String>,
    direct_transfers: usize,
    indirect_jumps: Vec<usize>,
    open_fallthroughs: Vec<usize>,
}

fn address(row: &Value, key: &str) -> Result<usize> {
    let n = row[key]
        .as_u64()
        .ok_or_else(|| format!("expected numeric {key}"))?;
    if n > END as u64 || n == END as u64 && key != "end" {
        return Err(format!("invalid {key} ${n:X}").into());
    }
    Ok(n as usize)
}

impl Program {
    fn label(&mut self, addr: usize, name: &str) -> Result<()> {
        if name.is_empty() || !name.bytes().all(|b| b.is_ascii_alphanumeric() || b == b'_') {
            return Err(format!("invalid symbol at ${addr:04X}").into());
        }
        let labels = self.labels.entry(addr).or_default();
        let symbol = format!("L{addr:04X}_{name}");
        if !labels.contains(&symbol) {
            labels.push(symbol);
        }
        Ok(())
    }

    fn read(prg: &[u8], map: &Value) -> Result<Self> {
        if prg.len() != END - BASE {
            return Err("expected 32768 PRG bytes".into());
        }
        let mut program = Self::default();
        if let Some(labels) = map.get("labels") {
            for label in labels.as_array().ok_or("expected labels array")? {
                program.label(
                    address(label, "address")?,
                    label["name"].as_str().ok_or("expected label name")?,
                )?;
            }
        }
        let mut pc = BASE;
        for row in map["ranges"].as_array().ok_or("expected ranges array")? {
            let start = address(row, "start")?;
            let end = address(row, "end")?;
            if pc != start || end <= start {
                return Err(format!(
                    "expected a nonempty range at ${pc:04X}, got [${start:04X}, ${end:04X})"
                )
                .into());
            }
            let kind = row["kind"].as_str().ok_or("expected range kind")?;
            let len = end - start;
            if matches!(kind, "pointers" | "split") && !len.is_multiple_of(2) {
                return Err(format!("odd pointer table size at ${start:04X}").into());
            }
            if let Some(name) = row.get("name") {
                program.label(start, name.as_str().ok_or("expected range name")?)?;
            }
            program.labels.entry(start).or_default();
            program.ranges.insert(start, kind.to_owned());
            *program.bytes.entry(kind.to_owned()).or_default() += len;
            let data = &prg[start - BASE..end - BASE];
            while pc < end {
                let i = pc - start;
                let item = match kind {
                    "code" => instruction(pc, &data[i..])?,
                    "pointers" => Item::Word(u16::from_le_bytes([data[i], data[i + 1]]) as usize),
                    "split" => {
                        let j = i % (len / 2);
                        let target = u16::from_le_bytes([data[j], data[j + len / 2]]) as usize;
                        if i < len / 2 {
                            Item::Low(target)
                        } else {
                            Item::High(target)
                        }
                    }
                    "padding" => {
                        if let Some(j) = data.iter().position(|b| *b != data[0]) {
                            return Err(format!("padding changes at ${:04X}", start + j).into());
                        }
                        Item::Padding(len, data[0])
                    }
                    "audio" | "data" | "unknown" => Item::Asset(len),
                    _ => return Err(format!("unknown range kind at ${pc:04X}").into()),
                };
                if let Some(addr) = item.reference() {
                    program.labels.entry(addr).or_default();
                }
                program.items.insert(pc, item);
                pc += item.width();
            }
        }
        if pc != END {
            return Err(format!("missing range at ${pc:04X}").into());
        }
        let decoded = |addr| matches!(program.items.get(&addr), Some(Item::Instruction(..)));
        for (&pc, &item) in &program.items {
            if let Item::Instruction(op, mode, addr) = item {
                let direct = mode == Mode::Rel || mode == Mode::Abs && matches!(op, "JMP" | "JSR");
                if direct && !decoded(addr) {
                    return Err(format!("{op} at ${pc:04X} targets undecoded ${addr:04X}").into());
                }
                program.direct_transfers += usize::from(direct);
                if mode == Mode::Ind {
                    program.indirect_jumps.push(pc);
                }
                if !matches!(op, "JMP" | "RTI" | "RTS" | "BRK") && !decoded(pc + mode.width()) {
                    program.open_fallthroughs.push(pc);
                }
            }
        }
        for (addr, names) in &mut program.labels {
            if names.is_empty() {
                names.push(format!("L{addr:04X}"));
            }
        }
        Ok(program)
    }

    fn render(&self, item: Item) -> String {
        use Mode::*;
        let label = |address: usize| &self.labels[&address][0];
        match item {
            Item::Word(addr) => format!(".word {}", label(addr)),
            Item::Low(addr) => format!(".lobytes {}", label(addr)),
            Item::High(addr) => format!(".hibytes {}", label(addr)),
            Item::Padding(n, byte) => format!(".res {n}, ${byte:02X}"),
            Item::Instruction(op, mode, addr) => {
                let symbol = || label(addr);
                // An absolute operand can refer to zero page. Preserve the
                // original width even when ca65 could use a shorter encoding.
                let operand = match mode {
                    Imp => return op.to_string(),
                    Acc => "a".into(),
                    Imm => format!("#${addr:02X}"),
                    Zp | Rel => symbol().clone(),
                    ZpX => format!("{},x", symbol()),
                    ZpY => format!("{},y", symbol()),
                    Abs => format!("a:{}", symbol()),
                    AbsX => format!("a:{},x", symbol()),
                    AbsY => format!("a:{},y", symbol()),
                    Ind => format!("({})", symbol()),
                    IndX => format!("({},x)", symbol()),
                    IndY => format!("({}),y", symbol()),
                };
                format!("{op} {operand}")
            }
            Item::Asset(_) => unreachable!("assets use incbin"),
        }
    }

    fn source(&self, image: &[u8]) -> Result<(String, Vec<u8>)> {
        let mut src = String::from("; Private US cartridge disassembly. Keep local.\n");
        writeln!(
            src,
            "; Source image SHA-256: {}",
            hex::encode(Sha256::digest(image))
        )?;
        writeln!(
            src,
            "; Labels adapted in Lemurs from https://github.com/ghostdogtm/spartan_x_disassembly/tree/e415392a46b6f1b99a60e24d2a9d1f627fdc7ca0"
        )?;
        writeln!(
            src,
            "; The following license covers the adapted Spartan X labels only."
        )?;
        for line in include_str!("../../../../Decomp/GhostDog.LICENSE").lines() {
            writeln!(src, "; {line}")?;
        }
        writeln!(src, "\n.setcpu \"6502\"")?;
        for (addr, names) in self.labels.range(..BASE) {
            for name in names {
                writeln!(src, "{name} = ${addr:04X}")?;
            }
        }
        let mut assets = image[..HEADER].to_vec();
        writeln!(
            src,
            "\n.segment \"HEADER\"\n    .incbin \"assets.bin\", 0, {HEADER}\n.segment \"CODE\""
        )?;
        for (&pc, &item) in &self.items {
            if let Some(kind) = self.ranges.get(&pc) {
                writeln!(src, "\n; ${pc:04X} {kind}")?;
            }
            // Labels can point into a span or even an instruction operand.
            for (&addr, names) in self.labels.range(pc..pc + item.width()) {
                for name in names {
                    if addr == pc {
                        writeln!(src, "{name}:")?;
                    } else {
                        writeln!(src, "{name} = * + {}", addr - pc)?;
                    }
                }
            }
            if let Item::Asset(len) = item {
                let start = HEADER + pc - BASE;
                writeln!(src, "    .incbin \"assets.bin\", {}, {len}", assets.len())?;
                assets.extend_from_slice(&image[start..start + len]);
            } else {
                writeln!(src, "    {:<36} ; ${pc:04X}", self.render(item))?;
            }
        }
        writeln!(
            src,
            "\n.segment \"CHR\"\n    .incbin \"assets.bin\", {}, {CHR}",
            assets.len()
        )?;
        assets.extend_from_slice(&image[HEADER + END - BASE..]);
        Ok((src, assets))
    }
}

fn tool(out: &Path, name: &str, args: &[&str]) -> Result<String> {
    let run = Command::new(name)
        .args(args)
        .current_dir(out)
        .output()
        .map_err(|e| format!("could not run {name}: {e}"))?;
    let logs = [run.stdout, run.stderr].concat();
    if !run.status.success() {
        fs::write(out.join("error.log"), logs)?;
        return Err(format!("{name} failed, see private error.log").into());
    }
    Ok(String::from_utf8_lossy(&logs).trim().to_string())
}

fn assemble(out: &Path, stem: &str, src: &str) -> Result<Vec<u8>> {
    let source = format!("{stem}.s");
    let obj = format!("{stem}.o");
    let image = format!("{stem}.nes");
    fs::write(out.join(&source), src)?;
    tool(out, "ca65", &[&source, "-o", &obj])?;
    tool(out, "ld65", &["-C", "layout.cfg", &obj, "-o", &image])?;
    let bytes = fs::read(out.join(&image))?;
    fs::remove_file(out.join(obj))?;
    if stem != "kungfu" {
        fs::remove_file(out.join(source))?;
        fs::remove_file(out.join(image))?;
    }
    Ok(bytes)
}

fn compare(expected: &[u8], actual: &[u8]) -> Result<()> {
    if expected.len() != actual.len() {
        return Err(format!(
            "expected {} bytes, assembled {}",
            expected.len(),
            actual.len()
        )
        .into());
    }
    if let Some(i) = expected.iter().zip(actual).position(|(a, b)| a != b) {
        return Err(format!("first difference at file offset {i} (original vs assembled)").into());
    }
    Ok(())
}

// Exercise the generator → assembler → linker → comparison path. Each edit
// must change just one known byte. Neither control writes to the input.
fn controls(out: &Path, program: &Program, source: &str, image: &[u8]) -> Result<Value> {
    let mut checked = json!({});
    for (&pc, &item) in &program.items {
        let (kind, address, replacement) = match item {
            Item::Instruction(op, Mode::Imm, n) => {
                ("immediate", pc + 1, format!("{op} #${:02X}", n ^ 1))
            }
            Item::Word(n) => (
                "pointer",
                pc,
                format!(
                    "{} {}",
                    program.render(item),
                    if n & 1 == 0 { "+ 1" } else { "- 1" }
                ),
            ),
            _ => continue,
        };
        if checked.get(kind).is_some() {
            continue;
        }
        let edited = source.replacen(&program.render(item), &replacement, 1);
        let changed = assemble(out, kind, &edited)?;
        if compare(image, &changed).is_ok() {
            return Err(format!("{kind} control did not change the image").into());
        }
        let mut expected = image.to_vec();
        expected[HEADER + address - BASE] ^= 1;
        compare(&expected, &changed)?;
        checked[kind] = json!(address);
        if checked["immediate"].is_number() && checked["pointer"].is_number() {
            return Ok(checked);
        }
    }
    Err("map must contain an immediate operand and a pointer for controls".into())
}

fn main() -> Result<()> {
    let args: Vec<_> = env::args_os().skip(1).collect();
    let [rom, map, directory] = args.as_slice() else {
        return Err("usage: disassemble IMAGE MAP.json .local/NEW_DIRECTORY".into());
    };
    let cartridge: Cartridge = serde_json::from_str(include_str!("../../../../cartridge.json"))?;
    let image = cartridge.load(Path::new(rom))?;
    let metadata = fs::read(map)?;
    let program = Program::read(
        &image[HEADER..HEADER + END - BASE],
        &serde_json::from_slice(&metadata)?,
    )?;
    let (src, assets) = program.source(&image)?;
    let out = Path::new(directory);
    new_directory(out)?;
    let ca65 = tool(out, "ca65", &["--version"])?;
    let ld65 = tool(out, "ld65", &["--version"])?;
    fs::write(out.join("assets.bin"), &assets)?;
    fs::write(out.join("layout.cfg"), LAYOUT)?;
    let rebuilt = assemble(out, "kungfu", &src)?;
    compare(&image, &rebuilt)?;
    let changes = controls(out, &program, &src, &image)?;
    let report = json!({
        "version": 1,
        "mapSha256": hex::encode(Sha256::digest(&metadata)),
        "sourceSha256": hex::encode(Sha256::digest(src.as_bytes())),
        "imageSha256": hex::encode(Sha256::digest(&rebuilt)),
        "matchedBytes": rebuilt.len(),
        "prgBytes": program.bytes,
        "directTransfersToInstructions": program.direct_transfers,
        "indirectJumpSites": program.indirect_jumps,
        "fallthroughSitesOutsideCode": program.open_fallthroughs,
        "instructions": program.items.values().filter(|item| matches!(item, Item::Instruction(..))).count(),
        "symbols": program.labels.values().map(Vec::len).sum::<usize>(),
        "incbinBytesIncludingHeaderAndChr": assets.len(),
        "oneByteControlAddresses": changes,
        "ca65": ca65,
        "ld65": ld65,
    });
    fs::write(out.join("report.json"), serde_json::to_vec_pretty(&report)?)?;
    println!("{report}");
    Ok(())
}
