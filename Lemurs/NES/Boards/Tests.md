# Test cartridge boards, regions, sound and controllers

**TL;DR** Run `infra/nes_diagnostics.py` with one of six groups to judge an engine on 443 pinned public images that cover 70 mapper numbers, three consoles and seven sound comparisons.

## Run a group

```sh
python3 infra/nes_diagnostics.py --fetch --cache .local/roms --group boards
python3 infra/nes_diagnostics.py --fetch --cache .local/roms --group boards \
  --engine native --only 'vrc24test/*' --show
```

Lean is the default engine. Use `--engine native` or `--engine event-driven`
for Rust, or a libretro core with `--engine mesen --core LIBRARY`.
`--only` picks images by program and file. `--show` prints the screen of a
failed text test. `--cache` keeps checked downloads for the next run.

| Group | Images | Judged by a rule | What it covers |
| --- | ---: | ---: | --- |
| `boards` | 96 | 92 | Banks, RAM sizes, mirroring, bus conflicts and interrupts |
| `mappers` | 287 | 287 | One aspect of one mapper per image, 65 mapper numbers |
| `regions` | 16 | 13 | PAL sound timing and the clock of NTSC, PAL and Dendy |
| `audio` | 23 | 7 | Level of each sound chip against the console |
| `ports` | 15 | 4 | Pad reads during sample DMA and device detection |
| `disks` | 6 | 0 | Disk System tests, which all need `disksys.rom` |

