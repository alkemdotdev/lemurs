//! Minimal libretro v1 frontend for a trusted NES core. Each process owns one
//! instance. The callbacks have no context pointer, so never reuse a worker.
mod diagnostic;
mod startup;
mod tap;

pub use startup::Startup;

use anyhow::{Context, Result, ensure};
use libloading::Library;
use std::{
    collections::HashMap,
    ffi::{CStr, CString, c_char, c_void},
    marker::PhantomData,
    path::Path,
    ptr,
    rc::Rc,
    sync::{
        LazyLock, Mutex, MutexGuard, OnceLock,
        atomic::{AtomicBool, AtomicU8, AtomicU16, AtomicU64, Ordering::Relaxed},
    },
};
use tempfile::TempDir;

// Only the v1 ABI types used below. Keep the field order in sync with libretro.h.
#[derive(Default)]
#[repr(C)]
struct SystemInfo {
    name: *const c_char,
    version: *const c_char,
    extensions: *const c_char,
    need_fullpath: bool,
    block_extract: bool,
}

#[derive(Default)]
#[repr(C)]
struct AvInfo {
    width: u32,
    height: u32,
    max_width: u32,
    max_height: u32,
    aspect: f32,
    fps: f64,
    sample_rate: f64,
}

#[repr(C)]
struct GameInfo {
    path: *const c_char,
    data: *const u8,
    size: usize,
    meta: *const c_char,
}

#[repr(C)]
struct Variable {
    key: *const c_char,
    value: *const c_char,
}

static DIRECTORY: OnceLock<CString> = OnceLock::new();
static DEFAULTS: OnceLock<HashMap<Vec<u8>, CString>> = OnceLock::new();
// Options a caller chose before load. The timed contract leaves this unset.
static CHOSEN: OnceLock<HashMap<Vec<u8>, CString>> = OnceLock::new();
static SHUTDOWN: AtomicBool = AtomicBool::new(false);
static PAD: AtomicU16 = AtomicU16::new(0);
// libretro requests use video=1, audio=2 and hard-disable audio=8.
static OUTPUT: AtomicU8 = AtomicU8::new(3);
static PEAK: AtomicU16 = AtomicU16::new(0);
static AUDIO: AtomicU64 = AtomicU64::new(0);
static PIXEL_FORMAT: AtomicU8 = AtomicU8::new(0);

// The legacy SET_VARIABLES representation puts the default first, e.g.
// "Frameskip; disabled|auto". The core may free this array on return.
unsafe fn defaults(mut entries: *const Variable) -> HashMap<Vec<u8>, CString> {
    let mut values = HashMap::new();
    // SAFETY: SET_VARIABLES supplies a null-terminated array of C string pairs.
    unsafe {
        while !(*entries).key.is_null() && !(*entries).value.is_null() {
            let key = CStr::from_ptr((*entries).key).to_bytes();
            let definition = CStr::from_ptr((*entries).value).to_string_lossy();
            if let Some((_, options)) = definition.split_once("; ")
                && let Some(first) = options.split('|').next()
                && let Ok(value) = CString::new(first)
            {
                values.insert(key.to_vec(), value);
            }
            entries = entries.add(1);
        }
    }
    values
}

// Include the entire visible raster. Leave the other core options at default.
fn option(key: &[u8]) -> Option<&'static CStr> {
    if let Some(value) = CHOSEN.get().and_then(|chosen| chosen.get(key)) {
        return Some(value);
    }
    match key {
        b"nestopia_blargg_ntsc_filter" => Some(c"disabled"),
        b"quicknes_use_overscan_h" | b"quicknes_use_overscan_v" => Some(c"enabled"),
        k if k.starts_with(b"fceumm_overscan_") || k.starts_with(b"nestopia_overscan_") => {
            Some(c"0")
        }
        k if k.starts_with(b"mesen_overscan_") => Some(c"0px"),
        _ => DEFAULTS.get()?.get(key).map(CString::as_c_str),
    }
}

