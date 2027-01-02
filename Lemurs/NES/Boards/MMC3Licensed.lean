import Lemurs.NES.Boards.Nintendo

/-!
# Licensed boards around the MMC3 and its relatives

Registers 0 to 10 mean the same as in `MMC3`. A board keeps its own registers
from 11 up. Most boards here rewire the lines between an MMC3 and the memory
chips, so they describe a function from the chip's bank to the wired one.
-/
namespace Lemurs.NES.Boards
open Syntax

namespace MMC3Licensed

private def wiki (page : String) : String := "https://www.nesdev.org/wiki/" ++ page

/-! ## Multicarts

An outer register picks a game and the MMC3 banks stay inside it. -/

/-- `wire` gets the number of a window and the six program lines that leave the MMC3. -/
private def prgWindows (wire : Nat → Expr → Expr) : List Window :=
  prgSlots fun i ↦ wire i (swapSlots ((r 8).bit 6) (r 6 &&& 0x3f) (r 7 &&& 0x3f) 0x3e 0x3f i)

/-- Register 11 takes the place of the work RAM. Only 37 documents that reset
clears it. The others do the same here, which brings back their menus. -/
private def multicart (number name : String) (prg : Nat → Expr → Expr) (chr : Expr → Expr) :
    Board :=
  { mmc3 with
    name, source := wiki ("INES_Mapper_" ++ number)
    cpu := prgWindows prg
    ppu := MMC3.chrWindows chr
    reset := [set 11 0]
    write := when MMC3.ramWrite [set 11 data] :: MMC3.write
    legacyWork := 0, alwaysWork := false }

/-- Bits 0 to 2 choose 64 KiB or 128 KiB of program for each of three games. -/
def nesZZ : Board :=
  let q := r 11
  multicart "037" "PAL-ZZ"
    (fun _ b ↦ (b &&& 7) ||| (((q.bit 0).both (q.bit 1)).either ((q.bit 2).both (b.bit 3)) <<< 3)
      ||| (q.bit 2 <<< 4))
    (fun b ↦ (b &&& 0x7f) ||| (q.bit 2 <<< 7))

/-- Bit 0 chooses one of two games. -/
def nesQJ : Board :=
  multicart "047" "NES-QJ" (fun _ b ↦ (b &&& 15) ||| ((r 11).bit 0 <<< 4))
    (fun b ↦ (b &&& 0x7f) ||| ((r 11).bit 0 <<< 7))

/-- Bits 6 and 7 choose a game. Bits 4 and 5 choose 32 KiB of it until bit 0
gives the program banks to the MMC3. -/
def hik4in1 : Board :=
  let block := (r 11).bits 6 2
  multicart "049" "Super HIK 4-in-1"
    (fun i b ↦ .pick ((r 11).bit 0) (b &&& 15) (((r 11).bits 4 2 <<< 2) ||| i) ||| (block <<< 4))
    (fun b ↦ (b &&& 0x7f) ||| (block <<< 7))

/-- Two bits choose a game. The first two games reach 256 KiB of program. A
solder pad turns game 1 into game 3. The page names no gate for the register but
compares the board to 37, so `$A001` guards it here too. -/
def jc016 : Board :=
  let low := (r 11).bit 0
  let high := (r 11).bit 1 ||| (low &&& .pin .switches)
  multicart "205" "JC-016-2"
    (fun _ b ↦ (b &&& 15) ||| ((low ||| (b.bit 4 &&& high.not)) <<< 4) ||| (high <<< 5))
    (fun b ↦ (b &&& 0x7f) ||| ((low ||| (b.bit 7 &&& high.not)) <<< 7) ||| (high <<< 8))

