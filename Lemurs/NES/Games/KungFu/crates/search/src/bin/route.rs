//! Observe Game A transitions without enforcing a route or grading a finish.
//! Play and rescue are changes in RAM, earlier than the corresponding pictures.
#![forbid(unsafe_code)]

use lemurs_nes_accelerator::{Machine, Output};
use lemurs_nes_cartridge::Cartridge;
use lemurs_nes_kungfu_search::{MAX_BYTES, decode};
use serde_json::{Value, json};
use sha2::{Digest, Sha256};
use std::{env, fs::File, io::Read, path::Path};

#[derive(Clone, Copy)]
struct Sample {
    mode: u8,
    floor: u16,
    lives: u8,
    boss: u8,
    x: u16,
    fraction: u8,
    health: u8,
    phase: u8,
    timer: i32,
    actor: u8,
}

impl Sample {
    fn read(ram: &[u8; 2048]) -> Self {
        Self {
            mode: ram[0x51],
            floor: u16::from(ram[0x5f]) + 1,
            lives: ram[0x5c],
            boss: ram[0x4a5],
            x: u16::from_le_bytes([ram[0xd4], ram[0xe5]]),
            fraction: ram[0x49e],
            health: ram[0x4a6],
            phase: ram[0x20],
            timer: ram[0x390..0x394]
                .iter()
                .fold(0, |n, &digit| 10 * n + i32::from(digit)),
            actor: ram[0x49d],
        }
    }

    fn event(self, frame: usize, kind: &str) -> Value {
        json!({
            "frame": frame, "kind": kind, "floor": self.floor, "x": self.x,
            "fraction": self.fraction, "health": self.health, "phase": self.phase,
            "timer": self.timer, "actor": self.actor,
        })
    }

    // Measure both directions toward a left exit. Keep the walk fraction
    // unchanged when reflecting an even floor.
    fn oriented_x(self) -> i32 {
        let x = i32::from(self.x);
        if self.floor.is_multiple_of(2) {
            1792 - x
        } else {
            x
        }
    }

    fn position(self) -> i32 {
        256 * self.oriented_x() - i32::from(self.fraction)
    }

    fn motion_ok(self, next: Self, stairs: bool) -> bool {
        // At the exit, a full step must be able to attempt x = 79.
        let target = if stairs { 79 * 256 } else { next.position() };
        self.position() - target <= 288
    }
}

#[derive(Default)]
struct Route {
    events: Vec<Value>,
    rescued: bool,
    ready: Option<usize>,
    clock_rows: usize,
    motion_steps: usize,
    violations: Vec<Value>,
}

impl Route {
    fn observe(&mut self, frame: usize, previous: Option<Sample>, now: Sample, start: bool) {
        // FM2 can press Start on frame 1, before we have a pair to compare.
        if start && (now.mode, now.floor, now.lives) != (1, 1, 3) {
            let mut violation = now.event(frame, "start");
            violation["mode"] = json!(now.mode);
            violation["lives"] = json!(now.lives);
            self.violations.push(violation);
        }
        let Some(old) = previous else { return };
        let load = now.floor != old.floor;
        let loss = now.lives < old.lives;
        let play = now.mode == 2 && old.mode != 2;
        let boss = now.mode == 2 && old.boss <= 48 && now.boss >= 240;
        let stairs = now.mode == 3 && old.mode != 3;
        for (kind, changed) in [
            ("load", load),
            ("loss", loss),
            ("play", play),
            ("boss", boss),
            ("stairs", stairs),
            ("rescue", now.mode == 6 && old.mode != 6),
        ] {
            if changed {
                self.events.push(now.event(frame, kind));
            }
        }

        // Keep later loops in the event stream. Only test the first rescue route.
        self.rescued |= now.mode == 6;
        if self.rescued {
            return;
        }
        // Test each play interval independently, even if no boss edge appears.
        // The predicted first blank READY picture defines t = 0.
        if play {
            self.ready = Some(frame + 1);
        } else if load || loss || (now.mode != 2 && !stairs) {
            self.ready = None;
        } else if let Some(ready) = self.ready {
            let t = (frame - ready) as i32;
            self.clock_rows += 1;
            if t == 0
                && (now.oriented_x(), now.fraction) != (1663, 64)
                && !self.reported("entrance")
            {
                self.violations.push(now.event(frame, "entrance"));
            }
            for (kind, actual, expected) in [
                ("timer", now.timer, (2000 - 4 * (t + 1) / 13).max(0)),
                ("phase", i32::from(now.phase), (9 - t).rem_euclid(11)),
            ] {
                if actual != expected && !self.reported(kind) {
                    let mut violation = now.event(frame, kind);
                    violation["expected"] = json!(expected);
                    self.violations.push(violation);
                }
            }
            if t > 0 {
                self.motion_steps += 1;
                if !old.motion_ok(now, stairs) {
                    self.report_step("motion", frame, old, now);
                }
            }
            if stairs {
                // The attempted position and the resulting position can differ.
                if now.oriented_x() != 80 {
                    self.report_step("clamp", frame, old, now);
                }
                self.ready = None;
            }
        }
    }

    fn reported(&self, kind: &str) -> bool {
        self.violations.iter().any(|v| v["kind"] == kind)
    }

    fn report_step(&mut self, kind: &str, frame: usize, old: Sample, now: Sample) {
        if !self.reported(kind) {
            let mut violation = now.event(frame, kind);
            violation["previousX"] = json!(old.x);
            violation["previousFraction"] = json!(old.fraction);
            self.violations.push(violation);
        }
    }
}

