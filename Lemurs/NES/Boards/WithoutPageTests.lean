import Lemurs.NES.Boards.Probe

/-!
# Check the boards without a page

The values come from the programs on the cartridges. What only a reference emulator shows is
marked. Each of these test cartridges plays the same way in FCEUmm.
-/
namespace Lemurs.NES.Boards.WithoutPageTests
open Probe

/-! ## Mapper 329, the Keyboard Transformer -/

private def s329 := plug 329 0 { prg := 32, chr := 8 }
#guard (prgBanks s329, cpuAt s329 0x6000, s329.irq) == ([0, 1, 2, 3], some (.work, 0), false)
/-- What reads of these ports return in turn with $A5 left on the bus, and the interrupt. -/
private def ports (s : State) (addrs : List Nat) : List UInt8 × Bool :=
  let (s, seen) := addrs.foldl (init := (s, [])) fun (s, seen) a ↦
    let (v, s) := s.cpuFetch a 0xa5
    (s, seen ++ [v])
  (seen, s.irq)
-- $1E is the XT code of A. The release sets bit 7.
private def typed := s329.typeKey 0x1e
#guard typed.irq
#guard ports typed [0x5000, 0x5001, 0x5000] == ([0xae, 0xa1, 0xae], true)
-- $5002 clears the stages and the interrupt, and so would a write.
#guard ports typed [0x5001, 0x5002, 0x5000, 0x5001] == ([0xa1, 0xae, 0xa0, 0xa0], false)
#guard [0x5000, 0x5001, 0x5002, 0x5004].map (fun a ↦ (writes typed [(a, 0)]).irq) ==
  [true, true, false, true]
-- The keyboard waits until the program took the last key.
#guard ports (typed.typeKey 0x9e) [0x5001, 0x5002] == ([0xa1, 0xae], false)
#guard ports ((writes typed [(0x5002, 0)]).typeKey 0x9e) [0x5001] == ([0xa9], true)
#guard match Cartridge.typeKey s329 0x1e, Cartridge.typeKey (plug 0) 0x1e with
  | .ok s, .error e => s.irq && e == "NROM has no keyboard" | _, _ => false

/-! ## Mapper 559, Subor's Sangokushi II -/

private def s559 := plug 559 0 { prg := 256, chr := 256 }
#guard prgBanks s559 == [0, 0, 30, 31]
-- Its bank routine writes $8000, $A000 and $9C00.
#guard prgBanks (writes s559 [(0x8000, 3), (0xa000, 4), (0x9c00, 5)]) == [3, 4, 5, 31]
#guard prgBanks (writes s559 [(0x8c00, 7), (0xa400, 9)]) == [7, 9, 30, 31]
-- It stores one value at both halves of a pattern bank.
#guard chrBanks (writes s559 [(0xb000, 0xa5), (0xb400, 0xa5), (0xc800, 0x5a), (0xcc00, 0x5a),
  (0xec00, 0x42)]) == [0xa5, 0, 0, 0x5a, 0, 0, 0, 0x40]
#guard (chrBanks (writes s559 [(0xb000, 0xa5)]))[0]! == 5
-- It selects the name tables with $E0 and $E1, as on the Namco 163.
#guard namePages (writes s559 [(0x9c0c, 0xe0), (0x9c0d, 0xe1), (0x9c0e, 0xe0), (0x9c0f, 0xe1)]) ==
  [0, 1, 0, 1]
#guard namePages (writes s559 [(0x9c06, 1)]) == [0, 0, 1, 0]
#guard prgBanks (writes s559 [(0x9c0c, 1)]) == [0, 0, 30, 31]
-- It stores the interrupt latch twice too. $F800 is the control and $FC00 the acknowledge.
private def irq559 (latch : UInt8) := writes s559 [(0xf000, latch), (0xf400, latch), (0xf800, 6)]
#guard [0xfe, 0xef].map (fun latch ↦ cyclesToIrq (irq559 latch)) == [some 2, some 17]
#guard cyclesToIrq (writes (irq559 0xfe) [(0xfc00, 0)]) 100 == none
-- FCEUmm moves $8000 in the swap mode and keeps the latch at $C000.
#guard prgBanks (writes s559 [(0x8000, 3), (0x9c00, 5), (0x9800, 2)]) == [30, 0, 5, 31]
-- RAM answers at $6000 before the program enables it, as in FCEUmm.
#guard cpuAt s559 0x6000 == some (.work, 0)

/-! ## Mapper 564, NTDEC's 22-in-1 -/

private def s564 : State := plug 564 0 { prg := 512, chr := 0, chrRam := 8, work := 0 }
private def bank (s : State) : Nat := (prgBanks s 32)[3]!
private def after564 (values : List UInt8) : Nat × List Nat :=
  let s := writes s564 (values.map (0xbff0, ·))
  (bank s, namePages s)

#guard after564 [] == (0, [0, 1, 0, 1])
-- The menu starts its NROM games with $81, $82 and $83. It writes $02 on the way to $83. The
-- ROM holds the number of its KiB here, so a bus conflict would change these banks.
#guard [[0x81], [0x82], [0x02, 0x83]].map (fun v ↦ (after564 v).1) == [1, 2, 3]
-- Bit 4 stacks the name tables. Only FCEUmm shows that.
#guard after564 [0x11] == (1, [0, 0, 1, 1])
-- $A4 starts a game of 128 KiB and $A8 one of 256 KiB. Their own writes stay inside.
#guard [[0xa4], [0xa4, 3], [0xa4, 7], [0xa4, 0xff]].map (fun v ↦ (after564 v).1) == [4, 7, 7, 7]
#guard [[0xa8], [0xa8, 3], [0xa8, 7], [0xa8, 0]].map (fun v ↦ (after564 v).1) == [8, 11, 15, 8]
-- Both games pick a single name table with bit 4, like any game for the AOROM board.
#guard [[0xa8], [0xa8, 0x13], [0xa4, 0x10, 0]].map (fun v ↦ (after564 v).2) ==
  [[0, 0, 0, 0], [1, 1, 1, 1], [0, 0, 0, 0]]
-- Reset brings back the menu.
#guard bank (writes s564 [(0xbff0, 0xa8), (0x8000, 7)]).softReset == 0

end Lemurs.NES.Boards.WithoutPageTests
