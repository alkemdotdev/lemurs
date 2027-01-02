//! The CPU access is between the second and third PPU dots of the cycle.
//! Follows NES/Console.lean and NES/Bus.lean. No per-game timing decisions.
use crate::{
    apu::Apu,
    board::{Board, CpuVersion},
    console::ConsoleKind,
    cpu::Bus,
    ports::Ports,
    ppu::Ppu,
    region::{Ratio, Region},
    startup::{Phase, Startup},
    um6578::Chip,
};

mod calm;
mod um6578;
pub(crate) use calm::Deferred;

include!(concat!(env!("OUT_DIR"), "/boot_generated.rs"));

#[cfg_attr(test, derive(Debug))]
#[derive(Clone, Copy, Default, PartialEq, Eq)]
struct Poll {
    line: bool,
    pending: bool,
    nmi: bool,
    irq: bool,
    previous_irq: bool,
}

#[derive(Clone, Copy, PartialEq)]
enum Read {
    Cpu,
    Sprite,
    Sample,
}

/// What the bus knows about the flags in $2002 until another video access.
#[cfg_attr(test, derive(Debug, PartialEq))]
#[derive(Clone, Copy, Default)]
struct Status {
    /// The program read $2002 last, so it may be waiting for a flag.
    polled: bool,
    /// No flag changes before this dot, counted by the video chip.
    holds_until: u64,
}

/// Work RAM from $0000 and a copy of the ROM windows from $8000, which only the
/// event-driven bus keeps up to date.
#[derive(Clone)]
struct AddressSpace {
    bytes: Box<[u8]>,
    /// The window behind each 2 KiB of the copy.
    windows: [Option<u32>; 16],
    /// The board's version of the copy.
    copied: Option<CpuVersion>,
}

/// The copy of the ROM windows only saves work.
impl PartialEq for AddressSpace {
    fn eq(&self, other: &Self) -> bool {
        self.bytes[..2048] == other.bytes[..2048]
    }
}

#[cfg(test)]
impl std::fmt::Debug for AddressSpace {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        f.debug_list().entries(&self.bytes[..2048]).finish()
    }
}

#[derive(Clone)]
#[cfg_attr(test, derive(Debug))]
pub(crate) struct Devices {
    ratio: Ratio,
    pub(crate) ppu: Ppu,
    pub(crate) event_driven: bool,
    pub(crate) cycles: u64,
    /// Only a lazy bus runs into debt. Before these cycles the video chip can
    /// change no pin and end no picture by itself, and the sound chip can change
    /// no pin and halt no read.
    video_until: u64,
    sound_until: u64,
    /// Time that the CPU has spent and each chip has not. This counts three dots
    /// for a cycle. `owed` adds the fourth ones of a PAL console.
    owed_dots: u32,
    owed_cycles: u32,
    /// The fourth dots that the video chip has seen.
    fourth_dots: u64,
    /// Where the calm executor stood when it last reported to the devices.
    left: i32,
    status: Status,
    /// What the CPU or a DMA unit puts on its bus, for a board that watches it. Only
    /// the scalar bus keeps it, because such a board never runs on the other one.
    address: u16,
    memory: AddressSpace,
    pub(crate) pads: [u8; 2],
    pub(crate) pad2_connected: bool,
    /// Anything but two standard pads. It then answers for them as well, and the
    /// pads above rest.
    pub(crate) ports: Option<Box<Ports>>,
    /// The coin slots, bits 5 and 6, and the service button, bit 2, of a Vs. System.
    pub(crate) panel: u8,
    pub(crate) fault: bool,
    pub(crate) apu: Apu,
    poll: Poll,
    entry: bool,
    op: u8,
    cycle: u8,
    irq: bool,
    nmi: bool,
    open: u8,
    internal: u8,
    latched: [u8; 2],
    reading: u16,
    strobe: bool,
    out: bool,
    oam: Option<u8>,
    /// The other registers of a UM6578.
    um6578: Option<Box<Chip>>,
}

/// Two machines are equal if the same buttons lead them to the same pictures,
/// sound and memory from here on. A deadline or what the bus remembers about
/// $2002 only saves work, and two ways to one state can leave different ones.
impl PartialEq for Devices {
    fn eq(&self, other: &Self) -> bool {
        // Name every field, so that nobody can add one without a decision.
        let Self {
            ppu,
            event_driven,
            cycles,
            video_until: _,
            sound_until: _,
            owed_dots,
            owed_cycles,
            left: _,
            status: _,
            address: _, // nobody looks at it after its cycle
            memory,
            ratio: _, // the board's region decides
            fourth_dots,
            ports,
            panel,
            pads,
            pad2_connected,
            fault,
            apu,
            poll,
            entry,
            op,
            cycle,
            irq,
            nmi,
            open,
            internal,
            latched,
            reading,
            strobe,
            out,
            oam,
            um6578,
        } = other;
        self.cycles == *cycles
            && self.event_driven == *event_driven
            && (self.owed_dots, self.owed_cycles) == (*owed_dots, *owed_cycles)
            && (self.entry, self.op, self.cycle) == (*entry, *op, *cycle)
            && (self.irq, self.nmi, self.poll) == (*irq, *nmi, *poll)
            && (self.open, self.internal, self.fault) == (*open, *internal, *fault)
            && (self.pads, self.pad2_connected) == (*pads, *pad2_connected)
            && (self.latched, self.reading) == (*latched, *reading)
            && (self.strobe, self.out, self.oam) == (*strobe, *out, *oam)
            && (self.fourth_dots, self.panel) == (*fourth_dots, *panel)
            && self.ports == *ports
            && self.um6578 == *um6578
            && self.memory == *memory
            && self.apu == *apu
            && self.ppu == *ppu
    }
}

