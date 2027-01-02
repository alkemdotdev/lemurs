import Lemurs.NES.Boards.Probe

/-!
# Mappers 256 to 341 follow their pages

Every line writes a few registers of a blank cartridge and compares the banks with the
numbers that the page of the mapper gives for them. Program banks count 8 KiB unless a
line says 16, pattern banks count 1 KiB.
-/
namespace Lemurs.NES.Boards.Probe

private def game (mapper : Nat) (accesses : List (Nat × UInt8)) (submapper : Nat := 0)
    (prg : Nat := 512) (chr : Nat := 256) (chrRam : Nat := 0) (work : Nat := 8)
    (switches : UInt32 := 0) : State :=
  writes (plug mapper submapper { prg, chr, chrRam, work, switches }) accesses

/-- The 16 KiB banks at $8000 and $C000. -/
private def halves (s : State) : Nat × Nat := ((prgBanks s 16)[0]!, (prgBanks s 16)[2]!)
/-- The 8 KiB pattern bank, if all eight windows follow one. -/
private def chr8 (s : State) : Nat :=
  let banks := chrBanks s
  if banks == (List.range 8).map (banks[0]! + ·) then banks[0]! / 8 else 999
private def vertical : List Nat := [0, 1, 0, 1]
private def horizontal : List Nat := [0, 0, 1, 1]
private def read (s : State) (addr : Nat) (openBus : UInt8 := 0xff) : UInt8 :=
  (s.cpuFetch addr openBus 1).1
/-- Whether a PPU write reaches the pattern memory. -/
private def chrWrites (s : State) : Bool := (s.ppuWrite 5 0xa5).ppuRead 5 == 0xa5
/-- Rises of A12 until the interrupt. -/
private def risesToIrq (s : State) : Option Nat :=
  let states := (List.range 20).foldl (init := [s]) fun states i ↦
    a12Rise (states.headD s) (341 * (i + 1)) :: states
  states.reverse.findIdx? (·.irq)

/-! ## AA6023 -/

private def coolboy (submapper : Nat) (accesses : List (Nat × UInt8)) (prg : Nat := 4096) : State :=
  writes (plug 268 submapper { prg, chr := 0, chrRam := 256 }) accesses
-- Every register powers on as 0, and 0 in $A000 puts the tables side by side. The header
-- cannot name a mirroring here. A 402-in-1 menu copies one byte too many to $2400.
#guard [false, true].map (fun vertical ↦
  namePages (plug 268 0 { prg := 2048, chr := 0, chrRam := 256, vertical })) ==
    [[0, 1, 0, 1], [0, 1, 0, 1]]

-- At power-on A17 and A18 follow the MMC3, so the menu sees the first 512 KiB.
#guard prgBanks (coolboy 0 []) == [0, 1, 0x3e, 0x3f]
-- A game of 128 KiB at A23 + A21 + A20 + 5 * 128 KiB.
#guard prgBanks (coolboy 0 [(0x6000, 0x55), (0x6001, 0x94)] 16384) == [0x5d0, 0x5d1, 0x5de, 0x5df]
-- The registers of submappers 1 and 3 sit at $5000 and those of 2 at $7000.
#guard prgBanks (coolboy 1 [(0x6000, 0x45), (0x6001, 0x80)]) == [0, 1, 0x3e, 0x3f]
#guard prgBanks (coolboy 1 [(0x5000, 0x45), (0x5001, 0x80)]) == [0x50, 0x51, 0x5e, 0x5f]
#guard prgBanks (coolboy 2 [(0x6000, 0x45), (0x6001, 0x80)]) == [0, 1, 0x3e, 0x3f]
#guard prgBanks (coolboy 2 [(0x7000, 0x45), (0x7001, 0x80)]) == [0x50, 0x51, 0x5e, 0x5f]
-- The mask $F007 ignores A3 to A11.
#guard prgBanks (coolboy 0 [(0x6ff8, 0x45), (0x6ab1, 0x80)]) == [0x50, 0x51, 0x5e, 0x5f]
-- Bits 5 and 6 of $xxx1 hand A20 and A19 to the MMC3, for 2 MiB.
#guard prgBanks (coolboy 0 [(0x6001, 0x60), (0x8000, 6), (0x8001, 0xc5)]) == [0xc5, 1, 0xfe, 0xff]
-- GNROM mode with 32 KiB, with 16 KiB, and with the other polarity on submapper 3.
#guard prgBanks (coolboy 0 [(0x6000, 0xc2), (0x6001, 0x82), (0x6003, 0x1c)]) ==
  [0x2c, 0x2d, 0x2e, 0x2f]
#guard prgBanks (coolboy 0 [(0x6000, 0xc2), (0x6001, 0x80), (0x6003, 0x1e)]) ==
  [0x2e, 0x2f, 0x2e, 0x2f]
#guard prgBanks (coolboy 3 [(0x5000, 0xc2), (0x5001, 0x80), (0x5003, 0x1c)]) ==
  [0x2c, 0x2d, 0x2e, 0x2f]
#guard prgBanks (coolboy 3 [(0x5000, 0xc2), (0x5001, 0x90), (0x5003, 0x1e)]) ==
  [0x2e, 0x2f, 0x2e, 0x2f]
-- Bit 1 of $xxx1 is A22 on submapper 3.
#guard prgBanks (coolboy 3 [(0x5000, 0x40), (0x5001, 0x82)] 8192) == [0x200, 0x201, 0x20e, 0x20f]
-- $xxx2 selects 8 KiB of patterns in GNROM mode only.
#guard chr8 (coolboy 0 [(0x6002, 5), (0x6003, 0x10)]) == 5
#guard chr8 (coolboy 0 [(0x6002, 5)]) == 0
-- Bit 7 of $xxx0 takes A17 of the patterns from bit 3.
#guard chrBanks (coolboy 0 [(0x6000, 0x88)]) == [128, 129, 130, 131, 132, 133, 134, 135]
-- The lock holds everything but $xxx2. It does not work in GNROM mode.
#guard prgBanks (coolboy 0 [(0x6000, 0x41), (0x6001, 0x80), (0x6003, 0x80), (0x6000, 0x45)])
  == [0x10, 0x11, 0x1e, 0x1f]
