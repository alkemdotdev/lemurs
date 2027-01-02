import Lemurs.NES.Boards.Syntax

/-! # Nintendo boards that the first Lemurs engines knew -/
namespace Lemurs.NES.Boards
open Syntax

/-- Program memory without banks, and work RAM. NROM-368 puts 46 KiB of program at
$4800. Its image has 2 KiB of padding in front, so offset 0 stands for $4000.
https://www.nesdev.org/wiki/NROM-368 -/
def fixedProgram : List Window :=
  let long := (Expr.banks .prg 11).is 24
  let low := fun (start shift : Nat) (other : Source) ↦
    (⟨start, shift, .pick long (.bank .prg 1) other⟩ : Window)
  [low 0x4800 11 .nothing, low 0x5000 12 .nothing, low 0x6000 13 (.bank .work 0),
   prg 0x8000 14 long, prg 0xc000 14 (long + 1)]

/-- Fixed program and pattern memory. The name tables follow a solder pad. -/
def nrom : Board where
  name := "NROM"
  source := "https://www.nesdev.org/wiki/NROM"
  cpu := fixedProgram
  names := wiredNames

/-- One latch selects 8 KiB of patterns. -/
def cnrom (conflicts : Bool) : Board where
  name := "CNROM"
  source := "https://www.nesdev.org/wiki/CNROM"
  cpu := fixedProgram
  ppu := [chr 0 13 (r 0)]
  names := wiredNames
  write := onRom [set 0 data]
  conflicts

/-- Reading tile $FD or $FE selects one of two banks for its pattern table.
The upper table answers on all eight rows of the tile. -/
def mmc2 : Board where
  name := "PxROM (MMC2)"
  source := "https://www.nesdev.org/wiki/MMC2"
  cpu := [workRam, prg 0x8000 13 (r 0), prg 0xa000 13 (lastPrg 13 2),
          prg 0xc000 13 (lastPrg 13 1), prg 0xe000 13 (lastPrg 13)]
  ppu := [chr 0x0000 12 (.pick (r 5) (r 2) (r 1)), chr 0x1000 12 (.pick (r 6) (r 4) (r 3))]
  names := switchedNames (r 7)
  power := [set 7 (.pin .vertical)]
  write := cases (addr >>> 12) [
    (0xa, [set 0 (data &&& 0xf)]), (0xb, [set 1 (data &&& 0x1f)]),
    (0xc, [set 2 (data &&& 0x1f)]), (0xd, [set 3 (data &&& 0x1f)]),
    (0xe, [set 4 (data &&& 0x1f)]), (0xf, [set 7 (data.bit 0).not])]
  fetched := cases addr [(0x0fd8, [set 5 0]), (0x0fe8, [set 5 1])]
    (cases (addr &&& 0x3ff8) [(0x1fd8, [set 6 0]), (0x1fe8, [set 6 1])])

/-! MMC3 registers, shared with the boards that extend it. Registers 0 to 7
hold the banks, 8 the bank select, 9 the mirroring and 10 the RAM control. -/
namespace MMC3

def power : List Action :=
  [set 1 2, set 2 4, set 3 5, set 4 6, set 5 7, set 7 1,
   set 9 (.pin .vertical), set 10 0x80]

/-- For a clone that clears its registers on a reset. Nintendo's chip has no such input. -/
def restart : List Action := clear [0, 6, 8] ++ power ++ [.send .a12Counter 2 0]

/-- The program bank in one of the four 8 KiB windows. -/
def prgBank : Nat → Expr := swapSlots ((r 8).bit 6) (r 6) (r 7) (lastPrg 13 1) (lastPrg 13)
/-- The same number on the chip's program lines. The fixed banks set all of them, whatever the
size of the ROM, so that an outer bank can replace the high ones. -/
def prgLines : Nat → Expr := swapSlots ((r 8).bit 6) (r 6) (r 7) 0xfe 0xff

/-- The same lines if the chip sees a low CPU A14 and the real one goes straight to the ROM.
Registers 6 and 7 then fill both halves. -/
def prgDirect (slot : Nat) : Expr := (prgLines (slot % 2)).withBits 1 1 (slot / 2 : Nat)

/-- The pattern bank in one of the eight 1 KiB windows. -/
def chrBank (slot : Nat) : Expr :=
  let half := fun n ↦ if n < 4 then ((r (n / 2) &&& 0xfe) ||| ((n % 2 : Nat) : Expr)) else r (n - 2)
  .pick ((r 8).bit 7) (half (slot ^^^ 4)) (half slot)

