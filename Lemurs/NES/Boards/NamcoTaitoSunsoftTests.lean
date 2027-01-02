import Lemurs.NES.Boards.Probe

/-!
# Namco, Taito and Sunsoft boards against their documentation

Each expected bank comes from the page that the board names as its source.
-/
namespace Lemurs.NES.Boards.NamcoTaitoSunsoftTests
open Probe

/-- The byte that the CPU reads while $5A is on its bus. -/
private def read (s : State) (addr : Nat) : UInt8 := (s.cpuFetch addr 0x5a).1
/-- Let the mapper chip run for some CPU cycles. -/
private def wait (s : State) (cycles : Nat) : State :=
  (List.range cycles).foldl (fun s _ ↦ s.tick) s
/-- Write a byte and read it back. -/
private def keeps (s : State) (addr : Nat) : Bool := read (s.cpuWrite addr 0xc4) addr == 0xc4

/-! ## Namco 129 and 163 -/

private def n163 (writes_ : List (Nat × UInt8)) (image : Image := { chr := 256 }) : State :=
  writes (plug 19 3 image) writes_

#guard prgBanks (n163 [(0xe000, 0xc5), (0xefff, 0xc6), (0xf000, 0xc7)]) == [5, 6, 7, 31]
-- The power-on state is a choice, because the page calls it unknown.
#guard prgBanks (n163 []) == [0, 1, 30, 31]
#guard [false, true].map (fun vertical ↦ namePages (n163 [] { chr := 256, vertical })) ==
  [[0, 0, 1, 1], [0, 1, 0, 1]]
#guard chrBanks (n163 [(0x8000, 9), (0x8800, 8), (0x9000, 7), (0x9fff, 6),
  (0xa000, 5), (0xa800, 4), (0xb000, 3), (0xb800, 0xdf)]) == [9, 8, 7, 6, 5, 4, 3, 0xdf]
-- Pattern banks from $E0 up show the console's RAM, even banks its first page.
#guard ppuAt (n163 [(0x8000, 0xe2)]) 0x0000 == some (.names, 0)
#guard ppuAt (n163 [(0xb800, 0xff)]) 0x1c00 == some (.names, 1)
-- Bit 6 of $E800 turns that off for the lower table and bit 7 for the upper one.
#guard ppuAt (n163 [(0x8000, 0xe2), (0xe800, 0x40)]) 0x0000 == some (.chr, 0xe2)
#guard ppuAt (n163 [(0xb800, 0xff), (0xe800, 0x40)]) 0x1c00 == some (.names, 1)
#guard ppuAt (n163 [(0xb800, 0xff), (0xe800, 0x80)]) 0x1c00 == some (.chr, 0xff)
-- Name tables never show the last 32 banks of the ROM.
#guard (List.range 4).map (ppuAt (n163 [(0xc000, 0xe1), (0xc800, 0xdf), (0xd000, 2), (0xd800, 0xfe),
  (0xe800, 0xc0)]) <| 0x2000 + 0x400 * ·) ==
  [some (.names, 1), some (.chr, 0xdf), some (.chr, 2), some (.names, 0)]
-- With a pattern ROM and 32 KiB of pattern RAM, the high banks show that RAM.
#guard ppuAt (n163 [(0x8000, 0xe2)] { chr := 256, chrRam := 32 }) 0x0000 == some (.chrRam, 2)
#guard ppuAt (n163 [(0x8000, 0x42)] { chr := 256, chrRam := 32 }) 0x0000 == some (.chr, 0x42)
#guard ppuAt (n163 [(0x8000, 0xe3)] { chr := 0, chrRam := 32 }) 0x0000 == some (.names, 1)
-- The upper half of $F800 has to be 4, and each low bit protects 2 KiB.
#guard [0x6000, 0x6800, 0x7000, 0x7800].map (keeps (n163 [(0xf800, 0x42)])) == [true, false, true, true]
#guard [0x6000, 0x6800, 0x7000, 0x7800].map (keeps (n163 [(0xf800, 0x52)])) == List.replicate 4 false
#guard read (n163 [(0xf800, 0)]) 0x7c00 == 7
-- The counter is 15 bits wide, can be read, and stops at $7FFF.
#guard cyclesToIrq (n163 [(0x5000, 0xf0), (0x5800, 0xff)]) == some 15
#guard cyclesToIrq (n163 [(0x5000, 0xf0), (0x5800, 0x7f)]) 100 == none
#guard read (wait (n163 [(0x5000, 0xfe), (0x5800, 0x80)]) 3) 0x57ff == 0x01
#guard read (wait (n163 [(0x5000, 0xfe), (0x5800, 0x80)]) 3) 0x5fff == 0x01
private def n163Rang : State := wait (n163 [(0x5000, 0xf0), (0x5800, 0xff)]) 40
#guard n163Rang.irq && read n163Rang 0x5000 == 0xff && read n163Rang 0x5800 == 0x7f
-- A read leaves the request alone, and a write to either half answers it.
#guard (n163Rang.cpuFetch 0x5000 0).2.irq
#guard [0x5000, 0x5800].map (fun a ↦ (n163Rang.cpuWrite a 0).irq) == [false, false]
#guard [0, 1, 2, 3, 4, 5].all fun sub ↦ (Boards.find 19 sub).isSome
#guard (Boards.find 19 6).isNone

