# Check how NES images play on Lemurs and on other emulators

**TL;DR** Play every local NES image on both Lemurs engines and on libretro cores with the same inputs, then count how many show the same pictures.

## Run a sweep

Build once. Pass libretro libraries that you trust. They run as native code
with your permissions. The [benchmark guide](../../../../benchmarks/nesemu/)
lists the revisions of Mesen, FCEUmm and Nestopia that this crate was tried with.

```sh
cargo build --release -p lemurs-nes-compat
COMPAT=target/release/lemurs-nes-compat

$COMPAT index "$NES_IMAGES" --out .local/compat/index.json
$COMPAT sweep --index .local/compat/index.json --out .local/compat/run1 \
  --core "$CORES/mesen_libretro.dylib" \
  --core "$CORES/fceumm_libretro.dylib" \
  --core "$CORES/nestopia_libretro.dylib" \
  --mapper 0,3,4 --jobs 6
$COMPAT report --sweep .local/compat/run1 --json counts.json \
  --private .local/compat/run1/leads.json
```

- **Resume.** Press Control-C at any time and repeat the same `sweep`
  command. It skips every image that already has a result.
- The sweep copies the program into its directory. You can rebuild while it
  runs. Results of another build need a new directory.
- Leave out `--core` to compare only the two Lemurs engines.
- Use `--every 20` for a sample. Raise `--limit` on a busy machine. The
  limit counts 120s of wall time per image and engine.
- Leave out `--mapper` to play every board.

An image that matches takes about 4s of processor time with three cores, and
one without a match takes about 10s. An image that
Lemurs refuses takes a few milliseconds, since no core runs.

## Check a new build without a full sweep

`recheck` keeps the matches of an older sweep and plays its other images again
with the current build. It writes a complete new directory. The older sweep may
still run.

```sh
$COMPAT recheck --from .local/compat/run1 --out .local/compat/run2 \
  --index .local/compat/index.json --core "$CORES/mesen_libretro.dylib" --jobs 3
```

Repeat the same command to resume, or to take in results that the older sweep
added since. The report lists how many images each build judged. A kept match
says that the older build matched. It does not test the new one.

**Keep the index, the results and the pictures in `.local/`.** They name your
files. `report` prints counts only. Its `--json` file holds no digest, name
or path. Its `--private` file does.

## Read a verdict

Each image gets exactly one verdict.

| Verdict | Meaning |
| --- | --- |
| `rejected` | Lemurs refuses the image and gives a reason. |
| `fault` | Playback stops. The record holds the script frame, the PC and the message. After a jam the picture chip draws on, as on a console. |
| `jams_alike` | The CPU jams, and one reference shows the same pictures before and after. The program crashes there too. |
| `failed` | The Lemurs process crashed or ran out of time. |
| `blank` | Lemurs shows one color at all 18 moments and most references show more. |
| `matches` | One reference shows the same picture at every moment, and at least one picture has more than one color. |
| `matches_in_phase` | The usual start matches no reference. In another power-on phase Lemurs matches one at every moment. |
| `matches_with_pads` | No match with the controllers that the header names, and one with two standard pads. |
| `similar` | Two references match each other. Lemurs agrees on at least 90% of the drawn pixels. |
| `differs` | Two references match each other. Lemurs agrees on less than that. |
| `references_disagree` | Lemurs matches no reference, and no two references match either. |
| `reference_missing` | Lemurs plays and every reference refuses, crashes or runs out of time. |
| `loads` | Lemurs plays and there is no picture to compare. |

A missing run never counts as a match. The reference table lists refusals,
stops and lost processes for each core.

`matches_in_phase` stays apart from `matches`. A console can show these
pictures, since real ones start in any of the six phases. The start that Lemurs
picks by default shows something else. The record names the phase, such as
`1-put`. The number counts the dots that the video chip is ahead of the CPU.
The word tells whether the DMA unit may read (`get`) or write (`put`) first.

`matches` allows a picture to appear up to 60 frames earlier or later. The
offset in the record is the median. `similar` and `differs` compare the best
picture within 8 frames. Drawn pixels exclude the most frequent color, so
two unrelated title screens on black don't score 95%.

The report also groups images without a match by the most pixels that differ
at any moment.

## Find the console that an image needs

An NES-001 ignores writes to `$2000`, `$2001`, `$2005` and `$2006` until the
first pre-render line. A Famicom accepts them at once. Lemurs suggests a console
for each image, and the harness uses it. Then the image plays on the other one.

