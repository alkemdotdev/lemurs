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

An image takes about 4s of processor time with three cores. An image that
Lemurs refuses takes a few milliseconds, since no core runs.

**Keep the index, the results and the pictures in `.local/`.** They name your
files. `report` prints counts only. Its `--json` file holds no digest, name
or path. Its `--private` file does.

## Read a verdict

Each image gets exactly one verdict.

| Verdict | Meaning |
| --- | --- |
| `rejected` | Lemurs refuses the image and gives a reason. |
| `fault` | Playback stops. The record holds the script frame, the PC and the message. |
| `failed` | The Lemurs process crashed or ran out of time. |
| `blank` | Lemurs shows one color at all 18 moments and most references show more. |
| `matches` | One reference shows the same picture at every moment, and at least one picture has more than one color. |
| `similar` | Two references match each other. Lemurs agrees on at least 90% of the drawn pixels. |
| `differs` | Two references match each other. Lemurs agrees on less than that. |
| `references_disagree` | Lemurs matches no reference, and no two references match either. |
| `reference_missing` | Lemurs plays and every reference refuses, crashes or runs out of time. |
| `loads` | Lemurs plays and there is no picture to compare. |

A missing run never counts as a match. The reference table lists refusals,
stops and lost processes for each core.

`matches` allows a picture to appear up to 60 frames earlier or later. The
offset in the record is the median. `similar` and `differs` compare the best
picture within 8 frames. Drawn pixels exclude the most frequent color, so
two unrelated title screens on black don't score 95%.

The report also groups images without a match by the most pixels that differ
at any moment.

## Find the console that an image needs

An NES-001 ignores writes to `$2000`, `$2001`, `$2005` and `$2006` until the
first pre-render line. A Famicom accepts them at once. Each image that Lemurs
loads also plays on the console that its board does not default to.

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

1. Open the private list. Engine suspects come first. `first_outvoted` is the
   first moment where two references agree against Lemurs.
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
| Work RAM at power on | Every engine gets the same bytes. |
| Pixels that only Lemurs models | It leaves them out of every picture. See the limits. |
| Phase between the chips | It cannot remove this. An image that no two references agree on counts as `references_disagree`. |

A failure worth a look has `first_outvoted` set. Two references then show the
same picture and Lemurs shows it nowhere near.

## How the comparison stays fair

- **One process per run.** A worker plays one image on one engine. A crash or
  an endless loop costs one result.
- **One input script.** [The schedule](src/schedule.rs) waits 120 frames, taps
  Start five times and then mixes A, B and the directions until frame 900.
  It samples 18 pictures. The first four precede any input.
- **The same start.** Every core begins with the work RAM that Lemurs powers
  on with. Cartridge RAM starts at zero.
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
- Lemurs has one power-on phase between its chips. A game that polls `$2002`
  while interrupts are on can take another path in another phase.
- A reference that runs at another video rate than Lemurs is left out.
- The index holds `.nes` files. It skips disk images.
- Emphasis bits are recorded for each moment. They don't change a verdict.
- The index reads what a header claims. It does not check the claim.

## Test the harness

```sh
cargo nextest run -p lemurs-nes-compat
```

The tests build their own images. They need no cartridge and no core.
