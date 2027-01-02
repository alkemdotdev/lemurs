import Lemurs.NES.Boards.Probe

/-!
# Homebrew boards and copiers

Expected values come from the page that each board names as its source.
-/
namespace Lemurs.NES.Boards.HomebrewTests
open Probe

private def read (s : State) (addr : Nat) (openBus : UInt8 := 0xee) : UInt8 :=
  (s.cpuFetch addr openBus).1
/-- Read addresses in order and keep what the reads change. -/
private def reads (s : State) (addrs : List Nat) : List UInt8 × State :=
  addrs.foldl (init := ([], s)) fun (out, s) a ↦ let (v, s) := s.cpuFetch a 0xee; (out ++ [v], s)
private def ticks (s : State) (n : Nat) : State := n.fold (fun _ _ s ↦ s.tick) s
/-- The chip and its 1 KiB bank behind the name tables and the addresses from $3000. -/
private def tables (s : State) : List (Option (Memory × Nat)) :=
  (List.range 8).map fun i ↦ ppuAt s (0x2000 + 0x400 * i)

/-- Rises of A12 until the interrupt, within 300. -/
private def rises (s : State) : Option Nat := Id.run do
  let mut s := s
  for i in [:300] do
    if s.irq then return some i
    s := a12Rise s (400 * i)
  return none

/-! ## Action 53 -/

private def action (accesses : List (Nat × UInt8)) (prg : Nat := 2048) : State :=
  writes (plug 28 0 { prg, chr := 0, chrRam := 32, work := 0 }) accesses

/-- Read a row of the page's table. An `o` is a bit of the outer bank, whose last
bit drives A15. The `i`s are the low bits of the inner bank. -/
private def bankOf (row : String) (outer inner : Nat) : Nat := Id.run do
  let chars := row.toList.reverse
  let mut bank := 0
  let mut used := 0
  for (c, i) in chars.zipIdx do
    let bit := match c with
      | 'o' => outer >>> (i - 1) &&& 1
      | 'i' => inner >>> used &&& 1
      | c => if c == '1' then 1 else 0
    if c == 'i' then used := used + 1
    bank := bank ||| (bit <<< i)
  return bank

private def actionRows : List (Nat × String × String) := [
  (0x00, "oooooooo0", "oooooooo1"), (0x04, "oooooooo0", "oooooooo1"),
  (0x08, "oooooooo0", "ooooooooi"), (0x0c, "ooooooooi", "oooooooo1"),
  (0x10, "oooooooi0", "oooooooi1"), (0x18, "oooooooo0", "oooooooii"),
  (0x1c, "oooooooii", "oooooooo1"), (0x20, "ooooooii0", "ooooooii1"),
  (0x28, "oooooooo0", "ooooooiii"), (0x2c, "ooooooiii", "oooooooo1"),
  (0x30, "oooooiii0", "oooooiii1"), (0x38, "oooooooo0", "oooooiiii"),
  (0x3c, "oooooiiii", "oooooooo1")]

#guard actionRows.all fun (mode, low, high) ↦
  [(0x2a, 0x05), (0x15, 0x0a), (0x3f, 0x00), (0x00, 0x0f)].all fun (outer, inner) ↦
    let s := action [(0x5000, 0x80), (0x8000, mode.toUInt8), (0x5000, 0x81), (0xffff, outer),
      (0x5000, 1), (0xc000, inner)]
    prgBanks s 16 == [bankOf low outer.toNat inner.toNat, bankOf low outer.toNat inner.toNat,
      bankOf high outer.toNat inner.toNat, bankOf high outer.toNat inner.toNat]

-- The last 16 KiB start at $C000. A value needs its register, and $4FFF selects none.
#guard (prgBanks (action []) 16)[2]? == some 127
#guard prgBanks (action [(0x5fff, 0x81), (0x8000, 1)]) 16 == [2, 2, 3, 3]
#guard prgBanks (action [(0x5fff, 0x81), (0x8000, 1), (0x4fff, 0), (0x8000, 2)]) 16 == [4, 4, 5, 5]
-- Pattern banks, and bit 4 selects the screen only with one screen.
#guard chrBanks (action [(0x5000, 0), (0x8000, 2)]) == [16, 17, 18, 19, 20, 21, 22, 23]
private def mirrored (mode select value : UInt8) : List Nat :=
  namePages (action [(0x5000, 0x80), (0x8000, mode), (0x5000, select), (0x8000, value)])
#guard mirrored 0 0 0x10 == [1, 1, 1, 1] && mirrored 1 1 0 == [0, 0, 0, 0]
#guard mirrored 2 0 0x10 == [0, 1, 0, 1] && mirrored 3 1 0x10 == [0, 0, 1, 1]
-- Reset changes nothing.
#guard prgBanks (action [(0x5000, 0x81), (0x8000, 3)]).softReset 16 == [6, 6, 7, 7]

/-! ## RET-CUFROM -/

private def cufromAfter (v : UInt8) : State :=
  writes (plug 29 0 { prg := 128, chr := 0, chrRam := 32 }) [(0xffff, v)]
