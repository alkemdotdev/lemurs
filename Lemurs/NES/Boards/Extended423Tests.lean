import Lemurs.NES.Boards.Probe

/-!
# Where the boards from 423 to 511 point

Few images of these boards are public. The expected banks come from the tables and
bit diagrams on each board's page. 999 marks RAM or the open bus.
-/
namespace Lemurs.NES.Boards.Extended423Tests
open Probe

private def rom (prg chr : Nat) : Image := { prg, chr, work := 0 }
private def ram (prg : Nat) (chrRam : Nat := 8) : Image := { prg, chr := 0, chrRam, work := 0 }
/-- The first byte of the CPU's read, with $40 on the open bus. -/
private def read (s : State) (addr : Nat) : UInt8 := (s.cpuFetch addr 0x40).1

/-! ## Latches -/

-- FCFC1. [xpPP PPCC] starts in program bank 1. Submapper 1 selects a screen with bit 7.
private def fcfc1 := plug 429 0 (ram 512 32)
#guard (prgBanks fcfc1 32, (chrBanks fcfc1)[0]!) == ([1, 1, 1, 1], 0)
#guard let s := writes fcfc1 [(0x8000, 0b0010_1011)]
  (prgBanks s 32, (chrBanks s)[0]!, namePages s) == ([10, 10, 10, 10], 24, [0, 0, 1, 1])
#guard namePages (writes (plug 429 1 (ram 512 32)) [(0xffff, 0x80)]) == [1, 1, 1, 1]
#guard prgBanks (writes fcfc1 [(0x8000, 0x7c)]).softReset 32 == [1, 1, 1, 1]
-- The 810831 PCB sets CHR A15 only if B and A are both 1. Program byte $FF lets the data through.
private def pcb810831 := { plug 429 2 (rom 128 64) with prg := ⟨Array.replicate 0x20000 0xff⟩ }
#guard prgBanks pcb810831 32 == [0, 0, 0, 0]
#guard (([0b0100, 0b1001, 0b1110] : List UInt8).map fun (v : UInt8) ↦
    let s := writes pcb810831 [(0x8000, v)]; ((prgBanks s 32)[0]!, (chrBanks s)[0]! / 8)) ==
  [(1, 0), (2, 1), (3, 6)]
-- Its bus conflict clears bits that the program holds as 0.
#guard prgBanks (writes (plug 429 2 (rom 128 64)) [(0x8000, 0xff)]) 32 == [0, 0, 0, 0]

-- GN-91B. $A000 takes the outer bank and the mirroring, every other address the inner bank.
#guard let s := writes (plug 431 0 (ram 1024)) [(0xa000, 0x23), (0xc000, 5)]
  (prgBanks s 16, namePages s) == ([29, 29, 31, 31], [0, 0, 1, 1])
#guard prgBanks (writes (plug 431 0 (ram 1024)) [(0x9fff, 3), (0xbfff, 2)]) 16 == [19, 19, 23, 23]

-- The page of 431 calls it the board of 396. Both have room for work RAM, and reset clears both banks.
#guard [396, 431].all fun m ↦
  let s := writes (plug m 0 { ram 1024 with work := 8 }) [(0xa000, 0x23), (0xc000, 5)]
  cpuAt s 0x6000 == some (.work, 0) && prgBanks s.softReset 16 == [0, 0, 7, 7]

-- NC-20MB. Bit 5 selects 16 KiB banks and bit 6 stacks the name tables. Bit 7 does nothing.
#guard let s := writes (plug 433 0 (ram 512)) [(0x8000, 0x45)]
  (prgBanks s 8, namePages s) == ([8, 9, 10, 11], [0, 0, 1, 1])
#guard let s := writes (plug 433 0 (ram 512)) [(0x8000, 0xa5)]
  (prgBanks s 8, namePages s) == ([10, 11, 10, 11], [0, 1, 0, 1])

-- S-009. A program byte of $FF avoids the bus conflict.
private def s009 := { plug 434 0 (ram 1024) with prg := ⟨Array.replicate 0x100000 0xff⟩ }
#guard let s := writes s009 [(0x6000, 0x25), (0x8000, 3)]
  (prgBanks s 16, namePages s) == ([43, 43, 47, 47], [0, 1, 0, 1])
#guard namePages (writes s009 [(0x7fff, 0x05)]) == [0, 0, 1, 1]
#guard prgBanks (writes s009 [(0x5fff, 5)]) 16 == [0, 0, 7, 7]

-- F-1002. The three rows of the page's table, then the outer lines from bits 10, 8, 6 and 5.
private def f1002 := plug 435 0 (ram 2048)
#guard prgBanks f1002 16 == [0, 0, 7, 7]
#guard [0x801c, 0x8215, 0x8214].map (fun a ↦ prgBanks (writes f1002 [(a, 0)]) 16) ==
  [[7, 7, 7, 7], [5, 5, 5, 5], [4, 4, 5, 5]]
#guard [0x8020, 0x8040, 0x8100, 0x8400, 0x8080].map
    (fun a ↦ (prgBanks (writes f1002 [(a, 0)]) 16)[0]!) == [8, 16, 32, 64, 0]
#guard namePages (writes f1002 [(0x8002, 0)]) == [0, 0, 1, 1]
#guard ((writes f1002 [(0x8800, 0)]).ppuWrite 0 0x55).ppuRead 0 == 0
#guard ((writes f1002 [(0x8400, 0)]).ppuWrite 0 0x55).ppuRead 0 == 0x55

-- TH2348. The address selects the game, the data does not.
#guard let s := writes (plug 437 0 (ram 1024)) [(0x500d, 0), (0x8000, 2)]
  (prgBanks s 16, namePages s) == ([42, 42, 47, 47], [0, 0, 1, 1])
#guard prgBanks (writes (plug 437 0 (ram 1024)) [(0x6005, 5), (0x4fff, 7)]) 16 == [0, 0, 7, 7]

-- K-3071. A bit 0 joins two banks.
#guard let s := writes (plug 438 0 (rom 512 256)) [(0x802a, 0b0010_1011)]
  (prgBanks s 16, (chrBanks s)[0]! / 8, namePages s) == ([21, 21, 21, 21], 21, [0, 0, 1, 1])
#guard prgBanks (writes (plug 438 0 (rom 512 256)) [(0x802b, 0)]) 16 == [20, 20, 21, 21]

