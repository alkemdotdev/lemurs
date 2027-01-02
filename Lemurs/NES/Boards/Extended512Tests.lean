import Lemurs.NES.Boards.Probe

/-!
# Check mappers 512 to 767 against their pages

Each group repeats facts from https://www.nesdev.org/wiki/NES_2.0_Mapper_NNN.
Chips hold the number of their bank of 1 KiB in every byte.
-/
namespace Lemurs.NES.Boards.Extended512Tests
open Probe

private def read (s : State) (addr : Nat) (openBus : UInt8 := 0xee) : Nat :=
  (s.cpuFetch addr openBus).1.toNat
/-- The chip and its bank behind $6000, $8000, $A000, $C000 and $E000. -/
private def cpu (s : State) : List (Option (Memory × Nat)) :=
  [0x6000, 0x8000, 0xa000, 0xc000, 0xe000].map (cpuAt s)
/-- Banks of 8 KiB at $0000. -/
private def chr8 (s : State) : Nat := (chrBanks s)[0]! / 8
private def after (s : State) (cycles : Nat) : State := Nat.repeat State.tick cycles s
/-- Present a name table address and then a pattern address, as the PPU does. -/
private def fetchAfter (s : State) (name pattern : Nat) : Nat :=
  (((s.observe 0 0).observe name 2).observe pattern 4 |>.ppuRead pattern).toNat

/-! ## MMC3 clones -/

/-- Select each register of an MMC3 and give it a bank. -/
private def banks (s : State) (pairs : List (UInt8 × UInt8)) : State :=
  writes s (pairs.flatMap fun (register, bank) ↦ [(0x8000, register), (0x8001, bank)])

private def s512 := plug 512 0 { chrRam := 8 }
#guard ppuAt (writes s512 [(0x4100, 0)]) 0x0400 == some (.chr, 1)
#guard ppuAt (writes s512 [(0x4100, 2)]) 0x0400 == some (.chrRam, 1)
#guard ppuAt (writes s512 [(0x4100, 3)]) 0x0400 == some (.chrRam, 1)
#guard (List.range 4).map (fun i ↦ ppuAt (writes s512 [(0x4100, 1)]) (0x2000 + 0x400 * i)) ==
  (List.range 4).map fun i ↦ some (.inner, i)
#guard ppuAt (writes s512 [(0x4100, 1)]) 0x0400 == some (.chr, 1)
#guard ppuAt (writes s512 [(0x4000, 2), (0x4200, 2)]) 0 == some (.chr, 0)
#guard cpuAt (writes s512 [(0xa001, 0)]) 0x6000 == some (.work, 0)

private def s513 := plug 513 0 { prg := 1536, chr := 0, chrRam := 32 }
#guard prgBanks (banks s513 [(0, 0x45), (6, 3)]) == [67, 65, 62, 63]
#guard prgBanks (banks s513 [(5, 0x80), (0x46, 3)]) == [62, 129, 131, 63]
#guard chrBanks (banks s513 [(2, 0x5f)]) == [0, 1, 2, 3, 31, 5, 6, 7]

private def s516 := plug 516 0 { prg := 512, chr := 512 }
#guard prgBanks (writes s516 [(0x8016, 0)]) == [32, 33, 46, 47]
#guard (chrBanks (writes s516 [(0x8016, 0)]))[0]! == 128
#guard prgBanks (writes s516 [(0x8006, 0)]) == [0, 1, 14, 15]
#guard prgBanks (banks s516 [(6, 0x15)]) == [5, 1, 14, 15]

private def s522 := writes (plug 522 0 { prg := 128, chr := 0, chrRam := 8 })
  [(0x8000, 6), (0x8001, 5), (0x9ffe, 7), (0x9fff, 2)]
#guard cpu s522 ==
  [some (.prg, 112), some (.prg, 40), some (.prg, 16), some (.work, 0), some (.prg, 120)]
#guard cpu (writes s522 [(0xa001, 9)]) == cpu s522

private def s523 := plug 523 0 { prg := 512, chr := 512 }
#guard chrBanks (banks s523 [(0, 1), (1, 3), (2, 9), (4, 7)]) == [2, 3, 6, 7, 18, 19, 14, 15]
#guard chrBanks (banks s523 [(0, 1), (1, 3), (2, 9), (0x84, 7)]) == [18, 19, 14, 15, 2, 3, 6, 7]
#guard chrBanks (banks s523 [(3, 9), (5, 9)]) == chrBanks s523
#guard prgBanks (banks s523 [(6, 4), (8, 0x11), (9, 0x12)]) == [4, 1, 17, 18]
#guard prgBanks s523 == [0, 1, 62, 63]
#guard namePages (writes s523 [(0xa000, 0)]) == [0, 0, 1, 1]
-- The FS005's other registers remain. Mode 2 of $5010 leaves 128 KiB without the extended mode.
#guard prgBanks (writes s523 [(0x5013, 0), (0x5010, 2), (0x5011, 8)]) == [16, 17, 30, 31]

-- The menu sees the upper half of the patterns of the first game.
private def s545 := plug 545 0 { prg := 640, chr := 512 }
#guard prgBanks s545 == [0, 1, 14, 15]
#guard chrBanks s545 == [64, 65, 66, 67, 68, 69, 70, 71]
#guard prgBanks (writes s545 [(0xf120, 6)]) == [32, 33, 46, 47]
#guard (chrBanks (writes s545 [(0xf120, 6)])).map (· / 128) == List.replicate 8 2
#guard (chrBanks (writes s545 [(0xf120, 6)]))[0]! == 256
-- Super Mario Bros. 3 takes its lower half from the second ROM chip.
#guard prgBanks (banks (writes s545 [(0xf120, 0xf)]) [(6, 2), (7, 0x12)]) == [66, 50, 62, 63]
#guard prgBanks (writes s545 [(0xe120, 6), (0xf020, 6), (0xf100, 6)]) == prgBanks s545

private def s555 := plug 555 0 { prg := 512, chr := 256, chrRam := 8, work := 16 }
#guard prgBanks s555 == [0, 1, 6, 7]
#guard [0x09, 0x0b, 0x0f].map (fun v ↦ prgBanks (writes s555 [(0x5800, v)])) ==
  [[8, 9, 14, 15], [16, 17, 30, 31], [32, 33, 62, 63]]
#guard cpuAt s555 0x5000 == some (.work, 8)
#guard cpuAt s555 0x6000 == some (.work, 0)
#guard ppuAt (banks (writes s555 [(0x5800, 0xb)]) [(2, 0x41)]) 0x1000 == some (.chrRam, 1)
#guard ppuAt (banks (writes s555 [(0x5800, 0)]) [(2, 0x41)]) 0x1000 == some (.chr, 0x41)
#guard ppuAt (banks (writes s555 [(0x5800, 0xf)]) [(2, 0x41)]) 0x1000 == some (.chr, 0xc1)
#guard prgBanks (writes s555 [(0x5800, 0xf)]).softReset == prgBanks s555

