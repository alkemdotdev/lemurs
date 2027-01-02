import Lemurs.NES.Boards.Nintendo

/-! # Namco, Taito and Sunsoft boards -/
namespace Lemurs.NES.Boards
open Syntax

/-- Set one byte of a 16-bit counter. -/
private def setLow (i : Nat) (v : Expr) : Action := set i ((r i).withBits 0 8 v)
private def setHigh (i : Nat) (v : Expr) : Action := set i ((r i).withBits 8 8 v)

/-! ## Namco -/

/-- Pattern or name table bank `v` of the Namco 163. Banks from $E0 up show the
console's RAM while `low` holds, or the pattern RAM of a board that also has a ROM. -/
private def namcoBank (low v : Expr) : Source :=
  -- A missing chip counts as one bank, so this pattern RAM has at least 2 KiB.
  let extraRam := (Expr.pin .chrRom).both (Expr.lessThan 1 (.banks .chrRam 10))
  .pick (low.both (v.atLeast 0xe0)) (.pick extraRam (.bank .chrRam v) (page (v &&& 1)))
    (.bank .chr v)

/-- Twelve banks of 1 KiB fill the pattern and name tables. A 15-bit counter counts
CPU cycles up to $7FFF and stops there. The sound chip's RAM has a data port, and
`mix` tells that chip which submapper's resistor sets its volume.
Registers 0 to 11 hold the video banks and 12 to 15 the bytes at $E000, $E800,
$F000 and $F800. Register 16 counts, 17 enables it and 18 drives the pin. -/
def namco163 (mix : Nat) : Board where
  name := "Namco 129/163"
  source := "https://www.nesdev.org/wiki/INES_Mapper_019"
  cpu := (List.range 4).map (fun i ↦ ⟨0x6000 + 0x800 * i, 11, .bank .work i
      (((r 15 >>> 4).is 4).both ((r 15).bit i).not)⟩) ++
    [prg 0x8000 13 (r 12 &&& 0x3f), prg 0xa000 13 (r 13 &&& 0x3f),
     prg 0xc000 13 (r 14 &&& 0x3f), prg 0xe000 13 (lastPrg 13)]
  ppu := (List.range 8).map fun i ↦
    ⟨0x400 * i, 10, namcoBank ((r 13).bit (6 + i / 4)).not (r i)⟩
  names := (List.range 4).map fun i ↦ namcoBank 1 (r (8 + i))
  -- The page leaves the power-on state open. Old images of the Namco 175 and 340
  -- carry this number and need these name tables. A hack for this number needs the
  -- program banks to start in order.
  power := [set 8 0xe0, set 9 (.pick (.pin .vertical) 0xe1 0xe0),
    set 10 (.pick (.pin .vertical) 0xe0 0xe1), set 11 0xe1, set 13 1, set 14 0x3e,
    .send .namco163Sound 4 mix]
  write := cases (addr >>> 11) [
      (9, [.send .namco163Sound 1 data]),
      (10, [setLow 16 data, set 18 0]),
      (11, [setHigh 16 (data &&& 0x7f), set 17 (data.bit 7), set 18 0])]
    (onRom [.setAt 0 ((addr >>> 11) &&& 15) 16 data,
      when ((addr >>> 11).is 28) [.send .namco163Sound 3 (data.bit 6)],
      when ((addr >>> 11).is 31) [.send .namco163Sound 0 data]])
  read := [
    ⟨(addr >>> 11).is 9, .ask .namco163Sound 1, [.send .namco163Sound 2 0]⟩,
    ⟨(addr >>> 11).is 10, r 16 &&& 0xff, []⟩,
    -- Every known board grounds the pin behind bit 7.
    ⟨(addr >>> 11).is 11, r 16 >>> 8, []⟩]
  tick := [when ((r 17).both ((r 16).lessThan 0x7fff))
    [set 16 (r 16 + 1), set 18 ((r 16).is 0x7fff)]]
  irq := r 18
  parts := [.namco163Sound]

