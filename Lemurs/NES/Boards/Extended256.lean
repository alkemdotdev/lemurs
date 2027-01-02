import Lemurs.NES.Boards.ChineseASIC
import Lemurs.NES.Boards.Extended256More
import Lemurs.NES.Boards.MMC3Clones
import Lemurs.NES.Boards.MulticartsA

/-!
# NES 2.0 mappers 256 to 341

Most of these numbers belong to clones of the MMC3 in multicarts, where more registers
drive the high address lines. Registers 0 to 10 are those of `MMC3`, and the boards
keep their own from 11 up. `Extended256More.lean` has the boards without an MMC3.

No page describes the boards of 259, 275 to 280, 316 to 318 and 329, and 311 was
assigned in error. They have no entry.
-/
namespace Lemurs.NES.Boards
open Syntax

namespace Extended256

open MMC3 (prgLines ramOn ramWrite)

/-- `MMC3.clone` with a register in place of the work RAM. Reset does not reach it. -/
def clone (mapper : Nat) (name : String) (bank tile : Nat → Expr) (extra : List Action) : Board :=
  { MMC3.clone mapper name bank tile extra [] with cpu := prgSlots bank }

/-- The 8 KiB in a window when `bank` counts 32 KiB. -/
def part32 (bank : Expr) (slot : Nat) : Expr := bank <<< 2 ||| (slot : Expr)

/-! ## AA6023 (COOLBOY, MINDKIDS) -/
namespace AA6023

/-- How one wiring of the chip spreads its registers 11 ($xxx0) to 16 ($xxx5) over the ROM.
$xxx5 is stored but does nothing here. Its bit 4 would put pattern lines A16 and A17 on
program lines A18 and A19, and the page does not say which pattern bank counts. -/
structure Wiring where
  /-- Program line A20, and the lines from A21 up as one number. -/
  a20 : Expr := 0
  high : Expr := 0
  /-- Pattern lines from A18 up as one number. -/
  chrHigh : Expr := 0
  /-- CPU A14 selects the half of a 32 KiB bank in GNROM mode. -/
  wide : Expr := (r 12).bit 1
  /-- The pattern RAM accepts writes. -/
  chrWrites : Expr := 1
  names : List Source := switchedNames (r 9)
  /-- The registers sit at $7000 instead of $6000. -/
  late : Bool := false
  /-- Pattern line A17 selects one of two program chips. -/
  twoChips : Bool := false

def wiring (submapper : Nat) : Wiring :=
  match submapper / 2 with
  | 0 => { a20 := (r 12).bit 4
           -- With both SC bits clear, A25 follows A0. Cartridges hold the same bytes in both halves.
           high := (r 12).wires [3, 2] ||| ((r 11).bits 4 2 <<< 2) |||
             (((r 12).bit 0).not.both ((r 14).bit 0) <<< 4)
           chrHigh := (r 11).bits 4 2 }
  | 1 => { a20 := (r 12).bit 3, high := (r 12).wires [1, 2] ||| ((r 11).bits 4 2 <<< 2)
           chrHigh := (r 11).bits 4 2, wide := ((r 12).bit 4).not, late := true }
  | 2 => { a20 := (r 11).bit 4, high := (r 11).bit 5
           chrHigh := (r 11).bits 4 2 ||| ((r 11).bits 1 2 <<< 2) }
  | 3 => { a20 := (r 12).bit 4, high := (r 12).wires [3, 2] ||| ((r 11).bits 4 2 <<< 2)
           chrHigh := (r 11).bits 4 2, twoChips := true }
  -- The page marks bit 4 of $xxx1 as unused here. The cartridges select A20 with it.
  | 4 => { a20 := (r 12).bit 4, chrWrites := ((r 11).bit 4).not }
  | _ => { a20 := (r 12).bit 4, high := (r 12).wires [3, 2]
           names := pickNames ((r 11).bit 5) (switchedNames (r 9)) (single ((r 11).bit 4)) }

private def gnrom : Expr := (r 14).bit 4
private def weird : Expr := (r 14).bit 6

