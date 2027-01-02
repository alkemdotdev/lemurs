import Lemurs.NES.Boards.Nintendo

/-!
# Nintendo boards from single logic chips, and the MMC1

One or two latches drive most of these boards. A ROM that stays on the bus during
a write also drives it, so many of them have bus conflicts.
-/
namespace Lemurs.NES.Boards
open Syntax

/-! ## One latch for program banks of 16 KiB -/

/-- A latch selects the bank at $8000. The last bank stays at $C000. -/
def uxrom (conflicts : Bool) (bank : Expr := data) : Board where
  name := "UxROM"
  source := "https://www.nesdev.org/wiki/UxROM"
  cpu := [workRam, prg 0x8000 14 (r 0), prg 0xc000 14 (lastPrg 14)]
  names := wiredNames
  write := onRom [set 0 bank]
  conflicts

/-- UxROM with the bank number in bits 2 to 4. -/
def un1rom : Board :=
  { uxrom true (data.bits 2 3) with
    name := "HVC-UN1ROM", source := "https://www.nesdev.org/wiki/INES_Mapper_094" }

/-- UxROM with AND gates instead of OR gates. The first bank stays at $8000 and
the latch selects the one at $C000. -/
def unromAnd : Board :=
  { uxrom true with
    name := "UNROM with 74HC08", source := "https://www.nesdev.org/wiki/INES_Mapper_180"
    cpu := [workRam, prg 0x8000 14 0, prg 0xc000 14 (r 0)] }

/-- A Codemasters latch from $C000 up. The BF9097 of Fire Hawk also picks one
name table from $8000 to $9FFF. Old images do not tell the chips apart. Other
games write to $8000 but only Fire Hawk writes to $9000, which then takes the
name tables from the solder pad. -/
def camerica (bf9097 : Bool) : Board where
  name := if bf9097 then "Camerica BF9097" else "Camerica BF9093"
  source := "https://www.nesdev.org/wiki/INES_Mapper_071"
  cpu := [workRam, prg 0x8000 14 (r 0), prg 0xc000 14 (lastPrg 14)]
  names := pickNames ((r 1).bit 1) (single ((r 1).bit 0)) wiredNames
  power := [set 1 (if bf9097 then 2 else 0)]
  write := [when (addr.atLeast 0xc000) [set 0 data]
    [when (.addrIn (if bf9097 then 0x8000 else 0x9000) 0x9fff) [set 1 (data.bit 4 ||| 2)]]]

/-- Four games of 64 KiB. Writes below $C000 select the game and the others its
bank at $8000. The Aladdin cartridge swaps both bits of the game's number. -/
def quattro (aladdin : Bool) : Board where
  name := if aladdin then "Aladdin Deck Enhancer" else "Camerica BF9096"
  source := "https://www.nesdev.org/wiki/INES_Mapper_232"
  cpu := [workRam, prg 0x8000 14 ((r 1 <<< 2) ||| r 0), prg 0xc000 14 ((r 1 <<< 2) ||| 3)]
  names := wiredNames
  write := [when (addr.atLeast 0xc000) [set 0 (data &&& 3)]
    (onRom [set 1 (data.wires (if aladdin then [3, 4] else [4, 3]))])]

/-! ## One latch for program banks of 32 KiB -/

/-- A latch selects 32 KiB of program and one of two name tables. An eight-bit
latch also reaches 512 KiB. -/
def axrom (conflicts : Bool) : Board where
  name := "AxROM"
  source := "https://www.nesdev.org/wiki/AxROM"
  cpu := [workRam, prg 0x8000 15 (r 0 &&& 0xf)]
  names := single ((r 0).bit 4)
  write := onRom [set 0 data]
  conflicts

