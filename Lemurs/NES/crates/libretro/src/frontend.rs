//! Calls from the core into the frontend. This module owns every callback.
use crate::{
    Console, Pixels, Wanted,
    abi::*,
    controllers::{Buttons, button::*},
    options::{CATEGORIES, DEFINITIONS, Definition, Settings},
    video::WIDTH,
};
use std::{
    ffi::{CStr, CString, c_char, c_uint, c_void},
    path::PathBuf,
    ptr,
};

const BUTTONS: [(u32, &CStr); 12] = [
    (A, c"A"),
    (B, c"B"),
    (SELECT, c"Select"),
    (START, c"Start"),
    (UP, c"Up"),
    (DOWN, c"Down"),
    (LEFT, c"Left"),
    (RIGHT, c"Right"),
    (TURBO_A, c"Turbo A"),
    (TURBO_B, c"Turbo B"),
    (L, c"Insert coin (Vs. System)"),
    (R, c"Service (Vs. System)"),
];

pub const ZAPPER: c_uint = subclass(DEVICE_LIGHTGUN, 0);
pub const PADDLE: c_uint = subclass(DEVICE_MOUSE, 0);
pub const POWER_PAD: c_uint = subclass(DEVICE_JOYPAD, 0);

pub struct Frontend {
    environment: Option<Environment>,
    pub video: Option<VideoRefresh>,
    pub audio: Option<AudioBatch>,
    pub poll: Option<InputPoll>,
    pub input: Option<InputState>,
    log: Option<LogPrintf>,
    bitmasks: bool,
}

// SAFETY notes for this file: the frontend promises that its callbacks are valid until
// it replaces them, and that it copies or only reads what a command points to during
// the call unless libretro.h says otherwise. Lasting data below is static.
impl Frontend {
    pub const fn new() -> Self {
        Self {
            environment: None,
            video: None,
            audio: None,
            poll: None,
            input: None,
            log: None,
            bitmasks: false,
        }
    }

    fn command<T>(&self, command: c_uint, data: *mut T) -> bool {
        // SAFETY: Each caller passes the type that libretro.h names for the command.
        self.environment
            .is_some_and(|call| unsafe { call(command, data.cast::<c_void>()) })
    }

    fn set<T>(&self, command: c_uint, data: &T) -> bool {
        self.command(command, ptr::from_ref(data).cast_mut())
    }

    fn get<T>(&self, command: c_uint, mut value: T) -> Option<T> {
        self.command(command, &raw mut value).then_some(value)
    }

    pub fn connect(&mut self, environment: Option<Environment>) {
        self.environment = environment;
        self.offer_settings();
        self.offer_controllers();
    }

    pub fn start(&mut self) {
        self.log = self
            .get(env::GET_LOG_INTERFACE, LogCallback { log: None })
            .and_then(|found| found.log);
        self.bitmasks = self.command(env::GET_INPUT_BITMASKS, ptr::null_mut::<c_void>());
    }

    pub fn error(&self, text: &str) {
        let Ok(text) = CString::new(text.replace('\0', " ")) else {
            return;
        };
        match self.log {
            // SAFETY: The format consumes exactly one C string.
            Some(log) => unsafe { log(LOG_ERROR, c"%s\n".as_ptr(), text.as_ptr()) },
            None => eprintln!("lemurs: {}", text.to_string_lossy()),
        }
        let message = Message {
            text: text.as_ptr(),
            frames: 240,
        };
        self.set(env::SET_MESSAGE, &message);
    }