private def s557 := plug 557 0 { prg := 128, chr := 0, chrRam := 8 }
#guard cpu (writes s557 [(0x934e, 7), (0x9cdb, 9), (0x8dea, 6), (0x9fe7, 12)]) ==
  [some (.work, 0), some (.prg, 96), some (.prg, 72), some (.prg, 112), some (.prg, 120)]
#guard namePages (writes s557 [(0x934e, 0xfd), (0x9fdb, 0x20)]) == [0, 0, 1, 1]
#guard namePages (writes s557 [(0x934e, 0xfd), (0x9fdb, 0x5f)]) == [0, 1, 0, 1]

private def s594 := plug 594 0 { prg := 3072, chr := 1024 }
#guard (cpu (writes s594 [(0x9000, 0xc5)]))[0]! == some (.prg, 0xc5 * 8)
#guard prgBanks (writes s594 [(0x9000, 5), (0xb000, 0x40)]) == [192, 193, 254, 255]
#guard (cpu (writes s594 [(0x9000, 5), (0xb000, 0x40)]))[0]! == some (.prg, 197 * 8)
#guard prgBanks (writes s594 [(0xb000, 0x80)]) == [256, 257, 318, 319]
#guard chrBanks s594 == [0, 1, 2, 3, 260, 261, 262, 263]
#guard chrBanks (writes s594 [(0xb000, 0x40)]) == [512, 513, 514, 515, 516, 517, 518, 519]
#guard (chrBanks (writes s594 [(0xb000, 0x80)]))[7]! == 775
-- $9000 replaces the MMC3 register at the same address.
#guard prgBanks (writes s594 [(0x8000, 6), (0x9001, 0x10)]) == prgBanks s594
-- 512 bytes fill half of the queue. At 32 kHz the first one leaves after 112 cycles.
private def queued (n : Nat) := writes s594 ((0x5001, 0xc0) :: List.replicate n (0x5000, 0))
#guard [511, 512].map (fun n ↦ read (queued n) 0x5001) == [0x40, 0]
#guard [111, 112].map (fun n ↦ read (after (queued 512) n) 0x5001) == [0, 0x40]

/-! ## VRC2 and VRC4 clones -/

private def s520 := plug 520 0 { prg := 512, chr := 0, chrRam := 8 }
#guard prgBanks (writes s520 [(0x8000, 2), (0xa000, 3), (0xb000, 0xb)]) == [34, 35, 62, 63]
#guard (chrBanks (writes s520 [(0xb000, 0xb)]))[0]! == 3
#guard chrBanks (writes s520 [(0xe008, 5), (0xe00c, 9)]) == [0, 0, 0, 0, 0, 0, 0, 5]
#guard prgBanks (writes s520 [(0xe004, 0xf)]) == [0, 0, 30, 31]
#guard prgBanks (writes s520 [(0x9008, 2), (0x8000, 4)]) == [30, 0, 4, 31]

private def s524 := plug 524
#guard prgBanks (writes s524 [(0x8000, 3), (0xa000, 4)]) == [3, 4, 30, 31]
#guard (chrBanks (writes s524 [(0xb000, 5), (0xb004, 2)]))[0]! == 0x25
#guard namePages (writes s524 [(0x9000, 1)]) == [0, 0, 1, 1]
-- The page of the VRC2 gives it 4 high bits. Only the VRC4 has a fifth one.
#guard [(524, 0xb004), (527, 0xb001)].all fun (m, high) ↦
  (chrBanks (writes (plug m 0 { chr := 512 }) [(0xb000, 5), (high, 0x12)]))[0]! == 0x25
#guard cyclesToIrq (writes s524 [(0xf008, 0)]) == some 1024
#guard cyclesToIrq (writes s524 [(0xf008, 0), (0xf00c, 0)]) == none
#guard cyclesToIrq (writes s524 [(0xf000, 0)]) == none
#guard (after (writes s524 [(0xf008, 0)]) 2047).irq
#guard !(after (writes s524 [(0xf008, 0)]) 2048).irq

private def s527 := plug 527 0 { chr := 128 }
#guard namePages (writes s527 [(0xb001, 8), (0xc003, 8)]) == [1, 0, 0, 1]
#guard (chrBanks (writes s527 [(0xb002, 7), (0xb003, 1)]))[1]! == 0x17

private def s529 := plug 529 0 { prg := 256, chr := 256 }
#guard cpu (writes s529 [(0xa000, 3), (0x8000, 5)]) ==
  [none, some (.prg, 48), some (.prg, 56), some (.prg, 240), some (.prg, 248)]
-- Unlock the 93C56, write $9C3A to word 5 and read its highest 4 bits.
private def clockBits (s : State) (bits : List Nat) : State :=
  bits.foldl (fun s bit ↦ writes s [(0xffe4 + bit, 0), (0xffe6 + bit, 0)]) (writes s [(0xffe0, 0)])
private def saved := clockBits (clockBits (clockBits s529 [1, 0, 0, 1, 1, 0, 0, 0, 0, 0, 0])
  [1, 0, 1, 0, 0, 0, 0, 0, 1, 0, 1, 1, 0, 0, 1, 1, 1, 0, 0, 0, 0, 1, 1, 1, 0, 1, 0])
  [1, 1, 0, 0, 0, 0, 0, 0, 1, 0, 1]
#guard (saved.wram[10]!, saved.wram[11]!) == (0x9c, 0x3a)
#guard read saved 0x5000 == 0
#guard (List.range 4).map (fun n ↦
  read (writes saved (List.replicate (n + 1) [(0xffe4, 0), (0xffe6, 0)]).flatten) 0x5000) ==
  [1, 0, 0, 1]

private def s530 := plug 530 0 { prg := 128 }
#guard prgBanks (writes s530 [(0x8000, 2), (0xa000, 8)]) == [8, 2, 14, 15]
#guard prgBanks (writes s530 [(0x8000, 5)]) == [5, 0, 14, 15]
#guard (chrBanks (writes s530 [(0xa008, 1), (0xa009, 2)])).take 2 == [0x41, 0]
#guard (chrBanks (writes s530 [(0xa00a, 1), (0xa00b, 4)])).take 2 == [0, 0x21]
#guard (chrBanks (writes s530 [(0xc008, 7)]))[4]! == 7
#guard namePages (writes s530 [(0x8008, 1)]) == [0, 0, 1, 1]

private def s542 := plug 542 0 { chr := 512 }
#guard cpu (writes s542 [(0x8000, 3)]) ==
  [some (.prg, 120), some (.prg, 24), some (.prg, 0), some (.prg, 240), some (.prg, 248)]
