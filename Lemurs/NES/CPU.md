# NES 2A03 instruction and bus models

**TL;DR** The NES bus and the original 166-case checker now use the same [6502 executor](../Hardware/MOS6502/README.md).

| Entry point | Use it for | Memory and timing |
| --- | --- | --- |
| [`Bus.step`](Bus.lean) | NES execution, interrupts, all 256 opcode bytes | Device reads and writes in cycle order |
| [`CPU.step`](CPU.lean) | Reproducing the original 151 documented opcode tests | Flat memory, no external interrupts or halt state |

Both narrow registers to 8 bits and PC to 16 bits. The shared core keeps
decimal arithmetic off for the NES. The compatibility view retains the old
snapshot convention of clearing status bits 4 and 5 after PLP and RTI.
The bus and shared CPU synthesize bit 5 as set and clear bit 4 on a pull.
Neither bit represents a physical status latch.

## Why order matters

A synthetic JSR at `$01FD` has operand bytes `$34` and `$12`. Set the stack
pointer to `$FF`. Pushing the return address writes `$01` to `$01FF`
before the CPU fetches the high target byte. The correct jump in this
model is `$0134`. Reading both operands first gave `$1234`.

## Reproduce the original comparison

```sh
lake build cpu-examples
lake env leanchecker Lemurs.NES.CPU
lake env leanchecker Lemurs.NES.CPUExamples
set -o pipefail
lake exe cpu-examples | cargo run --quiet --locked -p lemurs-nes-cpucheck
```

Each [synthetic case](CPUExamples.lean) starts a fresh TetaNES 1.0.0 instance.
The checker compares PC, A, X, Y, status, stack pointer and one memory byte.
Lean checks which of the 256 opcode bytes the documented decoder accepts.
It generates the numeric CSV directly from those cases. The Rust checker
rejects duplicate inputs and checks the [digest](CPUExamples.sha256)
of the complete reviewed stream. Inspect `lake exe cpu-examples` before
updating that digest for any intentional change.
The separate [bus examples](BusExamples.lean) check observable device effects,
branch polling, reset and the [RTI discrepancy](Bus.md).

The helper theorems in `CPU.lean` cover the stated bounds and updates.
They do not prove that every instruction matches a physical 2A03.