/-- Lines A13 to A16 follow the mode. Each line from A17 to A20 comes from the
MMC3 or from the offset in $xxx0 and $xxx1. -/
def prgBank (w : Wiring) (slot : Nat) : Expr :=
  let chip := if slot < 2 then prgLines slot
    else .pick (weird.both ((r 8).bit 6).not) 0 (prgLines slot)
  let half : Expr := .pick w.wide ((slot / 2 : Nat) : Expr) ((r 14).bit 1)
  let low : Expr :=
    .pick gnrom (((r 14).bits 2 2 <<< 2) ||| (half <<< 1) ||| ((slot % 2 : Nat) : Expr)) chip
  let fromChip := (((r 11).bit 6).not <<< 4) ||| (((r 12).bit 7).not <<< 5) |||
    ((r 12).bit 6 <<< 6) ||| ((r 12).bit 5 <<< 7)
  let offset := ((r 11).bits 0 3 <<< 4) ||| (w.a20 <<< 7)
  let bank := (low &&& 0xf) ||| (chip &&& fromChip) ||| (offset &&& (fromChip ^^^ 0xf0)) |||
    (w.high <<< 8)
  if w.twoChips then
    let chips := Expr.banks .prg 13 >>> 1
    -- The line belongs to the pattern bank that the PPU reads. This takes the one at $0000.
    let second : Expr := .pick ((r 11).bit 7) ((r 11).bit 3) ((MMC3.chrBank 0).bit 7)
    bank % chips + chips * second
  else bank

def chrBank (w : Wiring) (slot : Nat) : Expr :=
  let half := slot % 4
  let chip : Expr := .pick (weird.both (((r 8).bit 7).is ((slot / 4 : Nat) : Expr)))
    (if half % 2 == 0 then r (half / 2) else 0) (MMC3.chrBank slot)
  -- The page calls bits 4 to 6 of $xxx2 a mask for A14 to A16. Games with all three clear
  -- still need those lines, so a set bit holds its line low here.
  let bank := r 13 &&& 0xf &&& ((r 13).bits 4 3 <<< 1 ^^^ 0xf)
  let low : Expr := .pick gnrom (bank <<< 3 ||| (slot : Expr)) chip
  let a17 : Expr := .pick ((r 11).bit 7) ((r 11).bit 3) (chip.bit 7)
  (low &&& 0x7f) ||| (a17 <<< 7) ||| (w.chrHigh <<< 8)

/-- $xxx4 names the 2 KiB bank that comes from RAM on a board with both chips. -/
private def chrWindow (w : Wiring) (slot : Nat) : Window :=
  let bank := chrBank w slot
  let ram := (Expr.pin .chrRom).both (((r 15).bit 0).both ((MMC3.chrBank slot >>> 1).is (r 15 >>> 1)))
  ⟨0x400 * slot, 10, .pick ram (.bank .chrRam (MMC3.chrBank slot)) (.bank .chr bank w.chrWrites)⟩

/-- Bit 7 of $xxx3 locks every register but $xxx2 in MMC3 mode. Bit 7 of $xxx2
locks its own high half. -/
private def configure : List Action :=
  let locked := ((r 14).bit 7).both gnrom.not
  [when ((addr &&& 7).is 2) [set 13 (.pick ((r 13).bit 7) ((r 13 &&& 0xf0) |||
    (data &&& 0xf)) data)]
    [when (locked.not.both ((addr &&& 7).lessThan 6)) [.setAt 11 (addr &&& 7) 8 data]]]

/-- An MMC3 clone that also runs NROM and GNROM games from up to 64 MiB. -/
def board (submapper : Nat) : Board :=
  let w := wiring submapper
  let base := if submapper % 2 == 1 then 5 else if w.late then 7 else 6
  -- The chip ignores the write protection in bit 6 of $A001.
  let ram : Source := .pick ((r 10).bit 7) (.bank .work 0) .nothing
  { mmc3 2 with
    name := "AA6023 (COOLBOY)", source := wiki 268
    cpu := ⟨0x5000, 12, .pick (((r 14).bit 5).both ((r 10).bit 7)) (.bank .work 1) .nothing⟩ ::
      ⟨0x6000, 13, ram⟩ :: prgSlots (prgBank w)
    ppu := (List.range 8).map (chrWindow w)
    names := w.names
    -- $A000 holds 0, whatever mirroring the header names. A reset clears the MMC3 part too.
    power := (mmc3 2).power ++ [set 9 1]
    reset := MMC3.restart ++ set 9 1 :: clear [11, 12, 13, 14, 15, 16]
    write := MMC3.write ++ [when ((addr >>> 12).is base) configure] }

