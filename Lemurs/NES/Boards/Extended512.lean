import Lemurs.NES.Boards.ChineseASIC
import Lemurs.NES.Boards.Discrete
import Lemurs.NES.Boards.Homebrew
import Lemurs.NES.Boards.Konami
import Lemurs.NES.Boards.MMC3Licensed

/-!
# NES 2.0 mappers 512 to 767

Most of these boards belong to one game. Three chips return again and again: the
MMC3, a VRC4 clone behind other address lines, and an MMC1 clone in multicarts.
540 has the chip of 359 and lives with it in `Extended343.lean`.
-/
namespace Lemurs.NES.Boards
open Syntax

namespace Extended512

/-! ## Shared wiring -/

/-- A switched bank of 16 KiB below the last one. -/
private def unrom (bank : Expr) : List Window := [prg 0x8000 14 bank, prg 0xc000 14 (lastPrg 14)]

/-- Consecutive windows of 8 KiB. -/
private def eights (start : Nat) (banks : List Expr) : List Window :=
  banks.zipIdx.map fun (bank, i) ↦ prg (start + 0x2000 * i) 13 bank

/-- A counter that runs on every CPU cycle while `running` and stops at `last`.
The interrupt pin is high from then on. -/
private def countTo (counter last : Nat) (running : Expr) : List Action :=
  [when (running.both ((r counter).lessThan last)) [set counter (r counter + 1)]]

/-! ## MMC3 clones -/

/-- Sachen's MMC3 clone. A register at $4100 swaps the pattern ROM for RAM, or
the console's name tables for four pages on the board. -/
def sachen512 : Board :=
  { mmc3 with
    name := "Sachen Zhongguo Daheng", source := wiki 512
    cpu := workRam :: MMC3.prgWindows
    ppu := (List.range 8).map fun i ↦
      let bank := MMC3.chrBank i
      ⟨0x400 * i, 10, .pick ((r 11).bit 1) (.bank .chrRam bank) (.bank .chr bank)⟩
    names := pickNames ((r 11).is 1) ((List.range 4).map fun i : Nat ↦ .bank .inner i)
      (switchedNames (r 9))
    write := when ((addr &&& 0xc100).is 0x4100) [set 11 (data &&& 3)] :: MMC3.write
    innerBytes := 4096 }

/-- An MMC3 clone that takes two more program bits from its pattern registers.
The fixed banks stay in the first 512 KiB. The page expects the wires to follow
the pattern register that the PPU uses. Here the last written one counts. -/
def sachen9602 : Board :=
  let outer := fun bank : Expr ↦ (r 11 <<< 6) ||| (bank &&& 0x3f)
  { mmc3 with
    name := "Sachen 9602B", source := wiki 513
    cpu := MMC3.workWindow :: prgSlots
      (swapSlots ((r 8).bit 6) (outer (r 6)) (outer (r 7)) 0x3e 0x3f)
    write := MMC3.write ++ [when (((addr &&& 0xe001).is 0x8001).both ((r 8 &&& 7).lessThan 6))
      [set 11 (data >>> 6)]] }

/-- An MMC3 clone with 128 KiB banks around it. The address of a write to $8010
selects them. -/
def cocoma : Board :=
  { mmc3 with
    name := "Brilliant Com Cocoma Pack", source := wiki 516
    cpu := MMC3.workWindow :: MMC3.prgWindows fun bank ↦ (r 11 <<< 4) ||| (bank &&& 0xf)
    ppu := MMC3.chrWindows fun bank ↦ (r 12 <<< 7) ||| (bank &&& 0x7f)
    write := [when ((addr &&& 0x8010).is 0x8010)
      [set 11 (addr &&& 3), set 12 (addr.bits 2 2)] MMC3.write] }

/-- A cartridge version of a disk game. Only the two program registers of its
MMC3 clone are connected. -/
def lh10 : Board where
  name := "Whirlwind Manu LH10"
  source := wiki 522
  cpu := eights 0x6000 [lastPrg 13 1, r 6, r 7] ++
    [⟨0xc000, 13, .bank .work 0⟩, prg 0xe000 13 (lastPrg 13)]
  names := wiredNames
  write := [when ((addr &&& 0xe001).is 0x8000) [set 8 (data &&& 7)],
            when ((addr &&& 0xe001).is 0x8001) [.setAt 0 (r 8) 8 data]]

/-- The FS005 of mapper 176.2 with pattern banks of 2 KiB from registers 0, 1, 2 and 4.
The program never turns the extended mode on, but it writes all eight of its
registers. So the board starts in that mode. -/
def jncota523 : Board :=
  let fs005 := waixing8025 { extended := true, ramControl := true }
  let inverted := (r 8).bit 7
  { fs005 with
    name := "Jncota Fengshenbang", source := wiki 523
    ppu := [(2, 0), (4, 1), (0, 2), (1, 4)].zipIdx.map fun ((a, b), i) ↦
      chr (0x800 * i) 11 (.pick inverted (r a) (r b))
    names := wiredNames
    power := fs005.power ++ [set 19 2] }

/-- Three games of 128 KiB and one of 256 KiB around an MMC3. The first half of
the larger game lives in a second chip, which the image stores last. -/
def st80 : Board :=
  let game := r 11 &&& 3
  { mmc3 with
    name := "ST-80 4-in-1", source := wiki 545
    cpu := MMC3.workWindow :: prgSlots fun i ↦
      let bank := MMC3.prgLines i
      (Expr.pick ((r 11).bit 3 |>.both (bank.bit 4).not) 4 game <<< 4) ||| (bank &&& 0xf)
    ppu := MMC3.chrWindows fun bank ↦
      (game <<< 7) ||| (bank &&& 0x7f) ||| ((r 11).bit 2).not <<< 6
    write := when ((addr &&& 0xf120).is 0xf120) [set 11 (data &&& 0xf)] :: MMC3.write
    reset := [set 11 0] }

/-- The Campus Challenge runs its menu and three games from one MMC3. The page
names no register, so that this follows the program. A write to $5800 picks a
game and its size, and $5000 holds 2 KiB of RAM. Port $5A00 reads 0: nobody
knows how long the contest timer behind bit 7 runs, and no scoreboard answers. -/
def campusChallenge : Board :=
  let line := fun n ↦ (r 11).bit n
  -- Each set line adds 64, 128 or 256 KiB, or frees the bank bit below the next one.
  let program := fun bank : Expr ↦ (bank &&& 7) |||
    (line 0).both ((line 1).not.either (bank.bit 3)) <<< 3 |||
    (line 1).both ((line 2).not.either (bank.bit 4)) <<< 4 ||| line 2 <<< 5
  { mmc3 with
    name := "Nintendo Campus Challenge 1991", source := wiki 555
    evidence := .program
    cpu := ⟨0x5000, 11, .bank .work 4⟩ :: MMC3.workWindow :: MMC3.prgWindows program
    -- The second game also uses pattern RAM, like a TQROM.
    ppu := (List.range 8).map fun i ↦
      let bank := MMC3.chrBank i &&& 0x7f
      ⟨0x400 * i, 10, .pick ((r 11 &&& 7).is 3 |>.both (bank.bit 6))
        (.bank .chrRam bank) (.bank .chr (line 2 <<< 7 ||| bank))⟩
    write := when ((addr &&& 0xfe00).is 0x5800) [set 11 (data &&& 0xf)] :: MMC3.write
    read := [⟨(addr &&& 0xfe00).is 0x5a00, 0, []⟩]
    reset := [set 11 0] }