/-- The Namco 175 and 340 keep the bank registers of the 163 and drop its counter,
its sound and its name table banks. Only the 175 maps work RAM. -/
def namco175 (workRam : Bool) (names : List Source) : Board where
  name := "Namco 175/340"
  source := "https://www.nesdev.org/wiki/INES_Mapper_210"
  cpu := (if workRam then [⟨0x6000, 13, .pick ((r 8).bit 0) (.bank .work 0) .nothing⟩] else []) ++
    [prg 0x8000 13 (r 12 &&& 0x3f), prg 0xa000 13 (r 13 &&& 0x3f),
     prg 0xc000 13 (r 14 &&& 0x3f), prg 0xe000 13 (lastPrg 13)]
  ppu := (List.range 8).map fun i ↦ chr (0x400 * i) 10 (r i)
  names
  write := onRom [.setAt 0 ((addr >>> 11) &&& 15) 16 data]

/-- The top bits of $E000 arrange the name tables on the Namco 340. -/
private def namco340Names : List Source :=
  fourWays (r 12 >>> 6) (single 0) sideBySide (single 1) stacked

/-! ## Taito -/

/-- Registers 0 and 1 hold 8 KiB program banks, 2 and 3 hold 2 KiB pattern banks
and 4 to 7 hold 1 KiB pattern banks. -/
private def taitoCpu : List Window :=
  [workRam, prg 0x8000 13 (r 0 &&& 0x3f), prg 0xa000 13 (r 1 &&& 0x3f),
   prg 0xc000 13 (lastPrg 13 1), prg 0xe000 13 (lastPrg 13)]
private def taitoPpu : List Window :=
  [chr 0x0000 11 (r 2), chr 0x0800 11 (r 3)] ++
    (List.range 4).map fun i ↦ chr (0x1000 + 0x400 * i) 10 (r (4 + i))
private def taitoBanks : List Action :=
  [when ((addr >>> 14).is 2) [.setAt 0 ((addr &&& 3) ||| ((addr >>> 11) &&& 4)) 8 data]]

/-- The first program bank register also arranges the name tables. -/
def tc0190 : Board where
  name := "Taito TC0190"
  source := "https://www.nesdev.org/wiki/INES_Mapper_033"
  cpu := taitoCpu
  ppu := taitoPpu
  names := pickNames ((r 0).bit 6) stacked sideBySide
  write := taitoBanks

/-- The TC0190 with a line counter. The counter samples A12 whenever the PPU reads
a pattern, counts up from its latch and requests an interrupt as it leaves $FF.
On submapper 0 it counts when A12 falls, which a test of the Flintstones cartridge
showed. That is about 64 dots after an MMC3 on the same line. Submapper 1 counts when A12
rises, needs one more line after a reload and waits for 6 more CPU cycles. Only
observations of The Jetsons support that description. The page estimates 4 CPU
cycles for both, which draws the status bar of both games one line too high.
https://forums.nesdev.org/viewtopic.php?t=18277
Register 8 arranges the name tables, 9 is the latch, 10 the counter, 11 a reload
that waits for a line, 12 the last A12, 13 the enable and 14 the request. -/
def tc0690 (late : Bool) : Board where
  name := "Taito TC0690"
  source := "https://www.nesdev.org/wiki/INES_Mapper_048"
  cpu := taitoCpu
  ppu := taitoPpu
  names := pickNames (r 8) stacked sideBySide
  write := taitoBanks ++ cases (addr &&& 0xe003) [
    (0xc000, [set 9 data]),
    (0xc001, (if late then [set 11 1] else [set 10 (r 9)]) ++ [set 14 0]),
    (0xc002, [set 13 1]), (0xc003, [set 13 0, set 14 0]),
    (0xe000, [set 8 (data.bit 6)])]
  fetched :=
    let a12 := addr.bit 12
    let count := [when ((r 10).is 0xff) [set 14 1], set 10 ((r 10 + 1) &&& 0xff)]
    [when (addr.bit 13).not [
      if late then when ((r 12).not.both a12) [when (r 11) [set 10 (r 9), set 11 0] count]
      else when ((r 12).both a12.not) count,
      set 12 a12]]
  tick := if late then [when ((r 14 - 1).lessThan 6) [set 14 (r 14 + 1)]] else []
  irq := (r 13).both (if late then (r 14).is 7 else r 14)

