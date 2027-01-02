//! Run whole instructions while no device can act.
//!
//! Lean emits this executor and the precise one from the same instruction
//! table. This one loads an opcode and its operands at once, and it keeps each
//! flag as the value that decides it. Between two accesses to a register it
//! does nothing for a device. Only the last access of an instruction can reach
//! a register. An instruction that would reach one earlier stops before that
//! access and leaves the CPU and memory as they were before it.
use super::Cpu;

/// Read-modify-write through a pointer. No instruction takes more cycles.
const LONGEST: i32 = 8;

/// Work RAM from $0000 and the mapped ROM from $8000. Nobody reads the bytes
/// between them. Seven spare bytes let a fetch from the last address stay inside.
pub(crate) type Memory = [u8; 0x1_0007];

/// Everything else on the CPU bus. `left` tells it the time, in cycles before the
/// next event. `open` is the last byte on the bus. An access can move the event.
/// The cycles left that it returns count to the new one. Zero sends the CPU to
/// the precise executor, because the access started an interrupt or a transfer.
pub(crate) trait Registers {
    fn read(&mut self, addr: u16, left: i32, open: u8) -> Reply;
    /// Skip laps of `length` cycles in which each read of $2002 gives the same
    /// answer as in the last one.
    fn skip_polls(&mut self, left: i32, open: u8, length: i32) -> i32;
    /// A mapper can also change the mapped ROM.
    fn write(&mut self, memory: &mut Memory, addr: u16, value: u8, left: i32, open: u8) -> i32;
}

/// Cartridge RAM as the CPU sees it at $6000. Its size is a power of two, and it
/// is empty while the chip is missing or disabled.
pub(crate) struct WorkRam<'a> {
    pub(crate) bytes: &'a mut [u8],
    pub(crate) writable: bool,
}

/// The answer to a register read.
pub(crate) struct Reply {
    pub(crate) value: u8,
    pub(crate) left: i32,
}

/// The interrupt inputs of the CPU. They hold still until a device acts.
#[derive(Clone, Copy, Debug, Default, PartialEq)]
pub(crate) struct Interrupts {
    /// The level of the interrupt line, which I hides.
    pub(crate) line: bool,
    /// An NMI edge that nobody has served yet.
    pub(crate) edge: bool,
    /// The CPU has seen one of them in time to serve it before the next
    /// instruction.
    pub(crate) accepted: bool,
    /// Handlers that this stretch has entered.
    pub(crate) entered: u32,
}

/// A stretch of cycles and everything that an instruction can reach inside it.
struct Window<'a, R> {
    memory: &'a mut Memory,
    work_ram: WorkRam<'a>,
    registers: &'a mut R,
    /// Cycles until a device can act.
    left: i32,
    /// The interrupt line is high, so clearing I has to end the window.
    irq: bool,
    /// The last byte on the bus. An open address repeats it. An instruction that
    /// stops leaves its own bytes here, and drives the bus again when it repeats.
    data: u8,
    /// Instruction bytes that the executor has not used yet, next one lowest.
    /// The longest instruction leaves the one after it complete.
    ahead: u64,
    lap: Lap,
}

/// The CPU at the last jump back, and what it has done since.
struct Lap {
    deeds: u8,
    /// What the last poll read.
    answer: u8,
    registers: u64,
    flags: u64,
    left: i32,
}

/// Something that can make the next lap differ: a write, or a register read
/// that has an effect.
const CHANGED: u8 = 1;
/// A read of $2002.
const POLLED: u8 = 2;