#guard prgBanks (cufromAfter 0x16) 16 == [5, 5, 7, 7]
#guard (chrBanks (cufromAfter 0x16)).head? == some 16
#guard namePages (cufromAfter 0) == [0, 1, 0, 1] && cpuAt (cufromAfter 0) 0x6000 == some (.work, 0)
-- The board always carries 8 KiB of work RAM, so an old image gets it too.
#guard (Cartridge.parse (⟨#[0x4e, 0x45, 0x53, 0x1a, 1, 0, 0xd0, 0x10] ++ Array.replicate 16392 0⟩)).toOption.map
  (·.wram.size) == some 8192

/-! ## UNROM 512 -/

/-- Mark the image so that a bus conflict shows. Every byte reads `v`. -/
private def unrom (submapper : Nat) (battery : Bool := false) (vertical : Bool := false)
    (fourScreen : Bool := false) (prg : Nat := 512) : State :=
  plug 30 submapper { prg, chr := 0, chrRam := 32, work := 0, battery, vertical, fourScreen }

#guard prgBanks (writes (unrom 1) [(0xc000, 0x5d)]) 16 == [29, 29, 31, 31]
#guard (chrBanks (writes (unrom 1) [(0xc000, 0x5d)])).head? == some 16
-- A ROM of 2 MiB has 128 banks.
#guard prgBanks (writes (unrom 1 (prg := 2048)) [(0xc000, 0xdd)]) 16 == [93, 93, 127, 127]
-- Only submappers 0 without a battery and 2 decode $8000 to $BFFF. The ROM holds
-- the same bytes here, $F1 at $C400 and $13 at $8C00 in bank 17.
#guard [(0, false), (0, true), (1, false), (1, true), (2, false), (3, false), (4, true)].map
  (fun (sub, battery) ↦ (prgBanks (writes (unrom sub battery) [(0xc400, 0x11), (0x8c00, 0x13)]) 16).head?)
  == [19, 17, 17, 17, 19, 17, 17].map some
-- The byte at $C000 is 496 modulo 256, or $F0, so a conflict clears the low bits.
#guard [(0, false), (0, true), (1, false), (2, false), (3, false), (4, false)].map
  (fun (sub, battery) ↦ (prgBanks (writes (unrom sub battery) [(0xc000, 0x17)]) 16).head?)
  == [16, 23, 23, 16, 23, 23].map some
-- The switched bank also drives the bus. Bank 16 starts with the byte $00.
#guard (prgBanks (writes (unrom 2) [(0xc000, 0x17), (0x8000, 0x1f)]) 16).head? == some 0
#guard (prgBanks (writes (unrom 0) [(0xc000, 0x17), (0x8000, 0x1f)]) 16).head? == some 0

/-- The name tables behind $2000 and $2400, and behind $2800 and $2C00. -/
private def pads (submapper : Nat) (fourScreen vertical : Bool) (latch : UInt8) : List Nat :=
  namePages (writes (unrom submapper false vertical fourScreen) [(0xc3ff, latch)])
#guard [0, 1, 4].all fun sub ↦
  pads sub false false 0xf0 == [0, 0, 1, 1] && pads sub false true 0 == [0, 1, 0, 1] &&
  pads sub true false 0 == [0, 0, 0, 0] && pads sub true false 0xf0 == [1, 1, 1, 1]
#guard pads 3 true true 0 == [0, 0, 1, 1] && pads 3 false false 0x80 == [0, 1, 0, 1]
-- The last 8 KiB of the cartridge's RAM hold four screens and 4 KiB more.
#guard tables (unrom 1 false true true) == (List.range 8).map fun i ↦ some (.chrRam, 24 + i)
#guard tables (unrom 1 false true) == [0, 1, 0, 1, 0, 1, 0, 1].map fun i ↦ some (Memory.names, i)
#guard
  let s := (unrom 1 false true true).ppuWrite 0x3eff 0x5a
  s.ppuRead 0x3eff == 0x5a && s.ppuRead 0x2eff == 24 + 3 && s.chrRam[0x7eff]! == 0x5a
#guard
  let s := (unrom 1 false true).ppuWrite 0x3eff 0x5a
  s.ppuRead 0x3eff == 0x5a && s.ppuRead 0x2eff == 0x5a

/-- The writes of the page, which reach $5555 and $2AAA through banks 1 and 0. -/
private def unlock (command : UInt8) : List (Nat × UInt8) :=
  [(0xc000, 1), (0x9555, 0xaa), (0xc000, 0), (0xaaaa, 0x55), (0xc000, 1), (0x9555, command)]
private def eraseSector : List (Nat × UInt8) :=
  unlock 0x80 ++ [(0xc000, 1), (0x9555, 0xaa), (0xc000, 0), (0xaaaa, 0x55)]
private def small (submapper : Nat := 1) (battery : Bool := true) : State :=
  unrom submapper battery (prg := 64)

/-- The first and last byte of bank 2's second sector and their neighbors. -/
private def sectorEdges (s : State) : List UInt8 :=
  [0x8fff, 0x9000, 0x9fff, 0xa000].map (read (writes s [(0xc000, 2)]))
