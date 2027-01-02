import Lemurs.NES.Boards.Probe

/-! # Tests for the boards around the MMC3

Expected banks come from the tables on https://www.nesdev.org/wiki/Mapper. -/
namespace Lemurs.NES.Boards.MMC3Licensed.Tests
open Probe

/-- Put a value into an MMC3 bank register. -/
private def bank (register value : UInt8) : List (Nat × UInt8) :=
  [(0x8000, register), (0x8001, value)]

private def read (s : State) (addr : Nat) (openBus : UInt8 := 0) : UInt8 :=
  (s.cpuFetch addr openBus).1

/-- The chip and bank at $1000, which register 2 selects. -/
private def sprites (s : State) : Option (Memory × Nat) := ppuAt s 0x1000

/-! ## Interrupts -/

/-- One line with sprites in the high table. A12 is high for four dots and low
for four, eight times. -/
private def line (s : State) (start : Nat) : State :=
  (List.range 8).foldl (init := s) fun s i ↦
    (s.observe 0x1000 (start + 261 + 8 * i)).observe 0x2000 (start + 265 + 8 * i)

/-- Interrupts in 241 lines if the handler acknowledges, reloads and enables. -/
private def interrupts (submapper : Nat) (latch : UInt8) : Nat := Id.run do
  let mut s := writes (plug 4 submapper) [(0xc000, latch), (0xc001, 0), (0xe001, 0)]
  let mut count := 0
  for i in [:241] do
    s := line s (341 * i)
    if s.irq then
      count := count + 1
      s := writes s [(0xe000, 0), (0xc001, 0), (0xe001, 0)]
  return count

-- An MC-ACC on hardware counted 241 and 120.
-- https://forums.nesdev.org/viewtopic.php?p=128148#p128148
#guard interrupts 3 0 == 241 && interrupts 3 1 == 120
-- A Sharp chip ignores every second reload request.
#guard interrupts 0 0 < 241

/-- The dot of the first interrupt, over two lines. -/
private def irqDot (submapper : Nat) (setup : List (Nat × UInt8)) : Option Nat := Id.run do
  let mut s := writes (plug 4 submapper) setup
  for dot in [1:682] do
    let x := dot % 341
    let high := 261 ≤ x && x < 325 && (x - 261) % 8 < 4
    s := s.observe (if high then 0x1000 else 0x2000) dot
    if s.irq then return some dot
  return none

-- The MC-ACC interrupts when A12 falls, four dots after an MMC3.
#guard irqDot 0 [(0xc000, 0), (0xe001, 0)] == some 261
#guard irqDot 3 [(0xc000, 0), (0xe001, 0)] == some 265
#guard irqDot 0 [(0xc000, 1), (0xe001, 0)] == some (341 + 261)
#guard irqDot 3 [(0xc000, 1), (0xe001, 0)] == some (341 + 265)

private def falls (s : State) (n : Nat) : State :=
  (List.range n).foldl (fun s i ↦ (s.observe 0x1000 (8 * i)).observe 0 (8 * i + 4)) s

private def acknowledged (s : State) : State := writes s [(0xe000, 0), (0xe001, 0)]

-- Falls 1, 9 and 17 count. A write to $C001 starts over.
#guard
  let armed := acknowledged (falls (writes (plug 4 3) [(0xc000, 0), (0xe001, 0)]) 1)
  !(falls armed 7).irq && (falls armed 8).irq &&
    !(falls armed 3).irq && (falls (writes (falls armed 3) [(0xc001, 0)]) 1).irq

-- A latch of zero interrupts 115 on every line and 114 only after a reload.
#guard
  let on115 := writes (plug 115) [(0xc000, 0), (0xc001, 0), (0xe001, 0)]
  let on114 := writes (plug 114) [(0xa001, 0), (0xc001, 0), (0xe001, 0)]
  let again := fun s ↦ (a12Rise (acknowledged (a12Rise s 20)) 60).irq
  (a12Rise on115 20).irq && (a12Rise on114 20).irq && again on115 && !again on114