impl<R: Registers> Window<'_, R> {
    /// Load the instruction at `pc`, and refuse code that a device could supply.
    #[inline(always)]
    fn open(&mut self, pc: u16) -> Option<u8> {
        let at = usize::from(pc);
        // One test finds ROM, where nearly all code runs. Its last seven
        // addresses wrap into RAM.
        let word = if pc.wrapping_add(7) >= 0x8007 {
            u64::from_le_bytes(*self.memory[at..at + 8].first_chunk()?)
        } else {
            assemble(self.memory, self.work_ram.bytes, pc)?
        };
        // No instruction ends before it has read another byte.
        self.ahead = word >> 8;
        self.left -= 1;
        Some(word as u8)
    }

    /// The next opcode, or BRK if its instruction might not fit.
    #[inline(always)]
    fn next(&self) -> u8 {
        if self.left >= LONGEST {
            self.ahead as u8
        } else {
            0
        }
    }

    #[inline(always)]
    fn operand(&mut self) -> u8 {
        self.data = self.ahead as u8;
        self.ahead >>= 8;
        self.left -= 1;
        self.data
    }

    /// The next two bytes as an address.
    #[inline(always)]
    fn operands(&mut self) -> u16 {
        let addr = self.ahead as u16;
        self.data = (addr >> 8) as u8;
        self.ahead >>= 16;
        self.left -= 2;
        addr
    }

    /// Read the next instruction byte without using it.
    #[inline(always)]
    fn idle(&mut self) {
        self.data = self.ahead as u8;
        self.left -= 1;
    }

    /// Any access but the last one of a load or a store.
    #[inline(always)]
    fn read(&mut self, addr: u16) -> Option<u8> {
        self.data = if addr.wrapping_sub(0x800) >= 0x7800 {
            self.memory[usize::from(addr)]
        } else if addr >= 0x6000 {
            let work_ram = &*self.work_ram.bytes;
            *work_ram.get(mirror(work_ram, addr))?
        } else if addr < 0x2000 {
            self.memory[usize::from(addr & 0x7ff)]
        } else {
            return None;
        };
        self.left -= 1;
        Some(self.data)
    }

    #[inline(always)]
    fn write(&mut self, addr: u16, value: u8) -> Option<()> {
        if addr < 0x800 {
            self.memory[usize::from(addr)] = value;
        } else {
            let work_ram = self.work_ram.writable.then_some(&mut *self.work_ram.bytes);
            write_ram(self.memory, work_ram, addr, value)?;
        }
        self.data = value;
        self.lap.deeds = CHANGED;
        self.left -= 1;
        Some(())
    }

    /// The last access of a load. Only this one and a store can use a register.
    #[inline(always)]
    fn load(&mut self, addr: u16) -> u8 {
        if self.read(addr).is_none() {
            let (reply, mut deeds) = read_register(self.registers, addr, self.left, self.data);
            // Two polls of one lap can disagree, because the first one clears the
            // vertical blank flag. The next lap then starts from another answer.
            if self.lap.deeds & POLLED != 0 && reply.value != self.lap.answer {
                deeds = CHANGED;
            }
            self.data = reply.value;
            self.left = reply.left;
            self.lap.deeds |= deeds;
            self.lap.answer = reply.value;
        }
        self.data
    }

    /// The last access of a store.
    #[inline(always)]
    fn store(&mut self, addr: u16, value: u8) {
        if self.write(addr, value).is_none() {
            let (left, open) = (self.left, self.data);
            self.left = self.registers.write(self.memory, addr, value, left, open);
            self.data = value;
            self.lap.deeds = CHANGED;
        }
    }

    /// Clearing I lets a high line interrupt the next instruction.
    #[inline(always)]
    fn unmask(&self) -> Option<()> {
        (!self.irq).then_some(())
    }

    /// A jump back ends a lap of a loop. The same registers again, with no
    /// write in between, mean that every further lap is the same too, because
    /// nothing else can change what it reads. Skip all laps that fit.
    #[inline(always)]
    fn close_lap(&mut self, now: &Now) {
        let lap = &mut self.lap;
        let deeds = std::mem::take(&mut lap.deeds);
        if deeds & CHANGED != 0 {
            lap.registers = u64::MAX;
            return;
        }
        let (registers, flags) = now.pack();
        if (registers, flags) == (lap.registers, lap.flags) {
            let length = lap.left - self.left;
            self.left = if deeds & POLLED == 0 {
                self.left % length
            } else {
                self.registers.skip_polls(self.left, self.data, length)
            };
        }
        (lap.registers, lap.flags, lap.left) = (registers, flags, self.left);
    }
}