private def erase : List (Nat × UInt8) := eraseSector ++ [(0xc000, 2), (0x9abc, 0x30)]
#guard sectorEdges (small) == [35, 36, 39, 40]
#guard sectorEdges (writes small erase) == [35, 0xff, 0xff, 40]
-- No battery means no flash chip, and submappers 2 and 3 never have one.
#guard sectorEdges (writes (small 1 false) erase) == [35, 36, 39, 40]
#guard sectorEdges (writes (small 3) erase) == [35, 36, 39, 40]
#guard sectorEdges (writes (small 0) erase) == [35, 0xff, 0xff, 40]
-- One wrong byte stops the command.
#guard sectorEdges (writes small (erase.set 7 (0x9555, 0xab))) == [35, 36, 39, 40]
-- A program command stores one byte. It clears bits and never sets them.
#guard
  let s := writes small (erase ++ unlock 0xa0 ++ [(0xc000, 2), (0x9123, 0x5a), (0x9124, 0)])
  let again := writes s (unlock 0xa0 ++ [(0xc000, 2), (0x9123, 0xf0)])
  [0x9122, 0x9123, 0x9124].map (read s) == [0xff, 0x5a, 0xff] && read again 0x9123 == 0x50
-- Erase the whole chip, then ask it for its numbers and go back.
#guard
  let s := writes small (eraseSector ++ [(0xc000, 1), (0x9555, 0x10)])
  [0x8000, 0xbfff, 0xc000, 0xffff].all (read s · == 0xff)
#guard
  let s := writes small (unlock 0x90)
  let back := writes s [(0x8000, 0xf0)]
  [0x8000, 0x8001, 0xfffe].map (read s) == [0xbf, 0xb7, 0xbf] && read back 0x8000 == 16

/-! ## NSF subset -/

private def nsf (accesses : List (Nat × UInt8)) : State := writes (plug 31 0 { prg := 1024 }) accesses
#guard cpuAt (nsf []) 0xf000 == some (.prg, 1020)
#guard
  let s := nsf ((List.range 8).map fun i ↦ (0x5ff8 + i, (0x90 + i).toUInt8))
  (List.range 8).all fun i ↦ cpuAt s (0x8800 + 0x1000 * i) == some (.prg, 4 * (0x90 + i) + 2)
#guard cpuAt (nsf [(0x5003, 7), (0x6003, 9), (0x4ffb, 9)]) 0xb000 == some (.prg, 28)

/-! ## GTROM -/

private def goat (accesses : List (Nat × UInt8)) (chrRam : Nat := 32) : State :=
  writes (plug 111 0 { prg := 512, chr := 0, chrRam, work := 0 }) accesses
#guard prgBanks (goat [(0x5000, 0x0b)]) 32 == [11, 11, 11, 11]
#guard [0x5fff, 0x7000, 0x7fff, 0x4fff, 0x6000, 0x8000].map
  (fun a ↦ (prgBanks (goat [(a, 0x0b)]) 32).head?) == [11, 11, 11, 0, 0, 0].map some
#guard (chrBanks (goat [(0x5000, 0x10)])) == [8, 9, 10, 11, 12, 13, 14, 15]
#guard tables (goat [(0x5000, 0xc0)]) == (List.range 8).map fun i ↦ some (.chrRam, 16 + i)
#guard tables (goat [(0x5000, 0x20)]) == (List.range 8).map fun i ↦ some (.chrRam, 24 + i)
-- A read stores the open bus. Only the register's addresses do that.
#guard
  let s := goat [(0x5000, 3)]
  prgBanks (s.cpuFetch 0x7123 0x25).2 32 == [5, 5, 5, 5] &&
  prgBanks (s.cpuFetch 0x6123 0x25).2 32 == [3, 3, 3, 3]
-- Commands use $D555 and $AAAA in every bank.
#guard
  let s := goat [(0x5000, 2), (0xd555, 0xaa), (0xaaaa, 0x55), (0xd555, 0x80), (0xd555, 0xaa),
    (0xaaaa, 0x55), (0xc000, 0x30), (0xd555, 0xaa), (0xaaaa, 0x55), (0xd555, 0xa0), (0xc001, 7)]
  [0xbfff, 0xc000, 0xc001, 0xcfff, 0xd000].map (read s) == [79, 0xff, 7, 0xff, 84]
#guard
  let s := goat [(0xd555, 0xaa), (0xaaaa, 0x55), (0xd555, 0x90)]
  (reads s [0x8000, 0x8001]).1 == [0xbf, 0xb7]

/-! The translation with a pattern ROM writes whole values to an MMC1. -/
private def direct (accesses : List (Nat × UInt8)) : State :=
  writes (plug 111 0 { prg := 128, chr := 256 }) accesses
#guard prgBanks (direct [(0xffff, 3)]) 16 == [3, 3, 7, 7]
#guard prgBanks (direct [(0x9fff, 0x1a), (0xffff, 3)]) 16 == [0, 0, 3, 3]
#guard prgBanks (direct [(0x9fff, 0x10), (0xffff, 3)]) 16 == [2, 2, 3, 3]
#guard chrBanks (direct [(0x9fff, 0x1e), (0xbfff, 0x3f), (0xdfff, 2)]) ==
  [252, 253, 254, 255, 8, 9, 10, 11]
