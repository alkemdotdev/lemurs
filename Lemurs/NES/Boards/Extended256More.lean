import Lemurs.NES.Boards.Discrete
import Lemurs.NES.Boards.Konami

/-!
# NES 2.0 mappers 256 to 341 without an MMC3

Latches, multicarts around UNROM, disk games on cartridges, clones of Konami's
chips and the bank registers of the OneBus consoles. `Extended256.lean` has the
MMC3 clones and the list of header numbers.
-/
namespace Lemurs.NES.Boards
open Syntax

namespace Extended256

/-! ## One latch

Each of these multicarts has one latch for the address or the data of a write to
ROM. Some fields serve as the program bank and as the pattern bank. -/

private def latch (mapper : Nat) (name : String) (value : Expr) (cpu : List Window)
    (bank stack : Expr) : Board where
  name
  source := wiki mapper
  cpu
  ppu := [chr 0 13 bank]
  names := stackedIf stack
  write := onRom [set 0 value]

def elfland : Board :=
  latch 261 "810544-C-A1" addr (halves ((r 0).wires [9, 8, 7, 5]) ((r 0).bit 6))
    ((r 0).bits 0 4) ((r 0).bit 4)

def gkcx1 : Board :=
  latch 288 "GKCX1" addr [prg 0x8000 15 ((r 0).bits 3 2)] ((r 0).bits 0 3) ((r 0).bit 5)

def asder20 : Board :=
  latch 290 "NTD-03" addr (halves ((r 0).bits 11 4 <<< 1 ||| (r 0).bit 6) ((r 0).bit 7).not)
    ((r 0).bits 8 2 <<< 3 ||| (r 0).bits 0 3) ((r 0).bit 10)

def golden190 : Board :=
  latch 300 "190in1" addr (halves ((r 0).bits 2 3) 0) ((r 0).bits 2 3) ((r 0).bit 0)

def sa005 : Board :=
  latch 338 "SA005-A" addr (halves ((r 0).bits 0 3) 0) ((r 0).bits 0 3) ((r 0).bit 3).not

def tj03 : Board :=
  latch 341 "TJ-03" addr (halves ((r 0).bits 8 3) 0) ((r 0).bits 8 3) ((r 0).bit 1)

/-- A GNROM whose upper program line also arranges the name tables. -/
def mgc026 : Board :=
  { latch 271 "TXC MGC-026" data [prg 0x8000 15 ((r 0).bits 4 2)] ((r 0).bits 0 4)
      ((r 0).bit 5).not with conflicts := true }

def mgc023 : Board :=
  latch 299 "TXC MGC-023" data [prg 0x8000 15 ((r 0).bits 4 2)]
    ((r 0).bits 4 2 <<< 2 ||| (r 0).bits 0 2) ((r 0).bit 7).not

/-- 32 KiB banks. $6000 shows the last 8 KiB of the first 256 KiB, or an extra
chip that follows them in the image. The banks never reach that chip. -/
def blockFamily : Board where
  name := "GS-2004"
  source := wiki 283
  cpu :=
    let count := Expr.banks .prg 14
    let extra := count &&& (count - 1)
    [prg 0x6000 13 (.pick extra (lastPrg 13) 31),
     prg 0x8000 15 (.pick extra (r 0 % (count >>> 1)) (r 0))]
  names := wiredNames
  write := onRom [set 0 data]

/-! ## Several 128 KiB games -/

/-- `jy066` moves the outer bank up and gives bit 3 to the name tables. The page
names the outer bank in 16 KiB mode only. Here it reaches the ROM in both modes. -/
def a65as (jy066 : Bool) : Board where
  name := if jy066 then "JY-066" else "A65AS"
  source := wiki 285
  cpu :=
    let wide := (r 0).bit 6
    halves (within 3 (r 0) ((r 0).bits (if jy066 then 4 else 3) 2)) wide wide.not
  names := pickNames ((r 0).bit 7) (single ((r 0).bit 5))
    (stackedIf ((r 0).bit (if jy066 then 3 else 5)))
  write := onRom [set 0 data]

/-- Register 0 is the mode at $6000, 1 the outer bank at $6001 and 2 the latch. -/
def bmc60311C : Board where
  name := "60311C"
  source := wiki 289
  cpu :=
    let mode := r 0 &&& 3
    let inner : Expr := .pick (mode.bit 0) 7 (r 2)
    halves (.pick (mode.bit 1) (within 3 inner ((r 1).bits 3 4)) ((r 1).bits 0 7)) (mode.is 1)
      (mode.bit 1)
  ppu := [⟨0, 13, .bank .chr 0 ((r 0).bit 2).not⟩]
  names := stackedIf ((r 0).bit 3)
  read := [{ condition := inWork, value := (.openBus &&& 0xfc) ||| (.pin .switches &&& 3) }]
  write := cases (addr &&& 0xe001) [(0x6000, [set 0 data]), (0x6001, [set 1 data])]
    (onRom [set 2 data])

/-- Two latches whose address ranges overlap from $8000 to $9FFF. -/
def newStar12 : Board where
  name := "NewStar 12-in-1"
  source := wiki 293
  cpu := halves (within 3 (r 0) ((r 1).wires [0, 5, 4])) ((r 1).bit 6) ((r 0).bit 3).not
  names := stackedIf ((r 1).bit 7)
  write := [when ((addr &&& 0xa000).is 0x8000) [set 0 data],
    when ((addr &&& 0xc000).is 0x8000) [set 1 data]]

