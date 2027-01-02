use crate::{Device, Input, Machine, Options, Output, Region};

/// What a listener and a viewer get, and the RAM.
#[derive(PartialEq, Debug)]
struct Seen(u64, Vec<u8>, Vec<u8>, Vec<i16>, Vec<u8>);

fn play(m: &mut Machine, from: u32, pictures: u32) -> Vec<Seen> {
    let pad = |i: u32| (i.wrapping_mul(0x9e37_79b9) >> 24) as u8;
    (from..from + pictures)
        .map(|i| {
            let f = m.advance([pad(i), pad(!i)], Output::Full).unwrap();
            let sound = f.audio.to_vec();
            Seen(
                f.cycles,
                f.colors.to_vec(),
                f.emphasis.to_vec(),
                sound,
                f.ram.to_vec(),
            )
        })
        .collect()
}

/// A program that scrolls, writes sprites, plays four channels with an interrupt from
/// the mapper's counter if it has one, and stirs RAM with the pads.
fn image(mapper: u8, region: u8) -> Vec<u8> {
    #[rustfmt::skip]
    let code: &[u8] = &[
        0x78, 0xa2, 0xff, 0x9a,                                     // $E000
        0x2c, 0x02, 0x20, 0x10, 0xfb, 0x2c, 0x02, 0x20, 0x10, 0xfb,
        0xa9, 0x1f, 0x8d, 0x15, 0x40, 0xa2, 0x00,
        0x8a, 0x9d, 0x00, 0x40, 0xe8, 0xe0, 0x14, 0xd0, 0xf7,       // sound registers
        0xa9, 0x90, 0x8d, 0x00, 0x20, 0xa9, 0x1e, 0x8d, 0x01, 0x20,
        0xe6, 0x20, 0xa6, 0x20, 0x8a, 0x9d, 0x00, 0x02,             // $E028, main loop
        0x9d, 0x00, 0x60, 0x7d, 0x00, 0x03, 0x9d, 0x00, 0x03, 0x8d, 0x00, 0xa0, 0x4c, 0x28, 0xe0,
    ];
    #[rustfmt::skip]
    let nmi: &[u8] = &[
        0x48, 0x8a, 0x48, 0xa9, 0x02, 0x8d, 0x14, 0x40,             // $E080
        0xa9, 0x01, 0x8d, 0x16, 0x40, 0x4a, 0x8d, 0x16, 0x40,
        0xa2, 0x08, 0xad, 0x16, 0x40, 0x4a, 0x26, 0x11, 0xca, 0xd0, 0xf7,
        0xa9, 0x20, 0x8d, 0x06, 0x20, 0xa5, 0x20, 0x8d, 0x06, 0x20, 0x8d, 0x07, 0x20,
        0xa9, 0x3f, 0x8d, 0x06, 0x20, 0xa5, 0x11, 0x8d, 0x06, 0x20, 0x8d, 0x07, 0x20,
        0xa5, 0x20, 0x8d, 0x05, 0x20, 0x8d, 0x05, 0x20, 0x8d, 0x02, 0x40, 0x8d, 0x0a, 0x40,
        0x29, 0x1f, 0x8d, 0x00, 0x80, 0x8d, 0x01, 0x80, 0x8d, 0x00, 0xc0, 0x8d, 0x01, 0xc0,
        0x8d, 0x01, 0xe0, 0x68, 0xaa, 0x68, 0x40,
    ];
    let mut prg = vec![0; 0x20000];
    for bank in prg.as_chunks_mut::<0x2000>().0 {
        bank[..code.len()].copy_from_slice(code);
        bank[0x80..0x80 + nmi.len()].copy_from_slice(nmi);
        bank[0x7f] = 0x40;
        bank[0x1ffa..].copy_from_slice(&[0x80, 0xe0, 0x00, 0xe0, 0x7f, 0xe0]);
    }
    let mut image = b"NES\x1a\x08\x00".to_vec();
    image.extend([mapper << 4, mapper & 0xf0 | 8, 0, 0, 7, 7, region, 0, 0, 0]);
    image.extend(prg);
    image
}

const MAPPERS: [u8; 12] = [1, 2, 3, 4, 5, 7, 19, 24, 69, 85, 105, 210];

fn machines() -> impl Iterator<Item = (String, Vec<u8>, Options)> {
    MAPPERS.into_iter().flat_map(|mapper| {
        [0, 1, 3].into_iter().flat_map(move |region| {
            [false, true].map(|event_driven| {
                let options = Options {
                    event_driven,
                    audio: true,
                    ..Options::default()
                };
                let name = format!("mapper {mapper}, timing {region}, event-driven {event_driven}");
                (name, image(mapper, region), options)
            })
        })
    })
}

#[test]
fn a_loaded_state_goes_on_like_the_machine_that_saved_it() {
    let mut ran = 0;
    for (name, image, options) in machines() {
        let Ok(mut m) = Machine::load_with(&image, &options) else {
            continue;
        };
        ran += 1;
        play(&mut m, 0, 7);
        let state = m.save_state();
        assert_eq!(
            state.len(),
            Machine::load_with(&image, &options)
                .unwrap()
                .save_state()
                .len()
        );
        let expected = play(&mut m, 7, 6);
        let counts = expected
            .windows(2)
            .filter(|w| w[0].4[0x20] != w[1].4[0x20])
            .count();
        assert!(counts >= 4, "{name}: the program does not run");
        // The same machine after it went on, and a fresh one.
        let mut fresh = Machine::load_with(&image, &options).unwrap();
        for other in [&mut m, &mut fresh] {
            other.load_state(&state).unwrap();
            assert!(other.save_state() == state, "{name}: saving again differs");
            let seen = play(other, 7, 6);
            for (i, (a, b)) in seen.iter().zip(&expected).enumerate() {
                assert!(a == b, "{name}: picture {i} after loading differs");
            }
        }
        let other = Options {
            event_driven: !options.event_driven,
            ..options
        };
        let mut other = Machine::load_with(&image, &other).unwrap();
        other.load_state(&state).unwrap();
        assert!(
            play(&mut other, 7, 6) == expected,
            "{name}: the other engine differs"
        );
    }
    assert!(ran >= 60, "only {ran} boards loaded");
}