/-- Rinco's console plays speech from a queue of 1024 bytes and maps any 8 KiB
of the ROM at $6000. The queue drains at the speed of the speech chip, so that
programs keep their pace. The speech itself is silent. -/
def talkman : Board :=
  let first := (r 12).is 0
  let base := Expr.pick first 0 (.pick ((r 12).bit 0) 0xc0 0x100)
  let extra := r 11 &&& .pick first 0xff (.pick ((r 12).bit 0) 0x3f 0x7f)
  { mmc3 with
    name := "Rinco Talkman", source := wiki 594
    cpu := prg 0x6000 13 (base ||| extra) :: MMC3.prgWindows fun bank ↦ base ||| (bank &&& 0x3f)
    ppu := chrSlots fun i ↦
      Expr.pick first (i / 4 : Nat) (r 12 + 1) <<< 8 ||| (MMC3.chrBank i &&& 0xff)
    write := [when ((addr &&& 0xf001).is 0x5000) [when ((r 13).lessThan 1024) [set 13 (r 13 + 1)]],
      when ((addr &&& 0xf001).is 0x5001) [set 13 0, set 14 (data >>> 6), set 15 0],
      when ((addr &&& 0xf001).is 0x9000) [set 11 data]
        [when ((addr >>> 12).is 0xb) [set 12 (data >>> 6)]
          [when ((addr >>> 12).is 9 |>.not) MMC3.write]]]
    read := [⟨(addr &&& 0xf001).is 0x5001, ((r 13).lessThan 512) <<< 6, []⟩]
    -- A byte holds two samples. At 32 kHz it lasts 112 CPU cycles.
    tick := [when (r 13) [set 15 (r 15 + 1),
      when ((r 15).is ((896 : Expr) >>> r 14)) [set 15 0, set 13 (r 13 - 1)]]] }

/-! ## VRC2 and VRC4 clones

Registers 0 to 17 belong to `VRC24`. -/

/-- Two Datach games on a VRC4 clone with pattern RAM. Bit 3 of a pattern bank
selects the game. Only the last written register counts here. -/
def datachPair : Board :=
  let chip := vrc4 ⟨[2], [3]⟩
  { chip with
    name := "Datach 2-in-1", source := wiki 520
    cpu := workRam :: prgSlots fun i ↦ within 5 (VRC24.prgLines i) (r 33)
    ppu := chrSlots fun i ↦ VRC24.chrBank i &&& 7
    write := when ((Expr.addrIn 0xb000 0xefff).both (addr.bit 2).not) [set 33 (data.bit 3)] ::
      chip.write }

/-- A VRC2 clone with a timer of 1024 CPU cycles. The interrupt pin follows bit
10 of the timer, so that it also lets go after 1024 more. -/
def lordOfKing : Board :=
  let chip := vrc2 ⟨[2], [3]⟩
  { chip with
    name := "BTL-900218", source := wiki 524, read := []
    write := chip.write ++ [when ((addr &&& 0xf00c).is 0xf008) [set 33 1],
      when ((addr &&& 0xf00c).is 0xf00c) [set 33 0, set 34 0]]
    tick := [when (r 33) [set 34 ((r 34 + 1) &&& 0x7ff)]]
    irq := (r 34).bit 10 }

/-- A VRC2 clone. Bit 7 of the first four pattern banks selects the name tables. -/
def ax40g : Board :=
  { vrc2 ⟨[0], [1]⟩ with
    name := "AX-40G", source := wiki 527, read := []
    names := (List.range 4).map fun i ↦ page ((VRC24.chrBank i).bit 7) }

/-- A VRC4 clone that switches 16 KiB like the Bandai boards. An optional 93C56
saves the game. The page puts its three inputs on the data lines, but the clock
of the known game appears only on address line A1. -/
def t230 : Board :=
  let eeprom : Microwire := { first := 33, word := 16, addressBits := 8 }
  let chip := vrc4 ⟨[2], [3]⟩
  { chip with
    name := "T-230", source := wiki 529
    cpu := unrom (r 1)
    power := eeprom.power
    write := chip.write ++ onRom
      [when (addr.bit 11) (eeprom.drive (addr.bit 2) (addr.bit 1) (addr.bit 0))]
    read := [⟨(addr >>> 12).is 5, eeprom.output, []⟩] }

/-- A VRC4 clone with crossed bank lines. The game writes its pattern banks from
$A008, $C000, $C008 and $E000, so that the chip's pin A12 follows address line A3. -/
def ax5705 : Board :=
  let group := (addr >>> 12 &&& 0xe) ||| addr.bit 3
  let cross := fun (bank : Expr) (a b : Nat) ↦
    (bank.withBits a 1 (bank >>> b)).withBits b 1 (bank >>> a)
  let pins : VRCPins := ⟨[0], [1]⟩
  { vrc4 pins with
    name := "AX5705", source := wiki 530
    cpu := workRam :: prgSlots fun i ↦ cross (VRC24.prgBank i) 1 3
    ppu := chrSlots fun i ↦ cross (VRC24.chrBank i) 5 6
    write := VRC24.write4 pins.port (group := group) }

/-- A VRC4 clone that can show a name table as patterns from $0C00. -/
def maoZedong : Board :=
  let chip := vrc4 ⟨[0], [1]⟩
  { chip with
    name := "Mao Zedong's Birthday", source := wiki 542
    cpu := prg 0x6000 13 0xf :: VRC24.prgWindows
    ppu := chip.ppu ++ [⟨0xc00, 10, .pick (r 33) (.bank .names 1) (.bank .chr (VRC24.chrBank 3))⟩]
    write := when ((addr &&& 0xf800).is 0xd800) [set 33 1] ::
      when ((addr &&& 0xf800).is 0xe800) [set 33 0] :: chip.write }