#guard prgBanks (coolboy 0 [(0x6001, 0x82), (0x6003, 0x90), (0x6000, 0x45)]) ==
  [0x50, 0x51, 0x52, 0x53]
#guard prgBanks (coolboy 0 [(0x6000, 0x45), (0x6001, 0x80), (0x6003, 0x80)]).softReset
  == [0, 1, 0x3e, 0x3f]
-- So does the MMC3 part. Otherwise bank 5 would stay at $C000.
#guard prgBanks (coolboy 0 [(0x8000, 0x46), (0x8001, 5)]).softReset == [0, 1, 0x3e, 0x3f]
-- The weird mode shows bank 0 instead of the fixed banks and half of each 2 KiB.
#guard prgBanks (coolboy 0 [(0x6003, 0x40), (0x8000, 6), (0x8001, 9)]) == [9, 1, 0, 0]
#guard chrBanks (coolboy 0 [(0x6003, 0x40), (0x8000, 0), (0x8001, 9)]) == [9, 0, 2, 0, 4, 5, 6, 7]
-- Submapper 4 puts A20 and A21 on bits 4 and 5 of $xxx0.
#guard prgBanks (coolboy 4 [(0x6000, 0x71), (0x6001, 0x80)]) == [0x190, 0x191, 0x19e, 0x19f]
-- Submapper 6 has two program chips. Bit 3 or line A17 of the patterns picks one.
#guard prgBanks (coolboy 6 [(0x6000, 0xc8), (0x6001, 0x80)]) == [256, 257, 270, 271]
#guard prgBanks (coolboy 6 [(0x6000, 0x40), (0x6001, 0x80)]) == [0, 1, 14, 15]
#guard prgBanks (coolboy 6 [(0x6000, 0x40), (0x6001, 0x80), (0x8000, 0), (0x8001, 0x80)])
  == [256, 257, 270, 271]
-- Submapper 8 protects the pattern RAM, 0 ignores that bit there.
#guard chrWrites (coolboy 8 []) && !chrWrites (coolboy 8 [(0x6000, 0x10)])
#guard chrWrites (coolboy 0 [(0x6000, 0x10)])
-- Submapper 10 shows one page unless bit 5 is set.
#guard namePages (coolboy 10 [(0x6000, 0x10)]) == [1, 1, 1, 1]
#guard namePages (coolboy 10 [(0x6000, 0x30), (0xa000, 1)]) == horizontal
-- $xxx4 takes pattern banks 8 and 9 from RAM on a board with both chips.
#guard
  let s := writes (plug 268 0 { chr := 128, chrRam := 8 })
    [(0x6004, 9), (0x8000, 2), (0x8001, 9), (0x8000, 3), (0x8001, 10)]
  ppuAt s 0x1000 == some (.chrRam, 1) && ppuAt s 0x1400 == some (.chr, 10)
-- Work RAM answers at $5000 too, and bit 6 of $A001 does not protect it.
#guard cpuAt (coolboy 1 [(0x5003, 0x20)]) 0x5000 == some (.work, 4)
#guard cpuAt (coolboy 1 []) 0x5000 == none
#guard read (coolboy 0 [(0xa001, 0xc0), (0x7000, 0x5a)]) 0x7000 == 0x5a
#guard cpuAt (coolboy 0 [(0xa001, 0)]) 0x7000 == none
-- A latch of 0 gives no further interrupts, as on NEC's MMC3.
#guard risesToIrq (coolboy 0 [(0xc000, 3), (0xc001, 0), (0xe001, 0)]) == some 4
#guard risesToIrq (coolboy 0 [(0xc000, 0), (0xc001, 0), (0xe001, 0)]) == some 1

/-! ## OneBus -/

-- $4107 to $4109, and the MMC3 registers.
#guard prgBanks (game 256 [(0x4107, 5), (0x4108, 6)]) == [5, 6, 0x3e, 0x3f]
#guard prgBanks (game 256 [(0x8000, 6), (0x8001, 5)]) == [5, 1, 0x3e, 0x3f]
#guard prgBanks (game 256 [(0x4107, 5), (0x4109, 7), (0x410b, 0x40)]) == [5, 1, 7, 0x3f]
#guard prgBanks (game 256 [(0x4107, 5), (0x4105, 0x40)]) == [0x3e, 1, 5, 0x3f]
-- $4105 mirrors $8000, so its low bits choose the register behind $8001. Bit 3 of $410B
-- cuts off $8000 to $FFFF but not $4107.
#guard prgBanks (game 256 [(0x4105, 6), (0x8001, 5)]) == [5, 1, 0x3e, 0x3f]
#guard prgBanks (game 256 [(0x8000, 6), (0x4105, 0x47), (0x8001, 5)]) == [0x3e, 5, 0, 0x3f]
#guard prgBanks (game 256 [(0x410b, 8), (0x8000, 6), (0x8001, 5)]) == [0, 1, 0x3e, 0x3f]
#guard prgBanks (game 256 [(0x410b, 8), (0x4107, 5)]) == [5, 1, 0x3e, 0x3f]
#guard namePages (game 256 [(0x410b, 8), (0xa000, 0)]) == horizontal &&
  namePages (game 256 [(0x410b, 8), (0x4106, 0)]) == vertical
-- $410B cuts the inner bank to 128 KiB and $410A fills the lines above. $4100 adds 2 MiB.
#guard prgBanks (game 256 [(0x410a, 0x20), (0x410b, 2)]) == [0x20, 0x21, 0x2e, 0x2f]
#guard prgBanks (game 256 [(0x4100, 0x10), (0x410b, 7)] (prg := 4096)) ==
  [0x100, 0x101, 0x1fe, 0x1ff]
