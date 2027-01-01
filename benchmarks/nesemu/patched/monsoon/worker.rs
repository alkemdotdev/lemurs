use anyhow::{Error, Result, anyhow, ensure};
use monsoon_audio::emulation::{
    nes::Nes,
    rom::{ExpansionDevice, RomFile},
};
use nes_bench_workers::{self as worker, Audio, Engine};

struct Machine(Nes);
impl Engine for Machine {
    type Color = u16;
    const NAME: &str = "Monsoon 0.2.5 audio patched";
    const MODES: &[&str] = &["av"];
    const MAPPERS: &[u8] = &[0];
    fn boot(image: &mut [u8], sound: bool) -> Result<Self> {
        ensure!(sound, "RGB + audio only");
        let file = RomFile::load(image, None, false).map_err(|e| anyhow!("{e:?}"))?;
        let mut nes = Nes::default();
        ensure!(nes.load_rom(file).0, "unsupported mapper");
        nes.attach_peripherals((
            Some(ExpansionDevice::StandardController),
            Some(ExpansionDevice::StandardController),
        ));
        nes.power();
        Ok(Self(nes))
    }
    fn advance(&mut self, pad: u8, audio: &mut Audio) -> Result<()> {
        self.0.set_controller_input(pad, 0);
        let result = self.0.step_frame().map_err(Error::msg)?;
        ensure!(
            result.frame_done && !result.hlt_reached,
            "CPU stopped before frame end"
        );
        for sample in self.0.drain_audio().map_err(Error::msg)? {
            audio.sample(sample)?;
        }
        Ok(())
    }
    fn pixels(&self) -> &[u16] {
        self.0.get_pixel_buffer()
    }
    fn byte(&mut self, address: u16) -> u8 {
        self.0.get_memory_debug(Some(address..=address))[0][0]
    }
    fn cartridge_ram(&mut self, address: u16) -> Option<u8> {
        Some(self.byte(address))
    }
    fn reset(&mut self) {
        self.0.reset()
    }
}
fn main() -> Result<()> {
    worker::run::<Machine>()
}
