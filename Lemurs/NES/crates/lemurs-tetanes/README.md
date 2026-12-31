# Step through an NES replay with TetaNES

**TL;DR** Start a fresh machine and supply one controller byte per completed frame.

| Operation | Contract |
| --- | --- |
| `Nes::new(rom)` | TetaNES 1.0.0, NTSC, zero RAM, no saved SRAM, audio off, Pixellate video |
| `Nes::new_aligned(rom)` | Same setup with the CPU master clock advanced by 1 tick and initial PPU frame parity flipped to align with Lean |
| `frame_end()` | After a step, sample PC, CPU cycle, scanline, dot, A, X, Y, raw P and SP without touching the bus |
| `step(input)` | Hold port 1 for one frame and leave port 2 neutral. Reject incomplete steps. |
| `wram()` | Borrow the current work RAM |
| `frame_buffer_raw()` | Borrow 61,440 PPU values before RGB conversion, including any emphasis bits |
| `frame_buffer_into(output)` | Read pixels into a reusable buffer from an immutable validator |
| `frame_buffer()` | Borrow the current 256×240px RGBA image |

Bits 0 through 7 represent A, B, Select, Start, Up, Down, Left and Right.
A submitted byte describes the input on offer for the frame. To count
controller polls, observe the reads separately.

The game chooses the cartridge revision, legal inputs and finish rule.
Run `cargo test -p lemurs-nes-tetanes` to check two fresh instances against a
small original cartridge that reads A. This test needs no external files.

## Inspect the first accepted frame

Use `frame_buffer_into` inside a [replay validator](../../../../crates/lemurs-replay/README.md).
It only borrows the machine. Reuse one `Frame` for the whole run.
Call `frame_buffer_raw` instead to compare raw palette values. Keep the
upper bits if either console uses color emphasis.

The synthetic cartridge polls A and stores the result at address
`$0001`. The test reads the pixels and this byte from the same completed
frame. The driver stops at frame 2 and leaves the next input untouched.

| Frame | Button offered | Value at `$0001` | Action |
| ---: | --- | ---: | --- |
| 1 | None | 0 | Keep running |
| 2 | A | 1 | Accept |
| 3 | Right | — | Never applied |
Compare [68 diagnostic verdicts](suites.md) with the Lean console using
`python3 infra/nes_diagnostics.py --fetch --engine tetanes`. The adapter's
`peek(address)` inspects the CPU bus without read side effects and
`soft_reset()` models the Reset button.

## Search for three taps

The [example](examples/search.rs) builds an original NROM program that
counts each change from released to pressed on port 1 A. The counter at
`$00` after frame 5 defines the score. Port 2 stays neutral. The seed
releases A for all 5 frames and scores 0 taps. Both searches find
`A-A-A` for 3 taps. Skipping the last press gives 2 taps.

| Search | Proposals | Fresh replay per proposal | Shared prefixes |
| --- | ---: | ---: | ---: |
| Hill climb | 14 proposals | 70 frames | 57 frames |
| Beam, width 2 | 18 proposals | 58 frames | 38 frames |

These counts cover only the frames emulated during search. They exclude
seed evaluation, checkpoint restore and final replay. Cloning also takes
time, so fewer frames alone cannot establish a speedup.

```sh
cargo run --locked -p lemurs-nes-tetanes --example search
mkdir -p .local
cargo run --locked -p lemurs-nes-tetanes --example search -- save .local/taps.bin
cargo run --locked -p lemurs-nes-tetanes --example search -- resume .local/taps.bin
```

Use a new filename for each save. The `save` command stops the width-2 beam
after 7 proposals. The `resume` command checks the
[search checkpoint](../../../Core/crates/search/README.md) and runs the
remaining 11 proposals. A fresh machine replays the winner.

Run `cargo test --locked -p lemurs-nes-tetanes --example search` to check
all 32 possible inputs against a separate tap count and compare forks with
fresh replay. The generated cartridge has SHA-256
`8ac21eac95255dbdbbaf0e192ba21879ac4a5682d34540b9e273574a4c325725`.
