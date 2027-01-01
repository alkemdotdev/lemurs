//! The CPU access is between the second and third PPU dots of the cycle.
//! Follows NES/Console.lean and NES/Bus.lean. No per-game timing decisions.
use crate::{apu::Apu, cpu::Bus, ppu::Ppu};

include!(concat!(env!("OUT_DIR"), "/boot_generated.rs"));

#[derive(Clone, Copy, Default)]
struct Poll {
    line: bool,
    pending: bool,
    nmi: bool,
    irq: bool,
    previous_irq: bool,
}

#[derive(Clone, Copy, PartialEq)]
enum Read {
    Cpu,
    Sprite,
    Sample,
}

pub(crate) struct Devices {
    pub(crate) ppu: Ppu,
    pub(crate) batched: bool,
    pub(crate) loop_changed: bool,
    // Both quantities are in video dots. Until blank counts from the CPU's
    // current time, even when the video chip still owes delayed dots.
    until_blank: u32,
    delayed: u32,
    pub(crate) cycles: u64,
    pub(crate) ram: [u8; 2048],
    pub(crate) pads: [u8; 2],
    pub(crate) fault: bool,
    pub(crate) apu: Apu,
    prg: Box<[u8]>,
    pub(crate) wram: Box<[u8]>,
    poll: Poll,
    entry: bool,
    op: u8,
    cycle: u8,
    irq: bool,
    nmi: bool,
    open: u8,
    internal: u8,
    latched: [u8; 2],
    reading: u16,
    strobe: bool,
    out: bool,
    oam: Option<u8>,
}

impl Devices {
    pub(crate) fn new(image: &[u8]) -> Result<Self, String> {
        let (header, data) = image.split_at_checked(16).ok_or("truncated iNES header")?;
        if !header.starts_with(b"NES\x1a") || header[6] > 1 {
            return Err("expected NROM with two-screen mirroring and no trainer or battery".into());
        }
        let vertical = header[6] != 0;
        let wram = match header[7] {
            0 if header[8] <= 1 && header[9..] == [0; 7] => vec![0; 8192],
            8 if header[8..12] == [0; 4]
                && matches!(header[12], 0 | 2)
                && header[13..15] == [0; 2]
                && header[15] <= 1 =>
            {
                vec![]
            }
            _ => return Err("unsupported board or timing for native replay".into()),
        };
        let (prg, mut ppu) = match (header[4], header[5], data.len()) {
            (2, 1, 40960) => (data[..32768].into(), Ppu::new(&data[32768..], vertical)),
            (1, 0, 16384) if header[7] == 0 => {
                // NROM-128 ignores A14. Mirror once at load so the CPU and DMA
                // keep the same fixed 32 KiB read window on both boards.
                (
                    data.repeat(2).into_boxed_slice(),
                    Ppu::with_chr_ram(vertical),
                )
            }
            _ => {
                return Err(
                    "expected NROM-256 with 8 KiB CHR ROM or iNES NROM-128 with CHR RAM".into(),
                );
            }
        };
        ppu.dot = BOOT_DOT;
        ppu.cycles = u64::from(BOOT_DOT);
        Ok(Self {
            ram: RAM,
            prg,
            wram: wram.into_boxed_slice(),
            ppu,
            batched: false,
            loop_changed: false,
            until_blank: 0,
            delayed: 0,
            apu: Apu::new(GET_FIRST),
            cycles: 0,
            pads: [0; 2],
            latched: [0; 2],
            reading: 0,
            strobe: false,
            out: false,
            poll: Poll::default(),
            entry: false,
            op: 0,
            cycle: 0,
            nmi: false,
            irq: false,
            open: 0,
            internal: 0,
            oam: None,
            fault: false,
        })
    }

    pub(crate) fn soft_reset(&mut self) {
        // Public instruction boundaries have no outstanding video work.
        debug_assert_eq!(self.delayed, 0);
        self.until_blank = 0;
        self.ppu.soft_reset();
        self.apu.soft_reset();
        self.oam = None;
        self.poll = Poll {
            line: self.poll.line,
            ..Poll::default()
        };
    }