-- $2016 and $2012, the intermediate bank and a board without a pattern ROM.
#guard chrBanks (game 256 [(0x2016, 9), (0x2012, 20)]) == [8, 9, 2, 3, 20, 5, 6, 7]
#guard chrBanks (game 256 [(0x2018, 0x10)] (chr := 512)) == [256, 257, 258, 259, 260, 261, 262, 263]
#guard chr8 (game 256 [(0x201a, 0x2e)]) == 5
#guard ppuAt (game 256 [(0x2012, 20)] (chr := 0)) 0x1000 == some (.prg, 20)
-- Submappers 1 and 2 swap the registers.
#guard chrBanks (game 256 [(0x2016, 20), (0x8000, 3), (0x8001, 30)] 1) == [0, 1, 2, 3, 30, 5, 6, 20]
#guard prgBanks (game 256 [(0x4107, 5), (0x8000, 7), (0x8001, 9)] 2) == [9, 5, 0x3e, 0x3f]
-- On submapper 5 $2012 to $2017 reach six different banks, in reverse order.
#guard chrBanks (game 256 ((List.range 6).map fun i ↦ (0x2012 + i, (10 * i).toUInt8)) 5) ==
  [30, 31, 20, 21, 10, 0, 50, 40]
#guard risesToIrq (game 256 [(0x4101, 3), (0x4102, 0), (0x4104, 0)]) == some 4
-- Mapper 270. A24 follows another pin on submapper 3, and only an output pin counts.
#guard prgBanks (game 270 [(0x412b, 2), (0x412c, 2)] 1 (prg := 32768) (chr := 8)) ==
  [0x800, 0x801, 0x83e, 0x83f]
#guard prgBanks (game 270 [(0x412b, 7), (0x412c, 2)] 3 (prg := 32768) (chr := 8)) ==
  [0, 1, 0x3e, 0x3f]
#guard prgBanks (game 270 [(0x412c, 2)] 1 (prg := 32768) (chr := 8)) == [0, 1, 0x3e, 0x3f]
#guard ppuAt (game 270 [(0x4242, 1)] 2 (chrRam := 8)) 0x0400 == some (.chrRam, 1)
#guard ppuAt (game 270 [(0x4242, 1)] 1 (chrRam := 8)) 0x0400 == some (.chr, 1)
#guard ppuAt (game 296 [(0x411d, 4)] (chrRam := 8)) 0x0400 == some (.chrRam, 1)

/-! ## MMC3 clones -/

-- 257. 32 KiB, scattered and mixed modes, and one bit per pixel.
#guard prgBanks (game 257 [(0x5000, 0x13)]) == [12, 13, 14, 15]
#guard read (game 257 []) 0x9abc == 0x37
#guard read (game 257 [(0x5000, 0x62)]) 0x8000 == 0x90
#guard namePages (game 257 [(0x5000, 8)]) == horizontal
#guard namePages (game 257 [(0x5400, 8)]) == vertical
#guard
  let s := ((game 257 [] 2 (chr := 0) (chrRam := 8)).ppuWrite 0x100f 0x3c).cpuWrite 0x5000 0x80
  let s := (s.observe 0x0000 0).observe 0x2201 4
  -- The name's address moves reads and writes alike.
  s.ppuRead 0x0007 == 0x3c && ((s.ppuWrite 0x0005 9).cpuWrite 0x5000 0).ppuRead 0x100d == 9
-- 258. The numbers that the start code of the games needs.
#guard [0x5003, 0x5004, 0x5005, 0x5006].map (fun a ↦ read (game 258 []) a 0x50) ==
  [0x51, 0x52, 0x54, 0x5f]
#guard [0x5003, 0x5004, 0x5005, 0x5006].map (fun a ↦ read (game 258 [(0x5002, 3)]) a 0x50)
  == [0x51, 0x50, 0x54, 0x55]
#guard read (game 258 [(0x5002, 0)]) 0x5006 0x50 == 0x50
-- 260. 128 KiB of an MMC3 game, NROM-128, NROM-256 and a CNROM game.
#guard prgBanks (game 260 [(0x5000, 2), (0x5001, 0x10)]) == [0x20, 0x21, 0x2e, 0x2f]
#guard prgBanks (game 260 [(0x5001, 0x10)]) == [0x20, 0x21, 0x3e, 0x3f]
#guard halves (game 260 [(0x5000, 4), (0x5001, 5)]) == (5, 5)
#guard halves (game 260 [(0x5000, 5), (0x5001, 5)]) == (4, 5)
#guard chr8 (game 260 [(0x5000, 7), (0x5002, 9), (0x8000, 2)]) == 10
#guard chr8 (game 260 [(0x5000, 6), (0x5002, 9), (0x8000, 2)]) == 8
#guard namePages (game 260 [(0x5000, 4), (0x8000, 4)]) == horizontal
#guard halves (game 260 [(0x5000, 0x84), (0x5001, 5)]) == (0, 0)
-- 262. One line for each 2 KiB, or RAM.
#guard chrBanks (game 262 [(0x4100, 0x0a)] (chr := 512)) == [256, 257, 2, 3, 4, 5, 262, 263]
#guard ppuAt (game 262 [(0x4100, 0x40)] (chrRam := 8)) 0x0800 == some (.chrRam, 2)
#guard read (game 262 [] (switches := 1)) 0x4100 0 == 0x80
-- 263. $8000 with 1 (read as 4) and $9000 with $20 (read as 2).
#guard chrBanks (game 263 [(0x8000, 1), (0x9000, 0x20)]) == [0, 1, 2, 3, 4, 5, 2, 7]
#guard chrBanks (game 263 [(0x8000, 1), (0x8001, 0x20)]) == [0, 1, 2, 3, 4, 5, 6, 7]
-- 267. Bits 5, 2 and 1 of $6000.
#guard prgBanks (game 267 [(0x6000, 0x22)] (prg := 2048)) == [0xa0, 0xa1, 0xbe, 0xbf]
#guard chrBanks (game 267 [(0x6000, 2)]) == [128, 129, 130, 131, 132, 133, 134, 135]
-- 269. Four writes in turn, and patterns with mixed lines from the program ROM.
#guard prgBanks (game 269 [(0x5000, 0), (0x5000, 0x20), (0x5008, 0xff), (0x5000, 1), (0x5000,
  0x30)])
  == [0x20, 0x21, 0x2e, 0x2f]
#guard ppuAt (game 269 [(0x5000, 0x80), (0x5000, 0), (0x5000, 1), (0x5000, 0)]) 0x0400 ==
  some (.prg, 129)
