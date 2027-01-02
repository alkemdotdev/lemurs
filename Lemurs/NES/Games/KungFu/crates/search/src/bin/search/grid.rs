//! Exhaust the product of several controller choices. A checkpoint holds
//! the complete machine immediately before a choice. Never merge by RAM.
use super::{Machine, Ram, USAGE, checkpoint, save, step};
use lemurs_nes_kungfu_search::legal_mask;

struct Choice {
    row: usize,
    masks: Vec<u8>,
    // Number of leaves below one child. Original mask first makes ID 0 the control.
    stride: usize,
}

struct Grid {
    choices: Vec<Choice>,
    through: usize,
    by: Option<usize>,
    size: usize,
}

fn row(s: &str) -> Result<usize, String> {
    s.parse()
        .ok()
        .filter(|v| (1..=lemurs_nes_movie::MAX_FRAMES).contains(v))
        .ok_or_else(|| format!("invalid frame {s}"))
}

impl Grid {
    fn parse(spec: &[String], pads: &[u8]) -> Result<Self, String> {
        let [last, axes @ ..] = spec else {
            return Err(USAGE.into());
        };
        if !(1..=16).contains(&axes.len()) {
            return Err("provide 1 to 16 editable rows".into());
        }
        let through = row(last)?;
        let mut choices = Vec::new();
        let mut previous = pads.iter().position(|&p| p == 8).ok_or("no Start")? + 1;
        for axis in axes {
            let (number, values) = axis.split_once(':').ok_or(USAGE)?;
            let row = row(number)?;
            if row <= previous || row > through || row > pads.len() {
                return Err(format!(
                    "row {row}: expected increasing movie rows after Start up to frame {through}"
                ));
            }
            let mut masks = vec![pads[row - 1]];
            if values == "all" {
                masks.extend((0..=255).filter(|&m| legal_mask(m) && m != pads[row - 1]));
            } else {
                for value in values.split(',') {
                    let mask = value
                        .parse::<u8>()
                        .ok()
                        .filter(|&m| legal_mask(m))
                        .ok_or_else(|| format!("row {row}: invalid controller mask {value}"))?;
                    if !masks.contains(&mask) {
                        masks.push(mask);
                    }
                }
            }
            choices.push(Choice {
                row,
                masks,
                stride: 0,
            });
            previous = row;
        }
        let mut size = 1;
        for axis in choices.iter_mut().rev() {
            axis.stride = size;
            size *= axis.masks.len();
            if size > 100_000 {
                return Err("grid exceeds 100,000 trials including the control".into());
            }
        }
        Ok(Grid {
            choices,
            through,
            by: None,
            size,
        })
    }

    fn apply(&self, id: usize, pads: &mut [u8]) {
        for c in &self.choices {
            pads[c.row - 1] = c.masks[id / c.stride % c.masks.len()];
        }
    }
}

// The speed limit is conditional on ordinary motion. Mirror even floors,
// use the walking fraction ($049E) and count the attempt past the clamp.
fn earliest(r: &Ram, frame: usize) -> Option<usize> {
    if r[0x50] != 1 || r[0x51] != 2 || r[0x5f] > 4 || r[0x4a6] > 48 {
        return None;
    }
    let x = usize::from(u16::from_le_bytes([r[0xd4], r[0xe5]]));
    if !(80..=1712).contains(&x) {
        return None;
    }
    let toward = if r[0x5f] % 2 == 1 { 1792 - x } else { x };
    let distance = 256 * (toward - 79) - usize::from(r[0x49e]);
    Some(frame + distance.div_ceil(288))
}

#[derive(Clone)]
struct State {
    machine: Machine,
    frame: usize,
    floor: u8,
    ko: usize,
    jump: usize,
    stop: Option<&'static str>,
}

#[derive(Default)]
struct Work {
    rows: usize,
    forks: usize,
    starts: usize,
}

impl State {
    fn start(rom: &[u8], seed: &[u8], first: usize, work: &mut Work) -> Result<Self, String> {
        let frame = first - 1;
        let (machine, r) = checkpoint(rom, &seed[..frame])?;
        if r[0x50] != 1 || r[0x51] != 2 || r[0x5f] > 4 {
            return Err(format!(
                "row {frame}: expected Game A play before the first choice"
            ));
        }
        work.starts += 1;
        work.rows += frame;
        Ok(Self {
            machine,
            frame,
            floor: r[0x5f],
            ko: 0,
            jump: 0,
            stop: None,
        })
    }

