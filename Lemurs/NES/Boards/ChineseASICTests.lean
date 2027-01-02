import Lemurs.NES.Boards.Probe

/-!
# J.Y. Company, Waixing, Nanjing, Cony and Subor boards against their pages

Each block takes its bank numbers from the page that the board names. Where no
image exercises a submapper, these checks are the only evidence for it.
-/
namespace Lemurs.NES.Boards.Probe

private def read (s : State) (addr : Nat) (openBus : UInt8 := 0) : UInt8 :=
  (s.cpuFetch addr openBus).1

/-- The PPU fetches a byte, which can move a latch. -/
private def fetch (s : State) (addr : Nat) : State := (s.ppuFetch addr).2

/-- Present PPU addresses one after another. -/
private def present (s : State) (addrs : List Nat) : State :=
  addrs.foldl (fun s a ↦ s.observe a 0) s

/-- How many of these steps raise the interrupt pin, or `none` within `limit`. -/
private def stepsToIrq (s : State) (step : State → State) (limit : Nat := 600) : Option Nat :=
  (List.range limit).foldl (init := ((none : Option Nat), s)) (fun (found, s) i ↦
    if found.isSome then (found, s) else
      let s := step s
      (if s.irq then some (i + 1) else none, s)) |>.1

/-- Pattern memory keeps a byte that the PPU writes. -/
private def keepsPatterns (s : State) : Bool := (s.ppuWrite 0x10 0xa5).ppuRead 0x10 == 0xa5

private def large : Image := { prg := 2048, chr := 2048, work := 32 }
private def ramOnly : Image := { prg := 1024, chr := 0, chrRam := 8 }

/-! ## J.Y. Company ASIC -/

private def jy (mapper : Nat) (accesses : List (Nat × UInt8)) : State :=
  writes (plug mapper 0 large) accesses

private def jyBanks : List (Nat × UInt8) := [(0x8000, 1), (0x8001, 2), (0x8002, 3), (0x8003, 4)]

-- $D000 bits 0 and 1 choose 32, 16 or 8 KiB. Bit 2 unlocks the last bank.
#guard prgBanks (jy 209 (jyBanks ++ [(0xd000, 4)])) == [16, 17, 18, 19]
#guard prgBanks (jy 209 (jyBanks ++ [(0xd000, 0)])) == [60, 61, 62, 63]
#guard prgBanks (jy 209 (jyBanks ++ [(0xd000, 5)])) == [4, 5, 8, 9]
#guard prgBanks (jy 209 (jyBanks ++ [(0xd000, 1)])) == [4, 5, 62, 63]
#guard prgBanks (jy 209 (jyBanks ++ [(0xd000, 6)])) == [1, 2, 3, 4]
#guard prgBanks (jy 209 (jyBanks ++ [(0xd000, 2)])) == [1, 2, 3, 63]
-- Mode 3 reverses bits 0 to 6.
#guard prgBanks (jy 209 [(0x8000, 2), (0x8001, 0x40), (0x8002, 0x20), (0x8003, 0x10), (0xd000, 7)])
  == [0x20, 1, 2, 4]
-- A11 has to be low, and $8004 mirrors $8000.
#guard prgBanks (jy 209 (jyBanks ++ [(0xd000, 6), (0x8800, 9), (0x8004, 7)])) == [7, 2, 3, 4]
-- $D003 bits 1 and 2 select 512 KiB. Bank bit 6 stays inside.
#guard prgBanks (jy 209 [(0x8000, 0x41), (0xd000, 2), (0xd003, 4)]) == [129, 128, 128, 191]

-- $6000 shows work RAM, or the bank of $8003 filled up with ones.
#guard cpuAt (jy 209 jyBanks) 0x6000 == some (.work, 0)
#guard cpuAt (writes (plug 209 0 { large with work := 0 }) jyBanks) 0x6000 == none
#guard cpuAt (jy 209 (jyBanks ++ [(0xd000, 0x82)])) 0x6000 == some (.prg, 8 * 4)
#guard cpuAt (jy 209 (jyBanks ++ [(0xd000, 0x81)])) 0x6000 == some (.prg, 8 * 9)
#guard cpuAt (jy 209 (jyBanks ++ [(0xd000, 0x80)])) 0x6000 == some (.prg, 8 * 19)

private def jyPatterns : List (Nat × UInt8) :=
  (List.range 8).map fun i ↦ (0x9000 + i, (i + 1).toUInt8)

#guard chrBanks (jy 209 (jyPatterns ++ [(0xd000, 0)])) == [8, 9, 10, 11, 12, 13, 14, 15]
#guard chrBanks (jy 209 (jyPatterns ++ [(0xd000, 8)])) == [4, 5, 6, 7, 20, 21, 22, 23]
#guard chrBanks (jy 209 (jyPatterns ++ [(0xd000, 0x10)])) == [2, 3, 6, 7, 10, 11, 14, 15]
#guard chrBanks (jy 209 (jyPatterns ++ [(0xd000, 0x18)])) == [1, 2, 3, 4, 5, 6, 7, 8]
-- $A000 holds the high byte. $D003 masks to 256 KiB with bit 0 as A18, or to 512 KiB.
#guard (chrBanks (jy 209 [(0x9000, 5), (0xa000, 1), (0xd000, 0x18), (0xd003, 0)])).head! == 5
#guard (chrBanks (jy 209 [(0x9000, 5), (0xa000, 1), (0xd000, 0x18), (0xd003, 0x20)])).head! == 0x105
#guard (chrBanks (jy 209 [(0x9000, 5), (0xa000, 1), (0xd000, 0x18), (0xd003, 0x21)])).head! == 0x105
#guard (chrBanks (jy 209 [(0x9000, 5), (0xd000, 0x18), (0xd003, 1)])).head! == 0x105
#guard (chrBanks (jy 209 [(0x9000, 5), (0xd000, 0x18), (0xd003, 0x10)])).head! == 0x405

