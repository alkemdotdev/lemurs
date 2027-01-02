import Lemurs.NES.Boards.BandaiIremJaleco
import Lemurs.NES.Boards.Discrete
import Lemurs.NES.Boards.Konami
import Lemurs.NES.Boards.MMC3Clones
import Lemurs.NES.Boards.MMC3Licensed

/-!
# NES 2.0 mappers 423 to 511

Most of these boards are multicarts. A menu writes an outer register, which
replaces the high address lines of the ROMs, and then starts a game on a copy of
a common chip. The reset button clears the outer registers, because the player
gets the menu back that way.

These numbers have a page but no board here. Mappers 423 to 427 and 436 are VT02 and
VT369 consoles. The pages of 428, 440, 442, 459, 462, 463, 469, 472, 476 and 479 name
no registers, and the page of 468 lists modes without their outer banks. 431 is the board
of 396, which `Extended343More.lean` describes.
-/
namespace Lemurs.NES.Boards
open Syntax

namespace Extended423

/-- A number that a window or a slot fixes. -/
private def n (i : Nat) : Expr := i

/-- Line A17 comes from the inner chip, or from `a17` while `own` is 1. Lower
lines come from the chip and higher ones from `high`. -/
def splitA17 (bits : Nat) (inner own a17 high : Expr) : Expr :=
  within bits inner (.pick own a17 (inner.bit bits) ||| (high <<< 1))

private def at5000 : Expr := (addr >>> 12).is 5

/-! ## Latches for NROM, UNROM and AOROM games -/

/-- The Milowork FCFC1 flash cartridge and its relatives latch program and pattern
banks from the data. They start in bank 1. The 810831 PCB (submapper 2) starts in
bank 0, has bus conflicts and sets A15 of the patterns if both program bits are set. -/
def fcfc1 (submapper : Nat) : Board :=
  let small := submapper == 2
  let start := [set 0 (if small then 0 else 4)]
  let low := r 0 &&& 3
  { name := "Milowork FCFC1", source := wiki 429
    cpu := [prg 0x8000 15 ((r 0).bits 2 (if small then 2 else 5))]
    ppu := [chr 0 13 (if small then low ||| (((r 0).bits 2 2).is 3 <<< 2) else low)]
    names := if submapper == 1 then single ((r 0).bit 7) else wiredNames
    power := start, reset := start, write := onRom [set 0 data], conflicts := small }

/-- One data latch selects 16 or 32 KiB of an NROM multicart. -/
def nc20mb : Board where
  name := "NC-20MB"
  source := wiki 433
  cpu := halves (r 0 &&& 0x1f) ((r 0).bit 5).not
  names := switchedNames ((r 0).bit 6).not
  reset := clear [0]
  write := onRom [set 0 data]

/-- UNROM games with an outer bank and the mirroring at $6000. -/
def s009 : Board where
  name := "S-009"
  source := wiki 434
  cpu := halves (within 3 (r 0) (r 1 &&& 7)) 0 1
  names := switchedNames ((r 1).bit 5)
  reset := clear [1]
  write := when inWork [set 1 data] :: onRom [set 0 data]
  conflicts := true

/-- The address latch of mapper 380 with room for 2 MiB. -/
def f1002 : Board where
  name := "F-1002"
  source := wiki 435
  cpu :=
    let nrom := (r 0).bit 9
    halves (within 3 ((r 0).bits 2 3) ((r 0).wires [10, 8, 6, 5])) (nrom.both ((r 0).bit 0).not) nrom.not
  ppu := [⟨0, 13, .bank .chr 0 ((r 0).bit 11).not⟩]
  names := switchedNames ((r 0).bit 1).not
  reset := clear [0]
  write := onRom [set 0 addr]

/-- Eight UNROM games. The address of a write to $5000 selects one and its mirroring. -/
def th2348 : Board where
  name := "NTDEC TH2348"
  source := wiki 437
  cpu := halves (within 3 (r 0) (r 1 &&& 7)) 0 1
  names := switchedNames ((r 1).bit 3).not
  reset := clear [1]
  write := when at5000 [set 1 addr] :: onRom [set 0 data]

/-- The address selects the program of an NROM game, the data its patterns and mirroring. -/
def k3071 : Board where
  name := "K-3071"
  source := wiki 438
  cpu := halves ((r 0).bits 1 5) ((r 0).bit 0)
  ppu := [chr 0 13 ((r 1).bits 1 5)]
  names := switchedNames ((r 1).bit 0).not
  reset := clear [0, 1]
  write := onRom [set 0 addr, set 1 data]

/-- A UxROM latch for 1 MiB. $6001 says which of its high lines come from $6000
instead, and can protect the mirroring bit. -/
def ys2309 : Board :=
  let outer := (r 2).bits 4 3 <<< 3
  let bank := fun inner ↦ (inner &&& (outer ^^^ 0x3f)) ||| (((r 1).bits 4 3 <<< 3) &&& outer)
  { name := "YS2309", source := wiki 439
    cpu := [prg 0x8000 14 (bank (r 0)), prg 0xc000 14 (bank 0x3f)]
    names := switchedNames ((r 0).bit 7).not
    reset := clear [0, 1, 2]
    write := cases (addr &&& 0xe001) [(0x6000, [set 1 data]), (0x6001, [set 2 data])]
      (onRom [set 0 (.pick ((r 2).bit 7) ((r 0).withBits 0 7 data) data)]) }

