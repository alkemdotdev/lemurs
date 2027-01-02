// Compiled beside the scalar accelerator by check.py. No CPU or game patches.
use std::io::Read;
type Ram = [u8; 2048];

// Only the isolated US comparison routine runs on this bus. Its reads
// are from fixed NROM or work RAM and its only writes are to RAM.
struct Isolated<'a> {
    prg: &'a [u8],
    ram: Ram,
}
impl cpu::Bus for Isolated<'_> {
    fn read(&mut self, addr: u16) -> u8 {
        match addr {
            0..=0x7ff => self.ram[addr as usize],
            0x8000.. => self.prg[addr as usize - 0x8000],
            _ => panic!("unexpected read at ${addr:04X}"),
        }
    }
    fn write(&mut self, addr: u16, value: u8) {
        self.ram[usize::from(addr)] = value;
    }
    fn pending_nmi(&self) -> bool {
        false
    }
}

// Distinct world coordinates, facing directions and types reveal a wrong
// store even when the two screen bytes tie. These are synthetic inputs.
fn compare(prg: &[u8]) -> Result<(), String> {
    let mut b = Isolated {
        prg,
        ram: [0; 2048],
    };
    for d in 0..5 {
        let mut initial = [0; 2048];
        initial[0x39c] = d as u8;
        initial[0x8c] = 6;
        initial[0x87 + d] = 8;
        initial[0xc5] = 1;
        initial[0xd3] = 0x10;
        initial[0xe4] = 6;
        initial[0xce + d] = 0x40;
        initial[0xdf + d] = 5;
        for low in 0..=255 {
            for other in 0..=255 {
                initial[0x93] = low;
                initial[0x8e + d] = other;
                b.ram = initial;
                let mut cpu = Cpu {
                    pc: 0xd9e7,
                    sp: 0xfd,
                    a: 0,
                    x: 0,
                    y: 0,
                    p: 0x24,
                };
                for _ in 0..32 {
                    if cpu.pc == 0xd9f3 {
                        break;
                    }
                    cpu.step(&mut b)?;
                }
                let mut expected = initial;
                if other >= low {
                    for base in [0xc0, 0xce, 0xdf] {
                        expected.swap(base + 5, base + d);
                    }
                }
                // $02–04 are scratch and the nested call uses two stack bytes.
                if cpu.pc != 0xd9f3
                    || cpu.sp != 0xfd
                    || cpu.x as usize != d
                    || b.ram[..2] != expected[..2]
                    || b.ram[5..0x1fc] != expected[5..0x1fc]
                    || b.ram[0x1fe..] != expected[0x1fe..]
                {
                    return Err(format!(
                        "slot {d}, screen X {low}/{other}, PC ${:04X}: expected $D9F3 and swap = {}",
                        cpu.pc,
                        other >= low
                    ));
                }
            }
        }
    }
    println!("327,680 isolated comparisons through $D9F3 passed across slots 0–4.");
    Ok(())
}

fn world(r: &Ram, i: usize) -> i32 {
    i32::from(u16::from_le_bytes([r[0xce + i], r[0xdf + i]]))
}

fn screen(r: &Ram, i: usize) -> i32 {
    world(r, i) - i32::from(u16::from_le_bytes([r[0x12], r[0x65]]))
}

#[derive(Clone, Copy, PartialEq, Eq, Debug)]
enum Trial {
    Pass,
    Miss,
    Right,
    Reverse,
}

impl Trial {
    fn long_offset(self) -> bool {
        matches!(self, Self::Pass | Self::Miss)
    }
    fn last(self) -> usize {
        match self {
            Self::Pass | Self::Miss => 11833,
            Self::Right => 12164,
            Self::Reverse => 11899,
        }
    }
}

#[derive(Default)]
struct Check {
    stairs: Option<usize>,
    previous: Option<(i32, i32)>,
    range_set: usize,
    first: usize,
    longest: usize,
    largest_gap: i32,
    swaps: usize,
    comparisons: usize,
    stale: usize,
    end: usize,
    moved: usize,
    pixels: i32,
}