-- A12 of 245 is grounded. An image with a pattern ROM is a plain MMC3.
#guard [(0, false), (256, true)].all fun (chr, fires) ↦
  let s := writes (plug 245 0 { chr, chrRam := 8 }) [(0xc000, 0), (0xc001, 0), (0xe001, 0)]
  (a12Rise s 20).irq == fires

/-! ## The RAM inside the MMC6 -/

private def hkrom (enables : UInt8) : State :=
  let full := writes (plug 4 1) [(0x8000, 0x20), (0xa001, 0xf0), (0x7000, 11), (0x7200, 22)]
  writes full [(0xa001, enables)]

#guard read (hkrom 0xf0) 0x7000 == 11 && read (hkrom 0xf0) 0x7200 == 22
-- The 1 KiB repeats up to $7FFF. Nothing answers below $7000.
#guard read (hkrom 0xf0) 0x7c00 == 11 && read (hkrom 0xf0) 0x6000 0x60 == 0x60
-- One readable half makes the other read zero. Without any, the bus stays open.
#guard read (hkrom 0x20) 0x7000 == 11 && read (hkrom 0x20) 0x7200 0x72 == 0
#guard read (hkrom 0x80) 0x7000 0x70 == 0 && read (hkrom 0x80) 0x7200 == 22
#guard read (hkrom 0x50) 0x7000 0x70 == 0x70
-- Each half takes writes only with both of its enables.
#guard read (writes (hkrom 0x20) [(0x7001, 5), (0xa001, 0xf0)]) 0x7001 == 0
#guard read (writes (hkrom 0x10) [(0x7001, 5), (0xa001, 0xf0)]) 0x7001 == 0
#guard read (writes (hkrom 0x30) [(0x7001, 5), (0x7201, 6), (0xa001, 0xf0)]) 0x7001 == 5
#guard read (writes (hkrom 0x30) [(0x7001, 5), (0x7201, 6), (0xa001, 0xf0)]) 0x7201 == 0
-- Bit 5 of $8000 clears $A001 and holds it.
#guard read (writes (hkrom 0xf0) [(0x8000, 0), (0xa001, 0xf0), (0x8000, 0x20)]) 0x7000 0x70 == 0x70
#guard prgBanks (writes (plug 4 1) (bank 0x66 5)) == [30, 1, 5, 31]

-- Old images give the MMC6 no number of its own. StarTropics writes $30 and $B0 to
-- $A001 and keeps bit 5 of $8000 set. An MMC3 would turn the RAM off or protect it.
private def unnamed (select control : UInt8) : State :=
  writes (plug 4) [(0x8000, select), (0xa001, control), (0x7000, 11)]
#guard [0x30, 0xb0, 0xf0].all fun control ↦ read (unnamed 0x26 control) 0x7000 == 11
#guard read (unnamed 6 0x30) 0x7000 0x70 == 0x70 && read (unnamed 6 0xc0) 0x7000 == 4 &&
  read (unnamed 6 0x80) 0x7000 == 11
-- Submapper 4 names an MMC3, which ignores bit 5.
#guard read (writes (plug 4 4) [(0x8000, 0x26), (0xa001, 0x30)]) 0x7000 0x70 == 0x70

/-! ## Multicarts -/

private def outer (mapper submapper : Nat) (image : Image) (value : UInt8)
    (setup : List (Nat × UInt8)) : State :=
  writes (plug mapper submapper image) (setup ++ [(0x6000, value)])

private def zz (value : UInt8) : State :=
  outer 37 0 { chr := 256 } value (bank 6 5 ++ bank 7 9 ++ bank 2 0x85)

#guard [0, 2].all fun v ↦ prgBanks (zz v) == [5, 1, 6, 7] && sprites (zz v) == some (.chr, 5)
#guard prgBanks (zz 3) == [13, 9, 14, 15] && sprites (zz 3) == some (.chr, 5)
#guard [4, 6].all fun v ↦
  prgBanks (zz v) == [21, 25, 30, 31] && sprites (zz v) == some (.chr, 133)
