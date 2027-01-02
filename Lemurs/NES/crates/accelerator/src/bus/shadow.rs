//! Step a scalar twin beside the event-driven engine and compare complete device
//! state where delayed work catches up, not only at the end of a picture.
//!
//! The engine calls three hooks in test builds. `video` copies the PPU one time
//! in eight that it catches up, even in the middle of an instruction.
//! `boundary` then steps the twin to the same CPU cycle. On the way, `dot`
//! compares each copy when the twin reaches the same dot.
use super::{Cycles, Devices};
use crate::{Machine, Mmc3Chip, Output, cpu::Cpu, ppu::Ppu};
use std::{
    cell::{Cell, RefCell},
    collections::VecDeque,
    fmt::Debug,
};

#[allow(dead_code)] // The listing serves the release fuzzer.
#[path = "../../examples/engine-fuzz/case/mod.rs"]
mod case;
use case::{Case, Plan};

struct Twin {
    machine: Machine,
    /// Names the seed and picture in a failure.
    label: String,
    boundaries: u64,
}

thread_local! {
    static TWIN: RefCell<Option<Twin>> = const { RefCell::new(None) };
    /// Event-driven states that the twin has yet to reach, and the next one's dot.
    static COPIES: RefCell<VecDeque<Ppu>> = const { RefCell::new(VecDeque::new()) };
    static NEXT: Cell<u64> = const { Cell::new(u64::MAX) };
    static CHECKED: Cell<u64> = const { Cell::new(0) };
}

/// The twin is out of its cell only while this module steps it.
fn watching() -> bool {
    TWIN.with(|twin| twin.try_borrow().is_ok_and(|twin| twin.is_some()))
}

/// Pick about `share` of every 256 moments by a hash of the clock, so a
/// failure repeats.
fn sampled(clock: u64, share: u64) -> bool {
    clock.wrapping_mul(0x9e37_79b9_7f4a_7c15) >> 56 < share
}

/// The event-driven PPU just caught up. Call this after any delayed advance.
pub(crate) fn video(ppu: &Ppu) {
    // A copy includes the cartridge, so keep one in eight.
    if sampled(ppu.cycles, 32) && watching() {
        COPIES.with_borrow_mut(|copies| copies.push_back(ppu.clone()));
        NEXT.set(NEXT.get().min(ppu.cycles));
    }
}

/// One dot passed on either engine. Only the scalar one answers for it.
pub(super) fn dot(bus: &Devices) {
    while !bus.event_driven && bus.ppu.cycles == NEXT.get() {
        COPIES.with_borrow_mut(|copies| {
            let mut copy = copies.pop_front().unwrap();
            if copy.board.wram.is_empty() {
                // The calm executor held cartridge RAM at that moment. The
                // comparison at the next boundary includes it again.
                copy.board.wram.clone_from(&bus.ppu.board.wram);
            }
            NEXT.set(copies.front().map_or(u64::MAX, |next| next.cycles));
            CHECKED.set(CHECKED.get() + 1);
            same("PPU after catching up", &bus.ppu, &copy);
        });
    }
}

/// The event-driven engine finished a calm window or a precise instruction.
pub(crate) fn boundary<const VIDEO: bool>(cpu: &Cpu, bus: &mut Devices) {
    if !bus.event_driven || !watching() {
        return;
    }
    TWIN.with_borrow_mut(|twin| {
        let twin = twin.as_mut().unwrap();
        // The engine can catch up before the first new dot of an instruction.
        dot(&twin.machine.bus);
        while twin.machine.bus.cycles < bus.cycles {
            twin.step::<VIDEO>()
                .unwrap_or_else(|error| panic!("only the scalar engine reports: {error}"));
        }
        assert_eq!(
            (twin.machine.bus.cycles, twin.machine.cpu),
            (bus.cycles, *cpu),
            "{}: scalar and event-driven CPU",
            twin.label
        );
        twin.boundaries += 1;
        if sampled(bus.cycles, 8) {
            twin.compare::<VIDEO>(bus);
        }
        if sampled(bus.cycles, 1) {
            // Catching up early must change nothing.
            bus.flush::<VIDEO>();
        }
    });
}

