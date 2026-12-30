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

-- When a normal horizontal increment and a PPUDATA increment coincide, one
-- carry reaches coarse X. The independent fine Y counter also advances.
#guard
  let s := (cpuRead { tiles with dot := 3 } 0x2007).2
  ((5 : Nat).repeat tick s).v == 0x1001

end Lemurs.NES.PPU.TransferTests