impl Eq for Devices {}

impl Devices {
    #[cfg(test)]
    pub(crate) fn new(image: &[u8]) -> Result<Self, String> {
        Self::load(image, &crate::Options::default())
    }

    pub(crate) fn load(image: &[u8], options: &crate::Options) -> Result<Self, String> {
        Self::with_board(Board::load(image, options)?, options.phase)
    }

    pub(crate) fn with_board(board: Board, phase: Option<Phase>) -> Result<Self, String> {
        let phase = phase.unwrap_or(Phase {
            dot: BOOT_DOT,
            get_first: GET_FIRST,
        });
        if phase.dot > 2 {
            return Err(format!(
                "expected a phase of 0 to 2 dots, found {}",
                phase.dot
            ));
        }
        let region = board.region();
        let mut ppu = Ppu::from_board(board);
        ppu.board.align_clock(phase.dot.into());
        ppu.dot = phase.dot.into();
        ppu.cycles = phase.dot.into();
        let has_um6578 = ppu.board.console == ConsoleKind::Um6578;
        let mut apu = Apu::for_region(region, phase.get_first);
        if ppu.board.startup() == Startup::Clone {
            apu.mask_frame_interrupt();
        }
        Ok(Self {
            ratio: Ratio::new(region),
            memory: calm::memory(&RAM),
            ppu,
            event_driven: false,
            video_until: 0,
            sound_until: 0,
            owed_dots: 0,
            owed_cycles: 0,
            fourth_dots: 0,
            left: 0,
            status: Status::default(),
            address: 0,
            apu,
            cycles: 0,
            pads: [0; 2],
            pad2_connected: true,
            ports: None,
            panel: 0,
            latched: [0; 2],
            reading: 0,
            strobe: false,
            out: false,
            poll: Poll::default(),
            entry: false,
            op: 0,
            cycle: 0,
            nmi: false,
            irq: false,
            open: 0,
            internal: 0,
            oam: None,
            um6578: has_um6578.then(|| Box::new(Chip::new())),
            fault: false,
        })
    }

    /// What a Vs. System puts next to the stick on D1 to D7 of both ports.
    /// Switches 1 and 2 share $4016 with the coins. D7 is low on the only console.
    fn panel_lines(&self, port: u16) -> Option<u8> {
        let pins = self.ppu.board.pins();
        let switches = pins.switches as u8;
        pins.arcade.then_some(if port == 0x4016 {
            self.panel & 0x64 | (switches & 3) << 3
        } else {
            switches & 0xfc
        })
    }

    /// Hand both players' buttons to the ports. Some Vs. games seat player 1 at $4017.
    pub(crate) fn hold(&mut self, [one, two]: [u8; 2]) {
        let crossed = self.ppu.board.pins().crossed;
        self.pads = if crossed { [two, one] } else { [one, two] };
    }

    /// Change the disk between pictures.
    pub(crate) fn insert_side(&mut self, side: usize) -> Result<(), String> {
        // The next byte of the other side may interrupt sooner.
        (self.video_until, self.sound_until) = (0, 0);
        self.ppu.board.insert_side(side)
    }

    /// Move a key between pictures on a keyboard that is plugged into the cartridge.
    pub(crate) fn type_key(&mut self, code: u8) -> Result<(), String> {
        // It interrupts at once.
        (self.video_until, self.sound_until) = (0, 0);
        self.ppu.board.type_key(code)
    }

    /// Set the switches between pictures. A counter can depend on them.
    pub(crate) fn set_switches(&mut self, switches: u32) {
        (self.video_until, self.sound_until) = (0, 0);
        self.ppu.board.set_switches(switches);
    }

    /// Press the button between two pictures.
    pub(crate) fn soft_reset(&mut self) {
        self.reset_chips();
        if self.restarts_picture() {
            self.ppu.begin_head();
        } else {
            self.hold_reset();
        }
        self.forget_interrupts();
    }

    fn forget_interrupts(&mut self) {
        self.poll = Poll {
            line: self.poll.line,
            ..Poll::default()
        };
    }

    /// An NES-001 restarts its picture, so there the button decides the phase.
    fn restarts_picture(&self) -> bool {
        self.um6578.is_none() && self.ppu.board.startup() == Startup::Nes001
    }

