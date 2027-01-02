//! Search one-based Game A input windows. Only the full replay can award a finish.
#![forbid(unsafe_code)]

#[path = "search/grid.rs"]
mod grid;
#[path = "search/schedules.rs"]
mod schedules;

use lemurs_nes_accelerator::{Machine, Output};
use lemurs_nes_kungfu_search::{STARTUP_PICTURES, load};
use schedules::{Edit, Plan, Study};
use std::{env, fs::OpenOptions, io::Write, path::Path};

const USAGE: &str = "search ROM MOVIE (knife | staff | buttons FRAME THROUGH | approach FRAME AT DEADLINE THROUGH | pulse FIRST LAST THROUGH COUNT SEED) [--trials FIRST_ID LAST_ID | --save ID NEW.pads]\nsearch ROM MOVIE splice FLOOR DONOR NEW.pads\nsearch ROM MOVIE grid THROUGH ROW:MASK,MASK,... [ROW:all ...] [--by DEADLINE] [--cold] [--save ID FILE.pads]";
type Ram = [u8; 2048];

fn step(machine: &mut Machine, row: usize, pad: u8) -> Result<&Ram, String> {
    machine
        .advance([pad, 0], Output::State)
        .map(|f| f.ram)
        .map_err(|e| format!("row {row}: {e}"))
}

fn boot(rom: &[u8]) -> Result<Machine, String> {
    let mut machine = Machine::load_event_driven(rom)?;
    for _ in 0..STARTUP_PICTURES {
        step(&mut machine, 0, 0)?;
    }
    Ok(machine)
}

fn checkpoint(rom: &[u8], prefix: &[u8]) -> Result<(Machine, Ram), String> {
    let mut machine = boot(rom)?;
    let mut ram = [0; 2048];
    for (i, &pad) in prefix.iter().enumerate() {
        ram = *step(&mut machine, i + 1, pad)?;
    }
    Ok((machine, ram))
}

// Use each recording's own floor boundary. Carry the first machine's history
// through the join. Only controller rows, never machine state, come from the donor.
fn floor_load(rom: &[u8], pads: &[u8], floor: u8) -> Result<usize, String> {
    let mut machine = boot(rom)?;
    let mut previous = None;
    let mut entered = 1;
    for (i, &pad) in pads.iter().enumerate() {
        let row = i + 1;
        let ram = step(&mut machine, row, pad)?;
        if pad == 8 && (ram[0x51], ram[0x5f], ram[0x5c]) != (1, 0, 3) {
            return Err(format!("row {row}: Start missed 1P Game A"));
        }
        if let Some(lives) = previous {
            if ram[0x5c] < lives {
                return Err(format!("row {row}: lost a life before floor {floor}"));
            }
            if ram[0x5f] != entered - 1 {
                if ram[0x5f] != entered || ram[0x51] != 1 {
                    return Err(format!("row {row}: unexpected floor transition"));
                }
                entered += 1;
                if entered == floor {
                    return Ok(row);
                }
            }
        }
        if previous.is_some() || pad == 8 {
            previous = Some(ram[0x5c]);
        }
    }
    Err(format!("no floor {floor} load within this recording"))
}

fn splice(seed: &[u8], keep: usize, donor: &[u8], skip: usize) -> Result<Vec<u8>, String> {
    let suffix = &donor[skip..];
    if keep + suffix.len() > lemurs_nes_movie::MAX_FRAMES {
        return Err("candidate exceeds replay row limit".into());
    }
    Ok([&seed[..keep], suffix].concat())
}

#[test]
fn donor_starts_after_its_own_load() {
    assert_eq!(
        splice(&[8, 64, 1], 2, &[8, 64, 64, 2], 3).unwrap(),
        [8, 64, 2]
    );
}

#[derive(Default)]
struct Observation {
    stairs: usize,
    load: usize,
    loss: usize,
    last: usize,
}

fn active_third_floor(ram: &Ram) -> bool {
    (ram[0x50], ram[0x51], ram[0x5f]) == (1, 2, 2)
}

