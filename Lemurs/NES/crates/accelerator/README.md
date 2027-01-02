# NTSC NES replay with Lean-generated Rust

**TL;DR** Use the native engine for fast frame-by-frame replay of supported NES recordings and compare it with Lean before relying on a new workload.

## Choose the observation

| Command option | Work performed | Check |
| --- | --- | --- |
| `--engine lean` (default) | Lean CPU, bus, video and audio logic | Reference execution and game judge |
| `--engine native` | Lean-generated CPU dispatch, lookup tables and a Rust execution loop | Same Lean game judge and published counters |
| `--engine event-driven` | Run the CPU ahead in Rust and let each chip catch up for an event or a register access | Experimental, same Lean game judge |
| `--engine compare` | Lean and native playback with identical inputs | Fail at the first different observation |
| `--engine compare-event-driven` | Lean and the event-driven engine with identical inputs | Fail at the first different observation |
| `--headless` | Each engine can leave pixel storage empty until a judge requests specific rows | Same clock, stage sequence, finish and confirmation |

All engines execute a picture to the first instruction boundary at or after
scanline 240, dot 0. The frame contract includes PC, A, X, Y, stack pointer,
status, elapsed CPU cycles, scanline, dot and all 2,048 bytes of work RAM.
A video request adds the selected color and emphasis planes. Full comparison
checks 61,440 bytes in each plane per picture.

## Choose a cartridge

The two Rust modes use [one board model](src/board.rs). The CPU and
picture processor share bank registers, cartridge memory and interrupts.

| NTSC board | Program memory | Pattern memory |
| --- | --- | --- |
| NROM-256 | 32 KiB ROM | 8 KiB ROM |
| NROM-128 | 16 KiB ROM mirrored twice | 8 KiB ROM, or RAM in an iNES file |
| CNROM | 16 or 32 KiB ROM | 8 KiB to 2 MiB, in 8 KiB banks |
| MMC3 and MMC6 | 32 to 512 KiB ROM, in 8 KiB banks | 8 to 256 KiB, in 1 or 2 KiB banks |

The [header reader](src/board/header.rs) accepts power-of-two sizes.
CNROM and MMC3 support either pattern ROM or RAM, optional work RAM up
to 8 KiB, trainers and four-screen wiring. Legacy iNES uses the same
8 KiB compatibility default as Lean. A battery flag describes memory
on the board. No save data persists across boots.

- **CNROM**. A write selects the pattern bank. Submapper 1 uses the CPU
  byte. Submapper 2 ANDs it with the ROM byte driven at that address.
  Submapper 0 leaves conflicts unspecified. We use the same AND rule.
- **MMC3**. Submapper 0 defaults to Sharp B/C. Submapper 2 fixes nametable
  mirroring. Submapper 4 uses NEC B/C. For a known revision, use
  `Machine::load_mmc3(&image, Mmc3Chip::NecA, true)` and the corresponding
  `Cartridge.State.chip` in Lean. No game hash selects hardware.
