import Lemurs.NES.Boards.Probe

/-! # Konami boards against their pages on the NESdev wiki -/
namespace Lemurs.NES.Boards.Probe

/-! ## Wirings of the VRC2 and VRC4 -/

/-- The four register addresses of a wiring, for registers 0 to 3. -/
private def wirings : List (Nat × Nat × List (List Nat)) := [
  (21, 0, [[0, 2, 4, 6], [0, 0x40, 0x80, 0xc0]]),
  (21, 1, [[0, 2, 4, 6]]), (21, 2, [[0, 0x40, 0x80, 0xc0]]),
  (22, 0, [[0, 2, 1, 3]]),
  (23, 0, [[0, 1, 2, 3], [0, 4, 8, 0xc]]),
  (23, 1, [[0, 1, 2, 3]]), (23, 2, [[0, 4, 8, 0xc]]), (23, 3, [[0, 1, 2, 3]]),
  (25, 0, [[0, 2, 1, 3], [0, 8, 4, 0xc]]),
  (25, 1, [[0, 2, 1, 3]]), (25, 2, [[0, 8, 4, 0xc]]), (25, 3, [[0, 2, 1, 3]]),
  (252, 0, [[0, 4, 8, 0xc]]), (253, 0, [[0, 4, 8, 0xc]])]

/-- Put banks $51 to $58 into the eight windows. -/
private def eightBanks (ports : List Nat) : List (Nat × UInt8) :=
  (List.range 8).flatMap fun i ↦
    let base := 0xb000 + 0x1000 * (i / 2)
    [(base + ports[2 * (i % 2)]!, (0xf1 + i).toUInt8), (base + ports[2 * (i % 2) + 1]!, 5)]

private def expectedBanks (mapper : Nat) : List Nat :=
  (List.range 8).map fun i ↦ if mapper == 22 then (0x51 + i) / 2 else 0x51 + i

#guard wirings.all fun (mapper, submapper, sets) ↦ sets.all fun ports ↦
  chrBanks (writes (plug mapper submapper) (eightBanks ports)) == expectedBanks mapper

-- The lines of another submapper select nothing, so every write lands on register 0.
#guard chrBanks (writes (plug 21 1) [(0xb000, 3), (0xb040, 5)]) == [5, 0, 0, 0, 0, 0, 0, 0]
#guard chrBanks (writes (plug 23 2) [(0xb000, 3), (0xb001, 5)]) == [5, 0, 0, 0, 0, 0, 0, 0]
#guard chrBanks (writes (plug 25 1) [(0xb000, 3), (0xb001, 5)]) == [3, 5, 0, 0, 0, 0, 0, 0]
#guard chrBanks (writes (plug 23 1) [(0xb000, 3), (0xb001, 1)]) == [0x13, 0, 0, 0, 0, 0, 0, 0]

/-! ## Banks, mirroring and RAM of the VRC2 and VRC4 -/

-- 256 KiB of program memory has 32 banks of 8 KiB.
#guard prgBanks (writes (plug 23 3) [(0x8003, 5), (0xa002, 0xe6)]) == [5, 6, 30, 31]
#guard prgBanks (writes (plug 23 1) [(0x8003, 5), (0xa002, 6), (0x9002, 2)]) == [30, 6, 5, 31]
#guard prgBanks (writes (plug 23 1) [(0x8000, 5), (0x9001, 2)]) == [5, 0, 30, 31]
#guard prgBanks (writes (plug 23 3) [(0x8000, 5), (0x9002, 2)]) == [5, 0, 30, 31]

private def big : Image := { chr := 512 }
private def ninth := [(0xb000, (1 : UInt8)), (0xb001, 0x1f)]
-- The slot counts KiB in 32 bits, so bank $1f1 keeps its ninth bit.
#guard (chrBanks (writes (plug 23 1 big) ninth)).head! == 0x1f1
#guard (chrBanks (writes (plug 23 3 big) ninth)).head! == 0xf1

#guard [0, 1, 2, 3].map (fun v ↦ namePages (writes (plug 23 1) [(0x9000, v)]))
  == [[0, 1, 0, 1], [0, 0, 1, 1], [0, 0, 0, 0], [1, 1, 1, 1]]
