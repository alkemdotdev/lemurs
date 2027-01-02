//! Find moving jumps before Mr. X by measuring where holding Left next fails.
//! A frontier key ranks candidates. It never licenses a machine-state join.
#![forbid(unsafe_code)]

use lemurs_nes_accelerator::{Machine, Output};
use lemurs_nes_kungfu_search::{STARTUP_PICTURES, load};
use sha2::{Digest, Sha256};
use std::{collections::BTreeMap, env, fs::OpenOptions, io::Write, path::Path};

const PREFIX: usize = 11900;
const MEASURE: usize = 12803;
const LEFT: u8 = 64;
const LEAP: u8 = 80;
const REVERSE: u8 = 144;
const KICK: u8 = 66;
const USAGE: &str =
    "mrx_runup IMAGE MOVIE (find WIDTH | verify | compare EARLIER.pads | save NEW.pads)";
const RECORDING: &str = "24e620e48508a4fecc593b56c6c349ab9aaea666c6c4882f875c48bbfb3b3ac8";
const TIE: &str = "6a7344ebf85a517e77cb1c4f21f2dbe127b0290046e78bfb0961dd48a3640635";
type Ram = [u8; 2048];

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
struct Jump {
    start: usize,
    buttons: u8,
    kick: Option<usize>,
}

const fn reverse(start: usize, kick: usize) -> Jump {
    Jump {
        start,
        buttons: REVERSE,
        kick: Some(kick),
    }
}

const SIX: [Jump; 6] = [
    reverse(11987, 12008),
    reverse(12145, 12168),
    reverse(12232, 12255),
    reverse(12315, 12338),
    reverse(12359, 12369),
    reverse(12612, 12634),
];

fn x(r: &Ram) -> i32 {
    i32::from(u16::from_le_bytes([r[0xd4], r[0xe5]])) * 256 - i32::from(r[0x49e])
}

fn clear(r: &Ram) -> bool {
    r[0x373] == 0
        && r[0x374] == 0
        && r[0x4a6] == 48
        && (r[0x50], r[0x51], r[0x5f], r[0x5c]) == (1, 2, 4, 4)
}

fn step(m: &mut Machine, row: usize, p: u8) -> Result<&Ram, String> {
    m.advance([p, 0], Output::State)
        .map(|v| v.ram)
        .map_err(|e| format!("row {row}: {e}"))
}

fn start(image: &[u8], pads: &[u8]) -> Result<Machine, String> {
    let digest = hex::encode(Sha256::digest(pads));
    if digest != RECORDING {
        return Err(format!("expected recording {RECORDING}, got {digest}"));
    }
    let mut m = Machine::load_with_ports(image, true, true)?;
    for _ in 0..STARTUP_PICTURES {
        step(&mut m, 0, 0)?;
    }
    for (i, &p) in pads[..PREFIX].iter().enumerate() {
        step(&mut m, i + 1, p)?;
    }
    if !clear(m.ram()) {
        return Err(format!("expected unhurt play after row {PREFIX}"));
    }
    Ok(m)
}

fn schedule(seed: &[u8], jumps: &[Jump], release: usize) -> Vec<u8> {
    let mut pads = seed.to_vec();
    pads[PREFIX..12840].fill(LEFT);
    for j in jumps {
        pads[j.start - 1] = j.buttons;
        if let Some(k) = j.kick {
            pads[k - 1] = KICK;
        }
    }
    pads[release - 1] = 0;
    pads
}

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
struct Events {
    first: Option<usize>,
    ko: Option<usize>,
    stairs: Option<usize>,
    loss: Option<usize>,
}

