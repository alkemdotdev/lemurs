// Compare the backport with the original stock core outside the timed run.
use std::{env, fs};

macro_rules! boot {
    ($core:ident, $rom:expr) => {{
        use $core::emulation::{
            nes::Nes,
            rom::{ExpansionDevice::StandardController, RomFile},
        };
        let mut image = $rom.clone();
        let mut nes = Nes::default();
        assert!(
            nes.load_rom(RomFile::load(&mut image, None, false).unwrap())
                .0
        );
        nes.attach_peripherals((Some(StandardController), Some(StandardController)));
        nes.power();
        nes
    }};
}

fn main() {
    for path in env::args_os().skip(1) {
        let image = fs::read(&path).unwrap();
        let mut stock = boot!(monsoon_core, image);
        let mut patched = boot!(monsoon_audio, image);
        for row in 1..=60 {
            stock.set_controller_input(1, 0);
            patched.set_controller_input(1, 0);
            assert!(stock.step_frame().unwrap().frame_done);
            assert!(patched.step_frame().unwrap().frame_done);
            assert_eq!(stock.total_cycles, patched.total_cycles, "Clock at {row}");
            assert!(
                stock.get_pixel_buffer() == patched.get_pixel_buffer(),
                "Pixel mismatch on {path:?} at frame {row}"
            );
            assert!(
                stock.get_memory_debug(Some(0..=0x7ff))[0]
                    == patched.get_memory_debug(Some(0..=0x7ff))[0],
                "RAM mismatch on {path:?} at frame {row}"
            );
            patched.drain_audio().unwrap().for_each(drop);
        }
    }
}