-- Wai Wai World writes $FF to a VRC2, which has one mirroring bit.
#guard [2, 0xff].map (fun v ↦ namePages (writes (plug 23 3) [(0x9000, v)]))
  == [[0, 1, 0, 1], [0, 0, 1, 1]]

private def small : Image := { work := 2 }
#guard [0x6000, 0x6800, 0x7000].map (cpuAt (plug 25 1 small)) == [none, none, none]
#guard [0x6000, 0x67ff, 0x6800, 0x7000].map (cpuAt (writes (plug 25 1 small) [(0x9001, 1)]))
  == [some (.work, 0), some (.work, 1), some (.work, 0), none]
-- A board with 8 KiB decodes it without the chip.
#guard [0x6000, 0x7fff].map (cpuAt (plug 25 1)) == [some (.work, 0), some (.work, 7)]
#guard cpuAt (writes (plug 25 3) [(0x9001, 0)]) 0x7000 == some (.work, 4)

private def noRam : Image := { work := 0 }
private def latch (mapper submapper addr : Nat) (v : UInt8) (image : Image := noRam) : UInt8 :=
  ((writes (plug mapper submapper image) [(0x6000, v)]).cpuFetch addr 0x60).1
-- Contra writes the latch and reads it back over the open bus.
#guard [0, 1, 0xfe, 0xff].map (latch 23 3 0x6fff) == [0x60, 0x61, 0x60, 0x61]
#guard ((plug 23 3 noRam).cpuFetch 0x6100 0x61).1 == 0x60
#guard (latch 23 3 0x7000 1, latch 23 1 0x6000 1, latch 23 0 0x6000 1) == (0x60, 0x60, 0x61)
-- The input pin is grounded on the VRC2a.
#guard ((writes (plug 22 0 noRam) [(0x6000, 1)]).cpuFetch 0x6000 0x61).1 == 0x60
-- RAM answers with all eight bits.
#guard latch 23 0 0x6000 0xa7 {} == 0xa7

/-! ## The interrupt unit -/

/-- CPU cycles from this state to each of the next interrupts, if the handler
acknowledges at once. -/
private def period (s : State) (ack : Nat) : Nat → List (Option Nat)
  | 0 => []
  | n + 1 =>
    let wait := cyclesToIrq s
    let s := (List.range (wait.getD 0)).foldl (fun s _ ↦ s.tick) s
    wait :: period (s.cpuWrite ack 0) ack n

private def vrc4Irq (latch control : UInt8) : State :=
  writes (plug 23 1) [(0xf000, latch &&& 15), (0xf001, latch >>> 4), (0xf002, control)]

-- The prescaler divides by 114, 114 and 113 cycles.
#guard period (vrc4Irq 0xff 3) 0xf003 7 == [114, 114, 113, 114, 114, 113, 114].map some
#guard cyclesToIrq (vrc4Irq 0xfd 2) == some 341
#guard cyclesToIrq (vrc4Irq 0xfe 2) == some 228
#guard cyclesToIrq (vrc4Irq 0x00 2) == some ((256 * 341 + 2) / 3)
-- Cycle mode counts every cycle from the latch up to $FF.
#guard [0xff, 0xfe, 0xf0, 0x00].map (fun l ↦ cyclesToIrq (vrc4Irq l 6)) == [1, 2, 16, 256].map some
#guard period (vrc4Irq 0xf0 7) 0xf003 3 == [16, 16, 16].map some
-- Bit 1 enables the counter, and bit 0 takes over at the acknowledgment.
#guard cyclesToIrq (vrc4Irq 0xff 5) == none
#guard cyclesToIrq (writes (vrc4Irq 0xff 5) [(0xf003, 0)]) == some 256
#guard period (vrc4Irq 0xff 2) 0xf003 2 == [some 114, none]
-- An acknowledgment leaves the prescaler alone, and a control write restarts it.
private def after (cycles addr : Nat) (v : UInt8) : Option Nat :=
  cyclesToIrq (((List.range cycles).foldl (fun s _ ↦ s.tick) (vrc4Irq 0xff 3)).cpuWrite addr v)
