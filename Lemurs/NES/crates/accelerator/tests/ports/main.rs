//! Random programs that poll every device in many ways. The native and event-driven
//! engines must agree on each picture.
//!
//! Set LITMUS_LEAN to a scratch directory to play every program on the Lean console
//! as well. Build that runner first. PORTS_CASES sets the programs per setup.
//!
//! ```sh
//! lake build nes-litmus
//! LITMUS_LEAN=/tmp/litmus cargo test --release -p lemurs-nes-accelerator --test ports
//! ```
#[allow(dead_code)]
#[path = "../litmus/asm.rs"]
mod asm;
#[allow(dead_code)]
#[path = "../litmus/cart.rs"]
mod cart;
mod program;

use cart::{Run, Seen, same};
use lemurs_nes_accelerator::{Device, Input, Machine, Options, Output, Startup};
use program::Rng;
use std::{collections::BTreeMap, fmt::Write as _, fs, path::Path, process::Command};

const EMPTY: Device = Device::Empty;
const PICTURES: usize = 10;

struct Step {
    inputs: [Input; 4],
    output: Output,
    reset: bool,
}

struct Case {
    name: String,
    devices: [Device; 4],
    rom: Vec<u8>,
    steps: Vec<Step>,
}

fn has_gun(devices: [Device; 4]) -> bool {
    use Device::{BandaiHyperShot, PatrolmanGun, VsZapper, Zapper};
    devices
        .iter()
        .any(|d| matches!(d, Zapper | BandaiHyperShot | VsZapper | PatrolmanGun))
}

/// A value that the device accepts. Guns aim at the picture most of the time.
fn input(rng: &mut Rng, device: Device) -> Input {
    let bit = |rng: &mut Rng| rng.below(2) != 0;
    let buttons = device.buttons().len() as u32;
    let keys = device.keys().len() as u32;
    let small = |rng: &mut Rng| match rng.below(3) {
        0 => rng.below(256) as i8,
        _ => rng.below(9) as i8 - 4,
    };
    match device {
        _ if rng.below(6) == 0 => Input::Idle,
        _ if buttons != 0 => Input::Buttons((rng.next() & ((1 << buttons) - 1)) as u32),
        _ if keys != 0 => {
            Input::Keys((u128::from(rng.next()) << 48 ^ u128::from(rng.next())) & ((1 << keys) - 1))
        }
        Device::Zapper | Device::BandaiHyperShot | Device::VsZapper | Device::PatrolmanGun => {
            Input::Gun {
                aim: match rng.below(8) {
                    0 => None,
                    1 => Some((rng.below(24) as u8, rng.below(4) as u8)),
                    2 => Some((255 - rng.below(4) as u8, 239 - rng.below(4) as u8)),
                    _ => Some((rng.below(256) as u8, rng.below(240) as u8)),
                },
                trigger: bit(rng),
                buttons: match device {
                    Device::BandaiHyperShot => rng.below(256) as u8,
                    _ => 0,
                },
            }
        }
        Device::Paddle => Input::Knob {
            position: rng.below(512) as u16,
            fire: bit(rng),
        },
        Device::Mouse | Device::SuborMouse => Input::Motion {
            right: small(rng),
            down: small(rng),
            left_button: bit(rng),
            right_button: bit(rng),
        },
        Device::Tablet => Input::Stylus {
            x: rng.below(240) as u8,
            y: rng.below(256) as u8,
            touch: bit(rng),
            click: bit(rng),
        },
        Device::Barcode => Input::Barcode(*b"4902776802152EPOCH\r\n"),
        _ => Input::Idle,
    }
}