#guard prgBanks (zz 7) == [29, 25, 30, 31]
-- $A001 protects the register. Reset clears it.
#guard prgBanks (writes (zz 7) [(0xa001, 0xc0), (0x6000, 0)]) == [29, 25, 30, 31]
#guard prgBanks (writes (zz 7) [(0xa001, 0), (0x7fff, 0)]) == [29, 25, 30, 31]
#guard prgBanks (zz 7).softReset == [5, 1, 6, 7] && cpuAt (zz 0) 0x6000 == none

private def qj (value : UInt8) : State :=
  outer 47 0 { chr := 256 } value (bank 6 0x15 ++ bank 2 0x85)
#guard prgBanks (qj 0xfe) == [5, 1, 14, 15] && sprites (qj 0) == some (.chr, 5)
#guard prgBanks (qj 1) == [21, 17, 30, 31] && sprites (qj 1) == some (.chr, 133)
#guard prgBanks (writes (qj 1) [(0xa001, 0), (0x6000, 0)]) == [21, 17, 30, 31]

private def hik (value : UInt8) : State :=
  outer 49 0 { prg := 512, chr := 512 } value (bank 6 5 ++ bank 2 0x85)
#guard prgBanks (hik 0) == [0, 1, 2, 3] && prgBanks (hik 0x60) == [24, 25, 26, 27]
#guard prgBanks (hik 0x61) == [21, 17, 30, 31] && sprites (hik 0xc1) == some (.chr, 389)

private def sevenIn1 (control : UInt8) : State :=
  writes (plug 44 0 { prg := 1024, chr := 1024 }) (bank 6 0x15 ++ bank 2 0x85 ++ [(0xa001,
  control)])
#guard prgBanks (sevenIn1 0x80) == [5, 1, 14, 15] && sprites (sevenIn1 0x80) == some (.chr, 5)
#guard prgBanks (sevenIn1 0x85) == [0x55, 0x51, 0x5e, 0x5f]
#guard sprites (sevenIn1 0x85) == some (.chr, 0x285)
#guard [0x86, 0x87].all fun c ↦ prgBanks (sevenIn1 c) == [0x75, 0x61, 0x7e, 0x7f] &&
  sprites (sevenIn1 c) == some (.chr, 0x385)
#guard cpuAt (sevenIn1 0x85) 0x6000 == some (.work, 0) && cpuAt (sevenIn1 5) 0x6000 == none

private def jc (mapper : Nat) (value : UInt8) (pad : UInt32 := 0) : State :=
  outer mapper 0 { prg := 512, chr := 512, switches := pad } value (bank 6 0x15 ++ bank 2 0x85)
#guard [131, 205].all fun m ↦
  prgBanks (jc m 0) == [0x15, 1, 0x1e, 0x1f] && sprites (jc m 0) == some (.chr, 0x85) &&
  prgBanks (jc m 1) == [0x15, 0x11, 0x1e, 0x1f] && sprites (jc m 1) == some (.chr, 0x85) &&
  prgBanks (jc m 2) == [0x25, 0x21, 0x2e, 0x2f] && sprites (jc m 2) == some (.chr, 0x105) &&
  prgBanks (jc m 3) == [0x35, 0x31, 0x3e, 0x3f] && sprites (jc m 3) == some (.chr, 0x185) &&
  prgBanks (jc m 1 1) == [0x35, 0x31, 0x3e, 0x3f] && prgBanks (jc m 2 1) == [0x25, 0x21, 0x2e, 0x2f]

#guard prgBanks (writes (jc 205 3) [(0xa001, 0), (0x6000, 0)]) == [0x35, 0x31, 0x3e, 0x3f]

private def ga (values : List UInt8) (switches : UInt32 := 0) : State :=
  writes (plug 45 0 { prg := 1024, chr := 1024, switches })
    (bank 6 5 ++ bank 7 0x1c ++ bank 2 0x85 ++ values.map (0x6000, ·))
#guard prgBanks (ga []) == [5, 28, 62, 63] && sprites (ga []) == some (.chr, 0x85)
#guard prgBanks (ga [0x80, 0x10, 0x1e, 0x30]) == [21, 28, 30, 31]
#guard sprites (ga [0x80, 0x10, 0x1e, 0x30]) == some (.chr, 0x185)
-- $F keeps eight bank bits, $8 one and $7 none.
#guard sprites (ga [0, 0, 0x0f]) == some (.chr, 0x85) && sprites (ga [0, 0, 8]) == some (.chr, 1) &&
  sprites (ga [0, 0, 7]) == some (.chr, 0)