/-- The low bits of $A001 choose a game. Games 6 and 7 are the same and twice
as large as the others. -/
def big7in1 : Board :=
  let block := r 10 &&& 7
  let large := (r 10 &&& 6).is 6
  let inner := fun (bits : Nat) (b : Expr) ↦
    let small : Expr := ((1 <<< bits) - 1 : Nat)
    .pick large ((b &&& ((2 <<< bits) - 1 : Nat)) ||| ((6 <<< bits : Nat) : Expr))
      ((b &&& small) ||| (block <<< bits))
  { mmc3 with
    name := "Super Big 7-in-1", source := wiki "INES_Mapper_044"
    cpu := MMC3.workWindow :: prgWindows fun _ ↦ inner 4
    ppu := MMC3.chrWindows (inner 7)
    -- The page asks for block 0 at power-on and leaves reset open.
    reset := [set 10 0x80] }

/-- Four writes to $6000 fill registers 11 to 14, which mask and extend the
banks. Register 15 counts them. A switch picks the address bit that reads 1.
The menu of the 23-in-1 K23-001 writes none of them and needs the MMC3's own
pattern banks, so the third register starts at $0F. -/
def ga23c : Board :=
  let chrMask := (0xff : Expr) >>> ((15 : Expr) - (r 13 &&& 15))
  let start := [set 11 0, set 12 0, set 13 15, set 14 0, set 15 0]
  { mmc3 with
    name := "GA23C", source := wiki "INES_Mapper_045"
    cpu := MMC3.workWindow :: prgWindows fun _ b ↦
      (b &&& (r 14 ^^^ 0x3f)) ||| r 12 ||| ((r 13).bits 6 2 <<< 8)
    -- The page leaves pattern RAM open. The 8-Bit Slasher 4-in-1 asks for a mask
    -- of 1 KiB and still uses all 8 KiB.
    ppu := MMC3.chrWindows fun b ↦
      .pick (.pin .chrRom) ((b &&& chrMask) ||| r 11 ||| ((r 13).bits 4 4 <<< 8)) b
    power := mmc3.power ++ start
    reset := start
    -- The page lets $6001 release the lock as well. Super Mario Bros. 3 on the
    -- 8-in-1 clears its work RAM there and needs the lock to hold until reset.
    write := when ((r 14).bit 6).not (cases (addr &&& 0xf001) [
      (0x6000, [.setAt 11 (r 15) 4 data, set 15 (r 15 + 1)]), (0x6001, start)]) :: MMC3.write
    read := [{ condition := .addrIn 0x5000 0x5fff
               value := (.openBus &&& 0xfe) ||| (addr >>> (Expr.pin .switches + 4)).bit 0 }] }

/-- How one Realtec board wires register 11. -/
private structure Realtec where
  /-- Lines A18 and A19 of both chips. -/
  prgHigh : Expr
  chrHigh : Expr
  /-- Line A17 of the pattern ROM if the register drives it. -/
  chrA17 : Expr
  /-- The register replaces the pattern ROM with 8 KiB of RAM. -/
  ram : Expr := 0

private def realtec (b : Realtec) : Board :=
  let q := r 11
  let lines := fun (bits : Nat) (own : Expr) (wire high : Expr) (bank : Expr) ↦
    (bank &&& ((1 <<< bits) - 1 : Nat)) ||| (Expr.pick own wire (bank.bit bits) <<< bits)
      ||| (high <<< (bits + 1))
  { mmc3 with
    name := "Realtec 8213", source := wiki "INES_Mapper_052"
    cpu := MMC3.workWindow :: prgWindows fun _ ↦ lines 4 (q.bit 3) (q.bit 0) b.prgHigh
    ppu := (List.range 8).map fun i ↦
      let rom := lines 7 (q.bit 6) b.chrA17 b.chrHigh (MMC3.chrBank i)
      ⟨0x400 * i, 10, .pick b.ram (.bank .chrRam i) (.bank .chr rom)⟩
    reset := [set 11 0]
    -- Bit 7 locks the register until reset.
    write := when (MMC3.ramWrite.both (q.bit 7).not) [set 11 data] :: MMC3.write }

private def realtec8213 : Realtec where
  prgHigh := (r 11).bits 1 2
  chrHigh := (r 11).wires [2, 5]
  chrA17 := (r 11).bit 4