-- The latch mode of $D003 bit 7 follows tiles $FD and $FE, as on the MMC4.
private def jyLatched (mode : UInt8) : State :=
  jy 209 (jyPatterns ++ [(0xd000, 8), (0xd003, mode)])
#guard chrBanks (jyLatched 0x80) == [4, 5, 6, 7, 20, 21, 22, 23]
#guard chrBanks (fetch (jyLatched 0x80) 0x0fe8) == [12, 13, 14, 15, 20, 21, 22, 23]
#guard chrBanks (fetch (jyLatched 0x80) 0x1fef) == [4, 5, 6, 7, 28, 29, 30, 31]
#guard chrBanks (fetch (fetch (jyLatched 0x80) 0x0fe8) 0x0fdf) == [4, 5, 6, 7, 20, 21, 22, 23]
#guard chrBanks (fetch (jyLatched 0x80) 0x0ff0) == [4, 5, 6, 7, 20, 21, 22, 23]
#guard chrBanks (fetch (jyLatched 0) 0x0fe8) == [4, 5, 6, 7, 20, 21, 22, 23]

#guard [0, 1, 2, 3].map (fun m ↦ namePages (jy 90 [(0xd001, m)])) ==
  [[0, 1, 0, 1], [0, 0, 1, 1], [0, 0, 0, 0], [1, 1, 1, 1]]
-- $D001 bit 3 takes a page from each of $B000 to $B003. A jumper blocks it on mapper 90.
private def jyPages : List (Nat × UInt8) := [(0xb000, 1), (0xb003, 0x81), (0xd001, 8)]
#guard [35, 209, 211].map (fun m ↦ namePages (jy m jyPages)) == List.replicate 3 [1, 0, 0, 1]
#guard namePages (jy 90 jyPages) == [0, 1, 0, 1]
-- $D000 bit 5 reads name tables from the pattern ROM, all of them with bit 6.
#guard [0x2000, 0x2400].map (ppuAt (jy 209 [(0xb000, 5), (0xb004, 1), (0xd000, 0x60), (0xd003, 0x20)]))
  == [some (.chr, 0x105), some (.chr, 0)]
-- Otherwise bit 7 of the page has to differ from bit 7 of $D002.
private def jyMixed (compare : UInt8) : State :=
  jy 209 [(0xb000, 0x85), (0xb001, 1), (0xd000, 0x20), (0xd002, compare)]
#guard [0x2000, 0x2400].map (ppuAt (jyMixed 0)) == [some (.chr, 0x85), some (.names, 1)]
#guard [0x2000, 0x2400].map (ppuAt (jyMixed 0x80)) == [some (.names, 1), some (.chr, 1)]
#guard ppuAt (jy 90 [(0xb000, 0x85), (0xd000, 0x20)]) 0x2000 == some (.names, 0)
-- $D002 bit 6 lets the PPU write pattern RAM.
#guard [0, 0x40].map (fun w ↦ keepsPatterns (writes (plug 209 0 ramOnly) [(0xd002, w)])) ==
  [false, true]

-- 200 × 100 = $4E20. The sum of 200 and 100 wraps to 44.
private def jyMath : State := jy 90 [(0x5800, 200), (0x5801, 100), (0x5802, 200), (0x5802, 100)]
#guard [0x5800, 0x5801, 0x5802, 0x5803].map (read jyMath) == [0x20, 0x4e, 44, 0]
#guard [0x5802, 0x5803].map (read (jyMath.cpuWrite 0x5803 7)) == [0, 7]
#guard [0x5000, 0x5400, 0x5c00, 0x5001].map
  (read (plug 90 0 { large with switches := 2 }) · 0x5f) == [0x9f, 0x9f, 0x9f, 0x5f]

/-- Count up from $FE with a prescaler of 8 clocks. -/
private def jyTimer (mode : UInt8) : State :=
  jy 90 [(0xc002, 0), (0xc001, mode), (0xc005, 0xfe), (0xc003, 0)]
#guard cyclesToIrq (jyTimer 0x44) == some 16
#guard cyclesToIrq (jyTimer 0x40) == some 512
-- Down from 1. The prescaler starts at 0 and wraps on the first clock.
#guard cyclesToIrq (jy 90 [(0xc001, 0x84), (0xc005, 1), (0xc000, 1)]) == some 9
-- $C006 inverts the counter's bits on their way in. A11 does not matter here.
#guard cyclesToIrq (jy 90 [(0xc801, 0x44), (0xc806, 0xff), (0xc805, 1), (0xc804, 0xff), (0xc803, 0)])
  == some 16
#guard [0x04, 0xc4].map (fun m ↦ cyclesToIrq (jyTimer m)) == [none, none]
#guard cyclesToIrq ((jyTimer 0x44).cpuWrite 0xc000 0) == none
-- Each source ignores the clocks of the others.
#guard stepsToIrq (jyTimer 0x45) (a12Rise · 0) == some 16
#guard stepsToIrq (jyTimer 0x46) (fetch · 0x2000) == some 16
#guard stepsToIrq (jyTimer 0x47) (·.cpuWrite 0x2003 0) == some 16
#guard [0x45, 0x46, 0x47].map (fun m ↦ cyclesToIrq (jyTimer m)) == [none, none, none]
#guard stepsToIrq (jyTimer 0x44) (a12Rise · 0) == none
-- Measured on the chip with PPU reads as the clock. $105 reads pass without an interrupt and the
-- next one raises it, in both directions. https://forums.nesdev.org/viewtopic.php?t=19017
#guard [(0x82, 1, 5), (0x42, 0xfe, 0xfa)].map (fun (mode, counter, prescaler) ↦
    stepsToIrq (jy 90 [(0xc006, 0), (0xc002, 0), (0xc003, 0), (0xc001, mode), (0xc005, counter),
      (0xc004, prescaler)]) (fetch · 0x2000)) == [some 0x106, some 0x106]
