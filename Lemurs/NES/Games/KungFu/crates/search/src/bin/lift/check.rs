//! Execute the generated C and independently compare the same initial
//! state on the Lean CPU. No generated bus trace is used as an input.
use super::{BASE, Program, Result};
use lemurs_nes_tetanes::{FrameEnd, Nes};
use std::{
    fmt::Write as _,
    fs,
    io::Write,
    path::{Path, PathBuf},
    process::{Command, Stdio},
};

struct Case {
    cpu: [u16; 6],
    ram: Vec<(u16, u8)>,
    instructions: usize,
}

fn input(cases: &[Case], prg: Option<&[u8]>) -> String {
    let mut s = String::new();
    if let Some(bytes) = prg {
        write!(s, "{}", bytes.len()).unwrap();
        for b in bytes {
            write!(s, " {b}").unwrap();
        }
        s.push('\n');
    }
    for case in cases {
        if prg.is_none() {
            write!(s, "0 {}", case.instructions).unwrap();
        } else {
            write!(s, "{}", case.ram.len()).unwrap();
        }
        for n in case.cpu {
            write!(s, " {n}").unwrap();
        }
        for (addr, data) in &case.ram {
            write!(s, " {addr} {data}").unwrap();
        }
        s.push('\n');
    }
    s
}

fn execute(path: &Path, data: String) -> Result<String> {
    let mut child = Command::new(path)
        .stdin(Stdio::piped())
        .stdout(Stdio::piped())
        .spawn()
        .map_err(|e| format!("cannot start {}: {e}", path.display()))?;
    let mut stdin = child.stdin.take().unwrap();
    let writer = std::thread::spawn(move || stdin.write_all(data.as_bytes()));
    let result = child.wait_with_output()?;
    writer.join().unwrap()?;
    if !result.status.success() {
        return Err(format!("{} failed: {}", path.display(), result.status).into());
    }
    Ok(String::from_utf8(result.stdout)?)
}

fn compile(dir: &Path) -> Result<PathBuf> {
    fs::write(dir.join("check.c"), include_str!("check.c"))?;
    let status = Command::new("cc")
        .current_dir(dir)
        .args([
            "-std=c11",
            "-Wall",
            "-Wextra",
            "-Werror",
            "-Wno-unused-function",
            "check.c",
            "-o",
            "check",
        ])
        .status()?;
    if !status.success() {
        return Err(format!("building generated C failed: {status}").into());
    }
    Ok(dir.join("check"))
}

fn numbers(row: &str) -> Result<Vec<u16>> {
    row.split_ascii_whitespace()
        .map(|s| Ok(s.parse()?))
        .collect()
}

fn compare(pc: u16, expected: &[u16], observed: &[u16]) -> Result<()> {
    if expected.len() != observed.len() || expected.len() < 6 {
        return Err(format!(
            "block ${pc:04X}: expected {} fields, got {}",
            expected.len(),
            observed.len()
        )
        .into());
    }
    let cycles = expected.len() - 6;
    for (i, (a, b)) in expected.iter().zip(observed).enumerate() {
        if a != b {
            let field = if i < cycles {
                format!(
                    "bus access {} {}",
                    i / 3 + 1,
                    ["address", "data", "direction"][i % 3]
                )
            } else {
                ["PC", "SP", "A", "X", "Y", "P"][i - cycles].to_string()
            };
            return Err(format!("block ${pc:04X}, {field}: expected {a}, got {b}").into());
        }
    }
    Ok(())
}

fn oracle_check(bin: &Path, cases: &[Case]) -> Result<()> {
    let oracle = Path::new(".lake/build/bin/mos6502-oracle");
    let reference = execute(oracle, input(cases, None))?;
    let observed = execute(bin, input(cases, Some(&[])))?;
    let mut lean = reference.lines();
    let mut c = observed.lines();
    let mut accesses = 0;
    for (index, case) in cases.iter().enumerate() {
        let mut expected = Vec::new();
        for i in 1..=case.instructions {
            let line = lean.next().ok_or("missing Lean result")?;
            let row = numbers(line.split_once(" |").ok_or("missing Lean RAM separator")?.0)?;
            if row.len() < 10 || row[0] != 0 || !(row.len() - 7).is_multiple_of(3) {
                return Err("unexpected Lean trace or halted CPU".into());
            }
            expected.extend_from_slice(&row[7..]);
            if i == case.instructions {
                expected.extend_from_slice(&row[1..7]);
            }
        }
        accesses += (expected.len() - 6) / 3;
        let actual = numbers(c.next().ok_or("missing C result")?)?;
        compare(case.cpu[0], &expected, &actual).map_err(|e| format!("case {}: {e}", index + 1))?;
    }
    if lean.next().is_some() || c.next().is_some() {
        return Err("extra result rows".into());
    }
    println!(
        "Lean NES flat bus: {} block executions, {accesses} ordered accesses and all six final registers matched",
        cases.len()
    );
    Ok(())
}

