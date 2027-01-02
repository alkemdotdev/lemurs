import Lemurs.NES.Boards.Syntax

/-!
# Boards around the UM6578

The UM6578 is a whole famiclone in one chip. These descriptions hold what sits between
the CPU and its memories: the lock of the enhanced mode, the eight program banks, and
the lines that some consoles add. `Um6578.lean` has the other registers, the picture
processor and the transfers.

The chip starts as an ordinary famiclone. A program unlocks the enhanced mode with $65
and $76 to $4031. Until then none of the new registers answers.

`inner` is the RAM on the chip. It starts with the 10 KiB of video RAM. The CPU's RAM
follows, first the 6 KiB from $0800 to $1FFF and then the 2 KiB at $5000.

* https://www.nesdev.org/wiki/UM6576/UM6578
* https://github.com/freem/colortest-sh6578/blob/main/sh6578.inc, a register list in the
  public domain that quotes the data sheet of the SH6578
-/
namespace Lemurs.NES.Boards
open Syntax

namespace Um6578

/-! Registers 0 to 7 hold the program banks. `Um6578.lean` and `board/um6578.rs` read the
next ones by their number. -/

/-- The address lines above A19 of the program ROM. -/
def outer : Nat := 8
/-- The 32 KiB of pattern RAM that the video chip sees at $8000. -/
def patternBank : Nat := 9
/-- 1 in the enhanced mode. -/
def enhanced : Nat := 10
/-- 1 if the program asks for a reset of the chip. -/
def wantsReset : Nat := 11
/-- 1 if line A19 of the program space selects RAM. -/
def hasDram : Nat := 12
private def halfway : Nat := 13
private def firstKey : Nat := 14

/-- Bytes of `inner` in front of the CPU's RAM. -/
def videoRam : Nat := 10240

/-- The writes come "in rapid succession (e.g. STA followed by STX with no LDA
in-between)". Those are 4 CPU cycles apart. An LDA between them makes it 6 cycles. -/
private def unlock : List Action :=
  [when (data.is 0x76 |>.both (r halfway) |>.both ((Expr.cycle - r firstKey).lessThan 6))
    [set enhanced 1],
   set halfway (data.is 0x65), set firstKey .cycle]

private def isBank : Expr := Expr.addrIn 0x4040 0x4047

/-- What every console with this chip has. `bank` maps one of the 256 banks of 4 KiB,
`more` adds actions after a write, and `outerAtPower` is the outer bank at power-on.

The banks start with 0 to 7. In the enhanced mode the two name table pages of a famiclone
are plain video RAM without mirrors, and nothing answers above them up to $7FFF. -/
private def console (number : Nat) (name : String) (more : List Action := [])
    (work : List Window := [⟨0x5000, 11, .pick (r enhanced) (.bank .inner 8) .nothing⟩, workRam])
    (bank : Expr → Source := fun bank ↦ .bank .prg (bank ||| r outer <<< 8))
    (outerAtPower : Nat := 0) : Board :=
  let banks := (List.range 8).map fun i ↦ set i i
  let start := banks ++ [set outer outerAtPower, set patternBank 0]
  let onChip := fun n ↦ Source.bank .inner (8 + n)
  let mirrored := pickNames (.pin .vertical) [onChip 0, onChip 1, onChip 0, onChip 1]
    [onChip 0, onChip 0, onChip 1, onChip 1]
  let none := List.replicate 4 Source.nothing
  { name, source := wiki number
    cpu := work ++ (List.range 8).map fun i ↦ ⟨0x8000 + 0x1000 * i, 12, bank (r i)⟩
    ppu := [⟨0, 13, .bank .inner 0⟩]
    names := pickNames (r enhanced) ([onChip 0, onChip 1] ++ none.take 2) mirrored
    upper := pickNames (r enhanced) none mirrored
    innerBytes := videoRam + 0x1800 + 0x800
    power := start
    -- A program that resets the chip on its own wants to run what it has loaded.
    reset := [when (r wantsReset) [set wantsReset 0] start, set enhanced 0, set halfway 0]
    write := [when (addr.is 0x4031) unlock,
      when (r enhanced |>.both isBank) [.setAt 0 (addr &&& 7) 8 data]] ++ more
    read := [⟨(r enhanced).both isBank, .regAt 0 (addr &&& 7) 8, []⟩]
    -- The registers work at once, and nothing masks the frame interrupt in City Patrolman.
    -- Its interrupt handler never acknowledges one. Inferred from that program.
    startup := some .clone }