#guard ppuAt (writes s542 [(0xd800, 0)]) 0x0c00 == some (.names, 1)
#guard ppuAt (writes s542 [(0xd800, 0)]) 0x0800 == some (.chr, 0)
#guard ppuAt (writes s542 [(0xc002, 9), (0xd800, 0), (0xe800, 0)]) 0x0c00 == some (.chr, 9)
#guard ppuAt (writes s542 [(0xd000, 0)]) 0x0c00 == some (.chr, 0)

private def s544 := plug 544 0 { chr := 512, chrRam := 2 }
#guard prgBanks (writes s544 [(0x8000, 3), (0xa000, 4), (0x9c00, 5)]) == [3, 4, 5, 31]
#guard prgBanks s544 == [0, 0, 30, 31]
#guard namePages (writes s544 [(0x9c0e, 1), (0x9c0d, 1)]) == [0, 1, 1, 0]
-- The masks are $9C07 and $9C04, so that A3 never counts.
#guard namePages (writes s544 [(0x9c06, 1)]) == [0, 0, 1, 0]
#guard prgBanks (writes s544 [(0x9c08, 5)]) == [0, 0, 5, 31]
#guard ppuAt (writes s544 [(0xb000, 8), (0xb400, 2)]) 0 == some (.chrRam, 0)
#guard ppuAt (writes s544 [(0xb000, 9), (0xb400, 0x12)]) 0 == some (.chrRam, 1)
#guard ppuAt (writes s544 [(0xb000, 12), (0xb400, 2)]) 0 == some (.chr, 0x2c)
private def select544 (s : State) (bank : Nat) : State :=
  writes s [(0xb000, (bank &&& 15).toUInt8), (0xb400, (bank >>> 4).toUInt8)]
/-- Show bank `command` at $0000 and let the PPU write to it. -/
private def command544 (command : Nat) : State := (select544 s544 command).ppuWrite 0 0
private def ramBanks (s : State) (select : State → Nat → State) : List Nat :=
  (List.range 256).filter fun bank ↦ (ppuAt (select s bank) 0).map (·.1) == some Memory.chrRam
#guard [0x80, 0x82, 0x88, 0x8a, 0xc0, 0xc2, 0xc8].map (fun c ↦ ramBanks (command544 c) select544) ==
  [[0x28, 0x29, 0x2a, 0x2b], [0, 1, 2, 3], [0x4c, 0x4d, 0x4e, 0x4f], [0x64, 0x65, 0x66, 0x67],
   [0x46, 0x47], [0x7c, 0x7d], [4, 5]]
#guard [0xca, 0x90, 0xa0].map (fun c ↦ (ramBanks (command544 c) select544).length) == [0, 0, 4]
#guard (ramBanks (command544 0x42) select544) == [0x28, 0x29, 0x2a, 0x2b]

-- The same circuit around an MMC3 has one other bank pair, and RAM at $5000.
private def s536 := plug 536 0 { chr := 256, chrRam := 8, work := 12 }
private def select536 (s : State) (bank : Nat) : State := banks s [(0x82, bank.toUInt8)]
#guard ramBanks s536 select536 == [0x28, 0x29, 0x2a, 0x2b]
#guard ramBanks ((select536 s536 0xc8).ppuWrite 0 0) select536 == [0x0a, 0x0b]
#guard ramBanks ((select536 s536 0xca).ppuWrite 0 0) select536 == []
#guard ppuAt (select536 s536 0x2b) 0 == some (.chrRam, 3)
#guard cpuAt s536 0x5000 == some (.work, 8)
#guard cpuAt s536 0x6000 == some (.work, 0)
#guard cpuAt (plug 537) 0x5000 == none

private def s528 := plug 528 0 { prg := 384, chr := 512 }
#guard cpu (writes s528 [(0xa008, 2), (0xa009, 3), (0xa00a, 4)]) ==
  [some (.prg, 16), some (.prg, 24), some (.prg, 32), some (.prg, 112), some (.prg, 120)]
#guard prgBanks (writes s528 [(0xc009, 0x11)]) == [33, 16, 46, 47]
#guard (cpu (writes s528 [(0xc008, 1)]))[0]! == some (.work, 0)
#guard (chrBanks (writes s528 [(0xa003, 9)]))[3]! == 9
#guard (chrBanks (writes s528 [(0xc003, 9)]))[3]! == 265
#guard namePages (writes s528 [(0xa00c, 3)]) == [1, 1, 1, 1]
#guard prgBanks (writes s528 [(0xa00b, 5), (0xb009, 5), (0xe009, 5)]) == prgBanks s528
-- Cycle mode counts $F0 up to $FF and once more. A line lasts 114 cycles at first.
#guard cyclesToIrq (writes s528 [(0xa00f, 0xf0), (0xa00d, 6)]) == some 16
#guard cyclesToIrq (writes s528 [(0xa00f, 0xff), (0xa00d, 2)]) == some 114
#guard cyclesToIrq (writes s528 [(0xa00f, 0xf0), (0xa00d, 4)]) == none
#guard !(writes (after (writes s528 [(0xa00f, 0xf0), (0xa00d, 6)]) 16) [(0xa00e, 0)]).irq

private def s556 := plug 556 0 { prg := 2048, chr := 2048 }
private def outer556 (values : List UInt8) := writes s556 (values.map (0x5000, ·))
#guard chrBanks s556 == [0, 1, 2, 3, 4, 5, 6, 7]
#guard prgBanks (outer556 [0, 0x20, 0x0f, 0x30]) == [32, 33, 46, 47]
#guard (chrBanks (outer556 [0x80, 0, 0x1e, 0]))[3]! == 256 + 128 + 3
#guard (chrBanks (outer556 [0x80, 0x80, 0x0e, 0]))[3]! == 1024 + 128 + 3
-- The VRC4 answers in its own mode only, and a lock bit ends the changes.
private def konami556 := outer556 [0, 0x20, 0x8f, 0xb0, 0, 0, 0, 0]
#guard prgBanks (writes konami556 [(0x8000, 3), (0xa000, 4)]) == [35, 36, 46, 47]
#guard (chrBanks (writes konami556 [(0xb008, 5), (0xb00c, 1)]))[1]! == 0x15
#guard prgBanks (writes (outer556 [0, 0x20, 0x0f, 0x30]) [(0xa004, 4)]) == [32, 33, 46, 47]
#guard cyclesToIrq (writes konami556 [(0xf000, 0), (0xf004, 0xf), (0xf008, 6)]) == some 16
#guard prgBanks konami556.softReset == prgBanks s556

private def s540 := plug 540 0 { prg := 128, chr := 512 }
#guard cpu (writes s540 [(0x8000, 5), (0x8001, 6), (0x8002, 7), (0x8003, 8)]) ==
  [some (.prg, 64), some (.prg, 40), some (.prg, 48), some (.prg, 56), some (.prg, 120)]