#guard chrBanks (direct [(0x9fff, 0x0e), (0xbfff, 5), (0xdfff, 2)]) == [16, 17, 18, 19, 20, 21, 22, 23]
#guard [0x1c, 0x1d, 0x1e, 0x1f].map (fun v ↦ namePages (direct [(0x9fff, v)])) ==
  [[0, 0, 0, 0], [1, 1, 1, 1], [0, 1, 0, 1], [0, 0, 1, 1]]
#guard prgBanks (direct [(0x5000, 3)]) 16 == [0, 0, 7, 7]

/-! ## Magic Floor -/

private def floor (fourScreen vertical : Bool) : State :=
  plug 218 0 { prg := 32, chr := 0, fourScreen, vertical }
/-- The page of console RAM behind each 1 KiB of patterns, then of names. -/
private def pages (s : State) : List Nat :=
  (List.range 16).map fun i ↦ match ppuAt s (0x400 * i) with | some (.names, n) => n | _ => 999
#guard pages (floor false true) == (List.range 16).map (· % 2)
#guard pages (floor false false) == (List.range 16).map (· / 2 % 2)
#guard pages (floor true false) == (List.range 16).map (· / 4 % 2)
#guard pages (floor true true) == (List.range 16).map (· / 8)
#guard ((floor false true).ppuWrite 0x1400 7).ppuRead 0x2c00 == 7

/-! ## COOLGIRL

`act` stands for what the menu writes: a mapper code, its flags, and the layouts
of the program and the patterns. -/

private def cool (accesses : List (Nat × UInt8)) : State :=
  writes (plug 342 0 { prg := 2048, chr := 0, chrRam := 512, work := 32 }) accesses
private def act (code flags program patterns : Nat) (accesses : List (Nat × UInt8)) : State :=
  cool ([(0x5003, (program <<< 5).toUInt8), (0x5004, (patterns <<< 5).toUInt8),
    (0x5006, ((flags <<< 5) ||| (code &&& 31)).toUInt8),
    (0x5007, (0x83 ||| ((code >>> 5) <<< 6)).toUInt8)] ++ accesses)

-- The chip starts with the last 16 KiB at $C000 and closed RAM.
#guard prgBanks (cool []) == [0, 1, 254, 255] && cpuAt (cool []) 0x6000 == none
#guard cpuAt (cool [(0x5005, 2), (0x5007, 1)]) 0x6000 == some (.work, 16)
#guard [0, 2].map (fun v ↦ (((cool [(0x5007, v)]).ppuWrite 9 0x77).ppuRead 9)) == [0, 0x77]
-- The base moves the game by 64 KiB and the mask keeps 64 KiB of it.
#guard prgBanks (cool [(0x5001, 4), (0x5002, 0x7c)]) == [8, 9, 14, 15]
#guard chrBanks (cool [(0x5003, 0x1f), (0x5005, 0x80)]) == [504, 505, 506, 507, 508, 509, 510, 511]
#guard (chrBanks (cool [(0x5003, 0x1f), (0x5005, 0x80), (0x5002, 0x80), (0x5004, 0x1c)])).head? == some 24
-- Bit 7 closes the registers. Reset opens them.
#guard
  let s := cool [(0x5001, 1), (0x5007, 0x80), (0x5001, 2)]
  prgBanks s == [2, 3, 254, 255] && prgBanks (writes s.softReset [(0x5009, 2)]) == [4, 5, 254, 255]
#guard [0x00, 0x08, 0x10, 0x18].map (fun v ↦ namePages (cool [(0x5007, v)])) ==
  [[0, 1, 0, 1], [0, 0, 1, 1], [0, 0, 0, 0], [1, 1, 1, 1]]

-- UxROM, UNROM 512 with one screen, TAM-S1, AxROM and BNROM.
#guard prgBanks (act 1 0 0 0 [(0x8000, 5)]) == [10, 11, 254, 255]
#guard
  let s := act 1 2 0 0 [(0xc000, 0xc5)]
  (chrBanks s).head? == some 16 && namePages s == [1, 1, 1, 1]
#guard prgBanks (act 4 0 1 0 [(0x8000, 5)]) == [254, 255, 10, 11]
#guard [0, 1].map (fun flags ↦ namePages (act 8 flags 7 0 [(0x8000, 0x13)])) == [[1, 1, 1, 1], [0, 1, 0, 1]]
#guard prgBanks (act 8 0 7 0 [(0x8000, 0x13)]) == [12, 13, 14, 15]
-- Registers below the program: J87 and the Sunsoft-1.
#guard (chrBanks (act 12 0 0 0 [(0x6000, 1)])).head? == some 16
#guard chrBanks (act 31 0 0 4 [(0x6000, 0x12)]) == [8, 9, 10, 11, 20, 21, 22, 23]

/-- Five writes that send a value to an MMC1. -/
private def serial (addr : Nat) (v : UInt8) : List (Nat × UInt8) :=
  (List.range 5).map fun i ↦ (addr, v >>> i.toUInt8)
#guard
  let s := act 16 0 0 0 (serial 0x8000 0x1e ++ serial 0xe000 5 ++ serial 0xa000 3 ++ serial 0xc000 6)
  prgBanks s == [10, 11, 254, 255] && chrBanks s == [12, 13, 14, 15, 24, 25, 26, 27]