-- Disabling acknowledges.
#guard ((jyTimer 0x44).tick.tick.tick.tick.tick.tick.tick.tick.tick.tick.tick.tick.tick.tick.tick.tick
  |> fun s ↦ [s.irq, (s.cpuWrite 0xc002 0).irq]) == [true, false]

/-! ## Mapper 176 -/

private def w176 (submapper : Nat) (accesses : List (Nat × UInt8)) (image : Image := large) :
    State := writes (plug 176 submapper image) accesses

private def mmc3Banks : List (Nat × UInt8) := [(0x8000, 6), (0x8001, 0x45), (0x8000, 7), (0x8001, 0x46)]

-- The MMC3 drives 6 bits on most boards and 8 on submappers 1 and 3.
#guard [0, 2, 4, 5].map (fun n ↦ prgBanks (w176 n mmc3Banks)) == List.replicate 4 [5, 6, 62, 63]
#guard [1, 3].map (fun n ↦ prgBanks (w176 n mmc3Banks)) == List.replicate 2 [0x45, 0x46, 254, 255]
-- $5FF0 chooses the size of the outer bank and $5FF1 its number.
private def outer (mode bank : UInt8) : List (Nat × UInt8) :=
  mmc3Banks ++ [(0x5ff0, mode), (0x5ff1, bank)]
#guard [0, 1, 2].map (fun m ↦ prgBanks (w176 0 (outer m 0x7f))) ==
  [[0xc5, 0xc6, 0xfe, 0xff], [0xe5, 0xe6, 0xfe, 0xff], [0xf5, 0xf6, 0xfe, 0xff]]
-- Modes 3, 4 and 5 are NROM-128, NROM-256 and UNROM. A write to ROM sets the latch.
#guard [3, 4].map (fun m ↦ prgBanks (w176 0 (outer m 0x13))) ==
  [[38, 39, 38, 39], [36, 37, 38, 39]]
#guard prgBanks (w176 0 (outer 5 0x13 ++ [(0x9ff2, 3)])) == [0x26, 0x27, 0x2e, 0x2f]
-- Two images with submapper 1 select mode 7 and go on in the last bank of the MMC3 layout.
#guard prgBanks (w176 1 [(0x5ff0, 0x27)]) == [0, 1, 254, 255]
-- A4 chooses the register at pad setting 0, and A5 at setting 1.
#guard prgBanks (w176 0 (mmc3Banks ++ [(0x5001, 0x20)])) == [5, 6, 62, 63]
#guard prgBanks (w176 0 (mmc3Banks ++ [(0x5011, 0x20)])) == [0x45, 0x46, 0x7e, 0x7f]
#guard prgBanks (w176 0 (mmc3Banks ++ [(0x5011, 0x20)]) { large with switches := 1 }) == [5, 6, 62, 63]

-- High program lines: $5xx0 and $5xx2, $5xx5, $5xx2 and $4800.
private def huge : Image := { large with prg := 16384 }
#guard (prgBanks (w176 2 [(0x5ff0, 8)] huge)).head! == 0x100
#guard (prgBanks (w176 2 [(0x5ff0, 0x80)] huge)).head! == 0x200
#guard (prgBanks (w176 2 [(0x5ff2, 0x40)] huge)).head! == 0x400
#guard (prgBanks (w176 3 [(0x5ff5, 3)] huge)).head! == 0x300
#guard (prgBanks (w176 3 [(0x5ff5, 3)] huge)).getLast! == 0x3ff
#guard (prgBanks (w176 4 [(0x5ff2, 0x80)] huge)).head! == 0x100
#guard prgBanks (w176 5 [(0x4800, 3), (0x5ff1, 0x20)] huge) == [0xc0, 0xc1, 0xfe, 0xff]
#guard prgBanks (w176 0 [(0x4800, 3), (0x5ff5, 3)] huge) == [0, 1, 62, 63]

-- Patterns: 256 KiB or 128 KiB around the MMC3, or lines A10 to A12 straight from the PPU.
#guard chrBanks (w176 0 []) == [0, 1, 2, 3, 4, 5, 6, 7]
#guard (chrBanks (w176 0 [(0x8000, 2), (0x8001, 0x84), (0x5ff2, 0x30)]))[4]! == 0x184
#guard (chrBanks (w176 0 [(0x8000, 2), (0x8001, 0x84), (0x5ff2, 0x30), (0x5ff0, 0x10)]))[4]! == 0x184
#guard (chrBanks (w176 0 [(0x8000, 2), (0x8001, 0x04), (0x5ff2, 0x30), (0x5ff0, 0x10)]))[4]! == 0x184
#guard chrBanks (w176 0 [(0x5ff0, 0x40), (0x5ff2, 5), (0x8003, 3)]) == (List.range 8).map (· + 40)
#guard (chrBanks (w176 3 [(0x5ff6, 1)] { large with chr := 4096 })).head! == 2048
-- Only submapper 1 lets the latch replace the low bits, unless $5xx0 bit 5 is set.
#guard [0x40, 0x50, 0x60].map (fun m ↦
  (chrBanks (w176 1 [(0x5ff0, m), (0x5ff2, 4), (0x8003, 3)])).head!) == [56, 40, 32]