/-! ## Namco 175 and 340 -/

private def small (submapper : Nat) (writes_ : List (Nat × UInt8)) : State :=
  writes (plug 210 submapper { chr := 256, vertical := true }) writes_

#guard prgBanks (small 1 [(0xe000, 0xc5), (0xe800, 0xc6), (0xf7ff, 0xc7)]) == [5, 6, 7, 31]
#guard chrBanks (small 2 [(0x8000, 0xff), (0x9800, 0xe0), (0xb800, 1)]) == [0xff, 0, 0, 0xe0, 0, 0, 0, 1]
#guard [0, 1, 2].map (fun s ↦ cpuAt (small s [(0xc000, 1)]) 0x6000) ==
  [some (.work, 0), some (.work, 0), none]
#guard cpuAt (small 1 [(0xc000, 0xfe)]) 0x6000 == none
#guard [0x00, 0x40, 0x80, 0xc0].map (fun v ↦ namePages (small 2 [(0xe000, v)])) ==
  [[0, 0, 0, 0], [0, 1, 0, 1], [1, 1, 1, 1], [0, 0, 1, 1]]
#guard namePages (small 1 [(0xe000, 0xc0)]) == [0, 1, 0, 1]
#guard namePages (small 0 [(0xe000, 0xc0)]) == [0, 0, 1, 1]
-- Family Circuit '91 depends on 2 KiB that repeat.
#guard cpuAt (writes (plug 210 1 { work := 2 }) [(0xc000, 1)]) 0x7c00 == some (.work, 1)
-- Neither chip has the counter of the 163.
#guard cyclesToIrq (small 1 [(0x5000, 0xf0), (0x5800, 0xff)]) 100 == none

/-! ## Taito TC0190 and TC0690 -/

private def taitoBanks : List (Nat × UInt8) :=
  [(0x8000, 5), (0x8001, 6), (0x8002, 9), (0x8003, 7), (0xa000, 1), (0xa001, 2), (0xa002, 3), (0xbfff, 4)]

#guard [33, 48].all fun m ↦ prgBanks (writes (plug m) taitoBanks) == [5, 6, 30, 31]
-- The 2 KiB banks keep their lowest bit.
#guard [33, 48].all fun m ↦ chrBanks (writes (plug m) taitoBanks) == [18, 19, 14, 15, 1, 2, 3, 4]
#guard [0, 0x40].map (fun v ↦ namePages (writes (plug 33) [(0x8000, v)])) == [[0, 1, 0, 1], [0, 0, 1, 1]]
#guard [0, 0x40].map (fun v ↦ namePages (writes (plug 48) [(0xe000, v)])) == [[0, 1, 0, 1], [0, 0, 1, 1]]
-- Each chip ignores the other one's mirroring register.
#guard namePages (writes (plug 33) [(0xe000, 0x40)]) == [0, 1, 0, 1]
#guard namePages (writes (plug 48) [(0x8000, 0x40)]) == [0, 1, 0, 1]

/-- The pattern reads of one picture line with sprites in the upper table. -/
private def line (s : State) : State :=
  [0x2000, 0x1000, 0x2000, 0x0000].foldl (fun s a ↦ (s.ppuFetch a).2) s
/-- How many lines pass before the request. -/
private def lines (s : State) (limit : Nat := 300) : Option Nat := Id.run do
  let mut s := s
  for i in [:limit] do
    if (wait s 6).irq then return some i
    s := line s
  return none
