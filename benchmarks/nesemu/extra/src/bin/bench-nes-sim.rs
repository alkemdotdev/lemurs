use anyhow::{Result, ensure};
use nes_bench_workers::{self as worker, Audio, Engine, RATE};
use nes_sim::{ControllerState, NES, TVSystem};

struct Machine {
    nes: NES,
    probe: Box<NES>,
}
impl Engine for Machine {
    type Color = u8;
    const NAME: &str = "nes-sim 0.4.0";
    // nes-sim always generates audio. Its debug feature exposes internal
    // RAM and does not require a debug build or active breakpoints.
    const MODES: &[&str] = &["av"];
    const UNAVAILABLE: &'static [(&'static str, &'static str)] = &[
        worker::DRAWS_FRAME,
        ("raw", "nes-sim keeps generating samples when muted."),
        ("rgb", "nes-sim keeps generating samples when muted."),
    ];
    const MAPPERS: &[u8] = &[0, 3, 4];
    fn boot(image: &mut [u8], _: bool) -> Result<Self> {
        let mut nes = NES::new();
        nes.load_cartridge_ines(image)?;
        nes.reset();
        ensure!(nes.tv_system() == TVSystem::NTSC, "expected NTSC");
        nes.set_apu_sample_rate(RATE);
        let mut probe = Box::new(NES::new());
        probe.load_cartridge_ines(image)?;
        Ok(Self { nes, probe })
    }
    fn advance(&mut self, pad: u8, output: &mut Audio) -> Result<()> {
        self.nes
            .set_controller_state(0, ControllerState::from_bits(pad));
        self.nes.run_frame();
        for &sample in self.nes.apu_audio_samples() {
            output.sample(sample)?;
        }
        self.nes.clear_apu_audio_samples();
        Ok(())
    }
    fn pixels(&self) -> &[u8] {
        self.nes.frame_pixels()
    }
    fn byte(&mut self, address: u16) -> u8 {
        self.nes.debug_memory_snapshot().ram[usize::from(address)]
    }

    // debug_cpu_read updates the CPU data bus. Read diagnostic verdicts
    // from a disposable snapshot, never the machine executing the test.
    fn prepare_peek(&mut self) -> Result<()> {
        self.probe.load_state(&self.nes.save_state()?)?;
        Ok(())
    }
    fn cartridge_ram(&mut self, address: u16) -> Option<u8> {
        Some(self.probe.debug_cpu_read(address))
    }
    fn reset(&mut self) {
        self.nes.reset()
    }
}
fn main() -> Result<()> {
    worker::run::<Machine>()
}
