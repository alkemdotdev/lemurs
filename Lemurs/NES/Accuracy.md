# Check 147 AccuracyCoin tests on the NTSC NES

**TL;DR** Lean ran the full AccuracyCoin cartridge from power-on and passed all 147 scored tests without a skip.

| Console revision | Passed | Failed | Skipped |
| --- | ---: | ---: | ---: |
| [Before the timing fixes](https://github.com/alkemdotdev/lemurs/commit/0c0e827b0f034cb570a7a8b987d6f12a93bc4876) | 126 | 21 | 0 |
| [Audio and data bus fixes](https://github.com/alkemdotdev/lemurs/pull/30) | 133 | 14 | 0 |
| Audio, data bus and video fixes | 147 | 0 | 0 |

These are three cold runs on the [same NTSC profile](Console.md). The first two
use the new checker with earlier hardware code. The five display-only items
have no pass condition. The other [84 public diagnostics](Diagnostics.md)
run separately.

## Run it locally

Use Chris Siebert’s [AccuracyCoin revision][revision]. The cartridge and
its [upstream license][license] stay outside the source tree.

```sh
revision=725a87f04f9162a46c665d032056f3b1858281cb
base="https://raw.githubusercontent.com/100thCoin/AccuracyCoin/$revision"
folder="$(mktemp -d)"
curl -fsSL "$base/LICENSE" -o "$folder/LICENSE"
curl -fsSL "$base/AccuracyCoin.nes" -o "$folder/AccuracyCoin.nes"
lake exe nes-accuracy "$folder/AccuracyCoin.nes"
```

The [runner](Accuracy.lean) verifies all 40,976 bytes, including the header.
It requires SHA-256 `f85ef400ac80ef827934bdb700040edf3185fa2f2f0f3333e719293dcfc57c0f`.
It presses Start on frames 58 and 59. Both pads stay neutral otherwise.
It never patches the cartridge or writes a test result.

## Accept the result

1. Observe the run-all flag at `$0035` rise and fall.
2. Require a total of 147 tests at `$0037` and two consecutive completed
   frames with the same result bytes.
3. Count the scored entries at `$0403–$0498`. Three addresses in that range
   have no result slot. Check `$FF` for a skip before interpreting the low
   bits. Preserve alternate passing behaviors.
4. Compare the counts with the menu's pass and skip totals at `$0038`
   and `$003F`. Fail on any missing entry, disagreement, failure or skip.

A failing entry prints its RAM address and error code. Look up the address
in the [test source][source] and the code in the [test guide][guide].

| Frame budget | Outcome on this profile |
| ---: | --- |
| 4,250 frames | Timeout, exit 1 |
| 4,251 frames | 147 passed, 0 failed, 0 skipped |

Pass a budget after the filename. The normal limit is 8,000 frames.
The measured completion frame is evidence, never a condition for success.

## What changed

| Boundary | What the model now distinguishes |
| --- | --- |
| [CPU data bus](Console.lean) | Data sampled during a conflicting read and data left on the pins |
| [Audio](APU.lean) | Acknowledging the interrupt and clearing the readable flag |
| [Video port](PPUTransferTests.lean) | Reading a buffered value and refilling it during rendering |
| [Sprite memory](PPUOAMTests.lean) | An unaligned write and a row refresh on the pre-render line |
| [Sprites](PPUSpritePipelineTests.lean) | The primary and secondary address counters during blanking |
| [Background](PPUBackgroundTests.lean) | The last shift after rendering stops and the first fetch when it resumes |

The result covers one NTSC profile and one test revision. Physical latch
decay, sub-dot electrical behavior and analog sound still need measurements.
For a separate game comparison, see [Super Mario Bros. World 1-1](Games/SMB1/LeanReplay.md).

[revision]: https://github.com/100thCoin/AccuracyCoin/tree/725a87f04f9162a46c665d032056f3b1858281cb
[license]: https://github.com/100thCoin/AccuracyCoin/blob/725a87f04f9162a46c665d032056f3b1858281cb/LICENSE
[source]: https://github.com/100thCoin/AccuracyCoin/blob/725a87f04f9162a46c665d032056f3b1858281cb/AccuracyCoin.asm
[guide]: https://github.com/100thCoin/AccuracyCoin/blob/725a87f04f9162a46c665d032056f3b1858281cb/README.md