/-- A multicart whose chip acts as an MMC3 or as a VRC4, with registers from 16 up. Four
writes to $5000 set the outer banks in turn, and the last one can lock them. -/
def jy215 : Board :=
  let konami := (r 13).bit 7
  let prgBank := fun i ↦ r 12 ||| ((r 13).bit 6 <<< 8) |||
    (.pick konami (VRC24.prgBank i 16) (MMC3.prgBank i) &&& (r 14 &&& 0x3f ^^^ 0x3f))
  let chrMask := (0xff : Expr) >>> (r 13 &&& 0xf ^^^ 0xf)
  let chrBase := r 11 ||| ((r 13).bits 4 2 <<< 8) ||| ((r 12).bit 7 <<< 10) |||
    ((r 13).bit 6 <<< 11)
  { mmc3 with
    name := "JY-215 7-in-1", source := wiki 556
    cpu := ⟨0x6000, 13, .pick (konami.either ((r 10).bit 7)) (.bank .work 0) .nothing⟩ ::
      prgSlots prgBank
    ppu := chrSlots fun i ↦ chrBase ||| (.pick konami (VRC24.chrBank i 16) (MMC3.chrBank i) &&& chrMask)
    names := pickNames konami (vrcNames (r 18)) (switchedNames (r 9))
    power := set 13 0xf :: mmc3.power
    write := [when ((addr >>> 12).is 5 |>.both ((r 14).bit 7).not) [.setAt 11 (r 15) 4 data,
        set 15 ((r 15 + 1) &&& 3), when konami [.send .a12Counter 2 0] [set 29 0, set 32 0]],
      when konami (VRC24.write4 (VRCPins.port ⟨[2], [3]⟩) 16) MMC3.write]
    tick := VRCIrq.tick 28
    irq := VRCIrq.pending 28
    reset := .send .a12Counter 2 0 :: clear [11, 12, 14, 15, 29, 32] ++ [set 13 0xf] }

/-! ## Pattern RAM inside a pattern ROM -/

/-- The page describes both numbers together with mapper 195. -/
def fs303 (mapper : Nat) : Board := { MMC3Licensed.fs303 with source := wiki mapper }

/-- A VRC4 clone with pattern RAM inside the ROM, a third program bank and a
switch for each name table. A PPU write to a pattern bank with bit 7 set chooses the
banks that are RAM, as on mapper 195. Bank bit 8 does not count. -/
def fs306 : Board :=
  let pins : VRCPins := ⟨[10], [11]⟩
  { vrc4 pins with
    name := "Waixing FS306", source := wiki 544
    cpu := workRam :: eights 0x8000 [r 0, r 1, r 33, lastPrg 13]
    ppu := (List.range 8).map fun i ↦
      let bank := VRC24.chrBank i
      ⟨0x400 * i, 10, .pick (MMC3Licensed.FS303.isRam 40 bank) (.bank .chrRam bank) (.bank .chr bank)⟩
    names := (List.range 4).map fun i ↦ page (r (34 + i))
    power := set 33 (lastPrg 13 1) :: MMC3Licensed.FS303.power 40
    write := VRC24.write4 pins.port ++ [when (((addr >>> 12).is 9).both (pins.port.is 3))
      [when (addr.bit 2) [.setAt 34 (addr &&& 3) 4 (data &&& 1)] [set 33 (data &&& 0x1f)]]]
    stored := MMC3Licensed.FS303.stored 40 (.regAt 4 (addr >>> 10) 8) 0x04 }

/-! ## Banks for each tile -/

/-- Konami's Q-Ta adapter. A second name table in the chip, QTRAM, holds one
byte for each tile. It picks the pattern RAM or a font of 16 × 16 dots with one
bit per pixel. The chip also turns JIS character codes into tile numbers.

Registers 0 to 13 keep the writes to $D000 to $DD00. 14 is the QTRAM byte of the
current tile, 15 is 1 during background patterns, and 16 to 18 are the counter,
its interrupt and the glyph number. -/
def konamiQTa : Board :=
  let program := fun n : Nat ↦ Expr.pick ((r n).bit 6) (16 + (r n &&& 0x3f)) (r n &&& 0xf)
  let work := fun (start n : Nat) ↦
    (⟨start, 12, .bank .work (((r n).bit 3 <<< 1) ||| (r n &&& 1))⟩ : Window)
  let stack := (r 10).bit 1
  let shadow := ((Expr.pick stack (addr.bit 11) (addr.bit 10)) <<< 10) ||| (addr &&& 0x3ff)
  let background := (r 15).both (addr.lessThan 0x2000)
  -- The font's wires put the two halves of a glyph's line next to each other.
  let font := ((r 14 &&& 0x3f) <<< 11) ||| (addr.bits 5 7 <<< 4) ||| ((addr &&& 7) <<< 1) |||
    addr.bit 4
  let code := fun n : Nat ↦ r n - 0x20
  -- 96 columns and 96 rows in blocks of 32 by 16. The font skips the empty rows.
  let position := (code 12 &&& 31) ||| ((code 13 &&& 15) <<< 5)
  let block := (((code 12 >>> 5) + (code 13 >>> 4) * 3) <<< 1) ||| position.bit 8
  let third := Expr.pick (block.lessThan 6) ((block >>> 1).wires [0, 1])
    (.pick (block.lessThan 18) (block - 2) (.pick (block.lessThan 34) (block - 18) 13))
  let glyph := (third <<< 8) ||| (position &&& 0xff)
  let latch := (r 7 <<< 8) ||| r 6
  { name := "Konami Q-Ta", source := wiki 547
    cpu := [work 0x6000 0, work 0x7000 1] ++
      eights 0x8000 [program 2, program 3, program 4, lastPrg 13]
    ppu := [⟨0, 12, .bank .chrRam (r 5 &&& 1)⟩, ⟨0x1000, 12, .bank .chrRam 1⟩]
    names := (List.range 4).map fun i ↦
      .bank .names (.pick stack (i / 2 : Nat) (i % 2 : Nat)) ((r 10).bit 0).not
    innerBytes := 2048
    write := [when ((addr >>> 12).is 0xd |>.both ((addr.bits 8 4).lessThan 14))
      (.setAt 0 (addr.bits 8 4) 16 data :: cases (addr.bits 8 4) [
        (8, [set 17 0, set 9 ((r 9).withBits 1 1 (r 9))]),
        (9, [set 17 0, when (data.bit 1) [set 16 latch]]),
        (12, [set 18 glyph]), (13, [set 18 glyph])])]
    read := [⟨(addr >>> 8).is 0xdc, (r 18 <<< 2) ||| (r 11 &&& 3), []⟩,
      ⟨(addr >>> 8).is 0xdd, (r 18 >>> 6) ||| 0x40 ||| ((r 11).bit 2 <<< 7), []⟩]
    tick := [when ((r 9).bit 1)
      [when ((r 16).is 0xffff) [set 16 latch, set 17 1] [set 16 (r 16 + 1)]]]
    irq := r 17
    stored := [when ((addr.atLeast 0x2000).both ((r 10).bit 0)) [.poke .inner shadow data]]
    -- An attribute address precedes the patterns of the background only.
    presented := [when (addr.bit 13)
      [when ((addr &&& 0x3c0).isNot 0x3c0) [set 14 (.peek .inner shadow)]]
      [when (Expr.before.bit 13) [set 15 ((Expr.before &&& 0x3c0).is 0x3c0)]]]
    supply := [
      ⟨background.both ((r 14).bit 6).not,
        .peek .chrRam (((r 14 &&& 1) <<< 12) ||| (addr &&& 0xfff)), []⟩,
      ⟨background.both (addr.bit 3), .pick ((r 14).bit 7) 0xff 0, []⟩,
      ⟨background, .peek .chr font, []⟩] }