-- Extended mode adds banks $8 to $B and frees the last two program windows.
private def extended (submapper : Nat) (mode : UInt8) : State :=
  w176 submapper ((0x5ff3, mode) :: (List.range 12).flatMap fun i ↦
    [(0x8000, i.toUInt8), (0x8001, (0x20 + i).toUInt8)])
#guard [1, 2].map (fun n ↦ prgBanks (extended n 2)) == List.replicate 2 [0x26, 0x27, 0x28, 0x29]
#guard [1, 2].map (fun n ↦ chrBanks (extended n 2)) ==
  List.replicate 2 [0x20, 0x2a, 0x21, 0x2b, 0x22, 0x23, 0x24, 0x25]
#guard prgBanks (w176 1 [(0x5ff3, 2)]) == [0, 1, 254, 255]
-- Without it, and always on submapper 0, indexes $8 to $B write banks 0 to 3 once more.
#guard [extended 1 0x44, extended 0 2].map chrBanks ==
  List.replicate 2 [0x28, 0x29, 0x28, 0x29, 0x2a, 0x2b, 0x24, 0x25]

-- $5xx0 bit 5 shows pattern RAM only on a board that has both kinds.
private def mixed : Image := { large with chrRam := 8 }
#guard ppuAt (w176 0 [(0x5ff0, 0x20)] mixed) 0x400 == some (.chrRam, 1)
#guard ppuAt (w176 0 [(0x5ff0, 0x20)]) 0x400 == some (.chr, 1)
#guard ppuAt (w176 0 [] mixed) 0x400 == some (.chr, 1)
-- On submapper 2, $A001 bits 2 and 5 do it, and only for the first 8 KiB.
private def waixing (accesses : List (Nat × UInt8)) : State := w176 2 accesses mixed
#guard [0x0000, 0x1000].map (ppuAt (waixing [(0xa001, 0xe4), (0x8000, 2), (0x8001, 8)])) ==
  [some (.chrRam, 0), some (.chr, 8)]
#guard ppuAt (waixing [(0xa001, 0x84)]) 0 == some (.chr, 0)

-- The RAM register starts at 0. Bit 5 turns on banks and the window at $5000.
#guard cpuAt (waixing []) 0x6000 == none
#guard cpuAt (waixing [(0xa001, 0x83)]) 0x6000 == some (.work, 0)
#guard cpuAt (waixing [(0xa001, 0xe3)]) 0x6000 == some (.work, 24)
#guard cpuAt (waixing [(0xa001, 0xe3)]) 0x5000 == none
#guard cpuAt (waixing [(0xa001, 0xa1)]) 0x5000 == some (.work, 20)
#guard cpuAt (w176 0 []) 0x6000 == some (.work, 0)
-- While RAM answers at $5000, the outer bank registers sleep and $7000 sees the bytes later.
private def copyProtection : State :=
  waixing [(0xa001, 0xa1), (0x5010, 3), (0x5013, 0x77), (0xa001, 0xe2)]
#guard [0x7010, 0x7013].map (read copyProtection) == [3, 0x77]
#guard prgBanks copyProtection == [0, 1, 62, 63]

-- Submapper 2 swaps $46 and $47. Banks 6 and 7 then hold each other's numbers.
#guard prgBanks (waixing [(0x8000, 0x46), (0x8001, 5)]) == [62, 5, 0, 63]
#guard prgBanks (w176 0 [(0x8000, 0x46), (0x8001, 5)]) == [62, 1, 5, 63]
#guard prgBanks (waixing [(0x8000, 6), (0x8001, 5)]) == [5, 1, 62, 63]

-- $A000 starts at 0, side by side. One page alone needs submapper 2 and $A001 bit 5.
#guard [0, 1].map (fun m ↦ namePages (w176 0 [(0xa000, m)])) == [[0, 1, 0, 1], [0, 0, 1, 1]]
#guard [2, 3].map (fun m ↦ namePages (waixing [(0xa001, 0xe0), (0xa000, m)])) ==
  [[0, 0, 0, 0], [1, 1, 1, 1]]
#guard namePages (waixing [(0xa000, 3)]) == [0, 0, 1, 1]
-- A1 has to be low: $9FFF is not the bank register.
#guard prgBanks (w176 0 [(0x8000, 6), (0x9fff, 9), (0x9ffd, 8)]) == [8, 1, 62, 63]
#guard stepsToIrq (w176 0 [(0xc000, 3), (0xc001, 0), (0xe001, 0)])
  (fun s ↦ a12Rise s 100) 9 == some 4

/-! ## Nanjing and Waixing at $5000 -/

private def rom2M : Image := { ramOnly with prg := 2048 }
private def bank32 (s : State) : Nat := (prgBanks s).head! / 4

-- Mapper 162 boots in bank 2. The page's table gives lines A16 and A15 for each mode.
#guard bank32 (plug 162 0 rom2M) == 2
private def fs304 (mode low alternative : UInt8) : Nat :=
  bank32 (writes (plug 162 0 rom2M) [(0x5300, mode), (0x5000, low), (0x5100, alternative)])
#guard [fs304 0 0 2, fs304 0 3 0, fs304 1 0 0, fs304 1 0 2] == [3, 2, 3, 3]
#guard [fs304 4 2 0, fs304 4 1 2, fs304 5 1 2, fs304 5 2 2, fs304 7 0xd 0] == [2, 1, 1, 2, 13]
#guard bank32 (writes (plug 162 0 rom2M) [(0x5200, 1)]) == 18
#guard bank32 (writes (plug 162 0 rom2M) [(0x5400, 7), (0x5300, 4), (0x5000, 0xc)]) == 12
#guard bank32 (writes (plug 162 0 rom2M) [(0x5300, 4), (0x5000, 0xc)]).softReset == 2