#guard prgBanks (act 16 0 0 0 (serial 0x8000 0x1a ++ serial 0xe000 5)) == [0, 1, 10, 11]
#guard prgBanks (act 16 0 0 0 (serial 0x8000 0x12 ++ serial 0xe000 5)) == [8, 9, 10, 11]
#guard prgBanks (act 16 0 0 0 ((serial 0xe000 5).take 4)) == [0, 1, 254, 255]
-- On the cycle after a write the port takes no bit but still obeys bit 7. Shinsenden
-- resets that way after a first write without bit 7.
#guard
  let second := fun (v : UInt8) ↦ (((act 16 0 0 0 []).cpuWrite 0x8000 0 1000).cpuWrite 0x8000 v 1001).regs[31]!
  [0, 1, 0x80].map second == [8, 8, 0x10]

-- The MMC3 has the same banks as the board of mapper 4, and 32 KiB ones as mapper 189.
#guard
  let set := [(0x8000, 0xc6), (0x8001, 9), (0x8000, 0xc0), (0x8001, 0x21), (0x8000, 0xc5), (0x8001, 7)]
  let s := act 20 0 4 2 set
  prgBanks s == [254, 253, 9, 255] && chrBanks s == [4, 5, 6, 7, 32, 33, 2, 3] &&
  prgBanks (act 20 2 7 2 ((0x4120, 0x20) :: set)) == [8, 9, 10, 11]
#guard [0, 4].map (fun flags ↦ rises (act 20 flags 4 2 [(0xc000, 4), (0xc001, 0), (0xe001, 0)])) ==
  [some 5, none]
#guard namePages (act 20 1 4 2 [(0x8000, 0), (0x8001, 0x80)]) == [1, 1, 0, 0]
-- The latch of the MMC2 takes one row of tile $FD, and the MMC4 takes all.
#guard [(0, 0x0fe8), (0, 0x0fe9), (1, 0x0fe9)].map (fun (flags, a) ↦ (chrBanks
  ((act 17 flags 4 5 [(0xb000, 2), (0xc000, 3)]).ppuFetch a).2).head?) == [12, 8, 12].map some

-- The VRC4 halves a bank number. Mapper 21 and mapper 23 swap nothing but lines.
#guard (chrBanks (act 24 4 4 7 [(0xc002, 0xa), (0xc003, 5)]))[3]? == some 0x5a
#guard (chrBanks (act 24 0 4 7 [(0xc004, 0xa), (0xc006, 5)]))[3]? == some 0x5a
#guard (chrBanks (act 24 0 4 7 [(0xc002, 0xa), (0xc003, 5)]))[3]? == some 3
-- The VRC2a swaps its lines and halves the number.
#guard (chrBanks (act 24 3 4 7 [(0xc001, 0xa), (0xc003, 5)]))[3]? == some 0x2d
-- In cycle mode $F6 takes ten cycles. A scanline takes 114, 114 and then 113.
#guard [(6, some 10), (2, some 1137)].all fun (mode, cycles) ↦
  cyclesToIrq (act 24 4 4 7 [(0xf000, 6), (0xf001, 15), (0xf002, mode)]) == cycles

-- The FME-7 wraps one cycle after zero and can show program memory at $6000.
#guard [(0x81, some 10), (0x80, none)].all fun (control, cycles) ↦
  cyclesToIrq (act 25 0 4 7 [(0x8000, 14), (0xa000, 9), (0x8000, 15), (0xa000, 0),
    (0x8000, 13), (0xa000, control)]) 300 == cycles
#guard [0x05, 0xc5].map (fun v ↦ cpuAt (act 25 0 4 7 [(0x8000, 8), (0xa000, v)]) 0x6000) ==
  [some (.prg, 40), some (.work, 0)]
-- Mappers 18, 65, 67 and 73 count in their own ways.
#guard cyclesToIrq (act 7 0 4 7 [(0xe000, 9), (0xf000, 0), (0xf001, 9)]) == some 10
#guard cyclesToIrq (act 14 0 4 7 [(0x9006, 9), (0x9004, 0), (0x9003, 0x80)]) == some 9
#guard cyclesToIrq (act 36 0 0 6 [(0xc800, 0), (0xc800, 9), (0xd800, 0x10)]) == some 10
#guard [(2, 10), (6, 10)].all fun (mode, cycles) ↦ cyclesToIrq (act 19 0 0 0
  ([(0x8000, 6), (0x9000, 15), (0xa000, 15), (0xb000, 15), (0xc000, mode)])) == some cycles

-- Mapper 163 starts in bank 3, and line 128 switches its patterns.
#guard
  let s := act 6 0 6 0 [(0x5300, 0), (0x5000, 0x80)]
  let t := writes s [(0x5300, 4), (0x5000, 0x86), (0x5200, 1)]
  prgBanks s == [12, 13, 14, 15] && prgBanks t == [88, 89, 90, 91] && (chrBanks t).head? == some 0 &&
  (chrBanks ((t.observe 0x1000 0).observe 0x2200 1)).head? == some 4 &&
  (chrBanks ((t.observe 0x1000 0).observe 0x21c0 1)).head? == some 0

/-! ## Haratyler -/

private def hara (accesses : List (Nat × UInt8)) : State :=
  writes (plug 451 0 { prg := 512, chr := 0, chrRam := 16, work := 0 }) accesses
