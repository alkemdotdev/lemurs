import Lemurs.NES.Boards.Probe

/-! # Banks, mirroring and readable registers of mappers 142 to 255 -/
namespace Lemurs.NES.Boards.Probe

/-- Write one address. Most of these boards ignore the data. -/
private def latch (s : State) (addr : Nat) (data : UInt8 := 0) : State := writes s [(addr, data)]
private def read (s : State) (addr : Nat) (openBus : UInt8 := 0) : UInt8 := (s.cpuFetch addr openBus).1
/-- The first pattern bank in units of 8 KiB. -/
private def chr8 (s : State) : Nat := (chrBanks s).head! / 8
/-- Whether the pattern RAM keeps a byte. -/
private def keeps (s : State) : Bool := ((s.ppuWrite 5 0xa5).ppuRead 5) == 0xa5
private def ramCart (prg : Nat) : Image := { prg, chr := 0, chrRam := 8 }
private def sideways : List Nat := [0, 1, 0, 1]
private def upright : List Nat := [0, 0, 1, 1]

/-! ## Conversions of single games -/

-- 142: select 1 to 4, then the bank. Select 6 does nothing. The last bank stays at $E000.
private def ks := writes (plug 142 0 (ramCart 128)) [(0xe000, 1), (0xf000, 5), (0xe000, 2), (0xf000, 6),
  (0xe000, 3), (0xf000, 7), (0xe000, 4), (0xf000, 9), (0xe000, 6), (0xf000, 2)]
#guard prgBanks ks == [5, 6, 7, 15]
#guard cpuAt ks 0x6000 == some (.prg, 72)
-- The latch $FFF0 leaves 16 cycles. The counter then stops, and $D000 does not start it again.
private def ksIrq (control : UInt8) := writes ks
  [(0x8000, 0), (0x9000, 0xf), (0xa000, 0xf), (0xb000, 0xf), (0xc000, control)]
#guard cyclesToIrq (ksIrq 2) == some 16
#guard cyclesToIrq (ksIrq 5) 70000 == none
#guard cyclesToIrq (ksIrq 0) 70000 == none
private def ksFired := (List.range 16).foldl (fun s _ ↦ s.tick) (ksIrq 2)
#guard cyclesToIrq (latch ksFired 0xd000) 70000 == none
#guard [0xbfff, 0xc000, 0xd000].map (fun a ↦ (latch ksFired a).irq) == [true, false, false]

-- 156: $C000 to $C003 and $C008 to $C00B take the low bytes, four addresses higher the top two bits.
private def daou := plug 156 0 { prg := 512, chr := 1024 }
#guard chrBanks (writes daou [(0xc000, 9), (0xc003, 7), (0xc00a, 5), (0xc006, 1), (0xc00c, 0xff)]) ==
  [9, 0, 256, 7, 768, 0, 5, 0]
#guard prgBanks (latch daou 0xc010 3) 16 == [3, 3, 31, 31]
#guard prgBanks (latch daou 0xc011 3) 16 == [0, 0, 31, 31]
#guard namePages daou == [0, 0, 0, 0]
#guard namePages (latch daou 0xc014 0) == sideways
#guard namePages (latch daou 0xc014 1) == upright
#guard cpuAt daou 0x6000 == some (.work, 0)

-- 170: bit 6 comes back as bit 7.
private def shiko := plug 170 0 { prg := 32, chr := 8, work := 0 }
#guard read (latch shiko 0x6502 0x40) 0x7777 0x77 == 0xf7
#guard read (latch shiko 0x7000 0xbf) 0x7001 0x70 == 0x70
#guard read (latch shiko 0x8000 0x40) 0x7001 0x70 == 0x70