/-- Submapper 13 shows pattern RAM while the register drives A17 and A18 high. -/
private def realtecRam : Realtec := { realtec8213 with ram := (r 11 &&& 3).is 3 }

/-- One pair of bits drives A18 and A19 of both chips. Without pattern RAM, bit
5 has no effect. -/
private def ab892 : Realtec where
  prgHigh := (r 11).bits 1 2
  chrHigh := (r 11).bits 1 2
  chrA17 := (r 11).bit 4
  ram := ((r 11).bit 5).both (.lessThan 1 (.banks .chrRam 0))

/-! ## Pattern ROM and RAM side by side -/

/-- The MMC3's pattern banks, some of them in RAM. -/
private def mixed (isRam : Expr → Expr) (rom : Expr → Expr := id) : List Window :=
  (List.range 8).map fun i ↦
    let bank := MMC3.chrBank i
    ⟨0x400 * i, 10, .pick (isRam bank) (.bank .chrRam bank) (.bank .chr (rom bank))⟩

/-- Pattern RAM replaces the banks from `first` up. Its size tells 74 and 192
apart, as the page on 192 asks. -/
def waixing (number : String) (first kib : Nat) : Board :=
  { mmc3 with
    name := "Waixing MMC3 with pattern RAM", source := wiki ("INES_Mapper_" ++ number)
    ppu := mixed fun b ↦ (b - (first : Expr)).lessThan (.banks .chrRam 10)
    legacyChrRam := kib * 1024 }

/-- Bit 6 of a pattern bank selects the RAM. Bit 7 takes its place in the ROM. -/
def tqrom : Board :=
  { mmc3 with
    name := "TQROM", source := wiki "INES_Mapper_119"
    ppu := mixed (·.bit 6) fun b ↦ (b &&& 0x3f) ||| (b.bit 7 <<< 6)
    legacyChrRam := 8192 }

/-- Bit 7 of a pattern bank selects the RAM. With `outer`, a register at $90AA
places the fixed program banks, and only its value 3 leaves the RAM on. -/
def duShen (outer : Bool) : Board :=
  let all := if outer then (r 11).is 3 else 1
  { mmc3 with
    name := "Xianfeng 4-in-1", source := wiki "INES_Mapper_191"
    cpu := MMC3.workWindow :: if outer then prgWindows fun i b ↦
        if i < 2 then b else (b &&& 0x39) ||| (r 11 <<< 1)
      else MMC3.prgWindows
    ppu := mixed (fun b ↦ all.both (b.bit 7)) fun b ↦ (b &&& 0x7f) ||| (all.not <<< 7)
    write := (if outer then [when ((addr &&& 0xf0ff).is 0x90aa) [set 11 (data &&& 3)]] else [])
      ++ MMC3.write
    legacyChrRam := 2048 }

/-- 4 KiB of work RAM at $5000, if the board has more than the usual 8 KiB. -/
private def lowWork : Window :=
  ⟨0x5000, 12, .pick (.lessThan 8 (.banks .work 10)) (.bank .work 2) .nothing⟩

/-! Waixing's GAL. A PPU write to a pattern bank from 128 up chooses the banks that are RAM.
Register `first` holds the first one, the next register a mask for their size, and the third one
the written bank. Mapper 544 has the same circuit next to a VRC4. -/
namespace FS303

private def choose (first bank mask : Nat) : List Action := [set first bank, set (first + 1) mask]
def power (first : Nat) : List Action := choose first 0x28 0xfc
def isRam (first : Nat) (bank : Expr) : Expr := (bank &&& r (first + 1)).is (r first)
/-- `bank` is the one behind this address. The boards disagree about the RAM for bank $C8. -/
def stored (first : Nat) (bank : Expr) (forC8 : Nat) : List Action :=
  let to := choose first
  [when (addr.lessThan 0x2000) [set (first + 2) bank, when ((r (first + 2)).bit 7)
    (cases (r (first + 2) &&& 0xda) [(0x80, to 0x28 0xfc), (0x82, to 0x00 0xfc), (0x88, to 0x4c 0xfc),
      (0x8a, to 0x64 0xfc), (0xc0, to 0x46 0xfe), (0xc2, to 0x7c 0xfe), (0xc8, to forC8 0xfe)]
      (to 0x100 0xff))]]

