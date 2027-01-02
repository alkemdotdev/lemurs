//! Compare how Lemurs and independent emulators play local NES images.
mod align;
mod calibration;
mod cart;
mod cli;
mod compare;
mod console;
mod examine;
mod header;
mod index;
mod outcome;
mod play;
mod player;
mod recording;
mod report;
mod schedule;
mod selfcheck;
mod sheet;
mod sweep;
mod trace;
mod verdict;
mod worker;

fn main() -> anyhow::Result<()> {
    cli::run()
}
