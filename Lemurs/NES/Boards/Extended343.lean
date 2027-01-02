import Lemurs.NES.Boards.ChineseASIC
import Lemurs.NES.Boards.Discrete
import Lemurs.NES.Boards.Extended343More
import Lemurs.NES.Boards.Homebrew
import Lemurs.NES.Boards.Konami
import Lemurs.NES.Boards.MMC3Licensed

/-!
# NES 2.0 mappers 343 to 421

Most of these boards wire an outer register around a clone of a known chip. The plain
latches are in `Extended343More.lean`.

Registers 0 to 10 belong to an MMC3, as in `Nintendo.lean`, and 11 to 15 to the outer logic.
Mapper 351 also has a VRC4 from 16 and an MMC1 from 34. The boards around one of those follow
`Konami.lean` and `Discrete.lean` and keep their own registers above the chip's. Reset clears the
outer registers. Most pages only give their value at power-on.

342 is in `Homebrew.lean`. These numbers have no entry. 343, 420 and 421 have no
description. 355 needs a model of its PIC16C54 microcontroller, which raises the
interrupts. 405, 407, 408 and 419 belong to enhanced consoles.
-/
namespace Lemurs.NES.Boards
open Syntax
namespace Extended343

/-! ## MMC3 clones -/

open MMC3 (prgLines prgDirect chrBank ramWrite)

/-- Each game has 128 KiB. Mode M runs NROM games from bank register 6. Pad S
switches the ROM off, by which the menu tells its variants apart. -/
def gn26 : Board :=
  let game := (r 11).bits 0 2
  let bank := fun i ↦
    .pick ((r 11).bit 2) ((prgLines 0 &&& 0xe) ||| (i % 2 : Nat)) (prgLines i &&& 0xf) ||| game <<< 4
  { MMC3.clone 344 "GN-26" bank
      (fun i ↦ .pick ((r 11).bit 1) ((chrBank i &&& 0x7f) ||| (r 11).bit 0 <<< 7) (chrBank i) |||
        (r 11).bit 1 <<< 8) [when MMC3.ramOn [set 11 (addr &&& 0xf)]] with
    cpu := MMC3.workWindow ::
      prgSlots bank (closed := ((r 11).bit 3).both ((Expr.pin .switches).bit 0)) }

/-- MMC3 games next to AxROM games, all with pattern RAM. -/
def l6in1 : Board :=
  let game := (r 11).bits 6 2 <<< 4
  { MMC3.clone 345 "New Star 6-in-1"
      (fun i ↦ .pick ((r 11).bits 2 2) (prgLines i &&& 0xf) ((r 11).bits 0 2 <<< 2 ||| i) ||| game)
      chrBank [when ramWrite [set 11 data]] with
    names := pickNames ((r 11).bit 5) (single ((r 11).bit 4)) (switchedNames (r 9)) }

/-- Four 128 KiB games. The last one sees its banks like a GNROM. -/
def bmc830118 : Board :=
  let game := (r 11).bits 2 2
  MMC3.clone 348 "830118C"
    (fun i ↦ (.pick (game.is 3) (prgDirect i) (prgLines i) &&& 0xf) ||| game <<< 4)
    (fun i ↦ (chrBank i &&& 0x7f) ||| game <<< 7) [when ramWrite [set 11 data]]

/-- Four games share a clone whose pattern line A17 does another job in each.
It can choose name tables, pattern RAM or the program half. For the program the line
follows the first pattern bank, because a program window cannot watch the PPU. -/
def smFamily : Board :=
  let game := r 11
  let line := (chrBank 0).bit 7
  { MMC3.clone 353 "81-03-05-C"
      (fun i ↦ .pick ((game.is 2).either ((game.is 3).both line.not))
        ((prgLines i &&& 0xf) ||| Expr.pick (game.bit 0) (i / 2 : Nat) line <<< 4)
        (prgLines i &&& 0x1f) ||| game <<< 5)
      chrBank
      -- The page asks for more address bits than $8080. All of them count here.
      [when ((addr &&& 0x9fff).is 0x8080) [set 11 (addr.bits 13 2)]] with
    ppu := (List.range 8).map fun i ↦ ⟨0x400 * i, 10,
      .pick ((game.is 2).both ((chrBank i).bit 7)) (.bank .chrRam i)
        (.bank .chr ((chrBank i &&& 0x7f) ||| game <<< 7))⟩
    names := pickNames game (switchedNames (r 9))
      ((List.range 4).map fun i ↦ page ((chrBank i).bit 7)) }

