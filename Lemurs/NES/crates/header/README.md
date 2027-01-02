# Repair the header of an NES image

**TL;DR** Boot an image with its own header, and change an old header only if the game does not run and one other board clearly plays it.

Old iNES files often name the wrong board. This tool runs in front of the
engine. It turns the bytes of a file into the bytes to play, and lists what it
saw. The engines and the Lean console never look at a game. They trust the
header that they get. Graded replays keep using the exact file.

## Try it

```console
$ cargo lemurs nes inspect "old.nes" --output "repaired.nes"
The header says mapper 33.0, name tables stacked (horizontal mirroring), Ntsc.
- with mapper 33.0 Taito TC0190: every picture stays blank
- mapper 48.0 Taito TC0690 plays it
The runs prove an error.
It needs mapper 48.0, name tables stacked (horizontal mirroring), Ntsc.
```

`--output` writes a new file and never replaces one. In Rust:

```rust
use lemurs_nes_accelerator::{Machine, Options};
use lemurs_nes_header::repair::{Hints, repair};

// The shelf of boards fills on the first search and serves later images.
let mut shelf = None;
let report = repair(&file, &Hints::default(), &mut shelf)?;
let options = Options::suggested(&report.image)?;
let machine = Machine::load_with(&report.image, &options)?;
```

`report.image` equals the input unless `report.changed()`. Skip the call to
respect a header that the user chose.

## What happens to an image

1. **Make an old file loadable.** Clear the PAL bit and a trainer flag without a
   trainer. Fill missing patterns with zeros.
2. **Play the header's own board** for 900 pictures with fixed inputs, on the
   console that `Options::suggested` picks. If the processor keeps running and
   something shows on the screen, the header stays.
3. **Look for another board.** Compare the addresses that the program writes
   with the registers of every board. Add the usual mix-ups, such as mappers 33
   and 48, and the most common boards. Play them for 200 pictures, and the best
   ones for 640 pictures.
4. **Change an old header only for a clear winner.** An NES 2.0 header keeps its
   board and gets `report.suggestion`.
5. **Check the name tables.** Play both wirings next to a cartridge with four
   pages. If one page overwrites another that is still on the screen, suggest
   the other wiring. A game that did not run before gets it at once.

Every step plays fixed inputs, so an image gets the same answer each time.

## What is a guess

The board search, its weights and the limits of the name table check are
heuristics. Their numbers come from images whose board is known. These answers
stay open:

- **Unsure.** No board runs the game, two boards that play differently score
  within 0.7, or the game stops moving. The image stays as it is.
- **A game that runs with wrong pictures keeps its header.** The report lists
  signs, such as banks past the end of a ROM. Acting on them broke 4 of 300 good
  headers.
- **Name tables.** A suggestion is right for most old headers and wrong for most
  NES 2.0 headers. Offer it to a player who sees broken scenery.
- **Region.** The tool never guesses PAL. All 33 old headers with the PAL bit
  that match a known image belong to NTSC games.
- **Submappers and RAM sizes** change only with the board.

## How often it is right

Measured on January 2, 2027, without a list of known images. “Right” means the
same pictures as with the known header.

| Images | Header kept | Changed | Left unsure |
| --- | ---: | ---: | ---: |
| 6,494 NES 2.0 images with good headers | 6,448 | 0 | 46 |
| 592 hacks and homebrew games | 583 | 1 | 8 |
| 3,765 old files with a known answer | 3,714 | 30 | 21 |

- **It broke no header that works.** The 46 good headers left unsure belong to
  programs that did not run or stopped moving on the engine.
- **33 old files did not run, although their known header does.** 21 now show the
  right pictures. 5 run and still differ in some pictures. 7 stay unsure. For the
  other 18 files that were changed or left unsure, the known header does not run
  either.
- **149 old files run and show some wrong pictures.** They keep their header. 20
  of them get a name table suggestion, and all 20 suggestions are right.
- **All 10 suggestions for the good headers are wrong.** That is why the tool
  applies none to a game that runs.
- **The weights saw half of the 250 old files with a wrong mapper.** On the other
  half, 10 files got the right pictures, 1 runs with differences, 3 stay unsure
  and none got worse. The name table limits saw all old files with wrong wiring.

An image that runs takes 0.08s of processor time in the median. A search takes
2.0s in the median and 6.5s at most among 40 images.

## Settle open cases with a list

`lemurs nes known --needed --output FILE SOURCES` writes one line for each image
that the runs leave unsure. A line holds the CRC-32 and the length of the
contents, the header and 8 bytes of a SHA-256. It names no game. Pass it with
`--known FILE`. It answers only after the runs give up.

The repository ships no such list. Sources can be NES 2.0 files or a No-Intro
DAT file with headers.

## Measure it again

List images with known headers, one path on each line. Add a tab and the 16
bytes of the known header in hexadecimal if the file has another one.

```console
$ cargo run --release -p lemurs-nes-header --example evaluate < LIST
```

Two headers count as equal if 900 pictures look the same, or at least 98% of
the 112 that the tool compares.
