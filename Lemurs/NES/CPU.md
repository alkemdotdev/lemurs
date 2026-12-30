# NES 2A03 instruction model

**TL;DR** The executable Lean model steps the 151 documented 2A03 opcodes over flat memory and rejects unsupported opcodes.

`CPU.step` models architectural state at an instruction boundary. It uses byte-valued A, X, Y, status and stack pointer, and a 16-bit program counter; callers must supply values in those ranges. Memory is a total function of 16-bit addresses to bytes, not the NES bus. Reads and writes wrap addresses and values, but do not model mirroring, devices or side effects. The decimal flag is stored but ADC and SBC remain binary. Status bits 4 and 5 are stack/debug representation bits; PLP and RTI clear both and PHP and BRK set both in the pushed value. Other operations preserve them unless the instruction changes a physical flag.

The model has no cycles, dummy reads or writes, DMA, external interrupts, reset sequence or power-on state. BRK and RTI describe only the instruction-boundary stack and vector effects. It is not a complete NES and cannot validate timing or MMIO behavior. Unsupported opcodes return `none`. It does not reject out-of-range register inputs; the byte and address bounds above are preconditions, not proved invariants of arbitrary states.

## Compare every documented opcode

[CPUExamples.lean](CPUExamples.lean) defines the 166 cases. During the build,
Lean tries each of the 256 opcode bytes and checks that the examples cover
exactly the 151 bytes the decoder accepts. At test time it emits numeric CSV.

```sh
set -o pipefail
lake build cpu-examples
lake env leanchecker Lemurs.NES.CPU
lake env leanchecker Lemurs.NES.CPUExamples
lake exe cpu-examples | cargo run --quiet --locked -p lemurs-nes-cpucheck
```

All 166 cases matched. Each uses a fresh TetaNES 1.0.0 instance and a
[synthetic NROM cartridge](crates/cpucheck/src/nrom.rs).

| Input | Checked after one instruction |
| --- | --- |
| Opcode and operands at `$8000` | Program counter |
| A, X, Y, status and stack pointer | The same five registers |
| One byte of work RAM at `$0000–$07FF` | Value at that address |

The checker requires status bit U set and B clear on entry. It uses the
TetaNES addressing mode to reject data accesses outside work RAM.
The IRQ/BRK vector is zero. These examples check neither bus timing nor
every possible initial state.

## Inspect or revise the cases

Run `lake exe cpu-examples > examples.csv` to inspect the rows. The
[checker](crates/cpucheck/src/main.rs) uses Chumsky for the 17 decimal
fields and Ariadne to point to malformed input. It rejects duplicate
inputs and verifies the entire CSV against a [single digest](CPUExamples.sha256).
This catches even a missing case for an opcode that has other examples.

After an intentional change, review the generated rows before updating
the digest. Use `lake exe cpu-examples | shasum -a 256 | cut -d ' ' -f1`
to compute the new value. Rerun the comparison after updating it.

Theorems in the model establish only the stated bounds, memory update properties and branch register preservation. They do not prove agreement with hardware. For instruction behavior and the NES-specific CPU, see the [NESdev instruction reference](https://www.nesdev.org/wiki/Instruction_reference) and [CPU overview](https://www.nesdev.org/wiki/CPU); the independent emulator is [TetaNES](https://github.com/lukexor/tetanes).
