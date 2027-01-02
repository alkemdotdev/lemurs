import Lemurs.NES.Boards.Nintendo

/-! # Tengen, AVE, Sachen and TXC boards

None of these boards had work RAM. Those that leave $6000 alone still map it,
so an image gets the RAM that its header asks for. -/
namespace Lemurs.NES.Boards
open Syntax

/-! ## Tengen RAMBO-1

Registers 0 to 15 hold the banks, 16 the bank select and 17 the mirroring. The
interrupt unit has the reload value in 18, the counter in 19, a reload request
in 20, the cycle mode in 21, the enable in 22 and the pin in 23. Register 24
holds PPU A12, 25 counts falls of the CPU clock M2 while A12 is low, 26 divides
the CPU clock, and 27 delays the pin by one cycle. -/
namespace Rambo1

/-- The pattern bank in one of the eight 1 KiB windows. Bit 5 of the select
splits both 2 KiB banks, and bit 7 swaps the pattern tables. -/
def chrBank (slot : Nat) : Expr :=
  let split := (r 16).bit 5
  let half := fun
    | 0 => .pick split (r 0) (r 0 &&& 0xfe)
    | 1 => .pick split (r 8) (r 0 ||| 1)
    | 2 => .pick split (r 1) (r 1 &&& 0xfe)
    | 3 => .pick split (r 9) (r 1 ||| 1)
    | n => r (n - 2)
  .pick ((r 16).bit 7) (half (slot ^^^ 4)) (half slot)

/-- Clock the counter. Reaching zero moves the pin one CPU cycle later. -/
def clock : List Action := [
  set 19 (.pick (.either (r 20) (r 19).not) (r 18) (r 19 - 1)), set 20 0,
  set 27 (r 19).not]

/-- One fall of M2. A rise of A12 counts after 16 falls with the line low. In
cycle mode every fourth fall counts instead. -/
def tick : List Action := [
  when (r 27) [set 27 0, when (r 22) [set 23 1]],
  when (r 24)
    [when (.both ((r 25).is 16) (r 21).not) clock, set 25 0]
    [when ((r 25).lessThan 16) [set 25 (r 25 + 1)]],
  when (r 21) [set 26 (r 26 - 1), when (r 26).not (set 26 4 :: clock)]]

/-- The wiki leaves two details to measurements on a chip, which it links:
https://forums.nesdev.org/viewtopic.php?t=26921. After a write to $C001 the
first rise of A12 does not count if the line was low for 16 falls, and the first
clock in cycle mode comes 5 CPU cycles later. That includes the power-on state. -/
def write : List Action :=
  onRom (cases (addr &&& 0xe001) [
    (0x8000, [set 16 data]), (0x8001, [.setAt 0 (r 16) 16 data]), (0xa000, [set 17 (data.bit 0)]),
    (0xc000, [set 18 data]),
    -- The tick at the end of this cycle already counts down.
    (0xc001, [set 20 1, set 21 (data.bit 0), set 26 6, when ((r 25).is 16) [set 25 17]]),
    (0xe000, [set 22 0, set 23 0]), (0xe001, [set 22 1])])

end Rambo1

/-- An MMC3 relative with a third program bank, 1 KiB pattern banks everywhere
and a second interrupt mode that counts CPU cycles. On the 800037 board, bit 7
of the pattern banks at $0000 picks the name tables. -/
def rambo1 (bankedNames : Bool := false) : Board where
  name := if bankedNames then "800037 (RAMBO-1)" else "800032 (RAMBO-1)"
  source := "https://www.nesdev.org/wiki/RAMBO-1"
  cpu :=
    let swapped := (r 16).bit 6
    let bank := fun i ↦ r i &&& 0x1f
    [workRam, prg 0x8000 13 (.pick swapped (bank 15) (bank 6)), prg 0xa000 13 (bank 7),
     prg 0xc000 13 (.pick swapped (bank 6) (bank 15)), prg 0xe000 13 (lastPrg 13)]
  ppu := (List.range 8).map fun i ↦ chr (0x400 * i) 10 (Rambo1.chrBank i)
  names := if bankedNames then (List.range 4).map fun i ↦ page ((Rambo1.chrBank i).bit 7)
    else pickNames (r 17) stacked sideBySide
  power := [set 6 0x1f, set 7 0x1f, set 15 0x1f, set 18 0xff, set 23 1]
  write := Rambo1.write
  presented := [set 24 (addr.bit 12)]
  tick := Rambo1.tick
  irq := r 23

