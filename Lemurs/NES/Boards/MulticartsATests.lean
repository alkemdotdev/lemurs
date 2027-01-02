import Lemurs.NES.Boards.Probe

/-! # Banks, mirroring and interrupts of mappers 14 to 131, as their pages give them -/
namespace Lemurs.NES.Boards.MulticartsA.Tests
open Probe

private def side := [0, 1, 0, 1]
private def stack := [0, 0, 1, 1]
private def prgAt (s : State) (addr : Nat) (size : Nat := 8) : Nat :=
  match cpuAt s addr with | some (.prg, kib) => kib / size | _ => 999
private def chrAt (s : State) (addr : Nat := 0) (size : Nat := 8) : Nat :=
  match ppuAt s addr with | some (_, kib) => kib / size | _ => 999
private def ticks (s : State) (n : Nat) : State := n.repeat State.tick s
private def image (prg chr : Nat) (vertical := false) : Image :=
  { prg, chr, vertical, chrRam := if chr == 0 then 8 else 0 }

/-! ## Four screens

NES 2.0 calls header bit 3 the hard-wired four-screen mode, which no register can leave. -/
#guard [(14, 0), (40, 1), (41, 0), (42, 0), (51, 0), (53, 0), (57, 0), (58, 0), (59, 0), (61, 0), (62, 0),
    (63, 0), (91, 1), (103, 0), (106, 0), (116, 0), (117, 0), (128, 0)].all fun (m, s) ↦
  namePages (plug m s { fourScreen := true }) == [0, 1, 2, 3]

/-! ## Mapper 40 -/
private def smb2 := plug 40 0 (image 64 8)
#guard (prgAt smb2 0x6000, prgBanks smb2) == (6, [4, 5, 0, 7])
#guard prgBanks (writes smb2 [(0xe000, 0xfb)]) == [4, 5, 3, 7]
#guard cyclesToIrq (writes smb2 [(0xa000, 0)]) == some 4096
#guard cyclesToIrq (writes smb2 [(0xa000, 0), (0x8000, 0)]) == none
-- Nobody acknowledges it. It ends after 4,096 more cycles.
#guard (ticks (writes smb2 [(0xa000, 0)]) 8191).irq && !(ticks (writes smb2 [(0xa000, 0)]) 8192).irq
#guard !((ticks (writes smb2 [(0xa000, 0)]) 5000).cpuWrite 0x9fff 0).irq
private def ntdec := plug 40 1 (image 128 32)
#guard prgBanks (writes ntdec [(0xc000 + 0b1001000, 0)]) == [12, 13, 12, 13]
#guard prgBanks (writes ntdec [(0xc000 + 0b1011000, 0)]) == [12, 13, 14, 15] -- NROM-256
#guard prgBanks (writes ntdec [(0xc000 + 0b1010000, 0)]) == [4, 5, 0, 7]     -- bit 3 is off
#guard chrAt (writes ntdec [(0xc006, 0)]) == 3
#guard namePages (writes ntdec [(0xc001, 0)]) == stack && namePages ntdec == side
#guard prgBanks (writes smb2 [(0xc038, 0)]) == [4, 5, 0, 7]                  -- no latch on the 2722

/-! ## Mapper 41 -/
private def six := plug 41 0 (image 256 128)
#guard prgBanks (writes six [(0x6025, 0)]) 32 == [5, 5, 5, 5]
#guard namePages (writes six [(0x6025, 0)]) == stack && namePages six == side
-- Byte $8000 of bank 4 holds 128, so a write there keeps no low bit.
#guard chrAt (writes six [(0x601c, 0), (0x8000, 3)]) == 12
#guard chrAt (writes six [(0x601c, 0), (0x8c00, 3)]) == 15
#guard chrAt (writes six [(0x6018, 0), (0x8c00, 3)]) == 12 -- the lower half has no inner bank
#guard prgAt (writes six [(0x6805, 0)]) 0x8000 32 == 0      -- the register ends at $67FF
#guard (writes six [(0x601c, 0), (0x8c00, 3)]).softReset.regs == six.regs

