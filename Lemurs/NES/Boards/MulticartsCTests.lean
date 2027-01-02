import Lemurs.NES.Boards.Probe

/-!
# Boards that the wiki names without their registers

MAME's files give the values for 175, 214, 217, 259 and 428, and a forum post those for
531. The others repeat what Mesen or FCEUmm showed when the same writes ran there.
`MulticartsC.lean` says which.
-/
namespace Lemurs.NES.Boards.Probe

private def read (s : State) (addr : Nat) (openBus : UInt8 := 0) : UInt8 := (s.cpuFetch addr openBus).1
/-- The state after the CPU read an address. -/
private def after (s : State) (addr : Nat) : State := (s.cpuFetch addr 0).2
/-- Write one address. Most of these boards ignore the data. -/
private def latch (s : State) (addr : Nat) (data : UInt8 := 0) : State := writes s [(addr, data)]
/-- The 16 KiB banks at $8000 and $C000. -/
private def banks (s : State) : Nat × Nat := ((prgBanks s 16)[0]!, (prgBanks s 16)[2]!)
/-- The first pattern bank in units of 8 KiB. -/
private def chr8 (s : State) : Nat := (chrBanks s).head! / 8
/-- Whether the pattern RAM keeps a byte. -/
private def keeps (s : State) : Bool := ((s.ppuWrite 5 0xa5).ppuRead 5) == 0xa5
private def ramOnly (prg : Nat) (work : Nat := 0) : Image := { prg, chr := 0, chrRam := 8, work }
private def sideways : List Nat := [0, 1, 0, 1]
private def upright : List Nat := [0, 0, 1, 1]

/-! ## Boards that MAME describes -/

-- 175: the bank waits for a read of $FFFC, and that read already sees it. KiB 95 ends bank 5.
private def kaiser := writes (plug 175) [(0xa000, 0xf5), (0xa001, 3), (0xb000, 3)]
#guard banks kaiser == (0, 0)
#guard banks (after kaiser 0xfffd) == (0, 0)
#guard read kaiser 0xfffc == 95
#guard (banks (after kaiser 0xfffc), chr8 (after kaiser 0xfffc)) == ((5, 5), 5)
#guard [0, 4, 0xfb].map (fun d ↦ namePages (latch kaiser 0x8000 d)) == [sideways, upright, sideways]
#guard namePages (latch kaiser 0x8001 4) == sideways
#guard banks (after (after kaiser 0xfffc).softReset 0xfffc) == (0, 0)

-- 214: A3 and A2 pick the program, A1 and A0 the patterns. Nothing else counts.
private def gun := latch (plug 214 (image := { prg := 64, chr := 32 })) 0xc7f9 0xff
#guard (banks gun, chr8 gun) == ((2, 2), 1)
#guard (banks (latch gun 0x8006), chr8 (latch gun 0x8006)) == ((1, 1), 2)
#guard (banks (latch gun 0x7006)) == (2, 2)
#guard (banks gun.softReset, chr8 gun.softReset) == ((0, 0), 0)

-- 217: one game of 32 KiB and 8 KiB for each of 16 addresses. The patterns share A3 and A2.
private def many := latch (plug 217 (image := { prg := 128, chr := 128 })) 0xfff6 0xff
#guard (prgBanks many 32, chr8 many) == ([1, 1, 1, 1], 6)
#guard chr8 (latch many 0x800d) == 13
#guard namePages (plug 217 (image := { vertical := true })) == sideways

-- 259: $A001 opens the register, even if it protects the RAM. The MMC3's program banks do nothing.
private def melody := plug 259 (image := { work := 0 })
#guard banks (latch melody 0x6000 5) == (0, 0)
#guard banks (writes melody [(0xa001, 0x80), (0x7fff, 0xf5)]) == (5, 5)
#guard banks (writes melody [(0xa001, 0xc0), (0x6000, 0x0d)]) == (12, 13)
#guard banks (writes melody [(0xa001, 0x40), (0x6000, 0x0d)]) == (0, 0)
#guard banks (writes melody [(0x8000, 6), (0x8001, 5), (0x8000, 0x47), (0x8001, 9)]) == (0, 0)
#guard (chrBanks (writes melody [(0x8000, 0), (0x8001, 9)])).take 2 == [8, 9]

