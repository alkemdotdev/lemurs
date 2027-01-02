// Compiled as an extra entry point alongside the unmodified scalar accelerator.
use std::io::Read;

#[derive(Clone, Copy, Default)]
struct IndexRange {
    low: u8,
    high: u8,
    writes: u64,
}

impl IndexRange {
    fn see(&mut self, index: u8) {
        if self.writes == 0 {
            self.low = index;
        }
        self.low = self.low.min(index);
        self.high = self.high.max(index);
        self.writes += 1;
    }
}

struct Watch<'a> {
    bus: Cycles<'a, false>,
    row: i32,
    cpu: Cpu,
    prg: &'a [u8],
    ram: &'a mut [u8; 2048],
    ranges: &'a mut [IndexRange],
    interrupt: bool,
}

fn observed(address: u16) -> bool {
    address < 0x2000
        && matches!(
            address & 0x7ff,
            0x51 | 0x55 | 0x58 | 0x59 | 0x5c | 0x5d | 0x5f | 0x7e | 0x38d | 0x4a5 | 0x4a6
        )
}

impl cpu::Bus for Watch<'_> {
    fn read(&mut self, address: u16) -> u8 {
        self.bus.read(address)
    }

    fn read_held(&mut self, first: u16, corrected: u16) -> bool {
        self.bus.read_held(first, corrected)
    }

    fn write(&mut self, address: u16, value: u8) {
        // The US image has a fixed 32 KiB PRG mapping. Include the old
        // and new write of read-modify-write instructions in these counts.
        if !self.interrupt && self.cpu.pc >= 0x8000 {
            let pc = usize::from(self.cpu.pc - 0x8000);
            match self.prg[pc] {
                0x16 | 0x36 | 0x56 | 0x76 | 0x94 | 0x95 | 0xd6 | 0xf6 => {
                    self.ranges[pc].see(self.cpu.x)
                }
                0x99 | 0x96 | 0x91 => self.ranges[pc].see(self.cpu.y),
                _ => (),
            }
        }
        // Reconstruct each intermediate value from CPU writes. The scalar
        // engine owns the real RAM and checks this copy at every boundary.
        self.bus.write(address, value);
        if address >= 0x2000 {
            return;
        }
        let offset = usize::from(address & 0x7ff);
        let old = std::mem::replace(&mut self.ram[offset], value);
        if !observed(address) {
            return;
        }
        let ram = &self.ram;
        let x = u16::from_le_bytes([ram[0xd4], ram[0xe5]]);
        println!(
            "{} {} {} {} {} {} {} {} {} {} {} {} {} {} {} {} {} {} {} {}",
            self.row,
            self.bus.0.cycles,
            self.cpu.pc,
            address,
            old,
            value,
            ram[0x51],
            ram[0x55],
            ram[0x58],
            ram[0x59],
            ram[0x5f],
            ram[0x4a5],
            ram[0x4a6],
            ram[0x7e],
            ram[0x85],
            ram[0x8c],
            ram[5],
            ram[0x372],
            x,
            ram[0x38d]
        );
    }

    fn pending_nmi(&self) -> bool {
        self.bus.pending_nmi()
    }
}

fn main() -> Result<(), Box<dyn std::error::Error>> {
    let mut rom = [0; 40976];
    let mut pads = Vec::new();
    let mut input = std::io::stdin().lock();
    input.read_exact(&mut rom)?;
    input.read_to_end(&mut pads)?;
    let mut machine = Machine::load(&rom)?;
    let mut ram = *machine.ram();
    let mut ranges = vec![IndexRange::default(); 32768];
    for (i, pad) in [0, 0].into_iter().chain(pads).enumerate() {
        let row = i as i32 - 1;
        let Machine { cpu, bus, .. } = &mut machine;
        bus.apu.begin_frame();
        bus.pads = [pad, 0];
        let target = bus.completed() + 1;
        for _ in 0..16_000 {
            let before = *cpu;
            let interrupt = bus.interrupt();
            bus.begin(interrupt);
            let mut watch = Watch {
                bus: Cycles(bus),
                ram: &mut ram,
                row,
                cpu: before,
                interrupt,
                prg: &rom[16..32784],
                ranges: &mut ranges,
            };
            if interrupt {
                cpu.interrupt(&mut watch)?;
            } else {
                cpu.step(&mut watch)?;
            }
            let _ = bus.end(before.p, cpu.p);
            if bus.fault {
                return Err(format!("row {row}: DMA failed").into());
            }
            if bus.completed() == target {
                break;
            }
        }
        if bus.completed() != target {
            return Err(format!("row {row}: missing frame boundary").into());
        }
        bus.flush::<false>();
        let actual = machine.ram();
        if ram != *actual {
            let i = (0..2048).find(|&i| ram[i] != actual[i]).unwrap();
            return Err(format!(
                "row {row}, RAM ${i:04X}: trace expected {}, engine had {}",
                ram[i], actual[i]
            )
            .into());
        }
    }
    for (i, stat) in ranges.iter().enumerate().filter(|(_, s)| s.writes != 0) {
        println!(
            "index {} {} {} {} {}",
            i + 0x8000,
            rom[16 + i],
            stat.low,
            stat.high,
            stat.writes
        );
    }
    Ok(())
}
