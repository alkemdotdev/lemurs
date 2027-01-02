import Lemurs.NES.Boards.ChineseASIC
import Lemurs.NES.Boards.Discrete
import Lemurs.NES.Boards.NamcoTaitoSunsoft

/-!
# Boards that the NESdev wiki names without their registers

The wiki says which cartridges use these numbers, but not how the boards work. Each
comment below names the evidence that fills the gap. There are five kinds.
[Evidence.md](Evidence.md) lists the numbers that still have none.

| Evidence | Numbers |
| --- | --- |
| MAME's description and the behavior of two or three other emulators | 175, 214, 217, 259, 428 |
| The behavior of Mesen and FCEUmm, which agree on every bit | 421 |
| The behavior of FCEUmm alone | 280, 459, 462, 463, 472, 476, 546 |
| A forum post by someone who studied the cartridge or the image | 531, 532 |
| The wiki's page of another number | 181 |

Nobody read the source of Mesen, FCEUmm or Nestopia for this. `infra/nes_learn.py` plays
its own cartridges on them, flips every bit of every register and prints which banks
answer. `infra/nes_probe.py` then compares the description with the emulator on random
writes. An emulator can be wrong, so a board with one witness is a good guess and no more.
MAME's files are BSD-3-Clause and serve as a source of facts.

Most of these multicarts have a power-on latch of zero. Reset clears it so that the menu
comes back, unless the comment says otherwise.
-/
namespace Lemurs.NES.Boards
open Syntax

namespace MulticartsC

private def ines (number : Nat) : String := s!"https://www.nesdev.org/wiki/INES_Mapper_{number}"
private def mame (file : String) : String :=
  "https://github.com/mamedev/mame/blob/a0748c32975b462af947cf19588c40a3b03acc77/" ++
  s!"src/devices/bus/nes/{file}.cpp"

/-! ## Boards that MAME describes -/

/-- Kaiser's 15-in-1. $A000 only prepares a bank. It takes effect when the CPU reads the low
byte of its reset vector, and that read already sees the new bank. So the menu writes the bank
and jumps through $FFFC.

MAME, Mesen, FCEUmm and Nestopia agree. They decode all address lines. After a reset MAME, Mesen
and Nestopia return to bank 0, and FCEUmm stays in the game. -/
def kaiser15 : Board where
  name := "Kaiser KS-7022"
  source := mame "kaiser"
  evidence := .emulators
  cpu := [workRam, prg 0x8000 14 (r 2), prg 0xc000 14 (r 2)]
  ppu := [chr 0 13 (r 2)]
  names := stackedIf (r 0)
  write := cases addr [(0x8000, [set 0 (data.bit 2)]), (0xa000, [set 1 (data &&& 0xf)])]
  read := [{ condition := addr.is 0xfffc, value := .peek .prg (romPlace [r 1, r 1])
             actions := [set 2 (r 1)] }]
  reset := clear [1, 2]

/-- Super Gun 20-in-1. The address picks one of four program and one of four pattern banks.

All four emulators agree on these lines. MAME ignores writes from $9000 to $EFFF, because a game
of the cartridge writes there by accident, and calls that its best guess. The other three latch
them, and so does this board. Mesen and Nestopia keep the latch on reset. -/
def superGun20 : Board where
  name := "Super Gun 20-in-1"
  source := mame "multigame"
  evidence := .emulators
  cpu := workRam :: halves ((r 0).bits 2 2) 0
  ppu := [chr 0 13 (r 0 &&& 3)]
  names := wiredNames
  write := onRom [set 0 addr]
  reset := clear [0]

/-- The 500-in-1 and the 2000-in-1. Four address lines pick 8 KiB of patterns, and the upper two
of them also pick 32 KiB of program.

Mesen and FCEUmm agree. MAME gives one more line to the program and one less to the patterns,
which looks the same up to 128 KiB of program and 64 KiB of patterns. Nestopia runs another board
under this number, an MMC3 with registers from $5000. Mesen keeps the latch on reset. -/
def cart500in1 : Board where
  name := "500-in-1"
  source := mame "multigame"
  evidence := .emulators
  cpu := [workRam, prg 0x8000 15 ((r 0).bits 2 2)]
  ppu := [chr 0 13 (r 0 &&& 0xf)]
  names := wiredNames
  write := onRom [set 0 addr]
  reset := clear [0]