-- YS2309. Without a mask, UOROM for 1 MiB. Then $6000 supplies A19 and A17.
private def ys2309 := plug 439 0 (ram 1024)
#guard prgBanks (writes ys2309 [(0x6000, 0x70), (0x8000, 0x12)]) 16 == [18, 18, 63, 63]
#guard prgBanks (writes ys2309 [(0x6000, 0x10), (0x6001, 0x50), (0x8000, 0x3a)]) 16 ==
  [0b011010, 0b011010, 0b011111, 0b011111]
#guard namePages (writes ys2309 [(0x8000, 0x80)]) == [0, 0, 1, 1]
#guard namePages (writes ys2309 [(0x8000, 0x80), (0x6001, 0x80), (0x8000, 0)]) == [0, 0, 1, 1]
-- The mask register needs A0, and $6002 mirrors $6000.
#guard prgBanks (writes ys2309 [(0x6002, 0x70), (0x6001, 0x70)]) 16 == [56, 56, 63, 63]

-- Super Games King. The rows of the page's table, then A17 to A19 from bits 5, 6 and 8.
private def sgk := plug 449 0 { ram 1024 32 with switches := 5 }
#guard [0x8015, 0x8094, 0x8095].map (fun a ↦ prgBanks (writes sgk [(a, 0)]) 16) ==
  [[5, 5, 7, 7], [5, 5, 5, 5], [4, 4, 5, 5]]
#guard [0x8020, 0x8040, 0x8100].map (fun a ↦ (prgBanks (writes sgk [(a, 0)]) 16)[0]!) == [8, 16, 32]
#guard (chrBanks (writes sgk [(0x8000, 0xff)]))[0]! == 24
-- The pads drive A0 to A3 while bit 9 is set.
private def numbered := { plug 449 0 { ram 32 32 with switches := 5 } with
  prg := ⟨(Array.range 0x8000).map (Nat.toUInt8 ·)⟩ }
#guard [0xc120, 0xc12f].map (read (writes numbered [(0x8280, 0)])) == [0x25, 0x25]
#guard [0xc120, 0xc12f].map (read (writes numbered [(0x8080, 0)])) == [0x20, 0x2f]

/-! DS-9-27. The bank sits in A5 to A12. 999 marks the RAM. -/
private def ds927 := plug 452 0 { ram 2048 with work := 8 }
-- UNROM-like with fixed bank 0, and RAM at $8000 or $E000.
#guard prgBanks (writes ds927 [(0x8000 + 0x46 * 32, 0x00)]) == [999, 0x47, 0, 1]
#guard prgBanks (writes ds927 [(0x8000 + 0x46 * 32, 0x30)]) == [0x46, 0x47, 0, 999]
-- NROM-128-like. The RAM also shows 16 KiB away.
#guard prgBanks (writes ds927 [(0x8000 + 0x47 * 32, 0x22)]) == [999, 0x47, 999, 0x47]
#guard prgBanks (writes ds927 [(0x8000 + 0x47 * 32, 0x12)]) == [0x47, 999, 0x47, 999]
-- NROM-256-like. L and U set bits 2 and 3 of the last bank. U needs L.
#guard prgBanks (writes ds927 [(0x8000 + 0x41 * 32, 0x28)]) == [0x40, 0x41, 999, 0x43]
#guard ([0x0c, 0x4c, 0x48] : List UInt8).map (fun v ↦
    (prgBanks (writes ds927 [(0x8000 + 0x40 * 32, v)]))[3]!) ==
  [0x47, 0x4f, 0x43]
-- $E000 and above reach only the RAM.
#guard let s := writes ds927 [(0x8000, 0x31), (0xe000, 0x77), (0xffff, 0x66)]
  (cpuAt s 0xe000, read s 0xe000, read s 0xffff, namePages s) ==
    (some (.work, 0), 0x77, 0x66, [0, 0, 1, 1])
#guard cpuAt ds927 0x6000 == none

-- Realtec 8042. UNROM with A17, then AOROM with A18. Either outer bit locks both.
private def r8042 := plug 453 0 (ram 512)
#guard let s := writes r8042 [(0x8000, 0x33)]
  (prgBanks s 16, namePages s) == ([11, 11, 15, 15], [0, 0, 1, 1])
#guard let s := writes r8042 [(0x8000, 0x53)]
  (prgBanks s 32, namePages s) == ([11, 11, 11, 11], [1, 1, 1, 1])
#guard prgBanks (writes r8042 [(0x8000, 0x20), (0x8000, 0x42)]) 16 == [10, 10, 15, 15]
#guard prgBanks (writes r8042 [(0x8000, 0x07), (0x8000, 0x42)]) 32 == [10, 10, 10, 10]

-- 110-in-1. The page's rows with bank PPp = 5, and QQ = 1 from bit 5.
private def m454 := plug 454 0 (ram 1024)
#guard [0x8034, 0x8035, 0x80b4, 0x80b5].map (fun a ↦ prgBanks (writes m454 [(a, 0)]) 16) ==
  [[13, 13, 0, 0], [12, 12, 0, 0], [13, 13, 13, 13], [12, 12, 13, 13]]
#guard [0x8120, 0x8121].map (fun a ↦ prgBanks (writes m454 [(a, 7), (0x8000, 5)]) 16) ==
  [[45, 45, 47, 47], [44, 44, 47, 47]]
-- Bit 8 disables the address latch, mirroring included, until reset.
#guard namePages (writes m454 [(0x8102, 0), (0x8000, 0)]) == [0, 0, 1, 1]
#guard prgBanks (writes (writes m454 [(0x8102, 0)]).softReset [(0x8084, 0)]) 16 == [1, 1, 1, 1]

-- INX_007T_V01. AOROM inside 256 KiB.
private def inx := plug 470 0 (ram 1024)
#guard let s := writes inx [(0x5000, 2), (0x8000, 0x15)]
  (prgBanks s 32, namePages s) == ([21, 21, 21, 21], [1, 1, 1, 1])
#guard prgBanks (writes inx [(0x5fff, 3), (0xffff, 0x08)]) 32 == [24, 24, 24, 24]
#guard prgBanks (writes inx [(0x4fff, 3), (0x6000, 3)]) 32 == [0, 0, 0, 0]
#guard prgBanks (writes inx [(0x5000, 3)]).softReset 32 == [0, 0, 0, 0]

