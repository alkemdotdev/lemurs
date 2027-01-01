//! Opt-in Lean-derived NTSC NROM accelerator. Every step produces one
//! picture and returns at the same instruction boundary as Console.runFrame.
//! CPU-visible bus behavior, rendering and timing are in scope. Audio output,
//! arbitrary mappers and interactive mid-cycle inspection require the reference.
#![forbid(unsafe_code)]
mod apu;
mod bus;
mod cpu;
mod ppu;

use bus::{Cycles, Devices};
use cpu::Cpu;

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

pub struct Machine {
    cpu: Cpu,
    bus: Devices,
}

impl Machine {
    /// A cold NTSC boot with FCEUX startup alignment and a fixed board.
    pub fn load(rom: &[u8]) -> Result<Self, String> {
        let mut bus = Devices::new(rom)?;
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
        bus.end(cpu.p, cpu.p);
        Ok(Self { cpu, bus })
    }

    /// Opt in to the experimental frame-boundary engine. Boot uses the
    /// same scalar reset as load. Register accesses force video to catch up.
    pub fn load_batched(rom: &[u8]) -> Result<Self, String> {
        let mut machine = Self::load(rom)?;
        machine.bus.batched = true;
        Ok(machine)
    }

    /// The cartridge RAM mapped at $6000, distinct from the CPU's 2 KiB
    /// of internal RAM. An empty slice means the board has no such chip.
    pub fn cartridge_ram(&self) -> &[u8] {
        &self.bus.wram
    }

    /// Advance until a new picture has completed. Always include DMA and lag.
    pub fn run_frame(&mut self, pads: [u8; 2]) -> Result<Frame<'_>, String> {
        self.advance(pads, Output::Full)
    }

    pub fn advance(&mut self, pads: [u8; 2], output: Output) -> Result<Frame<'_>, String> {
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
        let bus = &mut self.bus;
        bus.pads = pads;
        let target = bus.completed() + 1;
        let cpu = &mut self.cpu;
        // A backward branch bounds a possible read-only loop. A repeat
        // must match every register (including PC, SP and flags).
        let mut previous: Option<(Cpu, u64)> = None;
        for _ in 0..16_000 {
            let before = cpu.pc;
            let old = cpu.p;
            let interrupt = bus.interrupt();
            bus.begin(interrupt);
            if interrupt {
                cpu.interrupt(&mut Cycles::<VIDEO>(bus))?;
            } else {
                if let Err(error) = cpu.step(&mut Cycles::<VIDEO>(bus)) {
                    bus.flush::<VIDEO>();
                    return Err(error);
                }
            }
            bus.end(old, cpu.p);
            if bus.fault {
                bus.flush::<VIDEO>();
                return Err("DMA failed to finish".into());
            }
            if bus.batched && cpu.pc <= before {
                if !bus.loop_changed
                    && let Some((state, at)) = previous
                    && state == *cpu
                {
                    bus.repeat_wait(bus.cycles - at);
                }
                previous = Some((*cpu, bus.cycles));
                bus.loop_changed = false;
            }
            if bus.completed() == target {
                bus.flush::<VIDEO>();
                let (colors, emphasis) = if VIDEO {
                    bus.ppu.planes().ok_or("missing video planes")?
                } else {
                    (&[][..], &[][..])
                };
                return Ok(Frame {
                    cycles: bus.cycles,
                    scanline: bus.ppu.scanline,
                    dot: bus.ppu.dot,
                    pc: cpu.pc,
                    registers: [cpu.a, cpu.x, cpu.y, cpu.sp, cpu.p],
                    ram: &bus.ram,
                    colors,
                    emphasis,
                });
            }
        }
        bus.flush::<VIDEO>();
        Err("no frame boundary within 16000 instructions".into())
    }
}
