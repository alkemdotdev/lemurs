import Lemurs.NES.Boards.Nintendo
import Lemurs.NES.Boards.Microwire

/-! # J.Y. Company, Waixing, Nanjing, Cony and Subor boards -/
namespace Lemurs.NES.Boards
open Syntax

/-- Set register `i` to 1 if the image has this chip. The chip keeps its bytes. -/
private def detect (m : Memory) (i : Nat) : List Action :=
  [set i (.peek m 0), .poke m 0 (r i ^^^ 1), set i (.peek m 0 ^^^ r i),
   .poke m 0 (.peek m 0 ^^^ 1)]

/-- This PPU address line just rose. -/
private def rises (line : Nat) : Expr := (Expr.before.bit line).not.both (addr.bit line)

/-- The program bank with the low bits from `inner` and the others from `outer`. -/
private def join (outer inner mask : Expr) : Expr :=
  (outer &&& (mask ^^^ 0xffffffff)) ||| (inner &&& mask)

/-! ## J.Y. Company ASIC

Registers 0 to 3 hold the program banks, 4 to 11 the pattern banks, 12 to 15 the
name table banks, 16 to 19 $D000 to $D003, 20 and 21 the pattern latches, 22 to
25 the arithmetic unit and 26 to 32 the interrupt counter. -/
namespace JY

/-- $D003. Each circuit board wires its low bits to the ROMs in another way. -/
def outer : Expr := r 19

private def up : Expr := (r 26).bit 6

/-- One clock of the prescaler. Each time it wraps it clocks the counter. -/
private def clock : List Action :=
  let mask : Expr := .pick ((r 26).bit 2) 7 0xff
  [set 28 ((r 28 + .pick up 1 0xff) &&& 0xff),
   when ((r 28 &&& mask).is (.pick up 0 mask)) [
     set 29 ((r 29 + .pick up 1 0xff) &&& 0xff),
     when ((r 29).is (.pick up 0 0xff)) [set 31 1]]]

/-- Register 32 names the running clock: 1 CPU cycle, 2 A12, 3 PPU read, 4 CPU
write. It is 0 while the counter is disabled or has no direction. -/
private def arm : Action :=
  let counts := (r 27).both ((r 26).bit 6 ^^^ (r 26).bit 7)
  set 32 (.pick counts ((r 26 &&& 3) + 1) 0)

private def disable : List Action := clear [27, 28, 31, 32]
private def enable : List Action := [set 27 1, arm]

/-- Bit 3 of $C001 and $C007 select a mode that nobody has documented. -/
private def counter : List Action := cases (addr &&& 7) [
  (0, [when (data.bit 0) enable disable]), (1, [set 26 data, arm]), (2, disable),
  (3, enable), (4, [set 28 (data ^^^ r 30)]), (5, [set 29 (data ^^^ r 30)]), (6, [set 30 data])]

private def write : List Action :=
  let low := fun base count ↦
    Action.setAt base addr count ((Expr.regAt base addr count &&& 0xff00) ||| data)
  let high := fun base count ↦
    Action.setAt base addr count ((Expr.regAt base addr count &&& 0xff) ||| (data <<< 8))
  when ((r 32).is 4) clock ::
  cases (addr >>> 11) [
    (0x0b, cases (addr &&& 3) [(0, [set 22 data]), (1, [set 23 (r 22 * data)]),
      (2, [set 24 ((r 24 + data) &&& 0xff)]), (3, [set 24 0, set 25 data])]),
    (0x10, [.setAt 0 addr 4 data]),
    (0x12, [low 4 8]), (0x14, [high 4 8]),
    (0x16, [when (addr.bit 2) [high 12 4] [low 12 4]]),
    (0x18, counter), (0x19, counter),
    (0x1a, [.setAt 16 addr 4 data])]

private def read : List Reply :=
  let unit := fun port value ↦ { condition := (addr &&& 0xf803).is port, value : Reply }
  [{ condition := ((addr.is 0x5000).either (addr.is 0x5400)).either (addr.is 0x5c00)
     value := (.openBus &&& 0x3f) ||| (Expr.pin .switches <<< 6) },
   -- The product is ready after 8 CPU cycles. An earlier read already sees it here.
   unit 0x5800 (r 23 &&& 0xff), unit 0x5801 (r 23 >>> 8), unit 0x5802 (r 24), unit 0x5803 (r 25)]

