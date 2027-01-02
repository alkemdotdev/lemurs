# Kung Fu · The compiled C matches ten replays instruction by instruction

**TL;DR** The [generated C](../Lift.md) matched 1,395,466,587 instructions in ten scenarios with Lemurs supplying device reads, DMA timing and interrupts.

## What matched

On 1 January 2027 we ran the complete [3:30.287 and 3:30.653 inputs](../../splits.json)
through the first clear, rescue and trailing neutral rows. Both runs
started from the scalar machine's post-reset state. Each run includes two
neutral pictures followed by 14,256 input rows with port 2 neutral.

| Observation | 3:30.287 | 3:30.653 |
| --- | ---: | ---: |
| Retired instructions | 147,779,181 instructions | 147,811,509 instructions |
| Distinct instruction starts | 7,070 addresses | 7,083 addresses |
| Completed calls to the C block dispatcher | 62,208,269 calls | 62,116,547 calls |
| Non-maskable interrupt (NMI) entries | 14,253 entries | 14,253 entries |
| CPU reads | 403,747,578 reads | 403,758,455 reads |
| CPU writes | 13,325,304 writes | 13,304,023 writes |
| Reads from `$2000` through `$4017` | 6,180,818 reads | 6,237,949 reads |
| Writes to that range | 852,706 writes | 857,749 writes |
| Provisional reads | 5,512,043 reads | 5,491,210 reads |
| Of those, stalled by DMA | 808 reads | 870 reads |
| Of those, resumed at a different address | 37 reads | 56 reads |

The C replay rebuilt work RAM from its own writes. All 2,048 bytes
matched the scalar machine after every picture. The independent QuickNES
files matched both runs on rows 2 through 14,256. Both differed on
[row 1 during startup](../../README.md#replay-a-public-input).

## Repeat the check across all ten cases

We also ran the [full coverage group](../Coverage.md) with the same
generated C. It includes the two runs above, three other Game A clears,
the demo, pause and four menu choices. The replay checker compared
669,953,338 block executions, 135,450 interrupt entries, 3,849,811,178
reads and 114,511,666 writes. The RAM digests matched the tracer in
all ten cases, covering 135,500 pictures. Of 46,032,097 provisional reads,
5,359 stalled and 332 resumed at a different address.

Across the five recordings, all 71,275 QuickNES rows after the first
row matched. Row 1 differed in each. The check starts after power-on
reset and does not claim reset or screen equivalence.

## Why one read needs two addresses

When an indexed access crosses a page, the CPU can read a provisional
address before correcting the high byte. A DMA transfer can hold the CPU
on this read. On picture 824 of both runs, instruction 8,630,324 at
`$B775` requested `$B60C` and resumed at `$B70C`. The old single-address
callback could only report the first address. The
[runtime](../../crates/search/src/bin/lift/runtime.c) now supplies both
addresses to `read_held`. The checker compares both even when DMA stays idle.

For a negative control we made a private copy of the C driver use the
first address again whenever a stall occurred. The first failure was
access 4 of that same instruction. The driver expected `$B70C` and saw
`$B60C`. The unchanged driver passed both recordings.

## Repeat the comparison

From the repository root, set `ROM` to the [US cartridge](../../cartridge.json).
To test the [checked-in C](../Source/kungfu.c) directly, skip generation
and set `src=Lemurs/NES/Games/KungFu/Decomp/Source/kungfu.c`. For a fresh
translation use a new job name. The checker compiles and executes the
supplied C, so use only a source file you trust.

```sh
job=replay-c
cargo run --locked --quiet -p lemurs-nes-kungfu-search --bin lift -- "$ROM" "$job"
src=".local/kungfu/$job/lift/kungfu.c"
check=Lemurs/NES/Games/KungFu/Decomp/ReplayC/check.py
python3 "$check" "$ROM" "$src" --self-test
```

The short test boots with neutral input. It accepts an unchanged trace
and requires failures for a changed fetch, status byte, write value,
resume address and NMI vector. For the two full runs, set `PRIVATE` to
the directory holding [the pinned files](../Coverage.md#repeat-with-a-local-cartridge).

```sh
python3 "$check" "$ROM" "$src" "$PRIVATE/skim.pads" "$PRIVATE/lapis.pads" \
  --reference "$PRIVATE/skim.ram" --reference "$PRIVATE/lapis.ram"
python3 "$check" "$ROM" "$src" "$PRIVATE/onyx.pads" "$PRIVATE/sable.pads" "$PRIVATE/joeref.pads" \
  --reference "$PRIVATE/onyx.ram" --reference "$PRIVATE/sable.ram" --reference "$PRIVATE/joeref.ram"
python3 "$check" "$ROM" "$src" --controls
```

Each reference is optional. Use `--controls` in place of both pads and
references for the five [demo and menu tests](../Coverage.md).
The [driver](check.py) requires Python 3.10 or newer, the checkout's Rust
toolchain and a C11 compiler named `cc`. We used Rust 1.99.1 and Clang
23.1.7. The original ten-case run used C with SHA-256
`380eec63c662ea8617f029c83784ae57aed01e4b0d7e9ad8c458887fbce1af6f`.

We repeated both full runs with the [annotated C](../Source/kungfu.c),
SHA-256 `3d9f938434f38b0b90a4617239fd7ea56e230f0867aca4100699bd6c741864e7`.
The preprocessor produced identical text for both versions. The annotated
version matched the scalar machine for all 295,590,690 instructions and
28,516 RAM snapshots. The five deliberate errors still failed. QuickNES
again differed only on the first row of each recording.

## What the comparison covers

The [probe](Trace.rs) runs inside a temporary build of the
[scalar engine](../../../../crates/accelerator/src/lib.rs). It sends
one instruction at a time through a pipe. The [C driver](replay.c)
checks access order, direction, addresses and write values. It reads
its own RAM and cartridge bytes and compares them with the trace.
The scalar machine supplies every other read value.

The driver compares A, X, Y, SP, all eight bits of P and the next PC
after every instruction. Inside a block the next opcode fetch supplies
the PC. At a block exit the driver checks the returned PC directly.
The C driver handles NMI entry outside the translated blocks and checks
all seven accesses. The generated C runs the handler through its return.
Each interrupt landed between blocks. The checker fails on a mid-block
interrupt or an unmapped entry.

Counts include NMI entry accesses and exclude reset and transfers made
by DMA itself. No device blocks were skipped. The test leaves device
emulation, pixels, sound and unvisited paths outside its claim.
