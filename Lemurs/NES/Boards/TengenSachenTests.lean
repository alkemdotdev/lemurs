import Lemurs.NES.Boards.Probe

/-! # Tests for the Tengen, AVE, Sachen and TXC boards -/
namespace Lemurs.NES.Boards.Probe

/-- A 128 KiB program in 32 KiB banks and 8 KiB pattern banks, as a pair. -/
private def banks32 (s : State) : Nat × Nat :=
  ((prgBanks s 32).head!, (chrBanks s).head! / 8)

/-- A CPU read with $ff on the open bus. -/
private def readAt (s : State) (addr : Nat) : UInt8 := (s.cpuFetch addr 0xff).1

/-! ## RAMBO-1 -/

private def tengen (accesses : List (Nat × UInt8)) (mapper : Nat := 64) : State :=
  writes (plug mapper 0 { chr := 256 }) accesses

private def tengenBanks (select : UInt8) : List (Nat × UInt8) :=
  ([(0, 0x11), (1, 0x21), (2, 0x31), (3, 0x32), (4, 0x33), (5, 0x34), (6, 3), (7, 4), (8, 0x41),
    (9, 0x42), (15, 5)] : List (UInt8 × UInt8)).flatMap
    (fun (i, v) ↦ [(0x8000, i), (0x8001, v)]) ++ [(0x8000, select)]

#guard prgBanks (tengen []) == [31, 31, 31, 31]
#guard prgBanks (tengen (tengenBanks 0)) == [3, 4, 5, 31]
#guard prgBanks (tengen (tengenBanks 0x40)) == [5, 4, 3, 31]
-- Two banks of 2 KiB ignore the low bit. Bit 5 splits them.
#guard chrBanks (tengen (tengenBanks 0)) == [0x10, 0x11, 0x20, 0x21, 0x31, 0x32, 0x33, 0x34]
#guard chrBanks (tengen (tengenBanks 0x20)) == [0x11, 0x41, 0x21, 0x42, 0x31, 0x32, 0x33, 0x34]
#guard chrBanks (tengen (tengenBanks 0xa0)) == [0x31, 0x32, 0x33, 0x34, 0x11, 0x41, 0x21, 0x42]
#guard namePages (tengen [(0xa000, 0)]) == [0, 1, 0, 1]
#guard namePages (tengen [(0xa000, 1)]) == [0, 0, 1, 1]
#guard namePages (tengen [(0xa001, 1)]) == [0, 1, 0, 1]
#guard cpuAt (plug 64 0 { work := 0 }) 0x6000 == none

-- Alien Syndrome picks a name table with bit 7 of each bank at $0000.
#guard namePages (tengen (mapper := 158)
  [(0x8000, 0), (0x8001, 0x80), (0x8000, 1), (0x8001, 0x7f)]) == [1, 1, 0, 0]
#guard namePages (tengen (mapper := 158)
  [(0x8000, 0x82), (0x8001, 0x80), (0x8000, 0x85), (0x8001, 0x80)]) == [1, 0, 0, 1]
#guard namePages (tengen (mapper := 158) [(0x8000, 0x22), (0x8001, 0x80), (0xa000, 1)])
  == [0, 0, 0, 0]

-- The chip holds the pin from power-on until a write to $E000.
#guard (tengen []).irq
#guard !(tengen [(0xe000, 0)]).irq

/-- Cycles until the interrupt in cycle mode. The first is the write's own. -/
private def cycleMode (latch : UInt8) : State :=
  tengen [(0xe000, 0), (0xc000, latch), (0xc001, 1), (0xe001, 0)]

-- The counter loads after 5 cycles and falls every 4. The pin follows 1 later.
#guard cyclesToIrq (cycleMode 0) == some (1 + 5 + 1)
#guard cyclesToIrq (cycleMode 116) == some (1 + 5 + 4 * 116 + 1)
#guard cyclesToIrq (tengen [(0xe000, 0), (0xc000, 1), (0xc001, 1)]) == none
#guard cyclesToIrq (tengen [(0xe000, 0), (0xc000, 1), (0xc001, 0), (0xe001, 0)]) == none

private def ticks (s : State) (n : Nat) : State := (List.range n).foldl (fun s _ ↦ s.tick) s

-- After an interrupt the counter reloads, and the period is 4 (L + 1) cycles.
#guard
  let s := ticks (cycleMode 9) (1 + 5 + 4 * 9 + 1)
  s.irq && !(s.cpuWrite 0xe000 0).irq &&
    cyclesToIrq ((s.cpuWrite 0xe000 0).cpuWrite 0xe001 0) == some 40
-- Enabling again does not acknowledge.
#guard ((ticks (cycleMode 9) 43).cpuWrite 0xe001 0).irq

