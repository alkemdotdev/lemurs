//! The time between device events.
//!
//! A program can only sense a device through a register, a pin or a halted
//! read. Each chip has a deadline, the first cycle on which it can change a pin,
//! halt a read or end a picture by itself. Before that cycle the chip falls
//! behind the CPU and settles its debt in one step when a register access needs
//! it. Before both deadlines the calm executor runs whole instructions.
use super::{AddressSpace, Devices, Poll, Read, Status};
use crate::cpu::{
    Bus, Cpu,
    calm::{self, Interrupts, Memory, Registers, Reply, WorkRam},
};

/// The event-driven bus takes the same cycles as the scalar one with lazy chips.
pub(crate) struct Deferred<'a, const VIDEO: bool>(pub(crate) &'a mut Devices);

impl<const VIDEO: bool> Bus for Deferred<'_, VIDEO> {
    fn read(&mut self, a: u16) -> u8 {
        self.0.read_held_cycle::<VIDEO, true>(a, a).1
    }
    fn read_held(&mut self, first: u16, corrected: u16) -> bool {
        self.0.read_held_cycle::<VIDEO, true>(first, corrected).0
    }
    fn write(&mut self, a: u16, v: u8) {
        self.0.write_cycle::<VIDEO, true>(a, v);
        self.0.sample(v);
    }
    fn pending_nmi(&self) -> bool {
        self.0.poll.pending
    }
}

/// Serve the calm executor. Each access ends its instruction.
impl<const VIDEO: bool> Registers for Deferred<'_, VIDEO> {
    fn read(&mut self, addr: u16, left: i32, open: u8) -> Reply {
        let bus = &mut *self.0;
        bus.report(left, open);
        let pins = (bus.nmi, bus.irq);
        let value = if addr & 0xe007 == 0x2002 {
            bus.read_status::<VIDEO>(addr)
        } else {
            bus.read_cycle::<VIDEO, true>(addr, addr, Read::Cpu)
        };
        // A read can move a bank too, and the executor holds the copy.
        let moved = bus.memory.copied != Some(bus.ppu.board.cpu_version());
        let left = bus.conclude::<VIDEO>(pins, moved);
        Reply { value, left }
    }

    #[cold]
    fn skip_polls(&mut self, left: i32, open: u8, length: i32) -> i32 {
        let bus = &mut *self.0;
        bus.report(left, open);
        // A poll gives the same answer if all dots of its cycle come before the
        // change. Skip whole patterns, so that each poll moves by as many dots.
        let now = bus.ppu.cycles + u64::from(bus.owed());
        let change = bus.ppu.change_of_status_byte(bus.flags_hold_until());
        let quiet = change.saturating_sub(now + 1) as u32;
        let same = bus.ratio.cycles_in(bus.cycles, quiet).min(left as u32);
        let skipped = same - same % (length as u32 * bus.ratio.pattern());
        bus.ppu
            .repeat_status_read(bus.ratio.dots_in(bus.cycles, skipped));
        left - skipped as i32
    }

    fn write(&mut self, memory: &mut Memory, addr: u16, value: u8, left: i32, open: u8) -> i32 {
        let bus = &mut *self.0;
        bus.report(left, open);
        let pins = (bus.nmi, bus.irq);
        let ram = bus.ppu.board.ram_window();
        bus.write_cycle::<VIDEO, true>(addr, value);
        let mut moved = false;
        if bus.memory.copied != Some(bus.ppu.board.cpu_version()) {
            bus.copy_windows(memory);
            // The executor looked for work RAM when it started.
            moved = !bus.ppu.board.plain_rom() || bus.ppu.board.ram_window() != ram;
        }
        bus.conclude::<VIDEO>(pins, moved)
    }
}

impl Devices {
    /// Dots that the video chip has yet to see.
    #[inline(always)]
    pub(super) fn owed(&self) -> u32 {
        if self.ratio.is_even() {
            return self.owed_dots;
        }
        let fourth = self.ratio.fourth_dots(self.cycles) - self.fourth_dots;
        self.owed_dots + fourth as u32
    }

    /// Write the fourth dots of the elapsed cycles on the bill as well.
    #[cold]
    fn bill_fourth_dots(&mut self) {
        self.owed_dots = self.owed();
        self.fourth_dots = self.ratio.fourth_dots(self.cycles);
    }

    #[inline(always)]
    pub(super) fn settle_video<const VIDEO: bool, const LAZY: bool>(&mut self) {
        if LAZY && self.owed_dots != 0 {
            if !self.ratio.is_even() {
                self.bill_fourth_dots();
            }
            self.ppu.catch_up::<VIDEO>(self.owed_dots);
            self.owed_dots = 0;
        }
    }