/-- The address latch of mapper 380 in another order, and 32 KiB of pattern RAM.
Solder pads can replace A0 to A3, so that the menu reads how many games to show. -/
def superGamesKing : Board :=
  let nrom := (r 0).bit 7
  let bank := fun half ↦ halfBank (within 3 ((r 0).bits 2 3) ((r 0).wires [8, 6, 5]))
    (nrom.both ((r 0).bit 0)) half nrom.not
  { name := "Super Games King", source := wiki 449
    cpu := [prg 0x8000 14 (bank 0), prg 0xc000 14 (bank 1)]
    ppu := [chr 0 13 (r 1 &&& 3)]
    names := switchedNames ((r 0).bit 1).not
    reset := clear [0, 1]
    write := onRom [set 0 addr, set 1 data]
    read := [rewired ((r 0).bit 9) [bank 0, bank 1] (padLines 4)] }

/-- A latch arranges program ROM like UNROM, NROM-128 or NROM-256, and puts 8 KiB
of work RAM over one of the four windows. NROM-128 repeats the RAM 16 KiB away.
Writes from $E000 up reach only the RAM. Register 0 holds the bank, 1 the data. -/
def ds927 : Board :=
  let nrom256 := (r 1).bit 3
  let nrom128 := ((r 1).bit 1).both nrom256.not
  let extra := ((r 1).bit 2 <<< 2) ||| (((r 1).bit 2).both ((r 1).bit 6) <<< 3)
  let rom := fun i : Nat ↦ Expr.pick nrom256
    ((r 0 &&& 0xfe) ||| n i ||| if i == 3 then extra else 0)
    (.pick nrom128 (r 0) (if i < 2 then (r 0 &&& 0xfe) ||| n i else n (i - 2)))
  let ram := fun i : Nat ↦ ((r 1).bits 4 2).is (n i) |>.either
    (nrom128.both (((r 1).bits 4 2).is (n (i ^^^ 2))))
  { name := "DS-9-27", source := wiki 452
    cpu := (List.range 4).map fun i ↦
      ⟨0x8000 + 0x2000 * i, 13, .pick (ram i) (.bank .work 0) (.bank .prg (rom i))⟩
    names := switchedNames ((r 1).bit 0).not
    reset := clear [0, 1]
    write := [when (.addrIn 0x8000 0xdfff) [set 0 (addr.bits 5 8), set 1 data]] }

/-- One data latch for UNROM and AOROM games. The two outer bits in register 1 stay
put once one of them is set. -/
def realtec8042 : Board :=
  let aorom := (r 1).bit 1
  let small := within 3 (r 0) ((r 1).bit 0)
  let large := ((r 0 &&& 7) ||| 8) <<< 1
  { name := "Realtec 8042", source := wiki 453
    cpu := halves (.pick aorom large small) aorom aorom.not
    names := pickNames aorom (single ((r 0).bit 4)) (switchedNames ((r 0).bit 4).not)
    reset := clear [0, 1]
    write := onRom [set 0 data, when (r 1).not [set 1 (data.bits 5 2)]] }

/-- NROM games in the first 512 KiB follow an address latch. Setting its bit 8 locks
it and starts a UNROM game in the second 512 KiB, which follows the data. -/
def unknown454 : Board :=
  let locked := (r 0).bit 8
  let bank := within 3 (.pick locked (r 1) ((r 0).bits 2 3)) ((r 0).bits 5 2 ||| (locked <<< 2))
  let game := halfBank bank ((r 0).bit 0)
  { name := "110-in-1", source := wiki 454
    cpu := [prg 0x8000 14 (game 0),
      prg 0xc000 14 (.pick locked (bank ||| 7) (.pick ((r 0).bit 7) (game 1) 0))]
    names := switchedNames ((r 0).bit 1).not
    reset := clear [0, 1]
    write := onRom [when locked [set 1 data] [set 0 addr]] }

/-- AOROM with an outer bank of 256 KiB at $5000. -/
def inx007t : Board where
  name := "INX_007T_V01"
  source := wiki 470
  cpu := [prg 0x8000 15 (within 3 (r 0) (r 1))]
  names := single ((r 0).bit 4)
  reset := clear [1]
  write := when at5000 [set 1 data] :: onRom [set 0 data]

/-- Address bit 0 selects both banks. Each fall of PPU A12 raises an interrupt until
the next write. -/
def im1 : Board where
  name := "Impact Soft IM1"
  source := wiki 471
  cpu := [prg 0x8000 15 (r 0)]
  ppu := [chr 0 13 (r 0)]
  names := wiredNames
  write := onRom [set 0 (addr.bit 0), set 1 0]
  presented := [when (Expr.before.bit 12 |>.both (addr.bit 12).not) [set 1 1]]
  irq := r 1

/-- NROM with more program ROM below $8000, down to $4020 (NROM-383, submapper 0)
or $4800 (NROM-368). Padding fills the start of a 48 KiB image.
https://forums.nesdev.org/viewtopic.php?t=24638 describes the layout. -/
def nrom383 (submapper : Nat) : Board where
  name := if submapper == 0 then "NROM-383" else "NROM-368"
  source := wiki 474
  cpu := (if submapper == 0 then [prg 0x4000 11 0] else []) ++
    [prg 0x4800 11 1, prg 0x5000 12 1, prg 0x6000 13 1, prg 0x8000 14 1, prg 0xc000 14 2]
  names := wiredNames