/-- UNROM with an outer bank at $4100. -/
def b631601 : Board where
  name := "63-1601"
  source := wiki 294
  cpu := halves (within 3 (r 0) ((r 1).bits 0 4)) 0 1
  names := stackedIf ((r 1).bit 4)
  write := when ((addr &&& 0xc100).is 0x4100) [set 1 data] :: onRom [set 0 data]

/-- Mapper 15 for larger chips. Register 0 latches the data at $8000, 1 the address
and 2 the pattern bank at $C000. -/
def k1053 : Board where
  name := "K-1053"
  source := wiki 310
  cpu :=
    let mode := r 1 &&& 3
    let bank := (r 1).bits 2 2 <<< 6 ||| (r 0).bits 0 6
    (List.range 4).map fun slot ↦
      let half : Expr := ((slot / 2 : Nat) : Expr)
      let unrom : Expr := if slot < 2 then bank else bank ||| 7
      let wide : Expr := (bank &&& 0xfe) ||| half
      prg (0x8000 + 0x2000 * slot) 13
        (Expr.pick (mode.is 1) unrom (.pick (mode.is 0) wide bank) <<< 1 |||
          .pick (mode.is 2) ((r 0).bit 7) ((slot % 2 : Nat) : Expr))
  ppu := [⟨0, 13, .bank .chr (r 2 &&& 3) (((r 1).bit 0) ^^^ ((r 1).bit 1))⟩]
  names := stackedIf ((r 0).bit 6)
  reset := clear [0, 1, 2]
  write := onRom [when (addr.bit 14) [set 1 addr, set 2 data] [set 0 data]]

/-- NROM and UNROM games with registers at $5000 to $5002. -/
def pb011003 : Board where
  name := "PB011003-3x1"
  source := wiki 314
  cpu :=
    let bank := (r 0).bit 0 <<< 7 ||| (r 1).bits 0 6 <<< 1 ||| (r 1).bit 6
    let nrom := (r 0).bit 7
    halves (.pick nrom bank (within 3 (r 3) (bank >>> 3))) (nrom.both ((r 1).bit 7)) nrom.not
  ppu := [chr 0 13 ((r 2).bits 0 4 <<< 2 ||| (r 0).bits 1 2)]
  names := stackedIf ((r 0).bit 5)
  power := [set 0 0x80, set 1 0x43]
  write := cases (addr &&& 0xf003)
    [(0x5000, [set 0 data]), (0x5001, [set 1 data]), (0x5002, [set 2 data])] (onRom [set 3 data])

/-- $6000 selects the patterns, $6004 the program and the name tables. -/
def hp898f : Board where
  name := "HP-898F"
  source := wiki 319
  cpu := halves ((r 1).wires [4, 3, 5]) ((r 1).bit 6)
  ppu := [chr 0 13 ((r 0).bits 4 4)]
  names := stackedIf ((r 1).bit 7).not
  read := [{ condition := (addr >>> 12).is 5
             value := (.openBus &&& 0xbf) ||| (Expr.pin .switches &&& 1) <<< 6 }]
  write := cases (addr &&& 0xe004) [(0x6000, [set 0 data]), (0x6004, [set 1 data])]

/-- UNROM games of 128 KiB or 256 KiB. Writes to $F0E0 to $F0FF latch the outer bank, and
its bit 4 stops the fourth line of the inner one. -/
def bmc830425C : Board where
  name := "830425C-4391T"
  source := wiki 320
  cpu :=
    let bank := fun (inner : Expr) ↦ (r 1 &&& 0xf) <<< 3 ||| (inner &&& .pick ((r 1).bit 4) 7 0xf)
    [prg 0x8000 14 (bank (r 0)), prg 0xc000 14 (bank 0xf)]
  names := wiredNames
  write := when ((addr &&& 0xffe0).is 0xf0e0) [set 1 (addr &&& 0x1f)] :: onRom [set 0 data]

/-- Two latches. The clock bit D7 of the outer one fills the inner one, which holds
the outer bank and its lock. Reset clears only that one. -/
def faridUnrom : Board where
  name := "FARID UNROM 8-in-1"
  source := wiki 324
  cpu := halves (within 3 (r 0) ((r 1).bits 1 3)) 0 1
  names := wiredNames
  conflicts := true
  reset := clear [1]
  write := onRom [
    when ((data.bit 7).both (((r 0).bit 7).not.both ((r 1).bit 0).not)) [set 1 (data.bits 3 4)],
    set 0 data]

/-- The pattern table that the PPU reads decides which of two registers selects the
program bank. Register 3 follows PPU A12. -/
def ns03 : Board where
  name := "12-IN-1 (NS03)"
  source := wiki 331
  cpu :=
    let wide := (r 2).bit 3
    halves (within 3 (.pick (r 3) (r 1) (r 0)) ((r 2).bits 0 2)) wide wide.not
  ppu := [chr 0x0000 12 (within 5 (r 0 >>> 3) ((r 2).bits 0 2)),
    chr 0x1000 12 (within 5 (r 1 >>> 3) ((r 2).bits 0 2))]
  names := stackedIf ((r 2).bit 2)
  write := cases (addr >>> 13) [(5, [set 0 data]), (6, [set 1 data]), (7, [set 2 data])]
  presented := [when (addr.lessThan 0x2000) [set 3 (addr.bit 12)]]