    #[inline(always)]
    pub(super) fn settle_sound<const LAZY: bool>(&mut self) {
        if LAZY && self.owed_cycles != 0 {
            self.apu.advance(self.owed_cycles);
            self.advance_board(self.owed_cycles);
            self.owed_cycles = 0;
        }
    }

    /// Advance both chips to the CPU's cycle.
    #[inline]
    pub(crate) fn flush<const VIDEO: bool>(&mut self) {
        self.settle_video::<VIDEO, true>();
        self.settle_sound::<true>();
    }

    /// Settle the video chip for an access to its registers or to the mapper.
    /// Give up its deadline if the access can bring an event forward. An event
    /// that comes later than expected costs one look and changes nothing.
    #[inline(always)]
    pub(super) fn reach_video<const VIDEO: bool, const LAZY: bool>(
        &mut self,
        addr: u16,
        written: Option<u8>,
    ) {
        self.settle_video::<VIDEO, LAZY>();
        if !LAZY {
            return;
        }
        self.status = Status::default();
        let board = &self.ppu.board;
        let sooner = match (addr, written) {
            // These can move the address line that clocks an MMC3.
            (0x2000..=0x3fff, Some(_)) if board.irq_enabled() => true,
            (0x2000..=0x3fff, None) => addr & 7 == 7 && board.irq_enabled(),
            (0x2000..=0x3fff, Some(value)) => match addr & 7 {
                0 => self.ppu.toggles_nmi(value),
                // Rendering sets the length of an odd picture. A visible line
                // has an earlier event, the end of its picture.
                1 => self.ppu.scanline >= 240,
                _ => false,
            },
            _ => false,
        };
        if sooner {
            self.video_until = 0;
        }
    }

    /// Settle what an access to the board depends on. A mapper that counts CPU
    /// cycles shares the debt and the deadline of the sound chip.
    #[inline(always)]
    pub(super) fn reach_board<const VIDEO: bool, const LAZY: bool>(
        &mut self,
        addr: u16,
        written: Option<u8>,
    ) {
        if !LAZY {
            return;
        }
        if self.ppu.board.ticks() {
            self.reach_sound::<LAZY>(true);
        }
        let board = &self.ppu.board;
        let reach = match written {
            Some(value) => board.write_reaches(addr, value, self.cycles),
            None => board.read_reaches(addr, self.open, self.cycles),
        };
        if reach.video {
            self.reach_video::<VIDEO, LAZY>(addr, written);
        }
        // Another bank moves no address line, so the prediction holds.
        if reach.counter && self.ppu.board.clocks_irq() {
            self.video_until = 0;
        }
    }

    /// The same for the sound chip. The caller knows whether an event can move.
    #[inline(always)]
    pub(super) fn reach_sound<const LAZY: bool>(&mut self, sooner: bool) {
        self.settle_sound::<LAZY>();
        if sooner {
            self.sound_until = 0;
        }
    }

    /// Find the next event of each chip whose last one has passed.
    #[inline]
    pub(crate) fn look_ahead<const VIDEO: bool>(&mut self) {
        if self.cycles >= self.video_until {
            self.settle_video::<VIDEO, true>();
            self.video_until = self.cycles + u64::from(self.quiet_video());
        }
        if self.cycles >= self.sound_until {
            self.settle_sound::<true>();
            self.sound_until = self.cycles + u64::from(self.quiet_sound());
        }
    }

    /// Cycles without an event from the video chip. The cycle that contains the
    /// event's dot is the first one that is not quiet.
    fn quiet_video(&self) -> u32 {
        let picture = self.ppu.dots_to(240, 0);
        let nmi = self.ppu.dots_to_nmi_change().unwrap_or(picture);
        let irq = self.ppu.dots_to_mapper_irq().unwrap_or(picture);
        let event = picture.min(nmi).min(irq);
        self.ratio.cycles_in(self.cycles, event - 1)
    }

    /// Cycles without an event from the sound chip. The pin shows an interrupt
    /// one cycle after the chip raises it.
    fn quiet_sound(&self) -> u32 {
        let board = &self.ppu.board;
        if self.irq != (self.apu.irq() || board.irq()) || board.lockstep() {
            return 0;
        }
        let irq = self.apu.cycles_to_irq().unwrap_or(u32::MAX);
        let halt = self.apu.cycles_to_halt().unwrap_or(u32::MAX);
        let quiet = irq.min(halt);
        if !board.ticks() {
            return quiet;
        }
        // Run the mapper's counter ahead.
        board.cycles_to_irq(quiet.min(LOOK_AHEAD))
    }

    /// Cycles before the earlier deadline.
    fn quiet_cycles(&self) -> u32 {
        let until = self.video_until.min(self.sound_until);
        until.saturating_sub(self.cycles) as u32
    }

