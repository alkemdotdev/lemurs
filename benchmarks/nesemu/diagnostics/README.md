# NES diagnostic results on 13 configurations

**TL;DR** Lemurs Lean, both Rust engines and BloodNES each passed all 231 checks.

Read each cell as **passed / failed / no verdict**. Select a cell to
inspect the original test IDs, exact outcomes and executable hashes.
[Compare two engines](https://lemurs.alkem.dev/nes/perf/emulators/#checks).

| Engine | 68 RAM tests | 16 sprite tests | 147 AccuracyCoin checks |
| --- | ---: | ---: | ---: |
| Lemurs Lean | [68 / 0 / 0](suite/lean.json) | [16 / 0 / 0](sprites/lean.json) | [147 / 0 / 0](coin/lean.json) |
| Lemurs native | [68 / 0 / 0](suite/native.json) | [16 / 0 / 0](sprites/native.json) | [147 / 0 / 0](coin/native.json) |
| Lemurs event-driven | [68 / 0 / 0](suite/event-driven.json) | [16 / 0 / 0](sprites/event-driven.json) | [147 / 0 / 0](coin/event-driven.json) |
| TetaNES | [66 / 1 / 1](suite/tetanes.json) | [16 / 0 / 0](sprites/tetanes.json) | [115 / 32 / 0](coin/tetanes.json) |
| BloodNES | [68 / 0 / 0](suite/bloodnes.json) | [16 / 0 / 0](sprites/bloodnes.json) | [147 / 0 / 0](coin/bloodnes.json) |
| FCEUmm | [66 / 2 / 0](suite/fceumm.json) | [16 / 0 / 0](sprites/fceumm.json) | [0 / 0 / 147](coin/fceumm.json) |
| Mesen | [63 / 0 / 5](suite/mesen.json) | [16 / 0 / 0](sprites/mesen.json) | [109 / 38 / 0](coin/mesen.json) |
| Monsoon | [38 / 21 / 9](suite/monsoon.json) | [0 / 0 / 16](sprites/monsoon.json) | [0 / 0 / 147](coin/monsoon.json) |
| nes-sim | [47 / 19 / 2](suite/nes-sim.json) | [10 / 2 / 4](sprites/nes-sim.json) | [0 / 0 / 147](coin/nes-sim.json) |
| Nestopia | [0 / 0 / 68](suite/nestopia.json) | [16 / 0 / 0](sprites/nestopia.json) | [147 / 0 / 0](coin/nestopia.json) |
| QuickNES | [4 / 1 / 63](suite/quicknes.json) | [16 / 0 / 0](sprites/quicknes.json) | [92 / 55 / 0](coin/quicknes.json) |
| x-nes | [34 / 26 / 8](suite/x-nes.json) | [0 / 0 / 16](sprites/x-nes.json) | [90 / 57 / 0](coin/x-nes.json) |
| YANE | [32 / 29 / 7](suite/yane.json) | [13 / 1 / 2](sprites/yane.json) | [0 / 0 / 147](coin/yane.json) |

Only explicit test failures count as failures here. The RAM and sprite
runners’ legacy “failed” field includes timeouts and missing observations.
Use individual case statuses to distinguish them. A blocked test depends
on a previous result. All 147 AccuracyCoin checks stay unscored if the
cartridge never confirms a complete result.

## Reproduce the results

Use the [comparison command](../README.md#reproduce-the-13-engine-comparison)
on a clean checkout. Keep the [68 RAM tests](../../../Lemurs/NES/Diagnostics.md),
[16 sprite tests](../../../Lemurs/NES/SpriteDiagnostics.md) and
[AccuracyCoin](../coin.md) separate. The [AccuracyCoin license](coin/LICENSE)
covers its dataset. Neither commercial games nor third-party cartridges
are included.

## Why a result can be missing

The 68 tests write a status byte at `$6000`. A pass requires a running signature, the required resets, a success code and a final line reading `Passed`. If a core exposes no RAM at that address, the test cannot report through this channel. A timeout means the runner saw no complete verdict within 3,600 frames. Neither case tells us whether the emulated hardware passed the test.

The original `01-basics` test has no battery flag and reports no RAM size. Nestopia exposes no cartridge RAM for it. QuickNES exposes a buffer but the test cannot write a running signature. A local copy with the battery flag set produced a verdict in both cores. The published scores use only the original files.

The [separate screen checks](../screens/) recovered visible evidence for
120 missing RAM verdicts. Of those, 118 matched the screen of a passing
run and two showed a failure label. None changes the RAM scores.

## Startup timing

All three Lemurs engines passed five MMC3 cartridges and the CNROM read-buffer test. The [mapper tests](../../../Lemurs/NES/Diagnostics.md#cnrom-and-mmc3) check bank changes and interrupts with and without rendering. Under the same FCEUX startup profile, both Rust engines matched Lean at 1,710 frame boundaries across the six cartridges.

The standard diagnostic profiles start Lean and Rust on different halves of the DMA clock. CNROM finished at frame 1,308 in the default Lean profile and 1,272 in the FCEUX profile. Two earlier NROM tests differ by one frame. Changing just that phase in Lean reproduces both timing differences. Changing just the initial RAM pattern moves neither. Both DMC tests take the same number of frames from every start, because [reset decides when the sample timer starts](../../../Lemurs/NES/Console.md#reset-decides-when-the-sample-timer-starts).

| Test | Lean default | Lean phase changed | Lean RAM pattern changed | Lean FCEUX profile and both Rust modes |
| --- | ---: | ---: | ---: | ---: |
| Length timing | 115 frames | 114 frames | 115 frames | 114 frames |
| IRQ flag timing | 23 frames | 22 frames | 23 frames | 22 frames |
| Sprite and DMC DMA | 141 frames | 141 frames | 141 frames | 141 frames |
| Sprite and DMC DMA 512 | 139 frames | 139 frames | 139 frames | 139 frames |
| CPU basics control | 19 frames | 19 frames | 19 frames | 19 frames |

## YANE runner errors

YANE returned errors on unknown opcodes `$AB` at frame 77 in `03-immediate`, `$9C` at frame 272 in `07-abs_xy` and `$8B` at frame 880 in `1-instr_timing`. Those cases have no terminal verdict.

## Sprite positions and startup

The sprite checker compares a 48px × 8px label at its expected location
with the RAM code for two consecutive frames. In x-nes the label appeared
2px too high. The [scroll write comparison](../pixels/scroll-register.md)
identifies the stale bit.

The AccuracyCoin runner presses Start on frames 58 and 59. On nes-sim
the menu appeared later. Moving the Start input in a separate control
started the tests. The published result uses the original schedule.