    #[inline]
    pub(crate) fn completed(&self) -> u64 {
        self.ppu.frame + u64::from(self.ppu.scanline >= 240)
    }

    #[inline]
    pub(crate) fn interrupt(&self) -> bool {
        self.poll.nmi || self.poll.previous_irq
    }

    #[inline]
    pub(crate) fn begin(&mut self, entry: bool) {
        self.cycle = 0;
        self.entry = entry;
        if entry {
            self.poll.pending |= self.poll.nmi;
        }
    }

    #[inline]
    pub(crate) fn end(&mut self, old: u8, current: u8) {
        // RTI restores I before polling. PLP, CLI and SEI act later.
        let p = if self.op == 0x40 { current } else { old };
        if self.op == 0 || p & 4 != 0 {
            self.poll.irq = false;
            self.poll.previous_irq = false;
        }
    }

    #[inline]
    fn sample(&mut self, data: u8) {
        if self.cycle == 0 {
            self.op = if self.entry { 0 } else { data };
        }
        self.cycle += 1;
        let before = self.poll;
        self.poll = Poll {
            line: self.nmi,
            pending: before.pending || (self.nmi && !before.line),
            nmi: before.pending,
            irq: self.irq,
            previous_irq: before.irq,
        };
        if self.op == 0 {
            // Reset, BRK and the interrupt entry inhibit the NMI latch on T5/T6.
            match self.cycle {
                5 => {
                    self.poll = Poll {
                        line: self.nmi && before.line,
                        ..before
                    }
                }
                6 => {
                    self.poll.pending = false;
                    self.poll.line = self.nmi && (before.line || before.pending);
                }
                _ => {}
            }
        } else if self.op & 31 == 0x10 {
            match self.cycle {
                3 => {
                    self.poll.nmi = before.nmi;
                    self.poll.previous_irq = before.previous_irq;
                }
                4 => self.poll.previous_irq |= before.previous_irq,
                _ => {}
            }
        }
    }

    #[inline]
    fn release(&mut self, addr: u16) {
        if self.reading != 0 && self.reading != addr {
            if !self.strobe {
                let pad = &mut self.latched[(self.reading & 1) as usize];
                *pad = (*pad >> 1) | 128;
            }
            self.reading = 0;
        }
    }

    #[inline]
    fn external(&mut self, a: u16) -> u8 {
        match a {
            0..=0x1fff => self.ram[(a & 2047) as usize],
            0x2000..=0x3fff => self.ppu.cpu_read(a),
            0x6000..=0x7fff if !self.wram.is_empty() => self.wram[(a & 8191) as usize],
            0x8000.. => self.prg[(a & 32767) as usize],
            _ => self.open,
        }
    }

    #[inline]
    fn before<const VIDEO: bool>(&mut self) {
        self.step_video::<VIDEO>(2);
    }

    #[inline]
    fn after<const VIDEO: bool>(&mut self) {
        let old = self.strobe;
        if self.apu.even {
            self.strobe = self.out;
        }
        if old || self.strobe {
            self.latched = self.pads;
        }
        self.step_video::<VIDEO>(1);
        self.nmi = self.ppu.nmi();
        self.irq = self.apu.irq();
        self.apu.tick();
        self.cycles += 1;
    }

