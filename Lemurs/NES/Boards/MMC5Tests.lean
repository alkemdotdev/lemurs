import Lemurs.NES.Boards.Probe

/-! # MMC5 checks

The expected values come from https://www.nesdev.org/wiki/MMC5. The second half
feeds the chip the reads of whole picture lines. -/
namespace Lemurs.NES.Boards.MMC5Tests
open Probe

private def board (accesses : List (Nat × UInt8)) (image : Image := { work := 64 }) : State :=
  writes (plug 5 0 image) accesses

private def peek (s : State) (addr : Nat) (openBus : UInt8 := 0x5e) : UInt8 :=
  (s.cpuFetch addr openBus).1

private def after (s : State) (addr : Nat) : State := (s.cpuFetch addr 0).2

/-! ## Program banks -/

private def banksIn (mode : UInt8) : State :=
  board [(0x5100, mode), (0x5114, 0x81), (0x5115, 0x85), (0x5116, 0x89), (0x5117, 0x8d)]

#guard prgBanks (banksIn 3) == [1, 5, 9, 13]
#guard prgBanks (banksIn 2) == [4, 5, 9, 13]
#guard prgBanks (banksIn 1) == [4, 5, 12, 13]
#guard prgBanks (banksIn 0) == [12, 13, 14, 15]
-- The reset vector comes from the last bank, and $5117 never maps RAM.
#guard cpuAt (plug 5) 0xe000 == some (.prg, 248)
#guard cpuAt (board [(0x5117, 2)]) 0xe000 == some (.prg, 16)
#guard cpuAt (board [(0x5114, 2)]) 0x8000 == some (.work, 16)
#guard cpuAt (board [(0x5100, 1), (0x5115, 3)]) 0xa000 == some (.work, 24)
-- A reset brings back mode 3 and the last bank, but keeps the other banks.
#guard prgBanks (banksIn 0).softReset == [1, 5, 9, 31]

/-! ## Work RAM -/

private def unlock : List (Nat × UInt8) := [(0x5102, 2), (0x5103, 1)]
private def ramAt (kib : Nat) (bank : UInt8) : Option (Memory × Nat) :=
  cpuAt (board [(0x5113, bank)] { work := kib }) 0x6000

#guard (List.range 8).map (ramAt 8 ·.toUInt8) ==
  List.replicate 4 (some (.work, 0)) ++ List.replicate 4 none
#guard (List.range 8).map (ramAt 16 ·.toUInt8) ==
  List.replicate 4 (some (.work, 0)) ++ List.replicate 4 (some (.work, 8))
#guard (List.range 8).map (ramAt 32 ·.toUInt8) ==
  [some (.work, 0), some (.work, 8), some (.work, 16), some (.work, 24), none, none, none, none]
#guard (List.range 8).map (ramAt 64 ·.toUInt8) == (List.range 8).map fun i ↦ some (.work, 8 * i)
#guard ramAt 128 13 == some (.work, 104)
#guard ramAt 0 0 == none

-- Write through $8000 and read the byte back at $6000.
private def copied (keys : List (Nat × UInt8)) : UInt8 :=
  peek (board (keys ++ [(0x5114, 3), (0x8123, 0x77), (0x5113, 3)])) 0x6123
#guard copied unlock == 0x77
#guard copied [] == 24
#guard copied [(0x5102, 1), (0x5103, 2)] == 24
#guard copied [(0x5102, 2)] == 24

/-! ## Pattern banks -/

private def patterns : Image := { chr := 1024, work := 64 }
private def chrIn (mode : UInt8) : State :=
  board ((0x5101, mode) :: (List.range 8).map fun i ↦ (0x5120 + i, (0x10 + i).toUInt8)) patterns

#guard chrBanks (chrIn 3) == [0x10, 0x11, 0x12, 0x13, 0x14, 0x15, 0x16, 0x17]
#guard chrBanks (chrIn 2) == [0x22, 0x23, 0x26, 0x27, 0x2a, 0x2b, 0x2e, 0x2f]
#guard chrBanks (chrIn 1) == [0x4c, 0x4d, 0x4e, 0x4f, 0x5c, 0x5d, 0x5e, 0x5f]
#guard chrBanks (chrIn 0) == (List.range 8).map (0xb8 + ·)
-- $5130 counts when the program writes a bank, not afterwards.
#guard (chrBanks (board [(0x5101, 3), (0x5130, 3), (0x5120, 5), (0x5130, 0)] patterns))[0]! == 0x305
#guard (chrBanks (board [(0x5101, 2), (0x5130, 3), (0x5121, 5)] patterns))[0]! == 0x20a
#guard (chrBanks (board [(0x5101, 1), (0x5130, 3), (0x5123, 5)] patterns))[0]! == 0x14
-- The ten bits stay when the mode changes. Bit 0 repeats the lowest bit written.
#guard (chrBanks (board [(0x5101, 2), (0x5121, 5), (0x5101, 3)] patterns))[1]! == 11