/-- Two UNROM games. Bit 7 of the same latch selects one. -/
def subor045n : Board where
  name := "Subor 045N"
  source := wiki 481
  cpu := halves (within 3 (r 0) ((r 0).bit 7)) 0 1
  names := wiredNames
  reset := clear [0]
  write := onRom [set 0 data]

/-- $4180 selects a chip, a 64 KiB bank and the mirroring. Games in the first
512 KiB bank like NINA-03 at $4100, the others like Color Dreams at $8000.
Register 1 holds the inner program bit, 2 the three inner pattern bits. -/
def nina08 : Board :=
  let second := (r 0).bit 5
  let inner := (r 0).bit 6
  let a15 := fun own : Expr ↦ Expr.pick inner own ((r 0).bit 0)
  let block := Expr.pick second ((r 0).bits 1 4 + 8) ((r 0).bits 1 3)
  { name := "AVE NINA-08", source := wiki 487
    cpu := [prg 0x8000 15 (within 1 (a15 (r 1)) block)]
    ppu := [chr 0 13 (within 3 ((r 2 &&& 3) ||| (a15 ((r 2).bit 2) <<< 2)) block)]
    names := switchedNames ((r 0).bit 7).not
    reset := clear [0]
    write := cases (addr &&& 0xc180) [(0x4180, [set 0 data]),
        (0x4100, [when second.not [set 1 (data.bit 3), set 2 (data &&& 7)]])]
      (onRom [when second [set 1 (data.bit 0), set 2 (data.bits 4 3)]]) }

/-- Color Dreams games with an outer bank of 64 KiB for both ROMs at $6000. -/
def maxivision30 : Board where
  name := "Maxivision 30"
  source := wiki 493
  cpu := [prg 0x8000 15 (within 1 (r 0) (r 1 &&& 0xf))]
  ppu := [chr 0 13 (within 3 ((r 0).bits 4 3) (r 1 &&& 0xf))]
  names := wiredNames
  reset := clear [1]
  write := when inWork [set 1 data] :: onRom [set 0 data]
  conflicts := true

/-- The MMC2 from single logic chips. The latches ignore PPU A13 and A0 to A3. The
name tables follow the pattern register that latch 0 selects, and their copies at
$3000 follow the one that latch 1 selects. -/
def n46 : Board :=
  let lower := Expr.pick (r 7) (r 4) (r 3)
  let upper := Expr.pick (r 8) (r 6) (r 5)
  let arranged := fun mode : Expr ↦
    [page ((mode.bit 6).both (mode.bit 7)), page (mode.bit 7), page (mode.bit 6), page 1]
  { name := "N-46", source := wiki 495
    cpu := [prg 0x8000 13 (r 0 &&& 0xf), prg 0xa000 13 (r 1 &&& 0xf), prg 0xc000 13 (r 2 &&& 0xf),
            prg 0xe000 13 (lastPrg 13)]
    ppu := [chr 0x0000 12 (lower &&& 0x1f), chr 0x1000 12 (upper &&& 0x1f)]
    names := arranged lower
    upper := arranged upper
    write := onRom [when ((addr >>> 13).is 7) [.setAt 3 (addr >>> 10) 4 data]
      [.setAt 0 ((addr >>> 13) - 4) 3 data]]
    fetched := cases (addr &&& 0x1ff0) [(0x0fd0, [set 7 0]), (0x0fe0, [set 7 1]),
      (0x1fd0, [set 8 0]), (0x1fe0, [set 8 1])] }

/-- The upper 4 KiB of patterns follow the name table row that the PPU reads, so
that a screen can show four sets of tiles. PPU A8 and A9 count when A13 rises. -/
def suborLogo : Board where
  name := "Subor LOGO"
  source := wiki 497
  cpu := [prg 0x8000 15 0]
  ppu := [chr 0x0000 12 0, chr 0x1000 12 (.pick (((r 0).bit 1).not.either
    (((r 0).bit 0).both ((r 1).is 3))) 1 (r 1 + 2))]
  names := wiredNames
  write := onRom [set 0 data]
  presented := [when ((addr.bit 13).both (Expr.before.bit 13).not) [set 1 (addr.bits 8 2)]]

/-! ## MMC3 clones

Registers 0 to 10 are those of `MMC3`. The outer registers start at 11. -/

open MMC3 (prgLines prgDirect ramOn ramWrite)

/-- The chip sees a low CPU A14, so that banks 6 and 7 fill both halves. -/
private def repeated (i : Nat) : Expr := prgLines (i % 2)

/-- PPU A11 drives both A10 and A11 of the chip (`both`), or only A10. The chip's
lines then start at A11 of the ROM, as on mapper 197. -/
private def doubled (both : Bool) (i : Nat) : Expr :=
  MMC3.chrBank (i / 4 * 4 + i / 2 % 2 * if both then 3 else 1)
private def doubledTile (both : Bool) (i : Nat) : Expr := (doubled both i <<< 1) ||| n (i % 2)