unsafe extern "C" fn environment(cmd: u32, data: *mut c_void) -> bool {
    // SAFETY: The trusted core supplies each command's typed argument per
    // libretro.h. Output string pointers refer to stable process-lifetime data.
    unsafe {
        match cmd {
            7 => SHUTDOWN.store(true, Relaxed),
            0x10033 => return true, // GET_INPUT_BITMASKS
            _ if data.is_null() => return false,
            2 => *data.cast::<bool>() = true,       // GET_OVERSCAN
            3 | 17 => *data.cast::<bool>() = false, // GET_CAN_DUPE, GET_VARIABLE_UPDATE
            9 | 31 => {
                // GET_SYSTEM_DIRECTORY, GET_SAVE_DIRECTORY
                let Some(dir) = DIRECTORY.get() else {
                    return false;
                };
                *data.cast::<*const c_char>() = dir.as_ptr();
            }
            10 => match *data.cast::<u32>() {
                // SET_PIXEL_FORMAT
                format @ 0..=2 => PIXEL_FORMAT.store(format as u8, Relaxed),
                _ => return false,
            },
            15 => {
                // GET_VARIABLE
                let var = data.cast::<Variable>();
                if (*var).key.is_null() {
                    return false;
                }
                (*var).value =
                    option(CStr::from_ptr((*var).key).to_bytes()).map_or(ptr::null(), CStr::as_ptr);
                return !(*var).value.is_null();
            }
            16 => {
                // SET_VARIABLES
                DEFAULTS.get_or_init(|| defaults(data.cast()));
            }
            0x10024 => return diagnostic::memory_map(data), // SET_MEMORY_MAPS
            0x1002f => *data.cast::<i32>() = i32::from(OUTPUT.load(Relaxed)), // GET_AUDIO_VIDEO_ENABLE
            _ => return false,
        }
    }
    true
}

fn buttons(pad: u8) -> u16 {
    // NES A/B are bits 0/1. Libretro A/B are bits 8/0. The rest coincide.
    (u16::from(pad & 1) << 8) | u16::from((pad & 2) >> 1 | pad & 0xfc)
}

extern "C" fn input(port: u32, device: u32, index: u32, id: u32) -> i16 {
    joypad(PAD.load(Relaxed), port, device, index, id)
}

fn joypad(bits: u16, port: u32, device: u32, index: u32, id: u32) -> i16 {
    if (port, device, index) != (0, 1, 0) {
        return 0;
    }
    match id {
        256 => bits as i16,
        0..16 => ((bits >> id) & 1) as i16,
        _ => 0,
    }
}

extern "C" fn poll() {}

extern "C" fn sample(left: i16, right: i16) {
    PEAK.fetch_max(left.unsigned_abs().max(right.unsigned_abs()), Relaxed);
    AUDIO.fetch_add(1, Relaxed);
    tap::record(&[left, right]);
}

unsafe extern "C" fn batch(data: *const i16, frames: usize) -> usize {
    if frames == 0 || data.is_null() || frames > isize::MAX as usize / 4 {
        return 0;
    }
    // SAFETY: a trusted libretro callback provides two i16 samples per frame,
    // readable for the duration of the call. Never retain a core's buffer.
    let samples = unsafe { std::slice::from_raw_parts(data, frames * 2) };
    let peak = samples.iter().map(|x| x.unsigned_abs()).max().unwrap_or(0);
    PEAK.fetch_max(peak, Relaxed);
    AUDIO.fetch_add(frames as u64, Relaxed);
    tap::record(samples);
    frames
}

mod crop;

#[derive(Default)]
struct Video {
    crop: Option<Box<crop::Crop>>,
    calls: usize,
    software: bool,
    format: u8,
    width: u32,
    height: u32,
    pitch: usize,
    probe: bool,
    blank: bool,
}