-- 183: the address picks the bank at $6000. The VRC4 listens to A2 and A3.
private def pipe := plug 183 0 { prg := 256, chr := 256, work := 0 }
#guard cpuAt (latch pipe 0x600a) 0x6000 == some (.prg, 80)
#guard cpuAt (latch pipe 0x6000 0x0a) 0x6000 == some (.prg, 0)
#guard prgBanks (writes pipe [(0x8000, 3), (0xa000, 4)]) == [3, 4, 30, 31]
#guard (chrBanks (writes pipe [(0xb000, 5), (0xb004, 1), (0xb008, 7)])).take 2 == [21, 7]
#guard prgBanks (writes pipe [(0x8000, 3), (0x9008, 2)]) == [30, 0, 3, 31]

-- 188: bit 4 selects the internal ROM. Without a second cartridge the bus stays open.
private def sing (prg : Nat) (data : UInt8) := latch (plug 188 0 { ramCart prg with work := 0 }) 0xfc00 data
-- The ROM drives $7F there, so the conflict changes nothing.
#guard prgBanks (sing 128 0x13) 16 == [3, 3, 7, 7]
#guard cpuAt (sing 128 0x03) 0x8000 == none
#guard prgBanks (sing 256 0x03) 16 == [11, 11, 7, 7]
#guard namePages (sing 128 0x10) == sideways
#guard namePages (sing 128 0x30) == upright
#guard read (sing 128 0x10) 0x6000 0x60 == 0x63
-- At $C000 the ROM drives $70 and clears the low bits.
#guard prgBanks (latch (plug 188 0 (ramCart 128)) 0xc000 0x13) 16 == [0, 0, 7, 7]

-- 193
private def fight := plug 193 0 { prg := 128, chr := 256, work := 0, vertical := true }
#guard chrBanks (writes fight [(0x6000, 0x2f), (0x6001, 0x11), (0x6002, 0x33)]) ==
  [44, 45, 46, 47, 16, 17, 50, 51]
#guard prgBanks (latch fight 0x7ffb 0x17) == [7, 13, 14, 15]
#guard (namePages fight, namePages (latch fight 0x6004 1)) == (sideways, upright)
#guard namePages (plug 193 0 { prg := 128, chr := 256, work := 0 }) == sideways
#guard prgBanks (latch fight 0x8003 7) == [0, 13, 14, 15]

-- 208: the register starts at $11. The protection table of the page, row by row.
private def sf4 := plug 208 0 { prg := 128, chr := 256, work := 0 }
#guard prgBanks sf4 32 == [3, 3, 3, 3]
#guard prgBanks (latch sf4 0x4800 0x10) 32 == [2, 2, 2, 2]
#guard prgBanks (latch sf4 0x6fff 0x01) 32 == [1, 1, 1, 1]
#guard prgBanks (latch sf4 0x7000 0x01) 32 == [3, 3, 3, 3]
#guard (namePages (latch sf4 0x4800 0), namePages (latch sf4 0x4800 0x20)) == (sideways, upright)
private def table208 : List (List UInt8) :=
  let plain := List.replicate 8 0x59
  let none_ : List UInt8 := List.replicate 8 0
  let a := plain ++ [0x59, 0x49, 0x19, 0x09, 0x59, 0x49, 0x19, 0x09]
  let b := plain ++ [0x51, 0x41, 0x11, 0x01, 0x51, 0x41, 0x11, 0x01]
  let c := [0x00, 0x10, 0x40, 0x50, 0x00, 0x10, 0x40, 0x50] ++ none_
  let d := [0x08, 0x18, 0x48, 0x58, 0x08, 0x18, 0x48, 0x58] ++ none_
  let e := plain ++ [0x58, 0x48, 0x18, 0x08, 0x58, 0x48, 0x18, 0x08]
  let f := plain ++ [0x50, 0x40, 0x10, 0x00, 0x50, 0x40, 0x10, 0x00]
  let g := [0x01, 0x11, 0x41, 0x51, 0x01, 0x11, 0x41, 0x51] ++ none_
  let h := [0x09, 0x19, 0x49, 0x59, 0x09, 0x19, 0x49, 0x59] ++ none_
  [a, b, a, b, c, d, c, d, e, f, e, f, g, h, g, h]