end FS303

def fs303 : Board :=
  { mmc3 with
    name := "FS303", source := wiki "INES_Mapper_195"
    cpu := lowWork :: MMC3.workWindow :: MMC3.prgWindows
    ppu := mixed (FS303.isRam 11)
    power := mmc3.power ++ FS303.power 11
    stored := FS303.stored 11 (select (addr >>> 10) ((List.range 8).map MMC3.chrBank)) 0x0a
    legacyWork := 12288, legacyChrRam := 8192 }

/-! ## More work RAM or program ROM, and plain pattern RAM -/

/-- 12 KiB of work RAM from $5000. Banks from 64 up come from a second chip of
128 KiB, which also holds the two fixed banks. -/
def xianfeng : Board :=
  { mmc3 with
    name := "Xianfeng 640 KiB", source := wiki "INES_Mapper_198"
    cpu := lowWork :: MMC3.workWindow :: MMC3.prgWindows
      fun b ↦ .pick (b.bit 6) (0x40 ||| (b &&& 15)) (b &&& 0x3f)
    legacyWork := 12288 }

/-- 12 KiB of work RAM from $5000, eight program bank bits and pattern RAM
without banks. -/
def fs309 : Board :=
  { mmc3 with
    name := "FS309", source := wiki "INES_Mapper_199"
    cpu := lowWork :: MMC3.workWindow :: MMC3.prgWindows
    ppu := [⟨0, 13, .bank .chrRam 0⟩]
    legacyWork := 32768, legacyChrRam := 8192 }

/-- Bit 1 of the first pattern bank drives program line A19. The chip sees no
A12, so it never interrupts. F003 has no pattern ROM. Old images with one, such as
Chu Han Zheng Ba, come from a plain MMC3 board and share the number. -/
def f003 : Board :=
  let rom := Expr.pin .chrRom
  { mmc3 with
    name := "F003", source := wiki "INES_Mapper_245"
    cpu := MMC3.workWindow :: prgWindows fun _ b ↦
      b ||| ((rom.not.both ((MMC3.chrBank 0).bit 1)) <<< 6)
    ppu := (List.range 8).map fun i ↦ chr (0x400 * i) 10 (.pick rom (MMC3.chrBank i) i)
    write := onRom [when (rom.either (addr.lessThan 0xc000)) MMC3.write] }

/-! ## Scrambled lines -/

/-- Which MMC3 line drives each ROM line, for the patterns 0 to 7 of $5000.
Numbers count bank bits, so 1 is A14 of the program and 2 is A12 of the
patterns. -/
private def prgPatterns : List (List Nat) :=
  [[3, 4, 1, 2], [4, 3, 2, 1], [2, 1, 3, 4], [1, 2, 4, 3]]
private def chrPatterns : List (List Nat) :=
  [[5, 4, 2, 6, 5, 4, 3, 2], [2, 5, 3, 4, 3, 2, 6, 5], [6, 3, 4, 2, 7, 5, 4, 6],
   [7, 2, 5, 3, 6, 6, 5, 7], [4, 7, 6, 7, 2, 7, 2, 3], [3, 6, 7, 5, 4, 3, 7, 4]]

/-- Move the lines of one bank. `home` is the pattern in which the image file
stores its banks. -/
private def unscramble (patterns : List (List Nat)) (kept home : Nat) (pattern bank : Expr) :
    Expr :=
  patterns.foldl (init := bank &&& kept) fun sum row ↦
    sum ||| (((bank >>> lookup row pattern) &&& 1) <<< row[home]!)

