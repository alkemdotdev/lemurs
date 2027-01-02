//! RP2A03 register and bus primitives for the Lean-generated instruction stream.
//! Keep the effective-address, interrupt and stack sequences in lockstep with
//! Lemurs/Hardware/MOS6502/Execute.lean. Each bus method consumes a real cycle.

pub(crate) mod calm;

/// How the report of a jam starts. Only a jam leaves the other chips running.
pub(crate) const JAM: &str = "CPU jam";

pub(crate) trait Bus {
    fn read(&mut self, addr: u16) -> u8;
    fn write(&mut self, addr: u16, value: u8);
    fn pending_nmi(&self) -> bool;

    /// Page correction is visible on repeated reads while RDY holds the CPU.
    /// Return true if DMA stalled this read.
    fn read_held(&mut self, first: u16, _corrected: u16) -> bool {
        self.read(first);
        false
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash)]
pub(crate) struct Cpu {
    pub(crate) pc: u16,
    pub(crate) a: u8,
    pub(crate) x: u8,
    pub(crate) y: u8,
    pub(crate) sp: u8,
    pub(crate) p: u8,
}

include!(concat!(env!("OUT_DIR"), "/cpu_generated.rs"));

impl Cpu {
    // NES/Console.lean uses FF for LXA. The isolated SingleStepTests
    // corpus specifies a different chip profile (EE).
    pub(crate) fn step(&mut self, bus: &mut impl Bus) -> Result<(), String> {
        self.step_with_lxa::<0xff>(bus)
    }

    fn fetch(&mut self, bus: &mut impl Bus) -> u8 {
        let d = bus.read(self.pc);
        self.pc = self.pc.wrapping_add(1);
        d
    }

    fn absolute(&mut self, bus: &mut impl Bus) -> u16 {
        u16::from_le_bytes([self.fetch(bus), self.fetch(bus)])
    }

    fn indexed_zp(&mut self, bus: &mut impl Bus, index: u8) -> u8 {
        let base = self.fetch(bus);
        bus.read(base.into());
        base.wrapping_add(index)
    }

    fn indirect(bus: &mut impl Bus, ptr: u8) -> u16 {
        u16::from_le_bytes([bus.read(ptr.into()), bus.read(ptr.wrapping_add(1).into())])
    }

    fn wrong_page(base: u16, target: u16) -> u16 {
        (base & 0xff00) | (target & 0xff)
    }

    fn indexed(bus: &mut impl Bus, base: u16, index: u8, always_read: bool) -> u16 {
        let target = base.wrapping_add(index.into());
        let provisional = Self::wrong_page(base, target);
        if always_read || provisional != target {
            bus.read_held(provisional, target);
        }
        target
    }

    fn branch(&mut self, bus: &mut impl Bus, taken: bool) {
        let delta = self.fetch(bus) as i8;
        if taken {
            bus.read(self.pc);
            let target = self.pc.wrapping_add_signed(delta.into());
            let provisional = Self::wrong_page(self.pc, target);
            if provisional != target {
                // A backward branch does not borrow from PCH until the next opcode.
                bus.read_held(provisional, if delta < 0 { provisional } else { target });
            }
            self.pc = target;
        }
    }

    // AHX, TAS, SHY and SHX use a masked high byte on a page crossing.
    // RDY affects the final data byte, but the address remains masked.
    fn store_high(bus: &mut impl Bus, base: u16, index: u8, source: u8) {
        let target = base.wrapping_add(index.into());
        let provisional = Self::wrong_page(base, target);
        let data = source & ((base >> 8) as u8).wrapping_add(1);
        let addr = if provisional == target {
            target
        } else {
            u16::from_le_bytes([target as u8, data])
        };
        let stalled = bus.read_held(provisional, addr);
        bus.write(addr, if stalled { source } else { data });
    }

    fn flag(&mut self, mask: u8, on: bool) {
        self.p = if on { self.p | mask } else { self.p & !mask };
    }

    fn nz(&mut self, value: u8) -> u8 {
        self.p = (self.p & 0x7d) | (value & 0x80) | (u8::from(value == 0) << 1);
        value
    }

    fn compare(&mut self, lhs: u8, rhs: u8) {
        self.flag(1, lhs >= rhs);
        self.nz(lhs.wrapping_sub(rhs));
    }

    // The NES stores the decimal flag but always uses the binary adder.
    fn adc(&mut self, rhs: u8) {
        let sum = u16::from(self.a) + u16::from(rhs) + u16::from(self.p & 1);
        let result = sum as u8;
        self.flag(1, sum > 255);
        self.flag(0x40, (self.a ^ result) & (rhs ^ result) & 0x80 != 0);
        self.a = self.nz(result);
    }