#guard table208.flatten.zipIdx.all fun (key, i) ↦
  read (writes sf4 [(0x5000, i.toUInt8), (0x5802, 0xa6)]) 0x5ffe == 0xa6 ^^^ key
-- Submapper 1 takes the bank from MMC3 register 6 and has no register at $4800.
private def jj := plug 208 1 { prg := 128, chr := 256, work := 0 }
#guard prgBanks (writes jj [(0x8000, 6), (0x8001, 11)]) 32 == [2, 2, 2, 2]
#guard prgBanks (latch jj 0x4800 1) 32 == [0, 0, 0, 0]
#guard namePages (latch jj 0xa000 1) == upright

-- 216
private def bonza := plug 216 0 { prg := 64, chr := 64, work := 0 }
#guard (prgBanks (latch bonza 0xfffb) 32, chr8 (latch bonza 0xfffb)) == ([1, 1, 1, 1], 5)
#guard (prgBanks (latch bonza 0xfff6) 32, chr8 (latch bonza 0xfff6)) == ([0, 0, 0, 0], 3)
#guard read bonza 0x5000 0x50 == 0x10

-- 240: both decoders, and an address that neither board takes.
private def jingke := plug 240 0 { prg := 256, chr := 128 }
#guard [0x4800, 0x4fff, 0x4100, 0x5900].all fun a ↦
  let s := latch jingke a 0x53
  (prgBanks s 32, chr8 s) == ([5, 5, 5, 5], 3)
#guard prgBanks (latch jingke 0x4020 0x53) 32 == [0, 0, 0, 0]
#guard cpuAt jingke 0x7fff == some (.work, 7)

-- 243: R2, R4 and R6 form the pattern bank, R5 the program bank and R7 the layout.
private def peach := writes (plug 243 0 { prg := 128, chr := 128, work := 0 })
  [(0x4100, 2), (0x4101, 1), (0x4100, 4), (0x4101, 6), (0x4100, 6), (0x4101, 2), (0x4100, 5), (0x4101, 7)]
#guard (prgBanks peach 32, chr8 peach) == ([3, 3, 3, 3], 9)
#guard read peach 0x5f01 0x58 == 0x5f
#guard read peach 0x4001 0x40 == 0x40
private def layout (value : UInt8) := namePages (writes peach [(0x4100, 7), (0x4101, value)])
#guard [0, 2, 4, 6].map layout == [[0, 0, 0, 1], upright, sideways, [1, 1, 1, 1]]

-- 244: program byte $13 is bank 0 under key 1. Pattern bytes come from the table in the ROM.
private def sport := plug 244 0 { prg := 128, chr := 64, work := 0 }
#guard [0x00, 0x13, 0x20, 0x33].all fun v ↦ prgBanks (latch sport 0x8065 v) 32 == [0, 0, 0, 0]
#guard [0x03, 0x10, 0x23, 0x30].all fun v ↦ prgBanks (latch sport 0x8065 v) 32 == [3, 3, 3, 3]
#guard [0x02, 0x11, 0x21, 0x32].all fun v ↦ prgBanks (latch sport 0x8065 v) 32 == [2, 2, 2, 2]
private def keys244 : List (List UInt8) := [
  [0x08, 0x09, 0x0a, 0x0b, 0x0c, 0x0d, 0x0e, 0x0f], [0x18, 0x1a, 0x19, 0x1b, 0x1c, 0x1e, 0x1d, 0x1f],
  [0x28, 0x29, 0x2c, 0x2d, 0x2a, 0x2b, 0x2e, 0x2f], [0x38, 0x3a, 0x3c, 0x3e, 0x39, 0x3b, 0x3d, 0x3f],
  [0x48, 0x4c, 0x4a, 0x4e, 0x49, 0x4d, 0x4b, 0x4f], [0x58, 0x5c, 0x59, 0x5d, 0x5a, 0x5e, 0x5b, 0x5f],
  [0x6f, 0x6e, 0x6d, 0x6c, 0x6b, 0x6a, 0x69, 0x68]]
