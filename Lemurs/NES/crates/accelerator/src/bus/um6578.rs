//! The bus of a UM6578 in the enhanced mode. Mirrors `enhanced` in `Console.lean`.
//! It advances every chip on every CPU cycle. Before a program unlocks the chip, the
//! ordinary bus runs it.
use super::{Cycles, Devices, Read};
use crate::{
    cpu::{Bus, Cpu},
    um6578::{Chip, Place},
};

/// The longest transfer.
const MOST_BYTES: usize = 32768;

impl Devices {
    /// Play until this many pictures have been completed. A transfer can take longer than
    /// one of them, and the CPU's instruction ends with it.
    pub(crate) fn run_um6578<const VIDEO: bool>(
        &mut self,
        cpu: &mut Cpu,
        done: u64,
    ) -> Result<(), String> {
        while self.completed() < done {
            let (old, interrupt) = (cpu.p, self.interrupt());
            self.begin(interrupt);
            if self.chip().unlocked {
                step(cpu, &mut Enhanced::<VIDEO>(self), interrupt)?;
            } else {
                step(cpu, &mut Cycles::<VIDEO>(self), interrupt)?;
            }
            self.end(old, cpu.p)?;
            if self.ppu.board.wants_reset() {
                // The program did this in the middle of a picture, which starts again.
                self.reset_chips();
                self.forget_interrupts();
                self.begin(true);
                cpu.reset(&mut Cycles::<VIDEO>(self));
                self.end(cpu.p, cpu.p)?;
            } else if self.ppu.board.is_enhanced() && !self.chip().unlocked {
                let chip = self.um6578.as_mut().expect("a UM6578");
                self.ppu.unlock_um6578(chip);
            }
        }
        self.ppu.keep_early_rows::<VIDEO>();
        Ok(())
    }

    fn chip(&mut self) -> &mut Chip {
        self.um6578.as_mut().expect("a UM6578")
    }

    pub(super) fn reset_um6578(&mut self) {
        if let Some(chip) = &mut self.um6578 {
            self.ppu.reset_um6578(chip);
        }
    }

    fn enhanced_dots<const VIDEO: bool>(&mut self, count: u32) {
        let chip = self.um6578.as_mut().expect("a UM6578");
        for _ in 0..count {
            self.ppu.tick_um6578::<VIDEO>(chip);
        }
    }

    /// The end of a cycle, in the order of `after`.
    fn end_enhanced_cycle<const VIDEO: bool>(&mut self) {
        let old = self.strobe;
        let get = self.is_get::<false>();
        self.strobe = if get { self.out } else { old };
        if self.ports.is_some() {
            self.settle_ports(get);
        }
        if old || self.strobe {
            self.latched = self.pads;
        }
        self.enhanced_dots::<VIDEO>(1);
        if self.ratio.has_fourth_dot(self.cycles) {
            self.fourth_dots += 1;
            self.enhanced_dots::<VIDEO>(1);
        }
        self.nmi = self.ppu.nmi();
        self.irq = self.apu.irq() || self.ppu.board.irq() || self.chip().irq();
        self.apu.tick_without_restart();
        self.advance_board(1);
        self.chip().tick(false);
        self.cycles += 1;
    }

    /// What answers the CPU, apart from the controller ports.
    fn enhanced_read(&mut self, a: u16) -> u8 {
        match a {
            0..0x800 => self.memory.bytes[usize::from(a)],
            0x800..0x2000 => *self.ppu.board.upper_ram(a),
            0x2000..=0x2007 => self.ppu.read_um6578(a),
            0x2040..=0x207f => self.chip().palette[usize::from(a - 0x2040)],
            0x4020.. => {
                let board = self.ppu.board.cpu_fetch(a, self.open, self.cycles);
                let value = self.chip().read(a).unwrap_or(board);
                match &self.ports {
                    Some(ports) if a == 0x4026 => value & !ports.pulls_low(),
                    _ => value,
                }
            }
            _ => self.open,
        }
    }

    fn enhanced_write(&mut self, a: u16, v: u8) {
        match a {
            0..0x800 => self.memory.bytes[usize::from(a)] = v,
            0x800..0x2000 => *self.ppu.board.upper_ram(a) = v,
            0x2000..=0x2007 => self.ppu.write_um6578(a, v),
            0x2008 => self.chip().select = v,
            0x2040..=0x207f => self.chip().palette[usize::from(a - 0x2040)] = v & 63,
            0x4014 => self.oam = Some(v),
            0x4016 => {
                self.out = v & 1 != 0;
                if let Some(ports) = &mut self.ports {
                    ports.write(v);
                }
            }
            0x4000..=0x4017 => self.apu.write(a, v),
            _ => {}
        }
        if a >= 0x4018 {
            self.chip().write(a, v);
        }
        if a >= 0x4018 || a >= 0x4000 && a >= self.ppu.board.writes_from() {
            self.ppu.board.cpu_write_at(a, v, self.cycles);
        }
    }