/-- Hold A12 low and then high for some CPU cycles. -/
private def line (s : State) (low high : Nat) : State :=
  ticks ((ticks (s.observe 0x0000 0) low).observe 0x1000 0) high

/-- Lines until the interrupt, counted from the rise after the writes. -/
private def linesToIrq (latch : UInt8) (before low : Nat) : Option Nat := Id.run do
  let mut s := line (tengen [(0xe000, 0)]) 20 20
  s := ticks (s.observe 0x0000 0) before
  s := writes s [(0xc000, latch), (0xc001, 0), (0xe001, 0)]
  for i in [1:300] do
    s := line s low 20
    if s.irq then return some i
  return none

-- A write after 16 low cycles skips the next rise. An earlier write does not.
#guard linesToIrq 5 16 93 == some (5 + 2)
#guard linesToIrq 5 15 93 == some (5 + 1)
-- Short gaps, as between two sprites, never count.
#guard linesToIrq 5 0 15 == none
#guard linesToIrq 5 0 16 == some (5 + 1)
-- The pin moves on the second fall of M2 after the rise.
#guard
  let s := tengen [(0xe000, 0), (0xc000, 0), (0xc001, 0), (0xe001, 0)]
  !(line s 16 1).irq && (line s 16 2).irq

/-! ## One latch -/

#guard banks32 (writes (plug 79) [(0x4100, 0xfd)]) == (1, 5)
#guard banks32 (writes (plug 79) [(0x5fff, 0x0a)]) == (1, 2)
-- Address bit 8 must be set, and the ROM does not reach the latch.
#guard banks32 (writes (plug 79) [(0x4200, 0xff), (0x6100, 0xff), (0x8100, 0xff)]) == (0, 0)
#guard banks32 (writes (plug 146) [(0x4100, 0x0b)]) == (1, 3)
#guard namePages (plug 79 0 { vertical := true }) == [0, 1, 0, 1]

-- MCPP PCCC, with the fourth pattern bit in bit 6.
#guard banks32 (writes (plug 113) [(0x4100, 0b01111010)]) == (7, 10)
#guard namePages (writes (plug 113) [(0x4100, 0x80)]) == [0, 1, 0, 1]
#guard namePages (writes (plug 113 0 { vertical := true }) [(0x4100, 0x7f)]) == [0, 0, 1, 1]

#guard banks32 (writes (plug 133) [(0x4120, 0xfe)]) == (1, 2)
#guard banks32 (writes (plug 145) [(0x4100, 0x80)]) == (0, 1)
#guard banks32 (writes (plug 145) [(0x4100, 0x7f)]) == (0, 0)

/-- A bus conflict with a byte that holds its KiB number, here 13 of 128. -/
private def conflicted (mapper : Nat) (addr : Nat) (v : UInt8) : Nat × Nat :=
  banks32 (writes (plug mapper) [(addr, v)])

#guard conflicted 148 0xb400 0xff == (1, 5)
#guard conflicted 148 0xb400 0x0a == (1, 0)
#guard conflicted 148 0x4100 0xff == (0, 0)
-- No bank number in this small image has bit 7, so the last one needs 256 KiB.
#guard conflicted 149 0xffff 0xff == (0, 0)
#guard
  let s := plug 149
  banks32 (writes { s with prg := ⟨Array.replicate 0x8000 0x80⟩ } [(0x8000, 0xff)]) == (0, 1)

#guard (prgBanks (writes (plug 39) [(0x8000, 6)]) 32).head! == 6
#guard cpuAt (plug 39) 0x6000 == some (.work, 0)

-- NROM answers $41xx with the inverted address. Two lines stay open.
#guard readAt (plug 143) 0x4100 == 0xff
#guard readAt (plug 143) 0x5f15 == 0xea
#guard ((plug 143).cpuFetch 0x4115 0x41).1 == 0x6a
#guard readAt (plug 143) 0x4015 == 0xff && readAt (plug 143) 0x4215 == 0xff

/-! ## Accumulator chips -/

-- Load 5, copy, and move the accumulator to the pins with any value.
#guard banks32 (writes (plug 132) [(0x4102, 5), (0x4100, 0)]) == (0, 0)
#guard banks32 (writes (plug 132) [(0x4102, 5), (0x4100, 0), (0x8000, 0)]) == (1, 1)
-- Increment 7 to 0, and keep S. Inverting flips S on the way out.
#guard readAt (writes (plug 132) [(0x4102, 0xf), (0x4100, 0)]) 0x4100 == 0xff
#guard readAt (writes (plug 132) [(0x4102, 0xf), (0x4100, 0), (0x4103, 1), (0x4100, 0)]) 0x4100
  == 0xf8
#guard readAt (writes (plug 132) [(0x4102, 0xd), (0x4101, 1), (0x4100, 0)]) 0x4100 == 0xf2
-- S reads back before the copy, and the other three bits do not.
#guard readAt (writes (plug 132) [(0x4102, 0xf)]) 0x4100 == 0xf8