#guard keys244.all fun row ↦ row.map (fun v ↦ chr8 (latch sport 0x80a5 v)) == List.range 8

-- 246: the vectors come from a bank with bit 4 set.
private def gods := plug 246 0 { prg := 512, chr := 512, work := 2 }
#guard prgBanks gods == [0, 0, 0, 63]
#guard prgBanks (writes gods [(0x6000, 5), (0x6001, 6), (0x6012, 7), (0x6003, 8)]) == [5, 6, 7, 8]
#guard chrBanks (writes gods [(0x6004, 1), (0x6005, 2), (0x6006, 3), (0x6007, 255)]) ==
  [2, 3, 4, 5, 6, 7, 510, 511]
#guard (read (latch gods 0x6003 8) 0xfffc, read (latch gods 0x6003 8) 0xfff8) == (199, 71)
#guard (cpuAt gods 0x6800, cpuAt gods 0x6000, cpuAt gods 0x7000) == (some (.work, 0), none, none)

/-! ## Multicarts that latch an address -/

private def small : Image := { prg := 128, chr := 64, work := 0 }
private def banks (s : State) : List Nat × Nat := ([0, 2].map ((prgBanks s 16)[·]!), chr8 s)

-- 174: address bits OPPP CCCM
#guard banks (latch (plug 174 0 small) 0xff56) == ([5, 5], 3)
#guard banks (latch (plug 174 0 small) 0xffd7) == ([4, 5], 3)
#guard (namePages (latch (plug 174 0 small) 0xff00), namePages (latch (plug 174 0 small) 0xff01)) ==
  (sideways, upright)

-- 200: bit 3 is a bank bit in submapper 0 only, and the top bank bit stacks the tables.
private def cart200 (sub addr : Nat) := latch (plug 200 sub { prg := 256, chr := 128, work := 0 }) addr
#guard (banks (cart200 0 0x800d), banks (cart200 1 0x800d)) == (([13, 13], 13), ([5, 5], 5))
#guard (namePages (cart200 0 0x8004), namePages (cart200 1 0x8004)) == (sideways, upright)
#guard namePages (cart200 0 0x8008) == upright

#guard banks (latch (plug 201 0 { small with vertical := true }) 0x8302) == ([4, 5], 2)
#guard namePages (latch (plug 201 0 { small with vertical := true }) 0x8302) == sideways

-- 202: bits 0 and 3 together join two banks.
#guard [0x800a, 0x800b, 0x8003].map (fun a ↦ banks (latch (plug 202 0 small) a)) ==
  [([5, 5], 5), ([4, 5], 5), ([1, 1], 1)]
#guard namePages (latch (plug 202 0 small) 0x8001) == upright

-- 204: addresses from the menu of the 64-in-1.
#guard [0xf005, 0xf011, 0xf027].map (fun a ↦ banks (latch (plug 204 0 small) a)) ==
  [([5, 5], 5), ([1, 1], 1), ([6, 7], 6)]
#guard (namePages (latch (plug 204 0 small) 0xf000), namePages (latch (plug 204 0 small) 0xf010)) ==
  (sideways, upright)

private def hik := plug 212 0 { small with switches := 5 }
#guard (banks (latch hik 0x8005), banks (latch hik 0xc005)) == (([5, 5], 5), ([4, 5], 5))
#guard (read hik 0x6000 0x60, read hik 0x7ff0 0x7f) == (0xe5, 0x75)
#guard namePages (latch hik 0x8008) == upright

