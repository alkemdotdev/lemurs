//! Measure movement on the five recorded READY-to-stairs intervals.
//! Verify the input identity against runs.json or the archived RAM against splits.json.
//! This command checks existing observations. It cannot qualify a new finish.
#![forbid(unsafe_code)]

use lemurs_nes_accelerator::{Machine, Output};
use lemurs_nes_cartridge::Cartridge;
use lemurs_nes_kungfu_search::{MAX_BYTES, decode};
use serde_json::{Value, json};
use sha2::{Digest, Sha256};
use std::{env, fs::File, io::Read, path::Path};

type Row = [u8; 2048];
type Result<T> = std::result::Result<T, String>;

fn x(r: &Row, slot: usize) -> i32 {
    i32::from(u16::from_le_bytes([r[0xce + slot], r[0xdf + slot]]))
}

fn distance(r: &Row) -> i32 {
    let position = x(r, 6);
    let toward = if r[0x5f].is_multiple_of(2) {
        position
    } else {
        1792 - position
    };
    256 * (toward - 79) - i32::from(r[0x49e])
}

// Match both fields of Walk.step before interpreting a loss as a reversal.
// For example, dropping the fraction by 224 without moving would also
// appear to lose 512 units.
fn walking_step(old: &Row, now: &Row) -> bool {
    let dx = (x(now, 6) - x(old, 6)).abs();
    let f = old[0x49e];
    if dx == 0 {
        now[0x49e] == f
    } else {
        let (next, carry) = f.overflowing_add(32);
        now[0x49e] == next && dx == 1 + i32::from(carry)
    }
}

fn cold(before: &Row, ready: &Row, next: &Row) -> bool {
    before[0x67] == 0
        && before[0x36f] == 16
        && before[0x36e] == 16
        && before[0x69] == before[0x5f] % 2
        && before[0x68] == 0
        && before[0x38f] == 0
        && distance(before) == 405_440
        && ready[0x67] == 0
        && distance(ready) == 405_440
        && distance(next) == distance(ready)
}

fn ordinary(exit: &Row) -> bool {
    // A simultaneous lethal hit can displace Thomas after he crossed the edge.
    exit[0x4a6] <= 48
        && x(exit, 6)
            == if exit[0x5f].is_multiple_of(2) {
                80
            } else {
                1712
            }
}

#[derive(Default)]
struct Cost {
    free: usize,
    zero: usize,
    away1: usize,
    away2: usize,
    other: usize,
    loss: i64,
}

impl Cost {
    fn count(&mut self, loss: i32) -> Result<()> {
        match loss {
            ..0 => return Err(format!("expected progress ≤288, saw {}", 288 - loss)),
            0 => self.free += 1,
            288 => self.zero += 1,
            512 => self.away1 += 1,
            1024 => self.away2 += 1,
            _ => self.other += 1,
        }
        self.loss += i64::from(loss);
        Ok(())
    }
}

/// Inclusive one-based input row numbers. The final step checks the attempted
/// crossing separately because the stored position can already be clamped.
struct Crossing<'a> {
    rows: &'a [Row],
    ready: usize,
    boss: usize,
    stairs: usize,
}