#guard (game 269 [(0x5000, 1), (0x5000, 0), (0x5000, 0xf)]).ppuRead 0 == 0x40
-- 287. The mode bit and the switch. The address counts, not the data.
#guard prgBanks (game 287 [(0x6029, 0)]) == [24, 25, 26, 27]
#guard prgBanks (game 287 [(0x6025, 0)]) == [16, 17, 30, 31]
#guard prgBanks (game 287 [(0x6025, 0)] (switches := 1)) == [24, 25, 26, 27]
#guard prgBanks (game 287 [(0x6000, 0x29)]) == [0, 1, 14, 15]
#guard prgBanks (game 287 [(0xa001, 0), (0x6001, 0)]) == [0, 1, 14, 15]
-- 291. The register answers without work RAM.
#guard prgBanks (game 291 [(0xa001, 0), (0x6000, 0x64)]) == [24, 25, 26, 27]
#guard chrBanks (game 291 [(0x6000, 0x40)] (chr := 512)) == [256, 257, 258, 259, 260, 261, 262, 263]
-- 292. Reads at $6000 pick up the last byte written anywhere, here at $0010.
private def dragon (accesses : List (Nat × UInt8)) : State :=
  (((game 292 accesses (chr := 512)).cpuWrite 0x10 5).cpuFetch 0x6000 0x60).2
#guard chrBanks (dragon [(0x6000, 0xe0)]) == [0, 1, 2, 3, 20, 21, 22, 23]
#guard chrBanks (dragon [(0x6000, 0xc0)]) == [10, 11, 2, 3, 0, 1, 2, 3]
#guard chrBanks (dragon [(0x6000, 0xc0), (0xa001, 0)]) == [0, 1, 2, 3, 0, 1, 2, 3]
-- 313. Each reset moves to the next game, whose size follows the submapper.
#guard prgBanks (game 313 []).softReset == [16, 17, 30, 31]
#guard prgBanks (game 313 [] 1).softReset == [32, 33, 62, 63]
#guard (chrBanks (game 313 []).softReset)[0]! == 128 && (chrBanks (game 313 [] 2 (chr :=
  512)).softReset)[0]! == 256
#guard prgBanks ((List.range 4).foldl (fun s _ ↦ s.softReset) (game 313 [])) == [0, 1, 14, 15]
-- 315. The last quarter drives A14 directly.
#guard prgBanks (game 315 [(0x6800, 2)]) == [16, 17, 30, 31]
#guard prgBanks (game 315 [(0x6800, 6), (0x8000, 6), (0x8001, 4), (0x8000, 7), (0x8001, 5)])
  == [0x34, 0x35, 0x36, 0x37]
#guard chrBanks (game 315 [(0x6800, 8)]) == [64, 65, 66, 67, 68, 69, 70, 71]
#guard prgBanks (game 315 [(0xa001, 0xc0), (0x6800, 2)]) == [0, 1, 14, 15]
-- 321 and 322 read the address.
#guard prgBanks (game 321 [(0x603c, 0)]) == [28, 29, 30, 31]
#guard prgBanks (game 321 [(0x6004, 0)]) == [16, 17, 30, 31]
#guard prgBanks (game 322 [(0x6000 + 0x0c, 0)]) == [0x18, 0x19, 0x18, 0x19]
#guard prgBanks (game 322 [(0x6000 + 0x0d, 0)]) == [0x18, 0x19, 0x1a, 0x1b]
#guard prgBanks (game 322 [(0x6000 + 0x28, 0)]) == [16, 17, 30, 31]
-- With bit 7 the outer number 2 means 2 * 256 KiB of both chips.
#guard prgBanks (game 322 [(0x6000 + 0xb0, 0)] (prg := 2048)) == [64, 65, 94, 95]
#guard (chrBanks (game 322 [(0x6000 + 0xb0, 0)] (chr := 2048)))[0]! == 512
-- NROM games keep 128 KiB, whatever bit 7 says.
#guard prgBanks (game 322 [(0x6000 + 0x88, 0)]) == [16, 17, 16, 17]
-- 325. Line A3 selects the register, and two lines trade places on each side.
#guard prgBanks (game 325 [(0x8000, 6), (0x8008, 4)]) == [8, 1, 62, 63]
#guard chrBanks (game 325 [(0x8000, 2), (0x8008, 2)]) == [0, 1, 32, 33, 32, 5, 36, 37]
-- 327. The lock waits for the first outer bank.
#guard prgBanks (game 327 [(0x6002, 0), (0x6001, 0)]) == [32, 33, 46, 47]
#guard prgBanks (game 327 [(0x600a, 0)]) == [32, 33, 62, 63]
#guard ppuAt (game 327 [(0x6010, 0)] (chrRam := 8)) 0x0800 == some (.chrRam, 2)
-- 333. A12 selects the outer register.
#guard prgBanks (game 333 [(0x9000, 6)]) == [24, 25, 26, 27]
#guard prgBanks (game 333 [(0x9000, 0x14), (0x8000, 6), (0x8001, 5)]) == [21, 17, 30, 31]
#guard prgBanks (game 333 [(0x9000, 0x14), (0x9000, 0x16)]) == [16, 17, 30, 31]
-- 334. The MMC3 does not reach the program.
#guard prgBanks (game 334 [(0x6000, 4), (0x8000, 6), (0x8001, 9)]) == [8, 9, 10, 11]
#guard read (game 334 [] (switches := 1)) 0x6002 0x60 == 0x61
-- 339. The same address starts games of different sizes on the five submappers.
#guard halves (game 339 [(0x6003, 0)]) == (3, 3) && halves (game 339 [(0x6006, 0)]) == (6, 7)
#guard (List.range 5).map (fun s ↦ halves (game 339 [(0x6012, 0)] s)) ==
  [(18, 18), (18, 18), (18, 19), (18, 19), (18, 19)]
#guard halves (game 339 [(0x6005, 0)] 1) == (4, 5) && halves (game 339 [(0x6005, 0)] 3) == (5, 5)
#guard prgBanks (game 339 [(0x6028, 0), (0x6010, 0)]) == [16, 17, 30, 31]

/-! ## The J.Y. Company chip -/

