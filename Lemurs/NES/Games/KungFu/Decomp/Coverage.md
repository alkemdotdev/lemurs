# Kung Fu · Ten replays reached 7,329 US instructions

**TL;DR** Five Game A recordings and five controls reached 7,329 of the 8,355 instruction starts in the [US map](Map.json), leaving 1,026 unobserved.

The five recordings reached 7,133 distinct instructions. The controls
added 196, including paths for the title demo, pause and the other three
menu choices. Each row below counts an address once, even when a loop
visited it thousands of times. The sets overlap across rows.

| Input | Distinct instructions | Instruction bytes | PRG data addresses |
| --- | ---: | ---: | ---: |
| Skim · 3:30.287 | 7,070 instructions | 14,736 bytes | 5,375 addresses |
| Lapis | 7,083 instructions | 14,764 bytes | 5,402 addresses |
| Onyx | 7,074 instructions | 14,743 bytes | 5,468 addresses |
| Sable | 7,067 instructions | 14,728 bytes | 5,492 addresses |
| Joeref | 7,050 instructions | 14,698 bytes | 5,400 addresses |
| Five recordings together | 7,133 instructions | 14,865 bytes | 5,736 addresses |
| Demo | 3,547 instructions | 7,322 bytes | 2,820 addresses |
| One player A · pause, resume and lose | 3,978 instructions | 8,251 bytes | 3,269 addresses |
| One player B · lose | 3,964 instructions | 8,221 bytes | 3,204 addresses |
| Two players A · lose | 3,980 instructions | 8,250 bytes | 3,216 addresses |
| Two players B · lose | 3,978 instructions | 8,248 bytes | 3,206 addresses |
| All ten together | 7,329 instructions | 15,284 bytes | 6,247 addresses |

The [rebuild](Disassemble.md) checks the encoding of all 8,355 mapped
instructions. This experiment checks which ones actually ran. Neither
test tells us what every routine does or whether every path can run.

## A single B press reaches Mr. X’s missing block

The [ten-case index](Visits.json) records zero visits to the handler
at `$D475`. We kept those counts fixed while testing nine other inputs.
On the 3:30.287 recording, add B to Left on frame 12,899. Leave every
other row alone.

The kick overlaps Mr. X on frame 12,905 but ends before the next damage
check. On frame 12,912 a random value of 43 passes the guard threshold
of 78. Mr. X enters action 6. On frame 12,913 the indirect jump at
`$D325` reaches `$D475`. It takes that branch 13 times during this block
and 28 times in the full 14,256-row test. The unchanged recording takes
it zero times.

The [C replay](ReplayC/README.md) also matched all 147,824,333
instructions on that edited input. Its RAM digest matched the coverage
tracer after 14,256 movie rows. This extra trial is outside the original
ten-case total.

We also tested the [six film variants](../film/experiments.ts) and the
recordings with IDs `Ghost` and `Jade`. These nine follow-ups added
239 distinct instruction starts to the original ten cases. Across the
two samples, we observed 7,568 of 8,355 starts and 64 of 66 proposed
indirect jump pairs. The two missing pairs are `$ADE7 → $AC29` and
`$ADE7 → $D23F`. An unobserved pair may still be possible.

To reproduce the follow-up, use the same Node version as the site and
the three indicated [pinned input streams](../splits.json). The unchanged
recording runs again as a control. The six alternate inputs extend through
the same 14,256 rows even when a public comparison clip ends earlier.

```sh
study=Lemurs/NES/Games/KungFu/Decomp
python3 "$study/check_coverage.py" "$ROM" \
  "$PRIVATE/skim.pads" "$PRIVATE/ghost.pads" "$PRIVATE/jade.pads" \
  --variations --graph .local/kungfu-followup.json
python3 -B "$study/check_map.py" "$ROM" --graph .local/kungfu-followup.json
```

For the union, compare the `pcs` arrays from both files as sets. The
follow-up file includes the unchanged control, which is already in the
original set. Its 7,505 starts overlap 7,266 of the original 7,329.