/-! ## One latch -/

/-- $4100 to $5FFF wherever address bit 8 is set. -/
def atExpansion : Expr := (addr &&& 0xe100).is 0x4100

/-- One write selects 32 KiB of program and 8 KiB of patterns. -/
def latch32 (name page : String) (prgBank chrBank : Expr) (port : Expr := atExpansion)
    (names : List Source := wiredNames) (conflicts : Bool := false) : Board where
  name
  source := "https://www.nesdev.org/wiki/" ++ page
  cpu := [workRam, prg 0x8000 15 prgBank]
  ppu := [chr 0 13 chrBank]
  names
  write := [when port [set 0 data]]
  conflicts

/-- The latch sits at $4100, and Sachen's 3015 works the same way. -/
def nina03 : Board := latch32 "NINA-03/06" "NINA-003-006" ((r 0).bit 3) ((r 0).bits 0 3)

/-- The NINA-06 multicart has four more bits, one of them for the mirroring. -/
def hesNtd8 : Board := latch32 "HES NTD-8" "INES_Mapper_113" ((r 0).bits 3 3)
  ((r 0).bits 0 3 ||| ((r 0).bit 6 <<< 3)) (names := pickNames ((r 0).bit 7) sideBySide stacked)

def sa72008 : Board := latch32 "SA-72008" "INES_Mapper_133" ((r 0).bit 2) ((r 0).bits 0 2)
def sa72007 : Board := latch32 "SA-72007" "INES_Mapper_145" 0 ((r 0).bit 7)

/-- The NINA-06 latch in the ROM's address range. -/
def sa008a : Board := latch32 "SA-008-A, Tengen 800008" "INES_Mapper_148" ((r 0).bit 3)
  ((r 0).bits 0 3) (port := addr.atLeast 0x8000) (conflicts := true)
def sa0036 : Board := latch32 "SA-0036" "INES_Mapper_149" 0 ((r 0).bit 7)
  (port := addr.atLeast 0x8000) (conflicts := true)

/-- NROM that answers reads with the inverted address. -/
def sachenNrom : Board := { nrom with
  name := "Sachen NROM with protection"
  source := "https://www.nesdev.org/wiki/INES_Mapper_143"
  read := [⟨atExpansion, (.openBus &&& 0xc0) ||| ((addr ^^^ 0x3f) &&& 0x3f), []⟩] }

/-! ## TXC 05-00002-010 and JV001

Both chips copy an input into an accumulator, inverted on request, or increment
it. A write to the ROM moves the accumulator to the bank pins. Register 0 holds
the input, 1 the accumulator, 2 the output, 3 the inverter and 4 the mode. -/
/-- How a chip differs: the bits that it adds and inverts, and what it reads back. -/
structure Accumulator where
  adder : Nat
  value : Expr

namespace Accumulator

/-- The fourth bit skips the accumulator and reads back at once. -/
def txc : Accumulator := ⟨3, (r 1 &&& 7) ||| ((r 0 ^^^ (r 3 <<< 3)) &&& 8)⟩
/-- Two bits above the adder are inverted on the way out. -/
def jv001 : Accumulator := ⟨4, r 1 ^^^ .pick (r 3) 0x30 0⟩

/-- The board connects the chip's inputs to `input` and its two switches to
data bit `flag`. -/
def write (chip : Accumulator) (input : Expr) (flag : Nat) : List Action := [
  when atExpansion (cases (addr &&& 3) [
    (0, [when (r 4) [set 1 ((r 1).withBits 0 chip.adder (r 1 + 1))]
      [set 1 (r 0 ^^^ .pick (r 3) (1 <<< chip.adder - 1 : Nat) 0)]]),
    (1, [set 3 (data.bit flag)]), (2, [set 0 input]), (3, [set 4 (data.bit flag)])]),
  when (addr.atLeast 0x8000) [set 2 (r 1)]]

/-- The chip drives the data lines in `mask` and leaves the others open. -/
def read (mask : Nat) (value : Expr) : List Reply :=
  [⟨atExpansion, (.openBus &&& (0xff - mask : Nat)) ||| (value &&& (mask : Expr)), []⟩]