/-! The GA23C of mapper 45 has four outer registers that take turns at $6000. Registers
11 to 14 hold them. These boards use its lines for other things. -/

def ga23cPrg (i : Nat) : Expr := (prgLines i &&& (r 14 ^^^ 0x3f) &&& 0x3f) ||| r 12

/-- The low nibble of the third register says how many bank lines pass. -/
def ga23cChr (i : Nat) : Expr := (chrBank i &&& ((0xff : Expr) >>> (15 - (r 13 &&& 0xf)))) ||| r 11

/-- `high` holds the pattern lines from A18 up. -/
def ga23c (number : Nat) (name : String) (prgAt : Nat → Expr) (high : Expr)
    (ram closed : Expr := 0) : Board :=
  { MMC3Licensed.ga23c with
    name, source := wiki number
    cpu := MMC3.workWindow :: prgSlots prgAt closed
    ppu := chrSlots (fun i ↦ ga23cChr i ||| high <<< 8) ram
    read := [] }

/-- Six Rockman games with pattern ROM or RAM. Bit 6 of the third register replaces the
console's name tables with four on the cartridge. -/
def jy208 : Board := { ga23c 356 "JY-208" ga23cPrg ((r 13).bit 4) ((r 13).bit 5).not with
  names := pickNames ((r 13).bit 6) ((List.range 4).map fun (i : Nat) ↦ .bank .inner i)
    (pickNames (r 9) sideBySide stacked)
  innerBytes := 4096 }

/-- The high lines that two later GA23C boards keep: pattern A18 and then A20 up. -/
def sfcHigh : Expr := (r 13).bit 4 ||| (r 13).bits 6 2 <<< 2

/-- A Rockman board where bit 5 of the third register selects pattern RAM. -/
def sfc12 : Board := ga23c 372 "SFC-12" (fun i ↦ ga23cPrg i ||| (r 13).bits 6 2 <<< 8) sfcHigh
  ((r 13).bit 5)

/-- Here the same bit holds the clone's A14 low for GNROM games. -/
def sfc13 : Board := ga23c 373 "SFC-13"
  (fun i ↦ .pick ((r 13).bit 5) ((ga23cPrg (i % 2) &&& 0xfd) ||| (i &&& 2 : Nat)) (ga23cPrg i) |||
    (r 13).bits 6 2 <<< 8) sfcHigh

/-- Two solder pads choose the register bits for program lines A18 and A19. A
third one lets bit 7 switch the ROM off. The menu finds out which pads are set. -/
def kc885 : Board := ga23c 401 "KC885"
  (fun i ↦ (prgLines i &&& (r 14 ^^^ 0x1f) &&& 0x1f) ||| (r 12 &&& 0x1f) |||
    Expr.pick ((Expr.pin .switches).bit 0) ((r 12).bit 6) ((r 13).bit 5) <<< 5 |||
    Expr.pick ((Expr.pin .switches).bit 1) ((r 12).bit 5) ((r 13).bit 6) <<< 6)
  ((r 13).bits 4 4) 0 (((r 12).bit 7).both ((Expr.pin .switches).bit 2))

/-- Bit 6 of the third register selects pattern RAM. -/
def jy302 : Board := ga23c 410 "JY-302" ga23cPrg ((r 13).bits 4 2) ((r 13).bit 6)

/-- The high nibble picks one of sixteen 128 KiB games. -/
def yy841101 : Board := MMC3.clone 361 "YY841101C"
  (fun i ↦ (prgLines i &&& 0xf) ||| (r 11 &&& 0xf0))
  (fun i ↦ (chrBank i &&& 0x7f) ||| r 11 >>> 4 <<< 7)
  [when ((addr >>> 12).is 7) [set 11 data]]

/-- Bit 5 forces line A17 low for 128 KiB games. -/
def jy830832 : Board :=
  let small := (r 11).bit 5
  MMC3.clone 364 "JY830832C"
    (fun i ↦ .pick small (prgLines i &&& 0xf) (prgLines i &&& 0x1f) ||| (r 11).bit 6 <<< 5)
    (fun i ↦ .pick small (chrBank i &&& 0x7f) (chrBank i) ||| (r 11).bit 4 <<< 8)
    [when inWork [set 11 data]]

/-- The address of a write at $6000 picks the game. Bit 7 locks it, because the
games use the RAM at the same place. -/
def gn45 : Board := MMC3.clone 366 "GN-45"
  (fun i ↦ (prgLines i &&& 0xf) ||| (r 11 &&& 0x70))
  (fun i ↦ (chrBank i &&& 0x7f) ||| (r 11).bits 4 3 <<< 7)
  [when (inWork.both ((r 11).bit 7).not) [set 11 (addr &&& 0xf0)]]

