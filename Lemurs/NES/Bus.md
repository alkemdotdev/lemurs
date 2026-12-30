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

When DMA stalls a read, the device clocks each stall cycle. Its optional
`dma` callback returns `some DmaSample` only for the resumed access.
Record the first and last stalled NMI levels in `firstNmi` and `nmi`.
Set `nmiEdge` if NMI became asserted during the stall. Set `irq` if
any stalled cycle had IRQ asserted. Report the completing cycle separately
in `signals`.

A stall extends an active poll. An IRQ pulse can count during a stalled
final NOP read. The same pulse during a stalled NOP fetch expires before
the poll. NMI edges stay latched in either case.

A branch or indexed instruction can read a temporary address while it
corrects the page. `readHeld` receives the initial address and the address
to use if RDY holds the CPU. On a stall, use the second address for every
repeat, including completion.

| Instruction | Initial read | Repeated read |
| --- | --- | --- |
| Taken branch at `$80FC`, offset +5 | `$8003` | `$8103` |
| Taken branch at `$8103`, offset −7 | `$81FE` | `$81FE` |
| LDA `$80FF,X`, X = 3 | `$8002` | `$8102` |
| LDA `($FF),Y`, pointer = `$80FF`, Y = 3 | `$8002` | `$8102` |
| SHX `$80FF,Y`, X = Y = 3 | `$8002` | `$0102` |

The [console](Console.lean) implements this callback. Adapters that never
stall can omit it. These examples follow the
[perfect6502 NMOS netlist](https://github.com/mist64/perfect6502/tree/09fc542877a84318291aa42dab143a3e2c3db974).
We held RDY low on the branch's fourth cycle or the indexed instruction's
temporary read. SHX combines X with the incremented high byte, giving
`$03 & $81 = $01`. That sets the page to `$01` either way. The write
data changes from `$01` to `$03` if the temporary read stalls. AHX,
SHY and TAS show the same loss of the high-byte mask in the data.
A physical NES comparison remains open.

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
[`MOS6502.stepWithNmi .nes`](../Hardware/MOS6502/Step.lean). The adapter takes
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
| BRK, IRQ, NMI and reset entry | A stalled high vector read can accept NMI |

## Which vector does the CPU read?

BRK pushes PC + 2 with B set in the saved status. IRQ pushes the
interrupted PC with B clear. Either sequence checks the NMI latch
after pushing the low PC byte on cycle 4. NMI can change both vector
reads while leaving those stack bytes alone. The table assumes that no
read stalls.

| NMI at entry | Vector reads | Next action |
| --- | --- | --- |
| Latched by cycle 4 | `$FFFA`, `$FFFB` | Run the NMI handler |
| Pulse confined to cycles 5 and 6 | `$FFFE`, `$FFFF` | Run the original handler |
| First asserted on cycle 5, 6 or 7 and still asserted on cycle 7 | `$FFFE`, `$FFFF` | Run one handler instruction before NMI |

If RDY stalls the high vector read on cycle 7, a new NMI during the stall
can interrupt the handler before its first instruction executes. An NMI
first sampled on the completing cycle waits until after that instruction.
The first stalled level matters when cycle 6 rearmed the detector while
the line was already asserted.

A previously serviced NMI needs a release before it can trigger again.
The [examples](BusExamples.lean) check the pushed bytes, vector pairs,
a held line across RTI and BRK, and a late NMI. In the late case, the
handler executes a NOP at `$1234` before taking the NMI to `$5678`.

See [NESdev’s CPU interrupt timing](https://www.nesdev.org/wiki/CPU_interrupts),
Visual6502’s [interrupt hijacking](https://www.nesdev.org/wiki/Visual6502wiki/6502_Interrupt_Hijacking)
and [recognition stages](https://www.nesdev.org/wiki/Visual6502wiki/6502_Interrupt_Recognition_Stages_and_Tolerances),
and [Shay Green’s CPU interrupt tests](https://github.com/christopherpow/nes-test-roms/tree/master/cpu_interrupts_v2).
The bus accepts one sample per CPU cycle. It omits subcycle transitions,
power-up values and cycles spent holding reset or JAM.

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
