//! Drive the exported C functions as a frontend does, with cartridges built here.
use lemurs_libretro::{abi::*, *};
use lemurs_nes_accelerator::{Machine, Options, VideoChip};
use std::{
    cell::RefCell,
    collections::HashMap,
    ffi::{CStr, c_uint, c_void},
    ptr,
    sync::{Mutex, MutexGuard},
};

#[derive(Default)]
struct Host {
    version: c_uint,
    values: HashMap<&'static CStr, &'static CStr>,
    changed: bool,
    takes_maps: bool,
    av: u32,
    pads: [u16; 4],
    // What the core said.
    options: Vec<String>,
    messages: Vec<String>,
    format: c_uint,
    geometry: Option<(c_uint, c_uint)>,
    maps: Vec<(usize, usize)>,
    picture: Option<Vec<u32>>,
    size: (c_uint, c_uint),
    sound: Vec<i16>,
}

thread_local!(static HOST: RefCell<Host> = RefCell::default());

fn host<T>(f: impl FnOnce(&mut Host) -> T) -> T {
    HOST.with_borrow_mut(f)
}

unsafe fn text(s: *const std::ffi::c_char) -> String {
    unsafe { CStr::from_ptr(s) }.to_str().unwrap().into()
}

unsafe extern "C" fn environment(command: c_uint, data: *mut c_void) -> bool {
    host(|h| unsafe {
        match command {
            env::GET_CORE_OPTIONS_VERSION => *data.cast() = h.version,
            env::SET_CORE_OPTIONS_V2 => {
                let mut d = (*data.cast::<OptionsV2>()).definitions;
                while !(*d).key.is_null() {
                    assert!(!(*d).category.is_null() && !(*d).values[1].value.is_null());
                    h.options.push(text((*d).key) + "=" + &text((*d).default));
                    d = d.add(1);
                }
            }
            env::SET_CORE_OPTIONS => {
                let mut d = data.cast::<OptionV1>().cast_const();
                while !(*d).key.is_null() {
                    h.options.push(text((*d).key) + "=" + &text((*d).default));
                    d = d.add(1);
                }
            }
            env::SET_VARIABLES => {
                let mut v = data.cast::<Variable>().cast_const();
                while !(*v).key.is_null() {
                    let line = text((*v).value);
                    let (_, choices) = line.split_once("; ").unwrap();
                    let first = choices.split('|').next().unwrap();
                    h.options.push(text((*v).key) + "=" + first);
                    v = v.add(1);
                }
            }
            env::GET_VARIABLE => {
                let v = &mut *data.cast::<Variable>();
                match h.values.get(CStr::from_ptr(v.key)) {
                    Some(value) => v.value = value.as_ptr(),
                    None => return false,
                }
            }
            env::GET_VARIABLE_UPDATE => *data.cast() = std::mem::take(&mut h.changed),
            env::SET_PIXEL_FORMAT => h.format = *data.cast(),
            env::SET_GEOMETRY => {
                let g = *data.cast::<Geometry>();
                h.geometry = Some((g.base_width, g.base_height));
            }
            env::SET_MESSAGE => h.messages.push(text((*data.cast::<Message>()).text)),
            env::GET_AUDIO_VIDEO_ENABLE => *data.cast() = h.av,
            env::GET_INPUT_BITMASKS => {}
            env::SET_MEMORY_MAPS if h.takes_maps => {
                let map = &*data.cast::<MemoryMap>();
                let list = std::slice::from_raw_parts(map.descriptors, map.count as usize);
                h.maps = list.iter().map(|d| (d.start, d.len)).collect();
            }
            _ => return false,
        }
        true
    })
}

unsafe extern "C" fn video(data: *const c_void, width: c_uint, height: c_uint, pitch: usize) {
    host(|h| {
        h.size = (width, height);
        h.picture = (!data.is_null()).then(|| {
            let pixel = |x: usize, y: usize| unsafe {
                let row = data.cast::<u8>().add(y * pitch);
                match h.format {
                    PIXEL_XRGB8888 => *row.cast::<u32>().add(x),
                    _ => u32::from(*row.cast::<u16>().add(x)),
                }
            };
            (0..height as usize)
                .flat_map(|y| (0..width as usize).map(move |x| (x, y)))
                .map(|(x, y)| pixel(x, y))
                .collect()
        });
    });
}

unsafe extern "C" fn sound(data: *const i16, frames: usize) -> usize {
    let data = unsafe { std::slice::from_raw_parts(data, frames * 2) };
    host(|h| h.sound.extend_from_slice(data));
    frames
}

unsafe extern "C" fn poll() {}