/-- Mapper 205 with its register on the address lines. -/
def multicart367 : Board :=
  { MMC3Licensed.jc016 with
    name := "7-in-1 (mapper 205 by address)", source := wiki 367
    write := when ramWrite [set 11 (addr &&& 3)] :: MMC3.write }

/-- Every cartridge version of Super Mario Bros. on one board. The page lists five
values of the register. The Japanese second part runs on mapper 40 with a 13-bit
counter, whose top bit drives the interrupt pin. The page puts the first part at
8 KiB bank 1, but only 32 KiB bank 1 leaves the other games alone. -/
def n49c300 : Board :=
  let mode := fun (v : Nat) ↦ (r 11).is v
  let disk := mode 0x13
  let scan := (mode 0x37).either (mode 0xff)
  let bank := fun (i : Nat) ↦ .pick (mode 0xff) ((prgLines i &&& 0x1f) ||| 0x20) <|
    .pick (mode 0x37) ((prgLines i &&& 0xf) ||| 0x10) <|
    .pick disk (match i with | 0 => 12 | 1 => 13 | 2 => 8 ||| (r 12 &&& 7) | _ => 15)
      ((r 11).bit 0 <<< 2 ||| i)
  { MMC3.clone 369 "N49C-300" bank
      (fun i ↦ .pick (mode 0xff) (chrBank i ||| 0x100) <|
        .pick (mode 0x37) ((chrBank i &&& 0x7f) ||| 0x80) <|
        .pick disk (0x18 ||| i) ((r 11).bit 0 <<< 3 ||| i)) [] with
    cpu := ⟨0x6000, 13, .pick disk (.bank .prg 14)
      (.pick ((r 10).bit 7) (.bank .work 0) .nothing)⟩ :: prgSlots bank
    reset := clear [11, 12, 13, 14]
    write := [when ((addr &&& 0xc100).is 0x4100) [set 11 data],
        .when scan MMC3.write [when disk (onRom (cases (addr >>> 13) [
          (4, clear [13, 14]), (5, [set 13 1]), (7, [set 12 data])]))]]
    tick := [when (r 13) [set 14 ((r 14 + 1) &&& 0x1fff)]]
    irq := (r 14).bit 12 }

/-- The address picks the game. Bits 2 and 5 let one more line of the clone pass the mask.
One setting takes the name tables from the pattern banks, like a TLSROM. Two menus differ
by a solder pad. -/
def f600 : Board :=
  { MMC3.clone 370 "F600"
      (fun i ↦ (prgLines i &&& .pick ((r 11).bit 5) 0x1f 0xf) ||| (r 11).bits 3 3 <<< 4)
      (fun i ↦ (chrBank i &&& .pick ((r 11).bit 2) 0xff 0x7f) ||| (r 11).bits 0 3 <<< 7)
      [when ((addr >>> 12).is 5) [set 11 (addr &&& 0x3f)]] with
    names := pickNames ((r 11 &&& 7).is 1)
      ((List.range 4).map fun i ↦ page ((chrBank i).bit 7)) (switchedNames (r 9))
    read := [{ condition := (addr >>> 12).is 5
               value := (Expr.pin .switches).bit 0 <<< 7 ||| (.openBus &&& 0x7f) }] }

/-- Two registers at $7000. The first can replace the clone's program banks by
NROM banks. -/
def yy841155 : Board :=
  let high := (r 11).bit 6 <<< 3 ||| (r 12).bit 0 <<< 4
  MMC3.clone 376 "YY841155C"
    (fun i ↦ .pick ((r 11).bit 7)
      (.pick ((r 11).bit 5) ((r 11).bits 1 2 <<< 2 ||| i) ((r 11).bits 0 3 <<< 1 ||| (i % 2 : Nat)))
      (prgLines i &&& 0xf) ||| high <<< 1)
    (fun i ↦ (chrBank i &&& 0x7f) ||| high <<< 4)
    (cases (addr &&& 0xf001) [(0x7000, [set 11 data]), (0x7001, [set 12 data])]) [11, 12]

/-- Eight games of 128 KiB with 128 KiB of patterns each. The page says 256 KiB of program,
but it contrasts the board with mapper 267, which already has 256 KiB. FCEUmm and Mesen
use 128 KiB. -/
def jy111 : Board := MMC3.clone 377 "JY-111"
  (fun i ↦ (prgLines i &&& 0xf) ||| (r 11).wires [5, 2, 1] <<< 4)
  (fun i ↦ (chrBank i &&& 0x7f) ||| (r 11).wires [5, 2, 1] <<< 7) [when inWork [set 11 data]]

