//! The part of libretro.h that this core uses. Keep field order and numbers
//! in step with <https://github.com/libretro/libretro-common>.
use std::ffi::{c_char, c_int, c_uint, c_void};

pub const API_VERSION: c_uint = 1;
pub const REGION_NTSC: c_uint = 0;
pub const REGION_PAL: c_uint = 1;

pub const MEMORY_SAVE_RAM: c_uint = 0;
pub const MEMORY_SYSTEM_RAM: c_uint = 2;
pub const MEMDESC_SYSTEM_RAM: u64 = 1 << 2;
pub const MEMDESC_SAVE_RAM: u64 = 1 << 3;

pub const DEVICE_NONE: c_uint = 0;
pub const DEVICE_JOYPAD: c_uint = 1;
pub const DEVICE_MOUSE: c_uint = 2;
pub const DEVICE_LIGHTGUN: c_uint = 4;
/// A kind of a device class, as RETRO_DEVICE_SUBCLASS numbers them.
pub const fn subclass(class: c_uint, kind: c_uint) -> c_uint {
    (kind + 1) << 8 | class
}
pub const JOYPAD_MASK: c_uint = 256;

pub const PIXEL_XRGB8888: c_uint = 1;
pub const PIXEL_RGB565: c_uint = 2;

pub const LOG_INFO: c_int = 1;
pub const LOG_ERROR: c_int = 3;

pub const OPTION_VALUES: usize = 128;

/// Commands of the environment callback.
pub mod env {
    use std::ffi::c_uint;
    const EXPERIMENTAL: c_uint = 0x10000;
    pub const SET_MESSAGE: c_uint = 6;
    pub const GET_SYSTEM_DIRECTORY: c_uint = 9;
    pub const SET_PIXEL_FORMAT: c_uint = 10;
    pub const SET_INPUT_DESCRIPTORS: c_uint = 11;
    pub const SET_DISK_CONTROL_INTERFACE: c_uint = 13;
    pub const GET_VARIABLE: c_uint = 15;
    pub const SET_VARIABLES: c_uint = 16;
    pub const GET_VARIABLE_UPDATE: c_uint = 17;
    pub const GET_LOG_INTERFACE: c_uint = 27;
    pub const GET_SAVE_DIRECTORY: c_uint = 31;
    pub const SET_CONTROLLER_INFO: c_uint = 35;
    pub const SET_MEMORY_MAPS: c_uint = 36 | EXPERIMENTAL;
    pub const SET_GEOMETRY: c_uint = 37;
    pub const SET_SUPPORT_ACHIEVEMENTS: c_uint = 42 | EXPERIMENTAL;
    pub const GET_AUDIO_VIDEO_ENABLE: c_uint = 47 | EXPERIMENTAL;
    pub const GET_INPUT_BITMASKS: c_uint = 51 | EXPERIMENTAL;
    pub const GET_CORE_OPTIONS_VERSION: c_uint = 52;
    pub const SET_CORE_OPTIONS: c_uint = 53;
    pub const SET_CORE_OPTIONS_V2: c_uint = 67;
}

pub type Environment = unsafe extern "C" fn(c_uint, *mut c_void) -> bool;
pub type VideoRefresh = unsafe extern "C" fn(*const c_void, c_uint, c_uint, usize);
pub type AudioSample = unsafe extern "C" fn(i16, i16);
pub type AudioBatch = unsafe extern "C" fn(*const i16, usize) -> usize;
pub type InputPoll = unsafe extern "C" fn();
pub type InputState = unsafe extern "C" fn(c_uint, c_uint, c_uint, c_uint) -> i16;
pub type LogPrintf = unsafe extern "C" fn(c_int, *const c_char, ...);

#[repr(C)]
pub struct SystemInfo {
    pub library_name: *const c_char,
    pub library_version: *const c_char,
    pub valid_extensions: *const c_char,
    pub need_fullpath: bool,
    pub block_extract: bool,
}

#[repr(C)]
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Geometry {
    pub base_width: c_uint,
    pub base_height: c_uint,
    pub max_width: c_uint,
    pub max_height: c_uint,
    pub aspect_ratio: f32,
}

#[repr(C)]
pub struct Timing {
    pub fps: f64,
    pub sample_rate: f64,
}

#[repr(C)]
pub struct AvInfo {
    pub geometry: Geometry,
    pub timing: Timing,
}

#[repr(C)]
pub struct GameInfo {
    pub path: *const c_char,
    pub data: *const c_void,
    pub size: usize,
    pub meta: *const c_char,
}

#[repr(C)]
pub struct Variable {
    pub key: *const c_char,
    pub value: *const c_char,
}

#[repr(C)]
#[derive(Clone, Copy)]
pub struct OptionValue {
    pub value: *const c_char,
    pub label: *const c_char,
}

#[repr(C)]
pub struct OptionV1 {
    pub key: *const c_char,
    pub desc: *const c_char,
    pub info: *const c_char,
    pub values: [OptionValue; OPTION_VALUES],
    pub default: *const c_char,
}

#[repr(C)]
pub struct OptionV2 {
    pub key: *const c_char,
    pub desc: *const c_char,
    pub desc_categorized: *const c_char,
    pub info: *const c_char,
    pub info_categorized: *const c_char,
    pub category: *const c_char,
    pub values: [OptionValue; OPTION_VALUES],
    pub default: *const c_char,
}

#[repr(C)]
pub struct OptionCategory {
    pub key: *const c_char,
    pub desc: *const c_char,
    pub info: *const c_char,
}

#[repr(C)]
pub struct OptionsV2 {
    pub categories: *const OptionCategory,
    pub definitions: *const OptionV2,
}

#[repr(C)]
pub struct InputDescriptor {
    pub port: c_uint,
    pub device: c_uint,
    pub index: c_uint,
    pub id: c_uint,
    pub description: *const c_char,
}

#[repr(C)]
pub struct ControllerDescription {
    pub desc: *const c_char,
    pub id: c_uint,
}

#[repr(C)]
pub struct ControllerInfo {
    pub types: *const ControllerDescription,
    pub count: c_uint,
}

#[repr(C)]
pub struct MemoryDescriptor {
    pub flags: u64,
    pub ptr: *mut c_void,
    pub offset: usize,
    pub start: usize,
    pub select: usize,
    pub disconnect: usize,
    pub len: usize,
    pub addrspace: *const c_char,
}

#[repr(C)]
pub struct MemoryMap {
    pub descriptors: *const MemoryDescriptor,
    pub count: c_uint,
}

#[repr(C)]
pub struct Message {
    pub text: *const c_char,
    pub frames: c_uint,
}

#[repr(C)]
pub struct LogCallback {
    pub log: Option<LogPrintf>,
}

#[repr(C)]
pub struct DiskControl {
    pub set_eject_state: unsafe extern "C" fn(bool) -> bool,
    pub get_eject_state: unsafe extern "C" fn() -> bool,
    pub get_image_index: unsafe extern "C" fn() -> c_uint,
    pub set_image_index: unsafe extern "C" fn(c_uint) -> bool,
    pub get_num_images: unsafe extern "C" fn() -> c_uint,
    pub replace_image_index: unsafe extern "C" fn(c_uint, *const GameInfo) -> bool,
    pub add_image_index: unsafe extern "C" fn() -> bool,
}
