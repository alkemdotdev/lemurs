# NMOS 6502 and NES 2A03 reference CPU

**TL;DR** The shared Lean CPU executes all 256 opcode bytes and passes each read and write to the supplied bus in order.

| Profile | Decimal flag | Example with A = 9, operand = 1, carry clear and D set |
| --- | --- | --- |
| `.nmos` | ADC and SBC apply decimal corrections | ADC gives `$10` |
| `.nes` | The CPU stores D but keeps arithmetic binary | ADC gives `$0A` |

## Run one instruction

```lean
import Lemurs.Hardware.MOS6502.Step
open Lemurs.Hardware.MOS6502

#guard
  let bus : Bus Unit := {
    read := fun s addr ↦ (if addr == 0 then 0x69 else 1, s)
    write := fun s _ _ ↦ s }
  let start : Machine Unit := ⟨⟨0, 9, 0, 0, 8, 0xfd⟩, (), false⟩
  (step .nmos bus start).cpu.a == 0x10 && (step .nes bus start).cpu.a == 0x0a
```

Use [typed registers and bus callbacks](Types.lean) to choose the machine.
[`step`](Step.lean) fetches once and selects a documented or undocumented
instruction. A read returns both the byte and the new device state.
The next access sees that state even if the CPU discards the byte.

## What to check at the boundary

| Case | Observation |
| --- | --- |
| Indexed loads and branches | An extra access can occur on a page crossing |
| Indirect JMP at a page end | The high byte comes from the beginning of the same page |
| Read-modify-write | Both the original and modified values reach the device |
| Stack overlaps JSR operands | A push can replace the high byte before the read |
| BRK, IRQ, NMI and reset | Stack traffic, status bits, vector reads and their order |
| JAM | A finite 11-read test trace, then a halted state until reset |

[Execute.lean](Execute.lean) implements the documented instructions and
the bus sequence for a reset or an accepted interrupt. The platform supplies
line sampling, memory mapping and device timing. See the [NES adapter](../../NES/Bus.md)
and the [functional test](Functional.md).

[Unofficial.lean](Unofficial.lean) follows a specific
[SingleStepTests revision](https://github.com/SingleStepTests/65x02/tree/2f6980a2d95757486c7bee24355c360e40e2a224).
The default CPU and flat bus use the suite’s `$EE` mask for ANE and LXA.
The [NTSC console](../../NES/Console.md) uses `$FF` for immediate LXA
and keeps `$EE` for ANE. These [unstable
instructions](https://www.nesdev.org/wiki/CPU_unofficial_opcodes) can vary
on hardware. A halted CPU stops emitting events after the recorded JAM prefix.
The model does not claim continuous electrical behavior while halted.

Treat this as an executable reference for those explicit choices. Do not
silently replace a read with a peek, omit a write or use a faster path
without checking the observations that the caller needs. The NES bus supplies DMA stalls and NMI hijacking.
The model omits arbitrary subcycle changes while reset is held.
Check [reset and interrupt entry](https://www.pagetable.com/?p=410) and
[NES addressing modes](https://www.nesdev.org/wiki/CPU_addressing_modes)
against independent traces when those assumptions change.