-- 428: $6001 holds PPPMHCCC. Bits 6 and 7 of $6002 hand one pattern line each to the data latch.
private def tf := writes (plug 428) [(0x6001, 0xba), (0x8123, 0xff)]
#guard (banks tf, chr8 tf, namePages tf) == ((4, 5), 2, upright)
#guard (banks (latch tf 0x7ffd 0xa4), namePages (latch tf 0x7ffd 0xa4)) == ((5, 5), sideways)
#guard [0x00, 0x40, 0x80, 0xc0].map (fun m ↦ chr8 (writes tf [(0x6001, 4), (0x6002, m)])) == [4, 5, 6, 7]
#guard [0, 1, 2, 3].map (fun d ↦ chr8 (writes tf [(0x6001, 7), (0x6002, 0xc0), (0x8000, d)])) == [4, 5, 6, 7]
#guard (banks (latch tf 0x6000 0), banks (latch tf 0x6003 0)) == ((4, 5), (4, 5))
#guard read (plug 428 (image := { switches := 2 })) 0x6abc 0x6b == 0x6a
#guard (banks tf.softReset, chr8 tf.softReset) == ((0, 0), 0)

/-! ## Two emulators agree -/

-- 421: $D003 picks one of four 256 KiB blocks, or a 512 KiB block while bit 2 is set.
private def jing := writes (plug 421 (image := { prg := 2048, chr := 1024, work := 0 }))
  [(0xd000, 0x1a), (0x8000, 0x3f), (0x9000, 0x21)]
#guard [0, 2, 4, 6, 8, 10, 12].map (fun d ↦ (prgBanks (latch jing 0xd003 d)).head!) ==
  [0x1f, 0x3f, 0x7f, 0x7f, 0x9f, 0xbf, 0xff]
#guard [0, 1, 2, 3].map (fun d ↦ (chrBanks (latch jing 0xd003 d)).head!) == [0x21, 0x121, 0x221, 0x321]
#guard [0, 1].map (fun d ↦ (chrBanks (writes jing [(0xa000, 1), (0xd003, d)])).head!) == [0x121, 0x121]

/-! ## Only FCEUmm runs them -/

-- 280: NROM-256, NROM-128 and bank 0 at $C000, from the address alone.
private def zhong := plug 280 (image := ramOnly 512)
#guard [0x80d5, 0x80d4, 0x8054].map (banks <| latch zhong ·) == [(20, 21), (21, 21), (21, 0)]
#guard [0x8080, 0x8000].map (keeps <| latch zhong ·) == [false, true]
#guard [0x8082, 0x8080].map (namePages <| latch zhong ·) == [upright, sideways]

-- 459: A10 to A5 pick 32 KiB. A2 clear fixes the last bank of 128 KiB.
private def dragon := plug 459 (image := { prg := 1024, chr := 128, work := 0 })
#guard [0x8044, 0x8040, 0x8360].map (banks <| latch dragon ·) == [(4, 5), (4, 7), (54, 55)]
#guard [0x801b, 0x8013, 0x809a].map (chr8 <| latch dragon ·) == [7, 0, 14]
#guard [0x8100, 0x8000].map (namePages <| latch dragon ·) == [upright, sideways]

-- 462: an UNROM game keeps bank 7 of its 128 KiB. An AOROM game switches 32 KiB and the page.
private def three := plug 462 (image := ramOnly 512)
#guard banks (writes three [(0x8000, 0xfb)]) == (3, 7)
#guard banks (writes three [(0xa000, 0x20), (0xc000, 3)]) == (11, 15)
#guard [0x00, 0x10].map (fun d ↦ namePages (latch three 0xbfff d)) == [upright, sideways]
#guard [0x03, 0x13].map (fun d ↦ banks (writes three [(0xa000, 0x40), (0xe000, d)])) == [(22, 23), (22, 23)]
#guard [0x03, 0x13].map (fun d ↦ namePages (writes three [(0xa000, 0x40), (0xe000, d)])) ==
  [[0, 0, 0, 0], [1, 1, 1, 1]]
#guard banks (writes three [(0xa000, 0x20), (0xc000, 3)]).softReset == (3, 7)

-- 463: the registers of mapper 176 at $5xx0 to $5xx2, where the pads choose the line.
private def yh (pads : UInt32) := plug 463 (image := { prg := 512, chr := 512, work := 0, switches := pads })
private def yhGame := writes (yh 0) [(0x5011, 7), (0x5ff2, 9)]
#guard (banks yhGame, chr8 yhGame) == ((6, 7), 9)
#guard banks (latch yhGame 0x5010 4) == (7, 7)
#guard [0, 1].map (fun d ↦ namePages (latch yhGame 0x5010 d)) == [sideways, upright]
#guard banks (latch yhGame 0x5021 2) == (6, 7)
#guard [0x5011, 0x5021].map (fun a ↦ banks (latch (yh 1) a 2)) == [(0, 1), (2, 3)]
#guard banks yhGame.softReset == (0, 1)

