# NES 2A03 instruction model

**TL;DR** The executable Lean model steps the 151 documented 2A03 opcodes over flat memory and rejects unsupported opcodes.

`CPU.step` models architectural state at an instruction boundary. It uses byte-valued A, X, Y, status and stack pointer, and a 16-bit program counter; callers must supply values in those ranges. Memory is a total function of 16-bit addresses to bytes, not the NES bus. Reads and writes wrap addresses and values, but do not model mirroring, devices or side effects. The decimal flag is stored but ADC and SBC remain binary. Status bits 4 and 5 are stack/debug representation bits; PLP and RTI clear both and PHP and BRK set both in the pushed value. Other operations preserve them unless the instruction changes a physical flag.

The model has no cycles, dummy reads or writes, DMA, external interrupts, reset sequence or power-on state. BRK and RTI describe only the instruction-boundary stack and vector effects. It is not a complete NES and cannot validate timing or MMIO behavior. Unsupported opcodes return `none`. It does not reject out-of-range register inputs; the byte and address bounds above are preconditions, not proved invariants of arbitrary states.

The synthetic [examples](CPUExamples.lean) cover every documented opcode, including wrapping, branches, stack operations and binary arithmetic. Their [expected output](CPUExamples.tsv) contains 166 cases. Each row was compared with one instruction in `tetanes-core` 1.0.0 using a generated NROM, canonical work RAM, and a fresh emulator; all seven reported fields agreed. That finite comparison does not establish correctness for every state or bus access. The executable examples also include checked fixed-result cases for arithmetic, taken and untaken branches, and unsupported opcodes. The checker rejects malformed or duplicate rows, missing pinned inputs, unsupported opcodes, and status inputs without U set and B clear. It restricts observed and effective memory addresses to canonical work RAM ($0000–$07FF); its generated NROM starts at $8000 with a zero IRQ/BRK vector. Reproduce both checks with:

```sh
lake build cpu-examples
lake env leanchecker Lemurs.NES.CPU
lake env leanchecker Lemurs.NES.CPUExamples
lake exe cpu-examples | diff -u Lemurs/NES/CPUExamples.tsv -
set -o pipefail
lake exe cpu-examples | cargo run --quiet --locked -p lemurs-cpucheck
```

The checker pins its cases in `crates/cpucheck/required-inputs.tsv`; update that manifest when changing the case set. It does not compare bus operations or timing.

Theorems in the model establish only the stated bounds, memory update properties and branch register preservation. They do not prove agreement with hardware. For instruction behavior and the NES-specific CPU, see the [NESdev instruction reference](https://www.nesdev.org/wiki/Instruction_reference) and [CPU overview](https://www.nesdev.org/wiki/CPU); the independent emulator is [TetaNES](https://github.com/lukexor/tetanes).