// Route.lean, inTime .left. This assumes the remaining path respects the
// model's speed limit. Zero means we did not apply the bound.
fn approach(ram: &Ram, id: usize, at: usize, deadline: usize) -> (usize, bool) {
    let x = usize::from(u16::from_le_bytes([ram[0xd4], ram[0xe5]]));
    if !active_third_floor(ram) || ram[0x4a6] > 48 || !(80..=1712).contains(&x) {
        return (0, false);
    }
    // The step attempts x = 79 before clamping to 80. Use the walking
    // fraction, not the automatic stair actor's fraction at $049D.
    let distance = 256 * (x - 79) - usize::from(ram[0x49e]);
    let earliest = at + distance.div_ceil(288);
    (earliest, id != 0 && earliest > deadline)
}

#[test]
fn approach_counts_the_last_fraction_and_preserves_the_control() {
    let mut ram = [0; 2048];
    ram[0x50] = 1;
    ram[0x51] = 2;
    ram[0x5f] = 2;
    [ram[0xd4], ram[0xe5]] = 299_u16.to_le_bytes();
    ram[0x49e] = 224;
    assert_eq!(approach(&ram, 1, 7312, 7507), (7507, false));
    assert_eq!(approach(&ram, 1, 7313, 7507), (7508, true));
    assert_eq!(approach(&ram, 0, 7313, 7507), (7508, false));
    [ram[0xd4], ram[0xe5]] = 81_u16.to_le_bytes();
    assert_eq!(approach(&ram, 1, 100, 101), (101, false));
    ram[0x49e] = 223;
    assert_eq!(approach(&ram, 1, 100, 101), (102, true));
    for (offset, value) in [
        (0x50, 0),
        (0x51, 3),
        (0x5f, 3),
        (0x4a6, 49),
        (0xd4, 79),
        (0xe5, 7),
    ] {
        let mut outside = ram;
        outside[offset] = value;
        assert_eq!(approach(&outside, 1, 100, 101), (0, false));
    }
}

fn probe(
    mut machine: Machine,
    initial: &Ram,
    plan: &Plan,
    pads: &mut [u8],
    id: usize,
) -> Result<Observation, String> {
    let mut result = Observation::default();
    let mut sample = *initial;
    let mut mode = initial[0x51];
    let mut lives = initial[0x5c];
    let mut earliest = 0;
    let mut cut = false;
    for row in plan.first..=plan.through {
        // A movie may end during the jump. Continue with a neutral controller.
        let pad = pads.get(row - 1).copied().unwrap_or(0);
        let ram = step(&mut machine, row, pad)?;
        result.last = row;
        if result.stairs == 0 {
            sample = *ram;
            if mode == 2 && ram[0x51] == 3 {
                result.stairs = row;
                if plan.study == Study::Knife && id != 0 {
                    pads[row..plan.through].fill(0);
                }
            }
        }
        mode = ram[0x51];
        if ram[0x5c] < lives {
            result.loss = row;
            break;
        }
        lives = ram[0x5c];
        if ram[0x5f] != initial[0x5f] && result.load == 0 {
            result.load = row;
            if plan.study == Study::Knife {
                break;
            }
        }
        if plan.study == Study::Staff && (result.stairs != 0 || ram[0x23] > 1) {
            break;
        }
        if let Study::Approach { at, deadline } = plan.study
            && row == at
            && result.stairs == 0
        {
            (earliest, cut) = approach(ram, id, at, deadline);
            if cut {
                break;
            }
        }
    }

    let x = i32::from(u16::from_le_bytes([sample[0xd4], sample[0xe5]])) * 8
        - i32::from(sample[0x49e] / 32);
    let timer = sample[0x390..0x394]
        .iter()
        .fold(0, |acc, &d| acc * 10 + u32::from(d));
    let Edit {
        reverse,
        start,
        duration,
        mask,
    } = plan.edits[id];
    let extra = if matches!(plan.study, Study::Approach { .. }) {
        format!(",{earliest},{}", u8::from(cut))
    } else {
        String::new()
    };
    println!(
        "{id},{reverse},{start},{duration},{mask},{},{},{},{},{},{},{},{x},{timer},{}{extra}",
        result.stairs,
        result.load,
        result.loss,
        result.last,
        sample[0x4a6],
        sample[0x20],
        sample[0x49d],
        sample[0xcf]
    );
    Ok(result)
}