/-- The 8 KiB program bank in one of the four windows, before the outer bank. -/
private def prgBank (slot : Nat) : Expr :=
  let last : Expr := .pick ((r 16).bit 2) (r 3) 0xff
  let bank := if slot == 3 then last else r slot
  let half := if slot < 2 then r 1 else last
  select (r 16 &&& 3) [(last <<< 2) ||| (slot : Expr), (half <<< 1) ||| ((slot % 2 : Nat) : Expr),
    bank, bank.wires [0, 1, 2, 3, 4, 5, 6]]

/-- The program bank at $6000, which always follows $8003. -/
private def lowBank : Expr :=
  select (r 16 &&& 3) [(r 3 <<< 2) ||| 3, (r 3 <<< 1) ||| 1, r 3, (r 3).wires [0, 1, 2, 3, 4, 5, 6]]

/-- The 1 KiB pattern bank in one of the eight windows, before the outer bank. -/
private def chrBank (slot : Nat) : Expr :=
  let half := slot / 4
  let latched := outer.bit 7 |>.both (r (20 + half))
  let low := fun (size : Nat) ↦ ((slot % size : Nat) : Expr)
  select ((r 16).bits 3 2) [(r 4 <<< 3) ||| low 8,
    (Expr.pick latched (r (6 + 4 * half)) (r (4 + 4 * half)) <<< 2) ||| low 4,
    (r (4 + slot / 2 * 2) <<< 1) ||| low 2, r (4 + slot)]

/-- Pattern memory, and its write enable if it is RAM. -/
private def patterns (bank : Expr) : Source := .bank .chr bank ((r 18).bit 6)

/-- The name tables come from the pattern ROM, from a chosen page or from $D001. -/
private def names (outerChr : Expr → Expr) : List Source :=
  (arranged (r 17 &&& 3)).zipIdx.map fun (wired, i) ↦
    let n := r (12 + i)
    let fromRom := ((r 16).bit 6).either (n.bit 7 ^^^ (r 18).bit 7)
    .pick ((r 16).bit 5) (.pick fromRom (patterns (outerChr n)) (page (n &&& 1)))
      (.pick ((r 17).bit 3) (page (n &&& 1)) wired)

end JY

/-- A chip with four bank sizes, pattern latches, name tables in ROM, a multiplier
and an interrupt counter with four clocks. `outerPrg` and `outerChr` turn the
number of an 8 KiB program bank or a 1 KiB pattern bank into the one that the
ROM sees, with the help of `JY.outer`. Without `romNames` a jumper blocks the
name table registers. -/
def jyCompany (name source : String) (outerPrg outerChr : Expr → Expr) (romNames : Bool := true) :
    Board where
  name
  source
  cpu := ⟨0x6000, 13, .pick ((r 16).bit 7) (.bank .prg (outerPrg JY.lowBank)) (.bank .work 0)⟩ ::
    prgSlots (outerPrg <| JY.prgBank ·)
  ppu := (List.range 8).map fun i ↦ ⟨0x400 * i, 10, JY.patterns (outerChr (JY.chrBank i))⟩
  names := if romNames then JY.names outerChr else arranged (r 17 &&& 3)
  write := JY.write
  -- The chip counts every CPU write. Those to the console's own RAM do not reach a board here.
  writesFrom := 0x2000
  read := JY.read
  tick := [when ((r 32).is 1) JY.clock]
  irq := r 31
  presented := [when ((r 32).is 2) [when (rises 12) JY.clock]]
  fetched := [when ((r 32).is 3) JY.clock, when (JY.outer.bit 7) (cases (addr &&& 0x3ff8) [
    (0x0fd8, [set 20 0]), (0x0fe8, [set 20 1]), (0x1fd8, [set 21 0]), (0x1fe8, [set 21 1])])]
  legacyWork := 0

/-- A multicart from 256 up around the chip. Reset has to clear $D000 to $D003 and stop
the counter, or the CPU would fetch its vector from the bank of a game. -/
def jyMulticart (mapper : Nat) (name : String) (outerPrg outerChr : Expr → Expr)
    (romNames : Bool := true) : Board :=
  { jyCompany name (wiki mapper) outerPrg outerChr romNames with
    reset := clear [16, 17, 18, 19, 27, 28, 31, 32] }

/-- Patterns in games of 256 KiB, or of 512 KiB if bit 5 of $D003 is set. `a18` and `a19`
number the bits of $D003 that feed those lines. -/
def jyPatterns (a18 a19 : Nat) (bank : Expr) : Expr :=
  .pick (JY.outer.bit 5) (bank &&& 0x1ff) (within 8 bank (JY.outer.bit a18)) |||
    JY.outer.bit a19 <<< 9

