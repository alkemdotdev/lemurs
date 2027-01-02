//! Compare the calm executor with the Lean CPU on the cases that also check the
//! precise one. Lean ran them on 64 KiB of flat memory. Each byte holds the low
//! half of its address, mixed with a seed.
use super::{Interrupts, Memory, Registers, Reply, WorkRam, run};
use crate::cpu::{Bus, CPU_CASES, Cpu, tests::Case};

const WRITE: u32 = 1 << 24;

/// An access from a Lean trace.
#[derive(Clone, Copy, Debug, PartialEq)]
struct Access {
    write: bool,
    addr: u16,
    value: u8,
}

impl From<u32> for Access {
    fn from(word: u32) -> Self {
        Self {
            write: word & WRITE != 0,
            addr: (word >> 8) as u16,
            value: word as u8,
        }
    }
}

/// A register access with its time and the byte that the bus held before it.
type Visit = (Access, i32, u8);

/// The address space of the console, with a memory cell behind each register.
#[derive(Clone)]
struct Console {
    seed: u8,
    memory: Box<Memory>,
    work_ram: Vec<u8>,
    visits: Vec<Visit>,
    nmi: bool,
}

impl Console {
    fn new(case: &Case) -> Self {
        let byte = |addr: usize| addr as u8 ^ case.seed;
        let mut memory: Vec<u8> = (0..size_of::<Memory>()).map(byte).collect();
        // Nobody may look between work RAM and ROM, or past the end.
        memory[0x800..0x8000].fill(0xbb);
        memory[0x1_0000..].fill(0xbb);
        let mut console = Self {
            seed: case.seed,
            memory: memory.try_into().unwrap(),
            work_ram: (0..0x2000).map(byte).collect(),
            visits: vec![],
            nmi: false,
        };
        *console.cell(case.initial.pc).expect("code in memory") = case.op;
        console
    }

    fn cell(&mut self, addr: u16) -> Option<&mut u8> {
        match addr {
            0..=0x1fff => Some(&mut self.memory[usize::from(addr & 0x7ff)]),
            0x6000..=0x7fff => Some(&mut self.work_ram[usize::from(addr - 0x6000)]),
            0x8000.. => Some(&mut self.memory[usize::from(addr)]),
            _ => None,
        }
    }

    /// Apply a Lean trace to this memory. Return false if an address repeats in
    /// the console but not in flat memory, so that Lean read another byte.
    fn replay(&mut self, trace: &[Access]) -> bool {
        trace.iter().all(|access| {
            let (seed, rom) = (self.seed, access.addr >= 0x8000);
            match self.cell(access.addr) {
                Some(cell) if access.write && !rom => *cell = access.value,
                Some(cell) if !access.write => return *cell == access.value,
                None if !access.write => return access.addr as u8 ^ seed == access.value,
                _ => {}
            }
            true
        })
    }
}

/// Reads and writes of the executor that did not go to work RAM or ROM.
impl Registers for Console {
    fn read(&mut self, addr: u16, left: i32, open: u8) -> Reply {
        let value = addr as u8 ^ self.seed;
        let write = false;
        self.visits
            .push((Access { write, addr, value }, left, open));
        let left = left - 1;
        Reply { value, left }
    }
    fn skip_polls(&mut self, _: i32, _: u8, _: i32) -> i32 {
        unreachable!("a single instruction never repeats")
    }
    fn write(&mut self, _: &mut Memory, addr: u16, value: u8, left: i32, open: u8) -> i32 {
        let write = true;
        self.visits
            .push((Access { write, addr, value }, left, open));
        left - 1
    }
}

/// The precise CPU enters an interrupt on the same memory.
impl Bus for Console {
    fn read(&mut self, addr: u16) -> u8 {
        self.cell(addr).map_or(0, |cell| *cell)
    }
    fn read_held(&mut self, _: u16, _: u16) -> bool {
        unreachable!("an interrupt never indexes")
    }
    fn write(&mut self, addr: u16, value: u8) {
        *self.cell(addr).expect("the stack") = value;
    }
    fn pending_nmi(&self) -> bool {
        self.nmi
    }
}