    fn stack(&self) -> u16 {
        0x100 | u16::from(self.sp)
    }

    fn push(&mut self, bus: &mut impl Bus, value: u8) {
        bus.write(self.stack(), value);
        self.sp = self.sp.wrapping_sub(1);
    }

    fn push_pc(&mut self, bus: &mut impl Bus) {
        let [hi, lo] = self.pc.to_be_bytes();
        self.push(bus, hi);
        self.push(bus, lo);
    }

    fn begin_pull(&self, bus: &mut impl Bus) {
        bus.read(self.pc);
        bus.read(self.stack());
    }

    fn pull(&mut self, bus: &mut impl Bus) -> u8 {
        self.sp = self.sp.wrapping_add(1);
        bus.read(self.stack())
    }

    fn pull_status(&mut self, bus: &mut impl Bus) {
        self.p = (self.pull(bus) & 0xcf) | 0x20;
    }

    fn pull_pc(&mut self, bus: &mut impl Bus) {
        self.pc = u16::from_le_bytes([self.pull(bus), self.pull(bus)]);
    }

    fn load_vector(&mut self, bus: &mut impl Bus, vector: u16) {
        self.p |= 4;
        self.pc = u16::from_le_bytes([bus.read(vector), bus.read(vector + 1)]);
    }

    fn enter(&mut self, bus: &mut impl Bus, software: bool) {
        self.push_pc(bus);
        // The NMI latch chooses the vector after PCL, before the P write.
        let vector = if bus.pending_nmi() { 0xfffa } else { 0xfffe };
        self.push(bus, (self.p & !0x10) | 0x20 | (u8::from(software) << 4));
        self.load_vector(bus, vector);
    }

    pub(crate) fn interrupt(&mut self, bus: &mut impl Bus) -> Result<(), String> {
        bus.read(self.pc);
        bus.read(self.pc);
        self.enter(bus, false);
        Ok(())
    }

    pub(crate) fn reset(&mut self, bus: &mut impl Bus) {
        bus.read(self.pc);
        bus.read(self.pc);
        for _ in 0..3 {
            bus.read(self.stack());
            self.sp = self.sp.wrapping_sub(1);
        }
        self.load_vector(bus, 0xfffc);
    }

    #[cold]
    fn jam(&self, bus: &mut impl Bus, opcode: u8) -> Result<(), String> {
        // Match the finite prefix of MOS6502.Unofficial.jam. A KIL is terminal.
        bus.read(self.pc);
        bus.read(0xffff);
        bus.read(0xfffe);
        bus.read(0xfffe);
        for _ in 0..6 {
            bus.read(0xffff);
        }
        Err(format!(
            "{JAM}: opcode ${opcode:02x} at ${:04x}",
            self.pc.wrapping_sub(1)
        ))
    }
}

crate::state::state!(Cpu { pc, a, x, y, sp, p });

#[cfg(test)]
mod tests {
    use super::*;

    pub(super) struct Case {
        pub op: u8,
        pub seed: u8,
        pub nmi: bool,
        pub initial: Cpu,
        pub expected: Cpu,
        pub jammed: bool,
        pub trace: &'static [u32],
    }

    // A trace word contains the write bit, 16 address bits and 8 data bits.
    struct Trace {
        op: u8,
        seed: u8,
        nmi_after: usize,
        stall: bool,
        events: Vec<u32>,
    }

    impl Bus for Trace {
        fn read(&mut self, addr: u16) -> u8 {
            let value = if self.events.is_empty() {
                self.op
            } else {
                self.events
                    .iter()
                    .rev()
                    .find(|&&v| v >> 8 == 0x10000 | u32::from(addr))
                    .map_or((addr as u8) ^ self.seed, |v| *v as u8)
            };
            self.events.push((u32::from(addr) << 8) | u32::from(value));
            value
        }

        fn write(&mut self, addr: u16, value: u8) {
            self.events
                .push((1 << 24) | (u32::from(addr) << 8) | u32::from(value));
        }

        fn pending_nmi(&self) -> bool {
            self.events.len() >= self.nmi_after
        }

        fn read_held(&mut self, first: u16, corrected: u16) -> bool {
            self.read(first);
            if self.stall {
                self.read(corrected);
            }
            self.stall
        }
    }