/-- 512 KiB program banks and 256 KiB or 512 KiB pattern banks. -/
def jySingle (romNames : Bool := true) : Board :=
  jyCompany "J.Y. Company ASIC" "https://www.nesdev.org/wiki/J.Y._Company_ASIC"
    (fun n ↦ (n &&& 0x3f) ||| (JY.outer.bits 1 2 <<< 6))
    (fun n ↦ .pick (JY.outer.bit 5) (n &&& 0x1ff) ((n &&& 0xff) ||| (JY.outer.bit 0 <<< 8)) |||
      (JY.outer.bits 3 2 <<< 9)) romNames

/-! ## Waixing 8025, the extended MMC3 of mapper 176

Registers 0 to 10 follow `MMC3`, but 9 holds the written value of $A000. Register
11 is the latch of the discrete modes, 12 to 15 the extra banks $8 to $B, 16 to
23 the outer bank registers, 24 the one at $4800 and 25 notes pattern RAM. -/
namespace Waixing8025

/-- What the page's table of submappers says about one circuit board. -/
structure Wires where
  extended : Bool := false
  /-- The MMC3 drives eight program bits instead of six. -/
  wide : Bool := false
  /-- The latch also selects pattern banks. -/
  latchesChr : Bool := false
  /-- The board of the Waixing games, with more RAM and a RAM register. -/
  ramControl : Bool := false
  /-- Three address lines select an outer bank register, not two. -/
  eight : Bool := false
  /-- $4800 selects the 512 KiB program bank. -/
  register4800 : Bool := false
  /-- Program lines from A21 up. -/
  highPrg : Expr := 0
  /-- Pattern lines from A21 up. -/
  highChr : Expr := 0

variable (w : Wires)

private def inExtended : Expr := if w.extended then (r 19).bit 1 else 0
/-- $A001 works as the RAM configuration register. -/
private def configures : Expr := if w.ramControl then (r 10).bit 5 else 0

private def prgBank (slot : Nat) : Expr :=
  let outer : Expr := if w.register4800 then ((r 17 &&& 0x1f) <<< 1) ||| ((r 24 &&& 0x3f) <<< 6)
    else ((r 17 &&& 0x7f) <<< 1) ||| (w.highPrg <<< 8)
  let low : Expr := ((slot % 2 : Nat) : Expr)
  let mode := r 16 &&& 7
  let third : Expr := .pick (inExtended w) (r 12) 0xfe
  let inner := swapSlots ((r 8).bit 6) (r 6) (r 7) third (.pick (inExtended w) (r 13) 0xff) slot
  let full : Expr := if w.wide then 0xff else 0x3f
  let mask : Expr := .pick (inExtended w) 0xff (select mode [full, 0x1f, 0xf, full])
  let unrom : Expr := if slot < 2 then ((r 11 &&& 7) <<< 1) ||| low else 0xe ||| low
  -- The page has no use for modes 6 and 7. Two games select 7 and need the layout of mode 0.
  .pick ((inExtended w).either ((mode - 3).atLeast 3)) (join outer inner mask)
    (select (mode - 3) [outer ||| low, join outer (slot : Expr) 3, join outer unrom 0xf])

private def chrBank (slot : Nat) : Expr :=
  let extra := fun n ↦ if n < 4 then [r 0, r 14, r 1, r 15][n]! else r (n - 2)
  let inner : Expr := .pick (inExtended w)
    (.pick ((r 8).bit 7) (extra (slot ^^^ 4)) (extra slot)) (MMC3.chrBank slot)
  let small := (r 16).bit 4
  let latched := join (r 18) (r 11) (.pick small 1 3)
  let whole := if w.latchesChr then .pick ((r 16).bit 5) (r 18) latched else r 18
  .pick ((r 16).bit 6) ((whole <<< 3) ||| (slot : Expr))
    (join (r 18 <<< 3) inner (.pick small 0x7f 0xff)) ||| (w.highChr <<< 11)

/-- Boards with both kinds of pattern memory choose one, or show RAM in the
first 8 KiB of the pattern banks. -/
private def patterns (slot : Nat) : Window :=
  let bank := chrBank w slot
  let ram : Expr := if w.ramControl then
      ((configures w).both ((r 10).bit 2)).both (bank.lessThan 8)
    else (r 25).both ((r 16).bit 5)
  ⟨0x400 * slot, 10, .pick ram (.bank .chrRam bank) (.bank .chr bank)⟩