fn case(devices: [Device; 4], seed: u64) -> Case {
    let rng = &mut Rng::new(seed);
    let rom = program::rom(rng, devices);
    let gun = has_gun(devices);
    let resets = rng.below(3) == 0;
    let steps = (0..PICTURES).map(|i| {
        let reset = resets && i > 2 && rng.below(4) == 0;
        let output = match rng.below(4) {
            0 => Output::State,
            1 => {
                let first = rng.below(239) as u16;
                let end = first + 1 + rng.below(u64::from(240 - first)) as u16;
                Output::Rows { first, end }
            }
            _ => Output::Full,
        };
        Step {
            inputs: devices.map(|device| input(rng, device)),
            // Without a gun, Rust keeps old pixels for the 21 dots of a reset.
            output: if reset && !gun { Output::State } else { output },
            reset,
        }
    });
    let steps = steps.collect();
    let names = devices.map(Device::name).join("+");
    Case {
        name: format!("{names}-{seed}"),
        devices,
        rom,
        steps,
    }
}

fn play(case: &Case, event_driven: bool) -> Run {
    let mut machine = Machine::load_with_ports(&case.rom, event_driven, true).unwrap();
    machine.connect(case.devices).unwrap();
    let mut run = vec![];
    for step in &case.steps {
        if step.reset {
            machine.soft_reset();
        }
        let frame = machine.play(&step.inputs, step.output);
        let seen = frame.map(|f| Seen {
            cycles: f.cycles,
            scanline: f.scanline,
            dot: f.dot,
            pc: f.pc,
            registers: f.registers,
            ram: f.ram.to_vec(),
            wram: vec![],
            colors: f.colors.to_vec(),
            emphasis: f.emphasis.to_vec(),
            audio: vec![],
        });
        run.push(seen.map(|mut seen| {
            seen.wram = machine.cartridge_ram().to_vec();
            seen
        }));
    }
    run
}

/// Every device alone in every socket, and every set that a header suggests.
fn setups() -> Vec<[Device; 4]> {
    let mut all = vec![];
    for device in Device::ALL {
        for &socket in device.sockets() {
            let mut devices = [EMPTY; 4];
            devices[socket] = device;
            if device == Device::Paddle && socket == 3 {
                devices[2] = device;
            }
            all.push(devices);
        }
    }
    let mut header = [0; 16];
    header[7] = 8;
    for number in 0..128 {
        header[15] = number;
        all.extend(Device::suggested(&header));
    }
    all.sort_by_key(|devices| devices.map(Device::name));
    all.dedup();
    all
}

/// See Lemurs/NES/Litmus.lean for the files and the output.
fn differs_from_lean(dir: &Path, runs: &[(Case, Run)]) -> Vec<String> {
    fs::create_dir_all(dir).unwrap();
    for (case, _) in runs {
        let place = |device| Device::ALL.iter().position(|&d| d == device).unwrap();
        let [a, b, c, d] = case.devices.map(place);
        let mut script = format!("ports {a} {b} {c} {d}\n");
        for step in &case.steps {
            let words = step.inputs.map(Input::words);
            for word in words.as_flattened() {
                write!(script, "{word} ").unwrap();
            }
            script += if step.reset { "r\n" } else { "\n" };
        }
        fs::write(dir.join(format!("{}.nes", case.name)), &case.rom).unwrap();
        fs::write(dir.join(format!("{}.script", case.name)), script).unwrap();
    }
    let root = Path::new(env!("CARGO_MANIFEST_DIR")).join("../../../..");
    let output = Command::new(root.join(".lake/build/bin/nes-litmus"))
        .arg(dir)
        .output()
        .expect("run `lake build nes-litmus` first");
    assert!(output.status.success(), "{output:?}");
    let text = String::from_utf8(output.stdout).unwrap();
    let mut lean: BTreeMap<&str, Vec<&str>> = BTreeMap::new();
    for line in text.lines() {
        lean.entry(line.split(' ').next().unwrap())
            .or_default()
            .push(line);
    }
    let compare = |(case, run): &(Case, Run)| {
        for (i, (seen, step)) in run.iter().zip(&case.steps).enumerate() {
            let expected = lean[case.name.as_str()][i];
            let Ok(seen) = seen else {
                return Some(format!("Lean {expected}\nRust reports an error"));
            };
            // Lean always draws. Compare the planes if Rust returned all rows.
            let planes = matches!(step.output, Output::Full);
            let found = seen.line(&case.name, i + 1);
            let fields = |line: &str| -> Vec<String> {
                let fields = line.split(' ').enumerate();
                let wanted = fields.filter(|(i, _)| planes || !(13..15).contains(i));
                wanted.map(|(_, field)| field.to_owned()).collect()
            };
            if fields(expected) != fields(&found) {
                return Some(format!("Lean {expected}\nRust {found}"));
            }
        }
        None
    };
    runs.iter().filter_map(compare).collect()
}