/-- The 8-bit converter at $4027. Nobody has measured its level. A rip of the sound in
City Patrolman plays the same bytes on the converter of an MMC5, so this borrows it.
https://forums.nesdev.org/viewtopic.php?p=246949 -/
private def converter : List Action :=
  [when (r enhanced |>.both (addr.is 0x4027)) [.send .mmc5Sound 0x5011 data]]

/-- "A PRG-NVRAM size of 256 byte indicates the presence of a 24C02 EEPROM." No page says
which lines drive it, so it stays silent. It must not pose as RAM at $6000. -/
private def plainWork : List Window :=
  [⟨0x5000, 11, .pick (r enhanced) (.bank .inner 8) .nothing⟩,
   ⟨0x6000, 13, .pick ((Expr.banks .work 8).is 1) .nothing (.bank .work 0)⟩]

/-- The chip alone. Its banks reach 1 MiB. -/
def plain : Board :=
  { console 405 "UM6578" converter plainWork with parts := [.mmc5Sound] }

/-- Consoles of Advance Bright Limited. OUT1 of $4016 drives line A20. A second sound chip
behind $4026 stays silent, because nobody knows what it is. -/
def advanceBright : Board :=
  { console 600 "UM6578 (ABL)" (converter ++ [when (addr.is 0x4016) [set outer (data.bit 1)]])
      plainWork with
    parts := [.mmc5Sound], writesFrom := 0x4016 }

/-- Consoles of dreamGEAR and Senario. Bit 7 of the port at $4026 drives line A20. The data
sheet gives each line of this port a resistor to the high level, so they start in the
upper 1 MiB. -/
def dreamGear : Board :=
  { console 601 "UM6578 (dreamGEAR)" (converter ++
      [when (r enhanced |>.both (addr.is 0x4026)) [set outer (data.bit 7)]]) plainWork
      (outerAtPower := 1) with
    parts := [.mmc5Sound] }

/-- The Subor SB-2000 carries a UM6576, which lacks the 2 KiB at $5000. The upper half of
its program space is RAM. $4300 selects one of eight banks of pattern RAM, and $55 to
$4301 resets the chip. The speech chip at $4302 is always ready and says nothing. The
disk controller from $4202 to $4207 is missing.

The page does not mention the RAM at $6000. It answers if the image has more than 512 KiB. -/
def suborSB2000 : Board :=
  let extra : Window := ⟨0x6000, 13,
    .pick (Expr.lessThan 64 (.banks .work 13)) (.bank .work 64) .nothing⟩
  let board := console 602 "Subor SB-2000" [
      when (addr.is 0x4300) [set patternBank (data &&& 7)],
      when (addr.is 0x4301 |>.both (data.is 0x55)) [set wantsReset 1]] [extra]
    (bank := fun bank ↦ .pick (bank.bit 7) (.bank .work (bank &&& 0x7f)) (.bank .prg bank))
  { board with
    power := board.power ++ [set hasDram 1]
    read := board.read ++ [⟨addr.is 0x4302, 0x8f, []⟩] }

end Um6578

open Um6578 in
def Um6578.boards : List Entry := [
  { mapper := 405, board := plain }, { mapper := 600, board := advanceBright },
  { mapper := 601, board := dreamGear }, { mapper := 602, board := suborSB2000 }]

end Lemurs.NES.Boards