/-- Registers at $6000 and $6001, and the latch of a CNROM. Closed solder pads let
bits 6 and 7 of $6001 disable the program ROM. -/
def super40 : Board where
  name := "WS"
  source := wiki 332
  cpu :=
    let off := (r 1).bits 6 2 &&& .pin .switches
    (halves ((r 0).bit 6 <<< 3 ||| (r 0).bits 0 3) ((r 0).bit 3).not).map fun w ↦
      { w with source := .pick off .nothing w.source }
  ppu :=
    let cnrom128 := (r 1).bit 1 <<< 1 ||| (r 2).bit 0
    let low : Expr := .pick ((r 1).bit 5) (.pick ((r 1).bit 4) (r 1 &&& 3) cnrom128) (r 2 &&& 3)
    [chr 0 13 ((r 0).bit 6 <<< 3 ||| (r 1).bit 2 <<< 2 ||| low)]
  names := stackedIf ((r 0).bit 4)
  reset := clear [0, 1, 2]
  write := cases (addr &&& 0xe001) [(0x6000, [set 0 data]), (0x6001, [set 1 data])]
    (onRom [set 2 data])

def ctc09 : Board where
  name := "CTC-09"
  source := wiki 335
  cpu := halves ((r 0).bits 0 3 <<< 1 ||| (r 0).bit 3) ((r 0).bit 4).not
  ppu := [chr 0 13 (r 1 &&& 0xf)]
  names := stackedIf ((r 0).bit 5)
  write := onRom [when ((r 0).bit 6).not [when (addr.bit 14) [set 0 data] [set 1 data]]]

/-- UNROM games behind one latch. Submapper 2 stacks the name tables with bit 3
instead of bit 5. On submapper 1 the ROM also drives the bus. It always wins on D3
and pulls the other lines low. -/
def k3046 (submapper : Nat) : Board where
  name := "K-3046"
  source := wiki 336
  cpu := halves (within 3 (r 0) ((r 0).bits 3 3)) 0 1
  names := stackedIf ((r 0).bit (if submapper == 2 then 3 else 5))
  write :=
    let bank := within 3 (.pick (addr.bit 14) 7 (r 0)) ((r 0).bits 3 3)
    let rom : Expr := .peek .prg (bank <<< 14 ||| (addr &&& 0x3fff))
    onRom (if submapper == 1 then
      [set 1 rom, set 0 ((data &&& r 1 &&& 0xf7) ||| (r 1 &&& 8))] else [set 0 data])

/-- Register 0 is the mode at $8000 and 1 the inner bank at $C000. Register 2 holds
A13 of that write, which protects the pattern RAM, as do both NROM modes. -/
def ctc12in1 : Board where
  name := "CTC-12IN1"
  source := wiki 337
  cpu :=
    let unrom := (r 0).bit 7
    prg 0x6000 13 1 ::
      halves (within 3 (r 1) ((r 0).bits 3 2)) (unrom.not.both ((r 0).bit 6)) unrom
  ppu := [⟨0, 13, .bank .chr 0 (((r 0).bit 7).both (r 2).not)⟩]
  names := stackedIf ((r 0).bit 5)
  write := onRom [when (addr.bit 14) [set 1 data, set 2 (addr.bit 13)] [set 0 data]]

/-- The address latches the mode and the bank of an NROM game. The data selects the
bank of an UNROM game. -/
def k3036 : Board where
  name := "K-3036"
  source := wiki 340
  cpu :=
    let nrom := (r 0).bit 5
    halves (within 3 (.pick nrom (r 0) (r 1)) ((r 0).bits 3 2)) 0 nrom.not
  names := stackedIf ((r 0 &&& 0x25).is 0x25)
  write := onRom [set 0 addr, set 1 data]

/-- A main chip of 2 MiB and a small extra one. CPU A14 of the last write from $A000 up
says which one answers at $8000. Reset selects the extra chip. The page draws A13 high
for that register but gives it all addresses from $A000 to $FFFF. -/
def cartridgeStory : Board where
  name := "80013-B"
  source := wiki 274
  cpu :=
    let count := Expr.banks .prg 14
    let bank := (r 1).bits 4 3 <<< 4 ||| (r 0).bits 0 4
    let extra := (r 2).not.both (count.atLeast 129)
    [prg 0x8000 14 (.pick extra (128 + bank % (count - 128)) bank), prg 0xc000 14 (r 1 &&& 0x7f)]
  names := stackedIf ((r 0).bit 4)
  reset := clear [2]
  write := onRom [when (addr.lessThan 0xa000) [set 0 data] [set 1 data, set 2 (addr.bit 14)]]

