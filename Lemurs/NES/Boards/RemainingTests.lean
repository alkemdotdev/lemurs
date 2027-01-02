import Lemurs.NES.Boards.Probe

/-!
# Check the numbers that belong to no family

The values for mapper 222 come from the traced circuit in
https://forums.nesdev.org/viewtopic.php?t=12654, the others from each number's page.
-/
namespace Lemurs.NES.Boards.RemainingTests
open Probe

private def read (s : State) (addr : Nat) : UInt8 := (s.cpuFetch addr 0x40).1
/-- Select each index and give it a value. -/
private def banks (s : State) (pairs : List (UInt8 × UInt8)) : State :=
  writes s (pairs.flatMap fun (index, bank) ↦ [(0x8000, index), (0x8001, bank)])

/-! ## Nesticle's MMC3 -/

-- The page's table of indices. Every other bank stays where it was.
private def s100 := plug 100 0 { prg := 256, chr := 256 }
#guard (prgBanks s100, chrBanks s100) == ([0, 1, 30, 31], [0, 1, 2, 3, 4, 5, 6, 7])
#guard [0x00, 0x01, 0x80, 0x81].map (fun index ↦ chrBanks (banks s100 [(index, 0x31)])) ==
  [[0x30, 0x31, 2, 3, 4, 5, 6, 7], [0, 1, 0x30, 0x31, 4, 5, 6, 7],
   [0, 1, 2, 3, 0x30, 0x31, 6, 7], [0, 1, 2, 3, 4, 5, 0x30, 0x31]]
#guard chrBanks (banks s100 [(0x82, 9), (0x83, 10), (0x84, 11), (0x85, 12),
    (2, 13), (3, 14), (4, 15), (5, 16)]) == [9, 10, 11, 12, 13, 14, 15, 16]
#guard [0x06, 0x07, 0x46, 0x47].map (fun index ↦ prgBanks (banks s100 [(index, 9)])) ==
  [[9, 1, 30, 31], [0, 9, 30, 31], [0, 1, 9, 31], [0, 9, 30, 31]]
-- An MMC3 would exchange both halves as soon as the index changes.
#guard chrBanks (banks s100 [(2, 9), (0x86, 0)]) == [0, 1, 2, 3, 9, 5, 6, 7]
#guard (namePages (writes s100 [(0xa000, 1)]), cpuAt s100 0x7000) == ([0, 0, 1, 1], some (.work, 4))

/-! ## Mapper 222 -/

private def s222 (submapper : Nat) := plug 222 submapper { prg := 128, chr := 256, work := 0 }
#guard prgBanks (writes (s222 1) [(0x8000, 3), (0xa000, 4)]) == [3, 4, 14, 15]
#guard namePages (writes (s222 1) [(0x9000, 1)]) == [0, 0, 1, 1]
-- Dragon Ninja writes bank $A5 as $A5 and $0A, Super Bros. 8 as $A5 twice.
private def bank222 (submapper : Nat) (low high : UInt8) :=
  (chrBanks (writes (s222 submapper) [(0xc002, low), (0xc003, high)]))[3]!
#guard [bank222 1 0xa5 0x0a, bank222 2 0xa5 0xa5, bank222 0 0xa5 0x0a, bank222 0 0xa5 0xa5] ==
  [0xa5, 0xa5, 0xa5, 0xa5]
#guard bank222 1 0xa5 0xa5 == 0x55
-- The first step comes after 64 cycles and the others after 128. $EE steps to $FF.
private def count222 (value : UInt8) := writes (s222 1) [(0xf000, 0), (0xf001, value), (0xf002, 0)]
#guard [0xee, 0xed, 0xe0].map (fun v ↦ cyclesToIrq (count222 v)) ==
  [some 64, some (64 + 128), some (64 + 14 * 128)]
-- $DE steps to $EF, $E0 and on to $EE, so that the interrupt comes on step 17.
#guard cyclesToIrq (count222 0xde) == some (64 + 16 * 128)
-- $F001 loads only in the load mode, but it always clears the interrupt.
#guard cyclesToIrq (writes (s222 1) [(0xf000, 0), (0xf001, 0xee)]) == none
private def fired222 := Nat.repeat State.tick 64 (count222 0xee)
#guard (fired222.irq, (writes fired222 [(0xf001, 0)]).irq, (writes fired222 [(0xf002, 0)]).irq) ==
  (true, false, true)
#guard cyclesToIrq (writes (count222 0xee) [(0xf001, 0xe0)]) == some 64
#guard cyclesToIrq (writes (s222 2) [(0xf000, 0), (0xf001, 0xee), (0xf002, 0)]) == none

/-! ## Second numbers -/

private def same (a b : Nat × Nat) : Bool :=
  match find a.1 a.2, find b.1 b.2 with | some a, some b => a.name == b.name | _, _ => false
#guard same (1, 1) (1, 0) && same (1, 2) (1, 0) && same (1, 4) (1, 0) && same (1, 3) (155, 0)
#guard same (102, 0) (284, 0) && same (171, 0) (122, 0)
-- 182.1 is 114.1, where $A000 takes the index, $8001 the bank and index 4 means register 6.
#guard (prgBanks (writes (plug 182 1) [(0xa000, 4), (0x8001, 5)]))[0]! == 5
#guard (prgBanks (writes (plug 182 0) [(0xa000, 4), (0xc000, 5)]))[0]! == 5
-- 78.2 has RAM and wires the name tables side by side.
#guard let s := plug 78 2; (cpuAt s 0x6000, namePages s) == (some (.work, 0), [0, 1, 0, 1])
-- Aerobics Studio's patterns. The speech register at $6000 is no bank register.
private def s3 := { plug 3 3 { prg := 32, chr := 128, work := 0 } with prg := ⟨Array.replicate 0x8000 0xff⟩ }
#guard [0x8000, 0x6000].map (fun a ↦ (chrBanks (writes s3 [(a, 13)]))[0]!) == [104, 0]

end Lemurs.NES.Boards.RemainingTests