fn setting(name: &str, default: u64) -> u64 {
    std::env::var(name).map_or(default, |value| value.parse().expect("a number"))
}

#[test]
fn random_programs_see_the_same_devices_on_every_engine() {
    let first = setting("PORTS_SEED", 1);
    let seeds = first..first + setting("PORTS_CASES", 6);
    let setups = setups();
    let cases: Vec<_> = setups
        .iter()
        .flat_map(|&devices| {
            // The edges of the light need more programs than a button does.
            let more = if has_gun(devices) { 4 } else { 1 };
            let end = seeds.start + more * (seeds.end - seeds.start);
            (seeds.start..end).map(move |seed| (devices, seed))
        })
        .collect();
    let lean = std::env::var_os("LITMUS_LEAN");
    let failures: Vec<String> = std::thread::scope(|scope| {
        let parts = cases.chunks(cases.len().div_ceil(4)).enumerate();
        let workers: Vec<_> = parts
            .map(|(part, cases)| {
                let lean = lean.as_ref();
                scope.spawn(move || {
                    let mut failures = vec![];
                    let mut runs = vec![];
                    for &(devices, seed) in cases {
                        let case = case(devices, seed);
                        let native = play(&case, false);
                        failures.extend(same(&case.name, &native, &play(&case, true)).err());
                        runs.push((case, native));
                    }
                    if let Some(dir) = lean {
                        let dir = Path::new(dir).join(format!("ports-{part}"));
                        failures.extend(differs_from_lean(&dir, &runs));
                    }
                    failures
                })
            })
            .collect();
        workers
            .into_iter()
            .flat_map(|worker| worker.join().unwrap())
            .collect()
    });
    println!("{} programs for {} setups", cases.len(), setups.len());
    let n = failures.len();
    assert!(
        failures.is_empty(),
        "{n} of {} programs differ\n{}",
        cases.len(),
        failures[..n.min(8)].join("\n")
    );
}

/// The reset itself takes seven cycles, in which the beam draws 21 dots on the first
/// line. The gun that the player held before the reset sees them.
#[test]
fn a_gun_sees_the_dots_of_a_reset() {
    let gun = |aim| Input::Gun {
        aim,
        trigger: false,
        buttons: 0,
    };
    let corner = Some((2, 0));
    let devices = [Device::Pad, Device::Zapper, EMPTY, EMPTY];
    let mut cases = vec![];
    for (name, before, after, dark) in [
        ("reset-lit", corner, None, 0),
        ("reset-dark", None, corner, 8),
    ] {
        let step = |aim, reset| Step {
            inputs: [Input::Idle, gun(aim), Input::Idle, Input::Idle],
            output: Output::Full,
            reset,
        };
        let case = Case {
            name: name.into(),
            devices,
            rom: program::white_screen(),
            steps: vec![
                step(before, false),
                step(before, false),
                step(before, false),
                step(before, false),
                step(after, true),
            ],
        };
        for event_driven in [false, true] {
            let last = play(&case, event_driven).pop().unwrap().unwrap();
            assert_eq!(last.ram[2], dark, "{name}, event-driven {event_driven}");
        }
        let run = play(&case, false);
        cases.push((case, run));
    }
    if let Some(dir) = std::env::var_os("LITMUS_LEAN") {
        let failures = differs_from_lean(&Path::new(&dir).join("ports-reset"), &cases);
        assert!(failures.is_empty(), "{}", failures.join("\n"));
    }
}