/-- The 150-in-1 Unchained Melody. An MMC3 that has no say about the program. A register at $6000
picks 16 KiB that show twice, or 32 KiB from bank 8 up. It listens while $A001 enables the RAM,
even if that also protects it.

MAME, Mesen and FCEUmm agree, and all three start with the RAM disabled. In FCEUmm the board has
no RAM. Here the header decides, as in Mesen. Reset leaves the register alone in both emulators. -/
def f15 : Board :=
  let bank := r 11 &&& 0xf
  { mmc3 with
    name := "F-15", source := mame "mmc3_clones", evidence := .emulators
    cpu := MMC3.workWindow :: halves bank (bank.bit 3)
    power := mmc3.power ++ [set 10 0]
    write := when MMC3.ramOn [set 11 data] :: MMC3.write
    alwaysWork := false }

/-- The TF2740 and its relatives, for games without a program bank switch. Registers 1 and 2 are
at $6001 and $6002, repeated up to $7FFF, and register 0 takes the data of any write from $8000 up.
Bits 6 and 7 of register 2 hand one line each of the pattern bank to register 0. A read from $6000
to $7FFF shows two solder pads, which choose the number of games in the menu.

MAME, Mesen and FCEUmm agree except for two things. MAME hands over both lines at once, and
FCEUmm decodes only the first two addresses. -/
def tf2740 : Board where
  name := "TF2740"
  source := mame "multigame"
  evidence := .emulators
  cpu := halves ((r 1).bits 5 3) ((r 1).bit 4)
  ppu :=
    let taken := (r 2).bits 6 2
    [chr 0 13 ((r 1 &&& 7 &&& (taken ^^^ 7)) ||| (r 0 &&& taken))]
  names := stackedIf ((r 1).bit 3)
  write := [when inWork (cases (addr &&& 3) [(1, [set 1 data]), (2, [set 2 data])])
    (onRom [set 0 data])]
  read := [{ condition := inWork, value := (.openBus &&& 0xfc) ||| (Expr.pin .switches &&& 3) }]
  reset := clear [0, 1, 2]

/-! ## A board that two emulators agree on -/

/-- The J.Y. Company chip on the board SC871115C. $D003 selects 256 KiB or 512 KiB of program.
Its low two bits also select the patterns, and the lower of them joins the chip's own line A18. -/
def sc871115c : Board :=
  let block := JY.outer.bits 1 3
  { jyMulticart 421 "SC871115C"
      (fun n ↦ .pick (JY.outer.bit 2) (within 6 n (block >>> 1)) (within 5 n block))
      (fun n ↦ (n &&& 0x1ff) ||| (JY.outer &&& 3) <<< 8) with
    evidence := .emulators }

/-! ## Boards that only FCEUmm runs

Nothing else confirms these registers, except where a comment says so. FCEUmm gives work RAM only
to the last of them. -/

/-- The 124-in-1, on the boards 317 and A26-C. The address holds everything. Line A7 selects one
game of 16 KiB or 32 KiB and protects the pattern RAM. Without it bank 0 stays at $C000. -/
def a26c : Board where
  name := "A26-C"
  source := wiki 280
  evidence := .oneEmulator
  cpu :=
    let bank := (r 0).bits 2 5
    let wide := r 0 &&& 1
    [prg 0x8000 14 (halfBank bank wide 0),
     prg 0xc000 14 (.pick ((r 0).bit 7) (halfBank bank wide 1) 0)]
  ppu := [⟨0, 13, .bank .chr 0 ((r 0).bit 7).not⟩]
  names := stackedIf ((r 0).bit 1)
  write := onRom [set 0 addr]
  reset := clear [0]