private def work : List Window :=
  if w.ramControl then
    [⟨0x6000, 13, .pick ((r 10).bit 7)
      (.bank .work (.pick (configures w) (r 10 &&& 3) 0) ((configures w).either ((r 10).bit 6).not))
      .nothing⟩,
     ⟨0x5000, 12, .pick ((configures w).both ((r 10).bit 6).not) (.bank .work 5) .nothing⟩]
  else [MMC3.workWindow]

/-- A solder pad chooses the address line that has to be high, from A4 up. -/
private def outerWrite : List Action :=
  let pad := Expr.bin .shr addr (4 + .pin .switches) &&& 1
  let enabled := (configures w).not.either ((r 10).bit 6)
  [when (((addr >>> 12).is 5).both (pad.both enabled))
    [.setAt 16 (addr &&& if w.eight then 7 else 3) 8 data]]

/-- Submapper 2 swaps the values $46 and $47 of $8000. -/
private def selectBank : List Action :=
  if w.ramControl then [set 8 (.pick ((data &&& 0xfe).is 0x46) (data ^^^ 1) data)]
  else MMC3.selectBank

private def setBank : List Action :=
  if w.extended then
    [when ((inExtended w).both ((r 8).bit 3)) [.setAt 12 (r 8) 4 data] MMC3.setBank]
  else MMC3.setBank

end Waixing8025

open Waixing8025 in
/-- An MMC3 with outer banks, discrete logic modes for small games and, on some
boards, four more bank registers. -/
def waixing8025 (w : Wires) : Board where
  name := "8025 enhanced MMC3"
  source := "https://www.nesdev.org/wiki/INES_Mapper_176"
  cpu := work w ++ prgSlots (Waixing8025.prgBank w)
  ppu := (List.range 8).map (patterns w)
  names := pickNames (configures w) (arranged (r 9)) (switchedNames (r 9 |>.bit 0).not)
  power := MMC3.power ++ first ++ if w.ramControl then [] else detect .chrRam 25
  -- The page lists a first value for each register. Inferred: a reset restores it.
  reset := MMC3.restart ++ first ++ clear [11, 16, 17, 18, 19, 20, 21, 22, 23, 24]
  write := outerWrite w ++
    (if w.register4800 then [when ((addr >>> 11).is 9) [set 24 data]] else []) ++
    onRom (set 11 data :: cases (addr &&& 0xe003) [
      (0x8000, Waixing8025.selectBank w), (0x8001, Waixing8025.setBank w), (0xa000, [set 9 data]),
      (0xa001, MMC3.setRam), (0xc000, MMC3.counter 0), (0xc001, MMC3.counter 1),
      (0xe000, MMC3.counter 2), (0xe001, MMC3.counter 3)])
  parts := [.a12Counter]
where
  first : List Action := [set 9 0, set 12 0xfe, set 13 0xff, set 14 0xff, set 15 0xff] ++
    if w.ramControl then [set 10 0] else []

/-! ## Nanjing and Waixing boards with registers at $5000 -/

/-- Show the top half of each screen from the first 4 KiB of patterns and the
bottom half from the second. `latch` keeps A9 from the last rise of A13. -/
private def splitPatterns (enable : Expr) (latch : Nat) : List Window :=
  [chr 0x0000 12 (enable.both (r latch)), chr 0x1000 12 (.pick enable (r latch) 1)]

private def latchHalf (latch : Nat) : List Action := [when (rises 13) [set latch (addr.bit 9)]]

/-- 32 KiB program banks. $5300 chooses where the two low bank bits come from. -/
def waixingFS304 : Board where
  name := "Waixing FS304"
  source := "https://www.nesdev.org/wiki/INES_Mapper_162"
  cpu := [workRam, prg 0x8000 15
    (Expr.pick ((r 3).bit 0) (.pick ((r 3).bit 2) ((r 0).bit 0) 1) ((r 1).bit 1) |||
      (Expr.pick ((r 3).bit 2) ((r 0).bit 1) 1 <<< 1) ||| (r 0 &&& 0xc) ||| ((r 2 &&& 3) <<< 4))]
  ppu := splitPatterns ((r 0).bit 7) 4
  names := wiredNames
  write := [when ((addr >>> 10).is 0x14) [.setAt 0 (addr >>> 8) 4 data]]
  reset := clear [0, 1, 2, 3]
  presented := latchHalf 4

