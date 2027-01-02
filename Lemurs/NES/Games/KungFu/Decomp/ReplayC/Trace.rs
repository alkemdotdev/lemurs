// Compiled with the scalar engine. A record describes the CPU *before*
// one instruction or interrupt, then the accesses it made in bus order.
use super::Cycles;
use crate::{Cpu, Machine, cpu};
use std::io::{IsTerminal, Read, Write};

// Header byte 0 also contains a four-bit access count. Byte 1 is
// a write mask, then come PC (little endian), SP, A, X, Y and status.
// Each access is a little-endian address and a value. A provisional
// read adds a final triple (access index and possible resume address).
const PROVISIONAL: u8 = 16;
const STALLED: u8 = 32;
const FRAME: u8 = 64;
const INTERRUPT: u8 = 128;

struct Trace<'a> {
    bus: Cycles<'a, false>,
    raw: [u8; 9 + 8 * 3],
    held: Option<[u8; 3]>,
}

impl Trace<'_> {
    fn access(&mut self, address: u16, value: u8, write: bool) {
        let n = self.raw[0] & 15;
        let at = 9 + 3 * usize::from(n);
        self.raw[at..at + 3].copy_from_slice(&[address as u8, (address >> 8) as u8, value]);
        self.raw[1] |= u8::from(write) << n;
        self.raw[0] += 1;
    }
}

impl cpu::Bus for Trace<'_> {
    fn read(&mut self, address: u16) -> u8 {
        let value = self.bus.read(address);
        self.access(address, value, false);
        value
    }

    fn read_held(&mut self, first: u16, corrected: u16) -> bool {
        // The CPU observes the internal data latch, including a resumed read.
        let stall = self.bus.read_held(first, corrected);
        let value = self.bus.0.internal;
        assert!(self.held.is_none());
        self.held = Some([self.raw[0] & 15, corrected as u8, (corrected >> 8) as u8]);
        self.raw[0] |= PROVISIONAL | if stall { STALLED } else { 0 };
        self.access(first, value, false);
        stall
    }

    fn write(&mut self, address: u16, value: u8) {
        self.bus.write(address, value);
        self.access(address, value, true);
    }

    fn pending_nmi(&self) -> bool {
        self.bus.pending_nmi()
    }
}

fn header(cpu: Cpu, flags: u8) -> [u8; 9] {
    let [lo, hi] = cpu.pc.to_le_bytes();
    [flags, 0, lo, hi, cpu.sp, cpu.a, cpu.x, cpu.y, cpu.p]
}

pub(crate) fn run() -> Result<(), Box<dyn std::error::Error>> {
    if std::io::stdout().is_terminal() {
        return Err("use check.py to keep the private bus stream in a pipe".into());
    }
    let mut input = std::io::stdin().lock();
    let mut rom = [0; 40976];
    input.read_exact(&mut rom)?;
    let mut pads = Vec::new();
    input.read_to_end(&mut pads)?;
    let mut out = std::io::BufWriter::with_capacity(1 << 20, std::io::stdout().lock());
    let mut machine = Machine::load(&rom)?;
    out.write_all(&rom[16..16 + 32768])?;
    out.write_all(machine.ram())?;
    for (i, pad) in [0, 0].into_iter().chain(pads).enumerate() {
        let Machine { cpu, bus, .. } = &mut machine;
        bus.apu.begin_frame();
        bus.pads = [pad, 0];
        let target = bus.completed() + 1;
        for _ in 0..16000 {
            let old = *cpu;
            let entry = bus.interrupt();
            bus.begin(entry);
            let mut trace = Trace {
                bus: Cycles(bus),
                raw: [0; 33],
                held: None,
            };
            trace.raw[..9].copy_from_slice(&header(*cpu, if entry { INTERRUPT } else { 0 }));
            if entry {
                cpu.interrupt(&mut trace)?;
            } else {
                cpu.step(&mut trace)?;
            }
            let n = usize::from(trace.raw[0] & 15);
            out.write_all(&trace.raw[..9 + 3 * n])?;
            if let Some(held) = trace.held {
                out.write_all(&held)?;
            }
            // Both bus versions set fault on DMA failure. Check that flag below.
            let _ = bus.end(old.p, cpu.p);
            if bus.fault {
                return Err(format!("picture {}: DMA failed", i + 1).into());
            }
            if bus.completed() == target {
                break;
            }
        }
        if bus.completed() != target {
            return Err(format!("picture {}: missing frame boundary", i + 1).into());
        }
        bus.flush::<false>();
        out.write_all(&header(*cpu, FRAME))?;
        out.write_all(machine.ram())?;
    }
    out.write_all(&header(machine.cpu, 0))?;
    out.flush()?;
    eprintln!(
        "scalar cycles including reset and DMA: {}",
        machine.bus.cycles
    );
    Ok(())
}