/-- A C and BASIC course. Its font has up to 16384 tiles. The second name table
holds the high bits of each tile number, and the board reads them along with the
low ones. Every write to the ROM swaps the program bank and the picture mode. -/
private def chineseBasic (supply : List Reply) : Board where
  name := "C/E BASIC"
  source := wiki 560
  cpu := [workRam, prg 0x8000 15 (r 0)]
  names := sideBySide
  power := [set 0 1]
  reset := [set 0 1]
  write := onRom [set 0 (r 0 ^^^ 1)]
  -- The console's second page already holds what the board's own copy would.
  presented := [when (addr.bit 13 |>.both (Expr.before.bit 13).not)
    [set 1 (.peek .names (0x400 ||| (addr &&& 0x3ff)))]]
  supply

/-- Hongda keeps the second bit plane in the upper half of the ROM. Large tiles
have one plane. -/
def hongdaBasic : Board :=
  let tile := ((addr.bits 4 9) <<< 3) ||| (addr &&& 7)
  chineseBasic [
    ⟨(addr.lessThan 0x2000).both (r 0).not, .peek .chr ((addr.bit 3 <<< 16) ||| tile), []⟩,
    ⟨addr.lessThan 0x2000, .peek .chr (((r 1 &&& 0x3f) <<< 11) ||| (tile &&& 0x7ff)), []⟩]

/-- Subor switches the planes on with the two highest bits. The page writes A8
where only the plane line A3 gives the colors that it describes. -/
def suborBasic : Board :=
  let large := (addr.lessThan 0x2000).both (r 0) |>.both (r 1 >>> 6 |>.isNot 0)
  chineseBasic [⟨large.both (.pick (addr.bit 3) ((r 1).bit 6) ((r 1).bit 7)),
      .peek .chr (((r 1 &&& 0x1f) <<< 12) ||| (addr &&& 0xff7) ||| ((r 1).bit 5 <<< 3)), []⟩,
    ⟨large, 0, []⟩]

/-! ## Multicarts around an MMC1

Registers 0 to 5 belong to `MMC1`. Registers 2 and 3 are its pattern banks. -/

/-- Eight games around an MMC1 clone. The outer bank arrives one bit at a time in
bit 3 of writes to $5000. Each game has its own place in two RAM chips. -/
def ch501 : Board :=
  let game := r 12
  MMC1.clone 543 "CH-501 5-in-1" (fun high ↦ within 4 (MMC1.prgBank high 0 0xf) (game &&& 7))
    (fun high ↦ MMC1.chrBank high)
    [when ((addr >>> 12).is 5) [
      set 10 (r 10 ||| data.bit 3 <<< r 11), set 11 (r 11 + 1),
      when ((r 11).is 4) [set 12 (r 10), set 10 0, set 11 0]]] []
    [⟨0x6000, 13, .pick ((r 4).bit 4) .nothing (.bank .work
      (.pick (game.bit 1) (4 ||| (game.bit 2 <<< 1) ||| game.bit 0)
        ((game.bit 0 <<< 1) ||| (r 2).bit 3)))⟩]

/-- Chess games around an MMC1 clone. In the first three outer banks a plain
latch selects the program and the patterns. Reset returns to the menu. -/
def jy820845 : Board :=
  let serial := ((r 10).bits 1 2).is 3
  let plain := ((r 10 &&& 7) <<< 2) ||| ((r 11).bit 4 <<< 1)
  let patterns := ((r 10).bits 1 2 <<< 3) ||| ((r 11 &&& 3) <<< 1)
  let half := fun high : Bool ↦ ((if high then 1 else 0 : Nat) : Expr)
  MMC1.clone 550 "JY820845C 7-in-1"
    (fun high ↦ .pick serial (within 3 (MMC1.prgBank high 0 0xf) 3) (plain ||| half high))
    (fun high ↦ .pick serial (within 3 (MMC1.chrBank high) 3) (patterns ||| half high))
    [when (addr.atLeast 0x8000) [set 11 data]
      [when ((addr >>> 12).is 7 |>.both ((r 10).bit 3).not) [set 10 (addr &&& 0xf)]]]
    (clear [10]) [workRam]

/-! ## Discrete logic -/

/-- Subor's boards pick the pattern table by the name table that the PPU read
last. A scroll across the seam then switches patterns in the middle of a line.
Register 1 stacks the name tables, 2 turns the switch on and 3 is the page. -/
private def subor (mapper : Nat) : Board where
  name := "Subor"
  source := wiki mapper
  cpu := [workRam, prg 0x8000 15 (r 0)]
  names := pickNames (r 1) stacked sideBySide
  presented := [when (addr.bit 13 |>.both (Expr.before.bit 13).not)
    [set 3 (.pick (r 1) (addr.bit 11) (addr.bit 10))]]
  -- Writes always reach the plain address.
  supply := [⟨(r 2).both (addr.lessThan 0x1000), .peek .chrRam (r 3 <<< 12 ||| addr), []⟩]

def suborKaraoke : Board :=
  { subor 514 with
    name := "Subor Karaoke"
    write := onRom [set 0 (data &&& 0x3f), set 1 (data.bit 6).not, set 2 (data.bit 7)] }

/-- Subor's educational computers. The speech chip is always ready and says
nothing. The disk controller is missing. -/
def subor999 : Board :=
  -- Bit 6 is line A20 of the joined ROMs in both modes.
  let low := Expr.pick (r 4) (((r 0 &&& 0x3f) <<< 1) ||| (r 0 &&& 0x40)) (r 0 &&& 0x7f)
  -- The secondary RAM comes first in the chip, and the primary bank follows it.
  let source := fun bank : Expr ↦ Source.pick ((r 0).bit 7) (.bank .work bank) (.bank .prg bank)
  { subor 518 with
    name := "Subor SB-97"
    cpu := [workRam 16, ⟨0x8000, 14, source low⟩,
      ⟨0xc000, 14, .pick (r 4) (source (low ||| 1)) (.bank .prg 0)⟩]
    write := cases (addr >>> 8) [(0x50, [set 0 data]),
      (0x52, [set 1 (data.bit 0), set 2 (data.bit 1), set 4 (data.bit 2)])]
    read := [⟨(addr >>> 8).is 0x53, 0x8f, []⟩] }

/-- A karaoke cartridge with a slot for another one. The last 1 MiB is its own
ROM. The YM2413 sound chip is missing, and the microphone hears nothing. -/
def noraebang : Board where
  name := "Family Noraebang"
  source := wiki 515
  cpu := [⟨0x8000, 14, .pick ((r 0).bit 7) (.bank .prg (slot + (r 0 &&& 0x3f)))
      (.pick slot (.bank .prg ((r 0 &&& 0x7f) % slot)) .nothing)⟩, prg 0xc000 14 (lastPrg 14)]
  names := wiredNames
  write := [when ((addr &&& 0xe00f).is 0x8000) [set 0 data]]
  read := [⟨(addr &&& 0xe003).is 0x6003, 0, []⟩]
where slot : Expr := .banks .prg 14 - 64

/-- A karaoke cartridge. The microphone at $6000 hears nothing. -/
def kkachi : Board where
  name := "Kkachi-wa Nolae Chingu"
  source := wiki 517
  cpu := unrom (r 0)
  names := wiredNames
  write := onRom [set 0 data]
  read := [⟨(addr &&& 0xe000).is 0x6000, 0, []⟩]