-- 8 KiB program banks, 1 KiB pattern banks, and $D003.
private def jyBanks (mapper : Nat) (outer : UInt8) : List Nat × List Nat :=
  let s := game mapper [(0xd000, 0x1a), (0x8000, 0x25), (0x9000, 0x81), (0xa000, 0x01), (0xd003,
    outer)]
    (prg := 2048) (chr := 1024)
  (prgBanks s, (chrBanks s).take 1)
#guard jyBanks 281 2 == ([0x45, 0x40, 0x40, 0x5f], [0x281])
#guard jyBanks 295 5 == ([0x55, 0x50, 0x50, 0x5f], [0x281])
#guard jyBanks 282 3 == ([0x25, 0x20, 0x20, 0x3f], [0x181])
#guard jyBanks 282 0x38 == ([0x05, 0, 0, 0x1f], [0x381])
#guard jyBanks 282 0x28 == ([0x05, 0, 0, 0x1f], [0x181])
-- Reset brings back the last 32 KiB of the first game. $D000 to $D003 are clear again.
#guard prgBanks (game 281 [(0xd000, 6), (0x8003, 9), (0xd003, 2)]).softReset == [28, 29, 30, 31]

/-! ## Latches -/

private def latched (mapper addr : Nat) (data : UInt8 := 0) (submapper : Nat := 0) :
    (Nat × Nat) × Nat × List Nat :=
  let s := game mapper [(addr, data)] submapper (prg := 2048) (chr := 1024)
  (halves s, chr8 s, namePages s)
#guard latched 261 (0x8000 ||| 0x335) == ((13, 13), 5, horizontal)
#guard latched 261 (0x8000 ||| 0x365) == ((12, 13), 5, vertical)
#guard latched 265 (0x8000 ||| 0x2a2) 5 == ((77, 77), 0, horizontal)
#guard latched 265 (0x8000 ||| 0x220) 5 == ((77, 79), 0, vertical)
#guard latched 271 0x8000 0 == ((0, 1), 0, horizontal)
#guard latched 288 0xffef == ((2, 3), 7, horizontal)
#guard latched 290 (0x8000 ||| 0x1ac3) == ((7, 7), 19, vertical)
#guard latched 290 (0x8000 ||| 0x1c43) == ((6, 7), 3, horizontal)
#guard latched 299 0x8000 0xa1 == ((4, 5), 9, vertical)
#guard latched 300 0x801d == ((7, 7), 7, horizontal)
#guard latched 338 0x800d == ((5, 5), 5, vertical)
#guard latched 341 0x8502 == ((5, 5), 5, horizontal)
-- 265 locks the address but not the data.
#guard halves (game 265 [(0xa080, 1), (0x80a0, 2)]) == (2, 2)
-- 271 has bus conflicts. This blank ROM holds 0 at $8000 and $1F at the end.
#guard halves (game 271 [(0xfc00, 0x35)] (prg := 128)) == (2, 3)
-- 283. The extra chip appears if the ROM has an odd size.
#guard cpuAt (game 283 []) 0x6000 == some (.prg, 31 * 8)
#guard cpuAt (game 283 [] (prg := 272)) 0x6000 == some (.prg, 33 * 8)
#guard halves (game 283 [(0x8000, 3)]) == (6, 7)
-- With 256 KiB and the extra chip, bank 9 is bank 1 again.
#guard halves (game 283 [(0x8000, 9)] (prg := 272)) == (2, 3)
-- 285. Both submappers in both modes.
#guard halves (game 285 [(0x8000, 0x1b)]) == (27, 31) && halves (game 285 [(0x8000, 0x1b)] 1) ==
  (11, 15)
#guard halves (game 285 [(0x8000, 0x45)]) == (4, 5)
#guard namePages (game 285 [(0x8000, 0x20)]) == horizontal &&
  namePages (game 285 [(0x8000, 0x20)] 1) == vertical
#guard namePages (game 285 [(0x8000, 8)] 1) == horizontal &&
  namePages (game 285 [(0x8000, 0xa0)] 1) == [1, 1, 1, 1]
-- 286. Only the line of the closed pad lets a program write pass.
#guard prgBanks (game 286 []) == [15, 15, 15, 15]
#guard prgBanks (game 286 [(0xa412, 0), (0xa823, 0)]) == [15, 2, 15, 15]
#guard prgBanks (game 286 [(0xa412, 0), (0xa823, 0)] (switches := 1)) == [15, 15, 3, 15]
#guard chrBanks (game 286 [(0x8c03, 0)]) == [0, 1, 0, 1, 0, 1, 6, 7]
#guard namePages (game 286 [(0xc001, 0)]) == horizontal
-- 289. Four modes, the protection and the pads.
private def champion (mode outer : UInt8) : State :=
  game 289 [(0x6000, mode), (0x6001, outer), (0x8000, 2)]
  (chr := 0) (chrRam := 8)
#guard (List.range 4).map (fun m ↦ halves (champion m.toUInt8 0x0d)) ==
  [(13, 13), (12, 13), (10, 15), (15, 15)]
#guard chrWrites (champion 0 0) && !chrWrites (champion 4 0) && namePages (champion 8 0) ==
  horizontal
#guard read (game 289 [] (switches := 2)) 0x6000 0x60 == 0x62
-- 293. A write to $8000 fills both latches.
#guard halves (game 293 [(0xa000, 0x10), (0xc000, 3)]) == (11, 15)
#guard halves (game 293 [(0xa000, 0x50), (0xc000, 3)]) == (10, 15)
#guard halves (game 293 [(0xa000, 0x50), (0xc000, 11)]) == (10, 11)
#guard halves (game 293 [(0x8000, 0x21)]) == (17, 23)
-- 294 decodes A8 at $4100.
#guard halves (game 294 [(0x4100, 0x11), (0x8000, 2)]) == (10, 15)
#guard halves (game 294 [(0x4200, 0x11), (0x8000, 2)]) == (2, 7)
-- 310. The four modes and the protection.
private def newWorld (mode : Nat) : State := game 310 [(0x8000, 0x89), (0xc004 + mode, 2)] (prg :=
  4096)
  (chr := 0) (chrRam := 32)