fn main() -> Result<(), Box<dyn std::error::Error>> {
    let args: Vec<_> = env::args_os().skip(1).collect();
    let [image, movie] = args.as_slice() else {
        return Err("usage: route ROM MOVIE".into());
    };
    let id: Cartridge = serde_json::from_str(include_str!("../../../../cartridge.json"))?;
    let rom = id.load(Path::new(image))?;
    let mut bytes = Vec::new();
    File::open(movie)?
        .take(MAX_BYTES + 1)
        .read_to_end(&mut bytes)?;
    if bytes.len() as u64 > MAX_BYTES {
        return Err("recording exceeds 32 MiB".into());
    }
    let format = Path::new(movie)
        .extension()
        .and_then(|e| e.to_str())
        .unwrap_or("");
    let (startup, pads) = decode(format, &bytes)?;
    let mut machine = Machine::load_with_ports(&rom, true, true)?;
    let mut previous = None;
    for _ in 0..startup {
        previous = Some(Sample::read(machine.advance([0, 0], Output::State)?.ram));
    }
    let through = pads.len() + 1200;
    let mut route = Route::default();
    let mut started = false;
    for frame in 1..=through {
        let pad = pads.get(frame - 1).copied().unwrap_or(0);
        let ram = machine
            .advance([pad, 0], Output::State)
            .map_err(|e| format!("frame {frame}: {e}"))?
            .ram;
        let now = Sample::read(ram);
        let start = pad == 8;
        started |= start;
        if started {
            route.observe(frame, previous, now, start);
        }
        previous = Some(now);
    }
    let report = json!({
        "inputSha256": hex::encode(Sha256::digest(&bytes)),
        "startup": startup, "through": through, "events": route.events,
        "clockRows": route.clock_rows, "motionSteps": route.motion_steps,
        "violations": route.violations,
    });
    println!("{report}");
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;

    fn observe(samples: &[Sample]) -> Route {
        let mut route = Route::default();
        for (i, pair) in samples.windows(2).enumerate() {
            route.observe(i + 2, Some(pair[0]), pair[1], false);
        }
        route
    }

    #[test]
    fn missed_start_without_a_previous_row_still_reports_later_events() {
        let mut route = Route::default();
        let title = Sample::read(&[0; 2048]);
        route.observe(1, None, title, true);
        route.observe(2, Some(title), Sample { mode: 2, ..title }, false);
        assert_eq!(route.violations.len(), 1);
        assert_eq!(route.violations[0]["kind"], "start");
        assert_eq!(route.violations[0]["frame"], 1);
        assert_eq!(route.events[0]["kind"], "play");
    }

    #[test]
    fn preserve_jumps_losses_and_stairs_without_a_knockout() {
        let initial = Sample {
            lives: 3,
            ..Sample::read(&[0; 2048])
        };
        let play = Sample {
            floor: 3,
            mode: 2,
            timer: 2000,
            ..initial
        };
        let ready = Sample {
            phase: 9,
            x: 81,
            fraction: 224,
            ..play
        };
        let stairs = Sample {
            mode: 3,
            phase: 8,
            x: 84,
            ..ready
        };
        let rescue = Sample { mode: 6, ..stairs };
        let restart = Sample {
            lives: 2,
            mode: 2,
            ..initial
        };
        let route = observe(&[initial, play, ready, stairs, rescue, restart, restart]);
        let kinds: Vec<_> = route
            .events
            .iter()
            .map(|e| e["kind"].as_str().unwrap())
            .collect();
        assert_eq!(
            kinds,
            ["load", "play", "stairs", "rescue", "load", "loss", "play"]
        );
        assert_eq!((route.clock_rows, route.motion_steps), (2, 1));
        assert_eq!(route.violations.len(), 2);
        assert_eq!(route.violations[0]["kind"], "entrance");
        assert_eq!(
            route.violations[1],
            json!({
                "frame": 4, "kind": "clamp", "floor": 3, "x": 84, "fraction": 224,
                "health": 0, "phase": 8, "timer": 2000, "actor": 0,
                "previousX": 81, "previousFraction": 224,
            })
        );
    }

    #[test]
    fn check_both_directions_at_the_carry_boundary() {
        for (floor, x, exit) in [(3, 81, 80), (4, 1711, 1712)] {
            let mut old = Sample {
                floor,
                x,
                fraction: 224,
                ..Sample::read(&[0; 2048])
            };
            let mut next = Sample {
                x: exit,
                fraction: 0,
                ..old
            };
            assert!(old.motion_ok(next, true));
            old.fraction = 223;
            assert!(!old.motion_ok(next, true));
            old.fraction = 0;
            next.fraction = 32;
            assert!(old.motion_ok(next, false));
            next.fraction = 33;
            assert!(!old.motion_ok(next, false));
        }
    }

    #[test]
    fn report_first_bad_clock_and_motion_rows_without_stopping() {
        let initial = Sample::read(&[0; 2048]);
        let play = Sample {
            mode: 2,
            boss: 48,
            ..initial
        };
        let ready = Sample {
            timer: 2000,
            phase: 9,
            x: 1663,
            fraction: 64,
            ..play
        };
        let bad = Sample {
            boss: 240,
            x: 1661,
            timer: 1999,
            ..ready
        };
        let route = observe(&[initial, play, ready, bad, bad]);
        assert_eq!(route.events[1]["kind"], "boss");
        assert_eq!((route.clock_rows, route.motion_steps), (3, 2));
        assert_eq!(route.violations.len(), 3);
        assert!(route.violations.iter().all(|v| v["frame"] == 4));
        assert_eq!(route.violations[0]["expected"], 2000);
        assert_eq!(route.violations[1]["expected"], 8);
        assert_eq!(route.violations[2]["kind"], "motion");
    }
}
