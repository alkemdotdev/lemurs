# Fuzz the NES engines

**TL;DR** Play random cartridges on the scalar and event-driven engines at once and get a short program for the first picture that differs.

## Run it

```console
$ cargo run --release -p lemurs-nes-accelerator --example engine-fuzz -- \
    --seed 1 --cases 1200 --jobs 12 --reduce
1,200 cases and 57,600 pictures matched in 11.644s, 4,946 pictures/s.
```

A seed always builds the same cartridge. The first failing seed does not
depend on the number of threads. Each picture compares the clock, beam,
registers, RAM, both video planes and PCM. It also compares cartridge RAM
and a few bytes of every mapped program bank. A [reader](reader.rs) that copies
only the reported changes must end up with the same planes. A stuck CPU must
report the same error.

| Option | Use it to |
| --- | --- |
| `--mapper mmc3` | Stay on one board: `nrom`, `cnrom`, `mmc3` or `mmc6`. MMC6 plays only on request. |
| `--region pal` | Play on another console: `ntsc`, `pal` or `dendy`. |
| `--startup famicom` | Start and reset like a `famicom`, an `nes001` or a `clone`. |
| `--audio` | Compare PCM in every case. About half have it anyway. |
| `--frames 120` | Play longer cases. The default is 48 pictures. |
| `--lean 10` | Play every tenth seed on the Lean console too. |
| `--out DIR` | Save the cartridge and the report. |

A release build leaves out overflow checks and debug assertions. Turn them on
for part of a campaign, in a build directory of its own.

```sh
CARGO_PROFILE_RELEASE_OVERFLOW_CHECKS=true \
CARGO_PROFILE_RELEASE_DEBUG_ASSERTIONS=true \
    cargo run --release --target-dir target/checked -p lemurs-nes-accelerator \
    --example engine-fuzz -- --seed 1 --cases 1200 --jobs 12
```

## Read a failure

This report comes from a copy of the engine with a deliberate fault. Its
background ignored a new pattern table until the next scanline.

```text
Seed 10 differs on picture 2.
  color at x 223, kept row 101: scalar 2, event-driven 62
Repeat it with --seed 10 --cases 1 --frames 48 --reduce
Reduced from 302 instructions to 19. Picture 2 then differs.
  color at x 248, kept row 8: scalar 16, event-driven 0
```

The listing that follows includes the write that the faulty engine applied
too late. Bit 4 selects the other background table.

```text
  $E1EF  A9 9A     LDA #$9A
  $E1F1  8D 00 20  STA $2000
```

The reducer removes pictures, instructions and table bytes while the engines
still disagree. Where deleting an instruction hides the difference, NOPs of
the same length take its place. What remains is the code that matters. The
report also holds the vectors and the table bytes, so you can rebuild the
cartridge by hand.

## What the programs do

Each [fragment](case/gadgets/) aims at a rule that a fast engine could break.
A case keeps about half of them and often favors one. Some cases leave the
sound chip, the video registers or the ports alone, because that is when the
fast paths for an idle chip run.

| Rule | How a program reaches it |
| --- | --- |
| When an interrupt is noticed | Tight loops under NMI, frame, sample and MMC3 interrupts, with CLI, SEI, PLP and RTI between them |
| Which dot sees a write | Raster loops that drift through every dot, and writes within a few cycles of 12 places where the picture unit changes state |
| What a stalled read repeats | Sprite and sample DMA across reads of `$2007`, `$4015` and `$4016` |
| What stays on a floating bus | Reads of write-only and empty addresses, and code that runs from them |
| When a wait may be skipped | Loops that look idle but read a device, write RAM or change a flag |
| Which bank answers | Switches in the middle of a line, and a routine that switches the bank it runs from |
| When MMC3 counts | Splits driven by its interrupt, both tile sizes, and `$2006` and `$2007` accesses that move address pin 12 |

Code runs where the board cannot move it, on MMC3 in the last 8 KiB of program
memory. Every bank repeats two routines with its own constants. One starts on
the last byte of a bank and continues in the next window.

## Compare complete state

The release engines only show the end of a picture. In test builds the
[shadow test](../../src/bus/shadow.rs) steps a scalar twin beside the event-driven
engine. The CPU must agree after every calm window and every precise
instruction. At a sample of those boundaries the test compares every field of
every device. It also samples the picture unit where delayed video catches up
inside an instruction.

```sh
SHADOW_SEED=1000 SHADOW_CASES=300 \
    cargo test --release -p lemurs-nes-accelerator --lib shadow -- --nocapture
```

The [litmus tests](../../tests/litmus/) place single events on exact cycles.
Their first lines show how to play them on Lean too.

## Compare with Lean

Lean is the specification. `--lean` builds
[Reference.lean](../../../../Accelerator/Reference.lean) and plays the same
programs there. Three differences are known. Both Rust engines share them, so
comparing one with the other cannot reveal them. Each has an ignored litmus
test.

| Program | Lean | Both Rust engines |
| --- | --- | --- |
| Vertical blank begins while a sample fetch stalls the low vector read of an interrupt | Serves the NMI | Lose it in 17 of 54 cartridges |
| The first picture after a reset | Draws the 21 dots that pass during the reset | Keep the pixels of an older picture there |
| Another picture after a jam, without a reset | Reports the jam again | Continue behind the stuck opcode |

The fuzzer forgives those 21 dots and always resets after a jam. Random programs
meet the lost NMI now and then. This one does:

```sh
cargo run --release --locked -p lemurs-nes-accelerator --example engine-fuzz -- \
  --seed 901329 --cases 1 --frames 24 --lean 1
```

## Check the fuzzer

We put 138 faults into a copy of the event-driven engine, one at a time. Examples
are an NMI edge one cycle late, a sprite-zero hit at x 255, a wait that ignores
running length counters and a pattern switch that waits for the next line.
The fuzzer found 135 of them. It needed at most 100 cases of 48 pictures for
122 faults and 628 cases for the slowest.

It missed three:

- **A page-crossing branch forgets an accepted IRQ.** Only a branch whose dummy
  read hits `$4015` can lower the line in time. Random programs did not build
  one. AccuracyCoin has one in its interrupt flag latency test and fails.
- **A stalled branch repeats the wrong address.** No program can notice,
  because reading program memory has no side effect.
- **A wait forgets a pending `$4017` write.** The write lands before the engine
  recognizes a loop. An engine that opens a window sooner can break this rule,
  and the programs then reach it.

A matching campaign covers the programs that ran. It proves nothing about the
rest. Random programs rarely land two events on one exact cycle, which is what
the litmus tests are for.
