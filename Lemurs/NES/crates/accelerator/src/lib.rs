//! Opt-in Lean-derived NES accelerator. Every step produces one
//! picture and returns at the same instruction boundary as Console.runFrame.
//! CPU-visible bus behavior, rendering and timing are in scope. Audio is opt-in.
//! [`boards`] lists the cartridges. Any other file is an error that says what the
//! header asks for. Interactive mid-cycle inspection requires the reference.
#![forbid(unsafe_code)]
mod apu;
mod board;
mod bus;
mod console;
mod cpu;
mod ports;
mod ppu;
mod region;
mod startup;
mod state;
mod um6578;
mod video_chip;
pub mod watch;

use board::Board;
pub use board::{BoardInfo, Mmc3Chip, boards};
use bus::{Cycles, Deferred, Devices};
pub use console::ConsoleKind;
use cpu::{Bus, Cpu};
use ports::Ports;
pub use ports::{Device, Input};
pub use ppu::Changes;
pub use region::Region;
pub use startup::{Phase, Startup};
use std::hash::{Hash, Hasher};
pub use video_chip::VideoChip;

/// Pixels in a whole picture of 256 pixels × 240 pixels.
pub const AREA: usize = 256 * 240;

/// View of one instruction boundary. Pixel planes are in native row-major order
/// and hold the rows that [`Output`] asked for.
pub struct Frame<'a> {
    /// CPU cycles since power-on.
    pub cycles: u64,
    /// The beam, from scanline 0 to 261.
    pub scanline: u16,
    /// The beam, from dot 0 to 340.
    pub dot: u16,
    /// The address of the next instruction.
    pub pc: u16,
    /// A, X, Y, the stack pointer and the status.
    pub registers: [u8; 5],
    /// The console's RAM.
    pub ram: &'a [u8; 2048],
    /// A 6-bit color code for each pixel. See [`VideoChip::rgb`].
    pub colors: &'a [u8],
    /// Mono 48kHz PCM for this frame. Empty unless enabled at boot.
    pub audio: &'a [i16],
    /// The three emphasis bits for each pixel.
    pub emphasis: &'a [u8],
    /// The emphasis of every pixel, if the engine knows that they share one.
    pub tint: Option<u8>,
    /// What is new in both planes. Empty unless `Output::Changes` asked for it.
    pub changes: Changes<'a>,
}

/// Choose which scanlines to keep. State-only frames never write a video plane.
#[derive(Clone, Copy, Debug)]
pub enum Output {
    /// The whole picture.
    Full,
    /// The same, and which pixels differ from the last picture. Comparing them
    /// pays for a reader that converts the planes.
    Changes,
    /// No pixels.
    State,
    /// Zero-based scanlines.
    Rows {
        /// The first one to keep.
        first: u16,
        /// One past the last, at most 240.
        end: u16,
    },
}

impl Output {
    fn rows(self) -> Result<std::ops::Range<usize>, String> {
        match self {
            Self::Full | Self::Changes => Ok(0..240),
            Self::State => Ok(0..0),
            Self::Rows { first, end } if first < end && end <= 240 => Ok(first.into()..end.into()),
            Self::Rows { .. } => Err("expected 0 <= first < end <= 240".into()),
        }
    }
}

/// What a header does not say, or says wrongly.
#[derive(Clone, Copy, Debug)]
pub struct Options {
    /// Use the event-driven engine. It gives the same pictures in less time.
    pub event_driven: bool,
    /// Produce 48kHz PCM.
    pub audio: bool,
    pub pad2_connected: bool,
    /// Name an MMC3 die. A header can express only two of the four.
    pub chip: Option<Mmc3Chip>,
    /// Replace the region in the header.
    pub region: Option<Region>,
    /// Replace the usual startup of the board or the region.
    pub startup: Option<Startup>,
    /// Replace the phase in which FCEUX starts.
    pub phase: Option<Phase>,
    /// Fill work RAM with one byte instead of the pattern that FCEUX uses. Real chips
    /// power on with anything.
    pub ram: Option<u8>,
}