/-- A multicart that latches the address and the data of a write. Solder pads
can replace the low address bits, so that a menu finds its version. -/
def eh8813 : Board :=
  let wide := (r 0).bit 7 |>.not
  let bank := r 0 &&& 0x3f
  { name := "EH8813A", source := wiki 519
    cpu := halves bank wide
    ppu := [chr 0 13 (r 1 &&& 0x7f)]
    names := pickNames ((r 1).bit 7) stacked sideBySide
    write := onRom [when ((r 0).bit 8) [set 1 ((r 1).withBits 0 2 data)] [set 0 addr, set 1 data]]
    read := [rewired ((r 0).bit 6) [halfBank bank wide 0, halfBank bank wide 1] (padLines 4)]
    reset := [set 0 0, set 1 0] }

/-- One bank register at $5020. -/
def dreamtech : Board where
  name := "DREAMTECH01"
  source := wiki 521
  cpu := unrom (r 0)
  names := wiredNames
  write := [when ((addr &&& 0xf030).is 0x5020) [set 0 (data &&& 0xf)]]

/-- Kaiser's simpler circuit for games that used a VRC2. -/
def ks7021 : Board where
  name := "Kaiser KS-7021A"
  source := wiki 525
  cpu := workRam :: unrom (r 8)
  ppu := chrSlots r
  names := pickNames (r 9) stacked sideBySide
  write := cases (addr >>> 12) [(8, [set 8 (data.bits 1 3)]), (9, [set 9 (data &&& 1)]),
    (0xb, [.setAt 0 addr 8 data])]

/-- Eight pattern banks, four program banks and a counter of CPU cycles. The
interrupt pin follows bit 12 of the counter. The page cannot tell the two
counter registers apart, so that each of them clears it. -/
def bj56 : Board where
  name := "BJ-56"
  source := wiki 526
  cpu := workRam :: prgSlots fun i ↦ r (8 + i)
  ppu := chrSlots r
  names := wiredNames
  power := (List.range 4).map fun i ↦ set (8 + i) (lastPrg 13 (3 - i))
  write := onRom
    [when ((addr &&& 0xf).lessThan 12) [.setAt 0 addr 16 data] [when (addr.bit 0) [set 16 0]]]
  tick := [set 16 ((r 16 + 1) &&& 0x1fff)]
  irq := (r 16).bit 12

/-- Two games. The registers look like those of an FME-7 without its index, and
the interrupt is a VRC4's. Address line A14 selects the game. Registers 16 to 23
hold the pattern banks, 24 and 25 the program banks and 28 to 32 the interrupt. -/
def sunsoftPair : Board :=
  let second := r 34
  let bank := fun e : Expr ↦ .pick second (16 + (e &&& 0x1f)) (e &&& 0xf)
  { name := "831128C 2-in-1", source := wiki 528
    cpu := ⟨0x6000, 13, .pick ((r 33).is 1) (.bank .work 0) (.bank .prg (bank (r 33)))⟩ ::
      eights 0x8000 ([r 24, r 25, 0x1e, 0x1f].map bank)
    ppu := chrSlots fun i ↦ (second <<< 8) ||| r (16 + i)
    names := vrcNames (r 26)
    -- $A000 and $C000 differ in A13 and A14.
    write := [when (((addr &&& 0xf000).is 0xa000).either ((addr &&& 0xf000).is 0xc000))
      (set 34 (addr.bit 14) :: when ((addr &&& 0xf).lessThan 8) [.setAt 16 addr 8 data] ::
        cases (addr &&& 0xf) [(8, [set 33 data]), (9, [set 24 data]), (0xa, [set 25 data]),
          (0xc, [set 26 (data &&& 3)]), (0xd, VRCIrq.setControl 28), (0xe, VRCIrq.acknowledge 28),
          (0xf, VRCIrq.setLatch 28)])]
    tick := VRCIrq.tick 28
    irq := VRCIrq.pending 28 }

/-- CNROM with a latch of 4 bits that the program reads back from $E000. Its
lowest bit also selects the patterns. -/
def sachen3014 : Board where
  name := "Sachen 3014"
  source := wiki 533
  cpu := [prg 0x8000 15 0]
  ppu := [chr 0 13 ((r 0).bit 4)]
  names := wiredNames
  write := onRom [set 0 data]
  conflicts := true
  read := [⟨(addr >>> 12).is 0xe, (Expr.mapped &&& 0xf0) ||| (r 0 >>> 4), []⟩]

/-- RAM covers the middle of the ROM, from $B800 to $D7FF. A counter interrupts
after 7560 CPU cycles. The known image does not list the RAM in its header. -/
def lh53 : Board where
  name := "Whirlwind Manu LH53"
  source := wiki 535
  cpu := [prg 0x6000 13 (r 0), prg 0x8000 15 3, ⟨0xb800, 11, .bank .inner 3⟩,
    ⟨0xc000, 12, .bank .inner 0⟩, ⟨0xd000, 11, .bank .inner 2⟩]
  innerBytes := 0x2000
  names := wiredNames
  write := cases (addr >>> 12) [(0xe, [set 1 (data.bit 1), set 2 0]), (0xf, [set 0 data])]
  tick := countTo 2 7560 (r 1)
  irq := (r 2).is 7560

/-- One register moves two windows of a cartridge that began as a disk. -/
def superSoccer : Board where
  name := "60-1064-16L"
  source := wiki 538
  cpu := eights 0x6000
    [r 0 ||| 1, .pick ((r 0).bit 0 |>.both ((r 0).bit 3).not) 10 (r 0 &&& 0xe), 13, 14, 15]
  names := wiredNames
  write := [when ((addr >>> 13).is 6) [set 0 (data &&& 0xf)]]

/-- Six small ranges of work RAM lie over the ROM of this former disk game.
Each of them gets its own part of the 8 KiB, because the page names no wires. -/
def palthena : Board :=
  let within := fun (first last : Nat) ↦ Expr.addrIn first last
  let covered := (within 0x6000 0x60ff).either (within 0x6200 0x62ff)
    |>.either (within 0x6400 0x65ff) |>.either (within 0x8200 0x82ff)
    |>.either (within 0xd000 0xd1ff) |>.either (within 0xdf00 0xdfff)
  -- $6000 goes to $1800, $8200 to $1400, and $D000 to $1000.
  let cell := .pick (addr.bit 15)
    (.pick (addr.bit 14) (addr &&& 0x1fff) (0x1400 ||| (addr &&& 0xff)))
    (0x1800 ||| (addr &&& 0x7ff))
  { name := "Hikari Shinwa", source := wiki 539
    cpu := eights 0x6000 [13, 12, r 0, 14, 15] ++ [⟨0xc000, 12, .bank .work 0⟩]
    names := pickNames (r 1) stacked sideBySide
    write := when covered [.poke .work cell data] ::
      cases (addr >>> 12) [(0xa, [set 0 (data &&& 0xf)]), (0xf, [set 1 (data.bit 3)])]
    read := [⟨covered, .peek .work cell, []⟩] }