    fn enhanced_read_cycle<const VIDEO: bool>(&mut self, addr: u16, cpu: u16, kind: Read) -> u8 {
        self.enhanced_dots::<VIDEO>(2);
        let port = cpu & !31 | addr & 31;
        self.release(port);
        let mut value = if port == 0x4016 || port == 0x4017 {
            let i = usize::from(port & 1);
            let lines = if self.ports.is_some() {
                self.port_lines::<VIDEO, false>(i)
            } else if i == 1 && !self.pad2_connected {
                0
            } else if self.strobe {
                self.pads[i] & 1
            } else {
                self.latched[i] & 1
            };
            self.open = self.open & 0xe0 | lines;
            let data = self.enhanced_read(addr);
            self.open = data & 0xe0 | lines;
            self.reading = port;
            data & self.open
        } else {
            self.open = self.enhanced_read(addr);
            if port == 0x4015 {
                self.apu.read_status(self.internal)
            } else {
                self.open
            }
        };
        self.internal = value;
        if kind == Read::Sample {
            self.apu.supply(value);
        }
        self.end_enhanced_cycle::<VIDEO>();
        if kind == Read::Cpu && addr == 0x2002 {
            value = value & 0x9f | self.ppu.status & value & 0x60;
            (self.open, self.internal, self.ppu.latch) = (value, value, value);
        }
        value
    }

    fn enhanced_write_cycle<const VIDEO: bool>(&mut self, a: u16, v: u8) {
        self.release(0);
        (self.open, self.internal) = (v, v);
        self.enhanced_dots::<VIDEO>(2);
        self.enhanced_write(a, v);
        self.end_enhanced_cycle::<VIDEO>();
    }

    /// A running transfer takes cycles before the next access of the CPU.
    fn steal<const VIDEO: bool>(&mut self) {
        for _ in 0..MOST_BYTES {
            let free = self.ppu.video_bus_is_free();
            let Some(step) = self.chip().next_move(free) else {
                return;
            };
            self.release(0);
            self.enhanced_dots::<VIDEO>(2);
            let value = match step.source {
                Place::Bus(a) => self.enhanced_read(a),
                Place::Rom(place) => self.ppu.board.program_space(place),
            };
            (self.open, self.internal) = (value, value);
            if step.to_bus {
                self.enhanced_write(step.target, value);
            } else {
                self.ppu.board.video_bus_write(step.target, value);
            }
            self.chip().finish_move();
            self.end_enhanced_cycle::<VIDEO>();
            if !step.fast {
                return;
            }
        }
    }

    /// Sprite and sample transfers, in the order of `transfer`.
    fn enhanced_transfer<const VIDEO: bool>(&mut self, halt: u16, resume: u16) {
        let (halt, _) = self.halted(halt);
        let (resume, select) = self.halted(resume);
        let page = self.oam.take();
        let mut index = if page.is_some() { 0 } else { 256 };
        let base = u16::from(page.unwrap_or(0)) << 8;
        let mut buffered = None;
        let mut sample = self.apu.fetch();
        let mut delay = 1u8;
        self.enhanced_read_cycle::<VIDEO>(halt, halt, Read::Cpu);
        for _ in 0..1024 {
            self.poll.pending |= self.nmi && !self.poll.line;
            self.poll.line = self.nmi;
            self.poll.irq |= self.irq;
            if sample.is_none() {
                sample = self.apu.fetch();
                delay = 2;
            }
            if index == 256 && sample.is_none() {
                return;
            }
            if !self.is_get::<false>() {
                if let Some(data) = buffered.take() {
                    self.enhanced_write_cycle::<VIDEO>(0x2004, data);
                    index += 1;
                } else {
                    self.enhanced_read_cycle::<VIDEO>(resume, resume, Read::Cpu);
                }
            } else if let Some(addr) = sample.filter(|_| delay == 0) {
                self.enhanced_read_cycle::<VIDEO>(addr, select, Read::Sample);
                sample = None;
            } else if index < 256 {
                let data = self.enhanced_read_cycle::<VIDEO>(base + index, select, Read::Sprite);
                buffered = Some(data);
            } else {
                self.enhanced_read_cycle::<VIDEO>(resume, resume, Read::Cpu);
            }
            delay = delay.saturating_sub(1);
        }
        self.fault = true;
    }
}

fn step(cpu: &mut Cpu, bus: &mut impl Bus, interrupt: bool) -> Result<(), String> {
    if interrupt {
        cpu.interrupt(bus)
    } else {
        cpu.step(bus)
    }
}

/// The CPU's view of the bus.
struct Enhanced<'a, const VIDEO: bool>(&'a mut Devices);

impl<const VIDEO: bool> Bus for Enhanced<'_, VIDEO> {
    fn read(&mut self, a: u16) -> u8 {
        let bus = &mut *self.0;
        bus.steal::<VIDEO>();
        let halted = bus.is_halted::<false>();
        let rested = bus.poll;
        if halted {
            bus.enhanced_transfer::<VIDEO>(a, a);
        }
        let value = bus.enhanced_read_cycle::<VIDEO>(a, a, Read::Cpu);
        bus.sample(value);
        if halted && bus.op == 0 {
            bus.rearm(rested);
        }
        value
    }

    fn read_held(&mut self, first: u16, corrected: u16) -> bool {
        let bus = &mut *self.0;
        bus.steal::<VIDEO>();
        let halted = bus.is_halted::<false>();
        let a = if halted {
            bus.enhanced_transfer::<VIDEO>(first, corrected);
            corrected
        } else {
            first
        };
        let value = bus.enhanced_read_cycle::<VIDEO>(a, a, Read::Cpu);
        bus.sample(value);
        halted
    }

    fn write(&mut self, a: u16, v: u8) {
        self.0.steal::<VIDEO>();
        self.0.enhanced_write_cycle::<VIDEO>(a, v);
        self.0.sample(v);
    }

    fn pending_nmi(&self) -> bool {
        self.0.poll.pending
    }
}
