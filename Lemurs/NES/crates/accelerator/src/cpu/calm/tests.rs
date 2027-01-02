//! Compare the calm executor with the Lean CPU on the cases that also check the
//! precise one. Lean ran them on 64 KiB of flat memory. Each byte holds the low
//! half of its address, mixed with a seed.
use super::{Memory, Registers, Reply, WorkRam, run};
use crate::cpu::{CPU_CASES, Cpu, tests::Case};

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

/// Run for `cycles`. Eight of them leave room for a single instruction.
fn step(case: &Case, console: &mut Console, irq: bool, cycles: i32) -> (Cpu, i32, u8) {
    let mut cpu = case.initial;
    let (mut memory, mut bytes) = (console.memory.clone(), console.work_ram.clone());
    let work_ram = WorkRam {
        bytes: &mut bytes,
        writable: true,
    };
    let (left, open) = run(&mut cpu, &mut memory, work_ram, console, cycles, irq);
    (console.memory, console.work_ram) = (memory, bytes);
    (cpu, cycles - left, open)
}

/// A device sees this access. Writing to ROM reaches the mapper.
fn is_visible(access: &Access) -> bool {
    matches!(access.addr, 0x2000..=0x5fff) || access.write && access.addr >= 0x8000
}

#[test]
fn every_calm_instruction_matches_lean() {
    let (mut ran, mut visited, mut stopped) = ([0; 256], 0, 0);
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
        let (cpu, cycles, open) = step(case, &mut console, false, 8);

        // BRK and JAM stay with the precise executor. So does an instruction
        // whose bytes, or the one after them, could come from a register. Only
        // loads and stores may visit one, which leaves out an RTS into it.
        let pc = case.initial.pc;
        let refused = case.op == 0
            || case.jammed
            || (0..4).any(|i| matches!(pc.wrapping_add(i), 0x2000..=0x5fff))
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

        // With the line high, an instruction that clears I has to wait.
        let mut masked = Console::new(case);
        let clears = matches!(case.op, 0x28 | 0x40 | 0x58) && !refused;
        let expected = if clears {
            (case.initial, 0)
        } else {
            (cpu, cycles)
        };
        let (cpu, cycles, _) = step(case, &mut masked, true, 8);
        assert_eq!((cpu, cycles), expected, "{label} with the line high");

        // The longest instruction takes eight cycles, and nobody checks the
        // length of this one first.
        let (cpu, cycles, _) = step(case, &mut before.clone(), false, 7);
        assert_eq!((cpu, cycles), (case.initial, 0), "{label} in seven cycles");
    }
    println!(
        "{} instructions, {visited} register accesses, {stopped} stops",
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
    assert!(visited > 100 && stopped > 300);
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
    run(&mut cpu, &mut memory, work_ram, &mut poll, 100, false);
    assert!(poll.reads > 100 && poll.lengths.len() > 90);
    assert!(
        poll.lengths.iter().all(|&length| length == 7),
        "{:?}",
        poll.lengths
    );
}
