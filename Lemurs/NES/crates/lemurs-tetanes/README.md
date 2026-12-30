# Step through an NES replay with TetaNES

**TL;DR** Start a fresh machine and supply one controller byte per completed frame.

| Operation | Contract |
| --- | --- |
| `Nes::new(rom)` | TetaNES 1.0.0, NTSC, zero RAM, no saved SRAM, audio off, Pixellate video |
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
