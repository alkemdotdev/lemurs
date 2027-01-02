# Describe an NES cartridge board

**TL;DR** Write a board once in Lean, and the Lean console and both Rust engines run the same description.

[Look up a mapper number](Support.md) · [Board language](Syntax.lean) · [Meaning](State.lean) · [Examples](Nintendo.lean)

## Start with a small board

CNROM holds up to four banks of patterns. A write anywhere from `$8000` up
selects one of them. On most boards the ROM drives the bus at the same time,
so the latch sees only the bits that both agree on.

```lean
def cnrom (conflicts : Bool) : Board where
  name := "CNROM"
  source := "https://www.nesdev.org/wiki/CNROM"
  cpu := [workRam, prg 0x8000 15 0]
  ppu := [chr 0 13 (r 0)]
  names := wiredNames
  write := onRom [set 0 data]
  conflicts
```

- `cpu` and `ppu` list windows. `prg 0x8000 15 0` shows bank 0 of program ROM
  in 2^15 bytes from `$8000`. `chr 0 13 (r 0)` shows 2^13 bytes of patterns,
  from the bank in register 0.
- `write` runs when the CPU writes. `set 0 data` stores the byte.
- `names` arranges the four name tables. `wiredNames` follows the header.

An entry ties the board to its numbers in the image header.

```lean
{ mapper := 3, submappers := [0, 2], board := cnrom true }
```

## Choose the right field

| The board | Use |
| --- | --- |
| Switches banks on a write | `write`, and registers in the windows |
| Answers a read with a register | `read`, with actions that follow the read |
| Counts CPU cycles | `tick`, and `irq` for the interrupt pin |
| Counts scanlines like an MMC3 | `parts := [.a12Counter]` |
| Watches what the PPU reads, writes or addresses | `fetched`, `stored` or `presented` |
| Watches the CPU’s address on every cycle | `addressed` |
| Puts its own bytes on the PPU bus | `supply` |
| Starts or resets in a known state | `power` and `reset` |
| Carries a sound chip, a serial memory or a microcontroller | `send` to a part, `ask` it |
| Needs another ROM from the image | `extraRom`, with `speechRom` or `needsExtraRom` |
| Has a socket for a keyboard | `typed` |
| Watches writes to the console’s own registers | `writesFrom` below `$4020` |

Registers hold 32 bits. Arithmetic wraps. A comparison gives 0 or 1. Windows
depend only on registers and header wires, so the engines rebuild a map only
when such a register changes. `Boards.lean` rejects any other window.

## Decide what a reset does

No cartridge pin carries the reset button. An MMC1 or a plain latch keeps its
banks, so a game puts a start address in every bank that can be there.

The clock line M2 stops while the button is held. Most cartridges with many games
turn that into a reset with [three cheap parts][m2], and the same circuit gives
the latch its first value. Use `reset := clear [0]` when the page says so. When
the page is silent, look at the program. If its other banks hold no start address,
the circuit has to be there. Write “inferred” next to it.

[m2]: https://www.nesdev.org/wiki/Implementing_Mappers_In_Hardware

## Add a board

1. Read its page on the [NESdev wiki](https://www.nesdev.org/wiki/Mapper).
   Put the link in `source`. Never choose behavior by game name or digest.
   If the page names no registers, see [how we filled such gaps](Evidence.md).
2. Write the description in the file of its family, and its entry in the list.
3. Add `#guard` lines in the family’s test file. [Probe.lean](Probe.lean)
   plugs in a tagged image and tells you which bank answers at an address.
   Take the expected values from the page.
4. Run the checks.

```sh
lake build Lemurs.NES.Boards.KonamiTests
cargo test --release --locked -p lemurs-nes-accelerator
cargo run --release -p lemurs-nes-accelerator --example board-fuzz -- \
  --mapper 24 --seeds 50 --lean 5
```

5. Regenerate the sources for the browser build and the support table.

```sh
lake exe nes-codegen Lemurs/NES/crates/accelerator/wasm
lake env lean --run Lemurs/NES/Boards/SupportTable.lean > Lemurs/NES/Boards/Support.md
```

## How the checks fit together

| Check | What it compares | What it can miss |
| --- | --- | --- |
| [Family tests](.) | One description with its documentation | Anything the page leaves out |
| [Random accesses](../crates/accelerator/src/board/vectors.rs) | Lean and Rust after every access, on four sets of chips | A mistake in the description itself |
| [Board fuzzer](../crates/accelerator/examples/board-fuzz/) | Whole pictures on Lean and both Rust engines | The same |
| [Twin test](../crates/accelerator/src/bus/shadow.rs) | The complete state of both Rust engines, on every board and on [boards that nobody built](../Accelerator/Synthetic.lean) | What both engines get wrong alike |
| [Board probe](../../../infra/nes_probe.py) | Banks, mirroring, RAM, registers and interrupts with other emulators, without an image | A mistake that all of them share |
| [Compatibility sweep](../crates/compat/) | Our pictures with other emulators on your own images | Behavior that no image uses |

[`nes-codegen`](../Accelerator/Boards.lean) prints each description as a few
Rust functions. The random accesses and the fuzzer show that the printed code
does what Lean says. Only the documentation, test programs and other
emulators can show that the description fits the hardware.