-- Mapper 163 boots in bank 3. Mode bit 0 swaps the two low bits.
#guard bank32 (plug 163 0 rom2M) == 3
private def fc001 (accesses : List (Nat × UInt8)) (image : Image := rom2M) : State :=
  writes (plug 163 0 image) accesses
#guard bank32 (fc001 [(0x5000, 8)]) == 11
#guard bank32 (fc001 [(0x5300, 4), (0x5000, 9)]) == 9
#guard bank32 (fc001 [(0x5300, 5), (0x5000, 9)]) == 10
#guard bank32 (fc001 [(0x5300, 5), (0x5000, 9), (0x5200, 1)]) == 32 + 10
-- On 1 MiB both outputs reach A19.
#guard [1, 2].map (fun n ↦ bank32 (fc001 [(0x5300, 4), (0x5200, n)] ramOnly)) == [16, 16]
-- The feedback bit reads back inverted on D2, and $5101 flips it. A9 has to be low.
#guard read (fc001 []) 0x5500 == 4
#guard read (fc001 [(0x5100, 4)]) 0x5500 0xff == 0xfb
#guard [0, 1].map (fun e ↦ read (fc001 [(0x5100, 4), (0x5101, e)]) 0x5500) == [0, 4]
#guard read (fc001 [(0x5300, 1), (0x5100, 4), (0x5101, 2)]) 0x5500 == 4
#guard read (fc001 []) 0x5600 0x56 == 0x56

-- A9 at the last rise of A13 picks the half of pattern RAM for both pattern tables.
private def halves (mapper : Nat) (enable : UInt8) (addrs : List Nat) : List Nat :=
  let s := present (writes (plug mapper 0 rom2M) [(0x5000, enable)]) addrs
  [0x0000, 0x1000].map fun a ↦ match ppuAt s a with | some (_, kib) => kib | none => 999
#guard [162, 163].map (halves · 0x80 [0x0000, 0x2000, 0x23c0, 0x0010]) == [[0, 0], [0, 0]]
#guard [162, 163].map (halves · 0x80 [0x0000, 0x2200, 0x2000, 0x0010]) == [[4, 4], [4, 4]]
#guard [162, 163].map (halves · 0 [0x0000, 0x2200]) == [[0, 4], [0, 4]]

/-! ## Dongda -/

private def pec (accesses : List (Nat × UInt8)) : State := writes (plug 164 0 rom2M) accesses
#guard prgBanks (pec []) 16 == [0, 0, 0x1f, 0x1f]
#guard prgBanks (pec [(0x5000, 0x23)]) 16 == [0x13, 0x13, 0x1f, 0x1f]
#guard [0x43, 0x42].map (fun m ↦ (prgBanks (pec [(0x5000, m)]) 16).getLast!) == [0x1e, 0x1c]
#guard prgBanks (pec [(0x5000, 0x15), (0x5100, 1)]) 16 == [0x2a, 0x2a, 0x2b, 0x2b]
-- The UNROM mode forces vertical mirroring.
#guard [(0, 0), (0x10, 0), (0x10, 0x80)].map (fun (m, n) ↦ namePages (pec [(0x5000, m), (0x5300, n)]))
  == [[0, 1, 0, 1], [0, 0, 1, 1], [0, 1, 0, 1]]
-- Name table line A0 replaces pattern line A3, so both planes show the same byte.
private def onePlane (name : Nat) : List UInt8 :=
  let s := ((pec [(0x5000, 0)]).ppuWrite 0x0005 0x11 |>.ppuWrite 0x000d 0x22).cpuWrite 0x5000 0x80
  [0x0005, 0x000d].map (present s [0x0000, name]).ppuRead
#guard [onePlane 0x2000, onePlane 0x2001] == [[0x11, 0x11], [0x22, 0x22]]
-- The same lines lead a write astray. A0 and A9 of $2201 send $0005 to $100D.
#guard
  let s := (present (pec [(0x5000, 0x80)]) [0x0000, 0x2201]).ppuWrite 0x0005 0x33
  [0x0005, 0x100d].map (s.cpuWrite 0x5000 0).ppuRead == [0, 0x33]

/-- Send bits to the EEPROM, highest first. The clock rises once for each. -/
private def clockIn (s : State) (bits : List UInt8) : State :=
  bits.foldl (fun s b ↦ (s.cpuWrite 0x5200 (0x10 ||| b)).cpuWrite 0x5200 (0x14 ||| b)) s
private def command (s : State) (bits : List UInt8) : State :=
  clockIn (s.cpuWrite 0x5200 0) (1 :: bits)
-- Unlock, write $A5 to cell 3 and read it back. $5500 inverts the data on D2.
private def saved : State :=
  let s := command (plug 164 0 { rom2M with work := 2 }) [0, 0, 1, 1, 0, 0, 0, 0, 0, 0, 0]
  let s := command s ([0, 1, 0, 0, 0, 0, 0, 0, 0, 1, 1] ++ [1, 0, 1, 0, 0, 1, 0, 1])
  command s [1, 0, 0, 0, 0, 0, 0, 0, 0, 1, 1]
private def clockOut (s : State) : List UInt8 :=
  ((List.range 8).foldl (fun (s, out) _ ↦
    let s := clockIn s [0]
    (s, out ++ [read s 0x5500])) (s, [])).2