end AA6023

/-! ## Multicarts with an MMC3 clone -/

/-- Mapper 260. Register 11 holds the mode, 12 and 13 the program and pattern bases and
14 the latch that NROM and CNROM games use. -/
def hp10xx : Board :=
  let mode := r 11
  let wide := (mode.bit 0).either (mode.bit 1)
  let bank := fun (slot : Nat) ↦ Expr.pick (mode.bit 2) (quarterBank (r 12 &&& 0x3f) wide slot)
    (.pick (mode.bit 1) (within 4 (prgLines slot) ((r 12).bits 3 3))
      (within 5 (prgLines slot) ((r 12).bits 4 2)))
  let tile := fun (slot : Nat) ↦
    let inner : Expr := .pick (mode.bit 1) (.pick (mode.bit 0) 3 1) 0
    let latched := (r 13 &&& (inner ^^^ 0x7f)) ||| (r 14 &&& inner)
    Expr.pick (mode.bit 2) (latched <<< 3 ||| (slot : Expr))
      (.pick (mode.bit 0) (within 7 (MMC3.chrBank slot) ((r 13).bits 4 3))
        (within 8 (MMC3.chrBank slot) ((r 13).bits 5 2)))
  { MMC3.clone 260 "HP10xx" bank tile [
      when ((addr &&& 0xf000).is 0x5000) [when (mode.bit 7).not [when ((addr &&& 3).lessThan 3)
        [.setAt 11 (addr &&& 3) 4 data]]],
      when (addr.atLeast 0x8000) [set 14 data]] [] with
    names := pickNames (mode.bit 2) (stackedIf ((r 14).bit 2)) (switchedNames (r 9))
    read := [{ condition := (addr &&& 0xf003).is 0x5000
               value := (.openBus &&& 0xfc) ||| (.pin .switches &&& 3) }] }

/-- Mapper 262. Register $4100 adds a line to each 2 KiB of patterns or selects 8 KiB of
RAM for all of them. -/
def streetHeroes : Board :=
  let mine := (addr &&& 0xc100).is 0x4100
  let tile := fun i ↦ within 8 (MMC3.chrBank i) ((r 11).bit ([3, 2, 0, 1][i / 2]!))
  { clone 262 "SHERO" prgLines tile [when mine [set 11 data]] with
    ppu := chrSlots tile ((r 11).bit 6)
    read := [{ condition := mine
               value := (.openBus &&& 0x7f) ||| (Expr.pin .switches &&& 1) <<< 7 }]
    legacyChrRam := 8192 }

/-- Mapper 263 takes A12 for the chip's A0 and mixes the data lines. -/
def kof97 : Board :=
  { clone 263 "KOF97" prgLines MMC3.chrBank [] with
    write := onRom (MMC3.send (addr.bits 12 3) (data.wires [7, 6, 2, 4, 3, 0, 5, 1])) }

def jy119 : Board :=
  let outer := (r 11).wires [5, 2, 1]
  clone 267 "JY-119" (fun i ↦ within 5 (prgLines i) outer)
    (fun i ↦ within 7 (MMC3.chrBank i) outer) [when inWork [set 11 data]]

