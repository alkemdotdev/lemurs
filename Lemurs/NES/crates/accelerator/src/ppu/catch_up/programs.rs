//! Random register traffic on two copies of the chip. One ticks every dot, the
//! other catches up. Their complete states must agree after every span.
//!
//! `PPU_PROGRAMS=20000 PPU_SEED=1 cargo test --release random_programs` runs
//! a longer campaign. A failure names the seed that reproduces it.
use crate::{
    Options,
    board::{Board, Mmc3Chip},
    ppu::Ppu,
    region::Region,
};
use std::sync::atomic::{AtomicU64, Ordering};

pub(super) struct Random(u64);

impl Random {
    pub(super) fn new(seed: u64) -> Self {
        Self(seed.wrapping_mul(0x9e37_79b9_7f4a_7c15) | 1)
    }
    pub(super) fn next(&mut self) -> u32 {
        self.0 ^= self.0 << 13;
        self.0 ^= self.0 >> 7;
        self.0 ^= self.0 << 17;
        (self.0 >> 32) as u32
    }
    pub(super) fn below(&mut self, n: u32) -> u32 {
        self.next() % n
    }
    pub(super) fn byte(&mut self) -> u8 {
        (self.next() >> 9) as u8
    }
    fn one_in(&mut self, n: u32) -> bool {
        self.below(n) == 0
    }
}

/// Sparse, dense or repetitive patterns. Flat tiles make collisions rare.
fn patterns(r: &mut Random, size: usize) -> Vec<u8> {
    let style = r.below(4);
    (0..size)
        .map(|i| match style {
            0 => r.byte(),
            1 => r.byte() & r.byte() & r.byte(),
            2 => r.byte() | r.byte() | r.byte(),
            _ => (i as u8).wrapping_mul(31),
        })
        .collect()
}

/// A board of any supported kind with arbitrary memory.
fn board(r: &mut Random, region: Region) -> Board {
    if r.one_in(2)
        && let Some(mut board) = Board::any(r.next() as usize, r.below(4) as usize, region)
    {
        board.align_clock(r.below(3) as u16);
        for i in 0..0x3000 {
            board.ppu_write(i, r.byte());
        }
        return board;
    }
    let kind = r.below(8);
    // mapper, PRG in 16 KiB, CHR in 8 KiB, extra header flags
    let (mapper, prg, chr, flags) = match kind {
        0 => (0, 2, 1, 0),
        1 => (0, 1, 0, 0),
        2 => (3, 2, 4, 0),
        3 => (4, 2, 0, 0),
        4 => (4, 2, 1, 8),
        _ => (4, 2, 16, 0),
    };
    let mut image = b"NES\x1a".to_vec();
    image.extend([prg, chr, (mapper << 4) | flags | (r.byte() & 1)]);
    image.resize(16, 0);
    image.extend((0..usize::from(prg) * 0x4000).map(|_| r.byte()));
    image.extend(patterns(r, usize::from(chr) * 0x2000));
    let options = Options {
        region: Some(region),
        ..Options::default()
    };
    let mut board = Board::load(&image, &options).unwrap();
    if mapper == 4 {
        let chips = [
            Mmc3Chip::SharpBC,
            Mmc3Chip::SharpA,
            Mmc3Chip::NecBC,
            Mmc3Chip::NecA,
            Mmc3Chip::McAcc,
        ];
        board.set_chip(chips[r.below(5) as usize]).unwrap();
        board.align_clock(r.below(3) as u16);
    }
    if chr == 0 {
        for (i, byte) in patterns(r, 0x2000).into_iter().enumerate() {
            board.ppu_write(i as u16, byte);
        }
    }
    for i in 0..0x1000 {
        board.ppu_write(0x2000 + i, r.byte());
    }
    board
}

fn sprites(r: &mut Random) -> [u8; 256] {
    let mut oam = [0; 256];
    let (crowded, edges) = (r.one_in(2), r.one_in(3));
    let line = r.byte();
    for sprite in oam.as_chunks_mut::<4>().0 {
        *sprite = [r.byte(), r.byte(), r.byte() & 0xe3, r.byte()];
        if crowded {
            sprite[0] = line.wrapping_add(r.byte() & 31);
        }
        if edges {
            sprite[3] = if r.one_in(2) {
                r.byte() & 15
            } else {
                240 | r.byte()
            };
        }
    }
    if r.one_in(3) {
        // A wide sprite zero near the top collides early.
        oam[0] = r.byte() & 63;
    }
    oam
}