#guard clockOut saved == [0, 4, 0, 4, 4, 0, 4, 0]
-- An idle EEPROM answers 1.
#guard [read (pec []) 0x5500 0xff, read (pec []) 0x5400 0x54] == [0xfb, 0x54]
-- RAM of 2 KiB repeats four times. The EEPROM alone does not answer the CPU.
#guard [3, 1].map (fun kib ↦ [0x6000, 0x7800].map (cpuAt (plug 164 0 { rom2M with work := kib }))) ==
  [[some (.work, 0), some (.work, 0)], [none, none]]
-- The board has lines for 8 KiB, which an image can have next to the EEPROM.
#guard [0x6000, 0x6800, 0x7800].map (cpuAt (plug 164 0 { rom2M with work := 9 })) ==
  [some (.work, 0), some (.work, 2), some (.work, 6)]

/-! ## Subor, Racermate, Hengge and the other simple boards -/

private def latched (mapper submapper addr : Nat) (v : UInt8) (image : Image := ramOnly) : State :=
  writes (plug mapper submapper image) [(addr, v)]

-- Mapper 15: A0 and A1 choose NROM-256, UNROM, NROM-64 or NROM-128.
#guard [0x8000, 0x8001, 0x8003].map (fun a ↦ prgBanks (latched 15 0 a 5)) ==
  [[8, 9, 10, 11], [10, 11, 14, 15], [10, 11, 10, 11]]
#guard prgBanks (latched 15 0 0xfffe 0x85) == [11, 11, 11, 11]
#guard [0, 0x40].map (fun v ↦ namePages (latched 15 0 0x8000 v)) == [[0, 1, 0, 1], [0, 0, 1, 1]]
#guard prgBanks (latched 15 0 0x8002 0x85).softReset == [0, 1, 2, 3]
-- The real board has no work RAM and protects pattern RAM in modes 0 and 3.
#guard [0x8000, 0x8001, 0x8002, 0x8003].map (fun a ↦
  keepsPatterns (latched 15 0 a 0 { ramOnly with work := 0 })) == [false, true, true, false]
#guard keepsPatterns (latched 15 0 0x8000 0)
#guard read (plug 15) 0x6000 == 0

-- Mapper 167: registers 1 and 2 hold A19, 3 and 4 the other lines. Each pair is XORed.
private def subor (mapper : Nat) (mode : UInt8) : List Nat :=
  prgBanks (writes (plug mapper 0 ramOnly) [(0x8000, 0x10), (0xa000, mode), (0xc000, 0x1f), (0xe000, 0x05)]) 16
#guard [0, 4, 8, 0xc].map (subor 167) ==
  [[0x3a, 0x3a, 0x20, 0x20], [0x1f, 0x1f, 0x3a, 0x3a], [0x3b, 0x3b, 0x3a, 0x3a], [0x3b, 0x3b, 0x3a, 0x3a]]
#guard subor 167 0x10 == [0x1a, 0x1a, 0x20, 0x20]
#guard [0, 8].map (subor 166) == [[0x3a, 0x3a, 7, 7], [0x3a, 0x3a, 0x3b, 0x3b]]
#guard [0, 1].map (fun v ↦ namePages (latched 167 0 0x8000 v)) == [[0, 1, 0, 1], [0, 0, 1, 1]]

-- Mapper 168: 64 KiB of each memory. RAM banks 8 to 15 wait for bit 2 to fall.
private def bike (accesses : List (Nat × UInt8)) : State :=
  writes (plug 168 0 { prg := 64, chr := 0, chrRam := 64 }) accesses
#guard prgBanks (bike [(0x8000, 0x80)]) 16 == [2, 2, 3, 3]
#guard [0, 0x1000].map (ppuAt (bike [(0x8000, 7)])) == [some (.chrRam, 0), some (.chrRam, 28)]
#guard ppuAt (bike [(0x8000, 8)]) 0x1000 == none
#guard ppuAt (bike [(0xf080, 0xff), (0xf000, 0), (0xbfff, 8)]) 0x1000 == some (.chrRam, 32)
#guard ppuAt (bike [(0xf080, 0xfb), (0xf000, 0), (0xbfff, 8)]) 0x1000 == none
#guard cyclesToIrq (bike []) == some 1024
#guard cyclesToIrq (bike [(0xf080, 0xff)]) 5000 == none
#guard cyclesToIrq (bike [(0xf080, 0xff), (0xf000, 0)]) == some 1024
-- An old header cannot name 64 KiB of pattern RAM, which every board has.
#guard ((Cartridge.parse (⟨#[0x4e, 0x45, 0x53, 0x1a, 4, 0, 0x80, 0xa0] ++ Array.replicate (8 + 0x10000) 0⟩)
  ).toOption.map (·.chrRam.size)) == some 0x10000
-- The counter runs on and lets go of the pin after another 1,024 CPU cycles.
#guard ((List.range 2048).foldl (fun s _ ↦ s.tick) (bike [])).irq == false

-- A reset takes the chip back to its first banks and stops the counter.
#guard let s := w176 2 (mmc3Banks ++ [(0x8000, 0xc6), (0x5ff0, 0x44), (0x5ff1, 9), (0xa001, 0xe1)])
  (prgBanks s != [0, 1, 62, 63], prgBanks s.softReset) == (true, [0, 1, 62, 63])
#guard prgBanks (w176 1 [(0x5ff3, 2), (0x8000, 9), (0x8001, 3)]).softReset == [0, 1, 254, 255]
#guard stepsToIrq (w176 0 [(0xc000, 3), (0xc001, 0), (0xe001, 0)]).softReset (a12Rise · 0) == none
-- So do three boards with 32 KiB banks.
#guard [(177, 0x8000), (241, 0x8000), (178, 0x4801)].map (fun (m, a) ↦
  let s := latched m 0 a 3 { ramOnly with work := 32 }
  (bank32 s == 0, bank32 s.softReset == 0)) == List.replicate 3 (false, true)