    // Delay only visible lines. Vblank and the pre-render line keep clocking.
    // The CPU cannot read delayed status: flush before any video register access.
    #[inline]
    fn step_video<const VIDEO: bool>(&mut self, n: u32) {
        if !self.batched {
            for _ in 0..n {
                self.ppu.tick::<VIDEO>();
            }
        } else if self.until_blank > n {
            self.delayed += n;
            self.until_blank -= n;
        } else {
            self.flush::<VIDEO>();
            for _ in 0..n {
                self.ppu.tick::<VIDEO>();
            }
            self.until_blank = if self.ppu.scanline < 240 {
                (240 - u32::from(self.ppu.scanline)) * 341 - u32::from(self.ppu.dot)
            } else {
                0
            };
        }
    }
    #[inline]
    pub(crate) fn flush<const VIDEO: bool>(&mut self) {
        if self.delayed != 0 {
            self.ppu.catch_up::<VIDEO>(self.delayed);
            self.delayed = 0;
        }
    }
    // Only read-only RAM/ROM loops. All pins must stay quiet until the next
    // visible-frame boundary. The original slow path handles the final lap.
    // Neither limit changes emulation. Ignore long loops and small savings.
    #[inline(never)]
    pub(crate) fn repeat_wait(&mut self, lap: u64) {
        if self.until_blank <= 3
            || self.oam.is_some()
            || self.reading != 0
            || self.strobe
            || self.out
            || self.nmi
            || self.irq
            || self.poll.line
            || self.poll.nmi
            || self.poll.pending
            || self.poll.previous_irq
            || self.poll.irq
            || lap == 0
            || lap >= 512
        {
            return;
        }
        // Keep one dot in reserve. No interrupt edge occurs inside this
        // window. The CPU must run the instruction that crosses the boundary.
        let lap = lap as u32;
        let n = (self.until_blank - 1) / 3 / lap * lap;
        if n <= 32 || !self.apu.quiet(n) {
            return;
        }
        self.cycles += u64::from(n);
        self.delayed += 3 * n;
        self.until_blank -= 3 * n;
    }

    // During a DMC sample the CPU is still driving its own device select.
    fn read_cycle<const VIDEO: bool>(&mut self, addr: u16, cpu: u16, kind: Read) -> u8 {
        self.before::<VIDEO>();
        if addr & 0xe000 == 0x2000 {
            self.flush::<VIDEO>();
        }
        self.loop_changed |= (0x2000..0x8000).contains(&addr) || kind != Read::Cpu;
        let port = (cpu & !31) | (addr & 31);
        self.release(port);
        let mut value = if port == 0x4016 || port == 0x4017 {
            let i = (port & 1) as usize;
            let pad = if self.strobe {
                self.pads[i]
            } else {
                self.latched[i]
            };
            self.open = (self.open & 0xe0) | (pad & 1);
            let data = self.external(addr);
            self.open = (data & 0xe0) | (pad & 1);
            self.reading = port;
            data & self.open
        } else {
            self.open = self.external(addr);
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
        self.after::<VIDEO>();
        if kind == Read::Cpu && addr & 0xe007 == 0x2002 {
            self.flush::<VIDEO>();
            value = (value & 0x9f) | (self.ppu.status & value & 0x60);
            self.open = value;
            self.internal = value;
            self.ppu.latch = value;
        }
        value
    }

    fn write_cycle<const VIDEO: bool>(&mut self, a: u16, v: u8) {
        self.loop_changed = true;
        self.release(0);
        self.open = v;
        self.internal = v;
        self.before::<VIDEO>();
        match a {
            0..=0x1fff => self.ram[(a & 2047) as usize] = v,
            0x2000..=0x3fff => {
                self.flush::<VIDEO>();
                self.ppu.cpu_write(a, v)
            }
            0x4014 => self.oam = Some(v),
            0x4016 => self.out = v & 1 != 0,
            0x4000..=0x4017 => self.apu.write(a, v),
            0x6000..=0x7fff if !self.wram.is_empty() => self.wram[(a & 8191) as usize] = v,
            _ => {}
        }
        self.after::<VIDEO>();
    }

    // RDY stalls a read, never a write. A sample fetch can displace a
    // sprite read, but each sprite write consumes exactly one buffered byte.
    fn transfer<const VIDEO: bool>(&mut self, halt: u16, resume: u16) {
        let page = self.oam.take();
        let mut index = if page.is_some() { 0 } else { 256 };
        let base = u16::from(page.unwrap_or(0)) << 8;
        let mut buffered = None;
        let mut dmc = self.apu.fetch();
        let mut delay = 1u8;
        self.read_cycle::<VIDEO>(halt, halt, Read::Cpu);
        for _ in 0..1024 {
            self.poll.pending |= self.nmi && !self.poll.line;
            self.poll.line = self.nmi;
            self.poll.irq |= self.irq;
            if dmc.is_none() {
                dmc = self.apu.fetch();
                delay = 2;
            }
            if index == 256 && dmc.is_none() {
                return;
            }
            if self.apu.even {
                if let Some(addr) = dmc.filter(|_| delay == 0) {
                    self.read_cycle::<VIDEO>(addr, resume, Read::Sample);
                    dmc = None;
                } else if index < 256 {
                    buffered = Some(self.read_cycle::<VIDEO>(base + index, resume, Read::Sprite));
                } else {
                    self.read_cycle::<VIDEO>(resume, resume, Read::Cpu);
                }
            } else if let Some(data) = buffered.take() {
                self.write_cycle::<VIDEO>(0x2004, data);
                index += 1;
            } else {
                self.read_cycle::<VIDEO>(resume, resume, Read::Cpu);
            }
            delay = delay.saturating_sub(1);
        }
        self.fault = true;
    }

    #[inline]
    fn read_held_cycle<const VIDEO: bool>(&mut self, halt: u16, resume: u16) -> (bool, u8) {
        let stall = self.oam.is_some() || self.apu.fetch().is_some() || self.apu.abort_halt();
        if stall {
            self.loop_changed = true;
            self.transfer::<VIDEO>(halt, resume);
        }
        let addr = if stall { resume } else { halt };
        let value = self.read_cycle::<VIDEO>(addr, addr, Read::Cpu);
        self.sample(value);
        (stall, value)
    }
}

// Select output once per picture. Both specializations keep the same
// interrupt polling, controller reads, sprite evaluation and DMA cycles.
pub(crate) struct Cycles<'a, const VIDEO: bool>(pub(crate) &'a mut Devices);