/-! ## Mapper 42 -/
private def baby := plug 42 0 (image 128 128)
#guard prgBanks baby == [12, 13, 14, 15]
#guard prgAt (writes baby [(0xfffc, 0x1a)]) 0x6000 == 10
#guard chrAt (writes baby [(0x8000, 7)]) == 7
#guard namePages (writes baby [(0xe001, 8)]) == stack && namePages (writes baby [(0xe001, 7)]) == side
#guard cyclesToIrq (writes baby [(0xe002, 2)]) == some 24576
#guard cyclesToIrq (writes baby [(0xe002, 2), (0xe002, 0)]) == none
#guard !(ticks (writes baby [(0xe002, 2)]) 32768).irq
private def beret := plug 42 2 (image 160 0 true)
#guard prgBanks beret == [16, 17, 18, 19]
#guard prgAt (writes beret [(0x8001, 0x15)]) 0x6000 == 10
#guard prgAt (writes beret [(0x8000, 0x15), (0xe001, 0x15)]) 0x6000 == 0

/-! ## Mapper 43 -/
private def tony := plug 43 0 (image 80 8)
#guard (cpuAt tony 0x5000, cpuAt tony 0x5c00) == (some (.prg, 64), some (.prg, 65))
#guard (prgAt tony 0x6000, prgBanks tony) == (2, [1, 0, 4, 9])
#guard (List.range 8).map (fun v ↦ prgAt (writes tony [(0x4022, v.toUInt8)]) 0xc000) ==
  [4, 3, 4, 4, 4, 7, 5, 6]
#guard cyclesToIrq (writes tony [(0x4122, 1)]) == some 4096
#guard cyclesToIrq (writes tony [(0x8122, 1)]) == some 4096
#guard cyclesToIrq (writes tony [(0x4022, 1)]) == none
#guard !((ticks (writes tony [(0x4122, 1)]) 9000).cpuWrite 0x4122 0).irq

/-! ## Mapper 46 -/
private def rumble := writes (plug 46 0 (image 1024 1024)) [(0x6000, 0x93), (0x8000, 0x51)]
#guard (prgAt rumble 0x8000 32, chrAt rumble) == (7, 77)
#guard (prgAt rumble.softReset 0x8000 32, chrAt rumble.softReset) == (0, 0)

/-! ## Mapper 50 -/
private def romeo := plug 50 0 (image 128 0)
#guard (prgAt romeo 0x6000, prgBanks romeo) == (15, [8, 9, 0, 11])
#guard [1, 2, 4, 8].map (fun v ↦ prgAt (writes romeo [(0x4020, v)]) 0xc000) == [4, 1, 2, 8]
#guard cyclesToIrq (writes romeo [(0x4120, 1)]) == some 4096
#guard cyclesToIrq (writes romeo [(0x4120, 1), (0x5fff, 0)]) == none
#guard prgAt (writes romeo [(0x6020, 1)]) 0xc000 == 0

/-! ## Mapper 51 -/
private def balls (sub : Nat) := plug 51 sub (image 512 0)
#guard (prgAt (balls 0) 0x6000, prgBanks (balls 0)) == (0b100011, [0, 1, 2, 3])
#guard (prgAt (writes (balls 0) [(0x8000, 6)]) 0x6000, prgBanks (writes (balls 0) [(0x8000, 6)])) ==
  (0b111011, [24, 25, 26, 27])
#guard prgBanks (writes (balls 0) [(0x6000, 0), (0x8000, 0x0a)]) == [40, 41, 46, 47]
#guard prgBanks (writes (balls 0) [(0x6000, 0), (0x8000, 0x1a)]) == [42, 43, 46, 47]
#guard prgAt (writes (balls 0) [(0x6000, 0), (0x8000, 0x0a)]) 0x6000 == 0b101111
#guard namePages (writes (balls 0) [(0x6000, 0x10)]) == stack
#guard namePages (writes (balls 0) [(0x8000, 0x1c)]) == side
-- The older board takes bit 4 from $6000 and $C000, and the mirroring from the bank.
#guard prgBanks (writes (balls 1) [(0x6000, 0), (0xc000, 0x1a)]) == [42, 43, 46, 47]
#guard prgBanks (writes (balls 1) [(0x6000, 0), (0x8000, 0x1a)]) == [40, 41, 46, 47]
#guard namePages (writes (balls 1) [(0x8000, 0x0c)]) == stack
#guard namePages (writes (balls 1) [(0x6000, 0x12)]) == stack
#guard namePages (writes (balls 1) [(0x6000, 0x10)]) == side