-- Mapper 177: two RAM bits, a mirroring bit and five bank bits.
private def hengge32 : Image := { ramOnly with work := 32 }
#guard bank32 (latched 177 0 0x8000 0x93 hengge32) == 0x13
#guard cpuAt (latched 177 0 0x8000 0x93 hengge32) 0x6000 == some (.work, 16)
#guard [0x13, 0x33].map (fun v ↦ namePages (latched 177 0 0x8000 v)) == [[0, 1, 0, 1], [0, 0, 1, 1]]
-- Submapper 1: bit 5 makes name table lines A8 and A9 pick one of four banks.
private def vivaz (v : UInt8) (name : Nat) : List (Option (Memory × Nat)) :=
  let s := present (latched 177 1 0x8000 v { ramOnly with chrRam := 16 }) [0, name]
  [0x0000, 0x1000].map (ppuAt s)
#guard vivaz 0x20 0x2100 == [some (.chrRam, 4), some (.chrRam, 12)]
#guard vivaz 0x20 0x2e00 == [some (.chrRam, 8), some (.chrRam, 12)]
#guard vivaz 0x00 0x2e00 == [some (.chrRam, 0), some (.chrRam, 4)]

-- Mapper 178: $4800 holds the mode, $4801 three bank bits and $4802 the others.
private def fs305 (mode low : UInt8) : List Nat :=
  prgBanks (writes (plug 178 0 ramOnly) [(0x4800, mode), (0x4801, low), (0x4802, 2)]) 16
#guard [0, 2, 4, 6].map (fs305 · 3) ==
  [[18, 18, 19, 19], [19, 19, 23, 23], [19, 19, 19, 19], [19, 19, 23, 23]]
#guard fs305 6 2 == [18, 18, 22, 22]
#guard [0, 1].map (fun m ↦ namePages (latched 178 0 0x4800 m)) == [[0, 1, 0, 1], [0, 0, 1, 1]]
#guard cpuAt (latched 178 0 0x4803 2 hengge32) 0x6000 == some (.work, 16)
#guard prgBanks (latched 178 0 0x4804 1) 16 == [0, 0, 1, 1]
-- Nothing moves in front of the infrared sensor, and the speech chip is ready.
#guard [0, 1, 2].map (fun n ↦ read (plug 178 n ramOnly) 0x5000 0x11) == [0x11, 0x10, 0x51]
private def padded (v : UInt8) : State := latched 178 3 0x6801 v { ramOnly with switches := 2 }
#guard [read (padded 1) 0x8000, read (padded 0) 0x8400, read (padded 1) 0x5000 0x50] == [2, 1, 0x50]

#guard bank32 (latched 241 0 0x8000 5) == 5
#guard [177, 241].map (fun m ↦ read (plug m 0 ramOnly) 0x5000) == [0x80, 0x40]
#guard namePages (latched 241 0 0x8000 0xff { ramOnly with vertical := true }) == [0, 1, 0, 1]

-- Mapper 242, also 301: the address is the latch. The page lists the layouts by bits 9, 7 and 0.
private def latch242 (bits : Nat) (image : Image := { ramOnly with prg := 512 }) : State :=
  latched 242 0 (0x8000 ||| bits) 0 image
#guard [0x00, 0x200, 0x80, 0x81, 0x01, 0x201].map (fun m ↦ prgBanks (latch242 (m ||| 0x2c)) 16) ==
  [[11, 11, 8, 8], [11, 11, 15, 15], [11, 11, 11, 11], [10, 10, 11, 11], [10, 10, 8, 8], [10, 10, 15, 15]]
#guard [0, 2].map (fun m ↦ namePages (latch242 m)) == [[0, 1, 0, 1], [0, 0, 1, 1]]
#guard prgBanks (latched 301 0 0x80ac 0 { ramOnly with prg := 512 }) 16 == [11, 11, 11, 11]
-- Bit 10 selects the 512 KiB ROM, which comes before the 128 KiB one that answers at reset.
private def et113 : Image := { ramOnly with prg := 640 }
#guard [0, 0x400].map (fun c ↦ prgBanks (latch242 (c ||| 0xac) et113) 16) ==
  [[35, 35, 35, 35], [11, 11, 11, 11]]
#guard prgBanks (latch242 0x4ac et113).softReset 16 == [32, 32, 32, 32]
-- The multicart protects pattern RAM while bit 7 is set. Single games do not.
#guard [0, 0x80].map (fun m ↦ keepsPatterns (latch242 m)) == [true, false]
#guard keepsPatterns (latch242 0x80 { ramOnly with prg := 512, battery := true })
#guard keepsPatterns (latch242 0x80 { ramOnly with prg := 256 })
-- Bit 8 puts the solder pads on A0 to A4.
private def padRead (bits addr : Nat) : UInt8 :=
  let s := plug 242 0 { ramOnly with prg := 512, switches := 9 }
  let s := { s with prg := ⟨(Array.range 0x80000).map (·.toUInt8)⟩ }
  read (writes s [(0x8000 ||| bits, 0)]) addr
#guard [padRead 0x100 0x8040, padRead 0x100 0xc05f, padRead 0 0x8040] == [0x49, 0x49, 0x40]

/-! ## Cony -/

private def fighter (submapper : Nat) (accesses : List (Nat × UInt8)) (image : Image := {
    prg := 1024, chr := 256, work := 32 }) : State :=
  writes (plug 83 submapper image) accesses

-- UNROM, NROM-128 and four 8 KiB banks. The inner bank has 256 KiB, or 128 KiB on 83.3.
#guard [0, 1, 2].map (fun n ↦ prgBanks (fighter n [(0x8000, 0x12)])) ==
  List.replicate 3 [36, 37, 62, 63]