end Accumulator

/-- A board around one of the chips. `number` names its page. -/
def accumulatorBoard (name : String) (number : Nat) (chip : Accumulator) (prgBank chrBank : Expr)
    (mask : Nat) (input : Expr := data &&& (mask : Expr)) (value : Expr := chip.value)
    (flag : Nat := 0) : Board where
  name
  source := s!"https://www.nesdev.org/wiki/INES_Mapper_{number}"
  cpu := [workRam, prg 0x8000 15 prgBank]
  ppu := [chr 0 13 chrBank]
  names := wiredNames
  write := Accumulator.write chip input flag
  read := Accumulator.read mask value

/-- The chip selects the program. A separate latch at $4200 selects patterns. -/
def txc22000 : Board :=
  let b := accumulatorBoard "TXC 01-22000-400" 36 .txc (r 2 &&& 3) (r 5) 0x30
    (input := data.bits 4 2) (value := Accumulator.txc.value <<< 4) (flag := 4)
  { b with write := b.write ++ [when ((addr &&& 0xe200).is 0x4200) [set 5 (data &&& 0xf)]] }

def txc22211 : Board :=
  accumulatorBoard "TXC 01-22211-100" 132 .txc ((r 2).bit 2) (r 2 &&& 3) 0xf

def sachen3011 : Board :=
  accumulatorBoard "Sachen 3011" 136 .jv001 ((r 2).bit 4) (r 2 &&& 7) 0x3f

/-- The 72-pin release has a plain latch, but its program works with the chip. -/
def sachen3018 : Board :=
  accumulatorBoard "Sachen 3012/3018" 147 .jv001 ((r 2).wires [5, 0]) ((r 2).bits 1 4) 0xfc
    (input := data.bits 2 6) (value := Accumulator.jv001.value <<< 2) (flag := 2)

/-- The chip sits upside down, which reverses its data lines. The inverter also
sets the mirroring on the next write to the ROM. -/
def superMegaP4070 : Board :=
  let reversed := fun (e : Expr) ↦ e.wires [0, 1, 2, 3, 4, 5]
  let b := accumulatorBoard "Super Mega P-4070" 172 .jv001 0 (r 2 &&& 3) 0x3f
    (input := reversed data) (value := reversed Accumulator.jv001.value) (flag := 5)
  { b with
    names := pickNames (r 5) sideBySide stacked
    write := b.write ++ onRom [set 5 (r 3)] }

/-- The inverter drives CHR A14. On an 8 KiB chip that pin enables the output. -/
def ideaTek : Board :=
  let b := accumulatorBoard "Idea-Tek ET-xx" 173 .txc 0 0 0xf
  let bank := (r 2).bit 0 ||| ((r 3).not <<< 1) ||| ((r 2).bit 1 <<< 2)
  { b with ppu := [⟨0, 13, .pick (.both (r 3) ((Expr.banks .chr 13).is 1)) .nothing
    (.bank .chr bank)⟩] }

/-! ## Sachen's register files

A write to $4100 selects one of eight 3-bit registers, and $4101 sets it. Our
registers 0 to 7 hold them and 8 the selection. -/

/-- Address bits 1 to 7 and 9 to 13 do not reach the chip. -/
def sachenPort (n : Nat) : Expr := (addr &&& 0xc101).is ((0x4100 + n : Nat) : Expr)

def sachenWrite (value : Expr := data &&& 7) : List Action :=
  [when (sachenPort 0) [set 8 value], when (sachenPort 1) [.setAt 0 (r 8) 8 value]]

/-- Only the lower right table has its own page. -/
def lowerRight : List Source := [page 0, page 0, page 0, page 1]

/-- Four pattern banks share their upper bits. Variants A and C let `shift` PPU
address lines through below them. Pattern RAM has no banks, as on the board of
Q Boy. -/
def sachen8259 (variant : String) (shift : Nat) : Board where
  name := "Sachen 8259" ++ variant
  source := "https://www.nesdev.org/wiki/Sachen_8259"
  cpu := [prg 0x8000 15 (r 5)]
  ppu := (List.range 4).map fun i ↦
    let bank := (r 4 <<< 3) ||| .pick ((r 7).bit 0) (r 0) (r i)
    let bank := if shift == 0 then bank else (bank <<< shift) ||| ((i % (1 <<< shift) : Nat) : Expr)
    chr (0x800 * i) 11 (.pick (.pin .chrRom) bank (i : Expr))
  names := pickNames ((r 7).bit 0) sideBySide
    (fourWays ((r 7).bits 1 2) sideBySide stacked [page 0, page 1, page 1, page 1] (single 0))
  write := sachenWrite