/-- One latch selects 32 KiB of program and 8 KiB of patterns. -/
def gxrom (conflicts : Bool := true) (prgBank : Expr := data >>> 4) (chrBank : Expr := data &&& 0xf) :
    Board where
  name := "GxROM"
  source := "https://www.nesdev.org/wiki/GxROM"
  cpu := [workRam, prg 0x8000 15 (r 0)]
  ppu := [chr 0 13 (r 1)]
  names := wiredNames
  write := onRom [set 0 prgBank, set 1 chrBank]
  conflicts

/-- GxROM with the fields swapped. Bits 2 and 3 only charge the pump that stuns
the lockout chip. -/
def colorDreams (conflicts : Bool) : Board :=
  { gxrom conflicts (data &&& 3) (data >>> 4) with
    name := "Color Dreams", source := "https://www.nesdev.org/wiki/Color_Dreams" }

/-- A Color Dreams board with a resistor in data line 0. Bit 0 of the ROM then
always wins. -/
def deathRace : Board :=
  let rom := Expr.peek .prg ((r 0 <<< 15) ||| (addr &&& 0x7fff))
  let seen := rom &&& (data ||| 1)
  { gxrom false (seen &&& 3) (seen >>> 4) with
    name := "Color Dreams 50282", source := "https://www.nesdev.org/wiki/INES_Mapper_144" }

/-- GxROM with its latch from $6000 to $7FFF, where no RAM fits. -/
def jalecoJF11 : Board :=
  { gxrom with
    name := "Jaleco JF-11, JF-14", source := "https://www.nesdev.org/wiki/INES_Mapper_140"
    cpu := [prg 0x8000 15 (r 0)], conflicts := false, legacyWork := 0
    write := [when (.addrIn 0x6000 0x7fff) [set 0 (data.bits 4 2), set 1 (data &&& 0xf)]] }

/-- GxROM with its latch from $7000 to $7FFF. The page suspects that writes to
$F000 and above reach it too. The only game never does that. -/
def pci556 : Board :=
  { jalecoJF11 with
    name := "Bit Corp. PCI556", source := "https://www.nesdev.org/wiki/INES_Mapper_038"
    write := [when (.addrIn 0x7000 0x7fff) [set 0 (data &&& 3), set 1 (data.bits 2 2)]] }

/-- A latch selects 32 KiB of program. -/
def bnrom : Board :=
  { gxrom (prgBank := data) (chrBank := 0) with
    name := "BNROM", source := "https://www.nesdev.org/wiki/INES_Mapper_034" }

/-- Three latches in the last bytes of the work RAM, which also stores the
values. They select 32 KiB of program and two banks of 4 KiB of patterns. -/
def nina001 : Board where
  name := "NINA-001"
  source := "https://www.nesdev.org/wiki/INES_Mapper_034"
  cpu := [workRam, prg 0x8000 15 (r 0)]
  ppu := [chr 0x0000 12 (r 1), chr 0x1000 12 (r 2)]
  names := wiredNames
  write := cases addr [(0x7ffd, [set 0 data]), (0x7ffe, [set 1 data]), (0x7fff, [set 2 data])]
  alwaysWork := true

/-- Old images call both boards mapper 34, and mapper hacks use the program latch
of BNROM with the pattern latches of NINA-001. The latter need more than 8 KiB of
pattern ROM. The hacks do not work with bus conflicts. -/
def bnromOrNina : Board :=
  let nina := (Expr.pin .chrRom).both ((1 : Expr).lessThan (.banks .chr 13))
  { nina001 with
    name := "BNROM or NINA-001"
    ppu := [chr 0x0000 12 (r 1), chr 0x1000 12 (.pick nina (r 2) 1)]
    write := [when nina nina001.write] ++ onRom [set 0 data]
    alwaysWork := false }

/-! ## One latch for patterns -/

/-- The first 4 KiB of the pattern RAM stay at $0000. A latch selects the bank
at $1000. -/
def cprom : Board where
  name := "CPROM"
  source := "https://www.nesdev.org/wiki/CPROM"
  cpu := fixedProgram
  ppu := [chr 0x0000 12 0, chr 0x1000 12 (r 0 &&& 3)]
  names := wiredNames
  write := onRom [set 0 data]
  conflicts := true
  legacyChrRam := 0x4000