-- The fifth write meets the first register, unless bit 6 of the fourth locks them.
#guard sprites (ga [1, 0, 0, 0, 2]) == some (.chr, 2) &&
  sprites (ga [1, 0, 0, 0x40, 2]) == some (.chr, 1)
-- $6001 clears them, but neither a mirror at $7001 nor a write under the lock does.
#guard prgBanks (writes (ga [0, 0x10, 0, 0x30]) [(0x6001, 0)]) == [5, 28, 62, 63]
#guard prgBanks (writes (ga [0, 0x10, 0, 0x30]) [(0x7001, 0)]) == [21, 28, 30, 31]
#guard prgBanks (writes (ga [0, 0x10, 0, 0x70]) [(0x6001, 0)]) == [21, 28, 30, 31] &&
  prgBanks (ga [0, 0x10, 0, 0x70]).softReset == [5, 28, 62, 63]
#guard sprites (writes (ga [1, 0, 0]) [(0x6001, 0)]) == some (.chr, 0x85)
-- Pattern RAM keeps the MMC3's banks.
#guard chrBanks (writes (plug 45 0 { chr := 0, chrRam := 8 }) ([1, 0, 0].map (0x6000, ·))) ==
  List.range 8
#guard read (ga []) 0x5010 0x50 == 0x51 && read (ga []) 0x5020 0x50 == 0x50
#guard read (ga [] 1) 0x5010 0x50 == 0x50 && read (ga [] 7) 0x5800 0x58 == 0x59

private def mario7 (submapper : Nat) (value : UInt8) (ram : Nat := 8) : State :=
  outer 52 submapper { prg := 1024, chr := 1024, chrRam := ram } value (bank 6 0x15 ++ bank 2 0x85)
#guard prgBanks (mario7 0 0) == [0x15, 1, 0x1e, 0x1f] && sprites (mario7 0 0) == some (.chr, 0x85)
#guard prgBanks (mario7 0 2) == [0x35, 0x21, 0x3e, 0x3f] &&
  prgBanks (mario7 0 0x0a) == [0x25, 0x21, 0x2e, 0x2f]
#guard prgBanks (mario7 0 0x0d) == [0x55, 0x51, 0x5e, 0x5f] &&
  sprites (mario7 0 4) == some (.chr, 0x285)
#guard sprites (mario7 0 0x60) == some (.chr, 0x105) &&
  sprites (mario7 0 0x70) == some (.chr, 0x185)
-- Bit 7 locks the register until reset.
#guard prgBanks (writes (mario7 0 0x82) [(0x6000, 0)]) == [0x35, 0x21, 0x3e, 0x3f]
#guard prgBanks (writes (mario7 0 0x82).softReset [(0x6000, 0x0a)]) == [0x25, 0x21, 0x2e, 0x2f]
#guard sprites (mario7 13 3) == some (.chrRam, 4) && sprites (mario7 13 2) == some (.chr, 0x85) &&
  sprites (mario7 0 3) == some (.chr, 0x85)
#guard prgBanks (mario7 14 0x0e) == [0x65, 0x61, 0x6e, 0x6f] &&
  sprites (mario7 14 6) == some (.chr, 0x385)
#guard sprites (mario7 14 0x20) == some (.chrRam, 4) &&
  sprites (mario7 14 0x20 0) == some (.chr, 0x85)

/-! ## Pattern ROM and RAM side by side -/

private def pattern (mapper submapper chr ram : Nat) (value : UInt8) : Option (Memory × Nat) :=
  sprites (writes (plug mapper submapper { chr, chrRam := ram }) (bank 2 value))

#guard (List.range 5).map (fun i ↦ pattern 74 0 256 2 (7 + i).toUInt8) ==
  [some (.chr, 7), some (.chrRam, 0), some (.chrRam, 1), some (.chr, 10), some (.chr, 11)]