/-- Four games of 128 KiB each. Bit 3 repeats banks 6 and 7 at $C000. The page calls
that GNROM-like, but it leaves line A14 to the chip, which gives 16 KiB twice. -/
def k831031c : Board :=
  MMC3.clone 430 "831031C"
    (fun i ↦ within 4 (.pick ((r 11).bit 3) (repeated i) (prgLines i)) (r 11 &&& 3))
    (fun i ↦ splitA17 7 (MMC3.chrBank i) ((r 11).bit 2) ((r 11).bit 0) ((r 11).bit 1))
    [when ramWrite [set 11 addr]]

/-- Realtec boards with an outer bank at $6001 and solder pads that $6000 puts in
place of the ROM. Register 12 holds the latter. The page does not say what bits 5
and 7 do in submapper 4, and this one treats them like submapper 0. -/
def realtec (submapper : Nat) : Board :=
  let q := (r 11).bit 5
  let p := (r 11).bit 7
  let nrom256 := match submapper with | 2 => q | 3 => 0 | _ => p
  let a19 := if submapper == 0 || submapper == 4 then q <<< 1 else 0
  let locks := submapper == 2 || submapper == 3
  let bank := fun i ↦ Expr.pick nrom256 (prgDirect i)
    (.pick ((r 11).bit 6) (repeated i) (prgLines i))
  let tile := fun i ↦
    splitA17 7 (MMC3.chrBank i) ((r 11).bit 2) ((r 11).bit 0) ((r 11).bit 3 ||| a19)
  let rom := addr.atLeast 0x8000
  { MMC3.clone 432 "Realtec multicart"
      (fun i ↦ splitA17 4 (bank i) ((r 11).bit 1) ((r 11).bit 0) ((r 11).bit 4 ||| a19))
      (fun i ↦ if submapper == 3 then .pick q (doubledTile true i) (tile i) else tile i)
      [when ramWrite [when (addr.bit 0)
        (if locks then [when p.not [set 11 data]] else [set 11 data]) [set 12 (data.bit 0)]]]
      [11, 12] with
    read := [match submapper with
      | 1 => { condition := rom.both q, value := .pin .switches }
      | 4 => { condition := rom.both ((r 12).both (Expr.isNot (.pin .switches) 0)), value := .openBus }
      | _ => { condition := rom.both (r 12), value := .pin .switches }] }

/-- Mapper 391 with its bits in another order. -/
def k841026c : Board :=
  MMC3.clone 441 "841026C"
    (fun i ↦ splitA17 4
      (.pick ((r 11).bit 2) ((repeated i).withBits 0 2 (n i)) (prgLines i))
      ((r 11).bit 3) ((r 11).bit 0) ((r 11).bit 1))
    (fun i ↦ splitA17 7 (MMC3.chrBank i) ((r 11).bit 6) ((r 11).bit 4) ((r 11).bit 5))
    [when (ramOn.both ((r 11).bit 7).not) [set 11 data]]

/-- The program modes that the NC3000M and the NC7000M share. In an NROM mode bank 6
alone fills $8000 to $FFFF. -/
private def ncBank (a18a17 : Expr) (i : Nat) : Expr :=
  let chip := prgLines 0
  within 4 (.pick ((r 11).bit 2)
    (.pick ((r 11).bit 3) (chip.withBits 0 1 (n (i % 2))) (chip.withBits 0 2 (n i)))
    (prgLines i)) a18a17
/-- Mode 2 shows two solder pads on D0 and D1. -/
private def ncPads : List Reply :=
  [{ condition := (addr.atLeast 0x8000).both (((r 11).bits 2 2).is 2)
     value := (.openBus &&& 0xfc) ||| (.pin .switches &&& 3) }]

/-- A multicart with MMC3 and NROM modes and 256 KiB of patterns for each game. -/
def nc3000m : Board :=
  { MMC3.clone 443 "NC3000M" (ncBank ((r 11).wires [1, 4]))
      (fun i ↦ within 8 (MMC3.chrBank i) ((r 11).bit 0)) [when ramOn [set 11 addr]] with
    read := ncPads }

/-- The submapper's bits say where solder pads take pattern lines A17 and A18 from. -/
def nc7000m (submapper : Nat) : Board :=
  let own := if submapper % 2 == 0 then 1 else 0
  let a18 := if submapper < 2 then (r 11).bit 1 else (r 11).bit 4
  { MMC3.clone 444 "NC7000M" (ncBank (r 11 &&& 3))
      (fun i ↦ splitA17 7 (MMC3.chrBank i) own ((r 11).bit 0) a18) [when ramOn [set 11 addr]] with
    read := ncPads }

/-- Registers 11 to 14 are $5000 to $5003. The last one locks them all. -/
def dg574b : Board :=
  MMC3.clone 445 "DG574B"
    (fun i ↦ splitA17 4 (prgLines i) ((r 13).bit 0) ((r 11).bit 4) ((r 11).bits 5 2))
    (fun i ↦ splitA17 7 (MMC3.chrBank i) ((r 13).bit 3) ((r 12).bit 4) ((r 12).bits 5 2))
    [when (at5000.both ((r 14).bit 5).not) [.setAt 11 addr 4 data]] [11, 12, 13, 14]

/-- $4100 latches its address in register 11 and its data in 12. -/
def n625836 : Board :=
  MMC3.clone 455 "NTDEC N625836"
    (fun i ↦
      let chip := prgLines i
      let nrom := quarterBank ((r 12).bits 2 3) ((r 12).bit 1) i
      splitA17 4 (.pick ((r 12).bit 0) (chip.withBits 0 4 nrom) chip)
        ((r 11).bit 0).not ((r 11).bit 2) ((r 11).bit 5))
    (fun i ↦ splitA17 7 (MMC3.chrBank i) ((r 11).bit 1).not ((r 11).bit 2) ((r 11).bit 5))
    [when ((addr &&& 0xe100).is 0x4100) [set 11 addr, set 12 data]] [11, 12]