private def tc0690 (submapper : Nat) (latch : UInt8) (more : List (Nat × UInt8) := []) : State :=
  writes (plug 48 submapper) ([(0xc000, latch), (0xc001, 0), (0xc002, 0)] ++ more)

-- An MMC3 with the inverse latch, 6, requests after 7 lines.
#guard lines (tc0690 0 0xf9) == some 7
#guard lines (tc0690 1 0xf9) == some 8
#guard lines (tc0690 0 0xf9 [(0xc003, 0)]) == none
#guard lines (plug 33) == none
-- Submapper 0 counts as A12 falls and submapper 1 as it rises.
private def rise (s : State) : State := (s.ppuFetch 0x1000).2
private def fall (s : State) : State := (s.ppuFetch 0x0000).2
#guard !(rise (tc0690 0 0xff)).irq && (fall (rise (tc0690 0 0xff))).irq
-- The name tables do not reach the counter.
#guard !((rise (tc0690 0 0xff)).ppuFetch 0x2000).2.irq
-- One line loads the latch, the next one wraps, and 6 CPU cycles follow.
private def late : State := rise (fall (rise (tc0690 1 0xff)))
#guard cyclesToIrq late == some 6
#guard cyclesToIrq (fall (rise (tc0690 1 0xff))) 100 == none
-- $C001 and $C003 both take the request back, also if $C002 follows.
private def rang48 : State := fall (rise (tc0690 0 0xff))
#guard [0xc001, 0xc003].map (fun a ↦ (rang48.cpuWrite a 0).irq) == [false, false]
#guard [0xc001, 0xc003].map (fun a ↦ (writes rang48 [(a, 0), (0xc002, 0)]).irq) == [false, false]

/-! ## Taito X1-005 -/

private def x1005 (mapper : Nat) (writes_ : List (Nat × UInt8)) : State :=
  writes (plug mapper 0 { chr := 256 }) writes_
private def x1005Banks : List (Nat × UInt8) :=
  [(0x7ef0, 9), (0x7ef1, 7), (0x7ef2, 1), (0x7ef3, 2), (0x7ef4, 3), (0x7ef5, 0x84),
   (0x7efa, 5), (0x7efd, 6), (0x7efe, 7)]

#guard [80, 207].all fun m ↦ prgBanks (x1005 m x1005Banks) == [5, 6, 7, 31]
#guard chrBanks (x1005 80 x1005Banks) == [8, 9, 6, 7, 1, 2, 3, 0x84]
#guard chrBanks (x1005 207 x1005Banks) == [8, 9, 6, 7, 1, 2, 3, 4]
-- The registers repeat at $7E7x and nowhere else.
#guard prgBanks (x1005 80 [(0x7e7b, 5), (0x7dfc, 6), (0x7efc, 2)]) == [5, 2, 0, 31]
#guard [0, 1].map (fun v ↦ namePages (x1005 80 [(0x7ef6, v)])) == [[0, 0, 1, 1], [0, 1, 0, 1]]
#guard namePages (x1005 80 [(0x7ef6, 1), (0x7ef7, 0)]) == [0, 1, 0, 1]
-- On mapper 207 the top bit of two pattern banks picks each page.
#guard namePages (x1005 207 [(0x7ef0, 0x80), (0x7ef1, 0x7f), (0x7ef6, 1)]) == [1, 1, 0, 0]
#guard namePages (x1005 207 [(0x7ef0, 0), (0x7ef1, 0x80)]) == [0, 0, 1, 1]
-- $A3 opens 128 bytes that repeat once.
#guard read ((x1005 80 [(0x7ef8, 0xa3)]).cpuWrite 0x7f05 0x77) 0x7f85 == 0x77
#guard read (x1005 80 [(0x7ef9, 0xa3), (0x7f05, 0x77), (0x7ef8, 0xa2)]) 0x7f05 == 0x5a
#guard read (x1005 80 [(0x7f05, 0x77), (0x7ef8, 0xa3)]) 0x7f05 == 0
#guard read (x1005 80 [(0x7ef8, 0xa3)]) 0x6000 == 0x5a

/-! ## Taito X1-017 -/