/-- All registers lie from $7EF0 to $7EFF and repeat 128 bytes lower. The chip
holds 128 bytes of RAM behind a key. `wired` connects the top bit of the first two
pattern banks to the name table RAM, as TLSROM does with the MMC3. -/
def x1005 (wired : Bool) : Board where
  name := "Taito X1-005"
  source := "https://www.nesdev.org/wiki/Taito_X1-005"
  cpu := [prg 0x8000 13 (r 10 &&& 0x3f), prg 0xa000 13 (r 12 &&& 0x3f),
    prg 0xc000 13 (r 14 &&& 0x3f), prg 0xe000 13 (lastPrg 13)]
  ppu :=
    let line := fun (bank : Expr) ↦ if wired then bank &&& 0x7f else bank
    [chr 0x0000 11 (line (r 0) >>> 1), chr 0x0800 11 (line (r 1) >>> 1)] ++
      (List.range 4).map fun i ↦ chr (0x1000 + 0x400 * i) 10 (line (r (2 + i)))
  names := if wired then
      let low := page ((r 0).bit 7)
      let high := page ((r 1).bit 7)
      [low, low, high, high]
    else pickNames ((r 6).bit 0) sideBySide stacked
  write := [
    -- From $7EF8 up the chip ignores A0.
    when ((addr &&& 0xff70).is 0x7e70)
      [.setAt 0 (.pick (addr.bit 3) (addr &&& 14) (addr &&& 15)) 16 data],
    when ramOpen [.poke .inner (addr &&& 0x7f) data]]
  read := [⟨ramOpen, .peek .inner (addr &&& 0x7f), []⟩]
  innerBytes := 128
where ramOpen : Expr := (Expr.addrIn 0x7f00 0x7fff).both ((r 8).is 0xa3)

/-- Three keys open 5 KiB of RAM in the chip. Anything else below $8000 reads as
zero. The counter steps down once per CPU cycle, in units of 16 cycles from its
latch. `bank` orders the program address lines. Registers 0 to 14 hold the bytes
from $7EF0 to $7EFE and 16 counts. -/
def x1017 (bank : Expr → Expr) : Board where
  name := "Taito X1-017"
  source := "https://www.nesdev.org/wiki/Taito_X1-017"
  cpu := [prg 0x8000 13 (bank (r 10)), prg 0xa000 13 (bank (r 11)),
    prg 0xc000 13 (bank (r 12)), prg 0xe000 13 (lastPrg 13)]
  ppu :=
    let half := fun n ↦ if n < 4 then (r (n / 2) &&& 0xfe) ||| ((n % 2 : Nat) : Expr) else r (n - 2)
    (List.range 8).map fun i ↦
      chr (0x400 * i) 10 (.pick ((r 6).bit 1) (half (i ^^^ 4)) (half i))
  names := pickNames ((r 6).bit 0) sideBySide stacked
  power := [set 16 17]
  write := [when ((addr &&& 0xfff0).is 0x7ef0)
      [.setAt 0 (addr &&& 15) 16 data,
       when (addr.is 0x7eff) [set 16 (reload 1 1)]
        [when ((r 14).bit 0).not [set 16 (reload 2 17)]]],
    when ramOpen [.poke .inner (addr - 0x6000) data]]
  read := [⟨ramOpen, .peek .inner (addr - 0x6000), []⟩, ⟨addr.lessThan 0x8000, 0, []⟩]
  tick := [when (((r 14 &&& 5).is 1).both ((r 16).isNot 0)) [set 16 (r 16 - 1)]]
  irq := ((r 14).bit 1).both (r 16).not
  innerBytes := 5120
where
  ramOpen : Expr := .pick (addr.lessThan 0x6800) ((Expr.addr.atLeast 0x6000).both ((r 7).is 0xca))
    (.pick (addr.lessThan 0x7000) ((r 8).is 0x69) ((addr.lessThan 0x7400).both ((r 9).is 0x84)))
  reload (extra shortest : Nat) : Expr := .pick (r 13) ((r 13 + extra) <<< 4) shortest

/-! ## Sunsoft -/

/-- Two 4 KiB pattern banks. The upper one always comes from the second 16 KiB. -/
def sunsoft1 : Board where
  name := "Sunsoft-1"
  source := "https://www.nesdev.org/wiki/INES_Mapper_184"
  cpu := [prg 0x8000 15 0]
  ppu := [chr 0x0000 12 (r 0), chr 0x1000 12 (r 1 ||| 4)]
  names := wiredNames
  write := [when ((addr >>> 13).is 3) [set 0 (data &&& 7), set 1 (data.bits 4 2)]]

