use std::{
    collections::{BTreeMap, BTreeSet},
    io::{self, BufRead, Cursor},
    process::ExitCode,
};
use tetanes_core::{
    control_deck::{Config, ControlDeck},
    cpu::Status,
};

const HEADER: &str = "opcode\targ1\targ2\ta\tx\ty\tp\tsp\tmemaddr\tmemvalue\tout_pc\tout_a\tout_x\tout_y\tout_p\tout_sp\tout_memvalue";
// Keep this list in sync with the explicitly supported cases in Lemurs.NES.CPU.step.
const OPCODES: &[u8] = &[
    0x00, 0x01, 0x05, 0x06, 0x08, 0x09, 0x0a, 0x0d, 0x0e, 0x10, 0x11, 0x15, 0x16, 0x18, 0x19, 0x1d,
    0x1e, 0x20, 0x21, 0x24, 0x25, 0x26, 0x28, 0x29, 0x2a, 0x2c, 0x2d, 0x2e, 0x30, 0x31, 0x35, 0x36,
    0x38, 0x39, 0x3d, 0x3e, 0x40, 0x41, 0x45, 0x46, 0x48, 0x49, 0x4a, 0x4c, 0x4d, 0x4e, 0x50, 0x51,
    0x55, 0x56, 0x58, 0x59, 0x5d, 0x5e, 0x60, 0x61, 0x65, 0x66, 0x68, 0x69, 0x6a, 0x6c, 0x6d, 0x6e,
    0x70, 0x71, 0x75, 0x76, 0x78, 0x79, 0x7d, 0x7e, 0x81, 0x84, 0x85, 0x86, 0x88, 0x8a, 0x8c, 0x8d,
    0x8e, 0x90, 0x91, 0x94, 0x95, 0x96, 0x98, 0x99, 0x9a, 0x9d, 0xa0, 0xa1, 0xa2, 0xa4, 0xa5, 0xa6,
    0xa8, 0xa9, 0xaa, 0xac, 0xad, 0xae, 0xb0, 0xb1, 0xb4, 0xb5, 0xb6, 0xb8, 0xb9, 0xba, 0xbc, 0xbd,
    0xbe, 0xc0, 0xc1, 0xc4, 0xc5, 0xc6, 0xc8, 0xc9, 0xca, 0xcc, 0xcd, 0xce, 0xd0, 0xd1, 0xd5, 0xd6,
    0xd8, 0xd9, 0xdd, 0xde, 0xe0, 0xe1, 0xe4, 0xe5, 0xe6, 0xe8, 0xe9, 0xea, 0xec, 0xed, 0xee, 0xf0,
    0xf1, 0xf5, 0xf6, 0xf8, 0xf9, 0xfd, 0xfe,
];

fn parse_row(line: &str) -> Result<[u16; 17], String> {
    let fields: Vec<_> = line.split('\t').collect();
    if fields.len() != 17 {
        return Err(format!("expected 17 columns, got {}", fields.len()));
    }
    let mut row = [0u16; 17];
    for (i, value) in fields.iter().enumerate() {
        row[i] = value
            .parse()
            .map_err(|_| format!("column {} is not a u16: {value:?}", i + 1))?;
        if i != 8 && i != 10 && row[i] > 255 {
            return Err(format!("column {} exceeds byte range", i + 1));
        }
    }
    if !OPCODES.contains(&(row[0] as u8)) {
        return Err(format!("unsupported opcode ${:02X}", row[0]));
    }
    if row[6] & 0x30 != 0x20 {
        return Err("status requires U=1 and B=0".into());
    }
    if row[8] > 0x7ff {
        return Err("memaddr must be canonical work RAM ($0000-$07FF)".into());
    }
    let addr = match row[0] {
        0x06 | 0x46 | 0x26 | 0x66 | 0x24 | 0xe4 | 0xc4 | 0xa5 | 0xa6 | 0xa4 | 0x85 | 0x86
        | 0x84 | 0xe6 | 0xc6 | 0x65 | 0xe5 | 0xc5 | 0x25 | 0x05 | 0x45 => Some(row[1]),
        0xb6 | 0x96 => Some((row[1] + row[5]) & 255),
        0xb5 | 0x95 | 0xb4 | 0x94 | 0x16 | 0x36 | 0x56 | 0x76 | 0xf6 | 0xd6 | 0x15 | 0x35
        | 0x55 | 0x75 | 0xd5 | 0xf5 => Some((row[1] + row[4]) & 255),
        0xa1 | 0x81 | 0x61 | 0xe1 | 0xc1 | 0x21 | 0x01 | 0x41 => {
            let ptr = (row[1] + row[4]) & 255;
            let byte = |a| if a == row[8] { row[9] } else { 0 };
            Some(byte(ptr) + 256 * byte((ptr + 1) & 255))
        }
        0xb1 | 0x91 | 0x71 | 0xf1 | 0xd1 | 0x31 | 0x11 | 0x51 => {
            let byte = |a| if a == row[8] { row[9] } else { 0 };
            Some((byte(row[1]) + 256 * byte((row[1] + 1) & 255)).wrapping_add(row[5]))
        }
        0x2c | 0x0e | 0x2e | 0x4e | 0x6e | 0xee | 0xce | 0xec | 0xcc | 0x6c | 0xad | 0xae
        | 0xac | 0x8d | 0x8e | 0x8c | 0x6d | 0xed | 0xcd | 0x2d | 0x0d | 0x4d => {
            Some(row[1] + 256 * row[2])
        }
        0xbd | 0x9d | 0xbc | 0x1e | 0x3e | 0x5e | 0x7e | 0xfe | 0xde | 0x1d | 0x3d | 0x5d
        | 0x7d | 0xdd | 0xfd => Some((row[1] + 256 * row[2]).wrapping_add(row[4])),
        0xb9 | 0x99 | 0xbe | 0x19 | 0x39 | 0x59 | 0x79 | 0xd9 | 0xf9 => {
            Some((row[1] + 256 * row[2]).wrapping_add(row[5]))
        }
        _ => None,
    };
    if addr.is_some_and(|a| a > 0x7ff) {
        return Err("effective address must be canonical work RAM ($0000-$07FF)".into());
    }
    Ok(row)
}

