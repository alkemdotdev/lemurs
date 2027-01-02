import Lemurs.NES.Boards.Probe

/-!
# Check the boards that extend an MMC3

The expected values come from the page that each board names as its source.
Without a bank write, an MMC3 with 256 KiB of program shows banks 0, 1, 30 and 31.
-/
namespace Lemurs.NES.Boards.MMC3ClonesTests
open Probe

private def after (mapper : Nat) (accesses : List (Nat × UInt8)) (sub : Nat := 0)
    (image : Image := {}) : State :=
  writes (plug mapper sub image) accesses

/-- What the CPU reads while $54 is the last byte on its bus. -/
private def value (s : State) (addr : Nat) : UInt8 := (s.cpuFetch addr 0x54).1

/-- Rises of A12 until the interrupt pin is high. -/
private def risesToIrq (s : State) : Option Nat := Id.run do
  let mut s := s
  for i in [1:300] do
    s := a12Rise s (341 * i)
    if s.irq then return some i
  return none

private def from_ (first : Nat) : List Nat := (List.range 8).map (first + ·)

/-! ## 12: SL-5020B -/
private def big : Image := { chr := 512 }
#guard chrBanks (after 12 [(0x4132, 0x01)] 0 big) == [256, 257, 258, 259, 4, 5, 6, 7]
#guard chrBanks (after 12 [(0x4132, 0x10)] 0 big) == [0, 1, 2, 3, 260, 261, 262, 263]
-- The bank layout bit moves the MMC3's banks and leaves A18 in place.
#guard chrBanks (after 12 [(0x8000, 0x80), (0x4132, 0x10)] 0 big) ==
  [4, 5, 6, 7, 256, 257, 258, 259]
#guard chrBanks (after 12 [(0x4032, 0x11), (0x4232, 0x11)] 0 big) == from_ 0
#guard (value (plug 12) 0x4132, value (plug 12) 0x4032) == (0x55, 0x54)
-- With a latch of 0, an MMC3A interrupts once and a later chip on every rise.
private def secondIrq (mapper : Nat) : Option Nat :=
  let s := a12Rise (after mapper [(0xc000, 0), (0xc001, 0), (0xe001, 0)]) 400
  if s.irq then risesToIrq (writes s [(0xe000, 0), (0xe001, 0)]) else some 0
#guard (secondIrq 12, secondIrq 238, secondIrq 121) == (none, none, some 1)
#guard (Boards.find 12 2).isNone

/-! ## 121: $06 reads as 24 with its six bits reversed -/
private def protect (accesses : List (Nat × UInt8)) : List Nat := prgBanks (after 121 accesses)
#guard protect [(0x8003, 0x26), (0x8001, 6)] == [6, 1, 30, 24]
#guard protect [(0x8003, 0x28), (0x8001, 6)] == [0, 1, 24, 31]
#guard protect [(0x8003, 0x2a), (0x8001, 6)] == [0, 24, 30, 31]
-- $20 takes the value that was there and ignores the next one.
#guard protect [(0x8001, 6), (0x8003, 0x20), (0x8001, 2)] == [0, 1, 30, 24]
-- $2C ignores a zero, $2F keeps the banks and $00 drops them.
#guard protect [(0x8001, 0), (0x8003, 0x2c)] == [0, 1, 30, 31]
#guard protect [(0x8001, 0), (0x8003, 0x20)] == [0, 1, 30, 0]
#guard protect [(0x8001, 6), (0x8003, 0x2c), (0x8003, 0x2f)] == [0, 1, 30, 24]
#guard protect [(0x8001, 6), (0x8003, 0x2c), (0x8003, 0)] == [0, 1, 30, 31]
#guard protect [(0x8002, 0x26), (0x8001, 6)] == [6, 1, 30, 31]
#guard [0, 1, 2, 3].map (fun i ↦ value (after 121 [(0x5000, i)]) 0x5fff) == [0x83, 0x83, 0x42, 0]
#guard chrBanks (plug 121 0 big) == [0, 1, 2, 3, 260, 261, 262, 263]
#guard chrBanks (after 121 [(0x8000, 0x80)] 0 big) == [4, 5, 6, 7, 256, 257, 258, 259]
-- The A9713 has twice the program.
private def a9713 (addr : Nat) : State := after 121 [(addr, 0x80)] 0 { prg := 512, chr := 512 }
#guard (prgBanks (a9713 0x5180), chrBanks (a9713 0x5180)) == ([32, 33, 62, 63], from_ 256)
#guard (prgBanks (a9713 0x5100), chrBanks (a9713 0x5100)) == ([0, 1, 30, 31], from_ 0)

