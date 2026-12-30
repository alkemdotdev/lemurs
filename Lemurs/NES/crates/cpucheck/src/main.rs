use ariadne::{Config, IndexType, Label, Report, ReportKind, Source};
use chumsky::prelude::*;
use lemurs_nes_cpucheck::nrom::Nrom256;
use sha2::{Digest, Sha256};
use std::{
    collections::BTreeSet,
    io::{self, Read},
    process::ExitCode,
    str::FromStr,
};
use tetanes_core::cpu::{
    Cpu, Status,
    instr::{AddrMode, Instr},
};

const HEADER: &str = "opcode,arg1,arg2,a,x,y,p,sp,memaddr,memvalue,out_pc,out_a,out_x,out_y,out_p,out_sp,out_memvalue";
const SNAPSHOT: &str = include_str!("../../../CPUExamples.sha256");
const LAST_RAM: u16 = 0x07ff;

#[derive(Debug, Clone, Copy, PartialEq, Eq, PartialOrd, Ord)]
struct Registers {
    a: u8,
    x: u8,
    y: u8,
    p: u8,
    sp: u8,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, PartialOrd, Ord)]
struct Input {
    instruction: [u8; 3],
    regs: Registers,
    address: u16,
    value: u8,
}

impl Input {
    /// Validate memory accesses against the addressing mode from the independent decoder.
    fn effective_address(self) -> Option<u16> {
        let [opcode, lo, hi] = self.instruction;
        let Registers { x, y, .. } = self.regs;
        let word = u16::from_le_bytes([lo, hi]);
        let byte = |a: u8| {
            if u16::from(a) == self.address {
                self.value
            } else {
                0
            }
        };
        let pointer = |a: u8| u16::from_le_bytes([byte(a), byte(a.wrapping_add(1))]);
        use AddrMode::*;
        let op = Cpu::INSTR_REF[usize::from(opcode)];
        Some(match op.addr_mode {
            ZP0 => lo.into(),
            ZPX => lo.wrapping_add(x).into(),
            ZPY => lo.wrapping_add(y).into(),
            ABS if op.instr == Instr::JMP => return None, // JMP's destination is not a data read.
            ABS | IND => word,
            ABX | ABXW => word.wrapping_add(x.into()),
            ABY | ABYW => word.wrapping_add(y.into()),
            IDX => pointer(lo.wrapping_add(x)),
            IDY | IDYW => pointer(lo).wrapping_add(y.into()),
            ACC | IMP | IMM | REL | OTH => return None,
        })
    }
}

#[derive(Debug, PartialEq, Eq)]
struct Output {
    pc: u16,
    regs: Registers,
    value: u8,
}

type Error<'a> = extra::Err<Rich<'a, char>>;

fn number<'a, T: FromStr>(name: &'static str) -> impl Parser<'a, &'a str, T, Error<'a>> {
    text::digits(10)
        .to_slice()
        .labelled(name)
        .try_map(move |s: &str, span| {
            s.parse()
                .map_err(|_| Rich::custom(span, format!("expected {name}")))
        })
}

/// The exchange format is numeric CSV: no quoting, whitespace or empty cells.
fn row<'a>() -> impl Parser<'a, &'a str, (Input, Output), Error<'a>> {
    let byte = || number::<u8>("an integer from 0 to 255");
    let word = || number::<u16>("an integer from 0 to 65535");
    let field = || byte().then_ignore(just(','));
    let registers = || {
        group((field(), field(), field(), field(), field())).map(|(a, x, y, p, sp)| Registers {
            a,
            x,
            y,
            p,
            sp,
        })
    };
    let input = group((
        field(),
        field(),
        field(),
        registers(),
        word().then_ignore(just(',')),
        field(),
    ))
    .try_map(|(opcode, lo, hi, regs, address, value), span| {
        let input = Input {
            instruction: [opcode, lo, hi],
            regs,
            address,
            value,
        };
        if regs.p & (Status::B | Status::U).bits() != Status::U.bits() {
            return Err(Rich::custom(span, "status requires U=1 and B=0"));
        }
        if address > LAST_RAM || input.effective_address().is_some_and(|a| a > LAST_RAM) {
            return Err(Rich::custom(
                span,
                "observed and effective addresses must be in $0000–$07FF",
            ));
        }
        Ok(input)
    });
    let output = group((word().then_ignore(just(',')), registers(), byte()))
        .map(|(pc, regs, value)| Output { pc, regs, value });
    input.then(output)
}