/-- Mapper 269 reads patterns from the program ROM through mixed data lines. Writes to
$5000 fill registers 11 to 14 in turn, and 15 counts them. -/
def gamesXplosion : Board :=
  let prgMask := (r 14 &&& 0x3f) ||| 0x3c0
  let chrMask := ((0xffffff00 : Expr) >>> (r 13 &&& 0xf)) ||| 0x3f00
  let prgOuter := r 12 ||| (r 14).bits 6 2 <<< 8
  let chrOuter := r 11 ||| (r 13).bits 4 4 <<< 8 ||| (r 14).bits 6 2 <<< 12
  let bank := fun i ↦ (prgLines i &&& (prgMask ^^^ 0x3ff)) ||| (prgOuter &&& prgMask)
  { MMC3.clone 269 "Games Xplosion 121-in-1" bank MMC3.chrBank [when ((addr &&& 0xf008).is 0x5000)
      [.setAt 11 (r 15) 4 data, set 15 ((r 15 + 1) &&& 3)]] [] with
    ppu := (List.range 8).map fun i ↦ prg (0x400 * i) 10
      ((MMC3.chrBank i &&& (chrMask ^^^ 0xffffffff) &&& 0xff) ||| (chrOuter &&& chrMask))
    power := MMC3.power ++ [set 13 0xf]
    supply := [{ condition := addr.lessThan 0x2000
                 value := Expr.mapped.wires [7, 0, 6, 1, 5, 2, 4, 3] }] }

/-- Mapper 287. A switch lets bit 2 select the 32 KiB mode as bit 3 does. The page draws
the register on the data lines, but the page of 321 says that this board looks at address
lines, as its relatives 321, 322 and 339 do. FCEUmm and Mesen read the address too. -/
def k3088 : Board :=
  let outer := r 11 &&& 3
  let wide := ((r 11).bit 3).either ((r 11).bit 2 |>.both (.pin .switches))
  clone 287 "K-3088 and 411120-C"
    (fun i ↦ .pick wide (part32 (outer <<< 2 ||| (r 11).bits 4 2) i) (within 4 (prgLines i) outer))
    (fun i ↦ within 7 (MMC3.chrBank i) outer) [when ramOn [set 11 addr]]

/-- Mapper 291. The register answers even while $A001 disables work RAM. -/
def mortalKombat6 : Board :=
  let outer := (r 11).bit 6
  clone 291 "Kasheng 2-in-1"
    (fun i ↦ within 4 (.pick ((r 11).bit 5) (part32 ((r 11).bits 1 2) i) (prgLines i)) outer)
    (fun i ↦ within 8 (MMC3.chrBank i) outer) [when inWork [set 11 data]]

/-- Mapper 292. The chip remembers the last byte that the CPU wrote anywhere, in register
14. A read at $6000 to $7FFF copies it into register 11 or 12, as bit 5 of the last write
there chose. 11 mixes the first pattern bank and 12 holds the banks at $0800 and $1000. -/
def dragonFighter : Board :=
  let tile := fun (slot : Nat) ↦
    let pair := MMC3.chrBank slot >>> 1
    match slot / 2 with
    | 0 => (r 11 ^^^ pair) <<< 1 ||| ((slot % 2 : Nat) : Expr)
    | 1 => (((r 12).bit 6 <<< 7) ^^^ pair) <<< 1 ||| ((slot % 2 : Nat) : Expr)
    | _ => (r 12 &&& 0x3f) <<< 2 ||| ((slot % 4 : Nat) : Expr)
  let board := clone 292 "BMW8544" prgLines tile [when ramOn [set 13 (data.bit 5)]]
  { board with
    write := board.write ++ [set 14 data]
    writesFrom := 0
    read := [{ condition := ramOn, value := .openBus
               actions := [when (r 13) [set 12 (r 14)] [set 11 (r 14)]] }] }

/-- Mapper 313. Every reset moves to the next of four games. The page does not say where
the games of submapper 4 start, so it has no entry. -/
def resetTxrom (submapper : Nat) : Board :=
  { MMC3.clone 313 "RESET-TXROM"
      (fun i ↦ within (if submapper % 2 == 1 then 5 else 4) (prgLines i) (r 11))
      (fun i ↦ within (if submapper >= 2 then 8 else 7) (MMC3.chrBank i) (r 11)) [] with
    reset := [set 11 ((r 11 + 1) &&& 3)] }