#guard (List.range 4).map (fun m ↦ prgBanks (newWorld m)) == [[0x90, 0x91, 0x92, 0x93],
  [0x92, 0x93, 0x9e, 0x9f], [0x93, 0x93, 0x93, 0x93], [0x92, 0x93, 0x92, 0x93]]
#guard (List.range 4).map (fun m ↦ chrWrites (newWorld m)) == [false, true, true, false]
#guard chr8 (newWorld 1) == 2 && namePages (game 310 [(0x8000, 0x40)]) == horizontal
-- 314. At power-on the last 16 KiB of the first 128 KiB fill both halves.
#guard halves (game 314 []) == (7, 7)
#guard halves (game 314 [(0x5001, 0x82)]) == (4, 5)
#guard halves (game 314 [(0x5000, 0), (0x5001, 8), (0x8000, 3)]) == (19, 23)
#guard chr8 (game 314 [(0x5000, 0x84), (0x5002, 2)]) == 10
-- 319. Bit 5 is the lowest line in 16 KiB mode.
#guard halves (game 319 [(0x6004, 0x28)]) == (3, 3) && halves (game 319 [(0x6004, 0x58)]) == (6, 7)
#guard chr8 (game 319 [(0x6000, 0x50)]) == 5 && namePages (game 319 [(0x6004, 0x80)]) == vertical
#guard read (game 319 [] (switches := 1)) 0x5ff0 0x1f == 0x5f
-- 320. 256 KiB and 128 KiB games.
#guard halves (game 320 [(0xf0e3, 9)]) == (25, 31) && halves (game 320 [(0xf0f3, 9)]) == (25, 31)
#guard halves (game 320 [(0xf0e2, 9)]) == (25, 31) && halves (game 320 [(0xf0f2, 9)]) == (17, 23)
#guard halves (game 320 [(0xf1e3, 9)]) == (9, 15)
-- 324. A rising clock bit latches the outer bank until bit 3 locks it. Reset opens it.
-- The blank ROM holds the value $FF only in its last bank of 256 KiB.
private def farid (accesses : List UInt8) : State :=
  let s := game 324 [] (prg := 512) (chr := 0) (chrRam := 8)
  accesses.foldl (fun s v ↦ { s with prg := ⟨Array.replicate 524288 0xff⟩ }.cpuWrite 0xffff v) s
#guard halves (farid [0xa3]) == (19, 23) && halves (farid [0x23]) == (3, 7)
#guard halves (farid [0xa3, 0xb3]) == (19, 23) && halves (farid [0xa3, 0x00, 0xb3]) == (27, 31)
#guard halves (farid [0xab, 0x00, 0xb3]) == (19, 23) && halves (farid [0xab]).softReset == (3, 7)
-- 331. The pattern table that the PPU reads selects the program bank.
private def sevenInOne (mode : UInt8) : State :=
  game 331 [(0xa000, 0x0a), (0xc000, 0x1d), (0xe000, mode)]
#guard halves (sevenInOne 1) == (10, 15) && halves ((sevenInOne 1).observe 0x1000 9) == (13, 15)
#guard halves (sevenInOne 9) == (10, 11) && halves ((sevenInOne 1).observe 0x2000 9) == (10, 15)
#guard chrBanks (sevenInOne 1) == [132, 133, 134, 135, 140, 141, 142, 143]
-- 332. CNROM-256, CNROM-128 and NROM, and the pads that take the ROM off the bus.
private def super36 (low high latch : UInt8) (switches : UInt32 := 0) : State :=
  game 332 [(0x6000, low), (0x6001, high), (0x8000, latch)] (switches := switches)
#guard [0x04, 0x26, 0x36].map (fun h ↦ chr8 (super36 0 h 3)) == [7, 7, 6]
#guard halves (super36 0x4a 0 0) == (10, 10) && halves (super36 0x42 0 0) == (10, 11)
#guard cpuAt (super36 0 0x40 0 1) 0x8000 == none && cpuAt (super36 0 0x80 0 1) 0x8000 ==
  some (.prg, 0)
#guard halves (super36 0x4a 0 0).softReset == (0, 1)
-- 335. Bit 6 locks both registers.
#guard halves (game 335 [(0xc000, 0x1a)]) == (5, 5) && halves (game 335 [(0xc000, 0x0a)]) == (4, 5)
#guard chr8 (game 335 [(0xc000, 0x40), (0x8000, 3)]) == 0 && chr8 (game 335 [(0x8000, 3)]) == 3
-- 336. The ROM wins on D3 of submapper 1. Its byte at $C000 is 112 = $70.
#guard halves (game 336 [(0xc000, 0x1b)]) == (27, 31)
#guard halves (game 336 [(0xc000, 0x1b)] 1) == (16, 23)
#guard namePages (game 336 [(0xc000, 0x20)]) == horizontal &&
  namePages (game 336 [(0xc000, 0x20)] 2) == vertical
#guard namePages (game 336 [(0xc000, 8)] 2) == horizontal
-- 337. NROM modes protect the pattern RAM, and so does A13.
private def gameCard (outer : UInt8) (inner : Nat) : State :=
  game 337 [(0x8000, outer), (inner, 3)] (chr := 0) (chrRam := 8)
#guard [0x08, 0x48, 0x88, 0xc8].map (fun o ↦ halves (gameCard o 0xc000)) ==
  [(11, 11), (10, 11), (11, 15), (11, 15)]
#guard [0x08, 0x48, 0x88].map (fun o ↦ chrWrites (gameCard o 0xc000)) == [false, false, true]
#guard !chrWrites (gameCard 0x88 0xe000) && cpuAt (gameCard 0 0xc000) 0x6000 == some (.prg, 8)
-- 340. NROM takes its bank from the address and UNROM from the data.
#guard halves (game 340 [(0x802d, 2)]) == (13, 13) && halves (game 340 [(0x800d, 2)]) == (10, 15)
#guard namePages (game 340 [(0x802d, 2)]) == horizontal && namePages (game 340 [(0x8029, 2)]) ==
  vertical