#guard (after 100 0xf003 0, after 100 0xf002 3) == (some 14, some 114)
-- The pin stays high until a write clears it.
#guard ((List.range 300).foldl (fun s _ ↦ s.tick) (vrc4Irq 0xff 2)).irq
#guard !(writes (writes (vrc4Irq 0xff 6) []).tick [(0xf002, 0)]).irq
-- The VRC2 has no interrupts.
#guard cyclesToIrq (writes (plug 23 3) [(0xf000, 15), (0xf001, 15), (0xf002, 6)]) 1000 == none
-- The other wirings reach the same unit.
#guard cyclesToIrq (writes (plug 21 2) [(0xf000, 15), (0xf040, 15), (0xf080, 2)]) == some 114
#guard cyclesToIrq (writes (plug 25 2) [(0xf000, 15), (0xf008, 15), (0xf004, 2)]) == some 114
#guard cyclesToIrq (writes (plug 24) [(0xf000, 0xfd), (0xf001, 2)]) == some 341
#guard cyclesToIrq (writes (plug 26) [(0xf000, 0xfd), (0xf002, 2)]) == some 341
#guard cyclesToIrq (writes (plug 85 1) [(0xe008, 0xfd), (0xf000, 2)]) == some 341
#guard cyclesToIrq (writes (plug 85 2) [(0xe010, 0xfd), (0xf000, 2)]) == some 341
#guard cyclesToIrq (writes (plug 85 2) [(0xe008, 0xfd), (0xf000, 2)]) 1000 == none
#guard period (writes (plug 85 1) [(0xe008, 0xff), (0xf000, 3)]) 0xf008 2 == [114, 114].map some
#guard period (writes (plug 26) [(0xf000, 0xff), (0xf002, 3)]) 0xf001 2 == [114, 114].map some

/-! ## VRC1 and VRC3 -/

#guard prgBanks (writes (plug 75 0 { prg := 128 }) [(0x8fff, 0xf3), (0xa000, 4), (0xb000, 9),
  (0xc000, 0x1d)]) == [3, 4, 13, 15]
-- The 256 KiB image of a later release selects 32 banks.
#guard prgBanks (writes (plug 75) [(0xc000, 0x1d)]) == [0, 0, 29, 31]
-- Bits 1 and 2 of $9000 extend the two banks of 4 KiB.
#guard chrBanks (writes (plug 75) [(0xe000, 0x12), (0xf000, 3), (0x9000, 2)])
  == [72, 73, 74, 75, 12, 13, 14, 15]
#guard chrBanks (writes (plug 75) [(0xe000, 2), (0xf000, 3), (0x9000, 4)])
  == [8, 9, 10, 11, 76, 77, 78, 79]
#guard [0, 1].map (fun v ↦ namePages (writes (plug 75) [(0x9000, v)]))
  == [[0, 1, 0, 1], [0, 0, 1, 1]]
#guard [75, 151].map (fun m ↦ namePages (writes (plug m 0 { fourScreen := true }) [(0x9000, 1)]))
  == [[0, 1, 2, 3], [0, 1, 2, 3]]

private def vrc3Irq (latch : UInt16) (control : UInt8) : State :=
  writes (plug 73) ((List.range 4).map (fun i ↦
    (0x8000 + 0x1000 * i, (latch >>> (4 * i).toUInt16).toUInt8 &&& 15)) ++ [(0xc000, control)])

#guard prgBanks (writes (plug 73) [(0xffff, 0xfa)]) 16 == [2, 2, 15, 15]
#guard namePages (plug 73 0 { vertical := true }) == [0, 1, 0, 1]
#guard period (vrc3Irq 0xff00 3) 0xd000 2 == [256, 256].map some
#guard cyclesToIrq (vrc3Irq 0x8000 2) == some 0x8000
-- The short counter ignores the upper byte and reloads only the lower one.
#guard period (vrc3Irq 0x12f0 7) 0xd000 2 == [16, 16].map some
#guard period (vrc3Irq 0x12f0 6) 0xd000 2 == [some 16, none]
-- The upper byte stays $C0 although the latch now says $00. The long counter shows it.
#guard
  let s := writes (vrc3Irq 0xc0f0 6) [(0xa000, 0), (0xb000, 0)]
  let s := (List.range 16).foldl (fun s _ ↦ s.tick) s
  s.irq && cyclesToIrq (writes s [(0xc000, 1), (0xd000, 0)]) == some (0x10000 - 0xc0f0)