impl Video {
    // SAFETY: For a software frame the core provides a readable raster valid
    // during the callback. Never read row padding or retain the frame pointer.
    unsafe fn observe(&mut self, data: *const c_void, width: u32, height: u32, pitch: usize) {
        self.calls = self.calls.saturating_add(1);
        self.software = !data.is_null() && data.addr() != usize::MAX;
        self.width = width;
        self.height = height;
        self.pitch = pitch;
        if (self.probe || self.crop.is_some()) && self.check().is_ok() {
            let color = |x: usize, y: usize| unsafe {
                let row = data.cast::<u8>().add(y * pitch);
                match self.format {
                    1 => row.cast::<u32>().add(x).read_unaligned() & 0x00ff_ffff,
                    2 => u32::from(row.cast::<u16>().add(x).read_unaligned()),
                    _ => u32::from(row.cast::<u16>().add(x).read_unaligned() & 0x7fff),
                }
            };
            if let Some(crop) = &mut self.crop {
                crop.capture(color);
                return;
            }
            let first = color(0, 0);
            self.blank = (0..240).all(|y| (0..256).all(|x| color(x, y) == first));
        }
    }

    fn check(&self) -> Result<(u32, u32)> {
        ensure!(
            self.calls == 1,
            "expected one video callback, got {}",
            self.calls
        );
        ensure!(self.software, "duplicate or hardware video frame");
        ensure!(
            (self.width, self.height) == (256, 240),
            "expected 256×240 pixels, got {}×{}",
            self.width,
            self.height
        );
        let minimum = if self.format == 1 { 1024 } else { 512 };
        ensure!(
            self.pitch >= minimum && self.pitch <= isize::MAX as usize / 240,
            "invalid row pitch {} bytes for 256 pixels, minimum {minimum} bytes",
            self.pitch
        );
        ensure!(!self.blank, "warm-up picture 20 has only one color");
        Ok((self.width, self.height))
    }
}

fn picture() -> MutexGuard<'static, Video> {
    static FRAME: LazyLock<Mutex<Video>> = LazyLock::new(Mutex::default);
    FRAME.lock().unwrap_or_else(|e| e.into_inner())
}

unsafe extern "C" fn video(data: *const c_void, width: u32, height: u32, pitch: usize) {
    let mut frame = picture();
    frame.format = PIXEL_FORMAT.load(Relaxed);
    // SAFETY: The core supplies the negotiated software pixel buffer or
    // a libretro sentinel, which observe rejects before reading any data.
    unsafe { frame.observe(data, width, height, pitch) }
}

type Call = unsafe extern "C" fn();

/// The core ignored the host request to disable part of its output.
#[derive(Debug)]
pub struct OutputIgnored(&'static str);
impl std::fmt::Display for OutputIgnored {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        write!(f, "core still delivers {} after it was disabled", self.0)
    }
}
impl std::error::Error for OutputIgnored {}

pub struct Retro {
    name: String,
    fps: f64,
    audio_rate: f64,
    run_frame: Call,
    memory: unsafe extern "C" fn(u32) -> *const u8,
    size: unsafe extern "C" fn(u32) -> usize,
    unload: Call,
    deinit: Call,
    loaded: bool,
    frame_number: u32,
    // Keep code, paths and input alive until after unload and deinit.
    _library: Library,
    _scratch: TempDir,
    _path: CString,
    _image: Vec<u8>,
    _owner_thread: PhantomData<Rc<()>>,
}

impl Retro {
    /// # Safety
    /// The caller must trust the library and its dependencies to implement
    /// the libretro v1 ABI and leave system RAM stable between calls to run.
    pub unsafe fn load(path: &Path, rom: &[u8]) -> Result<Self> {
        // SAFETY: forwarded from the caller.
        unsafe { Self::load_with(path, rom, &Startup::default()) }
    }