// These take the parts of a window instead of a reference to it, so that the
// loop in `run` can keep the window itself in host registers.

/// Cartridge RAM repeats through its 8 KiB of addresses.
#[inline(always)]
fn mirror(work_ram: &[u8], addr: u16) -> usize {
    usize::from(addr) & work_ram.len().wrapping_sub(1)
}

/// Mirrors of work RAM, and cartridge RAM unless it is protected.
#[cold]
#[inline(never)]
fn write_ram(memory: &mut Memory, work_ram: Option<&mut [u8]>, addr: u16, value: u8) -> Option<()> {
    *match addr {
        0..=0x1fff => &mut memory[usize::from(addr & 0x7ff)],
        0x6000..=0x7fff => {
            let work_ram = work_ram?;
            work_ram.get_mut(mirror(work_ram, addr))?
        }
        _ => return None,
    } = value;
    Some(())
}

/// A register read, and what it means for the next lap.
#[cold]
#[inline(never)]
fn read_register(registers: &mut impl Registers, addr: u16, left: i32, open: u8) -> (Reply, u8) {
    let reply = registers.read(addr, left, open);
    // A new deadline breaks the lap, because `left` no longer measures it.
    let polled = matches!(addr, 0x2000..=0x3fff) && addr & 7 == 2;
    if polled && reply.left == left - 1 {
        (reply, POLLED)
    } else {
        (reply, CHANGED)
    }
}

/// Instruction bytes from RAM, or from both sides of a boundary.
#[cold]
#[inline(never)]
fn assemble(memory: &Memory, work_ram: &[u8], pc: u16) -> Option<u64> {
    if pc <= 0x7f8 {
        return memory[usize::from(pc)..]
            .first_chunk()
            .map(|&bytes| u64::from_le_bytes(bytes));
    }
    let mut bytes = [0; 8];
    for (i, byte) in (0..).zip(&mut bytes) {
        *byte = match pc.wrapping_add(i) {
            addr @ 0..=0x1fff => memory[usize::from(addr & 0x7ff)],
            addr @ 0x6000..=0x7fff => *work_ram.get(mirror(work_ram, addr))?,
            addr @ 0x8000.. => memory[usize::from(addr)],
            _ => return None,
        };
    }
    Some(u64::from_le_bytes(bytes))
}

#[derive(Clone, Copy)]
struct Now {
    pc: u16,
    a: u8,
    x: u8,
    y: u8,
    sp: u8,
    /// P without N, V, Z and C.
    p: u8,
    /// C as 0 or 1.
    c: u8,
    /// V in bit 7.
    v: u8,
    /// Z if the low byte is zero. N if bit 7 or bit 15 is set.
    result: u16,
}

include!(concat!(env!("OUT_DIR"), "/calm_generated.rs"));

impl From<Cpu> for Now {
    #[inline(always)]
    fn from(cpu: Cpu) -> Self {
        let mut now = Self {
            pc: cpu.pc,
            a: cpu.a,
            x: cpu.x,
            y: cpu.y,
            sp: cpu.sp,
            p: 0,
            c: 0,
            v: 0,
            result: 0,
        };
        now.set_status(cpu.p);
        now
    }
}

impl From<Now> for Cpu {
    #[inline(always)]
    fn from(now: Now) -> Self {
        Self {
            pc: now.pc,
            a: now.a,
            x: now.x,
            y: now.y,
            sp: now.sp,
            p: now.status(),
        }
    }
}

impl Now {
    /// Two integers that compare as the registers do. The first leaves its top
    /// byte clear. Separate fields would tempt the compiler to keep the
    /// registers in memory.
    #[inline(always)]
    fn pack(&self) -> (u64, u64) {
        let pc = self.pc.to_le_bytes();
        let registers = [pc[0], pc[1], self.a, self.x, self.y, self.sp, self.p, 0];
        let result = self.result.to_le_bytes();
        let flags = [self.c, self.v, result[0], result[1], 0, 0, 0, 0];
        (u64::from_le_bytes(registers), u64::from_le_bytes(flags))
    }
}