| Column | Meaning |
| --- | --- |
| Either | The console makes no difference to the verdict. |
| Famicom to play | An NES-001 stays blank or stops. A Famicom plays. |
| Famicom to match | Both play. Only the Famicom matches a reference. |
| NES-001 to play, NES-001 to match | The same with the consoles exchanged. |
| Neither | Both stay blank or stop. |

The report lists the boards where the console matters. Add
`--consoles FILE` for the images behind the counts. That file names them.

## Follow a difference to its cause

1. Print the groups. They hold every image that matches in no run.

   ```sh
   $COMPAT triage --sweep .local/compat/run1 --private .local/compat/groups.json
   ```

   | Evidence | Meaning |
   | --- | --- |
   | `strong` | Three references show one steady picture. Lemurs shows it on neither console and in no phase. |
   | `medium` | The same with two references. The third is missing or shows something else again. |
   | `unsteady` | References agree, but their picture changes with work RAM or a later script. |
   | `open` | No two references agree against Lemurs. |

   Strong and medium groups share a board. The others share only the kind of
   difference. `Work RAM` tells whether RAM still agrees when the picture first
   differs.
2. Draw the image. Lemurs is row 1. The command also prints where each
   picture differs.

   ```sh
   $COMPAT show --index .local/compat/index.json --sweep .local/compat/run1 \
     --core "$CORES/mesen_libretro.dylib" --sha 0123abcd --at 50,215,700 \
     --out .local/compat/sheet.png
   ```

   After a rebuild, run `.local/compat/run1/worker` in place of `$COMPAT`.
   It is the program that made the results.
3. Run `diverge` with the same options, without `--at` and `--out`. It names
   the first work RAM bytes that stay different for 8 frames.
4. Run `self-check --image FILE`. It plays both Lemurs engines in step and
   names the first field that differs.

Equal RAM and different pixels point at drawing. Different RAM before script
frame 120, where the first input arrives, points at the start of the machine.

## Tell noise from a failure

| Difference | How the harness treats it |
| --- | --- |
| The game starts from 1 to 3 frames apart | It measures the shift and moves the input script. |
| Lag | It looks up to 60 frames either way for the same picture. |
| Display colors | Cores report color numbers. No RGB value is compared. |
| Work RAM at power on | Every engine starts with zeros. |
| Pixels that only Lemurs models | It leaves them out of every picture. See the limits. |
| Phase between the chips | An image without a match plays in the other five phases too. |
| Random numbers from idle time | Each reference also plays with work RAM full of `$FF` and with the script one frame later. A picture that changes is no evidence. |

## How the comparison stays fair

- **One process per run.** A worker plays one image on one engine. A crash or
  an endless loop costs one result.
- **One input script.** [The schedule](src/schedule.rs) waits 120 frames, taps
  Start five times and then mixes A, B and the directions until frame 900.
  It samples 18 pictures. The first four precede any input.
- **The same start.** Work RAM and cartridge RAM hold zeros in every emulator.
- **The controllers that the header names.** Lemurs plugs them in, as the
  references do for most of them. The script presses buttons in the first port,
  so a light gun there gives way to a pad.
- **The same frame zero.** [An original cartridge](src/cart.rs) counts vertical
  interrupts and logs the pad that each one reads. This gives each engine's
  lead, 3 or 4 frames. The script starts after it.
- **The same point of the game.** Some games start from 1 to 3 frames apart on
  two emulators. [The harness](src/align.rs) finds the shift from work RAM
  before the first input and moves the reference's script by as much. The
  report counts these images as “Starts on another frame”.
- **Color numbers instead of RGB.** The cores can output raw NES colors. The
  same cartridge shows all 64 colors with all 8 emphasis settings, and the
  harness records the pixel for each. The three cores use 512 different
  values. A core without raw colors also works. Colors that it draws alike
  then count as the same color.

## Limits

- The script rarely gets past the first level. A match covers 18 pictures in
  15 seconds and no sound.
- Some pixels never count, because only Lemurs models them. At 60 frames/s
  these are x = 0 and x = 255 on line 0, where
  [a stale sprite row](../../PPUSpritePipelineTests.lean) can show. At
  50 frames/s they are line 0 and two columns on each side, the
  [black border](../../Region.lean) of a PAL picture chip.