    /// Load with chosen core options, and with other video clocks if asked.
    ///
    /// # Safety
    /// As for [Retro::load].
    pub unsafe fn load_with(path: &Path, rom: &[u8], startup: &Startup) -> Result<Self> {
        ensure!(
            CHOSEN.set(startup.options()?).is_ok(),
            "start a fresh process for each libretro core"
        );
        let scratch = tempfile::tempdir()?;
        let file = scratch.path().join(tap::file_name(rom));
        let string = |p: &Path| -> Result<CString> {
            Ok(CString::new(
                p.to_str().context("libretro requires a UTF-8 path")?,
            )?)
        };
        let game_path = string(&file)?;
        ensure!(
            DIRECTORY.set(string(scratch.path())?).is_ok(),
            "start a fresh process for each libretro sample"
        );
        // SAFETY: Symbol signatures match libretro.h. Resolve teardown before
        // init, so any subsequent error runs Drop while the library is live.
        unsafe {
            let lib = Library::new(path)?;
            macro_rules! api {
                ($name:literal, $ty:ty) => {
                    *lib.get::<$ty>(concat!("retro_", $name).as_bytes())?
                };
            }
            ensure!(
                api!("api_version", unsafe extern "C" fn() -> u32)() == 1,
                "expected libretro ABI v1"
            );
            let mut info = SystemInfo::default();
            api!("get_system_info", unsafe extern "C" fn(*mut SystemInfo))(&mut info);
            ensure!(
                !info.name.is_null() && !info.version.is_null(),
                "missing libretro identity"
            );
            let name = format!(
                "{} {}",
                CStr::from_ptr(info.name).to_string_lossy(),
                CStr::from_ptr(info.version).to_string_lossy()
            );
            let image = if info.need_fullpath {
                std::fs::write(&file, rom)?;
                Vec::new()
            } else {
                rom.to_vec()
            };
            let game = GameInfo {
                path: game_path.as_ptr(),
                data: if info.need_fullpath {
                    ptr::null()
                } else {
                    image.as_ptr()
                },
                size: image.len(),
                meta: ptr::null(),
            };
            let init = api!("init", Call);
            let deinit = api!("deinit", Call);
            let unload = api!("unload_game", Call);
            let run_frame = api!("run", Call);
            let memory = api!("get_memory_data", unsafe extern "C" fn(u32) -> *const u8);
            let size = api!("get_memory_size", unsafe extern "C" fn(u32) -> usize);
            let set_video = api!(
                "set_video_refresh",
                unsafe extern "C" fn(unsafe extern "C" fn(*const c_void, u32, u32, usize))
            );
            let set_sample = api!(
                "set_audio_sample",
                unsafe extern "C" fn(extern "C" fn(i16, i16))
            );
            let set_batch = api!(
                "set_audio_sample_batch",
                unsafe extern "C" fn(unsafe extern "C" fn(*const i16, usize) -> usize)
            );
            let set_poll = api!("set_input_poll", unsafe extern "C" fn(extern "C" fn()));
            let set_input = api!(
                "set_input_state",
                unsafe extern "C" fn(extern "C" fn(u32, u32, u32, u32) -> i16)
            );
            let load = api!("load_game", unsafe extern "C" fn(*const GameInfo) -> bool);
            let region = api!("get_region", unsafe extern "C" fn() -> u32);
            let av_info = api!("get_system_av_info", unsafe extern "C" fn(*mut AvInfo));
            api!(
                "set_environment",
                unsafe extern "C" fn(unsafe extern "C" fn(u32, *mut c_void) -> bool)
            )(environment);
            init();
            let mut core = Self {
                name,
                fps: 0.0,
                audio_rate: 0.0,
                run_frame,
                memory,
                size,
                unload,
                deinit,
                loaded: false,
                frame_number: 0,
                _library: lib,
                _scratch: scratch,
                _path: game_path,
                _image: image,
                _owner_thread: PhantomData,
            };
            // Mesen binds the video/audio callbacks to objects created by init.
            set_video(video);
            set_sample(sample);
            set_batch(batch);
            set_poll(poll);
            set_input(input);
            ensure!(
                load(&game),
                "{} rejected the benchmark cartridge",
                core.name
            );
            core.loaded = true;
            let ntsc = region() == 0;
            ensure!(
                ntsc || startup.any_region,
                "{} did not select NTSC",
                core.name
            );
            let mut av = AvInfo::default();
            av_info(&mut av);
            // FCEUmm reports a Dendy, which refreshes at 50 Hz, as NTSC.
            let rates = match (ntsc, startup.any_region) {
                (true, false) => 59.0..61.0,
                (true, true) => 49.0..61.0,
                (false, _) => 49.0..51.0,
            };
            ensure!(
                rates.contains(&av.fps),
                "invalid {} rate {} frames/s",
                if ntsc { "NTSC" } else { "PAL" },
                av.fps
            );
            ensure!(
                av.sample_rate.is_finite() && av.sample_rate > 0.0,
                "missing audio sample rate"
            );
            core.audio_rate = av.sample_rate;
            core.fps = av.fps;
            core.ram()?;
            Ok(core)
        }
    }