/-- A logic chip next to the clone sets lines A15, A17 and A18 on a write and
copies the clone's A16 on a read below $C000, which already sees the new line. Its
lines also choose how many of the clone's bits pass. Setting 3 swaps the two halves and
shows ROM at $6000. -/
def yy840708 : Board :=
  let game := r 13
  let first := fun (bank line : Expr) ↦ .pick line ((bank &&& 7) ||| 8) ((bank &&& 3) ||| r 11 <<< 2)
  let pass := fun (i : Nat) ↦ .pick (game.is 3) (prgLines (i ^^^ 2) &&& 0xf ||| 0x30) <|
    .pick game ((prgLines i &&& 0xf) ||| game <<< 4) (first (prgLines i) (r 12))
  { MMC3.clone 383 "YY840708C" pass (fun i ↦ (chrBank i &&& 0x7f) ||| game <<< 7)
      [when ((addr &&& 0x8100).is 0x8100) [set 11 (addr.bit 13), set 13 (addr.bits 4 2)]]
      [11, 12, 13] with
    cpu := ⟨0x6000, 13, .pick (game.is 3) (.bank .prg ((prgLines 3 &&& 0xb) ||| 0x30)) .nothing⟩ ::
      prgSlots pass
    read :=
      let bank := Expr.pick (addr.bit 13) (prgLines 1) (prgLines 0)
      [{ condition := game.not.both ((addr >>> 14).is 2)
         value := .peek .prg (first bank (bank.bit 3) <<< 13 ||| (addr &&& 0x1fff))
         actions := [set 12 (bank.bit 3)] }] }

/-- Data and one address line form the register. Games of 128 KiB or 256 KiB run
with the clone's banks or like a GNROM. -/
def bs110 : Board :=
  let small := (r 11).bit 3
  let inner := fun (i : Nat) ↦ .pick ((r 11).bit 5)
    (.pick ((r 11).bit 2) (prgDirect i) (prgLines (i % 2))) (prgLines i)
  MMC3.clone 391 "BS-110"
    (fun i ↦ .pick small ((inner i &&& 0xf) ||| (r 11).bits 0 2 <<< 4)
      ((inner i &&& 0x1f) ||| (r 11).bit 1 <<< 5))
    (fun i ↦ .pick ((r 11).bit 6) ((chrBank i &&& 0x7f) ||| (r 11).bit 4 <<< 7) (chrBank i) |||
      (r 11).bit 8 <<< 8)
    [when (ramWrite.both ((r 11).bit 7).not) [set 11 (data ||| addr.bit 8 <<< 8)]]

/-- The menu has its own ROM after the first 1 MiB and draws with pattern RAM.
Leaving it locks the choice of a 128 KiB game. -/
def b00202650 : Board :=
  let game := (r 11).bit 4
  let tile := fun i ↦ (chrBank i &&& 0x7f) ||| (r 11).bits 0 3 <<< 7
  { MMC3.clone 392 "00202650"
      (fun i ↦ .pick game ((prgLines i &&& 0xf) ||| (r 11).bits 0 3 <<< 4) (0x80 ||| i)) tile
      [when (inWork.both game.not) [set 11 data]] with
    ppu := chrSlots tile (ram := game.not) }

/-- The address picks a 128 KiB game and one of three kinds of program banks. The page
gives all eight pattern lines to the clone and leaves the higher ones open. FCEUmm and
Mesen connect them to the game number. -/
def bmc820720 : Board :=
  let mode := (r 11).bits 4 2
  let tile := fun i ↦ chrBank i ||| (r 11).bits 0 3 <<< 8
  { MMC3.clone 393 "820720C"
    (fun i ↦ .pick (mode.bit 1)
      (.pick (mode.bit 0) ((if i < 2 then r 12 &&& 7 else 7) <<< 1 ||| (i % 2 : Nat))
        ((r 6 &&& 0xc) ||| i))
      (prgLines i &&& 0xf) ||| (r 11).bits 0 3 <<< 4)
    tile (when ramWrite [set 11 addr] :: onRom [set 12 data]) [11, 12] with
    ppu := chrSlots tile (ram := (r 11).bit 3) }