/-- A T9552 swaps program and pattern lines. Every known game chooses pattern 2. -/
def t9552 (home : Nat) : Board :=
  { mmc3 with
    name := "T9552", source := wiki "T9552"
    cpu := MMC3.workWindow :: prgWindows fun _ ↦ unscramble prgPatterns 0x21 home (r 11 &&& 3)
    ppu := MMC3.chrWindows (unscramble chrPatterns 3 home (r 11))
    write := when ((addr &&& 0xf000).is 0x5000) [set 11 (data &&& 7)] :: MMC3.write }

/-- A 16 KiB or 32 KiB program bank from register 11, in units of 8 KiB. -/
private def nromBank : Nat → Expr := quarterBank (r 11 &&& 15) ((r 11).bit 5)

/-- $6000 can replace the program banks and $6001 adds a pattern line. The
MMC3's ports and bank numbers change places in one of two patterns. A zero latch
stops the interrupt, as on an NEC chip. -/
def superGame (second : Bool) : Board :=
  let order := if second then [0, 2, 5, 3, 6, 1, 7, 4] else [0, 3, 1, 5, 6, 7, 2, 4]
  let select := [set 8 ((data &&& 0xc0) ||| lookup order (data &&& 7))]
  let middle := if second then
      [(0x8001, MMC3.setBank), (0xa000, select), (0xa001, MMC3.counter 1),
       (0xc000, MMC3.setNames), (0xc001, MMC3.counter 0)]
    else
      [(0x8001, MMC3.setNames), (0xa000, select), (0xa001, MMC3.counter 0),
       (0xc000, MMC3.setBank), (0xc001, MMC3.counter 1)]
  { mmc3 (chip := 2) with
    name := "SuperGame MMC3", source := wiki "INES_Mapper_114"
    cpu := MMC3.workWindow :: prgWindows fun i b ↦ .pick ((r 11).bit 7) (nromBank i) b
    ppu := MMC3.chrWindows fun b ↦ b ||| (r 12 <<< 8)
    write := cases (addr &&& 0xe001)
      ([(0x6000, [set 11 data]), (0x6001, [set 12 (data &&& 1)]), (0x8000, MMC3.setRam)]
        ++ middle ++ [(0xe000, MMC3.counter 2), (0xe001, MMC3.counter 3)]) }

/-- The same two registers without the scrambling. Bit 6 of $6000 drives
program line A18, and solder pads answer at $6002. -/
def sfc02b : Board :=
  { mmc3 with
    name := "SFC-02B", source := wiki "INES_Mapper_115"
    cpu := MMC3.workWindow :: prgWindows fun i b ↦
      .pick ((r 11).bit 7) (nromBank i) (b &&& 31) ||| ((r 11).bit 6 <<< 5)
    ppu := MMC3.chrWindows fun b ↦ b ||| (r 12 <<< 8)
    write := cases (addr &&& 0xe003) [(0x6000, [set 11 data]), (0x6001, [set 12 (data &&& 1)])]
      ++ MMC3.write
    read := [{ condition := (addr &&& 0xe003).is 0x6002
               value := (.openBus &&& 0xf8) ||| (.pin .switches &&& 7) }] }

/-- How an MRCM board finds its ports and its program banks. -/
inductive MrcmBanks where
  | mmc3 | whole | wholeAfterWrite
  deriving BEq

/-- Another address line takes the place of A0. Some boards switch all 32 KiB of
program with a write at $6000 to $7FFF, as mapper 189 does. -/
def mrcm (a0 : Expr) (banks : MrcmBanks) : Board :=
  let whole : Expr := match banks with | .mmc3 => 0 | .whole => 1 | .wholeAfterWrite => r 12
  { mmc3 with
    name := "MRCM", source := wiki "INES_Mapper_196"
    cpu := MMC3.workWindow :: if banks == .mmc3 then MMC3.prgWindows
      else prgWindows fun i b ↦ .pick whole ((r 11 <<< 2) ||| i) b
    write := (if banks == .mmc3 then [] else [when (.addrIn 0x6000 0x7fff)
        [set 11 ((data >>> 4) ||| (data &&& 15)), set 12 1]])
      ++ onRom (MMC3.send (addr.wires [14, 13] <<< 1 ||| a0) data) }