// The CPU has already handled the walk and may have updated the double.
// The comparison uses both screen bytes from the prior completed picture.
impl Check {
    fn visit(
        &mut self,
        trial: Trial,
        row: usize,
        pc: u16,
        prior: &Ram,
        r: &Ram,
    ) -> Result<(), String> {
        let fail = |s: &str| format!("row {row}, PC ${pc:04X}: {s}");
        let d = usize::from(r[0x39c]);
        let slot = if trial.long_offset() { 2 } else { 3 };
        let flip = trial == Trial::Pass && row == 11833;
        match pc {
            0xa706 => {
                let actor = (r[0x8c], r[0x85], r[0x7e], r[0x4a5], world(r, 5));
                let thomas = (r[0x5f], r[0x51], world(r, 6), r[0x4a6], r[0x5c]);
                if self.stairs.is_some()
                    || trial != Trial::Pass
                    || row != 12337
                    || actor != (6, 1, 1, 48, 1471)
                    || thomas != (3, 2, 1712, 37, 4)
                    || r[0x39b] != 0
                {
                    return Err(fail(&format!(
                        "unexpected entry, Wizard {actor:?}, Thomas {thomas:?}"
                    )));
                }
                self.stairs = Some(row);
                println!(
                    "Frame {row} at $A706: Thomas x = 1712, 37 HP, 4 lives. Wizard active at x = 1471 with 48 HP."
                );
            }

            0xda1f => {
                let gap = (world(prior, 5) - world(prior, 6)).abs();
                if r[0xa4] != 1 || r[0x4e1] >= 64 || i32::from(r[0x4e1]) + 1 != gap {
                    return Err(fail(&format!(
                        "range flag set at page {}, distance byte {}, prior gap {gap}",
                        r[0xa4], r[0x4e1]
                    )));
                }
                self.range_set = row;
            }
            0xd1d6 => {
                if self.range_set == 0 || r[0x39d] != 1 {
                    return Err(fail("range flag missing"));
                }
                let age = row - self.range_set;
                let gap = (world(r, 5) - world(r, 6)).abs();
                self.longest = self.longest.max(age);
                self.largest_gap = self.largest_gap.max(gap);
                if matches!(row, 11454 | 11496 | 11521 | 11563 | 11595) {
                    println!(
                        "Frame {row}: range flag age {age} frames, gap {gap} px, distance byte {}, dismissal timer {}.",
                        r[0x4e1], r[0x38]
                    );
                }
            }
            0xd9bf => {
                let expected = match self.swaps {
                    0 => {
                        if trial.long_offset() {
                            11495
                        } else {
                            11562
                        }
                    }
                    1 => self.first,
                    2 if trial == Trial::Pass => 11833,
                    _ => 0,
                };
                if row != expected {
                    return Err(fail(&format!("expected swap on row {expected}")));
                }
                self.swaps += 1;
            }
            0xd9e7 => {
                if self.comparisons == 0 {
                    self.first = row;
                }
                if row != self.first + self.comparisons {
                    return Err(fail("nonconsecutive dismissal checks"));
                }
                if r[0x5c] != 4 || r[0x5f] != 3 || r[0x51] != 2 || r[0x4a6] > 48 {
                    return Err(fail("expected Thomas alive on floor 4"));
                }
                let offset = if trial.long_offset() { 95 } else { 40 };
                if d != slot
                    || (r[0x8c], r[0x87 + d], r[0x7d], r[0x39f], r[0x4a5]) != (6, 8, 8, offset, 48)
                {
                    return Err(fail(&format!(
                        "expected live pair in slots 5 and {slot} with offset {offset}"
                    )));
                }
                for i in [5, d] {
                    let x = screen(prior, i);
                    let projected = (x as u8, ((x >> 8) + 1) as u8);
                    let measured = (r[0x8e + i], r[0x9f + i]);
                    if measured != projected || measured != (prior[0x8e + i], prior[0x9f + i]) {
                        return Err(fail(&format!(
                            "slot {i} previous screen x = {x}, expected {projected:?}, got {measured:?}"
                        )));
                    }
                }
                let w = world(r, 5);
                let b = world(r, d);
                let swap = r[0x8e + d] >= r[0x93];
                if (swap != (b >= w)) != flip {
                    return Err(fail("unexpected low-byte ordering relative to world X"));
                }
                self.previous = Some(if swap { (b, w) } else { (w, b) });
                if trial.long_offset() && row == 11803 {
                    let expected = if trial == Trial::Pass {
                        (1182, 96)
                    } else {
                        (1183, 64)
                    };
                    if (world(r, 6), r[0x49e]) != expected {
                        return Err(fail(&format!("expected starting X/fraction {expected:?}")));
                    }
                }
                if trial.long_offset() && row == 11833 {
                    let observed = (
                        world(prior, 6),
                        screen(prior, 5),
                        r[0x93],
                        r[0x8e + d],
                        w,
                        b,
                    );
                    let expected = if flip {
                        (1149, 256, 0, 100, 1277, 1121)
                    } else {
                        (1151, 255, 255, 98, 1278, 1121)
                    };
                    if observed != expected {
                        return Err(fail(&format!(
                            "last comparison expected {expected:?}, saw {observed:?}"
                        )));
                    }
                }
                if self.comparisons != 0 {
                    let distance = (world(prior, 6) - world(r, 6)).abs();
                    self.pixels += distance;
                    self.moved += usize::from(distance != 0);
                }
                if self.comparisons == 0 || self.comparisons == 30 {
                    println!(
                        "Frame {row}: screen X {}/{}, current X minus scroll {}/{}, world X Thomas {}, Wizard {w}, double {b}.",
                        r[0x93],
                        r[0x8e + d],
                        screen(r, 5),
                        screen(r, d),
                        world(r, 6)
                    );
                }
                self.comparisons += 1;
                self.stale += usize::from([5, d].iter().any(|&i| screen(prior, i) != screen(r, i)));
            }
            0xd9f3 => {
                if d != slot
                    || self.previous.take() != Some((world(r, 5), world(r, d)))
                    || r[0xc5] != u8::from(flip)
                    || r[0xc0 + d] != u8::from(!flip)
                {
                    return Err(fail("wrong world positions or facing after the comparison"));
                }
            }
            0xda02 => {
                if d != slot
                    || r[0x87 + d] != 0
                    || r[0x8c] != 6
                    || r[0x4a5] != 48
                    || row != self.first + 30
                {
                    return Err(fail("expected only the double removed at comparison 31"));
                }
                self.end = row;
            }
            _ => {}
        }
        Ok(())
    }
}