-- 221: bits 2 to 4 and 9 choose the game, bits 1 and 8 the mode, $C000 the bank and the protection.
private def n625092 (game bank : Nat) := latch (latch (plug 221 0 (ramCart 2048)) game) bank
private def pair (s : State) : List Nat := (banks s).1
#guard pair (n625092 0x8014 0xc003) == [43, 43]
#guard pair (n625092 0x8016 0xc003) == [42, 43]
#guard pair (n625092 0x8116 0xc003) == [43, 47]
#guard pair (n625092 0x8214 0xc003) == [107, 107]
#guard (keeps (n625092 0x8000 0xc000), keeps (n625092 0x8000 0xc008)) == (true, false)
#guard namePages (n625092 0x8001 0xc000) == upright

-- 225 and 255: [.HMO PPPP PPCC CCCC], and four small registers on 225 only.
private def big : Image := { prg := 2048, chr := 1024, work := 0 }
#guard [225, 255].all fun m ↦ banks (latch (plug m 0 big) 0xd143) == ([69, 69], 67) &&
  banks (latch (plug m 0 big) 0xc143) == ([68, 69], 67) &&
  namePages (latch (plug m 0 big) 0xa000) == upright
#guard (read (latch (plug 225 0 big) 0x5801 0xfa) 0x5ffd 0x5f, read (latch (plug 225 0 big) 0x5801 0xfa) 0x5802 0x5f)
  == (0x5a, 0x50)
#guard read (latch (plug 255 0 big) 0x5801 0xfa) 0x5801 0x58 == 0x58

-- Reset clears a latch only where the page says so. The page of 255 rules it out.
#guard [(174, 0xff56, [5, 5]), (200, 0x8005, [5, 5]), (229, 0x8005, [5, 5]), (255, 0xd143, [69, 69]),
    (235, 0x8805, [0, 1]), (227, 0x80a4, [0, 0])].all fun (m, a, expected) ↦
  pair (latch (plug m 0 { big with chrRam := 8 }) a).softReset == expected

-- 226: [PMOP PPPP] at even addresses, the top bank bit at odd ones. Reset clears both.
private def super42 := writes (plug 226 0 (ramCart 2048)) [(0x8000, 0xa3), (0x8001, 1)]
#guard pair super42 == [99, 99]
#guard pair (latch super42 0x8000 0x83) == [98, 99]
#guard pair super42.softReset == [0, 1]
#guard (namePages super42, namePages (latch super42 0x8000 0x40)) == (upright, sideways)
#guard (keeps super42, keeps (latch super42 0x8001 2)) == (true, false)

-- 227: L is bit 9, O bit 7 and S bit 0. $8128 is bank 42 of the chip.
private def cart227 (sub addr : Nat) (battery : Bool := false) (switches : UInt32 := 0) :=
  latch (plug 227 sub { ramCart 1024 with battery, switches }) addr
#guard [0x8128, 0x8329, 0x8128 + 0x80, 0x812d + 0x80, 0x8328].map (fun a ↦ pair (cart227 0 a)) ==
  [[42, 40], [42, 47], [42, 42], [42, 43], [42, 47]]
#guard pair (cart227 2 0x8128) == [42, 32]
#guard pair (cart227 2 0x8328) == [42, 47]
#guard [cart227 0 0x8080, cart227 0 0x8000, cart227 0 0x8080 true, cart227 1 0x8080 true].map keeps ==
  [false, true, true, false]
#guard namePages (cart227 0 0x8002) == upright
#guard pair (cart227 0 0x8328).softReset == [0, 0]

-- 228: chip 3 follows chip 1 in the image, and nothing answers for chip 2.
private def action (addr : Nat) (data : UInt8 := 0) :=
  latch (plug 228 0 { prg := 1536, chr := 512, work := 0 }) addr data
#guard banks (action 0x98c5 2) == ([66, 67], 22)
#guard banks (action 0x98e5 2) == ([67, 67], 22)
#guard banks (action 0x88c0) == ([34, 35], 0)
#guard cpuAt (action 0x90c0) 0x8000 == none
#guard namePages (action 0xa000) == upright
#guard read (latch (action 0x8000) 0x4020 7) 0x4020 0x40 == 0x40