/-- The low bits of the address select everything on this multicart. -/
def littleCom : Board where
  name := "LittleCom 160-in-1"
  source := wiki 541
  cpu := halves ((r 0).bits 2 6) ((r 0).bit 1).not
  names := switchedNames ((r 0).bit 0)
  write := [when (addr.atLeast 0xc000) [set 0 addr]]

/-- An address latch that waits for a second write. A counter interrupts while
its multiple of 640 CPU cycles has bits 0, 2 and 5 set, first after 23680. -/
def ctc15 : Board where
  name := "Co Tung CTC-15"
  source := wiki 548
  cpu := [workRam, prg 0x8000 14 (r 0), prg 0xc000 14 3]
  names := wiredNames
  power := [set 0 7, set 1 7]
  write := cases (addr >>> 11) [
    (9, [set 1 (addr.wires [5, 3, 2]), when (addr.bit 2) [set 2 0, set 3 0]]),
    (10, [set 0 (r 1 ^^^ 5)])]
  tick := [when ((r 1).bit 0).not
    [when ((r 2).is 639) [set 2 0, set 3 (r 3 + 1)] [set 2 (r 2 + 1)]]]
  irq := (r 3 &&& 37).is 37

/-- A ROM bank at $6000. The page names no register. The game selects each bank
twice, once with address bits 2 to 5 of a write to $D903, as on the KS-7016, and
once with the low bits of $5430. Both agree. -/
def ks7016b : Board where
  name := "Kaiser KS-7016B"
  source := wiki 549
  evidence := .program
  cpu := [prg 0x6000 13 (r 0), prg 0x8000 15 2]
  names := wiredNames
  write := [when ((addr &&& 0xd903).is 0xd903) [set 0 (addr.bits 2 4)]]

/-- Program banks of 16 KiB in four layouts, and 8 KiB of patterns. -/
def jncota551 : Board :=
  let bank := ((r 2) <<< 3) ||| (r 1)
  let fixed := Expr.pick ((r 0).bit 1) (.pick ((r 0).bit 0) 6 0) (.pick ((r 0).bit 0) 7 1)
  { name := "Jncota 178", source := wiki 551
    cpu := [workRam, prg 0x8000 14 (.pick (r 0) bank (bank &&& 0xfffe)),
      prg 0xc000 14 (bank ||| fixed)]
    ppu := [chr 0 13 (r 3)]
    names := wiredNames
    write := [when ((addr >>> 11).is 9) (cases (addr &&& 3) [(0, [set 0 (data.bits 1 2)]),
      (1, [set 1 (data &&& 7)]), (2, [set 2 data]), (3, [set 3 data])])] }

/-- 16 KiB of ROM at $C000. A wired byte answers below it as a protection. -/
def sachen3013 : Board where
  name := "Sachen 3013"
  source := wiki 553
  cpu := [prg 0xc000 14 0]
  names := wiredNames
  read := [⟨(addr >>> 14).is 2, 0x3a, []⟩]

/-- Reads of certain addresses switch the ROM at $6000 and the patterns together. The
page lists the addresses that the game uses and wants A1 high, except at $FFFC. -/
def ks7010 : Board where
  name := "Kaiser KS-7010"
  source := wiki 554
  cpu := eights 0x6000 [r 0, 10, 11, 6, 7]
  ppu := [chr 0 13 (r 0)]
  names := wiredNames
  read := [⟨((Expr.addrIn 0xcab6 0xcad6).both (addr.bit 1)).either (addr.is 0xebe2)
    |>.either (addr.is 0xee32) |>.either (addr.is 0xfffc), .mapped, [set 0 (addr.bits 2 4)]⟩]

/-- Another former disk game on an MMC3 clone. The page names no register. The
game writes its program banks like an MMC3, and bit 5 of pattern register 5
stacks the name tables. -/
def lg25 : Board where
  name := "NTDEC 2718"
  source := wiki 557
  evidence := .program
  cpu := workRam :: MMC3.prgWindows
  names := pickNames ((r 5).bit 5) stacked sideBySide
  power := [set 7 1]
  write := [when ((addr &&& 0xe001).is 0x8000) MMC3.selectBank,
            when ((addr &&& 0xe001).is 0x8001) MMC3.setBank]

/-- One bank of 32 KiB. The chip crosses data lines 0 and 1 until a mode bit
straightens them. A 93C66 or battery-backed RAM saves the game. -/
def yc0309 : Board :=
  let pair := Expr.pick ((r 2).bit 0) (data &&& 3) (data.wires [0, 1])
  let eeprom : Microwire := { first := 10, offset := (Expr.banks .work 9 - 1) <<< 9 }
  { name := "Yancheng YC-03-09", source := wiki 558
    cpu := [⟨0x6000, 13, .pick ((Expr.banks .work 9).is 1) .nothing (.bank .work 0)⟩,
      prg 0x8000 15 (r 1 <<< 4 ||| (r 0 ||| .pick ((r 2).bit 2) 0 3))]
    names := wiredNames
    power := eeprom.power
    reset := clear [0, 1, 2]
    write := [when ((addr >>> 8).is 0x50) [set 0 ((data &&& 0xc) ||| pair)],
      when ((addr &&& 0xfb00).is 0x5100) [set 1 pair],
      when ((addr >>> 8).is 0x52) (eeprom.drive (data.bit 2) (pair.bit 1) (pair.bit 0)),
      when ((addr >>> 8).is 0x53) [set 2 data]]
    read := [⟨(addr >>> 8).is 0x55, eeprom.output <<< 2, []⟩] }

/-- 512 KiB of flash memory that the program can rewrite, as on an UNROM 512. Five writes
shift a bank number in. The board's own 16 KiB of RAM fill the PPU's whole space. -/
def mrom512 : Board :=
  let flash := sst39 1
  let pages := fun first : Nat ↦ (List.range 4).map fun i ↦ Source.bank .chrRam (first + i : Nat)
  { name := "NES-4MROM-512", source := wiki 595
    cpu := [workRam, flash.window 0x8000 14 (r 0), flash.window 0xc000 14 (lastPrg 14)]
    ppu := [⟨0, 13, .bank .chrRam 0⟩]
    names := pages 8, upper := pages 12
    alwaysPatterns := 0x4000
    innerBytes := 2
    power := flash.power
    write := onRom [when (addr.bit 14) [set 0 ((r 0 >>> 1) ||| (data &&& 1) <<< 4)]
      (flash.write ((r 0 <<< 14) ||| (addr &&& 0x3fff)))] }

/-! ## Broke Studio's Rainbow

The board's own RAM of 8 KiB serves the CPU and the PPU.

| Registers | Contents |
| --- | --- |
| 0 to 7, 14 and 15 | Program banks at $8000 and $6000, with the chip in the high bits |
| 8 to 13 | $4100, $4115, $4120, $4121, $4124 and $4125 |
| 16 to 23 | Banks and layouts of the name tables |
| 24 to 39 | Pattern banks |
| 40 to 47, 57, 59, 61 and 62 | Scanline interrupt |
| 48 to 51 | CPU cycle interrupt |
| 52 to 56 | Address and step in the board's RAM, and the moved vectors. Bits 8 and 9 of 54 are $4190 |
| 58 and 60 | Background patterns follow, and the extra byte of the current tile |
| 63 | The CPU cycle that cleared the parity bit | -/
namespace Rainbow

