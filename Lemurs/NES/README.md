# NES memory map, NROM and standard controllers

**TL;DR** The [Lean model](Hardware.lean) maps CPU addresses to devices and reads the two standard controllers one bit at a time.

## Follow a memory access

| CPU address | What the model selects |
| --- | --- |
| `$0000–$1FFF` | 2 KiB of RAM, repeated four times |
| `$2000–$3FFF` | Eight PPU registers, mirrored every 8 bytes |
| `$4000–$4017` | I/O, including the two controller ports |
| `$4018–$401F` | Normally disabled test space |
| `$4020–$FFFF` | Cartridge space |

For example, a read at `$C123` selects program offset `$0123` on NROM-128
and `$4123` on NROM-256. The first board mirrors 16 KiB of program data.
The second maps 32 KiB directly. The caller supplies the bytes and any
behavior outside the program window.

## Read a controller

Use `Button` names to build an input or inspect a recorded byte. The
platform defines the eight bits. A game category can restrict which
buttons a player may press together.

```lean
import Lemurs.NES.Hardware
open NES

def jumpRight := Buttons.ofList [.right, .a]
#guard jumpRight.pressed .a && !jumpRight.pressed .start
#guard UInt8.ofFin jumpRight == 0x81

def recorded : Buttons := (0x08 : UInt8).toFin
#guard recorded.pressed .start
```

1. Write 1 to the low bit of `$4016`. Both ports report live A.
2. Write 0 to latch both button sets. Each port now advances independently.
3. Read the low bit eight times. A held button returns 1.

| Read | 1 | 2 | 3 | 4 | 5 | 6 | 7 | 8 | Later |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| Button | A | B | Select | Start | Up | Down | Left | Right | — |
| Right + A | 1 | 0 | 0 | 0 | 0 | 0 | 0 | 1 | 1 |

Run `lake build` and `lake env leanchecker --fresh Lemurs.NES.Hardware`.
The examples check every button on all 256 input masks without a game
image. The proofs cover address aliases, live A, the latched bit at each
button's read index and the value read after eight bits.

This module selects devices. It leaves reads and writes with side effects,
data bus conflicts, controller timing, DMA, power-on state and peripheral
behavior to later models. See the [NES plan](Plan.md) for the checks needed
before a game can rely on the complete machine.

The mapping follows NESdev’s [CPU memory map](https://www.nesdev.org/wiki/CPU_memory_map),
[NROM description](https://www.nesdev.org/wiki/NROM),
[standard controller](https://www.nesdev.org/wiki/Standard_controller) and
[controller reading notes](https://www.nesdev.org/wiki/Controller_reading).
