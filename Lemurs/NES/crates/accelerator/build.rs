//! Build the generator with the repository's pinned Lean compiler. The output
//! belongs to this Cargo build, never to the working tree.
use std::{env, path::PathBuf, process::Command};

fn main() {
    let root = PathBuf::from(env!("CARGO_MANIFEST_DIR")).join("../../../..");
    for path in [
        "lean-toolchain",
        "lakefile.toml",
        "Lemurs/Hardware/MOS6502",
        "Lemurs/NES",
    ] {
        // Watch Lean inputs only. Watching the whole device tree also watches Cargo itself.
        let path = root.join(path);
        if path.is_dir() {
            for entry in std::fs::read_dir(&path).expect("Lean model directory") {
                let file = entry.expect("Lean model entry").path();
                if file.extension().is_some_and(|ext| ext == "lean") {
                    println!("cargo:rerun-if-changed={}", file.display());
                }
            }
        } else {
            println!("cargo:rerun-if-changed={}", path.display());
        }
    }
    println!(
        "cargo:rerun-if-changed={}",
        root.join("Lemurs/NES/Accelerator").display()
    );
    let status = Command::new("lake")
        .args(["exe", "nes-codegen"])
        .arg(env::var_os("OUT_DIR").expect("Cargo output directory"))
        .current_dir(root)
        .status()
        .expect("install the repository Lean toolchain to generate the NES kernels");
    assert!(status.success(), "Lean NES generation failed");
}