-- IM1. A falling A12 raises the interrupt, a rise does not, and any write to ROM ends it.
private def im1 := plug 471 0 (rom 64 16)
#guard let s := writes im1 [(0x8001, 0)]; (prgBanks s 32, (chrBanks s)[0]!) == ([1, 1, 1, 1], 8)
#guard [[0x0000, 0x1000], [0x1000, 0x1ff0], [0x1000, 0x2000], [0x1000, 0x0000]].map
    (fun dots ↦ (dots.foldl (·.observe · 0) im1).irq) == [false, false, true, true]
private def im1Pending := (im1.observe 0x1000 0).observe 0 8
#guard (writes im1Pending [(0x7fff, 0)]).irq && !(writes im1Pending [(0x8000, 0)]).irq

-- NROM-383 and NROM-368 show the file from $4020 or $4800 in order.
#guard [0x4020, 0x4800, 0x5000, 0x6000, 0x7fff, 0x8000, 0xc000, 0xffff].map
    (cpuAt (plug 474 0 (rom 48 8))) == [0, 2, 4, 8, 15, 16, 32, 47].map (fun kib ↦ some (.prg, kib))
#guard [0x4020, 0x4800].map (cpuAt (plug 474 1 (rom 48 8))) == [none, some (.prg, 2)]

-- Subor 045N.
#guard [0x03, 0x83, 0x7b].map (fun (v : UInt8) ↦ prgBanks (writes (plug 481 0 (ram 256)) [(0x8000, v)]) 16) ==
  [[3, 3, 7, 7], [11, 11, 15, 15], [3, 3, 7, 7]]

-- NINA-08. 32 KiB games take A15 from $4180 and 64 KiB games from the inner register.
private def nina08 := plug 487 0 (rom 1536 1536)
private def games (s : State) := ((prgBanks s 32)[0]!, (chrBanks s)[0]! / 8)
#guard games (writes nina08 [(0x4180, 0b0000_0101), (0x4100, 0b1110)]) == (5, 5 * 4 + 2)
#guard games (writes nina08 [(0x4180, 0b0100_0100), (0x4100, 0b1110)]) == (5, 2 * 8 + 6)
#guard games (writes nina08 [(0x4180, 0b0010_0011), (0x8000, 0b0110_0001)]) ==
  (16 + 3, 64 + 3 * 4 + 2)
#guard games (writes nina08 [(0x4180, 0b0111_0010), (0x8000, 0b0101_0001)]) ==
  (16 + 9 * 2 + 1, 64 + 9 * 8 + 5)
-- Mermaids of Atlantis writes to $8000 in the first chip, which must do nothing.
#guard games (writes nina08 [(0x4180, 0x40), (0x8000, 0xff)]) == (0, 0)
#guard games (writes nina08 [(0x4180, 0x60), (0x4100, 0xff)]) == (16, 64)
#guard namePages (writes nina08 [(0x4180, 0x80)]) == [0, 0, 1, 1]

-- Maxivision 30.
private def maxi := { plug 493 0 (rom 1024 1024) with prg := ⟨Array.replicate 0x100000 0xff⟩ }
#guard games (writes maxi [(0x6000, 5), (0x8000, 0b0110_0001)]) == (11, 5 * 8 + 6)
#guard games (writes maxi [(0x8000, 0b1000_1110)]) == (0, 0)

-- N-46. Each row of four program writes, then the pattern registers and both latches.
private def n46 := plug 495 0 (rom 128 128)
private def n46Set := writes n46 [(0x8000, 3), (0xa000, 4), (0xdfff, 5),
  (0xe000, 0x01), (0xf400, 0x42), (0xe800, 0x03), (0xfc00, 0x04)]
private def half (s : State) := ((chrBanks s)[0]! / 4, (chrBanks s)[4]! / 4)
#guard prgBanks n46Set == [3, 4, 5, 15]
-- A13 and the low 4 bits do not count. A tile next to the trigger does nothing.
#guard [0x0fe0, 0x2fef, 0x1fe8, 0x3eff, 0x0ff0].map (fun a ↦ half (n46Set.ppuFetch a).2) ==
  [(2, 3), (2, 3), (1, 4), (1, 3), (1, 3)]
#guard half ((n46Set.ppuFetch 0x0fe8).2.ppuFetch 0x0fd1).2 == (1, 3)
-- The register of the last trigger tile also arranges the name tables.
#guard (namePages n46Set, namePages (n46Set.ppuFetch 0x0fe0).2) == ([0, 0, 0, 1], [0, 0, 1, 1])
#guard [0x80, 0xc0].map (fun (v : UInt8) ↦ namePages (writes n46 [(0xe000, v)])) == [[0, 1, 0, 1], [1, 1, 1, 1]]
-- Latch 1 arranges the copies at $3000. $E800 says 10 (side by side) and $EC00 says 11 (page 1).
private def copies (s : State) := (List.range 4).map fun i ↦ ppuAt s (0x3000 + 0x400 * i)
private def n46Upper := writes n46 [(0xe000, 0x40), (0xe800, 0x80), (0xec00, 0xc0)]
#guard (namePages n46Upper, copies n46Upper, copies (n46Upper.ppuFetch 0x1fe0).2) ==
  ([0, 0, 1, 1], [0, 1, 0, 1].map (fun i ↦ some (.names, i)), [1, 1, 1, 1].map fun i ↦ some (.names, i))
#guard copies (n46Upper.ppuFetch 0x0fe0).2 == copies n46Upper

-- Subor LOGO. The page's table of modes against the row of the last name table fetch.
private def logo := plug 497 0 (ram 32 32)
#guard [0, 1, 2, 3].map (fun (mode : UInt8) ↦ [0x2000, 0x2100, 0x2200, 0x2300].map fun a ↦
    half ((writes logo [(0x8000, mode)]).observe a 0)) ==
  [[(0, 1), (0, 1), (0, 1), (0, 1)], [(0, 1), (0, 1), (0, 1), (0, 1)],
   [(0, 2), (0, 3), (0, 4), (0, 5)], [(0, 2), (0, 3), (0, 4), (0, 1)]]
-- The attribute fetch follows while A13 stays high, and a pattern fetch changes nothing.
#guard half ((((writes logo [(0x8000, 2)]).observe 0x2100 0).observe 0x23c0 2).observe 0x1300 4) ==
  (0, 3)

/-! ## MMC3 clones -/

/-- Banks 6 and 7 hold 5 and 10, and the pattern banks differ from their slots. -/
private def chip : List (Nat × UInt8) :=
  [(0x8000, 6), (0x8001, 0x15), (0x8000, 7), (0x8001, 0x0a), (0x8000, 0), (0x8001, 0xa0),
   (0x8000, 2), (0x8001, 0xb1), (0x8000, 5), (0x8001, 0x33), (0xa001, 0x80)]