/// The primitives of `cpu.rs` on a window. Zero page and the stack are always
/// RAM, so those accesses cannot stop.
impl Now {
    #[inline(always)]
    fn fetch(&mut self, bus: &mut Window<impl Registers>) -> u8 {
        self.pc = self.pc.wrapping_add(1);
        bus.operand()
    }

    #[inline(always)]
    fn absolute(&mut self, bus: &mut Window<impl Registers>) -> u16 {
        self.pc = self.pc.wrapping_add(2);
        bus.operands()
    }

    #[inline(always)]
    fn indexed_zp(&mut self, bus: &mut Window<impl Registers>, index: u8) -> u8 {
        let base = self.fetch(bus);
        bus.idle();
        base.wrapping_add(index)
    }

    #[inline(always)]
    fn zero_page(bus: &mut Window<impl Registers>, addr: u8) -> u8 {
        bus.left -= 1;
        bus.data = bus.memory[usize::from(addr)];
        bus.data
    }

    #[inline(always)]
    fn indirect(bus: &mut Window<impl Registers>, ptr: u8) -> u16 {
        u16::from_le_bytes([
            Self::zero_page(bus, ptr),
            Self::zero_page(bus, ptr.wrapping_add(1)),
        ])
    }

    #[inline(always)]
    fn wrong_page(base: u16, target: u16) -> u16 {
        (base & 0xff00) | (target & 0xff)
    }

    #[inline(always)]
    fn indexed(
        bus: &mut Window<impl Registers>,
        base: u16,
        index: u8,
        always_read: bool,
    ) -> Option<u16> {
        let target = base.wrapping_add(index.into());
        let crosses = (base as u8).checked_add(index).is_none();
        if always_read && target < 0x800 {
            // The uncorrected address is in work RAM or in ROM as well. Nobody
            // sees that read, and the store checks the target once for both.
            bus.left -= 1;
        } else if always_read || crosses {
            bus.read(Self::wrong_page(base, target))?;
        }
        Some(target)
    }

    #[inline(always)]
    fn branch(&mut self, bus: &mut Window<impl Registers>, taken: bool) -> Option<()> {
        let delta = self.fetch(bus) as i8;
        if taken {
            bus.idle();
            let target = self.pc.wrapping_add_signed(delta.into());
            if (self.pc ^ target) & 0xff00 != 0 {
                bus.read(Self::wrong_page(self.pc, target))?;
            }
            self.pc = target;
            if delta < 0 {
                bus.close_lap(self);
            }
        }
        Some(())
    }

    /// A branch that follows an instruction at once. Leave it to the dispatch if
    /// it crosses into another page, where it would read a wrong address.
    #[inline(always)]
    fn short_branch(&mut self, bus: &mut Window<impl Registers>, taken: bool) {
        let [_, delta, after, ..] = bus.ahead.to_le_bytes();
        let next = self.pc.wrapping_add(2);
        if !taken {
            self.pc = next;
            bus.data = delta;
            bus.left -= 2;
            return;
        }
        let target = next.wrapping_add_signed((delta as i8).into());
        if (next ^ target) & 0xff00 != 0 {
            return;
        }
        self.pc = target;
        bus.data = after;
        bus.left -= 3;
        if delta >= 0x80 {
            bus.close_lap(self);
        }
    }

    #[inline(always)]
    fn jump(&mut self, bus: &mut Window<impl Registers>, target: u16) {
        let back = target < self.pc;
        self.pc = target;
        if back {
            bus.close_lap(self);
        }
    }

    #[inline(always)]
    fn land(&mut self, bus: &mut Window<impl Registers>) -> Option<()> {
        bus.read(self.pc)?;
        self.pc = self.pc.wrapping_add(1);
        Some(())
    }

    #[inline(always)]
    fn store_high(
        bus: &mut Window<impl Registers>,
        base: u16,
        index: u8,
        source: u8,
    ) -> Option<()> {
        let target = base.wrapping_add(index.into());
        let provisional = Self::wrong_page(base, target);
        let data = source & ((base >> 8) as u8).wrapping_add(1);
        let addr = if provisional == target {
            target
        } else {
            u16::from_le_bytes([target as u8, data])
        };
        bus.read(provisional)?;
        bus.store(addr, data);
        Some(())
    }