    fn offer_settings(&self) {
        let version = self
            .get(env::GET_CORE_OPTIONS_VERSION, 0 as c_uint)
            .unwrap_or(0);
        let none = OptionValue {
            value: ptr::null(),
            label: ptr::null(),
        };
        let values = |d: Option<&Definition>| {
            std::array::from_fn(|i| match d.and_then(|d| d.choices.get(i)) {
                Some(c) => OptionValue {
                    value: c.value.as_ptr(),
                    label: c.label.as_ptr(),
                },
                None => none,
            })
        };
        // Every list ends with an entry of null pointers.
        let all = || DEFINITIONS.iter().map(Some).chain([None]);
        let text = |s: Option<&CStr>| s.map_or(ptr::null(), CStr::as_ptr);
        if version >= 2 {
            let categories: Vec<_> = (CATEGORIES.iter().map(Some).chain([None]))
                .map(|c| OptionCategory {
                    key: text(c.map(|c| c.0)),
                    desc: text(c.map(|c| c.1)),
                    info: text(c.map(|c| c.2)),
                })
                .collect();
            let definitions: Vec<_> = all()
                .map(|d| OptionV2 {
                    key: text(d.map(|d| d.key)),
                    desc: text(d.map(|d| d.title)),
                    desc_categorized: ptr::null(),
                    info: text(d.map(|d| d.info)),
                    info_categorized: ptr::null(),
                    category: text(d.map(|d| d.category)),
                    values: values(d),
                    default: text(d.map(|d| d.choices[0].value)),
                })
                .collect();
            let options = OptionsV2 {
                categories: categories.as_ptr(),
                definitions: definitions.as_ptr(),
            };
            // False only means that the frontend shows no categories.
            self.set(env::SET_CORE_OPTIONS_V2, &options);
        } else if version == 1 {
            let definitions: Vec<_> = all()
                .map(|d| OptionV1 {
                    key: text(d.map(|d| d.key)),
                    desc: text(d.map(|d| d.title)),
                    info: text(d.map(|d| d.info)),
                    values: values(d),
                    default: text(d.map(|d| d.choices[0].value)),
                })
                .collect();
            self.command(env::SET_CORE_OPTIONS, definitions.as_ptr().cast_mut());
        } else {
            // "Title; default|other". Old frontends may keep these pointers.
            static LEGACY: std::sync::OnceLock<Vec<CString>> = std::sync::OnceLock::new();
            let strings = LEGACY.get_or_init(|| {
                let line = |d: &Definition| {
                    let choices: Vec<_> = d.choices.iter().map(|c| c.value.to_bytes()).collect();
                    [d.title.to_bytes(), b"; ", &choices.join(&b'|')].concat()
                };
                (DEFINITIONS.iter().map(line))
                    .map(|line| CString::new(line).expect("no zero bytes"))
                    .collect()
            });
            let variables: Vec<_> = (DEFINITIONS.iter().zip(strings).map(Some).chain([None]))
                .map(|pair| Variable {
                    key: text(pair.map(|(d, _)| d.key)),
                    value: text(pair.map(|(_, s)| s.as_c_str())),
                })
                .collect();
            self.command(env::SET_VARIABLES, variables.as_ptr().cast_mut());
        }
    }

    fn offer_controllers(&self) {
        const fn kind(desc: &'static CStr, id: c_uint) -> ControllerDescription {
            ControllerDescription {
                desc: desc.as_ptr(),
                id,
            }
        }
        struct Table([ControllerDescription; 6], [ControllerInfo; 3]);
        // SAFETY: The table and the strings it names never change.
        unsafe impl Sync for Table {}
        const PORT: ControllerInfo = ControllerInfo {
            types: (&raw const TABLE.0).cast(),
            count: 6,
        };
        static TABLE: Table = Table(
            [
                kind(c"Automatic", DEVICE_JOYPAD),
                kind(c"Zapper", ZAPPER),
                kind(c"Arkanoid controller", PADDLE),
                kind(c"Power Pad", POWER_PAD),
                kind(c"Super NES Mouse", DEVICE_MOUSE),
                kind(c"None", DEVICE_NONE),
            ],
            [
                PORT,
                PORT,
                ControllerInfo {
                    types: ptr::null(),
                    count: 0,
                },
            ],
        );
        self.command(env::SET_CONTROLLER_INFO, TABLE.1.as_ptr().cast_mut());
    }

    pub fn describe_input(&self) {
        let mut list: Vec<_> = (0..4)
            .flat_map(|port| BUTTONS.map(|(id, name)| (port, id, name.as_ptr())))
            .map(|(port, id, description)| InputDescriptor {
                port,
                device: DEVICE_JOYPAD,
                index: 0,
                id,
                description,
            })
            .collect();
        list.push(InputDescriptor {
            port: 0,
            device: 0,
            index: 0,
            id: 0,
            description: ptr::null(),
        });
        self.command(env::SET_INPUT_DESCRIPTORS, list.as_mut_ptr());
    }

    pub fn settings(&self) -> Settings {
        Settings::read(|key| {
            let empty = Variable {
                key: key.as_ptr(),
                value: ptr::null(),
            };
            let found = self.get(env::GET_VARIABLE, empty)?;
            // SAFETY: The frontend keeps the value until the next call for it.
            (!found.value.is_null())
                .then(|| unsafe { CStr::from_ptr(found.value) }.to_bytes().to_vec())
        })
    }

    pub fn settings_changed(&self) -> bool {
        self.get(env::GET_VARIABLE_UPDATE, false) == Some(true)
    }