#guard chrBanks (writes s540 [(0xa000, 9), (0xa001, 3), (0xb002, 0x80), (0xb003, 0x21)]) ==
  [18, 19, 6, 7, 0x100, 0x101, 0x42, 0x43]
#guard chrBanks (writes s540 [(0xa002, 9), (0xa003, 3), (0xb000, 1), (0xb001, 1)]) == chrBanks s540
#guard namePages (writes s540 [(0x9002, 3)]) == [1, 1, 1, 1]
-- $0110 is 272 cycles. Writing the low byte stops the count until the high byte.
#guard cyclesToIrq (writes s540 [(0xc002, 5), (0xc000, 0x10), (0xc001, 1)]) == some 272
#guard cyclesToIrq (writes s540 [(0xc002, 5), (0xc001, 1), (0xc000, 0x10)]) == none
#guard cyclesToIrq (writes s540 [(0xc002, 1), (0xc001, 1), (0xc000, 0x10)]) == some 272
-- The other source counts rises of A12, here a reload to 1 and then 0.
private def lines540 := writes s540 [(0xc002, 3), (0xc001, 1), (0xc000, 0)]
#guard !(a12Rise lines540 0).irq
#guard (a12Rise (a12Rise lines540 0) 300).irq
#guard !(a12Rise (a12Rise (writes s540 [(0xc002, 1), (0xc001, 1), (0xc000, 0)]) 0) 300).irq

/-! ## MMC1 clones -/

/-- Shift five bits into the MMC1, lowest first. -/
private def serial (addr value : Nat) : List (Nat × UInt8) :=
  (List.range 5).map fun i ↦ (addr, ((value >>> i) &&& 1).toUInt8)
/-- Shift four bits into the outer bank of mapper 543. -/
private def outer543 (value : Nat) : List (Nat × UInt8) :=
  (List.range 4).map fun i ↦ (0x5000, (((value >>> i) &&& 1) * 8).toUInt8)

private def s543 := plug 543 0 { prg := 2048, chr := 0, chrRam := 32, work := 64 }
#guard prgBanks s543 16 == [0, 0, 15, 15]
#guard prgBanks (writes s543 (serial 0xe000 5 ++ outer543 0xa)) 16 == [37, 37, 47, 47]
#guard prgBanks (writes s543 ((outer543 0xa).take 3)) 16 == [0, 0, 15, 15]
-- The MMC1 drops the second of two writes on consecutive cycles, as INC makes them.
private def twice543 (gap : Nat) : State :=
  (serial 0xe000 6).zipIdx.foldl (init := s543) fun s ((addr, v), i) ↦
    (s.cpuWrite addr v (20 * i + 10).toUInt32).cpuWrite addr 1 (20 * i + 10 + gap).toUInt32
#guard prgBanks (twice543 1) 16 == [6, 6, 15, 15]
#guard prgBanks (twice543 2) 16 == [5, 5, 15, 15]
#guard [0xa, 0xb, 0xe, 0xf].map (fun n ↦ cpuAt (writes s543 (outer543 n)) 0x6000) ==
  [32, 40, 48, 56].map fun kib ↦ some (.work, kib)
#guard [(8, 0), (8, 8), (9, 0), (9, 8)].map (fun (n, c) ↦
  cpuAt (writes s543 (outer543 n ++ serial 0xa000 c)) 0x6000) ==
  [0, 8, 16, 24].map fun kib ↦ some (.work, kib)

private def s550 := plug 550 0 { prg := 512, chr := 128 }
#guard cpu (writes s550 [(0x7002, 0), (0x8000, 0x12)]) ==
  [some (.work, 0), some (.prg, 160), some (.prg, 168), some (.prg, 176), some (.prg, 184)]
#guard chr8 (writes s550 [(0x7002, 0), (0x8000, 0x12)]) == 6
#guard cpuAt (writes s550 [(0x7003, 0), (0x8000, 0)]) 0x8000 == some (.prg, 192)
#guard prgBanks (writes s550 ((0x7006, 0) :: serial 0xe000 2)) 16 == [26, 26, 31, 31]
#guard (chrBanks (writes s550 ((0x7006, 0) :: serial 0xa000 4)))[0]! == 112
#guard prgBanks (writes s550 [(0x700e, 0), (0x7000, 0)]) 16 == [24, 24, 31, 31]
#guard prgBanks (writes s550 [(0x6006, 0)]) 16 == prgBanks s550 16
#guard prgBanks (writes s550 [(0x700e, 0)]).softReset 16 == prgBanks s550 16
#guard namePages (writes s550 (serial 0x8000 0xe)) == [0, 1, 0, 1]

/-! ## Banks for each tile -/

private def s514 := plug 514 0 { prg := 2048, chr := 0, chrRam := 8 }
#guard cpuAt (writes s514 [(0x8000, 5)]) 0xc000 == some (.prg, 176)
#guard namePages (writes s514 [(0x8000, 0)]) == [0, 0, 1, 1]
#guard namePages (writes s514 [(0x8000, 0x40)]) == [0, 1, 0, 1]
-- The lower page follows the name table, and the upper one stays.
#guard [0x80, 0xc0].map (fun mode ↦
  [0x2000, 0x2400, 0x2800, 0x2c00].map (fetchAfter (writes s514 [(0x8000, mode)]) · 0x0010)) ==
  [[0, 0, 4, 4], [0, 4, 0, 4]]
#guard fetchAfter (writes s514 [(0x8000, 0x80)]) 0x2000 0x1010 == 4
#guard fetchAfter s514 0x2800 0x0010 == 0
private def seam514 := ((writes s514 [(0x8000, 0x80)]).observe 0x2800 0).observe 0x10 2
#guard (seam514.ppuWrite 0x10 0x99).chrRam[0x10]! == 0x99

private def s518 := plug 518 0 { prg := 2048, chr := 0, chrRam := 8, work := 136 }
#guard cpu (writes s518 [(0x5000, 0x43)]) ==
  [some (.work, 128), some (.prg, 1072), some (.prg, 1080), some (.prg, 0), some (.prg, 8)]
#guard cpu (writes s518 [(0x5200, 4), (0x5000, 3)]) ==
  [some (.work, 128), some (.prg, 96), some (.prg, 104), some (.prg, 112), some (.prg, 120)]
-- Bit 6 selects the expansion cartridge, the second 1 MiB, in the 32 KiB mode too.
#guard cpuAt (writes s518 [(0x5200, 4), (0x5000, 0x43)]) 0xc000 == some (.prg, 1024 + 112)
#guard cpuAt (writes s518 [(0x5000, 0x82)]) 0x8000 == some (.work, 32)
#guard cpuAt (writes s518 [(0x5000, 0x82)]) 0xc000 == some (.prg, 0)
#guard namePages (writes s518 [(0x5200, 1)]) == [0, 0, 1, 1]
#guard [0x2000, 0x2400].map (fetchAfter (writes s518 [(0x5200, 2)]) · 0x0010) == [0, 4]
#guard read s518 0x5300 == 0x8f

