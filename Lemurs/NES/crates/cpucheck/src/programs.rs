//! Compare NES programs at instruction boundaries against TetaNES.

use crate::{Case, State, Step, execute, nrom::Nrom256};
use anyhow::{Context, Result, bail, ensure};
use std::path::Path;
use tetanes_core::{control_deck::ControlDeck, cpu::Status};

const FLAGS: u8 = 0xcf; // N V - - D I Z C. Bits 4 and 5 belong to stacked status.
const START: u16 = 0x80fd; // A first-instruction branch can cross a page.

// JSR $e004 / RTS, then ROL A / ADC $20 / RTS. Only JSR and RTS touch
// the stack inside the routines, even when the return addresses wrap.
const ROUTINES: [u8; 8] = [0x20, 0x04, 0xe0, 0x60, 0x2a, 0x65, 0x20, 0x60];
const POINTERS: [u8; 4] = [0x02, 0x40, 0x7f, 0xff];

// SplitMix64. Keep generation independent of host word size and library versions.
struct Rng(u64);

impl Rng {
    fn byte(&mut self) -> u8 {
        self.0 = self.0.wrapping_add(0x9e37_79b9_7f4a_7c15);
        let mut z = self.0;
        z = (z ^ (z >> 30)).wrapping_mul(0xbf58_476d_1ce4_e5b9);
        z = (z ^ (z >> 27)).wrapping_mul(0x94d0_49bb_1331_11eb);
        (z ^ (z >> 31)) as u8
    }

    fn pick(&mut self, choices: &[u8]) -> u8 {
        choices[usize::from(self.byte()) % choices.len()]
    }

    fn operand(&mut self) -> u8 {
        if self.byte() & 1 == 0 {
            self.pick(&[0, 1, 0x7f, 0x80, 0xfe, 0xff])
        } else {
            self.byte()
        }
    }
}

fn generate(seed: u64, steps: usize) -> Case {
    let mut rng = Rng(seed);
    let initial = State {
        pc: START,
        s: rng.operand(),
        a: rng.operand(),
        x: rng.operand(),
        y: rng.operand(),
        p: (rng.byte() & FLAGS) | 0x20,
    };
    let mut ram: Vec<_> = (0..0x800).map(|addr| (addr, rng.byte())).collect();
    // Keep pointer bytes outside the writable zero-page range ($20..$3f).
    // Even after adding Y, all targets remain in canonical work RAM.
    for (ptr, address) in POINTERS
        .into_iter()
        .zip([0x02fdu16, 0x0300, 0x06ff, 0x04ff])
    {
        let [lo, hi] = address.to_le_bytes();
        ram[usize::from(ptr)].1 = lo;
        ram[usize::from(ptr.wrapping_add(1))].1 = hi;
    }
    ram.push((Nrom256::START, 0)); // Wrong-page read on a taken branch at START.
    ram.extend((0xe000..).zip(ROUTINES));
    // Each group executes at least once and skips no other group. Keep a
    // page of lookahead for dummy reads, including the wrong-page read of
    // a backward branch. Even (4096 + 256) groups of 5 bytes end below $e000.
    let groups = steps + 256;
    let mut code = Vec::with_capacity(5 * groups);
    for _ in 0..groups {
        let arg = rng.operand();
        match rng.byte() % 16 {
            0..=1 => code.extend([
                rng.pick(&[
                    0x69, 0xe9, 0xc9, 0xe0, 0xc0, 0x29, 0x09, 0x49, 0xa9, 0xa2, 0xa0,
                ]),
                arg,
            ]),
            // LDX #2..5 / DEX / BNE back to DEX.
            2 => code.extend([0xa2, 2 + (arg & 3), 0xca, 0xd0, 0xfd]),
            3 => code.push(rng.pick(&[0x18, 0x38, 0x58, 0x78, 0xb8, 0xd8, 0xf8])),
            4 => code.push(rng.pick(&[0x08, 0x28, 0x48, 0x68, 0x9a, 0xba])),
            5 => code.push(rng.pick(&[0x88, 0x8a, 0x98, 0xa8, 0xaa, 0xc8, 0xca, 0xe8])),
            6 => code.push(rng.pick(&[0x0a, 0x2a, 0x4a, 0x6a])),
            7 => code.extend([
                rng.pick(&[0x10, 0x30, 0x50, 0x70, 0x90, 0xb0, 0xd0, 0xf0]),
                1,
                rng.pick(&[0x18, 0x38, 0xc8, 0xca]),
            ]),
            8..=9 => code.extend([
                rng.pick(&[
                    0x24, 0x85, 0x86, 0x84, 0xa5, 0x65, 0xe5, 0x06, 0x26, 0x46, 0x66, 0xc6, 0xe6,
                ]),
                0x20 | (arg & 0x1f),
            ]),
            10 => code.extend([rng.pick(&[0xb5, 0xb6, 0x75, 0xf5, 0xd5]), arg]),
            11 => code.extend([
                0xa2,
                arg,
                rng.pick(&[0xa1, 0x81, 0x61, 0xe1]),
                rng.pick(&POINTERS).wrapping_sub(arg),
            ]),
            12 => code.extend([
                rng.pick(&[0xb1, 0x91, 0x71, 0xf1, 0xd1]),
                rng.pick(&POINTERS),
            ]),
            13 => code.extend([0x20, rng.pick(&[0x00, 0x04]), 0xe0]),
            _ => code.extend([
                rng.pick(&[
                    0x9d, 0x99, 0xbd, 0xb9, 0x7d, 0xf9, 0x1e, 0x3e, 0x5e, 0x7e, 0xde, 0xfe,
                ]),
                arg,
                rng.pick(&[2, 4, 6]),
            ]),
        }
    }
    ram.extend((START..).zip(code));
    Case { initial, ram }
}