#guard (List.range 6).map (fun i ↦ pattern 192 0 256 4 (7 + i).toUInt8) ==
  [some (.chr, 7), some (.chrRam, 0), some (.chrRam, 1), some (.chrRam, 2), some (.chrRam, 3),
   some (.chr, 12)]
#guard [0, 1, 2, 8].map (pattern 194 0 256 2) ==
  [some (.chrRam, 0), some (.chrRam, 1), some (.chr, 2), some (.chr, 8)]
#guard [5, 0x45, 0x85, 0xc5].map (pattern 119 0 128 8) ==
  [some (.chr, 5), some (.chrRam, 5), some (.chr, 69), some (.chrRam, 5)]
#guard [5, 0x85].map (pattern 191 0 128 2) == [some (.chr, 5), some (.chrRam, 1)]

private def du (addr : Nat) (value : UInt8) : State :=
  writes (plug 191 1 { chr := 256, chrRam := 2 }) (bank 2 0x85 ++ bank 3 5 ++ [(addr, value)])
#guard prgBanks (du 0x90ab 3) == [0, 1, 0x18, 0x19] && prgBanks (du 0x90aa 1) == [0, 1, 0x1a, 0x1b]
#guard prgBanks (du 0x9faa 2) == [0, 1, 0x1c, 0x1d] && prgBanks (du 0x90aa 3) == [0, 1, 0x1e, 0x1f]
#guard sprites (du 0x90aa 2) == some (.chr, 0x85) && ppuAt (du 0x90aa 2) 0x1400 == some (.chr, 0x85)
#guard sprites (du 0x90aa 3) == some (.chrRam, 1) && ppuAt (du 0x90aa 3) 0x1400 == some (.chr, 5)

/-- Write to a pattern bank at $1000, then look at a bank at $1400. -/
private def chosen (written look : UInt8) : Option (Memory × Nat) :=
  let s := writes (plug 195 0 { chr := 256, chrRam := 8 }) (bank 2 written)
  ppuAt (writes (s.ppuWrite 0x1000 0) (bank 3 look)) 0x1400
#guard [0x27, 0x28, 0x2b, 0x2c].map (chosen 0x28) ==
  [some (.chr, 0x27), some (.chrRam, 0), some (.chrRam, 3), some (.chr, 0x2c)]
-- Each choice turns its first and last bank into RAM and leaves the next one.
#guard [(0x80, 0x28, 0x2b), (0x82, 0, 3), (0x88, 0x4c, 0x4f), (0x8a, 0x64, 0x67), (0xc0, 0x46,
  0x47),
    (0xc2, 0x7c, 0x7d), (0xc8, 0x0a, 0x0b)].all fun (written, first, last) ↦
  [first, last].all (fun b ↦ chosen written b == some (.chrRam, b.toNat % 8)) &&
    chosen written (last + 1) == some (.chr, last.toNat + 1)
#guard [0xca, 0x90, 0xd2].all fun written ↦
  [0, 0x0a, 0x28, 0x46, 0x4c, 0x64, 0x7c].all fun b ↦ chosen written b == some (.chr, b.toNat)
-- A write to a name table chooses nothing, even while bank $82 is mapped.
#guard
  let s := writes (plug 195 0 { chr := 256, chrRam := 8 }) (bank 2 0x82)
  sprites (writes (s.ppuWrite 0x2000 0) (bank 2 0)) == some (.chr, 0)

/-! ## Work RAM and program ROM -/

#guard [195, 198, 199].all fun m ↦
  cpuAt (plug m 0 { work := 12 }) 0x5000 == some (.work, 8) &&
  cpuAt (plug m 0 { work := 12 }) 0x6000 == some (.work, 0) &&
  cpuAt (plug m 0 { work := 8 }) 0x5000 == none
#guard (plug 199 0 { work := 32 } |> (cpuAt · 0x5c00)) == some (.work, 11)

private def program (mapper prg : Nat) (value : UInt8) : List Nat :=
  prgBanks (writes (plug mapper 0 { prg }) (bank 6 value))