/-- Mapper 315. The outer bank replaces program lines A17 and A18 and pattern line A18,
and pulls pattern lines A16 and A17 up. In the last quarter of the program CPU A14
drives ROM A14 and the chip sees it low. -/
def bmc830134C : Board :=
  clone 315 "830134C"
    (fun i ↦ within 4 (.pick ((r 11 &&& 6).is 6) (MMC3.prgDirect i) (prgLines i)) ((r 11).bits 1 2))
    (fun i ↦
      within 8 (MMC3.chrBank i ||| (r 11).bit 3 <<< 6 ||| (r 11).bit 1 <<< 7) ((r 11).bit 0))
    [when ramWrite [set 11 data]]

def bmc820310C : Board :=
  let outer := (r 11).bit 2
  clone 321 "820310-C"
    (fun i ↦ within 4 (.pick ((r 11).bit 3) (part32 ((r 11).bits 4 2) i) (prgLines i)) outer)
    (fun i ↦ within 7 (MMC3.chrBank i) outer) [when ramWrite [set 11 addr]]

/-- Mapper 322. Without bit 5 the board picks NROM games, and inner banks 0 and 4 have
16 KiB. Bit 7 doubles the outer bank of MMC3 games, and the same number then counts
banks of 256 KiB. -/
def k3033 : Board :=
  let outer := (r 11).wires [6, 4, 3]
  let large := (r 11).bit 7 |>.both ((r 11).bit 5)
  let nrom := fun i ↦ within 4 (quarterBank (r 11 &&& 7) ((r 11 &&& 3).isNot 0) i) outer
  clone 322 "K-3033" (fun i ↦ .pick ((r 11).bit 5)
      (.pick large (within 5 (prgLines i) outer) (within 4 (prgLines i) outer)) (nrom i))
    (fun i ↦ .pick large (within 8 (MMC3.chrBank i) outer) (within 7 (MMC3.chrBank i) outer))
    [when ramOn [set 11 addr]]

/-- Mapper 325 mixes address lines on both sides of the chip. -/
def maliSplash : Board :=
  let swap := fun (low high : Nat) (bank : Expr) ↦
    (bank.withBits low 1 (bank.bit high)).withBits high 1 (bank.bit low)
  { MMC3.clone 325 "MALISB" (fun i ↦ swap 2 3 (prgLines i)) (fun i ↦ swap 1 5 (MMC3.chrBank i))
      [] [] with
    write := onRom (MMC3.send
      (addr.bits 13 2 <<< 1 ||| (addr.bit 3).either ((addr.bit 2).both (addr.bit 14))) data) }

/-- Mapper 327. The outer bank locks once it is not 0. Work RAM sees the same writes. Bits 3
and 5 let one more line of the chip pass the mask, and the outer bank is joined to it. -/
def bmc1024CA1 : Board :=
  let outer := r 11 &&& 7
  let high := fun (large : Expr) (bits : Nat) (bank : Expr) ↦
    Expr.pick large (bank.bits 0 (bits + 1)) (bank.bits 0 bits) ||| outer <<< bits
  { MMC3.clone 327 "10-24-C-A1" (fun i ↦ high ((r 11).bit 3) 4 (prgLines i)) MMC3.chrBank
      [when (ramWrite.both outer.not) [set 11 addr]] [] with
    ppu := (List.range 8).map fun i ↦ ⟨0x400 * i, 10, .pick ((r 11).bit 4)
      (.bank .chrRam (MMC3.chrBank i)) (.bank .chr (high ((r 11).bit 5) 7 (MMC3.chrBank i)))⟩
    legacyChrRam := 8192 }

/-- Mapper 333. A12 separates the outer register from the chip. -/
def newStar8 : Board :=
  let outer := (r 11).bits 2 2
  { clone 333 "NEWSTAR-GRM070-8IN1"
      (fun i ↦ .pick ((r 11).bit 4) (within 4 (prgLines i) outer) (part32 (r 11 &&& 0xf) i))
      (fun i ↦ within 7 (MMC3.chrBank i) outer) [] with
    write := onRom [when (addr.bit 12) [set 11 data] (MMC3.send MMC3.port data)] }