private def s547 := plug 547 0 { prg := 640, chrRam := 8, work := 16 }
#guard cpu (writes s547 [(0xd000, 9), (0xd200, 0x45), (0xd300, 3), (0xd400, 0x40)]) ==
  [some (.work, 12), some (.prg, 168), some (.prg, 24), some (.prg, 128), some (.prg, 632)]
#guard cpuAt (writes s547 [(0xd100, 1)]) 0x7000 == some (.work, 4)
#guard ppuAt (writes s547 [(0xd500, 1)]) 0 == some (.chrRam, 4)
#guard ppuAt s547 0x1000 == some (.chrRam, 4)
#guard namePages (writes s547 [(0xda00, 2)]) == [0, 0, 1, 1]
#guard cyclesToIrq (writes s547 [(0xd600, 0xf0), (0xd700, 0xff), (0xd900, 2)]) == some 16
#guard cyclesToIrq (writes s547 [(0xd600, 0xf0), (0xd700, 0xff), (0xd900, 2), (0xd800, 0)]) == none
-- An acknowledgement turns the counter on without the latch.
#guard cyclesToIrq (writes s547 [(0xd600, 0xf0), (0xd700, 0xff), (0xd900, 1), (0xd800, 0)]) 70000 ==
  some 65536
-- Row $30, column $21 is the first kanji, glyph $401. Row $24, column $46 is a
-- hiragana, glyph $286.
private def translate (row column part : UInt8) : Nat × Nat :=
  let s := writes s547 [(0xdb00, part), (0xdc00, column), (0xdd00, row)]
  (read s 0xdc00, read s 0xdd00)
#guard translate 0x30 0x21 0 == (4, 0x50)
#guard translate 0x30 0x21 7 == (7, 0xd0)
#guard translate 0x24 0x46 2 == (0x1a, 0x4a)
/-- Name table byte 5 and its QTRAM byte. -/
private def tile547 (extra : UInt8) : State :=
  ((writes s547 [(0xda00, 1)]).ppuWrite 0x2005 extra).ppuWrite 0x2006 1
private def background547 (extra : UInt8) (pattern : Nat) : Nat :=
  fetchAfter ((tile547 extra).observe 0x2005 0) 0x23c1 pattern
-- RAM takes only the lowest bank bit. The font has banks of 2 KiB and one plane.
#guard [0, 1, 2].map (background547 · 0x1010) == [0, 4, 0]
#guard [0x50, 0x51].map (background547 · 0x0000) == [32, 34]
#guard [0x50, 0xd0].map (background547 · 0x0008) == [0, 0xff]
-- Sprites use the plain windows, and writes in this mode miss the console's RAM.
#guard (((tile547 0x50).observe 0x2005 0).observe 0x1010 2 |>.ppuRead 0x1010) == 4
#guard (tile547 0x50).ciram[5]! == s547.ciram[5]!
#guard (tile547 0x50).inner[5]! == 0x50

private def s560 (submapper : Nat) : State := plug 560 submapper { prg := 64 }
private def toggled (submapper : Nat) := writes (s560 submapper) [(0x8000, 0)]
#guard cpuAt (s560 0) 0x8000 == some (.prg, 32)
#guard cpuAt (toggled 0) 0x8000 == some (.prg, 0)
#guard cpuAt (writes (toggled 0) [(0xffff, 0xff)]) 0x8000 == some (.prg, 32)
#guard cpuAt (toggled 0).softReset 0x8000 == some (.prg, 32)
-- Plane 1 of the plain mode lies 64 KiB up. Hongda's large tiles are 2 KiB apart.
#guard [0x0000, 0x0008, 0x1008].map (fetchAfter (toggled 0) 0x2000) == [0, 64, 66]
private def large (submapper : Nat) (extra : UInt8) := (s560 submapper).ppuWrite 0x2405 extra
#guard [0x0000, 0x0008, 0x0800].map (fetchAfter (large 0 0xc5) 0x2005) == [10, 10, 11]
#guard fetchAfter (large 0 0xc5) 0x2006 0x0000 != 10
-- Subor's are 4 KiB apart. Bits 6 and 7 switch the two planes.
#guard [0x0000, 0x0008].map (fetchAfter (large 1 0x85) 0x2005) == [20, 0]
#guard [0x0000, 0x0008].map (fetchAfter (large 1 0x45) 0x2005) == [0, 20]
#guard fetchAfter (large 1 0x05) 0x2005 0x0c00 == 3

/-! ## Discrete logic -/

private def s515 := plug 515 0 { prg := 1536, chr := 0, chrRam := 8 }
#guard (cpu (writes s515 [(0x8000, 0x85)])).drop 1 ==
  [some (.prg, 592), some (.prg, 600), some (.prg, 1520), some (.prg, 1528)]
#guard cpuAt (writes s515 [(0x8000, 5)]) 0x8000 == some (.prg, 80)
#guard cpuAt (writes s515 [(0x8001, 5), (0xa000, 5)]) 0x8000 == some (.prg, 0)
#guard cpuAt (plug 515 0 { prg := 1024 }) 0x8000 == none
#guard cpuAt (writes (plug 515 0 { prg := 1024 }) [(0x8000, 0x83)]) 0x8000 == some (.prg, 48)

#guard (cpu (writes (plug 517 0 { prg := 512 }) [(0xbfff, 9)])).drop 1 ==
  [some (.prg, 144), some (.prg, 152), some (.prg, 496), some (.prg, 504)]

private def s519 := plug 519 0 { prg := 1024, chr := 256, switches := 5 }
#guard prgBanks (writes s519 [(0x80a5, 0x86)]) 16 == [37, 37, 37, 37]
#guard prgBanks (writes s519 [(0x8025, 0x86)]) 16 == [36, 36, 37, 37]
#guard chr8 (writes s519 [(0x80a5, 0x86)]) == 6
#guard namePages (writes s519 [(0x80a5, 0x86)]) == [0, 0, 1, 1]
#guard namePages (writes s519 [(0x80a5, 6)]) == [0, 1, 0, 1]
-- The lock leaves the inner pattern bank free.
#guard chr8 (writes s519 [(0x8125, 4), (0x8000, 0x8b)]) == 7
#guard prgBanks (writes s519 [(0x8125, 4), (0x8000, 0x8b)]) 16 == [36, 36, 37, 37]
#guard prgBanks (writes s519 [(0x8125, 4)]).softReset 16 == [0, 0, 1, 1]
private def numbered519 : State := { s519 with prg := ⟨(Array.range 0x8000).map Nat.toUInt8⟩ }
#guard read (writes numbered519 [(0x8040, 0)]) 0x8123 == 0x25
#guard read (writes numbered519 [(0x8000, 0)]) 0x8123 == 0x23