/-- Mapper 47 with four games and its register at $4100. -/
def k6c3001a : Board :=
  MMC3.clone 456 "Realtec K6C3001A" (fun i ↦ within 4 (prgLines i) (r 11))
    (fun i ↦ within 7 (MMC3.chrBank i) (r 11))
    [when ((addr &&& 0xe100).is 0x4100) [set 11 (data &&& 3)]]

/-- Mapper 47 with eight games of 128 KiB. Bit 3 joins two of them. -/
def k810431c : Board :=
  let split := fun bits inner ↦ splitA17 bits inner ((r 11).bit 3).not ((r 11).bit 0) ((r 11).bits 1 2)
  MMC3.clone 457 "810431C" (fun i ↦ split 4 (prgLines i)) (fun i ↦ split 7 (MMC3.chrBank i))
    [when ramOn [set 11 data]]

/-- NROM program banks from an address latch, with the patterns, the mirroring and
the interrupts of an MMC3. Solder pads can replace A0 to A4. On the GN-23
(submapper 1) the mode is also line A17. -/
def k3102 (submapper : Nat) : Board :=
  let wide := (r 11).bit (if submapper == 0 then 4 else 3)
  { MMC3.clone 458 (if submapper == 0 then "K-3102" else "GN-23")
      (quarterBank (r 11 &&& 0xf) wide) MMC3.chrBank [when ramOn [set 11 addr]] with
    read := [rewired ((r 11).bit (if submapper == 0 then 5 else 7))
      [halfBank (r 11 &&& 0xf) wide 0, halfBank (r 11 &&& 0xf) wide 1] (padLines 5)] }

/-- 512 KiB of pattern ROM in banks of 2 KiB, or 8 KiB of pattern RAM, with NROM modes. -/
def fc2940 : Board :=
  { MMC3.clone 460 "FC-29-40"
      (fun i ↦ within 4 (.pick ((r 11).bit 5) (.pick ((r 11).bit 4) (prgDirect i) (repeated i))
        (prgLines i)) (r 11 &&& 3))
      (fun _ ↦ 0) [when ramOn [set 11 addr]] with
    ppu := (List.range 8).map fun i ↦ ⟨0x400 * i, 10,
      .pick ((r 11).bit 2) (.bank .chr (doubledTile true i)) (.bank .chrRam (n i))⟩
    alwaysPatterns := 8192
    read := [{ condition := (addr.atLeast 0x8000).both
                 (((r 11).bit 7).both (Expr.isNot (.pin .switches) 0))
               value := .openBus }] }

/-- $9000 selects NROM-128, or how many of the MMC3's lines count. The chip drives
pattern lines from A13 or from A11 up. It ignores both layout bits and the
mirroring. This description keeps writes to $9000 away from the chip. -/
def k472 : Board :=
  let large := (r 11).bit 6
  { MMC3.clone 467 "47-2"
      (fun i ↦
        let chip := prgLines i
        .pick ((r 11).bit 5)
          (.pick large ((chip &&& 0xf) ||| ((r 11 &&& 0x38) <<< 1))
            ((chip &&& 3) ||| ((r 11 &&& 0x3e) <<< 1)))
          (((r 11 &&& 0x1f) <<< 1) ||| n (i % 2)))
      (fun i ↦ .pick large (doubledTile false i ||| 0x200)
        (((doubled false i).bits 2 6 <<< 3) ||| n i)) [] with
    names := switchedNames ((r 11).bit 7).not
    write := [when ((addr >>> 12).is 9) [set 11 data]
      [when ((addr &&& 0xe001).is 0x8000) [set 8 (data &&& 7)] MMC3.write]] }

/-- An MMC3 clone for 32 MiB of flash. Registers 11 to 14 are $4800 to $4803.
The board starts with bank $3F in all four windows. Without the MMC3 mode one
8 KiB bank fills them. Writes to the flash need commands that no page names.
https://forums.nesdev.org/viewtopic.php?t=24647 lists the registers. -/
def kj01a18 : Board :=
  let own := r 12 ||| ((r 13 &&& 0xf) <<< 8)
  -- The MMC3 drives the lines inside 16 KiB times 2 to the power of bits 0 to 2.
  let inner := ((2 : Expr) <<< (r 11 &&& 7)) - 1
  { MMC3.clone 473 "KJ01A-18"
      (fun i ↦ .pick ((r 11).bit 5) (.pick ((r 11).bit 7)
        ((prgLines i &&& inner) ||| (own &&& (inner ^^^ 0xfff))) own) 0x3f)
      (fun i ↦ .pick ((r 11).bit 7) (MMC3.chrBank i) (within 3 (n i) (r 14 &&& 0x1f))) []
      [11, 12, 13, 14] with
    write := [when ((addr >>> 11).is 9) [.setAt 11 addr 4 data]
      [when ((r 11).bit 6).not MMC3.write]] }

/-! ## VRC2 and VRC4 clones -/

/-- A write to the 4 KiB that a VRC4 decodes for RAM, while $9002 enables it. -/
private def vrcRam : Expr := ((addr >>> 12).is 6).both ((r 3).bit 0)