// These are RAM observations. Only the full replay checks visible timing.
fn events(
    mut m: Machine,
    first: usize,
    pads: &[u8],
    release: Option<usize>,
) -> Result<Events, String> {
    let mut e = Events::default();
    for row in first..=13617 {
        let skipped = if release == Some(row) {
            let before = m.ram();
            let redraw = before[0x68] != before[0x36e];
            if before[0x69] != before[0x36f]
                || before[0x38f] != 0
                || redraw != (row >= 12804 && (row - 12804).is_multiple_of(6))
            {
                return Err(format!(
                    "row {row}: expected a step change every sixth release from 12,804"
                ));
            }
            Some(redraw)
        } else {
            None
        };
        let r = step(&mut m, row, pads[row - 1])?;
        if let Some(redraw) = skipped {
            let expected = if redraw { 2 } else { 0 };
            if r[0x6a] != 0 || r[0x67] != expected {
                return Err(format!(
                    "row {row}: expected neutral pad and walk {expected}, saw {} and {}",
                    r[0x6a], r[0x67]
                ));
            }
        }
        if r[0x5c] < 4 {
            e.loss = Some(row);
            break;
        }
        if r[0x51] == 3 {
            e.stairs = Some(row);
            break;
        }
        if r[0x51] != 2 || r[0x5f] != 4 {
            return Err(format!("row {row}: left floor 5 during play"));
        }
        if r[0x4a5] < 48 {
            e.first.get_or_insert(row);
        }
        if r[0x4a5] >= 240 {
            e.ko.get_or_insert(row);
        }
    }
    Ok(e)
}

fn verify(m: &Machine, seed: &[u8]) -> Result<(), String> {
    let control = events(m.clone(), PREFIX + 1, seed, None)?;
    let expected = Events {
        first: Some(12907),
        ko: Some(12961),
        stairs: Some(13123),
        loss: None,
    };
    if expected != control {
        return Err(format!("control expected {expected:?}, got {control:?}"));
    }
    eprintln!("control {control:?}");
    let mut through = m.clone();
    let route = schedule(seed, &SIX, 12800);
    // All releases share these first 899 rows. Play the untouched suffix
    // after changing exactly one row from Left to neutral.
    for row in PREFIX + 1..12800 {
        let r = step(&mut through, row, route[row - 1])?;
        if !clear(r) {
            return Err(format!("unexpected damage or grip on row {row}"));
        }
    }
    println!("release,first_hit,knockout,stairs,life_loss");
    let mut ties = 0;
    for release in 12800..=12840 {
        let pads = schedule(seed, &SIX, release);
        let e = events(through.clone(), 12800, &pads, Some(release))?;
        let column = |n: Option<usize>| n.map(|v| v.to_string()).unwrap_or_default();
        println!(
            "{release},{},{},{},{}",
            column(e.first),
            column(e.ko),
            column(e.stairs),
            column(e.loss)
        );
        if e.stairs == control.stairs {
            ties += 1;
        }
        let predicted = if release >= 12804 && (release - 12804).is_multiple_of(6) {
            Events {
                first: Some(12965),
                loss: Some(13617),
                ..Events::default()
            }
        } else {
            control
        };
        if e != predicted {
            return Err(format!(
                "release {release}: expected {predicted:?}, saw {e:?}"
            ));
        }
    }
    eprintln!("{ties} of 41 release rows tied stair entry");
    Ok(())
}

struct Node {
    machine: Machine,
    row: usize,
    obstruction: usize,
    jumps: Vec<Jump>,
}

enum Walk {
    Stopped(usize, [u8; 8]),
    Reached(i32),
}

#[derive(Default)]
struct Search {
    frames: usize,
    best: Option<(i32, Vec<Jump>)>,
}

impl Search {
    fn advance(&mut self, m: &mut Machine, row: usize, p: u8) -> Result<bool, String> {
        self.frames += 1;
        Ok(clear(step(m, row, p)?))
    }

    fn walk(&mut self, mut m: Machine, row: usize) -> Result<Walk, String> {
        for f in row + 1..=MEASURE {
            if !self.advance(&mut m, f, LEFT)? {
                let occupied = [0x80, 0x81, 0x82, 0x83, 0x87, 0x88, 0x89, 0x8a].map(|a| m.ram()[a]);
                return Ok(Walk::Stopped(f, occupied));
            }
        }
        Ok(Walk::Reached(x(m.ram())))
    }

    fn land(
        &mut self,
        node: &Node,
        air: Machine,
        row: usize,
        j: Jump,
        next: &mut BTreeMap<(usize, [u8; 8]), Node>,
    ) -> Result<(), String> {
        match self.walk(air.clone(), row)? {
            Walk::Reached(pos) if self.best.as_ref().is_none_or(|(x, _)| pos < *x) => {
                let mut h = node.jumps.clone();
                h.push(j);
                self.best = Some((pos, h));
            }
            Walk::Stopped(f, slot) if f > node.obstruction + 5 && row + 13 < f => {
                // Lossy beam heuristic. Two identical projected slot lists
                // may hide different timers. Drop the later proposal entirely.
                next.entry((f, slot)).or_insert_with(|| {
                    let mut h = node.jumps.clone();
                    h.push(j);
                    Node {
                        machine: air,
                        row,
                        obstruction: f,
                        jumps: h,
                    }
                });
            }
            _ => {}
        }
        Ok(())
    }