private def s521 := plug 521 0 { prg := 144 }
#guard prgBanks (writes s521 [(0x5020, 2)]) 16 == [2, 2, 8, 8]
#guard prgBanks (writes s521 [(0x5030, 2), (0x5010, 2)]) 16 == [0, 0, 8, 8]

private def s525 := plug 525 0 { prg := 128 }
#guard prgBanks (writes s525 [(0x8000, 6)]) 16 == [3, 3, 7, 7]
#guard chrBanks (writes s525 [(0xb006, 9), (0xb001, 5), (0xa002, 7)]) == [0, 5, 0, 0, 0, 0, 9, 0]
#guard namePages (writes s525 [(0x9000, 1)]) == [0, 0, 1, 1]

private def s526 := plug 526 0 { prg := 128, vertical := true }
#guard prgBanks (writes s526 [(0x800a, 4), (0x8003, 7)]) == [12, 13, 4, 15]
#guard chrBanks (writes s526 [(0x800a, 4), (0x8003, 7)]) == [0, 0, 0, 7, 0, 0, 0, 0]
-- The page expects the mask $800F.
#guard prgBanks (writes s526 [(0xf7fa, 4), (0x7ffa, 5)]) == [12, 13, 4, 15]
#guard cyclesToIrq s526 == some 4096
#guard (after s526 8191).irq && !(after s526 8192).irq
private def late526 := after s526 100
#guard [0x800c, 0x800d, 0x800e, 0x800f].map (fun a ↦ cyclesToIrq (writes late526 [(a, 0)])) ==
  [some 3996, some 4096, some 3996, some 4096]

-- The ROM holds $1F at $FC00 and $18 at $E000. Low bits win on the bus.
private def s533 := plug 533 0 { prg := 32, chr := 16 }
#guard chr8 (writes s533 [(0xfc00, 0xff)]) == 1
#guard chr8 (writes s533 [(0x8000, 0xff)]) == 0
#guard read (writes s533 [(0xfc00, 0xff)]) 0xe000 == 0x11
#guard read (writes s533 [(0xfc00, 0xff)]) 0xf000 == 0x1c

private def s535 := plug 535 0 { prg := 128, chr := 0, chrRam := 8, work := 0 }
#guard [0x6000, 0x8000, 0xb000, 0xb800, 0xbfff, 0xc000, 0xd7ff, 0xd800, 0xe000].map
    (cpuAt (writes s535 [(0xf000, 9)])) ==
  [some (.prg, 72), some (.prg, 96), some (.prg, 108), some (.inner, 6), some (.inner, 7),
   some (.inner, 0), some (.inner, 5), some (.prg, 118), some (.prg, 120)]
#guard cyclesToIrq (writes s535 [(0xe000, 2)]) == some 7560
#guard cyclesToIrq (writes s535 [(0xe000, 1)]) == none
#guard !(writes (after (writes s535 [(0xe000, 2)]) 7560) [(0xe000, 2)]).irq

-- The page's table of both banks for every value.
private def s538 := plug 538 0 { prg := 128 }
#guard (List.range 16).map (fun v ↦ (cpu (writes s538 [(0xc000, v.toUInt8)])).take 2) ==
  (List.zip [1, 1, 3, 3, 5, 5, 7, 7, 9, 9, 11, 11, 13, 13, 15, 15]
    [0, 10, 2, 10, 4, 10, 6, 10, 8, 8, 10, 10, 12, 12, 14, 14]).map
    fun (a, b) ↦ [some (Memory.prg, 8 * a), some (Memory.prg, 8 * b)]
#guard cpu (writes s538 [(0xe000, 5)]) ==
  [some (.prg, 8), some (.prg, 0), some (.prg, 104), some (.prg, 112), some (.prg, 120)]

private def s539 := plug 539 0 { prg := 128, chr := 0, chrRam := 8 }
#guard (cpu (writes s539 [(0xa000, 5)])) ==
  [some (.prg, 104), some (.prg, 96), some (.prg, 40), some (.work, 0), some (.prg, 120)]
#guard namePages (writes s539 [(0xffff, 8)]) == [0, 0, 1, 1]
#guard namePages (writes s539 [(0xffff, 0)]) == [0, 1, 0, 1]
-- Each address in the overlays keeps its own byte, and its neighbors show ROM.
private def overlays : List Nat :=
  [0x6000, 0x60ff, 0x6200, 0x62ff, 0x6400, 0x65ff, 0x8200, 0x82ff, 0xc000, 0xcfff, 0xd000, 0xd1ff,
   0xdf00, 0xdfff]
private def filled := writes s539 (overlays.zipIdx.map fun (a, i) ↦ (a, (i + 200).toUInt8))
#guard overlays.map (read filled) == (List.range 14).map (· + 200)
#guard [0x6100, 0x61ff, 0x6300, 0x6600, 0x8100, 0x8300, 0xd200, 0xdeff].map (read filled) ==
  [104, 104, 104, 105, 96, 96, 116, 119]

private def s541 := plug 541 0 { prg := 1024, chr := 0, chrRam := 8 }
#guard prgBanks (writes s541 [(0xc02f, 0)]) 16 == [11, 11, 11, 11]
#guard prgBanks (writes s541 [(0xc02c, 0)]) 16 == [10, 10, 11, 11]
#guard namePages (writes s541 [(0xc02f, 0)]) == [0, 1, 0, 1]
#guard namePages (writes s541 [(0xc02e, 0)]) == [0, 0, 1, 1]
#guard prgBanks (writes s541 [(0x802f, 0)]) 16 == prgBanks s541 16

private def s548 := plug 548 0 { prg := 128, chr := 0, chrRam := 8 }
#guard prgBanks s548 16 == [7, 7, 3, 3]
#guard prgBanks (writes s548 [(0x480c, 0)]) 16 == [7, 7, 3, 3]
#guard prgBanks (writes s548 [(0x480c, 0), (0x5000, 0)]) 16 == [6, 6, 3, 3]
#guard prgBanks (writes s548 [(0x4824, 0), (0x57ff, 0)]) 16 == [0, 0, 3, 3]
private def counting548 := writes s548 [(0x4800, 0)]
#guard cyclesToIrq counting548 == some 23680
#guard cyclesToIrq (writes s548 [(0x4804, 0)]) == none
#guard (after counting548 24319).irq && !(after counting548 24320).irq

private def s549 := plug 549 0 { prg := 128, chr := 0, chrRam := 8 }
#guard cpu (writes s549 [(0xd95b, 0)]) ==
  [some (.prg, 48), some (.prg, 64), some (.prg, 72), some (.prg, 80), some (.prg, 88)]
#guard (cpu (writes s549 [(0xd93f, 0)]))[0]! == some (.prg, 120)
#guard (cpu (writes s549 [(0xd95a, 0), (0xc95b, 0)]))[0]! == some (.prg, 0)