/// A chip with arbitrary memory somewhere in vertical blank.
fn chip(r: &mut Random, region: Region) -> Ppu {
    let mut p = Ppu::from_board(board(r, region));
    p.warming = r.one_in(16);
    p.scanline = 240 + r.below(21) as u16;
    if region != Region::Ntsc && r.one_in(2) {
        p.scanline = p.long_line;
    }
    p.dot = r.below(u32::from(p.last_dot()) + 1) as u16;
    p.odd = r.one_in(2);
    p.cycles = 1_000_000 + u64::from(r.byte());
    p.palette.fill_with(|| r.byte() & 63);
    p.oam = sprites(r);
    p.ctrl = r.byte();
    p.mask = r.byte() | [0, 8, 16, 24, 24, 24][r.below(6) as usize];
    p.pending_mask = p.mask;
    (p.v, p.t) = (r.next() as u16 & 0x7fff, r.next() as u16 & 0x7fff);
    p.fine_x = r.byte() & 7;
    p.status = r.byte() & 0x60;
    p.board.observe(p.v & 0x3fff, p.cycles - 9);
    p
}

/// Fill the sprite units and the background latches, which covers more states
/// than programs can reach. Keep the rhythm of the fetches intact. Secondary
/// memory holds still while the chip copies it into the units.
fn scramble(p: &mut Ppu, r: &mut Random) {
    let mut lanes = || u64::from(r.next()) | (u64::from(r.next()) << 32);
    let units = &mut p.sprites;
    (units.x, units.lo, units.hi) = (lanes(), lanes(), lanes());
    // Only the first unit can hold sprite zero.
    units.flags = lanes() & 0x3c3c_3c3c_3c3c_3c7c;
    units.counting = r.one_in(4) || units.counting;
    if !(257..=320).contains(&p.dot) {
        units.secondary.fill_with(|| r.byte());
    }
    for plane in [&mut p.bg_lo, &mut p.bg_hi, &mut p.attr_lo, &mut p.attr_hi] {
        *plane = r.next() as u16;
    }
}

/// One access by the CPU, or several from a transfer.
#[derive(Clone, Copy, Debug)]
enum Access {
    None,
    Read(u16),
    Write(u16, u8),
    Mapper(u16, u8),
    /// A write near one of the addresses that the board decodes.
    Register(usize, u16, u8),
    Sprites(u64),
    Latches(u64),
    Output(u16, u16),
}

impl Access {
    fn random(r: &mut Random) -> Self {
        let value = r.byte();
        match r.below(40) {
            0..6 => Self::None,
            6..10 => Self::Read(0x2002),
            10 => Self::Read(0x2004),
            11..13 => Self::Read(0x2007),
            13..17 => Self::Write(0x2000, value),
            17..20 => Self::Write(0x2001, value | 0x18),
            20 => Self::Write(0x2001, value & !0x18),
            21 => Self::Write(0x2001, value),
            22 => Self::Write(0x2003, if value & 1 == 0 { 0 } else { value }),
            23 => Self::Write(0x2004, value),
            24..27 => Self::Write(0x2005, value),
            27..30 => Self::Write(0x2006, value),
            30..32 => Self::Write(0x2007, value),
            32..37 => {
                // Bank select and data, mirroring, and the interrupt registers.
                let register = [
                    0x8000, 0x8001, 0xa000, 0xa001, 0xc000, 0xc001, 0xe000, 0xe001,
                ][r.below(8) as usize];
                let value = if register == 0xc000 {
                    value & 15
                } else {
                    value
                };
                if r.one_in(2) {
                    return Self::Register(r.next() as usize, r.next() as u16, value);
                }
                Self::Mapper(register, value)
            }
            37 => Self::Sprites(r.next().into()),
            38 => Self::Latches(r.next().into()),
            _ if r.one_in(3) => Self::Output(0, 240),
            _ => {
                let first = r.below(240) as u16;
                Self::Output(first, first + 1 + r.below(240 - u32::from(first)) as u16)
            }
        }
    }

