//! Opt-in Lean-derived NTSC NES accelerator. Every step produces one
//! picture and returns at the same instruction boundary as Console.runFrame.
//! CPU-visible bus behavior, rendering and timing are in scope. Audio is opt-in.
//! Arbitrary mappers and interactive mid-cycle inspection require the reference.
#![forbid(unsafe_code)]
mod apu;
mod board;
mod bus;
mod cpu;
mod ppu;

pub use board::Mmc3Chip;
use bus::{Cycles, Deferred, Devices};
use cpu::{Bus, Cpu};
use std::hash::{Hash, Hasher};

pub const AREA: usize = 256 * 240;

/// View of one instruction boundary. Pixel planes are in native row-major order.
pub struct Frame<'a> {
    pub cycles: u64,
    pub scanline: u16,
    pub dot: u16,
    pub pc: u16,
    pub registers: [u8; 5],
    pub ram: &'a [u8; 2048],
    pub colors: &'a [u8],
    /// Mono 48kHz PCM for this frame. Empty unless enabled at boot.
    pub audio: &'a [i16],
    pub emphasis: &'a [u8],
}

/// Choose which scanlines to keep. State-only frames never write a video plane.
#[derive(Clone, Copy, Debug)]
pub enum Output {
    Full,
    State,
    /// Zero-based scanlines, inclusive first and exclusive end.
    Rows {
        first: u16,
        end: u16,
    },
}

/// Clone at a completed instruction boundary to branch an input search.
/// The fork owns all CPU, bus, video, clock and controller state.
///
/// Equality compares the whole machine, including cartridge contents,
/// pending transfers and retained output. A search must also compare its
/// own rule and score history.
#[derive(Clone, PartialEq, Eq)]
pub struct Machine {
    cpu: Cpu,
    bus: Devices,
}

// Pick candidate buckets without hashing the cartridge or video planes.
// Hash matches can hide different latches, interrupts or even different games.
// Always compare the complete machines before sharing their continuations.
impl Hash for Machine {
    fn hash<H: Hasher>(&self, state: &mut H) {
        self.cpu.hash(state);
        self.bus.cycles.hash(state);
        self.bus.pads.hash(state);
        self.ram().hash(state);
    }
}

impl Machine {
    /// A cold NTSC boot with FCEUX startup alignment and a fixed board.
    pub fn load(rom: &[u8]) -> Result<Self, String> {
        Self::boot(rom, false, None)
    }

    /// Enable the same 48kHz unfiltered DAC output as Lean's BenchAudio.
    /// The audio clock follows every CPU cycle including DMA and skipped waits.
    pub fn load_with_audio(rom: &[u8], event_driven: bool) -> Result<Self, String> {
        let mut machine = Self::boot(rom, true, None)?;
        machine.bus.event_driven = event_driven;
        Ok(machine)
    }

    /// Choose an MMC3 die for a board whose physical revision is known.
    /// The header still determines bank sizes, RAM and mirroring.
    pub fn load_mmc3(rom: &[u8], chip: Mmc3Chip, event_driven: bool) -> Result<Self, String> {
        let mut machine = Self::boot(rom, false, Some(chip))?;
        machine.bus.event_driven = event_driven;
        Ok(machine)
    }

    fn boot(rom: &[u8], audio: bool, chip: Option<Mmc3Chip>) -> Result<Self, String> {
        let mut bus = Devices::new(rom)?;
        if let Some(chip) = chip {
            bus.ppu.board.set_chip(chip)?;
        }
        if audio {
            bus.apu.enable_audio();
        }
        let mut cpu = Cpu {
            pc: 0,
            a: 0,
            x: 0,
            y: 0,
            sp: 0,
            p: 0x24,
        };
        bus.begin(true);
        cpu.reset(&mut Cycles::<false>(&mut bus));
        bus.end(cpu.p, cpu.p)?;
        Ok(Self { cpu, bus })
    }

    /// Opt in to the experimental frame-boundary engine. Boot uses the
    /// same scalar reset as load. Register accesses force video to catch up.
    pub fn load_event_driven(rom: &[u8]) -> Result<Self, String> {
        Self::load_with_ports(rom, true, true)
    }

    /// Cold-start a movie with a standard pad on port 1 and an optional second pad.
    pub fn load_with_ports(
        rom: &[u8],
        event_driven: bool,
        pad2_connected: bool,
    ) -> Result<Self, String> {
        let mut machine = Self::load(rom)?;
        machine.bus.event_driven = event_driven;
        machine.bus.pad2_connected = pad2_connected;
        Ok(machine)
    }

    /// Press reset between frames. Preserve memory, CPU registers and the
    /// clocks, then perform the seven real reset reads using the current PC
    /// and stack pointer. A reset never selects a new boot profile.
    pub fn soft_reset(&mut self) {
        self.bus.soft_reset();
        self.bus.begin(true);
        self.cpu.reset(&mut Cycles::<false>(&mut self.bus));
        // A reset never starts a transfer, so it cannot report a DMA fault.
        let _ = self.bus.end(self.cpu.p, self.cpu.p);
    }

    /// Read through the current CPU mapping, including disabled RAM and open bus.
    pub fn peek_cartridge(&self, address: u16) -> Option<u8> {
        (address >= 0x6000).then(|| self.bus.peek_cartridge(address))
    }

    /// CPU work RAM at the current instruction boundary.
    pub fn ram(&self) -> &[u8; 2048] {
        self.bus.ram()
    }