private def s551 := plug 551 0 { prg := 1024, chr := 256 }
#guard [0, 2, 4, 6].map (fun mode ↦
  prgBanks (writes s551 [(0x4802, 2), (0x4801, 5), (0x4800, mode)]) 16) ==
  [[20, 20, 21, 21], [21, 21, 23, 23], [21, 21, 21, 21], [21, 21, 23, 23]]
#guard prgBanks (writes s551 [(0x4802, 2), (0x4801, 4), (0x4800, 6)]) 16 == [20, 20, 22, 22]
#guard chr8 (writes s551 [(0x4803, 9)]) == 9
#guard namePages (writes s551 [(0x4800, 1)]) == namePages s551

private def s553 := plug 553 0 { prg := 16, chr := 8 }
#guard [0x8000, 0xbfff, 0xc000, 0xffff].map (read s553) == [0x3a, 0x3a, 0, 15]

private def s554 := plug 554 0 { prg := 128 }
private def magic (s : State) (addr : Nat) : State := (s.cpuFetch addr 0).2
#guard cpu (magic s554 0xcab6) ==
  [some (.prg, 104), some (.prg, 80), some (.prg, 88), some (.prg, 48), some (.prg, 56)]
#guard [0xcab6, 0xcad6, 0xebe2, 0xee32, 0xfffc].map (fun a ↦ chr8 (magic s554 a)) ==
  [13, 5, 8, 12, 15]
#guard [0xcab4, 0xcad8, 0xebe6, 0xfff8].map (fun a ↦ chr8 (magic s554 a)) == [0, 0, 0, 0]
-- Inside the range A1 has to be high. $CABA means bank 14, and $CAB8 nothing.
#guard [0xcab8, 0xcaba, 0xcad4].map (fun a ↦ chr8 (magic s554 a)) == [0, 14, 0]
#guard chr8 (writes s554 [(0xcab6, 0)]) == 0

private def s558 := plug 558 0 { prg := 1024, chr := 0, chrRam := 8 }
-- The chip starts in bank 3. Value 1 means 2 until bit 0 of $5300 is set.
#guard cpuAt s558 0x8000 == some (.prg, 96)
#guard cpuAt (writes s558 [(0x5300, 4), (0x5000, 1)]) 0x8000 == some (.prg, 64)
#guard cpuAt (writes s558 [(0x5300, 5), (0x5000, 1)]) 0x8000 == some (.prg, 32)
#guard cpuAt (writes s558 [(0x5300, 5), (0x5000, 9), (0x5100, 1)]) 0x8000 == some (.prg, 25 * 32)
#guard cpuAt (writes s558 [(0x5300, 5), (0x5000, 9), (0x5300, 0)]) 0x8000 == some (.prg, 11 * 32)
#guard cpuAt (writes s558 [(0x5300, 5), (0x5000, 1)]).softReset 0x8000 == some (.prg, 96)
#guard cpuAt s558 0x6000 == some (.work, 0)
-- An image with the EEPROM alone has no RAM at $6000. Its output is bit 2 of $5500.
private def eeprom558 : State :=
  State.powerOn { s558 with wram := ⟨Array.replicate 512 0x5a⟩ }
#guard cpuAt eeprom558 0x6000 == none
/-- Send a read of address 0 and `extra` more clocks. Bit 0 of $5300 swaps data and clock. -/
private def read558 (straight : Bool) (extra : Nat) : Nat :=
  let start := writes eeprom558 [(0x5300, if straight then 1 else 0), (0x5200, 0)]
  let s := ([1, 1, 0] ++ List.replicate (9 + extra) (0 : UInt8)).foldl (init := start) fun s bit ↦
    if straight then writes s [(0x5200, 4 + bit), (0x5200, 6 + bit)]
    else writes s [(0x5200, 4 + 2 * bit), (0x5200, 5 + 2 * bit)]
  read s 0x5500
#guard read eeprom558 0x5500 == 4
#guard (List.range 5).map (read558 true) == [0, 0, 4, 0, 4]
#guard (List.range 5).map (read558 false) == [0, 0, 4, 0, 4]

private def s595 := plug 595 0 { prg := 512, chr := 0, chrRam := 16 }
private def shift595 (bank : Nat) : List (Nat × UInt8) :=
  (List.range 5).map fun i ↦ (0xc000, ((bank >>> i) &&& 1).toUInt8)
#guard prgBanks (writes s595 (shift595 0x13)) 16 == [19, 19, 31, 31]
#guard prgBanks (writes s595 ((0xc000, 1) :: shift595 0x13)) 16 == [19, 19, 31, 31]
#guard (List.range 4).map (fun i ↦ ppuAt s595 (0x2000 + 0x400 * i)) ==
  [8, 9, 10, 11].map fun kib ↦ some (.chrRam, kib)
-- The RAM fills $0000 to $3FFF, so that $3000 is no copy of $2000.
#guard [0x3000, 0x3c00].map (ppuAt s595) == [12, 15].map fun kib ↦ some (.chrRam, kib)
/-- Write one byte to a flash address through the bank window. -/
private def flash (addr : Nat) (value : UInt8) : List (Nat × UInt8) :=
  shift595 (addr >>> 14) ++ [(0x8000 + (addr &&& 0x3fff), value)]
private def unlock : List (Nat × UInt8) := flash 0x5555 0xaa ++ flash 0x2aaa 0x55
private def program595 : List (Nat × UInt8) := unlock ++ flash 0x5555 0xa0 ++ flash 0x10007 0x55
private def erase595 : List (Nat × UInt8) :=
  unlock ++ flash 0x5555 0x80 ++ unlock ++ flash 0x10007 0x30
-- Bank 4 holds $40 at first. Programming only clears bits, and erasing sets them.
#guard (writes s595 program595).prg[0x10007]! == 0x40
#guard (writes s595 (erase595 ++ program595)).prg[0x10007]! == 0x55
#guard (writes s595 (erase595 ++ program595)).prg[0x10008]! == 0xff
#guard (writes s595 erase595).prg[0x11000]! == 0x44
#guard (writes s595 (flash 0x10007 0x55)).prg[0x10007]! == 0x40
-- The SST39SF040 names itself $BF, $B7 until a write of $F0.
private def named595 := writes s595 (unlock ++ flash 0x5555 0x90)
#guard [0x8000, 0x8001].map (read named595) == [0xbf, 0xb7]
#guard read (writes named595 [(0x8000, 0xf0), (0xc000, 0)]) 0xc000 == 0xf0

/-! ## Rainbow -/

private def s682 := plug 682 0 { prg := 1024, chr := 512, chrRam := 32, work := 32 }
private def eighths (s : State) : List (Option (Memory × Nat)) :=
  (List.range 8).map fun i ↦ cpuAt s (0x8000 + 0x1000 * i)