/-- The address selects four program and four pattern banks. Program writes count only
if they set the address line of the closed solder pad, which `switches` numbers. -/
def benshieng : Board where
  name := "BS-5"
  source := wiki 286
  cpu := prgSlots fun i ↦ r (4 + i)
  ppu := (List.range 4).map fun i ↦ chr (0x800 * i) 11 (r i)
  names := stackedIf (r 8)
  power := (List.range 4).map fun i ↦ set (4 + i) 0xf
  write :=
    let port := addr.bits 10 2
    -- The page gives four bits to a pattern bank. The 64 KiB of the cartridges need five.
    cases (addr >>> 13) [(4, [.setAt 0 port 4 (addr &&& 0x1f)]),
      (5, [when ((addr >>> (Expr.pin .switches &&& 3)).bit 4) [.setAt 4 port 4 (addr &&& 0xf)]]),
      (6, [set 8 (addr.bit 0)])]

/-! ## Boards around an MMC1 -/

/-- An SLROM whose outer bank replaces the work RAM, so the MMC1's enable bit guards
it. Bit 3 locks it until the next reset. -/
def faridSlrom : Board :=
  let outer := (r 6).bits 4 3
  MMC1.clone 323 "FARID SLROM 8-in-1" (fun high ↦ within 3 (MMC1.prgBank high 0 7) outer)
    (fun high ↦ within 5 (MMC1.chrBank high) outer)
    [when (inWork.both (((r 4).bit 4).not.both ((r 6).bit 3).not)) [set 6 data]] (clear [6]) []

/-- Register 6 at $4120 turns an MMC1 with 128 KiB into mapper 70, which register 7
serves. Each sees the writes to the ROM only in its own mode. -/
def uziLightgun : Board :=
  let mmc1 := (r 6).bit 0
  { MMC1.clone 297 "TXC 01-22110-000"
      (fun high ↦ .pick mmc1 (within 3 (MMC1.prgBank high 0 7) 1)
        ((r 6).bit 1 <<< 2 ||| if high then 3 else (r 7).bits 4 2))
      (fun high ↦ .pick mmc1 (within 5 (MMC1.chrBank high) 1)
        ((r 7).bits 0 4 <<< 1 ||| if high then 1 else 0)) [] [] [] with
    names := wiredNames
    write := [when ((addr &&& 0xe100).is 0x4100) [set 6 data],
      when mmc1 MMC1.port (onRom [set 7 data])] }

/-! ## Disk games on a cartridge -/

private def windows2K (start : Nat) (banks : List Expr) : List Window :=
  banks.zipIdx.map fun (bank, i) ↦ prg (start + 0x800 * i) 11 bank

/-- Eight banks of 2 KiB. The address selects one and the half of its number. -/
def ks7057 : Board where
  name := "KS-7057"
  source := wiki 302
  cpu := windows2K 0x6000 [r 4, r 5, r 6, r 7] ++ windows2K 0x8000 [r 0, r 1, r 2, r 3] ++
    [prg 0xa000 13 0xd, prg 0xc000 14 7]
  names := stackedIf (r 8).not
  write :=
    let slot := ((addr >>> 12) - 11) * 2 + addr.bit 1
    let bank := Expr.regAt 0 slot 8
    onRom [when (addr.lessThan 0xa000) [set 8 (data.bit 0)],
      when (Expr.addrIn 0xb000 0xefff)
        [.setAt 0 slot 8 (.pick (addr.bit 0) (bank.withBits 4 4 data) (bank.withBits 0 4 data))]]

/-- The program bank waits at $4A00 until a write to $5100. The timer is the one of
the disk system. -/
def ks7017 : Board where
  name := "KS-7017"
  source := wiki 303
  cpu := [workRam, prg 0x8000 14 (r 0), prg 0xc000 14 2]
  names := stackedIf (r 6)
  read := [{ condition := addr.is 0x4030, value := (.openBus &&& 0xfe) ||| r 5, actions :=
    [set 5 0] }]
  write := cases (addr >>> 8) [(0x4a, [set 1 (addr.wires [6, 3, 2])]), (0x51, [set 0 (r 1)])]
    (cases addr [(0x4020, [set 2 ((r 2).withBits 0 8 data), set 5 0]),
      (0x4021, [set 2 ((r 2).withBits 8 8 data), set 5 0, set 3 (r 2), set 4 1]),
      (0x4025, [set 6 (data.bit 3)])])
  tick := [when (r 4) [when (r 3) [set 3 (r 3 - 1)] [set 4 0, set 5 1]]]
  irq := r 5

/-- The fixed 32 KiB may be the whole ROM. A cycle counter stops at 5,750. -/
def smb2j : Board where
  name := "09-034A"
  source := wiki 304
  cpu := [prg 0x6000 13 (4 + r 0), prg 0x8000 15 0]
  names := wiredNames
  read := [{ condition := Expr.addrIn 0x4042 0x4055, value := 0xff }]
  write := cases addr [(0x4027, [set 0 (data.bit 0)]),
    (0x4068, [set 1 (data.bit 0), when (data.bit 0).not [set 2 0]])]
  tick := [when (r 1) [when ((r 2).lessThan 5750) [set 2 (r 2 + 1)]]]
  irq := (r 2).is 5750

/-- The fixed banks sit in reverse order. -/
def ks7031 : Board where
  name := "KS-7031"
  source := wiki 305
  cpu := windows2K 0x6000 [r 0, r 1, r 2, r 3] ++
    windows2K 0x8000 ((List.range 16).map fun i ↦ ((15 - i : Nat) : Expr))
  names := wiredNames
  write := onRom [.setAt 0 (addr >>> 11) 4 data]