    #[test]
    fn all_opcodes_match_lean_registers_and_every_bus_cycle() {
        assert_eq!(CPU_CASES.len(), 12 * 256);
        for c in CPU_CASES {
            let mut cpu = c.initial;
            let mut bus = Trace {
                op: c.op,
                seed: c.seed,
                nmi_after: if c.nmi { 0 } else { usize::MAX },
                stall: false,
                events: Vec::new(),
            };
            let result = cpu.step(&mut bus);
            let label = format!("opcode ${:02x} from {:?}", c.op, c.initial);
            assert_eq!(result.is_err(), c.jammed, "{label}");
            assert_eq!(cpu, c.expected, "{label}");
            assert_eq!(bus.events.len(), c.trace.len(), "{label}");
            for (i, (&actual, &expected)) in bus.events.iter().zip(c.trace).enumerate() {
                assert_eq!(
                    actual,
                    expected,
                    "{label} cycle {}: got ${actual:07x}, expected ${expected:07x}",
                    i + 1
                );
            }
        }
    }

    #[test]
    fn a_stalled_branch_only_carries_into_the_next_page_on_forward_crossings() {
        for (pc, target, first, repeated) in [
            (0x00fd, 0x0101, 0x0001, 0x0101),
            (0x0100, 0x00ff, 0x01ff, 0x01ff),
        ] {
            let mut cpu = Cpu {
                pc,
                a: 0,
                x: 0,
                y: 0,
                p: 0x20,
                sp: 0xfd,
            };
            let mut bus = Trace {
                op: 0xd0,
                seed: 0xfc,
                nmi_after: usize::MAX,
                stall: true,
                events: Vec::new(),
            };
            cpu.step(&mut bus).unwrap();
            assert_eq!(cpu.pc, target);
            assert_eq!(bus.events.len(), 5);
            assert_eq!(bus.events[3] >> 8, first);
            assert_eq!(bus.events[4] >> 8, repeated);
        }
    }

    #[test]
    fn stalled_ahx_changes_the_data_but_preserves_the_masked_address() {
        for stall in [true, false] {
            let mut cpu = Cpu {
                pc: 0x100,
                a: 0xff,
                x: 0xfa,
                y: 2,
                p: 0x20,
                sp: 0xfd,
            };
            let mut bus = Trace {
                op: 0x9f,
                seed: 0xfe,
                nmi_after: usize::MAX,
                stall,
                events: Vec::new(),
            };
            cpu.step(&mut bus).unwrap();
            assert_eq!(bus.events[3] >> 8, 0xfc01);
            if stall {
                assert_eq!(bus.events[4] >> 8, 0xf801);
            }
            let data = if stall { 0xfa } else { 0xf8 };
            assert_eq!(*bus.events.last().unwrap(), 0x1f80100 | data);
        }
    }

    #[test]
    fn lxa_mask_is_specific_to_the_selected_chip_profile() {
        let mut cpu = Cpu {
            pc: 0x100,
            a: 7,
            x: 0,
            y: 0,
            p: 0x20,
            sp: 0xfd,
        };
        let mut vector_cpu = cpu;
        let mut bus = Trace {
            op: 0xab,
            seed: 0x1c,
            nmi_after: usize::MAX,
            stall: false,
            events: Vec::new(),
        };
        cpu.step(&mut bus).unwrap();
        bus.events.clear();
        vector_cpu.step_with_lxa::<0xee>(&mut bus).unwrap();
        assert_eq!((cpu.a, cpu.x), (0x1d, 0x1d));
        assert_eq!((vector_cpu.a, vector_cpu.x), (0x0d, 0x0d));
    }

    #[test]
    fn reset_and_late_nmi_repeat_pc_and_wrap_the_stack() {
        for nmi_after in [4, 5] {
            let mut cpu = Cpu {
                pc: 0x1234,
                a: 0,
                x: 0,
                y: 0,
                sp: 0,
                p: 0x29,
            };
            let mut bus = Trace {
                op: 0x34,
                seed: 0,
                nmi_after,
                stall: false,
                events: Vec::new(),
            };
            cpu.interrupt(&mut bus).unwrap();
            assert_eq!(
                &bus.events[..5],
                &[0x123434, 0x123434, 0x1010012, 0x101ff34, 0x101fe29]
            );
            assert_eq!(cpu.pc, if nmi_after == 4 { 0xfbfa } else { 0xfffe });
            assert_eq!(cpu.sp, 0xfd);
            cpu.pc = 0x1234;
            cpu.sp = 0;
            bus.events.clear();
            cpu.reset(&mut bus);
            assert_eq!(cpu.pc, 0xfdfc);
            assert_eq!(cpu.sp, 0xfd);
            assert_eq!(
                bus.events,
                [
                    0x123434, 0x123434, 0x10000, 0x1ffff, 0x1fefe, 0xfffcfc, 0xfffdfd
                ]
            );
        }
    }
}
