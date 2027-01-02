//! Play many images for a while and draw their last pictures side by side.
//! Names come from standard input, one path on each line. Use it to look at a
//! new board before the sweep compares it with other emulators. An NES 2.0 header
//! can ask for a light gun, a mat or another device, which then gets simple input.
//!
//! cargo run --release -p lemurs-nes-accelerator --example contact-sheet -- 900 sheet.ppm < list
use lemurs_nes_accelerator::{AREA, Device, Frame, Input, Machine, Options, Output, VideoChip};
use std::{
    env, fs, io,
    sync::{
        Mutex,
        atomic::{AtomicUsize, Ordering},
    },
    thread,
};

/// An approximate picture of the 64 color codes.
const RGB: [u32; 64] = [
    0x626262, 0x001fb2, 0x2404c8, 0x5200b2, 0x730076, 0x800024, 0x730b00, 0x522800, 0x244400,
    0x005700, 0x005c00, 0x005324, 0x003c76, 0, 0, 0, 0xababab, 0x0d57ff, 0x4b30ff, 0x8a13ff,
    0xbc08d6, 0xd21269, 0xc72e00, 0x9d5400, 0x607b00, 0x209800, 0x00a300, 0x009942, 0x007db4, 0, 0,
    0, 0xffffff, 0x53aeff, 0x9085ff, 0xd365ff, 0xff57ff, 0xff5dcf, 0xff7757, 0xfa9e00, 0xbdc700,
    0x7ae700, 0x43f611, 0x26ef7e, 0x2cd5f6, 0x4e4e4e, 0, 0, 0xffffff, 0xb6e1ff, 0xced1ff, 0xe9c3ff,
    0xffbcff, 0xffbdf4, 0xffc6c3, 0xffd59a, 0xe9e681, 0xcef481, 0xb6fb9a, 0xa9fac3, 0xa9f0f4,
    0xb8b8b8, 0, 0,
];
const COLUMNS: usize = 6;
const JOBS: usize = 4;

/// Leave the title alone at first. Then press Start and a few other buttons. An
/// arcade machine starts with the button in the place of Select.
fn buttons(frame: u32, arcade: bool) -> u8 {
    match frame {
        0..180 => 0,
        _ if frame % 90 < 6 => {
            if arcade {
                12
            } else {
                8
            }
        }
        _ if frame > 500 && frame % 45 < 9 => 1,
        _ if frame > 500 && frame % 200 < 120 => 0x80,
        _ => 0,
    }
}

/// Press the same pad buttons wherever there is a pad. Sweep or pulse the rest.
fn hands(device: Device, socket: usize, frame: u32) -> Input {
    let pulse = frame > 300 && frame % 60 < 6;
    let count = device.buttons().len() as u32;
    match device {
        Device::Pad | Device::SnesPad if socket == 1 => Input::Idle,
        Device::Pad | Device::SnesPad | Device::FourScore => {
            Input::Buttons(buttons(frame, false).into())
        }
        // The dial sits above the pad buttons.
        Device::Pachinko => Input::Buttons(0x4000 | u32::from(buttons(frame, false))),
        Device::Zapper | Device::BandaiHyperShot | Device::VsZapper | Device::PatrolmanGun => {
            Input::Gun {
                aim: Some((128, (frame % 200) as u8 + 20)),
                trigger: pulse,
                buttons: 0,
            }
        }
        Device::Paddle => Input::Knob {
            position: 200 + (frame % 240) as u16,
            fire: pulse,
        },
        Device::Mouse | Device::SuborMouse => Input::Motion {
            right: if frame % 120 < 60 { 2 } else { -2 },
            down: if frame % 200 < 100 { 1 } else { -1 },
            left_button: pulse,
            right_button: false,
        },
        Device::Tablet => Input::Stylus {
            x: (frame % 240) as u8,
            y: 128,
            touch: true,
            click: pulse,
        },
        Device::Barcode if frame == 600 => Input::Barcode(*b"4902776802152EPOCH\r\n"),
        _ if pulse && count != 0 => Input::Buttons(1 << (frame / 60 % count)),
        _ => Input::Idle,
    }
}

fn step(
    machine: &mut Machine,
    devices: Option<[Device; 4]>,
    frame: u32,
    arcade: bool,
) -> Result<Frame<'_>, String> {
    let Some([a, b, c, d]) = devices else {
        return machine.run_frame([buttons(frame, arcade), 0]);
    };
    let inputs = [(a, 0), (b, 1), (c, 2), (d, 3)].map(|(d, socket)| hands(d, socket, frame));
    machine.play(&inputs, Output::Full)
}

