# NES replay with Lean-generated Rust

**TL;DR** Load any documented NES cartridge or disk in two lines, play it on a fast Rust engine and compare it with Lean before you rely on a new workload.

## Play a cartridge

```rust
use lemurs_nes_accelerator::{Device, Machine, Options};

let options = Options { event_driven: true, ..Options::suggested(&image)? };
let mut machine = Machine::load_with(&image, &options)?;
if let Some(devices) = Device::suggested(&image) {
    machine.connect(devices)?;
}
let picture = machine.run_frame([0, 0])?;
```

- `Options::suggested` takes the region from the header. It starts the image like a
  Famicom if the program [sets up the video chip too early](src/startup.rs) for an
  NES-001, and like a clone if it never acknowledges the frame interrupt. Work RAM
  starts with zeros.
- `Device::suggested` reads the controller from an NES 2.0 header, such as a light
  gun or a keyboard. Without one you have two standard pads.
- `Machine::load` and `Options::default()` keep the startup of FCEUX instead. Use
  them to replay a movie.
- `Machine::load_disk` starts a Famicom Disk System with your own BIOS.
- `Machine::type_key` moves a key on a keyboard that is plugged into the cartridge.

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

## Which cartridges run

Both Rust engines and the Lean console run the [boards in this table](../../Boards/Support.md).
Each board has [one description in Lean](../../Boards/README.md). The build prints
it as Rust, so the engines share bank registers, cartridge memory and interrupts.

The [header reader](src/board/header.rs) takes iNES and NES 2.0 images.

- **Sizes.** ROM and RAM can have any size that the format can name, up to 256 MiB for
  the file. Small chips repeat. The reader skips what follows the patterns, such as
  the title of an old image.
- **Old headers.** A zero in byte 8 means the RAM that this board usually has. Where
  an old header leaves the submapper open, the board's page decides.
- **Wrong headers.** The engines trust the numbers that they get. If an old file shows
  nothing, [work out its board](../header/README.md) with `cargo lemurs nes inspect`.
- **Errors.** A refused image names what the header asks for and what the file has. An
  unknown board is an error and never runs as another one.
- **MMC3 revisions.** For a known chip, set `Options::chip`, or `Cartridge.State.chip`
  in Lean. No game name or digest selects hardware.
- **Saves.** Copy a stored save into `Machine::save_ram_mut` right after loading, and
  store `Machine::save_ram` at the end. Nothing is written to disk by itself. Serial
  memories and flash chips start empty each time.

## Play PAL and Dendy images

Both engines read the region from an NES 2.0 header. An old iNES header means
NTSC. Use `Machine::load_with` to replace the region, or to
[start and reset like a Famicom](../../Console.md#choose-the-console).

```rust
use lemurs_nes_accelerator::{Machine, Options, Region, Startup};

let options = Options {
    event_driven: true,
    region: Some(Region::Pal),
    startup: Some(Startup::Famicom),
    ..Options::default()
};
let machine = Machine::load_with(&image, &options)?;
```

A PAL or Dendy picture has 50 more blank lines. The video chip treats them as
[one long line](src/ppu/beam.rs), so the other lines keep their NTSC numbers.
`Frame::scanline` counts like the real chip.

Use `Machine::peek_cartridge` for CPU-visible addresses including open
bus when work RAM is disabled. `Machine::cartridge_ram` exposes the
physical bank for inspection without clocking the board.

For a light gun, a paddle or a keyboard, call `Machine::connect` and
`Machine::play`. See the [device guide](../../Ports.md).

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
  its own dot. The [whole-line renderer](src/ppu/catch_up/lines.rs) keeps the
  chip's sprite overflow fault. The last four setups of registers, patterns and
  palettes keep their [painted tiles](src/ppu/catch_up/paint.rs).
- Most lines look like they did one picture ago. The renderer
  [leaves them alone](src/ppu/catch_up/still.rs) while their setup, scroll
  position, names, attributes and sprites stay the same. A sprite that changes
  marks the columns that it leaves and enters. In any doubt the line is drawn.
  A reset, a different choice of rows or a copy of the machine forgets what the
  lines show.
- `Output::Changes` also reports [which pixels are new](src/ppu/changes.rs). A
  reader that still has the last picture can skip the rest. The
  [RGBA conversion](../lemurs-tetanes/src/lib.rs) does.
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
the chip with individual dots after each span, on every kind of board and with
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

[Small changes](src/ppu/catch_up/still/tests.rs) to a still picture compare it
with single dots as well. Each input of a pixel changes by itself, between two
pictures and in the middle of one.

```sh
STILL_CASES=2000 STILL_SEED=1 \
  cargo test --release --locked -p lemurs-nes-accelerator small_changes
```

The [fuzzer](examples/engine-fuzz/) plays random cartridges on both engines
and, on request, on the Lean console. It reduces a failure to a short program.
The [clone fuzzer](examples/clone-fuzz/) plays programs for the enhanced mode of a
[UM6578](../../Console.md#choose-the-console), or an image of your own, on both engines and Lean.
The [board fuzzer](examples/board-fuzz/) does the same for every mapper number, in
every region. Lean can also [invent boards](../../Accelerator/Synthetic.lean) that
combine features in ways that no real cartridge does.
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
| [Boards.lean](../../Accelerator/Boards.lean) | Every cartridge board as functions and a table |
| [Sound.lean](../../Accelerator/Sound.lean) | Tables of the sound chips on cartridges |
| [Ports.lean](../../Accelerator/Ports.lean) | Controller tables, key names, the sets that a header suggests and random device runs |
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