/-! ## Mapper 53 -/
private def sixteenGames := plug 53 0 { prg := 2080, chr := 0, chrRam := 8 }
private def jackal := writes sixteenGames [(0x6000, 0x31), (0x8000, 0x0a)]
#guard (prgAt sixteenGames 0x6000, prgBanks sixteenGames) == (19, [0, 1, 2, 3])
-- The menu still runs while it looks at the last 8 KiB of a game.
#guard (prgAt (writes sixteenGames [(0x6000, 1)]) 0x7000, prgBanks (writes sixteenGames [(0x6000, 1)])) ==
  (35, [0, 1, 2, 3])
#guard (prgBanks jackal 16, namePages jackal) == ([12, 12, 17, 17], stack)
#guard prgBanks jackal.softReset == [0, 1, 2, 3] && namePages sixteenGames == side

/-! ## Mappers 54, 55, 58, 107, 122 and 129 -/
#guard prgBanks (writes (plug 54 0 (image 128 32)) [(0x8002, 0xff)]) 32 == [2, 2, 2, 2]
#guard chrAt (writes (plug 54 0 (image 128 32)) [(0x8002, 0xff)]) == 2
private def merio := plug 55 0 { prg := 48, chr := 8, work := 2 }
#guard [0x6000, 0x6800, 0x7000, 0x7c00].map (cpuAt merio) ==
  [some (.prg, 32), some (.prg, 32), some (.work, 0), some (.work, 1)]
#guard prgBanks merio == [0, 1, 2, 3]
#guard [58, 129].all fun m ↦
  let wide := writes (plug m 0 (image 128 64)) [(0x80ab, 0)]
  let narrow := writes wide [(0x804b, 0)]
  (prgBanks wide, chrAt wide, namePages wide) == ([4, 5, 6, 7], 5, stack) &&
  (prgBanks narrow, chrAt narrow, namePages narrow) == ([6, 7, 6, 7], 1, side)
private def dragon := writes (plug 107 0 (image 128 64)) [(0x8000, 5)]
#guard (prgAt dragon 0x8000 32, chrAt dragon) == (2, 5)
private def jy := writes (plug 122 0 (image 32 32)) [(0x8000, 0x0d), (0xffff, 3)]
#guard (chrAt jy 0 4, chrAt jy 0x1000 4) == (5, 3)

/-! ## Mapper 56 -/
private def kaiser := plug 56 0 (image 256 128)
#guard prgBanks kaiser == [16, 16, 16, 31]
#guard prgBanks (writes kaiser [(0xe000, 2), (0xf001, 0x05)]) == [16, 5, 16, 31]
#guard prgBanks (writes kaiser [(0xe000, 3), (0xf002, 0x1a), (0xe000, 6), (0xf003, 0)]) ==
  [16, 16, 26, 15]
#guard chrBanks (writes kaiser [(0xfc00, 0x85), (0xfc07, 0x7f)]) == [5, 0, 0, 0, 0, 0, 0, 127]
#guard namePages (writes kaiser [(0xf800, 1)]) == side && namePages (writes kaiser [(0xf800, 0)]) == stack
-- $FFF0 in the counter leaves 16 cycles.
private def sixteen : List (Nat × UInt8) := [(0x8000, 0), (0x9000, 15), (0xa000, 15), (0xb000, 15)]
#guard cyclesToIrq (writes kaiser (sixteen ++ [(0xc000, 0xff)])) == some 16
#guard cyclesToIrq (writes kaiser (sixteen ++ [(0xc000, 0xff), (0xc000, 0)])) == none
-- Like the VRC3, the chip lets go of the pin on any write to $C000 or $D000.
#guard [0xbfff, 0xcfff, 0xd000].map (fun a ↦
  ((ticks (writes kaiser (sixteen ++ [(0xc000, 0xff)])) 20).cpuWrite a 0).irq) == [true, false, false]
