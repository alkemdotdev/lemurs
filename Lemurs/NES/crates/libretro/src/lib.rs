//! The Lemurs event-driven NES engine as a libretro core.
//!
//! The C side lives here and in [`abi`]. It turns pointers into Rust values and
//! passes them to one [`console::Console`], which holds all behavior.
#![warn(unsafe_op_in_unsafe_fn)]
#![allow(clippy::missing_safety_doc)] // libretro.h states the contract of each call.

pub mod abi;
pub mod audio;
pub mod cheats;
pub mod console;
pub mod controllers;
mod disks;
mod frontend;
pub mod options;
pub mod video;

use abi::*;
use console::{Console, Pixels, Wanted};
use controllers::Choice;
use frontend::{Frontend, PADDLE, POWER_PAD, ZAPPER};
use lemurs_nes_accelerator::Region;
use std::{
    ffi::{CStr, c_char, c_uint, c_void},
    panic::{AssertUnwindSafe, catch_unwind},
    path::Path,
    ptr,
    sync::Mutex,
};
use video::{HEIGHT, WIDTH};

const NAME: &CStr = c"Lemurs NES";
const VERSION: &str = concat!(env!("CARGO_PKG_VERSION"), "\0");
const EXTENSIONS: &CStr = c"nes|fds";

/// Pictures in a second and the shape of a pixel.
fn timing(region: Region) -> (f64, f32) {
    match region {
        // A dot lasts 4 cycles of the 236.25 / 11 MHz crystal. Every other picture is a
        // dot short.
        Region::Ntsc => (39_375_000. / 655_171., 8. / 7.),
        // A dot lasts 5 cycles of 26.6017125 MHz, and 341 x 312 of them make a picture.
        Region::Pal | Region::Dendy => (26_601_712.5 / 531_960., 2_950_000. / 2_128_137.),
    }
}

struct Core {
    frontend: Frontend,
    console: Option<Console>,
    ports: [Choice; 2],
    /// The engine gave up. Keep showing its last picture.
    stopped: bool,
    drive: disks::Drive,
}

/// Libretro has one core per library and calls it from one thread at a time.
static CORE: Mutex<Core> = Mutex::new(Core {
    frontend: Frontend::new(),
    console: None,
    ports: [Choice::Automatic; 2],
    stopped: false,
    drive: disks::Drive::empty(),
});

/// Run a call from C. Neither a panic nor a call from inside a callback may
/// cross into the frontend, so both return the default.
fn enter<T: Default>(call: impl FnOnce(&mut Core) -> T) -> T {
    let result = catch_unwind(AssertUnwindSafe(|| {
        let mut core = match CORE.try_lock() {
            Ok(core) => core,
            Err(std::sync::TryLockError::Poisoned(core)) => core.into_inner(),
            Err(std::sync::TryLockError::WouldBlock) => return T::default(),
        };
        call(&mut core)
    }));
    result.unwrap_or_else(|_| {
        CORE.clear_poison();
        if let Ok(mut core) = CORE.try_lock() {
            core.stopped = true;
            core.frontend
                .error("the Lemurs core hit a bug and stopped the game");
        }
        T::default()
    })
}

fn geometry((width, height): (usize, usize), region: Region) -> Geometry {
    Geometry {
        base_width: width as c_uint,
        base_height: height as c_uint,
        max_width: WIDTH as c_uint,
        max_height: HEIGHT as c_uint,
        aspect_ratio: width as f32 * timing(region).1 / height as f32,
    }
}

impl Core {
    fn load(&mut self, rom: &[u8], path: Option<&Path>) -> bool {
        self.unload();
        self.stopped = false;
        let settings = self.frontend.settings();
        let palette = self.frontend.system_file("lemurs.pal");
        let bios = self.frontend.system_file("disksys.rom");
        let saved = disks::saved(&self.frontend, rom, path);
        let image = saved.as_deref().unwrap_or(rom);
        let console = match Console::load(image, bios.as_deref(), settings, palette) {
            Ok(console) => console,
            Err(reason) => {
                self.frontend
                    .error(&format!("cannot load this game: {reason}"));
                return false;
            }
        };
        let format = if settings.deep_color {
            PIXEL_XRGB8888
        } else {
            PIXEL_RGB565
        };
        if !self.frontend.set_pixel_format(format) {
            self.frontend.error("the frontend refuses the color depth");
            return false;
        }
        let console = self.console.insert(console);
        if console.missing_palette() {
            self.frontend
                .error("lemurs.pal needs 192 or 1,536 bytes in the system directory");
        }
        self.frontend.describe_input();
        self.frontend.map_memory(console);
        self.drive = disks::Drive::new(console.disk_sides(), path);
        self.frontend.offer_disks(&disks::CONTROL);
        true
    }