/-- Mapper 334. The chip serves only the patterns and the name tables. -/
def fiveInOne1993 : Board :=
  { clone 334 "5/20-in-1 1993 Copyright" (part32 ((r 11).bits 1 2)) MMC3.chrBank
      [when (ramWrite.both ((addr &&& 3).is 0)) [set 11 data]] with
    read := [{ condition := ramOn.both ((addr &&& 3).is 2)
               value := (.openBus &&& 0xfe) ||| (.pin .switches &&& 1) }] }

/-- Mapper 339. The address latches the outer bank. Bit 5 starts an MMC3 game and locks
it. Each submapper has its own sign for a game of 32 KiB. Bit 7 takes A0 and A1 of the
ROM from solder pads, which a menu reads. -/
def k3006 (submapper : Nat) : Board :=
  let outer := (r 11).bits 3 2
  let wide : Expr := match submapper with
    | 0 => (r 11 &&& 6).is 6
    | 1 => (r 11).bit 2
    | 2 => (r 11 &&& 0x11).isNot 0
    | 3 => (r 11 &&& 0x18).isNot 0
    | _ => (r 11 &&& 0x14).isNot 0
  let bank := fun i ↦
    within 4 (.pick ((r 11).bit 5) (prgLines i) (quarterBank (r 11 &&& 7) wide i)) outer
  { clone 339 "K-3006" bank (fun i ↦ within 7 (MMC3.chrBank i) outer)
      [when (ramWrite.both ((r 11).bit 5).not) [set 11 addr]] with
    read := [rewired ((r 11).bit 7) ((List.range 4).map bank) (padLines 2)] }

/-! ## Boards of other families with another outer bank -/

/-- Mapper 258. Mapper 215 with readable numbers at $5003 to $5006, which depend on the
low three bits of $5002. The page does not list them. Both known games decrypt their start
code with the numbers for 2, 3 and 7, and two emulators agree on all eight rows.
Blood of Jurassic never writes $5002, so that register starts at 7. -/
def unl158B : Board :=
  let chip := MMC3Clones.sugarSoftec false
  let number := fun (values : List Nat) ↦ values.zipIdx.foldr
    (fun (v, i) rest ↦ if v == 0 then rest else Expr.pick ((r 15).is (i : Expr)) (v : Expr) rest) 0
  { chip with
    name := "158B", source := wiki 258
    power := chip.power ++ [set 15 7]
    reset := chip.reset ++ [set 15 7]
    write := when ((addr &&& 0xf007).is 0x5002) [set 15 (data &&& 7)] :: chip.write
    read := ([[0, 0, 0, 1, 0, 0, 0, 1], [0, 0, 3, 0, 0, 0, 0, 2], [0, 0, 4, 4, 0, 0, 0, 4],
        [0, 3, 0, 5, 0, 0, 0, 0xf]].zipIdx.map fun (values, i) ↦
      { condition := (addr &&& 0xf007).is ((0x5003 + i : Nat) : Expr)
        value := (.openBus &&& 0xf0) ||| number values }) }

/-- Outer banks of 256 KiB or 128 KiB. -/
def jyOuter256 : Board :=
  let outer := JY.outer &&& 3
  jyMulticart 281 "YY841144C" (within 5 · outer) (within 8 · outer)

def jyOuter128 : Board :=
  let outer := JY.outer &&& 7
  jyMulticart 295 "13in1JY110" (within 4 · outer) (within 7 · outer)

/-- Bit 5 of $D003 widens the pattern bank to 512 KiB. Bit 3 reaches the ROM only if
bit 4 is set. The page of the chip gives this board 256 KiB program banks in both cases. -/
def jyOuterSplit : Board :=
  let high := ((JY.outer.bit 4).both (JY.outer.bit 3)) <<< 9
  jyMulticart 282 "J.Y. 18-in-1" (fun n ↦ within 5 n (JY.outer.bits 1 2))
    (fun n ↦ .pick (JY.outer.bit 5) (n &&& 0x1ff) (within 8 n (JY.outer.bit 0)) ||| high)

end Extended256