/-- One latch. On the Sunsoft-3R board its low bit enables the pattern RAM. An image
for that board with a pattern ROM gets the banks of the Sunsoft-3. -/
def sunsoft2 (patternRam : Bool) : Board where
  name := if patternRam then "Sunsoft-2 on Sunsoft-3R" else "Sunsoft-2 on Sunsoft-3"
  source := if patternRam then "https://www.nesdev.org/wiki/INES_Mapper_093"
    else "https://www.nesdev.org/wiki/INES_Mapper_089"
  cpu := [workRam, prg 0x8000 14 ((r 0).bits 4 3), prg 0xc000 14 (lastPrg 14)]
  ppu :=
    let bank := Source.bank .chr ((r 0).wires [7, 2, 1, 0])
    [⟨0, 13, if patternRam then .pick ((r 0).bit 0 |>.either (.pin .chrRom)) bank .nothing else bank⟩]
  names := if patternRam then wiredNames else single ((r 0).bit 3)
  write := onRom [set 0 data]
  conflicts := true

/-- Four 2 KiB pattern banks and a 16-bit counter of CPU cycles that stops itself
when it passes zero. Registers 0 to 3 hold the pattern banks, 4 the program bank,
5 the name tables, 6 the counter, 7 its enable, 8 the next byte to load and 9 the pin. -/
def sunsoft3 : Board where
  name := "Sunsoft-3"
  source := "https://www.nesdev.org/wiki/INES_Mapper_067"
  cpu := [workRam, prg 0x8000 14 (r 4 &&& 0xf), prg 0xc000 14 (lastPrg 14)]
  ppu := (List.range 4).map fun i ↦ chr (0x800 * i) 11 (r i &&& 0x3f)
  names := arranged (r 5)
  write := onRom [when (addr.bit 11)
    [when (addr.bit 14)
      (cases (addr.bits 12 2) [
        (0, [when (r 8) [setLow 6 data] [setHigh 6 data], set 8 (r 8).not]),
        (1, [set 7 (data.bit 4), set 8 0]), (2, [set 5 data]), (3, [set 4 data])])
      [.setAt 0 (addr >>> 12) 4 data]]
    [set 9 0]]
  tick := [when (r 7)
    [when (r 6).not [set 7 0, set 9 1], set 6 ((r 6 - 1) &&& 0xffff)]]
  irq := r 9

/-- The name tables can come from the last 128 KiB of the pattern ROM. `dual` adds
a second cartridge behind the 128 KiB inside. Its licensing chip answers for
107,520 CPU cycles after a write from $6000 to $7FFF. Registers 0 to 3 hold the
pattern banks, 4 and 5 the name table banks, 6 their control, 7 the program bank
and 8 the time that the licensing chip has left. -/
def sunsoft4 (dual : Bool) : Board where
  name := if dual then "Sunsoft-4 with a second cartridge" else "Sunsoft-4"
  source := "https://www.nesdev.org/wiki/INES_Mapper_068"
  cpu := [⟨0x6000, 13, .pick ramOn (.bank .work 0) .nothing⟩,
    if dual then
      ⟨0x8000, 14, .pick outside (.pick (Expr.lessThan 8 (.banks .prg 14))
        (.bank .prg ((r 7 &&& 7) % (.banks .prg 14 - 8) + 8)) .nothing) (.bank .prg (r 7 &&& 7))⟩
    else prg 0x8000 14 (r 7 &&& 0xf),
    prg 0xc000 14 (if dual then 7 else lastPrg 14)]
  ppu := (List.range 4).map fun i ↦ chr (0x800 * i) 11 (r i)
  names :=
    let table := fun (n : Nat) ↦
      Source.pick ((r 6).bit 4) (.bank .chr (r (4 + n) ||| 0x80)) (page n)
    let low := table 0
    let high := table 1
    fourWays (r 6) [low, high, low, high] [low, low, high, high]
      (List.replicate 4 low) (List.replicate 4 high)
  write := onRom [.setAt 0 (addr >>> 12) 8 data] ++
    if dual then [when (((addr >>> 13).is 3).both ramOn.not) [set 8 107520]] else []
  read := if dual then
      [⟨((addr >>> 14).is 2).both (outside.both (r 8).not), .openBus, []⟩]
    else []
  tick := if dual then [when (r 8) [set 8 (r 8 - 1)]] else []
where
  ramOn : Expr := (r 7).bit 4
  outside : Expr := ((r 7).bit 3).not