/-! ## 123: index 4 means register 6, and 6 means 2 -/
#guard prgBanks (after 123 [(0x8000, 4), (0x8001, 5)]) == [5, 1, 30, 31]
#guard chrBanks (after 123 [(0x8000, 6), (0x8001, 9)]) == [0, 1, 2, 3, 9, 5, 6, 7]
#guard prgBanks (after 123 [(0x8000, 0x44), (0x8001, 5)]) == [30, 1, 5, 31]
#guard prgBanks (after 123 [(0x5800, 0x48)]) == [4, 5, 4, 5]
#guard prgBanks (after 123 [(0x5fff, 0x4a)]) == [4, 5, 6, 7]
#guard prgBanks (after 123 [(0x5800, 0x64)]) == [24, 25, 24, 25]
#guard prgBanks (after 123 [(0x5800, 0x0a), (0x5000, 0x4a)]) == [0, 1, 30, 31]

/-! ## 126, 422 and 534 -/
/-- Put `n` into register 6 and select a mode. -/
private def mode (m n : UInt8) (more : List (Nat × UInt8) := []) : List Nat :=
  prgBanks (after 422 ([(0x8000, 6), (0x8001, n), (0x6003, m)] ++ more))
#guard mode 0 13 == [13, 1, 30, 31]
#guard (mode 1 13, mode 2 13) == ([12, 13, 12, 13], [12, 13, 12, 13])
#guard (mode 3 13, mode 7 13) == ([12, 13, 14, 15], [12, 13, 14, 15])
#guard (mode 0xc 13, mode 0xe 13) == ([25, 1, 30, 31], [21, 5, 30, 31])
#guard (mode 0xd 5, mode 0xf 3) == ([10, 11, 30, 31], [12, 13, 14, 15])
-- The latch answers at every address in mode F but only below $A000 in mode B.
#guard (mode 0xf 3 [(0xe122, 4)], mode 0xb 3 [(0xe122, 4)]) == ([16, 17, 18, 19], [12, 13, 14, 15])
#guard mode 0xb 3 [(0x8000, 4)] == [16, 17, 18, 19]
#guard prgBanks (after 422 [(0x6000, 0x41)]) == [16, 17, 30, 31]
#guard prgBanks (after 422 [(0x6000, 0x40)]) == [0, 1, 14, 15]
#guard prgBanks (after 422 [(0x6000, 2)] 0 { prg := 512 }) == [32, 33, 62, 63]
-- $A001 and the lock bit protect the registers, and the RAM stays on.
#guard prgBanks (after 422 [(0xa001, 0), (0x6000, 2)] 0 { prg := 512 }) == [0, 1, 30, 31]
#guard prgBanks (after 422 [(0x6003, 0x80), (0x6000, 2)] 0 { prg := 512 }) == [0, 1, 30, 31]
#guard cpuAt (after 422 [(0xa001, 0)]) 0x6000 == some (.work, 0)
#guard prgBanks (after 422 [(0x6003, 0x83)]).softReset == [0, 1, 30, 31]
-- A21 is inverted, so 4 MiB start in the second half.
#guard prgBanks (plug 422 0 { prg := 4096 }) == [256, 257, 286, 287]
#guard prgBanks (after 422 [(0x6000, 0x30)] 0 { prg := 4096 }) == [128, 129, 158, 159]
private def twoChips : Image := { prg := 2048 }
#guard prgBanks (plug 422 1 twoChips) == [128, 129, 158, 159]
#guard prgBanks (after 422 [(0x6000, 0x20)] 1 twoChips) == [0, 1, 30, 31]
#guard prgBanks (plug 422 2 twoChips) == [0, 1, 30, 31]
#guard prgBanks (after 422 [(0x6001, 4)] 2 twoChips) == [128, 129, 158, 159]
-- $6002 selects 8 KiB of patterns and can lock its own bits.
private def tiles (accesses : List UInt8) : List Nat :=
  chrBanks (after 422 ((0x6000, 0x20) :: (0x6003, 0x10) :: accesses.map (0x6002, ·)))