/// Match a single invalid cell to its header. A whole-row constraint can
/// involve several fields, so it must not blame the first column alone.
fn column_at(csv: &str, span: std::ops::Range<usize>) -> Option<&'static str> {
    let (_, prefix) = csv.get(..span.start)?.rsplit_once('\n')?;
    if csv.get(span)?.contains([',', '\n', '\r']) {
        return None;
    }
    HEADER.split(',').nth(prefix.matches(',').count())
}

fn parse(csv: &str) -> Result<Vec<(Input, Output)>, String> {
    let parser = just(HEADER).then_ignore(text::newline()).ignore_then(
        row()
            .separated_by(text::newline())
            .at_least(1)
            .allow_trailing()
            .collect::<Vec<_>>(),
    );
    parser.parse(csv).into_result().map_err(|errors| {
        let e = &errors[0];
        let span = ("cpu-examples.csv", e.span().into_range());
        let heading = match column_at(csv, span.1.clone()) {
            Some(field) => format!("invalid CPU example in column `{field}`"),
            None => "invalid CPU example".to_owned(),
        };
        let mut report = Vec::new();
        Report::build(ReportKind::Error, span.clone())
            .with_config(
                Config::default()
                    .with_color(false)
                    .with_index_type(IndexType::Byte),
            )
            .with_message(heading)
            .with_label(Label::new(span).with_message(e.to_string()))
            .finish()
            .write(("cpu-examples.csv", Source::from(csv)), &mut report)
            .expect("writing to memory cannot fail");
        String::from_utf8_lossy(&report).into_owned()
    })
}

fn run_case(input: Input) -> Result<Output, String> {
    let mut deck = Nrom256::program(&input.instruction)?.load("cpucheck")?;
    let bus = deck.bus_mut();
    bus.wram_mut().fill(0);
    if !bus.poke(input.address, input.value) {
        return Err("could not initialize memory".into());
    }
    let cpu = &mut bus.cpu;
    cpu.pc = Nrom256::START;
    cpu.acc = input.regs.a;
    cpu.x = input.regs.x;
    cpu.y = input.regs.y;
    cpu.status = Status::from_bits_retain(input.regs.p);
    cpu.sp = input.regs.sp;
    deck.clock_instr().map_err(|e| e.to_string())?;
    let bus = deck.bus_mut();
    let cpu = &bus.cpu;
    Ok(Output {
        pc: cpu.pc,
        regs: Registers {
            a: cpu.acc,
            x: cpu.x,
            y: cpu.y,
            p: cpu.status.bits(),
            sp: cpu.sp,
        },
        value: bus.peek(input.address),
    })
}

fn check(csv: &str) -> Result<(), String> {
    let rows = parse(csv)?;
    let mut inputs = BTreeSet::new();
    let mut opcodes = BTreeSet::new();
    for (i, (input, _)) in rows.iter().enumerate() {
        if !inputs.insert(*input) {
            return Err(format!("line {}: duplicate input case", i + 2));
        }
        opcodes.insert(input.instruction[0]);
    }
    // Pin coverage before running any unrecognized input against the emulator.
    if hex::encode(Sha256::digest(csv.as_bytes())) != SNAPSHOT.trim() {
        return Err(format!(
            "missing or changed example: CSV differs from the reviewed snapshot ({} inputs, {} opcodes)",
            inputs.len(),
            opcodes.len()
        ));
    }
    for (i, (input, expected)) in rows.into_iter().enumerate() {
        let line = i + 2;
        let got = run_case(input).map_err(|e| format!("line {line}: {e}"))?;
        if got != expected {
            return Err(format!(
                "line {line} opcode ${:02X}: Lean {expected:?}, TetaNES {got:?}",
                input.instruction[0]
            ));
        }
    }
    println!(
        "{} cases, {} opcodes, 0 mismatched fields",
        inputs.len(),
        opcodes.len()
    );
    Ok(())
}