/-- The address holds the bank. Bits 2 and 3 select within banks 8 to 11 unless bit 6
adds bits 4 and 5. Banks 12 to 15 repeat bank 11. -/
def ks7016 : Board where
  name := "KS-7016"
  source := wiki 306
  cpu := [prg 0x6000 13 (r 0), prg 0x8000 15 3]
  names := wiredNames
  power := [set 0 8]
  write :=
    let bank : Expr := .pick (addr.bit 6) (addr.bits 2 4) (8 ||| addr.bits 2 2)
    [when ((addr &&& 0xd903).is 0xd903) [set 0 (.pick (bank.lessThan 12) bank 11)]]

/-- An MMC3-like index and data port with two banks of RAM between the ROM banks. Each
name table has its own register. -/
def ks7037 : Board where
  name := "KS-7037"
  source := wiki 307
  cpu := [⟨0x6000, 12, .bank .work 0⟩, prg 0x7000 12 15, prg 0x8000 13 (r 6), prg 0xa000 12 28,
    ⟨0xb000, 12, .bank .work 1⟩, prg 0xc000 13 (r 7), prg 0xe000 13 15]
  names := [page (r 2 &&& 1), page (r 4 &&& 1), page (r 3 &&& 1), page (r 5 &&& 1)]
  write := cases (addr &&& 0xe001) [(0x8000, [set 8 data]), (0x8001, [.setAt 0 (r 8 &&& 7) 8 data])]

def lh51 : Board where
  name := "LH51"
  source := wiki 309
  cpu := [workRam, prg 0x8000 13 (r 0 &&& 0xf), prg 0xa000 13 13, prg 0xc000 14 7]
  names := stackedIf ((r 1).bit 3)
  write := cases (addr >>> 13) [(4, [set 0 data]), (7, [set 1 data])]

def ks7013b : Board where
  name := "KS-7013B"
  source := wiki 312
  cpu := halves (r 0 &&& 7) 0 1
  names := stackedIf ((r 1).bit 0)
  write := when inWork [set 0 data] :: onRom [set 1 data]

/-! ## Clones of Konami's VRC2 and VRC4

They use the registers of `VRC24` and keep their own from 18 up. -/

private def vrc2b : Board := { vrc2 ⟨[0], [1]⟩ with read := [] }

/-- A VRC4 behind swapped lines A13 and A14, so $A000 and $C000 trade places. The
game starts with banks 0 and 1 and expects 32 KiB in order, so the two program lines
must trade places as well. $900C picks the 32 KiB. The 4-bit speech DAC at $980C is
not modeled. -/
def cityFighter : Board :=
  let port := (VRCPins.mk [2] [3]).port
  let group := addr.wires [15, 13, 14, 12]
  { vrc4 ⟨[2], [3]⟩ with
    name := "City Fighter IV", source := wiki 266
    cpu := workRam :: prgSlots fun i ↦
      r 18 <<< 2 ||| (VRC24.prgLines ([0, 2, 1, 3][i]!)).wires [0, 1]
    write := VRC24.write4 port (group := group) ++
      [when ((group.is 9).both ((port.is 3).both (addr.bit 11).not)) [set 18 (data.bits 2 2)]] }

/-- A VRC2 with VRC4 mirroring and a counter of PPU A13. Every 86 falls, two lines
apart, raise the interrupt. Registers 18 to 21 hold the mirroring, the run bit, the
count and the pin.
https://forums.nesdev.org/viewtopic.php?p=205862#p205862 -/
def draculaKun : Board :=
  { vrc2b with
    name := "Boku Dracula-kun (VRC2 and PAL)", source := wiki 272
    names := pickNames ((r 18).bit 1) (single ((r 18).bit 0)) (vrcNames (r 2))
    write := vrc2b.write ++ cases (addr &&& 0xc00c) [
      (0x8004, [set 18 (data &&& 3)]), (0x800c, [set 21 1]), (0xc004, [set 21 0]),
      (0xc008, [set 19 1]), (0xc00c, [set 19 0, set 20 0, set 21 0])]
    presented := [when ((r 19).both ((Expr.before.bit 13).both (addr.bit 13).not))
      [set 20 (r 20 + 1), when ((r 20).is 86) [set 20 0, set 21 1]]]
    irq := r 21 }

/-- A VRC2 and a counter that steps every 256 cycles. The interrupt lasts while the
counter is $FF and the divider is in its first half. Registers 18 to 20 hold the
counter, the run bit and the divider.
https://forums.nesdev.org/viewtopic.php?t=16559 -/
def gremlins2 : Board :=
  let pins : VRCPins := ⟨[2], [3]⟩
  { vrc2 pins with
    name := "Gremlins 2 (VRC2 and counter)", source := wiki 273, read := []
    write := VRC24.write2 pins.port ++ cases (addr &&& 0xf00c) [(0xf000, [set 18 data]),
      (0xf008, [set 19 (data.bit 0), when (data.bit 0).not [set 20 0]])]
    tick := [when (r 19) [set 20 ((r 20 + 1) &&& 0xff),
      when ((r 20).is 0x80) [set 18 ((r 18 + 1) &&& 0xff)]]]
    irq := (r 19).both (((r 18).is 0xff).both (r 20 |>.lessThan 0x80)) }