/-- Two outer registers, each with bits that replace line A17 of the clone. -/
def realtec8210 : Board := MMC3.clone 395 "Realtec 8210"
  (fun i ↦ .pick ((r 12).bit 3) ((prgLines i &&& 0xf) ||| (r 12).bit 0 <<< 4) (prgLines i &&& 0x1f) |||
    (r 11).bits 4 2 <<< 5 ||| (r 11).bit 3 <<< 7)
  (fun i ↦ .pick ((r 12).bit 6) ((chrBank i &&& 0x7f) ||| (r 12).bit 4 <<< 7) (chrBank i) |||
    (r 11).bits 4 2 <<< 8 ||| (r 12).bit 5 <<< 10)
  [when (ramWrite.both ((r 12).bit 7).not) [when (addr.bit 4) [set 12 data] [set 11 data]]] [11, 12]

/-- Registers 11 and 12 start with bit 7 set, as the chip powers on. -/
def a88s : Board :=
  let inner := fun (i : Nat) ↦ .pick ((r 11).bit 6)
    ((r 11).bit 2 <<< 3 ||| (r 11).bit 3 <<< 2 ||| (i % 2 : Nat) |||
      .pick ((r 11).bit 1) (i &&& 2 : Nat) ((r 11).bit 0 <<< 1)) (prgLines i &&& 0xf)
  let wide := (r 12).bit 1
  let b := MMC3.clone 411 "A88S-1"
    (fun i ↦ inner i ||| Expr.pick wide ((prgLines i).bit 4) ((r 12).bit 3) <<< 4 |||
      (r 12).bit 6 <<< 5)
    (fun i ↦ (chrBank i &&& 0x7f) ||| Expr.pick wide ((chrBank i).bit 7) ((r 12).bit 2) <<< 7 |||
      (r 11).bit 4 <<< 8)
    (cases (addr &&& 0xf001) [(0x5000, [set 11 data]), (0x5001, [set 12 data])]) []
  let start := [set 11 0x80, set 12 0x82]
  { b with power := b.power ++ start, reset := start }

/-- Three registers behind $A001. The last one replaces the clone's banks by NROM
banks. -/
def hengge : Board :=
  let nrom := (r 13).bit 1
  MMC3.clone 412 "Intellivision 10-in-1"
    (fun i ↦ .pick nrom
      ((r 13).bits 4 4 <<< 2 ||| .pick ((r 13).bit 2) i ((r 13).bit 3 <<< 1 ||| (i % 2 : Nat)))
      ((prgLines i &&& 0xf) ||| Expr.pick ((r 12).bit 4) ((r 12).bit 6) ((prgLines i).bit 4) <<< 4 |||
        Expr.pick ((r 12).bit 1) ((r 12).bit 2) ((prgLines i).bit 5) <<< 5))
    (fun i ↦ .pick nrom ((r 11).bits 2 6 <<< 3 ||| i)
      ((chrBank i &&& 0x7f) ||| Expr.pick ((r 12).bit 5) ((r 12).bit 7) ((chrBank i).bit 7) <<< 7 |||
        (r 12).bit 3 <<< 8))
    [when ramWrite (cases (addr &&& 0xe003) [(0x6000, [set 11 data]),
      (0x6001, [when ((r 12).bit 0).not [set 12 data]]), (0x6002, [set 13 data])])] [11, 12, 13]

/-! ### A homebrew game that saves to its own program ROM -/

/-- An MMC3 with other address wires and a flash chip, an AM29F040 by AMD or an MX29F040 by
Macronix. The cartridge with 60 pins uses line A1 instead of A0. The one with 72 pins swaps $8000
and $E000. -/
def haradius (maker : Nat) (swapped : Bool) : Board :=
  let flash : Flash := { step := 11, maker, device := 0xa4, sector := 16, lines := 0x7ff }
  let port := addr.wires [14, 13, if swapped then 0 else 1]
  { mmc3 with
    name := "Haradius Zero", source := wiki 406
    cpu := MMC3.workWindow :: (List.range 4).map fun i ↦
      flash.window (0x8000 + 0x2000 * i) 13 (MMC3.prgBank i)
    power := mmc3.power ++ flash.power
    write := onRom (flash.write (romPlace ((List.range 4).map MMC3.prgBank)) ++ MMC3.send
      (if swapped then .pick ((port.bit 2).is (port.bit 1)) (port ^^^ 6) port else port) data)
    -- The numbers of the maker and the device, then 0 for a sector without protection.
    innerBytes := 4 }

/-! ## VRC4 and MMC1 clones -/

/-- The two highest pattern lines also pick the 128 KiB of program. They would
move while the PPU draws if the banks disagreed. This follows the first one. The
register at $F003 only acknowledges. -/
def b830506 : Board := VRC24.clone (vrc4 ⟨[0], [1]⟩ (copies := false)) 362 "830506C"
  (fun i ↦ within 4 (VRC24.prgLines i) ((VRC24.chrBank 0).bits 7 2)) (VRC24.chrBank ·)