impl Options {
    /// What a player wants for an image without a movie. The program gets the console
    /// that it was written for, and work RAM full of zeros. Real RAM powers on with
    /// anything, but most emulators start with zeros, and some programs were never
    /// tried with anything else. A movie needs the default instead.
    pub fn suggested(image: &[u8]) -> Result<Self, String> {
        let options = Self {
            ram: Some(0),
            ..Self::default()
        };
        let startup = Startup::suggested(image, &options)?;
        Ok(Self {
            startup: Some(startup),
            ..options
        })
    }
}

impl Default for Options {
    fn default() -> Self {
        Self {
            event_driven: false,
            audio: false,
            pad2_connected: true,
            chip: None,
            region: None,
            startup: None,
            phase: None,
            ram: None,
        }
    }
}

/// Clone at a completed instruction boundary to branch an input search.
/// The fork owns all CPU, bus, video, clock and controller state.
///
/// Equality compares the whole machine, including cartridge contents,
/// pending transfers and retained output. A search must also compare its
/// own rule and score history.
#[derive(Clone, PartialEq, Eq)]
pub struct Machine {
    cpu: Cpu,
    bus: Devices,
    /// What stopped the CPU for good. Only a reset starts it again.
    stuck: Option<String>,
    /// Tells a state of this game from others.
    game: u64,
}

// Pick candidate buckets without hashing the cartridge or video planes.
// Hash matches can hide different latches, interrupts or even different games.
// Always compare the complete machines before sharing their continuations.
impl Hash for Machine {
    fn hash<H: Hasher>(&self, state: &mut H) {
        self.cpu.hash(state);
        self.bus.cycles.hash(state);
        self.bus.pads.hash(state);
        self.ram().hash(state);
    }
}

impl Machine {
    /// A cold boot with FCEUX startup alignment of an iNES or NES 2.0 image. An NES
    /// 2.0 header names the region. An old one means NTSC. Take the chips as the
    /// header names them and skip what follows the patterns.
    pub fn load(rom: &[u8]) -> Result<Self, String> {
        Self::load_with(rom, &Options::default())
    }

    pub fn region(&self) -> Region {
        self.bus.ppu.board.region()
    }

    pub fn startup(&self) -> Startup {
        self.bus.ppu.board.startup()
    }

    /// Enable the same 48kHz unfiltered DAC output as Lean's BenchAudio.
    /// The audio clock follows every CPU cycle including DMA and skipped waits.
    pub fn load_with_audio(rom: &[u8], event_driven: bool) -> Result<Self, String> {
        let options = Options {
            event_driven,
            audio: true,
            ..Options::default()
        };
        Self::load_with(rom, &options)
    }

    /// Choose an MMC3 die for a board whose physical revision is known.
    /// The header still determines bank sizes, RAM and mirroring.
    pub fn load_mmc3(rom: &[u8], chip: Mmc3Chip, event_driven: bool) -> Result<Self, String> {
        let options = Options {
            event_driven,
            chip: Some(chip),
            ..Options::default()
        };
        Self::load_with(rom, &options)
    }

    /// Start a Famicom Disk System with the first side of a `.fds` file in the
    /// drive. The caller supplies the 8 KiB BIOS. This crate contains none.
    pub fn load_disk(bios: &[u8], image: &[u8], options: &Options) -> Result<Self, String> {
        let board = Board::parse_disk(bios, image, options)?;
        Self::start(Devices::with_board(board, options.phase)?, options)
    }

    /// Put another side in the drive, counted from 1 in the order of the file. Zero
    /// ejects the disk. A program notices a swap only if the drive was empty for a
    /// few pictures. Without a drive or that side this is an error.
    pub fn insert_side(&mut self, side: usize) -> Result<(), String> {
        self.bus.insert_side(side)
    }

    /// Move a key of a PC keyboard that is plugged into the cartridge, as on mapper 329.
    /// `code` is the scan code that an IBM PC/XT keyboard sends, such as $1E for A, with
    /// bit 7 set once you let go. The program has to take each code before the next one.
    /// Without such a socket this is an error.
    pub fn type_key(&mut self, code: u8) -> Result<(), String> {
        self.bus.type_key(code)
    }