## Repeat with a local cartridge

Use Python 3 and the checkout's Rust toolchain. Set `ROM` to the
[US image](../cartridge.json). Run the controls without a recording.

```sh
study=Lemurs/NES/Games/KungFu/Decomp
python3 "$study/check_coverage.py" "$ROM" --controls
```

For all ten cases, set `PRIVATE` to a directory containing the five raw
controller files. Each file has 14,256 one-byte rows including neutral
padding, with A in bit 0 and Right in bit 7. The
[checker](check_coverage.py) identifies each file by its digest in
[splits.json](../splits.json). File names below are examples.

```sh
python3 "$study/check_coverage.py" "$ROM" \
  "$PRIVATE/skim.pads" "$PRIVATE/lapis.pads" "$PRIVATE/onyx.pads" \
  "$PRIVATE/sable.pads" "$PRIVATE/joeref.pads" --controls
```

For an independent comparison, add `--reference "$PRIVATE/skim.ram"`
and repeat the option for each available recording. Use the pinned
QuickNES files with 2,048 bytes of internal RAM after each input row.
The checker reports row 1 separately and fails at the first mismatch
from row 2 onward.

To inspect a single run, pass just that controller file and omit
`--controls`. Add `--graph .local/kungfu-edges.json` for a new private
file of addresses and counts. Each edge gives the instruction's CPU
address, the next program counter and the number of visits. Interrupt
entries have their own list. Addresses use decimal integers.
Keep the graph, inputs and RAM files local.

## Check the observations

On 1 January 2027 we ran the [scalar tracer](Coverage.rs) with Rust
1.99.1 and the [checked-in Lean kernels](../../../crates/accelerator/wasm).
The checker compiles the [accelerator](../../../crates/accelerator/src/lib.rs)
and the extra entry point together in a temporary build. It leaves the
accelerator sources unchanged. Each case boots afresh with two neutral
pictures before row 1. Counts include those pictures. Port 2 stays
neutral even when the game switches players.

- The demo receives 8,200 neutral rows. Its demo flag at `$0537` changes
  to 15 on row 613 and back to 0 on row 1,939.
- Each other control lasts 14,000 rows. Press Select 0, 1, 2 or 3 times
  starting on row 20, with 21 rows between presses. Press Start in the
  next slot. Each press lasts one row. Only one-player A adds Start on
  rows 801 and 931. Its pause flag at `$0366` switches on and off.
- In both two-player cases, `$0055` switches to player 2 after the
  first loss. Player 2 runs out of lives on row 5,329 in A and row 4,823
  in B.

The tracer checked the CPU registers, cycle count, video position and
all 2,048 bytes of RAM against ordinary event-driven execution
after every picture. All 135,500 pictures matched. Separately, each recording agreed
with its independent QuickNES RAM file on rows 2 through 14,256.
All five differed on row 1 during [startup](../README.md#replay-a-public-input).
These checks leave pixels, audio and timing within a picture unchecked.

The ten cases retired 1,395,466,587 instructions and took 135,450
interrupts. There were 8,443 distinct instruction edges, including
sequential steps and returns. Direct calls reached 146 distinct targets.
Indirect jumps reached 63 distinct targets at seven jump sites.

For a concrete check, inspect the [branch at `$F87F`](Disassemble.md#read-the-limits-of-the-check).
Its next sequential address falls outside the code map. On all 963
observed visits, execution entered from `$F87D` and branched to `$F85A`.
That leaves open what could happen with a different entry path.

Instruction bytes include operands, using the disassembler's
[opcode widths](../crates/search/src/bin/disassemble/opcode.rs).
PRG data counts cover effective CPU reads from program ROM, including
indirect jump pointers. They exclude instruction fetches, dummy reads,
interrupt vectors, DMA and graphics memory. No observed program data
address overlapped an executed instruction. A missing address can still
matter on a different input.