    /// Color and emphasis bytes of the most recent rendered span, if any.
    /// State-only steps leave these buffers unchanged. Read them immediately
    /// after a video step or from a checkpoint taken at that boundary.
    pub fn last_video(&self) -> Option<(&[u8], &[u8])> {
        self.bus.ppu.planes()
    }

    /// The physical cartridge RAM, distinct from the CPU's 2 KiB
    /// of internal RAM. An empty slice means the board has no such chip.
    pub fn cartridge_ram(&self) -> &[u8] {
        self.bus.ppu.board.ram()
    }

    /// Advance until a new picture has completed. Always include DMA and lag.
    pub fn run_frame(&mut self, pads: [u8; 2]) -> Result<Frame<'_>, String> {
        self.advance(pads, Output::Full)
    }

    pub fn advance(&mut self, pads: [u8; 2], output: Output) -> Result<Frame<'_>, String> {
        if !self.bus.pad2_connected && pads[1] != 0 {
            return Err("controller 2 is disconnected".into());
        }
        match output {
            Output::Full => self.bus.ppu.prepare_video(),
            Output::State => return self.execute::<false>(pads),
            Output::Rows { first, end } if first < end && end <= 240 => {
                self.bus.ppu.prepare_rows(first, end)
            }
            Output::Rows { .. } => return Err("expected 0 <= first < end <= 240".into()),
        }
        self.execute::<true>(pads)
    }

    fn execute<const VIDEO: bool>(&mut self, pads: [u8; 2]) -> Result<Frame<'_>, String> {
        let Self { cpu, bus } = self;
        bus.apu.begin_frame();
        bus.pads = pads;
        let done = bus.completed() + 1;
        let result = if bus.event_driven {
            Self::run_event_driven::<VIDEO>(cpu, bus, done)
        } else {
            Self::run_scalar::<VIDEO>(cpu, bus, done)
        };
        bus.flush::<VIDEO>();
        result?;
        let (colors, emphasis) = if VIDEO {
            bus.ppu.planes().ok_or("missing video planes")?
        } else {
            (&[][..], &[][..])
        };
        Ok(Frame {
            cycles: bus.cycles,
            scanline: bus.ppu.scanline,
            dot: bus.ppu.dot,
            pc: cpu.pc,
            registers: [cpu.a, cpu.x, cpu.y, cpu.sp, cpu.p],
            ram: bus.ram(),
            audio: bus.apu.samples(),
            colors,
            emphasis,
        })
    }

    /// Advance every device on every CPU cycle.
    fn run_scalar<const VIDEO: bool>(
        cpu: &mut Cpu,
        bus: &mut Devices,
        done: u64,
    ) -> Result<(), String> {
        while bus.completed() != done {
            let (old, interrupt) = (cpu.p, bus.interrupt());
            bus.begin(interrupt);
            Self::step(cpu, &mut Cycles::<VIDEO>(bus), interrupt)?;
            bus.end(old, cpu.p)?;
        }
        Ok(())
    }

    /// Leave the devices behind while nothing can happen. An instruction that
    /// meets a device or an event takes the same precise cycles as above.
    fn run_event_driven<const VIDEO: bool>(
        cpu: &mut Cpu,
        bus: &mut Devices,
        done: u64,
    ) -> Result<(), String> {
        while bus.completed() != done {
            bus.look_ahead::<VIDEO>();
            if !bus.run_calm::<VIDEO>(cpu)? {
                let (old, interrupt) = (cpu.p, bus.interrupt());
                bus.begin(interrupt);
                Self::step(cpu, &mut Deferred::<VIDEO>(bus), interrupt)?;
                bus.end(old, cpu.p)?;
            }
            #[cfg(test)]
            bus::shadow::boundary::<VIDEO>(cpu, bus);
        }
        Ok(())
    }

    #[inline]
    fn step(cpu: &mut Cpu, bus: &mut impl Bus, interrupt: bool) -> Result<(), String> {
        if interrupt {
            cpu.interrupt(bus)
        } else {
            cpu.step(bus)
        }
    }
}

#[cfg(test)]
mod reset_tests {
    use super::*;

    #[test]
    fn soft_reset_performs_seven_reads_and_preserves_ram() {
        let mut rom = vec![0; 40976];
        rom[..6].copy_from_slice(b"NES\x1a\x02\x01");
        rom[16 + 0x7ffc..16 + 0x7ffe].copy_from_slice(&0x8123u16.to_le_bytes());
        for event_driven in [false, true] {
            let mut m = Machine::load(&rom).unwrap();
            m.bus.event_driven = event_driven;
            m.cpu.pc = 0xabcd;
            m.cpu.a = 7;
            m.cpu.sp = 1;
            m.cpu.p = 0x21;
            m.bus.ram_mut()[0x100] = 0x3c;
            m.bus.ppu.board.wram[0] = 0x81;
            let cycles = m.bus.cycles;
            m.soft_reset();
            assert_eq!(
                (m.cpu.pc, m.cpu.a, m.cpu.sp, m.cpu.p),
                (0x8123, 7, 254, 0x25)
            );
            assert_eq!(m.bus.cycles, cycles + 7);
            assert_eq!((m.bus.ppu.scanline, m.bus.ppu.dot), (0, 21));
            assert_eq!((m.bus.ram()[0x100], m.bus.ppu.board.wram[0]), (0x3c, 0x81));
        }
    }
}