/-- CNROM with a pattern ROM that answers to one of four latch values. Without
`key` nobody knows the value, and the ROM skips the first two reads after a
reset. That satisfies every known check. The bus keeps the low address byte,
and the pull-up that Mighty Bomb Jack needs sets bit 0. -/
def cnromLocked (key : Option Nat) : Board :=
  let closed := match key with
    | some key => (r 0 &&& 3).isNot key
    | none => (r 1).lessThan 2
  let pattern := addr.lessThan 0x2000
  { cnrom true with
    name := "CNROM with a keyed pattern ROM", ppu := [chr 0 13 0]
    supply := [{ condition := closed.both pattern, value := addr ||| 1 }]
    fetched := if key.isSome then [] else [when (closed.both pattern) [set 1 (r 1 + 1)]]
    reset := [set 1 0] }

/-! ## MMC4 -/

/-- The MMC2 with program banks of 16 KiB. Both of its pattern latches watch all
eight rows of a tile. -/
def mmc4 : Board :=
  { mmc2 with
    name := "FxROM (MMC4)", source := "https://www.nesdev.org/wiki/MMC4"
    cpu := [workRam, prg 0x8000 14 (r 0), prg 0xc000 14 (lastPrg 14)]
    fetched := cases (addr &&& 0x3ff8) [(0x0fd8, [set 5 0]), (0x0fe8, [set 5 1]),
      (0x1fd8, [set 6 0]), (0x1fe8, [set 6 1])]
    alwaysWork := true }

/-! ## MMC1

Register 0 collects the bits from the serial port below a 1 that marks the end.
Registers 1 to 4 hold the control, both pattern banks and the program bank.
Register 5 holds the CPU cycle of the last write. A board with several chips moves
all six up to `first`. -/
namespace MMC1

def power (first : Nat := 0) : List Action := [set first 0x10, set (first + 1) 0xc]
/-- What a write with bit 7 does: empty the port and fix the last bank. -/
def restart (first : Nat := 0) : List Action :=
  [set first 0x10, set (first + 1) (r (first + 1) ||| 0xc)]

/-- Bit 7 clears the port and fixes the last bank, on any cycle. The chip ignores
a data bit if the CPU also wrote on the cycle before, as INC does. The fifth bit
completes the register that the address selects. -/
def port (first : Nat := 0) : List Action :=
  let shifted := (r first >>> 1) ||| (data.bit 0 <<< 4)
  onRom [
    when (data.bit 7) (restart first)
      [when (Expr.cycle.isNot (r (first + 5) + 1))
        [when ((r first).bit 0) [.setAt (first + 1) (addr >>> 13) 4 shifted, set first 0x10]
          [set first shifted]]],
    set (first + 5) .cycle]

/-- What the chip puts on its program lines at $8000 or $C000. `lower` and `upper`
are the fixed banks. -/
def prgBank (high : Bool) (lower upper : Expr) (first : Nat := 0)
    (bank : Expr := r (first + 4) &&& 0xf) : Expr :=
  let control := r (first + 1)
  .pick (control.bit 3)
    (if high then .pick (control.bit 2) upper bank else .pick (control.bit 2) bank lower)
    (if high then bank ||| 1 else bank &&& 0xe)

/-- The 4 KiB pattern bank at $0000 or $1000. Without the split mode they are one bank. -/
def chrBank (high : Bool) (first : Nat := 0) : Expr :=
  let bank := r (first + 2)
  .pick ((r (first + 1)).bit 4) (if high then r (first + 3) else bank)
    (if high then bank ||| 1 else bank &&& 0x1e)
def chrWindows : List Window := [chr 0x0000 12 (chrBank false), chr 0x1000 12 (chrBank true)]

def names (first : Nat := 0) : List Source :=
  let control := r (first + 1)
  pickNames (control.bit 1) (pickNames (control.bit 0) stacked sideBySide) (single (control.bit 0))