#guard [0xe000, 0xe001, 0xe002, 0xffff].map (fun a ↦ prgBanks (hara [(a, 0)])) ==
  [[0, 0x10, 0x20, 0x30], [0, 0x11, 0x21, 0x30], [0, 0x18, 0x28, 0x30], [0, 0x19, 0x29, 0x30]]
#guard [0xe000, 0xe001, 0xe002].map (fun a ↦ (chrBanks (hara [(a, 0xff)])).head?) == [0, 8, 0].map some
#guard [0xa000, 0xbfff].map (fun a ↦ namePages (hara [(a, 0)])) == [[0, 1, 0, 1], [0, 0, 1, 1]]
-- $C005 means a latch of 4, which the counter reaches after 5 rises. $C0FF stops it.
#guard [0xc005, 0xc0ff].map (fun a ↦ rises (hara [(a, 0)])) == [some 5, none]
-- The game checks the numbers of its AMIC chip. An SST chip has other ones.
#guard
  let s := hara [(0x8555, 0xaa), (0x82aa, 0x55), (0x8555, 0x90)]
  (reads s [0x8000, 0x8001]).1 == [0x37, 0x86]
-- A sector has 64 KiB. Banks $10 and $11 belong to one, $18 to the next.
#guard
  let s := hara [(0x8555, 0xaa), (0x82aa, 0x55), (0x8555, 0x80), (0x8555, 0xaa), (0x82aa, 0x55),
    (0xa000, 0x30)]
  [0x10, 0x11, 0x17, 0x18, 0x0f].map (fun bank ↦ s.prg[0x2000 * bank]!) ==
    [0xff, 0xff, 0xff, (0xc0 : UInt8), 0x78]
#guard cpuAt (hara []) 0x6000 == none

/-! ## Copiers

Mapper 6 takes the kind of latch from the submapper, as 561 and 562 do. -/

private def copier (mapper submapper : Nat) (accesses : List (Nat × UInt8)) (prg : Nat := 512)
    (chr : Nat := 0) (chrRam : Nat := 256) : State :=
  -- A read of $57E0 ends the card's own start.
  let s := plug mapper submapper { prg, chr, chrRam, work := 32, vertical := true }
  writes (s.cpuFetch 0x57e0 0).2 accesses

/-- Program banks of 8 KiB and the first pattern bank of 8 KiB after one write. -/
private def latch (mapper kind : Nat) (v : UInt8) : List Nat × Option Nat :=
  let s := copier mapper kind [(0x8000, v)]
  (prgBanks s, (chrBanks s).head?.map (· / 8))

-- Every number of the page's tables for kinds 0 to 5 holds on all three models.
#guard [6, 561, 562].all fun mapper ↦
  latch mapper 0 0xfb == ([6, 7, 14, 15], some 0) &&
  latch mapper 1 0xe7 == ([18, 19, 14, 15], some 3) &&
  latch mapper 2 0xfb == ([22, 23, 30, 31], some 0) &&
  latch mapper 3 0xe5 == ([30, 31, 10, 11], some 2) &&
  latch mapper 4 0xee == ([8, 9, 10, 11], some 2) &&
  latch mapper 5 0xfe == ([12, 13, 14, 15], some 2)
#guard latch 6 6 0xff == ([12, 13, 14, 15], some 1) && latch 6 7 0xff == ([12, 13, 14, 15], some 0)
#guard [561, 562].all fun mapper ↦
  latch mapper 6 0xa5 == ([5, 10, 14, 15], some 0) && latch mapper 7 0xa5 == ([4, 11, 14, 15], some 0)
-- Kinds 6 and 7 keep the pattern bank of the last other kind, and $43FF sets it too.
#guard (chrBanks (copier 561 5 [(0x8000, 3), (0x42ff, 0xc0), (0x8000, 0xa5)])).head? == some 24
#guard (chrBanks (copier 6 5 [(0x8000, 3), (0x43ff, 2)])).head? == some 16
#guard latch 8 0 0x12 == latch 6 4 0x12 && (latch 8 0 0x12).1 == [4, 5, 6, 7]

-- The mode register names the tables with address line 0 and bit 4.
#guard [(0x42fe, 0x00), (0x42fe, 0x10), (0x42ff, 0x00), (0x42ff, 0x10)].map
  (fun a ↦ namePages (copier 6 1 [a])) == [[0, 0, 0, 0], [1, 1, 1, 1], [0, 1, 0, 1], [0, 0, 1, 1]]
#guard namePages (plug 6 1) == [0, 0, 1, 1] && namePages (copier 6 1 []) == [0, 1, 0, 1]

-- $42FC and $42FD open the program for writes and close the latch.
#guard
  let s := copier 6 1 [(0x8000, 4), (0x42fd, 0x20), (0x8001, 0x5a), (0xffff, 0x17)]
  prgBanks s == [2, 3, 14, 15] && read s 0x8001 == 0x5a && read s 0xffff == 0x17 &&
  read (copier 6 1 [(0x8000, 4), (0x8001, 0x5a)]) 0xa001 == 104