#guard program 198 640 0x3f == [0x3f, 1, 0x4e, 0x4f] &&
  program 198 640 0x45 == [0x45, 1, 0x4e, 0x4f]
#guard program 199 1024 0x52 == [0x52, 1, 0x7e, 0x7f]
#guard
  let ram : Image := { chr := 0, chrRam := 8 }
  [199, 245].all fun m ↦ chrBanks (writes (plug m 0 ram) (bank 2 5 ++ bank 0 3)) == List.range 8

private def quest (setup : List (Nat × UInt8)) : List Nat :=
  prgBanks (writes (plug 245 0 { prg := 1024, chr := 0, chrRam := 8 }) (bank 6 5 ++ setup))
#guard quest (bank 0 0) == [5, 1, 0x3e, 0x3f] && quest (bank 0 2) == [0x45, 0x41, 0x7e, 0x7f]
#guard quest (bank 0 0xfd) == [5, 1, 0x3e, 0x3f]
#guard
  let s := writes (plug 245 0 { prg := 1024, chr := 256 })
    (bank 0 2 ++ bank 1 9 ++ bank 2 0x85 ++ bank 6 5)
  prgBanks s == [5, 1, 0x3e, 0x3f] && chrBanks s == [2, 3, 8, 9, 0x85, 5, 6, 7]
-- With bit 7 of $8000, registers 2 to 5 hold the line.
#guard quest (bank 2 2 ++ bank 0 0) == [5, 1, 0x3e, 0x3f] &&
  quest (bank 0 0 ++ bank 0x82 2) == [0x45, 0x41, 0x7e, 0x7f]

/-! ## Scrambled lines -/

private def scrambled (mapper submapper : Nat) (choice program pattern : UInt8) : Nat × Nat :=
  let s := writes (plug mapper submapper { chr := 256 })
    ([(0x5000, choice)] ++ bank 6 program ++ bank 2 pattern)
  ((prgBanks s)[0]!, ((chrBanks s)[4]!))
-- The page's example sends A14 to A16. Pattern line A12 goes to A15.
#guard scrambled 249 0 2 2 4 == (8, 32) && scrambled 249 0 0 2 4 == (2, 4)
#guard scrambled 4 5 2 2 4 == (2, 4) && scrambled 4 5 0 2 4 == (16, 8)
-- Each pattern moves every line to a line of its own.
#guard (List.range 8).all fun c ↦ [(249, 0), (4, 5)].all fun (m, sub) ↦
  let images := (List.range 8).map fun bit ↦
    scrambled m sub c.toUInt8 ((1 <<< bit) % 32).toUInt8 (1 <<< bit).toUInt8
  ((images.map (·.2)).foldl (· ||| ·) 0) == 255 && ((images.map (·.1)).foldl (· ||| ·) 0) == 31
#guard prgBanks (writes (plug 249 0 { prg := 128 }) [(0x5000, 1)]) == [0, 1, 14, 15]
#guard prgBanks (writes (plug 249) [(0x5fff, 2), (0x6000, 0), (0x8000, 6), (0x8001, 2)]) == [8, 1,
  30, 31]

private def super (submapper : Nat) (accesses : List (Nat × UInt8)) : State :=
  writes (plug 114 submapper { chr := 512 }) accesses
-- Indices 4 and 1 mean registers 6 and 3, or 6 and 2 on submapper 1.
#guard prgBanks (super 0 [(0xa000, 4), (0xc000, 5)]) == [5, 1, 30, 31]
#guard (chrBanks (super 0 [(0xa000, 1), (0xc000, 9)]))[5]! == 9
#guard prgBanks (super 1 [(0xa000, 4), (0x8001, 5)]) == [5, 1, 30, 31]
#guard (chrBanks (super 1 [(0xa000, 1), (0x8001, 9)]))[4]! == 9
#guard prgBanks (super 0 [(0xa000, 0x44), (0xc000, 5)]) == [30, 1, 5, 31]
-- All eight indices reach a register of their own, in the page's order.
#guard [(0, 0xc000, [0, 3, 1, 5, 6, 7, 2, 4]), (1, 0x8001, [0, 2, 5, 3, 6, 1, 7, 4])].all
  fun (sub, port, order) ↦
    let s := super sub ((List.range 8).flatMap fun i ↦ [(0xa000, i.toUInt8), (port,
  (40 + i).toUInt8)])
    order.zipIdx.all fun (register, i) ↦ s.regs[register]! == (40 + i).toUInt32