impl Crossing<'_> {
    fn at(&self, i: usize) -> &Row {
        &self.rows[i - 1]
    }

    fn loss(&self, i: usize) -> i32 {
        288 - distance(self.at(i - 1)) + distance(self.at(i))
    }

    fn stalled(&self, from: usize, until: usize) -> usize {
        (from..until).filter(|&i| self.loss(i) == 288).count()
    }

    fn punch(&self, i: usize) -> bool {
        let r = self.at(i - 1);
        r[0x68] == 1 && matches!(r[0x69], 0x22 | 0x23)
    }

    fn wizard(&self, hits: &[usize]) -> Result<Value> {
        // Anchor each punch to the first update with the active pose in the
        // previous snapshot. Repeated contact must not create another interval.
        let mut starts = Vec::new();
        for &hit in hits {
            if !self.punch(hit) {
                return Err(format!(
                    "frame {hit}: expected a low punch against the Wizard"
                ));
            }
            let mut start = hit;
            while start > self.ready + 1 && self.punch(start - 1) {
                start -= 1;
            }
            starts.push(start);
        }
        let first = *starts.first().ok_or("no Wizard hits")?;
        let stalls: Vec<_> = starts
            .iter()
            .enumerate()
            .map(|(j, &start)| {
                let end = starts.get(j + 1).copied().unwrap_or(self.stairs);
                self.stalled(start, end)
            })
            .collect();
        let setup = self.stalled((self.ready + 1).max(first.saturating_sub(4)), first);
        Ok(json!({"starts":starts,"setup":setup,"stalls":stalls}))
    }

    fn mr_x(&self, hits: &[usize]) -> Result<Value> {
        let t = *hits.first().ok_or("no Mr. X hits")?;
        if t + 8 >= self.stairs {
            return Err(format!("frame {t}: incomplete reaction"));
        }
        let r = self.at(t);
        let gap = x(r, 6) - x(r, 5);
        let fixed = (t..t + 8).all(|i| self.at(i)[0x8c] == 7 && x(self.at(i), 5) == x(r, 5));
        let phase = (1..8).all(|j| {
            let q = self.at(t + j);
            q[0x7b] == 7 && usize::from(q[0x30]) == 8 - j
        });
        let loss: i32 = (t + 1..=t + 8).map(|i| self.loss(i)).sum();
        // The position before the walk matters. On the eighth update
        // the boss can retreat after Thomas has already tried to move.
        for i in t..t + 8 {
            let before = x(self.at(i), 6);
            let left = x(self.at(i + 1), 6) < before;
            if left && (1..=18).contains(&(before - x(self.at(i), 5))) {
                return Err(format!(
                    "frame {}: Thomas crossed the Mr. X stop line from inside",
                    i + 1
                ));
            }
        }
        let mut counters = Vec::new();
        for i in t..self.boss {
            let q = self.at(i);
            if q[0x4a6] < self.at(i - 1)[0x4a6] && q[0x23] == 10 && q[0x67] == 0 && q[0x69] & 4 == 0
            {
                let end = self.stairs.min(i + 11);
                for j in i + 1..end {
                    let expected = 10 - (j - i);
                    let row = self.at(j);
                    if usize::from(row[0x23]) != expected || (expected > 0 && row[0x67] != 0) {
                        return Err(format!(
                            "frame {j}: expected recovery timer {expected} and no pending walk until expiry, saw {} and {}",
                            row[0x23], row[0x67]
                        ));
                    }
                }
                counters.push(json!({"frame":i, "stalls":self.stalled(i+1,end),
                    "disjoint": i>=t+8 && i+10<self.stairs}));
            }
        }
        Ok(
            json!({"gap":gap, "fraction":r[0x49e],"fixed":fixed,"phase":phase,
            "loss":loss,"counters":counters}),
        )
    }

    fn report(&self, floor: usize) -> Result<Value> {
        let (r, k, t) = (self.ready, self.boss, self.stairs);
        if !(r >= 3 && r < k && k < t && t <= self.rows.len()) {
            return Err("recording does not cover the expected floor interval".into());
        }
        if self.at(r - 2)[0x51] != 1 || self.at(r - 1)[0x51] != 2 || distance(self.at(r)) != 405_440
        {
            return Err(format!(
                "frame {r}: expected the ordinary READY position and play transition"
            ));
        }
        let mut cost = Cost::default();
        let mut hits = Vec::new();
        let mut landings = 0;
        let mut missed = Vec::new();
        let mut low_stalls = 0;
        for i in r..=t {
            let (old, now) = (self.at(i - 1), self.at(i));
            if usize::from(now[0x5f]) + 1 != floor || now[0x51] != if i == t { 3 } else { 2 } {
                return Err(format!(
                    "frame {i}: expected floor {floor}, stairs on frame {t}, saw floor {} mode {}",
                    1 + u16::from(now[0x5f]),
                    now[0x51]
                ));
            }
            if (old[0x4a5] <= 48 && now[0x4a5] >= 240) != (i == k) {
                return Err(format!(
                    "frame {i}: expected boss knockout only on frame {k}"
                ));
            }
            if i == t {
                let d = distance(old);
                if !(1..=288).contains(&d) {
                    return Err(format!(
                        "frame {t}: expected 1–288 units before stairs, saw {d}"
                    ));
                }
                break;
            }
            if old[0x69] & 4 != 0 && now[0x69] & 4 == 0 && i + 2 < t {
                landings += 1;
                if (now[0x36f] & 4 == 0 && now[0x38f] == 0)
                    || now[0x67] != 0
                    || self.at(i + 1)[0x67] != 0
                    || self.stalled(i + 1, i + 3) != 2
                {
                    missed.push(i);
                }
            }
            if i == r {
                continue;
            }
            if old[0x4a5] <= 48 && (old[0x4a5] > now[0x4a5] || i == k) {
                if now[0x495] != 1 {
                    return Err(format!("frame {i}: expected a boss hit flag"));
                }
                hits.push(i);
            }
            if !walking_step(old, now) {
                return Err(format!(
                    "frame {i}: expected a stop or a walking step, saw ({}, {}) -> ({}, {})",
                    x(old, 6),
                    old[0x49e],
                    x(now, 6),
                    now[0x49e]
                ));
            }
            let loss = self.loss(i);
            cost.count(loss).map_err(|e| format!("frame {i}: {e}"))?;
            if loss == 288 && old[0x69] & 0x32 == 0x22 {
                low_stalls += 1;
            }
        }
        let mut out = json!({"ready":r,"boss":k,"stairs":t,"ordinary":ordinary(self.at(t)),
            "initial":cold(self.at(r-1),self.at(r),self.at(r+1)),
            "loss":cost.loss,"free":cost.free,"zero":cost.zero,"away1":cost.away1,
            "away2":cost.away2,"other":cost.other,"hits":hits,"landings":landings,
            "missedLandings":missed,"lowStalls":low_stalls});
        if floor == 4 {
            out["wizard"] = self.wizard(&hits)?;
        }
        if floor == 5 {
            out["mrX"] = self.mr_x(&hits)?;
        }
        Ok(out)
    }
}