/-- A game register lies over the second 2 KiB of work RAM and can be locked. -/
def l1a16 : Board := VRC24.clone (vrc4 ⟨[2], [3]⟩) 384 "L1A16"
  (fun i ↦ within 4 (VRC24.prgLines i) (r 18 &&& 7)) (fun i ↦ within 7 (VRC24.chrBank i) (r 18 &&& 7))
  [when (((addr >>> 11).is 0xd).both ((r 18).bit 3).not) [set 18 data]]
  [⟨0x6000, 12, .pick ((r 3).bit 0) (.bank .work 0) .nothing⟩]

/-- World Hero next to four CNROM games. The address of every write above $8000
also sets the outer register. CNROM games bank through the clone's pattern
registers, and the program follows the first one. -/
def yy840820 : Board :=
  let old := (r 18).bit 7
  let half := (r 18).bit 6
  { VRC24.clone (vrc4 ⟨[0], [1]⟩) 398 "YY840820C"
      (fun i ↦ .pick old (0x10 ||| half <<< 3 ||| (VRC24.chrBank 0).bit 2 <<< 2 ||| i)
        (VRC24.prgLines i &&& 0xf))
      (fun i ↦ .pick old (0x200 ||| half <<< 6 ||| (VRC24.chrBank i &&& 7) <<< 3 ||| i)
        (VRC24.chrBank i)) (onRom [set 18 addr]) with
    power := [set 18 0xc0], reset := [set 18 0xc0] }

/-- Each press of reset starts the next of four 128 KiB games. -/
def jy022 : Board := MMC1.clone 374 "JY-022"
  (fun high ↦ within 3 (MMC1.prgBank high 0 7) (r 6)) (fun high ↦ within 5 (MMC1.chrBank high) (r 6))
  [] (set 6 ((r 6 + 1) &&& 3) :: MMC1.power)

/-- An outer register picks 128 KiB, or 256 KiB of program. -/
def jy012005 : Board := MMC1.clone 404 "JY012005"
  (fun high ↦ let bank := MMC1.prgBank high 0 0xf
    .pick ((r 6).bit 6) (within 3 bank ((r 6).bits 0 3)) (within 4 bank ((r 6).bits 1 2)))
  (fun high ↦ within 5 (MMC1.chrBank high) ((r 6).bits 0 3))
  [when (inWork.both ((r 6).bit 7).not) [set 6 data]] (set 6 0 :: MMC1.power)

/-! ## J.Y. Company's chip with other outer wires -/

def yy860606 : Board := jyMulticart 358 "YY860606C" (within 5 · (JY.outer.bits 1 2)) (jyPatterns 0 2)

def yy860729 : Board :=
  jyMulticart 386 "YY860729C" (within 5 · (JY.outer.wires [3, 1])) (jyPatterns 0 2)

def yy850735 : Board :=
  jyMulticart 387 "YY850735C" (within 4 · (JY.outer.wires [3, 1])) (jyPatterns 0 2)

def yy841145 : Board :=
  jyMulticart 388 "YY841145C" (within 5 · (JY.outer.bits 2 2)) (jyPatterns 0 1) (romNames := false)

def jy082 : Board :=
  jyMulticart 397 "JY-082" (within 5 · (JY.outer.bits 1 2)) (within 7 · (JY.outer.bits 0 3))

/-! ## Boards that turn into several chips -/

/-- Realtec's board runs as a J.Y. Company chip or as an MMC3, whose program banks a BNROM
mode can replace. Both chips share registers 0 to 10, because a game only ever talks to
one, and the J.Y. chip starts with its banks at 0. Register 33 holds the mode and 34 the
outer bank. `own` gives pattern line A18 its own bit. -/
def hsk007 (own : Bool) : Board :=
  let (mode, outer) := (r 33, r 34)
  let high := mode.bits 0 2
  let chrHigh := if own then mode.bit 2 ||| mode.bit 1 <<< 1 else high
  let chip := jyMulticart 394 "HSK007" (within 5 · high) (within 8 · chrHigh)
  let bank := fun (i : Nat) ↦ .pick (mode.bit 3)
    ((prgLines i &&& 0xf) ||| Expr.pick (outer.bit 4) (prgLines i &&& 0x10) (outer.bit 3 <<< 4))
    (outer.bits 1 3 <<< 2 ||| i) ||| high <<< 5
  let tile := fun (i : Nat) ↦
    (chrBank i &&& 0x7f) ||| Expr.pick (outer.bit 7) ((chrBank i).bit 7) (outer.bit 6) <<< 7 |||
      chrHigh <<< 8
  let either := fun (a b : List Window) ↦
    List.zipWith (fun a b ↦ { a with source := .pick (mode.bit 4) a.source b.source }) a b
  let start := [set 33 0xf, set 34 0x90]
  { chip with
    cpu := either chip.cpu (MMC3.workWindow :: prgSlots bank)
    ppu := either chip.ppu (chrSlots tile)
    names := pickNames (mode.bit 4) chip.names (switchedNames (r 9))
    power := MMC3.power ++ start
    reset := start ++ chip.reset
    write := cases (addr &&& 0xf80f) [
        (0x5009, [when ((data.bit 4).both (mode.bit 4).not) (clear (List.range 12)), set 33 data]),
        (0x500b, [set 34 data])]
      [.when (mode.bit 4) chip.write MMC3.write]
    parts := [.a12Counter] }