def smallPrg : Expr := (Expr.banks .prg 14).lessThan 17
def smallChr : Expr := (Expr.banks .chr 13).is 1

/-- A board with 512 KiB of program has its highest address line on bit 4 of the
pattern bank. -/
def outer : Expr := .pick smallPrg 0 (r 2 &&& 0x10)

/-- Two RAM chips use bit 3 of the pattern bank. Four use bits 2 and 3. SZROM has
more patterns but at most 64 KiB, and spends bit 4 on its two RAM chips. -/
def workBank : Expr :=
  .pick smallChr (.pick ((Expr.banks .work 13).is 2) ((r 2).bit 3) ((r 2).bits 2 2))
    (.pick ((Expr.banks .chr 13).lessThan 9) ((r 2).bit 4) 0)

/-- Bit 4 of the pattern bank also disables the RAM of SNROM, which has 8 KiB of
RAM and patterns. -/
def snromOff : Expr :=
  (smallPrg.both (smallChr.both ((Expr.banks .work 13).is 1))).both ((r 2).bit 4)

end MMC1

/-- A serial port fills the five-bit registers of the MMC1. Boards with 8 KiB of
patterns spend the spare pattern lines on RAM and ROM banks, which the chip sizes
tell. In the split mode those lines follow the pattern table that the PPU reads,
so software keeps both banks equal there, and the first one decides here.

Revision A (`a17`) never disables the RAM. Its bit 4 lets bit 3 choose the half of
256 KiB for the fixed bank too. `unbanked` boards wire all 32 KiB to the console
and `wired` ones fix the name tables.

Old images do not name a RAM size. 32 KiB serve every board. -/
def mmc1 (a17 unbanked wired : Bool := false) : Board where
  name := "SxROM (MMC1)"
  source := "https://www.nesdev.org/wiki/MMC1"
  cpu :=
    let off := if a17 then MMC1.snromOff else ((r 4).bit 4).either MMC1.snromOff
    let ram : Window := ⟨0x6000, 13, .pick off .nothing (.bank .work MMC1.workBank)⟩
    let last := .pick MMC1.smallPrg (lastPrg 14) 0xf
    let direct := fun (other : Expr) (low : Nat) ↦
      if a17 then .pick ((r 4).bit 4) ((r 4 &&& 8) ||| low) other else other
    if unbanked then [ram, prg 0x8000 15 0] else
    [ram, prg 0x8000 14 (MMC1.outer ||| MMC1.prgBank false (direct 0 0) 0),
     prg 0xc000 14 (MMC1.outer ||| MMC1.prgBank true 0 (direct last 7))]
  ppu := MMC1.chrWindows
  names := if wired then wiredNames else MMC1.names
  power := MMC1.power
  write := MMC1.port
  legacyWork := 0x8000

/-- A board from 256 up around a copy of the chip. `bank` and `tile` say what the ROMs see in the
lower and in the upper half of their space, and `work` is what answers at $6000. `extra` runs
before the chip's own writes. -/
def MMC1.clone (mapper : Nat) (name : String) (bank tile : Bool → Expr) (extra : List Action)
    (reset : List Action := [])
    (work : List Window := [⟨0x6000, 13, .pick ((r 4).bit 4) .nothing (.bank .work 0)⟩]) :
    Board where
  name
  source := wiki mapper
  cpu := work ++ [prg 0x8000 14 (bank false), prg 0xc000 14 (bank true)]
  ppu := [chr 0x0000 12 (tile false), chr 0x1000 12 (tile true)]
  names := MMC1.names
  power := MMC1.power
  reset
  write := extra ++ MMC1.port

/-- The board of the Nintendo World Championships. The MMC1's first pattern bank
selects 32 KiB of the first ROM, or the second ROM with the usual program banks.
Its bit 4 stops and clears a timer that interrupts after about five minutes. Four
switches add to that time. Until the bit was 0 and then 1, the first 32 KiB stay.