    fn reset_chips(&mut self) {
        // A picture never ends in debt.
        debug_assert_eq!((self.owed_dots, self.owed_cycles), (0, 0));
        (self.video_until, self.sound_until) = (0, 0);
        self.status = Status::default();
        if self.um6578.is_some() {
            self.reset_um6578();
        } else if self.restarts_picture() {
            self.ppu.soft_reset();
        }
        self.ppu.board.soft_reset();
        self.apu.soft_reset();
        self.oam = None;
    }

    /// The beam of a Famicom goes on while the player holds the button. Let go at the
    /// top of the next picture. See `holdReset` in Console.lean.
    fn hold_reset(&mut self) {
        let frame = self.ppu.frame;
        // Nobody asked for the rest of this picture, for example after a jam.
        while self.ppu.scanline < 240 {
            self.read_cycle::<false, false>(0, 0, Read::Cpu);
        }
        self.ppu.begin_head();
        while self.ppu.frame == frame {
            self.read_cycle::<true, false>(0, 0, Read::Cpu);
        }
    }

    #[inline]
    pub(crate) fn completed(&self) -> u64 {
        self.ppu.frame + u64::from(self.ppu.scanline >= 240)
    }

    #[inline]
    pub(crate) fn interrupt(&self) -> bool {
        self.poll.nmi || self.poll.previous_irq
    }

    /// The next step enters the handler for the frame interrupt of the sound chip.
    pub(crate) fn enters_frame_interrupt(&self) -> bool {
        self.poll.previous_irq && !self.poll.nmi && self.apu.frame_irq()
    }

    #[inline]
    pub(crate) fn begin(&mut self, entry: bool) {
        self.cycle = 0;
        self.entry = entry;
        if entry {
            self.poll.pending |= self.poll.nmi;
        }
    }

    #[inline]
    pub(crate) fn end(&mut self, old: u8, current: u8) -> Result<(), String> {
        // RTI restores I before polling. PLP, CLI and SEI act later.
        let p = if self.op == 0x40 { current } else { old };
        if self.op == 0 || p & 4 != 0 {
            self.poll.irq = false;
            self.poll.previous_irq = false;
        }
        // Nothing about a finished instruction outlives it.
        (self.op, self.cycle, self.entry) = (0, 0, false);
        if self.fault {
            return Err("DMA failed to finish".into());
        }
        Ok(())
    }

    #[inline]
    fn sample(&mut self, data: u8) {
        if self.cycle == 0 {
            self.op = if self.entry { 0 } else { data };
        }
        self.cycle += 1;
        let before = self.poll;
        self.poll = Poll {
            line: self.nmi,
            pending: before.pending || (self.nmi && !before.line),
            nmi: before.pending,
            irq: self.irq,
            previous_irq: before.irq,
        };
        if self.op == 0 {
            // Reset, BRK and the interrupt entry inhibit the NMI latch on T5/T6.
            match self.cycle {
                5 => {
                    self.poll = Poll {
                        line: self.nmi && before.line,
                        ..before
                    }
                }
                6 => {
                    self.poll.pending = false;
                    self.poll.line = self.nmi && (before.line || before.pending);
                }
                _ => {}
            }
        } else if self.op & 31 == 0x10 {
            match self.cycle {
                3 => {
                    self.poll.nmi = before.nmi;
                    self.poll.previous_irq = before.previous_irq;
                }
                4 => self.poll.previous_irq |= before.previous_irq,
                _ => {}
            }
        }
    }

    #[inline(always)]
    fn release(&mut self, addr: u16) {
        if self.reading != 0 && self.reading != addr {
            if let Some(ports) = &mut self.ports {
                ports.clock(usize::from(self.reading & 1), self.cycles);
            } else if !self.strobe {
                let pad = &mut self.latched[(self.reading & 1) as usize];
                *pad = (*pad >> 1) | 128;
            }
            self.reading = 0;
        }
    }

    pub(crate) fn peek_cartridge(&self, addr: u16) -> u8 {
        self.ppu.board.cpu_read(addr, self.open)
    }

    #[inline(always)]
    fn external<const VIDEO: bool, const LAZY: bool>(&mut self, a: u16) -> u8 {
        match a {
            0..=0x1fff => self.memory.bytes[usize::from(a & 2047)],
            0x2000..=0x3fff => {
                self.reach_video::<VIDEO, LAZY>(a, None);
                self.ppu.cpu_read(a)
            }
            0x4020.. => match self.ppu.board.plain_read(a, self.open) {
                Some(byte) => byte,
                None => self.read_board::<VIDEO, LAZY>(a),
            },
            _ => self.open,
        }
    }

    /// Elapsed dots see the previous banks and IRQ registers.
    #[inline(never)]
    fn write_board<const VIDEO: bool, const LAZY: bool>(&mut self, a: u16, v: u8) {
        self.reach_board::<VIDEO, LAZY>(a, Some(v));
        self.ppu.board.cpu_write_at(a, v, self.cycles);
    }

