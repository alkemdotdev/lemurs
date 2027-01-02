# Kung Fu · Play all five floors headless and check every RAM byte

**TL;DR** The standalone game matched all 2,048 bytes of NES work RAM after each of 371,240 input rows, including a clear that left the Wizard alive.

The game takes a local US cartridge and a controller stream. It starts at
power-on, runs its own updates and reaches the rescue without an emulator.
It can continue into the second lap. A separate verifier runs the NES
from power-on and checks the results. The game never reads a saved state,
reference trace or video.

## Follow the Wizard past the stairs

In one run Thomas entered the stairs with the Wizard still at 48 health
points. Rejecting the recording at that point would have hidden the rest
of the route. The [event observer](main.c) records the mode transition
regardless of the boss’s health.

| Event | Two-frame turn, 3:30.287 | Leave the Wizard alive |
| --- | ---: | ---: |
| Floor 4 stairs | frame 10,085 | frame 12,337 |
| Wizard health byte at that step | 253 after knockout | 48 |
| Floor 5 loads | frame 11,501 | frame 13,745 |
| Mr. X falls | frame 12,961 | frame 15,205 |
| Final stairs | frame 13,123 | frame 15,367 |
| Rescue counter reaches 2 | frame 13,865 | frame 16,109 |

The final column uses input SHA-256
`6318c3e21609f145b9b1e5b689cc4d2a552d573f11a6817f076ed4cac1b54d05`.
The standalone and NES traces each had 17,200 rows, with SHA-256
`9a2ad8e55aa850c39f1a9263520d6d8b8513a897e3d11e3f3306de48da156521`.
The first frame of active play in the next lap was frame 17,114.

These frame numbers count completed movie rows from 1. The health column
reports the unsigned byte. The game represents a lethal subtraction with
a value above 48. Use the [picture-based grader](../Timing.lean) to judge a
finish under the specified rules. A RAM event alone cannot establish the
first visible exit, and an unusual clear may violate the grader’s route
assumptions.

## Build without an NES emulator

Run from the Lemurs root with Python 3.10 or later, a C11 compiler and
`ar`. The file digest uses CommonCrypto on macOS or the OpenSSL development
headers and `libcrypto` on Linux. You can set `CC` and `AR`. The build
and synthetic tests require no cartridge.

```sh
umask 077
src=Lemurs/NES/Games/KungFu/Headless
out=.local/kf-headless
python3 -B "$src/build.py" "$out" --check
```

Set `ROM` to the [US image](../cartridge.json). Set `PADS` to one byte of
P1 input per row on the quickerNES clock. Bits 0 through 7 mean A, B,
Select, Start, Up, Down, Left and Right. P2 is connected and neutral.
The runner accepts unranked inputs to exercise menus, deaths and pauses.
It reads to the end of the stream, including any neutral tail supplied by
the caller.

```sh
"$out/game" "$ROM" "$PADS"
```

The output lists the movie row, event, floor, mode, two health bytes and
Thomas’s world X coordinate. The rescue counter can wrap several times.
Only the first qualifying tick of each rescue emits an event. Add `--trace`
to write raw RAM instead. Redirect it to a private file or pipe.

### Fork at a completed row

Link `libkungfu.a` and include [game.h](game.h). On Linux add `-lcrypto`
after the archive. Share one immutable `KfImage` across threads. Copy a
`KfState` to branch, including its register scratch and row counter.

```c
KfImage image;
KfState game;
if (kf_load(&image, rom_path)) return 1;
kf_reset(&game);
for (size_t i = 0; i < prefix_rows; ++i)
    if (kf_step(&image, &game, pads[i])) return 1;
KfState branch = game;
if (kf_step(&image, &branch, next_pad)) return 1;
```

Check every return code. An unmapped transfer or exhausted update budget
invalidates the branch. Keep the route’s own scoring and input history
when comparing branches.

## How one row runs

