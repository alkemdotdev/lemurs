import Lemurs.NES.Boards.Probe

/-! # Discrete boards and the MMC1 against their pages

Each byte of a `Probe` image holds its 1 KiB bank. A write to $FC00 therefore
meets $FF in a ROM of 256 KiB, and one to $8000 in the first bank meets 0. -/
namespace Lemurs.NES.Boards.Probe

/-- Program banks of 16 KiB at $8000 and $C000. -/
private def halves (s : State) : List Nat := let b := prgBanks s 16; [b[0]!, b[2]!]
private def half32 (s : State) : Nat := (prgBanks s 32)[0]!
/-- Pattern banks of 4 KiB at $0000 and $1000. -/
private def tables (s : State) : List Nat := [(chrBanks s)[0]! / 4, (chrBanks s)[4]! / 4]
private def work (s : State) : Option Nat := (cpuAt s 0x6000).map (·.2 / 8)

/-! ## UxROM and its relatives -/

#guard halves (writes (plug 2) [(0x8000, 5)]) == [5, 15]
#guard halves (writes (plug 2 1) [(0xffff, 0x12)]) == [2, 15]
-- The ROM holds $F0 at $C000 and $FF at $FC00. A conflict keeps the common ones.
#guard halves (writes (plug 2 2) [(0xc000, 5)]) == [0, 15]
#guard halves (writes (plug 2 2) [(0xfc00, 5)]) == [5, 15]
-- All eight bits count, so a board can have more than 256 KiB.
#guard halves (writes (plug 2 (image := { prg := 512 })) [(0x8000, 0xf3)]) == [19, 31]
#guard namePages (plug 2 (image := { vertical := true })) == [0, 1, 0, 1]
#guard namePages (plug 2) == [0, 0, 1, 1]
#guard cpuAt (plug 2 (image := { work := 0 })) 0x6000 == none
#guard work (plug 2) == some 0
-- HVC-UN1ROM reads bits 2 to 4, always with conflicts.
#guard halves (writes (plug 94) [(0xfc00, 0x14)]) == [5, 15]
#guard halves (writes (plug 94) [(0xfc00, 0x03)]) == [0, 15]
#guard halves (writes (plug 94) [(0x8000, 0x14)]) == [0, 15]
-- Crazy Climber fixes the first bank instead of the last one.
#guard halves (plug 180) == [0, 0]
#guard halves (writes (plug 180) [(0xbc00, 5)]) == [0, 5]

/-! ## AxROM -/

#guard half32 (writes (plug 7) [(0x8000, 5)]) == 5
#guard half32 (writes (plug 7 1) [(0x8000, 5)]) == 5
#guard half32 (writes (plug 7 2) [(0x8000, 5)]) == 0
#guard half32 (writes (plug 7 2) [(0xfc00, 5)]) == 5
#guard [0, 0x10].map (fun v ↦ namePages (writes (plug 7) [(0x8000, v)])) ==
  [[0, 0, 0, 0], [1, 1, 1, 1]]

/-! ## GxROM, Color Dreams and their relatives -/

#guard half32 (writes (plug 66) [(0xfc00, 0x21)]) == 0
#guard let s := writes (plug 66 (image := { prg := 128, chr := 32 })) [(0x8c00, 0x21), (0xfc00, 0x12)]
  (half32 s, (chrBanks s)[0]!) == (1, 16)
-- The unused bits 2, 3, 6 and 7 fall off a board of the usual size.
#guard let s := writes (plug 11 (image := { prg := 128 })) [(0x8000, 0xff)]
  (half32 s, (chrBanks s)[0]!) == (3, 120)
#guard let s := writes (plug 11 1 (image := { prg := 128 })) [(0x8000, 0xa2)]
  (half32 s, (chrBanks s)[0]!) == (2, 80)
#guard let s := writes (plug 11 2 (image := { prg := 128 })) [(0x8000, 0xa2)]
  (half32 s, (chrBanks s)[0]!) == (0, 0)
-- On the Death Race board bit 0 of the ROM wins. Here it holds 3 at $8C00.
#guard half32 (writes (plug 144) [(0x8c00, 2)]) == 3
#guard half32 (writes (plug 144) [(0x8800, 3)]) == 2
#guard half32 (writes (plug 144) [(0x8000, 3)]) == 0
#guard half32 (writes (plug 144) [(0x8c00, 0), (0x8c00, 2)]) == 3
-- Mappers 140 and 38 keep their latches below the ROM.
#guard let s := writes (plug 140) [(0x6000, 0x25), (0x8000, 0x12), (0x5fff, 0x12)]
  (half32 s, (chrBanks s)[0]!) == (2, 40)