/-- Techline's chip runs as an MMC3, an MMC1 or a VRC4. Register 11 holds the
pattern base and the kind of chip, 12 the program base and 13 the bank sizes. A base
only fills the lines above the chosen size. In pattern RAM mode the pattern ROM follows
the program ROM. Games of 8 KiB also use bit 1 of the program base, which the page
leaves out. -/
def techline : Board :=
  let mmc1 := (r 11 &&& 3).is 2
  let vrc4 := (r 11 &&& 3).is 3
  let nrom := (r 13).bit 4
  let ram := (r 13).bit 0
  let total := Expr.banks .prg 13
  let inside := fun (inner outer size : Expr) ↦ (inner &&& size) ||| (outer &&& (size ^^^ 0x1ff))
  let bank := fun (i : Nat) ↦ inside
    (.pick nrom i (.pick vrc4 (VRC24.prgLines i 16)
      (.pick mmc1 (within 1 i (MMC1.prgBank (i ≥ 2) 0 0xf 34)) (prgLines i))))
    (r 12 >>> 1)
    (.pick nrom (.pick ((r 13).bit 3) 0 (.pick ((r 13).bit 2) 1 3)) (.pick ((r 13).bit 2) 0xf 0x1f))
  let tile := fun (i : Nat) ↦ inside
    (.pick ((r 13).bit 6) i (.pick vrc4 (VRC24.chrBank i 16)
      (.pick mmc1 (within 2 i (MMC1.chrBank (i ≥ 4) 34)) (chrBank i))))
    ((r 11).bits 2 6 <<< 3)
    (.pick ((r 13).bit 6) 7 (.pick ((r 13).bit 5) 0x7f (.pick nrom 0x1f 0xff)))
  { name := "Techline XB"
    source := wiki 351
    cpu := ⟨0x6000, 13, .pick ((r 11).bit 1) (.bank .work 0) (MMC3.workWindow.source)⟩ ::
      (List.range 4).map fun i ↦ ⟨0x8000 + 0x2000 * i, 13,
        .pick (ram.both ((bank i).atLeast total)) (.bank .chr (bank i - total)) (.bank .prg (bank
        i))⟩
    ppu := chrSlots tile ram
    names := pickNames vrc4 (arranged (r 18)) (pickNames mmc1 (MMC1.names 34) (switchedNames (r 9)))
    power := MMC3.power ++ MMC1.power 34
    reset := clear [11, 12, 13, 29, 32]
    write := cases (addr &&& 0xf003) [(0x5000, [set 11 data]), (0x5001, [set 12 data]),
        (0x5002, [set 13 data])] ++
      -- NROM games from disks set the mirroring like the disk system.
      [when ((addr.is 0x4025).both nrom) [set 9 (data.bit 3).not, set 18 (data.bit 3),
        set 35 ((r 35 &&& 0x1c) ||| 2 ||| data.bit 3)],
      .when vrc4 (VRC24.write4 (.pick (addr.bit 11) (addr.wires [2, 3]) (addr.wires [3, 2])) 16)
        [.when mmc1 (MMC1.port 34) MMC3.write]]
    tick := VRCIrq.tick 28
    irq := VRCIrq.pending 28
    parts := [.a12Counter] }