#guard tiles [3] == from_ 24
#guard (tiles [0x13, 0], tiles [0x13, 0, 0]) == (from_ 16, from_ 0)
#guard tiles [0x93, 0, 0] == from_ 16
#guard chrBanks (after 422 [(0x6000, 0xa8)] 0 { chr := 256 }) == from_ 128
-- The boards cross lines A18 and A19.
private def outer (mapper : Nat) : List Nat :=
  chrBanks (after mapper [(0x6000, 0x30)] 0 { chr := 1024 })
#guard (outer 126, outer 422, outer 534) == (from_ 512, from_ 256, from_ 256)
#guard namePages (after 422 [(0xa000, 3)]) == [0, 0, 1, 1]
#guard namePages (after 422 [(0x6001, 2), (0xa000, 3)]) == [1, 1, 1, 1]
#guard namePages (after 422 [(0x6001, 2), (0xa000, 2)]) == [0, 0, 0, 0]
#guard namePages (after 422 [(0x6003, 0x20), (0x8000, 6), (0x8001, 0x10)]) == [1, 1, 1, 1]
-- The solder pad replaces line A0 of the program ROM.
private def pad (switches : UInt32) : List UInt8 :=
  let s := after 422 [(0x6001, 1)] 0 { switches }
  let s := { s with prg := ⟨(Array.range 0x40000).map (·.toUInt8)⟩ }
  [0x8002, 0x8003, 0xfff4].map (value s)
#guard (pad 0, pad 1) == ([2, 2, 0xf4], [3, 3, 0xf5])
private def countdown (latch : UInt8) : List (Nat × UInt8) :=
  [(0xc000, latch), (0xc001, 0), (0xe001, 0)]
#guard [126, 422, 534].map (fun m ↦ risesToIrq (after m (countdown 3))) ==
  [some 4, some 4, some 253]
#guard risesToIrq (after 534 (countdown 0xfc)) == some 4

/-! ## 134: T4A54A -/
private def quad : Image := { prg := 1024, chr := 1024 }
#guard prgBanks (after 134 [(0x6000, 0x10)] 0 quad) == [64, 65, 94, 95]
#guard prgBanks (after 134 [(0x6001, 2)] 0 quad) == [32, 33, 62, 63]
#guard prgBanks (after 134 [(0x6001, 5)] 0 quad) == [16, 17, 30, 31]
#guard prgBanks (after 134 [(0x8000, 6), (0x8001, 5), (0x6001, 0x80)]) == [4, 5, 6, 7]
#guard prgBanks (after 134 [(0x8000, 6), (0x8001, 5), (0x6001, 0x88)]) == [4, 5, 4, 5]
#guard chrBanks (after 134 [(0x6001, 0x50)] 0 quad) == from_ 128
#guard chrBanks (after 134 [(0x6001, 0x20)] 0 quad) == from_ 256
#guard chrBanks (after 134 [(0x6000, 0x20)] 0 quad) == from_ 512
#guard chrBanks (after 134 [(0x6000, 8), (0x6002, 0x13)] 0 quad) == from_ 152
#guard chrBanks (after 134 [(0x6000, 8), (0x6001, 0x40), (0x6002, 0x13)] 0 quad) == from_ 24
-- The lock leaves two bits of $6002 open until reset.
private def locked : State := after 134 [(0x6000, 0x88), (0x6002, 7), (0x6001, 2)] 0 quad
#guard (prgBanks locked, chrBanks locked) == ([0, 1, 30, 31], from_ 24)
#guard prgBanks (writes locked.softReset [(0x6001, 2)]) == [32, 33, 62, 63]
#guard value (after 134 [(0x6000, 0x40)] 0 { switches := 5 }) 0x8000 == 5
#guard value (after 134 [(0x6000, 0)] 0 { switches := 5 }) 0x8000 == 0

