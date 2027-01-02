//! One loaded game. Everything here is safe Rust and knows nothing of C.
use crate::{
    audio::Filter,
    cheats::{self, Cheat},
    controllers::{Buttons, Choice, Controllers, Held, button},
    options::{Palette, Settings},
    video::{self, HEIGHT, Screen, WIDTH},
};
use lemurs_nes_accelerator::{Device, Machine, Options, Output, Region, Startup, VideoChip};
use std::{cell::Cell, collections::BTreeMap};

/// Which outputs the frontend will look at.
#[derive(Clone, Copy, Debug)]
pub struct Wanted {
    pub video: bool,
    pub audio: bool,
}

/// RAM that the frontend may read and write between frames through a pointer.
///
/// The frontend asks for the pointer once and then uses it at any time. Giving
/// out the machine's own memory would alias it, so this is a copy. It costs
/// nothing until somebody asks.
#[derive(Default)]
struct Shared {
    bytes: Vec<Cell<u8>>,
    /// What the machine held when the frontend last got control.
    seen: Vec<u8>,
}

impl Shared {
    fn expose(&mut self, memory: &[u8]) -> *mut u8 {
        if memory.is_empty() {
            return std::ptr::null_mut();
        }
        if self.bytes.is_empty() {
            self.bytes = memory.iter().copied().map(Cell::new).collect();
            self.seen = memory.to_vec();
        }
        // Writing through a pointer to a Cell is allowed while Rust keeps the Vec.
        self.bytes.as_ptr().cast::<u8>().cast_mut()
    }

    /// Give the machine what the frontend wrote.
    fn take_edits(&self, memory: &mut [u8]) {
        if !self.bytes.is_empty()
            && self
                .bytes
                .iter()
                .zip(&self.seen)
                .any(|(a, b)| a.get() != *b)
        {
            for (to, from) in memory.iter_mut().zip(&self.bytes) {
                *to = from.get();
            }
        }
    }

    fn publish(&mut self, memory: &[u8]) {
        if !self.bytes.is_empty() && self.seen != memory {
            self.seen.copy_from_slice(memory);
            for (to, from) in self.bytes.iter().zip(memory) {
                to.set(*from);
            }
        }
    }
}

enum Picture {
    Deep(Screen<u32>),
    Narrow(Screen<u16>),
}

/// The visible part of a picture.
pub struct View<'a> {
    pub pixels: Pixels<'a>,
    pub width: usize,
    pub height: usize,
}