#guard cpuAt kaiser 0x6000 == some (.work, 0)

/-! ## Mapper 57 -/
private def gk (low high : UInt8) := writes (plug 57 0 (image 128 128)) [(0x8000, low), (0x8800, high)]
#guard (prgBanks (gk 0x42 0x65), chrAt (gk 0x42 0x65)) == ([6, 7, 6, 7], 14)
#guard (prgBanks (gk 0x82 0x79), chrAt (gk 0x82 0x79)) == ([4, 5, 6, 7], 1)
#guard namePages (gk 0 8) == stack && namePages (gk 0 0) == side

/-! ## Mapper 59 -/
private def t3 := plug 59 0 { prg := 128, chr := 64, switches := 2 }
private def menu := writes t3 [(0x80bd, 0)]
#guard (prgBanks menu, chrAt menu, namePages menu) == ([6, 7, 6, 7], 5, stack)
#guard prgBanks (writes t3 [(0x803d, 0)]) == [4, 5, 6, 7]
#guard ((writes t3 [(0x8100, 0)]).cpuFetch 0x8000 0x81).1 == 0x82
#guard (t3.cpuFetch 0x8000 0x81).1 == 0
-- After the lock only reset opens the latch.
#guard prgBanks (writes t3 [(0x82b0, 0), (0x80f0, 0)]) == [6, 7, 6, 7]
#guard prgBanks (writes (writes t3 [(0x82b0, 0)]).softReset [(0x80f0, 0)]) == [14, 15, 14, 15]

/-! ## Reset and the multicarts

Each game on a cartridge with one of these numbers starts with a write that selects the menu. -/
#guard [(54, 0x8002), (201, 0x8002), (57, 0x8800), (58, 0x804b), (61, 0x8012), (62, 0x8160)].all fun (m, a) ↦
  let s := writes (plug m 0 (image 2048 1024)) [(a, 0x20)]
  prgBanks s != [0, 1, 2, 3] && prgBanks s.softReset == prgBanks s

/-! ## Mapper 60 -/
private def turns (n : Nat) := n.repeat State.softReset (plug 60 0 (image 64 32))
#guard (List.range 5).map (fun n ↦ (prgBanks (turns n) 16, chrAt (turns n))) ==
  [0, 1, 2, 3, 0].map fun n ↦ ([n, n, n, n], n)

/-! ## Mappers 61 and 62 -/
private def tetris (sub : Nat) := writes (plug 61 sub (image 512 256)) [(0x85f3, 0)]
#guard (prgBanks (tetris 0) 16, chrAt (tetris 0), chrAt (tetris 1)) == ([7, 7, 7, 7], 5, 11)
#guard prgBanks (writes (plug 61 0 (image 512 256)) [(0x8023, 0)]) 16 == [6, 6, 7, 7]
#guard namePages (tetris 0) == stack
private def super := writes (plug 62 0 (image 2048 1024)) [(0x8000 + 0b0001010110111, 2)]
#guard (prgBanks super 16, chrAt super, namePages super) == ([2, 2, 2, 2], 94, stack)
#guard prgBanks (writes super [(0x8340, 0)]) 16 == [66, 66, 67, 67]

/-! ## Mapper 63 -/
private def kitty (sub addr : Nat) := writes (plug 63 sub (image 3072 0)) [(addr, 0)]
#guard prgBanks (kitty 0 0x8014) 16 == [5, 5, 5, 5] && prgBanks (kitty 0 0x8016) 16 == [4, 4, 5, 5]
-- 3 MiB end below bank 192.
#guard prgBanks (kitty 0 (0x8000 + 191 * 4)) 16 == [191, 191, 191, 191]
#guard cpuAt (kitty 0 (0x8000 + 192 * 4)) 0x8000 == none
#guard [0, 0x8400, 0x8200].map (fun a ↦ ((kitty 0 a).ppuWrite 5 7).ppuRead 5) == [7, 0, 7]
#guard [0, 0x8400, 0x8200].map (fun a ↦ ((kitty 1 a).ppuWrite 5 7).ppuRead 5) == [7, 7, 0]
#guard namePages (kitty 0 0x8001) == stack