/-- 32 KiB program banks, a mode that swaps two data lines and a feedback bit that
games read back as copy protection. Register 1 holds the bit. Submapper 1 adds a
speech chip, which stays silent. -/
def nanjing : Board where
  name := "Nanjing FC-001"
  source := "https://www.nesdev.org/wiki/INES_Mapper_163"
  cpu := [workRam, prg 0x8000 15
    (Expr.pick ((r 3).bit 2) (r 0 &&& 3) 3 ||| (r 0 &&& 0xc) |||
      -- On 1 MiB boards both high lines drive A19 of the ROM.
      (Expr.pick ((Expr.banks .prg 20).is 1) ((r 2 &&& 3).isNot 0) (r 2 &&& 3) <<< 4))]
  ppu := splitPatterns ((r 0).bit 7) 4
  names := wiredNames
  write :=
    let swapped := .pick ((r 3).bit 0) (data.withBits 0 2 (data.wires [0, 1])) data
    cases (addr >>> 8) [(0x50, [set 0 swapped]), (0x52, [set 2 swapped]), (0x53, [set 3 data]),
      (0x51, [when (addr.bit 0) [when (swapped.bit 0) [set 1 (r 1 ^^^ 1)]]
        [set 1 (swapped.bit 2)]])]
  read := [{ condition := (addr &&& 0xf300).is 0x5100
             value := Expr.openBus.withBits 2 1 (r 1 ^^^ 1) }]
  reset := clear [0, 1, 2, 3]
  presented := latchHalf 4

/-- A 93C66. An NES 2.0 header counts its 512 bytes after the work RAM. -/
private def saves : Microwire := { first := 40, offset := (Expr.banks .work 9 - 1) <<< 9 }

/-- 16 KiB or 32 KiB program banks and a serial EEPROM. In the 1 bpp mode PPU
lines A0 and A9 of the last name table access replace pattern lines A3 and A12. -/
def dongda : Board where
  name := "Dongda PEC-9588"
  source := "https://www.nesdev.org/wiki/INES_Mapper_164"
  cpu :=
    let high := (r 1 &&& 3) <<< 5
    let fixed : Expr := .pick ((r 0).bit 6) (0x1c ||| ((r 0).bit 0 <<< 1)) 0x1f
    let wide := (r 0 &&& 0xf) <<< 1
    let low := (r 0 &&& 0xf) ||| ((r 0).bit 5 <<< 4)
    -- All known cartridges have one chip of 2 KiB, which repeats, or only the EEPROM. The
    -- board has lines for 8 KiB, so a header can ask for that much and the EEPROM.
    let size : Expr := .banks .work 11
    (List.range 4).map (fun i ↦ ⟨0x6000 + 0x800 * i, 11,
      .pick (size.is 1) .nothing (.bank .work (.pick (size.atLeast 5) i 0))⟩) ++
    [prg 0x8000 14 (high ||| .pick ((r 0).bit 4) wide low),
     prg 0xc000 14 (high ||| .pick ((r 0).bit 4) (wide ||| 1) fixed)]
  names := switchedNames (((r 0).bit 4).not.either ((r 3).bit 7))
  power := saves.power
  write := [when ((addr >>> 10).is 0x14) [.setAt 0 (addr >>> 8) 4 data],
    when ((addr >>> 8).is 0x52) (saves.drive (data.bit 4) (data.bit 2) (data.bit 0))]
  read := [{ condition := (addr >>> 8).is 0x55
             value := Expr.openBus.withBits 2 1 saves.output.not }]
  reset := clear [0, 1, 2, 3] ++ saves.drive 0 0 0
  presented := [when (rises 13) [set 4 (addr.bit 0), set 5 (addr.bit 9)]]
  ppu := [⟨0, 13, .bank .chr 0 ((r 0).bit 7).not⟩]
  supply := [{ condition := onePlane, value := .peek .chrRam cell }]
  stored := [when onePlane [.poke .chrRam cell data]]
where
  onePlane : Expr := ((r 0).bit 7).both (addr.lessThan 0x2000)
  /-- Where a read or a write at a pattern address arrives in the 1 bpp mode. -/
  cell : Expr := (addr &&& 0xff7) ||| (r 4 <<< 3) ||| (r 5 <<< 12)

/-! ## Subor, Hengge and other simple boards -/