-- 472: bits 4 to 6 extend 128 KiB of program. Bit 5 also cuts the patterns to 128 KiB.
private def heng := writes (plug 472 (image := { prg := 1024, chr := 512, work := 0 }))
  [(0x8000, 6), (0x8001, 0x35), (0x8000, 2), (0x8001, 0xc3)]
private def hengTile (d : UInt8) : Nat := (chrBanks (latch heng 0x6000 d))[4]!
#guard prgBanks heng == [5, 1, 14, 15]
#guard [0x10, 0x70].map (fun d ↦ prgBanks (latch heng 0x7fff d)) == [[21, 17, 30, 31], [117, 113, 126, 127]]
#guard [0x00, 0x10, 0x20, 0x30].map hengTile == [0xc3, 0xc3, 0x143, 0x1c3]
#guard read (latch heng 0x6000 0xb5) 0x7000 == 0x35
#guard read (plug 472 (image := { switches := 1 })) 0x6000 == 0x80
#guard prgBanks (latch heng 0x6000 0x10).softReset == [5, 1, 14, 15]

-- 476: $5000 holds the bank, $5200 its size and the name tables.
private def croak := latch (plug 476 (image := ramOnly 512)) 0x5000 5
#guard (banks croak, banks (latch croak 0x5eff 4)) == ((5, 5), (10, 11))
#guard [0, 1].map (fun d ↦ namePages (latch croak 0x5200 d)) == [sideways, upright]
#guard (banks (latch croak 0x5100 3), banks (latch croak 0x5300 7)) == ((5, 5), (5, 5))

-- 546: the address of a write to $80xx selects a small game or the MMC1 in the second 256 KiB.
private def tenchi := latch (plug 546 (image := ramOnly 512 8)) 0x8006
private def serial (s : State) (addr : Nat) (value : UInt8) : State :=
  -- Bit 7 empties the port first. Then the value follows, one bit at a time.
  writes s ((0x8fff, 0x80) :: (List.range 5).map fun i ↦ (addr, (value >>> i.toUInt8) &&& 1))
#guard [0x8006, 0x8025, 0x9007].map (banks <| latch tenchi ·) == [(6, 6), (4, 5), (7, 7)]
#guard [0x8106, 0x8806, 0xa006].map (banks <| latch (latch tenchi 0x8003) ·) == [(3, 3), (3, 3), (3, 3)]
#guard banks (serial (latch tenchi 0x8010) 0xe000 5) == (21, 31)
#guard banks (serial tenchi 0xe000 5) == (6, 6)
#guard [0x8086, 0x8006].map (keeps <| latch tenchi ·) == [false, true]
#guard [0x12, 0x13].map (fun d ↦ namePages (serial tenchi 0x9fff d)) == [sideways, upright]
#guard cpuAt (serial tenchi 0xe000 0x10) 0x6000 == none
#guard banks (latch tenchi 0x8025).softReset == (0, 0)

/-! ## Boards from the forum and from another page -/

-- 181: the page of mapper 185 lists Seicross with $20 as the right value and $21 as the wrong one.
-- KiB 1 of the ROM holds ones. A closed ROM leaves the low address byte with bit 0 set.
#guard [0x20, 0x21].map (fun d ↦ (latch (plug 181 (image := { chr := 8 })) 0xfc00 d).ppuRead 0x0706) == [1, 7]

-- 531: $4C00 and $4C01 hold A19 for $8000 and $A000. The other half of the space sets it.
private def asder := writes (plug 531 (image := ramOnly 1024)) [(0x8000, 6), (0x8001, 5), (0x8000, 7), (0x8001, 9)]
#guard prgBanks asder == [5, 9, 126, 127]
#guard prgBanks (latch asder 0x4c00 0x40) == [69, 9, 126, 127]
#guard prgBanks (latch asder 0x4ef9 0xff) == [5, 73, 126, 127]
#guard prgBanks (writes asder [(0x4c02, 0x40), (0x4d00, 0x40), (0x4800, 0x40)]) == [5, 9, 126, 127]
-- The layout bit of the MMC3 moves its banks but not the two latches.
#guard prgBanks (writes asder [(0x4c00, 0x40), (0x8000, 0x46)]) == [126, 9, 69, 127]
#guard read asder 0x4c03 0xcc == 0x4c
#guard cpuAt asder 0x6000 == none

-- 532: the registers of mapper 19.
private def sango (mapper : Nat) := writes (plug mapper) [(0xe000, 3), (0xe800, 4), (0xf000, 5), (0x8000, 6)]
#guard prgBanks (sango 532) == [3, 4, 5, 31]
#guard (prgBanks (sango 532), chrBanks (sango 532)) == (prgBanks (sango 19), chrBanks (sango 19))

end Lemurs.NES.Boards.Probe