/-! ## Mapper 81 -/
private def gun := plug 81 0 (image 64 32 true)
#guard prgBanks (writes gun [(0x8006, 0)]) 16 == [1, 1, 3, 3] && chrAt (writes gun [(0x8006, 0)]) == 2
#guard prgBanks (writes gun [(0x6006, 6)]) 16 == [0, 0, 3, 3] && namePages gun == side

/-! ## Mapper 91 -/
private def fight := plug 91 0 (image 512 1024)
private def chr2 (s : State) := [0, 0x800, 0x1000, 0x1800].map (chrAt s · 2)
#guard chr2 (writes fight [(0x6000, 9), (0x6ff7, 255)]) == [9, 0, 0, 255]
#guard prgBanks (writes fight [(0x7000, 3), (0x7001, 4)]) == [3, 4, 14, 15]
#guard prgBanks (writes fight [(0x7000, 3), (0x8004, 0)]) == [35, 32, 46, 47]
#guard chr2 (writes fight [(0x6000, 9), (0x8001, 0)]) == [265, 256, 256, 256]
/-- Every rise counts, even after a single dot. -/
private def rises (s : State) (n : Nat) : State :=
  n.repeat (fun s ↦ (s.observe 0x2000 0).observe 0x1000 1) s
private def started := writes fight [(0x7007, 0)]
#guard !(rises started 63).irq && (rises started 64).irq && (rises started 90).irq
#guard !(writes (rises started 64) [(0x7006, 0)]).irq && !(rises fight 64).irq
private def super3 := plug 91 1 (image 128 512)
#guard namePages (writes super3 [(0x6004, 0)]) == stack
#guard namePages (writes super3 [(0x6004, 0), (0x6005, 0)]) == side
#guard chr2 (writes super3 [(0x6000, 9), (0x6007, 1)]) == [9, 0, 0, 0]
#guard prgBanks (writes super3 [(0x7001, 4), (0x8004, 0)]) == [0, 4, 14, 15]
-- 100 is 20 steps of five. The first takes one cycle and the others four.
#guard cyclesToIrq (writes super3 [(0x6006, 100), (0x6007, 0), (0x7007, 0)]) == some 77
#guard cyclesToIrq (writes super3 [(0x6006, 100), (0x7007, 0), (0x7006, 0)]) == none

/-! ## Mapper 103 -/
private def panic := plug 103 0 { prg := 128, chr := 0, work := 16 }
private def rom := writes panic [(0x8000, 5), (0xf000, 0x10)]
#guard [0x6000, 0xb000, 0xb800, 0xc000, 0xd000, 0xd7ff, 0xd800].map (cpuAt panic) ==
  [some (.work, 8), some (.prg, 108), some (.work, 0), some (.work, 2), some (.work, 6),
   some (.work, 7), some (.prg, 118)]
#guard [0x6000, 0xb800, 0xc000, 0xd7ff].map (cpuAt rom) ==
  [some (.prg, 40), some (.prg, 110), some (.prg, 112), some (.prg, 117)]
-- A write under the ROM reaches the RAM.
private def under := writes rom [(0x6123, 0x77), (0xd000, 0x55), (0xf000, 0)]
#guard ((under.cpuFetch 0x6123 0).1, (under.cpuFetch 0xd000 0).1) == (0x77, 0x55)
#guard namePages (writes panic [(0xe000, 8)]) == stack && namePages panic == side

/-! ## Mapper 104 -/
private def golden := plug 104 0 (image 1280 0)
private def warm := golden.cpuWrite 0xc000 0 1000000
-- The bank works from the start, and the game only later.
#guard prgBanks ((golden.cpuWrite 0xc000 8 100).cpuWrite 0x8927 0x0c 101077) 16 == [8, 8, 15, 15]
#guard prgBanks ((warm.cpuWrite 0x8000 2 1000008).cpuWrite 0xc000 5 1000016) 16 == [37, 37, 47, 47]
#guard prgBanks ((warm.cpuWrite 0x8000 0xa 1000008).cpuWrite 0xbfff 1 1000016) 16 == [32, 32, 47, 47]
#guard prgBanks (warm.cpuWrite 0x8000 2 1000008).softReset 16 == [32, 32, 47, 47]