The [specializer](specialize.py) checks the digest of the
[annotated C translation](../Decomp/Source/kungfu.c) before building.
The compiler resolves local branches directly. Cross-page jumps and
indirect calls retain checked targets. The game reads its data from
the original program region. There is no opcode interpreter, graphics
processor, audio generator or cycle scheduler. Most game routines still
use the register-level translation. The new high-level logic lives in
[game.c](game.c).

1. **Boot.** Use the reference RAM power pattern. The first two neutral
   pictures and row 1 are in reset waits. Row 2 ends during the first
   background fill. Row 3 completes initialization. The background
   loop cannot change RAM before that boundary.
2. **Update.** Starting on row 4, run one game interrupt per picture.
   Freeze the two timer banks during pauses, sample both pads directly
   and advance the eight-byte random state. Keep the released attack
   latches and the return addresses that leave bytes on the stack.
3. **Skip device work.** Eliminate fetches, dummy reads, tile transfers,
   output writes and display waits. Keep the RAM effects of drawing,
   sound bookkeeping and control flow. Even an unused stack byte is
   checked. The plain build, selected with `--plain`, retains the
   translation’s block transfers for debugging.
4. **Observe.** Hand the complete updated state back to the caller.
   The game can take another arbitrary pad byte immediately. No reference
   machine feeds it new values.

The frame schedule assumes one complete update per picture after boot,
constant input during a controller poll and the expected sprite waits.
A missed interrupt, a reset command or a different machine profile
would require a new model. The tests establish RAM agreement on these
inputs. They do not establish cycle, pixel or sound equivalence.

## Verify against a fresh NES process

The [reference program](reference.rs) uses the project’s NES accelerator
only for verification. Its binary is separate from the game. The
[checker](verify.py) finishes the standalone run before starting the NES.
It compares every byte of every row, reports the first differing row
and address, rejects truncation or extra output, and records SHA-256
digests. Two temporary traces cost 4,096 bytes per input row.

```sh
cargo build --locked --release -p lemurs-nes-accelerator
rustc --edition=2024 -O "$src/reference.rs" \
    --extern lemurs_nes_accelerator="${CARGO_TARGET_DIR:-target}/release/liblemurs_nes_accelerator.rlib" \
    -o "$out/reference"
python3 -B "$src/verify.py" "$out/game" "$ROM" "$PADS" \
    --reference "$out/reference" --controls
```

To check a third source, add `--quicknes "$RAM"` for a
[pinned recording](../splits.json). Multiple input paths may precede
`--reference`, with the corresponding QuickNES files in the same order
after `--quicknes`. QuickNES initializes RAM differently on row 1. Only
the two exact startup digests qualify for that exception. The standalone
game still has to match the fresh NES including row 1.

| Cases | Input rows checked | Result |
| --- | ---: | --- |
| 9 recorded clears | 128,304 rows | All matched. QuickNES also matched 128,295 rows after startup. |
| Demo, pause, three menu and loss runs | 64,200 rows | All matched, including the control events. |
| 10 changed or generated input streams | 118,887 rows | All matched, including the missed kick. |
| Retimed punches, double swap, live stair entry and complete live-Wizard clear | 59,849 rows | All matched. |
| Total | 371,240 rows | All 760,299,520 RAM bytes matched the fresh NES. |

The nine input IDs in `splits.json` are `Skim`, `Lapis`, `Ghost`, `Onyx`,
`Jade`, `Joeref`, `Ember`, `Sable` and `Spruce`. Use `--controls` for
the five control runs. Add `--stress "$TWO_FRAME_TURN"` with the first
recording’s pad bytes for ten more. They change the last kick, hold
attack buttons through the menu or ending, and generate two deterministic
streams. The four additional runs require private inputs. Their input
SHA-256 prefixes are `1a9d94535e4f`, `c615bd7d8edb`, `6b8b4cf30da7` and
`6318c3e21609` respectively.

The [cartridge-free checks](test.c) compare 67,328 synthetic cases with
the original C blocks. They test all combinations of previous and current
P1 samples and the effects of shortcutting six output loops. The trace
checker also rejects eight deliberately corrupted comparisons.