fn registers(cpu: FrameEnd) -> [u16; 6] {
    [
        cpu.pc,
        cpu.sp.into(),
        cpu.a.into(),
        cpu.x.into(),
        cpu.y.into(),
        cpu.p.into(),
    ]
}

// Collect each block's first complete execution on an independent NTSC
// machine. Continue through the demo rather than sampling a ROM reset.
fn scene(bin: &Path, program: &Program, image: &[u8]) -> Result<()> {
    const STEPS: usize = 12_000_000;
    let mut remaining = vec![None; 65536];
    for block in &program.blocks {
        remaining[usize::from(block[0].pc)] = Some(block);
    }
    let mut nes = Nes::new(image)?;
    let mut cases = Vec::new();
    let mut expected = Vec::new();
    let mut interrupted = 0;
    let mut steps = 0;
    while steps < STEPS {
        let start = nes.frame_end();
        let Some(block) = remaining[usize::from(start.pc)].take() else {
            nes.step_instruction()?;
            steps += 1;
            continue;
        };
        let ram = nes
            .wram()
            .iter()
            .enumerate()
            .filter(|&(_, &b)| b != 0)
            .map(|(i, &b)| (i as u16, b))
            .collect();
        let mut complete = true;
        for ins in block {
            if nes.frame_end().pc != ins.pc {
                return Err(format!("unexpected control flow at ${:04X}", ins.pc).into());
            }
            steps += 1;
            if nes.step_instruction()? {
                complete = false;
                interrupted += 1;
                remaining[usize::from(start.pc)] = Some(block);
                break;
            }
        }
        if complete {
            cases.push(Case {
                cpu: registers(start),
                ram,
                instructions: block.len(),
            });
            let end = nes.frame_end();
            expected.push((end, end.cycles - start.cycles, nes.wram().to_vec()));
        }
    }
    let observed = execute(bin, input(&cases, Some(&image[16..16 + BASE])))?;
    if observed.lines().count() != cases.len() {
        return Err("incomplete C block trace".into());
    }
    let mut devices = 0;
    let mut matched = 0;
    let mut movement = 0;
    for ((case, (end, cycles, ram)), row) in cases.iter().zip(&expected).zip(observed.lines()) {
        let pc = case.cpu[0];
        let trace = numbers(row)?;
        if trace.len() < 6 || !(trace.len() - 6).is_multiple_of(3) {
            return Err("malformed C block trace".into());
        }
        let (accesses, final_cpu) = trace.split_at(trace.len() - 6);
        // The C bus has no device state. Reject the entire sample as soon
        // as it needs any device access, including a dummy read.
        if accesses
            .as_chunks::<3>()
            .0
            .iter()
            .any(|a| (0x2000..0x8000).contains(&a[0]) || (a[2] == 1 && a[0] >= 0x8000))
        {
            devices += 1;
            continue;
        }
        if accesses.len() != 3 * (*cycles as usize) {
            return Err(format!(
                "block ${pc:04X}: expected {cycles} bus accesses, got {}",
                accesses.len() / 3
            )
            .into());
        }
        // Like cpucheck, compare the six physical flags. The other two bits
        // are conventions for stacked P and remain checked on every write.
        let mut physical = registers(*end);
        physical[5] &= 0xcf;
        let mut actual = final_cpu.to_vec();
        actual[5] &= 0xcf;
        compare(pc, &physical, &actual)?;
        let mut memory = [0; 2048];
        for &(addr, b) in &case.ram {
            memory[usize::from(addr)] = b;
        }
        for access in accesses.as_chunks::<3>().0 {
            if access[2] == 1 {
                memory[usize::from(access[0]) & 2047] = access[1] as u8;
            }
        }
        if memory.as_slice() != ram {
            let addr = memory.iter().zip(ram).position(|(a, b)| a != b).unwrap();
            return Err(format!(
                "block ${pc:04X}, RAM ${addr:04X}: expected {}, got {}",
                ram[addr], memory[addr]
            )
            .into());
        }
        matched += 1;
        movement += usize::from((0xa696..0xa6d1).contains(&pc));
    }
    if matched == 0 {
        return Err("no comparable TetaNES blocks".into());
    }
    println!(
        "TetaNES cold start through {steps} instructions: {matched} distinct blocks matched registers (six physical flags), cycles and all 2,048 RAM bytes including {movement} movement blocks. Skipped {devices} device or ROM-write blocks and retried {interrupted} interrupted samples."
    );
    Ok(())
}