    #[inline(never)]
    fn read_board<const VIDEO: bool, const LAZY: bool>(&mut self, a: u16) -> u8 {
        self.reach_board::<VIDEO, LAZY>(a, None);
        self.ppu.board.cpu_fetch(a, self.open, self.cycles)
    }

    #[inline(always)]
    fn dots<const VIDEO: bool>(&mut self, n: u32) {
        for _ in 0..n {
            self.ppu.tick::<VIDEO>();
            #[cfg(test)]
            shadow::dot(self);
        }
    }

    #[inline(always)]
    fn before<const VIDEO: bool, const LAZY: bool>(&mut self) {
        if LAZY && self.cycles < self.video_until {
            self.owed_dots += 2;
        } else {
            self.settle_video::<VIDEO, LAZY>();
            self.dots::<VIDEO>(2);
        }
    }

    /// The access may have brought the next event into this very cycle. It has
    /// settled the chip in that case, and the rest of the cycle is precise. In
    /// any other lazy cycle only the access itself can move a pin.
    #[inline(always)]
    fn after<const VIDEO: bool, const LAZY: bool>(&mut self) {
        let sound_rests = LAZY && self.cycles < self.sound_until;
        if !sound_rests {
            self.settle_sound::<LAZY>();
        }
        let old = self.strobe;
        // Every second cycle is a get. Select instead of branching on that.
        let get = self.is_get::<LAZY>();
        self.strobe = get && self.out || !get && old;
        if self.ports.is_some() {
            self.settle_ports(get);
        }
        if old || self.strobe {
            self.latched = self.pads;
        }
        if LAZY && self.cycles < self.video_until {
            self.owed_dots += 1;
        } else {
            self.dots::<VIDEO>(1);
            if !self.ratio.is_even() {
                self.fourth_dot::<VIDEO>();
            }
        }
        self.nmi = self.ppu.nmi();
        self.irq = self.apu.irq() || self.ppu.board.irq();
        if sound_rests {
            self.owed_cycles += 1;
        } else {
            self.apu.tick();
            self.advance_board(1);
        }
        self.cycles += 1;
    }

    /// Every fifth cycle of a PAL console has one.
    #[inline(never)]
    fn fourth_dot<const VIDEO: bool>(&mut self) {
        if self.ratio.has_fourth_dot(self.cycles) {
            self.fourth_dots += 1;
            self.dots::<VIDEO>(1);
        }
    }

    #[inline(never)]
    fn settle_ports(&mut self, get: bool) {
        if let Some(ports) = self.ports.as_mut().filter(|_| get) {
            ports.settle(self.cycles);
        }
    }

    /// Bring the mapper chip up to the sound chip, which has just passed these
    /// cycles. Its sound joins the samples of that time. A chip that watches the CPU's
    /// bus gets one cycle at a time.
    #[inline]
    fn advance_board(&mut self, cycles: u32) {
        let board = &mut self.ppu.board;
        if board.ticks() {
            board.follow(self.address);
            board.advance(cycles);
            if board.audible() {
                self.apu.mix_in(cycles, |cycles| board.play(cycles));
            }
        }
    }

    /// DMA reads on these cycles and writes on the others.
    #[inline(always)]
    fn is_get<const LAZY: bool>(&self) -> bool {
        self.apu.even != (LAZY && !self.owed_cycles.is_multiple_of(2))
    }

    /// Show the light guns what the settled video chip has drawn.
    pub(crate) fn sense(&mut self) {
        if let Some(ports) = self.ports.as_mut().filter(|ports| ports.watch_beam()) {
            ports.sense(&self.ppu);
        }
    }

    /// D0 to D4 of a controller port that holds more than a standard pad.
    #[cold]
    fn port_lines<const VIDEO: bool, const LAZY: bool>(&mut self, port: usize) -> u8 {
        if self.ports.as_ref().is_some_and(|ports| ports.watch_beam()) {
            self.settle_video::<VIDEO, LAZY>();
            self.sense();
        }
        let (now, dot) = (self.cycles, self.ppu.cycles);
        self.ports
            .as_ref()
            .map_or(0, |ports| ports.lines(port, now, dot))
    }

