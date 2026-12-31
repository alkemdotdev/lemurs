//! End-to-end comparison. CI builds the Lean producer before running these tests.
use lemurs_nes_cpucheck::nrom::Nrom256;
use std::{io::Write, path::Path, process::Command};
use tempfile::NamedTempFile;

fn compare(cart: Option<Nrom256>, args: &[&str], success: bool) -> String {
    let mut image = NamedTempFile::new().unwrap();

    let root = Path::new(env!("CARGO_MANIFEST_DIR")).join("../../../..");
    let mut command = Command::new(env!("CARGO_BIN_EXE_difftest"));
    command.current_dir(root).arg("console");
    if let Some(cart) = cart {
        image.write_all(&cart.into_image()).unwrap();
        command.arg(image.path());
    }
    let output = command.args(args).output().unwrap();
    let text = format!(
        "{}{}",
        String::from_utf8_lossy(&output.stdout),
        String::from_utf8_lossy(&output.stderr)
    );
    assert_eq!(output.status.success(), success, "{text}");
    text
}

#[test]
#[ignore = "requires lake build nes-instructions"]
fn observe_one_latch_difference_then_rejoin() {
    compare(None, &["--steps", "9887"], true);
    let trace = compare(None, &["--until-rejoin"], false);
    for expected in [
        "first difference step=9888 fields=[A, Flags]",
        "cycle=29668 PPU=261:3 PC=$8005",
        "LDA $2002",
        "cycle=29672 PPU=261:15 PC=$8008",
        "rejoin step=9889",
        "cycle=29674 PPU=261:21 PC=$800A",
    ] {
        assert!(trace.contains(expected), "missing {expected} in {trace}");
    }
    let latch = compare(None, &["--field", "latch-low", "--until-rejoin"], false);
    assert!(
        latch.contains("difference at step 9887, no rejoin through step 10000"),
        "{latch}"
    );
    let full = compare(None, &["--field", "latch"], false);
    assert!(
        full.contains("first difference step=9132 fields=[Latch]"),
        "{full}"
    );
    // Identical program with the driving write changed from $10 to zero.
    let control = Nrom256::latch_probe(0).unwrap();
    compare(Some(control), &["--steps", "11000"], true);
}

#[test]
#[ignore = "requires lake build nes-instructions"]
fn distinguish_raw_p_and_clock_phase() {
    // Restore $04 from the stack. Both CPUs retain the same six flags.
    let cart = || Some(Nrom256::program(&[0xa9, 4, 0x48, 0x28]).unwrap());
    compare(cart(), &["--steps", "3"], true);
    let raw = compare(cart(), &["--steps", "3", "--field", "raw-p"], false);
    assert!(raw.contains("step=3 fields=[RawP]"), "{raw}");
    let phase = compare(cart(), &["--steps", "1", "--stock-phase"], false);
    assert!(phase.contains("step=1 fields=[Ppu]"), "{phase}");
}

#[test]
#[ignore = "requires lake build nes-instructions"]
fn compare_interrupt_service_once_per_entry() {
    // Wait two vblanks, enable NMI, then loop. The interrupt handler only returns.
    let mut cart = Nrom256::program(&[
        0xad, 2, 0x20, 0x10, 0xfb, 0xad, 2, 0x20, 0x10, 0xfb, 0xa9, 0x80, 0x8d, 0, 0x20, 0x4c,
        0x0f, 0x80, 0x40,
    ])
    .unwrap();
    cart.write_prg(0xfffa, &[0x12, 0x80]).unwrap();
    let trace = compare(Some(cart), &["--steps", "30000"], true);
    assert!(trace.contains("interrupt entries=1"), "{trace}");
}

#[test]
#[ignore = "requires lake build nes-instructions"]
fn a_cpu_jam_never_counts_as_a_match() {
    let cart = Nrom256::program(&[0x02]).unwrap();
    let trace = compare(Some(cart), &["--steps", "1"], false);
    assert!(
        trace.contains("CPU jam") && !trace.contains("matched 1"),
        "{trace}"
    );
}
