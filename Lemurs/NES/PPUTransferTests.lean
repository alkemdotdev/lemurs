import Lemurs.NES.Console

/-! Synthetic 2C02 bus tests. The overlap cases follow the pin ordering described in
https://github.com/100thCoin/AccuracyCoin/blob/725a87f0/AccuracyCoin.asm#L2574-L2657
and https://github.com/100thCoin/AccuracyCoin/blob/725a87f0/AccuracyCoin.asm#L13863-L13905.
The data values and positions here use blank development cartridges. -/
namespace Lemurs.NES.PPU.TransferTests

-- A read crossing the pre-render clear keeps D7 and the open bits. Both
-- CPU buses and the PPU latch retain the byte sampled by the CPU.
#guard
  let ppu : State := { cart := {}, scanline := 260, dot := 339, status := 0xe0, latch := 0x13 }
  let (value, s) := Console.cpuRead { ppu } 0x3ffa
  value == 0x93 && s.openBus == value && s.internalBus == value && s.ppu.latch == value &&
    s.ppu.dot == 1 && s.ppu.scanline == 261 && s.ppu.status == 0

-- A new overflow on the trailing dot first appears on the next CPU read.
#guard
  let ppu : State := { cart := {}, scanline := 3, dot := 127, mask := 8
                       pixels.used := 31, oamAddr := 31 }
  let (value, s) := Console.cpuRead { ppu } 0x2002
  value == 0 && s.ppu.status == 0x20 && (Console.cpuRead s 0x2002).1 == 0x20

private def tiles : State :=
  let cart := Cartridge.ppuWrite {} 0x2000 8
  let cart := Cartridge.ppuWrite cart 0x23c0 0xab
  let cart := Cartridge.ppuWrite cart 0x80 0x31
  let cart := Cartridge.ppuWrite cart 0xab 0xab
  { cart, mask := 8, buffer := 0x54 }

-- An even-dot refill shares the renderer's low bit plane fetch. The original
-- buffer is visible to the CPU and stays intact until the actual data dot.
#guard
  let (value, s) := cpuRead (tick tiles) 0x2007
  let before := (4 : Nat).repeat tick s
  let after := tick before
  value == 0x54 && before.dot == 5 && before.buffer == 0x54 && after.buffer == 0x31 &&
    after.pixels.pattern == 0x31 && after.v == 0x1001

-- One dot earlier the read strobe overlaps address latch enable. The attribute
-- byte feeds the low address latch and the resulting CHR read is self-consistent.
#guard
  let s := (5 : Nat).repeat tick (cpuRead tiles 0x3fff).2
  s.pixels.fetchAddr == 0xab && s.buffer == 0xab && (tick s).pixels.pattern == 0xab

-- A second PPUADDR write can replace A8..13 after AD0..7 were latched.
#guard
  let cart := Cartridge.ppuWrite {} 0x2b33 0xec
  let s : State := { cart, mask := 8, dot := 7, v := 0x2432, t := 0x2b00, w := true }
  let next := tick (tick (cpuWrite s 0x2006 0x99))
  next.v == 0x2b99 && next.pixels.fetchAddr == 0x2b33 && (tick next).pixels.tile == 0xec

-- The renderer latches the tile number, but it takes the pattern table and fine Y from the
-- registers when it fetches a pattern. Changing them in between mixes an old tile with a new
-- table or row. https://www.nesdev.org/wiki/PPU_signals
#guard
  let s := tick (tick tiles)
  let table := (3 : Nat).repeat tick (cpuWrite s 0x2000 0x10)
  let row := (3 : Nat).repeat tick (cpuWrite { s with t := 0x3021, w := true } 0x2006 0x21)
  [s.pixels.tile.toNat, table.pixels.fetchAddr, row.pixels.fetchAddr] == [8, 0x1080, 0x0083]

/-- The second write to $2006 takes effect two dots after it. -/
private def moveWhileDrawing (dot v target : Nat) : State :=
  tick (tick (cpuWrite { tiles with dot, v, t := target, w := true } 0x2006 target.toUInt8))

-- The renderer steps coarse X on every eighth dot, here from $05 to $06 and from $1f into the next
-- name table. Meeting that step, the lines of coarse X and its name table bit carry only the ones
-- that both values have. One dot earlier or later the copy is clean.
#guard [5, 6, 7].map (fun dot ↦ (moveWhileDrawing dot 0x2005 0x3513).v) == [0x3513, 0x3102, 0x3513]
#guard (moveWhileDrawing 6 0x2005 0x3513).t == 0x3102
#guard (moveWhileDrawing 6 0x201f 0x3513).v == 0x3500
-- Dot 256 also steps the vertical half, from fine Y 2 to 3.
#guard (moveWhileDrawing 254 0x2005 0x7513).v == 0x3002
-- No step, no conflict.
#guard (moveWhileDrawing 262 0x2005 0x3513).v == 0x3513
#guard (tick (tick (cpuWrite { tiles with mask := 0, dot := 6, v := 0x2005, t := 0x3513, w := true }
  0x2006 0x13))).v == 0x3513

/-- Write $2007 just after dot `dot` of a line that draws, and let the transfer finish. -/
private def storeWhileDrawing (dot v : Nat) : State :=
  (5 : Nat).repeat tick (cpuWrite { tiles with dot, v } 0x2007 0x77)

-- The strobe falls into the fetch that runs four dots later. From dot 1 on, the PPU fetches a name,
-- an attribute and the two planes of a pattern, two dots each. After dot 8 it is the next tile's turn.
private def storedAt (dot : Nat) : List Nat :=
  let s := storeWhileDrawing dot 0x2155
  [0x2155, 0x23d5, 0x0002, 0x000a, 0x2156].filter (Cartridge.ppuRead s.cart · == 0x77)
#guard [1, 2, 3, 4, 5, 6, 7, 8].map storedAt ==
  [[0x0002], [0x0002], [0x000a], [0x000a], [0x2156], [0x2156], [0x23d5], [0x23d5]]
-- The palette is not on that bus, wherever `v` points.
#guard [1, 2, 3, 4, 5, 6, 7, 8].all fun dot ↦
  (storeWhileDrawing dot 0x3f09).palette == tiles.palette
-- The same write in blanking goes where `v` points, at once.
#guard (cpuWrite { tiles with mask := 0, v := 0x3f09 } 0x2007 0x77).palette[9]! == 0x37
-- If the chip stops drawing before the strobe, `v` is back on the bus.
#guard
  let s := { cpuWrite { tiles with dot := 3, v := 0x3f09 } 0x2007 0x77 with mask := 0 }
  ((5 : Nat).repeat tick s).palette[9]! == 0x37 && ((5 : Nat).repeat tick s).v == 0x3f0a
-- `v` takes the odd step of a read.
#guard ((5 : Nat).repeat tick (cpuWrite { tiles with dot := 3 } 0x2007 0x77)).v == 0x1001

-- When a normal horizontal increment and a PPUDATA increment coincide, one
-- carry reaches coarse X. The independent fine Y counter also advances.
#guard
  let s := (cpuRead { tiles with dot := 3 } 0x2007).2
  ((5 : Nat).repeat tick s).v == 0x1001

end Lemurs.NES.PPU.TransferTests