    // During a DMC sample the CPU is still driving its own device select.
    #[inline(always)]
    fn read_cycle<const VIDEO: bool, const LAZY: bool>(
        &mut self,
        addr: u16,
        cpu: u16,
        kind: Read,
    ) -> u8 {
        if !LAZY {
            self.address = addr;
        }
        self.before::<VIDEO, LAZY>();
        let port = (cpu & !31) | (addr & 31);
        self.release(port);
        let mut value = if port == 0x4016 || port == 0x4017 {
            let i = (port & 1) as usize;
            // Empty port 2 reads low, even after a neutral pad would shift in ones.
            let lines = if self.ports.is_some() {
                self.port_lines::<VIDEO, LAZY>(i)
            } else if i == 1 && !self.pad2_connected {
                0
            } else if self.strobe {
                self.pads[i] & 1
            } else {
                self.latched[i] & 1
            };
            let panel = self.panel_lines(port);
            // The panel of a Vs. System owns the other lines.
            let lines = if panel.is_some() { lines & 1 } else { lines };
            self.open = panel.unwrap_or(self.open & 0xe0) | lines;
            let data = self.external::<VIDEO, LAZY>(addr);
            self.open = panel.unwrap_or(data & 0xe0) | lines;
            self.reading = port;
            data & self.open
        } else {
            self.open = self.external::<VIDEO, LAZY>(addr);
            if port == 0x4015 {
                // This acknowledges the frame interrupt, which can rise again.
                self.reach_sound::<LAZY>(self.apu.irq());
                self.apu.read_status(self.internal)
            } else {
                self.open
            }
        };
        self.internal = value;
        if kind == Read::Sample {
            self.apu.supply(value);
        }
        self.after::<VIDEO, LAZY>();
        if kind == Read::Cpu && addr & 0xe007 == 0x2002 {
            self.settle_video::<VIDEO, LAZY>();
            value = (value & 0x9f) | ((self.ppu.status | self.ppu.signature()) & value & 0x60);
            self.open = value;
            self.internal = value;
            self.ppu.latch = value;
        }
        value
    }

    #[inline(always)]
    fn write_cycle<const VIDEO: bool, const LAZY: bool>(&mut self, a: u16, v: u8) {
        // A 2C05 swaps $2000 and $2001. The cartridge sees the address of the CPU.
        let on_bus = a;
        if !LAZY {
            self.address = a;
        }
        let swaps = a & 0xe006 == 0x2000 && self.ppu.board.video.wiring().swaps_control;
        let a = if swaps { a ^ 1 } else { a };
        self.release(0);
        self.open = v;
        self.internal = v;
        self.before::<VIDEO, LAZY>();
        match a {
            0..=0x1fff => self.memory.bytes[usize::from(a & 2047)] = v,
            // Registers of an enhanced console, where an NES repeats those of the PPU.
            0x2008..=0x201f if (0x2008..=a).contains(&self.ppu.board.writes_from()) => {}
            0x2000..=0x3fff if LAZY && self.ppu.only_drives_bus(a, v) => {
                self.ppu.drive_ahead(v, self.owed());
            }
            0x2000..=0x3fff => {
                self.reach_video::<VIDEO, LAZY>(a, Some(v));
                self.ppu.cpu_write(a, v)
            }
            0x4014 => self.oam = Some(v),
            0x4016 => {
                self.out = v & 1 != 0;
                if let Some(ports) = &mut self.ports {
                    ports.write(v);
                }
            }
            0x4000..=0x4017 => {
                // The sample clock, its reader and the sequencer time events.
                self.reach_sound::<LAZY>(matches!(a, 0x4010 | 0x4015 | 0x4017));
                self.apu.write(a, v)
            }
            0x4020.. => self.write_board::<VIDEO, LAZY>(a, v),
            _ => {}
        }
        // A few mapper chips also watch writes that the console's chips answer.
        if a < 0x4020 && on_bus >= self.ppu.board.writes_from() {
            self.write_board::<VIDEO, LAZY>(on_bus, v);
        }
        self.after::<VIDEO, LAZY>();
    }

    /// The address that a halted CPU reads on idle cycles, and the one that
    /// selects its registers during a transfer. See `halted` in Console.lean.
    fn halted(&self, addr: u16) -> (u16, u16) {
        if self.ppu.board.region() == Region::Pal && (0x2000..0x4020).contains(&addr) {
            (0x4018, 0)
        } else {
            (addr, addr)
        }
    }

    // RDY stalls a read, never a write. A sample fetch can displace a
    // sprite read, but each sprite write consumes exactly one buffered byte.
    fn transfer<const VIDEO: bool, const LAZY: bool>(&mut self, halt: u16, resume: u16) {
        let (halt, _) = self.halted(halt);
        let (resume, select) = self.halted(resume);
        let page = self.oam.take();
        let mut index = if page.is_some() { 0 } else { 256 };
        let base = u16::from(page.unwrap_or(0)) << 8;
        let mut buffered = None;
        let mut dmc = self.apu.fetch();
        let mut delay = 1u8;
        self.read_cycle::<VIDEO, LAZY>(halt, halt, Read::Cpu);
        for _ in 0..1024 {
            if LAZY {
                self.look_ahead::<VIDEO>();
            }
            self.poll.pending |= self.nmi && !self.poll.line;
            self.poll.line = self.nmi;
            self.poll.irq |= self.irq;
            if dmc.is_none() {
                dmc = self.apu.fetch();
                delay = 2;
            }
            if index == 256 && dmc.is_none() {
                return;
            }
            if self.is_get::<LAZY>() {
                if let Some(addr) = dmc.filter(|_| delay == 0) {
                    self.read_cycle::<VIDEO, LAZY>(addr, select, Read::Sample);
                    dmc = None;
                } else if index < 256 {
                    if LAZY && dmc.is_none() {
                        let copied = self.copy_sprites::<VIDEO>(base + index, select);
                        if copied != 0 {
                            index += copied;
                            continue;
                        }
                    }
                    buffered =
                        Some(self.read_cycle::<VIDEO, LAZY>(base + index, select, Read::Sprite));
                } else {
                    self.read_cycle::<VIDEO, LAZY>(resume, resume, Read::Cpu);
                }
            } else if let Some(data) = buffered.take() {
                self.write_cycle::<VIDEO, LAZY>(0x2004, data);
                index += 1;
            } else {
                self.read_cycle::<VIDEO, LAZY>(resume, resume, Read::Cpu);
            }
            delay = delay.saturating_sub(1);
        }
        self.fault = true;
    }