/-! ## Mapper 106 -/
private def parts := plug 106 0 (image 256 128)
#guard prgBanks parts == [31, 31, 31, 31]
#guard prgBanks (writes parts [(0x8008, 1), (0x8009, 2), (0x800a, 0x12), (0x800b, 3)]) == [17, 2, 18, 19]
#guard chrBanks (writes parts [(0x8000, 5), (0x8001, 8), (0x8004, 0x85), (0xfff7, 6)]) ==
  [4, 9, 0, 1, 5, 0, 0, 6]
#guard namePages (writes parts [(0x800c, 1)]) == stack && namePages parts == side
#guard cyclesToIrq (writes parts [(0x800e, 0xf0), (0x800f, 0xff)]) == some 15
#guard (ticks (writes parts [(0x800e, 0xf0), (0x800f, 0xff)]) 500).irq
#guard !(writes (ticks (writes parts [(0x800e, 0xf0), (0x800f, 0xff)]) 500) [(0x800d, 0)]).irq
-- The counter runs before the game enables the interrupt.
#guard cyclesToIrq (writes (ticks parts 100) [(0x800f, 0xff)]) == some 155

/-! ## Mapper 108 -/
private def bubble (sub : Nat) (image : Image) (addr : Nat) :=
  let s := writes (plug 108 sub image) [(addr, 1)]
  (prgAt s 0x6000, chrAt s, prgBanks s)
private def fixed := [12, 13, 14, 15]
#guard [0xefff, 0xf000].map (bubble 1 (image 128 0)) == [(0, 0, fixed), (1, 0, fixed)]
#guard [0xdfff, 0xe000].map (bubble 2 (image 128 32)) == [(0, 0, fixed), (1, 1, fixed)]
#guard [0x7fff, 0x8000].map (bubble 3 (image 128 0)) == [(0, 0, fixed), (1, 0, fixed)]
#guard [0x7fff, 0x8000].map (bubble 4 (image 128 16)) == [(15, 0, fixed), (15, 1, fixed)]
-- An old header leaves it to the chips and the mirroring.
#guard [0xefff, 0xf000].map (bubble 0 (image 128 0)) == [(0, 0, fixed), (1, 0, fixed)]
#guard bubble 0 (image 128 0 true) 0x8000 == (1, 0, fixed)
#guard [0xdfff, 0xe000].map (bubble 0 (image 128 32)) == [(0, 0, fixed), (1, 1, fixed)]
#guard bubble 0 (image 128 16) 0x8000 == (15, 1, fixed)

/-! ## Mapper 116 -/
private def somari (sub : Nat := 0) := plug 116 sub (image 256 512)
private def vrc2 : List (Nat × UInt8) :=
  [(0x4100, 0), (0x8000, 3), (0xa000, 4), (0x9000, 1), (0xb000, 5), (0xb001, 2), (0xe003, 1), (0xe002, 7)]
/-- Five serial writes to one MMC1 register. -/
private def serial (addr : Nat) (v : Nat) : List (Nat × UInt8) :=
  (List.range 5).map fun i ↦ (addr, ((v >>> i) &&& 1).toUInt8)
#guard prgBanks (somari) == [0, 1, 30, 31] && namePages somari == stack
#guard prgBanks (writes (somari) vrc2) == [3, 4, 30, 31]
#guard chrBanks (writes (somari) vrc2) == [0x25, 255, 255, 255, 255, 255, 255, 0x17]
#guard namePages (writes (somari) vrc2) == stack
#guard chrAt (writes (somari) (vrc2 ++ [(0x4100, 4)])) 0 1 == 0x125
-- Each chip keeps its registers while another one is selected.
#guard prgBanks (writes (somari) ([(0x8000, 6), (0x8001, 9)] ++ vrc2 ++ [(0x4100, 1)])) == [9, 1, 30, 31]
#guard prgBanks (writes (somari) ([(0x4100, 2)] ++ serial 0xe000 5)) 16 == [5, 5, 15, 15]
#guard prgBanks (writes (somari 2) ([(0x4100, 2)] ++ serial 0xe000 10)) 16 == [5, 5, 15, 15]
#guard namePages (writes (somari) ([(0x4100, 2)] ++ serial 0x8000 2)) == side
#guard chrBanks (writes (somari) ([(0x4100, 3)] ++ serial 0x8000 0x10 ++ serial 0xa000 3 ++ serial 0xc000 2)) ==
  [12, 13, 14, 15, 8, 9, 10, 11]