    fn advance(
        &mut self,
        pads: &[u8],
        end: usize,
        by: Option<usize>,
        work: &mut Work,
    ) -> Result<(), String> {
        while self.frame < end && self.stop.is_none() {
            let before = self.machine.ram();
            let lives = before[0x5c];
            let boss = before[0x4a5];
            let grounded = before[0x69] & 4 == 0;
            let pad = pads.get(self.frame).copied().unwrap_or(0);
            self.frame += 1;
            let r = step(&mut self.machine, self.frame, pad)?;
            work.rows += 1;
            if self.ko == 0 && boss <= 48 && r[0x4a5] >= 240 && r[0x51] == 2 {
                self.ko = self.frame;
            }
            if self.jump == 0 && grounded && r[0x69] & 4 != 0 && r[0x51] == 2 {
                self.jump = self.frame;
            }
            self.stop = if r[0x5c] < lives {
                Some("loss")
            } else if r[0x50] != 1 || r[0x5f] != self.floor {
                Some("transition")
            } else if r[0x51] == 3 {
                Some("stairs")
            } else if r[0x51] != 2 {
                Some("transition")
            } else if by.is_some_and(|d| earliest(r, self.frame).is_some_and(|f| f > d)) {
                Some("cut")
            } else {
                None
            };
        }
        Ok(())
    }

    fn report(&self, id: usize) {
        let r = self.machine.ram();
        let x = u16::from_le_bytes([r[0xd4], r[0xe5]]);
        println!(
            "{id},{},{},{},{},{},{},{},{},{},{},{},{},{},{},{},{}",
            self.floor + 1,
            self.frame,
            self.stop.unwrap_or("limit"),
            self.ko,
            r[0x4a5],
            r[0x4a6],
            x,
            r[0x49e],
            r[0x49d],
            r[0x20],
            earliest(r, self.frame).unwrap_or(0),
            self.jump,
            r[0x69],
            r[0x67],
            r[0x68],
            r[0x49]
        );
    }
}

impl Grid {
    fn visit(
        &self,
        state: &State,
        depth: usize,
        id: usize,
        pads: &mut [u8],
        work: &mut Work,
        emit: &mut impl FnMut(&State, usize),
    ) -> Result<(), String> {
        let choice = &self.choices[depth];
        let next = self.choices.get(depth + 1);
        let end = next.map_or(self.through, |c| c.row - 1);
        for (i, &mask) in choice.masks.iter().enumerate() {
            let child = id + i * choice.stride;
            let mut branch = state.clone();
            work.forks += 1;
            pads[choice.row - 1] = mask;
            branch.advance(pads, end, self.by.filter(|_| child != 0), work)?;
            if next.is_none() || branch.stop.is_some() {
                // All suffixes are indistinguishable through this event.
                for leaf in child..child + choice.stride {
                    emit(&branch, leaf);
                }
            } else {
                self.visit(&branch, depth + 1, child, pads, work, emit)?;
            }
        }
        Ok(())
    }
}

pub fn run(rom: &[u8], seed: &[u8], args: &[String]) -> Result<(), String> {
    let n = args
        .iter()
        .position(|a| a.starts_with("--"))
        .unwrap_or(args.len());
    let mut grid = Grid::parse(&args[..n], seed)?;
    let mut opts = &args[n..];
    let mut cold = false;
    while !opts.is_empty() {
        match opts {
            [flag, rest @ ..] if flag == "--cold" && !cold => {
                cold = true;
                opts = rest;
            }
            [flag, last, rest @ ..] if flag == "--by" && grid.by.is_none() => {
                let d = row(last)?;
                if d > grid.through || d < grid.choices[0].row {
                    return Err("expected FIRST <= DEADLINE <= THROUGH".into());
                }
                grid.by = Some(d);
                opts = rest;
            }
            [flag, trial, path] if flag == "--save" && !cold && grid.by.is_none() => {
                let id = trial
                    .parse::<usize>()
                    .ok()
                    .filter(|&i| i < grid.size)
                    .ok_or("invalid grid ID")?;
                let mut pads = seed.to_vec();
                grid.apply(id, &mut pads);
                return save(path, &pads);
            }
            _ => return Err(USAGE.into()),
        }
    }
    println!(
        "id,floor,last,event,ko,boss,hp,x,walk_fraction,stair_fraction,phase,earliest,jump,action,walk,pose,turn"
    );
    let work = execute(&grid, rom, seed, cold, State::report)?;
    eprintln!(
        "trials={}, boots={}, forks={}, movie_rows={}",
        grid.size, work.starts, work.forks, work.rows
    );
    Ok(())
}

fn execute(
    grid: &Grid,
    rom: &[u8],
    seed: &[u8],
    cold: bool,
    mut emit: impl FnMut(&State, usize),
) -> Result<Work, String> {
    let mut pads = seed.to_vec();
    let first = grid.choices[0].row;
    let mut work = Work::default();
    if cold {
        for id in 0..grid.size {
            grid.apply(id, &mut pads);
            let mut state = State::start(rom, seed, first, &mut work)?;
            let changed = grid
                .choices
                .iter()
                .find(|c| seed[c.row - 1] != pads[c.row - 1]);
            if let Some(c) = changed {
                state.advance(&pads, c.row - 1, None, &mut work)?;
            }
            state.advance(
                &pads,
                grid.through,
                grid.by.filter(|_| changed.is_some()),
                &mut work,
            )?;
            emit(&state, id);
        }
    } else {
        let state = State::start(rom, seed, first, &mut work)?;
        grid.visit(&state, 0, 0, &mut pads, &mut work, &mut emit)?;
    }
    Ok(work)
}