impl<const VIDEO: bool> Bus for Cycles<'_, VIDEO> {
    fn read(&mut self, a: u16) -> u8 {
        self.0.read_held_cycle::<VIDEO>(a, a).1
    }
    fn read_held(&mut self, first: u16, corrected: u16) -> bool {
        self.0.read_held_cycle::<VIDEO>(first, corrected).0
    }
    fn write(&mut self, a: u16, v: u8) {
        self.0.write_cycle::<VIDEO>(a, v);
        self.0.sample(v);
    }
    fn pending_nmi(&self) -> bool {
        self.0.poll.pending
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    fn fixture() -> Devices {
        let mut image = vec![0; 40976];
        image[..6].copy_from_slice(b"NES\x1a\x02\x01");
        Devices::new(&image).unwrap()
    }

    fn nrom128() -> Vec<u8> {
        let mut rom = vec![0; 16 + 16384];
        rom[..6].copy_from_slice(b"NES\x1a\x01\x00");
        rom
    }

    #[test]
    fn nrom128_mirrors_both_ends_of_prg_and_the_reset_vector() {
        let mut image = nrom128();
        image[16] = 0x45;
        image[16 + 0x3ffc..].copy_from_slice(&[0x34, 0x81, 0x47, 0x91]);
        for vertical in [0, 1] {
            image[6] = vertical;
            let mut bus = Devices::new(&image).unwrap();
            for base in [0x8000, 0xc000] {
                assert_eq!(bus.external(base), 0x45);
                assert_eq!(bus.external(base + 0x3ffc), 0x34);
                assert_eq!(bus.external(base + 0x3fff), 0x91);
            }
            for load in [crate::Machine::load, crate::Machine::load_batched] {
                assert_eq!(load(&image).unwrap().cpu.pc, 0x8134);
            }
        }
    }

    #[test]
    fn pattern_uploads_round_trip_through_buffered_ppudata() {
        for load in [crate::Machine::load, crate::Machine::load_batched] {
            let mut machine = load(&nrom128()).unwrap();
            let bus = &mut machine.bus;
            // Wait out the power-on write inhibit before setting PPUADDR.
            for _ in 0..30_000 {
                bus.read_cycle::<false>(0x8000, 0x8000, Read::Cpu);
            }
            let seek = |bus: &mut Devices, address: u16| {
                bus.write_cycle::<false>(0x2006, (address >> 8) as u8);
                bus.write_cycle::<false>(0x2006, address as u8);
            };
            let read = |bus: &mut Devices| bus.read_cycle::<false>(0x2007, 0x2007, Read::Cpu);
            for (address, byte) in [(0, 0xa1), (0x1fff, 0xb2), (0x2000, 0xc3)] {
                seek(bus, address);
                bus.write_cycle::<false>(0x2007, byte);
            }
            seek(bus, 0x1fff);
            read(bus); // prime the data buffer
            assert_eq!(read(bus), 0xb2);
            assert_eq!(read(bus), 0xc3);
            seek(bus, 0);
            read(bus);
            assert_eq!(read(bus), 0xa1);
        }
    }

    #[test]
    fn cartridge_ram_exposes_only_the_mapped_window() {
        let mut machine = crate::Machine::load(&nrom128()).unwrap();
        machine.bus.write_cycle::<false>(0x6000, 0x43);
        machine.bus.write_cycle::<false>(0x7fff, 0x22);
        assert_eq!(machine.cartridge_ram().len(), 8192);
        assert_eq!(machine.cartridge_ram()[0], 0x43);
        assert_eq!(machine.cartridge_ram()[8191], 0x22);

        let mut nes2 = vec![0; 40976];
        nes2[..6].copy_from_slice(b"NES\x1a\x02\x01");
        nes2[7] = 8;
        let machine = crate::Machine::load(&nes2).unwrap();
        assert!(machine.cartridge_ram().is_empty());
    }

    #[test]
    fn nrom128_rejects_other_boards_bad_sizes_and_ambiguous_headers() {
        for (byte, value) in [
            (0, 0),
            (4, 2),
            (5, 1),
            (6, 2),
            (6, 4),
            (6, 8),
            (6, 16),
            (7, 8),
            (7, 16),
            (8, 2),
            (9, 1),
            (15, 1),
        ] {
            let mut image = nrom128();
            image[byte] = value;
            assert!(Devices::new(&image).is_err(), "header[{byte}] = {value}");
        }
        let mut image = nrom128();
        for end in [0, 15, 16, image.len() - 1] {
            assert!(Devices::new(&image[..end]).is_err());
        }
        image.push(0);
        assert!(Devices::new(&image).is_err());
    }

    #[test]
    fn oam_dma_keeps_the_cpu_port_select() {
        // With $4016 held, DMA accesses whose low five bits select a pad
        // clock that pad. Without the held port neither latch should shift.
        for (resume, expected) in [(0x4016, [255, 255]), (0x8000, [0, 0])] {
            let mut bus = fixture();
            bus.oam = Some(2);
            bus.transfer::<false>(0x8000, resume);
            assert!(!bus.fault);
            assert_eq!(bus.latched, expected);
        }
    }

    #[test]
    fn held_read_uses_the_corrected_address_after_halt() {
        let mut bus = fixture();
        bus.apu.write(0x4015, 0x10);
        for _ in 0..3 {
            bus.apu.tick();
        }
        assert!(bus.apu.fetch().is_some());
        // The alignment read on $4016 clocks the first bit when the
        // sample get releases the address. The final read sees bit two.
        let (stalled, _) = bus.read_held_cycle::<false>(0x8000, 0x4016);
        assert!(stalled);
        assert_eq!(bus.reading, 0x4016);
        assert_eq!(bus.latched[0], 0x80);
    }
}

#[cfg(test)]
mod batch_tests;
