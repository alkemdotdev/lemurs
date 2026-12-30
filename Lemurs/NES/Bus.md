# NES CPU bus cycles and interrupt handling

**TL;DR** The NES bus runs all 256 opcode bytes through the shared 2A03 core and preserves each device read and write in order.

## What changes on a return from interrupt?

The synthetic test fetches the return instruction (RTI) from `$4015`.
The next address is the controller port. Reading it with the strobe low
advances the controller. Start with stack pointer `$FD`.

| Cycle | Lean read | Effect |
| ---: | --- | --- |
| 1 | `$4015` | Fetch opcode `$40` |
| 2 | `$4016` | Discard the byte, advance the controller |
| 3 | `$01FD` | Discard the byte at the current stack address |
| 4 | `$01FE` | Restore status |
| 5 | `$01FF` | Restore the low address byte |
| 6 | `$0100` | Restore the high byte after the stack wraps |

[The pinned TetaNES 1.0.0 probe](crates/cpucheck/tests/rti_bus.rs)
observes the controller index advance twice during those 6 cycles.
A single direct read advances it once. A direct read with strobe held high
leaves it unchanged. The test records this discrepancy so a core upgrade
forces us to revisit it. A physical console comparison remains open.

## How to step the model

Supply [`Bus.Interface`](Bus.lean) with a read function, a write function
and a function that reports `(NMI, IRQ)` after each access. True means
asserted. Initialize `Bus.Machine` with your `CPU.State` and device state.
Use `Bus.flat` when you want memory without devices or interrupts.

In this synthetic example the opcode itself comes from a device.
Fetching the opcode increments the device byte once. LDA then loads 42 into A.

```lean
import Lemurs.NES.BusExamples
open Lemurs.NES Lemurs.NES.BusExamples

#guard
  let machine := initial 0x4016 0xfd 0 [(0x4016, 0xa9), (0x4017, 42)]
  let (completed, next) := (Bus.step device).run machine
  completed && next.cpu.a == 42 && getCell next.bus 0x4016 == 0xaa
```

Each call services an accepted interrupt or executes one opcode through
[`MOS6502.step .nes`](../Hardware/MOS6502/Step.lean). The adapter takes
the low 16 bits of PC and the low 8 bits of each other register and
device response. It leaves `cpu.mem` untouched. Use `next.bus` to inspect
memory, even with `Bus.flat`. The core stores D but keeps arithmetic
binary. PLP and RTI clear B and set the unused bit in P. The
[flat compatibility adapter](CPU.md) clears both bits on a pull.

The [examples](BusExamples.lean) exercise every opcode byte. For example,
`SLO $4016,X` with X equal to zero reads the same device twice. The test
device returns `$3F` and then `$40`. The CPU writes back `$40`, writes
`$80` and ORs `$80` into A. Looking up the operand before the read would
give the wrong result.

All 12 JAM bytes return `false` and set `next.jammed`. The core models
11 reads including the fetch, then stops. Further steps return `false`
without touching the bus, even with an interrupt pending. To resume, run
`(Bus.reset device).run next`. Reset discards old requests, retains
the previous NMI line level and makes seven reads, including three stack
reads and the vector at `$FFFC` and `$FFFD`.

## When does an interrupt take effect?

The adapter samples the lines after each access. A new assertion
latches NMI. IRQ needs an asserted level and a clear interrupt mask (I)
at the poll. NMI wins if both qualify. The table uses cycle 1 for the
opcode fetch and identifies the sample available to each poll.

| Instruction | Sample used for the next boundary |
| --- | --- |
| Most instructions | Penultimate cycle |
| CLI, SEI and PLP | Penultimate cycle with the old I flag |
| RTI | Cycle 5 with the restored I flag |
| Branch | Cycle 1, plus cycle 3 if it crosses a page |
| BRK, IRQ, NMI and reset entry | No poll during entry |

A pulse during BRK cycle 6 stays pending. In the regression case,
the handler executes its first NOP at `$1234` before the CPU takes
the NMI to `$5678`. The model fixes the vector at entry. It omits
interrupt hijacking, subcycle timing, DMA, power-up values and cycles
spent holding reset or JAM. See [NESdev's polling summary](https://www.nesdev.org/wiki/CPU_interrupts#Polling),
[Visual6502 timing states](https://www.nesdev.org/wiki/Visual6502wiki/6502_Timing_States)
and [interrupt hijacking](https://www.nesdev.org/wiki/Visual6502wiki/6502_Interrupt_Hijacking).

The Lean theorems cover NMI priority, edge detection and IRQ masking
in `selected` and `sample`. The examples check finite executions.
Hardware agreement remains open.

## Reproduce the checks

```sh
lake build Lemurs.NES.BusExamples
lake env leanchecker --fresh Lemurs.NES.Bus
lake env leanchecker --fresh Lemurs.NES.BusExamples
cargo test --locked -p lemurs-nes-cpucheck --test rti_bus
```