/-- Registers 0 to 3 hold the program banks, 4 to 7 the modes at $9000 and 8 to 15
the pattern banks. The counter counts scanlines like an MMC3 or CPU cycles in
register 16. Bit 2 of register 17 ties it to the writes that set it. The page does
not say what acknowledges an interrupt. Here every disabling write does. -/
def sb5013 : Board :=
  let scan := (r 17).bit 1
  let auto := (r 17).bit 2
  let bank := fun (e : Expr) ↦ (e &&& (0x3f ^^^ (r 5).wires [0, 1] <<< 4)) ||| (r 4).bits 3 3 <<< 4
  let enable := fun (on : Expr) ↦
    [.when on [set 18 1, .when scan (MMC3.counter 3) (MMC3.counter 2)]
      (set 18 0 :: set 19 0 :: MMC3.counter 2)]
  { name := "SB-5013"
    source := wiki 359
    cpu := [prg 0x6000 13 (bank (r 3)), prg 0x8000 13 (bank (r 0)), prg 0xa000 13 (bank (r 1)),
      prg 0xc000 13 (bank (r 2)), prg 0xe000 13 (bank 0x3f)]
    ppu := chrSlots (fun i ↦ (r (8 + i) &&& .pick ((r 5).bit 6) 0xff 0x7f) ||| (r 7 &&& 3) <<< 7)
      (Expr.pin .chrRom).not
    names := arranged (r 6)
    reset := clear [4, 5, 7, 18, 19]
    write := onRom (cases (addr >>> 12) [
      (8, [.setAt 0 addr 4 data]), (9, [.setAt 4 addr 4 data]),
      (0xa, [.setAt 8 addr 4 data]), (0xb, [.setAt 12 addr 4 data]),
      (0xc, cases (addr &&& 3) [
        (0, set 16 ((r 16).withBits 0 8 data) :: MMC3.counter 1 ++ [when auto (enable 0)]),
        (1, set 16 ((r 16).withBits 8 8 data) :: MMC3.counter 0 ++ [when auto (enable 1)]),
        (2, set 17 data :: enable (data.bit 0)), (3, [when auto.not (enable (data.bit 0))])])])
    tick := [when ((r 18).both scan.not) [when (r 16) [set 16 (r 16 - 1),
    when (r 16).not [set 19 1]]]]
    irq := r 19
    parts := [.a12Counter] }

/-- The chip of SB-5013 with its pattern lines shifted, so that four of its registers
select 2 KiB each. -/
def ej4003 : Board :=
  { sb5013 with
    name := "EJ-4003", source := wiki 540
    ppu := [8, 9, 14, 15].zipIdx.map fun (register, i) ↦ chr (0x800 * i) 11 (r register) }

def chipBoards : List Entry := [
  { mapper := 344, board := gn26 },
  { mapper := 345, board := l6in1 },
  { mapper := 348, board := bmc830118 },
  { mapper := 351, board := techline },
  { mapper := 353, board := smFamily },
  { mapper := 356, board := jy208 },
  { mapper := 358, board := yy860606 },
  { mapper := 359, board := sb5013 },
  { mapper := 361, board := yy841101 },
  { mapper := 362, board := b830506 },
  -- The page of 363 is the page of 358.
  { mapper := 363, board := yy860606 },
  { mapper := 364, board := jy830832 },
  { mapper := 366, board := gn45 },
  { mapper := 367, board := multicart367 },
  { mapper := 369, board := n49c300 },
  { mapper := 370, board := f600 },
  { mapper := 372, board := sfc12 },
  { mapper := 373, board := sfc13 },
  { mapper := 374, board := jy022 },
  { mapper := 376, board := yy841155 },
  { mapper := 377, board := jy111 },
  { mapper := 383, board := yy840708 },
  { mapper := 384, board := l1a16 },
  { mapper := 386, board := yy860729 },
  { mapper := 387, board := yy850735 },
  { mapper := 388, board := yy841145 },
  { mapper := 391, board := bs110 },
  { mapper := 392, board := b00202650 },
  { mapper := 393, board := bmc820720 },
  { mapper := 394, submappers := [0], board := hsk007 false },
  { mapper := 394, submappers := [1], board := hsk007 true },
  { mapper := 395, board := realtec8210 },
  { mapper := 397, board := jy082 },
  { mapper := 398, board := yy840820 },
  { mapper := 401, board := kc885 },
  { mapper := 404, board := jy012005 },
  { mapper := 406, submappers := [0], board := haradius 0xc2 false },
  { mapper := 406, submappers := [1], board := haradius 0x01 true },
  { mapper := 410, board := jy302 },
  { mapper := 411, board := a88s },
  { mapper := 412, board := hengge },
  { mapper := 540, board := ej4003 }]

end Extended343

def Extended343.boards : List Entry := Extended343.plainBoards ++ Extended343.chipBoards

end Lemurs.NES.Boards
