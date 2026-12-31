# NTSC NES reference console in Lean

**TL;DR** The Lean console executes NES instructions, renders each visible pixel and clocks five audio channels on one timeline.

Use [Console.lean](Console.lean) as the executable reference for this
profile. Start a game from its original bytes, drive the controllers
and observe the returned state. Keep faster implementations separate.
A proof about this machine still needs hardware evidence for its premises.

```mermaid
flowchart LR
  pad[Two controllers] --> bus
  cpu[2A03 CPU] <--> bus[CPU bus and DMA]
  bus <--> apu[APU]
  bus <--> ppu[2C02 PPU]
  bus <--> board[Cartridge]
  ppu <--> board
  ppu --> frame[Color and emphasis]
  apu --> mix[Digital mix]
```

For recorded input, [replay a two-controller movie](Playback.md) and compare frame traces.

## Advance one frame

```lean
import Lemurs.NES.Console
open Lemurs.NES

def pressRight (image : ByteArray) : Except String (Nat × UInt8 × ByteArray) := do
  let start ← Console.load image
  let stop ← Console.runFrame start 0x80 0
  return (stop.bus.cycles, Console.peek stop 0x0000, stop.bus.ppu.pixels.framebuffer)
```

`Console.load` reads the cartridge and runs the seven reset cycles.
Keep the returned state between frames. Pass one byte per pad with bits
0 through 7 for A, B, Select, Start, Up, Down, Left and Right.
The console accepts any byte. A category can restrict legal input.

| Operation | Boundary |
| --- | --- |
| `Console.step` | One instruction or interrupt entry |
| `Console.runFrame` | First instruction boundary at or after the next scanline 240, dot 0 |
| `Console.peek` | Observe a CPU address without consuming a read |
| `APU.mix s.bus.apu` | Instantaneous unsigned digital mix before analog filtering |
| `s.bus.ppu.pixels` | 256×240 raw color indices and a separate emphasis plane |

Every CPU cycle clocks three PPU dots. The CPU transfers after dot two
and samples interrupts after dot three. DMA uses the same clock. A stalled
controller read can span several cycles with one output-enable pulse.
See the [CPU bus](Bus.md) and [register conflicts](https://www.nesdev.org/wiki/DMA#Register_conflicts).

A jam, stalled transfer or missing frame boundary stops the frame runner
with an error. At a minimum of 2 cycles per instruction, the 16,000-step
limit exceeds the longest NTSC frame. Never score a truncated frame.

## Find the first differing instruction

Run a synthetic NROM cartridge without downloading any game. The first
command checks the matching prefix. The second intentionally exits with
an error after showing where the selected fields agree again.

```sh
cargo lemurs difftest console --steps 9887
cargo lemurs difftest console --until-rejoin
```

The [probe](crates/cpucheck/src/nrom.rs) writes `$10` to `$2000` during
warm-up. It then reads `$2002`, clears A and repeats. Add `--field latch-low`
to see bit 4 differ at step 9,887 (cycle 29,668). The next load exposes
that bit in A. Clearing A restores agreement on the default fields
while the PPU latches still differ.

| End of instruction | CPU cycle | Lean A | TetaNES A |
| --- | ---: | ---: | ---: |
| Read status at `$8005` | 29,672 | `$10` | `$00` |
| Clear A at `$8008` | 29,674 | `$00` | `$00` |

Supply an NTSC image that both models support to check your own case.
The command prints the SHA-256 and runs from reset with both pads released.

```sh
cargo lemurs difftest console "$ROM" --steps 20000 --field a --field latch-low
```

- By default, compare PC, stack pointer, A, X, Y, six flags (`P & $CF`)
  and PPU scanline and dot. Repeat `--field` to replace that list.
  Use `raw-p` for all eight status bits, `latch` for the full PPU latch
  or `latch-low` for its low five bits. The printed `LDA` hint uses a
  TetaNES peek at an absolute load. It does not record the bus transfer.
- The [TetaNES 1.0.0 adapter](crates/lemurs-tetanes/src/frame_end.rs)
  adds one master tick and flips the initial frame parity.
  Reset shows dots 21 and 20. Compare dots starting after the first
  instruction, when the correction takes effect. Use `--stock-phase` to
  leave TetaNES unchanged.
- TetaNES includes accepted interrupt entry in its instruction step.
  [Lean](Instructions.lean) services its own pending poll separately
  before comparison. A difference in entry or CPU clock always stops
  the check. A match covers only the selected instruction boundaries.

## Check the timing

- Run the [84 public diagnostics](Diagnostics.md) and [147 AccuracyCoin cases](Accuracy.md).
- For [World 1-1](Games/SMB1/LeanReplay.md), compare a locally supplied game
  against the independent frame-end records.
- `cpuWrite_cycles` proves each CPU write consumes one cycle. `cpuRead_cycles`
  proves the same for reads when neither DMA engine requests a halt.
  Both theorems count CPU cycles in the model. Hardware timing is a separate claim.

## Which NES does this describe?

| Part | Fixed choice | Open questions |
| --- | --- | --- |
| CPU | [Shared 2A03 executor](../Hardware/MOS6502/README.md), binary arithmetic, 256 opcode bytes | Unstable opcodes vary between chips |
| Video | NTSC 2C02, even first frame, zero RAM and one [clock alignment](https://www.nesdev.org/wiki/PPU_frame_timing) | Sub-dot races, unstable VRAM contention and OAM decay |
| Audio | [Early RP2A03G](APU.lean), get first, deterministic DMC phase | Late G/H double fetches and analog output |
| Input | NES-001, two standard controllers | Famicom wiring, light guns and expansion devices |
| Cartridge | [NROM, CNROM and Sharp MMC3B/C](Cartridge.lean) | Other boards, battery persistence and PAL timing |

The PPU [data latch](PPURegisters.lean) uses a fixed 600ms decay estimate.
Temperature and chip revision can change the actual decay. The initial
clock phase and frame parity can change the instruction that first sees
an interrupt. Record both when comparing consoles.

### Two independent choices that affect a verdict

1. **Unstable LXA** (`$AB`). The CPU computes `(A OR mask) AND operand`.
   The [single-instruction vectors](../Hardware/MOS6502/Tests/README.md)
   use `$EE`. This console uses `$FF` for every cartridge, so A and X take
   the operand. With A = `$00` and operand `$11`, the results are `$00`
   and `$11` respectively. [The immediate instruction diagnostic][immediate]
   fails under `$EE`. ANE uses `$EE` in both profiles. See the discussion
   of [unstable opcodes](https://www.masswerk.at/nowgobang/2021/6502-illegal-opcodes).
2. **Unspecified RAM**. `Console.load` uses iNES compatibility mode. A zero
   in byte 8 of a legacy header maps 8KiB at `$6000`. For a known board,
   use `Cartridge.parse` and `Console.power` to select the board default.
   The [PPU read buffer test][buffer] needs that RAM to report a verdict.
   Modern NES 2.0 images declare RAM explicitly.

Neither choice depends on a game name, file digest or expected result.
Unsupported layouts fail at load time. See the [synthetic console
checks](ConsoleTests.lean) for both LXA variants, controller reads,
open bus and simultaneous sprite and sample DMA.

[immediate]: https://github.com/christopherpow/nes-test-roms/blob/95d8f621ae55cee0d09b91519a8989ae0e64753b/instr_test-v5/source/03-immediate.s
[buffer]: https://github.com/christopherpow/nes-test-roms/blob/95d8f621ae55cee0d09b91519a8989ae0e64753b/ppu_read_buffer/source/common/text_out.s#L3-L26