-- 274. The extra chip answers at power-on and after a reset.
private def story (accesses : List (Nat × UInt8)) : State := game 274 accesses (prg := 2048 + 64)
#guard halves (story [(0x8000, 2), (0xa000, 0x13)]) == (130, 19)
#guard halves (story [(0x8000, 2), (0xe000, 0x13)]) == (18, 19)
#guard halves (story [(0x8000, 2), (0xdfff, 0x13)]) == (18, 19)
#guard halves (story [(0x8000, 2), (0xe000, 0x13)]).softReset == (130, 19)
#guard halves (game 274 [(0x8000, 2)] (prg := 2048)) == (2, 0)

/-! ## MMC1 inside -/

/-- Five writes of one bit fill an MMC1 register. -/
private def serial (addr value : Nat) : List (Nat × UInt8) :=
  (List.range 5).map fun i ↦ (addr, (value >>> i &&& 1).toUInt8)
#guard halves (game 323 (serial 0xe000 2)) == (2, 7)
#guard halves (game 323 ((0x6000, 0x20) :: serial 0xe000 2)) == (18, 23)
#guard halves (game 323 [(0x6000, 0x28), (0x6000, 0x10)]) == (16, 23)
#guard halves (game 323 (serial 0xe000 0x10 ++ [(0x6000, 0x20)])) == (0, 7)
#guard halves (game 323 [(0x6000, 0x28)]).softReset == (0, 7)
#guard chr8 (game 323 [(0x6000, 0x10)]) == 16
-- 297. Mapper 70 in the first half and an MMC1 in the second.
#guard halves (game 297 [(0x4120, 2), (0x8000, 0x25)] (prg := 256)) == (6, 7)
#guard chr8 (game 297 [(0x4120, 2), (0x8000, 0x25)]) == 5
#guard halves (game 297 ((0x4120, 1) :: serial 0xe000 2) (prg := 256)) == (10, 15)
#guard chr8 (game 297 [(0x4120, 1)]) == 16
-- The MMC1 misses the writes of a mapper 70 game and keeps its fixed last bank.
#guard halves (game 297 (serial 0x8000 0 ++ [(0x4120, 1)]) (prg := 256)) == (8, 15)

/-! ## Cartridges from disk games -/

private def steps (s : State) (start count : Nat) : List Nat :=
  (List.range count).map fun i ↦
    match cpuAt s (start + 0x800 * i) with | some (.prg, kib) => kib / 2 | _ => 999
#guard
  let s := game 302 [(0xb000, 5), (0xb001, 1), (0xc002, 7), (0xd000, 9), (0xe003, 2)] (prg := 128)
  steps s 0x8000 4 == [0x15, 0, 0, 7] && steps s 0x6000 4 == [9, 0, 0, 0x20] &&
    (prgBanks s).drop 1 == [13, 14, 15]
#guard namePages (game 302 [(0x9000, 1)]) == vertical && namePages (game 302 [(0xa000, 1)]) ==
  horizontal
-- 303. The bank waits for $5100. The timer counts down from the value at $4020 and $4021.
#guard halves (game 303 [(0x4a4c, 0)] (prg := 128)) == (0, 2)
#guard halves (game 303 [(0x4a4c, 0), (0x5100, 0)] (prg := 128)) == (7, 2)
#guard cyclesToIrq (game 303 [(0x4020, 0x10), (0x4021, 1)]) == some 0x111
#guard
  let s := (List.range 20).foldl (fun s _ ↦ s.tick) (game 303 [(0x4020, 5), (0x4021, 0)])
  let (flag, next) := s.cpuFetch 0x4030 0x40
  s.irq && flag == 0x41 && !next.irq
#guard namePages (game 303 [(0x4025, 8)]) == horizontal
-- 304. The counter stops at 5,750 and $4068 clears it.
#guard cpuAt (game 304 [(0x4027, 1)] (prg := 48)) 0x6000 == some (.prg, 40)
#guard cpuAt (game 304 [(0x4027, 1)] (prg := 32)) 0x6000 == some (.prg, 8)
#guard cyclesToIrq (game 304 [(0x4068, 1)]) == some 5750
#guard cyclesToIrq (game 304 [(0x4068, 1), (0x4068, 0)]) 9000 == none
#guard read (game 304 []) 0x4042 0x40 == 0xff && read (game 304 []) 0x4056 0x40 == 0x40
-- 305. Banks in reverse order from $8000.
#guard
  let s := game 305 [(0x9800, 40), (0x8000, 3)] (prg := 128)
  steps s 0x6000 4 == [3, 0, 0, 40] && steps s 0x8000 16 == (List.range 16).reverse
-- 306. The address selects the bank.
#guard [0xd903, 0xd90f, 0xd957, 0xd97f, 0xd803].map (fun a ↦
    (cpuAt (game 306 [(a, 0)] (prg := 128)) 0x6000).map (·.2 / 8)) ==
  [some 8, some 11, some 5, some 11, some 8]
-- 307. RAM between ROM banks and a page for each name table.
#guard
  let s := game 307 [(0x8000, 6), (0x8001, 3), (0x8000, 7), (0x8001, 4), (0x8000, 4), (0x8001,
    1)] (prg := 128)
  [0x6000, 0x7000, 0x8000, 0xa000, 0xb000, 0xc000, 0xe000].map (cpuAt s ·) ==
    [some (.work, 0), some (.prg, 60), some (.prg, 24), some (.prg, 112), some (.work, 4),
      some (.prg, 32),
     some (.prg, 120)] && namePages s == [0, 1, 0, 0]
#guard prgBanks (game 309 [(0x8000, 5), (0xa000, 9)] (prg := 128)) == [5, 13, 14, 15]
#guard namePages (game 309 [(0xe000, 8)]) == horizontal
#guard halves (game 312 [(0x6000, 5)] (prg := 128)) == (5, 7)
#guard halves (game 312 [(0x8000, 5)] (prg := 128)) == (0, 7) &&
  namePages (game 312 [(0x8000, 1)]) == horizontal

/-! ## Clones of the VRC2 and VRC4 -/