#guard let s := writes (plug 38) [(0x7000, 0x09), (0x6fff, 2), (0x8000, 2)]
  (half32 s, (chrBanks s)[0]!) == (1, 16)
#guard [plug 140, plug 38].map (cpuAt · 0x6000) == [none, none]

/-! ## BNROM and NINA-001 -/

#guard half32 (writes (plug 34 2 (image := { chr := 0, chrRam := 8 })) [(0x9000, 2)]) == 0
#guard half32 (writes (plug 34 2 (image := { chr := 0, chrRam := 8 })) [(0x8800, 2)]) == 2
private def ninaWrites := [(0x7ffd, (1 : UInt8)), (0x7ffe, 9), (0x7fff, 6), (0x8800, 0), (0x7ffc, 3)]
#guard let s := writes (plug 34 1) ninaWrites; (half32 s, tables s) == (1, [9, 6])
-- The RAM behind the latches stores the values.
#guard let s := writes (plug 34 1) ninaWrites; (s.cpuFetch 0x7ffe 0xff).1 == 9
-- Submapper 0 also obeys the BNROM latch, without bus conflicts.
#guard let s := writes (plug 34) ninaWrites; (half32 s, tables s) == (0, [9, 6])
#guard half32 (writes (plug 34) [(0x8000, 5), (0x7ffd, 3)]) == 3
-- It has no other latch if the patterns fit 8 KiB or live in RAM.
#guard [{ chr := 8 }, { chr := 0, chrRam := 32 }].map (fun image ↦
  let s := writes (plug 34 (image := image)) [(0x8000, 2), (0x7ffd, 1), (0x7ffe, 1), (0x7fff, 3)]
  (half32 s, tables s)) == [(2, [0, 1]), (2, [0, 1])]

/-! ## Camerica -/

#guard halves (writes (plug 71) [(0xc000, 5), (0xbfff, 2)]) == [5, 15]
#guard halves (writes (plug 71 (image := { prg := 512 })) [(0xc000, 0x13)]) == [19, 31]
-- Ultimate Stuntman writes 0 to $8000. Only $9000 takes over the name tables.
#guard [(0x8000, (0 : UInt8)), (0x9000, 0), (0x9fff, 0x10)].map (fun w ↦ namePages (writes (plug 71) [w])) ==
  [[0, 0, 1, 1], [0, 0, 0, 0], [1, 1, 1, 1]]
#guard [(0x8000, (0x10 : UInt8)), (0xa000, 0x10)].map (fun w ↦ namePages (writes (plug 71 1) [w])) ==
  [[1, 1, 1, 1], [0, 0, 0, 0]]
#guard halves (writes (plug 232) [(0x8000, 0x08), (0xffff, 2)]) == [6, 7]
#guard halves (writes (plug 232) [(0xbfff, 0x10), (0xc000, 1)]) == [9, 11]
#guard halves (writes (plug 232 1) [(0x8000, 0x08), (0xffff, 2)]) == [10, 11]
#guard halves (writes (plug 232 1) [(0xbfff, 0x10), (0xc000, 1)]) == [5, 7]

/-! ## Boards that switch or lock patterns -/

private def videomation := plug 13 (image := { prg := 32, chr := 0, chrRam := 16 })
#guard tables (writes videomation [(0xfc00, 3)]) == [0, 3]
#guard tables (writes videomation [(0x8000, 3)]) == [0, 0]
-- An old image has no field for 16 KiB of pattern RAM.
#guard (Cartridge.parse (⟨#[0x4e, 0x45, 0x53, 0x1a, 2, 0, 0xd1, 0] ++ Array.replicate 32776 0⟩)).toOption.map
  (·.chrRam.size) == some 16384

/-- The values that each game writes before it expects no patterns and patterns:
Seicross, Spy vs Spy, Mighty Bomb Jack, Othello, Sansuu 1 to 3, Bird Week and
B-Wings. -/
private def checks : List (Nat × UInt8 × UInt8) := [(4, 0x21, 0x20), (5, 0x13, 0x21), (5, 0x00, 0x11),
  (6, 0x20, 0x22), (6, 0x00, 0x2a), (7, 0xf0, 0x0f), (7, 0x00, 0x33)]
