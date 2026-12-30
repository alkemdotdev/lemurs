# NES CPU bus cycles and interrupt handling

**TL;DR** Each memory access can change the next read, even when the CPU discards the first value.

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

[Bus.lean](Bus.lean) uses the CPU registers and flags from `CPU.State`.
Supply `Bus.Interface` to define memory, devices and asserted interrupt
signals. Each access wraps the address to 16 bits and the value to 8 bits,
updates the bus, then samples the lines. The bus owns all memory effects.
Use `Bus.flat` for a separate pure-memory example.

| Operation | Behavior checked |
| --- | --- |
| IRQ and NMI entry | Two reads of the program counter, three pushes, two vector reads |
| BRK | Padding byte, return address plus two and the software break bit |
| RTI | Six ordered reads including the discarded stack read |
| NOP, CLI and SEI | Prior-cycle sampling and the interrupt mask |
| LDA immediate or absolute, STA absolute | Operand fetches and data transfer |
| INC zero page | Read, write the old value, then write the new value |

An unsupported opcode returns false **after its fetch**. Stop there.
Retrying the instruction can repeat a device effect.

## What happens to a late interrupt?

The sampler latches a new NMI assertion and masks IRQ when the I flag is set.
NMI takes priority. BRK and interrupt entry sample the lines without polling
for a new interrupt. A pulse during BRK cycle 6 stays pending. In
[the regression case](BusExamples.lean), the handler runs its first NOP
at `$1234` before the CPU takes the NMI to `$5678`.

The model fixes the vector at entry. It omits interrupt hijacking,
branch polling, reset, DMA, most opcodes and subcycle signal timing.
See [CPU interrupt polling](https://www.nesdev.org/wiki/Interrupts#Polling),
[interrupt hijacking](https://www.nesdev.org/wiki/Visual6502wiki/6502_Interrupt_Hijacking)
and [addressing modes](https://www.nesdev.org/wiki/CPU_addressing_modes).

## Reproduce the checks

```sh
lake build Lemurs.NES.BusExamples
lake env leanchecker --fresh Lemurs.NES.Bus
lake env leanchecker --fresh Lemurs.NES.BusExamples
cargo test --locked -p lemurs-nes-cpucheck --test rti_bus
```