/// Run for `cycles`. Eight of them leave room for a single instruction.
fn step(
    case: &Case,
    console: &mut Console,
    interrupts: &mut Interrupts,
    cycles: i32,
) -> (Cpu, i32, u8) {
    let mut cpu = case.initial;
    let (mut memory, mut bytes) = (console.memory.clone(), console.work_ram.clone());
    let work_ram = WorkRam {
        bytes: &mut bytes,
        writable: true,
    };
    let (left, open) = run(&mut cpu, &mut memory, work_ram, console, cycles, interrupts);
    (console.memory, console.work_ram) = (memory, bytes);
    (cpu, cycles - left, open)
}

/// A device sees this access. Writing to ROM reaches the mapper.
fn is_visible(access: &Access) -> bool {
    matches!(access.addr, 0x2000..=0x5fff) || access.write && access.addr >= 0x8000
}

#[test]
fn every_calm_instruction_matches_lean() {
    let (mut ran, mut visited, mut stopped, mut served) = ([0; 256], 0, 0, 0);
    for case in CPU_CASES {
        let label = format!("opcode ${:02x} from {:x?}", case.op, case.initial);
        let trace: Vec<Access> = case.trace.iter().map(|&word| word.into()).collect();
        let (last, earlier) = trace.split_last().unwrap();
        let before = Console::new(case);
        let mut expected = before.clone();
        if !expected.replay(&trace) {
            continue;
        }
        let mut console = before.clone();
        let (cpu, cycles, open) = step(case, &mut console, &mut Interrupts::default(), 8);

        // BRK and JAM stay with the precise executor. So does an instruction
        // whose bytes, or the one after them, could come from a register. Only
        // loads and stores may visit one, which leaves out an RTS into it.
        let pc = case.initial.pc;
        let refused = case.op == 0
            || case.jammed
            || (0..8).any(|i| matches!(pc.wrapping_add(i), 0x2000..=0x5fff))
            || earlier.iter().any(is_visible)
            || case.op == 0x60 && is_visible(last);
        if refused {
            assert_eq!((cpu, cycles), (case.initial, 0), "{label}");
            assert!(console.visits.is_empty(), "{label}");
            expected = before.clone();
            stopped += 1;
        } else {
            assert_eq!(cpu, case.expected, "{label}");
            assert_eq!(cycles as usize, trace.len(), "{label}");
            assert_eq!(open, last.value, "{label}: the last byte on the bus");
            let visit = (
                *last,
                8 - earlier.len() as i32,
                earlier.last().unwrap().value,
            );
            let visits = if is_visible(last) {
                vec![visit]
            } else {
                vec![]
            };
            assert_eq!(console.visits, visits, "{label}");
            ran[usize::from(case.op)] += 1;
            visited += visits.len();
        }
        assert!(console.memory == expected.memory, "{label}: work RAM");
        assert!(
            console.work_ram == expected.work_ram,
            "{label}: cartridge RAM"
        );

        served += interrupt(case, &before, &console, (cpu, cycles));

        // The longest instruction takes eight cycles, and nobody checks the
        // length of this one first.
        let (cpu, cycles, _) = step(case, &mut before.clone(), &mut Interrupts::default(), 7);
        assert_eq!((cpu, cycles), (case.initial, 0), "{label} in seven cycles");
    }
    println!(
        "{} instructions, {visited} register accesses, {stopped} stops, {served} interrupts",
        ran.iter().sum::<u32>()
    );
    for (op, &count) in ran.iter().enumerate() {
        let precise = op == 0
            || CPU_CASES
                .iter()
                .any(|c| usize::from(c.op) == op && c.jammed);
        assert!(
            precise == (count == 0) && (precise || count >= 3),
            "opcode ${op:02x} ran {count} times"
        );
    }
    assert!(visited > 100 && stopped > 300 && served > 2000);
}