The [release gate](../Diagnostics.md#require-all-231-checks) still runs its
own two groups. These six never change it.

## Read a verdict

An engine only plays the image and returns its last picture, RAM and sound.
The [rule file](../Tests/programs.toml) decides, so one rule judges every
engine. Each rule names the author, license, source, region, frames and
button presses.

| Rule | How it passes |
| --- | --- |
| `text` | Every expected phrase is on screen for the last 30 frames. The runner reads the letters with the font inside the image. |
| `picture` | The whole picture matches a pinned SHA-256. Colors count in order of appearance, and all blacks count as one. |
| `words` | 16-bit results in RAM fall in range and the same lines are on screen. |
| `level` | The cartridge's tone is within 1.5 dB of its expected level. |
| `status` | `$6000` changes from `$80` to 0. |

Some `mappers` images pass with their font switched out. Their rule also
accepts `$6000`, and the report then says `"read": "$6000"`.

| Status | Meaning |
| --- | --- |
| `pass` | The rule found the full expected result. |
| `diagnostic-failed` | The test finished with another result. |
| `picture-mismatch` | The picture differs. Look at it before you call it a failure. |
| `frame-timeout`, `no-verdict` | No result appeared. |
| `unsupported` | The engine refused the board or the region. |
| `blocked` | The test needs a file that we can't supply. |
| `not-run` | A person must watch, listen or hold a device. |
| `doubted` | The image contradicts its documentation or its own header. The report names the cause. |
| `run-error`, `process-timeout` | The engine stopped or hung. |

A group reads `pass` only if every image passes. It reads `incomplete`
when nothing failed but some images gave no verdict. The command then
still exits with status 1, unless you pass `--allow-incomplete`.

## Choose a test for a board

`evidence` tells you how far to trust an expected result. `console` means
that the author reports it from hardware. `author` means that the author
states it. `documents` means that it follows the NESdev wiki. `cores` means
that only other emulators agree on it.

| Program | Mappers | Evidence | Images | Mesen | FCEUmm | Nestopia | Lean |
| --- | --- | --- | ---: | --- | --- | --- | --- |
| `holy-mapperel-0.02` | 0, 1, 2, 3, 4, 7, 9, 10, 11, 28, 34, 66, 69, 78, 118, 180 | `console` | 32 | 32P | 20P, 12F | 25P, 7F | 7P, 25U |
| `submappers` | 2, 3, 7, 34 | `author` | 8 | 8P | 5P, 3F | 5P, 3F | 2P, 6U |
| `mapper31` | 31 | `author` | 7 | 7P | 7P | 7P | 7U |
| `bntest` | 7, 34 | `author` | 3 | 3P | 3P | 3P | 3U |
| `test28` | 28 | `author` | 2 | 2P | 2F | 2P | 2U |
| `a53bigchrram` | 28 | `author` | 1 | 1P | 1P | 1P | 1U |
| `test78` | 0, 78 | `author` | 4 | 4P | 3P, 1F | 4P | 2P, 2U |
| `mmc3bigchrram` | 4 | `author` | 1 | 1P | 1P | 1P | 1P |
| `fme7` | 69 | `console + author` | 2 | 2P | 1P, 1F | 1P, 1F | 2U |
| `serom` | 1 | `author` | 1 | 1P | 1F | 1F | 1U |
| `vrc24test` | 21, 22, 23, 25 | `author` | 9 | 9P | 9P | 1P, 8F | 9U |
| `vrc2a-chr` | 22 | `author` | 1 | 1P | 1P | 1P | 1U |
| `vrc6test` | 24, 26 | `author` | 2 | 2P | 2F | 2F | 2U |
| `mmc3-irq` | 4 | `console` | 6 | 5P, 1F | 5P, 1F | 6P | 6U |
| `mmc3-revision-a` | 4 | `console` | 2 | 2F | 2P | 2P | 1P, 1U |
| `mmc5ramsize` | 5 | `documents` | 8 | 5P, 3F | 8P | 2P, 6F | 8U |
| `mmc5test-v2` | 5 | `cores` | 1 | 1P | 1P | 1P | 1U |
| `mmc1-a12` | 1 | `cores` | 1 | 1P | 1P | 1P | 1U |
| `gtrom-cc` | 111 | `cores` | 1 | 1P | 1P | 1U | 1U |
| `mapper-verification` | 65 numbers from 0 to 207 | `documents` | 287 | 264P, 23F | 239P, 47F, 1U | 227P, 51F, 9U | 14P, 1F, 272U |
| `pal-apu` | 0 | `console` | 10 | 10P | 10P | 10P | 10U |
| `clock-rate` | 2 | `documents` | 3 | 3P | 3P | 3P | 3U |
| `audio-level` | 0, 5, 19, 24, 26, 69, 85 | `console` | 7 | 4P, 3F | 7P | 1P, 6F | 7U |
| `read-joy3` | 3 | `author` | 2 | 2P | 2P | 2P | 2P |
| `allpads` | 0, 218 | `author` | 2 | 2P | 2P | 1P, 1U | 1P, 1U |

P, F and U count images that passed, failed or were refused. F includes
timeouts and different pictures. We ran the cores on 1 January 2027 from a cold
start, with default settings apart from region and overscan.

### Start with these

- **MMC1, MMC2, MMC4, UxROM, AxROM, GNROM, Color Dreams, FME-7.** Play
  `holy-mapperel-0.02`. It names the board it found, so a wrong register
  shows up at once.
- **Bus conflicts.** Play `submappers`. Nestopia ignores them on mappers
  2, 3 and 7.
- **MMC3.** Play `mmc3-irq`. The author says that a cartridge passes at
  most one of image 5 and image 6, which want different chips. Nestopia
  passes both. `mmc3-revision-a` names the chip with submapper 4.
- **MMC5.** Play `mmc5ramsize`, then the `m005.0` images in `mappers`.
- **VRC2 and VRC4.** Play `vrc24test`. It finds the pins, the board and
  both interrupt modes. Play `vrc6test` for VRC6.
- **Mapper 28.** Play `test28`. It tries every register value and then
  needs a reset.
- **PAL and Dendy.** Play `clock-rate` first. It prints 312 lines on both
  and puts the interrupt on line 241 (PAL) or line 291 (Dendy).
- **Sound chips.** Play `audio-level`. It catches a wrong mix or a silent
  chip. It can't hear a wrong timbre.

## Question these before you change an engine

The authors wrote the `mappers` images from the wiki and report no hardware
result. 19 of the 287 images fail or get no verdict on both Rust engines.
Each one contradicts the wiki or wants something that the wiki leaves open.
We read their code and changed only the named cause in a copy. The changed
copies pass on both engines. `m038.0_prg_ram` has no such fix.

| Image | Why a correct board does not pass it | Change that makes it pass |
| --- | --- | --- |
| `m005.0_mmc5_chr` | Test 8 expects `$512B` behind `$2007`, but the MMC5 ignores `$5128` to `$512B` while sprites are 8 pixels tall. | Set bit 5 of `$2000`. |
| `m006.0_chr_banking`, `m006.0_prg_banking` | The header names submapper 0, and the test writes the bits of submapper 1. | Name submapper 1. |
| `m009.0_chr_latch`, `m010.0_chr_latch` | Test 1 reads a latch before anything sets it, and the wiki gives no power-on value. | Read tile `$FE` in both tables first. |
| `m014.0_vrc2` | The test looks for tags in program banks 2, 3 and 5 and in four pattern banks, but the image holds no tags there. | Add the tags. |
| `m018.0_prg_ram` | The test writes 1 to `$9002`, which opens the RAM and still forbids writes. | Write 3. |
| `m019.0_irq`, `m019.2_irq` | The test clears bit 7 of `$5800`, which stops the counter. | Set bit 7. |
| `m029.0_chr_ram_banking` | The test selects pattern banks with bits 3 and 4, where the board has bits 0 and 1, and the header names 16 KiB of pattern RAM for a test of 32 KiB. | Use bits 0 and 1, and name 32 KiB. |
| `m029.0_prg_banking` | The test selects program banks with bits 0 to 2, where the board has bits 2 to 4. | Shift the bank by 2 bits. |
| `m030.0_chr_ram_banking`, `m030.1_chr_ram_banking`, `m030.2_chr_ram_banking` | The header names 16 KiB of pattern RAM, and the test wants four banks of 8 KiB. | Name 32 KiB. |
| `m038.0_prg_ram` | The test wants work RAM, and the wiki says that the board has none. | None. |
| `m099.1_chr_banking`, `m099.1_four_screen`, `m099.1_prg_banking` | The header names submapper 1, which mapper 99 does not have. | Name submapper 0. |
| `m207.0_prg_banking` | The test never selects the pattern bank with its font, so the screen stays blank, and it writes nothing to `$6000`. | Write 8 to `$7EF0`. |

Two old text files on nesdev.org, `mmc2.txt` and `mmc4.txt`, say that the
latches hold `$FE` after a reset. They name no measurement, and the wiki calls
the initial state in a similar document inaccurate. We start on `$FD`. Eleven
NTSC images with an MMC2 or MMC4 showed the same picture and RAM with either
value at 10 frames from frame 8 to frame 1,200.

In the `boards` group, `mmc3-irq/5.MMC3_rev_A` and `6.MMC3_rev_B` want
different chips, and their author says that at most one can pass. Their
headers name no chip. We then build the Sharp MMC3, which passes image 6.
With submapper 4 in the header, image 5 passes and image 6 fails.

All three cores fail or show no result on six more images. Both Rust engines
pass them.

| Images | What the cores show |
| --- | --- |
| `m004.1_mmc6_prg_ram` | Each stops at a different step of the MMC6 RAM test. |
| `m006.0_irq`, `m008.0_irq` | FCEUmm counts 1 interrupt after a reload where the image wants 2. |
| `m043.0_prg_banking` | On Mesen, bank 2 reads `$FF`. |
| `m045.0_block_select` | On Mesen and Nestopia, block 1 reads `$FF`. |
| `m065.0_prg_banking` | PRG mode 1 leaves bank 6 in place where the image wants bank 0. |

`submappers/3_test_1` and `3_test_2` print `PRG RAM: YES` on all three
cores, where the author lists `NO`. `34_test_1` prints `CHR RAM: YES`
where the author lists `NO`. The rules leave those lines out.

## Know what is missing

These tests exist, but we found no image in a public repository:

- **Vs. System.** lidnariq's `characterize-vs` is a forum attachment. The
  `m099` and `m151` images cover banks, not coins or DIP switches.
- **MMC1A.** Damian Yerrick's `mmc1atest` has source but no built image.
- **Namco 163 sound RAM, Taito X1-005 mirrors and MMC5 sample reads.** The
  tests are forum, issue or Google Drive attachments.
- **SNES mouse and Famicom microphone.** Brad Smith's `mset` and `mict` are
  forum attachments. `allpads` also detects both.

We found nothing that reports a result for VRC7 banks and interrupts,
EEPROM boards, UNROM 512 flash, Dendy sound timing or the Family BASIC
keyboard. NESER has three images for the MMC5 split screen, extended
attributes and sprite banks. They only draw a picture, so they are left out.

The `disks` group needs Nintendo's 8 KiB `disksys.rom`. Emulators expect
you to dump your own. Once an engine can load it, `mirroring-test.fds` is
the best first test. It should show three lines of Pass, as it did on a
Sharp Twin Famicom.

## Add a test

1. Add `sha256  program/file` to a manifest, with a comment that names
   the source and the license. Never commit the image.
2. Add `[program.NAME]` to `programs.toml`. Pin the source by commit or
   archive digest. State where the expected result comes from.
3. Look at the screen on a reference core. Compare it with the author's
   words before you pin a picture.
4. Update both digests at the top of `infra/nes_boards.py`.
5. Run `python3 -m unittest tests.test_nes_boards`. It finds missing
   fields, unused rules and misspelled file names.