private def mmc3 (mapper : Nat) (submapper : Nat := 0) (prg chr : Nat := 512) (switches : UInt32 := 0) :=
  writes (plug mapper submapper { rom prg chr with switches }) chip
/-- The pattern banks at $0000, $1000 and $1C00. -/
private def tiles (s : State) := [(chrBanks s)[0]!, (chrBanks s)[4]!, (chrBanks s)[7]!]

-- 831031C. 256 KiB of patterns, then 128 KiB with A17 from b, and banks 6 and 7 repeated.
#guard let s := writes (mmc3 430) [(0x6001, 0)]
  (prgBanks s, tiles s) == ([0x15, 0x1a, 0x1e, 0x1f], [0xa0, 0xb1, 0x33])
#guard let s := writes (mmc3 430) [(0x600f, 0)]
  (prgBanks s, tiles s) == ([0x35, 0x3a, 0x35, 0x3a], [0x1a0, 0x1b1, 0x1b3])
#guard let s := writes (mmc3 430) [(0x7ff6, 0)]
  (prgBanks s, tiles s) == ([0x25, 0x2a, 0x2e, 0x2f], [0x120, 0x131, 0x133])
-- $A001 has to enable the RAM and leave it writable.
#guard ([0x00, 0xc0, 0x80] : List UInt8).map (fun v ↦
    (prgBanks (writes (mmc3 430) [(0xa001, v), (0x6001, 0)]))[3]!) ==
  [0x0f, 0x0f, 0x1f]
#guard prgBanks (writes (mmc3 430) [(0x600f, 0)]).softReset == [0x05, 0x0a, 0x0e, 0x0f]

-- Realtec. Mode bits M and m replace A17. C and P are the lines above.
#guard let s := writes (mmc3 432 0 1024 1024) [(0x6001, 0b0001_1000)]
  (prgBanks s, tiles s) == ([0x35, 0x2a, 0x3e, 0x3f], [0x1a0, 0x1b1, 0x133])
#guard let s := writes (mmc3 432 0 1024 1024) [(0x6001, 0b0010_0111)]
  (prgBanks s, tiles s) == ([0x55, 0x5a, 0x5e, 0x5f], [0x2a0, 0x2b1, 0x2b3])
-- NROM-128 and NROM-256. Submappers 2 and 3 move the second mode and lock instead.
private def modes (submapper : Nat) (v : UInt8) := prgBanks (writes (mmc3 432 submapper) [(0x6001, v)])
#guard modes 0 0x40 == [0x15, 0x0a, 0x15, 0x0a]
#guard [modes 0 0xc0, modes 1 0x80, modes 2 0x60] == List.replicate 3 [0x15, 0x08, 0x17, 0x0a]
#guard [modes 2 0x80, modes 3 0xa0] == List.replicate 2 [0x15, 0x0a, 0x1e, 0x1f]
#guard [0, 1, 2, 3].map (fun s ↦ (prgBanks (writes (mmc3 432 s)
    [(0x6001, 0x80), (0x6001, 0x13)]))[3]!) == [0x3f, 0x3f, 0x1f, 0x1f]
-- Submapper 3 doubles the pattern banks: registers 0 and 2 at $0000 and $1000, 5 at $1800.
#guard chrBanks (writes (mmc3 432 3) [(0x8000, 1), (0x8001, 0x40), (0x6001, 0x20)]) ==
  [0x140, 0x141, 0x82, 0x83, 0x162, 0x163, 0x66, 0x67]
-- $6000 shows the pads in submapper 0 and $6001.5 does in submapper 1. Submapper 4 removes the ROM.
#guard [0, 1, 4].map (fun s ↦ [0x6000, 0x6001].map fun a ↦
    read (writes (mmc3 432 s (switches := 0x5a)) [(a, 0x21)]) 0xfffc) ==
  [[0x5a, 0xff], [0xff, 0x5a], [0x40, 0xff]]
#guard read (writes (mmc3 432 4) [(0x6000, 1)]) 0xfffc == 0xff

-- 841026C. Every game keeps A18, and bits 3 and 6 take A17 from the register.
#guard let s := writes (mmc3 441) [(0x6000, 0b0010_0010)]
  (prgBanks s, tiles s) == ([0x35, 0x2a, 0x3e, 0x3f], [0x1a0, 0x1b1, 0x133])
#guard let s := writes (mmc3 441) [(0x7fff, 0b0101_1101)]
  (prgBanks s, tiles s) == ([0x14, 0x19, 0x16, 0x1b], [0xa0, 0xb1, 0xb3])
#guard (prgBanks (writes (mmc3 441) [(0x6000, 0x88), (0x6000, 2)]))[3]! == 0x0f
#guard (prgBanks ((writes (mmc3 441) [(0x6000, 0x8a)]).softReset))[3]! == 0x1f
-- The fixed bank sets every line of the chip, not only those of this ROM. A game of 256 KiB in a
-- ROM of 384 KiB then finds its last bank.
#guard [432, 441, 445, 457].all fun m ↦
  (prgBanks (writes (plug m 0 (rom 384 256)) [(0xa001, 0x80), (0x6000, if m == 457 then 8 else 0)]))[3]! == 31

-- NC3000M. MMC3, NROM-256, pads and NROM-128. P is A17 and p is A18.
#guard [0x6000, 0x6004, 0x6008, 0x600c, 0x6012].map (fun a ↦ prgBanks (writes (mmc3 443) [(a, 0)])) ==
  [[5, 10, 14, 15], [4, 5, 6, 7], [5, 10, 14, 15], [4, 5, 4, 5], [0x35, 0x3a, 0x3e, 0x3f]]
#guard tiles (writes (mmc3 443) [(0x6001, 0)]) == [0x1a0, 0x1b1, 0x133]
#guard [0x6008, 0x600c].map (fun a ↦ read (writes (mmc3 443 (switches := 2)) [(a, 0)]) 0x8000) ==
  [0x42, 4 * 8]
#guard tiles (writes (mmc3 443) [(0xa001, 0), (0x6001, 0)]) == [0xa0, 0xb1, 0x33]