-- 266. $C000 sets the other bank, $900C the 32 KiB and $D000 the first pattern bank.
#guard prgBanks (game 266 [(0x8000, 0), (0xc000, 1), (0x900c, 8)] (prg := 128)) == [8, 9, 10, 11]
#guard prgBanks (game 266 [(0x8000, 0), (0xc000, 1), (0x980c, 8)] (prg := 128)) == [0, 1, 2, 3]
#guard chrBanks (game 266 [(0xd000, 5), (0xd004, 1), (0xa000, 7), (0xe00c, 2)])
  == [0x15, 0, 7, 0, 0, 0, 0, 0x20]
-- 272. Writes to $9004 reach both mirroring registers. 86 falls of A13 interrupt.
#guard [0, 1, 2, 3].map (fun m ↦ namePages (game 272 [(0x9004, m)])) ==
  [vertical, horizontal, [0, 0, 0, 0], [1, 1, 1, 1]]
private def falls (s : State) (count : Nat) : State :=
  (List.range count).foldl (fun s i ↦ (s.observe 0x2000 (4 * i)).observe 0 (4 * i + 2)) s
#guard !(falls (game 272 [(0xc008, 0)]) 85).irq && (falls (game 272 [(0xc008, 0)]) 86).irq
#guard !(falls (game 272 [(0xc008, 0), (0xc00c, 0)]) 86).irq && (game 272 [(0x800c, 0)]).irq
#guard !(writes (falls (game 272 [(0xc008, 0)]) 86) [(0xc004, 0)]).irq
-- 273. The two examples in the analysis of the circuit, and the end of the signal.
#guard cyclesToIrq (game 273 [(0xf008, 0), (0xf000, 0xff), (0xf008, 1)]) == some 0
#guard cyclesToIrq (game 273 [(0xf008, 0), (0xf000, 0xfe), (0xf008, 1)]) == some 256
#guard !((List.range 128).foldl (fun s _ ↦ s.tick) (game 273 [(0xf000, 0xff), (0xf008, 1)])).irq
-- 298. $F003 clears the pin and the counter runs on, where a VRC4 stops it.
private def lethal (mapper submapper : Nat) : State :=
  writes (game mapper [(0xf000, 0xe), (0xf002, 0xf), (0xf001, 6)] submapper) [(0xf003, 0)]
#guard cyclesToIrq (lethal 298 0) == some 2
#guard chrBanks (game 298 [(0xb000, 5), (0xb002, 1), (0xb001, 7)]) == [0x15, 7, 0, 0, 0, 0, 0, 0]
-- 308. 2,048 low cycles step the high counter, and 2,048 more start the interrupt.
#guard cyclesToIrq (game 308 [(0xf000, 0), (0xf003, 0x10), (0xf001, 0)]) == some 4096
#guard cyclesToIrq (game 308 [(0xf000, 0), (0xf003, 0x20), (0xf001, 0)]) == some 8192
#guard cyclesToIrq (game 308 [(0xf003, 0x10)]) 9000 == none

/-! ## Single games -/

-- 326. A4 selects patterns and name tables, whatever A13 and A14 say.
#guard
  let s := game 326 [(0x8000, 3), (0xa000, 4), (0xc003, 5), (0x8011, 9), (0xf017, 7), (0xf018,
    1)] (prg := 128)
  prgBanks s == [3, 4, 5, 15] && chrBanks s == [0, 9, 0, 0, 0, 0, 0, 7] && namePages s ==
    [1, 0, 0, 0]
-- 328. Random bits at $CE80 and $FE80 only.
#guard [0xce80, 0xfeff].all fun a ↦ read (game 328 [] (prg := 16)) a &&& 0xf2 == 0xf2
#guard read (game 328 [] (prg := 16)) 0xce7f == 3 && read (game 328 [] (prg := 16)) 0xfe00 == 15
#guard ((List.range 50).map fun i ↦ ((game 328 []).cpuFetch 0xce80 0 i.toUInt32).1).eraseDups.length > 4
-- 330. A 15-bit counter runs while bit 15 is set and stops when it overflows.
#guard prgBanks (game 330 [(0xe000, 9), (0xe800, 20), (0xf000, 3)]) == [9, 20, 3, 63]
#guard prgBanks (game 330 [(0xe400, 9)]) == [0, 0, 0, 63]
#guard (chrBanks (game 330 [(0x8800, 9)]))[1]! == 9 && namePages (game 330 [(0xd800, 1)]) ==
  [0, 0, 0, 1]
#guard cyclesToIrq (game 330 [(0x8400, 0xf0), (0xa400, 0xff)]) == some 16
#guard cyclesToIrq (game 330 [(0x8400, 0xf0), (0xa400, 0x7f)]) 9000 == none
-- 284. Banks, status, the timer, the queues and the palette of one tile.
private def drip (accesses : List (Nat × UInt8)) : State := game 284 accesses (prg := 256) (chr :=
  32)
#guard halves (drip [(0x800b, 3)]) == (3, 15)
#guard chrBanks (drip [(0x800d, 5), (0xbfff, 9)]) == [0, 1, 10, 11, 0, 1, 18, 19]
#guard read (drip []) 0x4800 == 0x64 && read (drip []) 0x5000 == 0x40
#guard read (drip [(0x8003, 1), (0x8001, 9)]) 0x5000 == 0 &&
  read (drip [(0x8001, 9), (0x8000, 0)]) 0x5000 == 0x40
#guard read (drip ((List.range 256).map fun _ ↦ (0x8005, 9))) 0x5800 == 0x80
#guard cyclesToIrq (drip [(0x8008, 10), (0x8009, 0x80)]) == some 11
#guard cyclesToIrq (drip [(0x8008, 10), (0x8009, 0)]) 9000 == none
#guard read (drip [(0x6000, 7)]) 0x6000 == 0 && read (drip [(0x800a, 8), (0x6000, 7)]) 0x6000 == 7
#guard [0, 1, 2, 3].map (fun m ↦ namePages (drip [(0x800a, m)])) ==
  [vertical, horizontal, [0, 0, 0, 0], [1, 1, 1, 1]]
#guard
  let tile := fun mode ↦ ((drip [(0x800a, mode), (0xc523, 2)]).ppuFetch 0x2523).2.ppuRead 0x23d1
  tile 4 == 0xaa && tile 0 == 0 && tile 5 == 0

end Lemurs.NES.Boards.Probe
