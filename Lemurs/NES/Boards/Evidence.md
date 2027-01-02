# Boards without a register page

**TL;DR** Of 35 mapper numbers that the NESdev wiki explains poorly or not at all, 17 run here on evidence from MAME, forum posts, other wiki pages and emulators that we asked as black boxes.

[Descriptions](MulticartsC.lean) · [Tests](MulticartsCTests.lean) · [Learn a board](../../../infra/nes_learn.py) · [Compare a board](../../../infra/nes_probe.py)

## What runs and how we know

A board with two or more witnesses is settled. A board with one witness is a
good guess, because an emulator can be wrong. The witnesses often disagree on
whether the reset button clears a latch. [The descriptions](MulticartsC.lean)
say what we chose.

| Number | Board | Witnesses | What stays open |
| ---: | --- | --- | --- |
| 175 | Kaiser KS-7022, 15-in-1 | [MAME][kaiser], Mesen, FCEUmm, Nestopia | Nothing but the reset button |
| 181 | Seicross, second version | The [page of 185](https://www.nesdev.org/wiki/INES_Mapper_185), FCEUmm | Whether bit 1 of the latch matters |
| 185 | CNROM with a keyed pattern ROM | [Wiki](https://www.nesdev.org/wiki/INES_Mapper_185) | It ran before |
| 214 | Super Gun 20-in-1 | [MAME][multigame], Mesen, FCEUmm, Nestopia | Writes from $9000 to $EFFF, which only MAME ignores |
| 217 | 500-in-1, 2000-in-1 | [MAME][multigame], Mesen, FCEUmm | Lines beyond 128 KiB of program and 64 KiB of patterns |
| 259 | F-15, 150-in-1 | [MAME][mmc3], Mesen, FCEUmm | Whether the board has RAM |
| 280 | 317 and A26-C, 124-in-1 | FCEUmm | Everything else |
| 421 | SC871115C | Mesen, FCEUmm | They agree on every bit |
| 428 | TF2740, 14-in-1 | [MAME][multigame], Mesen, FCEUmm | Register 2 with only one of its two bits set |
| 459 | VQ-168 | FCEUmm | Everything else |
| 462 | 971107-00G, 3-in-1 | FCEUmm, and the wiki names AOROM and UNROM | The order of the bits |
| 463 | YH810X1 | FCEUmm, and the wiki points to [mapper 176](https://www.nesdev.org/wiki/INES_Mapper_176) | The mode bits |
| 472 | FK-206 JG | FCEUmm, and the wiki points to [mapper 52](https://www.nesdev.org/wiki/INES_Mapper_052) | The missing lock |
| 476 | Croaky Karaoke | FCEUmm | The microphone |
| 531 | LittleCom PC-95 | [Traced by krzysiobal][pc95] | The speech chip and the keyboard. No emulator checked it |
| 532 | A Chinese Sangokushi II | [Read by NewRisingSun][san2], Mesen, FCEUmm | The Chinese text, which an emulator painted |
| 546 | 10-in-1 with Tenchi wo Kurau | FCEUmm | Lines A19 and A20 |

MAME's files are under the BSD-3-Clause license. We read them for facts and
wrote our own descriptions. Nobody read or disassembled the other emulators.

## Where emulators disagree

These three numbers stay out. No document tells us who is right.

| Number | What they agree on | Where they differ |
| ---: | --- | --- |
| 277 | The data of a write from $8000 up. Bits 0 to 3 hold the bank. Bit 3 selects an UNROM game (0) or an NROM game (1), where bit 0 clear means 32 KiB. Bit 5 locks the latch until reset. It starts at 8. | Bit 4 stacks the name tables. In FCEUmm it does so only for an NROM game. |
| 343 | Nothing | Mesen latches the inverted data of any write from $8000 up as a 16 KiB and an 8 KiB bank. FCEUmm has a register at $5000 for 128 KiB and another from $8000 up. The wiki mentions a board that steps with the reset button, and neither does that. |
| 420 | An MMC3 with registers at $6000, $6001 and $6003. In the first one, bit 7 selects 32 KiB banks from bits 1 to 3, and bit 5 limits a game to 128 KiB. The second selects the patterns. | Line A18 of a 32 KiB bank comes from bit 5 of $6003 in Mesen and of $6002 in FCEUmm. With bit 5 set in both $6000 and $6003, Mesen limits a game to 64 KiB and FCEUmm to 128 KiB. |

## What stays out

| Number | Why |
| ---: | --- |
| 98 | A plan for a homebrew board without final registers. |
| 169 | Yuxing cartridges. We found no page that describes their registers. Some old images of Contra 168-in-1 carry this number. They need 15. |
| 186 | The BIOS of the Study Box, a tape recorder for lessons. Its tapes are audio, and no image with this header exists. |
| 220 | A number for tests inside FCEUX. Images with it belong to other boards, and only their digests tell which. |
| 275, 276, 278 | Reserved for unknown games. |
| 279, 316, 317, 318 | The wiki gives the name of a circuit board or a game. We found no description, and Mesen, FCEUmm and Nestopia refuse them under their NES 2.0 and UNIF names. |
| 311 | A bad dump of a mapper 43 cartridge. |
| 440 | The Sonic REC-9388 computer. [A traced card](https://github.com/atsidaev/Sonic-REC-9388) is a plain ROM of 32 KiB. We found no description of the chipset that selects the cards. |
| 442 | The Golden Key cartridge. The one page with registers reads like notes from an emulator's source and names no origin, so we left it alone. |
| 479 | A tentative number for CoolX-Lite, without a description. |

## Check a board yourself

You need a trusted libretro library of the emulator and no game image. The
learner flips every bit of the registers that you name and prints what each
address line of the chips depends on.

```console
$ python3 infra/nes_learn.py 459 --core fceumm=LIBRARY --lines 8000:0-11
program A17, patterns A16
    A7
program A15 at $c000 $e000
    [A2 A5] 0 for 10
```

The lower two rows say that A15 is 0 only while A2 is 1 and A5 is 0. So a
clear A2 fixes the last bank. Then compare the description with the same
emulator on random writes.

```sh
python3 infra/nes_probe.py 175 214 217 259 280 421 428 459 462 463 472 476 546 \
  --core mesen=LIBRARY --core fceumm=LIBRARY --core nestopia=LIBRARY
```

Some differences in that report come from the emulators and not from the
board. FCEUmm reads 0 instead of the open bus where some boards have no RAM,
and it does the same on a plain MMC3. It also lets programs write to the
pattern ROM under numbers whose board has only pattern RAM.

[kaiser]: https://github.com/mamedev/mame/blob/a0748c32975b462af947cf19588c40a3b03acc77/src/devices/bus/nes/kaiser.cpp
[multigame]: https://github.com/mamedev/mame/blob/a0748c32975b462af947cf19588c40a3b03acc77/src/devices/bus/nes/multigame.cpp
[mmc3]: https://github.com/mamedev/mame/blob/a0748c32975b462af947cf19588c40a3b03acc77/src/devices/bus/nes/mmc3_clones.cpp
[pc95]: https://forums.nesdev.org/viewtopic.php?t=18077
[san2]: https://forums.nesdev.org/viewtopic.php?t=16465