-- The switch empties the shift register, but not on submapper 1.
private def halfway := [(0x4100, (2 : UInt8)), (0xe000, 1), (0x4100, 2)] ++ serial 0xe000 2
#guard prgAt (writes (somari) halfway) 0x8000 16 == 2
#guard prgAt (writes (somari 1) halfway) 0x8000 16 == 5
-- INC on a byte $7F writes $7F and then $80 in the next cycle. The MMC1 never ignores bit 7, which
-- empties the shift register and brings back the layout with a fixed last bank.
private def increment (s : State) (a : Nat) (old new : UInt8) := (s.cpuWrite a old 1000).cpuWrite a new 1001
#guard prgBanks (writes (somari) ([(0x4100, 2)] ++ serial 0xe000 5 ++ serial 0x8000 0)) 16 == [4, 4, 5, 5]
#guard prgBanks (increment (writes (somari) ([(0x4100, 2)] ++ serial 0xe000 5 ++ serial 0x8000 0))
  0x8000 0x7f 0x80) 16 == [5, 5, 15, 15]
-- It ignores the data bit of a second write. After $FF and $00 the register still needs five bits.
#guard prgBanks (writes (increment (writes (somari) [(0x4100, 2)]) 0x8000 0xff 0) (serial 0xe000 5)) 16 ==
  [5, 5, 15, 15]
-- The MMC3 interrupts alone.
private def armed := writes (somari) [(0xc000, 0), (0xc001, 0), (0xe001, 0)]
#guard (a12Rise armed 100).irq
#guard !(a12Rise (writes armed [(0x4100, 0)]) 100).irq
#guard (a12Rise (writes armed [(0x4100, 0), (0x4100, 1)]) 100).irq
private def five (n : Nat) := n.repeat State.softReset (plug 116 3 (image 768 768))
#guard (List.range 6).map (fun n ↦ prgAt (five n) 0xe000) == [31, 47, 63, 79, 95, 31]
#guard (List.range 3).map (fun n ↦ chrAt (five n) 0 128) == [0, 2, 3]

/-! ## Mapper 14 -/
private def spirits := plug 14 0 (image 256 512)
#guard prgBanks (writes spirits [(0x8000, 3), (0xa000, 4)]) == [3, 4, 30, 31]
#guard prgBanks (writes spirits [(0xa131, 2), (0x8000, 6), (0x8001, 9)]) == [9, 1, 30, 31]
#guard [8, 0x20, 0x80].map (fun v ↦ (chrBanks (writes spirits [(0xa131, v)])).map (· / 256)) ==
  [[1, 1, 1, 1, 0, 0, 0, 0], [0, 0, 0, 0, 1, 1, 0, 0], [0, 0, 0, 0, 0, 0, 1, 1]]
-- $A130 is a mirror of the VRC2's $A000, and $8001 one of $8000.
#guard prgBanks (writes spirits [(0xa130, 2), (0x8000, 6), (0x8001, 9)]) == [9, 2, 30, 31]

-- The header names the work RAM. In MMC3 mode $A001 closes and protects it.
private def ramBit (control : UInt8) (after : List (Nat × UInt8) := []) : State :=
  writes spirits ([(0xa131, 2), (0xa001, control)] ++ after ++ [(0x6004, 0x42)])
#guard cpuAt (plug 14 0 { image 256 512 with work := 0 }) 0x6000 == none
#guard [ramBit 0x80, ramBit 0xc0, ramBit 0].map (cpuAt · 0x6000) == [some (.work, 0), some (.work, 0), none]
#guard [ramBit 0x80, ramBit 0xc0, ramBit 0].map (·.wram[4]!) == [0x42, 0, 0]
-- The VRC2 has no such register.
#guard (ramBit 0 [(0xa131, 0)]).wram[4]! == 0x42