fn main() -> ExitCode {
    let mut csv = String::new();
    // A complete CSV fits in 10 KiB. Bound malformed input before parsing.
    let result = io::stdin()
        .take(65537)
        .read_to_string(&mut csv)
        .map_err(|e| e.to_string())
        .and_then(|n| {
            if n > 65536 {
                return Err("CPU examples exceed 64KiB".into());
            }
            check(&csv)
        });
    match result {
        Ok(()) => ExitCode::SUCCESS,
        Err(e) => {
            eprintln!("lemurs-nes-cpucheck: {e}");
            ExitCode::FAILURE
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    const LOAD: &str = "169,128,0,7,8,9,33,253,16,12,32770,128,8,9,161,253,12";

    #[test]
    fn immediate_load_preserves_other_state() {
        let (input, expected) = row().parse(LOAD).into_result().unwrap();
        assert_eq!(run_case(input).unwrap(), expected);
    }

    #[test]
    fn reports_bad_bytes_at_their_position() {
        for value in ["256", "999999", "-1", "1.0", "÷", ""] {
            let csv = format!(
                "{HEADER}\n{LOAD}\n{}",
                LOAD.replace("128,0", &format!("{value},0"))
            );
            let error = parse(&csv).unwrap_err();
            assert!(error.contains("cpu-examples.csv:3:"), "{error}");
        }
    }

    #[test]
    fn labels_every_overflow_with_the_exact_input_or_output_header() {
        for (i, name) in HEADER.split(',').enumerate() {
            let mut cells = LOAD.split(',').collect::<Vec<_>>();
            let limit = if matches!(name, "memaddr" | "out_pc") {
                65535
            } else {
                255
            };
            cells[i] = if limit == 255 { "256" } else { "65536" };
            let csv = format!("{HEADER}\n{LOAD}\n{}", cells.join(","));
            let error = parse(&csv).unwrap_err();
            assert!(error.contains(&format!("column `{name}`")), "{error}");
            assert!(error.contains(&format!("from 0 to {limit}")), "{error}");
        }
    }

    #[test]
    fn header_and_row_errors_do_not_implicate_the_first_field() {
        for csv in [
            format!("wrong\n{LOAD}"),
            format!("{HEADER}\n{}", LOAD.replace(",33,", ",16,")),
        ] {
            let error = parse(&csv).unwrap_err();
            assert!(!error.contains("column `opcode`"), "{error}");
        }
    }

    #[test]
    fn rejects_incorrect_headers_missing_cells_and_out_of_range_words() {
        for text in [
            format!("wrong\n{LOAD}"),
            format!("{HEADER}\n"),
            format!("{HEADER}\n{LOAD},1"),
            format!("{HEADER}\n{}", LOAD.trim_end_matches(",12")),
            format!("{HEADER}\n{}", LOAD.replace("32770", "65536")),
            format!("{HEADER}\n{}", LOAD.replace(",33,", ",16,")),
            format!("{HEADER}\n{}", LOAD.replace(",16,", ",2048,")),
            format!("{HEADER}\n{}", LOAD.replace("169,128,0", "173,0,32")),
        ] {
            assert!(parse(&text).is_err(), "{text}");
        }
    }

    #[test]
    fn rejects_duplicate_inputs_even_with_different_outputs() {
        let csv = format!("{HEADER}\n{LOAD}\n{}", LOAD.replace("32770", "32769"));
        assert!(check(&csv).unwrap_err().contains("duplicate input"));
    }

    #[test]
    fn rejects_a_short_or_replaced_suite() {
        let short = format!("{HEADER}\n{LOAD}\n");
        assert!(check(&short).unwrap_err().contains("missing or changed"));
        assert!(check(&short.replace("169,", "2,")).is_err());
    }
}