fn cartridge(case: &Case) -> Result<ControlDeck> {
    let mut rom = Nrom256::new(case.initial.pc).map_err(anyhow::Error::msg)?;
    let mut wram = [0; 0x800];
    for &(addr, byte) in &case.ram {
        match addr {
            0..=0x7ff => wram[usize::from(addr)] = byte,
            _ => rom.write_prg(addr, &[byte]).map_err(anyhow::Error::msg)?,
        }
    }
    let mut deck = rom.load("random").map_err(anyhow::Error::msg)?;
    *deck.wram_mut() = wram;
    let cpu = &mut deck.bus_mut().cpu;
    let state = &case.initial;
    cpu.pc = state.pc;
    cpu.sp = state.s;
    cpu.acc = state.a;
    cpu.x = state.x;
    cpu.y = state.y;
    cpu.status = Status::from_bits_retain(state.p);
    Ok(deck)
}

const DEFAULT: &[&str] = &["pc", "s", "a", "x", "y", "p", "cycles", "ram"];

struct Fields<'a> {
    names: Vec<&'a str>,
    flags: u8,
}

impl<'a> Fields<'a> {
    fn parse(fields: &'a [String]) -> Result<Self> {
        let names = if fields.is_empty() {
            DEFAULT.to_vec()
        } else {
            fields.iter().map(String::as_str).collect()
        };
        let mut flags = 0;
        for &name in &names {
            flags |= match name {
                "p" => FLAGS,
                "c" => 1,
                "z" => 2,
                "i" => 4,
                "d" => 8,
                "v" => 64,
                "n" => 128,
                "pc" | "s" | "sp" | "a" | "x" | "y" | "cycles" | "ram" => 0,
                _ => bail!(
                    "unknown random field {name:?}, choose pc,s,sp,a,x,y,p,c,z,i,d,v,n,cycles,ram"
                ),
            };
        }
        Ok(Self { names, flags })
    }
}