-- 229: latches 0 and 1 show the 32 KiB game.
private def cart31 (addr : Nat) := latch (plug 229 0 { prg := 512, chr := 256, work := 0 }) addr
#guard [0x8000, 0x8001, 0x8002, 0x801f].map (fun a ↦ banks (cart31 a)) ==
  [([0, 1], 0), ([0, 1], 1), ([2, 2], 2), ([31, 31], 31)]
#guard (namePages (cart31 0x8002), namePages (cart31 0x8022)) == (sideways, upright)

#guard [0x8004, 0x8024, 0x8003].map (fun a ↦ pair (latch (plug 231 0 (ramCart 512)) a)) ==
  [[4, 4], [4, 5], [2, 2]]
#guard namePages (latch (plug 231 0 (ramCart 512)) 0x8080) == upright

-- 235: [1xMP RNBB xxxA AAAA] with chips in sockets 0 and 2, then in 0, 2 and 3.
private def golden (mib addr : Nat) := latch (plug 235 0 (ramCart (1024 * mib))) addr
#guard [0x8005, 0x8805, 0x9805, 0x8205].map (fun a ↦ pair (golden 2 a)) ==
  [[10, 11], [10, 10], [11, 11], [74, 75]]
#guard [0x8105, 0x8305].all fun a ↦ cpuAt (golden 2 a) 0x8000 == none
#guard cpuAt (golden 1 0x8200) 0x8000 == none
#guard (pair (golden 3 0x8300), cpuAt (golden 3 0x8100) 0xc000) == ([128, 129], none)
#guard (pair (golden 4 0x8100), pair (golden 4 0x8300)) == ([64, 65], [192, 193])
#guard [0x8000, 0xa000, 0x8400].map (fun a ↦ namePages (golden 2 a)) ==
  [sideways, upright, [0, 0, 0, 0]]

-- 236: the four modes, on the board with pattern ROM and on the one with pattern RAM.
private def realtec (image : Image) (low high : Nat) := latch (latch (plug 236 0 image) low) high
private def rom236 : Image := { prg := 256, chr := 128, work := 0, switches := 6 }
#guard [0xc00a, 0xc01a, 0xc02b, 0xc03a].map (fun a ↦ pair (realtec rom236 0x8005 a)) ==
  [[10, 15], [10, 15], [10, 11], [10, 10]]
#guard chr8 (realtec rom236 0x800d 0xc000) == 13
#guard pair (realtec (ramCart 1024) 0x8005 0xc03a) == [42, 42]
#guard namePages (realtec rom236 0x8020 0xc000) == upright

/-- The same board on a program ROM whose bytes count up within each page. -/
private def counting (s : State) : State :=
  { s with prg := ⟨(Array.range s.prg.size).map fun i ↦ i.toUInt8⟩ }
-- Solder pads replace A0 to A3 in mode 1 of mapper 236 and with bit 10 of mapper 227.1.
#guard (read (counting (realtec rom236 0x8000 0xc010)) 0x8021, read (counting (realtec rom236 0x8000 0xc000)) 0x8021)
  == (0x26, 0x21)
#guard [(1, 0x8400), (1, 0x8000), (0, 0x8400)].map (fun (sub, a) ↦
  read (counting (cart227 sub a (switches := 9))) 0xc034) == [0x39, 0x34, 0x34]

/-! ## Multicarts that latch data -/

#guard banks (latch (plug 203 0 { prg := 64, chr := 32, work := 0 }) 0x8000 0x0b) == ([2, 2], 3)

-- 230: reset trades the multicart behind 128 KiB for the UNROM game in front.
private def cart22 (data : UInt8) := latch (plug 230 0 (ramCart 640)) 0x8000 data
private def contra := latch (cart22 0).softReset 0x8000 0x23
#guard (pair (cart22 0x23), pair (cart22 0x03)) == ([11, 11], [10, 11])
#guard pair contra == [3, 7]
#guard pair contra.softReset == [8, 9]
#guard (namePages (cart22 0), namePages (cart22 0x40), namePages contra) == (upright, sideways, sideways)