unsafe extern "C" fn input(port: c_uint, device: c_uint, index: c_uint, id: c_uint) -> i16 {
    assert_eq!(index, 0);
    match (device, id) {
        (DEVICE_JOYPAD, JOYPAD_MASK) => host(|h| h.pads[port as usize] as i16),
        (DEVICE_LIGHTGUN | DEVICE_MOUSE, _) => 0,
        _ => panic!("unexpected question {device} {id}"),
    }
}

/// A core that starts fresh and ends with the test. Tests share one library.
struct Session(#[allow(dead_code)] MutexGuard<'static, ()>);

impl Session {
    fn new(setup: impl FnOnce(&mut Host)) -> Self {
        static ONE: Mutex<()> = Mutex::new(());
        let guard = ONE.lock().unwrap_or_else(|e| e.into_inner());
        host(|h| {
            *h = Host {
                version: 2,
                av: 3,
                ..Host::default()
            };
            setup(h);
        });
        unsafe {
            retro_set_environment(Some(environment));
            retro_set_video_refresh(Some(video));
            retro_set_audio_sample_batch(Some(sound));
            retro_set_input_poll(Some(poll));
            retro_set_input_state(Some(input));
        }
        retro_init();
        Self(guard)
    }

    fn load(&self, rom: &[u8]) -> bool {
        let game = GameInfo {
            path: ptr::null(),
            data: rom.as_ptr().cast(),
            size: rom.len(),
            meta: ptr::null(),
        };
        unsafe { retro_load_game(&game) }
    }

    fn memory(&self, id: c_uint) -> &[std::cell::Cell<u8>] {
        let (data, len) = (retro_get_memory_data(id), retro_get_memory_size(id));
        if data.is_null() {
            return &[];
        }
        unsafe { std::slice::from_raw_parts(data.cast(), len) }
    }
}

impl Drop for Session {
    fn drop(&mut self) {
        retro_unload_game();
        retro_deinit();
    }
}

/// Each interrupt adds 1 to $10 and to cartridge RAM at $6000, copies the pad into $11
/// and the backdrop color, and starts a tone. MMC3 with a battery.
fn cartridge() -> Vec<u8> {
    #[rustfmt::skip]
    let code: [u8; 79] = [
        0x78, 0xa2, 0xff, 0x9a,             // SEI, stack
        0xa9, 0x80, 0x8d, 0x01, 0xa0,       // enable cartridge RAM
        0x2c, 0x02, 0x20, 0x10, 0xfb,       // wait for two vertical blanks
        0x2c, 0x02, 0x20, 0x10, 0xfb,
        0xa9, 0x0f, 0x8d, 0x15, 0x40,       // sound on, pulse 1 at full volume
        0xa9, 0xbf, 0x8d, 0x00, 0x40,
        0xa9, 0x80, 0x8d, 0x02, 0x40,
        0xa9, 0x00, 0x8d, 0x03, 0x40,
        0xa9, 0x80, 0x8d, 0x00, 0x20,       // interrupt on
        0x4c, 0x2c, 0xe0,                   // loop here
        0xe6, 0x10, 0xee, 0x00, 0x60,       // $E02F: count
        0xa9, 0x01, 0x8d, 0x16, 0x40, 0x4a, 0x8d, 0x16, 0x40,
        0xa2, 0x08, 0xad, 0x16, 0x40, 0x4a, 0x26, 0x11, 0xca, 0xd0, 0xf7,
        0xa9, 0x3f, 0x4c, 0x50, 0xe0,
        0xea, 0xea,
    ];
    #[rustfmt::skip]
    let rest = [0x8d, 0x06, 0x20, 0xa9, 0, 0x8d, 0x06, 0x20, 0xa5, 0x11, 0x8d, 0x07, 0x20, 0x40];
    let mut rom = vec![0; 16 + 32768 + 8192];
    rom[..8].copy_from_slice(b"NES\x1a\x02\x01\x42\x00");
    let bank = 16 + 0x6000;
    rom[bank..bank + code.len()].copy_from_slice(&code);
    rom[bank + 0x50..bank + 0x50 + rest.len()].copy_from_slice(&rest);
    rom[bank + 0x1ffa..bank + 0x2000].copy_from_slice(&[0x2f, 0xe0, 0x00, 0xe0, 0x00, 0xe0]);
    rom
}

fn options_for_play() -> Options {
    Options {
        event_driven: true,
        audio: true,
        ram: Some(0),
        ..Options::default()
    }
}

fn frames(n: usize) {
    (0..n).for_each(|_| retro_run());
}

#[test]
fn the_core_plays_the_same_frames_as_the_engine() {
    let rom = cartridge();
    let s = Session::new(|h| {
        h.values.insert(options::FILTER, c"off");
    });
    assert!(s.load(&rom));
    let mut machine = Machine::load_with(&rom, &options_for_play()).unwrap();
    let colors = video::palette(VideoChip::Composite, options::Palette::Pixellate, None);
    for i in 0..60u16 {
        // Libretro's A is bit 8 and B is bit 0.
        host(|h| h.pads[0] = (i & 1) << 8 | (i >> 1 & 1) | (i & 0xfc));
        retro_run();
        let frame = machine.run_frame([i as u8, 0]).unwrap();
        host(|h| {
            let picture = h.picture.take().unwrap();
            assert_eq!(h.size, (256, 240));
            for (pixel, (c, e)) in picture.iter().zip(frame.colors.iter().zip(frame.emphasis)) {
                let [r, g, b] = colors[usize::from(*e) << 6 | usize::from(*c)];
                assert_eq!(*pixel, u32::from_be_bytes([0, r, g, b]), "frame {i}");
            }
            let heard = std::mem::take(&mut h.sound);
            assert_eq!(heard.len(), 2 * frame.audio.len());
            let pairs = heard.as_chunks().0.iter().zip(frame.audio);
            pairs.for_each(|([l, r], s)| assert!(l == s && r == s));
        });
    }
    assert!(machine.ram()[0x10] > 50, "the test program runs");
    let ram = s.memory(MEMORY_SYSTEM_RAM);
    assert!(ram.iter().zip(machine.ram()).all(|(a, b)| a.get() == *b));
}

#[test]
fn every_option_interface_offers_the_same_defaults() {
    let offers = [0, 1, 2].map(|version| {
        let _s = Session::new(|h| h.version = version);
        host(|h| std::mem::take(&mut h.options))
    });
    assert_eq!(offers[0].len(), options::DEFINITIONS.len());
    assert!(offers[0] == offers[1] && offers[1] == offers[2]);
}

#[test]
fn a_frontend_can_restore_battery_ram_and_edit_work_ram() {
    let s = Session::new(|_| ());
    assert!(s.load(&cartridge()));
    let save = s.memory(MEMORY_SAVE_RAM);
    assert_eq!(save.len(), 8192);
    save[0].set(100);
    save[5].set(7);
    frames(10);
    assert!((105..111).contains(&save[0].get()), "{}", save[0].get());
    assert_eq!(save[5].get(), 7);
    let work = s.memory(MEMORY_SYSTEM_RAM);
    work[0x10].set(200);
    retro_run();
    assert_eq!(work[0x10].get(), 201);
    let before = save[0].get();
    retro_reset();
    frames(10);
    assert!(save[0].get() > before, "reset keeps the battery");
    unsafe { retro_cheat_set(0, true, c"0010:40".as_ptr()) };
    frames(2);
    assert_eq!(work[0x10].get(), 0x41);
    unsafe { retro_cheat_set(0, false, c"0010:40".as_ptr()) };
    frames(2);
    assert_eq!(work[0x10].get(), 0x43);
}

#[test]
fn settings_change_during_play() {
    let s = Session::new(|h| {
        h.values.insert(options::DEPTH, c"16");
        h.values.insert(options::OPPOSITES, c"released");
        h.values.insert(options::TURBO, c"1");
        h.takes_maps = true;
    });
    assert!(s.load(&cartridge()));
    host(|h| {
        assert_eq!(h.format, PIXEL_RGB565);
        assert_eq!(h.maps, [(0, 2048), (0x6000, 8192)]);
        h.pads[0] = 0b1111_0000; // every direction at once
        h.values.insert(options::CROP_VERTICAL, c"8");
        h.values.insert(options::CROP_HORIZONTAL, c"8");
        h.changed = true;
    });
    frames(10);
    assert_eq!(s.memory(MEMORY_SYSTEM_RAM)[0x11].get(), 0);
    host(|h| {
        assert_eq!((h.size, h.geometry), ((240, 224), Some((240, 224))));
        assert_eq!(h.picture.as_ref().unwrap().len(), 240 * 224);
        h.pads[0] = 1 << 9; // turbo A
    });
    let mut pressed = vec![];
    for _ in 0..8 {
        retro_run();
        pressed.push(s.memory(MEMORY_SYSTEM_RAM)[0x11].get());
    }
    assert!(
        pressed.windows(2).skip(1).all(|w| w[0] != w[1]),
        "{pressed:?}"
    );
}

#[test]
fn outputs_that_nobody_wants_do_not_change_the_game() {
    let run = |skip: bool| {
        let s = Session::new(|_| ());
        assert!(s.load(&cartridge()));
        frames(5);
        host(|h| {
            h.av = if skip { 0 } else { 3 };
            h.sound.clear();
        });
        frames(20);
        host(|h| assert!(h.picture.is_none() == skip && h.sound.is_empty() == skip));
        host(|h| h.av = 3);
        frames(2);
        let ram: Vec<u8> = s
            .memory(MEMORY_SYSTEM_RAM)
            .iter()
            .map(|b| b.get())
            .collect();
        (ram, host(|h| h.picture.take()))
    };
    assert!(run(true) == run(false));
}

#[test]
fn a_pal_cartridge_runs_at_fifty_pictures_and_another_controller_plugs_in() {
    let s = Session::new(|h| {
        h.values.insert(options::REGION, c"pal");
    });
    assert!(s.load(&cartridge()));
    assert_eq!(retro_get_region(), REGION_PAL);
    let mut info = std::mem::MaybeUninit::<AvInfo>::uninit();
    let info = unsafe {
        retro_get_system_av_info(info.as_mut_ptr());
        info.assume_init()
    };
    assert!(
        (info.timing.fps - 50.007).abs() < 0.001,
        "{}",
        info.timing.fps
    );
    frames(50);
    let heard = host(|h| h.sound.len() / 2);
    assert!(
        heard.abs_diff(47_993) < 900,
        "{heard} samples in 50 pictures"
    );
    host(|h| h.pads[0] = 1 << 8);
    for device in [
        subclass(DEVICE_LIGHTGUN, 0),
        DEVICE_MOUSE,
        DEVICE_NONE,
        DEVICE_JOYPAD,
    ] {
        retro_set_controller_port_device(1, device);
        frames(3);
        assert_eq!(
            s.memory(MEMORY_SYSTEM_RAM)[0x11].get(),
            0x80,
            "device {device}"
        );
    }
    assert!(host(|h| h.messages.is_empty()));
}

#[test]
fn states_repeat_the_game_with_turbo_and_cheats() {
    let s = Session::new(|h| {
        h.values.insert(options::TURBO, c"2");
    });
    assert!(s.load(&cartridge()));
    host(|h| h.pads[0] = 1 << 9); // turbo A
    frames(7);
    let size = retro_serialize_size();
    let mut state = vec![0xaa; size + 64];
    assert!(!unsafe { retro_serialize(state.as_mut_ptr().cast(), size - 1) });
    assert!(unsafe { retro_serialize(state.as_mut_ptr().cast(), state.len()) });
    let work = || {
        s.memory(MEMORY_SYSTEM_RAM)
            .iter()
            .map(|b| b.get())
            .collect::<Vec<_>>()
    };
    let go = || {
        host(|h| h.sound.clear());
        (0..9)
            .map(|_| {
                retro_run();
                (
                    work(),
                    host(|h| (h.picture.take(), std::mem::take(&mut h.sound))),
                )
            })
            .collect::<Vec<_>>()
    };
    let first = go();
    assert!(unsafe { retro_unserialize(state.as_ptr().cast(), state.len()) });
    assert!(go() == first);
    // INC $10 at $E02F becomes INC $12 and back.
    unsafe { retro_cheat_set(3, true, c"E030?10:12".as_ptr()) };
    let before = (work()[0x10], work()[0x12]);
    frames(3);
    assert_eq!((work()[0x10], work()[0x12]), (before.0, before.1 + 3));
    assert_eq!(retro_serialize_size(), size);
    assert!(unsafe { retro_unserialize(state.as_ptr().cast(), state.len()) });
    retro_cheat_reset();
    assert!(go() == first);
    state[200] ^= 1;
    assert!(!unsafe { retro_unserialize(state.as_ptr().cast(), state.len()) });
    assert!(host(|h| h.messages.pop().unwrap().contains("damaged")));
}

#[test]
fn a_disk_needs_a_bios() {
    let s = Session::new(|_| ());
    assert!(!s.load(&[0; 65_500]));
    assert!(host(|h| h.messages[0].contains("disksys.rom")));
}

#[test]
fn an_unsupported_cartridge_is_refused_with_a_reason() {
    let s = Session::new(|_| ());
    assert!(!s.load(b"not a cartridge"));
    assert!(host(
        |h| h.messages[0].starts_with("cannot load this game: ")
    ));
    retro_run();
    assert!(retro_get_memory_data(MEMORY_SYSTEM_RAM).is_null());
    assert!(host(|h| h.picture.is_none()));
}