/-- The low address bits choose how 16 KiB program banks fill the space. Only two
multicarts use the real board, which has no work RAM and protects its pattern RAM
in two of the modes. Hacks with this number have work RAM and need both. -/
def k1029 : Board where
  name := "K-1029"
  source := "https://www.nesdev.org/wiki/INES_Mapper_015"
  cpu := workRam :: prgSlots fun i ↦
    let bank := (r 0 &&& 0x3f) <<< 1
    let low : Expr := ((i % 2 : Nat) : Expr)
    select (r 1) [join bank (i : Expr) 3, bank ||| if i < 2 then low else 0xe ||| low,
      bank ||| (r 0).bit 7, bank ||| low]
  ppu := [⟨0, 13, .bank .chr 0 ((r 2).either ((r 1).bit 0 ^^^ (r 1).bit 1))⟩]
  names := switchedNames ((r 0).bit 6).not
  power := detect .work 2
  reset := clear [0, 1]
  write := onRom [set 0 data, set 1 (addr &&& 3)]

/-- Two registers hold each bit of the switchable 16 KiB bank, and the chip takes
their difference. Mapper 166 stands for images with another order of banks. -/
def suborComputer (reordered : Bool) : Board where
  name := "Subor computer"
  source := "https://www.nesdev.org/wiki/INES_Mapper_167"
  cpu :=
    let bank := ((r 2 ^^^ r 3) &&& 0x1f) ||| ((r 0 ^^^ r 1).bit 4 <<< 5)
    let mode := (r 1).bits 2 2
    let even := bank &&& 0x3e
    let odd := bank ||| 1
    [workRam, prg 0x8000 14 (select mode [bank, 0x1f, if reordered then even else odd]),
     prg 0xc000 14 (select mode [if reordered then 7 else 0x20, bank,
       if reordered then odd else even])]
  names := switchedNames ((r 0).bit 0).not
  write := onRom [.setAt 0 (addr >>> 13) 4 data]

/-- 16 KiB program banks and 64 KiB of pattern RAM. Half of it has a battery and
stays protected until the counter starts. Bit 10 of a counter of CPU cycles pulls
the interrupt line. -/
def racermate : Board where
  name := "Racermate Challenge 2"
  source := "https://www.nesdev.org/wiki/INES_Mapper_168"
  cpu := [prg 0x8000 14 ((r 0).bits 6 2), prg 0xc000 14 (lastPrg 14)]
  ppu := [chr 0 12 0, ⟨0x1000, 12, .pick ((r 1).either ((r 0).bit 3).not)
    (.bank .chr (r 0 &&& 0xf)) .nothing⟩]
  names := sideBySide
  write := [when ((addr >>> 14).is 2) [set 0 data], when ((addr >>> 14).is 3) [
    when (data.bit 2) [set 2 1, set 3 0] [when (r 2) [set 1 1], set 2 0]]]
  tick := [when (r 2).not [set 3 (r 3 + 1)]]
  irq := (r 3).bit 10
  -- Every board has these 64 KiB, and an old header cannot name them.
  alwaysPatterns := 0x10000

/-- 32 KiB program banks and a mirroring bit, or 16 KiB of pattern RAM that
follows the name table position. -/
def hengge (sixteen : Bool) : Board where
  name := "Hengge Dianzi"
  source := "https://www.nesdev.org/wiki/INES_Mapper_177"
  cpu := [workRam ((r 0).bits 6 2), prg 0x8000 15 (r 0 &&& 0x1f)]
  ppu := if sixteen then
      [chr 0x0000 12 (.pick ((r 0).bit 5) (r 1) 0), chr 0x1000 12 (.pick ((r 0).bit 5) 3 1)]
    else [chr 0 13 0]
  names := if sixteen then wiredNames else switchedNames ((r 0).bit 5).not
  write := onRom [set 0 data]
  -- Inferred: five of its games only start from bank 0.
  reset := clear [0]
  -- One cartridge has a speech chip here, which stays silent and always ready.
  read := [{ condition := (addr >>> 12).is 5, value := .openBus ||| 0x80 }]
  presented := if sixteen then [when (rises 13) [set 1 (addr.bits 8 2)]] else []

/-- 32 KiB program banks without bus conflicts. Some cartridges have a speech chip
at $5000. It stays silent, and bit 6 always says that it is ready. -/
def bnromWithRam : Board where
  name := "BxROM with work RAM"
  source := "https://www.nesdev.org/wiki/INES_Mapper_241"
  cpu := [workRam, prg 0x8000 15 (r 0)]
  names := wiredNames
  write := onRom [set 0 data]
  -- Inferred: two of its games only start from bank 0.
  reset := clear [0]
  read := [{ condition := (addr >>> 12).is 5, value := .openBus ||| 0x40 }]