/// Repeat an instruction with the line high, then serve both kinds of interrupt
/// after it. Return the number of interrupts.
fn interrupt(case: &Case, before: &Console, after: &Console, (cpu, cycles): (Cpu, i32)) -> u32 {
    let label = format!("opcode ${:02x} from {:x?}", case.op, case.initial);
    let line = Interrupts {
        line: true,
        ..Interrupts::default()
    };
    // CLI and PLP have to wait. RTI restores I before the CPU looks.
    let waits = matches!(case.op, 0x28 | 0x58);
    let expected = if waits {
        (case.initial, 0)
    } else {
        (cpu, cycles)
    };
    let accepted = case.op == 0x40 && cycles != 0 && cpu.p & 4 == 0;
    let (mut console, mut seen) = (before.clone(), line);
    let (got, used, _) = step(case, &mut console, &mut seen, 8);
    assert_eq!((got, used), expected, "{label} with the line high");
    assert_eq!(seen, Interrupts { accepted, ..line }, "{label}");

    let refused = matches!(cpu.pc, 0x2000..=0x5fff);
    for (line, edge) in [(true, false), (false, true), (true, true)] {
        let inputs = Interrupts {
            line,
            edge,
            accepted: true,
            entered: 0,
        };
        let (mut console, mut memory, mut seen) = (after.clone(), after.clone(), inputs);
        let next = Case {
            initial: cpu,
            ..*case
        };
        let (got, used, _) = step(&next, &mut console, &mut seen, 8);
        let (mut expected, mut cycles, mut left) = (cpu, 0, inputs);
        if !refused {
            memory.nmi = edge;
            expected.interrupt(&mut memory).unwrap();
            cycles = 7;
            (left.edge, left.accepted, left.entered) = (false, false, 1);
        }
        assert_eq!((got, used, seen), (expected, cycles, left), "{label}");
        assert!(console.memory == memory.memory, "{label}: work RAM");
    }
    if refused { 0 } else { 3 }
}

/// A status register whose third read moves the next event.
struct Poll {
    reads: u32,
    lengths: Vec<i32>,
}

impl Registers for Poll {
    fn read(&mut self, _: u16, left: i32, _: u8) -> Reply {
        self.reads += 1;
        let moved = if self.reads == 3 { 1000 } else { 0 };
        let left = left - 1 + moved;
        Reply { value: 0, left }
    }
    fn skip_polls(&mut self, left: i32, _: u8, length: i32) -> i32 {
        self.lengths.push(length);
        left
    }
    fn write(&mut self, _: &mut Memory, _: u16, _: u8, _: i32, _: u8) -> i32 {
        unreachable!("the loop only reads")
    }
}

#[test]
fn every_operand_leaves_the_same_flags_on_both_executors() {
    // The calm executor keeps each flag as the value that decides it. Try every A, operand
    // and carry on the instructions that compute one. BIT reads its operand from $10.
    const USES_A: [u8; 12] = [
        0x09, 0x29, 0x49, 0x69, 0xc9, 0xe9, 0x0b, 0x4b, 0x6b, 0xcb, 0x24, 0x2a,
    ];
    let mut console = Console::new(&CPU_CASES[0]);
    let mut memory = console.memory.clone();
    for op in USES_A {
        for state in 0..0x2_0000u32 {
            let [a, operand, carry, _] = state.to_le_bytes();
            let code = [op, if op == 0x24 { 0x10 } else { operand }];
            for memory in [&mut memory, &mut console.memory] {
                memory[0x8000..0x8002].copy_from_slice(&code);
                memory[0x10] = operand;
            }
            let start = Cpu {
                pc: 0x8000,
                a,
                x: operand.rotate_left(3),
                y: 0,
                sp: 0xfd,
                p: 0x24 | carry,
            };
            let (mut expected, mut cpu) = (start, start);
            expected.step(&mut console).unwrap();
            let work_ram = WorkRam {
                bytes: &mut [],
                writable: false,
            };
            run(
                &mut cpu,
                &mut memory,
                work_ram,
                &mut console,
                8,
                &mut Interrupts::default(),
            );
            assert_eq!(
                cpu, expected,
                "opcode ${op:02x} from {start:x?} with ${operand:02x}"
            );
        }
    }
}

#[test]
fn a_moved_event_does_not_stretch_a_lap() {
    let mut memory: Box<Memory> = vec![0; size_of::<Memory>()].try_into().unwrap();
    memory[0x8000..0x8005].copy_from_slice(&[0x2c, 2, 0x20, 0x50, 0xfb]); // BIT $2002, BVC
    let mut poll = Poll {
        reads: 0,
        lengths: vec![],
    };
    let mut cpu = CPU_CASES[0].initial;
    (cpu.pc, cpu.p) = (0x8000, 0x24);
    let work_ram = WorkRam {
        bytes: &mut [],
        writable: false,
    };
    let mut interrupts = Interrupts::default();
    run(
        &mut cpu,
        &mut memory,
        work_ram,
        &mut poll,
        100,
        &mut interrupts,
    );
    assert!(poll.reads > 100 && poll.lengths.len() > 90);
    assert!(
        poll.lengths.iter().all(|&length| length == 7),
        "{:?}",
        poll.lengths
    );
}