/// The colors of a picture, as its own chip shows them if that is known.
type Picture = Vec<[u8; 3]>;

fn play(path: &str, frames: u32) -> Result<(Picture, String), String> {
    let image = fs::read(path).map_err(|e| e.to_string())?;
    let pads = [Device::Pad, Device::Pad, Device::Empty, Device::Empty];
    let devices = Device::suggested(&image).filter(|&devices| devices != pads);
    let options = Options::suggested(&image)?;
    let load = |event_driven| {
        Machine::load_with(
            &image,
            &Options {
                event_driven,
                ..options
            },
        )
    };
    let (mut native, mut event_driven) = (load(false)?, load(true)?);
    for machine in [&mut native, &mut event_driven] {
        if let Some(devices) = devices {
            machine.connect(devices)?;
        }
    }
    let mut note = String::new();
    let mut last = vec![15; AREA];
    let chip = native.video_chip();
    let arcade = chip != VideoChip::Composite;
    for i in 0..frames {
        // A coin holds its line for 4 pictures. Only a Vs. System looks at it.
        for machine in [&mut native, &mut event_driven] {
            machine.set_panel([i >= 150 && i % 200 < 4, false], false);
        }
        let a = match step(&mut native, devices, i, arcade) {
            Ok(frame) => frame,
            Err(error) => {
                note = format!("frame {i}: {error}");
                break;
            }
        };
        let (cycles, pc, ram) = (a.cycles, a.pc, *a.ram);
        last.copy_from_slice(a.colors);
        let b = step(&mut event_driven, devices, i, arcade)?;
        if (b.cycles, b.pc, b.ram) != (cycles, pc, &ram) || b.colors != last {
            note = format!("frame {i}: the event-driven engine differs");
            break;
        }
    }
    let mut seen = [false; 64];
    last.iter().for_each(|&c| seen[usize::from(c & 63)] = true);
    let colors = seen.iter().filter(|&&s| s).count();
    let plugs = devices.map_or(String::new(), |devices| {
        format!("with {} ", devices.map(Device::name).join(" + "))
    });
    let approximate = |code: u8| {
        RGB[usize::from(code & 63)].to_be_bytes()[1..]
            .try_into()
            .unwrap()
    };
    let show = |&code: &u8| chip.rgb(code, 0).unwrap_or_else(|| approximate(code));
    Ok((
        last.iter().map(show).collect(),
        format!("{colors} colors {plugs}{note}"),
    ))
}

fn claim<'a>(next: &AtomicUsize, paths: &'a [String]) -> Option<(usize, &'a String)> {
    let i = next.fetch_add(1, Ordering::Relaxed);
    Some((i, paths.get(i)?))
}

fn main() -> Result<(), Box<dyn std::error::Error>> {
    let args: Vec<String> = env::args().skip(1).collect();
    let [frames, out] = args.as_slice() else {
        return Err("usage: contact-sheet FRAMES OUTPUT.ppm < PATHS".into());
    };
    let frames = frames.parse()?;
    let paths = io::stdin().lines().collect::<Result<Vec<_>, _>>()?;
    let next = AtomicUsize::new(0);
    let results = Mutex::new(vec![None; paths.len()]);
    thread::scope(|scope| {
        for _ in 0..JOBS {
            scope.spawn(|| {
                while let Some((i, path)) = claim(&next, &paths) {
                    let result = play(path, frames);
                    results.lock().expect("no worker panics")[i] = Some(result);
                }
            });
        }
    });
    let mut pictures = Vec::new();
    for (i, (path, result)) in paths.iter().zip(results.into_inner()?).enumerate() {
        let name = path.rsplit('/').next().unwrap_or(path);
        match result.expect("every path was claimed") {
            Ok((picture, note)) => {
                println!(
                    "{i:3} row {} column {}  {note}  {name}",
                    i / COLUMNS,
                    i % COLUMNS
                );
                pictures.push(picture);
            }
            Err(error) => {
                println!("{i:3} REJECTED {error}  {name}");
                pictures.push(vec![[200, 30, 0]; AREA]);
            }
        }
    }
    let rows = pictures.len().div_ceil(COLUMNS);
    let mut ppm = format!("P6 {} {} 255\n", COLUMNS * 128, rows * 120).into_bytes();
    for y in 0..rows * 120 {
        for x in 0..COLUMNS * 128 {
            let picture = pictures.get(y / 120 * COLUMNS + x / 128);
            ppm.extend(picture.map_or([0; 3], |p| p[(y % 120) * 2 * 256 + (x % 128) * 2]));
        }
    }
    fs::write(out, ppm)?;
    Ok(())
}
