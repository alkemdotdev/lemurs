# Kung Fu · Trace a US instruction from assembly to C

**TL;DR** The [assembly](kungfu.s) and [C](kungfu.c) share 451 comments at matching CPU addresses, including all 378 named code entries.

Begin with the [routine index](Index.md) or the [working-memory index](Memory.md).
The first pairs both listings with the ten-replay visit counts. The second
finds 2,242 references to 271 named RAM fields. Indexed instructions can
reach more than one address. The indexes count code locations, not clock cycles.

## Follow the Giant’s 21-point kick

Search either listing for these addresses, including the `@` sign.

1. On frame 7,301, turn left after punching another fighter. `@C322`
   writes 9 points of damage before the game checks whether the punch
   already hit. The Giant keeps all 24 health points. The 9 points stay
   in `hitDamage` at `$037A`.
2. On frame 7,309, the Giant kicks Thomas. `@C931` adds 12 points to
   the waiting 9 points. Thomas loses 21 health points.
3. Replay the same sequence with no buttons on frame 7,301. Both runs
   reach the stairs on frame 7,529. At `@CC9D`, the game converts health
   into bonus points. With 9 fewer points to count, the run that took
   the full kick loads floor 4 on frame 8,444, 22 frames earlier.

[Compare both inputs](../Boss.md) or follow every reference to `hitDamage`
in [the RAM index](Memory.md).

## Check a standalone split

From the Lemurs root, print the commit that contains only this directory
and its history. Use that commit with `git show` or `git archive`.

```sh
git subtree split --prefix=Lemurs/NES/Games/KungFu/Decomp HEAD
```

From the root of the **Decomp** subtree, use Python 3.10 or later.
The first command checks the annotated listings against the locked
instruction text. The second also needs a C11 compiler named `cc`, ca65
and ld65. It uses zeros for the 22,793 bytes of cartridge data omitted
from Git. Neither command requires the game.

```sh
python3 -B check_source.py
python3 -B check_source.py --compile
```

With `ROM` set to your local US iNES image, run the third command.

```sh
python3 -B check_source.py --rom "$ROM"
```

The checker verifies the image digest, packs the original header,
data and graphics into a temporary file, builds the assembly and
compares all 40,976 bytes. It compiles the C as an object file.
It leaves no rebuilt image in this directory. The C entry point,
`kungfu_block`, expects CPU registers and bus callbacks. The
[replay harness](../ReplayC/README.md) needs the surrounding Lemurs
checkout to supply those callbacks.

## Change a comment once

Edit [Notes.tsv](Notes.tsv). Each row contains a four-digit hexadecimal
instruction address, a tab and a sentence. Keep the addresses in ascending
order. The checker rejects duplicate addresses, notes on operands and
missing entries for named instructions. A comment change never needs a ROM.

```sh
python3 -B check_source.py --write
python3 -B check_source.py --compile
```

The first command refreshes both listings and indexes. Review the diff.
Keep code changes in the [assembly generator](../Disassemble.md) and
[C translator](../Lift.md). The checker strips only the generated
address comments, normalizes line endings and trailing spaces, and gives
the assembly a source header. If the underlying code changes, verify
the new translation and review the source digests in `check_source.py`.

## Compare with a fresh translation in Lemurs

From the Lemurs root, choose a new job name and use the same US image.
The top-level build folder contains two private directories, `asm` and
`lift`. Leave their data files and executables there.

```sh
game=Lemurs/NES/Games/KungFu
job=kungfu-compare
out=".local/kungfu/$job"
lake build mos6502-oracle
cargo build --locked --release -p lemurs-nes-kungfu-search
target/release/disassemble "$ROM" "$game/Decomp/Map.json" "$out/asm"
target/release/lift "$ROM" "$job" --check
python3 -B "$game/Decomp/check_source.py" --from-build "$out" --rom "$ROM"
```

To import a reviewed translation, add `--write` to the final command.
The [US address map](../Map.md) credits GhostDog’s Japanese labels.
The [MIT notice](../GhostDog.LICENSE) applies to the adapted names.
The C is a register-level translation. Seven possible instructions
lie outside the known control-flow traversal.
