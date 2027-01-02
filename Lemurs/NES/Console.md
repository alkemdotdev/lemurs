# NES reference console in Lean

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

Every CPU cycle clocks three PPU dots, or four on every fifth cycle of a
PAL console. The CPU transfers after dot two and samples interrupts after
the last dot. DMA uses the same clock. A stalled
controller read can span several cycles with one output-enable pulse.
See the [CPU bus](Bus.md) and [register conflicts](https://www.nesdev.org/wiki/DMA#Register_conflicts).

A jam, stalled transfer or missing frame boundary stops the frame runner
with an error. At a minimum of 2 cycles per instruction, the 18,000-step
limit exceeds the longest frame of any region. Never score a truncated frame.

## Choose the console

The image asks for a console in byte 12 of its NES 2.0 header. An old iNES
header means NTSC. Pass a region to play on another one.

```lean
def onPAL (image : ByteArray) := Console.load image (region := some .pal)
def onFamicom (image : ByteArray) := Console.load image (startup := some .famicom)
```

| | NTSC | PAL | Dendy |
| --- | ---: | ---: | ---: |
| Header byte 12 | 0 or 2 | 1 | 3 |
| CPU cycles per picture | 29,780.5 | 33,247.5 | 35,464 |
| Lines per picture | 262 | 312 | 312 |
| Line that raises NMI | 241 | 241 | 291 |
| Sound tables | 2A03 | 2A07 | 2A03 |

- **PAL and Dendy pictures** have a black border. It covers the top line and
  two pixels at either side. Bits 0, 1 and 2 of the emphasis plane mean red,
  green and blue in every region.
- **PAL** ignores sprite writes from line 265 to line 310, where the PPU
  refreshes its sprite memory. A sample fetch never repeats a register read.
- **Dendy** stands for many clones. This one keeps the pulse duties of the 2A03,
  which some clones swap.

[Region.lean](Region.lean) holds the numbers and their sources. The
[region tests](RegionTests.lean) check them.

**What does the reset button do?** An NES-001 resets its CPU and its PPU. The
PPU then ignores `$2000`, `$2001`, `$2005` and `$2006` until the first pre-render
line. A Famicom’s PPU is ready before the CPU, and a reset leaves it running.
NTSC and PAL use `nes001`. Dendy uses `famicom`, which we
[infer from its games](Startup.lean). A board can name its own console with
`startup` in [its description](Boards/Syntax.lean).

On a Famicom, an NMI that the program left on could strike right after the reset.
Nobody can aim for that moment, so the button comes up at the top of the next
picture. The clock line M2 stops while the button is held, and most cartridges
with many games use that to [clear their bank registers][m2].

**Which console does a game need?** In Rust, `Options::suggested` plays 32 pictures
and presses reset. A game that loses a write to the blocked registers and then
stays dark gets a Famicom. Balloon Fight for the Famicom only does so after a reset.

[m2]: https://www.nesdev.org/wiki/Implementing_Mappers_In_Hardware

**Why does a pirate game stay blank?** A genuine sound chip raises an interrupt in
every picture until a program masks it. Some games were written for a clone that
starts with it masked, and they never acknowledge it. Pass `startup := some .clone`
to play them. In Rust, `Options::suggested` finds out by itself.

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
| Video | 2C02, 2C07 or UA6538, even first frame, zero RAM and one [clock alignment](https://www.nesdev.org/wiki/PPU_frame_timing) | Sub-dot races, unstable VRAM contention and OAM decay |
| Audio | [Early RP2A03G](APU.lean), get first, [sample timer as reset leaves it](#reset-decides-when-the-sample-timer-starts) | Late G/H double fetches and analog output |
| Input | NES-001, two standard controllers or [other devices](Ports.md) | The first Famicom's extra clocks |
| Cartridge | [Every documented board](Boards/README.md) | Battery persistence |

The initial clock phase and frame parity can change the instruction that
first sees an interrupt. Record both when comparing consoles.

`Console.powerWith` fixes initial work RAM, the video dot offset (0–2)
and the first [DMA half-cycle](https://www.nesdev.org/wiki/DMA) before
reset. `Console.power` keeps zero RAM, dot 0 and get first. The
[FCEUX replay profile](Playback.md#match-an-fceux-cold-start) uses
FCEUX’s RAM pattern, dot 0 and put first. These are reproducible startup
choices. An individual console can start in a different phase.

### Reset decides when the sample timer starts

The timer of the sample channel (DMC) is no such choice. Reset clears the
[shift register][timer] behind it, at power-on and on the reset button.

| The first opcode falls on | First output clock |
| --- | ---: |
| A put (get first) | 1,012 CPU cycles later |
| A get (put first) | 1,015 CPU cycles later |

Both values come from a [gate-level simulation of the 2A03][breaks]. The
[tests](ConsoleTests.lean) expect its first four sample fetches, cycle by cycle.

With get first, a bit can slip into the register before its clock stops. The
gates alone leave open how far it gets. A [recording that plays on a front-loading
NES][r08] agrees with the simulation. We gave its buttons to the Rust engine one
controller read at a time, with the video chip 5 dots ahead of the CPU. This start
plays Super Mario Bros. 3 from World 1 to the last map of World 8. After any other
slip the game gets no further than World 4.

The PAL 2A07 starts the same way. A [comparison of the two chips][pal] lists
another rate table and no other change to this register. We assume the same of the
Dendy clone. The first 2A03, without a letter, needs its own profile. There reset
[does not reach the reload of this register][letterless].

[timer]: https://github.com/emu-russia/breaks/blob/ae0f1726ce972065adcbc236b2d22db31be752f6/HDL/APU/dpcm.v#L397-L423
[breaks]: https://github.com/emu-russia/breaks
[r08]: https://github.com/alyosha-tas/NES_replay_files/tree/841749f770847cbcb5d3af38c3bb72cec46f2b48
[pal]: https://github.com/emu-russia/breaks/blob/ae0f1726ce972065adcbc236b2d22db31be752f6/BreakingNESWiki/APU/pal.md
[letterless]: https://github.com/emu-russia/breaks/blob/ae0f1726ce972065adcbc236b2d22db31be752f6/BreakingNESWiki/APU/old_2a03.md#dpcm

### How long does a PPU latch bit stay high?

Each bit defaults to 3,221,591 PPU dots, about 600ms. This is an
[estimate from the open bus test][decay]. The test reports variation
by console and temperature. The model lets you vary one lifetime at a
time without changing which bits a read refreshes.

This synthetic example gives D4 a lifetime of 10 dots so you can check
a read one dot before expiry and another on the expiry dot.

```lean
import Lemurs.NES.PPU
open Lemurs.NES.PPU

#guard
  let s := cpuWrite { cart := {}, cycles := 100, retention := { d4 := 10 } } 0x2000 0x11
  let (before, s) := cpuRead { s with cycles := 109 } 0x2002
  before == 0x11 && (cpuRead (tick s) 0x2002).1 == 0x01
```

Reading status drives D7–D5. Polling leaves the last write time for D4
and D0 at dot 100. At dot 110, D4 expires and D0 stays high. A palette
read would refresh D5–D0 instead. See the [register tests](PPUTests.lean) and the
[proof that default reads match the original model](PPURegisters.lean).

For a console run, set `bus.ppu.retention` on the loaded state before
stepping the first instruction. Keep it fixed through resets. Report
each override in dots and say whether it came from a measurement or
a sensitivity test.

[decay]: https://github.com/christopherpow/nes-test-roms/blob/95d8f621ae55cee0d09b91519a8989ae0e64753b/ppu_open_bus/readme.txt#L6-L30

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

## Select an MMC6 board

*StarTropics* and *Zoda’s Revenge* use HKROM, the board with the
[MMC6](https://www.nesdev.org/wiki/MMC6) chip. The CPU sees four copies of the
same 1 KiB at `$7000–$7FFF`. `$A001` opens its two halves one by one. Both
start closed.

| Half | Read | Write |
| --- | --- | --- |
| `$7000–$71FF` | bit 5 | bit 4 |
| `$7200–$73FF` | bit 7 | bit 6 |

A half takes writes only while you can read it. Set bit 5 of `$8000` first,
because the chip ignores `$A001` until then.

The interrupt counter mixes two MMC3 revisions. A count that stays at zero
interrupts again, like Sharp B/C. A write to `$C001` clears all eight bits,
like NEC B/C. Both come from [one tester’s measurement on one MMC6
board](https://forums.nesdev.org/viewtopic.php?p=311338#p311338).

For NES 2.0, use mapper 4, submapper 1 with 1 KiB of PRG RAM or NVRAM
and two-screen mirroring. Legacy iNES mapper 4 keeps its MMC3 default.
When the board is known, tag a copy in memory before loading it.

```lean
import Lemurs.NES.Console
open Lemurs.NES

def loadHKROM (legacy : ByteArray) : Except String Console.State := do
  Console.load (← Cartridge.legacyMMC6Image legacy)
```

The same tagged image works with `FrameReplay.withEngine`. The helper
leaves the original bytes untouched and drops any trailing iNES title
from the copy. Use the original file for identity checks.

Write `$20` to `$8000` and `$B0` to `$A001`. A write of `$5A` to `$7000`
now reads back as `$5A` at `$7400`. Clearing bit 5 of `$8000` resets
permissions, as the wiki and [Kevin Horton’s
notes](http://kevtris.org/mappers/mmc6/index.html) describe. An [unfinished
trace of the chip](https://github.com/benboldtumd/mmc6-decap) suggests that it
only blocks later writes to `$A001`. With both reads off, the CPU sees open bus. With one read
on, the disabled half drives zero. The [guards](CartridgeTests.lean) try every
permission mask at both ends of both halves. Run
`lake exe nes-frame-check` to compare the example across engines.

## Check an MMC2 bank switch

On [PxROM][mmc2] (mapper 9.0), read `$0FE8` with the lower pattern table
on bank 1 and its FE register set to bank 2. The PPU receives bank 1’s
byte. The next read uses bank 2. Presenting the address with `$2006` alone
leaves bank 1 selected.

| Pattern table | Select FD after reading | Select FE after reading | Bank registers |
| --- | --- | --- | --- |
| Lower | `$0FD8` | `$0FE8` | `$Bxxx` and `$Cxxx` |
| Upper | `$1FD8–$1FDF` | `$1FE8–$1FEF` | `$Dxxx` and `$Exxx` |

The [PPU tests](PPURenderTests.lean) check background and sprite pixels.
Even an empty 8×16 sprite slot can select FE when it fetches tile `$FF`.
Use `Cartridge.ppuFetch` for a read and `Cartridge.ppuRead` to inspect the
current mapping. The MMC3 counter still uses address edges from `observe`.

The [board tests](CartridgeTests.lean) cover the 8KiB switchable PRG window,
the fixed last 24KiB and the mirroring bit at `$Fxxx`. This profile starts
both latches on FD, all bank registers at zero and mirroring as declared
in the header. Reset preserves those registers. The cold values are a
deterministic choice. The loader accepts power-of-two PRG ROM sizes from
32KiB to 128KiB and CHR ROM sizes from 8KiB to 128KiB.

### Compare the same program in two emulators

```sh
set -o pipefail
lake build Lemurs.NES.Console Lemurs.NES.CartridgeTests Lemurs.NES.PPURenderTests
lake env lean --run Lemurs/NES/Tests/MMC2.lean |
  cargo run --quiet --locked -p lemurs-nes-tetanes --example mmc2
```

The [synthetic cartridge](Tests/MMC2.lean) waits for two vertical blanks,
records 22 bank samples in zero page and draws tiles FE, 00, FD and 00.
The [checker](crates/lemurs-tetanes/examples/mmc2.rs) verifies the image
digest and runs TetaNES 1.0.0 from power-on. Both NTSC machines use neutral
pads. At frame 4, all 61,440 color codes and 15 of 22 bank samples match.

| Sample | Lean | TetaNES |
| --- | --- | --- |
| Point to `$0FE8`, then read `$0000` | Bank 1 | Bank 2 |
| Read `$0FE8` after selecting FD | Bank 1 | Bank 2 |
| Read the next byte | Bank 2 | Bank 2 |

The first difference is the address-only control at RAM `$0005`.
TetaNES [reports the address change][address] to the [MMC2 latch][latch]
before the CPU requests data. Six trigger bytes also differ. The checker
lists all seven disagreements and fails on any change to their positions
or values, any further difference or a pixel mismatch. Lean follows
[NESdev’s read order][mmc2]. A physical cartridge trace remains unchecked.

[mmc2]: https://www.nesdev.org/wiki/MMC2#CHR_banking
[address]: https://github.com/lukexor/tetanes/blob/515b40f50af02a0399aac0efc02f86c80e7bf015/tetanes-core/src/ppu.rs#L1785-L1792
[latch]: https://github.com/lukexor/tetanes/blob/515b40f50af02a0399aac0efc02f86c80e7bf015/tetanes-core/src/mapper/m009_pxrom.rs#L67-L78

## Check sprite pixels at the screen edges

[Three synthetic NROM cartridges](SpriteEdges.lean) isolate two differences
between the Lean console and [TetaNES 1.0.0](crates/lemurs-tetanes/examples/sprite-edges.rs).
Each trial starts cold with neutral pads. The checker compares all 61,440
palette indices on frame 5 and reads the sprite zero hit flag. It checks each
emulator against its own expected output and rejects a change in either.

![Lean draws the last sprite pixel at X = 255. TetaNES misses it for sprites starting at 248 and 254, and repeats a bottom sprite at the top.](sprite-edges.svg)

Each square represents one pixel. The first two strips show line 48 with
only the last column of sprite zero opaque. The solid sprites start on
lines 64, 80, 96 and 112. The final two strips show the same columns on
the last and first lines. The colors distinguish palette codes.

| Trial | Hit in both | Different pixels | Where |
| --- | --- | ---: | --- |
| Sprite zero starts at X = 248 | No | 24px | X = 255 on lines 48–55, 80–87 and 96–103 |
| Move sprite zero left 1px | Yes | 16px | X = 255 on lines 80–87 and 96–103 |
| One sprite starts on line 239 | No | 8px | X = 64–71 on line 0 |

**Right edge.** [The PPU draws through X = 255][visible], but that column
cannot [trigger a sprite zero hit][collision]. Moving the last opaque pixel
from X = 255 to 254 sets the flag in both emulators. TetaNES indexes
[sprite coverage][coverage] by dot. Dot 256 reads [slot 0][wrap], which
sprites starting at X = 248 through 254 leave empty. A sprite starting
at X = 255 takes a different path. Its range starts at 256 and wraps to
slot 0, so both emulators draw that pixel.

**Top edge.** A sprite with Y = 238 starts on line 239. Its entry survives
in secondary sprite memory until the next frame. [Fiskbit’s circuit
analysis][fetch] explains why the pre-render fetch compares its Y with
the low byte of 261, which is 5. Lean suppresses the out-of-range pattern.
TetaNES [selects row zero][offset] and draws eight extra pixels. These
checks measure emulator output. We have no physical capture of these trials.

From the repository root, run the following commands. A matching diagram
produces no diff. The program sends each cartridge through a pipe.

```sh
set -o pipefail
lake build Lemurs.NES.PPURenderTests Lemurs.NES.SpriteEdges
cargo build --locked -p lemurs-nes-tetanes --example sprite-edges
lake env lean --run Lemurs/NES/SpriteEdges.lean "${CARGO_TARGET_DIR:-target}/debug/examples/sprite-edges" |
  diff -u Lemurs/NES/sprite-edges.svg -
```

[visible]: https://www.nesdev.org/wiki/PPU_signals
[collision]: https://www.nesdev.org/wiki/PPU_registers#Sprite_0_hit
[coverage]: https://github.com/lukexor/tetanes/blob/515b40f50af02a0399aac0efc02f86c80e7bf015/tetanes-core/src/ppu.rs#L1616-L1620
[wrap]: https://github.com/lukexor/tetanes/blob/515b40f50af02a0399aac0efc02f86c80e7bf015/tetanes-core/src/memory.rs#L1029-L1058
[fetch]: https://forums.nesdev.org/viewtopic.php?t=26291
[offset]: https://github.com/lukexor/tetanes/blob/515b40f50af02a0399aac0efc02f86c80e7bf015/tetanes-core/src/ppu.rs#L1578-L1618
