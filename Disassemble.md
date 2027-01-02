# Kung Fu · Rebuild the US cartridge from 8,355 instructions and local data

**TL;DR** The assembler reproduced all 40,976 bytes of the US image using 8,355 instructions, 361 symbolic pointers, 24 padding bytes and 22,793 bytes of unchanged local data.

## Check the rebuild

Run these commands from the repository root with Rust, ca65 and ld65 on
your path. The first command tests all 151 documented opcodes on synthetic
inputs. For the rebuild, set `ROM` to your local [US image](../cartridge.json)
and choose a new directory under `.local/`.

```sh
cargo nextest run --locked -p lemurs-nes-kungfu-search --bin disassemble --run-ignored all
out=.local/kungfu/rebuild
cargo run --quiet --locked -p lemurs-nes-kungfu-search --bin disassemble -- \
  "$ROM" Lemurs/NES/Games/KungFu/Decomp/Map.json "$out"
cmp "$ROM" "$out/kungfu.nes"
```

Keep the build directory private. The [annotated assembly](Source/kungfu.s)
is checked in separately. Open `kungfu.s` to inspect the labels
and instructions. For example, search for `$A696` to find the
[walking decision](README.md#check-the-actual-cartridge-instructions).
The assembler reads the unchanged spans from `assets.bin`. The linker uses
`layout.cfg` to put the program at CPU address `$8000`. The
[generator](../crates/search/src/bin/disassemble.rs) compares the result
byte for byte and writes tool versions, counts and SHA-256 digests to
`report.json`.

## Account for every byte

On 1 January 2027, ca65 and ld65 V2.18 produced this result with the
[US map](Map.json). Each range begins at `start` and stops before `end`.

| Part | Bytes | How the assembler produces it |
| --- | ---: | --- |
| Instructions | 17,437 bytes | Decode the opcode and operand. Preserve the original address width. |
| Pointer pairs | 488 bytes | Emit 244 little-endian words from labels. |
| Split pointers | 234 bytes | Emit the low bytes of 117 addresses, then their high bytes within each table. |
| Padding | 24 bytes | Check that each span has one repeated value and fill it. |
| Other program data | 6,437 bytes | Include the original spans. |
| Audio data | 8,148 bytes | Include the original spans unchanged. |
| **Program total** | **32,768 bytes** | |
| Header and graphics | 8,208 bytes | Include the original 16-byte header and 8,192 graphics bytes. |

The two controls edit the generated source separately and rebuild it.
Changing an immediate changed only the byte at `$825B`. Moving a pointer
changed only the byte at `$8000`. The tool rejects a control if any other
byte changes or the edited image still matches the original.

## Read the limits of the check

All 1,752 direct branches, jumps and calls target decoded instructions.
Seven jumps read their destinations indirectly. At `$F87F`, the next
sequential address lies outside the code map. Entering through the
preceding load sets the condition that takes the branch. A matching
rebuild alone cannot establish how execution reaches that point.

See the [map evidence and label credits](Map.md) for the classification,
and the [C translation checks](Lift.md) for instruction behavior.
The [license for the adapted labels](GhostDog.LICENSE) covers the map
names only. See [the source guide](Source/README.md) to update the listings
without committing the cartridge data.