-- NC7000M. Pads choose A17 from bit 0 or the chip, and A18 from bit 1 or bit 4.
#guard [0, 1, 2, 3].map (fun s ↦ [0x6002, 0x6010].map fun a ↦ tiles (writes (mmc3 444 s) [(a, 0)])) ==
  [[[0x120, 0x131, 0x133], [0x20, 0x31, 0x33]], [[0x1a0, 0x1b1, 0x133], [0xa0, 0xb1, 0x33]],
   [[0x20, 0x31, 0x33], [0x120, 0x131, 0x133]], [[0xa0, 0xb1, 0x33], [0x1a0, 0x1b1, 0x133]]]
#guard [0x6003, 0x6007, 0x600f].map (fun a ↦ prgBanks (writes (mmc3 444 3) [(a, 0)])) ==
  [[0x35, 0x3a, 0x3e, 0x3f], [0x34, 0x35, 0x36, 0x37], [0x34, 0x35, 0x34, 0x35]]

-- DG574B. Without mode bits the chip keeps A17. $5003 locks until reset.
#guard let s := writes (mmc3 445 0 1024 1024) [(0x5000, 0x50), (0x5001, 0x30)]
  (prgBanks s, tiles s) == ([0x55, 0x4a, 0x5e, 0x5f], [0x1a0, 0x1b1, 0x133])
#guard let s := writes (mmc3 445 0 1024 1024) [(0x5000, 0x50), (0x5001, 0x30), (0x5ff6, 9)]
  (prgBanks s, tiles s) == ([0x55, 0x5a, 0x5e, 0x5f], [0x1a0, 0x1b1, 0x1b3])
#guard (prgBanks (writes (mmc3 445) [(0x5003, 0x20), (0x5000, 0x70)]))[3]! == 0x1f
#guard (prgBanks (writes (mmc3 445) [(0x5000, 0x20), (0x5003, 0x20)]).softReset)[3]! == 0x1f

-- N625836. $4100 takes its bits from the address and the data.
#guard let s := writes (mmc3 455) [(0x4120, 0)]
  (prgBanks s, tiles s) == ([0x25, 0x2a, 0x2e, 0x2f], [0x120, 0x131, 0x133])
#guard let s := writes (mmc3 455) [(0x4123, 0)]
  (prgBanks s, tiles s) == ([0x35, 0x2a, 0x3e, 0x3f], [0x1a0, 0x1b1, 0x133])
#guard [0x0d, 0x0f].map (fun (v : UInt8) ↦ prgBanks (writes (mmc3 455) [(0x4104, v)])) ==
  [[0x16, 0x17, 0x16, 0x17], [0x14, 0x15, 0x16, 0x17]]
#guard prgBanks (writes (mmc3 455) [(0x4204, 1)]) == [5, 10, 14, 15]

-- K6C3001A and 810431C.
#guard let s := writes (mmc3 456) [(0x4100, 2), (0x6000, 1)]
  (prgBanks s, tiles s) == ([0x25, 0x2a, 0x2e, 0x2f], [0x120, 0x131, 0x133])
#guard let s := writes (mmc3 457 0 1024 1024) [(0x6000, 5)]
  (prgBanks s, tiles s) == ([0x55, 0x5a, 0x5e, 0x5f], [0x2a0, 0x2b1, 0x2b3])
#guard let s := writes (mmc3 457 0 1024 1024) [(0x6000, 0xc)]
  (prgBanks s, tiles s) == ([0x55, 0x4a, 0x5e, 0x5f], [0x2a0, 0x2b1, 0x233])

-- K-3102 and GN-23. The address selects the program and the MMC3 the patterns.
#guard [0x6005, 0x6015].map (fun a ↦ prgBanks (writes (mmc3 458 0 256 256) [(a, 0)]) 16) ==
  [[5, 5, 5, 5], [4, 4, 5, 5]]
#guard [0x6005, 0x600d].map (fun a ↦ prgBanks (writes (mmc3 458 1 256 256) [(a, 0)]) 16) ==
  [[5, 5, 5, 5], [12, 12, 13, 13]]
#guard tiles (mmc3 458 0 256 256) == [0xa0, 0xb1, 0x33]
private def pads458 (submapper : Nat) (a : Nat) :=
  let s := mmc3 458 submapper 256 256 3
  read (writes { s with prg := ⟨(Array.range 0x40000).map fun i ↦ (i ^^^ (i >>> 14)).toUInt8⟩ }
    [(a, 0)]) 0xc040
#guard [pads458 0 0x6025, pads458 0 0x6085, pads458 1 0x6085, pads458 1 0x6025] ==
  [0x43 ^^^ 5, 0x40 ^^^ 5, 0x43 ^^^ 5, 0x40 ^^^ 5]

-- FC-29-40. NROM modes, pattern RAM or the doubled ROM banks, and the pad that removes the ROM.
private def fc2940 (a : Nat) (switches : UInt32 := 0) :=
  writes (plug 460 0 { prg := 512, chr := 512, chrRam := 8, work := 0, switches }) (chip ++ [(a, 0)])
#guard [0x6001, 0x6021, 0x6032].map (prgBanks ∘ fc2940) ==
  [[0x15, 0x1a, 0x1e, 0x1f], [0x15, 0x1a, 0x15, 0x1a], [0x25, 0x28, 0x27, 0x2a]]
#guard ppuAt (fc2940 0x6000) 0x1c00 == some (.chrRam, 7)
#guard [0, 0x400, 0x1000, 0x1800].map (ppuAt (fc2940 0x6004)) ==
  [0x140, 0x141, 0x162, 0x66].map (fun kib ↦ some (.chr, kib))
#guard [fc2940 0x6080 1, fc2940 0x6080, fc2940 0x6000 1].map (read · 0xffff) == [0x40, 0x7f, 0x7f]

-- 47-2. NROM-128, then four banks of the chip, then sixteen with doubled pattern banks.
private def k472 (v : UInt8) :=
  writes (plug 467 0 (rom 1024 1024)) (chip ++ [(0x9000, v), (0x8000, 0xc0)])
#guard let s := k472 0x8d
  (prgBanks s, chrBanks s, namePages s) == ([0x1a, 0x1b, 0x1a, 0x1b],
    [0x140, 0x141, 0x142, 0x143, 0x164, 0x165, 0x00e, 0x00f], [0, 0, 1, 1])
#guard let s := k472 0x2b
  (prgBanks s, (chrBanks s)[4]!, namePages s) == ([0x55, 0x56, 0x56, 0x57], 0x164, [0, 1, 0, 1])
#guard let s := k472 0x68
  (prgBanks s, chrBanks s) == ([0x55, 0x5a, 0x5e, 0x5f],
    [0x340, 0x341, 0x342, 0x343, 0x362, 0x363, 0x20a, 0x20b])