/-- Four games on a VRC4. The address of a write to its RAM selects one, or an NROM
mode. An odd address also locks the register, because that game uses the RAM. -/
def kl06 : Board :=
  let chip := fun i ↦ VRC24.prgLines i
  let bank := fun i ↦ Expr.pick ((r 18).bit 2)
    (.pick ((r 18).bit 1) (chip (i % 2)) ((chip (i % 2)).withBits 1 1 (n (i / 2)))) (chip i)
  VRC24.clone (vrc4 ⟨[2], [3]⟩) 447 "KL-06" (fun i ↦ within 4 (bank i) (r 18 &&& 3))
    (fun i ↦ within 7 (VRC24.chrBank i) (r 18 &&& 3))
    [when (vrcRam.both ((r 18).bit 0).not) [set 18 addr]]
    [⟨0x6000, 12, .pick ((r 3).bit 0) (.bank .work 0) .nothing⟩]

/-- UNROM, UOROM and AOROM games next to a VRC4 that adds interrupts and mirroring.
Its bank at $8000 counts 16 KiB. Register 19 is the latch of the AOROM mode. -/
def k830768c : Board :=
  let aorom := (r 18).bit 3
  let inner := Expr.pick ((r 18).bit 2) 15 7
  let outer := ((r 18 &&& 7) <<< 3) &&& (inner ^^^ 0x3f)
  let large := ((r 19 &&& 7) <<< 1) ||| ((r 18).bits 1 2 <<< 4)
  { VRC24.clone (vrc4 ⟨[2], [3]⟩) 448 "830768C" n n
      (when vrcRam [set 18 addr] :: onRom [set 19 data]) with
    cpu := [prg 0x8000 14 (.pick aorom large (outer ||| (r 0 &&& inner))),
      prg 0xc000 14 (.pick aorom (large ||| 1) (outer ||| inner))]
    names := pickNames aorom (single ((r 19).bit 4)) (vrcNames (r 2)) }

/-- Four games on a VRC2, whose output pin for an EEPROM clocks the outer bank. -/
def yy841157c : Board :=
  VRC24.clone (vrc2 ⟨[0], [1]⟩) 450 "YY841157C" (fun i ↦ within 4 (VRC24.prgLines i) (r 18))
    (fun i ↦ within 7 (VRC24.chrBank i) (r 18)) [when ((addr >>> 12).is 6) [set 18 (data &&& 3)]] []

/-! ## MMC1 clones -/

/-- Two MMC1 games and four NROM-128 games. Address bit 2 turns the MMC1's program
banks on and selects the first of two pattern ROMs. Bit 3 is line A17 of both ROMs
and leaves the MMC1 64 KiB instead of 128 KiB. The RAM enable has no effect. -/
def cm9309 : Board :=
  let mode := (r 6).bit 2
  let a17 := (r 6).bit 3
  let bank := fun high ↦
    let chip := MMC1.prgBank high 0 0xf
    Expr.pick mode (.pick a17 (within 2 chip 3) (within 3 chip 0)) ((r 6 &&& 3) ||| (a17 <<< 3))
  let tile := fun high ↦ Expr.pick mode (within 5 (MMC1.chrBank high) a17)
    (within 3 (MMC1.chrBank high) 8)
  MMC1.clone 461 "CM-9309" bank tile [when inWork [set 6 addr]] (clear [6]) []

/-! ## Mapper 446: an FPGA that becomes one of many mappers

Registers 0 to 19 belong to the mapper of the moment. Registers 40 to 46 are the
supervisor registers $5000 to $5006. -/
namespace SMD172B

/-- One mapper inside the FPGA. It sees its own ROM of up to 2 MiB in banks of
8 KiB and pattern RAM in banks of 1 KiB. -/
structure Mapper where
  prg : Nat → Expr
  chr : Nat → Expr := n
  /-- Header bits cannot know the game, so $5004 wires the name tables. -/
  names : List Source := switchedNames ((r 44).bit 0)
  /-- The RAM at $6000. -/
  work : Source := .bank .work 0
  power : List Action := []
  write : List Action := onRom [set 0 data]
  tick : List Action := []
  irq : Expr := 0
  deriving Inhabited

/-- A 16 KiB bank at $8000 and the last one at $C000. -/
private def uxrom (bank : Expr) (i : Nat) : Expr :=
  if i < 2 then within 1 (n i) bank else n (0xfc + i)
/-- A 32 KiB bank. -/
private def large (bank : Expr) (i : Nat) : Expr := within 2 (n i) bank

def unrom : Mapper := { prg := uxrom (r 0) }
def bnrom : Mapper := { prg := large (r 0) }
def cnrom : Mapper := { prg := n, chr := fun i ↦ within 3 (n i) (r 0) }
def anrom : Mapper := { prg := large (r 0 &&& 7), names := single ((r 0).bit 4) }
def gnrom : Mapper := { prg := large ((r 0).bits 4 2), chr := fun i ↦ within 3 (n i) (r 0 &&& 3) }
def mapper152 : Mapper where
  prg := uxrom ((r 0).bits 4 3)
  chr i := within 3 (n i) (r 0 &&& 0xf)
  names := single ((r 0).bit 7)