/-- Banks of 1 KiB in the lower pattern table. Registers 4 and 6 hold the upper
bits of three of them. -/
def sachen8259D : Board := { sachen8259 "D" 0 with
  source := "https://www.nesdev.org/wiki/INES_Mapper_137"
  ppu :=
    let high : Nat → Expr
      | 0 => 0
      | 3 => ((r 4).bit 2 <<< 4) ||| ((r 6).bit 0 <<< 3)
      | i => (r 4).bit (i - 1) <<< 4
    chr 0x1000 12 (.banks .chr 12 - 1) :: (List.range 4).map fun i ↦
      chr (0x400 * i) 10 (high i ||| .pick ((r 7).bit 0) (r 0) (r i))
  names := pickNames ((r 7).bit 0) stacked
    (fourWays ((r 7).bits 1 2) stacked sideBySide [page 0, page 1, page 1, page 1] (single 0)) }

/-- The registers of this chip can be read. A solder pad (switch 0) ties its D2
high, and then D2 stays open on a read. -/
def sachen374 (name page_ : String) (chrBank : Expr) : Board where
  name
  source := "https://www.nesdev.org/wiki/" ++ page_
  cpu := [prg 0x8000 15 (r 5 &&& 3)]
  ppu := [chr 0 13 chrBank]
  names := fourWays ((r 7).bits 1 2) lowerRight stacked sideBySide (single 1)
  write := sachenWrite ((data &&& 7) ||| (pad <<< 2))
  read := [⟨sachenPort 1, .pick pad ((.openBus &&& 0xfc) ||| (.regAt 0 (r 8) 8 &&& 3))
    ((.openBus &&& 0xf8) ||| .regAt 0 (r 8) 8), []⟩]
where pad : Expr := (Expr.pin .switches).bit 0

/-- Register 2 selects CHR A16 for the misordered image of Honey Peach. The
board's own 64 KiB chips ignore it. -/
def sachen015 : Board := sachen374 "Sachen SA-015 (74LS374N)" "INES_Mapper_150"
  ((r 6 &&& 3) ||| ((r 4).bit 0 <<< 2) ||| ((r 2).bit 0 <<< 3))

/-- The same chip with its pattern lines in another order, for Honey Peach. -/
def sachen020A : Board := sachen374 "Sachen SA-020A (74LS374N)" "INES_Mapper_243"
  ((r 2).bit 0 ||| ((r 4).bit 0 <<< 1) ||| ((r 6 &&& 3) <<< 2))

def TengenSachen.boards : List Entry := [
  { mapper := 36, board := txc22000 },
  { mapper := 64, board := rambo1 },
  { mapper := 79, board := nina03 },
  -- 109 was a second number for 137, and 110 one for 243.
  { mapper := 109, board := sachen8259D },
  { mapper := 110, board := sachen020A },
  { mapper := 113, board := hesNtd8 },
  { mapper := 132, board := txc22211 },
  { mapper := 133, board := sa72008 },
  -- Kevtris numbered variant A 135 and kept 141 for Q Boy.
  { mapper := 135, board := sachen8259 "A" 1 },
  { mapper := 136, board := sachen3011 },
  { mapper := 137, board := sachen8259D },
  { mapper := 138, board := sachen8259 "B" 0 },
  { mapper := 139, board := sachen8259 "C" 2 },
  { mapper := 141, board := sachen8259 "A" 1 },
  { mapper := 143, board := sachenNrom },
  { mapper := 145, board := sa72007 },
  { mapper := 146, board := nina03 },
  { mapper := 147, board := sachen3018 },
  { mapper := 148, board := sa008a },
  { mapper := 149, board := sa0036 },
  { mapper := 150, board := sachen015 },
  { mapper := 158, board := rambo1 (bankedNames := true) },
  { mapper := 172, board := superMegaP4070 },
  { mapper := 173, board := ideaTek },
  { mapper := 243, board := sachen020A }]

end Lemurs.NES.Boards