    fn unload(&mut self) {
        if let Some(console) = self.console.take()
            && let Err(reason) = disks::store(&self.frontend, &console, &self.drive)
        {
            self.frontend
                .error(&format!("the disk was not saved: {reason}"));
        }
        self.drive = disks::Drive::empty();
    }

    fn run(&mut self) {
        let Self {
            frontend,
            console: Some(console),
            ports,
            stopped,
            ..
        } = self
        else {
            return;
        };
        if frontend.settings_changed() {
            let before = console.size();
            if let Err(reason) = console.configure(frontend.settings()) {
                frontend.error(&reason);
            }
            if console.missing_palette() {
                frontend.error("lemurs.pal needs 192 or 1,536 bytes in the system directory");
            }
            if console.size() != before {
                frontend.set_geometry(geometry(console.size(), console.region()));
            }
        }
        let wanted = frontend.wanted();
        frontend.poll();
        if let Err(reason) = console.choose(*ports) {
            // Say it once and go back to what worked.
            *ports = [Choice::Automatic; 2];
            frontend.error(&reason);
        }
        if !*stopped && let Err(reason) = console.run(frontend, wanted) {
            *stopped = true;
            frontend.error(&format!("the game stopped: {reason}"));
        }
        if *stopped {
            return frontend.show(console);
        }
        if wanted.video {
            frontend.show(console);
        } else {
            frontend.skip_picture(console.size());
        }
        if wanted.audio {
            frontend.play(console.sound());
        }
    }
}