#guard (prgBanks (writes (k472 0) [(0xa000, 1), (0x8fff, 0x68)]), namePages (k472 0)) ==
  ([0, 1, 0, 1], [0, 1, 0, 1])

-- KJ01A-18. Bank $3F until bit 5 is set, one 8 KiB bank, then the MMC3 inside 16 KiB × 2^P.
private def kj (accesses : List (Nat × UInt8)) :=
  writes (plug 473 0 (rom 4096 256)) (chip ++ accesses)
#guard prgBanks (kj [(0x4801, 5)]) == [0x3f, 0x3f, 0x3f, 0x3f]
#guard let s := kj [(0x4800, 0x20), (0x4801, 0x12), (0x4802, 1), (0x4803, 5)]
  (prgBanks s, tiles s) == ([0x112, 0x112, 0x112, 0x112], [40, 44, 47])
#guard [0xa0, 0xa3, 0xa5].map (fun (v : UInt8) ↦ prgBanks (kj [(0x4801, 0x5f), (0x4800, v)])) ==
  [[0x5f, 0x5e, 0x5e, 0x5f], [0x55, 0x5a, 0x5e, 0x5f], [0x55, 0x4a, 0x7e, 0x7f]]
#guard tiles (kj [(0x4800, 0xa3)]) == [0xa0, 0xb1, 0x33]
-- Bit 6 locks the MMC3 but not $4800 to $4803.
#guard prgBanks (kj [(0x4800, 0xe3), (0x8001, 7), (0x8000, 6), (0x8001, 7), (0x4801, 0x20)]) ==
  [0x25, 0x2a, 0x2e, 0x2f]

/-! ## VRC2 and VRC4 clones -/

-- KL-06. A2 and A3 select the VRC4's registers. $9008 enables the RAM that holds the latch.
private def kl06 (accesses : List (Nat × UInt8)) :=
  writes (plug 447 0 { rom 512 512 with work := 2 }) ([(0x8000, 5), (0xa000, 0x1a), (0xb000, 1),
    (0xb004, 2), (0xe008, 3), (0xe00c, 8)] ++ accesses)
#guard let s := kl06 [(0x6002, 0)]
  (prgBanks s, tiles s, cpuAt s 0x6000) == ([5, 10, 14, 15], [0x21, 0, 3], none)
#guard let s := kl06 [(0x9008, 1), (0x6002, 0)]
  (prgBanks s, tiles s, cpuAt s 0x6000, cpuAt s 0x7000) ==
    ([0x25, 0x2a, 0x2e, 0x2f], [0x121, 0x100, 0x103], some (.work, 0), none)
#guard [0x6004, 0x6006, 0x7006].map (fun a ↦ prgBanks (kl06 [(0x9008, 1), (a, 0)])) ==
  [[5, 8, 7, 10], [0x25, 0x2a, 0x25, 0x2a], [5, 10, 14, 15]]
#guard (prgBanks (kl06 [(0x9008, 1), (0x6001, 0), (0x6002, 0)]))[3]! == 0x1f
#guard (prgBanks (kl06 [(0x9008, 1), (0x6001, 0)]).softReset)[3]! == 0x0f
#guard [0, 1, 2, 3].map (fun (v : UInt8) ↦ namePages (kl06 [(0x9000, v)])) ==
  [[0, 1, 0, 1], [0, 0, 1, 1], [0, 0, 0, 0], [1, 1, 1, 1]]
-- Lines last 114, 114 and 113 CPU cycles. In the cycle mode the counter runs from $F0 to $FF.
#guard [(0xf, 2), (0xe, 2), (0xd, 2), (0x0, 6)].map (fun ((low, mode) : UInt8 × UInt8) ↦
    cyclesToIrq (kl06 [(0xf000, low), (0xf004, 0xf), (0xf008, mode)])) ==
  [some 114, some 228, some 341, some 16]

-- 830768C. UNROM, UOROM and AOROM on the same registers.
private def k448 (accesses : List (Nat × UInt8)) :=
  writes (plug 448 0 (ram 1024)) ([(0x9000, 1), (0x9008, 1), (0x8000, 0x1d)] ++ accesses)
#guard [0x6002, 0x6006].map (fun a ↦ prgBanks (k448 [(a, 0)]) 16) ==
  [[21, 21, 23, 23], [61, 61, 63, 63]]
#guard let s := k448 [(0x600b, 0), (0xc123, 0x13)]
  (prgBanks s 32, namePages s) == ([11, 11, 11, 11], [1, 1, 1, 1])
#guard namePages (k448 [(0x6002, 0)]) == [0, 0, 1, 1]
#guard cyclesToIrq (k448 [(0xf000, 0xf), (0xf004, 0xf), (0xf008, 2)]) == some 114

-- YY841157C. A0 and A1 select the VRC2's registers, and $6000 to $6FFF the game.
private def yy (accesses : List (Nat × UInt8)) :=
  writes (plug 450 0 (rom 512 512)) ([(0x8000, 5), (0xa000, 0x1a), (0xb000, 1), (0xb001, 2)] ++ accesses)
#guard let s := yy [(0x6fff, 0xfe)]
  (prgBanks s, (chrBanks s)[0]!) == ([0x25, 0x2a, 0x2e, 0x2f], 0x121)
#guard (prgBanks (yy [(0x7000, 2)]))[3]! == 0x0f
-- The VRC2 knows two arrangements and no other register at $9000.
#guard [0xff, 2].map (fun (v : UInt8) ↦ namePages (yy [(0x9002, v)])) == [[0, 0, 1, 1], [0, 1, 0, 1]]

/-! ## CM-9309 -/

/-- Send five bits to an MMC1, lowest first. -/
private def serial (addr : Nat) (v : UInt8) : List (Nat × UInt8) :=
  [0, 1, 2, 3, 4].map fun (i : UInt8) ↦ (addr, v >>> i)
private def cm (accesses : List (Nat × UInt8)) := writes (plug 461 0 (rom 256 288)) accesses
-- NROM-128 games use the second pattern ROM, 256 KiB into the image.
#guard [0x6002, 0x6009].map (fun a ↦ let s := cm [(a, 0)]; (prgBanks s 16, (chrBanks s)[0]!)) ==
  [([2, 2, 2, 2], 256), ([9, 9, 9, 9], 256)]