pub fn run(dir: &Path, program: &Program, image: &[u8]) -> Result<()> {
    let bin = compile(dir)?;
    let mut cases = Vec::new();
    for block in &program.blocks {
        let pc = block[0].pc;
        let bytes: usize = block.iter().map(|ins| ins.mode.width()).sum();
        let start = usize::from(pc) - BASE + 16;
        for seed in [0, 255] {
            let mut ram: Vec<_> = image[start..start + bytes]
                .iter()
                .enumerate()
                .map(|(i, &b)| (pc + i as u16, b))
                .collect();
            // The second pass stresses zero-page wrapping, carries and page crossings.
            if seed != 0 {
                ram.extend((0..256).map(|i| (i, 255)));
            }
            cases.push(Case {
                cpu: [pc, 255 - seed, seed, seed, seed, seed],
                ram,
                instructions: block.len(),
            });
        }
    }
    oracle_check(&bin, &cases)?;
    scene(&bin, program, image)
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::{Instruction, opcode};
    use serde_json::{Value, json};

    #[test]
    fn bounds_labels_and_opaque_spans() {
        let mut prg = vec![0; BASE];
        prg[0..6].copy_from_slice(&[0xa9, 0, 0xf0, 0xfc, 0xea, 0x60]);
        let mut map = json!({
            "ranges":[{"start":BASE,"end":BASE+6,"kind":"code"},
                      {"start":BASE+6,"end":65536,"kind":"audio"}],
            "labels":[{"address":BASE,"name":"entry*/\n#include"}]
        });
        let program = Program::parse(&prg, &map).unwrap();
        assert_eq!(program.blocks.len(), 2);
        assert_eq!(program.blocks[0][1].target(), Some(0x8000));
        let source = program.source();
        assert!(source.contains("case kf_entry____include_8000:"));
        assert!(!source.contains("entry*/"));
        prg[19] = 0x42;
        assert_eq!(Program::parse(&prg, &map).unwrap().source(), source);
        prg[0] = 0x02;
        assert!(Program::parse(&prg, &map).is_err());
        prg[0] = 0xa9;
        map["ranges"][0]["end"] = json!(BASE + 1);
        assert!(Program::parse(&prg, &map).is_err());
    }

    #[test]
    fn comparison_is_explicit_and_reads_operand_once() -> Result<()> {
        let mut prg = vec![0; BASE];
        prg[..4].copy_from_slice(&[0xc5, 3, 0x90, 0xfc]); // CMP $03 then BCC back to CMP
        let map = json!({"ranges":[
            {"start":BASE,"end":BASE+4,"kind":"code"},
            {"start":BASE+4,"end":65536,"kind":"data"}]});
        let source = Program::parse(&prg, &map)?.source();
        assert!(source.contains("if (m->a < rhs)"));
        let case = Case {
            cpu: [0x8000, 0xfd, 5, 0, 0, 0],
            ram: vec![
                (0x8000, 0xc5),
                (0x8001, 3),
                (0x8002, 0x90),
                (0x8003, 0xfc),
                (3, 6),
            ],
            instructions: 2,
        };
        let expected = [
            0x8000, 0xc5, 0, 0x8001, 3, 0, 3, 6, 0, 0x8002, 0x90, 0, 0x8003, 0xfc, 0, 0x8004, 0, 0,
            0x8000, 0xfd, 5, 0, 0, 0x80,
        ];
        let dir = std::env::temp_dir().join(format!("lift-comparison-{}", std::process::id()));
        fs::create_dir(&dir)?;
        let run = |text: &str| -> Result<Vec<u16>> {
            fs::write(dir.join("kungfu.c"), text)?;
            numbers(&execute(
                &compile(&dir)?,
                input(std::slice::from_ref(&case), Some(&[])),
            )?)
        };
        compare(0x8000, &expected, &run(&source)?)?;
        let mutant = source.replace("m->a < rhs", "m->a >= rhs");
        assert!(compare(0x8000, &expected, &run(&mutant)?).is_err());
        fs::remove_dir_all(dir)?;
        Ok(())
    }

    fn registers_json(state: &Value) -> [u16; 6] {
        ["pc", "s", "a", "x", "y", "p"].map(|k| u16::try_from(state[k].as_u64().unwrap()).unwrap())
    }

    // Repeat the page-crossing cases in Lemurs/NES/BusExamples.lean.
    // Each expected suffix starts after the opcode and operand fetches.
    #[test]
    fn held_reads_distinguish_provisional_and_resume_addresses() -> Result<()> {
        let mut program = Program::default();
        let mut cases = Vec::new();
        let mut suffixes = Vec::new();
        let mut sample = |pc, code: &[u8], suffix: &[u16]| -> Result<()> {
            program.blocks.push(vec![Instruction::decode(pc, code)?]);
            let mut ram = vec![(0xff, 0xff), (0, 0x80), (0x8002, 3), (0x8102, 5)];
            ram.extend(code.iter().enumerate().map(|(i, &b)| (pc + i as u16, b)));
            cases.push(Case {
                cpu: [pc, 0xfd, 3, 3, 3, 0],
                ram,
                instructions: 1,
            });
            suffixes.push((code.len(), suffix.to_vec()));
            Ok(())
        };
        // A backward branch repeats on the old page. A forward branch
        // corrects it even when PC wraps from the last page to page zero.
        sample(0x80fc, &[0xd0, 5], &[0x80fe, 0x8003, 0x8103])?;
        sample(0x8103, &[0xd0, 0xf9], &[0x8105, 0x81fe, 0x81fe])?;
        sample(0xfffc, &[0xd0, 5], &[0xfffe, 0xff03, 3])?;
        sample(0x8100, &[0xd0, 5], &[0x8102])?;
        sample(0x9000, &[0xbd, 0xff, 0x80], &[0x8002, 0x8102, 0x8102])?;
        sample(0x9010, &[0x91, 0xff], &[0xff, 0, 0x8002, 0x8102, 0x8102])?;
        sample(
            0x9020,
            &[0x1e, 0xff, 0x80],
            &[0x8002, 0x8102, 0x8102, 0x8102, 0x8102],
        )?;
        // No page crossing. A load skips the dummy read but a store keeps it.
        sample(0x9030, &[0xbd, 0, 0x80], &[0x8003])?;
        sample(0x9040, &[0x9d, 0, 0x80], &[0x8003, 0x8003, 0x8003])?;
        let dir = std::env::temp_dir().join(format!("lift-rdy-{}", std::process::id()));
        fs::create_dir(&dir)?;
        fs::write(
            dir.join("kungfu.c"),
            format!("#define TEST_RDY\n{}", program.source()),
        )?;
        let observed = execute(&compile(&dir)?, input(&cases, Some(&[])))?;
        fs::remove_dir_all(dir)?;
        assert_eq!(observed.lines().count(), cases.len());
        for ((case, (width, suffix)), row) in cases.iter().zip(suffixes).zip(observed.lines()) {
            let trace = numbers(row)?;
            let addresses = trace[width * 3..trace.len() - 6]
                .iter()
                .step_by(3)
                .copied()
                .collect::<Vec<_>>();
            assert_eq!(addresses, suffix, "RDY at ${:04X}", case.cpu[0]);
        }
        Ok(())
    }

    // One offline SingleStepTests vector per documented NES opcode. This
    // exercises CPU operations that happen not to occur in this revision.
    #[test]
    fn compiled_c_matches_all_official_nes_vectors() -> Result<()> {
        let corpus = include_str!("../../../../../../../../Hardware/MOS6502/Tests/smoke.jsonl");
        let mut program = Program::default();
        let mut cases = Vec::new();
        let mut expected = Vec::new();
        for (op, line) in corpus.lines().take(256).enumerate() {
            if opcode::decode(op as u8).is_none() {
                continue;
            }
            let row: Value = serde_json::from_str(line)?;
            let cpu = registers_json(&row["initial"]);
            let ram: Vec<(u16, u8)> = serde_json::from_value(row["initial"]["ram"].clone())?;
            let bytes: [u8; 3] = std::array::from_fn(|i| {
                ram.iter()
                    .find(|(a, _)| *a == cpu[0].wrapping_add(i as u16))
                    .map_or(0, |&(_, b)| b)
            });
            assert_eq!(bytes[0], op as u8);
            program
                .blocks
                .push(vec![Instruction::decode(cpu[0], &bytes)?]);
            cases.push(Case {
                cpu,
                ram,
                instructions: 1,
            });
            let mut trace = Vec::new();
            for cycle in row["cycles"].as_array().unwrap() {
                trace.push(u16::try_from(cycle[0].as_u64().unwrap())?);
                trace.push(u16::try_from(cycle[1].as_u64().unwrap())?);
                trace.push(u16::from(cycle[2] == "write"));
            }
            trace.extend(registers_json(&row["final"]));
            expected.push(trace);
        }
        assert_eq!(cases.len(), 151);
        let dir = std::env::temp_dir().join(format!("lift-smoke-{}", std::process::id()));
        fs::create_dir(&dir)?;
        fs::write(dir.join("kungfu.c"), program.source())?;
        let bin = compile(&dir)?;
        let observed = execute(&bin, input(&cases, Some(&[])))?;
        fs::remove_dir_all(dir)?;
        assert_eq!(observed.lines().count(), cases.len());
        for ((case, want), row) in cases.iter().zip(expected).zip(observed.lines()) {
            compare(case.cpu[0], &want, &numbers(row)?)?;
        }
        Ok(())
    }
}
