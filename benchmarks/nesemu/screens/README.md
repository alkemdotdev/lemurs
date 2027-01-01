# NES diagnostic screens when cartridge RAM gives no verdict

**TL;DR** Of 120 previously unscored cases, 118 showed exactly the same normalized screen as an independent RAM pass and two showed a failure label, with all strict RAM scores unchanged.

| Pinned libretro engine | Same screen as a RAM pass | Failure label | Observations |
| --- | ---: | ---: | ---: |
| Nestopia | 60 | 0 | 60 |
| QuickNES | 53 | 2 | 55 |
| Mesen | 5 | 0 | 5 |

QuickNES displayed **Failed** on CPU interrupt branch delays and the 512-cycle sprite and DMC transfer check. The 48px × 8px label matched QuickNES’s independently RAM-confirmed MMC3 scanline failure at code 3. This identifies the word only. It does not assign code 3 to either missing result.

## Method

- Use the [68 pinned originals](../../../Lemurs/NES/Tests/suites.sha256) at revision `95d8f621ae55cee0d09b91519a8989ae0e64753b`. Verify the SHA-256 of every complete iNES file before boot, including the header. Leave battery flags unchanged. [Case evidence](observations.json) contains exact ROM and engine hashes, controls, frame numbers, and normalized screen hashes.
- Select missing RAM results from the 60 cartridges requiring no resets. Exclude the 8 reset cartridges because the screen alone cannot verify the required reset sequence. Start a separate process per unmodified cartridge and core with both controllers neutral.
- Read all 256px × 240px from the software video callback. Map the lowest packed RGB value in each frame to 0 and every other value to 1. Hash these 61,440 row-major bytes with SHA-256. Require a nonblank image and the same digest on two consecutive frames.
- First sample at the later of frame 550 or Lean’s recorded completion plus 200 frames. Repeat after a fresh boot at frames 3,599 and 3,600. All 120 observations matched both times.
- Require the whole normalized screen to match the same cartridge on another engine with a recorded RAM pass. The two exceptions instead matched the verified failure glyphs at x=8–55px and y=216–223px. No raw images are included in the report.

## Limits

These observations measure the visible verdict only. They cannot confirm the RAM handshake at $6000, timing accuracy, palette fidelity or agreement with real hardware. Keep them separate from the [official scores](../../../benchmarks/nesemu/diagnostics/README.md).

In a separate AccuracyCoin check, FCEUmm stopped at test 82 of 147 through frame 8,000 with Start on frames 58–59, 90–91, 120–121 and 180–181. Changing the input delay did not restore a complete verdict. The separate nes-sim delayed-start control completed 147 tests, but that schedule differs from the official input.

## Reproduce the screen checks

Build the [pinned cores](../README.md#reproduce-the-13-engine-comparison).
Use a local directory of the [original RAM cartridges](../../../Lemurs/NES/Diagnostics.md).
From the repository root, run

~~~sh
cargo run --release --locked -p bench-nesemu --example screen-check -- \
  --cores "$cores" --roms "$roms"
~~~

The checker loads only the four explicitly named core builds in that directory.
It compares the supplied binaries with the original hashes before use.
The JSON records whole-screen hashes and the hash of the reference label.
We keep the test cartridges and pictures outside Git.