fn run_case(row: &[u16; 17]) -> Result<[u16; 7], String> {
    let mut rom = vec![0; 16 + 32768 + 8192];
    rom[..4].copy_from_slice(b"NES\x1a");
    rom[4] = 2;
    rom[5] = 1;
    rom[16..19].copy_from_slice(&[row[0] as u8, row[1] as u8, row[2] as u8]);
    rom[16 + 0x7ffc] = 0;
    rom[16 + 0x7ffd] = 0x80;
    let mut deck = ControlDeck::with_config(Config::default().with_sram_dir(None));
    deck.load_rom("cpucheck", &mut Cursor::new(rom))
        .map_err(|e| e.to_string())?;
    let bus = deck.bus_mut();
    bus.wram_mut().fill(0);
    if !bus.poke(row[8], row[9] as u8) {
        return Err("could not initialize memory".into());
    }
    let cpu = &mut bus.cpu;
    cpu.pc = 0x8000;
    cpu.acc = row[3] as u8;
    cpu.x = row[4] as u8;
    cpu.y = row[5] as u8;
    cpu.status = Status::from_bits_retain(row[6] as u8);
    cpu.sp = row[7] as u8;
    deck.clock_instr().map_err(|e| e.to_string())?;
    let bus = deck.bus_mut();
    let cpu = &bus.cpu;
    Ok([
        cpu.pc,
        cpu.acc.into(),
        cpu.x.into(),
        cpu.y.into(),
        cpu.status.bits().into(),
        cpu.sp.into(),
        bus.peek(row[8]).into(),
    ])
}

fn check(input: impl BufRead) -> Result<(), String> {
    let mut lines = input.lines();
    let header = lines
        .next()
        .ok_or("missing header")?
        .map_err(|e| e.to_string())?;
    if header != HEADER {
        return Err("invalid TSV header".into());
    }
    let mut counts = BTreeMap::<u8, usize>::new();
    let mut failures = 0;
    let mut inputs = BTreeSet::new();
    for (n, line) in lines.enumerate() {
        let line = line.map_err(|e| format!("line {}: {e}", n + 2))?;
        let row = parse_row(&line).map_err(|e| format!("line {}: {e}", n + 2))?;
        if !inputs.insert(row[..10].to_vec()) {
            return Err(format!("line {}: duplicate input case", n + 2));
        }
        *counts.entry(row[0] as u8).or_default() += 1;
        let got = run_case(&row).map_err(|e| format!("line {}: {e}", n + 2))?;
        for (i, name) in [
            "out_pc",
            "out_a",
            "out_x",
            "out_y",
            "out_p",
            "out_sp",
            "out_memvalue",
        ]
        .iter()
        .enumerate()
        {
            if got[i] != row[10 + i] {
                eprintln!(
                    "line {} opcode ${:02X} {name}: formal={} tetanes={}",
                    n + 2,
                    row[0],
                    row[10 + i],
                    got[i]
                );
                failures += 1;
            }
        }
    }
    let missing: Vec<_> = OPCODES
        .iter()
        .filter(|op| !counts.contains_key(op))
        .map(|op| format!("${op:02X}"))
        .collect();
    for (opcode, count) in &counts {
        println!("${opcode:02X}\t{count}");
    }
    println!(
        "total\t{}\nmismatched fields\t{failures}",
        counts.values().sum::<usize>()
    );
    for required in include_str!("../required-inputs.tsv").lines() {
        let values: Vec<u16> = required
            .split('\t')
            .map(|value| value.parse().expect("valid checked-in case manifest"))
            .collect();
        if !inputs.contains(&values) {
            return Err(format!("missing required input case: {required}"));
        }
    }
    if !missing.is_empty() {
        return Err(format!("missing opcode cases: {}", missing.join(", ")));
    }
    if failures != 0 {
        return Err(format!("{failures} mismatched fields"));
    }
    Ok(())
}

fn main() -> ExitCode {
    match check(io::stdin().lock()) {
        Ok(()) => ExitCode::SUCCESS,
        Err(e) => {
            eprintln!("cpucheck: {e}");
            ExitCode::FAILURE
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn executes_immediate_load_and_preserves_other_state() {
        let row =
            parse_row("169\t128\t0\t7\t8\t9\t33\t253\t16\t12\t32770\t128\t8\t9\t161\t253\t12")
                .unwrap();
        assert_eq!(run_case(&row).unwrap(), row[10..]);
    }

    #[test]
    fn rejects_invalid_inputs() {
        assert!(parse_row("2\t0\t0\t0\t0\t0\t32\t253\t16\t0\t0\t0\t0\t0\t0\t0\t0").is_err());
        assert!(parse_row("169\t0\t0\t0\t0\t0\t32\t253\t8192\t0\t0\t0\t0\t0\t0\t0\t0").is_err());
        assert!(check(io::Cursor::new("wrong header\n")).is_err());
        assert!(check(io::Cursor::new(format!("{HEADER}\n"))).is_err());
    }
}