#guard checks.all fun (part, wrong, right) ↦
  let at_ := fun v ↦ (writes (plug 185 part (image := { chr := 8 })) [(0xfc00, v)]).ppuRead 0x0c00
  (at_ wrong, at_ right) == (1, 3)
-- The closed bus keeps the low address byte with bit 0 set. Names still answer.
#guard let s := plug 185 5 (image := { chr := 8 })
  (s.ppuRead 0x1ff0, s.ppuRead 0x0000, s.ppuRead 0x2400) == (0xf1, 1, 0)
-- Without the key only the first two pattern reads after a reset find nothing.
#guard Id.run do
  let mut s := plug 185 (image := { chr := 8 })
  let mut seen := []
  for addr in [0x2400, 0x0c00, 0x0c00, 0x0c00, 0x0c00] do
    let (byte, next) := s.ppuFetch addr
    s := next
    seen := seen ++ [byte]
  return (seen, (s.softReset.ppuFetch 0x0c00).1) == ([0, 1, 1, 3, 3], 1)

/-! ## Program memory without banks -/

/-- The 1 KiB banks of the program at $4800, $5000, $6000, $7800, $8000, $C000 and $FC00. -/
private def unbanked (mapper prg : Nat) (work : Nat := 0) : List (Option (Memory × Nat)) :=
  [0x4800, 0x5000, 0x6000, 0x7800, 0x8000, 0xc000, 0xfc00].map
    (cpuAt (plug mapper 0 { prg, work, chr := 8, chrRam := 16 }))
private def parts (kib : List Nat) : List (Option (Memory × Nat)) := kib.map fun k ↦ some (.prg, k)
#guard [0, 3, 13, 185].all fun m ↦ unbanked m 32 == List.replicate 4 none ++ parts [0, 16, 31]
#guard unbanked 0 16 == List.replicate 4 none ++ parts [0, 0, 15]
-- Galaxian has 8 KiB and Family BASIC 2 KiB of RAM, which both repeat.
#guard (unbanked 0 8 2).drop 2 == [some (.work, 0), some (.work, 0)] ++ parts [0, 0, 7]
-- NROM-368 loads 2 KiB of padding and then 46 KiB from $4800 up.
#guard [0, 3, 13].all fun m ↦ unbanked m 48 == parts [2, 4, 8, 14, 16, 32, 47]

/-! ## The speech board of Family Trainer: Aerobics Studio -/

-- Its image carries 1,288 bytes for the speech chip. Patterns switch as on a CNROM with conflicts.
#guard match Cartridge.parse (⟨#[0x4e, 0x45, 0x53, 0x1a, 2, 4, 0x30, 8, 0x30, 0, 0, 0, 0, 0, 3, 0]⟩ ++
    ⟨Array.replicate 32768 0xfe⟩ ++ ⟨Array.replicate (32768 + 1288) 0⟩) with
  | .ok s => s.disk.size == 1288 && (chrBanks (writes s [(0x6000, 0x41), (0xffff, 3)]))[0]! == 16
  | .error _ => false

/-! ## MMC4 -/

private def fetchAll (s : State) (addrs : List Nat) : State := addrs.foldl (fun s a ↦ (s.ppuFetch a).2) s
private def mmc4Banks := writes (plug 10) [(0xa000, 5), (0xb000, 1), (0xc000, 2), (0xd000, 3), (0xe000, 4)]
#guard halves mmc4Banks == [5, 15]
#guard tables mmc4Banks == [1, 3]
#guard tables (fetchAll mmc4Banks [0x0fef, 0x1fe8]) == [2, 4]
#guard tables (fetchAll mmc4Banks [0x0fe8, 0x1fe8, 0x0fdf, 0x1fdf]) == [1, 3]
#guard tables (fetchAll mmc4Banks [0x0fe7, 0x0ff0, 0x2fe8]) == [1, 3]
#guard [0, 1].map (fun v ↦ namePages (writes (plug 10) [(0xf000, v)])) == [[0, 1, 0, 1], [0, 0, 1, 1]]

/-! ## MMC1 -/

/-- Send five bits through the serial port. -/
private def load (s : State) (addr : Nat) (v : UInt8) : State :=
  writes s ((List.range 5).map fun i ↦ (addr, v >>> i.toUInt8 &&& 1))
private def loads (s : State) (values : List (Nat × UInt8)) : State :=
  values.foldl (fun s (addr, v) ↦ load s addr v) s