    pub fn system_file(&self, name: &str) -> Option<Vec<u8>> {
        std::fs::read(self.directory(env::GET_SYSTEM_DIRECTORY)?.join(name)).ok()
    }

    pub fn save_directory(&self) -> Option<PathBuf> {
        self.directory(env::GET_SAVE_DIRECTORY)
    }

    pub fn offer_disks(&self, control: &DiskControl) {
        self.set(env::SET_DISK_CONTROL_INTERFACE, control);
    }

    fn directory(&self, command: c_uint) -> Option<PathBuf> {
        let directory = self.get(command, ptr::null::<c_char>())?;
        if directory.is_null() {
            return None;
        }
        // SAFETY: The frontend names a directory with a C string.
        let directory = unsafe { CStr::from_ptr(directory) }.to_str().ok()?;
        Some(PathBuf::from(directory))
    }

    pub fn set_pixel_format(&self, format: c_uint) -> bool {
        self.set(env::SET_PIXEL_FORMAT, &format)
    }

    pub fn set_geometry(&self, geometry: Geometry) {
        self.set(env::SET_GEOMETRY, &geometry);
    }

    /// Name both RAM chips by CPU address, for achievements and memory viewers.
    /// Keep the copies of both only if the frontend takes the map.
    pub fn map_memory(&self, console: &mut Console) {
        let describe = |flags, (data, len): (*mut u8, usize), start, disconnect| MemoryDescriptor {
            flags,
            ptr: data.cast(),
            offset: 0,
            start,
            select: 0xe000,
            disconnect,
            len,
            addrspace: ptr::null(),
        };
        // Work RAM repeats four times below $2000.
        let mut list = vec![describe(MEMDESC_SYSTEM_RAM, console.work_ram(), 0, 0x1800)];
        let save = console.save_ram();
        if save.1 != 0 {
            list.push(describe(MEMDESC_SAVE_RAM, save, 0x6000, 0));
        }
        let map = MemoryMap {
            descriptors: list.as_ptr(),
            count: list.len() as c_uint,
        };
        if self.set(env::SET_MEMORY_MAPS, &map) {
            self.set(env::SET_SUPPORT_ACHIEVEMENTS, &true);
        } else {
            console.stop_sharing();
        }
    }

    /// Without an answer, the frontend uses everything.
    pub fn wanted(&self) -> Wanted {
        let bits = self.get(env::GET_AUDIO_VIDEO_ENABLE, 0u32).unwrap_or(3);
        Wanted {
            video: bits & 1 != 0,
            audio: bits & 2 != 0,
        }
    }

    pub fn poll(&self) {
        if let Some(poll) = self.poll {
            // SAFETY: See above.
            unsafe { poll() }
        }
    }

    pub fn show(&self, console: &Console) {
        let view = console.view();
        let (data, bytes) = match view.pixels {
            Pixels::Deep(p) => (p.as_ptr().cast::<c_void>(), 4),
            Pixels::Narrow(p) => (p.as_ptr().cast(), 2),
        };
        self.picture(data, (view.width, view.height), WIDTH * bytes);
    }

    /// Null stands for the last picture again.
    pub fn skip_picture(&self, size: (usize, usize)) {
        self.picture(ptr::null(), size, 0);
    }

    fn picture(&self, data: *const c_void, (width, height): (usize, usize), pitch: usize) {
        if let Some(video) = self.video {
            // SAFETY: `data` is null or holds `height` rows that are `pitch` apart.
            unsafe { video(data, width as c_uint, height as c_uint, pitch) }
        }
    }

    pub fn play(&self, sound: &[[i16; 2]]) {
        if let Some(audio) = self.audio
            && !sound.is_empty()
        {
            // SAFETY: The batch holds this many pairs of samples.
            unsafe { audio(sound.as_ptr().cast(), sound.len()) };
        }
    }
}

impl Buttons for Frontend {
    fn pad(&self, port: u32) -> u16 {
        if self.bitmasks {
            self.ask(port, DEVICE_JOYPAD, JOYPAD_MASK) as u16
        } else {
            (0..12).fold(0, |mask, id| {
                mask | u16::from(self.ask(port, DEVICE_JOYPAD, id) != 0) << id
            })
        }
    }

    fn ask(&self, port: u32, class: u32, id: u32) -> i16 {
        // SAFETY: See above.
        self.input
            .map_or(0, |input| unsafe { input(port, class, 0, id) })
    }
}