#[unsafe(no_mangle)]
pub extern "C" fn retro_api_version() -> c_uint {
    API_VERSION
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn retro_set_environment(callback: Option<Environment>) {
    enter(|core| core.frontend.connect(callback));
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn retro_set_video_refresh(callback: Option<VideoRefresh>) {
    enter(|core| core.frontend.video = callback);
}

/// The core always sends whole batches.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn retro_set_audio_sample(_: Option<AudioSample>) {}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn retro_set_audio_sample_batch(callback: Option<AudioBatch>) {
    enter(|core| core.frontend.audio = callback);
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn retro_set_input_poll(callback: Option<InputPoll>) {
    enter(|core| core.frontend.poll = callback);
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn retro_set_input_state(callback: Option<InputState>) {
    enter(|core| core.frontend.input = callback);
}

#[unsafe(no_mangle)]
pub extern "C" fn retro_init() {
    enter(|core| core.frontend.start());
}

#[unsafe(no_mangle)]
pub extern "C" fn retro_deinit() {
    enter(|core| {
        core.unload();
        core.ports = [Choice::Automatic; 2];
        core.stopped = false;
    });
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn retro_get_system_info(info: *mut SystemInfo) {
    let value = SystemInfo {
        library_name: NAME.as_ptr(),
        library_version: VERSION.as_ptr().cast(),
        valid_extensions: EXTENSIONS.as_ptr(),
        need_fullpath: false,
        block_extract: false,
    };
    // SAFETY: The frontend passes a struct for the core to fill.
    unsafe { info.write(value) }
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn retro_get_system_av_info(info: *mut AvInfo) {
    let game = enter(|core| core.console.as_ref().map(|c| (c.size(), c.region())));
    let (size, region) = game.unwrap_or(((WIDTH, HEIGHT), Region::Ntsc));
    let value = AvInfo {
        geometry: geometry(size, region),
        timing: Timing {
            fps: timing(region).0,
            sample_rate: audio::RATE,
        },
    };
    // SAFETY: As above.
    unsafe { info.write(value) }
}

#[unsafe(no_mangle)]
pub extern "C" fn retro_set_controller_port_device(port: c_uint, device: c_uint) {
    enter(|core| {
        if let Some(choice) = core.ports.get_mut(port as usize) {
            *choice = match device {
                DEVICE_NONE => Choice::Nothing,
                DEVICE_MOUSE => Choice::Mouse,
                ZAPPER => Choice::Zapper,
                PADDLE => Choice::Paddle,
                POWER_PAD => Choice::PowerPad,
                _ => Choice::Automatic,
            };
        }
    });
}

#[unsafe(no_mangle)]
pub extern "C" fn retro_reset() {
    enter(|core| {
        if let Some(console) = &mut core.console {
            // This also revives a CPU that an invalid instruction jammed.
            console.reset();
            core.stopped = false;
        }
    });
}

#[unsafe(no_mangle)]
pub extern "C" fn retro_run() {
    enter(Core::run);
}

#[unsafe(no_mangle)]
pub extern "C" fn retro_serialize_size() -> usize {
    enter(|core| core.console.as_mut().map_or(0, Console::state_size))
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn retro_serialize(data: *mut c_void, size: usize) -> bool {
    if data.is_null() {
        return false;
    }
    enter(|core| {
        let Some(console) = &mut core.console else {
            return false;
        };
        let state = console.save_state();
        if state.len() > size {
            return false;
        }
        // SAFETY: The frontend passes a buffer of `size` bytes. It can hold anything, so
        // write through the pointer without making a slice of it.
        unsafe {
            data.cast::<u8>()
                .copy_from_nonoverlapping(state.as_ptr(), state.len());
            (data.cast::<u8>().add(state.len())).write_bytes(0, size - state.len());
        }
        true
    })
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn retro_unserialize(data: *const c_void, size: usize) -> bool {
    if data.is_null() {
        return false;
    }
    // SAFETY: The frontend passes `size` readable bytes.
    let state = unsafe { std::slice::from_raw_parts(data.cast::<u8>(), size) };
    enter(|core| {
        let Some(console) = &mut core.console else {
            return false;
        };
        match console.load_state(state) {
            Ok(()) => {
                core.stopped = false;
                true
            }
            Err(reason) => {
                core.frontend.error(&reason);
                false
            }
        }
    })
}

#[unsafe(no_mangle)]
pub extern "C" fn retro_cheat_reset() {
    enter(|core| core.console.iter_mut().for_each(Console::clear_cheats));
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn retro_cheat_set(index: c_uint, enabled: bool, code: *const c_char) {
    // SAFETY: The frontend passes a C string that lives during this call.
    let code = (!code.is_null()).then(|| unsafe { CStr::from_ptr(code) }.to_string_lossy());
    enter(|core| {
        if let Some(console) = &mut core.console
            && let Err(reason) = console.set_cheat(index, code.as_deref().filter(|_| enabled))
        {
            core.frontend.error(&reason);
        }
    });
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn retro_load_game(game: *const GameInfo) -> bool {
    // SAFETY: The frontend passes null or a struct that lives during this call. Its
    // data, if any, has the stated size.
    let (data, path) = unsafe {
        let Some(game) = game.as_ref() else {
            return false;
        };
        let data = (!game.data.is_null())
            .then(|| std::slice::from_raw_parts(game.data.cast::<u8>(), game.size));
        let path = (!game.path.is_null())
            .then(|| CStr::from_ptr(game.path).to_string_lossy().into_owned());
        (data, path)
    };
    // A frontend should deliver the bytes, but some only name the file.
    let file = match (data, &path) {
        (None, Some(path)) => std::fs::read(path).ok(),
        _ => None,
    };
    let Some(rom) = data.or(file.as_deref()) else {
        return false;
    };
    enter(|core| core.load(rom, path.as_deref().map(Path::new)))
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn retro_load_game_special(_: c_uint, _: *const GameInfo, _: usize) -> bool {
    false
}

#[unsafe(no_mangle)]
pub extern "C" fn retro_unload_game() {
    enter(Core::unload);
}

#[unsafe(no_mangle)]
pub extern "C" fn retro_get_region() -> c_uint {
    let region = enter(|core| core.console.as_ref().map(Console::region));
    match region {
        Some(Region::Pal | Region::Dendy) => REGION_PAL,
        _ => REGION_NTSC,
    }
}

fn memory(id: c_uint) -> (*mut u8, usize) {
    enter(|core| {
        let console = core.console.as_mut()?;
        match id {
            MEMORY_SYSTEM_RAM => Some(console.work_ram()),
            MEMORY_SAVE_RAM => Some(console.save_ram()),
            _ => None,
        }
    })
    .unwrap_or((ptr::null_mut(), 0))
}

#[unsafe(no_mangle)]
pub extern "C" fn retro_get_memory_data(id: c_uint) -> *mut c_void {
    memory(id).0.cast()
}

#[unsafe(no_mangle)]
pub extern "C" fn retro_get_memory_size(id: c_uint) -> usize {
    memory(id).1
}
