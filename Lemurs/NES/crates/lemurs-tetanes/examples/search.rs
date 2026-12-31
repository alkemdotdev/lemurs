//! Search an original NROM controller test. No game image or save is needed.
use lemurs_nes_tetanes::Nes;
use lemurs_search::{Campaign, Goal, Legality, Model, Plan, Replay, Strategy};
use sha2::{Digest, Sha256};
use std::cell::Cell;
use std::fmt::Write as _;
use std::fs::File;
use std::io::{self, Write};

struct Taps<'a> {
    rom: Vec<u8>,
    identity: String,
    frames: &'a Cell<u64>,
}

impl<'a> Taps<'a> {
    fn new(frames: &'a Cell<u64>) -> Self {
        let mut rom = vec![0; 16 + 16384 + 8192];
        rom[..6].copy_from_slice(b"NES\x1a\x01\x01");
        #[rustfmt::skip]
        let program = [
            0xa9, 1, 0x8d, 0x16, 0x40, // $8000: raise port 1 strobe
            0xa9, 0, 0x8d, 0x16, 0x40, // latch the buttons
            0xad, 0x16, 0x40, 0x29, 1, // read A
            0xc5, 1, 0xf0, 7,          // skip if unchanged
            0x85, 1, 0xaa, 0xf0, 2,    // save A, skip increment on release
            0xe6, 0,                    // count rising edges at $00
            0x4c, 0, 0x80,              // repeat
        ];
        rom[16..16 + program.len()].copy_from_slice(&program);
        for offset in [0x3ffa, 0x3ffc, 0x3ffe] {
            rom[16 + offset..16 + offset + 2].copy_from_slice(&[0, 0x80]);
        }
        let mut identity = String::from("taps-v1/tetanes-1.0.0/ntsc/zero/");
        for byte in Sha256::digest(&rom) {
            write!(identity, "{byte:02x}").unwrap();
        }
        Self {
            rom,
            identity,
            frames,
        }
    }
}

impl Model for Taps<'_> {
    type Input = bool;
    type State = Nes;
    type Error = io::Error;

    fn identity(&self) -> &str {
        &self.identity
    }

    fn start(&self) -> io::Result<Nes> {
        Nes::new(&self.rom).map_err(io::Error::other)
    }

    fn step(&self, nes: &mut Nes, pressed: &bool) -> io::Result<Legality> {
        nes.step(u8::from(*pressed)).map_err(io::Error::other)?;
        self.frames.set(self.frames.get() + 1);
        Ok(Legality::Legal)
    }

    fn rank(&self, nes: &Nes) -> i64 {
        nes.wram()[0].into()
    }
}

const BEAM: Strategy = Strategy::Beam { width: 2 };

fn plan(strategy: Strategy) -> Plan<bool> {
    Plan {
        seed: vec![false; 5],
        actions: vec![false, true],
        goal: Goal::Maximize,
        strategy,
    }
}

type Result<T> = std::result::Result<T, Box<dyn std::error::Error>>;

fn run(strategy: Strategy, replay: Replay, checkpoint: Option<&[u8]>) -> Result<()> {
    let frames = Cell::new(0);
    let model = Taps::new(&frames);
    let mut campaign = match checkpoint {
        Some(bytes) => Campaign::resume(model, plan(strategy), bytes)?,
        None => Campaign::new(model, plan(strategy))?,
    };
    if checkpoint.is_none() {
        assert_eq!(campaign.verify()?.unwrap().score, 0);
    }
    frames.set(0);
    let before = campaign.counts().proposals;
    campaign.advance(32, replay)?;
    let steps = frames.get();
    let proposals = campaign.counts().proposals;
    assert!(campaign.exhausted());
    let best = campaign.verify()?.expect("every input earns a score");
    assert_eq!(best.inputs, [true, false, true, false, true]);
    assert_eq!(best.score, 3);
    let buttons: String = best
        .inputs
        .iter()
        .map(|a| if *a { 'A' } else { '-' })
        .collect();
    let name = match strategy {
        Strategy::HillClimb => "Hill climb".to_owned(),
        Strategy::Beam { width } => format!("Beam (width {width})"),
    };
    println!(
        "{name} {replay:?}  {} proposals  {steps} search frames  {buttons}  {} taps verified",
        proposals - before,
        best.score
    );
    Ok(())
}

fn main() -> Result<()> {
    let args: Vec<_> = std::env::args().skip(1).collect();
    match args.as_slice() {
        [] => {
            for strategy in [Strategy::HillClimb, BEAM] {
                for replay in [Replay::Cold, Replay::Shared] {
                    run(strategy, replay, None)?;
                }
            }
        }
        [op, path] if op == "save" => {
            let frames = Cell::new(0);
            let mut search = Campaign::new(Taps::new(&frames), plan(BEAM))?;
            search.advance(7, Replay::Shared)?;
            let bytes = search.checkpoint()?;
            File::create_new(path)?.write_all(&bytes)?;
            println!("Saved after 7 proposals.");
        }
        [op, path] if op == "resume" => run(BEAM, Replay::Shared, Some(&std::fs::read(path)?))?,
        _ => return Err("expected no arguments, save PATH or resume PATH".into()),
    }
    Ok(())
}

#[test]
fn both_searches_find_three_taps() -> Result<()> {
    for strategy in [Strategy::HillClimb, BEAM] {
        for replay in [Replay::Cold, Replay::Shared] {
            run(strategy, replay, None)?;
        }
    }
    Ok(())
}

#[test]
fn every_five_frame_input_matches_the_edge_count_and_a_fork() -> Result<()> {
    let frames = Cell::new(0);
    let model = Taps::new(&frames);
    for bits in 0..32 {
        let mut cold = model.start()?;
        let mut previous = 0;
        let mut expected = 0;
        for i in 0..5 {
            let pressed = (bits >> i) & 1;
            expected += u8::from(pressed == 1 && previous == 0);
            previous = pressed;

            // Run the other branch first to expose shared mutable state.
            let mut fork = cold.clone();
            let mut sibling = cold.clone();
            sibling.step(1 - pressed)?;
            fork.step(pressed)?;
            cold.step(pressed)?;
            assert_eq!(cold.wram()[0], expected, "input {bits:05b} at {i}");
            assert_eq!(cold.wram(), fork.wram(), "input {bits:05b} at {i}");
            assert!(cold.frame_buffer_raw() == fork.frame_buffer_raw());
        }
    }
    Ok(())
}
