# Step through an NES replay in the browser

**TL;DR** Inspect each controller in an NTSC movie or pause the debugger after a CPU instruction.

## Replay a movie

`new MovieInputs(movie)` reads a local FM2 of up to 4 MiB and 100,000 rows.
Use `inputs()` to inspect the two controller bytes for each row without
loading a cartridge. `pad2Connected()` distinguishes an empty port from
a neutral controller. The first port must be connected. The host checks
the image and the movie’s `romChecksum()` before pairing the files.

`new MoviePlayer(rom, movie)` uses the [event-driven NES engine](../accelerator/)
with [FCEUX startup](../../Playback.md#match-an-fceux-cold-start). These
movies use legacy video, default power-on RAM and no saved state.

- Row 1 shows a black screen. Both pads must be neutral. A reset is optional
  on this row and no commands are allowed afterward.
- `seekTo(2)` applies input bytes 2 and 3 and draws the first picture.
  The picture and RAM always describe the same completed row.
- To scrub a long movie, call `rewindTo(target)`, then read `row()` and
  advance in short batches. An in-memory cache budgets 32 MiB for copies
  of the full machine. Only the requested rows and checkpoints need video.
- `length()` counts recorded rows. Up to 900 neutral rows can follow to
  confirm an ending. They do not extend the recording or its score.
- Call `free()` on both WebAssembly objects when switching movies or leaving
  the player.

## Compare two recordings

Open [the comparison](https://lemurs.alkem.dev/nes/games/smb1/replay/compare/).
The input chart works without a cartridge. Opening the matching ROM adds
video and RAM from two independent machines. Use the first RAM difference
control to inspect every frame in the overlap, including frames where a
byte changes only briefly. A match covers the sampled frame boundaries.
It cannot rule out a change between two samples.

- The cursor uses recording A’s frame numbers. Recording B reads the same
  row number plus the signed offset. Align by frame, Start, victory or a
  manual offset. Alignment never changes either score.
- A link identifies two reviewed recordings by their public IDs. A JSON
  session pins their SHA-256 digests and records the frame, alignment and
  watched addresses. Local movies are **embedded in full**, including FM2
  headers. Keep that file private. A session contains no ROM or RAM.
- The CSV has one row per aligned pair. Each pad is a decimal bit mask
  with A in bit 0 and Right in bit 7. The XOR columns mark changed
  buttons. Check the connected and recorded flags to distinguish an
  absent controller, idle input and a released pad after the last row.

For a Rust tool, first validate both files against the same cartridge
revision and startup profile. Seek each player to its starting row.
Use `None` to inspect all 2,048 work RAM bytes or `Some(address)` to
inspect one byte. This example starts B three frames ahead of A.

```rust
use lemurs_nes_debugger::MoviePlayer;

fn compare(rom: &[u8], first: &[u8], second: &[u8]) -> Result<(), String> {
    let mut a = MoviePlayer::new(rom, first)?;
    let mut b = MoviePlayer::new(rom, second)?;
    if b.length() < 4 {
        return Err("No overlap at this offset".into());
    }
    b.seek_to(4)?;
    let last = a.length().min(b.length() - 3);
    if let Some(row) = a.first_ram_diff(&mut b, last, None)? {
        println!("First RAM difference at A row {row}, B row {}", b.row());
    }
    Ok(())
}
```

The browser calls the same Rust method in short batches. A new scrub
cancels pending work. The two tracks keep at most 16 recent pictures each
in addition to the emulator checkpoints for reverse playback.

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