#[cfg(test)]
mod tests {
    use super::*;

    fn args(s: &str) -> Vec<String> {
        s.split_whitespace().map(str::to_owned).collect()
    }

    #[test]
    fn preserve_control_and_legal_unique_edits() {
        let seed = [0, 8, 0, 64, 0, 130];
        let grid = Grid::parse(&args("9 4:0,64,0,128 6:all"), &seed).unwrap();
        assert_eq!(grid.size, 3 * 36);
        let mut seen = std::collections::BTreeSet::new();
        for id in 0..grid.size {
            let mut pads = seed;
            grid.apply(id, &mut pads);
            assert!(seen.insert(pads));
            assert!(legal_mask(pads[3]) && legal_mask(pads[5]));
            assert_eq!(pads == seed, id == 0);
            assert_eq!(pads[3], [64, 0, 128][id / 36]);
            assert_eq!(pads[4], 0);
        }
        for spec in [
            "9 2:0",
            "9 3:8",
            "9 3:4",
            "9 3:48",
            "9 3:192",
            "9 4:0 4:1",
            "9 6:1 3:2",
            "9 7:1",
            "9 3:all 4:all 5:all 6:all",
            "3 4:1",
        ] {
            assert!(Grid::parse(&args(spec), &seed).is_err(), "{spec}");
        }
    }

    #[test]
    fn reflect_the_second_floor_and_count_the_last_carry() {
        let mut r = [0; 2048];
        r[0x50] = 1;
        r[0x51] = 2;
        r[0x5f] = 1;
        [r[0xd4], r[0xe5]] = 751u16.to_le_bytes();
        r[0x49e] = 96;
        assert_eq!(earliest(&r, 3606), Some(4461));
        assert_eq!(earliest(&r, 3607), Some(4462));
        r[0x5f] = 4;
        [r[0xd4], r[0xe5]] = 81u16.to_le_bytes();
        r[0x49e] = 224;
        assert_eq!(earliest(&r, 100), Some(101));
        r[0x49e] = 223;
        assert_eq!(earliest(&r, 100), Some(102));
        r[0x4a6] = 255;
        assert_eq!(earliest(&r, 100), None);
    }

    // Synthetic NROM. Set gameplay, floor 1 and x = 128. Leave strobe high
    // and copy A into the health field so sibling branches are distinguishable.
    fn cartridge() -> Vec<u8> {
        let mut rom = vec![0; 40976];
        rom[..6].copy_from_slice(b"NES\x1a\x02\x01");
        let code = [
            0xa9, 1, 0x85, 0x50, 0x8d, 0x16, 0x40, 0xa9, 2, 0x85, 0x51, 0xa9, 128, 0x85, 0xd4,
            0xa9, 0, 0x85, 0xe5, 0x85, 0x5f, 0xad, 0x16, 0x40, 0x29, 1, 0x8d, 0xa6, 4, 0x4c, 0x15,
            0x80,
        ];
        rom[16..16 + code.len()].copy_from_slice(&code);
        rom[16 + 0x7ffd] = 0x80;
        rom
    }

    #[test]
    fn forked_trials_match_cold_ram_and_preserve_every_pruned_id() {
        let seed = [8, 0, 0, 0, 0, 0];
        let mut grid = Grid::parse(&args("6 3:1 6:1"), &seed).unwrap();
        let collect = |g: &Grid, cold| {
            let mut out = Vec::new();
            let work = execute(g, &cartridge(), &seed, cold, |s, id| {
                out.push((id, s.frame, s.stop, *s.machine.ram()));
            })
            .unwrap();
            (work, out)
        };
        for by in [None, Some(6)] {
            grid.by = by;
            let (fork, a) = collect(&grid, false);
            let (cold, b) = collect(&grid, true);
            assert_eq!(a, b);
            assert_eq!(a.len(), 4);
            assert_eq!(fork.starts, 1);
            assert_eq!(cold.starts, 4);
            assert!(fork.rows < cold.rows);
            assert_eq!(a[0].2, None);
            assert_eq!(a[0].3[0x4a6], 0);
            assert_eq!(a[1].3[0x4a6], 1);
            if by.is_some() {
                assert_eq!(a[1].1, 6);
                assert_eq!(a[2].1, 3);
                assert_eq!(a[2].2, Some("cut"));
                assert_eq!(a[2].3, a[3].3);
                assert_eq!(fork.forks, 4);
            } else {
                assert_eq!(fork.forks, 6);
                assert_eq!(a[2].3[0x4a6], 0);
            }
        }
    }
}