    /// Select a single output contract for this fresh instance. Some cores
    /// ignore the request. Check what they actually deliver on every frame.
    pub fn set_output(&mut self, video: bool, audio: bool) -> Result<()> {
        ensure!(
            self.frame_number == 0,
            "select output before starting playback"
        );
        ensure!(video || !audio, "audio-only output is not a benchmark mode");
        OUTPUT.store(u8::from(video) | if audio { 2 } else { 8 }, Relaxed);
        Ok(())
    }

    pub fn audio_peak(&self) -> u32 {
        PEAK.load(Relaxed).into()
    }

    pub fn reset_peak(&mut self) {
        PEAK.store(0, Relaxed);
    }

    pub fn run(&mut self, pad: u8) -> Result<()> {
        // Inspect a single warm-up picture. Timed calls only check the
        // callback count and shape, without reading or copying the pixels.
        self.frame_number = self.frame_number.saturating_add(1);
        self.advance(pad, self.frame_number == 20, None)
    }

    /// A diagnostic cartridge can legitimately leave the screen blank.
    pub fn run_diagnostic(&mut self, pad: u8) -> Result<()> {
        self.advance(pad, false, None)
    }

    fn advance(&mut self, pad: u8, probe: bool, crop: Option<Box<crop::Crop>>) -> Result<()> {
        PAD.store(buttons(pad), Relaxed);
        *picture() = Video {
            crop,
            probe,
            ..Video::default()
        };
        // SAFETY: The core was loaded and no borrow of its RAM survives &mut self.
        unsafe { (self.run_frame)() }
        ensure!(!SHUTDOWN.load(Relaxed), "core requested shutdown");
        ensure!(
            OUTPUT.load(Relaxed) & 2 != 0 || self.audio_frames() == 0,
            OutputIgnored("audio")
        );
        self.video().map(|_| ())
    }

    pub fn ram(&self) -> Result<&[u8]> {
        const SYSTEM_RAM: u32 = 2;
        // SAFETY: The core guarantees its memory view is stable until the
        // next run or unload. The returned borrow excludes both operations.
        unsafe {
            let len = (self.size)(SYSTEM_RAM);
            let start = (self.memory)(SYSTEM_RAM);
            ensure!(
                len == 2048 && !start.is_null(),
                "missing 2 KiB of NES system RAM (reported {len} bytes)"
            );
            Ok(std::slice::from_raw_parts(start, len))
        }
    }

    pub fn video(&self) -> Result<(u32, u32)> {
        if OUTPUT.load(Relaxed) & 1 == 0 {
            ensure!(picture().calls == 0, OutputIgnored("video"));
            return Ok((0, 0));
        }
        picture().check()
    }

    pub fn name(&self) -> String {
        self.name.clone()
    }

    pub fn fps(&self) -> f64 {
        self.fps
    }