private def port (n : Nat) : Expr := addr.is (0x4100 + n : Nat)

/-- Step `i` within a bank of `2 ^ shift` steps. -/
private def step (bank : Expr) (shift i : Nat) : Expr :=
  (bank <<< shift) ||| ((i % (1 <<< shift) : Nat) : Expr)

/-- The program bank of 4 KiB in window `i`, with its chip in bit 15. -/
private def program (i : Nat) : Expr :=
  let part := fun (register shift : Nat) ↦
    (r register &&& 0x8000) ||| step (r register &&& 0x7ff) shift i
  let pair := part (i / 2 * 2) 1
  let half := part (i / 4 * 4) 2
  .pick ((r 8).bit 2) (r i) (.pick ((r 8).bit 1)
    (.pick ((r 8).bit 0) pair (if i < 4 then half else pair)) (.pick ((r 8).bit 0) half (part 0 3)))

private def programWindow (i : Nat) : Window :=
  let bank := program i &&& 0x3fff
  ⟨0x8000 + 0x1000 * i, 12, .pick ((program i).bit 15) (.bank .work bank) (.bank .prg bank)⟩

private def workWindow (i : Nat) : Window :=
  let small := (r 8).bit 7
  let register := Expr.pick small (r (14 + i)) (r 14)
  let bank := Expr.pick small (register &&& 0x7ff) (((register &&& 0x7ff) <<< 1) ||| (i : Nat))
  ⟨0x6000 + 0x1000 * i, 12, .pick (register.bit 15) (.pick (register.bit 14)
    (.bank .inner (.pick small (register &&& 1) (i : Nat))) (.bank .work bank)) (.bank .prg bank)⟩

private def chip (code : Expr) (zero one two three : Source) : Source :=
  .pick (code.bit 1) (.pick (code.bit 0) three two) (.pick (code.bit 0) one zero)

/-- Patterns by 1 KiB. Windows of 512 bytes are too small for this map, so that
`supply` reads and `stored` writes them. -/
private def patternWindow (i : Nat) : Window :=
  let part := fun shift : Nat ↦ step (r (24 + (i >>> shift))) shift i
  let bank := Expr.pick ((r 10).bit 2) (r (24 + 2 * i) >>> 1) (.pick ((r 10).bit 1)
    (.pick ((r 10).bit 0) (part 0) (part 1)) (.pick ((r 10).bit 0) (part 2) (part 3)))
  ⟨0x400 * i, 10, chip (r 10 >>> 6) (.bank .chr bank) (.bank .chrRam bank ((r 10).bit 2).not)
    (.bank .inner (i % 4 : Nat)) (.bank .names (i % 2 : Nat))⟩

private def nameTable (i : Nat) : Source :=
  let bank := r (16 + i)
  chip (r (20 + i) >>> 6) (.bank .names (bank &&& 1)) (.bank .chrRam bank)
    (.bank .inner (bank &&& 3)) (.bank .chr bank)

private def start : List Action :=
  clear [0, 8, 10, 16, 17, 20, 21, 22, 23, 24, 41, 42, 44, 45, 46, 49, 51, 54] ++
    [set 18 1, set 19 1, set 43 135]

private def write : List Action :=
  let low := fun (old : Expr) ↦ old.withBits 0 8 data
  let high := fun (old : Expr) ↦ old.withBits 8 8 data
  let bank := addr ^^^ 8
  let pattern := Expr.regAt 24 addr 16
  let channel := addr - 0x41a0
  [when (Expr.addrIn 0x4106 0x410f) [.setAt 0 bank 16 (high (.regAt 0 bank 16))],
   when (Expr.addrIn 0x4116 0x411f) [.setAt 0 bank 16 (low (.regAt 0 bank 16))],
   when (Expr.addrIn 0x4126 0x412d) [.setAt 16 (addr + 2) 8 data],
   when (Expr.addrIn 0x4130 0x413f) [.setAt 24 addr 16 (pattern.withBits 8 8 (data &&& 0x3f))],
   when (Expr.addrIn 0x4140 0x414f) [.setAt 24 addr 16 (low pattern)],
   -- The sound registers are a VRC6's without its speed control.
   when (Expr.addrIn 0x41a0 0x41a8) [.send .vrc6Sound (channel +
     .pick (channel.lessThan 3) 0x9000 (.pick (channel.lessThan 6) 0x9ffd 0xaffa)) data]] ++
  cases (addr - 0x4100) [(0x00, [set 8 data]), (0x15, [set 9 (data &&& 1)]), (0x20, [set 10 data]),
    (0x21, [set 11 (data &&& 0x1f)]), (0x24, [set 12 data]), (0x25, [set 13 (data &&& 3)]),
    (0x50, [set 40 data]), (0x51, [set 41 1]), (0x52, [set 41 0, set 42 0, set 61 0]),
    (0x53, [set 43 (.pick data (.pick (data.lessThan 171) data 170) 1)]), (0x57, [set 63 .cycle]),
    (0x58, [set 48 (high (r 48))]), (0x59, [set 48 (low (r 48))]),
    (0x5a, [set 49 (data &&& 7), set 51 0, when (data.bit 0) [set 50 (r 48)]]),
    (0x5b, [set 51 0, set 49 ((r 49).withBits 0 1 (r 49 >>> 1))]),
    (0x5c, [set 52 (high (r 52))]), (0x5d, [set 52 (low (r 52))]), (0x5e, [set 53 data]),
    (0x5f, [.poke .inner (r 52) data, set 52 (r 52 + r 53)]),
    (0x6b, [set 54 ((r 54).withBits 0 2 data)]), (0x90, [set 54 ((r 54).withBits 8 2 data)]),
    (0x6c, [set 55 (high (r 55))]), (0x6d, [set 55 (low (r 55))]),
    (0x6e, [set 56 (high (r 56))]), (0x6f, [set 56 (low (r 56))])]

private def scanlineIrq : Expr := (r 41).both (r 42)
private def cycleIrq : Expr := ((r 49).bit 0).both (r 51)

/-- Control bit `n` moves the vector at `first` to the address in `register`. -/
private def vector (n first register : Nat) : List Reply := [
  ⟨(addr.is (first : Expr)).both ((r 54).bit n), r register, []⟩,
  ⟨(addr.is (first + 1 : Nat)).both ((r 54).bit n), r register >>> 8, []⟩]

