# Run NES diagnostics on the Lean console

**TL;DR** `nes-test` boots one of 68 pinned NTSC diagnostics and accepts a pass only after the ROM reports success in RAM and completes every required reset.

## Run all 84 public tests

```sh
python3 infra/nes_diagnostics.py --fetch
python3 infra/nes_diagnostics.py --fetch --group sprites
```

These commands use Python 3, Git, Lake and `shasum`. Each command fetches
only its pinned public tests into a temporary directory and checks the
SHA-256 of each file before running Lean. The directory goes away on
exit. Read `.local/nes-suite.json` and `.local/nes-sprites.json` for
per-case results. CI saves these two reports. It never needs a game image.

The [console profile](Console.md) fixes the unstable LXA mask, cartridge
RAM policy and clock alignment for every case. A different mask or RAM
policy can change a verdict.

Six more groups judge [cartridge boards, regions, sound and
controllers](Boards/Tests.md). They report a board that an engine refuses
apart from a board that it gets wrong.

## Require all 231 checks

Run the same command as CI with the [pinned AccuracyCoin image](Accuracy.md).
The first two groups use the original public test cartridges. Pass
`--roms DIR` to reuse verified copies instead of downloading them.

~~~sh
out=$(mktemp -d)
python3 infra/nes_matrix.py --lemurs-only --coin "$ACCURACY_COIN" --out "$out/reports"
~~~

Each of Lean, native Rust and event-driven Rust must pass 68 RAM checks,
16 sprite checks and all 147 AccuracyCoin checks. A skip, duplicate,
missing case, timeout or unsupported board fails this gate. An external
emulator's failures stay visible in the separate comparison.

### CNROM and MMC3

The [synthetic bank tests](Accelerator/Check.lean) change the tile bank
on every vertical blank. The MMC3 program also counts one interrupt per
rendered frame. Run `lake exe nes-frame-check` to compare both Rust
modes with Lean, including a switch between full video and RAM-only output.

The five MMC3 cartridges test the scanline counter. The PPU read-buffer
cartridge depends on CNROM. We compare each original file from cold boot.
Match the startup profile before comparing final frame numbers.