#guard namePages (super 0 [(0x8001, 1)]) == [0, 0, 1, 1] &&
  namePages (super 1 [(0xc000, 1)]) == [0, 0, 1, 1]
#guard prgBanks (super 0 [(0x6000, 0x85)]) == [10, 11, 10, 11]
#guard prgBanks (super 0 [(0x6000, 0xa5)]) == [8, 9, 10, 11]
#guard prgBanks (super 0 [(0x6000, 0x25)]) == [0, 1, 30, 31]
#guard (chrBanks (super 0 [(0x6001, 1)]))[4]! == 0x104

private def justice (accesses : List (Nat × UInt8)) : State :=
  writes (plug 115 0 { prg := 512, chr := 512, switches := 5 }) (bank 6 0x25 ++ accesses)
#guard prgBanks (justice []) == [5, 1, 30, 31] &&
  prgBanks (justice [(0x6000, 0x40)]) == [37, 33, 62, 63]
#guard prgBanks (justice [(0x6000, 0xa5)]) == [8, 9, 10, 11]
#guard prgBanks (justice [(0x6000, 0xc5)]) == [42, 43, 42, 43]
#guard (chrBanks (justice [(0x6001, 1)]))[4]! == 0x104 &&
  (chrBanks (justice [(0x6003, 1)]))[4]! == 4
#guard read (justice []) 0x6002 0x60 == 0x65
#guard [(182, 114), (248, 115)].all fun (again, first) ↦
  (Boards.find again 0).map (·.name) == (Boards.find first 0).map (·.name)

private def mrcmBank (submapper : Nat) (accesses : List (Nat × UInt8)) : List Nat :=
  prgBanks (writes (plug 196 submapper) accesses)
#guard mrcmBank 1 [(0x8000, 6), (0x8002, 5)] == [5, 1, 30, 31] &&
  mrcmBank 1 [(0x8000, 6), (0x8001, 5)] == [0, 1, 30, 31]
#guard mrcmBank 2 [(0x8000, 6), (0x8004, 5)] == [5, 1, 30, 31] &&
  mrcmBank 2 [(0x8000, 6), (0x8002, 5)] == [0, 1, 30, 31]
#guard [0x8002, 0x8004, 0x8008].all fun port ↦
  mrcmBank 0 [(0x8000, 6), (port, 5)] == [5, 1, 30, 31]
#guard mrcmBank 0 [(0x8000, 6), (0x8003, 5)] == [0, 1, 30, 31]
#guard mrcmBank 0 [(0x6000, 0x30)] == [12, 13, 14, 15] && mrcmBank 3 [] == [0, 1, 2, 3] &&
  mrcmBank 3 [(0x7000, 2)] == [8, 9, 10, 11] && mrcmBank 1 [(0x6000, 0x30)] == [0, 1, 30, 31]

/-! ## Name tables from a pattern line -/

private def tables (mapper : Nat) (accesses : List (Nat × UInt8)) : List Nat :=
  namePages (writes (plug mapper) accesses)
#guard tables 118 (bank 0 0x80 ++ bank 1 0x7f) == [1, 1, 0, 0]
#guard tables 118 (bank 0 0x80 ++ [(0xa000, 1)]) == [1, 1, 0, 0]
#guard tables 118 (bank 2 0x80 ++ bank 3 0 ++ bank 4 0x80 ++ bank 0x85 0) == [1, 0, 1, 0]
#guard tables 95 (bank 0 0x20 ++ bank 1 0x1f) == [1, 1, 0, 0] &&
  tables 95 (bank 1 0x20) == [0, 0, 1, 1]
-- The 108 has no second pattern layout.
#guard tables 95 (bank 0x82 0x20) == [0, 0, 0, 0]
#guard tables 154 [(0xc000, 0x40)] == [1, 1, 1, 1] && tables 154 [(0xffff, 0xbf)] == [0, 0, 0, 0]

