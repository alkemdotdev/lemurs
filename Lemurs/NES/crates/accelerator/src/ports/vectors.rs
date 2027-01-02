//! Repeat the random runs that Lean played on every device. Lean writes what both
//! registers show after each step, so a failure names the devices and the first
//! step on which the models differ.
use super::{Device, Input, Ports};
use std::collections::BTreeSet;

const BYTES: &[u8] = include_bytes!(concat!(env!("OUT_DIR"), "/port_vectors.bin"));

/// Change one thing and return what it was.
fn step(ports: &mut Ports, kind: u32, argument: u8, now: u64, input: Option<Input>) -> String {
    match kind {
        0 => {
            ports.write(argument);
            ports.settle(now);
            format!("write {argument}")
        }
        1 => {
            ports.clock(argument.into(), now);
            format!("read port {argument}")
        }
        _ => {
            let input = input.expect("Lean wrote an input");
            let plug = &mut ports.sockets[usize::from(argument)];
            assert_eq!(plug.check(input), Ok(()));
            plug.press(input, now);
            format!("socket {argument} gets {input:?}")
        }
    }
}

#[test]
fn every_device_agrees_with_lean_after_each_random_step() {
    let (words, rest) = BYTES.as_chunks::<4>();
    assert!(rest.is_empty());
    let mut words = words.iter().map(|&bytes| u32::from_le_bytes(bytes));
    let mut seen = BTreeSet::new();
    while let Some(first) = words.next() {
        let mut word = || words.next().expect("a whole record");
        let numbers = [first, word(), word(), word()];
        let devices = numbers.map(|n| Device::ALL[n as usize]);
        let mut ports = Ports::connect(devices, 0).unwrap();
        let mut last = String::new();
        for i in 0..word() {
            let [op, now, expected] = [word(), word(), word()];
            let [kind, argument, lit, _] = op.to_le_bytes();
            let now = u64::from(now);
            let input = (kind == 2).then(|| Input::from_words([(); 6].map(|()| word())).unwrap());
            let change = step(&mut ports, kind.into(), argument, now, input);
            let shown = [0, 1].map(|port| {
                let plugs = ports.sockets.iter().enumerate();
                plugs.fold(0, |sum, (i, plug)| {
                    sum | plug.lines(i, port, ports.pins, now, lit >> i & 1 != 0)
                })
            });
            assert_eq!(
                shown,
                [expected as u8, (expected >> 8) as u8],
                "{devices:?}, step {i}: {change} at cycle {now}, after {last}"
            );
            last = change;
        }
        seen.extend(devices.map(Device::name));
    }
    assert_eq!(seen.len(), Device::ALL.len());
}

#[test]
fn inputs_survive_their_trace_form() {
    let inputs = [
        Input::Idle,
        Input::Buttons(0x8000_0041),
        Input::Keys(0x80 << 64 | 1),
        Input::Gun {
            aim: Some((255, 239)),
            trigger: true,
            buttons: 0x82,
        },
        Input::Gun {
            aim: None,
            trigger: false,
            buttons: 0,
        },
        Input::Knob {
            position: 511,
            fire: true,
        },
        Input::Motion {
            right: -128,
            down: 127,
            left_button: false,
            right_button: true,
        },
        Input::Stylus {
            x: 239,
            y: 255,
            touch: true,
            click: false,
        },
        Input::Barcode(*b"4902776802152EPOCH\r\n"),
    ];
    for input in inputs {
        assert_eq!(Input::from_words(input.words()), Some(input));
    }
    assert_eq!(Input::from_words([8; 6]), None);
}

#[test]
fn a_plug_only_goes_where_it_fits() {
    use Device::{Empty, FourScore, Mouse, Pad, Paddle, TurboFile, Zapper};
    for (devices, works) in [
        ([Pad, Pad, Empty, Empty], true),
        ([Pad, Zapper, Empty, Empty], true),
        ([Pad, Pad, Zapper, Empty], true),
        ([Pad, Pad, Empty, Zapper], false),
        ([Pad, Pad, Pad, Mouse], true),
        ([Pad, Pad, Empty, Pad], true),
        ([Pad, Pad, Zapper, Pad], false),
        ([FourScore, Empty, Pad, Pad], true),
        ([FourScore, Pad, Empty, Empty], false),
        ([Empty, FourScore, Empty, Empty], false),
        ([Pad, Pad, Paddle, Paddle], true),
        ([Pad, Pad, Empty, Paddle], false),
        ([Pad, Pad, Paddle, Pad], false),
        ([Pad, TurboFile, Empty, Empty], false),
    ] {
        assert_eq!(Ports::connect(devices, 0).is_ok(), works, "{devices:?}");
    }
}

#[test]
fn names_and_headers_lead_to_devices() {
    for device in Device::ALL {
        assert_eq!(Device::named(device.name()), Some(device));
    }
    assert_eq!(Device::FamicomPad.name(), "famicom-pad");
    let mut image = [0; 16];
    image[..4].copy_from_slice(b"NES\x1a");
    image[15] = 8;
    assert_eq!(
        Device::suggested(&image),
        None,
        "an iNES header names nothing"
    );
    image[7] = 8;
    let expected = [Device::Pad, Device::Zapper, Device::Empty, Device::Empty];
    assert_eq!(Device::suggested(&image), Some(expected));
    for number in 0..128 {
        image[15] = number;
        if let Some(devices) = Device::suggested(&image) {
            assert!(Ports::connect(devices, 0).is_ok(), "device {number:#x}");
        }
    }
}