-- Power-on fixes the last bank. Only the fifth address selects the register.
#guard halves (plug 1) == [0, 15]
#guard halves (load (plug 1) 0xe000 5) == [5, 15]
#guard halves (writes (plug 1) [(0x8765, 1), (0xface, 0), (0xba11, 1), (0xad2e, 0), (0xead5, 0)]) == [5, 15]
#guard halves (writes (plug 1) [(0xe000, 1), (0xe000, 0), (0xe000, 1), (0xe000, 0), (0xc000, 0)]) == [0, 15]
#guard halves (writes (plug 1) [(0xe000, 1), (0xe000, 0), (0xe000, 1), (0xe000, 0)]) == [0, 15]
-- Modes 0 to 3 of the program banks.
#guard [0x00, 0x04, 0x08, 0x0c].map (fun v ↦ halves (loads (plug 1) [(0x8000, v), (0xe000, 5)])) ==
  [[4, 5], [4, 5], [0, 5], [5, 15]]
-- Bit 7 starts over and fixes the last bank. It keeps the name tables and the pattern mode.
#guard let s := load (plug 1) 0x8000 0x13
  let s := load (writes s [(0xe000, 1), (0xe000, 1), (0xbfff, 0x80)]) 0xe000 5
  (halves s, namePages s, s.regs[1]!) == ([5, 15], [0, 0, 1, 1], 0x1f)
-- Two banks of 4 KiB, or one of 8 KiB that ignores bit 0 and the second register.
#guard [0x10, 0x00].map (fun v ↦ tables (loads (plug 1) [(0x8000, v), (0xa000, 7), (0xc000, 0x1a)])) ==
  [[7, 26], [6, 7]]
#guard (List.range 4).map (fun v ↦ namePages (load (plug 1) 0x8000 v.toUInt8)) ==
  [[0, 0, 0, 0], [1, 1, 1, 1], [0, 1, 0, 1], [0, 0, 1, 1]]

/-- INC writes the old value and then the new one on the next cycle. -/
private def inc (s : State) (addr : Nat) (old new : UInt8) (cycle : UInt32) (apart : UInt32 := 1) : State :=
  (s.cpuWrite addr old cycle).cpuWrite addr new (cycle + apart)
-- Bill & Ted increments $FF. The chip must not take the 0 as a data bit.
#guard halves (load (inc (plug 1) 0xffff 0xff 0 100) 0xe000 5) == [5, 15]
#guard halves (load (inc (plug 1) 0xffff 0xff 0 100 (apart := 2)) 0xe000 5) != [5, 15]
-- Shinsenden resets with the second write of RRA. That one always counts.
#guard (inc (writes (plug 1) [(0x8000, 1)]) 0x8000 0x01 0x80 100).regs[0]! == 0x10
-- Two increments of a data bit shift once each. The second write still counts as a write.
#guard (inc (inc (plug 1) 0x8000 0 1 100) 0x8000 0 1 106).regs[0]! == 0x04
#guard ((inc (plug 1) 0x8000 0 1 100).cpuWrite 0x8000 1 102).regs[0]! == 0x08

/-- The RAM bank at $6000 for some values of the first pattern bank. -/
private def ramBanks (image : Image) (values : List UInt8) : List (Option Nat) :=
  values.map fun v ↦ work (load (plug 1 (image := image)) 0xa000 v)
-- SNROM disables its RAM with bit 4. SUROM, SGROM and SKROM boards do not.
#guard ramBanks { chr := 0, chrRam := 8 } [0, 0x0f, 0x10] == [some 0, some 0, none]
#guard ramBanks { chr := 0, chrRam := 8, prg := 512 } [0x10] == [some 0]
#guard ramBanks { chr := 128 } [0x10] == [some 0]
-- SOROM has two banks on bit 3 and SXROM four on bits 3 and 2. SZROM uses bit 4.
#guard ramBanks { chr := 0, chrRam := 8, work := 16 } [0, 4, 8, 0x10] == [0, 0, 1, 0].map some
#guard ramBanks { chr := 0, chrRam := 8, work := 32 } [0, 4, 8, 0xc, 0x10] == [0, 1, 2, 3, 0].map some
#guard ramBanks { chr := 16, work := 16 } [0x0f, 0x10] == [some 0, some 1]
-- An old image of SZROM gets 32 KiB and still has two banks. The patterns of SKROM need bit 4.
#guard [16, 64].all fun chr ↦ ramBanks { chr, work := 32 } [0x0f, 0x1f] == [some 0, some 1]
#guard ramBanks { chr := 128, work := 32 } [0x1f] == [some 0]
-- SUROM and SXROM choose 256 KiB with bit 4, also for the fixed bank.
#guard [0x0f, 0x10].map (fun v ↦ halves (loads (plug 1 (image := { prg := 512, chr := 0, chrRam := 8 }))
  [(0xa000, v), (0xe000, 5)])) == [[5, 15], [21, 31]]
