# NTSC NES replay with Lean-generated Rust

**TL;DR** Use the native engine for fast frame-by-frame replay of supported NROM recordings and compare it with Lean before relying on a new workload.

## Choose the observation

| Command option | Work performed | Check |
| --- | --- | --- |
| `--engine lean` (default) | Lean CPU, bus, video and audio logic | Reference execution and game judge |
| `--engine native` | Lean-generated CPU dispatch, lookup tables and a Rust execution loop | Same Lean game judge and published counters |
| `--engine batched` | Group stable video lines and repeated CPU waits in Rust | Experimental, same Lean game judge |
| `--engine compare` | Lean and native playback with identical inputs | Fail at the first different observation |
| `--engine compare-batched` | Lean and batched playback with identical inputs | Fail at the first different observation |
| `--headless` | Each engine can leave pixel storage empty until a judge requests specific rows | Same clock, stage sequence, finish and confirmation |

All engines execute a picture to the first instruction boundary at or after
scanline 240, dot 0. The frame contract includes PC, A, X, Y, stack pointer,
status, elapsed CPU cycles, scanline, dot and all 2,048 bytes of work RAM.
A video request adds the selected color and emphasis planes. Full comparison
checks 61,440 bytes in each plane per picture.

The Rust library accepts two NTSC cartridge layouts with horizontal or
vertical mirroring. The native movie protocol still requires NROM-256.

| Board | Program memory | Pattern memory |
| --- | --- | --- |
| NROM-256 | 32 KiB ROM | 8 KiB ROM |
| iNES NROM-128 | 16 KiB ROM mirrored at $8000 and $C000 | 8 KiB RAM |

The [sprite diagnostics](../../SpriteDiagnostics.md) upload tiles to
pattern RAM through `$2007`. Both Rust modes can run these unmodified
cartridges. For diagnostics that report a status at `$6000`, use
`Machine::cartridge_ram()`. An empty slice means the board maps no RAM there.

Both loaders reject trainers, ambiguous headers, other mappers and unsupported
RAM layouts. The reference covers more boards and exposes bus cycles.
Both modes track lengths, interrupts and sample DMA on every run.
Call `Machine::load_with_audio(rom, batched)` to receive 48kHz mono
PCM in `Frame.audio`. The sample clock includes DMA and batched waits.
The default movie protocol still transfers no sound. The [audio tests](src/apu.rs)
compare both CPU phases with Lean before analog filtering.

`Machine::soft_reset()` preserves both RAM chips, follows the seven CPU reset
reads and resets the APU and picture processor according to the Lean
reference. The [RAM diagnostics](../bench-nesemu/src/bin/nes-ram.rs)
issue this reset after the cartridge requests it.
The differential tests establish agreement for the observed workloads.
They do not prove equivalence for every program.

## Replay a movie

The [Super Mario Bros. guide](../../Games/SMB1/Baseline.md) identifies the
supported movie and cartridge hashes. Set `MOVIE` and `SMB1_ROM` locally.
The first build runs Lake with the pinned Lean toolchain.

```sh
cargo lemurs replay nes/smb1 --rom "$SMB1_ROM" --movie "$MOVIE" --engine native
cargo lemurs replay nes/smb1 --rom "$SMB1_ROM" --movie "$MOVIE" --engine native --headless
cargo lemurs replay nes/smb1 --rom "$SMB1_ROM" --movie "$MOVIE" --engine compare
```

For a RAM-only judge, request `FrameReplay.Capture.ram` from Lean or
`Output::State` from Rust. Neither writes a pixel. Both still evaluate
sprites and collisions, update scroll and flags, clock DMA, and poll the
controllers. Disabling the whole video chip would change game timing.

Super Mario Bros. needs the closing prompt. In headless mode, it requests
only scanlines 144–167 during confirmation. That is 6,144 bytes per
plane instead of 61,440. The judge requires two consecutive matches and
stops timing at the earlier victory transition. It never awards a finish
on an unconfirmed RAM flag. Full rendering always builds the complete
picture, even when the judge skips transferring unused video.

## Batched execution on NTSC NROM

```sh
cargo lemurs replay nes/smb1 --rom "$SMB1_ROM" --movie "$MOVIE" --engine compare-batched
cargo lemurs replay nes/smb1 --rom "$SMB1_ROM" --movie "$MOVIE" --engine batched --headless
```

Use `Machine::load_batched` for the same option in Rust. The regular
`Machine::load` and `--engine native` paths still step the video chip one
dot at a time. Lean remains the default. Treat a failed replay as terminal.

- The [bus](src/bus.rs) delays video work during visible lines. It catches
  up before register access, before leaving the visible area and before
  returning a frame. The video clock keeps running during CPU waits.
- The [video chip](src/ppu/sprites/batch.rs) groups whole scanlines into
  eight-pixel tiles. It steps through partial lines and pending changes
  one dot at a time. It retains the original sprite overflow checks.
- The [CPU](src/lib.rs) can skip complete laps of a read-only loop after
  the program counter, registers and flags repeat. A write, device read,
  DMA stall or active interrupt prevents the skip. The audio guard allows
  only idle channels with frame interrupts masked. Lean generates the two
  sequencer periods. The CPU executes the lap that crosses the boundary.

NROM reads have no mapper side effects. The bus finishes pending video work
before a write to pattern RAM, so each batch sees a stable set of tiles.
A mapper that observes video fetches needs a separate check for those
side effects. The tests compare the [video state](src/ppu/sprites/batch_tests.rs),
[audio counters](src/apu/batch_tests.rs) and [register access timing](src/bus/batch_tests.rs)
against individual ticks. They cover the tested cases. General equivalence
remains open.

## Follow the generated code

[Generate.lean](../../Accelerator/Generate.lean) writes into Cargo’s private
build directory. No game input participates in generation.

| Source | Generated result |
| --- | --- |
| [Cpu.lean](../../Accelerator/Cpu.lean) | Specialized Rust dispatch for 256 opcodes and 1,024 expected instruction traces from the Lean CPU |
| [Ppu.lean](../../Accelerator/Ppu.lean) | Palette aliases, scroll deltas and a 2,048-entry pixel and sprite-hit table computed through the reference renderer |
| [Apu.lean](../../Accelerator/Apu.lean) | Frame-counter events, length tables and sample periods computed through the reference audio unit |
| [FCEUX.lean](../../FCEUX.lean) | Initial memory pattern and clock phase |

Rust supplies the [bus](src/bus.rs), [instruction primitives](src/cpu.rs),
[video pipeline](src/ppu.rs) and [audio timing](src/apu.rs).
To inspect generated Rust locally, run the following at the repository root.

```sh
mkdir -p .local/nes-generated
lake exe nes-codegen .local/nes-generated
cargo test --locked -p lemurs-nes-accelerator
lake exe nes-frame-check
```

The public test cartridge covers both mirroring modes, both controllers,
vblank interrupts, sprite transfer and sample DMA. It also switches between
RAM-only, partial and full pictures on the same machine. The first subsequent
full picture must still match. The [performance guide](../../../../benchmarks/replay/)
explains profiling and how to investigate a mismatch.