-- Kinds 4 to 7 lock the patterns, which the image may have filled.
#guard [1, 4].map (fun kind ↦ ((copier 6 kind [] (chr := 32)).ppuWrite 5 0x77).ppuRead 5) == [0x77, 0]

-- The 2M mode shows four banks that the latch's writes already set.
#guard
  let set := [(0x8000, 0x14), (0xa000, 0x18), (0xc000, 0x1c), (0xe000, 0xfd)]
  [6, 561].all (fun mapper ↦ prgBanks (copier mapper 0 (set ++ [(0x43fe, 1)])) == [5, 6, 7, 63]) &&
  prgBanks (copier 562 0 (set ++ [(0x43fe, 1)])) == [5, 6, 7, 15] &&
  prgBanks (copier 562 0 (set ++ [(0x43fe, 0x41)])) == [21, 22, 23, 31] &&
  prgBanks (copier 562 0 (set ++ [(0x4411, 0x80)])) == [5, 6, 7, 63] &&
  (chrBanks (copier 6 0 (set ++ [(0x43fe, 2)]))).head? == some 16
-- The 4M mode has its own ports. Without it they take the format of the 2M mode.
#guard
  let set := [(0x4504, 0x14), (0x4505, 0x18), (0x4506, 0x1c), (0x4507, 0x3f)]
  prgBanks (copier 6 0 ((0x43fc, 0) :: set)) == [20, 24, 28, 63] &&
  prgBanks (copier 6 0 (set ++ [(0x43fe, 0)])) == [5, 6, 7, 15]

/-! ### Super Magic Card -/

#guard prgBanks (copier 17 0 [] (prg := 256)) == [28, 29, 30, 31]
#guard prgBanks (copier 12 1 [] (prg := 128) (chr := 128)) == [12, 13, 14, 15]
/-- Eight pattern banks of 1 KiB with the numbers 40 to 47, then four more. -/
private def finePatterns : List (Nat × UInt8) :=
  (List.range 12).map fun i ↦ (0x4510 + i, (40 + i).toUInt8)
#guard chrBanks (copier 17 0 []) == [0, 1, 2, 3, 4, 5, 6, 7]
#guard chrBanks (copier 17 0 finePatterns) == [40, 41, 42, 43, 44, 45, 46, 47]
#guard chrBanks (copier 12 1 finePatterns (prg := 128) (chr := 128) (chrRam := 32)) ==
  [0, 1, 2, 3, 4, 5, 6, 7]
#guard tables (copier 17 0 (finePatterns ++ [(0x4500, 0x45)])) ==
  [48, 49, 50, 51].map (fun i ↦ some (Memory.chrRam, i)) ++ List.replicate 4 none
-- The Magic Card 4M finds its pattern ROM behind 256 KiB of program.
#guard cpuAt (copier 12 1 [(0x4505, 0x21)] (prg := 128) (chr := 128)) 0xa400 == some (.chr, 9)
#guard cpuAt (copier 17 0 [(0x4505, 0x21)] (prg := 128) (chr := 128)) 0xa400 == some (.prg, 9)
-- Work RAM has four banks, and $5000 has RAM of its own.
#guard cpuAt (copier 6 1 [(0x4500, 0x72)]) 0x6000 == some (.work, 24)
#guard
  let s := copier 6 1 [(0x5123, 9), (0x4511, 0x37)]
  read s 0x5123 == 9 && read s 0x5511 == 0x37
-- The MMC4 mode follows the tiles $FD and $FE. Each half has two pairs of banks.
#guard
  let s := copier 17 0 ([0x10, 0x10, 0x20, 0x20, 0x30, 0x30, 0x40, 0x40].zipIdx.map
    (fun (v, i) ↦ (0x4510 + i, v)) ++ [(0x4500, 0x43)])
  let see := fun (s : State) a ↦ (s.ppuFetch a).2
  chrBanks s == [16, 17, 18, 19, 48, 49, 50, 51] &&
  chrBanks (see s 0x0fef) == [32, 33, 34, 35, 48, 49, 50, 51] &&
  chrBanks (see (see (see s 0x0fe8) 0x1fe8) 0x0fdf) == [16, 17, 18, 19, 64, 65, 66, 67] &&
  chrBanks (see s 0x0ff0) == chrBanks s
#guard
  let s := copier 6 3 [(0x8000, 0x35), (0x42fe, 0x50), (0x43fd, 0)]
  (reads s [0x4500, 0x4501]).1 == [0x56, 0xd5]

-- Ten cycles after $FFF6 the counter wraps.
private def counting : List (Nat × UInt8) := [(0x4502, 0xf6), (0x4503, 0xff)]
#guard cyclesToIrq (copier 17 0 counting) == some 10
#guard cyclesToIrq (copier 17 0 (counting ++ [(0x4501, 0)])) 70000 == none
#guard [0x4501, 0x4502, 0x4503].map (fun a ↦
  ((ticks (copier 17 0 counting) 10).cpuWrite a 0).irq) == [false, false, false]
-- With bit 3 of $4500 it counts rises of PPU address line 12 instead.
#guard
  let s := copier 17 0 (counting ++ [(0x4500, 0x4f)])
  let rise := fun (s : State) dot ↦ (s.observe 0x0fff dot).observe 0x1000 (dot + 1)
  let after := fun n ↦ (List.range n).foldl (fun s i ↦ rise s (2 * i)) s
  cyclesToIrq s 100 == none && !(after 9).irq && (after 10).irq