[Mapper implementation](crates/accelerator/README.md#which-cartridges-run) ·
[Lean cartridge tests](CartridgeTests.lean) ·
[NESdev counter documentation](https://www.nesdev.org/wiki/MMC3#IRQ_Specifics)

## Compare other emulators

The [comparison guide](../../benchmarks/nesemu/README.md#reproduce-the-13-engine-comparison)
covers all 13 configurations. The [results](../../benchmarks/nesemu/diagnostics/)
separate explicit failures from cases with no verdict. The 16 sprite
diagnostics require both a matching memory code and a visible label.

Run one group with a selected engine. Use the same hash-pinned originals
for every emulator.

~~~sh
python3 infra/nes_diagnostics.py --fetch --engine tetanes --group sprites
python3 infra/nes_diagnostics.py --fetch --engine event-driven --portable
~~~

## Check one case

Start in the repository root with Lean and `shasum` on your path.
Keep the ROMs outside Git. Use the directory layout and unmodified iNES
images from the [pinned collection][collection] of tests by Shay Green
(blargg) and Joel Yliluoma (Bisqwit). The second argument must match
an exact path in the [SHA-256 manifest](Tests/suites.sha256).

```sh
lake exe nes-test .local/roms cpu_reset/registers.nes
```

The [runner](Diagnostics.lean) hashes the complete file, including its
header, then boots the [console](Console.lean) from those same bytes.
Both controllers stay neutral. The [cartridge loader](Cartridge.lean)
uses the compatibility setting for legacy iNES images. When byte 8 is
zero, it maps 8 KiB of work RAM, even on CNROM. The [PPU read buffer
test][buffer] uses this memory for its result. This choice models the
test environment. The header alone cannot identify a physical board.

An optional last argument sets a positive frame limit. The default of
3,600 frames includes the reset delays.

## Check the finish boundary

In a cold run of [`4017_written`][twice], the text already said `Passed`
on frame 62. The ROM still reported `$80` (running), so the runner rejected
that finish. The code changed to `$00` one frame later. Run both commands
separately to check the exit statuses.

```console
$ lake exe nes-test .local/roms apu_reset/4017_written.nes 62
FAIL apu_reset/4017_written.nes timeout 62f resets=2 running status=$80 "4017_written\n\nPassed"
$ lake exe nes-test .local/roms apu_reset/4017_written.nes 63
PASS apu_reset/4017_written.nes 63f resets=2 code=$00
```

## Check all 68 cases

The [batch runner](../../infra/nes_diagnostics.py) uses the Python
standard library. It builds once, copies that executable and runs each
case in a fresh process. Four workers run in parallel by default.

```sh
uv run infra/nes_diagnostics.py .local/roms --report .local/nes-suite.json
```

Use `--jobs` to change the worker count. The per-case defaults are
`--max-frames 3600` and `--timeout 300` (300s of wall time). The JSON report
distinguishes a frame timeout from a process timeout. It records the
console profile, Git revision, working tree status and SHA-256 hashes
of the executable, manifest and each expected ROM. A dirty checkout
means the revision alone cannot reproduce the executable.

Any missing, malformed or failed verdict makes the batch exit nonzero.
To see the diagnostic text for a failed case, rerun its path with
`lake exe nes-test`. The report keeps each validated pass line. It omits
free-form errors and local paths. The [sprite tests](SpriteDiagnostics.md)
use a separate group and report.

## Read the result

The runner samples cartridge RAM at the first instruction boundary
after each PPU frame ends. The reads do not advance the bus.
The [test shell][shell] writes `DE B0 61` at `$6001–$6003`, resolving
the `$G1` typo in the [protocol notes][protocol].
With this signature present, the byte at `$6000` determines the next step.

| Status | Action |
| --- | --- |
| `$80` | Require this running state after power-on and each reset. |
| `$81` | Wait 7 more NTSC frames to exceed 100ms. Apply one soft reset. Ignore a lingering request until the ROM starts again. |
| `$00–$7F` | Finish only from the running state. Check the result code, text and reset count. |
| Other | Reject the transition. |

A lost signature during execution or a changed status during the reset
delay fails the case. To pass, the ROM must return `$00` and end its
zero-terminated text at `$6004–$7FFF` with a line that reads `Passed`.
The runner checks UTF-8 and trims surrounding ASCII whitespace.
Each `cpu_reset` and `apu_reset` case requires one reset except
[`4017_written`][twice], which requires two. All others require zero.

Exit status 0 means the case passed. Status 1 covers reported failures,
missing or changed files, console errors, protocol errors and timeouts.
Status 2 indicates bad arguments. A terminal result includes the frame
count, reset count and hexadecimal code. A failed result also shows the
ROM's diagnostic text if the runner could read it.

A timeout without a signature leaves the result unknown. A cartridge
without RAM at `$6000` cannot report through this channel. Sampling once
per frame can also miss a short-lived status. A pass covers the checks
the ROM performed on this console configuration. It cannot establish
hardware equivalence, pixel accuracy or sound quality.

[collection]: https://github.com/christopherpow/nes-test-roms/tree/95d8f621ae55cee0d09b91519a8989ae0e64753b
[shell]: https://github.com/christopherpow/nes-test-roms/blob/95d8f621ae55cee0d09b91519a8989ae0e64753b/cpu_reset/source/common/text_out.s#L11-L25
[protocol]: https://github.com/christopherpow/nes-test-roms/blob/95d8f621ae55cee0d09b91519a8989ae0e64753b/cpu_reset/readme.txt#L43-L55
[twice]: https://github.com/christopherpow/nes-test-roms/blob/95d8f621ae55cee0d09b91519a8989ae0e64753b/apu_reset/source/4017_written.s#L30-L68
[buffer]: https://github.com/christopherpow/nes-test-roms/blob/95d8f621ae55cee0d09b91519a8989ae0e64753b/ppu_read_buffer/source/common/text_out.s#L3-L26
