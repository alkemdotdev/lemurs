# Compare NES emulators on AccuracyCoin

**TL;DR** AccuracyCoin checks 147 behaviors in one NTSC run, and an emulator only earns a score after the cartridge finishes and confirms its totals.

## Read a result

All engines start from power-on with a neutral second controller. Press
Start on the first controller on frames 58 and 59. Release it for the rest
of the 8,000-frame budget. This schedule tests how each core boots as well
as how it handles the cartridge. The frame count tells you when the results
stabilized. It does not measure emulator speed.

| Status | Meaning |
| --- | --- |
| `pass` | All 147 entries passed. |
| `fail` | The cartridge finished with at least one failure or skip. |
| `timeout` | The menu never started the suite or never showed stable results. |
| `worker-error` | The worker stopped unexpectedly. The report counts only the frames it returned. |

A timeout or worker error leaves all 147 verdicts **unknown**. For example,
FCEUmm started the test but never confirmed a result. On nes-sim the two
Start presses came before the menu accepted them. Neither observation tells
us how many individual tests would pass.

The [reference check](../../Lemurs/NES/Accuracy.lean) watches the run-all
flag at `$0035`. After that flag clears and `$0037` reaches 147, the runner
requires the same table on two consecutive frames. It checks every scored
slot against the menu's pass and skip counts. The [Rust checker](../../Lemurs/NES/crates/bench-nesemu/src/bin/nes-coin.rs)
applies those rules to the other engines. It rejects invalid bytes or
inconsistent totals. Lean reports a pass for each slot only when the
reference verified all 147.

For a failed case, look up its result address in the [cartridge source][source]
and its error code in the [test guide][guide]. A different number of frames
alone cannot identify a hardware fault.

## Run the comparison

Download the [pinned cartridge and license](../../Lemurs/NES/Accuracy.md#run-it-locally).
From the repository root, set `image` to that local file. The command checks
its SHA-256 and writes one JSON file per engine to a new directory.

```sh
out=$(mktemp -d)
python3 infra/nes_coin.py "$image" --out "$out/builtins"
```

The default runs Lean, both Lemurs Rust engines and TetaNES. To add the
[other engines](README.md), pass trusted binaries explicitly. This example
uses macOS libraries. On Linux change the suffix to `.so`.

```sh
python3 infra/nes_coin.py "$image" --out "$out/all" \
  --core "$cores"/*_libretro.dylib \
  --worker-bin "$cores/test-bloodnes" "$workers/bench-xnes" \
    "$workers/bench-monsoon" "$workers/bench-yane" "$workers/bench-nes-sim"
```

The collector requires a report from every requested engine and a clean
Lean or Rust verdict. To require all 147 passes on one engine, run the checker
directly. It returns a nonzero exit code on any other outcome.

```sh
cargo run --release --locked -p bench-nesemu --bin nes-coin -- \
  "$image" --out "$out/quicknes.json" libretro "$cores/quicknes_libretro.dylib"
```

[source]: https://github.com/100thCoin/AccuracyCoin/blob/725a87f04f9162a46c665d032056f3b1858281cb/AccuracyCoin.asm
[guide]: https://github.com/100thCoin/AccuracyCoin/blob/725a87f04f9162a46c665d032056f3b1858281cb/README.md
