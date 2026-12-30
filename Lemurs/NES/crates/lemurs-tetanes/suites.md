# Compare TetaNES and Lean on 68 NTSC diagnostics

**TL;DR** Lean passed all 68 tests, while TetaNES 1.0.0 passed 66, failed one MMC3 timing check and returned no readable verdict for the PPU buffer.

Both engines used the [same file hashes](../../Tests/suites.sha256),
neutral controllers and a budget of 3,600 frames. Two TetaNES runs on
Apple silicon reproduced each case, including both exceptions.
Among the 66 shared passes, 31 reported success on the same frame.
A different completion frame alone cannot establish a hardware error.

| Diagnostic | Lean | TetaNES 1.0.0 |
| --- | --- | --- |
| CPU registers across Reset | Passed on frame 157 after 1 reset | Passed on frame 158 after 1 reset |
| MMC3 scanline timing | Passed on frame 320 | Code `$02` on frame 59 |
| PPU read buffer | Passed on frame 1,308 | No running signature in 3,600 frames |

## Reproduce the comparison

Run from the repository root with Python 3, Git, Lake, Cargo and `shasum`.
The default engine remains [the Lean console](../../Diagnostics.md).
The second command exits 1 when either exception recurs.

```sh
python3 infra/nes_diagnostics.py --fetch
python3 infra/nes_diagnostics.py --fetch --engine tetanes
```

Replace `--fetch` with a local directory containing the same relative paths
to run offline. Both commands use the same [batch runner](../../../../infra/nes_diagnostics.py)
and preserve separate JSON reports. The optional TetaNES engine supports
the 68 RAM diagnostics only. The sprite group requires Lean.

The report's `failed` count includes every check that failed to produce a
pass, excluding blocked cases. TetaNES also gives separate counts for each
status. A timeout leaves the result unknown. Both exceptions keep the batch
exit status nonzero.

```console
66 passed, 1 diagnostic-failed, 1 frame-timeout, 68 total
```

To compare the frame counts and verdicts, run this script from the root.

```python
from collections import Counter
from pathlib import Path
import json


def rows(path):
    d = json.loads(Path(path).read_text())
    return {(r["rom"], r["rom_sha256"]): r for r in d["cases"]}


a, b = rows(".local/nes-suite.json"), rows(".local/nes-tetanes-suite.json")
assert a.keys() == b.keys() and len(a) == 68
pairs = [(a[k], b[k]) for k in a if a[k]["status"] == b[k]["status"] == "pass"]
delta = Counter(y["frames"] - x["frames"] for x, y in pairs)
print("Shared passes:", len(pairs), "Same frame:", delta[0])
print("TetaNES minus Lean (frames):", sorted(delta.items()))
for k in a.keys():
    if a[k]["status"] != b[k]["status"]:
        print(k[0], a[k]["status"], b[k]["status"])
```

## Inspect one verdict

The [Rust runner](examples/nes-suites.rs) takes a local directory, an
exact [manifest](../../Tests/suites.sha256) path and an optional positive
frame limit. Try the same reset case twice with different budgets.

```console
$ cargo run --quiet --locked --release -p lemurs-nes-tetanes --example nes-suites -- .local/roms apu_reset/4017_written.nes 59
FAIL apu_reset/4017_written.nes timeout 59f resets=2 running
$ cargo run --quiet --locked --release -p lemurs-nes-tetanes --example nes-suites -- .local/roms apu_reset/4017_written.nes 60
PASS apu_reset/4017_written.nes 60f resets=2 code=$00
```

- **MMC3.** `mmc3_test_2/rom_singles/4-scanline_timing.nes` reported that
  the scanline 0 interrupt arrived too early with `$2000=$08`.
  [Check 2] identifies the failing observation. It leaves the cause open.
- **CNROM.** `ppu_read_buffer/test_ppu_read_buffer.nes` never produced
  the signature. The [CNROM diagnostic] writes its result to `$6000`.
  The [TetaNES CNROM board] maps no RAM there. The Lean console assigns
  8KiB of RAM by its [legacy iNES policy](../../Console.md). The
  missing channel leaves TetaNES's PPU behavior unobserved in this test.

The synthetic ROM tests run with `cargo test --locked -p lemurs-nes-tetanes`
and need no external images. The two exceptions above are observations
from the optional batch, never expected successes in CI.

## What the ROMs exercised

Shay Green (blargg) and Joel Yliluoma (Bisqwit) wrote the diagnostics.
The [pinned collection][the pinned collection] and the [NESdev test index] cover other suites and their different output
formats. Each row counts separate ROMs, including individual subtests
where the collection offers an aggregate.