open Extended256 in
/-- Header numbers from 256 to 341. 264 and 301 duplicate mappers 83 and 242. -/
def Extended256.boards : List Entry :=
  (List.range 6).map (fun s ↦
    { mapper := 256, submappers := [s], board := oneBus 256 (oneBusWiring s) }) ++
  (List.range 4).map (fun s ↦ { mapper := 270, submappers := [s], board := oneBusOuter s }) ++
  (List.range 12).map (fun s ↦ { mapper := 268, submappers := [s], board := AA6023.board s }) ++
  (List.range 4).map (fun s ↦ { mapper := 313, submappers := [s], board := resetTxrom s }) ++
  (List.range 3).map (fun s ↦ { mapper := 336, submappers := [s], board := k3046 s }) ++
  (List.range 5).map (fun s ↦ { mapper := 339, submappers := [s], board := k3006 s }) ++ [
  -- Submapper 1 is a Russian variant that the page does not describe.
  { mapper := 257, submappers := [0, 2], board := pec586 },
  { mapper := 258, board := unl158B }, { mapper := 260, board := hp10xx },
  { mapper := 261, board := elfland }, { mapper := 262, board := streetHeroes },
  { mapper := 263, board := kof97 }, { mapper := 265, board := MulticartsA.t262 },
  { mapper := 266, board := cityFighter }, { mapper := 267, board := jy119 },
  { mapper := 269, board := gamesXplosion }, { mapper := 271, board := mgc026 },
  { mapper := 272, board := draculaKun }, { mapper := 273, board := gremlins2 },
  { mapper := 274, board := cartridgeStory }, { mapper := 281, board := jyOuter256 },
  { mapper := 282, board := jyOuterSplit }, { mapper := 283, board := blockFamily },
  { mapper := 284, board := dripGame }, { mapper := 285, board := a65as false },
  { mapper := 285, submappers := [1], board := a65as true },
  { mapper := 286, board := benshieng }, { mapper := 287, board := k3088 },
  { mapper := 288, board := gkcx1 }, { mapper := 289, board := bmc60311C },
  { mapper := 290, board := asder20 }, { mapper := 291, board := mortalKombat6 },
  { mapper := 292, board := dragonFighter }, { mapper := 293, board := newStar12 },
  { mapper := 294, board := b631601 },
  { mapper := 295, board := jyOuter128 }, { mapper := 296, board := vt3x },
  { mapper := 297, board := uziLightgun }, { mapper := 298, board := lethalWeapon },
  { mapper := 299, board := mgc023 }, { mapper := 300, board := golden190 },
  { mapper := 302, board := ks7057 }, { mapper := 303, board := ks7017 },
  { mapper := 304, board := smb2j }, { mapper := 305, board := ks7031 },
  { mapper := 306, board := ks7016 }, { mapper := 307, board := ks7037 },
  { mapper := 308, board := batmanTh2131 }, { mapper := 309, board := lh51 },
  { mapper := 310, board := k1053 }, { mapper := 312, board := ks7013b },
  { mapper := 314, board := pb011003 }, { mapper := 315, board := bmc830134C },
  { mapper := 319, board := hp898f }, { mapper := 320, board := bmc830425C },
  { mapper := 321, board := bmc820310C }, { mapper := 322, board := k3033 },
  { mapper := 323, board := faridSlrom }, { mapper := 324, board := faridUnrom },
  { mapper := 325, board := maliSplash }, { mapper := 326, board := contraBootleg },
  { mapper := 327, board := bmc1024CA1 }, { mapper := 328, board := rt01 },
  { mapper := 330, board := sangokushi }, { mapper := 331, board := ns03 },
  -- An older number for the same cartridge.
  { mapper := 130, board := ns03 },
  -- The page of mapper 224 names this submapper.
  { mapper := 224, board := AA6023.board 1 },
  { mapper := 332, board := super40 }, { mapper := 333, board := newStar8 },
  { mapper := 334, board := fiveInOne1993 }, { mapper := 335, board := ctc09 },
  { mapper := 337, board := ctc12in1 }, { mapper := 338, board := sa005 },
  { mapper := 340, board := k3036 }, { mapper := 341, board := tj03 }]

end Lemurs.NES.Boards
