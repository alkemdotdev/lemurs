# Kung Fu · Execute 2,544 US program blocks in C

**TL;DR** The compiled C matched the Lean NES CPU on two starting states for each of 2,544 mapped blocks, and 861 distinct blocks also matched states sampled from TetaNES.

## Generate and check the C

Set `ROM` to the [US cartridge](../cartridge.json). Run from the
repository root with Rust, Lean and a C11 compiler named `cc`.
Choose a new job name for each run. Keep the output directory private.
The [annotated C](Source/kungfu.c) is tracked separately. Use
[the source check](Source/README.md) to compare it with the generator.

```sh
lake build mos6502-oracle
job=lift-review
cargo run --quiet --locked -p lemurs-nes-kungfu-search --bin lift -- \
  "$ROM" "$job" --check
src=".local/kungfu/$job/lift/kungfu.c"
grep -n 'UpdateFloorScroll_A696' "$src"
grep -c 'Byte rhs =' "$src"
```

Omit `--check` to generate the C alone. Use `--map PATH` to check a local
revision of the [address map](Map.json). The [generator](../crates/search/src/bin/lift.rs)
rejects a different cartridge, gaps or overlaps in the map, partial
instructions and undocumented opcodes in code ranges. Data stays on the
original cartridge. See the [assembler check](Disassemble.md) for a
byte-by-byte rebuild and the [license](GhostDog.LICENSE) for adapted names.

## Follow a comparison across blocks

A basic block starts at a known entry and runs straight through to the
next control transfer or entry. Look for `UpdateFloorScroll_A696` in the
generated file to follow the [six-slot scan](README.md). Each `case`
starts one block. Follow the address returned in `m->pc` to the next one.

The [translator](../crates/search/src/bin/lift/emit.rs) turns 8,355
instructions into C expressions and bus operations. It recovers 482
unsigned tests from adjacent comparisons and branches. For example,
this **synthetic** comparison reads RAM address 3 once. The variable
`rhs` keeps that value for both the flags and the decision.

```c
Byte rhs = read8(m, 3);
compare(m, m->a, rhs);
if (m->a < rhs) return branch(m, 0x8004, 0x8000);
return leave(m, 0x8004, Fallthrough);
```

With A at 5 and RAM at 6, execution returns to `$8000`. The generated C
also reads each instruction from the bus. Reversing the comparison loses
the taken branch's extra read and changes the next PC. The cartridge-free
test catches that edit and checks one [offline vector](../../../../Hardware/MOS6502/Tests/README.md)
for each of the 151 documented NES opcodes.

```sh
cargo nextest run --locked -p lemurs-nes-kungfu-search --bin lift
```

## What matched on 1 January 2027

The [checker](../crates/search/src/bin/lift/check.rs) compiled the C
with Clang 23.1.7 and compared the following observations.

| Reference | Starts | Observations |
| --- | --- | --- |
| [Lean 2A03](../../../../Hardware/MOS6502/Oracle.lean) | 5,088 block executions | All 53,129 ordered bus accesses matched in address, value and direction. Each block ended with the same PC, SP, A, X, Y and all 8 bits of P. |
| [TetaNES 1.0.0](../../../crates/lemurs-tetanes/src/lib.rs) | First complete visits during 12,000,000 CPU instructions from cold start with neutral input | 861 distinct blocks matched PC, SP, A, X, Y, six physical flags, CPU cycle count and all 2,048 work RAM bytes. These included 10 blocks in the walking scan. |

For Lean, each block starts with just its own instructions in otherwise
zero memory. The first case uses SP at 255 and zeroes A, X, Y and P.
The second uses SP at 0 and sets A, X, Y, P and every zero-page byte to
255. These are flat-memory tests. The two cases need not take both
branches or correspond to reachable game states.

For TetaNES, each C block starts independently from the captured registers
and work RAM, with the original PRG available. The checker skipped 30
blocks whose C trace accessed device space or wrote to ROM. No sampled
block required an interrupt retry. At `$8391`, the raw status bytes
differed by bit 5. Like [cpucheck](../../../crates/cpucheck/src/programs.rs),
the TetaNES comparison uses mask `$CF`. Bits 4 and 5 encode stacked status.
The memory comparison still checks all bits of each stack write.

## Repeat a read while the CPU waits

On a page crossing the CPU may start a read before the high byte of the
address changes. A bus that can hold the CPU through its RDY pin must
supply `Cpu.read_held(bus, provisional, corrected)`. The callback handles
the initial read and any repeats. The CPU discards the result. A flat
bus can initialize this field to null for one read at the provisional
address.

The [synthetic controls](../crates/search/src/bin/lift/check.rs) repeat
the [Lean bus examples](../../../BusExamples.lean) with one extra cycle.
Indexing `$80FF` by 3 reads `$8002` first and `$8102` on the repeat.
A forward branch from `$80FC` by 5 reads `$8003` then `$8103` during
page correction. A backward branch from `$8103` by 7 reads `$81FE`
twice before fetching the next instruction at `$80FE`. The bus decides
when a stall occurs.

## Where execution stops

The [C runtime](../crates/search/src/bin/lift/runtime.c) requires an
immutable program and ordered read and write callbacks. Call
`kungfu_block` once per block. Calls and returns use the emulated stack.
Seven jumps read their destinations at run time. Dispatch at an unknown
entry returns `Unmapped` without touching the bus.

The static scan leaves one possible sequential edge from `$F87F` to
`$F881` outside the code map. The preceding load sets X to a nonzero
constant, so execution through that load takes the branch. The check
does not prove every possible indirect entry or return address.

The output is a register-level translation. It retains the CPU stack and
flags, and it does not recover the original source language or function
boundaries. Device timing, DMA, interrupt sampling and reset are outside
the runtime. A [separate C replay](ReplayC/README.md) checks the full
recordings with device behavior supplied by Lemurs. Neither test proves
equivalence for all inputs or identifies every unreachable instruction.