| Suite | TetaNES passes | Behaviors sampled |
| --- | ---: | --- |
| `instr_test-v5` | 16/16 | Flags, stack, control flow, addressing modes and selected unofficial opcodes |
| `instr_misc`, `instr_timing` | 6/6 | Address wrap, dummy reads, taken branches and page crossings |
| `cpu_dummy_writes`, `cpu_exec_space` | 4/4 | Both writes of read-modify-write operations and execution from I/O space |
| `cpu_interrupts_v2`, `cpu_reset` | 7/7 | CLI latency, BRK/NMI/IRQ overlap, DMA stalls, registers and RAM across Reset |
| `apu_test`, `apu_reset` | 14/14 | Length counters, frame IRQ timing, DMC rates and reset behavior |
| `sprdma_and_dmc_dma` | 2/2 | [DMA contention] between sprite transfers and DMC fetches |
| `ppu_vbl_nmi` | 10/10 | Vblank timing, NMI suppression and odd-frame timing |
| `oam_read`, `oam_stress`, `ppu_open_bus`, `ppu_read_buffer` | 3/4 | Sprite memory, open bus and the unobserved `$2007` buffer result |
| `mmc3_test_2` cases 1–5 | 4/5 | IRQ reload, A12 transitions and scanline timing for the default B/C model |

## How a case passes

1. Check SHA-256 over the entire file before loading. Each ROM gets a fresh
   process and the [adapter profile](README.md) with both pads neutral.
   Audio mixing stays off while the APU runs.
2. After each completed frame, read `$6000–$6003` without bus side effects.
   Require `80 DE B0 61` from the [test shell]. Its assembly resolves the
   `$G1` typo in the [protocol description].
3. On `$81`, wait 7 more NTSC frames to exceed 100ms. Apply one soft reset
   and require a fresh running signature. Expect one reset for each reset
   ROM except [4017_written], which needs two. All other cases expect zero.
4. Require code `$00` and a final line of `Passed` in the zero-terminated
   UTF-8 text at `$6004`. A bad transition, lost signature, missing file, digest
   mismatch or timeout fails the run. The 3,600-frame budget includes resets.

These results describe one reference candidate. [The NES CPU] lacks
decimal arithmetic. The instruction suite [omits jammed and unstable
cases]. [OAM stress] depends on power-up alignment, and the [OAM dummy
write test] targets emulators. This run cannot establish cycle-by-cycle
agreement with hardware, other starting phases, PAL behavior, rendered
pixels, audio quality or controller reads during DMC DMA.

[the pinned collection]: https://github.com/christopherpow/nes-test-roms/tree/95d8f621ae55cee0d09b91519a8989ae0e64753b
[NESdev test index]: https://www.nesdev.org/wiki/Emulator_Tests
[DMA contention]: https://www.nesdev.org/wiki/DMA
[The NES CPU]: https://www.nesdev.org/wiki/2A03
[TetaNES CNROM board]: https://docs.rs/crate/tetanes-core/1.0.0/source/src/mapper/m003_cnrom.rs
[CNROM diagnostic]: https://github.com/christopherpow/nes-test-roms/blob/95d8f621ae55cee0d09b91519a8989ae0e64753b/ppu_read_buffer/source/test_ppu_read_buffer.s#L55
[Check 2]: https://github.com/christopherpow/nes-test-roms/blob/95d8f621ae55cee0d09b91519a8989ae0e64753b/mmc3_test_2/source/4-scanline_timing.s#L59-L62
[test shell]: https://github.com/christopherpow/nes-test-roms/blob/95d8f621ae55cee0d09b91519a8989ae0e64753b/cpu_reset/source/common/text_out.s
[protocol description]: https://github.com/christopherpow/nes-test-roms/blob/95d8f621ae55cee0d09b91519a8989ae0e64753b/cpu_reset/readme.txt
[4017_written]: https://github.com/christopherpow/nes-test-roms/blob/95d8f621ae55cee0d09b91519a8989ae0e64753b/apu_reset/source/4017_written.s
[omits jammed and unstable cases]: https://github.com/christopherpow/nes-test-roms/blob/95d8f621ae55cee0d09b91519a8989ae0e64753b/instr_test-v5/readme.txt
[OAM stress]: https://github.com/christopherpow/nes-test-roms/blob/95d8f621ae55cee0d09b91519a8989ae0e64753b/oam_stress/readme.txt
[OAM dummy write test]: https://github.com/christopherpow/nes-test-roms/blob/95d8f621ae55cee0d09b91519a8989ae0e64753b/cpu_dummy_writes/readme.txt