    /// The number of disk sides, or zero without a disk drive.
    pub fn disk_sides(&self) -> usize {
        self.bus.ppu.board.disk_sides()
    }

    /// The disk with everything that the program wrote, as a `.fds` file. A side ends
    /// at the first bytes that the drive could not read as a block.
    pub fn disk_image(&self) -> Result<Vec<u8>, String> {
        self.bus.ppu.board.disk_image()
    }

    /// The console that the image asks for.
    pub fn console(&self) -> ConsoleKind {
        self.bus.ppu.board.console
    }

    /// The picture processor, which decides what a color code looks like.
    pub fn video_chip(&self) -> VideoChip {
        self.bus.ppu.board.video
    }

    /// Choose the picture processor before the first picture. An old image of a
    /// Vs. System cannot name it.
    pub fn set_video_chip(&mut self, chip: VideoChip) {
        self.bus.ppu.board.video = chip;
    }

    /// Set the DIP switches of a Vs. System. Bit 0 is switch 1.
    pub fn set_switches(&mut self, switches: u8) {
        self.bus.set_switches(switches.into());
    }

    /// Work both coin slots and the service button of a Vs. System. A coin holds
    /// its line for 40ms to 70ms, which is from 3 to 4 pictures.
    pub fn set_panel(&mut self, coins: [bool; 2], service: bool) {
        let [one, two] = coins.map(u8::from);
        self.bus.panel = one << 5 | two << 6 | u8::from(service) << 2;
    }

    /// Cold-start an image with any combination of choices.
    pub fn load_with(rom: &[u8], options: &Options) -> Result<Self, String> {
        Self::start(Devices::load(rom, options)?, options)
    }

    fn start(mut bus: Devices, options: &Options) -> Result<Self, String> {
        if let Some(chip) = options.chip {
            bus.ppu.board.set_chip(chip)?;
        }
        if let Some(byte) = options.ram {
            bus.ram_mut().fill(byte);
        }
        if options.audio {
            bus.apu.enable_audio();
            bus.ppu.board.enable_audio();
        }
        let mut cpu = Cpu {
            pc: 0,
            a: 0,
            x: 0,
            y: 0,
            sp: 0,
            p: 0x24,
        };
        bus.begin(true);
        cpu.reset(&mut Cycles::<false>(&mut bus));
        bus.end(cpu.p, cpu.p)?;
        bus.event_driven = options.event_driven;
        bus.pad2_connected = options.pad2_connected;
        let game = bus.ppu.board.identity();
        Ok(Self {
            cpu,
            bus,
            game,
            stuck: None,
        })
    }

    /// Opt in to the experimental frame-boundary engine. Boot uses the
    /// same scalar reset as load. Register accesses force video to catch up.
    pub fn load_event_driven(rom: &[u8]) -> Result<Self, String> {
        Self::load_with_ports(rom, true, true)
    }

    /// Cold-start a movie with a standard pad on port 1 and an optional second pad.
    pub fn load_with_ports(
        rom: &[u8],
        event_driven: bool,
        pad2_connected: bool,
    ) -> Result<Self, String> {
        let options = Options {
            event_driven,
            pad2_connected,
            ..Options::default()
        };
        Self::load_with(rom, &options)
    }

    /// Plug in one device for each socket, right after loading. `run_frame` and
    /// `advance` then reach the standard pads and `play` reaches every device.
    pub fn connect(&mut self, devices: [Device; 4]) -> Result<(), String> {
        let ports = Ports::connect(devices, self.bus.ppu.cycles)?;
        self.bus.ports = Some(Box::new(ports));
        Ok(())
    }