/-! ## Mapper 117 -/
private def chan := plug 117 0 (image 256 256)
#guard prgBanks (writes chan [(0x8000, 3), (0x8001, 4), (0x8002, 5)]) == [3, 4, 5, 31]
#guard chrBanks (writes chan [(0xa000, 7), (0xa007, 9), (0xa008, 1)]) == [7, 0, 0, 0, 0, 0, 0, 9]
#guard namePages (writes chan [(0xd000, 1)]) == stack && namePages chan == side
private def lines (s : State) (n : Nat) : State :=
  (List.range n).foldl (fun s i ↦ a12Rise s (341 * (i + 1))) s
private def three := writes chan [(0xc001, 3), (0xc003, 0), (0xe000, 1)]
#guard !(lines three 2).irq && (lines three 3).irq
#guard !(writes (lines three 3) [(0xc002, 0)]).irq && !(writes (lines three 3) [(0xe000, 1)]).irq
#guard !(lines (writes three [(0xe000, 6)]) 9).irq

/-! ## Mappers 120 and 125 -/
private def tobidase := plug 120 0 (image 96 0 true)
#guard (prgAt (writes tobidase [(0x41ff, 0x0b)]) 0x6000, prgBanks tobidase) == (3, [8, 9, 10, 11])
#guard prgAt (writes tobidase [(0x40ff, 3), (0x6100, 3)]) 0x6000 == 0
private def monty := writes (plug 125 0 (image 128 0 true)) [(0x6000, 0x19), (0x8000, 3), (0xc005, 0x42)]
#guard [0x6000, 0x8000, 0xa000, 0xe000].map (prgAt monty) == [9, 12, 13, 15]
#guard cpuAt monty 0xc000 == some (.work, 0) && (monty.cpuFetch 0xc005 0).1 == 0x42

/-! ## Mapper 127 -/
private def dragon2 := writes (plug 127) [(0x8000, 3), (0x8001, 4), (0x8002, 5), (0x8013, 9), (0x8020, 7),
  (0x8050, 0x80), (0x8051, 0x80), (0x8052, 0x81), (0x8053, 0x81)]
#guard (prgBanks dragon2, chrBanks dragon2, namePages dragon2) ==
  ([3, 4, 5, 31], [0, 0, 0, 9, 7, 0, 0, 0], stack)
#guard cyclesToIrq (writes dragon2 [(0x8030, 0)]) == some 256
#guard cyclesToIrq (writes dragon2 [(0x8030, 0), (0x8040, 0)]) == none
#guard !(writes (ticks (writes dragon2 [(0x8030, 0)]) 2000) [(0x8040, 0)]).irq

/-! ## Mapper 128 -/
private def t262 := plug 128 0 (image 2048 0)
#guard prgBanks (writes t262 [(0x8222, 5)]) 16 == [0b1001101, 0b1001101, 0b1001111, 0b1001111]
#guard namePages (writes t262 [(0x8002, 0)]) == stack && namePages t262 == side
#guard prgBanks (writes t262 [(0x8080, 5)]) 16 == [5, 5, 5, 5]
#guard prgBanks (writes t262 [(0x8081, 5)]) 16 == [4, 4, 5, 5]
-- The lock holds the address bits and lets the data through.
#guard prgBanks (writes t262 [(0xa0a0, 5), (0x8000, 3)]) 16 == [11, 11, 11, 11]
#guard prgBanks (writes (writes t262 [(0xa0a0, 5)]).softReset [(0x8000, 3)]) 16 == [3, 3, 7, 7]

/-! ## Mapper 130 -/
private def seven := writes (plug 130 0 (image 512 512)) [(0xa000, 0x2b), (0xc000, 0x36), (0xe000, 2)]
#guard (chrAt seven 0 4, chrAt seven 0x1000 4) == (69, 70)
#guard prgBanks seven 16 == [19, 19, 23, 23]
#guard prgBanks (seven.observe 0x1000 0) 16 == [22, 22, 23, 23]
#guard prgBanks (writes seven [(0xe000, 0x0a)]) 16 == [18, 18, 19, 19]
#guard namePages (writes seven [(0xe000, 4)]) == stack

end Lemurs.NES.Boards.MulticartsA.Tests