/-- Each set holds its own banks. The flag says which set the program wrote last. -/
private def twoSets (control : UInt8) (backLast : Bool) : State :=
  let sprites := (List.range 8).map fun i ↦ (0x5120 + i, (0x40 + i).toUInt8)
  let back := (List.range 4).map fun i ↦ (0x5128 + i, (0x60 + i).toUInt8)
  board ((0x5101, 3) :: (0x2000, control) :: if backLast then sprites ++ back else back ++ sprites)

private def spriteSet := (List.range 8).map (0x40 + ·)
private def backSet := [0x60, 0x61, 0x62, 0x63, 0x60, 0x61, 0x62, 0x63]
#guard chrBanks (twoSets 0x20 true) == backSet
#guard chrBanks (twoSets 0x20 false) == spriteSet
#guard chrBanks (twoSets 0x00 true) == spriteSet
-- The chip hears $2000 but not its mirrors.
#guard chrBanks (writes (twoSets 0 true) [(0x2008, 0x20)]) == spriteSet
-- Sprites of 8 lines make the chip forget the last write. After sprites of 16 lines return, $2007
-- still reads the first set. loopy saw this on a cartridge: forums.nesdev.org/viewtopic.php?p=194120
private def backAgain := writes (twoSets 0x20 true) [(0x2000, 0), (0x2000, 0x20)]
#guard chrBanks backAgain == spriteSet
#guard chrBanks (writes backAgain [(0x5128, 0x60)]) == backSet

/-! ## Name tables and extended RAM -/

private def tables (mode : UInt8) : State :=
  board [(0x5104, 2), (0x5c07, 0x42), (0x5106, 0x99), (0x5107, 2), (0x5105, 0xe4), (0x5104, mode)]

#guard (List.range 4).map (fun i ↦ ppuAt (tables 0) (0x2000 + 0x400 * i)) ==
  [some (.names, 0), some (.names, 1), some (.inner, 0), none]
#guard [0, 1, 2, 3].map (fun mode ↦ (tables mode).ppuRead 0x2807) == [0x42, 0x42, 0, 0]
#guard [0x2c00, 0x2fbf, 0x2fc0, 0x2fff].map (tables 0).ppuRead == [0x99, 0x99, 0xaa, 0xaa]
-- $2007 writes extended RAM as a name table, and nothing behind the fill table.
#guard ((tables 0).ppuWrite 0x2807 5).ppuRead 0x2807 == 5
#guard ((tables 2).ppuWrite 0x2807 5).inner[7]! == 0x42
#guard ((tables 0).ppuWrite 0x2c00 5).ppuRead 0x2c00 == 0x99

-- The CPU reads extended RAM in modes 2 and 3 and writes it in mode 2.
#guard [0, 1, 2, 3].map (fun mode ↦ peek (tables mode) 0x5c07) == [0x5e, 0x5e, 0x42, 0x42]
#guard [0, 1, 2, 3].all fun mode ↦
  (writes (tables mode) [(0x5c07, 9)]).inner[7]! == if mode == 2 then 9 else 0x42

/-! ## The multiplier and the sample channel -/

#guard [0x5205, 0x5206].map (peek (board [(0x5205, 255), (0x5206, 255)]) ·) == [0x01, 0xfe]
#guard [0x5205, 0x5206].map (peek (board [(0x5205, 200), (0x5206, 3)]) ·) == [0x58, 0x02]

#guard !(board [(0x5010, 0x80), (0x5011, 1)]).irq
#guard (board [(0x5010, 0x80), (0x5011, 0)]).irq
#guard !(board [(0x5010, 0), (0x5011, 0)]).irq
#guard !(board [(0x5010, 0x80), (0x5011, 0), (0x5011, 1)]).irq
#guard peek (board [(0x5010, 0x80), (0x5011, 0)]) 0x5010 == 0x80
#guard !(after (board [(0x5010, 0x80), (0x5011, 0)]) 0x5010).irq
-- In read mode the bytes at $8000 to $BFFF feed the channel. Bank 0 holds zeros.
private def streams : State := board [(0x5010, 0x81), (0x5114, 0x80), (0x5115, 0x81), (0x5116, 0x80)]
#guard (after streams 0x8000).irq
#guard !(after streams 0xa000).irq
#guard !(after streams 0xc000).irq
#guard !(writes streams [(0x5011, 0)]).irq