/// Rows are `WIDTH` pixels apart. The first one shown comes first.
pub enum Pixels<'a> {
    Deep(&'a [u32]),
    Narrow(&'a [u16]),
}

/// A `.fds` file is a whole number of disk sides, with or without a header.
pub fn is_disk(image: &[u8]) -> bool {
    image.starts_with(b"FDS\x1a")
        || (!image.is_empty()
            && image.len().is_multiple_of(65_500)
            && !image.starts_with(b"NES\x1a"))
}

pub struct Console {
    machine: Machine,
    /// The disk as the drive reads it before the game runs.
    disk: Option<Vec<u8>>,
    /// A coin-operated Vs. System.
    arcade: bool,
    controllers: Controllers,
    /// The devices that the header names.
    named: Option<[Device; 4]>,
    choices: [Choice; 2],
    sockets: [Device; 4],
    settings: Settings,
    custom_palette: Option<Vec<u8>>,
    picture: Picture,
    filter: Filter,
    sound: Vec<[i16; 2]>,
    cheats: BTreeMap<u32, Vec<Cheat>>,
    /// Places in the program that cheats changed, with the original bytes.
    patched: Vec<(usize, u8)>,
    state_size: Option<usize>,
    work: Shared,
    save: Shared,
}

impl Console {
    /// Start a cartridge, or a disk if the frontend found the 8 KiB BIOS.
    pub fn load(
        image: &[u8],
        bios: Option<&[u8]>,
        settings: Settings,
        custom_palette: Option<Vec<u8>>,
    ) -> Result<Self, String> {
        let options = Options {
            event_driven: settings.event_driven,
            audio: true,
            region: settings.region,
            ram: Some(0),
            ..Options::default()
        };
        let disk = is_disk(image);
        let machine = if disk {
            let bios = bios.ok_or("a disk needs disksys.rom in the system directory")?;
            Machine::load_disk(bios, image, &options)?
        } else {
            let startup = Some(Startup::suggested(image, &options)?);
            Machine::load_with(image, &Options { startup, ..options })?
        };
        let chip = machine.video_chip();
        let colors = video::palette(chip, settings.palette, custom_palette.as_deref());
        let mut console = Self {
            disk: disk.then(|| machine.disk_image()).transpose()?,
            machine,
            arcade: !disk && image.get(7).is_some_and(|flags| flags & 3 == 1),
            controllers: Controllers::default(),
            named: if disk { None } else { Device::suggested(image) },
            choices: [Choice::Automatic; 2],
            sockets: Controllers::standard(),
            picture: if settings.deep_color {
                Picture::Deep(Screen::new(&colors))
            } else {
                Picture::Narrow(Screen::new(&colors))
            },
            settings,
            custom_palette,
            filter: Filter::default(),
            sound: Vec::with_capacity(1024),
            cheats: BTreeMap::new(),
            patched: vec![],
            state_size: None,
            work: Shared::default(),
            save: Shared::default(),
        };
        console.plug()?;
        Ok(console)
    }

    /// Two standard pads need no device model and take the faster way.
    fn plug(&mut self) -> Result<(), String> {
        let sockets = Controllers::plan(self.choices, self.named, self.settings.four_players);
        if sockets != self.sockets {
            self.machine.connect(sockets)?;
            self.sockets = sockets;
        }
        self.controllers.plug(sockets);
        Ok(())
    }

    pub fn choose(&mut self, choices: [Choice; 2]) -> Result<(), String> {
        if choices == self.choices {
            return Ok(());
        }
        self.choices = choices;
        self.plug()
    }

    pub fn region(&self) -> Region {
        self.machine.region()
    }

    pub fn disk_sides(&self) -> usize {
        self.machine.disk_sides()
    }

    /// Put in a side, counted from 1, or eject with 0.
    pub fn insert_side(&mut self, side: usize) -> Result<(), String> {
        self.machine.insert_side(side)
    }

    /// The disk, if the game wrote to it.
    pub fn changed_disk(&self) -> Result<Option<Vec<u8>>, String> {
        match &self.disk {
            Some(loaded) => {
                let now = self.machine.disk_image()?;
                Ok((now != *loaded).then_some(now))
            }
            None => Ok(None),
        }
    }

    /// Take new settings. The engine and the color depth stay as they were loaded.
    pub fn configure(&mut self, new: Settings) -> Result<(), String> {
        let old = self.settings;
        self.settings = Settings {
            deep_color: old.deep_color,
            event_driven: old.event_driven,
            region: old.region,
            ..new
        };
        if old.palette != new.palette {
            let colors = video::palette(
                self.machine.video_chip(),
                new.palette,
                self.custom_palette.as_deref(),
            );
            match &mut self.picture {
                Picture::Deep(screen) => *screen = Screen::new(&colors),
                Picture::Narrow(screen) => *screen = Screen::new(&colors),
            }
        }
        if old.filter != new.filter {
            self.filter = Filter::default();
        }
        if old.four_players != new.four_players {
            self.plug()?;
        }
        Ok(())
    }

    pub fn settings(&self) -> &Settings {
        &self.settings
    }

    pub fn missing_palette(&self) -> bool {
        let found = self.custom_palette.as_ref().map(Vec::len);
        self.settings.palette == Palette::Custom
            && self.machine.video_chip() == VideoChip::Composite
            && !matches!(found, Some(192 | 1536))
    }

    pub fn size(&self) -> (usize, usize) {
        let Settings { crop_x, crop_y, .. } = self.settings;
        (WIDTH - 2 * crop_x, HEIGHT - 2 * crop_y)
    }

    /// Play one frame.
    pub fn run(&mut self, buttons: &impl Buttons, wanted: Wanted) -> Result<(), String> {
        self.take_edits();
        for cheat in self.cheats.values().flatten() {
            cheat.apply(self.machine.ram_mut());
        }
        if self.arcade {
            let coin = |port| buttons.pad(port) >> button::L & 1 != 0;
            let service = buttons.pad(0) >> button::R & 1 != 0;
            self.machine.set_panel([coin(0), coin(1)], service);
        }
        let held = self.controllers.read(&self.settings, buttons);
        let output = if wanted.video {
            Output::Full
        } else {
            Output::State
        };
        self.sound.clear();
        let frame = match &held {
            Held::Pads(pads) => self.machine.advance(*pads, output)?,
            Held::Devices(inputs) => self.machine.play(inputs, output)?,
        };
        if wanted.video {
            match &mut self.picture {
                Picture::Deep(screen) => screen.show(frame.colors, frame.emphasis, frame.tint),
                Picture::Narrow(screen) => screen.show(frame.colors, frame.emphasis, frame.tint),
            }
        }
        if wanted.audio {
            if self.settings.filter {
                self.filter.run(frame.audio, &mut self.sound);
            } else {
                self.sound.extend(frame.audio.iter().map(|&s| [s; 2]));
            }
        }
        self.publish();
        Ok(())
    }

    /// The last picture, without the cropped edges.
    pub fn view(&self) -> View<'_> {
        let first = self.settings.crop_y * WIDTH + self.settings.crop_x;
        let (width, height) = self.size();
        View {
            pixels: match &self.picture {
                Picture::Deep(screen) => Pixels::Deep(&screen.pixels()[first..]),
                Picture::Narrow(screen) => Pixels::Narrow(&screen.pixels()[first..]),
            },
            width,
            height,
        }
    }

    pub fn sound(&self) -> &[[i16; 2]] {
        &self.sound
    }

    pub fn reset(&mut self) {
        self.take_edits();
        self.machine.soft_reset();
        self.publish();
    }

    pub fn set_cheat(&mut self, index: u32, code: Option<&str>) -> Result<(), String> {
        self.cheats.remove(&index);
        self.patch_program();
        if let Some(code) = code {
            let parsed = cheats::parse(code).ok_or_else(|| {
                format!("cheat {code:?} is no Game Genie code, AAAA:VV or AAAA?CC:VV")
            })?;
            self.cheats.insert(index, parsed);
        }
        self.patch_program();
        Ok(())
    }

    pub fn clear_cheats(&mut self) {
        self.cheats.clear();
        self.patch_program();
    }

    /// Take all patches out and put those of the current cheats in.
    fn patch_program(&mut self) {
        let mut cheats = self.cheats.values().flatten().peekable();
        if self.patched.is_empty() && cheats.peek().is_none() {
            return;
        }
        let program = self.machine.program_mut();
        // The last patch of a place goes first, so that the original byte wins.
        for (at, byte) in self.patched.drain(..).rev() {
            program[at] = byte;
        }
        for cheat in cheats {
            self.patched.extend(cheat.patch(program));
        }
    }

    /// Bytes for one state. Libretro wants a size that never grows during a game.
    pub fn state_size(&mut self) -> usize {
        if self.state_size.is_none() {
            self.state_size = Some(self.save_state().len());
        }
        self.state_size.unwrap_or(0)
    }

    /// The machine and what the controllers and the filter remember between pictures.
    pub fn save_state(&mut self) -> Vec<u8> {
        self.take_edits();
        let mut state = self.controllers.save().to_vec();
        state.extend(self.filter.save());
        state.extend(self.machine.save_state());
        state
    }

    pub fn load_state(&mut self, state: &[u8]) -> Result<(), String> {
        let short = "the state is too short";
        let (controllers, rest) = state.split_first_chunk().ok_or(short)?;
        let (filter, machine) = rest.split_first_chunk().ok_or(short)?;
        self.machine.load_state(machine)?;
        self.controllers.load(controllers);
        self.filter.load(filter);
        self.publish();
        Ok(())
    }

    /// 2 KiB of work RAM for the frontend, at an address that never changes.
    pub fn work_ram(&mut self) -> (*mut u8, usize) {
        (self.work.expose(self.machine.ram()), 2048)
    }

    /// The RAM that a battery keeps, if the cartridge has one.
    pub fn save_ram(&mut self) -> (*mut u8, usize) {
        let memory = self.machine.save_ram();
        (self.save.expose(memory), memory.len())
    }

    /// Forget the copies of RAM. Pointers to them end here.
    pub fn stop_sharing(&mut self) {
        (self.work, self.save) = Default::default();
    }

    fn take_edits(&mut self) {
        self.work.take_edits(self.machine.ram_mut());
        self.save.take_edits(self.machine.save_ram_mut());
    }

    fn publish(&mut self) {
        self.work.publish(self.machine.ram());
        self.save.publish(self.machine.save_ram());
    }
}