    fn expand(
        &mut self,
        node: Node,
        next: &mut BTreeMap<(usize, [u8; 8]), Node>,
    ) -> Result<(), String> {
        let mut m = node.machine.clone();
        let first = (node.row + 1).max(node.obstruction - 109);
        for row in node.row + 1..first {
            if !self.advance(&mut m, row, LEFT)? {
                return Err(format!("unexpected early obstruction at row {row}"));
            }
        }
        for start in first..=node.obstruction {
            'facing: for buttons in [LEAP, REVERSE] {
                let mut high = m.clone();
                if !self.advance(&mut high, start, buttons)?
                    || high.ram()[0x69] & 4 == 0
                    || high.ram()[0x67] != 2
                {
                    continue;
                }
                for row in start + 1..start + 10 {
                    if !self.advance(&mut high, row, LEFT)? {
                        continue 'facing;
                    }
                }
                // Reuse the airborne prefix. Try one kick per accepted
                // row, then a final branch in which no kick is requested.
                for choice in start + 10..=start + 27 {
                    let kick = (choice != start + 27).then_some(choice);
                    let mut air = high.clone();
                    for row in choice..(start + 48).min(MEASURE + 1) {
                        let pad = if kick == Some(row) { KICK } else { LEFT };
                        if !self.advance(&mut air, row, pad)?
                            || (row == choice && kick.is_some() && air.ram()[0x69] & 16 == 0)
                        {
                            break;
                        }
                        if air.ram()[0x69] & 4 == 0 {
                            self.land(
                                &node,
                                air,
                                row,
                                Jump {
                                    start,
                                    buttons,
                                    kick,
                                },
                                next,
                            )?;
                            break;
                        }
                    }
                    if !self.advance(&mut high, choice, LEFT)? {
                        break;
                    }
                }
            }
            if start < node.obstruction && !self.advance(&mut m, start, LEFT)? {
                return Err(format!("changed prefix at row {start}"));
            }
        }
        Ok(())
    }

    fn find(mut self, m: Machine, width: usize) -> Result<(), String> {
        let Walk::Stopped(first, _) = self.walk(m.clone(), PREFIX)? else {
            return Err("holding Left never met the expected group".into());
        };
        let mut beam = vec![Node {
            machine: m,
            row: PREFIX,
            obstruction: first,
            jumps: vec![],
        }];
        for layer in 1..=6 {
            let mut next = BTreeMap::new();
            for node in beam {
                self.expand(node, &mut next)?;
            }
            let mut all: Vec<_> = next.into_values().rev().collect();
            all.sort_by_key(|n| {
                (
                    n.obstruction <= n.row + 18,
                    std::cmp::Reverse(n.obstruction),
                    n.row,
                )
            });
            println!("jumps={layer} classes={} frames={}", all.len(), self.frames);
            all.truncate(width);
            if self.best.is_some() || all.is_empty() {
                break;
            }
            beam = all;
        }
        match self.best {
            Some((pos, jumps)) => {
                println!("row {MEASURE}: remaining coordinate {pos}/256 px, {jumps:?}")
            }
            None => println!("no clear approach in the retained paths"),
        }
        Ok(())
    }
}

fn save(path: &Path, pads: &[u8]) -> Result<(), String> {
    let hash = hex::encode(Sha256::digest(pads));
    if hash != TIE || path.extension().and_then(|s| s.to_str()) != Some("pads") {
        return Err(format!(
            "expected digest {TIE} and a fresh .pads path, got {hash}"
        ));
    }
    let mut options = OpenOptions::new();
    options.create_new(true).write(true);
    #[cfg(unix)]
    {
        use std::os::unix::fs::OpenOptionsExt;
        options.mode(0o600);
    }
    options
        .open(path)
        .and_then(|mut f| f.write_all(pads))
        .map_err(|e| e.to_string())
}