#[test]
fn devices_keep_their_state() {
    let image = image(4, 0);
    let options = Options::default();
    let sockets = [Device::Pad, Device::Paddle, Device::Empty, Device::Empty];
    let start = || {
        let mut m = Machine::load_with(&image, &options).unwrap();
        m.connect(sockets).unwrap();
        m
    };
    let input = |position| {
        let knob = Input::Knob {
            position,
            fire: position & 1 != 0,
        };
        [Input::Buttons(5), knob, Input::Idle, Input::Idle]
    };
    let mut m = start();
    for i in 0..9 {
        m.play(&input(100 + 7 * i), Output::State).unwrap();
    }
    let state = m.save_state();
    let mut other = start();
    other.load_state(&state).unwrap();
    for i in 0..9 {
        let a = m.play(&input(200 + i), Output::State).unwrap().ram.to_vec();
        assert!(other.play(&input(200 + i), Output::State).unwrap().ram[..] == a);
    }
    let mut pads = Machine::load_with(&image, &options).unwrap();
    assert!(pads.load_state(&state).unwrap_err().contains("controllers"));
}

#[test]
fn a_state_that_does_not_fit_changes_nothing() {
    let options = Options::default();
    let mut m = Machine::load_with(&image(1, 0), &options).unwrap();
    play(&mut m, 0, 3);
    let state = m.save_state();
    let changed = |at: usize| {
        let mut bad = state.clone();
        bad[at] ^= 1;
        bad
    };
    let mut pal = Machine::load_with(
        &image(1, 0),
        &Options {
            region: Some(Region::Pal),
            ..options
        },
    )
    .unwrap();
    let cases = [
        (vec![], "too short"),
        (state[..state.len() - 1].to_vec(), "too short"),
        (changed(0), "not a Lemurs"),
        (changed(8), "version"),
        (changed(900), "damaged"),
        (pal.save_state(), "another game"),
        (
            Machine::load(&image(2, 0)).unwrap().save_state(),
            "another game",
        ),
    ];
    for (bad, reason) in cases {
        let error = m.load_state(&bad).unwrap_err();
        assert!(error.contains(reason), "{error}, expected {reason}");
        assert!(m.save_state() == state);
    }
    let mut padded = state.clone();
    padded.extend([7; 100]);
    m.load_state(&padded).unwrap();
}

#[test]
fn a_patched_program_runs_at_once_and_leaves_states_alone() {
    for event_driven in [false, true] {
        let options = Options {
            event_driven,
            ..Options::default()
        };
        let mut m = Machine::load_with(&image(1, 0), &options).unwrap();
        play(&mut m, 0, 5);
        let state = m.save_state();
        let before = m.ram()[0x21];
        // INC $20 in the main loop becomes INC $21.
        for bank in m.program_mut().as_chunks_mut::<0x2000>().0 {
            bank[0x29] = 0x21;
        }
        play(&mut m, 5, 1);
        assert_ne!(m.ram()[0x21], before);
        m.load_state(&state).unwrap();
        assert!(m.save_state() == state);
    }
}

/// A flash chip keeps a game's progress, so states from before and after the first write
/// have to load into both an old and a new machine. Mapper 371 writes its patterns.
#[test]
fn a_state_crosses_the_first_write_to_a_rom() {
    #[rustfmt::skip]
    let code: &[u8] = &[
        0x78, 0x2c, 0x02, 0x20, 0x10, 0xfb, 0x2c, 0x02, 0x20, 0x10, 0xfb,
        0xa9, 0x80, 0x8d, 0x00, 0x50,                               // the writable mode
        0xe6, 0x20, 0xa5, 0x20, 0x8d, 0x07, 0x20, 0x4c, 0x10, 0xe0, // count into $2007
    ];
    let mut image = image(0x73, 0);
    (image[5], image[8], image[11]) = (1, 1, 0);
    for bank in image[16..].as_chunks_mut::<0x2000>().0 {
        bank[..code.len()].copy_from_slice(code);
    }
    image.extend([0; 0x2000]);
    for event_driven in [false, true] {
        let options = Options {
            event_driven,
            ..Options::default()
        };
        let start = || Machine::load_with(&image, &options).unwrap();
        let mut m = start();
        play(&mut m, 0, 1);
        let before = m.save_state();
        let first = play(&mut m, 1, 5);
        let after = m.save_state();
        assert!(after.len() >= before.len() + 0x2000, "no ROM has changed");
        let second = play(&mut m, 6, 3);
        for mut other in [m, start()] {
            for (state, from, expected) in [(&after, 6, &second), (&before, 1, &first)] {
                other.load_state(state).unwrap();
                assert!(other.save_state() == *state);
                assert!(play(&mut other, from, expected.len() as u32) == *expected);
            }
        }
    }
}