/-- A VRC4 that leaves counting alone when $F003 acknowledges. -/
def lethalWeapon : Board :=
  { vrc4 ⟨[1], [0]⟩ (copies := false) with name := "TF1201", source := wiki 298 }

/-- A VRC2 and two counters. The low one counts 4,096 cycles and steps the high one
down halfway. Registers 18 to 20 hold the run bit and both counters. Only running
counters drive the pin, because $F000 clears it. -/
def batmanTh2131 : Board :=
  { vrc2b with
    name := "TH2131-1", source := wiki 308
    write := vrc2b.write ++ cases (addr &&& 0xf003) [(0xf000, [set 18 0, set 19 0]),
      (0xf001, [set 18 1]), (0xf003, [set 20 (data.bits 4 4)])]
    tick := [when (r 18) [set 19 ((r 19 + 1) &&& 0xfff),
      when ((r 19).is 2048) [set 20 ((r 20 - 1) &&& 0xf)]]]
    irq := (r 18).both ((r 20).not.both (r 19 |>.lessThan 2048)) }

/-! ## Single games -/

/-- Three program banks, eight pattern banks and a register for each name table.
Address line A4 tells them apart.
https://forums.nesdev.org/viewtopic.php?p=218722#p218722 -/
def contraBootleg : Board where
  name := "Contra (bootleg)"
  source := wiki 326
  cpu := [workRam, prg 0x8000 13 (r 12), prg 0xa000 13 (r 13), prg 0xc000 13 (r 14),
    prg 0xe000 13 (lastPrg 13)]
  ppu := chrSlots r
  names := (List.range 4).map fun i ↦ page (r (8 + i) &&& 1)
  write := onRom [when (addr.bit 4)
    [when ((addr &&& 0xf).lessThan 12) [.setAt 0 (addr &&& 0xf) 12 data]]
    [when (addr.lessThan 0xe000) [.setAt 12 (addr.bits 13 2) 4 data]]]

/-- The test cartridge sums 128 bytes with weak bits again and again until the sum
changes. Mixed bits of the CPU cycle stand in for the noise, so a run repeats exactly. -/
def rt01 : Board where
  name := "RT-01"
  source := wiki 328
  cpu := [prg 0x8000 15 0]
  names := wiredNames
  read := [{ condition := (addr &&& 0xbf80).is 0xbe80 |>.either ((addr &&& 0xbf80).is 0x8e80)
             value := 0xf2 ||| ((Expr.cycle * 0x9e3779b1) >>> 20 &&& 0xd) }]

/-- A cut-down Namco 163. Registers 0 to 7 hold the pattern banks, 8 to 11 the name
tables and 12 to 14 the program banks. Bit 15 of the counter in register 16 lets it
run, and its overflow stops it. Register 17 is the pin.
https://forums.nesdev.org/viewtopic.php?t=17469 -/
def sangokushi : Board where
  name := "Sangokushi II (bootleg)"
  source := wiki 330
  cpu := [workRam, prg 0x8000 13 (r 12 &&& 0x1f), prg 0xa000 13 (r 13 &&& 0x1f),
    prg 0xc000 13 (r 14 &&& 0x1f), prg 0xe000 13 (lastPrg 13)]
  ppu := chrSlots r
  names := (List.range 4).map fun i ↦ page (r (8 + i) &&& 1)
  write := onRom [when (addr.bit 10)
    (cases (addr &&& 0xe400) [(0x8400, [set 16 ((r 16).withBits 0 8 data)]),
      (0xa400, [set 16 ((r 16).withBits 8 8 data), set 17 0])])
    [.setAt 0 (addr >>> 11) 16 data]]
  tick := [when ((r 16).bit 15) [set 16 ((r 16 + 1) &&& 0xffff), when (r 16).not [set 17 1]]]
  irq := r 17