    /// Read $2002 on a lazy cycle. A program that polls it rarely sees a flag
    /// change, so the second read in a row asks how long the flags hold. Until
    /// then a read needs no beam.
    fn read_status<const VIDEO: bool>(&mut self, addr: u16) -> u8 {
        let end = self.ppu.cycles + u64::from(self.owed() + self.ratio.longest_cycle());
        if end < self.status.holds_until {
            self.release(addr);
            self.before::<VIDEO, true>();
            self.open = self.ppu.read_status_ahead(self.owed());
            self.internal = self.open;
            self.after::<VIDEO, true>();
            return self.open;
        }
        let waiting = self.status.polled;
        let value = self.read_cycle::<VIDEO, true>(addr, addr, Read::Cpu);
        self.status.polled = true;
        if waiting {
            self.status.holds_until = self.flags_hold_until();
        }
        value
    }

    /// The dot before which no flag in $2002 changes by itself.
    fn flags_hold_until(&self) -> u64 {
        if self.ppu.cycles < self.status.holds_until {
            self.status.holds_until
        } else {
            self.ppu.cycles + u64::from(self.ppu.dots_to_status_change())
        }
    }

    /// Run whole instructions up to the next event. Return whether a register
    /// access ended the window with a request that the CPU has yet to see.
    pub(crate) fn run_calm<const VIDEO: bool>(&mut self, cpu: &mut Cpu) -> Result<bool, String> {
        if !self.ppu.board.plain_rom() {
            return Ok(false);
        }
        let Some(mut interrupts) = self.resting_inputs(cpu.p & 4 != 0) else {
            return Ok(false);
        };
        self.left = self.quiet_cycles() as i32;
        // An instruction that failed in the last picture never came to its end.
        self.cycle = 0;
        // The executor holds all memory while the devices serve its accesses.
        let mut memory = std::mem::take(&mut self.memory.bytes);
        self.copy_windows(&mut memory);
        // Any other access to work RAM goes through the board, which then needs it.
        let window = self.ppu.board.ram_window();
        let mut lent = window.is_some().then(|| self.ppu.board.take_ram());
        let (range, writable) = window.unwrap_or((0..0, false));
        let view = memory.as_mut_array().expect("the whole address space");
        let work_ram = WorkRam {
            bytes: lent.as_mut().map_or(&mut [], |ram| &mut ram[range]),
            writable,
        };
        let (left, start) = (self.left, self.cycles);
        let registers = &mut Deferred::<VIDEO>(self);
        let (left, open) = calm::run(cpu, view, work_ram, registers, left, &mut interrupts);
        self.memory.bytes = memory;
        if let Some(ram) = lent {
            self.ppu.board.put_ram(ram);
        }
        self.report(left, open);
        self.left = 0;
        self.entered += u64::from(interrupts.entered);
        let ended = self.cycle != 0;
        if ended {
            self.end(cpu.p, cpu.p)?;
        } else if self.cycles != start {
            self.poll = Poll {
                line: self.nmi,
                irq: interrupts.accepted,
                previous_irq: interrupts.accepted,
                ..Poll::default()
            };
        }
        Ok(ended)
    }

    /// The interrupt inputs, if they rest and the CPU has either accepted one or
    /// has none to accept.
    fn resting_inputs(&self, masked: bool) -> Option<Interrupts> {
        let poll = &self.poll;
        let accepted = poll.nmi || poll.previous_irq;
        let changed = poll.line != self.nmi || (poll.irq || poll.previous_irq) && !self.irq;
        let undecided = !accepted && (poll.pending || poll.irq || self.irq && !masked);
        if changed || undecided || self.oam.is_some() {
            return None;
        }
        Some(Interrupts {
            line: self.irq,
            edge: poll.pending,
            accepted,
            entered: 0,
        })
    }

    /// The executor ran quiet cycles on RAM and ROM since it last called.
    #[inline(always)]
    fn report(&mut self, left: i32, open: u8) {
        let ran = (self.left - left) as u32;
        if ran == 0 {
            return;
        }
        self.left = left;
        self.release(0);
        self.open = open;
        self.internal = open;
        // A $4016 write leaves the strobe behind only on an odd cycle.
        self.latch_pads();
        self.cycles += u64::from(ran);
        self.owed_cycles += ran;
        self.owed_dots += 3 * ran;
    }

    /// Finish the instruction that made a register access. Return the cycles
    /// before the next event, or zero if the executor has to stop here.
    #[inline(always)]
    fn conclude<const VIDEO: bool>(&mut self, (nmi, irq): (bool, bool), stop: bool) -> i32 {
        self.look_ahead::<VIDEO>();
        if self.irq == irq && self.nmi <= nmi && self.oam.is_none() && !stop {
            // Reading $2002 can lower the NMI line.
            self.poll.line = self.nmi;
            self.left = self.quiet_cycles() as i32;
            return self.left;
        }
        // Both lines rested while the instruction read its operands. Then the
        // CPU sampled the line that this access moved.
        self.poll = Poll {
            line: nmi,
            irq,
            ..Poll::default()
        };
        (self.op, self.cycle) = (0xad, 3);
        self.sample(0);
        self.left = 0;
        0
    }

