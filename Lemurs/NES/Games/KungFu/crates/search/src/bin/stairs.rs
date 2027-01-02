//! Rank one-frame edits by the next floor load. Always use the video judge for a finish.
//! The forecast discards a branch at the stairs and returns only a time, never a state.
#![forbid(unsafe_code)]

#[path = "stairs/clock.rs"]
mod clock;
use clock::Entry;
use lemurs_nes_accelerator::{Machine, Output};
use lemurs_nes_kungfu_search::{STARTUP_PICTURES, legal_mask, load};
use std::{env, path::Path};

const USAGE: &str = "stairs ROM MOVIE EDIT_ROW THROUGH (replay|forecast|verify)";
type Ram = [u8; 2048];

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
enum Mode {
    Replay,
    Forecast,
    Verify,
}

#[derive(Debug, Clone, Copy)]
struct Window {
    first: usize,
    last: usize,
    floor: u8,
    mode: Mode,
}

fn advance(machine: &mut Machine, row: usize, pad: u8) -> Result<&Ram, String> {
    machine
        .advance([pad, 0], Output::State)
        .map(|frame| frame.ram)
        .map_err(|error| format!("row {row}: {error}"))
}

#[derive(Debug, Default)]
struct Observation {
    stairs: Option<usize>,
    forecast: Option<usize>,
    load: Option<usize>,
    loss: Option<usize>,
    last: usize,
}
impl Observation {
    fn outcome(&self) -> &'static str {
        match (self.loss, self.load, self.forecast) {
            (Some(_), _, _) => "loss",
            (None, Some(_), Some(_)) => "verified",
            (None, Some(_), None) => "replay",
            (None, None, Some(_)) => "forecast",
            _ => "unresolved",
        }
    }
    fn check(&self, mask: u8) -> Result<(), String> {
        if let Some(predicted) = self.forecast
            && self.load != Some(predicted)
        {
            return Err(format!(
                "mask {mask}, stairs on row {}: predicted load on row {predicted}, observed {:?} by row {}, life loss {:?}",
                self.stairs.unwrap_or_default(),
                self.load,
                self.last,
                self.loss
            ));
        }
        Ok(())
    }
}

// Do not assume that all branches have ordinary exits. Keep simulating when
// the stair state is unusual or its predicted load lies outside the window.
fn observe(mut machine: Machine, pads: &[u8], w: Window, mask: u8) -> Result<Observation, String> {
    let mut result = Observation::default();
    let mut lives = machine.ram()[0x5c];
    let mut previous = 2;
    for row in w.first..=w.last {
        let pad = if row == w.first {
            mask
        } else {
            pads.get(row - 1).copied().unwrap_or(0)
        };
        let ram = advance(&mut machine, row, pad)?;
        result.last = row;
        if ram[0x5c] < lives {
            result.loss = Some(row);
            break;
        }
        lives = ram[0x5c];
        if ram[0x5f] != w.floor {
            if (ram[0x5f], ram[0x51]) != (w.floor + 1, 1) || result.stairs.is_none() {
                return Err(format!(
                    "mask {mask}, row {row}: unexpected transition to floor index {} in mode {}",
                    ram[0x5f], ram[0x51]
                ));
            }
            result.load = Some(row);
            break;
        }
        if previous == 2 && ram[0x51] == 3 && result.stairs.is_none() {
            result.stairs = Some(row);
            if w.mode != Mode::Replay {
                result.forecast = Entry::read(ram)
                    .map(|e| row + e.load_after())
                    .filter(|&f| f <= w.last);
                if w.mode == Mode::Forecast && result.forecast.is_some() {
                    return Ok(result);
                }
            }
        }
        previous = ram[0x51];
    }
    result.check(mask)?;
    Ok(result)
}

fn masks(seed: u8) -> impl Iterator<Item = u8> {
    std::iter::once(seed).chain((0..=255).filter(move |&p| p != seed && legal_mask(p)))
}

fn run(args: &[String]) -> Result<(), String> {
    let [rom, movie, first, last, mode] = args else {
        return Err(USAGE.into());
    };
    let mode = match mode.as_str() {
        "replay" => Mode::Replay,
        "forecast" => Mode::Forecast,
        "verify" => Mode::Verify,
        _ => return Err(USAGE.into()),
    };
    let first: usize = first.parse().map_err(|_| USAGE)?;
    let last: usize = last.parse().map_err(|_| USAGE)?;
    let (image, pads) = load(Path::new(rom), Path::new(movie))?;
    if !(2..=pads.len()).contains(&first)
        || !(first..=lemurs_nes_movie::MAX_FRAMES).contains(&last)
        || !pads[..first - 1].contains(&8)
        || !legal_mask(pads[first - 1])
    {
        return Err("edit one recorded row after Start, through a row at or after the edit (at most 1,000,000)".into());
    }
    let mut machine = Machine::load_with_ports(&image, true, true)?;
    for _ in 0..STARTUP_PICTURES {
        advance(&mut machine, 0, 0)?;
    }
    for (i, &p) in pads[..first - 1].iter().enumerate() {
        advance(&mut machine, i + 1, p)?;
    }
    let initial = machine.ram();
    let floor = initial[0x5f];
    if (initial[0x50], initial[0x51]) != (1, 2) || floor >= 4 {
        return Err("start the trial during play on floors 1 through 4".into());
    }
    let mut steps = 0;
    let mut output = Vec::new();
    for (id, mask) in masks(pads[first - 1]).enumerate() {
        // Keep the seed as an observed calibration even in forecast mode.
        let m = if id == 0 && mode == Mode::Forecast {
            Mode::Verify
        } else {
            mode
        };
        let trial = observe(
            machine.clone(),
            &pads,
            Window {
                first,
                last,
                floor,
                mode: m,
            },
            mask,
        )?;
        steps += trial.last - first + 1;
        output.push((mask, trial));
    }
    println!("id,mask,stairs,forecast,load,loss,through,outcome");
    for (id, (mask, t)) in output.iter().enumerate() {
        let field = |x: Option<usize>| x.map(|i| i.to_string()).unwrap_or_default();
        println!(
            "{id},{mask},{},{},{},{},{},{}",
            field(t.stairs),
            field(t.forecast),
            field(t.load),
            field(t.loss),
            t.last,
            t.outcome()
        );
    }
    eprintln!(
        "{} prefix frames including startup, {steps} branch frames across {} trials",
        first - 1 + STARTUP_PICTURES,
        output.len()
    );
    Ok(())
}

fn main() {
    if let Err(message) = run(&env::args().skip(1).collect::<Vec<_>>()) {
        eprintln!("{message}");
        std::process::exit(1);
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn each_legal_input_once_with_the_control_first() {
        for current in (0..=255).filter(|&p| legal_mask(p)) {
            let mut edits = masks(current).collect::<Vec<_>>();
            assert_eq!(edits[0], current);
            assert_eq!(edits.len(), 36);
            edits.sort_unstable();
            edits.dedup();
            assert_eq!(edits.len(), 36);
        }
    }
    #[test]
    fn reject_mismatches_including_missing_load() {
        let mut t = Observation {
            stairs: Some(7529),
            forecast: Some(8444),
            last: 8445,
            ..Observation::default()
        };
        assert!(t.check(64).is_err());
        t.load = Some(8445);
        assert!(t.check(64).unwrap_err().contains("8445"));
        t.load = Some(8444);
        assert_eq!(t.check(64), Ok(()));
    }
}