#guard eighths s682 == (List.range 8).map fun i ↦ some (Memory.prg, 4 * i)
#guard eighths (writes s682 [(0x4100, 1), (0x4118, 2), (0x411c, 5)]) ==
  [32, 36, 40, 44, 80, 84, 88, 92].map fun kib ↦ some (Memory.prg, kib)
#guard eighths (writes s682 [(0x4100, 2), (0x4118, 2), (0x411c, 5), (0x411e, 9)]) ==
  [32, 36, 40, 44, 40, 44, 72, 76].map fun kib ↦ some (Memory.prg, kib)
#guard eighths (writes s682 [(0x4100, 3), (0x4118, 2), (0x411a, 1), (0x411c, 5), (0x411e, 9)]) ==
  [16, 20, 8, 12, 40, 44, 72, 76].map fun kib ↦ some (Memory.prg, kib)
#guard cpuAt (writes s682 [(0x4100, 4), (0x411f, 9), (0x410f, 0x80)]) 0xf000 == some (.work, 4)
#guard cpuAt (writes s682 [(0x4116, 1), (0x4106, 0x80)]) 0x7000 == some (.work, 12)
#guard cpuAt (writes s682 [(0x4100, 0x80), (0x4117, 1), (0x4107, 0xc0)]) 0x7000 == some (.inner, 4)
#guard cpuAt s682 0x4800 == some (.inner, 6)
#guard cpuAt (writes s682 [(0x4115, 1)]) 0x5000 == some (.inner, 4)
#guard [(0, 1), (1, 1), (2, 1), (3, 1)].map (fun (mode, bank) ↦
  chrBanks (writes s682 [(0x4120, mode), (0x4140, bank), (0x4131, 1), (0x4141, 2)])) ==
  [[8, 9, 10, 11, 12, 13, 14, 15], [4, 5, 6, 7, 8, 9, 10, 11], [2, 3, 4, 5, 0, 1, 0, 1],
   [1, 258, 0, 0, 0, 0, 0, 0]]
#guard ppuAt (writes s682 [(0x4120, 0x40)]) 0 == some (.chrRam, 0)
#guard ppuAt (writes s682 [(0x4120, 0x80)]) 0x1000 == some (.inner, 0)
-- Windows of 512 bytes show both halves of 1 KiB.
private def small682 := writes s682 [(0x4120, 4), (0x4140, 6), (0x4141, 9), (0x414f, 31)]
#guard [0x0000, 0x0200, 0x1e00].map (fun a ↦ small682.ppuRead a) == [3, 4, 15]
-- The same windows take writes to pattern RAM. Bank 9 of 512 bytes starts at $1200.
private def small682Ram := (writes small682 [(0x4120, 0x44)]).ppuWrite 0x0205 0x77
#guard (small682Ram.chrRam[0x1205]!, small682Ram.chrRam[0x0e05]!, small682Ram.ppuRead 0x0205) == (0x77, 3, 0x77)
-- $4190 is readable, and the vector control next to it is not.
#guard read (writes s682 [(0x4190, 1), (0x416b, 0)]) 0x4190 == 1
#guard namePages s682 == [0, 0, 1, 1]
#guard ppuAt (writes s682 [(0x412b, 0x40), (0x4127, 5)]) 0x2400 == some (.chrRam, 5)
#guard ppuAt (writes s682 [(0x412b, 0x80), (0x4127, 3)]) 0x2400 == some (.inner, 3)
-- The cycle counter stops or goes on after the acknowledgement.
private def timer682 (control : UInt8) := writes s682 [(0x4159, 100), (0x415a, control)]
#guard cyclesToIrq (timer682 1) == some 100
#guard cyclesToIrq (timer682 0) == none
#guard cyclesToIrq (writes (after (timer682 1) 100) [(0x415b, 0)]) == none
#guard cyclesToIrq (writes (after (timer682 3) 100) [(0x415b, 0)]) == some 100
#guard read (after (timer682 1) 100) 0x4161 == 0x40
-- Three equal reads start a line. Offset 135 is 270 dots or 90 CPU cycles.
private def newLine (s : State) : State :=
  Nat.repeat (fun s ↦ (s.ppuFetch 0x2000).2) 3 (s.ppuFetch 0).2
private def busy (s : State) (cycles : Nat) : State :=
  Nat.repeat (fun s ↦ (s.ppuFetch 0x0010).2.tick) cycles s
private def line682 (latch : UInt8) :=
  newLine (busy (newLine (writes s682 [(0x4150, latch), (0x4151, 0)])) 100)
#guard [89, 90].map (fun n ↦ (busy (line682 1) n).irq) == [false, true]
#guard !(busy (line682 2) 113).irq
#guard (read s682 0x4150, read (busy (line682 9) 1) 0x4150) == (0xff, 1)
#guard [84, 85].map (fun n ↦ read (busy (line682 9) n) 0x4151) == [0x40, 0xc0]
#guard read (after (line682 9) 4) 0x4151 == 0
#guard !((busy (line682 1) 90).cpuFetch 0x4151 0).2.irq
-- The address counter walks through the board's RAM.
private def walked := writes s682 [(0x415c, 1), (0x415d, 2), (0x415e, 3), (0x415f, 7), (0x415f, 8)]
#guard [0x102, 0x105].map (fun i ↦ walked.inner[i]!) == [7, 8]
#guard read (writes walked [(0x415d, 5)]) 0x415f == 8
private def vectors682 := writes s682
  [(0x416c, 0x12), (0x416d, 0x34), (0x416e, 0x56), (0x416f, 0x78), (0x416b, 1)]
#guard [0xfffa, 0xfffb, 0xfffe].map (read vectors682) == [0x34, 0x12, 31]
#guard [0xfffa, 0xfffe, 0xffff].map (read (writes vectors682 [(0x416b, 2)])) == [31, 0x78, 0x56]
-- Each tile takes a color and a bank of 4 KiB from the board's RAM.
private def extended (control : UInt8) (addr : Nat) : Nat :=
  let s := (writes s682 [(0x412a, control), (0x5405, 0x83)]).observe 0x2005 0
  ((s.observe 0x23c1 2).observe addr 4 |>.ppuRead addr).toNat
#guard [4, 5, 6, 7].map (extended · 0x23c1) == [0, 0xaa, 0, 0xaa]
#guard [4, 5, 6, 7].map (extended · 0x0810) == [2, 2, 14, 14]
-- The fill mode covers the picture only.
private def fill682 := writes s682 [(0x4124, 0x77), (0x4125, 1), (0x412a, 0x20)]
#guard [0x2005, 0x23c1].map ((newLine fill682).ppuRead ·) == [0x77, 0x55]
#guard [0x2005, 0x23c1].map (fill682.ppuRead ·) == [0, 0]

end Lemurs.NES.Boards.Extended512Tests