#[test]
fn a_stretch_equals_its_instructions_one_at_a_time() {
    // Instructions that change flags, and the ones that usually follow them.
    const FIRST: [u8; 20] = [
        0xe8, 0xc8, 0xca, 0x88, 0xc9, 0xe0, 0xc0, 0xc5, 0xcd, 0xdd, 0xd1, 0x24, 0x2c, 0x29, 0x18,
        0x38, 0xa5, 0xad, 0x85, 0xe6,
    ];
    const NEXT: [u8; 12] = [
        0xd0, 0xf0, 0x90, 0xb0, 0x10, 0x30, 0x50, 0x70, 0x69, 0x65, 0xe9, 0xe5,
    ];
    let mut seed = 0x2545_f491_u32;
    let mut random = |below: usize| {
        seed ^= seed << 13;
        seed ^= seed >> 17;
        seed ^= seed << 5;
        seed as usize % below
    };
    let (mut saved, mut visits) = (0, 0);
    for program in 0..20_000 {
        // Fill a page of ROM or work RAM and start near either end of it.
        let mut case = Case {
            ..CPU_CASES[random(CPU_CASES.len())]
        };
        let page = [0x0300, 0x8100, 0xfe00][random(3)];
        case.initial.pc = page + [random(8), 120 + random(8), 200][random(3)] as u16;
        let mut console = Console::new(&case);
        for addr in page..page + 0x100 {
            *console.cell(addr).unwrap() = match random(5) {
                0 | 1 => FIRST[random(FIRST.len())],
                2 | 3 => NEXT[random(NEXT.len())],
                _ => random(256) as u8,
            };
        }
        let time = 8 + random(60) as i32;
        let none = &mut Interrupts::default();
        let mut whole = console.clone();
        let (cpu, cycles, open) = step(&case, &mut whole, none, time);

        // Eight cycles never leave room for a second instruction.
        let (mut spent, mut last, mut steps) = (0, open, 0);
        let label = format!("program {program} for {time} cycles");
        assert!(cycles <= time, "{label}: ran {cycles}");
        while spent < cycles {
            let earlier = console.visits.len();
            let (cpu, cycles, open) = step(&case, &mut console, none, 8);
            assert_ne!(cycles, 0, "{label}: stopped after {spent}");
            for (_, left, _) in &mut console.visits[earlier..] {
                *left += time - spent - 8;
            }
            (case.initial, last) = (cpu, open);
            spent += cycles;
            steps += 1;
        }
        assert_eq!((cpu, cycles), (case.initial, spent), "{label}");
        // The stretch goes on until the next instruction stops or may not fit.
        // One that stops leaves its own bytes on the bus.
        let (_, next, _) = step(&case, &mut console.clone(), none, 8);
        assert!(time - spent < 8 || next == 0, "{label}: stopped early");
        assert!(time - spent >= 8 || open == last, "{label}: bus");
        assert_eq!(whole.visits, console.visits, "{label}");
        assert!(whole.memory == console.memory, "{label}: work RAM");
        assert!(whole.work_ram == console.work_ram, "{label}: cartridge RAM");
        saved += steps;
        visits += whole.visits.len();
    }
    println!("{saved} instructions and {visits} register accesses");
    assert!(saved > 100_000 && visits > 1000);
}

/// Serving an interrupt reads twice at PC. Behind $6000 a mapper chip can count those
/// reads, unless the executor holds the work RAM there.
#[test]
fn an_interrupt_waits_for_the_devices_if_code_lies_in_an_unknown_window() {
    for (mut chip, cycles) in [(vec![0; 0x2000], 7), (vec![], 0)] {
        let mut memory: Box<Memory> = vec![0; size_of::<Memory>()].try_into().unwrap();
        let mut cpu = Cpu {
            pc: 0x7000,
            p: 0x20,
            sp: 0xfd,
            ..CPU_CASES[0].initial
        };
        let before = cpu;
        let mut interrupts = Interrupts {
            edge: true,
            accepted: true,
            ..Interrupts::default()
        };
        let work_ram = WorkRam {
            bytes: &mut chip,
            writable: true,
        };
        let mut registers = Poll {
            reads: 0,
            lengths: vec![],
        };
        // The vector leads to BRK, which ends the stretch.
        let (left, _) = run(
            &mut cpu,
            &mut memory,
            work_ram,
            &mut registers,
            20,
            &mut interrupts,
        );
        assert_eq!(20 - left, cycles);
        assert_eq!(cpu == before, cycles == 0);
        assert_eq!(interrupts.accepted, cycles == 0);
    }
}