fn save(path: &str, pads: &[u8]) -> Result<(), String> {
    if !path.ends_with(".pads") {
        return Err("expected a new .pads path".into());
    }
    let mut options = OpenOptions::new();
    options.write(true).create_new(true);
    #[cfg(unix)]
    std::os::unix::fs::OpenOptionsExt::mode(&mut options, 0o600);
    options
        .open(path)
        .and_then(|mut f| f.write_all(pads))
        .map_err(|e| format!("saving candidate: {e}"))
}

fn run(args: &[String]) -> Result<(), String> {
    let [rom, movie, rest @ ..] = args else {
        return Err(USAGE.into());
    };
    let image = Path::new(rom);
    let (rom, seed) = load(image, Path::new(movie))?;
    if let [op, args @ ..] = rest
        && op == "grid"
    {
        return grid::run(&rom, &seed, args);
    }
    if let [op, floor, donor, path] = rest
        && op == "splice"
    {
        let floor = floor
            .parse::<u8>()
            .ok()
            .filter(|n| (2..=5).contains(n))
            .ok_or("expected a floor from 2 to 5")?;
        let (_, donor) = load(image, Path::new(donor))?;
        let keep = floor_load(&rom, &seed, floor)?;
        let skip = floor_load(&rom, &donor, floor)?;
        let candidate = splice(&seed, keep, &donor, skip)?;
        save(path, &candidate)?;
        println!(
            "Floor {floor}: kept {keep} rows, continued at donor row {}. Replay to verify.",
            skip + 1
        );
        return Ok(());
    }
    let (study, options) = rest.split_at(
        rest.iter()
            .position(|arg| arg.starts_with("--"))
            .unwrap_or(rest.len()),
    );
    let plan = Plan::new(study, &seed)?;
    let last = plan.edits.len() - 1;
    let number = |v: &str| v.parse::<usize>().map_err(|_| "expected a trial index");
    let (a, b, output) = match options {
        [] => (1, last, None),
        [flag, a, b] if flag == "--trials" => (number(a)?, number(b)?, None),
        [flag, id, path] if flag == "--save" => (number(id)?, number(id)?, Some(path)),
        _ => return Err(USAGE.into()),
    };
    if a == 0 || a > b || b > last {
        return Err(format!(
            "expected trial IDs 1 through {last} in ascending order (control 0 always runs)"
        ));
    }

    let (root, before) = checkpoint(&rom, &seed[..plan.first - 1])?;
    let filtering = matches!(plan.study, Study::Approach { .. });
    if before[0x51] != 2
        || (filtering && !active_third_floor(&before))
        || (plan.study == Study::Staff && before[0x5f] != 0)
        || (plan.study == Study::Knife && (before[0x5f], before[0x4a6], before[0x5c]) != (2, 1, 3))
    {
        return Err(format!(
            "expected the study's active checkpoint before row {}, got mode {}, floor index {}, HP {}, lives {}",
            plan.first, before[0x51], before[0x5f], before[0x4a6], before[0x5c]
        ));
    }
    let extra = if filtering {
        ",earliest_stairs,cut"
    } else {
        ""
    };
    println!(
        "id,reverse,start,duration,mask,stairs,load,loss,last,hp,phase,fraction,x_eighths,timer,thrower{extra}"
    );
    let mut original_load = 0;
    for id in std::iter::once(0).chain(a..=b) {
        let mut pads = seed.clone();
        plan.apply(id, &mut pads);
        let result = probe(root.clone(), &before, &plan, &mut pads, id)?;
        if id == 0 {
            original_load = result.load;
        } else if let Some(path) = output {
            if plan.study == Study::Knife {
                if original_load == 0 || result.load == 0 || result.stairs == 0 || result.loss != 0
                {
                    return Err("cannot splice the original suffix without both floor loads".into());
                }
                pads = splice(&pads, result.load, &seed, original_load)?;
            }
            if pads.len() > lemurs_nes_movie::MAX_FRAMES {
                return Err("candidate exceeds replay row limit".into());
            }
            save(path, &pads)?;
        }
    }
    Ok(())
}

fn main() -> Result<(), String> {
    run(&env::args().skip(1).collect::<Vec<_>>())
}