/-- An FPGA with a cycle timer, sample queues and one palette number for each tile.
Registers 0 to 5 hold the program bank, the control and the pattern banks, 6 to 9 the
timer, 10 to 17 two sample queues and 18 the last name table address. The queues fill
and drain, but their sound is not modeled. -/
def dripGame : Board where
  name := "DripGame"
  source := "https://www.nesdev.org/wiki/UNIF/UNL-DripGame"
  cpu := [⟨0x6000, 13, .bank .work 0 ((r 1).bit 3)⟩, prg 0x8000 14 (r 0 &&& 0xf),
    prg 0xc000 14 (lastPrg 14)]
  ppu := (List.range 4).map fun i ↦ chr (0x800 * i) 11 (r (2 + i) &&& 0xf)
  names := vrcNames (r 1)
  innerBytes := 2048
  read :=
    let status := fun (count : Expr) ↦ (count.is 256 <<< 7) ||| (count.not <<< 6)
    [{ condition := Expr.addrIn 0x4800 0x4fff, value := (Expr.pin .switches &&& 1) <<< 7 ||| 0x64 },
     { condition := Expr.addrIn 0x5000 0x57ff, value := status (r 10) },
     { condition := Expr.addrIn 0x5800 0x5fff, value := status (r 11) }]
  write :=
    let queue := fun (i : Nat) ↦ [(4 * i, [set (10 + i) 0]),
      (4 * i + 1, [when (r (10 + i)).not [set (12 + i) (r (14 + i))],
        when ((r (10 + i)).lessThan 256) [set (10 + i) (r (10 + i) + 1)]]),
      (4 * i + 2, [set (14 + i) ((r (14 + i)).withBits 0 8 data)]),
      (4 * i + 3, [set (14 + i) ((r (14 + i)).withBits 8 4 data)])]
    onRom [when (addr.bit 14) [.poke .inner (addr &&& 0x7ff) (data &&& 3)]
      (cases (addr &&& 0xf) (queue 0 ++ queue 1 ++ [
        (8, [set 6 data]),
        (9, [set 7 ((data &&& 0x7f) <<< 8 ||| r 6), set 8 (data.bit 7), set 9 0]),
        (10, [set 1 data]), (11, [set 0 data])])
        [.setAt 2 (addr &&& 3) 4 data])]
  tick :=
    let drain := fun (i : Nat) ↦ when (r (10 + i)) [when (r (12 + i)) [set (12 + i) (r (12 + i) - 1)]
      [set (12 + i) (r (14 + i)), set (10 + i) (r (10 + i) - 1)]]
    [when (r 8) [when (r 7) [set 7 (r 7 - 1)] [set 8 0, set 9 1]], drain 0, drain 1]
  irq := r 9
  fetched := [when ((Expr.addrIn 0x2000 0x2fff).both ((addr &&& 0x3ff).lessThan 0x3c0)) [set 18 addr]]
  supply :=
    let side : Expr := .pick ((r 1).bit 0) ((r 18).bit 11) ((r 18).bit 10)
    let table : Expr := .pick ((r 1).bit 1) ((r 1).bit 0) side
    [{ condition := ((r 1).bit 2).both ((Expr.addrIn 0x2000 0x2fff).both
         ((addr &&& 0x3ff).atLeast 0x3c0))
       value := .peek .inner (table <<< 10 ||| (r 18 &&& 0x3ff)) * 0x55 }]

/-- The Chinese PEC-586. Mode 0 builds $8000 to $FFFF from the last 1 KiB of each
8 KiB in the second 256 KiB. Mode 2 replaces its first 8 KiB, and modes 1 and 3 select
32 KiB. Bit 7 turns the pattern RAM into a screen of 1 bit per pixel. Registers 1 and
2 hold PPU A0 and A9 of the last name table fetch. The tape port is not modeled. -/
def pec586 : Board where
  name := "PEC-586"
  source := wiki 257
  cpu := [workRam, prg 0x8000 15 (r 0 &&& 7),
    ⟨0x8000, 13, .pick ((r 0).bit 4) (.bank .prg ((r 0 &&& 7) <<< 2)) (.bank .prg (0x20 |||
      (r 0).wires [5, 3, 2, 1, 0]))⟩]
  names := stackedIf ((r 0).bit 3)
  write := [when ((addr &&& 0xf700).is 0x5000) [set 0 data]]
  read := [{
    condition := (addr.atLeast 0x8000).both (((r 0).bit 4).not.both
      (((r 0).bit 6).not.either (addr.atLeast 0xa000)))
    value := .peek .prg (0x41c00 ||| addr.bits 10 5 <<< 13 ||| (addr &&& 0x3ff)) }]
  presented := [when ((addr.bit 13).both (Expr.before.bit 13).not) [set 1 (addr.bit 0),
    set 2 (addr.bit 9)]]
  ppu := [⟨0, 13, .bank .chr 0 ((r 0).bit 7).not⟩]
  supply := [{ condition := onePlane, value := .peek .chr cell }]
  stored := [when onePlane [.poke .chr cell data]]
where
  onePlane : Expr := ((r 0).bit 7).both (addr.lessThan 0x2000)
  /-- Where a read or a write at a pattern address arrives in this mode. -/
  cell : Expr := (addr &&& 0xff7) ||| r 1 <<< 3 ||| r 2 <<< 12

/-! ## OneBus consoles

The VT02 and its successors have the bank registers on the console's own chip, with
the MMC3 registers as a second way in. Registers 0 to 10 are those of `MMC3`. 11 to 19
hold $4100, $4109, $410A, $410B, $2018, $201A and the outer lines. These boards cover
the banks, the mirroring and the interrupt that MMC3 software uses. The console's
pictures with 4 bits per pixel, its video address extension, palette, sound, timers
and scrambled opcodes and patterns belong to the enhanced console and are left out.
So is bit 7 of $410B, which counts lines instead of rises of A12. -/

/-- `video` maps the registers $2012 to $2017, `index` the MMC3's 0 to 7 and `program`
$4107 and $4108 to the bank registers. -/
structure OneBus where
  video : List Nat := [2, 3, 4, 5, 0, 1]
  index : List Nat := [0, 1, 2, 3, 4, 5, 6, 7]
  program : List Nat := [6, 7]

