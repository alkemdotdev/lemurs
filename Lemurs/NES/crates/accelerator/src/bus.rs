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
    apu: Apu,
    prg: Box<[u8]>,
    wram: Box<[u8]>,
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
        // The accelerated board has 32 KiB PRG, 8 KiB CHR ROM and ordinary
        // two-screen mirroring. Reject trainers, extra chips and ambiguous headers.
        if image.len() != 40976 || image[..6] != *b"NES\x1a\x02\x01" || image[6] > 1 {
            return Err("native replay needs NROM-256 with 8 KiB CHR ROM".into());
        }
        let wram = match image[7] {
            0 if image[8] <= 1 && image[9..].starts_with(&[0; 7]) => vec![0; 8192],
            8 if image[8..12] == [0; 4]
                && matches!(image[12], 0 | 2)
                && image[13..15] == [0; 2]
                && image[15] <= 1 =>
            {
                vec![]
            }
            _ => return Err("unsupported board or timing for native replay".into()),
        };
        let mut ppu = Ppu::new(&image[32784..], image[6] != 0);
        ppu.dot = BOOT_DOT;
        ppu.cycles = u64::from(BOOT_DOT);
        Ok(Self {
            ram: RAM,
            prg: image[16..32784].into(),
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