#guard cyclesToIrq (vrc3Irq 0xffff 5) 1000 == none

/-! ## VRC6 -/

#guard prgBanks (writes (plug 24) [(0x8003, 0xf2), (0xc001, 0xe7)]) == [4, 5, 7, 31]
#guard [0, 0x80].map (fun v ↦ cpuAt (writes (plug 26) [(0xb003, v)]) 0x6000)
  == [none, some (.work, 0)]

/-- R0 to R7 hold the even banks 0 to 14, or the odd banks above them. The
console's two pages read as $80 and $81. -/
private def vrc6Map (mode odd : Nat) : List Nat :=
  let banks := (List.range 8).map fun i ↦
    ((if i < 4 then 0xd000 else 0xe000) + i % 4, (2 * i + odd).toUInt8)
  let s := writes (plug 24) ((0xb003, mode.toUInt8) :: banks)
  chrBanks s ++ (List.range 4).map fun i ↦ match ppuAt s (0x2000 + 0x400 * i) with
    | some (.names, n) => 0x80 + n
    | some (.chr, n) => n
    | _ => 999

-- The bank table, with each register behind both halves of a 2 KiB window.
#guard vrc6Map 0x00 0 == [0, 2, 4, 6, 8, 10, 12, 14] ++ [0x80, 0x80, 0x80, 0x80]
#guard vrc6Map 0x11 1 == [1, 1, 3, 3, 5, 5, 7, 7] ++ [9, 11, 13, 15]
#guard vrc6Map 0x12 0 == [0, 2, 4, 6, 8, 8, 10, 10] ++ [12, 14, 12, 14]
#guard vrc6Map 0x17 0 == [0, 2, 4, 6, 8, 8, 10, 10] ++ [12, 12, 14, 14]
#guard vrc6Map 0x14 0 == [0, 2, 4, 6, 8, 10, 12, 14] ++ [12, 14, 12, 14]
-- Bit 5 passes PPU A10 through to the 2 KiB windows.
#guard vrc6Map 0x31 1 == [0, 1, 2, 3, 4, 5, 6, 7] ++ [9, 11, 13, 15]
#guard vrc6Map 0x32 1 == [1, 3, 5, 7, 8, 9, 10, 11] ++ [13, 15, 13, 15]
#guard vrc6Map 0x36 1 == [1, 3, 5, 7, 8, 9, 10, 11] ++ [13, 13, 15, 15]
-- The four settings of Konami's games.
#guard [0x20, 0x24, 0x28, 0x2c].map (fun m ↦ (vrc6Map m 0).drop 8)
  == [[0x80, 0x81, 0x80, 0x81], [0x80, 0x80, 0x81, 0x81],
      [0x80, 0x80, 0x80, 0x80], [0x81, 0x81, 0x81, 0x81]]
-- ROM name tables in modes 0 and 3, which list the same layouts in another order.
#guard [0x30, 0x34, 0x38, 0x3c].map (fun m ↦ (vrc6Map m 0).drop 8)
  == [[12, 13, 14, 15], [12, 14, 13, 15], [12, 12, 14, 14], [13, 15, 13, 15]]
#guard [0x37, 0x33, 0x3f, 0x3b].map (fun m ↦ (vrc6Map m 1).drop 8)
  == [[12, 13, 14, 15], [12, 14, 13, 15], [12, 12, 14, 14], [13, 15, 13, 15]]
-- Mapper 26 swaps the two address lines.
#guard (chrBanks (writes (plug 26) [(0xd001, 9), (0xe002, 7)])).take 6 == [0, 0, 9, 0, 0, 7]
#guard namePages (writes (plug 26) [(0xb003, 0x24)]) == [0, 0, 1, 1]

/-! ## VRC7 -/