/// The two standard pads in sockets behave like the two pads of the plain machine.
#[test]
fn connected_pads_are_the_same_as_the_plain_ones() {
    let pads = [Device::Pad, Device::Pad, EMPTY, EMPTY];
    for seed in 0..24 {
        let case = case(pads, 1000 + seed);
        for event_driven in [false, true] {
            let mut plain = Machine::load_with_ports(&case.rom, event_driven, true).unwrap();
            let mut connected = plain.clone();
            connected.connect(pads).unwrap();
            for (i, step) in case.steps.iter().enumerate() {
                let held = [step.inputs[0], step.inputs[1]].map(|input| match input {
                    Input::Buttons(held) => held as u8,
                    _ => 0,
                });
                if step.reset {
                    plain.soft_reset();
                    connected.soft_reset();
                }
                let a = plain.advance(held, step.output).unwrap();
                let b = connected.advance(held, step.output).unwrap();
                assert_eq!(
                    (a.cycles, a.pc, a.ram),
                    (b.cycles, b.pc, b.ram),
                    "{seed} {i}"
                );
                assert!(a.colors == b.colors, "{seed} {i}");
            }
        }
    }
}

/// A reset draws the first dots of a picture before anyone asks for it. A light gun
/// keeps every pixel, and it once lost these.
#[test]
fn a_light_gun_keeps_the_dots_of_a_reset() {
    // Make the backdrop blue, put the address back to 0 and loop.
    let code = [
        0xa9, 0x3f, 0x8d, 6, 0x20, 0xa9, 0, 0x8d, 6, 0x20, 0xa9, 0x21, 0x8d, 7, 0x20, 0xa9, 0,
        0x8d, 6, 0x20, 0x8d, 6, 0x20, 0x4c, 0x17, 0x80,
    ];
    let mut rom = b"NES\x1a\x02\x01\0\0\0\0\0\0\0\0\0\0".to_vec();
    rom.extend(code);
    rom.resize(16 + 0x7ffc, 0);
    rom.extend([0, 0x80, 0, 0x80]);
    rom.resize(16 + 0x8000 + 0x2000, 0);
    for startup in [Startup::Famicom, Startup::Clone] {
        for event_driven in [false, true] {
            let options = Options {
                event_driven,
                startup: Some(startup),
                ..Options::default()
            };
            let mut plain = Machine::load_with(&rom, &options).unwrap();
            let mut aimed = plain.clone();
            aimed
                .connect([Device::Pad, Device::Zapper, EMPTY, EMPTY])
                .unwrap();
            let pictures = [&mut plain, &mut aimed].map(|machine| {
                machine.run_frame([0; 2]).unwrap();
                machine.soft_reset();
                machine.run_frame([0; 2]).unwrap().colors.to_vec()
            });
            assert_eq!(pictures[0][..21], [0x21; 21], "{startup:?}");
            assert!(pictures[0] == pictures[1], "{startup:?}, {event_driven}");
        }
    }
}

#[test]
fn a_wrong_input_changes_nothing() {
    let rom = program::rom(&mut Rng::new(1), [EMPTY; 4]);
    let mut machine = Machine::load(&rom).unwrap();
    let idle = [Input::Idle; 4];
    assert!(
        machine.play(&idle, Output::State).is_err(),
        "nothing is connected"
    );
    machine
        .connect([Device::Pad, Device::Zapper, EMPTY, EMPTY])
        .unwrap();
    let before = machine.ram().to_vec();
    for inputs in [
        [Input::Buttons(1), Input::Buttons(1), idle[0], idle[0]],
        [Input::Buttons(0x100), idle[0], idle[0], idle[0]],
        [idle[0], idle[0], Input::Keys(0), idle[0]],
    ] {
        assert!(machine.play(&inputs, Output::State).is_err(), "{inputs:?}");
    }
    assert!(
        machine.run_frame([0, 1]).is_err(),
        "the second pad is a gun"
    );
    assert_eq!(machine.ram(), before.as_slice());
    assert_eq!(machine.run_frame([1, 0]).unwrap().colors.len(), 61_440);
    assert!(
        machine
            .play(&idle, Output::State)
            .unwrap()
            .colors
            .is_empty()
    );
    let rows = Output::Rows { first: 3, end: 5 };
    assert_eq!(machine.play(&idle, rows).unwrap().colors.len(), 512);
}
