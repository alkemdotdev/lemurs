//! Play a disk for a while and write its last picture. The BIOS is yours to
//! supply, as the 8 KiB dump that is usually called disksys.rom.
//!
//! cargo run --release -p lemurs-nes-accelerator --example disk-picture -- \
//!     BIOS DISK.fds 900 picture.ppm [PICTURE:SIDE ...]
//!
//! `600:2` puts side 2 in the drive at picture 600, after half a second without
//! a disk. Start is pressed now and then, as on the contact sheet.
use lemurs_nes_accelerator::{Machine, Options, VideoChip};
use std::{env, error::Error, fs};

fn main() -> Result<(), Box<dyn Error>> {
    let args: Vec<String> = env::args().skip(1).collect();
    let [bios, disk, pictures, out, swaps @ ..] = args.as_slice() else {
        return Err(
            "usage: disk-picture BIOS DISK.fds PICTURES OUTPUT.ppm [PICTURE:SIDE ...]".into(),
        );
    };
    let swaps = swaps
        .iter()
        .map(|swap| {
            let (at, side) = swap.split_once(':').ok_or("expected PICTURE:SIDE")?;
            Ok((at.parse::<u32>()?, side.parse::<usize>()?))
        })
        .collect::<Result<Vec<_>, Box<dyn Error>>>()?;
    let options = Options {
        event_driven: true,
        ..Options::default()
    };
    let mut machine = Machine::load_disk(&fs::read(bios)?, &fs::read(disk)?, &options)?;
    // A 2C02 leaves the colors to the television, so borrow those of an RGB chip.
    let chip = VideoChip::Rgb2C03;
    let mut ppm = Vec::new();
    for picture in 0..pictures.parse()? {
        for &(at, side) in &swaps {
            if picture == at {
                machine.insert_side(0)?;
            } else if picture == at + 30 {
                machine.insert_side(side)?;
            }
        }
        let start = if picture > 600 && picture % 90 < 6 {
            8
        } else {
            0
        };
        let frame = machine.run_frame([start, 0])?;
        ppm.clear();
        ppm.extend(b"P6 256 240 255\n");
        for (&code, &emphasis) in frame.colors.iter().zip(frame.emphasis) {
            ppm.extend(chip.rgb(code, emphasis).ok_or("an RGB chip has colors")?);
        }
    }
    fs::write(out, ppm)?;
    Ok(())
}