/-! ## Picture lines -/

/-- What the PPU reads from dot 1 of a line on: tiles 2 to 33, eight sprites and
then two tiles and two idle reads for the next line. The background shows tile 1
of the lower table at no scroll, and the sprites show tile 1 of the upper one. -/
private def lineReads (y : Nat) : List Nat :=
  let next := if y == 261 then 0 else y + 1
  let name := fun (y t : Nat) ↦ 0x2000 + 0x400 * (t / 32) + y / 8 * 32 + t % 32
  let tile := fun (y t : Nat) ↦
    [name y t, 0x23c0 + 0x400 * (t / 32) + y / 32 * 8 + t % 32 / 4, 0x10 + y % 8, 0x18 + y % 8]
  (List.range 32).flatMap (fun t ↦ tile (y % 240) (t + 2))
    ++ (List.replicate 8 [name next 0, name next 0, 0x1010, 0x1018]).flatten
    ++ tile next 0 ++ tile next 1 ++ [name next 2, name next 2]

/-- Read addresses in a row. Three reads take six dots, which are two CPU cycles. -/
private def feed (s : State) (addresses : List Nat) : State × List UInt8 := Id.run do
  let mut s := s
  let mut bytes := #[]
  for (addr, i) in addresses.zipIdx do
    let (byte, next) := s.ppuFetch addr
    bytes := bytes.push byte
    s := if i % 3 == 0 then next else next.tick
  return (s, bytes.toList)

/-- The line before the picture and then `count` lines of it. -/
private def draw (s : State) (count : Nat) : State :=
  (261 :: List.range count).foldl (fun s y ↦ (feed s (lineReads y)).1) s

private def frame (accesses : List (Nat × UInt8)) (image : Image := { work := 64 }) : State :=
  board ((0x2001, 0x1e) :: accesses) image

private def status (s : State) : UInt8 := peek s 0x5204

-- The third read of one address is the first of line 0. The fourth read starts the frame.
#guard status (draw (frame []) 0) == 0
#guard status (feed (draw (frame []) 0) ((lineReads 0).take 1)).1 == 0
#guard status (feed (draw (frame []) 0) ((lineReads 0).take 2)).1 == 0x40

/-- Reads from the start of line 0 until the interrupt pin rises. -/
private def readsToIrq (line : UInt8) (lines : Nat) : Option Nat := Id.run do
  let mut s := draw (frame [(0x5203, line), (0x5204, 0x80)]) 0
  for y in [:lines] do
    for (addr, i) in (lineReads y).zipIdx do
      s := (s.ppuFetch addr).2
      s := if i % 3 == 0 then s else s.tick
      if s.irq then return some (170 * y + i)
  return none

-- A line has 170 reads. The attribute read, number 1, raises the interrupt.
#guard readsToIrq 1 3 == some 171
#guard readsToIrq 20 22 == some (170 * 20 + 1)
#guard readsToIrq 0 30 == none
#guard readsToIrq 240 240 == none

private def raised : State := draw (frame [(0x5203, 2), (0x5204, 0x80)]) 3
#guard raised.irq && status raised == 0xc0
-- Reading $5204 acknowledges the interrupt and stays in the frame.
#guard !(after raised 0x5204).irq && status (after raised 0x5204) == 0x40
-- The flag rises without the enable bit too.
#guard !(draw (frame [(0x5203, 2)]) 3).irq && status (draw (frame [(0x5203, 2)]) 3) == 0xc0
#guard (writes (draw (frame [(0x5203, 2)]) 3) [(0x5204, 0x80)]).irq
-- These end the frame and drop the interrupt.
#guard [after raised 0xfffa, after raised 0xfffb, writes raised [(0x4014, 2)],
  writes raised [(0x2001, 0), (0x2001, 8)]].all fun s ↦ !s.irq && status s == 0
-- Turning the picture off only ends the frame.
#guard (writes raised [(0x2001, 0)]).irq && status (writes raised [(0x2001, 0)]) == 0x80
-- These do not.
#guard [after raised 0xfffc, writes raised [(0x2009, 0)], writes raised [(0x2001, 8)]].all
  fun s ↦ s.irq && status s == 0xc0
-- A reset turns the interrupt off and keeps the flag.
#guard !raised.softReset.irq && status raised.softReset == 0xc0

-- The clock edge after the last read still sees it. Three more without a read end the frame.
private def waited (cycles : Nat) : State :=
  (List.range cycles).foldl (fun s _ ↦ s.tick) (raised.ppuFetch 0x2000).2