/-- Four registers at $4800: the mode, two program bank numbers and the RAM bank.
Submapper 1 has an infrared sensor that never sees a movement, 2 a silent speech
chip and 3 a latch that puts solder pads on the bus instead of the ROM. -/
def waixingFS305 (submapper : Nat) : Board where
  name := "Waixing FS305"
  source := "https://www.nesdev.org/wiki/INES_Mapper_178"
  cpu :=
    let bank := (r 1 &&& 7) ||| (r 2 <<< 3)
    let outer := r 2 <<< 3
    [workRam (r 3), prg 0x8000 14 (.pick ((r 0).bits 1 2) bank (bank &&& 0xfffffffe)),
     prg 0xc000 14 (select ((r 0).bits 1 2) [bank ||| 1, outer ||| 7, bank,
       outer ||| 6 ||| (r 1).bit 0])]
  names := switchedNames ((r 0).bit 0).not
  write := [when (.addrIn 0x4800 0x4803) [.setAt 0 addr 4 data]] ++
    if submapper == 3 then [when (.addrIn 0x6000 0x7fff) [set 4 (data.bit 0)]] else []
  -- Inferred: one of its games only starts from bank 0.
  reset := clear [0, 1, 2, 3, 4]
  read := match submapper with
    | 1 => [{ condition := (addr >>> 12).is 5, value := .openBus &&& 0xfe }]
    | 2 => [{ condition := (addr >>> 12).is 5, value := .openBus ||| 0x40 }]
    | 3 => [{ condition := (r 4).both (addr.atLeast 0x8000), value := .pin .switches &&& 3 }]
    | _ => []

/-- The address of a write selects the banks. Multicarts protect their pattern RAM in
the modes for small games, can put solder pads on the low address lines and may
add a 128 KiB ROM behind the first 512 KiB. -/
def addressLatch242 : Board where
  name := "Waixing 43272 and ET-113"
  source := "https://www.nesdev.org/wiki/INES_Mapper_242"
  cpu := [workRam, prg 0x8000 14 low, prg 0xc000 14 high]
  -- Single games have a battery or only 256 KiB of program ROM. They write patterns in any mode.
  ppu := [⟨0, 13, .bank .chr 0 (((Expr.pin .battery).either ((Expr.banks .prg 18).is 1)).either
    ((r 0).bit 7).not)⟩]
  names := switchedNames ((r 0).bit 1).not
  write := onRom [set 0 addr]
  read := [rewired ((r 0).bit 8) [low, high] (padLines 5)]
  reset := clear [0]
where
  chip (bank : Expr) : Expr :=
    .pick ((Expr.banks .prg 19).is 1 |>.either ((r 0).bit 10)) bank (0x20 ||| (bank &&& 7))
  outer : Expr := (r 0).bits 5 2 <<< 3
  /-- The bank at $8000, without its lowest bit in the 32 KiB mode. -/
  inner : Expr := (r 0).bits 2 3 &&& .pick ((r 0).bit 0) 6 7
  low : Expr := chip (outer ||| inner)
  high : Expr := chip (outer ||| .pick ((r 0).bit 7) (inner ||| (r 0).bit 0)
    (.pick ((r 0).bit 9) 7 0))

/-! ## Cony -/

/-- Cony's chip with a 16-bit interrupt counter. `line` is the first of the two
address lines that select a register group. `wide` joins pattern banks into pairs
and `multi` is the 4-in-1 board with 32 KiB of work RAM. `inner` counts the bits
of a 16 KiB bank inside one game. `outerChr` selects 256 KiB of patterns. -/
def cony (name : String) (wide multi outerChr : Expr) (inner : Nat := 4) (line : Nat := 8) :
    Board where
  name
  source := "https://www.nesdev.org/wiki/INES_Mapper_083"
  cpu :=
    let base := Expr.pick multi (r 0 &&& 0x3f) (r 0) <<< 1
    let banked := fun i ↦ base.withBits 0 (inner + 1) (r (4 + i))
    let top : Expr := ((2 <<< inner - 2 : Nat) : Expr)
    ⟨0x6000, 13, .pick multi (.bank .work ((r 0).bits 6 2))
      (.pick ((r 1).bit 5) (.bank .prg (banked 3)) .nothing)⟩ ::
    prgSlots fun i ↦
      let low : Expr := ((i % 2 : Nat) : Expr)
      select ((r 1).bits 3 2) [base ||| low ||| if i < 2 then 0 else top, base ||| low,
        if i < 3 then banked i else base ||| top ||| 1]
  ppu := (List.range 8).map fun i ↦ chr (0x400 * i) 10
    (.pick wide ((r [8, 9, 14, 15][i / 2]! <<< 1) ||| ((i % 2 : Nat) : Expr))
      (r (8 + i) ||| (outerChr <<< 8)))
  names := arranged (r 1 &&& 3)
  write :=
    let group := (addr >>> line) &&& 3
    [when ((addr >>> 12).is 5 |>.both (group.is 1)) [.setAt 20 addr 4 data]] ++
    onRom (cases group [(0, [set 0 data]), (1, [set 1 data]),
      (2, [when (addr.bit 0) [set 2 (r 2 |>.withBits 8 8 data), set 16 ((r 1).bit 7)]
        [set 2 (r 2 |>.withBits 0 8 data), set 17 0]]),
      (3, [when (addr.bit 4) [when (addr.bit 3) [set 3 data] [.setAt 8 addr 8 data]]
        [.setAt 4 addr 4 data]])])
  read := [
    { condition := (addr >>> 12).is 5 |>.both (addr >>> line |>.bit 0).not
      value := Expr.openBus.withBits 0 2 (.pin .switches) },
    { condition := (addr >>> 12).is 5 |>.both ((addr >>> line &&& 3).is 1)
      value := .regAt 20 addr 4 }]
  tick := [when ((r 16).both (r 3).not) clock]
  irq := r 17
  -- Nobody knows which bit of the source register counts. Games write $00 or $FF.
  presented := [when ((r 16).both ((r 3).isNot 0)) [when (rises 12) clock]]
  legacyWork := 32768