    fn apply(self, p: &mut Ppu) {
        match self {
            Self::None => {}
            Self::Read(address) => drop(p.cpu_read(address)),
            Self::Write(address, value) => p.cpu_write(address, value),
            Self::Mapper(address, value) => p.board.cpu_write(address, value),
            Self::Register(mark, noise, value) => {
                let marks = p.board.marks();
                let near = marks.get(mark % marks.len().max(1)).copied();
                let address = near.map_or(0x6000 | noise, |near| {
                    near.saturating_add(if noise < 0x4000 { noise & 3 } else { 0 })
                });
                p.board.cpu_write(address, value);
            }
            Self::Sprites(seed) => p.oam = sprites(&mut Random::new(seed)),
            Self::Latches(seed) => {
                // The first line after a short picture is special. Go there.
                if seed % 4 == 0 {
                    let dot = 320 + (seed / 4 % 20) as u16;
                    while (p.scanline, p.dot) != (261, dot) {
                        p.tick::<false>();
                    }
                }
                scramble(p, &mut Random::new(seed));
            }
            Self::Output(first, end) => p.prepare_rows(first, end),
        }
    }
}

/// The ticks on which the CPU's pins first changed during a span.
#[derive(Default, Debug)]
struct Events {
    dots: u32,
    nmi: Option<u32>,
    irq: Option<u32>,
    status: Option<u32>,
}

/// What the chip predicts before a span.
#[derive(Debug)]
struct Forecast {
    nmi: Option<u32>,
    irq: Option<u32>,
    arrival: Option<u32>,
    picture: u32,
    before_blank: u32,
    irq_is_exact: bool,
    status: u32,
    status_is_exact: bool,
}

impl Forecast {
    fn new(p: &Ppu, span: Span) -> Self {
        Self {
            nmi: p.dots_to_nmi_change(),
            irq: p.dots_to_mapper_irq(),
            arrival: match span {
                // A short picture never shows its last dot.
                Span::Until(line, dot) if (line, dot) != (261, 340) => {
                    Some(p.dots_to(line.into(), dot.into()))
                }
                _ => None,
            },
            picture: p.dots_to(240, 0),
            before_blank: p.dots_to(241, 0),
            // Tall sprites are certain once the current line has fetched them.
            // A board that moves with every access gets no forecast.
            irq_is_exact: !p.board.lockstep()
                && p.rendering()
                && (p.ctrl & 0x20 == 0
                    || (p.scanline < 240
                        && p.dot >= 320
                        && p.oam_addr == 0
                        && p.sprites.addr == 0))
                && p.dots_before_effect() == u32::MAX,
            status: p.dots_to_status_change(),
            // The prediction stops one dot before the vertical blank flag, and
            // the sprites of the next line are settled. Sprite zero is not one
            // of them, or nothing can hit.
            status_is_exact: p.board.plain_video()
                && p.scanline < 240
                && p.dot >= 320
                && p.oam_addr == 0
                && p.dots_before_effect() == u32::MAX
                && (p.sprites.flags & 0x40 == 0 || p.mask & 0x18 != 0x18 || p.status & 0x40 != 0),
        }
    }

    fn check(&self, seen: &Events) -> Result<(), String> {
        let happens = |forecast: Option<u32>| forecast.filter(|&dots| dots <= seen.dots);
        if happens(self.nmi) != seen.nmi {
            return Err("NMI line".into());
        }
        if self
            .arrival
            .is_some_and(|dots| dots != seen.dots && seen.dots != 0)
        {
            return Err("arrival of the beam".into());
        }
        if seen
            .irq
            .is_some_and(|dots| self.irq.is_none_or(|n| n > dots))
        {
            return Err("late cartridge interrupt".into());
        }
        if seen.status.is_some_and(|dots| dots < self.status) {
            return Err("late flag".into());
        }
        if self.status_is_exact
            && self.status != self.before_blank
            && happens(Some(self.status)) != seen.status
        {
            return Err("early flag".into());
        }
        let in_picture = |dots: Option<u32>| dots.filter(|&dots| dots < self.picture);
        if self.irq_is_exact && in_picture(happens(self.irq)) != in_picture(seen.irq) {
            return Err("early cartridge interrupt".into());
        }
        Ok(())
    }
}

/// Where the chip does something special.
const DOTS: [u16; 24] = [
    0, 1, 2, 8, 63, 64, 65, 66, 240, 254, 255, 256, 257, 264, 279, 280, 296, 304, 305, 320, 321,
    336, 339, 340,
];
const LINES: [u16; 8] = [0, 1, 238, 239, 240, 241, 260, 261];