/-- The submappers of mapper 256 without scrambled opcodes. For 5 the page sends $2016 and
$2017 to the same banks as $2015 and $2014 and leaves $1800 to $1FFF without a register.
The boards only trade addresses, so those two get the banks that are left. -/
def oneBusWiring : Nat → OneBus
  | 1 => { video := [3, 2, 1, 0, 5, 4], index := [5, 4, 3, 2, 1, 0, 6, 7] }
  | 2 => { index := [0, 1, 2, 3, 4, 5, 7, 6], program := [7, 6] }
  | 3 => { video := [1, 0, 5, 4, 2, 3] }
  | 4 => { video := [4, 1, 2, 0, 5, 3] }
  | 5 => { video := [3, 2, 1, 0, 5, 4] }
  | _ => {}

/-- `outerPrg` and `outerChr` drive the address lines from A24 up. Images without a
pattern ROM read patterns from the program ROM. Like the MMC3, bit 6 of $4105 swaps
$8000 with $C000 only. $4105 mirrors $8000 except for bit 5, and bit 3 of $410B cuts
off the MMC3 registers from $8000 up. -/
def oneBus (mapper : Nat) (w : OneBus) (outerPrg outerChr ram : Expr := 0)
    (extra : List (Nat × List Action) := []) : Board :=
  let bank := fun (slot : Nat) ↦
    let inner := swapSlots ((r 8).bit 6) (r 6) (r 7) (.pick ((r 14).bit 6) (r 12) 0xfe) 0xff slot
    let mask := select (r 14 &&& 7) [0x3f, 0x1f, 0xf, 7, 3, 1, 0, 0xff]
    (inner &&& mask) ||| (r 13 &&& (mask ^^^ 0xff)) ||| (r 11).bits 4 4 <<< 8 ||| outerPrg <<< 11
  let pattern := fun (slot : Nat) ↦
    let mask := select (r 16 &&& 7) [0xff, 0x7f, 0x3f, 0xff, 0x1f, 0xf, 7, 0xff]
    (MMC3.chrBank slot &&& mask) ||| (r 16 &&& 0xf8 &&& (mask ^^^ 0xff)) |||
      (r 15).bits 4 3 <<< 8 |||
      (r 11).bits 0 4 <<< 11 ||| outerChr <<< 14
  let store := fun (ids : List Nat) (first : Nat) ↦ show List (Nat × List Action) from
    ids.zipIdx.map fun (id, i) ↦ (first + i, [set id data])
  { mmc3 with
    name := "OneBus", source := wiki mapper
    cpu := MMC3.workWindow :: prgSlots bank
    ppu := (List.range 8).map fun i ↦ ⟨0x400 * i, 10, .pick ram (.bank .chrRam (i : Expr))
      (.pick (.pin .chrRom) (.bank .chr (pattern i)) (.bank .prg (pattern i)))⟩
    writesFrom := 0x2012
    write := cases addr (store w.video 0x2012 ++ store w.program 0x4107 ++ extra ++ [
        (0x2018, [set 15 data]), (0x201a, [set 16 data]), (0x4100, [set 11 data]),
        (0x4101, MMC3.counter 0), (0x4102, MMC3.counter 1), (0x4103, MMC3.counter 2),
        (0x4104, MMC3.counter 3), (0x4105, [set 8 (data &&& 0xdf)]),
        (0x4106, MMC3.setNames), (0x4109, [set 12 data]), (0x410a, [set 13 data]),
        (0x410b, [set 14 data])])
      [when ((r 14).bit 3).not
        [when ((addr &&& 0xe001).is 0x8001) [.setAt 0 (select (r 8 &&& 7) (w.index.map fun n : Nat ↦ n)) 8 data]
          MMC3.write]] }

/-- The output pins at $412C drive A24 and A25, as far as $412B makes them outputs.
Submapper 0 joins the pins of the other three. $4242 swaps the patterns for RAM. -/
def oneBusOuter (submapper : Nat) : Board :=
  let pins := r 17 &&& r 19
  let pocket := submapper == 0 || submapper == 2
  let a24 := match submapper with
    | 0 => pins.bit 1 ||| pins.bit 2
    | 3 => pins.bit 2
    | _ => pins.bit 1
  let outer := if pocket then a24 ||| pins.bit 0 <<< 1 else a24
  let board := oneBus 270 {} outer outer (if pocket then r 18 else 0)
    ([(0x412b, [set 19 data]), (0x412c, [set 17 data])] ++
      if pocket then [(0x4242, [set 18 (data.bit 0)])] else [])
  -- Bit 3 reads a jumper.
  if pocket then { board with read := [{
    condition := (addr.is 0x412c).both ((r 19).bit 3).not
    value := (.openBus &&& 0xf7) ||| (Expr.pin .switches &&& 1) <<< 3 }] } else board

/-- The VT3x adds lines for 256 MiB and a bit that selects pattern RAM. The page does
not say how the other legacy mappers of $411D combine with the outer banks, so only
its MMC3 mode works here. -/
def vt3x : Board :=
  let lines := fun (high low : Nat) ↦ ((r 18).bit 0 <<< 2 ||| (r 17).wires [high, low]) <<< 1
  oneBus 296 {} (lines 2 0) (lines 3 1) ((r 19).bit 2)
    [(0x411d, [set 19 data]), (0x412c, [set 17 data]), (0x412e, [set 18 data])]

end Extended256
end Lemurs.NES.Boards