/-! ## 165: one latch for each half, and page 0 is RAM -/
private def latches (reads : List Nat) : List (Option (Memory × Nat)) :=
  let s := after 165 [(0x8000, 0), (0x8001, 8), (0x8000, 1), (0x8001, 12),
    (0x8000, 2), (0x8001, 17), (0x8000, 4), (0x8001, 0)] 0 { chr := 256, chrRam := 4 }
  let s := reads.foldl (fun s a ↦ (s.ppuFetch a).2) s
  [0x0000, 0x0c00, 0x1000].map (ppuAt s)
#guard latches [] == [some (.chr, 8), some (.chr, 11), some (.chr, 16)]
#guard latches [0x0fe0] == [some (.chr, 12), some (.chr, 15), some (.chr, 16)]
#guard latches [0x1fef] == [some (.chr, 8), some (.chr, 11), some (.chrRam, 0)]
#guard latches [0x0fef, 0x1fe0, 0x0fd0, 0x1fdf] == latches []
#guard latches [0x0ff0, 0x0fcf, 0x1ee0, 0x2fe0] == latches []
-- The byte that moves the latch still comes from the old bank.
#guard (after 165 [(0x8000, 0), (0x8001, 8)] 0 { chrRam := 4 } |>.ppuFetch 0x0fe0).1 == 11

/-! ## 187: A98402 -/
#guard prgBanks (after 187 [(0x5000, 0x86)]) == [6, 7, 6, 7]
#guard prgBanks (after 187 [(0x5ffe, 0xa6)]) == [4, 5, 6, 7]
#guard prgBanks (after 187 [(0x5000, 0x26), (0x5001, 0x86)]) == [0, 1, 30, 31]
#guard chrBanks (plug 187 0 big) == [0, 1, 2, 3, 260, 261, 262, 263]
#guard value (plug 187) 0x5000 &&& 0x80 == 0x80

/-! ## 189: 32 KiB of program -/
#guard prgBanks (after 189 [(0x4132, 0x20)]) == [8, 9, 10, 11]
#guard prgBanks (after 189 [(0x6003, 0x03)]) == [12, 13, 14, 15]
#guard prgBanks (after 189 [(0x8000, 6), (0x8001, 0x20)]) == [0, 1, 2, 3]
#guard cpuAt (plug 189) 0x6000 == none

/-! ## 197: three ways to wire pattern line A11 -/
private def doubledBanks (sub : Nat) : List Nat :=
  chrBanks (after 197 ([8, 12, 20, 21, 30, 31].zipIdx.flatMap fun (n, i) ↦
    [(0x8000, i.toUInt8), (0x8001, n)]) sub big)
#guard doubledBanks 0 == [16, 17, 18, 19, 40, 41, 42, 43]
#guard doubledBanks 1 == [24, 25, 26, 27, 60, 61, 62, 63]
#guard doubledBanks 2 == [16, 17, 26, 27, 40, 41, 62, 63]
#guard doubledBanks 3 == doubledBanks 0
#guard prgBanks (after 197 [(0x6000, 9)] 3) == [16, 17, 30, 31]
#guard prgBanks (after 197 [(0x7fff, 8)] 3) == [0, 1, 14, 15]
#guard prgBanks (after 197 [(0xa001, 0xc0), (0x6000, 9)] 3) == [0, 1, 30, 31]
#guard prgBanks (after 197 [(0x6000, 9)] 0) == [0, 1, 30, 31]

/-! ## 215: outer banks start at $0F -/
private def huge : Image := { prg := 2048, chr := 2048 }
#guard (prgBanks (plug 215 0 huge), chrBanks (plug 215 0 huge)) == ([96, 97, 126, 127], from_ 768)
#guard (prgBanks (plug 215 1 huge), chrBanks (plug 215 1 huge)) ==
  ([224, 225, 254, 255], from_ 1792)