where
  /-- The counter stops at zero. -/
  clock : List Action := [when (r 2) [set 2 ((r 2 + .pick ((r 1).bit 6) 0xffff 1) &&& 0xffff),
    when (r 2).not [set 16 0, set 17 1]]]

/-- An old header does not name the circuit board of mapper 83. The single game
board has at most 256 KiB of patterns, so the size of the pattern ROM tells. -/
def conyBySize : Board :=
  let chrBanks := Expr.banks .chr 18
  cony "Cony" (chrBanks.is 2) (chrBanks.is 4) (.pick (chrBanks.is 4) ((r 0).bits 4 2) 0)

def ChineseASIC.boards : List Entry := [
  { mapper := 15, board := k1029 },
  { mapper := 35, board := { jySingle with legacyWork := 8192, alwaysWork := true } },
  { mapper := 83, board := conyBySize },
  { mapper := 83, submappers := [1], board := cony "Cony NC-24" 1 0 0 },
  { mapper := 83, submappers := [2], board := cony "Cony N-C88-1603" 0 1 ((r 0).bits 4 2) },
  { mapper := 83, submappers := [3], board := cony "Cony N-C44" 0 0 ((r 0).bits 6 2) (inner := 3) },
  { mapper := 90, board := jySingle (romNames := false) },
  { mapper := 162, board := waixingFS304 },
  { mapper := 163, submappers := [0, 1], board := nanjing },
  { mapper := 164, board := dongda },
  { mapper := 166, board := suborComputer true },
  { mapper := 167, board := suborComputer false },
  { mapper := 168, board := racermate },
  { mapper := 176, board := waixing8025 {} },
  { mapper := 176, submappers := [1],
    board := waixing8025 { extended := true, wide := true, latchesChr := true } },
  { mapper := 176, submappers := [2], board := waixing8025 {
      extended := true, ramControl := true
      highPrg := (r 16).bit 3 ||| ((r 16).bit 7 <<< 1) ||| ((r 18).bits 6 2 <<< 2) |||
        ((r 18).bit 5 <<< 4) } },
  { mapper := 176, submappers := [3], board := waixing8025 {
      wide := true, eight := true, highPrg := r 21 &&& 0xf, highChr := r 22 &&& 0xf } },
  { mapper := 176, submappers := [4], board := waixing8025 { highPrg := (r 18).bit 7 } },
  { mapper := 176, submappers := [5], board := waixing8025 { register4800 := true } },
  { mapper := 177, board := hengge false },
  { mapper := 177, submappers := [1], board := hengge true },
  { mapper := 178, board := waixingFS305 0 },
  { mapper := 178, submappers := [1], board := waixingFS305 1 },
  { mapper := 178, submappers := [2], board := waixingFS305 2 },
  { mapper := 178, submappers := [3], board := waixingFS305 3 },
  { mapper := 209, board := jySingle },
  { mapper := 211, board := jySingle },
  { mapper := 241, board := bnromWithRam },
  { mapper := 242, board := addressLatch242 },
  { mapper := 264, board := cony "Cony NC-14" 1 0 0 (inner := 3) (line := 10) },
  { mapper := 301, board := addressLatch242 }]

end Lemurs.NES.Boards