private def x1017 (writes_ : List (Nat × UInt8)) (mapper : Nat := 82) : State :=
  writes (plug mapper 0 { prg := 512, chr := 256 }) writes_

-- One byte selects different banks because 552 reverses the address lines.
#guard prgBanks (x1017 [(0x7efa, 0x04), (0x7efb, 0x3c), (0x7efc, 0x43)]) == [1, 15, 0, 63]
#guard prgBanks (x1017 [(0x7efa, 0x20), (0x7efb, 0x01), (0x7efc, 0xd3)] 552) == [1, 32, 50, 63]
private def x1017Banks : List (Nat × UInt8) :=
  [(0x7ef0, 9), (0x7ef1, 7), (0x7ef2, 1), (0x7ef3, 2), (0x7ef4, 3), (0x7ef5, 0x84)]
#guard chrBanks (x1017 x1017Banks) == [8, 9, 6, 7, 1, 2, 3, 0x84]
#guard chrBanks (x1017 (x1017Banks ++ [(0x7ef6, 2)])) == [1, 2, 3, 0x84, 8, 9, 6, 7]
#guard [2, 3].map (fun v ↦ namePages (x1017 [(0x7ef6, v)])) == [[0, 0, 1, 1], [0, 1, 0, 1]]
-- Each key opens its own part of the 5 KiB, and closed parts read as zero.
private def x1017Ram (writes_ : List (Nat × UInt8)) : List Bool :=
  [0x6000, 0x67ff, 0x6800, 0x6fff, 0x7000, 0x73ff, 0x7400].map (keeps (x1017 writes_))
#guard x1017Ram [(0x7ef7, 0xca), (0x7ef8, 0x69), (0x7ef9, 0x84)] == [true, true, true, true, true, true, false]
#guard x1017Ram [(0x7ef7, 0x69), (0x7ef8, 0x69), (0x7ef9, 0xca)] == [false, false, true, true, false, false, false]
#guard [0x4020, 0x6000, 0x7efa, 0x7fff].map (read (x1017 [])) == [0, 0, 0, 0]
#guard read (writes (x1017 [(0x7ef7, 0xca), (0x7ef9, 0x84)]) [(0x6000, 1), (0x7000, 2), (0x7400, 3)]) 0x6000 == 1
-- After a pause the count is 16 times the latch plus 2, or 17. An answer loads
-- 16 times the latch plus 1, or 1.
#guard cyclesToIrq (x1017 [(0x7efd, 255), (0x7efe, 3)]) == some 4112
#guard cyclesToIrq (x1017 [(0x7efd, 0), (0x7efe, 3)]) == some 17
#guard cyclesToIrq (x1017 [(0x7efd, 3), (0x7efe, 3), (0x7eff, 0)]) == some 64
#guard cyclesToIrq (x1017 [(0x7efe, 3), (0x7eff, 0)]) == some 1
#guard [1, 2, 7].map (fun v ↦ cyclesToIrq (x1017 [(0x7efe, v)]) 100) == [none, none, none]

/-! ## Sunsoft-1, 2 and 3 -/

-- The upper bank is always 4 or more, and the register takes the place of work RAM.
#guard chrBanks (writes (plug 184) [(0x6000, 0x25)]) == [20, 21, 22, 23, 24, 25, 26, 27]
#guard chrBanks (writes (plug 184) [(0x8000, 0x25)]) == [0, 1, 2, 3, 16, 17, 18, 19]
#guard cpuAt (plug 184) 0x6000 == none

/-- Writes that the ROM does not disturb, because it drives $FF there. -/
private def latch (mapper : Nat) (v : UInt8) (image : Image := {}) : State :=
  let s := plug mapper 0 image
  { s with prg := ⟨Array.replicate s.prg.size 0xff⟩ }.cpuWrite 0x8000 v