/// How far to run before the next access.
#[derive(Clone, Copy, Debug)]
enum Span {
    Dots(u32),
    Until(u16, u16),
}

impl Span {
    /// Most spans are short and ragged. Some cover many lines or whole pictures.
    fn random(r: &mut Random, here: &Ppu) -> Self {
        Self::Dots(match r.below(24) {
            0..4 => r.below(12),
            4..8 => r.below(341),
            8..11 => r.below(341 * 4),
            11..14 => r.below(341 * 60),
            14 => r.below(341 * 262 * 2),
            kind => {
                let line = match kind {
                    15..18 => here.scanline,
                    18..20 => (here.scanline + 1 + r.below(40) as u16) % 262,
                    _ => LINES[r.below(8) as usize],
                };
                return Self::Until(line, DOTS[r.below(24) as usize]);
            }
        })
    }

    /// Tick one chip over the span. Return what the CPU could have sensed.
    fn tick<const VIDEO: bool>(self, p: &mut Ppu) -> Events {
        let start = p.cycles;
        let (nmi, irq, status) = (p.nmi(), p.board.irq(), p.status);
        let mut events = Events::default();
        loop {
            let done = (p.cycles - start) as u32;
            if events.nmi.is_none() && p.nmi() != nmi {
                events.nmi = Some(done);
            }
            if events.irq.is_none() && p.board.irq() != irq {
                events.irq = Some(done);
            }
            if events.status.is_none() && p.status != status {
                events.status = Some(done);
            }
            // An odd picture can skip the dot we are waiting for.
            let arrived = match self {
                Self::Dots(dots) => done == dots,
                Self::Until(line, dot) => {
                    (p.scanline, p.dot) == (line, dot) || done == 2 * 341 * 312
                }
            };
            if arrived {
                events.dots = done;
                return events;
            }
            p.tick::<VIDEO>();
        }
    }
}

/// Name every field on which two chips disagree.
pub(super) fn difference(expected: &Ppu, actual: &Ppu) -> Option<String> {
    if expected == actual {
        return None;
    }
    let mut found = Vec::new();
    for (name, a, b) in [
        ("color", &expected.video.pixels, &actual.video.pixels),
        ("emphasis", &expected.video.emphasis, &actual.video.emphasis),
    ] {
        if let Some(i) = (0..a.len()).find(|&i| a[i] != b[i]) {
            let line = i / 256 + usize::from(expected.video.first);
            found.push(format!(
                "{name} at ({}, {line}): expected ${:02x}, got ${:02x}",
                i % 256,
                a[i],
                b[i]
            ));
        }
    }
    macro_rules! compare {
        ($a:expr, $b:expr, $($field:ident)+) => {$(
            if $a.$field != $b.$field {
                found.push(format!(
                    "{}: expected {:x?}, got {:x?}", stringify!($field), $a.$field, $b.$field
                ));
            }
        )+};
    }
    compare!(expected, actual, scanline dot frame cycles status latch odd ctrl mask warming
        suppress low_at bit5_at high_at v t fine_x second_write pending_addr addr_at pending_mask
        mask_at buffer refill_at oam_addr oam_data frozen_oam_row oam hit_pending fetch_addr tile
        tile_attr pattern bg_lo bg_hi attr_lo attr_hi palette);
    compare!(expected.sprites, actual.sprites, secondary used done overflow_reads zero_selected
        addr full increment y tile attr x counting lo hi flags);
    let boards = [expected, actual].map(|p| p.board.describe());
    if boards[0] != boards[1] {
        found.push(format!("board: expected {}, got {}", boards[0], boards[1]));
    }
    Some(found.join("\n  "))
}

/// Read $2002 on time with one chip and ahead of the beam with the other.
fn read_status(r: &mut Random, expected: &mut Ppu, actual: &mut Ppu) -> Result<(), String> {
    let quiet = actual.dots_to_status_change();
    let limit = if r.one_in(2) { 40 } else { 30_000 };
    let ahead = r.below(quiet.min(limit));
    (0..ahead).for_each(|_| expected.tick::<false>());
    let on_time = expected.cpu_read(0x2002);
    let early = actual.read_status_ahead(ahead);
    actual.catch_up::<false>(ahead);
    if let Some(what) = difference(expected, actual) {
        return Err(format!(
            "read $2002 {ahead} dots ahead of {quiet}\n  {what}"
        ));
    }
    if on_time != early {
        return Err(format!(
            "read ${early:02x} ahead and ${on_time:02x} on time"
        ));
    }
    Ok(())
}