fn read(path: &Path, limit: u64) -> std::io::Result<Vec<u8>> {
    let mut data = Vec::new();
    File::open(path)?.take(limit + 1).read_to_end(&mut data)?;
    if data.len() as u64 > limit {
        return Err(std::io::Error::new(
            std::io::ErrorKind::InvalidData,
            "file exceeds size limit",
        ));
    }
    Ok(data)
}

fn main() -> std::result::Result<(), Box<dyn std::error::Error>> {
    let args: Vec<_> = env::args_os().skip(1).collect();
    let [image, file] = args.as_slice() else {
        return Err("usage: fight_cost ROM MOVIE | fight_cost --trace PINNED.ram".into());
    };
    let trace = image == "--trace";
    let file = Path::new(file);
    let data = read(file, MAX_BYTES)?;
    let sha = hex::encode(Sha256::digest(&data));
    let runs: Value = serde_json::from_str(include_str!("../../../../runs.json"))?;
    let splits: Value = serde_json::from_str(include_str!("../../../../splits.json"))?;
    let run = runs["runs"]
        .as_array()
        .ok_or("expected runs")?
        .iter()
        .find(|r| {
            if r["excluded"] == true {
                return false;
            }
            let Some(id) = r["id"].as_str() else {
                return false;
            };
            if trace {
                splits[id]["ramSha256"] == sha
            } else {
                r["replay"]["inputSha256"] == sha
            }
        })
        .ok_or("unknown or excluded recording digest")?;
    let id = run["id"].as_str().ok_or("missing run ID")?;
    let split = &splits[id];
    let replay;
    let rows = if trace {
        let (rows, tail) = data.as_chunks::<2048>();
        if !tail.is_empty() {
            return Err("incomplete RAM row".into());
        }
        rows
    } else {
        let cart: Cartridge = serde_json::from_str(include_str!("../../../../cartridge.json"))?;
        let rom = cart.load(Path::new(image))?;
        let extension = file.extension().and_then(|s| s.to_str()).unwrap_or("");
        let (startup, pads) = decode(extension, &data)?;
        if run["replay"]["movieRows"] != pads.len() || startup != if id == "M1358" { 0 } else { 2 }
        {
            return Err("movie row count or startup profile mismatch".into());
        }
        let mut machine = Machine::load_with_ports(&rom, true, true)?;
        for _ in 0..startup {
            machine.advance([0, 0], Output::State)?;
        }
        let through = split["stairs"][4].as_u64().ok_or("missing last stairs")? as usize;
        if through > pads.len() + 1200 {
            return Err("stairs beyond the replay window".into());
        }
        let mut frames = Vec::with_capacity(through);
        for i in 0..through {
            let pad = pads.get(i).copied().unwrap_or_default();
            frames.push(
                *machine
                    .advance([pad, 0], Output::State)
                    .map_err(|e| format!("frame {}: {e}", i + 1))?
                    .ram,
            );
        }
        replay = frames;
        &replay[..]
    };
    let mut floors = Vec::new();
    for i in 0..5 {
        let get = |key: &str| {
            split[key][i]
                .as_u64()
                .map(|n| n as usize)
                .ok_or("missing split")
        };
        let leg = Crossing {
            rows,
            ready: get("ready")?,
            boss: get("boss")?,
            stairs: get("stairs")?,
        };
        let report = leg
            .report(i + 1)
            .map_err(|e| format!("{id} floor {}: {e}", i + 1))?;
        floors.push(report);
    }
    println!(
        "{}",
        json!({"id":id,"trace":trace,"sha256":sha,"floors":floors})
    );
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;

    fn row(floor: u8, x: u16, fraction: u8) -> Row {
        let mut r = [0; 2048];
        r[0x5f] = floor - 1;
        [r[0xd4], r[0xe5]] = x.to_le_bytes();
        r[0x49e] = fraction;
        r
    }

    #[test]
    fn cold_gate_requires_a_real_stop_and_saved_pose() {
        for (floor, x) in [(1, 1663), (2, 129)] {
            let ready = row(floor, x, 64);
            let mut before = ready;
            before[0x36e] = 16;
            before[0x36f] = 16;
            before[0x69] = floor - 1;
            assert!(cold(&before, &ready, &ready));
            assert!(!cold(&before, &ready, &row(floor, x, 96)));
            before[0x36f] = 0;
            assert!(!cold(&before, &ready, &ready));
        }
    }

    #[test]
    fn carry_is_free_toward_either_exit_and_costs_two_pixels_away() {
        for (floor, x, near, far) in [(1, 83, 81, 85), (2, 1709, 1711, 1707)] {
            let before = row(floor, x, 224);
            assert!(walking_step(&before, &row(floor, near, 0)));
            assert!(walking_step(&before, &row(floor, far, 0)));
            assert!(!walking_step(&before, &row(floor, near, 1)));
            let old = distance(&before);
            assert_eq!(288 - old + distance(&row(floor, near, 0)), 0);
            assert_eq!(288 - old + distance(&row(floor, far, 0)), 1024);
        }
        let old = row(1, 83, 224);
        let corrupt = row(1, 83, 0);
        assert_eq!(288 - distance(&old) + distance(&corrupt), 512);
        assert!(!walking_step(&old, &corrupt));
        let mut c = Cost::default();
        for loss in [0, 288, 512, 1024, 1] {
            c.count(loss).unwrap();
        }
        assert_eq!(
            (c.free, c.zero, c.away1, c.away2, c.other, c.loss),
            (1, 1, 1, 1, 1, 1825)
        );
        assert!(c.count(-1).is_err());
    }

    #[test]
    fn simultaneous_hit_at_exit_is_outside_the_ordinary_bonus() {
        let mut stairs = row(3, 80, 0);
        assert!(ordinary(&stairs));
        stairs[0x4a6] = 255;
        assert!(!ordinary(&stairs));
        stairs[0xd4] = 84;
        assert!(!ordinary(&stairs));
        stairs[0x4a6] = 1;
        assert!(!ordinary(&stairs));
    }
}
