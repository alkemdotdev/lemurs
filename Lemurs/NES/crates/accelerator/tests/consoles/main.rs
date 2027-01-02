//! The Famicom Disk System, the Vs. System and a cartridge with a keyboard as whole
//! machines, native and event-driven side by side. All disks, cartridges and the small
//! BIOS are synthetic.
//!
//! Set LITMUS_LEAN to a scratch directory to play every script on the Lean
//! console as well. Set FDS_BIOS to your own dump for one more test, because
//! this repository has no BIOS.
//!
//! ```sh
//! lake build nes-litmus
//! LITMUS_LEAN=/tmp/litmus FDS_BIOS=disksys.rom \
//!     cargo test --release -p lemurs-nes-accelerator --test consoles
//! ```
mod arcade;
#[path = "../litmus/asm.rs"]
#[allow(dead_code, reason = "these programs do not count cycles")]
mod asm;
#[path = "../litmus/cart.rs"]
#[allow(dead_code, reason = "these machines have other cartridges")]
mod cart;
mod disk;
mod image;
mod keyboard;
mod um6578;

use cart::{Run, digest, same};
use lemurs_nes_accelerator::{Machine, Options};
use std::{fmt::Write as _, fs, path::Path, process::Command};

/// Something that happens before a picture.
#[derive(Clone, Copy)]
pub enum Event {
    /// A side of the disk, or zero to eject it.
    Side(usize),
    /// Two coin slots and the service button.
    Panel([bool; 2], bool),
    Switches(u8),
}

#[derive(Clone, Default)]
pub struct Step {
    pub pads: [u8; 2],
    pub events: Vec<Event>,
}

/// A machine as files that Lean can read, and the script to play on it.
pub struct Scenario {
    pub name: &'static str,
    /// The extension and the contents of each file.
    pub files: Vec<(&'static str, Vec<u8>)>,
    pub script: Vec<Step>,
}

fn happen(machine: &mut Machine, event: Event) {
    match event {
        Event::Side(side) => machine.insert_side(side).unwrap(),
        Event::Panel(coins, service) => machine.set_panel(coins, service),
        Event::Switches(switches) => machine.set_switches(switches),
    }
}

fn play(machine: &mut Machine, script: &[Step]) -> Run {
    let mut viewer = cart::Viewer::default();
    let pictures = script.iter().map(|step| {
        for &event in &step.events {
            happen(machine, event);
        }
        let picture = cart::Picture {
            pads: step.pads,
            reset: false,
            output: lemurs_nes_accelerator::Output::Full,
        };
        viewer.picture(machine, &picture)
    });
    pictures.collect()
}

/// Play on both engines. Return the machine after the script.
pub fn check_engines(
    scenario: &Scenario,
    [mut native, mut event_driven]: [Machine; 2],
) -> (Run, Machine) {
    let run = play(&mut native, &scenario.script);
    let other = play(&mut event_driven, &scenario.script);
    same(scenario.name, &run, &other).unwrap();
    if native.disk_sides() != 0 {
        assert!(
            native.disk_image() == event_driven.disk_image(),
            "the engines wrote different disks"
        );
    }
    (run, native)
}

/// The same, and on Lean if asked.
pub fn check(scenario: &Scenario, machines: [Machine; 2]) -> (Run, Machine) {
    let (run, machine) = check_engines(scenario, machines);
    if let Some(dir) = std::env::var_os("LITMUS_LEAN") {
        compare_with_lean(
            &Path::new(&dir).join(scenario.name),
            scenario,
            &run,
            &machine,
        );
    }
    (run, machine)
}

fn compare_with_lean(dir: &Path, scenario: &Scenario, run: &Run, machine: &Machine) {
    fs::create_dir_all(dir).unwrap();
    for (extension, bytes) in &scenario.files {
        fs::write(dir.join(format!("{}.{extension}", scenario.name)), bytes).unwrap();
    }
    let mut script = String::new();
    for step in &scenario.script {
        write!(script, "{} {}", step.pads[0], step.pads[1]).unwrap();
        for event in &step.events {
            match event {
                Event::Side(side) => write!(script, " s{side}").unwrap(),
                Event::Switches(switches) => write!(script, " d{switches}").unwrap(),
                Event::Panel([one, two], service) => {
                    let lines = 32 * u8::from(*one) + 64 * u8::from(*two) + 4 * u8::from(*service);
                    write!(script, " p{lines}").unwrap();
                }
            }
        }
        script.push('\n');
    }
    fs::write(dir.join(format!("{}.script", scenario.name)), script).unwrap();
    let root = Path::new(env!("CARGO_MANIFEST_DIR")).join("../../../..");
    let output = Command::new(root.join(".lake/build/bin/nes-litmus"))
        .arg(dir)
        .output()
        .expect("run `lake build nes-litmus` first");
    assert!(output.status.success(), "{output:?}");
    let lean = String::from_utf8(output.stdout).unwrap();
    let mut expected = lean.lines();
    for (i, seen) in run.iter().enumerate() {
        let found = seen.as_ref().unwrap().line(scenario.name, i + 1);
        assert_eq!(
            expected.next(),
            Some(found.as_str()),
            "Lean first, then Rust"
        );
    }
    if machine.disk_sides() != 0 {
        let disk = digest(&machine.disk_image().unwrap());
        assert_eq!(
            expected.next(),
            Some(format!("{} disk {disk}", scenario.name).as_str())
        );
    }
    println!("{}: Lean agrees on {} pictures", scenario.name, run.len());
}

/// The program reads the save and counts its starts there.
#[test]
fn a_save_survives_until_the_next_session() {
    // LDA $6000, STA $10, INC $6001, wait
    let code = [0xad, 0, 0x60, 0x85, 0x10, 0xee, 1, 0x60, 0x4c, 8, 0x80];
    let image = |flags: u8| {
        let mut rom = b"NES\x1a\x02\x01".to_vec();
        rom.push(flags);
        rom.resize(16, 0);
        rom.extend(code);
        rom.resize(16 + 0x7ffc, 0);
        rom.extend([0, 0x80, 0, 0x80]);
        rom.resize(16 + 0x8000 + 0x2000, 0);
        rom
    };
    for event_driven in [false, true] {
        let options = Options {
            event_driven,
            ..Options::default()
        };
        let mut first = Machine::load_with(&image(2), &options).unwrap();
        first.save_ram_mut()[0] = 0x5a;
        first.run_frame([0; 2]).unwrap();
        assert_eq!((first.ram()[0x10], first.save_ram()[1]), (0x5a, 1));
        let stored = first.save_ram().to_vec();
        let mut second = Machine::load_with(&image(2), &options).unwrap();
        second.save_ram_mut().copy_from_slice(&stored);
        second.run_frame([0; 2]).unwrap();
        assert_eq!((second.ram()[0x10], second.save_ram()[1]), (0x5a, 2));
        let mut without = Machine::load_with(&image(0), &options).unwrap();
        assert!(!without.has_battery() && without.save_ram_mut().is_empty());
    }
}
