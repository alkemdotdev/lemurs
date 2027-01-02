# Kung Fu · Verify first clears with QuickNES

**TL;DR** QuickNES replays each input twice from power-on and checks the first clear against the visible READY, exit and rescue pictures.

Download a P1 recording from a link below. Set `CORE` to a trusted local
QuickNES libretro library and `ROM` to your own [US NTSC cartridge](../cartridge.json).
The library must match your machine and Python architecture. Loading it
executes native code. Use Python 3.10 or later with its standard library.
The [checker](quicknes.py) uses no Lemurs game code or saved states.

| Download | READY clears | Exit clears | Rescue card | Elapsed |
| --- | ---: | ---: | ---: | ---: |
| [Run right and jump over the last shot](https://lemurs.alkem.dev/blog/kung-fu-wizard-time/#swift-wizard-inputs) | frame 487 | frame 14,841 | frame 15,581 | 14,354 frames · 3:58.840 |
| [Run right and reach the stairs six frames earlier](https://lemurs.alkem.dev/blog/kung-fu-wizard-time/#swift-early-inputs) | frame 487 | frame 14,841 | frame 15,581 | 14,354 frames · 3:58.840 |
| [Run right and jump over the last shot](https://lemurs.alkem.dev/blog/kung-fu-wizard-time/#fast-wizard-inputs) | frame 487 | frame 14,863 | frame 15,603 | 14,376 frames · 3:59.206 |
| [Run right and reach the stairs six frames earlier](https://lemurs.alkem.dev/blog/kung-fu-wizard-time/#early-wizard-inputs) | frame 487 | frame 14,863 | frame 15,603 | 14,376 frames · 3:59.206 |
| [Pass the live Wizard](https://lemurs.alkem.dev/blog/kung-fu-pass/#wizard-inputs) | frame 487 | frame 15,369 | frame 16,109 | 14,882 frames · 4:07.625 |
| [Jump into the third-floor knife](https://lemurs.alkem.dev/blog/kung-fu-sub-330/#single-inputs) | frame 487 | frame 13,103 | frame 13,843 | 12,616 frames · 3:29.921 |
| [Jump into both knives](https://lemurs.alkem.dev/nes/games/kungfu/articles/air-stairs/#double-inputs) | frame 487 | frame 13,092 | frame 13,832 | 12,605 frames · 3:29.738 |
| [Turn right on floor 3](https://lemurs.alkem.dev/nes/games/kungfu/articles/air-stairs/#reverse-inputs) | frame 487 | frame 13,070 | frame 13,810 | 12,583 frames · 3:29.372 |

Run this from the Lemurs root, with `PADS` pointing to the downloaded file.
To check more recordings, append their paths as separate arguments.

```sh
python3 -B Lemurs/NES/Games/KungFu/Independent/quicknes.py "$CORE" "$ROM" "$PADS"
```

A successful check prints one JSON line per recording. `elapsed` is the
difference between the two visible edges in frames. The timer counts
3,579,546 frames per 59,561 seconds. The rescue confirms the clear.
The five Wizard skips reach the fourth stairs while he still has all 48 HP.
They have four knockouts apiece. The three other routes each have five.

## Match input rows to pictures

QuickNES takes one byte per picture, including lag frames, starting with
row 1. Leave the first eight neutral rows and the neutral tail intact.
The bits from low to high are A, B, Select, Start, Up, Down, Left and
Right. The second pad stays neutral. The checker accepts only the
complete SHA-256 identities listed in `ROUTES` in the script.

The checker reads the 2,048 RAM bytes after each frame. It checks the
startup digest, Start on frame 9, floor changes, knockouts, health at
the stairs and the digest of the whole RAM stream. It rejects a life
loss before the rescue. The first RAM row is specific to QuickNES.
Lemurs differs on that startup row.

On each floor, READY goes from 1,600 foreground pixels to zero.
At the last stairs, the enemy area clears two pictures after stair entry
and stays empty for at least two more. QuickNES must show the matching
rescue message for 41 consecutive pictures. The checks use native RGB565
and the center 240 px × 224 px of the picture. A core with different
startup RAM, cropping or palette can fail these checks.

The original test used QuickNES `1.0-WIP 26bb785` on Apple silicon.
Its library SHA-256 was
`a882b263178645b0741beeea76384cc4756123f9d580f45d51a6746e968cf945`.
The output records the local library digest for comparison. The script
checks only these examples and cannot rank arbitrary recordings.
