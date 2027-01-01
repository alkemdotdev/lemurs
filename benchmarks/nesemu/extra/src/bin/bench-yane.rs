use anyhow::{Error, Result};
use nes_bench_workers::{self as worker, A, Audio, Engine, RATE, START};
use yane::core::{Cartridge, Controller, Nes, Settings};
struct Machine {
    nes: Nes,
    phase: u32,
    sum: f32,
    taps: u32,
    sound: bool,
}
impl Engine for Machine {
    type Color = usize;
    const NAME: &str = "YANE 1.1.11";
    const MODES: &[&str] = &["av"];
    const UNAVAILABLE: &'static [(&'static str, &'static str)] = &[
        worker::DRAWS_FRAME,
        ("raw", "YANE mixes audio every CPU cycle."),
        ("rgb", "YANE mixes audio every CPU cycle."),
    ];
    const MAPPERS: &[u8] = &[0, 1, 2, 3, 4, 7, 9];
    fn boot(image: &mut [u8], sound: bool) -> Result<Self> {
        let cart = Cartridge::from_ines(image, None).map_err(Error::msg)?;
        Ok(Self {
            nes: Nes::with_cartridge(cart),
            phase: 0,
            sum: 0.,
            taps: 0,
            sound,
        })
    }
    fn advance(&mut self, pad: u8, output: &mut Audio) -> Result<()> {
        self.nes.set_controller_state(
            0,
            Controller {
                a: pad & A != 0,
                start: pad & START != 0,
                ..Controller::default()
            },
        );
        self.nes
            .advance_frame(&Settings::default())
            .map_err(Error::msg)?;
        // YANE always mixes one sample per CPU clock. Average each 48kHz
        // output interval, carrying partial intervals across video frames.
        let samples = self.nes.apu.sample_queue();
        if self.sound {
            for value in samples {
                self.sum += value;
                self.taps += 1;
                self.phase += RATE;
                if self.phase >= 1_789_773 {
                    self.phase -= 1_789_773;
                    output.sample(self.sum / self.taps as f32)?;
                    self.sum = 0.;
                    self.taps = 0;
                }
            }
        }
        Ok(())
    }
    fn pixels(&self) -> &[usize] {
        self.nes.ppu.hv_output().as_flattened()
    }
    fn byte(&mut self, address: u16) -> u8 {
        self.nes.mem[usize::from(address)]
    }
    fn cartridge_ram(&mut self, address: u16) -> Option<u8> {
        (matches!(self.nes.cartridge.mapper.mapper_num(), 0 | 1 | 4)
            && !self.nes.cartridge.memory.prg_ram.is_empty())
        .then(|| self.nes.cartridge.read_cpu(usize::from(address)))
    }
    fn reset(&mut self) {
        self.nes.reset()
    }
}
fn main() -> Result<()> {
    worker::run::<Machine>()
}