-- Mapper 36 uses data bits 4 and 5 and a second latch.
#guard banks32 (writes (plug 36) [(0x4102, 0x20), (0x4100, 0), (0xffff, 0), (0x4200, 0xfb)])
  == (2, 11)
#guard banks32 (writes (plug 36) [(0x4102, 0x30), (0x4101, 0x10), (0x4100, 0), (0x4103, 0x10),
  (0x4100, 0), (0x8000, 0)]) == (1, 0)
#guard readAt (writes (plug 36) [(0x4102, 0x20), (0x4100, 0)]) 0x4100 == 0xef
#guard ((writes (plug 36) [(0x4102, 0x10), (0x4100, 0)]).cpuFetch 0x4100 0x41).1 == 0x51

-- The JV001 adds four bits. Its upper two pass through and read back inverted.
#guard banks32 (writes (plug 136) [(0x4102, 0x15), (0x4100, 0), (0x8000, 0)]) == (1, 5)
#guard readAt (writes (plug 136) [(0x4102, 0x1f), (0x4103, 0), (0x4100, 0), (0x4103, 1),
  (0x4100, 0)]) 0x4103 == 0xd0
#guard readAt (writes (plug 136) [(0x4102, 0x15), (0x4101, 1), (0x4100, 0)]) 0x4100 == 0xea
#guard banks32 (writes (plug 136) [(0x4102, 0x15), (0x4101, 1), (0x4100, 0), (0x8000, 0)]) == (1, 2)
#guard readAt (plug 136) 0x4200 == 0xff

-- Mapper 147 shifts the chip up by two data lines. P CCCC P from bit 7 down.
#guard banks32 (writes (plug 147) [(0x4102, 0b10110100), (0x4100, 0), (0x8000, 0)]) == (3, 6)
#guard banks32 (writes (plug 147) [(0x4102, 0b01001000), (0x4100, 0), (0x8000, 0)]) == (0, 9)
#guard ((writes (plug 147) [(0x4102, 0xa7), (0x4100, 0)]).cpuFetch 0x4100 0x42).1 == 0xa6
#guard ((writes (plug 147) [(0x4101, 1), (0x4102, 0xa7), (0x4100, 0)]).cpuFetch 0x4100 0).1 == 0xa4
#guard ((writes (plug 147) [(0x4101, 4), (0x4102, 0xa7), (0x4100, 0)]).cpuFetch 0x4100 0).1 == 0x58

-- Mapper 172 reverses the data lines and sets the mirroring with the output.
#guard banks32 (writes (plug 172) [(0x4102, 0x20), (0x4100, 0), (0x8000, 0)]) == (0, 1)
#guard banks32 (writes (plug 172) [(0x4102, 0x10), (0x4100, 0), (0x8000, 0)]) == (0, 2)
#guard readAt (writes (plug 172) [(0x4102, 0x0d), (0x4100, 0)]) 0x4100 == 0xcd
-- $0D is $2C inside the chip. One more gives $2D, which reads the same both ways.
#guard readAt (writes (plug 172) [(0x4102, 0x0d), (0x4100, 0), (0x4103, 0x20), (0x4100, 0)]) 0x4100
  == 0xed
#guard namePages (writes (plug 172) [(0x4101, 0x20)]) == [0, 0, 1, 1]
#guard namePages (writes (plug 172) [(0x4101, 0x20), (0x8000, 0)]) == [0, 1, 0, 1]

-- Mapper 173 takes CHR A14 from the inverter at once.
#guard banks32 (plug 173) == (0, 2)
#guard banks32 (writes (plug 173) [(0x4101, 1)]) == (0, 0)
#guard banks32 (writes (plug 173) [(0x4101, 0xff), (0x4102, 6), (0x4100, 0), (0x8000, 0)]) == (0, 1)
#guard banks32 (writes (plug 173) [(0x4102, 3), (0x4100, 0), (0x8000, 0)]) == (0, 7)
-- An 8 KiB chip turns off instead.
#guard chrBanks (writes (plug 173 0 { chr := 8 }) [(0x4101, 1)]) == List.replicate 8 999
#guard chrBanks (plug 173 0 { chr := 8 }) == [0, 1, 2, 3, 4, 5, 6, 7]

/-! ## Register files -/

private def file (mapper : Nat) (values : List (UInt8 × UInt8)) (image : Image := {}) : State :=
  writes (plug mapper 0 image) (values.flatMap fun (i, v) ↦ [(0x4100, i), (0x4101, v)])

-- Registers 0 to 3 with block 5 above them.
private def picks : List (UInt8 × UInt8) := [(0, 1), (1, 2), (2, 3), (3, 4), (4, 5)]

