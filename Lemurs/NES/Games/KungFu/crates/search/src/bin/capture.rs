//! Capture private frames for inspection, never for the public site or for ranking.
#![forbid(unsafe_code)]
use lemurs_nes_accelerator::{Machine, Output};
use lemurs_nes_kungfu_search::{STARTUP_PICTURES, load};
use lemurs_nes_tetanes::Frame;
use serde_json::json;
use sha2::{Digest, Sha256};
use std::{
    env,
    fs::{self, File},
    io::{BufWriter, Write},
    path::Path,
};

fn sample(pad: u8, ram: &[u8; 2048]) -> [u16; 8] {
    [
        u16::from(pad),
        ram[0x5f] as u16,
        ram[0x51] as u16,
        ram[0x5c] as u16,
        ram[0x4a6] as u16,
        ram[0x4a5] as u16,
        u16::from_le_bytes([ram[0xd4], ram[0xe5]]),
        ram[0x49e] as u16,
    ]
}

fn run(args: &[String]) -> Result<(), Box<dyn std::error::Error>> {
    let [image, movie, job, name, first, last] = args else {
        return Err(
            "usage: capture IMAGE MOVIE JOB NAME FIRST LAST (one-based movie clock)".into(),
        );
    };
    if ![job, name].iter().all(|label| {
        !label.is_empty()
            && label
                .bytes()
                .all(|c| c.is_ascii_alphanumeric() || c == b'-')
    }) {
        return Err("expected a new capture name with letters, digits or hyphens".into());
    }
    let (first, last) = (first.parse::<usize>()?, last.parse::<usize>()?);
    let (rom, pads) = load(Path::new(image), Path::new(movie))?;
    if first == 0 || first > last || last > pads.len() + 1200 || last - first >= 15_000 {
        return Err(
            "expected up to 15,000 frames within the recording and 1,200-frame neutral tail".into(),
        );
    }
    let out = Path::new(".local/kungfu").join(job).join("raw").join(name);
    fs::create_dir_all(out.parent().unwrap())?;
    fs::create_dir(&out)?;
    #[cfg(unix)]
    {
        use std::os::unix::fs::PermissionsExt;
        fs::set_permissions(&out, fs::Permissions::from_mode(0o700))?;
    }
    let mut frames = BufWriter::with_capacity(1 << 20, File::create_new(out.join("frames.rgba"))?);
    let mut screen = Frame::default();
    let mut machine = Machine::load_event_driven(&rom)?;
    let mut rows = Vec::with_capacity(last - first + 1);
    let mut rgba = Sha256::new();
    let mut input = Sha256::new();
    let mut memory = Sha256::new();
    for _ in 0..STARTUP_PICTURES {
        machine.advance([0, 0], Output::State)?;
    }
    for row in 1..=last {
        let pad = pads.get(row - 1).copied().unwrap_or(0);
        let output = if row < first {
            Output::State
        } else {
            Output::Changes
        };
        let frame = machine
            .advance([pad, 0], output)
            .map_err(|e| format!("row {row}: {e}"))?;
        input.update([pad]);
        // The first row still carries the console's power-on RAM pattern.
        if row > 1 {
            memory.update(frame.ram);
        }
        if row < first {
            continue;
        }
        let new = frame.changes;
        screen.render_changes(
            frame.colors,
            frame.emphasis,
            new.last,
            new.picture,
            new.rows,
        )?;
        frames.write_all(screen.rgba())?;
        rgba.update(screen.rgba());
        rows.push(sample(pad, frame.ram));
    }
    frames.flush()?;
    let receipt = json!({
        "version":1,"first":first,"last":last,"movieRows":pads.len(),"startup":STARTUP_PICTURES,
        "width":256,"height":240,"rate":[3579546,59561],"palette":"TetaNES 1.0.0 Pixellate",
        "gameSha256":hex::encode(Sha256::digest(&rom)),
        "padsThroughLastSha256":hex::encode(input.finalize()),
        "ramFromRow2Sha256":hex::encode(memory.finalize()),
        "rgbaSha256":hex::encode(rgba.finalize()),
        "fields":["pad","floorIndex","mode","lives","health","boss","x","fraction"],
        "rows":rows,
    });
    fs::write(out.join("trace.json"), serde_json::to_vec(&receipt)?)?;
    println!(
        "{name}: {} native pictures at rows {first}–{last}",
        rows.len()
    );
    Ok(())
}

fn main() -> Result<(), Box<dyn std::error::Error>> {
    run(&env::args().skip(1).collect::<Vec<_>>())
}