    /// Advance by one picture with one input for each socket. An input that does
    /// not fit its device is an error and changes nothing.
    pub fn play(&mut self, inputs: &[Input; 4], output: Output) -> Result<Frame<'_>, String> {
        output.rows()?;
        let now = self.bus.cycles;
        let ports = self.bus.ports.as_mut().ok_or("connect the devices first")?;
        ports.press(inputs, now)?;
        self.draw([0; 2], output)
    }

    /// The memory of the Turbo File or the Battle Box in a socket.
    pub fn storage(&self, socket: usize) -> Option<&[u8]> {
        self.bus.ports.as_ref()?.storage(socket)
    }

    /// The same memory, to load a saved copy before the program starts.
    pub fn storage_mut(&mut self, socket: usize) -> Option<&mut [u8]> {
        self.bus.ports.as_mut()?.storage_mut(socket)
    }

    fn watches_beam(&self) -> bool {
        self.bus
            .ports
            .as_ref()
            .is_some_and(|ports| ports.watch_beam())
    }

    /// Press reset between frames. A Famicom's video chip keeps running, and the button
    /// comes up at the top of the next picture. Preserve memory, CPU registers and the
    /// clocks, then perform the seven real reset reads using the current PC and stack
    /// pointer. A reset never selects a new boot profile.
    pub fn soft_reset(&mut self) {
        self.stuck = None;
        // It draws the first dots of a picture before anyone has chosen the rows.
        self.bus.soft_reset();
        self.bus.begin(true);
        self.cpu.reset(&mut Cycles::<true>(&mut self.bus));
        self.bus.sense();
        self.bus.ppu.end_head();
        // A reset never starts a transfer, so it cannot report a DMA fault.
        let _ = self.bus.end(self.cpu.p, self.cpu.p);
    }

    /// Read through the current CPU mapping, including disabled RAM and open bus.
    pub fn peek_cartridge(&self, address: u16) -> Option<u8> {
        (address >= 0x4020).then(|| self.bus.peek_cartridge(address))
    }

    /// CPU work RAM at the current instruction boundary.
    pub fn ram(&self) -> &[u8; 2048] {
        self.bus.ram()
    }

    /// The same RAM, to change it between two pictures.
    pub fn ram_mut(&mut self) -> &mut [u8; 2048] {
        self.bus.ram_mut()
    }

    /// Color and emphasis bytes of the most recent rendered span, if any.
    /// State-only steps leave these buffers unchanged. Read them immediately
    /// after a video step or from a checkpoint taken at that boundary.
    /// With a light gun every step draws all rows, and this returns them.
    pub fn last_video(&self) -> Option<(&[u8], &[u8])> {
        self.bus.ppu.planes()
    }

    /// The physical cartridge RAM, distinct from the CPU's 2 KiB
    /// of internal RAM. An empty slice means the board has no such chip.
    pub fn cartridge_ram(&self) -> &[u8] {
        self.bus.ppu.board.ram()
    }

    /// The same chip, to change it between two pictures.
    pub fn cartridge_ram_mut(&mut self) -> &mut [u8] {
        self.bus.ppu.board.ram_mut()
    }

    /// What a battery in the cartridge keeps, or an empty slice if the header names no
    /// battery. Store it after a session. A cartridge with two RAM chips returns both,
    /// because the header does not say which one the battery feeds.
    pub fn save_ram(&self) -> &[u8] {
        if self.has_battery() {
            self.cartridge_ram()
        } else {
            &[]
        }
    }

    /// The same bytes, to load a stored copy right after the image. Kid Dracula from
    /// the Castlevania Anniversary Collection stays blank on a battery full of zeros.
    pub fn save_ram_mut(&mut self) -> &mut [u8] {
        if self.has_battery() {
            self.cartridge_ram_mut()
        } else {
            &mut []
        }
    }

    /// The program ROM in the order of the image, to patch it between two pictures as a
    /// cheat cartridge does. States do not include these changes.
    pub fn program_mut(&mut self) -> &mut [u8] {
        self.bus.ppu.board.program_mut()
    }

    /// Whether the header names a battery.
    pub fn has_battery(&self) -> bool {
        self.bus.ppu.board.has_battery()
    }

    /// Advance until a new picture has completed. Always include DMA and lag.
    pub fn run_frame(&mut self, pads: [u8; 2]) -> Result<Frame<'_>, String> {
        self.advance(pads, Output::Full)
    }

    /// The same with a choice of pixels. Bits 0 to 7 of a pad are A, B, Select,
    /// Start, Up, Down, Left and Right. A CPU that jams is an error.
    pub fn advance(&mut self, pads: [u8; 2], output: Output) -> Result<Frame<'_>, String> {
        if !self.bus.pad2_connected && pads[1] != 0 {
            return Err("controller 2 is disconnected".into());
        }
        if self.bus.ports.is_some() {
            let [one, two] = pads.map(|held| match held {
                0 => Input::Idle,
                _ => Input::Buttons(held.into()),
            });
            return self.play(&[one, two, Input::Idle, Input::Idle], output);
        }
        self.draw(pads, output)
    }

    fn draw(&mut self, pads: [u8; 2], output: Output) -> Result<Frame<'_>, String> {
        if self.watches_beam() {
            return self.draw_all(output);
        }
        match output {
            Output::Full => self.bus.ppu.prepare_video(),
            Output::Changes => self.bus.ppu.prepare_changes(),
            Output::State => return self.execute::<false>(pads),
            Output::Rows { first, end } if first < end && end <= 240 => {
                self.bus.ppu.prepare_rows(first, end)
            }
            Output::Rows { .. } => return Err("expected 0 <= first < end <= 240".into()),
        }
        self.execute::<true>(pads)
    }

    /// A light gun needs every pixel. The caller still gets the rows it asked for.
    fn draw_all(&mut self, output: Output) -> Result<Frame<'_>, String> {
        let rows = output.rows()?;
        match output {
            Output::Changes => self.bus.ppu.prepare_changes(),
            _ => self.bus.ppu.prepare_video(),
        }
        let mut frame = self.execute::<true>([0; 2])?;
        let bytes = 256 * rows.start..256 * rows.end;
        frame.colors = &frame.colors[bytes.clone()];
        frame.emphasis = &frame.emphasis[bytes];
        Ok(frame)
    }

    /// The next picture of a console whose CPU has jammed. Every other chip goes on,
    /// while the CPU reads $FFFF until a reset. The first call completes the picture
    /// that the jam interrupted. Its sound starts at the jam.
    pub fn run_jammed(&mut self) -> Result<Frame<'_>, String> {
        if !(self.stuck.as_ref()).is_some_and(|error| error.starts_with(cpu::JAM)) {
            return Err("the CPU has not jammed".into());
        }
        let bus = &mut self.bus;
        // Keep the lines that the program drew before it jammed.
        if bus.ppu.scanline >= 240 || bus.ppu.planes().is_none() {
            bus.ppu.prepare_video();
        }
        bus.apu.begin_frame();
        let done = bus.completed() + 1;
        while bus.completed() != done {
            bus.begin(false);
            Cycles::<true>(bus).read(0xffff);
        }
        bus.sense();
        self.frame::<true>()
    }

    fn execute<const VIDEO: bool>(&mut self, pads: [u8; 2]) -> Result<Frame<'_>, String> {
        if let Some(error) = &self.stuck {
            return Err(error.clone());
        }
        let Self {
            cpu, bus, stuck, ..
        } = self;
        bus.apu.begin_frame();
        bus.hold(pads);
        let done = bus.completed() + 1;
        // Nothing may fall behind on a board in lockstep, so debts only cost time.
        let result = if bus.ppu.board.console == ConsoleKind::Um6578 {
            bus.run_um6578::<VIDEO>(cpu, done)
        } else if bus.event_driven && !bus.ppu.board.lockstep() {
            Self::run_event_driven::<VIDEO>(cpu, bus, done)
        } else {
            Self::run_scalar::<VIDEO>(cpu, bus, done)
        };
        bus.flush::<VIDEO>();
        bus.sense();
        if let Err(error) = result {
            *stuck = Some(error.clone());
            return Err(error);
        }
        self.frame::<VIDEO>()
    }

    /// What the chips hold at the end of a picture.
    fn frame<const VIDEO: bool>(&mut self) -> Result<Frame<'_>, String> {
        let Self { cpu, bus, .. } = self;
        let (scanline, dot) = bus.ppu.beam();
        let (colors, emphasis) = if VIDEO {
            bus.ppu.draw_border();
            bus.ppu.planes().ok_or("missing video planes")?
        } else {
            (&[][..], &[][..])
        };
        let tint = bus.ppu.tint();
        let changes = if VIDEO {
            bus.ppu.changes()
        } else {
            Changes::default()
        };
        Ok(Frame {
            cycles: bus.cycles,
            scanline,
            dot,
            pc: cpu.pc,
            registers: [cpu.a, cpu.x, cpu.y, cpu.sp, cpu.p],
            ram: bus.ram(),
            audio: bus.apu.samples(),
            colors,
            emphasis,
            tint,
            changes,
        })
    }

    /// Advance every device on every CPU cycle.
    fn run_scalar<const VIDEO: bool>(
        cpu: &mut Cpu,
        bus: &mut Devices,
        done: u64,
    ) -> Result<(), String> {
        while bus.completed() != done {
            let (old, interrupt) = (cpu.p, bus.interrupt());
            bus.begin(interrupt);
            Self::step(cpu, &mut Cycles::<VIDEO>(bus), interrupt)?;
            bus.end(old, cpu.p)?;
        }
        Ok(())
    }

    /// Leave the devices behind while nothing can happen. An instruction that
    /// meets a device or an event takes the same precise cycles as above.
    fn run_event_driven<const VIDEO: bool>(
        cpu: &mut Cpu,
        bus: &mut Devices,
        done: u64,
    ) -> Result<(), String> {
        while bus.completed() != done {
            bus.look_ahead::<VIDEO>();
            if !bus.run_calm::<VIDEO>(cpu)? {
                if bus.ppu.board.notes.is_some() {
                    Self::note_step(cpu.pc, &mut bus.ppu.board);
                }
                let (old, interrupt) = (cpu.p, bus.interrupt());
                bus.begin(interrupt);
                Self::step(cpu, &mut Deferred::<VIDEO>(bus), interrupt)?;
                bus.end(old, cpu.p)?;
            }
            #[cfg(test)]
            bus::shadow::boundary::<VIDEO>(cpu, bus);
        }
        Ok(())
    }

    #[inline]
    fn step(cpu: &mut Cpu, bus: &mut impl Bus, interrupt: bool) -> Result<(), String> {
        if interrupt {
            cpu.interrupt(bus)
        } else {
            cpu.step(bus)
        }
    }
}