-- Operation Wolf has 128 KiB for the MMC1, Mechanized Attack the last 64 KiB.
#guard [0x6004, 0x600c].map (fun a ↦
    let s := cm ((a, 0) :: serial 0xe000 6 ++ serial 0xa000 0x12); (prgBanks s 16, chrBanks s)) ==
  [([6, 6, 7, 7], (List.range 8).map (72 + ·)), ([14, 14, 15, 15], (List.range 8).map (200 + ·))]
-- Bit 4 of the program bank would disable RAM on an MMC1B, but never this register.
#guard prgBanks (cm (serial 0xe000 0x10 ++ [(0x7ffb, 0)])) 16 == [11, 11, 11, 11]
#guard [0, 1, 2, 3].map (fun (v : UInt8) ↦ namePages (cm (serial 0x8000 v))) ==
  [[0, 0, 0, 0], [1, 1, 1, 1], [0, 1, 0, 1], [0, 0, 1, 1]]
-- The chip ignores the second of two writes on neighboring cycles, as INC makes them.
#guard let bits : List UInt32 := [100, 101, 110, 120, 130, 140]
  prgBanks ((bits.foldl (fun s t ↦ s.cpuWrite 0xe000 1 t) (cm [(0x6004, 0)]))) 16 == [7, 7, 7, 7]

/-! ## SMD172B_FPGA -/

private def fpga (submapper : Nat) (accesses : List (Nat × UInt8)) :=
  writes (plug 446 submapper { prg := 2048, chr := 0, chrRam := 256 }) accesses
-- The menu starts in the last bank and reads any bank at $8000 with the mask clear.
#guard [0, 1, 2, 3].map (fun s ↦ prgBanks (fpga s [])) == List.replicate 4 [0, 1, 254, 255]
#guard (prgBanks (fpga 0 [(0x5001, 0x46), (0x8000, 0)]))[0]! == 0x46
-- The highest bank of the H3001 is $3F, so it has six bank lines.
#guard (prgBanks (fpga 3 [(0x5000, 1), (0x8000, 0x41)]))[0]! == 1
-- A 512 KiB game at 512 KiB. The mask bits mean the opposite in submapper 2.
#guard [(0, 0xc0, 0x81), (1, 0xc0, 0x85), (2, 0x3f, 0x85)].map (fun ((s, mask, mode) : Nat × UInt8 × UInt8) ↦
    prgBanks (fpga s ([(0x5001, 0x40), (0x5003, mask), (0x5000, mode)] ++ serial 0xe000 2))) ==
  List.replicate 3 [0x44, 0x45, 0x5e, 0x5f]
-- $5002 reaches beyond 2 MiB, and bit 7 of $5000 locks everything until reset.
#guard (prgBanks (writes (plug 446 0 { ram 4096 with work := 0 }) [(0x5002, 1)]))[3]! == 511
#guard let s := fpga 0 [(0x5000, 0x80), (0x5001, 0x46), (0x5000, 1)]
  ((prgBanks s)[0]!, (prgBanks (writes s.softReset [(0x5001, 0x46)]))[0]!) == (0, 0x46)
#guard (prgBanks (fpga 0 [(0x4fff, 0), (0x5007, 1), (0x5011, 0x46)]))[0]! == 0
-- $5004 limits the inner pattern bank, $5006 moves it and $5005 protects it.
#guard ([0x00, 0x20, 0x30] : List UInt8).map (fun v ↦
    (chrBanks (fpga 1 [(0x5004, v), (0x5006, 0x10), (0x5000, 1),
    (0x8000, 2), (0x8001, 0x7f)]))[4]!) == [0xff, 0xff, 0x9f]
#guard [0x04, 0x03].map (fun (v : UInt8) ↦ ((fpga 0 [(0x5005, v)]).ppuWrite 0x10 9).ppuRead 0x10) == [0, 9]
#guard [0, 1].map (fun (v : UInt8) ↦ namePages (fpga 0 [(0x5004, v)])) == [[0, 0, 1, 1], [0, 1, 0, 1]]

/-! The table of mappers in the order of the page. Each game writes to its own
registers and sees its own banks of 8 KiB and 1 KiB. -/
private def play (submapper : Nat) (mode : UInt8) (accesses : List (Nat × UInt8)) :=
  let s := fpga submapper ((0x5000, mode ||| 0x80) :: accesses)
  (prgBanks s, (chrBanks s)[0]!, (chrBanks s)[7]!)
private def both (mode : UInt8) (accesses : List (Nat × UInt8)) (expected : List Nat × Nat × Nat) :=
  play 1 mode accesses == expected && play 2 mode accesses == expected
#guard both 0x00 [(0x8000, 5)] ([10, 11, 254, 255], 0, 7)
#guard both 0x01 chip ([0x15, 0x0a, 0xfe, 0xff], 0xa0, 0x33)
#guard both 0x02 [(0x8000, 3)] ([12, 13, 14, 15], 0, 7)
#guard both 0x03 [(0x8000, 2)] ([0, 1, 2, 3], 16, 23)
#guard both 0x04 [(0x8000, 0x13)] ([12, 13, 14, 15], 0, 7)
#guard both 0x05 (serial 0xe000 5 ++ serial 0xa000 0x12) ([10, 11, 30, 31], 72, 79)
#guard both 0x06 (serial 0xe000 5 ++ serial 0xa000 0x12) ([10, 11, 30, 31], 0, 7)
#guard both 0x07 (serial 0xe000 5 ++ serial 0xa000 0x12) ([42, 43, 62, 63], 0, 7)
#guard both 0x08 [(0x8000, 0x21)] ([8, 9, 10, 11], 8, 15)
#guard both 0x0a chip ([0x15, 0x0a, 0xfe, 0xff], 0xa0, 0x33)
#guard both 0x0b [(0x8000, 0xb6)] ([6, 7, 254, 255], 48, 55)
#guard both 0x0e chip ([0x15, 0x0a, 0xfe, 0xff], 0x20, 0x33)
#guard both 0x0f (chip ++ [(0x4132, 0x20)]) ([8, 9, 10, 11], 0xa0, 0x33)
#guard both 0x10 [(0x8000, 5), (0xc000, 7), (0xd000, 0x21), (0xe003, 0x43)] ([10, 11, 7, 255], 0x21, 0x43)
#guard both 0x12 [(0x8000, 5), (0xa000, 6), (0xb000, 6), (0xe001, 8)] ([5, 6, 254, 255], 3, 4)
#guard both 0x15 [(0x8000, 5), (0xa000, 6), (0xb000, 6), (0xe001, 8)] ([5, 6, 254, 255], 6, 8)
#guard both 0x15 [(0x9004, 2), (0x8000, 5), (0xb008, 1), (0xe00c, 1)] ([254, 0, 5, 255], 16, 16)
#guard both 0x18 [(0x9008, 2), (0x8000, 5), (0xb004, 1), (0xe003, 1)] ([254, 0, 5, 255], 16, 16)
#guard both 0x1a [(0x8000, 5), (0xa000, 6), (0xc000, 7), (0xe000, 3), (0xf000, 4), (0x9000, 2)]
  ([5, 6, 7, 255], 76, 19)