/// Send a page of sprites byte by byte to one chip and at once to the other.
fn transfer(r: &mut Random, expected: &mut Ppu, actual: &mut Ppu) -> Result<(), String> {
    let (wait, step) = (r.below(40), 6);
    if actual.dots_sprites_rest() < wait + 255 * step {
        return Ok(());
    }
    let page: [u8; 256] = std::array::from_fn(|_| r.byte());
    (0..wait).for_each(|_| expected.tick::<false>());
    for (i, &byte) in page.iter().enumerate() {
        if i != 0 {
            (0..step).for_each(|_| expected.tick::<false>());
        }
        expected.cpu_write(0x2004, byte);
    }
    actual.catch_up::<false>(wait + 255 * step);
    actual.load_sprites(&page);
    difference(expected, actual).map_or(Ok(()), |what| Err(format!("sprite transfer\n  {what}")))
}

/// Run one program. Return the dots covered, or the first disagreement.
fn run(seed: u64, region: Region) -> Result<u64, String> {
    let mut r = Random::new(seed);
    let mut expected = chip(&mut r, region);
    if r.one_in(2) {
        // Arm the scanline counter of an MMC3 from the start.
        expected.board.cpu_write(0xe001, 0);
    }
    let mut actual = expected.clone();
    let mut video = false;
    let start = expected.cycles;
    for step in 0..40 {
        let access = Access::random(&mut r);
        if let Access::Output(..) = access {
            video = true;
        } else if r.one_in(12) {
            video = false;
        }
        if r.one_in(4) {
            read_status(&mut r, &mut expected, &mut actual)
                .map_err(|what| format!("seed {seed}, step {step}: {what}"))?;
        }
        if r.one_in(12) {
            transfer(&mut r, &mut expected, &mut actual)
                .map_err(|what| format!("seed {seed}, step {step}: {what}"))?;
        }
        let span = Span::random(&mut r, &expected);
        for p in [&mut expected, &mut actual] {
            access.apply(p);
        }
        let from = (expected.scanline, expected.dot);
        let (ctrl, mask, fine_x) = (expected.ctrl, expected.mask, expected.fine_x);
        let forecast = Forecast::new(&actual, span);
        let seen = if video {
            span.tick::<true>(&mut expected)
        } else {
            span.tick::<false>(&mut expected)
        };
        let dots = seen.dots;
        if video {
            actual.catch_up::<true>(dots);
        } else {
            actual.catch_up::<false>(dots);
        }
        let wrong = forecast.check(&seen).err();
        let wrong = wrong.map(|what| format!("{what}: {forecast:?}, {seen:?}"));
        if let Some(what) = difference(&expected, &actual).or(wrong) {
            return Err(format!(
                "seed {seed}, step {step}: {access:x?}, then {dots} dots from {from:?} to {:?}, \
                 ctrl ${ctrl:02x}, mask ${mask:02x}, fine x {fine_x}, video {video}\n  {what}",
                (expected.scanline, expected.dot)
            ));
        }
    }
    Ok(expected.cycles - start)
}

fn setting(name: &str, default: u64) -> u64 {
    std::env::var(name).map_or(default, |text| text.parse().expect("a number"))
}

#[test]
fn random_programs_leave_the_same_state_as_single_dots() {
    let programs = setting("PPU_PROGRAMS", 1_000);
    let first = setting("PPU_SEED", 1);
    let threads = setting("PPU_THREADS", 4);
    for region in Region::ALL {
        play(region, first, programs, threads);
    }
}

fn play(region: Region, first: u64, programs: u64, threads: u64) {
    let (next, dots) = (AtomicU64::new(first), AtomicU64::new(0));
    std::thread::scope(|scope| {
        for _ in 0..threads {
            scope.spawn(|| {
                loop {
                    let seed = next.fetch_add(1, Ordering::Relaxed);
                    if seed >= first + programs {
                        break;
                    }
                    match run(seed, region) {
                        Ok(n) => drop(dots.fetch_add(n, Ordering::Relaxed)),
                        Err(what) => panic!("{region:?} {what}"),
                    }
                }
            });
        }
    });
    println!("{programs} {region:?} programs, {dots:?} dots agree");
}