#[cfg(test)]
mod reset_tests {
    use super::*;

    #[test]
    fn soft_reset_performs_seven_reads_and_preserves_ram() {
        let mut rom = vec![0; 40976];
        rom[..6].copy_from_slice(b"NES\x1a\x02\x01");
        rom[16 + 0x7ffc..16 + 0x7ffe].copy_from_slice(&0x8123u16.to_le_bytes());
        for event_driven in [false, true] {
            let mut m = Machine::load(&rom).unwrap();
            m.bus.event_driven = event_driven;
            m.cpu.pc = 0xabcd;
            m.cpu.a = 7;
            m.cpu.sp = 1;
            m.cpu.p = 0x21;
            m.bus.ram_mut()[0x100] = 0x3c;
            m.bus.ppu.board.ram_mut()[0] = 0x81;
            let cycles = m.bus.cycles;
            m.soft_reset();
            assert_eq!(
                (m.cpu.pc, m.cpu.a, m.cpu.sp, m.cpu.p),
                (0x8123, 7, 254, 0x25)
            );
            assert_eq!(m.bus.cycles, cycles + 7);
            assert_eq!((m.bus.ppu.scanline, m.bus.ppu.dot), (0, 21));
            assert_eq!((m.bus.ram()[0x100], m.bus.ppu.board.ram()[0]), (0x3c, 0x81));
        }
    }
}