fn compare(case: &Case, seed: u64, trace: &[Step], fields: &Fields<'_>) -> Result<()> {
    let has = |name| fields.names.contains(&name);
    let args = if fields.names == DEFAULT {
        String::new()
    } else {
        format!(" --field {}", fields.names.join(" --field "))
    };
    let mut deck = cartridge(case)?;
    let mut ram = *deck.wram();
    for (i, step) in trace.iter().enumerate() {
        let pc = deck.bus().cpu.pc;
        let opcode = deck.bus().peek(pc);
        let cycles = deck.bus().cpu.cycle;
        let prefix = i + 1;
        let replay = || {
            format!(
                "step {prefix}, PC ${pc:04X}, opcode ${opcode:02X}\n\
                 cargo lemurs difftest random \
                 --seed {seed} --programs 1 --steps {prefix}{args}"
            )
        };
        deck.clock_instr().with_context(replay)?;
        let cpu = &deck.bus().cpu;
        let elapsed = cpu.cycle - cycles;
        ensure!(!step.halted, "{}\nLean halted unexpectedly", replay());
        let state = &step.state;
        for (name, selected, lean, reference) in [
            ("pc", has("pc"), state.pc, cpu.pc),
            ("s", has("s") || has("sp"), state.s.into(), cpu.sp.into()),
            ("a", has("a"), state.a.into(), cpu.acc.into()),
            ("x", has("x"), state.x.into(), cpu.x.into()),
            ("y", has("y"), state.y.into(), cpu.y.into()),
            (
                "p",
                true,
                (state.p & fields.flags).into(),
                (cpu.status.bits() & fields.flags).into(),
            ),
        ] {
            ensure!(
                !selected || lean == reference,
                "{}\n{name} Lean ${lean:02X} TetaNES ${reference:02X}",
                replay()
            );
        }
        ensure!(
            !has("cycles") || step.bus.len() == elapsed as usize,
            "{}\nLean {} cycles TetaNES {elapsed} cycles",
            replay(),
            step.bus.len()
        );
        for &(addr, _, write) in &step.bus {
            ensure!(
                addr < 0x800 || (!write && addr >= Nrom256::START),
                "{}\nLean accessed unmapped memory or wrote PRG at ${addr:04X}",
                replay()
            );
            ensure!(
                step.post.iter().any(|&(a, _)| a == addr),
                "{}\nmissing post-step memory at ${addr:04X}",
                replay()
            );
        }
        // A correct write cycle does not guarantee that the memory changed.
        for &(addr, value) in &step.post {
            if addr < 0x800 {
                ram[usize::from(addr)] = value;
            }
        }
        if has("ram") && ram != *deck.wram() {
            for (addr, (actual, expected)) in ram.iter().zip(deck.wram()).enumerate() {
                if actual != expected {
                    bail!(
                        "{}\nRAM ${addr:04X} Lean ${actual:02X} TetaNES ${expected:02X}",
                        replay()
                    );
                }
            }
        }
    }
    Ok(())
}