/-- SKROM. SNROM and SUROM have 8 KiB of patterns (`small`) and spend the highest
pattern line on the RAM enable or on program line A18. -/
def sxrom (small a18 : Bool) : Mapper :=
  let spare := (r 2).bit 4
  let off := if small && !a18 then ((r 4).bit 4).either spare else (r 4).bit 4
  { prg := fun i ↦ within 1 (n i)
      (within 4 (MMC1.prgBank (i ≥ 2) 0 0xf) (if a18 then spare else 0))
    chr := fun i ↦ within 2 (n i) ((MMC1.chrBank (i ≥ 4)).bits 0 (if small then 1 else 5))
    names := MMC1.names
    work := .pick off .nothing (.bank .work 0)
    power := MMC1.power, write := MMC1.port }

def txrom : Mapper where
  prg := prgLines
  chr := MMC3.chrBank
  names := switchedNames (r 9)
  work := .pick ((r 10).bit 7) (.bank .work 0 ((r 10).bit 6).not) .nothing
  power := MMC3.power
  write := MMC3.write
/-- Line A17 of the pattern bank behind a name table selects its page. -/
def tksrom : Mapper := { txrom with
  chr := fun i ↦ (MMC3.chrBank i).bits 0 7
  names := (List.range 4).map fun i ↦ page ((MMC3.chrBank i).bit 7) }
/-- Any write below $8000 selects 32 KiB. Writes to $5000 up reach the supervisor instead. -/
def mapper189 : Mapper := { txrom with
  prg := large (r 11)
  work := .nothing
  write := [when at5000.not MMC3Clones.txc22017.write] }

/-- The MMC6 with its RAM in the work RAM. `hkromRead` answers for it. -/
def hkrom : Mapper := { txrom with
  work := .nothing
  write := MMC3Licensed.MMC6.write }
def hkromRead (mode : Expr) : Reply :=
  let chip := MMC3Licensed.MMC6.read
  { chip with condition := (mode.is 0xa).both chip.condition }

/-- The MMC2. `pnromFetched` moves its latches in registers 5 and 6. -/
def pnrom : Mapper where
  prg i := if i == 0 then r 0 else n (0xfc + i)
  chr i := within 2 (n i) (if i < 4 then .pick (r 5) (r 2) (r 1) else .pick (r 6) (r 4) (r 3))
  names := mmc2.names
  power := [set 7 1]
  write := mmc2.write
def pnromFetched (mode : Expr) : List Action := [when (mode.is 9) mmc2.fetched]

def vrc4 (pins : VRCPins) : Mapper where
  prg i := VRC24.prgBank i
  chr i := VRC24.chrBank i
  names := vrcNames (r 2)
  write := VRC24.write4 pins.port
  tick := VRCIrq.tick 12
  irq := VRCIrq.pending 12
def mapper22 : Mapper where
  prg i := VRC24.prgBank i
  chr i := VRC24.chrBank i >>> 1
  names := vrcNames (r 2)
  write := VRC24.write2 (VRCPins.port ⟨[1], [0]⟩)

def vrc1 : Mapper where
  prg i := if i < 3 then r i &&& 0xf else 0xff
  chr i := within 2 (n i) (r (4 + i / 4) ||| ((r 3).bit (1 + i / 4) <<< 4))
  names := Boards.vrc1.names
  write := Boards.vrc1.write

/-- The VRC6 with its lower two address lines crossed, in the banking mode that all
three Konami games use. -/
def mapper26 : Mapper :=
  let chip := Boards.vrc6 ⟨[1], [0]⟩ (ram := true)
  { prg := fun i ↦ if i < 2 then within 1 (n i) (r 0) else if i == 2 then r 1 else 0xff
    chr := fun i ↦ VRC6.bank i
    names := vrcNames ((r 2).bits 2 2)
    work := .pick ((r 2).bit 7) (.bank .work 0) .nothing
    write := chip.write, tick := chip.tick, irq := chip.irq }

/-- The Irem H3001 of mapper 65. -/
def h3001 : Mapper :=
  let chip := Boards.h3001
  { prg := swapSlots (r 2) (r 0) (r 1) 0xfe 0xff
    chr := fun i ↦ r (8 + i)
    names := unlessFour chip.names
    power := chip.power, write := chip.write, tick := chip.tick, irq := chip.irq }

/-- The mappers of each submapper, by the value in $5000. The page names only mode
1 for submappers 0 and 3. Their menus run in mode 0 and bank like UNROM. -/
def mappers (submapper : Nat) : List (Nat × Mapper) :=
  let either23 : VRCPins := ⟨[0, 2], [1, 3]⟩
  let either25 : VRCPins := ⟨[1, 3], [0, 2]⟩
  (0, unrom) :: match submapper with
  | 0 => [(1, sxrom false false)]
  | 3 => [(1, h3001)]
  | _ => [(0x01, txrom), (0x02, bnrom), (0x03, cnrom), (0x04, anrom), (0x05, sxrom false false),
      (0x06, sxrom true false), (0x07, sxrom true true), (0x08, gnrom),
      (0x09, if submapper == 1 then pnrom else txrom), (0x0a, hkrom), (0x0b, mapper152),
      (0x0e, tksrom), (0x0f, mapper189), (0x10, mapper26), (0x12, mapper22),
      (0x15, vrc4 either25), (0x18, vrc4 either23), (0x1a, vrc1)] ++
      if submapper == 2 then [(0x0d, txrom)] else []

