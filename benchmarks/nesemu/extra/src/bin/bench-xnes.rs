use anyhow::{Context, Result};
use nes_bench_workers::{self as worker, A, Audio, Engine, RATE, START};
use xnes::{bus::Bus, cpu::CpuRp2a03, mapper::Mapper, rom::Rom};

struct Machine {
    cpu: CpuRp2a03,
    bus: Bus,
}
impl Engine for Machine {
    type Color = u8;
    const NAME: &str = "x-nes 0.1.2";
    const MODES: &[&str] = &["raw", "rgb", "av"];
    const UNAVAILABLE: &'static [(&'static str, &'static str)] = &[worker::DRAWS_FRAME];
    const MAPPERS: &[u8] = &[0, 1, 2, 3, 4, 7, 66];
    fn boot(image: &mut [u8], sound: bool) -> Result<Self> {
        let rom = Rom::new(image).context("invalid x-nes cartridge")?;
        let mut machine = Self {
            cpu: CpuRp2a03::new(0),
            bus: Bus::new(rom.create_mapper()),
        };
        // Zero Hz sets an infinite output period. The APU still advances.
        machine
            .bus
            .apu
            .set_sample_rate(if sound { f64::from(RATE) } else { 0. });
        machine.reset();
        Ok(machine)
    }
    fn advance(&mut self, pad: u8, output: &mut Audio) -> Result<()> {
        let bus = &mut self.bus;
        bus.pad1.a = pad & A != 0;
        bus.pad1.start = pad & START != 0;
        while !bus.ppu.frame_complete {
            xnes::tick(&mut self.cpu, bus);
        }
        bus.ppu.frame_complete = false;
        for &sample in &bus.apu.audio_samples[..bus.apu.sample_count] {
            output.sample(sample)?;
        }
        bus.apu.sample_count = 0;
        Ok(())
    }
    fn pixels(&self) -> &[u8] {
        &self.bus.ppu.frame
    }
    fn byte(&mut self, address: u16) -> u8 {
        self.bus.ram[usize::from(address)]
    }
    fn cartridge_ram(&mut self, address: u16) -> Option<u8> {
        match self.bus.mapper {
            Mapper::Nrom(_) | Mapper::Mmc1(_) | Mapper::Mmc3(_) => {
                Some(self.bus.mapper.cpu_read(address))
            }
            _ => None,
        }
    }
    fn reset(&mut self) {
        xnes::reset(&mut self.cpu, &mut self.bus)
    }
}
fn main() -> Result<()> {
    worker::run::<Machine>()
}