/// Run independent programs. The seed of program zero is the requested seed.
pub fn check(
    oracle: &Path,
    seed: u64,
    programs: usize,
    steps: usize,
    fields: &[String],
) -> Result<()> {
    let fields = Fields::parse(fields)?;
    ensure!(programs > 0, "expected at least one program");
    ensure!((1..=4096).contains(&steps), "expected 1..=4096 steps");
    for i in 0..programs {
        let program_seed = seed.wrapping_add(i as u64);
        let case = generate(program_seed, steps);
        let trace = execute(oracle, &case, steps, false)
            .with_context(|| format!("program {i}, seed {program_seed}, {steps} steps"))?;
        compare(&case, program_seed, &trace, &fields)
            .with_context(|| format!("batch seed {seed}, program {i}, seed {program_seed}"))?;
        ensure!(
            trace.len() == steps,
            "seed {program_seed} returned {} of {steps} steps",
            trace.len()
        );
    }
    println!(
        "Lean matched TetaNES 1.0.0 (seed={seed} programs={programs} steps={steps} fields={})",
        fields.names.join(",")
    );
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn reproduces_prefix_and_stays_in_prg() -> Result<()> {
        let short = generate(24, 8);
        let long = generate(24, 4096);
        assert_eq!(short.initial, long.initial);
        assert!(long.ram.starts_with(&short.ram));
        let mut deck = cartridge(&long)?;
        // Seed 24 opens with BVS +1 at $80fd and V set.
        assert_eq!(deck.bus().peek(START), 0x70);
        let cycle = deck.bus().cpu.cycle;
        deck.clock_instr()?;
        assert_eq!(deck.bus().cpu.pc, 0x8100);
        assert_eq!(deck.bus().cpu.cycle - cycle, 4);
        let mut returns = Vec::new();
        let mut nested = false;
        let mut backward = false;
        let mut pointers = [false; POINTERS.len()];
        for _ in 1..4096 {
            let cpu = &deck.bus().cpu;
            let pc = cpu.pc;
            assert!((START..0xd0fd).contains(&pc) || (0xe000..0xe008).contains(&pc));
            let opcode = deck.bus().peek(pc);
            match opcode {
                0x20 => {
                    returns.push((pc + 3, cpu.sp));
                    nested |= returns.len() == 2;
                    assert!(returns.len() <= 2);
                }
                0xb1 | 0x91 | 0x71 | 0xf1 | 0xd1 => {
                    let ptr = deck.bus().peek(pc + 1);
                    pointers[POINTERS.iter().position(|&p| p == ptr).unwrap()] = true;
                }
                _ => {}
            }
            deck.clock_instr()?;
            let cpu = &deck.bus().cpu;
            if opcode == 0x60 {
                assert_eq!(returns.pop(), Some((cpu.pc, cpu.sp)));
            } else if cpu.pc < pc && opcode != 0x20 {
                assert_eq!(opcode, 0xd0);
                assert_eq!(cpu.pc, pc - 1);
                backward = true;
            }
        }
        assert!(nested && backward && pointers.into_iter().all(|used| used));
        Ok(())
    }

    #[test]
    fn checks_physical_flags_cycles_and_stack_write_at_first_difference() -> Result<()> {
        let case = Case {
            initial: State {
                pc: START,
                s: 0,
                a: 42,
                x: 0,
                y: 0,
                p: 0x20,
            },
            ram: vec![(START, 0x38), (START + 1, 0x48)], // SEC, PHA
        };
        let mut trace = [
            Step {
                halted: false,
                state: State {
                    pc: START + 1,
                    p: 1,
                    ..case.initial.clone()
                },
                bus: vec![(START, 0x38, false), (START + 1, 0x48, false)],
                post: vec![(START, 0x38), (START + 1, 0x48)],
            },
            Step {
                halted: false,
                state: State {
                    pc: START + 2,
                    s: 255,
                    p: 0x31,
                    ..case.initial.clone()
                },
                bus: vec![
                    (START + 1, 0x48, false),
                    (START + 2, 0, false),
                    (0x100, 42, true),
                ],
                post: vec![(START + 1, 0x48), (START + 2, 0), (0x100, 42)],
            },
        ];
        let all = Fields::parse(&[])?;
        compare(&case, 99, &trace, &all)?;
        trace[1].post.pop();
        let missing = compare(&case, 99, &trace, &all).unwrap_err().to_string();
        assert!(missing.contains("missing post-step memory at $0100"));
        // The PHA cycle still reports $2A, but the bus retained $29.
        trace[1].post.push((0x100, 41));
        let failure = compare(&case, 99, &trace, &all).unwrap_err().to_string();
        assert!(failure.contains("--seed 99 --programs 1 --steps 2"));
        assert!(failure.contains("RAM $0100 Lean $29 TetaNES $2A"));
        trace[0].bus.push((START + 1, 0x48, false));
        let err = compare(&case, 99, &trace, &all).unwrap_err().to_string();
        assert!(err.contains("--steps 1"));
        assert!(err.contains("3 cycles"));
        trace[0].bus.pop();
        trace[0].state.p = 0;
        let failure = compare(&case, 99, &trace, &all).unwrap_err().to_string();
        assert!(failure.contains("--steps 1"));
        assert!(failure.contains("p Lean $00 TetaNES $01"));

        compare(
            &case,
            99,
            &trace,
            &Fields::parse(&["pc".into(), "z".into()])?,
        )?;
        let names = ["ram".into(), "z".into()];
        let failure = compare(&case, 99, &trace, &Fields::parse(&names)?)
            .unwrap_err()
            .to_string();
        assert!(failure.contains("--steps 2 --field ram --field z"));
        assert!(Fields::parse(&["unknown".into()]).is_err());
        Ok(())
    }
}