#guard status (waited 3) == 0xc0 && status (waited 4) == 0x80

-- Modes 0 and 1 take the CPU's writes to extended RAM only during the picture.
#guard (writes (draw (frame [(0x5104, 0)]) 1) [(0x5c07, 9)]).inner[7]! == 9
#guard (writes (draw (frame []) 1) [(0x5c07, 9)]).inner[7]! == 0

/-- The bytes that the PPU gets on line `y`. -/
private def bytesOf (s : State) (y : Nat) : List UInt8 := (feed (draw s y) (lineReads y)).2
/-- The four bytes of tile `t`, which this line fetches if `t` is 2 to 33. -/
private def tileOf (bytes : List UInt8) (t : Nat) : List UInt8 := (bytes.drop (4 * (t - 2))).take 4

-- Sprites of 16 lines take their patterns from $5120 to $5127, the background from the others.
private def tallLine : List UInt8 :=
  bytesOf (writes (twoSets 0x20 false) [(0x2001, 0x1e)]) 3
#guard (tileOf tallLine 2).drop 2 == [0x60, 0x60]
#guard (tileOf tallLine 33).drop 2 == [0x60, 0x60]
#guard (tallLine.drop 128).take 4 == [0, 0, 0x44, 0x44]
#guard (tallLine.drop 156).take 4 == [0, 0, 0x44, 0x44]
#guard (tallLine.drop 162).take 2 == [0x60, 0x60]
#guard (tileOf (bytesOf (writes (twoSets 0 false) [(0x2001, 0x1e)]) 3) 2).drop 2 == [0x40, 0x40]

-- Extended attributes give tile 5 of row 0 palette 3 and the 4 KiB bank 9.
private def extendedFrame (more : List (Nat × UInt8)) : State :=
  frame ([(0x5104, 2), (0x5c05, 0xc9), (0x5104, 1)] ++ more) patterns
private def extended (more : List (Nat × UInt8)) : List UInt8 := bytesOf (extendedFrame more) 3
#guard tileOf (extended []) 5 == [0, 0xff, 36, 36]
#guard tileOf (extended []) 6 == [0, 0, 0, 0]
-- They win over the fill color, but not over the fill tile.
#guard tileOf (extended [(0x5106, 7), (0x5105, 0xff)]) 5 == [7, 0xff, 36, 36]
-- $5130 extends the bank at once. Mark the same byte of bank 9 after 512 KiB.
private def marked (high : UInt8) : List UInt8 :=
  let s := extendedFrame [(0x5130, high)]
  tileOf (bytesOf { s with chrRom := s.chrRom.set! (0x89 * 4096 + 0x13) 0xee } 3) 5
#guard marked 2 == [0, 0xff, 0xee, 36] && marked 0 == [0, 0xff, 36, 36]
-- Mode 0 and a chip that saw rendering end leave the tile alone.
#guard tileOf (extended [(0x5104, 0)]) 5 == [0, 0, 0, 0]
#guard tileOf (extended [(0x2001, 0)]) 5 == [0, 0, 0, 0]

/-- Extended RAM holds its row number in every name and palette 1 in every color. -/
private def splitLine (mode scroll : UInt8) (y : Nat) : List UInt8 :=
  let names := (List.range 960).map fun i ↦ (0x5c00 + i, (i / 32).toUInt8)
  let colors := (List.range 64).map fun i ↦ (0x5fc0 + i, (0x55 : UInt8))
  bytesOf (frame ((0x5104, 2) :: names ++ colors
    ++ [(0x5104, 0), (0x5200, mode), (0x5201, scroll), (0x5202, 2)])) y

-- Four tiles on the left. Line 3 with a scroll of 16 lines shows row 2 from 4 KiB bank 2.
#guard tileOf (splitLine 0x84 16 3) 3 == [2, 0x55, 8, 8]
#guard tileOf (splitLine 0x84 16 3) 4 == [0, 0, 0, 0]
-- The same border on the right, and no split without bit 7.
#guard tileOf (splitLine 0xc4 16 3) 3 == [0, 0, 0, 0]
#guard tileOf (splitLine 0xc4 16 3) 4 == [2, 0x55, 8, 8]
#guard tileOf (splitLine 0x04 16 3) 3 == [0, 0, 0, 0]
-- The region wraps after line 239, and tiles 0 and 1 belong to the next line.
#guard (tileOf (splitLine 0x84 232 7) 3)[0]! == 29
#guard (tileOf (splitLine 0x84 232 8) 3)[0]! == 0
#guard ((splitLine 0x84 232 7).drop 160).take 1 == [0]

end Lemurs.NES.Boards.MMC5Tests