// Compare the original 3:30.287 recording to the double-stair route.
// Equal observations do not license a machine-state join.
fn compare(image: &[u8], reference: &[u8], earlier: &[u8]) -> Result<(), String> {
    const FIELDS: [usize; 17] = [
        0x51, 0x5f, 0x7b, 0x30, 0x3c, 0x20, 0x44, 0x49, 0x4a5, 0xd3, 0xe4, 0x49d, 0x38b, 0x38c,
        0xd4, 0xe5, 0x49e,
    ];
    const OTHER: &str = "97dce51ecbafd4dc807ff930daf20d704e9387c184af5834993299a56f59918f";
    let digest = hex::encode(Sha256::digest(earlier));
    if digest != OTHER {
        return Err(format!("expected second recording {OTHER}, got {digest}"));
    }
    let mut first = Machine::load_with_ports(image, true, true)?;
    let mut second = first.clone();
    for m in [&mut first, &mut second] {
        for _ in 0..STARTUP_PICTURES {
            step(m, 0, 0)?;
        }
    }
    for row in 1..=13123 {
        let r = step(&mut first, row, reference[row - 1])?;
        if row <= 33 {
            continue;
        }
        let other = row - 33;
        let q = step(&mut second, other, earlier[other - 1])?;
        if row >= 11660 {
            for a in FIELDS {
                if r[a] != q[a] {
                    return Err(format!(
                        "rows {row} and {other} at ${a:04X}: expected {}, got {}",
                        r[a], q[a]
                    ));
                }
            }
        }
    }
    println!("All 17 fields matched in 1,464 paired rows, 11,660–13,123 against 11,627–13,090.");
    Ok(())
}

fn main() -> Result<(), String> {
    let args: Vec<_> = env::args().skip(1).collect();
    let [rom, movie, mode, extra @ ..] = args.as_slice() else {
        return Err(USAGE.into());
    };
    let (image, mut pads) = load(Path::new(rom), Path::new(movie))?;
    // The BK2 omits neutral rows after the rescue. Reconstruct only the
    // zero extension, then require the digest of the whole pinned stream.
    if pads.len() < 14_256 {
        pads.resize(14_256, 0);
    }
    let m = start(&image, &pads)?;
    match (mode.as_str(), extra) {
        ("find", [w]) => Search::default().find(
            m,
            w.parse::<usize>()
                .ok()
                .filter(|n| (1..=256).contains(n))
                .ok_or("width must be 1 to 256")?,
        ),
        ("verify", []) => verify(&m, &pads),
        ("compare", [candidate]) => {
            let (_, earlier) = load(Path::new(rom), Path::new(candidate))?;
            compare(&image, &pads, &earlier)
        }
        ("save", [path]) => save(Path::new(path), &schedule(&pads, &SIX, 12800)),
        _ => Err(USAGE.into()),
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use lemurs_nes_kungfu_search::legal_mask;

    #[test]
    fn edits_preserve_prefix_and_suffix() {
        let seed = vec![0; 14256];
        for release in 12800..=12840 {
            let v = schedule(&seed, &SIX, release);
            assert_eq!(&v[..PREFIX], &seed[..PREFIX]);
            assert_eq!(&v[12840..], &seed[12840..]);
            let changes = &v[PREFIX..12840];
            assert!(changes.iter().copied().all(legal_mask));
            assert_eq!(v[release - 1], 0);
            assert_eq!(changes.iter().filter(|&&p| p != LEFT).count(), 13);
            for jump in SIX {
                assert_eq!(v[jump.start - 1], REVERSE);
                assert_eq!(v[jump.kick.unwrap() - 1], KICK);
            }
        }
    }

    #[test]
    fn position_includes_only_the_player_fraction() {
        let mut r = [0; 2048];
        r[0xd4] = 145;
        r[0xe5] = 1;
        r[0x49d] = 64;
        r[0x49e] = 128;
        assert_eq!(x(&r), 401 * 256 - 128);
        r[0x49e] = 160;
        assert_eq!(x(&r), 401 * 256 - 160);
    }

    #[test]
    fn contact_rejects_either_grabber_and_damage() {
        let mut normal = [0; 2048];
        normal[0x50] = 1;
        normal[0x51] = 2;
        normal[0x5f] = 4;
        normal[0x5c] = 4;
        normal[0x4a6] = 48;
        assert!(clear(&normal));
        for i in [0x373, 0x374, 0x4a6, 0x50, 0x51, 0x5f, 0x5c] {
            let mut changed = normal;
            changed[i] ^= 1;
            assert!(!clear(&changed));
        }
    }
}