#guard prgBanks (writes (plug 85 1) [(0x8000, 3), (0x8008, 4), (0x9000, 0xc5)]) == [3, 4, 5, 31]
#guard prgBanks (writes (plug 85 2) [(0x8000, 3), (0x8010, 4), (0x9000, 5), (0x9010, 9),
  (0x9030, 9)]) == [3, 4, 5, 31]
-- Each submapper decodes one line, and submapper 0 decodes both.
#guard (prgBanks (writes (plug 85 1) [(0x8010, 4)])).take 2 == [4, 0]
#guard (prgBanks (writes (plug 85 2) [(0x8008, 4)])).take 2 == [4, 0]
#guard prgBanks (writes (plug 85 0) [(0x8008, 4), (0x9008, 9)]) == [0, 4, 0, 31]
#guard prgBanks (writes (plug 85 0) [(0x8010, 4)]) == [0, 4, 0, 31]
#guard chrBanks (writes (plug 85 1) ((List.range 8).map fun i ↦
    (0xa000 + 0x1000 * (i / 2) + 8 * (i % 2), (0x41 + i).toUInt8)))
  == [0x41, 0x42, 0x43, 0x44, 0x45, 0x46, 0x47, 0x48]
#guard [0, 1, 2, 3].map (fun v ↦ namePages (writes (plug 85 2) [(0xe000, v)]))
  == [[0, 1, 0, 1], [0, 0, 1, 1], [0, 0, 0, 0], [1, 1, 1, 1]]
#guard [0, 0x80].map (fun v ↦ cpuAt (writes (plug 85 2) [(0xe000, v)]) 0x6000)
  == [none, some (.work, 0)]
-- Lagrange Point banks its 8 KiB of pattern RAM.
#guard ppuAt (writes (plug 85 2 { chr := 0, chrRam := 8 }) [(0xb010, 0xfd)]) 0x0c00
  == some (.chrRam, 5)

/-! ## Copies of the VRC4 and mapper 27 -/

private def waixing (mapper : Nat) : List (Option (Memory × Nat)) :=
  let s := writes (plug mapper 0 { chr := 512, chrRam := 2 })
    [(0xb000, 4), (0xb008, 5), (0xc000, 6), (0xc008, 7), (0xd000, 6), (0xd004, 0x10)]
  [0x0000, 0x0400, 0x0800, 0x0c00, 0x1000].map (ppuAt s)
#guard waixing 252 == [some (.chr, 4), some (.chr, 5), some (.chrRam, 0), some (.chrRam, 1),
  some (.chr, 0x106)]
#guard waixing 253 == [some (.chrRam, 0), some (.chrRam, 1), some (.chr, 6), some (.chr, 7),
  some (.chr, 0x106)]
#guard cpuAt (plug 252) 0x7000 == some (.work, 4)

/-- Show banks 4 and $C8 or another one, write to the second one, then look at the first. -/
private def switched (mapper : Nat) (banks : List UInt8) : Option (Memory × Nat) :=
  let s := writes (plug mapper 0 { chr := 512, chrRam := 2 }) [(0xb000, 4)]
  let s := banks.foldl (init := s) fun s bank ↦
    (writes s [(0xb008, bank &&& 15), (0xb00c, bank >>> 4)]).ppuWrite 0x0400 0
  ppuAt s 0x0000
#guard [[], [0x88], [0x88, 0xc8], [0x88, 0x08], [0x89]].map (switched 253)
  == [some (.chrRam, 0), some (.chr, 4), some (.chrRam, 0), some (.chr, 4), some (.chrRam, 0)]
#guard switched 252 [0x88] == some (.chr, 4)

private def miHun (addr : Nat) (v : UInt8) : Nat × List Nat :=
  let s := writes (plug 27 0 { prg := 32, chr := 8 }) [(addr, v)]
  ((chrBanks s)[4]!, namePages s)
#guard (miHun 0x8000 1, miHun 0x8001 0) == ((4, [1, 1, 1, 1]), (4, [1, 1, 1, 1]))
#guard (miHun 0x8000 2, miHun 0xfffe 1) == ((0, [0, 0, 0, 0]), (0, [0, 0, 0, 0]))

end Lemurs.NES.Boards.Probe