/-! ## The chips before the MMC3

Registers 0 to 5 start with banks 0, 2, 4, 5, 6 and 7. -/

private def old (mapper submapper prg : Nat) (accesses : List (Nat × UInt8)) : State :=
  writes (plug mapper submapper { prg }) accesses
#guard prgBanks (old 206 0 128 (bank 0x46 0x15)) == [5, 1, 14, 15]
#guard prgBanks (old 76 0 256 (bank 6 0x55)) == [21, 1, 30, 31]
#guard prgBanks (old 206 0 32 (bank 6 2)) == [2, 1, 2, 3] &&
  prgBanks (old 206 1 32 (bank 6 2)) == [0, 1, 2, 3]
#guard chrBanks (old 206 0 128 (bank 0x80 9 ++ bank 2 0x47)) == [8, 9, 2, 3, 7, 5, 6, 7]
#guard namePages (writes (plug 206) [(0xa000, 0)]) == [0, 0, 1, 1] &&
  namePages (writes (plug 206 0 { vertical := true }) [(0xa000, 1)]) == [0, 1, 0, 1] &&
  namePages (plug 206 0 { fourScreen := true }) == [0, 1, 2, 3]
#guard [88, 154].all fun m ↦
  chrBanks (old m 0 128 (bank 0 0x49 ++ bank 2 7)) == [8, 9, 2, 3, 0x47, 0x45, 0x46, 0x47]
#guard chrBanks (writes (plug 88 0 { chr := 64 }) (bank 2 7)) == [0, 1, 2, 3, 7, 5, 6, 7]
#guard chrBanks (old 76 0 128 (bank 2 9 ++ bank 5 0x3f ++ bank 0 1)) == [18, 19, 10, 11, 12, 13,
  126, 127]

private def huang (accesses : List (Nat × UInt8)) : State :=
  writes (plug 112 0 { chr := 256 }) accesses
#guard prgBanks (huang [(0x8000, 0), (0xa000, 5)]) == [5, 1, 30, 31]
#guard prgBanks (huang [(0x8000, 1), (0xa000, 5)]) == [0, 5, 30, 31]
#guard chrBanks (huang [(0x8000, 2), (0xa000, 9), (0x8000, 7), (0xa000, 0x83)]) == [8, 9, 2, 3, 4,
  5, 6, 0x83]
#guard chrBanks (writes (plug 112 0 { chr := 512 }) [(0xc000, 0x5f)]) ==
  [0, 1, 2, 3, 0x104, 5, 0x106, 7]
#guard namePages (huang [(0xe000, 1)]) == [0, 0, 1, 1] &&
  namePages (huang [(0xe000, 1), (0xe001, 0), (0xa000, 0)]) == [0, 0, 1, 1]
#guard namePages (huang [(0xe000, 0)]) == [0, 1, 0, 1]
-- Without a write the register holds 0, whatever the header says about the tables.
#guard [true, false].all fun vertical ↦ namePages (plug 112 0 { vertical }) == [0, 1, 0, 1]

/-! ## Work RAM of old images -/

/-- Work RAM of an image with 32 KiB of program, 8 KiB of patterns and no RAM size. -/
private def oldWork (mapper : Nat) (flags : UInt8 := 0) : Option Nat :=
  let header : ByteArray := ⟨#[0x4e, 0x45, 0x53, 0x1a, 2, 1, (mapper % 16 * 16).toUInt8 ||| flags,
    (mapper / 16 * 16).toUInt8, 0, 0, 0, 0, 0, 0, 0, 0]⟩
  (Cartridge.parse (header ++ ⟨Array.replicate 40960 0⟩)).toOption.map (·.wram.size)
-- The translation of Crystalis on FS303 also needs the 4 KiB at $5000.
#guard oldWork 195 == some 12288
-- Magical Puzzle Popils has a battery. The other boards with a 108 have no RAM.
#guard oldWork 206 2 == some 8192 && oldWork 206 == some 0

end Lemurs.NES.Boards.MMC3Licensed.Tests