private def read : List Reply := [
  ⟨port 0x00, r 8, []⟩, ⟨port 0x20, r 10, []⟩, ⟨port 0x50, .pick (r 45) (r 44) 0xff, []⟩,
  -- Dot 256 comes 85 CPU cycles after the start of a line.
  ⟨port 0x51, (r 45 <<< 6) ||| ((r 45).both ((r 62).atLeast 85) <<< 7), [set 42 0, set 61 0]⟩,
  ⟨port 0x54, r 61, []⟩, ⟨port 0x57, (.cycle - r 63) <<< 7, []⟩,
  ⟨port 0x5f, .peek .inner (r 52), [set 52 (r 52 + r 53)]⟩,
  -- Version 1, as an emulator.
  ⟨port 0x60, 0x21, []⟩, ⟨port 0x61, (scanlineIrq <<< 7) ||| (cycleIrq <<< 6), []⟩,
  -- No message arrives, and each one leaves at once.
  ⟨port 0x90, (r 54).bits 8 2, []⟩, ⟨port 0x91, 0, []⟩, ⟨port 0x92, 0x80, []⟩] ++
  vector 0 0xfffa 55 ++ vector 1 0xfffe 56

/-- A write to pattern RAM in a window of 512 bytes. -/
private def stored : List Action := [when ((addr.lessThan 0x2000).both ((r 10 &&& 0xc4).is 0x44))
  [.poke .chrRam ((Expr.regAt 24 (addr >>> 9) 16 <<< 9) ||| (addr &&& 0x1ff)) data]]

private def tile : Expr := (addr &&& 0x3c0).isNot 0x3c0
private def control : Expr := .regAt 20 (addr >>> 10) 4

/-- The layout of a name table adds colors (bit 8 of register 60) or a pattern
bank (bit 9) to each tile. An attribute address precedes background patterns. -/
private def presented : List Action := [when (addr.bit 13)
  [when tile [set 60 (((control &&& 3) <<< 8) |||
    .peek .inner ((control.bits 2 2 <<< 10) ||| (addr &&& 0x3ff)))]]
  [when (Expr.before.bit 13) [set 58 ((Expr.before &&& 0x3c0).is 0x3c0)]]]

private def supply : List Reply :=
  let pattern := addr.lessThan 0x2000
  let byte := fun (bank : Expr) (shift : Nat) ↦
    let offset := (bank <<< shift) ||| (addr &&& ((1 <<< shift) - 1 : Nat))
    Expr.pick ((r 10).bit 6) (.peek .chrRam offset) (.peek .chr offset)
  [⟨(addr.bit 13).both (control.bit 5) |>.both (r 45), .pick tile (r 12) (r 13 * 0x55), []⟩,
   ⟨(addr.bit 13).both tile.not |>.both ((r 60).bit 8), (r 60).bits 6 2 * 0x55, []⟩,
   ⟨(pattern.both (r 58)).both ((r 60).bit 9), byte ((r 11 <<< 6) ||| (r 60 &&& 0x3f)) 12, []⟩,
   ⟨pattern.both ((r 10 &&& 0x84).is 4), byte (.regAt 24 (addr >>> 9) 16) 9, []⟩]

/-- Three reads of one name table address in a row mark a new line, as on the
MMC5. Registers 47 and 57 hold the address and its count. -/
private def fetched : List Action := [set 59 0, when ((addr.bit 13).both (addr.is (r 47)))
  [set 57 (r 57 + 1), when ((r 57).is 2) [
    when (r 45) [set 44 (r 44 + 1)] [set 45 1, set 44 0],
    set 46 ((r 44).is (r 40)), set 62 0]]
  [set 57 0], set 47 addr]

private def tick : List Action := [
  -- The picture ends once the PPU has read nothing for three CPU cycles.
  when (r 45) [set 59 (r 59 + 1), set 62 (r 62 + 1), when ((r 59).is 4) (clear [42, 45, 46, 61])],
  when (r 42) [set 61 (r 61 + 1)],
  when (r 46) [when ((r 62 * 3).atLeast (r 43 * 2)) [set 42 1, set 46 0]],
  when ((r 49).bit 0) [when (r 50) [set 50 (r 50 - 1), when (r 50).not [set 50 (r 48), set 51 1]]]]

end Rainbow

/-- Most of the Rainbow: all banks, the fill mode, colors and banks for each
background tile, both interrupts, the moved vectors and the sound registers. The
Wi-Fi chip never answers. Flash writes, the split window, the banks for each
sprite, the sprite copy routines, the samples at $4011 and the sound's output switch and
volume at $41A9 are missing. -/
def rainbow : Board where
  name := "Rainbow"
  source := "https://github.com/BrokeStudio/rainbow-net/blob/master/NES/mapper-doc.md"
  cpu := [⟨0x4800, 11, .bank .inner 3⟩, ⟨0x5000, 12, .bank .inner (r 9)⟩,
    Rainbow.workWindow 0, Rainbow.workWindow 1] ++ (List.range 8).map Rainbow.programWindow
  ppu := (List.range 8).map Rainbow.patternWindow
  names := (List.range 4).map Rainbow.nameTable
  innerBytes := 8192
  parts := [.vrc6Sound]
  power := Rainbow.start
  reset := Rainbow.start
  write := Rainbow.write
  read := Rainbow.read
  irq := Rainbow.scanlineIrq.either Rainbow.cycleIrq
  tick := Rainbow.tick
  presented := Rainbow.presented
  supply := Rainbow.supply
  fetched := Rainbow.fetched
  stored := Rainbow.stored

end Extended512

open Extended512 in
def Extended512.boards : List Entry := [
  { mapper := 512, board := sachen512 }, { mapper := 513, board := sachen9602 },
  { mapper := 514, board := suborKaraoke }, { mapper := 515, board := noraebang },
  { mapper := 516, board := cocoma }, { mapper := 517, board := kkachi },
  { mapper := 518, board := subor999 }, { mapper := 519, board := eh8813 },
  { mapper := 520, board := datachPair }, { mapper := 521, board := dreamtech },
  { mapper := 522, board := lh10 }, { mapper := 523, board := jncota523 },
  { mapper := 524, board := lordOfKing }, { mapper := 525, board := ks7021 },
  { mapper := 526, board := bj56 }, { mapper := 527, board := ax40g },
  { mapper := 528, board := sunsoftPair }, { mapper := 529, board := t230 },
  { mapper := 530, board := ax5705 }, { mapper := 533, board := sachen3014 },
  { mapper := 535, board := lh53 }, { mapper := 536, board := fs303 536 },
  { mapper := 537, board := fs303 537 }, { mapper := 538, board := superSoccer },
  { mapper := 539, board := palthena },
  { mapper := 541, board := littleCom },
  { mapper := 542, board := maoZedong }, { mapper := 543, board := ch501 },
  { mapper := 544, board := fs306 }, { mapper := 545, board := st80 },
  { mapper := 547, board := konamiQTa },
  { mapper := 548, board := ctc15 }, { mapper := 549, board := ks7016b },
  { mapper := 550, board := jy820845 }, { mapper := 551, board := jncota551 },
  { mapper := 553, board := sachen3013 }, { mapper := 554, board := ks7010 },
  { mapper := 555, board := campusChallenge }, { mapper := 556, board := jy215 },
  { mapper := 557, board := lg25 }, { mapper := 558, board := yc0309 },
  { mapper := 560, board := hongdaBasic },
  { mapper := 560, submappers := [1], board := suborBasic },
  { mapper := 594, board := talkman }, { mapper := 595, board := mrom512 },
  { mapper := 682, board := rainbow }]

end Lemurs.NES.Boards