#guard prgBanks (latch 89 0xa5) 16 == [2, 2, 15, 15]
#guard chrBanks (latch 89 0xa5) == (List.range 8).map (8 * 13 + ·)
#guard [0xa5, 0xad].map (namePages ∘ latch 89) == [[0, 0, 0, 0], [1, 1, 1, 1]]
-- The last program bank drives 240 here, which hides the low half of the byte.
#guard prgBanks (writes (plug 89) [(0xc000, 0xa5)]) 16 == [2, 2, 15, 15]
#guard ppuAt (writes (plug 89) [(0xc000, 0xa5)]) 0 == some (.chr, 64)
private def ram : Image := { chr := 0, chrRam := 8, vertical := true }
#guard prgBanks (latch 93 0x21 ram) 16 == [2, 2, 15, 15]
#guard [0x20, 0x21].map (fun v ↦ ppuAt (latch 93 v ram) 0x1000) == [none, some (.chrRam, 4)]
#guard namePages (latch 93 0x29 ram) == [0, 1, 0, 1]
-- With a pattern ROM, mapper 93 takes the banks of mapper 89 and keeps its wired name tables.
#guard [0x20, 0xad].map (fun v ↦ chrBanks (latch 93 v)) ==
  [(List.range 8).map (8 * 0 + ·), (List.range 8).map (8 * 13 + ·)]
#guard namePages (latch 93 0xad { vertical := true }) == [0, 1, 0, 1]

private def s3 (writes_ : List (Nat × UInt8)) : State := writes (plug 67) writes_
#guard prgBanks (s3 [(0xf800, 0x15)]) 16 == [5, 5, 15, 15]
#guard chrBanks (s3 [(0x8800, 3), (0x9800, 2), (0xafff, 1), (0xb800, 0x45)]) == [6, 7, 4, 5, 2, 3, 10, 11]
#guard [0, 1, 2, 3].map (fun v ↦ namePages (s3 [(0xe800, v)])) ==
  [[0, 1, 0, 1], [0, 0, 1, 1], [0, 0, 0, 0], [1, 1, 1, 1]]
-- The high byte comes first. The request follows the step below zero.
#guard cyclesToIrq (s3 [(0xc800, 0x01), (0xc800, 0x02), (0xd800, 0x10)]) == some 0x103
-- A write to $D800 makes the next byte a high one again.
#guard cyclesToIrq (s3 [(0xc800, 0), (0xc800, 9), (0xc800, 7), (0xd800, 0), (0xc800, 0), (0xd800, 0x10)]) == some 10
#guard cyclesToIrq (s3 [(0xc800, 0), (0xc800, 9), (0xd800, 0xef)]) 100 == none
private def s3Rang : State := wait (s3 [(0xc800, 0), (0xc800, 0), (0xd800, 0x10)]) 2
#guard s3Rang.irq && s3Rang.regs[6]! == 0xffff
-- Any address with A11 low answers. $D800 does not.
#guard [0x8000, 0xf7ff, 0xd800, 0x8800].map (fun a ↦ (s3Rang.cpuWrite a 0).irq) == [false, false, true, true]

/-! ## Sunsoft-4 -/

private def s4 (writes_ : List (Nat × UInt8)) (submapper := 0) (image : Image := { chr := 256 }) : State :=
  writes (plug 68 submapper image) writes_
#guard prgBanks (s4 [(0xf000, 0x1a)]) 16 == [10, 10, 15, 15]
#guard chrBanks (s4 [(0x8000, 3), (0x9000, 2), (0xafff, 1), (0xb000, 0x45)]) == [6, 7, 4, 5, 2, 3, 138, 139]
#guard [0, 1, 2, 3].map (fun v ↦ namePages (s4 [(0xe000, v)])) ==
  [[0, 1, 0, 1], [0, 0, 1, 1], [0, 0, 0, 0], [1, 1, 1, 1]]
-- Name tables in the ROM always come from its second half.
#guard [0x10, 0x11, 0x12, 0x13].map (fun v ↦ (List.range 4).map fun i ↦
    ppuAt (s4 [(0xc000, 5), (0xd000, 0x86), (0xe000, v)]) (0x2000 + 0x400 * i)) ==
  [[133, 134, 133, 134], [133, 133, 134, 134], [133, 133, 133, 133], [134, 134, 134, 134]].map
    (·.map fun n ↦ some (.chr, n))
#guard [0, 0x10].map (fun v ↦ cpuAt (s4 [(0xf000, v)]) 0x6000) == [none, some (.work, 0)]

