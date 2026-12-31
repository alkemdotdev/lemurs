# Step through an NES replay in the browser

**TL;DR** The debugger runs the native replay adapter’s NTSC configuration in WebAssembly and can stop after each CPU instruction.

## Try a breakpoint

1. From the repository root, run `cd site && npm ci && npm run dev`.
2. Open `/docs/nes/` and reset the built-in demo.
3. Set a program counter breakpoint at `$8001` and press Play.
   The CPU has executed `SEI` and the next instruction is `CLD`.
   The first frame is still in progress.

The debugger starts at frame 0 with zeroed work RAM and no saved SRAM.
Each port takes one byte. Bits 0 through 7 hold A, B, Select, Start, Up,
Down, Left and Right in order. The engine uses TetaNES 1.0.0, Pixellate
video and no audio. It accepts iNES and NES 2.0 images up to 8 MiB with
a supported mapper and no trainer.

A frame step stops at the first matching instruction boundary or the
end of the frame. A RAM watch compares the byte after each instruction.
Writing the same value does not stop playback. A PC match takes priority
when both conditions trigger. Resume executes at least one instruction.

The preview decodes six consecutive instructions starting at the PC.
Branches and jumps may change which one runs next. The PPU control display
uses the current temporary scroll address for its low two bits. A write
to PPUADDR can change them. During a partial frame the screen includes
pixels from the previous frame.

## Rebuild and test

Run `cargo test --locked -p lemurs-nes-debugger` from the root. An original
test cartridge strobes both controllers and changes the backdrop. The
tests compare full-frame replay with single steps and breakpoint resumes.

The site’s `dev`, `check` and `build` scripts run
[build-nes.sh](../../../../site/build-nes.sh) before Astro. The script
uses Rust 1.99.1 with `wasm32-unknown-unknown` and wasm-bindgen 0.2.131.
Use an existing matching rustup toolchain on macOS. On x86-64 Linux
the script can bootstrap Rust in the checkout with Bash, curl, tar,
Node and a C linker. It verifies downloaded tools against pinned SHA-256
digests. Generated bindings and the build cache stay out of Git.