- **MMC6**. Mapper 4, submapper 1 has 1 KiB of RAM at `$7000–$7FFF`. Both
  512-byte halves start closed. Its interrupt counter has [rules of its
  own](../../Console.md#select-an-mmc6-board). To tag a legacy image, set byte 7
  to `$08`, byte 8 to `$10`, byte 9 to `$00`, byte 10 to `$40` with the battery
  flag or `$04` without, and byte 11 to `$00`, or `$07` for pattern RAM. Cut any
  title after the pattern data.
- **Separate hardware**. MC-ACC, TQROM, mapper 185 and PAL timing
  need other profiles. The loader rejects unsupported board IDs.

Use `Machine::peek_cartridge` for CPU-visible addresses including open
bus when work RAM is disabled. `Machine::cartridge_ram` exposes the
physical bank for inspection without clocking the board.

The Lean movie runner sends a bounded little-endian image length before
the image on `--frames-v2`. `--frames-v1` remains available for fixed-length
NROM-256 callers. Game graders still validate the exact registered revision.

Both modes track lengths, interrupts and sample DMA on every run.
Call `Machine::load_with_audio(rom, event_driven)` to receive 48kHz mono
PCM in `Frame.audio`. The sample clock includes DMA and skipped waits.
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

## Event-driven NES execution

```sh
cargo lemurs replay nes/smb1 --rom "$SMB1_ROM" --movie "$MOVIE" --engine compare-event-driven
cargo lemurs replay nes/smb1 --rom "$SMB1_ROM" --movie "$MOVIE" --engine event-driven --headless
```

Use `Machine::load_event_driven` for the same option in Rust. The regular
`Machine::load` and `--engine native` paths still step the video chip one
dot at a time. Lean remains the default. Treat a failed replay as terminal.

- The [bus](src/bus/calm.rs) gives each chip a deadline. That is the first
  cycle on which the chip can move an interrupt line, halt a read or end a
  picture by itself. Before its deadline a chip falls behind the CPU. It
  catches up in one step when the program uses one of its registers. From the
  deadline on it takes single dots or cycles, like the native engine.
- The [calm executor](src/cpu/calm.rs) runs whole instructions before both
  deadlines. It loads an opcode with its operands and keeps each flag as the
  result that decides it. A branch right after a comparison or a count, and an
  addition right after CLC, run in the same step. A load or a store can end on
  a register. Any other instruction that would reach a register stops first. It
  then repeats on the [precise executor](src/cpu.rs), which also runs every
  deadline.
- An interrupt that the CPU has accepted touches only memory, and so does the
  RTI that ends its handler. Both stay in the calm executor.
- A wait costs a few laps. Once a loop comes back to the same registers
  without a write, it repeats until the next deadline, and the executor skips
  the laps that fit. It also skips polls of $2002, up to the dot on which a
  flag can change.
- Sprite DMA moves a page in one step while the video chip leaves sprite
  memory alone. A sample fetch or another deadline splits the transfer.
- The [video chip](src/ppu/catch_up.rs) draws the lines between two register
  changes straight from memory, eight pixels at a time. It can start and
  stop on any dot. A write that takes effect a few dots late still lands on
  its own dot. The [whole-line renderer](src/ppu/catch_up/lines.rs) finds the
  sprites of a picture once. It keeps the chip's sprite overflow fault.
  [Painted tiles](src/ppu/catch_up/paint.rs) last from one picture to the next,
  until the patterns on the board or the palettes change.
- The [sound chip](src/apu/advance.rs) crosses the same cycles in one step,
  with any channels playing. Between two sequencer steps every timer only
  counts.
  The [synthesis](src/apu/audio/stretch.rs) writes down each change of level
  at the first 48kHz sample that hears it. One pass then adds them up. Lean
  generates both mixer tables and proves the [arithmetic](../../Accelerator/ApuStretch.lean).
  The [random register programs](src/apu/advance_tests.rs) compare every
  sample and the complete state with single ticks.

The video chip catches up before a write to pattern RAM or a pattern bank register.
On MMC3 every picture-processor address matters, because a rise of A12
clocks the interrupt counter. While the registers hold still, the order of
pattern tables on a line decides which rises pass the filter. The
[edge model](src/board/edges.rs) counts them a line at a time. Lean checks
both facts that it relies on.

The video chip can also [predict](src/ppu/horizon.rs) how long it stays
quiet. It bounds the wait for a change of the NMI line, for the cartridge
interrupt and for a status flag. No prediction may come too late.

[Random register programs](src/ppu/catch_up/programs.rs) compare every field of
the chip with individual dots after each span, on all three boards and with
full, partial and no output. Run a longer campaign like this.

```sh
PPU_PROGRAMS=20000 PPU_SEED=1 PPU_THREADS=8 \
  cargo test --release --locked -p lemurs-nes-accelerator random_programs -- --nocapture
```

Further tests compare [single lines](src/ppu/catch_up/tests.rs),
[audio counters](src/apu/catch_up_tests.rs) and [register access timing](src/bus/catch_up_tests.rs)
against individual ticks. Single cycles check the [deadlines](src/bus/calm/tests.rs)
from random states. Lean runs 12 states of every opcode, and [both executors](src/cpu/calm/tests.rs)
have to match its registers, memory and cycle counts.

The [shadow test](src/bus/shadow.rs) steps a scalar twin beside the event-driven
engine. The CPU has to agree after every window. Samples compare every field
of both chips there and of the video chip where it catches up. Add programs
like this.

```sh
SHADOW_SEED=1000 SHADOW_CASES=400 \
  cargo test --release --locked -p lemurs-nes-accelerator shadow -- --nocapture
```

The [fuzzer](examples/engine-fuzz/) plays random cartridges on both engines
and, on request, on the Lean console. It reduces a failure to a short program.
The [litmus cartridges](tests/litmus/) hold one timing rule each at every
alignment.

These tests cover the tested cases. General equivalence remains open.

## Follow the generated code

[Generate.lean](../../Accelerator/Generate.lean) writes into Cargo’s private
build directory for native builds. Cloudflare builds the browser worker
without Lean, using the same Rust source in [wasm/](wasm/). CI regenerates
every file and compares it byte for byte. After changing a kernel,
run `lake exe nes-codegen Lemurs/NES/crates/accelerator/wasm` from the root.
No game input participates in generation.

| Source | Generated result |
| --- | --- |
| [Cpu.lean](../../Accelerator/Cpu.lean) | Two Rust executors for 256 opcodes and 3,072 expected instruction traces from the Lean CPU |
| [Ppu.lean](../../Accelerator/Ppu.lean) | Palette aliases, scroll deltas, bit planes as eight pixels and a 2,048-entry pixel and sprite-hit table computed through the reference renderer |
| [Apu.lean](../../Accelerator/Apu.lean) | Frame-counter events, length tables, sample periods, waveforms and mixer levels computed through the reference audio unit |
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

## Fork a checkpoint and resume video

Load the cartridge with `Machine::load_event_driven`. Advance the common input
prefix once. Pass that machine and the game’s rule and score history to
[the batch runner](../../../Core/crates/search/README.md#run-a-batch-of-proposed-inputs-from-one-checkpoint).
For each action, apply any reset first and call `advance` with both pads
and `Output::State`. This skips pixel storage while the video chip still
clocks its bus. Use `run_frame` to request the next full picture. After a
state-only step, `last_video` still refers to any earlier rendered span.

A hash of the CPU, cycle count, current pads and work RAM selects potential
matches. Equality checks the remaining machine fields too, including
cartridge memory, controller latches, pending interrupts, video planes
and any enabled audio state.

In the [delayed controller test](tests/fork_search.rs), two branches have
identical CPU registers and work RAM after picture 3. A read on picture 4
returns different buttons because picture 2 latched different inputs.
The runner keeps the branches separate. The test resumes partial and full
video and checks both against uninterrupted scalar replay.

Try [36 inputs after the Giant fight](../../Games/KungFu/Forks.md) to
compare the cost of branching with the cost of rejoining.