/-- Kasheng's VQ-168. The address selects 32 KiB of program and 8 KiB of patterns. Line A2 clear
fixes the last 16 KiB of each 128 KiB at $C000, and line A3 clear shows the first 8 KiB of each
64 KiB of patterns. -/
def vq168 : Board where
  name := "VQ-168"
  source := wiki 459
  evidence := .oneEmulator
  cpu :=
    let bank := (r 0).bits 5 6 <<< 1
    [prg 0x8000 14 bank, prg 0xc000 14 (bank ||| .pick ((r 0).bit 2) 1 7)]
  ppu := [chr 0 13 ((r 0).bit 7 <<< 3 ||| .pick ((r 0).bit 3) ((r 0).wires [4, 1, 0]) 0)]
  names := stackedIf ((r 0).bit 8)
  write := onRom [set 0 addr]
  reset := clear [0]

/-- The 1998 3-in-1 (YH-325). The wiki says that it holds AOROM and UNROM games. The outer
register at $A000 to $BFFF picks the kind with bit 6. An UNROM game has 128 KiB and wired name
tables. An AOROM game has the second 256 KiB, and its own register picks the page. Reset clears
only the outer register. -/
def yh325 : Board :=
  let game := r 0
  let outer := r 1
  let wide := outer.bit 6
  let high := outer.bit 7 <<< 5
  let fixed := high ||| outer.bit 5 <<< 3
  let whole := high ||| 0x10 ||| (game &&& 7) <<< 1
  { name := "971107-00G", source := wiki 462, evidence := .oneEmulator
    cpu := [prg 0x8000 14 (.pick wide whole (fixed ||| (game &&& 7))),
      prg 0xc000 14 (.pick wide (whole ||| 1) (fixed ||| 7))]
    names := pickNames wide (single (game.bit 4)) (switchedNames (outer.bit 4))
    write := onRom [when ((addr >>> 13).is 5) [set 1 data] [set 0 data]]
    reset := clear [1] }

/-- The YH810X1. The wiki calls it mapper 176 without everything but NROM. It has the registers
$5xx0 to $5xx2 of that page, which answer if one address line is high. The solder pads choose the
line, A4 by default. Register 0 has the name tables and the switch to 16 KiB banks. -/
def yh810x1 : Board where
  name := "YH810X1"
  source := wiki 463
  evidence := .oneEmulator
  cpu := halves (r 1 &&& 0x7f) ((r 0).bit 2).not
  ppu := [chr 0 13 (r 2)]
  names := stackedIf (r 0 &&& 1)
  write := [when (((addr >>> 12).is 5).both ((addr >>> (Expr.pin .switches + 4)).bit 0))
    [.setAt 0 addr 4 data]]
  reset := clear [0, 1, 2]

/-- The FK-206 JG. The wiki calls it mapper 52 with other bits. An MMC3 game gets 128 KiB of
program. Its patterns are the first 256 KiB, or 128 KiB from the second. The register at $6000
needs no permission from $A001 and has no lock. There is no RAM. A read shows the register, with a
solder pad as bit 7. -/
def fk206 : Board :=
  let outer := r 11
  { mmc3 with
    name := "FK-206 JG", source := wiki 472, evidence := .oneEmulator
    cpu := prgSlots fun i ↦ within 4 (MMC3.prgLines i) (outer.bits 4 3)
    ppu := MMC3.chrWindows fun bank ↦
      .pick (outer.bit 5) (within 7 bank (2 ||| outer.bit 4)) (bank &&& 0xff)
    write := when inWork [set 11 data] :: MMC3.write
    read := [{ condition := inWork
               value := (outer &&& 0x7f) ||| ((Expr.pin .switches &&& 1) <<< 7) }]
    reset := clear [11]
    alwaysWork := false }

/-- The plug-and-play console Croaky Karaoke. $5000 selects the program bank. $5200 selects its
size and the name tables. Nobody has described how the console hears its microphone. -/
def croaky : Board where
  name := "Croaky Karaoke"
  source := wiki 476
  evidence := .oneEmulator
  cpu :=
    let bank := r 0
    let wide := (r 1).bit 2
    [prg 0x8000 14 (.pick wide (bank <<< 1) bank),
     prg 0xc000 14 (.pick wide (bank <<< 1 ||| 1) bank)]
  names := stackedIf (r 1 &&& 1)
  write := cases (addr &&& 0xf300) [(0x5000, [set 0 data]), (0x5200, [set 1 data])]
  reset := clear [0, 1]