    /// Whether DMA takes this read away from the CPU.
    #[inline(always)]
    fn is_halted<const LAZY: bool>(&mut self) -> bool {
        if self.oam.is_some() {
            return true;
        }
        if LAZY && self.cycles < self.sound_until {
            return false;
        }
        self.settle_sound::<LAZY>();
        self.apu.fetch().is_some() || self.apu.abort_halt()
    }

    #[inline]
    fn read_held_cycle<const VIDEO: bool, const LAZY: bool>(
        &mut self,
        halt: u16,
        resume: u16,
    ) -> (bool, u8) {
        if self.is_halted::<LAZY>() {
            return (true, self.read_after_transfer::<VIDEO, LAZY>(halt, resume));
        }
        let value = self.read_cycle::<VIDEO, LAZY>(halt, halt, Read::Cpu);
        self.sample(value);
        (false, value)
    }

    #[inline(never)]
    fn read_after_transfer<const VIDEO: bool, const LAZY: bool>(
        &mut self,
        halt: u16,
        resume: u16,
    ) -> u8 {
        let rested = self.poll;
        self.transfer::<VIDEO, LAZY>(halt, resume);
        let value = self.read_cycle::<VIDEO, LAZY>(resume, resume, Read::Cpu);
        self.sample(value);
        if self.op == 0 {
            self.rearm(rested);
        }
        value
    }

    /// DMA held T5 or T6 of an interrupt entry, which inhibits the NMI latch. The
    /// detector goes on from its state before the stall, so an edge in the stall
    /// still counts.
    #[cold]
    fn rearm(&mut self, rested: Poll) {
        match self.cycle {
            5 => {
                self.poll = Poll {
                    line: self.nmi && rested.line,
                    ..rested
                }
            }
            6 => self.poll.line = self.nmi && (rested.line || rested.pending),
            _ => {}
        }
    }
}

// Select output once per picture. Both specializations keep the same
// interrupt polling, controller reads, sprite evaluation and DMA cycles.
pub(crate) struct Cycles<'a, const VIDEO: bool>(pub(crate) &'a mut Devices);

impl<const VIDEO: bool> Bus for Cycles<'_, VIDEO> {
    fn read(&mut self, a: u16) -> u8 {
        self.0.read_held_cycle::<VIDEO, false>(a, a).1
    }
    fn read_held(&mut self, first: u16, corrected: u16) -> bool {
        self.0.read_held_cycle::<VIDEO, false>(first, corrected).0
    }
    fn write(&mut self, a: u16, v: u8) {
        self.0.write_cycle::<VIDEO, false>(a, v);
        self.0.sample(v);
    }
    fn pending_nmi(&self) -> bool {
        self.0.poll.pending
    }
}

crate::state::state!(Poll {
    line,
    pending,
    nmi,
    irq,
    previous_irq
});

impl crate::state::State for AddressSpace {
    fn pass(&mut self, tape: &mut impl crate::state::Tape) {
        tape.bytes(&mut self.bytes[..2048]);
    }
}

impl crate::state::State for Devices {
    fn pass(&mut self, tape: &mut impl crate::state::Tape) {
        let Self {
            ratio: _,
            ppu,
            event_driven: _,
            cycles,
            video_until: _,
            sound_until: _,
            owed_dots,
            owed_cycles,
            fourth_dots,
            left: _,
            status: _,
            address: _,
            um6578,
            memory,
            pads,
            pad2_connected: _,
            ports,
            panel,
            fault,
            apu,
            poll,
            entry,
            op,
            cycle,
            irq,
            nmi,
            open,
            internal,
            latched,
            reading,
            strobe,
            out,
            oam,
        } = self;
        ppu.pass(tape);
        apu.pass(tape);
        memory.pass(tape);
        poll.pass(tape);
        (
            ((cycles, fourth_dots), (owed_dots, owed_cycles)),
            (pads, panel),
        )
            .pass(tape);
        (
            ((fault, entry), (op, cycle)),
            ((irq, nmi), (open, internal)),
        )
            .pass(tape);
        ((latched, reading), ((strobe, out), oam)).pass(tape);
        if let Some(ports) = ports {
            ports.pass(tape);
        }
        if let Some(chip) = um6578 {
            chip.pass(tape);
        }
    }
}

impl Devices {
    pub(crate) fn restored(&mut self) {
        (self.video_until, self.sound_until, self.left) = (0, 0, 0);
        self.status = Status::default();
        self.memory.windows = [None; 16];
        self.memory.copied = None;
        self.ppu.restored();
    }