impl Twin {
    /// One scalar instruction or interrupt, as in `Machine::execute`.
    fn step<const VIDEO: bool>(&mut self) -> Result<(), String> {
        let Machine { cpu, bus } = &mut self.machine;
        let old = cpu.p;
        let interrupt = bus.interrupt();
        bus.begin(interrupt);
        if interrupt {
            cpu.interrupt(&mut Cycles::<VIDEO>(bus))?;
        } else {
            cpu.step(&mut Cycles::<VIDEO>(bus))?;
        }
        bus.end(old, cpu.p)?;
        Ok(())
    }

    /// Every field of every device, after a copy of the event-driven side settles.
    fn compare<const VIDEO: bool>(&self, event_driven: &Devices) {
        let scalar = &self.machine.bus;
        let mut copy = event_driven.clone();
        copy.flush::<VIDEO>();
        // These fields only plan when to catch up.
        copy.event_driven = false;
        copy.video_until = scalar.video_until;
        copy.sound_until = scalar.sound_until;
        copy.status = scalar.status;
        same(&self.label, scalar, &copy);
    }
}

/// Report the first line of the debug output that differs.
fn same<T: Debug + PartialEq>(label: &str, scalar: &T, event_driven: &T) {
    if scalar == event_driven {
        return;
    }
    let [a, b] = [scalar, event_driven].map(|state| format!("{state:#?}"));
    let mut field = "";
    for (x, y) in a.lines().zip(b.lines()) {
        // Arrays print one element per line. Keep the name above them.
        if x.contains(": ") {
            field = x;
        }
        assert_eq!(x, y, "{label}, field {field}");
    }
    panic!("{label}: states differ in length");
}

/// Play a case with a twin and return how often their states were compared.
fn play(seed: u64, case: &Case) -> [u64; 2] {
    let rom = case.rom();
    let [mut event_driven, machine] =
        [true, false].map(|event_driven| case.loader.load(&rom, event_driven).unwrap());
    let mut twin = Twin {
        machine,
        label: String::new(),
        boundaries: 0,
    };
    let mut stuck = false;
    for (i, step) in case.steps.iter().enumerate() {
        twin.label = format!("seed {seed}, picture {i}");
        if step.reset || stuck {
            event_driven.soft_reset();
            twin.machine.soft_reset();
        }
        let bus = &mut twin.machine.bus;
        bus.pads = step.pads;
        bus.apu.begin_frame();
        match step.output {
            Output::Full => bus.ppu.prepare_video(),
            Output::State => {}
            Output::Rows { first, end } => bus.ppu.prepare_rows(first, end),
        }
        TWIN.set(Some(twin));
        let error = event_driven.advance(step.pads, step.output).err();
        twin = TWIN.take().unwrap();
        stuck = error.is_some();
        if stuck {
            // The boundary hook never ran for the instruction that failed, nor
            // for those that a calm window ran before it.
            let mut result = Ok(());
            while result.is_ok() && twin.machine.bus.cycles < event_driven.bus.cycles {
                result = match step.output {
                    Output::State => twin.step::<false>(),
                    _ => twin.step::<true>(),
                };
            }
            assert_eq!(result.err(), error, "{}", twin.label);
        }
        // The engine catches up once more before it returns a picture.
        dot(&twin.machine.bus);
        assert_eq!(event_driven.cpu, twin.machine.cpu, "{}", twin.label);
        twin.compare::<false>(&event_driven.bus);
        assert_eq!(NEXT.get(), u64::MAX, "{}: a state had no match", twin.label);
    }
    [CHECKED.take(), twin.boundaries]
}

fn setting(name: &str, default: u64) -> u64 {
    std::env::var(name).map_or(default, |value| value.parse().expect("a number"))
}

/// Set SHADOW_SEED, SHADOW_CASES or SHADOW_FRAMES to run more programs.
#[test]
fn delayed_devices_match_a_scalar_twin_whenever_they_catch_up() {
    let first = setting("SHADOW_SEED", 1);
    let cases = setting("SHADOW_CASES", 24);
    let plan = Plan {
        frames: setting("SHADOW_FRAMES", 12) as usize,
        sound: false,
        mapper: None,
    };
    let mut checked = [0; 2];
    for seed in first..first + cases {
        let counts = play(seed, &Case::new(seed, &plan));
        for (total, count) in checked.iter_mut().zip(counts) {
            *total += count;
        }
    }
    let [states, boundaries] = checked;
    println!("{boundaries} instruction boundaries and {states} earlier states matched");
    assert!(
        states > cases,
        "the event-driven engine rarely delayed video"
    );
}