#guard halves (loads (plug 1 (image := { prg := 512, chr := 0, chrRam := 8 }))
  [(0x8000, 8), (0xa000, 0x10), (0xe000, 5)]) == [16, 21]
#guard halves (loads (plug 1) [(0xa000, 0x10), (0xe000, 5)]) == [5, 15]
-- Bit 4 of the program bank disables the RAM of revision B only. On revision A
-- it lets bit 3 choose the half of the fixed bank too.
#guard [1, 155].map (fun m ↦ work (load (plug m) 0xe000 0x15)) == [none, some 0]
#guard [0x05, 0x15, 0x1d].map (fun v ↦ halves (load (plug 155) 0xe000 v)) == [[5, 15], [5, 7], [13, 15]]
#guard [0x05, 0x15, 0x1d].map (fun v ↦ halves (loads (plug 155) [(0x8000, 8), (0xe000, v)])) ==
  [[0, 5], [0, 5], [8, 13]]
#guard halves (load (plug 1) 0xe000 0x15) == [5, 15]
-- The deprecated submapper 3 means the same revision A.
#guard halves (load (plug 1 3) 0xe000 0x15) == [5, 7] && halves (load (plug 1 4) 0xe000 0x15) == [5, 15]
-- SEROM ignores the program banks. KS-7058 ignores the name tables.
#guard halves (loads (plug 1 5 (image := { prg := 32 })) [(0x8000, 8), (0xe000, 1)]) == [0, 1]
#guard halves (loads (plug 1 (image := { prg := 32 })) [(0x8000, 8), (0xe000, 0)]) == [0, 0]
#guard namePages (load (plug 1 7 (image := { vertical := true })) 0x8000 0) == [0, 1, 0, 1]

/-! ## NES-EVENT -/

private def event (values : List UInt8) : State := values.foldl (load · 0xa000) (load (plug 105) 0xe000 5)
-- The first 32 KiB stay until bit 4 was 0 and then 1, whatever the MMC1's registers hold.
#guard [[], [0x1a], [0x0a], [0x1a, 0x0a], [0x00, 0x1a]].map (fun v ↦ halves (event v)) ==
  [[0, 1], [0, 1], [0, 1], [0, 1], [13, 15]]
#guard [0, 8, 0xc].all fun control ↦ halves (load (event []) 0x8000 control) == [0, 1]
#guard halves (event [0, 0x1a]).softReset == [0, 1]
-- Bits 1 and 2 choose 32 KiB of the first ROM in every program mode of the MMC1.
#guard [0, 8, 0xc].all fun control ↦ halves (load (event [0, 0x14]) 0x8000 control) == [4, 5]
#guard halves (load (event [0, 0x18]) 0x8000 8) == [8, 13]
#guard tables (event [0, 0x1f]) == [0, 1]
-- The timer runs while bit 4 is 0. All switches open need $20000000 cycles.
private def nearly (switches : UInt32) (goal : UInt32) (values : List UInt8) : State :=
  let s := values.foldl (load · 0xa000) (plug 105 (image := { switches }))
  { s with regs := s.regs.set! 7 (goal - 9) }
#guard cyclesToIrq (nearly 0 0x20000000 [0]) 20 == some 9
#guard cyclesToIrq (nearly 4 0x28000000 [0]) 20 == some 9
#guard cyclesToIrq (nearly 15 0x3e000000 [0]) 20 == some 9
#guard cyclesToIrq (nearly 4 0x20000000 [0]) 20 == none
#guard cyclesToIrq (nearly 0 0x20000000 [0x10]) 20 == none
#guard let s := (List.range 12).foldl (fun s _ ↦ s.tick) (nearly 0 0x20000000 [0])
  (s.irq, (load s 0xa000 0).irq, (load s 0xa000 0x10).irq) == (true, true, false)

end Lemurs.NES.Boards.Probe