-- The disk interface has a period of 149⅓ cycles, so the third one is shorter.
#guard [6, 561].all fun mapper ↦
  let s := copier mapper 0 [(0x4025, 0x80)]
  let next := fun (s : State) n ↦ (ticks s n).cpuWrite 0x4024 0
  cyclesToIrq s == some 150 && cyclesToIrq (next s 150) == some 149 &&
  cyclesToIrq (next (next s 150) 149) == some 149 && cyclesToIrq (copier mapper 0 []) 400 == none

/-! ### Code that runs before the game -/

private def image (mapper submapper : Nat) (nes2 trainer : Bool) : ByteArray :=
  let header : ByteArray := ⟨#[0x4e, 0x45, 0x53, 0x1a, 8, 0, ((mapper <<< 4) ||| if trainer then 4 else 0).toUInt8,
    (mapper &&& 0xf0 ||| if nes2 then 8 else 0).toUInt8, (submapper <<< 4).toUInt8, 0,
    if nes2 then 9 else 0, if nes2 then 9 else 0, 0, 0, 0, 0]⟩
  let code : ByteArray := ⟨(Array.range 512).map fun i ↦ (i / 2).toUInt8⟩
  let prg := ByteArray.mk (Array.replicate 0x1fffc 0x11) ++ ⟨#[0x34, 0xc2, 0, 0]⟩
  header ++ (if trainer then code else .empty) ++ prg
private def boot (mapper submapper : Nat) (nes2 : Bool := true) (trainer : Bool := true) : State :=
  ((Cartridge.parse (image mapper submapper nes2 trainer)).toOption).getD default

-- The card's code waits at $57E0 and then starts the game. The game sees its own
-- vector from there on.
private def vector (s : State) : List UInt8 × State := reads s [0xfffc, 0xfffd]
private def go (s : State) (count : Nat) : List UInt8 :=
  let (v, s) := vector s
  let (code, s) := reads s ((List.range (15 + count)).map (0x57e0 + ·))
  v ++ code.drop 15 ++ (vector s).1
-- The Magic Card calls $7003. The Super Magic Card calls the submapper's address.
#guard go (boot 6 0) 6 == [0xe0, 0x57, 0x20, 0x03, 0x70, 0x6c, 0xfc, 0xff, 0x34, 0xc2]
#guard [boot 6 0 true false, boot 17 0 true false].all fun s ↦
  go s 3 == [0xe0, 0x57, 0x6c, 0xfc, 0xff, 0x34, 0xc2]
#guard [(0, 0x70), (1, 0x5d), (2, 0x5e), (3, 0x5f)].all fun (submapper, page) ↦
  let s := boot 17 submapper
  go s 6 == [0xe0, 0x57, 0x20, 0, page, 0x6c, 0xfc, 0xff, 0x34, 0xc2] &&
  [0, 255, 256, 511].map (fun i ↦ read s (page.toNat * 256 + i)) == [0, 127, 128, 255]
-- Old images of mapper 6 mean kind 1, and a NES 2.0 image names its kind.
#guard [(false, 0), (true, 0), (true, 1)].map (fun (nes2, sub) ↦
  prgBanks ((boot 6 sub nes2 false).cpuWrite 0x8000 4)) == [[2, 3, 14, 15], [8, 9, 14, 15], [2, 3, 14, 15]]

/-! ### Clones by Bung and Venus -/

#guard cyclesToIrq (copier 561 0 [(0x4100, 0x9c), (0x4101, 0xff)]) == some 100
#guard cyclesToIrq (copier 561 0 [(0x4100, 0x9c), (0x4101, 0xff), (0x4101, 0)]) 70000 == none
#guard !((ticks (copier 561 0 [(0x4100, 0x9c), (0x4101, 0xff)]) 100).cpuWrite 0x4101 0).irq
-- Venus counts from $8000 to a target. A second target needs no new start.
#guard
  let s := copier 562 0 [(0x440c, 0), (0x440d, 0x64), (0x440c, 0x80)]
  let later := ((ticks s 100).cpuWrite 0x440d 0x2c).cpuWrite 0x440c 0x81
  cyclesToIrq s == some 100 && later.irq == false && cyclesToIrq later == some 200 &&
  (reads (ticks s 0x123) [0x440c, 0x440d]).1 == [0x81, 0x23] &&
  (reads (ticks s 0x9000) [0x440c, 0x440d]).1 == [0xff, 0xff]
#guard cyclesToIrq (copier 562 0 [(0x440c, 0), (0x440d, 0x64)]) 70000 == none
#guard
  let s := copier 562 0 (((List.range 8).map fun i ↦ (0x4400 + i, (30 + i).toUInt8)) ++ [(0x4411, 0x40)])
  chrBanks s == [30, 31, 32, 33, 34, 35, 36, 37] && (reads s [0x4403, 0x4411]).1 == [33, 0x40] &&
  read (s.observe 0x1400 0) 0x4420 == 35 && read (s.observe 0x07ff 0) 0x4420 == 31

end Lemurs.NES.Boards.HomebrewTests
