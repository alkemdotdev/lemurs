//! Native builds run the pinned Lean generator. The browser build uses the
//! same generated sources, checked byte for byte in CI, without installing Lean.
use std::{env, path::PathBuf, process::Command};

fn main() {
    // The fuzzer plays boards that nobody built if this variable chooses some.
    println!("cargo:rustc-check-cfg=cfg(synthetic)");
    println!("cargo:rerun-if-env-changed=LEMURS_SYNTHETIC");
    if env::var_os("LEMURS_SYNTHETIC").is_some() {
        println!("cargo:rustc-cfg=synthetic");
    }
    // Pages also builds native rustdoc. CI compares these kernels with fresh Lean
    // output. Switching back to native must rerun Lake.
    println!("cargo:rerun-if-env-changed=LEMURS_RUSTDOC");
    if env::var("TARGET").as_deref() == Ok("wasm32-unknown-unknown")
        || env::var("LEMURS_RUSTDOC").as_deref() == Ok("1")
    {
        let out = PathBuf::from(env::var_os("OUT_DIR").expect("Cargo output directory"));
        println!("cargo:rerun-if-changed=wasm");
        for device in [
            "cpu", "calm", "apu", "ppu", "boards", "sound", "ports", "boot",
        ] {
            let file = format!("{device}_generated.rs");
            std::fs::copy(PathBuf::from("wasm").join(&file), out.join(file))
                .expect("regenerate the browser sources with lake exe nes-codegen");
        }
        return;
    }
    // Ask at run time. A copied target directory keeps the path of its origin.
    let package = env::var_os("CARGO_MANIFEST_DIR").expect("Cargo sets the package directory");
    let root = PathBuf::from(package).join("../../../..");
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
    for models in [
        "Lemurs/NES/Accelerator",
        "Lemurs/NES/Boards",
        "Lemurs/NES/Ports",
    ] {
        println!("cargo:rerun-if-changed={}", root.join(models).display());
    }
    let status = Command::new("lake")
        .args(["exe", "nes-codegen", "--vectors"])
        .arg(env::var_os("OUT_DIR").expect("Cargo output directory"))
        .current_dir(root)
        .status()
        .expect("install the repository Lean toolchain to generate the NES kernels");
    assert!(status.success(), "Lean NES generation failed");
}