#guard chrBanks (file 138 picks) == [82, 83, 84, 85, 86, 87, 88, 89]
#guard chrBanks (file 141 picks { chr := 256 }) == [164, 165, 170, 171, 172, 173, 178, 179]
#guard chrBanks (file 135 picks { chr := 256 }) == chrBanks (file 141 picks { chr := 256 })
#guard chrBanks (file 139 [(0, 1), (1, 1), (2, 1), (3, 1), (4, 1)])
  == [72, 73, 74, 75, 76, 77, 78, 79]
-- Simple mode repeats register 0, but PPU lines still reach chips A and C.
#guard chrBanks (file 138 (picks ++ [(7, 1)])) == [82, 83, 82, 83, 82, 83, 82, 83]
#guard chrBanks (file 141 (picks ++ [(7, 1)]) { chr := 256 })
  == [164, 165, 166, 167, 164, 165, 166, 167]
#guard chrBanks (file 139 [(0, 2), (7, 1)]) == [16, 17, 18, 19, 20, 21, 22, 23]
#guard (prgBanks (file 138 [(5, 0xfb)]) 32).head! == 3
-- Q Boy has pattern RAM without banks.
#guard chrBanks (file 141 picks { chr := 0, chrRam := 8 }) == [0, 1, 2, 3, 4, 5, 6, 7]
#guard [0, 2, 4, 6, 3].map (fun m ↦ namePages (file 138 [(7, m)])) ==
  [[0, 1, 0, 1], [0, 0, 1, 1], [0, 1, 1, 1], [0, 0, 0, 0], [0, 1, 0, 1]]
-- Only address bits 14, 8 and 0 select a port.
#guard (prgBanks (writes (plug 138) [(0x7ffe, 5), (0x5f0f, 2)]) 32).head! == 2
#guard (prgBanks (writes (plug 138) [(0x4000, 5), (0x4201, 2), (0xc101, 2)]) 32).head! == 0

-- Variant D has its own upper bits and a fixed upper table.
#guard chrBanks (file 137 [(0, 1), (1, 2), (2, 3), (3, 4)] { chr := 32 })
  == [1, 2, 3, 4, 28, 29, 30, 31]
#guard chrBanks (file 137 [(0, 1), (1, 2), (2, 3), (3, 4), (4, 7), (6, 1)] { chr := 32 })
  == [1, 18, 19, 28, 28, 29, 30, 31]
#guard chrBanks (file 137 [(0, 1), (1, 2), (2, 3), (3, 4), (4, 2), (7, 1)] { chr := 32 })
  == [1, 1, 17, 1, 28, 29, 30, 31]
#guard [0, 2, 4, 6, 3].map (fun m ↦ namePages (file 137 [(7, m)])) ==
  [[0, 0, 1, 1], [0, 1, 0, 1], [0, 1, 1, 1], [0, 0, 0, 0], [0, 0, 1, 1]]

#guard banks32 (file 150 [(5, 2), (6, 1), (4, 1)]) == (2, 5)
#guard banks32 (file 150 [(5, 7), (6, 7)]) == (3, 3)
#guard [0, 2, 4, 6].map (fun m ↦ namePages (file 150 [(7, m)])) ==
  [[0, 0, 0, 1], [0, 0, 1, 1], [0, 1, 0, 1], [1, 1, 1, 1]]
-- All eight registers read back. Only $4101 answers.
#guard readAt (file 150 [(3, 5)]) 0x4101 == 0xfd
#guard ((file 150 [(3, 5)]).cpuFetch 0x4101 0x40).1 == 0x45
#guard readAt (file 150 [(3, 5)]) 0x4100 == 0xff && readAt (file 150 [(3, 5)]) 0x4201 == 0xff
-- Chess Academy writes register 2 and looks in register 6. With the pad set,
-- both numbers name the same register and D2 stays open.
#guard ((writes (file 150 [(6, 0), (2, 3)]) [(0x4100, 6)]).cpuFetch 0x4101 0x40).1 == 0x40
#guard ((writes (file 150 [(6, 0), (2, 3)] { switches := 1 }) [(0x4100, 6)]).cpuFetch 0x4101 0x40).1
  == 0x43
#guard banks32 (file 150 [(2, 1)]) == (0, 8)

-- The SA-020A has R2, R4 and both bits of R6 on CHR A13 to A16.
#guard banks32 (file 110 [(5, 1), (2, 1)]) == (1, 1)
#guard banks32 (file 110 [(4, 1)]) == (0, 2)
#guard banks32 (file 110 [(6, 2)]) == (0, 8)
#guard chrBanks (file 109 [(0, 1), (4, 1), (1, 2)] { chr := 32 }) == [1, 18, 0, 0, 28, 29, 30, 31]

end Lemurs.NES.Boards.Probe