- References share code and habits. Two of them can agree and be wrong.
- The harness tries one change at a time. It does not combine the other
  console with the other phases.
- A reference that runs at another video rate than Lemurs is left out.
- The index holds `.nes` files. It skips disk images.
- Emphasis bits are recorded for each moment. They don't change a verdict.
- The index reads what a header claims. It does not check the claim.

## Know where the references simplify

Each of these made references agree against Lemurs. One change to a scratch
engine then made Lemurs match them at every moment, or the boards' own documents
explain the difference.

- **A taken branch delays an NMI.** The CPU skips the interrupt poll before the
  third cycle of a [taken branch](https://www.nesdev.org/wiki/CPU_interrupts#Branch_instructions_and_interrupts).
  A loop of `LDA $2002` and `BPL` then sees the vertical blank flag more often
  before the NMI handler runs. The references behave as if only an IRQ waited.
- **A pattern fetch takes its table and row from the registers.** The chip
  latches the tile number. It [reads the pattern table bit and fine Y live](https://www.nesdev.org/wiki/PPU_signals).
  A write in the middle of a tile then mixes an old tile with a new row. The
  references behave as if the chip latched all three with the name table byte.
- **Sprite zero hits two dots after its pixel's column.** Column 0 can raise the flag
  [on dot 2 at the earliest](https://www.nesdev.org/wiki/PPU_rendering). Mesen shows it
  one dot sooner. A game that polls the flag then leaves its loop a lap earlier,
  which moves its random numbers.
- **`$2003` moves the search for sprites.** The chip looks for the sprites of the
  next line with [the address in `$2003`](https://www.nesdev.org/wiki/PPU_registers#OAMADDR).
  The references ignore a write during that search.
- **The video chip has a head start.** A Famicom starts it [before the CPU](https://www.nesdev.org/wiki/PPU_power_up_state#Famicom),
  and nobody has measured by how much. The references start it about 7 dots
  further on than Lemurs, or 10 for Nestopia. The six phases cover only 3 dots.
  A game that waits for vertical blank by polling `$2002` can then lose a picture
  and draw another random map.
- **A stopped picture can cost sprites.** If a program stops drawing within a line and
  leaves it at that, [one row of sprite memory changes](https://www.nesdev.org/wiki/Errata)
  before the next picture. [Tests on hardware](https://www.nesdev.org/wiki/User:Fiskbit)
  found the dots where it happens. The references leave sprite memory alone.
- **A byte sent to `$2007` while the chip draws goes astray.** It lands [somewhere
  else in video memory](https://www.nesdev.org/wiki/PPU_registers#PPUDATA). Mesen
  and Nestopia lose it too, but not in the same place. FCEUmm stores it where the
  program wanted it.
- **Palettes start with anything.** A few games show the backdrop before they write
  it. Mesen and Nestopia start with color `$09` there, and Lemurs with `$00`.
- **The J.Y. chip wraps its prescaler below zero.** Counting down from 5 takes 6
  clocks, as [measured on the chip](https://forums.nesdev.org/viewtopic.php?t=19017).
  Mesen and FCEUmm behave as if it took 5. Nestopia keeps the prescaler when a
  program disables the interrupt, where [the page](https://www.nesdev.org/wiki/J.Y._Company_ASIC)
  says that it restarts.
- **Mapper 91 counts sprites, not lines.** Its interrupt comes with [the 64th rise
  of A12](https://www.nesdev.org/wiki/INES_Mapper_091), the last of eight sprites on the
  eighth line. The references behave as if it came with the 57th rise, the first
  sprite of that line.
- **An MMC3 forgets reload requests.** After a clock that reloads the counter,
  every write to `$C001` is lost until the next clock. The
  [schematic of the die](https://github.com/furrtek/SiliconRE/tree/master/Nintendo/MMC3C)
  shows flip-flop K50 holding the request latch in reset for that long.
- **Some boards steer uploads too.** On [mapper 163](https://www.nesdev.org/wiki/INES_Mapper_163)
  the automatic pattern switch also moves what the CPU writes through `$2007`.
  FCEUmm and Nestopia switch banks at fixed lines instead.
- **Solder pads pick a menu.** The pads of [mapper 242](https://www.nesdev.org/wiki/INES_Mapper_242)
  select one of 32 menus. No header names them.

## Test the harness

```sh
cargo nextest run -p lemurs-nes-compat
```

The tests build their own images. They need no cartridge and no core.