    pub fn audio_rate(&self) -> f64 {
        if OUTPUT.load(Relaxed) & 2 == 0 {
            0.
        } else {
            self.audio_rate
        }
    }
    pub fn video_format(&self) -> &'static str {
        if OUTPUT.load(Relaxed) & 1 == 0 {
            return "State";
        }
        match PIXEL_FORMAT.load(Relaxed) {
            1 => "XRGB8888",
            2 => "RGB565",
            _ => "0RGB1555",
        }
    }
    pub fn audio_frames(&self) -> u64 {
        AUDIO.load(Relaxed)
    }
}

impl Drop for Retro {
    fn drop(&mut self) {
        // SAFETY: load creates this owner only after init succeeds.
        unsafe {
            if self.loaded {
                (self.unload)();
            }
            (self.deinit)();
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn nes_buttons_reach_the_expected_joypad_ids() {
        for (i, id) in [8, 0, 2, 3, 4, 5, 6, 7].into_iter().enumerate() {
            let bits = buttons(1 << i);
            assert_eq!(joypad(bits, 0, 1, 0, 256), 1 << id);
            assert_eq!(joypad(bits, 0, 1, 0, id), 1);
            assert_eq!(joypad(bits, 1, 1, 0, id), 0);
        }
    }

    #[test]
    fn software_video_is_required_once_per_run() {
        let mut frame = Video::default();
        assert!(frame.check().is_err());
        let pixels = [0u16; 256 * 240];
        let data = pixels.as_ptr().cast();
        // SAFETY: A matching software buffer. No pixel probe in this test.
        unsafe { frame.observe(data, 256, 240, 512) };
        assert_eq!(frame.check().unwrap(), (256, 240));
        unsafe { frame.observe(data, 256, 240, 512) };
        assert!(frame.check().is_err());
        for (ptr, w, h, pitch) in [
            (ptr::null(), 256, 240, 512),
            (ptr::without_provenance(usize::MAX), 256, 240, 512),
            (data, 602, 240, 2408),
            (data, 256, 224, 512),
            (data, 256, 240, 511),
        ] {
            let mut frame = Video::default();
            // SAFETY: Rejected metadata, with the pixel probe disabled.
            unsafe { frame.observe(ptr, w, h, pitch) };
            assert!(frame.check().is_err());
        }
    }

    #[test]
    fn warmup_ignores_unused_bits_and_row_padding() {
        let mut pixels = vec![0u16; 257 * 240];
        pixels[0] = 0x8000; // unused bit in the initial 0RGB1555 format
        pixels[256] = 0x7fff; // padding
        let check = |data: &[u16]| {
            let mut frame = Video {
                probe: true,
                ..Video::default()
            };
            // SAFETY: storage includes a full 257-word stride for each row.
            unsafe { frame.observe(data.as_ptr().cast(), 256, 240, 514) };
            frame.check()
        };
        assert!(check(&pixels).is_err());
        pixels[257 * 240 - 2] = 1;
        assert!(check(&pixels).is_ok());
    }

    #[test]
    fn preserve_option_defaults_and_request_an_uncropped_raster() {
        let definitions = [
            Variable {
                key: c"frameskip".as_ptr(),
                value: c"Skip frames; disabled|auto".as_ptr(),
            },
            Variable {
                key: ptr::null(),
                value: ptr::null(),
            },
        ];
        // SAFETY: a terminated array of live C string pairs.
        let values = unsafe { defaults(definitions.as_ptr()) };
        assert_eq!(values[b"frameskip".as_slice()].as_c_str(), c"disabled");
        assert_eq!(option(b"quicknes_use_overscan_h"), Some(c"enabled"));
        assert_eq!(option(b"nestopia_blargg_ntsc_filter"), Some(c"disabled"));
        assert_eq!(option(b"fceumm_overscan_v_top"), Some(c"0"));
        assert_eq!(option(b"mesen_overscan_left"), Some(c"0px"));
    }
}