/-! ## Name tables from a pattern line, and the MMC6 -/

/-- Pattern line A17 chooses the page behind each name table. -/
def txsrom : Board :=
  { mmc3 with
    name := "TxSROM", source := wiki "INES_Mapper_118"
    names := (List.range 4).map fun i ↦ page ((MMC3.chrBank i).bit 7) }

/-! The MMC6 has 1 KiB of RAM inside, repeated from $7000 to $7FFF. Each half has its own enables
in register 10. `ram` names the chip that holds it. -/
namespace MMC6

/-- The enables of the half behind this address, from bit 4 up. -/
private def enabled : Expr := r 10 >>> (addr.bit 9 <<< 1)
private def window : Expr := .addrIn 0x7000 0x7fff

/-- Bit 5 of $8000 off holds $A001 at zero. -/
def write : List Action := [
  when (window.both ((enabled &&& 0x30).is 0x30)) [.poke .work (addr &&& 0x3ff) data],
  when (((addr &&& 0xe001).is 0xa001).both ((r 8).bit 5).not) [] MMC3.write,
  when (((addr &&& 0xe001).is 0x8000).both (data.bit 5).not) [set 10 0]]

/-- A half that the CPU cannot read answers zero if the other can. -/
def read : Reply where
  condition := window.both ((r 10 &&& 0xa0).isNot 0)
  value := .pick (enabled.bit 5) (.peek .work (addr &&& 0x3ff)) 0

end MMC6

def mmc6 : Board :=
  { mmc3 with
    name := "HKROM (MMC6)", source := wiki "MMC6"
    cpu := MMC3.prgWindows
    power := mmc3.power ++ [set 10 0, .send .a12Counter 4 5]
    write := MMC6.write
    read := [MMC6.read]
    legacyWork := 1024, alwaysWork := true }

/-! ## The chips before the MMC3 -/

/-- Namco's 108 banks memory like an MMC3 and does nothing else. It keeps six
bits of a bank. Real boards wire four of them to the program, which a 128 KiB ROM
cannot tell from six. A translation on mapper 76 with 256 KiB needs the fifth. -/
private def namco108 (name number : String) (ppu : List Window := MMC3.chrWindows)
    (names : List Source := wiredNames) : Board where
  name
  source := wiki ("INES_Mapper_" ++ number)
  cpu := workRam :: MMC3.prgWindows
  ppu
  names
  power := MMC3.power
  write := cases (addr &&& 0xe001) [
    (0x8000, [set 8 (data &&& 7)]), (0x8001, [.setAt 0 (r 8) 8 (data &&& 0x3f)])]

/-- PPU line A12 drives pattern line A16. -/
private def splitPatterns : List Window :=
  (List.range 8).map fun i ↦
    chr (0x400 * i) 10 (MMC3.chrBank i ||| ((i / 4 * 0x40 : Nat) : Expr))

def dxrom : Board := namco108 "DxROM (Namco 108)" "206"
/-- The boards 3407, 3417 and 3451 leave the program without banks. -/
def namco3407 : Board := { dxrom with cpu := [workRam, prg 0x8000 15 0] }
def namco3433 : Board := namco108 "NAMCOT-3433" "088" splitPatterns
/-- The last four bank registers hold 2 KiB each. -/
def namco3446 : Board :=
  namco108 "NAMCOT-3446" "076" ((List.range 4).map fun i ↦ chr (0x800 * i) 11 (r (i + 2)))
/-- Pattern line A15 chooses the page behind each pair of name tables. -/
def namco3425 : Board :=
  namco108 "NAMCOT-3425" "095" (names := [0, 0, 1, 1].map fun i ↦ page ((r i).bit 5))