Register 6 counts those two steps and register 7 the cycles. -/
def nesEvent : Board :=
  let stop := (r 2).bit 4
  let bank := fun (high : Bool) ↦
    -- The first 128 KiB swap as a whole 32 KiB, whatever the MMC1's control says.
    let half : Expr := if high then 1 else 0
    Expr.pick ((r 6).is 2)
      (.pick ((r 2).bit 3) (8 ||| (MMC1.prgBank high 0 7 &&& 7)) ((r 2 &&& 6) ||| half)) half
  let limit := (0x10 ||| (Expr.pin .switches &&& 0xf)) <<< 25
  { mmc1 with
    name := "NES-EVENT", source := "https://www.nesdev.org/wiki/NES-EVENT"
    cpu := [⟨0x6000, 13, .pick ((r 4).bit 4) .nothing (.bank .work 0)⟩,
      prg 0x8000 14 (bank false), prg 0xc000 14 (bank true)]
    ppu := [chr 0 13 0]
    power := MMC1.power ++ [set 2 0x10]
    reset := [set 6 0]
    write := MMC1.port ++
      [when stop [set 7 0, when ((r 6).is 1) [set 6 2]] [when (r 6).not [set 6 1]]]
    tick := [when (stop.not.both ((r 7).lessThan limit)) [set 7 (r 7 + 1)]]
    irq := (r 7).is limit
    legacyWork := 8192 }

/-- Submapper 1 never has bus conflicts and submapper 2 always does. Mapper hacks
need submapper 0 without them, and licensed games avoid them. -/
def Discrete.boards : List Entry := [
  -- Submappers 1, 2, 4 and 3 are deprecated names for SUROM, SOROM, SXROM and the MMC1A.
  -- Submapper 6 is missing. It plugs into the Famicom Network System.
  { mapper := 1, submappers := [0, 1, 2, 4], board := mmc1 },
  { mapper := 1, submappers := [3], board := mmc1 (a17 := true) },
  { mapper := 1, submappers := [5], board := mmc1 (unbanked := true) },
  { mapper := 1, submappers := [7], board := mmc1 (wired := true) },
  { mapper := 2, submappers := [0, 1], board := uxrom false },
  { mapper := 2, submappers := [2], board := uxrom true },
  { mapper := 7, submappers := [0, 1], board := axrom false },
  { mapper := 7, submappers := [2], board := axrom true },
  { mapper := 10, board := mmc4 },
  { mapper := 11, submappers := [0, 1], board := colorDreams false },
  { mapper := 11, submappers := [2], board := colorDreams true },
  { mapper := 13, board := cprom },
  { mapper := 34, board := bnromOrNina },
  { mapper := 34, submappers := [1], board := nina001 },
  { mapper := 34, submappers := [2], board := bnrom },
  { mapper := 38, board := pci556 },
  { mapper := 66, board := gxrom },
  { mapper := 71, board := camerica false },
  { mapper := 71, submappers := [1], board := camerica true },
  { mapper := 94, board := un1rom },
  { mapper := 105, board := nesEvent },
  { mapper := 140, board := jalecoJF11 },
  { mapper := 144, board := deathRace },
  { mapper := 155, board := mmc1 (a17 := true) },
  { mapper := 155, submappers := [5], board := mmc1 (a17 := true) (unbanked := true) },
  { mapper := 155, submappers := [7], board := mmc1 (a17 := true) (wired := true) },
  { mapper := 180, board := unromAnd },
  { mapper := 185, board := cnromLocked none },
  { mapper := 185, submappers := [4], board := cnromLocked (some 0) },
  { mapper := 185, submappers := [5], board := cnromLocked (some 1) },
  { mapper := 185, submappers := [6], board := cnromLocked (some 2) },
  { mapper := 185, submappers := [7], board := cnromLocked (some 3) },
  { mapper := 232, board := quattro false },
  { mapper := 232, submappers := [1], board := quattro true }]

end Lemurs.NES.Boards