    /// The parts of a state that not every machine of one game has. The lowest two bits
    /// name the ROMs that the game changed.
    pub(crate) fn shape(&self) -> u32 {
        let plugs = self.ports.as_ref().map_or(0, |ports| ports.shape());
        plugs << 4 | u32::from(self.apu.has_audio()) << 2 | self.ppu.board.changed_roms()
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    fn fixture() -> Devices {
        let mut image = vec![0; 40976];
        image[..6].copy_from_slice(b"NES\x1a\x02\x01");
        Devices::new(&image).unwrap()
    }

    fn nrom128() -> Vec<u8> {
        let mut rom = vec![0; 16 + 16384];
        rom[..6].copy_from_slice(b"NES\x1a\x01\x00");
        rom
    }

    #[test]
    fn machine_equality_separates_forks_with_the_same_hash() {
        use crate::Machine;
        use std::hash::{BuildHasher, RandomState};

        let machine = Machine::load_event_driven(&nrom128()).unwrap();
        let hashes = RandomState::new();
        let bucket = hashes.hash_one(&machine);
        let check = |field: &str, change: fn(&mut Devices)| {
            let mut fork = machine.clone();
            assert!(fork == machine);
            change(&mut fork.bus);
            assert_eq!(hashes.hash_one(&fork), bucket, "{field}");
            assert!(fork != machine, "missed {field}");
        };
        check("controller latch", |bus| bus.latched[1] ^= 1);
        check("pending interrupt", |bus| bus.poll.pending ^= true);
        check("sprite DMA", |bus| bus.oam = Some(2));
        check("cartridge RAM", |bus| bus.ppu.board.ram_mut()[0] ^= 1);
        check("DIP switches", |bus| bus.ppu.board.set_switches(1));
        check("coin slot", |bus| bus.panel = 0x20);
        check("PAL clock", |bus| bus.fourth_dots += 1);
        check("retained video", |bus| bus.ppu.prepare_rows(0, 1));
        check("audio clock", |bus| bus.apu.enable_audio());
    }

    #[test]
    fn nrom128_mirrors_both_ends_of_prg_and_the_reset_vector() {
        let mut image = nrom128();
        image[16] = 0x45;
        image[16 + 0x3ffc..].copy_from_slice(&[0x34, 0x81, 0x47, 0x91]);
        for vertical in [0, 1] {
            image[6] = vertical;
            let mut bus = Devices::new(&image).unwrap();
            for base in [0x8000, 0xc000] {
                assert_eq!(bus.external::<false, false>(base), 0x45);
                assert_eq!(bus.external::<false, false>(base + 0x3ffc), 0x34);
                assert_eq!(bus.external::<false, false>(base + 0x3fff), 0x91);
            }
            for load in [crate::Machine::load, crate::Machine::load_event_driven] {
                assert_eq!(load(&image).unwrap().cpu.pc, 0x8134);
            }
        }
    }

    /// A 16 KiB board answers $8000 and $c000 with the same chip. Writing its
    /// program twice into a 32 KiB board must therefore play the same game.
    #[test]
    fn nrom128_with_chr_rom_plays_like_its_program_written_twice() {
        // Wait out the startup, then copy button A to the background color on
        // every interrupt.
        let code = [
            0x2c, 0x02, 0x20, 0x10, 0xfb, 0x2c, 0x02, 0x20, 0x10, 0xfb, 0xa9, 0x88, 0x8d, 0x00,
            0x20, 0xa9, 0x1e, 0x8d, 0x01, 0x20, 0x4c, 0x14, 0xc0,
        ];
        let nmi = [
            0xa9, 1, 0x8d, 0x16, 0x40, 0xa9, 0, 0x8d, 0x16, 0x40, 0xa9, 0x3f, 0x8d, 0x06, 0x20,
            0xa9, 0, 0x8d, 0x06, 0x20, 0xad, 0x16, 0x40, 0x29, 1, 0x85, 0, 0x8d, 0x07, 0x20, 0x40,
        ];
        let mut prg = vec![0xea; 16384];
        prg[..code.len()].copy_from_slice(&code);
        prg[0x100..0x100 + nmi.len()].copy_from_slice(&nmi);
        prg[0x3ffa..0x3ffe].copy_from_slice(&[0x00, 0x81, 0x00, 0xc0]);
        let chr: Vec<u8> = (0..8192u32).map(|i| (i * 17 + 3) as u8).collect();
        // Excitebike names a tape recorder, $20, as its expansion device.
        let image = |banks: u8, (version, device): (u8, u8)| {
            let mut rom = b"NES\x1a".to_vec();
            rom.extend([banks, 1, 1, version, 0, 0, 0, 0, 0, 0, 0, device]);
            (0..banks).for_each(|_| rom.extend(&prg));
            rom.extend(&chr);
            rom
        };
        for header in [(0, 0), (8, 1), (8, 0x20)] {
            for load in [crate::Machine::load, crate::Machine::load_event_driven] {
                let mut small = load(&image(1, header)).unwrap();
                let mut twice = load(&image(2, header)).unwrap();
                let mut seen = [false; 2];
                for i in 0..24u8 {
                    let pads = [i >> 2 & 1, 0];
                    let (a, b) = (
                        small.run_frame(pads).unwrap(),
                        twice.run_frame(pads).unwrap(),
                    );
                    assert_eq!((a.cycles, a.scanline, a.dot), (b.cycles, b.scanline, b.dot));
                    assert_eq!((a.pc, a.registers, a.ram), (b.pc, b.registers, b.ram));
                    assert!(
                        a.colors == b.colors && a.emphasis == b.emphasis,
                        "frame {i}"
                    );
                    seen[usize::from(a.ram[0] & 1)] |= a.colors.contains(&(a.ram[0] & 1));
                }
                assert_eq!(seen, [true; 2], "the program never drew both colors");
            }
        }
    }

    #[test]
    fn pattern_uploads_round_trip_through_buffered_ppudata() {
        for load in [crate::Machine::load, crate::Machine::load_event_driven] {
            let mut machine = load(&nrom128()).unwrap();
            let bus = &mut machine.bus;
            // Wait out the power-on write inhibit before setting PPUADDR.
            for _ in 0..30_000 {
                bus.read_cycle::<false, false>(0x8000, 0x8000, Read::Cpu);
            }
            let seek = |bus: &mut Devices, address: u16| {
                bus.write_cycle::<false, false>(0x2006, (address >> 8) as u8);
                bus.write_cycle::<false, false>(0x2006, address as u8);
            };
            let read =
                |bus: &mut Devices| bus.read_cycle::<false, false>(0x2007, 0x2007, Read::Cpu);
            for (address, byte) in [(0, 0xa1), (0x1fff, 0xb2), (0x2000, 0xc3)] {
                seek(bus, address);
                bus.write_cycle::<false, false>(0x2007, byte);
            }
            seek(bus, 0x1fff);
            read(bus); // prime the data buffer
            assert_eq!(read(bus), 0xb2);
            assert_eq!(read(bus), 0xc3);
            seek(bus, 0);
            read(bus);
            assert_eq!(read(bus), 0xa1);
        }
    }

    #[test]
    fn cartridge_ram_exposes_only_the_mapped_window() {
        let mut machine = crate::Machine::load(&nrom128()).unwrap();
        machine.bus.write_cycle::<false, false>(0x6000, 0x43);
        machine.bus.write_cycle::<false, false>(0x7fff, 0x22);
        assert_eq!(machine.cartridge_ram().len(), 8192);
        assert_eq!(machine.cartridge_ram()[0], 0x43);
        assert_eq!(machine.cartridge_ram()[8191], 0x22);

        let mut nes2 = vec![0; 40976];
        nes2[..6].copy_from_slice(b"NES\x1a\x02\x01");
        nes2[7] = 8;
        let machine = crate::Machine::load(&nes2).unwrap();
        assert!(machine.cartridge_ram().is_empty());
    }

    #[test]
    fn nrom128_rejects_truncated_and_ambiguous_images() {
        for (byte, value) in [(0, 0), (4, 2), (5, 1), (6, 4), (7, 3), (7, 8), (9, 1)] {
            let mut image = nrom128();
            image[byte] = value;
            assert!(Devices::new(&image).is_err(), "header[{byte}] = {value}");
        }
        let image = nrom128();
        for end in [0, 15, 16, image.len() - 1] {
            assert!(Devices::new(&image[..end]).is_err());
        }
    }

    #[test]
    fn oam_dma_keeps_the_cpu_port_select() {
        // With $4016 held, DMA accesses whose low five bits select a pad
        // clock that pad. Without the held port neither latch should shift.
        for (resume, expected) in [(0x4016, [255, 255]), (0x8000, [0, 0])] {
            let mut bus = fixture();
            bus.oam = Some(2);
            bus.transfer::<false, false>(0x8000, resume);
            assert!(!bus.fault);
            assert_eq!(bus.latched, expected);

            // The event-driven bus copies the page at once, but not in this case.
            let mut lazy = fixture();
            lazy.oam = Some(2);
            lazy.transfer::<false, true>(0x8000, resume);
            lazy.flush::<false>();
            assert_eq!((lazy.latched, lazy.cycles), (expected, bus.cycles));
        }
    }

    #[test]
    fn held_read_uses_the_corrected_address_after_halt() {
        let mut bus = fixture();
        bus.apu.write(0x4015, 0x10);
        for _ in 0..3 {
            bus.apu.tick();
        }
        assert!(bus.apu.fetch().is_some());
        // The alignment read on $4016 clocks the first bit when the
        // sample get releases the address. The final read sees bit two.
        let (stalled, _) = bus.read_held_cycle::<false, false>(0x8000, 0x4016);
        assert!(stalled);
        assert_eq!(bus.reading, 0x4016);
        assert_eq!(bus.latched[0], 0x80);
    }
}

#[cfg(test)]
mod catch_up_tests;
#[cfg(test)]
pub(crate) mod shadow;