#guard (prgBanks (after 215 [(0x5001, 9)] 0 huge), chrBanks (after 215 [(0x5001, 9)] 0 huge)) ==
  ([32, 33, 62, 63], from_ 512)
#guard (prgBanks (after 215 [(0x5001, 9)] 1 huge), chrBanks (after 215 [(0x5001, 9)] 1 huge)) ==
  ([160, 161, 190, 191], from_ 1024)
#guard prgBanks (after 215 [(0x5000, 0x85)]) == [10, 11, 10, 11]
#guard prgBanks (after 215 [(0x5000, 0xa5)]) == [8, 9, 10, 11]
#guard prgBanks (after 215 [(0x5000, 0x40), (0x5001, 0x10)]) == [16, 17, 30, 31]
#guard prgBanks (after 215 [(0x5000, 0x00), (0x5001, 0x10)]) == [0, 1, 30, 31]
#guard chrBanks (after 215 [(0x5000, 0x40), (0x5001, 0x20)] 0 { chr := 256 }) == from_ 128
#guard prgBanks (after 215 [(0x5001, 0), (0x5000, 0x85)] 0 huge).softReset == [96, 97, 126, 127]
-- Each pattern has its own address and number for register 6 or 7.
#guard prgBanks (after 215 [(0x5007, 1), (0xa000, 2), (0xc000, 5)]) == [5, 1, 30, 31]
#guard prgBanks (after 215 [(0x5007, 2), (0x8000, 4), (0x8001, 5)]) == [0, 5, 30, 31]
#guard prgBanks (after 215 [(0x5007, 3), (0x8001, 1), (0xa000, 5)]) == [5, 1, 30, 31]
#guard prgBanks (after 215 [(0x5007, 4), (0xa000, 4), (0x8001, 5)]) == [5, 1, 30, 31]
#guard prgBanks (after 215 [(0x5007, 5), (0x8000, 6), (0x8001, 5)]) == [5, 1, 30, 31]
#guard prgBanks (after 215 [(0x5007, 1), (0x8000, 6), (0x8001, 5)]) == [0, 1, 30, 31]
#guard risesToIrq (after 215 [(0x5007, 3), (0xe001, 3), (0x8000, 0), (0xc001, 0)]) == some 4

/-! ## 219: A9461 -/
private def toy : Image := { prg := 128, chr := 128 }
#guard prgBanks (after 219 [(0x8000, 6), (0x8001, 5)] 0 toy) == [5, 1, 14, 15]
#guard prgBanks (after 219 [(0x8002, 0x26), (0x8001, 0x04), (0x8000, 0x25), (0x8001, 0x28)]
  0 toy) == [8, 5, 14, 15]
#guard prgBanks (after 219 [(0x8002, 0x24), (0x8001, 0x10), (0x8000, 0x23), (0x8001, 0x20)]
  0 toy) == [0, 1, 2, 1]
#guard prgBanks (after 219 [(0x8002, 0x26), (0x8001, 4), (0x8002, 6)] 0 toy) == [0, 1, 14, 15]
private def toyTiles : List (Nat × UInt8) :=
  [(0x8000, 8), (0x8001, 5), (0x8000, 0x0b), (0x8001, 6), (0x8000, 0x15), (0x8001, 0x0a)]
#guard chrBanks (after 219 ((0x8002, 0x20) :: toyTiles) 0 toy) == [0, 83, 0, 0, 0, 85, 0, 0]
#guard prgBanks (plug 219 0 { prg := 512 }) == [48, 49, 62, 63]
#guard prgBanks (after 219 [(0x5002, 0)] 0 { prg := 512 }) == [32, 33, 46, 47]
#guard prgBanks (after 219 [(0x5003, 0)] 0 { prg := 512 }) == [16, 17, 30, 31]

/-! ## 224: AA6023 with its registers at $5000 -/
private def pages (accesses : List (Nat × UInt8)) : State :=
  after 224 accesses 0 { prg := 1024, chr := 0, chrRam := 256 }