/-- Bit 6 of any write from $8000 up chooses one page for all name tables. -/
def namco3453 : Board :=
  let base := namco108 "NAMCOT-3453" "154" splitPatterns (single (r 11))
  { base with write := onRom [set 11 (data.bit 6)] ++ base.write }

/-- The ports have their own addresses and the program banks come first. The page
leaves out $C000. Fighting Hero III has 512 KiB of patterns and writes $F0 there,
where bits 4 to 7 extend the banks of the four 1 KiB windows. -/
def ntdec112 : Board where
  name := "NTDEC 112"
  source := wiki "INES_Mapper_112"
  cpu := workRam :: MMC3.prgWindows
  ppu := (List.range 8).map fun i ↦ chr (0x400 * i) 10
    (if i < 4 then MMC3.chrBank i else MMC3.chrBank i ||| ((r 11).bit i <<< 8))
  names := switchedNames (r 9)
  -- Master Shooter never writes $E000 and needs the tables side by side, which is 0 there.
  power := MMC3.power ++ [set 9 1]
  write := cases (addr &&& 0xe001) [
    (0x8000, [set 8 (data &&& 7)]), (0xa000, [.setAt 0 (r 8 + 6) 8 data]),
    (0xc000, [set 11 data]), (0xe000, MMC3.setNames)]

end MMC3Licensed

open MMC3Licensed in
def MMC3Licensed.boards : List Entry :=
  let a0 := fun n ↦ addr.bit n
  [
  { mapper := 4, submappers := [1], board := mmc6 },
  -- Acclaim's MC-ACC has its own interrupt counter.
  { mapper := 4, submappers := [3], board := mmc3 (chip := 4) },
  { mapper := 4, submappers := [5], board := t9552 2 },
  { mapper := 37, board := nesZZ },
  { mapper := 44, board := big7in1 },
  { mapper := 45, board := ga23c },
  { mapper := 47, board := nesQJ },
  { mapper := 49, board := hik4in1 },
  { mapper := 52, submappers := [0], board := realtec realtec8213 },
  { mapper := 52, submappers := [13], board := realtec realtecRam },
  { mapper := 52, submappers := [14], board := realtec ab892 },
  { mapper := 74, board := waixing "074" 8 2 },
  { mapper := 76, board := namco3446 },
  { mapper := 88, board := namco3433 },
  { mapper := 95, board := namco3425 },
  { mapper := 112, board := ntdec112 },
  { mapper := 114, submappers := [0], board := superGame false },
  { mapper := 114, submappers := [1], board := superGame true },
  { mapper := 115, board := sfc02b },
  { mapper := 118, board := txsrom },
  { mapper := 119, board := tqrom },
  -- The page on 205 covers its older number 131 too.
  { mapper := 131, board := jc016 },
  { mapper := 154, board := namco3453 },
  { mapper := 182, board := superGame false },
  { mapper := 191, submappers := [0], board := duShen false },
  { mapper := 191, submappers := [1], board := duShen true },
  { mapper := 192, board := waixing "192" 8 4 },
  { mapper := 194, board := waixing "194" 0 2 },
  { mapper := 195, board := fs303 },
  -- Nobody knows the lines behind submapper 0. This is the page's guess.
  { mapper := 196, submappers := [0], board := mrcm
      (((addr &&& 0xe).isNot 0).both (a0 0).not) .wholeAfterWrite },
  { mapper := 196, submappers := [1], board := mrcm (a0 1) .mmc3 },
  { mapper := 196, submappers := [2], board := mrcm (a0 2) .mmc3 },
  { mapper := 196, submappers := [3], board := mrcm (a0 1) .whole },
  { mapper := 198, board := xianfeng },
  { mapper := 199, board := fs309 },
  { mapper := 205, board := jc016 },
  { mapper := 206, submappers := [0], board := dxrom },
  { mapper := 206, submappers := [1], board := namco3407 },
  { mapper := 245, board := f003 },
  { mapper := 248, board := sfc02b },
  { mapper := 249, board := t9552 0 }]

end Lemurs.NES.Boards