def prgWindows (wrap : Expr → Expr := id) : List Window := prgSlots fun i ↦ wrap (prgBank i)

def chrWindows (wrap : Expr → Expr := id) : List Window := chrSlots fun i ↦ wrap (chrBank i)

/-- Work RAM that $A001 can disable or protect. -/
def workWindow (bank : Expr := 0) : Window :=
  ⟨0x6000, 13, .pick ((r 10).bit 7) (.bank .work bank ((r 10).bit 6).not) .nothing⟩

/-- An access to $6000 to $7FFF while $A001 enables the RAM. Many boards connect a register there
instead of a chip. -/
def ramOn : Expr := inWork.both ((r 10).bit 7)
/-- The same for a write that $A001 does not block. -/
def ramWrite : Expr := inWork.both ((r 10 &&& 0xc0).is 0x80)

def selectBank : List Action := [set 8 data]
def setBank : List Action := [.setAt 0 (r 8 &&& 7) 8 data]
def setNames : List Action := [set 9 (data.bit 0).not]
def setRam : List Action := [set 10 data]
/-- $C000, $C001, $E000 and $E001. -/
def counter (port : Nat) : List Action := [.send .a12Counter port data]

def write : List Action :=
  onRom (cases (addr &&& 0xe001) [
    (0x8000, selectBank), (0x8001, setBank), (0xa000, setNames), (0xa001, setRam),
    (0xc000, counter 0), (0xc001, counter 1), (0xe000, counter 2), (0xe001, counter 3)])

/-- The chip's register behind an address, from $8000 as 0 to $E001 as 7. -/
def port : Expr := addr.wires [14, 13, 0]
/-- Write one of these registers. Some boards scramble its number or the value. -/
def send (port value : Expr) : List Action :=
  [when (port.bit 2) [.send .a12Counter (port &&& 3) value]
    (cases port [(0, [set 8 value]), (1, [.setAt 0 (r 8 &&& 7) 8 value]),
      (2, [set 9 (value.bit 0).not]), (3, [set 10 value])])]

end MMC3

/-- `chip` numbers the counter's revision, as in `A12Counter.send`. -/
def mmc3 (chip : Nat := 0) (wired : Bool := false) : Board where
  name := "TxROM (MMC3)"
  source := "https://www.nesdev.org/wiki/MMC3"
  cpu := MMC3.workWindow :: MMC3.prgWindows
  ppu := MMC3.chrWindows
  names := if wired then wiredNames else switchedNames (r 9)
  power := MMC3.power ++ [.send .a12Counter 4 chip]
  write := MMC3.write
  parts := [.a12Counter]
  alwaysWork := true

/-- Old images give the MMC6 the number of the MMC3. Its games set bit 5 of the
bank select, which an MMC3 ignores, and mean something else by $A001. The RAM then
stays on, as the page advises for images that do not name the chip. -/
def mmc3OrMmc6 : Board :=
  let ram := .pick ((r 8).bit 5) (.bank .work 0) MMC3.workWindow.source
  { mmc3 with cpu := ⟨0x6000, 13, ram⟩ :: MMC3.prgWindows }

/-- A board from 256 up around a copy of the chip. `bank` and `tile` say what the ROMs see in each
window. `extra` runs before the chip's own writes, and reset clears the registers in `outer`. -/
def MMC3.clone (mapper : Nat) (name : String) (bank tile : Nat → Expr) (extra : List Action)
    (outer : List Nat := [11]) : Board :=
  { mmc3 with
    name, source := wiki mapper
    cpu := MMC3.workWindow :: prgSlots bank
    ppu := chrSlots tile
    reset := clear outer
    write := extra ++ MMC3.write }

def Nintendo.boards : List Entry := [
  { mapper := 0, board := nrom },
  { mapper := 3, submappers := [0, 2], board := cnrom true },
  { mapper := 3, submappers := [1], board := cnrom false },
  -- The speech chip of Family Trainer: Aerobics Studio stays silent. Only writes reach it.
  { mapper := 3, submappers := [3], board := { cnrom true with extraRom := true } },
  { mapper := 4, submappers := [0], board := mmc3OrMmc6 },
  { mapper := 4, submappers := [2], board := mmc3 (wired := true) },
  { mapper := 4, submappers := [4], board := mmc3 (chip := 2) },
  { mapper := 9, board := mmc2 }]

end Lemurs.NES.Boards