#guard prgBanks (fighter 3 [(0x8000, 0x12)]) == [36, 37, 46, 47]
#guard prgBanks (fighter 0 [(0x8000, 0x12), (0x8100, 8)]) == [36, 37, 36, 37]
private def small : List (Nat × UInt8) :=
  [(0x8000, 0x12), (0x8300, 0x11), (0x8301, 2), (0x8302, 3), (0x8303, 4)]
#guard [0x10, 0x18].map (fun m ↦ prgBanks (fighter 0 (small ++ [(0x8100, m)]))) ==
  List.replicate 2 [49, 34, 35, 63]
#guard prgBanks (fighter 3 (small ++ [(0x8100, 0x10)])) == [33, 34, 35, 47]
-- Register 3 shows a program bank at $6000. The 4-in-1 board has RAM there.
#guard [0x30, 0x10].map (fun m ↦ cpuAt (fighter 0 (small ++ [(0x8100, m)])) 0x6000) ==
  [some (.prg, 8 * 36), none]
#guard cpuAt (fighter 2 [(0x8000, 0xc0)]) 0x6000 == some (.work, 24)

private def tiles : List (Nat × UInt8) := (List.range 8).map fun i ↦ (0x8310 + i, (0x10 + i).toUInt8)
#guard chrBanks (fighter 0 tiles) == [16, 17, 18, 19, 20, 21, 22, 23]
-- The 512 KiB boards use registers 0, 1, 6 and 7 for 2 KiB each.
#guard chrBanks (fighter 1 tiles) == [32, 33, 34, 35, 44, 45, 46, 47]
private def chrKib (kib : Nat) : Image := { prg := 1024, chr := kib, work := 32 }
#guard (chrBanks (fighter 2 [(0x8000, 0x30)] (chrKib 1024))).head! == 768
#guard (chrBanks (fighter 3 [(0x8000, 0x80)] (chrKib 1024))).head! == 512
-- An old header names no submapper, so the pattern ROM's size selects the board.
#guard chrBanks (fighter 0 tiles (chrKib 512)) == chrBanks (fighter 1 tiles (chrKib 512))
#guard cpuAt (fighter 0 [(0x8000, 0x40)] (chrKib 1024)) 0x6000 == some (.work, 8)

#guard [0, 1, 2, 3].map (fun m ↦ namePages (fighter 0 [(0x8100, m)])) ==
  [[0, 1, 0, 1], [0, 0, 1, 1], [0, 0, 0, 0], [1, 1, 1, 1]]

-- The counter goes up or down and fires at zero. $8201 starts it if mode bit 7 is set.
private def conyTimer (mode low high : UInt8) : State :=
  fighter 0 [(0x8100, mode), (0x8200, low), (0x8201, high)]
#guard cyclesToIrq (conyTimer 0xc0 10 0) == some 10
#guard cyclesToIrq (conyTimer 0xc0 0x10 1) == some 0x110
#guard cyclesToIrq (conyTimer 0x80 0xf6 0xff) == some 10
#guard cyclesToIrq (conyTimer 0x40 10 0) == none
#guard cyclesToIrq (conyTimer 0xc0 0 0) 200 == none
-- It stops after the interrupt, and $8200 acknowledges.
private def fired : State := (List.range 10).foldl (fun s _ ↦ s.tick) (conyTimer 0xc0 10 0)
#guard [fired.irq, (fired.cpuWrite 0x8201 0).irq, (fired.cpuWrite 0x8200 5).irq] == [true, true, false]
#guard cyclesToIrq (fired.cpuWrite 0x8200 5) 200 == none
-- $8318 = $FF counts rises of A12 and no CPU cycles.
private def byLine : State := (conyTimer 0xc0 10 0).cpuWrite 0x8318 0xff
#guard [stepsToIrq byLine (a12Rise · 0), cyclesToIrq byLine 200] == [some 10, none]
#guard stepsToIrq (conyTimer 0xc0 10 0) (a12Rise · 0) == none

#guard read (fighter 0 [] { switches := 2 }) 0x5000 0x50 == 0x52
#guard read (fighter 0 [(0x5102, 0x77)]) 0x5102 == 0x77
#guard read (fighter 0 [(0x5102, 0x77)]) 0x5101 == 0

-- Mapper 264 moves the select lines from A8 and A9 to A10 and A11.
private def yoko (accesses : List (Nat × UInt8)) : State :=
  writes (plug 264 0 { prg := 1024, chr := 512 }) accesses
#guard prgBanks (yoko [(0x8000, 0x12)]) == [36, 37, 46, 47]
#guard prgBanks (yoko [(0x8000, 0x12), (0x8400, 8)]) == [36, 37, 36, 37]
#guard prgBanks (yoko [(0x8000, 0x12), (0x8100, 8)]) == [16, 17, 30, 31]
#guard prgBanks (yoko [(0x8400, 0x10), (0x8c00, 1), (0x8c01, 2), (0x8c02, 3)]) == [1, 2, 3, 15]
#guard chrBanks (yoko [(0x8c10, 1), (0x8c11, 2), (0x8c16, 3), (0x8c17, 4)]) == [2, 3, 4, 5, 6, 7, 8, 9]
#guard cyclesToIrq (yoko [(0x8400, 0xc0), (0x8800, 10), (0x8801, 0)]) == some 10
#guard stepsToIrq (yoko [(0x8c18, 0xff), (0x8400, 0xc0), (0x8800, 10), (0x8801, 0)]) (a12Rise · 0)
  == some 10
#guard read (yoko [(0x5402, 0x77)]) 0x5402 == 0x77

end Lemurs.NES.Boards.Probe