    #[inline(always)]
    fn negative(&self) -> bool {
        self.result & 0x8080 != 0
    }

    #[inline(always)]
    fn overflow(&self) -> bool {
        self.v & 0x80 != 0
    }

    #[inline(always)]
    fn zero(&self) -> bool {
        self.result as u8 == 0
    }

    #[inline(always)]
    fn carry(&self) -> bool {
        self.c != 0
    }

    #[inline(always)]
    fn set_carry(&mut self, on: bool) {
        self.c = on.into();
    }

    #[inline(always)]
    fn set_overflow(&mut self, on: bool) {
        self.v = u8::from(on) << 7;
    }

    /// Set I or D. No other instruction changes them.
    #[inline(always)]
    fn flag(&mut self, mask: u8, on: bool) {
        self.p = if on { self.p | mask } else { self.p & !mask };
    }

    #[inline(always)]
    fn nz(&mut self, value: u8) -> u8 {
        self.result = value.into();
        value
    }

    /// N and V come from memory and Z from the conjunction. Bit 7 of the
    /// conjunction moves to bit 6, where it decides Z without deciding N.
    #[inline(always)]
    fn bit(&mut self, d: u8) {
        let both = self.a & d;
        self.v = d << 1;
        self.result = (u16::from(d & 0x80) << 8) | u16::from((both & 0x7f) | ((both & 0x80) >> 1));
    }

    #[inline(always)]
    fn status(&self) -> u8 {
        self.p
            | (u8::from(self.negative()) << 7)
            | (u8::from(self.overflow()) << 6)
            | (u8::from(self.zero()) << 1)
            | self.c
    }

    #[inline(always)]
    fn set_status(&mut self, p: u8) {
        self.p = p & 0x3c;
        self.c = p & 1;
        self.v = p << 1;
        self.result = (u16::from(p & 0x80) << 8) | u16::from(!p & 2);
    }

    #[inline(always)]
    fn compare(&mut self, lhs: u8, rhs: u8) {
        self.set_carry(lhs >= rhs);
        self.nz(lhs.wrapping_sub(rhs));
    }

    #[inline(always)]
    fn adc(&mut self, rhs: u8) {
        let sum = u16::from(self.a) + u16::from(rhs) + u16::from(self.c);
        let result = sum as u8;
        self.c = (sum >> 8) as u8;
        self.v = (self.a ^ result) & (rhs ^ result);
        self.a = self.nz(result);
    }

    #[inline(always)]
    fn stack(&self) -> u16 {
        0x100 | u16::from(self.sp)
    }

    #[inline(always)]
    fn push(&mut self, bus: &mut Window<impl Registers>, value: u8) {
        bus.memory[usize::from(self.stack())] = value;
        bus.data = value;
        bus.lap.deeds = CHANGED;
        bus.left -= 1;
        self.sp = self.sp.wrapping_sub(1);
    }

    #[inline(always)]
    fn push_pc(&mut self, bus: &mut Window<impl Registers>) {
        let [hi, lo] = self.pc.to_be_bytes();
        self.push(bus, hi);
        self.push(bus, lo);
    }

    /// Two discarded reads, of the next instruction byte and of the stack.
    #[inline(always)]
    fn begin_pull(&self, bus: &mut Window<impl Registers>) {
        bus.left -= 2;
    }

    #[inline(always)]
    fn pull(&mut self, bus: &mut Window<impl Registers>) -> u8 {
        self.sp = self.sp.wrapping_add(1);
        bus.left -= 1;
        bus.data = bus.memory[usize::from(self.stack())];
        bus.data
    }

    #[inline(always)]
    fn pull_status(&mut self, bus: &mut Window<impl Registers>) {
        let p = (self.pull(bus) & 0xcf) | 0x20;
        self.set_status(p);
    }

    #[inline(always)]
    fn pull_pc(&mut self, bus: &mut Window<impl Registers>) {
        self.pc = u16::from_le_bytes([self.pull(bus), self.pull(bus)]);
    }
}