/-! A second cartridge with 16 KiB follows the 128 KiB inside. -/
private def both : Image := { prg := 144, chr := 128 }
#guard prgBanks (s4 [(0xf000, 0x0a)] 1 both) 16 == [2, 2, 7, 7]
#guard prgBanks (s4 [(0xf000, 0x02)] 1 both) 16 == [8, 8, 7, 7]
#guard prgBanks (s4 [(0xf000, 0x02)] 0 both) 16 == [2, 2, 8, 8]
-- Without that cartridge nothing answers.
#guard cpuAt (s4 [(0xf000, 0x02)] 1 { prg := 128 }) 0x8000 == none
-- The licensing chip closes the window 107,520 CPU cycles after the write.
private def licensed (ram : UInt8) : State := s4 [(0xf000, ram), (0x6000, 0)] 1 both
#guard read (licensed 0x02) 0x8000 == 128 && read (licensed 0x02) 0xc000 == 112
#guard read (licensed 0x12) 0x8000 == 0x5a
#guard (licensed 0x02).regs[8]! == 107520
private def closing : State := let s := licensed 0x02; { s with regs := s.regs.set! 8 2 }
#guard read (wait closing 1) 0xbfff == 143 && read (wait closing 2) 0xbfff == 0x5a
#guard read (writes (wait closing 2) [(0xf000, 0x0a)]) 0x8000 == 32

/-! ## Sunsoft FME-7 -/

private def fme7 (commands : List (UInt8 × UInt8)) (image : Image := { chr := 256, work := 32 }) : State :=
  writes (plug 69 0 image) (commands.flatMap fun (c, v) ↦ [(0x8000, c), (0xa000, v)])
#guard prgBanks (fme7 [(9, 5), (0xa, 6), (0xb, 0x47)]) == [5, 6, 7, 31]
#guard chrBanks (fme7 ((List.range 8).map fun i ↦ (i.toUInt8, (0xf0 - i).toUInt8))) ==
  (List.range 8).map (0xf0 - ·)
-- ROM, the open bus, then one of eight RAM banks.
#guard [0x05, 0x85, 0x45, 0xc2].map (fun v ↦ cpuAt (fme7 [(8, v)] { work := 64 }) 0x6000) ==
  [some (.prg, 40), some (.prg, 40), none, some (.work, 16)]
-- RAM chips of 2, 32 and 512 KiB have no second enable input, so bit 7 cannot close them.
#guard [2, 8, 32, 64, 128, 512].map (fun work ↦ (cpuAt (fme7 [(8, 0x40)] { work }) 0x6000).isSome) ==
  [true, false, true, false, false, true]
#guard keeps (fme7 [(8, 0xc2)]) 0x6000 && !keeps (fme7 [(8, 0x40)] { work := 8 }) 0x6000 && !keeps (fme7 [(8, 2)]) 0x6000
#guard [0, 1, 2, 3].map (fun v ↦ namePages (fme7 [(0xc, v)])) ==
  [[0, 1, 0, 1], [0, 0, 1, 1], [0, 0, 0, 0], [1, 1, 1, 1]]
-- The request comes one cycle after the counter reaches zero.
#guard cyclesToIrq (fme7 [(0xe, 0x34), (0xf, 0x12), (0xd, 0x81)]) == some 0x1235
#guard [0x80, 0x01].map (fun v ↦ cyclesToIrq (fme7 [(0xe, 9), (0xd, v)]) 100) == [none, none]
private def fme7Rang : State := wait (fme7 [(0xd, 0x81)]) 3
-- It keeps counting, and only a write to the control answers.
#guard fme7Rang.irq && fme7Rang.regs[14]! == 0xfffd
#guard (writes fme7Rang [(0x8000, 0xe), (0xa000, 0)]).irq
#guard !(writes fme7Rang [(0x8000, 0xd), (0xa000, 0x81)]).irq

/-! ## Magic Kid Googoo -/

private def zemina (writes_ : List (Nat × UInt8)) : State := writes (plug 190 0 { vertical := true }) writes_
#guard prgBanks (zemina [(0x8000, 0xfd)]) 16 == [5, 5, 0, 0]
#guard prgBanks (zemina [(0xdfff, 5)]) 16 == [13, 13, 0, 0]
#guard prgBanks (zemina [(0xe000, 5)]) 16 == [0, 0, 0, 0]
#guard chrBanks (zemina [(0xa000, 3), (0xa001, 2), (0xbffe, 1), (0xa003, 9)]) == [6, 7, 4, 5, 2, 3, 18, 19]
#guard cpuAt (zemina []) 0x6000 == some (.work, 0) && namePages (zemina []) == [0, 1, 0, 1]

end Lemurs.NES.Boards.NamcoTaitoSunsoftTests