-- 233: [MMOP PPPP], and reset for the other 512 KiB.
private def cart42 (data : UInt8) := latch (plug 233 0 (ramCart 1024)) 0x8000 data
#guard (pair (cart42 0x25), pair (cart42 0x05)) == ([5, 5], [4, 5])
#guard [0x00, 0x40, 0x80, 0xc0].map (fun d ↦ namePages (cart42 d)) ==
  [[0, 0, 0, 1], sideways, upright, [1, 1, 1, 1]]
#guard (pair (latch (cart42 0).softReset 0x8000 0x25), pair (cart42 0).softReset.softReset) == ([37, 37], [0, 1])

-- 234: every byte of this ROM is the number that a read latches.
private def maxi (byte : UInt8) : State :=
  let s := plug 234 0 { prg := 1024, chr := 1024, work := 0 }
  { s with prg := ⟨Array.replicate (1024 * 1024) byte⟩ }
private def touch (s : State) (addr : Nat) : State := (s.cpuFetch addr 0).2
-- $45 is NINA mode and block 5. It makes the outer register ignore later writes.
#guard prgBanks (touch (maxi 0x45) 0xff80) 32 == [4, 4, 4, 4]
#guard (fun s : State ↦ (prgBanks s 32, chr8 s)) (touch (touch (maxi 0x45) 0xff9f) 0xffe8) == ([5, 5, 5, 5], 20)
-- $36 would pick a missing chip, $26 is CNROM mode and block 6 of the second pair.
#guard (fun s : State ↦ (prgBanks s 32, chr8 s)) (touch (touch (maxi 0x26) 0xff80) 0xfff7) == ([22, 22, 22, 22], 90)
#guard [0xff7f, 0xffa0, 0xffe7, 0xfff8].all fun a ↦ prgBanks (touch (maxi 0x45) a) 32 == [0, 0, 0, 0]
#guard prgBanks (touch (maxi 0x25) 0xff80) 32 == [21, 21, 21, 21]
#guard cpuAt (touch (maxi 0x35) 0xff80) 0x8000 == none
#guard prgBanks (latch (touch (maxi 0x45) 0xff80) 0xff80 0x05) 32 == [4, 4, 4, 4]
#guard prgBanks (touch (maxi 0x45) 0xff80).softReset 32 == [0, 0, 0, 0]
-- A write meets the ROM on the bus.
#guard prgBanks (latch (maxi 0x0c) 0xff80 0x06) 32 == [4, 4, 4, 4]
#guard (namePages (touch (maxi 0x80) 0xff80), namePages (maxi 0x80)) == (upright, sideways)

-- 237: the table of the page for BBB = 5 and bbb = 3, then the lock.
private def tele (addr : Nat) (data : UInt8) := latch (plug 237 0 (ramCart 1024)) addr data
#guard [0x0b, 0x4b, 0x8b, 0xcb].map (fun d ↦ pair (tele 0x8004 d)) ==
  [[43, 47], [42, 47], [43, 43], [42, 43]]
#guard pair (latch (tele 0x8006 0x8b) 0x8000 0x7d) == [45, 45]
#guard pair (latch (tele 0x8004 0x8b) 0x8000 0x7d) == [28, 31]
#guard (namePages (tele 0x8000 0), namePages (tele 0x8000 0x20)) == (upright, sideways)
#guard (read (counting (tele 0x8001 0)) 0x8010, read (counting (tele 0x8000 0)) 0x8010) == (0x12, 0x10)
#guard pair (tele 0x8007 0x8b).softReset == [0, 7]

/-! ## Duplicates -/

#guard [(39, 241), (54, 201), (110, 243), (160, 90), (161, 1), (179, 176), (213, 58), (223, 199), (251, 45)].all fun (number, original) ↦
  (Boards.find number 0).map (·.name) == (Boards.find original 0).map (·.name) &&
    (Boards.find number 0).isSome

end Lemurs.NES.Boards.Probe