    /// Finish as much of a sprite transfer as fits before the next event. Each
    /// byte takes a read and a write. Return the number of bytes, which is zero
    /// if the video chip or a held register would notice them one by one.
    pub(super) fn copy_sprites<const VIDEO: bool>(&mut self, from: u16, resume: u16) -> u16 {
        let bytes_left = 0x100 - u32::from(from & 0xff);
        let count = (self.quiet_cycles() / 2).min(bytes_left);
        // The DMA unit drives five address lines while the CPU still selects
        // its own register. A few mapper chips watch the writes to $2004.
        let watched = self.ppu.board.writes_from() <= 0x2004;
        if count == 0 || resume & 0xffe0 == 0x4000 || watched {
            return 0;
        }
        self.reach_video::<VIDEO, true>(0x2004, Some(0));
        let rest = self.ppu.dots_sprites_rest();
        let count = count.min(self.ratio.cycles_in(self.cycles, rest) / 2) as usize;
        let page = match from {
            0..=0x1fff => self.memory.bytes.get(usize::from(from & 0x7ff)..),
            // A window where nothing answers repeats the last byte on the bus.
            0x8000..
                if self.ppu.board.plain_rom()
                    && self.memory.copied == Some(self.ppu.board.cpu_version()) =>
            {
                self.memory.bytes.get(usize::from(from)..)
            }
            0x8000.. => None,
            _ => self.ppu.board.ram_at(from),
        };
        let mut bytes = [0; 0x100];
        let Some(page) = page.and_then(|page| page.get(..count)) else {
            return 0;
        };
        bytes[..count].copy_from_slice(page);
        let Some(&last) = bytes[..count].last() else {
            return 0;
        };
        let cycles = 2 * count as u32;
        let dots = self.ratio.dots_in(self.cycles, cycles);
        // The pads see the cycle on which the copy starts.
        self.release(0);
        self.latch_pads();
        self.cycles += u64::from(cycles);
        self.owed_cycles += cycles;
        self.fourth_dots = self.ratio.fourth_dots(self.cycles);
        let after = 1 + u32::from(self.ratio.has_fourth_dot(self.cycles - 1));
        self.ppu.copy_sprites::<VIDEO>(&bytes[..count], dots, after);
        self.open = last;
        self.internal = last;
        count as u16
    }

    /// The strobe follows OUT on an even cycle. Call this after one has passed.
    #[inline(always)]
    fn latch_pads(&mut self) {
        if self.strobe || self.out {
            self.strobe = self.out;
            self.latched = self.pads;
        }
        if self.ports.is_some() {
            self.settle_ports(true);
        }
    }

    pub(crate) fn ram(&self) -> &[u8; 2048] {
        self.memory
            .bytes
            .first_chunk()
            .expect("work RAM comes first")
    }

    pub(crate) fn ram_mut(&mut self) -> &mut [u8; 2048] {
        self.memory
            .bytes
            .first_chunk_mut()
            .expect("work RAM comes first")
    }

    /// Copy the ROM windows that moved since the last time. A write to program
    /// memory itself copies them all.
    fn copy_windows(&mut self, memory: &mut [u8]) {
        let board = &self.ppu.board;
        let version = board.cpu_version();
        if self.memory.copied == Some(version) {
            return;
        }
        let written = self
            .memory
            .copied
            .is_none_or(|old| !old.same_bytes(version));
        self.memory.copied = Some(version);
        let windows = board
            .rom_windows()
            .into_iter()
            .zip(&mut self.memory.windows);
        for (slot, (new, old)) in windows.enumerate() {
            if written || *old != Some(new) {
                let at = 0x8000 + (slot << 11);
                board.copy_window(new, &mut memory[at..at + 0x800]);
                *old = Some(new);
            }
        }
    }
}

/// How far a mapper's counter runs ahead at once. A loop that polls a register of
/// the mapper throws the rest away each time.
const LOOK_AHEAD: u32 = 512;

/// Work RAM as it powers on, with no ROM mapped yet.
pub(super) fn memory(ram: &[u8; 2048]) -> AddressSpace {
    let mut bytes = vec![0; size_of::<Memory>()].into_boxed_slice();
    bytes[..ram.len()].copy_from_slice(ram);
    AddressSpace {
        bytes,
        windows: [None; 16],
        copied: None,
    }
}

#[cfg(test)]
mod tests;
