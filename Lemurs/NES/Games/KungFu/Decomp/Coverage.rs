// Compiled as an extra entry point alongside the accelerator's unchanged lib.rs.
// Use the same official opcode table as the independent US disassembler.
#[path = "../crates/search/src/bin/disassemble/opcode.rs"]
mod opcode;
use std::collections::{BTreeMap, BTreeSet, HashMap};
use std::io::{Read, Write};

#[derive(Default)]
struct Observations {
    edges: HashMap<(u16, u16), u64>,
    entries: BTreeMap<(u16, u16), u64>,
    reads: BTreeSet<u16>,
}

// Keep only the last two ordinary reads of one instruction. A final
// effective data read follows any provisional page read. JMP (addr)
// reads both halves of the target. Do not count DMA or dummy reads.
struct Probe<'a> {
    bus: Cycles<'a, false>,
    pair: [u16; 2],
}

impl cpu::Bus for Probe<'_> {
    fn read(&mut self, address: u16) -> u8 {
        self.pair = [self.pair[1], address];
        self.bus.read(address)
    }
    fn read_held(&mut self, first: u16, corrected: u16) -> bool {
        self.bus.read_held(first, corrected)
    }
    fn write(&mut self, address: u16, value: u8) {
        self.bus.write(address, value)
    }
    fn pending_nmi(&self) -> bool {
        self.bus.pending_nmi()
    }
}

impl Observations {
    // Match the scalar, state-only path through Machine::execute. Never
    // skip a wait loop. Record interrupt entry separately from retirement.
    fn trace(&mut self, machine: &mut Machine, prg: &[u8], pad: u8) -> Result<(), String> {
        let Machine { cpu, bus, .. } = machine;
        bus.apu.begin_frame();
        bus.pads = [pad, 0];
        let target = bus.completed() + 1;
        for _ in 0..16000 {
            let before = *cpu;
            let interrupt = bus.interrupt();
            bus.begin(interrupt);
            if interrupt {
                cpu.interrupt(&mut Cycles::<false>(bus))?;
                *self.entries.entry((before.pc, cpu.pc)).or_default() += 1;
            } else {
                let pc = before.pc;
                if pc < 0x8000 {
                    return Err(format!("execution outside PRG at ${pc:04X}"));
                }
                let op = prg[usize::from(pc - 0x8000)];
                let (name, mode) =
                    opcode::decode(op).ok_or_else(|| format!("unsupported opcode at ${pc:04X}"))?;
                let mut probe = Probe {
                    bus: Cycles(bus),
                    pair: [0; 2],
                };
                cpu.step(&mut probe)?;
                *self.edges.entry((pc, cpu.pc)).or_default() += 1;
                use opcode::Mode::*;
                let addresses = match (name, mode) {
                    (_, Ind) => &probe.pair[..],
                    ("STA" | "STX" | "STY" | "JSR" | "JMP", _) => &[],
                    (_, Abs | AbsX | AbsY | IndX | IndY) => &probe.pair[1..],
                    _ => &[],
                };
                for &a in addresses {
                    if a >= 0x8000 {
                        self.reads.insert(a);
                    }
                }
            }
            // Both bus versions set fault on DMA failure. Check that flag below.
            let _ = bus.end(before.p, cpu.p);
            if bus.fault {
                return Err("DMA failed to finish".into());
            }
            if bus.completed() == target {
                bus.flush::<false>();
                return Ok(());
            }
        }
        Err("no frame boundary within 16000 instructions".into())
    }
}

fn main() -> Result<(), Box<dyn std::error::Error>> {
    // The wrapper pins the complete iNES file and passes the verified
    // bytes directly. It also consumes RAM rows privately for comparison.
    let mut rom = [0; 40976];
    std::io::stdin().read_exact(&mut rom)?;
    let mut pads = Vec::new();
    std::io::stdin().read_to_end(&mut pads)?;
    let mut machine = Machine::load(&rom)?;
    let mut control = Machine::load_with_ports(&rom, true, true)?;
    let mut out = std::io::BufWriter::new(std::io::stdout().lock());
    let mut obs = Observations::default();
    for (i, pad) in [0, 0].into_iter().chain(pads).enumerate() {
        let picture = i + 1;
        obs.trace(&mut machine, &rom[16..], pad)
            .map_err(|e| format!("picture {picture}: {e}"))?;
        control.advance([pad, 0], Output::State)?;
        if let Some(a) = (0..2048).find(|&a| control.ram()[a] != machine.ram()[a]) {
            return Err(format!(
                "picture {picture}, RAM ${a:04X}: expected {}, saw {}",
                control.ram()[a],
                machine.ram()[a]
            )
            .into());
        }
        if machine.cpu != control.cpu
            || machine.bus.cycles != control.bus.cycles
            || machine.bus.ppu.scanline != control.bus.ppu.scanline
            || machine.bus.ppu.dot != control.bus.ppu.dot
        {
            return Err(format!(
                "picture {picture}: CPU or clock mismatch at traced PC ${:04X}, expected ${:04X}",
                machine.cpu.pc, control.cpu.pc
            )
            .into());
        }
        if picture > 2 {
            out.write_all(machine.ram())?;
        }
    }
    for op in 0..=255 {
        out.write_all(&[opcode::decode(op).map_or(0, |(_, mode)| mode.width() as u8)])?;
    }
    for (kind, data) in [
        ("edge", BTreeMap::from_iter(obs.edges)),
        ("interrupt", obs.entries),
    ] {
        for ((pc, next), count) in data {
            writeln!(out, "{kind} {pc} {next} {count}")?;
        }
    }
    for addr in obs.reads {
        writeln!(out, "read {addr}")?;
    }
    out.flush()?;
    Ok(())
}