private def mode : Expr := r 40 &&& 0x1f

/-- What the current mapper has for `part`. Modes that agree share one test. -/
private def choose [BEq α] (submapper : Nat) (part : Mapper → α) (pick : Expr → α → α → α) : α :=
  let arms := (mappers submapper).map fun (m, chip) ↦ (m, part chip)
  let start := part unrom
  let parts := (arms.map (·.2)).eraseDups.filter (· != start)
  parts.foldr (init := start) fun value rest ↦
    let modes := (arms.filter (·.2 == value)).map fun (m, _) ↦ mode.is (n m)
    pick (modes.tail.foldl .either (modes.headD 0)) value rest

private def run (submapper : Nat) (mode : Expr) (part : Mapper → List Action) : List Action :=
  cases mode (((mappers submapper).map fun (m, chip) ↦ (m, part chip)).filter (!·.2.isEmpty))

/-- The outer bank in $5001 and $5002 joins the inner bank. A bit in $5003 says that
only the outer bank drives its line, or in submapper 2 that the inner one may. The
outer bits always count, because the loader of S.C.A.T. copies its patterns from
any bank with the mask clear. -/
private def prgBank (submapper i : Nat) : Expr :=
  let inner := choose submapper (·.prg i) .pick
  let free := if submapper == 2 then r 43 else r 43 ^^^ 0xff
  (inner &&& free) ||| r 41 ||| (r 42 <<< 8)

/-- $5004 limits the inner pattern bank to 256, 128 or 32 KiB. -/
private def chrBank (submapper i : Nat) : Expr :=
  let size := Expr.pick ((r 44).bit 5) (.pick ((r 44).bit 4) 0x1f 0x7f) 0xff
  (choose submapper (·.chr i) .pick &&& size) ||| ((r 46 &&& 0x1f) <<< 3)

/-- Each mapper starts from its power-on state when the menu selects it. Bit 7 of
$5000 locks the supervisor registers until reset. -/
def board (submapper : Nat) : Board :=
  let many := submapper == 1 || submapper == 2
  -- With the other meaning of $5003, the inner banks reach the ROM at power-on too.
  let start := clear (List.range 7 |>.map (40 + ·)) ++ if submapper == 2 then [set 43 0xff] else []
  let idle := clear (List.range 20) ++ if many then MMC3.counter 2 else []
  { name := "SMD172B_FPGA", source := wiki 446
    cpu := ⟨0x6000, 13, choose submapper (·.work) .pick⟩ ::
      prgSlots (prgBank submapper)
    ppu := (List.range 8).map fun i ↦
      ⟨0x400 * i, 10, .bank .chr (chrBank submapper i) ((r 45).bit 2).not⟩
    names := choose submapper (·.names) pickNames
    power := start
    reset := start ++ idle
    write := run submapper mode (·.write) ++
      [when ((Expr.addrIn 0x5000 0x5006).both ((r 40).bit 7).not) [
        when ((addr.is 0x5000).both ((data &&& 0x1f).isNot mode))
          (idle ++ run submapper (data &&& 0x1f) (·.power)),
        .setAt 40 (addr &&& 7) 8 data]]
    read := if many then [hkromRead mode] else []
    tick := run submapper mode (·.tick)
    irq := choose submapper (·.irq) .pick
    fetched := if submapper == 1 then pnromFetched mode else []
    parts := if many then [.a12Counter, .vrc6Sound] else [] }

end SMD172B

end Extended423

open Extended423 in
def Extended423.boards : List Entry :=
  let each := fun (mapper : Nat) (submappers : List Nat) (board : Nat → Board) ↦
    submappers.map fun s ↦ { mapper, submappers := [s], board := board s : Entry }
  each 429 [0, 1, 2] fcfc1 ++ each 432 [0, 1, 2, 3, 4] realtec ++ each 444 [0, 1, 2, 3] nc7000m ++
  each 446 [0, 1, 2, 3] SMD172B.board ++ each 458 [0, 1] k3102 ++ each 474 [0, 1] nrom383 ++ [
  { mapper := 430, board := k831031c },
  { mapper := 433, board := nc20mb }, { mapper := 434, board := s009 },
  { mapper := 435, board := f1002 }, { mapper := 437, board := th2348 },
  { mapper := 438, board := k3071 }, { mapper := 439, board := ys2309 },
  { mapper := 441, board := k841026c }, { mapper := 443, board := nc3000m },
  { mapper := 445, board := dg574b }, { mapper := 447, board := kl06 },
  { mapper := 448, board := k830768c }, { mapper := 449, board := superGamesKing },
  { mapper := 450, board := yy841157c }, { mapper := 452, board := ds927 },
  { mapper := 453, board := realtec8042 }, { mapper := 454, board := unknown454 },
  { mapper := 455, board := n625836 }, { mapper := 456, board := k6c3001a },
  { mapper := 457, board := k810431c }, { mapper := 460, board := fc2940 },
  { mapper := 461, board := cm9309 }, { mapper := 467, board := k472 },
  { mapper := 470, board := inx007t }, { mapper := 471, board := im1 },
  { mapper := 473, board := kj01a18 }, { mapper := 481, board := subor045n },
  { mapper := 487, board := nina08 }, { mapper := 493, board := maxivision30 },
  { mapper := 495, board := n46 }, { mapper := 497, board := suborLogo }]

end Lemurs.NES.Boards