/-- A command register and a parameter register reach 8 pattern banks, 4 program
banks, the name tables and a 16-bit counter of CPU cycles. The bank at $6000 is
ROM, RAM or nothing. RAM chips of 2, 32 and 512 KiB lack the input that bit 7 of
command 8 drives, so they always answer. The 5B variant adds a sound chip.
Registers 0 to 13 hold the parameters, 14 the counter, 15 the command and 16 the pin. -/
def fme7 : Board where
  name := "Sunsoft FME-7/5A/5B"
  source := "https://www.nesdev.org/wiki/Sunsoft_FME-7"
  cpu :=
    let size (kib : Nat) : Expr := (Expr.banks .work 11).is (kib / 2 : Nat)
    let on := (r 8).bit 7 |>.either (size 2) |>.either (size 32) |>.either (size 512)
    ⟨0x6000, 13, .pick ((r 8).bit 6) (.pick on (.bank .work (r 8 &&& 0x3f)) .nothing)
      (.bank .prg (r 8 &&& 0x3f))⟩ ::
    (List.range 3).map (fun i ↦ prg (0x8000 + 0x2000 * i) 13 (r (9 + i) &&& 0x3f)) ++
    [prg 0xe000 13 (lastPrg 13)]
  ppu := (List.range 8).map fun i ↦ chr (0x400 * i) 10 (r i)
  names := arranged (r 12)
  write := onRom (cases (addr.bits 13 2) [
    (0, [set 15 (data &&& 15)]),
    (1, cases (r 15) [(13, [set 13 data, set 16 0]), (14, [setLow 14 data]), (15, [setHigh 14 data])]
      [.setAt 0 (r 15) 13 data]),
    (2, [.send .sunsoft5BSound 0 data]), (3, [.send .sunsoft5BSound 1 data])])
  tick := [when ((r 13).bit 7)
    [when (((r 13).bit 0).both (r 14).not) [set 16 1], set 14 ((r 14 - 1) &&& 0xffff)]]
  irq := r 16
  parts := [.sunsoft5BSound]

/-! ## Zemina -/

/-- Four 2 KiB pattern banks. A14 is the top bit of the program bank, and the
upper window shows the first bank. -/
def magicKidGoogoo : Board where
  name := "Zemina Magic Kid Googoo"
  source := "https://www.nesdev.org/wiki/INES_Mapper_190"
  cpu := [workRam, prg 0x8000 14 (r 4), prg 0xc000 14 0]
  ppu := (List.range 4).map fun i ↦ chr (0x800 * i) 11 (r i)
  names := wiredNames
  write := cases (addr >>> 13) [
    (4, [set 4 (data &&& 7)]), (5, [.setAt 0 addr 4 data]), (6, [set 4 ((data &&& 7) ||| 8)])]

def NamcoTaitoSunsoft.boards : List Entry := [
  { mapper := 19, submappers := [0], board := namco163 0 },
  -- The page calls submapper 1 an older name for 2. Neither has expansion sound.
  { mapper := 19, submappers := [1, 2], board := namco163 2 },
  { mapper := 19, submappers := [3], board := namco163 3 },
  { mapper := 19, submappers := [4], board := namco163 4 },
  { mapper := 19, submappers := [5], board := namco163 5 },
  { mapper := 33, board := tc0190 },
  { mapper := 48, submappers := [0], board := tc0690 false },
  { mapper := 48, submappers := [1], board := tc0690 true },
  { mapper := 67, board := sunsoft3 },
  { mapper := 68, submappers := [0], board := sunsoft4 false },
  { mapper := 68, submappers := [1], board := sunsoft4 true },
  { mapper := 69, board := fme7 },
  { mapper := 80, board := x1005 false },
  { mapper := 82, board := x1017 fun v ↦ v.bits 2 4 },
  { mapper := 89, board := sunsoft2 false },
  { mapper := 93, board := sunsoft2 true },
  { mapper := 184, board := sunsoft1 },
  { mapper := 190, board := magicKidGoogoo },
  { mapper := 207, board := x1005 true },
  -- Every 175 game also writes the 340's arrangement, so old images get both chips.
  { mapper := 210, submappers := [0], board := namco175 true namco340Names },
  { mapper := 210, submappers := [1], board := namco175 true wiredNames },
  { mapper := 210, submappers := [2], board := namco175 false namco340Names },
  { mapper := 552, board := x1017 fun v ↦ v.wires [0, 1, 2, 3, 4, 5] }]

end Lemurs.NES.Boards