fn replay(rom: &[u8], pads: &[u8], trial: Trial) -> Result<(), String> {
    println!("Trial {trial:?}");
    let mut control = Machine::load_with_ports(rom, true, true)?;
    // A fast run from cold boot supplies a checkpoint for the scalar replay.
    // Compare every RAM byte at the end of each remaining controller row.
    const PREFIX: usize = 11400;
    let (prefix, suffix) = pads.split_at(PREFIX);
    for pad in [0, 0].into_iter().chain(prefix.iter().copied()) {
        control.advance([pad, 0], Output::State)?;
    }
    let mut traced = control.clone();
    let mut check = Check::default();
    for (i, &pad) in suffix.iter().enumerate() {
        let row = PREFIX + 1 + i;
        let frame = control.advance([pad, 0], Output::State)?;
        let prior = *traced.ram();
        traced.bus.apu.begin_frame();
        traced.bus.pads = [pad, 0];
        let done = traced.bus.completed() + 1;
        for _ in 0..16000 {
            let interrupt = traced.bus.interrupt();
            if !interrupt
                && matches!(
                    traced.cpu.pc,
                    0xa706 | 0xda1f | 0xd1d6 | 0xd9bf | 0xd9e7 | 0xd9f3 | 0xda02
                )
            {
                check.visit(trial, row, traced.cpu.pc, &prior, traced.ram())?;
            }
            let Machine { cpu, bus, .. } = &mut traced;
            let enters = !interrupt && cpu.pc == 0xa706;
            let old = cpu.p;
            bus.begin(interrupt);
            if interrupt {
                cpu.interrupt(&mut Cycles::<false>(bus))?;
            } else {
                cpu.step(&mut Cycles::<false>(bus))?;
            }
            // Both accelerator versions signal transfer failure through bus.fault.
            let _ = bus.end(old, cpu.p);
            if bus.fault {
                return Err(format!("DMA fault at row {row}"));
            }
            let completed = bus.completed() == done;
            if enters {
                let next = traced.cpu.pc;
                let r = traced.ram();
                if (next, r[0x51], r[0x85], r[0x8c], r[0x4a5], world(r, 5))
                    != (0xa708, 3, 1, 6, 48, 1471)
                {
                    return Err(format!(
                        "row {row} after $A706: expected $A708 in stair mode with live Wizard, got PC ${next:04X}, mode {}, state {}, type {}, HP {}, X {}",
                        r[0x51],
                        r[0x85],
                        r[0x8c],
                        r[0x4a5],
                        world(r, 5)
                    ));
                }
            }
            if completed {
                break;
            }
        }
        if traced.bus.completed() != done {
            return Err(format!("missing picture at row {row}"));
        }
        traced.bus.flush::<false>();
        let current = traced.ram();
        if trial.long_offset() {
            if current[0x7e] == 0
                || current[0x85] == 0
                || current[0x8c] != 6
                || current[0x4a5] != 48
                || current[0x5c] != 4
                || current[0x5f] != 3
            {
                return Err(format!(
                    "row {row}: floor 4, active Wizard or life count changed"
                ));
            }
            if trial == Trial::Miss && (current[0x4a6] == 255) != (row >= 12231) {
                return Err(format!(
                    "row {row}: control must suffer lethal damage on frame 12231"
                ));
            }
        }
        if let Some(a) = (0..2048).find(|&a| traced.ram()[a] != frame.ram[a]) {
            return Err(format!(
                "row {row}, RAM ${a:04X}: expected {}, got {}",
                frame.ram[a],
                traced.ram()[a]
            ));
        }
    }
    let (stale, moved, pixels) = match trial {
        Trial::Pass | Trial::Miss => (31, 30, 34),
        Trial::Reverse => (19, 18, 20),
        Trial::Right => (0, 0, 0),
    };
    let last = traced.ram();
    if trial == Trial::Pass
        && (check.stairs != Some(12337)
            || (last[0x51], last[0x4a5], last[0x7e], world(last, 5)) != (3, 48, 1, 1472))
    {
        return Err("expected active Wizard and stair mode after frame 12337".into());
    }
    if trial == Trial::Miss && (last[0x51], last[0x4a6], last[0x4a5], last[0x5c]) != (2, 255, 48, 4)
    {
        return Err("expected the one-frame control to end in play with lethal damage".into());
    }
    for (name, actual, expected) in [
        (
            "swaps",
            check.swaps,
            if trial == Trial::Pass { 3 } else { 2 },
        ),
        ("comparisons", check.comparisons, 31),
        ("removal frame", check.end, trial.last()),
        ("different screens", check.stale, stale),
        ("walks", check.moved, moved),
        ("pixels", check.pixels as usize, pixels),
        ("oldest range flag in frames", check.longest, 74),
        (
            "largest gap in pixels",
            check.largest_gap as usize,
            if trial.long_offset() { 97 } else { 77 },
        ),
    ] {
        if actual != expected {
            return Err(format!("{name}: expected {expected}, saw {actual}"));
        }
    }
    println!(
        "{} swaps, {} comparisons, {} differ from current screen X, {} walks covering {} px. Double removed on frame {}.",
        check.swaps, check.comparisons, check.stale, check.moved, check.pixels, check.end
    );
    Ok(())
}

fn main() -> Result<(), Box<dyn std::error::Error>> {
    let mut rom = [0; 40976];
    let mut stream = std::io::stdin().lock();
    stream.read_exact(&mut rom)?;
    let arg = std::env::args().nth(1).ok_or("expected mode")?;
    if arg == "compare" {
        compare(&rom[16..32784])?;
    } else {
        let mut pads = Vec::new();
        stream.read_to_end(&mut pads)?;
        let trial = match arg.as_str() {
            "pass" => Trial::Pass,
            "miss" => Trial::Miss,
            "left" => Trial::Reverse,
            "right" => Trial::Right,
            _ => return Err("unknown trial".into()),
        };
        replay(&rom, &pads, trial)?;
    }
    Ok(())
}