/-- The 10-in-1 with Tenchi wo Kurau, a game of 256 KiB for the MMC1. The address of a write to
$80xx or $90xx selects a small game or hands the second 256 KiB to the MMC1, which sees every write
as well. Its pattern banks are not connected. Line A7 protects the pattern RAM. -/
def tenchi10 : Board :=
  let latch := r 7
  let own := latch.bit 4
  let small := latch &&& 0x6f
  let wide := latch.bit 5
  let bank := fun high ↦ Expr.pick own (0x10 ||| MMC1.prgBank high 0 0xf)
    (halfBank small wide (if high then 1 else 0))
  { MMC1.clone 546 "10-in-1 with an MMC1 game" bank (fun _ ↦ 0)
      [when ((addr &&& 0xef00).is 0x8000) [set 7 addr]] (reset := clear [7]) with
    evidence := .oneEmulator
    ppu := [⟨0, 13, .bank .chr 0 (latch.bit 7).not⟩] }

/-! ## Boards from the forum and from another page -/

/-- A second version of Seicross, whose check defeats the usual guess of mapper 185. The page of
that board lists the game with $21 as the value that hides the patterns and $20 as the one that
shows them. So submapper 4 fits. FCEUmm also opens the patterns while bit 0 is clear. -/
def seicross : Board := { cnromLocked (some 0) with source := ines 181 }

/-- The Korean Asder PC-95. An MMC3 without work RAM, and a logic chip that krzysiobal traced.
$4C00 and $4C01 hold line A19 of the program ROM for the windows at $8000 and $A000, whatever the
layout of the MMC3. Bit 7 of $4C03 says whether the speech chip is busy.

The speech chip takes its words one bit at a time from $4C04 to $4C07. Nobody knows its
sounds, so it stays silent here and is always ready. The menu also wants the keyboard of the
console at $4900 to $491F, which this board does not supply.
https://forums.nesdev.org/viewtopic.php?t=18077 -/
def littleCom : Board :=
  let port := addr &&& 0xfd07
  { mmc3 with
    name := "LittleCom PC-95", source := "https://forums.nesdev.org/viewtopic.php?t=18077"
    cpu := prgSlots fun i ↦ within 6 (MMC3.prgLines i) (if i < 2 then r (11 + i) else 1)
    write := cases port [(0x4c00, [set 11 (data.bit 6)]), (0x4c01, [set 12 (data.bit 6)])] ++
      MMC3.write
    read := [{ condition := port.is 0x4c03, value := .openBus &&& 0x7f }]
    alwaysWork := false }

/-- A Chinese Sangokushi II. NewRisingSun found that it is mapper 19, and that the
emulator VirtuaNES paints the Chinese text over the picture. No board does that, so here the game
runs without the text. https://forums.nesdev.org/viewtopic.php?t=16465 -/
def erSan : Board :=
  { namco163 0 with
    name := "Namco 163 for a game with painted text"
    source := "https://forums.nesdev.org/viewtopic.php?t=16465" }

end MulticartsC

open MulticartsC in
def MulticartsC.boards : List Entry := [
  { mapper := 175, board := kaiser15 }, { mapper := 181, board := seicross },
  { mapper := 214, board := superGun20 },
  { mapper := 217, board := cart500in1 }, { mapper := 259, board := f15 },
  { mapper := 280, board := a26c }, { mapper := 421, board := sc871115c },
  { mapper := 428, board := tf2740 }, { mapper := 459, board := vq168 },
  { mapper := 462, board := yh325 }, { mapper := 463, board := yh810x1 },
  { mapper := 472, board := fk206 }, { mapper := 476, board := croaky },
  { mapper := 531, board := littleCom }, { mapper := 532, board := erSan },
  { mapper := 546, board := tenchi10 }]

end Lemurs.NES.Boards