-- Mode 9 is an MMC2 in submapper 1 and an MMC3 in submapper 2. Only submapper 2 has mode $0D.
#guard play 1 0x09 [(0xa000, 5), (0xb000, 1), (0xc000, 2), (0xe000, 3)] == ([5, 253, 254, 255], 4, 3)
#guard [play 2 0x09 chip, play 2 0x0d chip] ==
  List.replicate 2 ([0x15, 0x0a, 0xfe, 0xff], 0xa0, 0x33)
#guard let s := fpga 1 [(0x5000, 0x09), (0xb000, 1), (0xc000, 2)]
  ((chrBanks (s.ppuFetch 0x0fe8).2)[0]!, (chrBanks (s.ppuFetch 0x0fe9).2)[0]!) == (8, 4)
private def namesIn (submapper : Nat) (mode : UInt8) (accesses : List (Nat × UInt8)) :=
  namePages (fpga submapper ((0x5000, mode) :: accesses))
#guard [namesIn 1 0x04 [(0x8000, 0x10)], namesIn 1 0x0b [(0x8000, 0x80)],
    namesIn 1 0x10 [(0xb003, 0x24)], namesIn 1 0x10 [(0xb003, 0x2c)], namesIn 1 0x1a [(0x9000, 1)],
    namesIn 1 0x09 [(0xf000, 1)], namesIn 1 0x01 [(0xa000, 1)], namesIn 1 0x12 [(0x9000, 1)]] ==
  [[1, 1, 1, 1], [1, 1, 1, 1], [0, 0, 1, 1], [1, 1, 1, 1], [0, 0, 1, 1], [0, 0, 1, 1], [0, 0, 1, 1],
   [0, 0, 1, 1]]
-- TKSROM: bit 7 of banks 2 to 5 places the four pages if bit 7 of $8000 is set.
#guard namesIn 1 0x0e [(0x8000, 0x82), (0x8001, 0x80), (0x8000, 0x84), (0x8001, 0x81), (0xa000, 1)] ==
  [1, 0, 1, 0]
-- SNROM closes the RAM with either of two bits, SKROM with one and the MMC3 with $A001.
private def open6000 (mode : UInt8) (accesses : List (Nat × UInt8)) :=
  cpuAt (fpga 1 ((0x5000, mode) :: accesses)) 0x6000 == none
#guard [open6000 5 (serial 0xe000 0x10), open6000 5 (serial 0xa000 0x10), open6000 6 (serial 0xa000 0x10),
  open6000 6 [], open6000 1 [(0xa001, 0)], open6000 1 []] == [true, false, true, false, true, false]
-- HKROM. Both halves of 512 bytes open alone, a closed one reads 0, and $8000 bit 5 closes both.
private def hkrom (ending : List (Nat × UInt8)) :=
  let s := fpga 1 ([(0x5000, 0x0a), (0x8000, 0x20), (0xa001, 0xf0), (0x7000, 1), (0x7200, 2)] ++ ending)
  (read s 0x7000, read s 0x7e00, read s 0x6000)
#guard [hkrom [], hkrom [(0xa001, 0x80)], hkrom [(0xa001, 0xa0), (0x7000, 9)], hkrom [(0x8000, 0)],
    hkrom [(0x8000, 0), (0xa001, 0xf0)]] ==
  [(1, 2, 0x40), (0, 2, 0x40), (1, 2, 0x40), (0x40, 0x40, 0x40), (0x40, 0x40, 0x40)]
-- Interrupts of the VRC4, the VRC6 and the MMC3, and the 16-bit counter of the H3001.
#guard cyclesToIrq (fpga 1 [(0x5000, 0x15), (0xf000, 0xf), (0xf002, 0xf), (0xf001, 2)]) == some 114
#guard cyclesToIrq (fpga 1 [(0x5000, 0x18), (0xf000, 0xf), (0xf001, 0xf), (0xf002, 2)]) == some 114
#guard cyclesToIrq (fpga 1 [(0x5000, 0x10), (0xf000, 0xfe), (0xf002, 2)]) == some 228
#guard let s := fpga 2 [(0x5000, 0x01), (0xc000, 1), (0xc001, 0), (0xe001, 0)]
  let one := a12Rise s 400
  !one.irq && (a12Rise one 800).irq && !(a12Rise one 800).softReset.irq
private def h3001 (accesses : List (Nat × UInt8)) := fpga 3 ((0x5000, 1) :: accesses)
#guard [h3001 [], h3001 [(0x9000, 0x80), (0x8000, 5)]].map (prgBanks ·) ==
  [[0, 1, 254, 255], [254, 1, 5, 255]]
#guard (chrBanks (h3001 [(0xb000, 0x21), (0xb007, 0x43)])).head! == 0x21
#guard [0x00, 0x80, 0x40, 0xc0].map (fun (v : UInt8) ↦ namePages (h3001 [(0x9001, v)])) ==
  [[0, 1, 0, 1], [0, 0, 1, 1], [0, 0, 0, 0], [0, 0, 0, 0]]
private def h3001Irq := h3001 [(0x9005, 1), (0x9006, 0x2c), (0x9004, 0), (0x9003, 0x80)]
#guard cyclesToIrq h3001Irq == some 300
-- The counter stops at 0, so that an acknowledged interrupt stays quiet until $9004.
#guard let fired := (List.range 300).foldl (fun s _ ↦ s.tick) h3001Irq
  (cyclesToIrq (writes fired [(0x9003, 0x80)]) 1000, cyclesToIrq (writes fired [(0x9004, 0)]) 1000) ==
    (none, some 300)
-- A new mode starts from the chip's own power-on state.
#guard prgBanks (fpga 1 [(0x8000, 9), (0x5000, 1)]) == [0, 1, 254, 255]

end Lemurs.NES.Boards.Extended423Tests
