//! Measure a single continuously rendered replay. Supply two bytes per
//! picture on disk, one byte per controller after startup alignment.
use lemurs_nes_accelerator::Machine;
use std::{env, fs, hint::black_box, time::Instant};
fn main() -> Result<(), String> {
    let args: Vec<_> = env::args_os().skip(1).collect();
    let [rom, movie] = args.as_slice() else {
        return Err("expected NROM image and paired controllers".into());
    };
    let bytes = fs::read(rom).map_err(|e| e.to_string())?;
    let pads = fs::read(movie).map_err(|e| e.to_string())?;
    if pads.is_empty() || pads.len() % 2 != 0 {
        return Err("expected complete controller pairs".into());
    }
    let mut machine = Machine::load(&bytes)?;
    let t = Instant::now();
    let mut cycles = 0;
    for &pair in pads.as_chunks::<2>().0 {
        let frame = machine.run_frame(pair)?;
        cycles = frame.cycles;
        black_box(frame);
    }
    let ns = t.elapsed().as_nanos();
    println!(
        "{} pictures, {} cycles, {}ns, {:.2} frames/s",
        pads.len() / 2,
        cycles,
        ns,
        pads.len() as f64 * 5e8 / ns as f64
    );
    Ok(())
}
