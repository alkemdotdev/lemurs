//! Compare repaired headers with known ones. Standard input holds one image on
//! each line: its path and, after a tab, the 16 bytes of the known header in
//! hexadecimal. Without them the file's own header is the known one.
//!
//! cargo run --release -p lemurs-nes-header --example evaluate < LIST
//!
//! Two headers count as equal if the game shows the same pictures with both.
use lemurs_nes_header::{
    image::{Format, Header},
    repair::{Confidence, Hints, repair},
    trial::{self, Trial},
};
use std::{
    collections::BTreeMap,
    error::Error,
    fs, io,
    sync::{
        Mutex,
        atomic::{AtomicUsize, Ordering},
    },
    thread,
};

const JOBS: usize = 4;
const PICTURES: u32 = 900;

fn play(file: &[u8], header: &[u8]) -> Option<Trial> {
    let mut image = header.to_vec();
    image.extend_from_slice(&file[16..]);
    let known = Header::parse(&image).ok()?;
    if known.format == Format::Nes2 {
        image.truncate(known.start() + known.program + known.patterns);
    }
    trial::run(&image, PICTURES).ok()
}

/// The share of pictures that two runs have in common.
fn agreement(a: Option<&Trial>, b: Option<&Trial>) -> f64 {
    let (Some(a), Some(b)) = (a, b) else {
        return 0.0;
    };
    let same = a
        .looks
        .iter()
        .zip(&b.looks)
        .filter(|(a, b)| a.picture == b.picture)
        .count();
    same as f64 / a.looks.len().max(b.looks.len()).max(1) as f64
}

fn judge(line: &str) -> Result<(&'static str, String), Box<dyn Error>> {
    let (path, known) = line.split_once('\t').unwrap_or((line, ""));
    let file = fs::read(path)?;
    let report = repair(&file, &Hints::default(), &mut None)?;
    let why: Vec<&str> = report
        .findings
        .iter()
        .map(|finding| finding.0.as_str())
        .collect();
    let own = &file[..16];
    let known = if known.is_empty() {
        own.to_vec()
    } else {
        hex(known).ok_or("bad header")?
    };
    let verdict = if known == own && !report.changed() {
        match report.confidence {
            Confidence::Unsure => "right header, but the game does not run",
            _ => "right header kept",
        }
    } else {
        let truth = play(&file, &known);
        let before = agreement(play(&file, own).as_ref(), truth.as_ref());
        let after = agreement(
            play(&report.image, &report.image[..16]).as_ref(),
            truth.as_ref(),
        );
        match (report.changed(), before >= 0.98, after >= 0.98) {
            _ if truth.is_none_or(|truth| truth.trouble().is_some()) => "known header does not run",
            (false, true, _) => "other header kept, same pictures",
            (false, false, _) if report.confidence == Confidence::Unsure => "not sure, kept",
            (false, false, _) => "missed, kept a header with other pictures",
            (true, _, true) => "repaired",
            (true, true, false) => "BROKEN",
            (true, false, false) if after > before => "better, but not the same pictures",
            (true, false, false) => "changed and still wrong",
        }
    };
    Ok((
        verdict,
        format!("{} -> {} {why:?}", report.before.board, report.after.board),
    ))
}

fn hex(text: &str) -> Option<Vec<u8>> {
    let pairs = text.as_bytes().chunks(2);
    pairs
        .map(|pair| u8::from_str_radix(str::from_utf8(pair).ok()?, 16).ok())
        .collect()
}

fn main() -> Result<(), Box<dyn Error>> {
    let lines = io::stdin().lines().collect::<Result<Vec<_>, _>>()?;
    let next = AtomicUsize::new(0);
    let counts = Mutex::new(BTreeMap::<&str, u32>::new());
    thread::scope(|scope| {
        for _ in 0..JOBS {
            scope.spawn(|| {
                while let Some(line) = lines.get(next.fetch_add(1, Ordering::Relaxed)) {
                    let (verdict, text) =
                        judge(line).unwrap_or_else(|error| ("unreadable", error.to_string()));
                    *counts
                        .lock()
                        .expect("no worker panics")
                        .entry(verdict)
                        .or_default() += 1;
                    if !matches!(
                        verdict,
                        "right header kept" | "other header kept, same pictures"
                    ) {
                        let name = line
                            .split('\t')
                            .next()
                            .and_then(|path| path.rsplit('/').next());
                        println!("{verdict}: {} {text}", name.unwrap_or_default());
                    }
                }
            });
        }
    });
    for (verdict, count) in counts.into_inner()? {
        println!("{count:6} {verdict}");
    }
    Ok(())
}