/// Run until an instruction might not fit, or until one would show a device more
/// than its last access. Return the cycles left and the last byte on the bus.
pub(crate) fn run(
    cpu: &mut Cpu,
    memory: &mut Memory,
    work_ram: WorkRam,
    registers: &mut impl Registers,
    mut left: i32,
    interrupts: &mut Interrupts,
) -> (i32, u8) {
    let WorkRam { bytes, writable } = work_ram;
    let mut open = 0;
    while left >= LONGEST {
        if interrupts.accepted {
            if matches!(cpu.pc, 0x2000..=0x5fff) || bytes.is_empty() && cpu.pc >> 13 == 3 {
                // A device would notice the two discarded reads at PC.
                break;
            }
            open = enter(cpu, memory, interrupts);
            left -= 7;
        }
        let work_ram = WorkRam { bytes, writable };
        let line = interrupts.line;
        (left, open) = run_instructions(cpu, memory, work_ram, registers, (left, open), line);
        // Under a high line the loop stops at an instruction that can clear I.
        // RTI ends every handler, so do not leave the window for it.
        if !line || left < LONGEST {
            break;
        }
        let next = assemble(memory, bytes, cpu.pc).map(|word| word as u8);
        if next != Some(RTI) {
            break;
        }
        open = return_from_interrupt(cpu, memory);
        left -= 6;
        // RTI restores I before the CPU looks at the line.
        interrupts.accepted = cpu.p & 4 == 0;
    }
    (left, open)
}

const RTI: u8 = 0x40;

/// Serve an interrupt like `Cpu::interrupt`. Return the last byte on the bus.
fn enter(cpu: &mut Cpu, memory: &mut Memory, interrupts: &mut Interrupts) -> u8 {
    // An edge takes the vector even if the CPU has only accepted the line.
    let vector = if interrupts.edge { 0xfffa } else { 0xfffe };
    let [hi, lo] = cpu.pc.to_be_bytes();
    for byte in [hi, lo, (cpu.p & !0x10) | 0x20] {
        memory[0x100 | usize::from(cpu.sp)] = byte;
        cpu.sp = cpu.sp.wrapping_sub(1);
    }
    cpu.p |= 4;
    cpu.pc = u16::from_le_bytes([memory[vector], memory[vector + 1]]);
    (interrupts.edge, interrupts.accepted) = (false, false);
    interrupts.entered += 1;
    memory[vector + 1]
}

/// RTI. Return the last byte on the bus.
fn return_from_interrupt(cpu: &mut Cpu, memory: &Memory) -> u8 {
    let [p, lo, hi] = [1, 2, 3].map(|i| memory[0x100 | usize::from(cpu.sp.wrapping_add(i))]);
    cpu.sp = cpu.sp.wrapping_add(3);
    cpu.p = (p & 0xcf) | 0x20;
    cpu.pc = u16::from_le_bytes([lo, hi]);
    hi
}

/// The loop that nearly all of a program runs in. Keep everything else out of it,
/// so that the window and the CPU stay in host registers.
#[inline(never)]
fn run_instructions(
    cpu: &mut Cpu,
    memory: &mut Memory,
    work_ram: WorkRam,
    registers: &mut impl Registers,
    (left, open): (i32, u8),
    irq: bool,
) -> (i32, u8) {
    let mut bus = Window {
        memory,
        work_ram,
        registers,
        left,
        irq,
        data: open,
        ahead: 0,
        lap: Lap {
            deeds: CHANGED,
            answer: 0,
            registers: 0,
            flags: 0,
            left: 0,
        },
    };
    let mut now = Now::from(*cpu);
    while bus.left >= LONGEST {
        let before = (now, bus.left);
        let Some(op) = bus.open(now.pc) else { break };
        now.pc = now.pc.wrapping_add(1);
        // NES/Console.lean uses FF for LXA.
        if now.execute::<0xff>(op, &mut bus).is_none() {
            (now, bus.left) = before;
            break;
        }
    }
    *cpu = now.into();
    (bus.left, bus.data)
}

#[cfg(test)]
mod tests;
