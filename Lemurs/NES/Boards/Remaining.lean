import Lemurs.NES.Boards.BandaiIremJaleco
import Lemurs.NES.Boards.Discrete
import Lemurs.NES.Boards.Extended256
import Lemurs.NES.Boards.Konami
import Lemurs.NES.Boards.MMC3Licensed
import Lemurs.NES.Boards.MulticartsA

/-!
# Numbers that belong to no family

Some images use a second number for a board that has another one today. NES 2.0
also keeps a few old submappers that describe a known board again.

These numbers have a page but no board. 1.6 stands for submapper 6 of mapper 1.

| Why | Numbers |
| --- | --- |
| The page names no registers | 124, 169, 257.1, 275, 276, 278, 279, 316 to 318, 329, 440, 442, 469, 479 |
| The page names no registers, and other emulators disagree | 277, 343, 420 |
| The page leaves some of them open | 84 (interrupt and name tables), 313.4 (where the games start), 468 (outer banks) |
| Another console | 1.6, 256.11 to 256.15, 405, 407, 408, 419, 423 to 427, 436, 600 to 602 |
| A microcontroller watches the whole address bus, which a board cannot see | 355 |
| No finished or separate hardware | 98, 186, 220, 311 |

[Evidence.md](Evidence.md) says more about these and about the boards of `MulticartsC.lean`.
-/
namespace Lemurs.NES.Boards
open Syntax

namespace Remaining

private def wiki (mapper : String) : String := s!"https://www.nesdev.org/wiki/INES_Mapper_{mapper}"

/-- Games that were changed to run on the emulator Nesticle. It applies the two layout
bits of the MMC3 to one bank at a time. So eight pattern banks of 1 KiB and three program
banks move on their own. Registers 11 to 18 hold the former, 19 to 21 the latter. -/
def nesticle : Board :=
  let bank := (r 8).bits 0 3
  let half := (r 8).bit 7 <<< 2
  let chrSlot := fun (slot : Expr) (value : Expr) ↦ Action.setAt 11 (slot ^^^ half) 8 value
  { mmc3 with
    name := "Nesticle MMC3", source := wiki "100"
    -- The page names no way to hide the RAM, which may hold a trainer.
    cpu := workRam :: (List.range 3).map (fun i ↦ prg (0x8000 + 0x2000 * i) 13 (r (19 + i))) ++
      [prg 0xe000 13 (lastPrg 13)]
    ppu := (List.range 8).map fun i ↦ chr (0x400 * i) 10 (r (11 + i))
    power := MMC3.power ++ (List.range 8).map (fun i ↦ set (11 + i) i) ++
      [set 20 1, set 21 (lastPrg 13 1)]
    write := [when ((addr &&& 0xe001).is 0x8001) [
      when (bank.lessThan 2)
        [chrSlot (bank <<< 1) (data &&& 0xfe), chrSlot ((bank <<< 1) ||| 1) (data ||| 1)]
        [when (bank.lessThan 6) [chrSlot (bank + 2) data]
          -- Index $06 is $8000, $46 is $C000, and both $07 and $47 are $A000.
          [set 20 (.pick (bank.bit 0) data (r 20)),
           when (bank.bit 0).not [.setAt 19 ((r 8).bit 6 <<< 1) 3 data]]]]
      MMC3.write] }

/-! ## Mapper 222

A VRC2 from single games. The page names no registers, but its forum thread has the
traced circuit. https://forums.nesdev.org/viewtopic.php?t=12654 -/

/-- The Dragon Ninja board counts with two 74161 chips behind a 4020. Register 18 is 1
while they count, 19 holds their 8 bits, 20 the lower 7 bits of the 4020 and 21 the
interrupt. The upper chip's clock is the lower chip's carry, which rises at 15. So
$1E leads to $2F and then $20. The interrupt comes once the upper chip holds 15. -/
private def countCtc31 : List Action :=
  [when (r 21) [set 20 0] [set 20 ((r 20 + 1) &&& 0x7f),
    when ((r 18).both ((r 20).is 64)) [
      set 19 (.pick ((r 19 &&& 0xf).is 15) (r 19 - 15)
        (.pick ((r 19 &&& 0xf).is 14) ((r 19 + 0x11) &&& 0xff) (r 19 + 1))),
      when ((r 19).is 0xff) [set 21 1]]]]

/-- $F000 opens the counter, $F001 loads it and clears the interrupt, $F002 starts it. -/
private def writeCtc31 : List Action :=
  onRom [when ((addr >>> 12).is 0xf) [when (addr.bit 0)
    [set 21 0, when (r 18).not [set 19 data]] [set 18 (addr.bit 1)]]]

/-- A write to one of the chip's pattern registers, from $B000 to $EFFF. `bank` gives the
new bank from the old one. Even addresses hold the low 4 bits and odd ones the high 4 bits. -/
private def setChr (bank : Expr → Expr) : List Action :=
  let slot := ((addr >>> 12) - 11) * 2 + addr.bit 1
  [.setAt 4 slot 8 (bank (Expr.regAt 4 slot 8))]

/-- Submapper 1 is Dragon Ninja, whose program splits each pattern bank in two. Submapper 2
is Super Bros. 8, whose board puts D4 to D7 on the chip's low data pins at odd addresses.
An old header does not tell them apart. There an even address takes all 8 bits and an odd
one none, because neither program cuts its bank to 4 bits. -/
def ctc31 (submapper : Nat) : Board :=
  let chip := vrc2 ⟨[0], [1]⟩
  let odd := addr.bit 0
  let banks := match submapper with
    | 0 => [when (.addrIn 0xb000 0xefff) (setChr fun old ↦ .pick odd old data) chip.write]
    | 1 => chip.write
    | _ => [when (.addrIn 0xb000 0xefff) (setChr fun old ↦
        .pick odd (old.withBits 4 4 (data >>> 4)) (old.withBits 0 4 data)) chip.write]
  { chip with
    name := if submapper == 2 then "Super Bros. 8" else "CTC-31", source := wiki "222"
    write := if submapper == 2 then banks else banks ++ writeCtc31
    tick := if submapper == 2 then [] else countCtc31
    irq := if submapper == 2 then 0 else r 21 }

end Remaining

open Remaining in
def Remaining.boards : List Entry := [
  { mapper := 78, submappers := [2],
    board := { jaleco78 sideBySide with cpu := workRam :: (jaleco78 sideBySide).cpu } },
  { mapper := 100, board := nesticle },
  -- Quietust's Drip has mapper 284 today.
  { mapper := 102, board := Extended256.dripGame },
  -- Today this number means a BBK computer. Older images are copies of a game for the KS-7058
  -- or its simpler bootleg JY043, and the program writes the registers of both.
  { mapper := 171, board := MulticartsA.jy043 },
  { mapper := 182, submappers := [1], board := MMC3Licensed.superGame true }] ++
  (List.range 3).map fun s ↦ { mapper := 222, submappers := [s], board := ctc31 s }

end Lemurs.NES.Boards