#guard prgBanks (pages []) == [0, 1, 62, 63]
#guard prgBanks (pages [(0x5000, 4)]) == [64, 65, 126, 127]
#guard prgBanks (pages [(0x5000, 0x41), (0x5001, 0x80)]) == [16, 17, 30, 31]
#guard prgBanks (pages [(0x5001, 0x40)]) == [0, 1, 126, 127]
#guard prgBanks (pages [(0x5000, 0x40), (0x5001, 0x80), (0x5003, 0x16)]) == [6, 7, 6, 7]
#guard prgBanks (pages [(0x5000, 0x40), (0x5001, 0x82), (0x5003, 0x16)]) == [4, 5, 6, 7]
#guard prgBanks (after 224 [(0x5001, 0x10)] 0 { prg := 2048 }) == [128, 129, 190, 191]
#guard prgBanks (after 224 [(0x5001, 0x04)] 0 { prg := 4096 }) == [256, 257, 318, 319]
-- The lock works in the MMC3 mode only, and $6000 belongs to other boards.
#guard prgBanks (pages [(0x5003, 0x80), (0x5000, 4)]) == [0, 1, 62, 63]
#guard prgBanks (pages [(0x5003, 0x90), (0x5003, 0), (0x5000, 4)]) == [64, 65, 126, 127]
#guard prgBanks (pages [(0x6000, 4)]) == [0, 1, 62, 63]
#guard prgBanks (pages [(0x5000, 4)]).softReset == [0, 1, 62, 63]
-- The page calls bits 4 to 6 of $5002 a mask for lines A14 to A16. Games write bank numbers like
-- 3, 4 and 6 with all three clear, so a set bit holds its line low. Bit 5 is A15. Bit 7 locks them.
#guard chrBanks (pages [(0x5003, 0x10), (0x5002, 0x07)]) == from_ 56
#guard chrBanks (pages [(0x5003, 0x10), (0x5002, 0x27)]) == from_ 24
#guard chrBanks (pages [(0x5003, 0x10), (0x5002, 0xf3), (0x5002, 2)]) == from_ 0
#guard chrBanks (pages [(0x5003, 0x10), (0x5002, 0x73), (0x5002, 2)]) == from_ 16
#guard chrBanks (pages [(0x5000, 0x88)]) == from_ 128
#guard cpuAt (pages [(0x5003, 0x20)]) 0x5000 == some (.work, 4)
#guard cpuAt (pages []) 0x5000 == none
private def weird : State := pages [(0x5003, 0x40), (0x8000, 0), (0x8001, 9)]
#guard (prgBanks weird, chrBanks weird) == ([0, 1, 0, 0], [9, 0, 2, 0, 4, 5, 6, 7])
#guard value (writes (pages [(0xa001, 0xc0)]) [(0x6000, 7)]) 0x6000 == 7

/-! ## 238, 250 and 254 -/
private def answer (n : UInt8) : UInt8 := value (after 238 [(0x5d82, n)]) 0x4345
#guard [answer 0, answer 1, answer 2, answer 3] == [0, 2, 2, 3]
#guard value (after 238 [(0x5d82, 1)]) 0x5c82 == 0x54

#guard prgBanks (after 250 [(0x8006, 0xff), (0x8405, 0xff)]) == [5, 1, 30, 31]
#guard prgBanks (after 250 [(0x8006, 0xff), (0x8205, 0xff)]) == [0, 1, 30, 31]
#guard namePages (after 250 [(0xa001, 0)]) == [0, 0, 1, 1]
#guard risesToIrq (after 250 [(0xc003, 0), (0xc400, 0), (0xe400, 0)]) == some 4

private def scrambled : State := after 254 [(0xa001, 0x85), (0x6000, 0x10)]
#guard value scrambled 0x6000 == 0x95
#guard value (writes scrambled [(0x8001, 0)]) 0x6000 == 0x95
#guard value (writes scrambled [(0x8000, 0)]) 0x6000 == 0x10
#guard value (writes scrambled [(0x8000, 0)]).softReset 0x6000 == 0x95

end Lemurs.NES.Boards.MMC3ClonesTests
