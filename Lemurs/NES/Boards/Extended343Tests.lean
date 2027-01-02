import Lemurs.NES.Boards.Probe

/-! # Banks, mirroring, registers and counters of mappers 343 to 421 -/
namespace Lemurs.NES.Boards.Probe

private def big : Image := { prg := 1024, chr := 1024, chrRam := 8 }
private def ramOnly (prg : Nat := 1024) (chrRam : Nat := 8) : Image := { prg, chr := 0, chrRam }
/-- The CPU reads this byte. Each byte of a chip holds the number of its 1 KiB bank. -/
private def byteAt (s : State) (addr : Nat) (openBus : UInt8 := 0xa5) : UInt8 :=
  (s.cpuFetch addr openBus).1
/-- Four MMC3 bank writes: registers 6, 7, 0 and 2. -/
private def mmc3Banks (a b c d : UInt8) : List (Nat × UInt8) :=
  [(0x8000, 6), (0x8001, a), (0x8000, 7), (0x8001, b), (0x8000, 0), (0x8001, c),
   (0x8000, 2), (0x8001, d)]
/-- Press reset after these writes. -/
private def afterReset (s : State) : State := s.softReset
private def horizontal : List Nat := [0, 0, 1, 1]
private def vertical : List Nat := [0, 1, 0, 1]

/-! ## Latches -/

-- 346: two addresses, and a near miss.
#guard prgBanks (plug 346) 32 == [1, 1, 1, 1]
#guard prgBanks (writes (plug 346) [(0xe0a0, 0)]) 32 == [0, 0, 0, 0]
#guard prgBanks (writes (plug 346) [(0xe0a1, 0)]) 32 == [1, 1, 1, 1]
#guard cpuAt (plug 346) 0x7fff == some (.work, 7)

-- 347: 4 KiB banks at $7000 and $C000, ROM and RAM within one 2 KiB step.
private def doki := writes (plug 347 (image := { prg := 128, chr := 0, chrRam := 8 }))
  [(0x8005, 0), (0x900a, 0)]
#guard [0x7000, 0x8000, 0xb7ff, 0xc000, 0xd800, 0xffff].map (cpuAt doki) ==
  [84, 96, 109, 40, 118, 127].map fun n ↦ some (.prg, n)
#guard [0x6c00, 0x6fff, 0xc800, 0xcbff].map (byteAt doki) == [43, 43, 42, 42]
-- $6BFF and $CC00 are different cells, and ROM between them ignores a write.
private def dokiRam := writes doki [(0x6bff, 1), (0x6c00, 2), (0xcc00, 3), (0xcbff, 4),
  (0xb800, 5), (0xd7ff, 6), (0x6000, 7)]
#guard [0x6bff, 0x6c00, 0xcc00, 0xcbff, 0xb800, 0xd7ff, 0x6000].map (byteAt dokiRam) ==
  [1, 43, 3, 42, 5, 6, 7]
#guard namePages doki == vertical
#guard namePages (writes doki [(0x8008, 0)]) == horizontal

-- 349: NROM-256, NROM-128 and UNROM.
#guard prgBanks (writes (plug 349 (image := ramOnly)) [(0x8005, 0)]) 16 == [4, 4, 5, 5]
#guard prgBanks (writes (plug 349 (image := ramOnly)) [(0x8045, 0)]) 16 == [5, 5, 5, 5]
#guard prgBanks (writes (plug 349 (image := ramOnly)) [(0x880a, 0)]) 16 == [10, 10, 15, 15]
#guard prgBanks (writes (plug 349 (image := ramOnly)) [(0x884a, 0)]) 16 == [11, 11, 15, 15]
#guard namePages (writes (plug 349 (image := ramOnly)) [(0x8080, 0)]) == horizontal

-- 350: the second chip needs UNROM mode. NROM modes protect the patterns.
private def fifteen (outer inner : UInt8) :=
  writes (plug 350 (image := ramOnly)) [(0x8000, outer), (0xc000, inner)]
#guard prgBanks (fifteen 0x08 3) 16 == [11, 11, 11, 11]
#guard prgBanks (fifteen 0x28 3) 16 == [10, 10, 11, 11]
#guard prgBanks (fifteen 0x48 3) 16 == [11, 11, 15, 15]
#guard prgBanks (fifteen 0x68 3) 16 == [43, 43, 47, 47]
#guard cpuAt (fifteen 0x68 3) 0x6000 == some (.prg, 8)
#guard ((fifteen 0x08 3).ppuWrite 5 9).ppuRead 5 == 0
#guard ((fifteen 0x48 3).ppuWrite 5 9).ppuRead 5 == 9
#guard namePages (fifteen 0x80 0) == horizontal

-- 352: reset counts through the games.
#guard (prgBanks (afterReset (afterReset (plug 352))) 32, chrBanks (afterReset (plug 352))) ==
  ([2, 2, 2, 2], [8, 9, 10, 11, 12, 13, 14, 15])

-- 354: every mode of the 250-in-1, and the addresses that the two boards hear.
private def jewel (sub addr : Nat) (v : UInt8) := writes (plug 354 sub (ramOnly 4096)) [(addr, v)]
#guard prgBanks (jewel 0 0xf000 5) == [8, 9, 10, 11]
#guard prgBanks (jewel 0 0xf001 2) == [4, 5, 14, 15]
#guard prgBanks (jewel 0 0xf002 0x85) == [11, 11, 11, 11]
#guard prgBanks (jewel 0 0xf003 5) == [10, 11, 10, 11]
#guard prgBanks (jewel 0 0xf005 0x80) == [12, 13, 14, 15]
#guard cpuAt (jewel 0 0xf005 0x80) 0x6000 == some (.prg, 8)
#guard cpuAt (jewel 0 0xf003 0x80) 0x6000 == some (.work, 0)
#guard prgBanks (jewel 0 0xf010 0) 16 == [64, 64, 65, 65]
#guard prgBanks (jewel 0 0xe003 5) == [0, 1, 2, 3]
#guard prgBanks (jewel 1 0xe003 5) == [10, 11, 10, 11]
#guard prgBanks (jewel 1 0xf003 5) 16 == [133, 133, 133, 133]
#guard prgBanks (jewel 1 0xd003 5) == [0, 1, 2, 3]
#guard ((jewel 0 0xf008 0).ppuWrite 5 9).ppuRead 5 == 0
#guard namePages (jewel 0 0xf000 0x40) == horizontal

-- 360: switches off give 32 KiB, and switch 5 stacks the name tables.
private def dips (mapper : Nat) (switches : UInt32) :=
  plug mapper (image := { prg := 512, chr := 256, switches })
#guard prgBanks (dips 360 0) 16 == [0, 0, 1, 1]
#guard prgBanks (dips 360 1) 16 == [1, 1, 1, 1]
#guard (namePages (dips 360 15), namePages (dips 360 16)) == (vertical, horizontal)

-- 365: the last program bank is always odd.
private def asderTest := writes (plug 365 (image := ramOnly 256 32))
  [(0x8001, 5), (0x9ffb, 6), (0xa004, 9), (0xbfff, 31)]
#guard prgBanks asderTest == [0, 5, 0, 7]
#guard chrBanks asderTest == [0, 0, 0, 0, 9, 0, 0, 31]

-- 371: two chips, and the screen mode with one bit for each pixel.
private def pec (main aux : UInt8) :=
  writes (plug 371 (image := ramOnly 576)) [(0x5000, main), (0x5100, aux)]
#guard prgBanks (pec 0x02 3) 16 == [2, 2, 3, 3]
#guard prgBanks (pec 0x52 2) 16 == [6, 6, 6, 6]
#guard prgBanks (pec 0x52 3) 16 == [22, 22, 22, 22]
#guard cpuAt (pec 0x70 3) 0x8000 == none
#guard (namePages (pec 0 3), namePages (pec 0 1)) == (vertical, horizontal)
private def bitmap (main : UInt8) (name : Nat) : UInt8 :=
  let s := (((pec 0 3).ppuWrite 0x1008 7).ppuWrite 0x0000 3).cpuWrite 0x5000 main
  ((s.ppuFetch name).2).ppuRead 0x0000
-- The name's address moves the fetch to $1008, or to $1000 in the fifth KiB.
#guard bitmap 0x80 0x2201 == 7
#guard bitmap 0x80 0x2200 == 4
#guard bitmap 0x00 0x2201 == 3
-- It moves a write as well.
#guard ((((pec 0x80 3).ppuFetch 0x2201).2.ppuWrite 0x0005 9).cpuWrite 0x5000 0).ppuRead 0x100d == 9
-- An attribute byte does not count as a name.
#guard bitmap 0x80 0x23c1 == 3
#guard byteAt (pec 0 3) 0x5500 0xff == 0xfb

-- 375: the table of modes on the page, with outer bank 1 and inner bank 5.
private def wide375 (addr : Nat) (v : UInt8 := 2) := writes (plug 375 (image :=
  ramOnly 2048)) [(addr, v)]
#guard prgBanks (wide375 0x8034) 16 == [13, 13, 8, 8]
#guard prgBanks (wide375 0x8035) 16 == [12, 12, 8, 8]
#guard prgBanks (wide375 0x8234) 16 == [13, 13, 15, 15]
#guard prgBanks (wide375 0x80b4) 16 == [13, 13, 13, 13]
#guard prgBanks (wide375 0x80b5) 16 == [12, 12, 13, 13]
#guard prgBanks (wide375 0x8a34) 16 == [10, 10, 15, 15]
#guard prgBanks (wide375 0x8500) 16 == [96, 96, 96, 96]
-- The address latch is locked now, but the data latch is not.
#guard prgBanks (writes (wide375 0x8a34) [(0x8000, 6)]) 16 == [14, 14, 15, 15]
#guard prgBanks (afterReset (wide375 0x8a34)) 16 == [0, 0, 0, 0]
#guard ((wide375 0x80b4).ppuWrite 5 9).ppuRead 5 == 0
#guard namePages (wide375 0x8002) == horizontal

-- 378: AxROM and UNROM. The data counts, not the address.
private def ax (v : UInt8) := writes (plug 378 (image := ramOnly 512)) [(0x8021, v)]
#guard (prgBanks (ax 0x13) 16, namePages (ax 0x13)) == ([6, 6, 7, 7], [1, 1, 1, 1])
#guard (prgBanks (ax 0x2d) 16, namePages (ax 0x2d)) == ([27, 27, 31, 31], horizontal)
#guard (prgBanks (ax 0x21) 16, namePages (ax 0x21)) == ([18, 18, 23, 23], vertical)
#guard prgBanks (ax 0) 16 == [0, 0, 1, 1]

-- 379
#guard prgBanks (writes (plug 379) [(0x8000, 0x0e)]) 32 == [2, 2, 2, 2]
#guard (chrBanks (writes (plug 379) [(0x8000, 0x0e)])).head? == some 24

-- 380: UNROM, NROM, the solder pads and the other use of the same line.
private def many (sub addr : Nat) (switches : UInt32 := 0) :=
  writes (plug 380 sub { ramOnly 512 with switches }) [(addr, 0)]
#guard prgBanks (plug 380 (image := ramOnly 512)) 16 == [0, 0, 7, 7]
#guard prgBanks (many 0 0x802c) 16 == [11, 11, 15, 15]
#guard prgBanks (many 1 0x812c) 16 == [11, 11, 15, 15]
#guard (prgBanks (many 1 0x800c) 16, prgBanks (many 1 0x810c) 16) ==
  ([3, 3, 7, 7], [3, 3, 15, 15])
#guard prgBanks (many 0 0x820c) 16 == [2, 2, 3, 3]
#guard prgBanks (many 0 0x820d) 16 == [3, 3, 3, 3]
#guard ((many 0 0x8280).ppuWrite 5 9).ppuRead 5 == 0
-- Pads replace the lowest four address lines. Submapper 1 shows bank 15 instead.
private def numbered (sub addr read : Nat) : UInt8 :=
  let s := many sub addr 6
  byteAt { s with prg := (s.prg.set! 0x1e126 77).set! 0x1e123 78 } read
#guard (numbered 0 0x8100 0xe123, numbered 0 0x8000 0xe123, numbered 1 0x8100 0xe123) ==
  (77, 78, 248)

-- 381: reset swaps the games. The ROM byte at the address holds its bank number.
private def noses := plug 381 (image := ramOnly 512)
#guard prgBanks (writes noses [(0xffff, 0x13)]) 16 == [7, 7, 15, 15]
#guard prgBanks (writes (afterReset noses) [(0xffff, 0x13)]) 16 == [23, 23, 31, 31]
#guard prgBanks (afterReset (afterReset noses)) 16 == [0, 0, 15, 15]
-- At $8C00 the ROM drives 3 and only lets two bits through.
#guard prgBanks (writes noses [(0x8c00, 0x1e)]) 16 == [4, 4, 15, 15]

-- 382: the address latch locks, the data latch goes on.
private def west (addrs : List (Nat × UInt8)) := writes (plug 382 (image := ramOnly)) addrs
#guard prgBanks (west [(0x801a, 0)]) 16 == [16, 16, 17, 17]
#guard namePages (west [(0x801a, 0)]) == horizontal
#guard prgBanks (west [(0xfc22, 5), (0xfc01, 6)]) 16 == [22, 22, 23, 23]
#guard prgBanks (west [(0xfc02, 5), (0xfc01, 5)]) 16 == [13, 13, 15, 15]

-- 385
#guard prgBanks (writes (plug 385 (image := ramOnly 128)) [(0x800b, 0)]) 16 == [5, 5, 5, 5]
#guard namePages (writes (plug 385 (image := ramOnly 128)) [(0x800b, 0)]) == horizontal

-- 389: NROM ignores the inner program bits.
private def caltron (mode : Nat) :=
  writes (plug 389 (image := big)) [(0x8030, 0), (mode, 0), (0xa009, 0)]
#guard prgBanks (caltron 0x9010) 16 == [12, 12, 13, 13]
#guard prgBanks (caltron 0x9012) 16 == [14, 14, 15, 15]
#guard (chrBanks (caltron 0x9010)).head? == some 72
#guard namePages (writes (caltron 0x9010) [(0x8001, 0)]) == horizontal

-- 390: patterns in ROM, then the variant that uses the same bits for the program.
private def realtec (image : Image) (upper : Nat) :=
  writes (plug 390 (image := image)) [(0x8025, 0), (upper, 0)]
#guard prgBanks (realtec {} 0xc00a) 16 == [10, 10, 15, 15]
#guard prgBanks (realtec {} 0xc02b) 16 == [10, 10, 11, 11]
#guard prgBanks (realtec {} 0xc03b) 16 == [11, 11, 11, 11]
#guard ((chrBanks (realtec {} 0xc00a)).head?, namePages (realtec {} 0xc00a)) ==
  (some 40, horizontal)
#guard prgBanks (realtec (ramOnly 1024) 0xc002) 16 == [42, 42, 47, 47]

-- 396: where the outer bank lives, and which bit turns the name tables.
private def eight (sub : Nat) (v : UInt8 := 2) :=
  writes (plug 396 sub (ramOnly)) [(0xa000, v), (0xc000, 5)]
#guard prgBanks (eight 1) 16 == [21, 21, 23, 23]
#guard [0, 1, 2, 3].map (fun sub ↦ prgBanks (writes (eight sub) [(0x8000, 3)]) 16) ==
  [[19, 19, 23, 23], [19, 19, 23, 23], [19, 19, 23, 23], [29, 29, 31, 31]]
#guard [0, 1, 2, 3].map (fun sub ↦ namePages (eight sub 0x20)) ==
  [horizontal, vertical, horizontal, horizontal]
#guard [0, 1, 2, 3].map (fun sub ↦ namePages (eight sub 0x40)) ==
  [horizontal, horizontal, vertical, vertical]

-- 399: bit 7 chooses the window. Submapper 1 listens $2000 lower.
private def battle (sub : Nat) (base : Nat) := writes (plug 399 sub (ramOnly 256 32))
  [(base, 3), (base, 0x85), (base + 1, 4), (base + 1, 0x86)]
#guard prgBanks (battle 0 0x8000) == [0, 4, 6, 31]
#guard prgBanks (battle 1 0xe000) == [8, 9, 6, 31]
#guard cpuAt (battle 1 0xe000) 0x6000 == some (.prg, 240)
#guard [battle 0 0x8000, battle 1 0xe000].map chrBanks ==
  List.replicate 2 [12, 13, 14, 15, 20, 21, 22, 23]
private def lines (s : State) (ports : List (Nat × UInt8)) : List Bool :=
  let s := writes s ports
  (List.range 4).map fun n ↦ ((List.range n).foldl (fun s i ↦ a12Rise s (24 * (i + 1))) s).irq
#guard lines (plug 399) [(0xc000, 2), (0xc001, 0), (0xe001, 0)] == [false, false, false, true]
#guard lines (plug 399 1) [(0xa000, 2), (0xa001, 0), (0xc001, 0)] == [false, false, false, true]
#guard lines (plug 399 1) [(0xa000, 2), (0xa001, 0), (0xe001, 0)] == [false, false, false, false]

-- 400: $7001 to $7015 belong to the sound code.
private def xmas (addrs : List (Nat × UInt8)) := writes (plug 400 (image := ramOnly 2048 32)) addrs
#guard prgBanks (xmas [(0xc000, 0x45), (0x7000, 0x10), (0x7800, 0x28)]) 16 == [21, 21, 47, 47]
#guard prgBanks (xmas [(0x7001, 0x10)]) 16 == [0, 0, 7, 7]
#guard ((chrBanks (xmas [(0xc000, 0x45)])).head?, chrBanks (xmas [(0xbfff, 0x45)]) |>.head?) ==
  (some 16, some 0)
#guard (namePages (xmas []), namePages (xmas [(0x7800, 0x20)])) == (vertical, horizontal)

-- 402
private def olympic (addr : Nat) := writes (plug 402 (image := ramOnly 512)) [(addr, 0)]
#guard (prgBanks (olympic 0x8005) 16, prgBanks (olympic 0x8045) 16) == ([4, 4, 5, 5], [5, 5, 5, 5])
#guard (cpuAt (olympic 0x8805) 0x6000, cpuAt (olympic 0x8005) 0x6000) == (some (.prg, 88), none)
#guard (((olympic 0x8405).ppuWrite 5 9).ppuRead 5, ((olympic 0x8005).ppuWrite 5 9).ppuRead 5) ==
  (9, 0)
#guard namePages (olympic 0x8080) == horizontal

-- 403: $8000 only reaches the pattern bank if the mode allows it.
private def tetris (mode : UInt8) :=
  writes (plug 403 (image := ramOnly 1024 32)) [(0x4100, 0x0a), (0x4101, 1), (0x4102, mode),
  (0x8000, 2)]
#guard (prgBanks (tetris 0) 16, prgBanks (tetris 1) 16) == ([4, 4, 5, 5], [5, 5, 5, 5])
#guard ((chrBanks (tetris 0)).head?, (chrBanks (tetris 4)).head?) == (some 8, some 16)
#guard (namePages (tetris 0), namePages (tetris 0x10)) == (vertical, horizontal)

-- 409
#guard prgBanks (writes (plug 409 (image := ramOnly)) [(0xc025, 0)]) 16 == [37, 37, 63, 63]

-- 413: bank windows by the top two bits, and speech that leaves the flash chip one
-- read late. Bits for command 3 and offset $000802 go in one by one.
private def dare (more : List (Nat × UInt8)) :=
  { writes (plug 413) more with disk := ⟨(Array.range 4096).map fun (i : Nat) ↦ i.toUInt8 ^^^ 0x40⟩ }
#guard (prgBanks (dare [(0xe000, 9), (0xe000, 0x4a), (0xe000, 0x8b), (0xe000, 0xc5)]),
  [0x5000, 0x6000, 0xd000].map (cpuAt (dare [(0xe000, 9)]))) ==
  ([10, 11, 999, 4], [some (.prg, 4), some (.prg, 72), some (.prg, 28)])
#guard [0, 4].map ((chrBanks (dare [(0xe000, 0xc5)]))[·]!) == [20, 116]
private def speak (mode : UInt8) : List UInt8 :=
  let bits := (List.range 32).map fun i ↦
    (0xc000, (((0x03000802 : UInt32) >>> (31 - i).toUInt32 &&& 1) <<< 7).toUInt8)
  let s := dare ([(0xd000, 0)] ++ bits ++ [(0xd000, mode)])
  ([0xc000, 0xc000, 0xc001, 0xcfff].foldl (fun (s, out) a ↦
    let (byte, next) := s.cpuFetch a 0xff; (next, out ++ [byte])) (s, [])).2
#guard (speak 2, speak 0) == ([0, 0x42, 0x43, 0x44], [0, 0, 0, 0])
#guard lines (dare []) [(0x8000, 2), (0x9000, 0), (0xb000, 0)] == [false, false, false, true]

-- 414: a write meets the ROM byte, and a connected pad opens the upper half.
private def nines (addr : Nat) (v : UInt8) (switches : UInt32 := 0) :=
  writes (plug 414 (image := { prg := 64, chr := 32, switches })) [(addr, v)]
#guard (prgBanks (nines 0x8104 3) 16, prgBanks (nines 0xa104 3) 16) == ([2, 2, 2, 2], [2, 2, 3, 3])
#guard ((chrBanks (nines 0xa104 3)).head?, (chrBanks (nines 0x8c00 7)).head?) == (some 0, some 24)
#guard (cpuAt (nines 0x8020 0 2) 0xc000, cpuAt (nines 0x8120 0 2) 0xc000,
  cpuAt (nines 0x8010 0 2) 0xc000) ==
  (none, some (.prg, 0), some (.prg, 0))

-- 415
#guard cpuAt (writes (plug 415 (image := ramOnly 128)) [(0x8000, 0x15)]) 0x6000 == some (.prg, 40)
#guard prgBanks (writes (plug 415 (image := ramOnly 128)) [(0x8000, 0x15)]) 32 == [3, 3, 3, 3]
#guard namePages (writes (plug 415 (image := ramOnly 128)) [(0x8000, 0x15)]) == horizontal

/-! ## Cartridges of Super Mario Bros. 2 -/

-- The scrambled bank table of the page.
private def scrambled : List Nat := [4, 3, 5, 3, 6, 3, 7, 3]
#guard (List.range 8).map (fun v ↦ (prgBanks (writes (plug 368) [(0x4022, v.toUInt8)]))[2]!) ==
  scrambled
#guard (prgBanks (plug 368), cpuAt (plug 368) 0x6000) == ([1, 0, 4, 8], some (.prg, 16))
#guard (byteAt (writes (plug 368) [(0x4122, 0xff)]) 0x4122, byteAt (writes (plug 368) [(0x4122,
  4)]) 0x4122) ==
  (0xbf, 0x8e)
#guard byteAt (writes (plug 368) [(0x4123, 0xff)]) 0x4122 == 0x8a
#guard cyclesToIrq (writes (plug 368) [(0x4122, 1)]) == some 4096
#guard cyclesToIrq (writes (plug 368) [(0x4122, 1), (0x4122, 0)]) 5000 == none

-- 357: both switches off select the disk game.
#guard (prgBanks (dips 357 0), cpuAt (dips 357 0) 0x5000, cpuAt (dips 357 0) 0x6000) ==
  ([1, 0, 4, 10], some (.prg, 64), some (.prg, 16))
#guard prgBanks (writes (dips 357 0) [(0x4120, 1)]) == [1, 0, 4, 8]
#guard cyclesToIrq (writes (dips 357 0) [(0x4122, 1)]) == some 4096
#guard cyclesToIrq (writes (dips 357 2) [(0x4122, 1)]) 5000 == none
#guard (prgBanks (writes (dips 357 2) [(0x8000, 3)]) 16, cpuAt (dips 357 2) 0x6000) ==
  ([19, 19, 23, 23], none)
#guard (namePages (dips 357 2), namePages (dips 357 3)) == (vertical, horizontal)

-- 369: one value for each game, and mapper 40 with its own timer.
private def party (v : UInt8) (more : List (Nat × UInt8) := []) :=
  writes (plug 369 (image := { prg := 512, chr := 512 })) ((0x4100, v) :: more)
#guard (prgBanks (party 0), prgBanks (party 1)) == ([0, 1, 2, 3], [4, 5, 6, 7])
#guard (prgBanks (party 0x13 [(0xe000, 3)]), cpuAt (party 0x13) 0x6000) ==
  ([12, 13, 11, 15], some (.prg, 112))
#guard (prgBanks (party 0x37 (mmc3Banks 0x12 3 0 0)),
  prgBanks (party 0xff (mmc3Banks 0x12 3 0 0))) ==
  ([18, 19, 30, 31], [50, 35, 62, 63])
#guard [0, 1, 0x13, 0x37, 0xff].map (fun v ↦ (chrBanks (party v)).head?) ==
  [some 0, some 8, some 24, some 128, some 256]
#guard cyclesToIrq (party 0x13 [(0xa000, 0)]) == some 4096
#guard cyclesToIrq (party 0x13 [(0xa000, 0), (0x8000, 0)]) 5000 == none
#guard [0, 0x37].map (fun v ↦ cyclesToIrq (party v [(0xa000, 0)]) 5000) == [none, none]

-- 416: the N-32 game, then each size of NROM.
private def four (v : UInt8) := writes (plug 416) [(0x8000, v), (0x4020, 3)]
#guard (prgBanks (four 0), cpuAt (four 0) 0x6000) == ([0, 1, 5, 3], some (.prg, 56))
#guard (prgBanks (four 0x28), prgBanks (four 0x68), prgBanks (four 0x88)) ==
  ([10, 10, 10, 10], [10, 11, 10, 11], [12, 13, 14, 15])
#guard ((chrBanks (four 0x0e)).head?, namePages (four 0x0e), namePages (four 0x0a)) ==
  (some 24, horizontal, vertical)
#guard cyclesToIrq (writes (plug 416) [(0x4120, 1)]) == some 4096

/-! ## Single games -/

-- 417: 10 bits for Batman and 12 for RoboCop.
private def fine (sub : Nat) (more : List (Nat × UInt8)) := writes (plug 417 sub) more
#guard prgBanks (fine 0 [(0x8000, 4), (0x8001, 5), (0x8002, 6), (0x8003, 7)]) == [4, 5, 6, 31]
#guard chrBanks (fine 0 [(0x8010, 9), (0x8013, 8), (0x8020, 7), (0xff8f, 1), (0x8023, 6)]) ==
  [9, 0, 0, 8, 7, 0, 0, 6]
#guard namePages (fine 0 [(0x8051, 1), (0x8052, 2), (0x8053, 3)]) == [0, 1, 0, 1]
#guard namePages (fine 1 [(0x8011, 0x80), (0x8012, 0x7f), (0x8053, 3)]) == [0, 1, 0, 0]
#guard (cyclesToIrq (fine 0 [(0x8030, 0)]), cyclesToIrq (fine 1 [(0x8030, 0)])) ==
  (some 1024, some 4096)
#guard cyclesToIrq (fine 0 [(0x8030, 0), (0x8040, 0)]) 5000 == none

-- 418: writes at odd addresses carry data, and register 5 turns the name tables.
private def star := writes (plug 418 (image :=
  ramOnly 128)) [(0x8000, 6), (0x8fff, 4), (0x8000, 5), (0x9fff, 0xf)]
#guard (prgBanks star, namePages star) == ([4, 1, 14, 15], horizontal)
#guard namePages (writes star [(0xbfff, 7), (0x9fff, 0xe)]) == vertical

/-! ## MMC3 clones

Registers 6, 7, 0 and 2 hold $1B, $2D, $E4 and $57 unless a test says otherwise. The
clone alone then shows 8 KiB banks 27, 45, 62 and 63 and 1 KiB banks 228 and 87. -/

private def chipSet : Image := { prg := 2048, chr := 2048, chrRam := 8, work := 0 }
private def clone (mapper : Nat) (outer : List (Nat × UInt8)) (image : Image := chipSet) : State :=
  writes (plug mapper (image := image)) ((0xa001, 0x80) :: outer ++ mmc3Banks 0x1b 0x2d 0xe4 0x57)
/-- All four program banks and the pattern banks at $0000 and $1000. -/
private def seen (s : State) : List Nat × List Nat :=
  (prgBanks s, [(chrBanks s)[0]!, (chrBanks s)[4]!])
private def patternRam (s : State) : Bool := (ppuAt s 0x1400) == some (.chrRam, 5)

-- 344: both ways for line A17, NROM mode, the gate at $A001 and the solder pad.
#guard seen (clone 344 [(0x6003, 0)]) == ([59, 61, 62, 63], [484, 471])
#guard seen (clone 344 [(0x6001, 0)]) == ([27, 29, 30, 31], [228, 87])
#guard prgBanks (clone 344 [(0x6006, 0)]) == [42, 43, 42, 43]
#guard prgBanks (writes (plug 344 (image := chipSet)) [(0xa001, 0), (0x6006, 0)]) == [0, 1, 14, 15]
#guard [0, 1].map (fun pad ↦
  cpuAt (clone 344 [(0x6008, 0)] { chipSet with switches := pad }) 0xe000) ==
    [some (.prg, 120), none]

-- 345: AxROM and MMC3 games.
#guard (prgBanks (clone 345 [(0x6000, 0xb2)]), namePages (clone 345 [(0x6000, 0xb2)])) ==
  ([40, 41, 42, 43], [1, 1, 1, 1])
#guard (prgBanks (clone 345 [(0x6000, 0x84)]), namePages (clone 345 [(0x6000, 0x84)])) ==
  ([43, 45, 46, 47], horizontal)
-- A protected RAM port also protects the register.
#guard prgBanks (clone 345 [(0xa001, 0xc0), (0x6000, 0x84)]) == [0, 1, 2, 3]

-- 348: the last game clears or sets bit 1 of the bank in each half.
#guard seen (clone 348 [(0x6800, 8)]) == ([43, 45, 46, 47], [356, 343])
#guard prgBanks (clone 348 [(0x6800, 12)]) == [57, 61, 59, 63]

-- 353: what pattern line A17 does in each game.
private def family (game : Nat) (r0 : UInt8) :=
  writes (clone 353 [(0x8080 + game * 0x2000, 0)]) [(0x8000, 0), (0x8001, r0)]
#guard (prgBanks (family 0 0xe4), namePages (family 0 0xe4)) == ([27, 13, 30, 31], [1, 1, 0, 0])
#guard (prgBanks (family 1 0xe4), namePages (family 1 0xe4)) == ([59, 45, 62, 63], vertical)
#guard (prgBanks (family 2 0xe4), prgBanks (family 2 0x64)) ==
  ([91, 93, 94, 95], [75, 77, 78, 79])
-- Bank $E4 has line A17 high and shows RAM. Bank $57 at $1000 has it low and shows ROM.
#guard [0, 0x400, 0x1000].map (ppuAt (family 2 0xe4)) ==
  [some (.chrRam, 0), some (.chrRam, 1), some (.chr, 343)]
#guard ppuAt (family 1 0xe4) 0 == some (.chr, 228)
#guard (prgBanks (family 3 0xe4), prgBanks (family 3 0x64)) ==
  ([123, 109, 126, 127], [107, 109, 126, 127])
#guard (chrBanks (family 2 0x64))[0]! == 356
-- $8081 belongs to the clone alone.
#guard prgBanks (writes (family 0 0) [(0xa081, 0)]) == [27, 13, 30, 31]
#guard prgBanks (afterReset (family 1 0)) == [27, 13, 30, 31]

-- 356, 372, 373, 401 and 410: the GA23C. Writes at $6000 take turns.
private def turns (a b c d : UInt8) : List (Nat × UInt8) :=
  [(0x6000, a), (0x6000, b), (0x6000, c), (0x6000, d)]
#guard seen (clone 356 (turns 0x80 0x50 0x3e 0x30)) == ([91, 93, 94, 95], [484, 471])
#guard (patternRam (clone 356 (turns 0 0 0x2f 0)), patternRam (clone 356 (turns 0 0 0x0f 0))) ==
  (false, true)
-- Bit 6 shows four name tables on the cartridge, whatever the header says.
#guard [0x2000, 0x2400, 0x2800, 0x2c00].map (ppuAt (clone 356 (turns 0 0 0x6f 0))) ==
  (List.range 4).map fun i ↦ some (.inner, i)
#guard namePages (clone 356 (turns 0 0 0x2f 0)) == horizontal
-- The clone owns all its pattern lines until the first write to $6000.
#guard (seen (clone 372 [])).2 == [228, 87]
-- A mask of 9 passes two lines. Bit 6 locks until reset, and $6001 clears open registers.
#guard (seen (clone 372 (turns 0x40 0 0x09 0))).2 == [64, 67]
#guard prgBanks (clone 372 (turns 0 0x40 0x0f 0x70 ++ turns 0 0 0 0)) == [75, 77, 78, 79]
#guard prgBanks (clone 372 (turns 0 0x40 0x0f 0x30 ++ [(0x6001, 0)])) == [27, 45, 62, 63]
#guard prgBanks (clone 372 (turns 0 0x40 0x0f 0x70)).softReset == [27, 45, 62, 63]
#guard prgBanks (clone 372 (turns 0 0 0x4f 0) { chipSet with prg := 8192 }) == [283, 301, 318, 319]
#guard (patternRam (clone 372 (turns 0 0 0x2f 0)), patternRam (clone 372 (turns 0 0 0x0f 0))) ==
  (true, false)
#guard prgBanks (clone 373 (turns 0 0x40 0x2f 0x30)) == [73, 77, 75, 79]
#guard prgBanks (clone 373 (turns 0 0x40 0x0f 0x30)) == [75, 77, 78, 79]
#guard ([0, 1, 2, 3] : List UInt32).map (fun pads ↦ (prgBanks (clone 401 (turns 0 0x40 0x4f 0x10)
  { chipSet with switches := pads }))[0]!) == [75, 107, 11, 43]
#guard [0, 4].map (fun pads ↦
  cpuAt (clone 401 (turns 0 0x80 0x0f 0) { chipSet with switches := pads }) 0xe000) ==
    [some (.prg, 248), none]
#guard (patternRam (clone 410 (turns 0 0 0x4f 0)), patternRam (clone 410 (turns 0 0 0x3f 0))) ==
  (true, false)
#guard (seen (clone 410 (turns 0 0 0x3f 0))).2 == [996, 855]

-- 361, 364, 366, 367, 376 and 377.
#guard seen (clone 361 [(0xa001, 0), (0x7000, 0x50)]) == ([91, 93, 94, 95], [740, 727])
#guard seen (clone 361 [(0x6000, 0x50)]) == ([11, 13, 14, 15], [100, 87])
#guard seen (clone 364 [(0x6000, 0x50)]) == ([59, 45, 62, 63], [484, 343])
#guard seen (clone 364 [(0x7fff, 0x20)]) == ([11, 13, 14, 15], [100, 87])
#guard seen (clone 366 [(0x6830, 0)]) == ([59, 61, 62, 63], [484, 471])
#guard prgBanks (clone 366 [(0x68b0, 0), (0x6810, 0)]) == [59, 61, 62, 63]
#guard prgBanks (clone 366 [(0x6830, 0), (0x6810, 0)]) == [27, 29, 30, 31]
#guard [0, 1, 2, 3].map (fun game ↦ seen (clone 367 [(0x6000 + game, 0)])) ==
  [([27, 13, 30, 31], [228, 87]), ([27, 29, 30, 31], [228, 215]),
   ([43, 45, 46, 47], [356, 343]), ([59, 61, 62, 63], [484, 471])]
#guard prgBanks (clone 367 [(0x6001, 0)] { chipSet with switches := 1 }) == [59, 61, 62, 63]
#guard seen (clone 376 [(0x7000, 0x40), (0x7001, 1)]) == ([59, 61, 62, 63], [484, 471])
#guard prgBanks (clone 376 [(0x7000, 0xc5)]) == [26, 27, 26, 27]
#guard prgBanks (clone 376 [(0x7000, 0xe5)]) == [24, 25, 26, 27]
#guard seen (clone 377 [(0x6000, 0x22)]) == ([91, 93, 94, 95], [740, 727])

-- 370: sizes, name tables and the menu pad.
private def mario (addr : Nat) (pad : UInt32 := 0) :=
  clone 370 [(0x5000 + addr, 0)] { chipSet with switches := pad }
#guard seen (mario 0x1a) == ([59, 61, 62, 63], [356, 343])
#guard seen (mario 0x26) == ([91, 77, 94, 95], [996, 855])
#guard (namePages (mario 1), namePages (mario 2)) == ([1, 1, 0, 0], horizontal)
#guard [0, 1].map (fun pad ↦ byteAt (mario 0 pad) 0x5abc 0x55) == [0x55, 0xd5]

-- 383: each setting of the logic chip, and the read that moves line A16.
private def soccer (more : List Nat) :=
  let s := writes (plug 383 (image := { prg := 512, chr := 512 })) (mmc3Banks 0x0a 0x05 0xe4 0x57)
  writes s (more.map (·, 0))
#guard prgBanks (soccer [0x8100]) == [2, 1, 2, 3]
#guard prgBanks (soccer [0xa100]) == [6, 5, 6, 7]
#guard seen (soccer [0x8110]) == ([26, 21, 30, 31], [228, 215])
#guard prgBanks (soccer [0x8130]) == [62, 63, 58, 53]
#guard (cpuAt (soccer [0x8130]) 0x6000, cpuAt (soccer [0x8110]) 0x6000) == (some (.prg, 472), none)
#guard prgBanks (soccer [0x8030]) == [2, 1, 2, 3]
-- Register 6 has bit 3 set and register 7 does not.
#guard [0x8000, 0xa000, 0xc000].map (fun a ↦ prgBanks ((soccer [0x8100]).cpuFetch a 0).2) ==
  [[10, 13, 14, 15], [2, 1, 2, 3], [2, 1, 2, 3]]
#guard prgBanks ((soccer [0x8110]).cpuFetch 0x8000 0).2 == [26, 21, 30, 31]
-- The read that moves the line returns the byte of the new bank, here 8 KiB bank 10.
#guard byteAt (soccer [0x8100]) 0x8000 == 80

-- 391: sizes, GNROM modes and the lock.
#guard seen (clone 391 [(0x6100, 0x52)]) == ([59, 45, 62, 63], [484, 471])
#guard prgBanks (clone 391 [(0x6000, 0x0b)]) == [59, 61, 62, 63]
#guard prgBanks (clone 391 [(0x6000, 0x28)]) == [11, 13, 11, 13]
#guard prgBanks (clone 391 [(0x6000, 0x2c)]) == [9, 13, 11, 15]
#guard prgBanks (clone 391 [(0x6000, 0x8b), (0x6000, 0)]) == [59, 61, 62, 63]

-- 392: the menu sits after 1 MiB of games.
private def eightGames (v : List (Nat × UInt8)) :=
  clone 392 v { prg := 1056, chr := 1024, chrRam := 8 }
#guard (prgBanks (eightGames []), patternRam (eightGames [])) == ([128, 129, 130, 131], true)
#guard seen (eightGames [(0x6000, 0x13), (0x6000, 5)]) == ([59, 61, 62, 63], [484, 471])

-- 393: three kinds of program banks. The clone keeps line A17 of the patterns.
#guard seen (clone 393 [(0x6003, 0)]) == ([59, 61, 62, 63], [996, 855])
#guard prgBanks (clone 393 [(0x6023, 0)]) == [56, 57, 58, 59]
#guard prgBanks (writes (clone 393 [(0x603b, 0)]) [(0xc000, 5)]) == [58, 59, 62, 63]
#guard (patternRam (clone 393 [(0x603b, 0)]), patternRam (clone 393 [(0x6033, 0)])) == (true, false)

-- 395: two registers behind one address line.
#guard seen (clone 395 [(0x6000, 0x18), (0x6010, 0x49)]) == ([187, 189, 190, 191], [356, 343])
#guard seen (clone 395 [(0x6000, 0x10), (0x6010, 0x20)]) == ([59, 45, 62, 63], [1508, 1367])
#guard prgBanks (clone 395 [(0x6010, 0x89), (0x6000, 0x18), (0x6010, 0)]) == [27, 29, 30, 31]

-- 411: bits 2 and 3 cross over in NROM mode.
#guard seen (clone 411 []) == ([27, 13, 30, 31], [228, 87])
#guard prgBanks (clone 411 [(0x5ff1, 0x48), (0x5ff0, 0x45)]) == [58, 59, 58, 59]
#guard prgBanks (clone 411 [(0x5ff1, 0x00), (0x5ff0, 0x4a)]) == [4, 5, 6, 7]
#guard (seen (clone 411 [(0x5ff1, 0x04), (0x5ff0, 0x10)])).2 == [484, 471]

-- 412: three registers and the gate.
#guard seen (clone 412 [(0x6001, 0xfe)]) == ([59, 61, 62, 63], [484, 471])
#guard seen (clone 412 [(0x6001, 0x00)]) == ([27, 45, 62, 63], [228, 87])
#guard prgBanks (clone 412 [(0x6001, 0x53), (0x6001, 0x12)]) == [27, 29, 30, 31]
#guard seen (clone 412 [(0x6000, 0x14), (0x6002, 0x5a)]) == ([22, 23, 22, 23], [40, 44])
#guard prgBanks (clone 412 [(0x6002, 0x56)]) == [20, 21, 22, 23]
#guard prgBanks (clone 412 [(0xa001, 0), (0x6002, 0x56)]) == [27, 45, 62, 63]

-- 406: the wires of each cartridge, then a flash chip that erases and programs.
private def zero (sub : Nat) (more : List (Nat × UInt8)) := writes (plug 406 sub { prg :=
  512 }) more
#guard prgBanks (zero 0 [(0x8000, 6), (0x8002, 5), (0x8001, 7), (0x8003, 9)]) == [5, 9, 62, 63]
#guard prgBanks (zero 1 [(0xe000, 6), (0xe001, 5), (0x8000, 7), (0x8001, 9)]) == [5, 1, 62, 63]
private def unlock (command : UInt8) : List (Nat × UInt8) :=
  [(0xd555, 0xaa), (0xaaaa, 0x55), (0xd555, command)]
#guard [0, 1].map (fun sub ↦ [0x8000, 0x8001, 0x8002].map (byteAt (zero sub (unlock 0x90)))) ==
  [[0xc2, 0xa4, 0], [1, 0xa4, 0]]
#guard byteAt (zero 0 (unlock 0x90 ++ [(0xe000, 0xf0)])) 0xe000 == 0xf8
#guard byteAt (zero 0 [(0xd555, 0xaa), (0xaaaa, 0x54), (0xd555, 0x90)]) 0xe000 == 0xf8
-- $E000 lies in the last of eight sectors, which starts at KiB 448. Writes clear bits.
private def saved := zero 0 (unlock 0xa0 ++ [(0xe000, 0x8f)])
#guard byteAt saved 0xe000 == 0x88
#guard byteAt (writes saved [(0xe000, 0)]) 0xe000 == 0x88
private def erased := zero 0 (unlock 0x80 ++ [(0xd555, 0xaa), (0xaaaa, 0x55), (0xe000, 0x30)])
#guard [0x6ffff, 0x70000, 0x7ffff].map (erased.prg[·]!) == [191, 255, 255]
#guard byteAt (writes erased (unlock 0xa0 ++ [(0xe000, 0x12)])) 0xe000 == 0x12

/-! ## VRC4 clones -/

-- 362: 9 pattern bits, of which the top two move the program. $F003 only acknowledges.
private def konami (a1 a0 : Nat) (image : Image) (mapper : Nat) (more : List (Nat × UInt8)) :=
  writes (plug mapper (image := image)) ([(0x8000, 0x13), (0xa000, 0x15), (0xb000, 9),
  (0xb000 + a0, 0x13),
    (0xd000 + a1, 4), (0xd000 + a1 + a0, 6)] ++ more)
#guard prgBanks (konami 2 1 { prg := 512, chr := 512 } 362 []) == [35, 37, 46, 47]
#guard prgBanks (konami 2 1 { prg := 512, chr := 512 } 362 [(0x9002, 2)]) == [46, 37, 35, 47]
#guard [0, 5].map ((chrBanks (konami 2 1 { prg := 512, chr := 512 } 362 []))[·]!) == [313, 100]
private def timer (mapper : Nat) (ports : List Nat) (latch control : UInt8) : List (Nat × UInt8) :=
  [(0xf000 + ports[0]!, latch &&& 15), (0xf000 + ports[1]!, latch >>> 4),
  (0xf000 + ports[2]!, control)]
    |>.map fun (a, v) ↦ (if mapper == 398 then a ||| 0x40 else a, v)
-- One line has 114 cycles, and the third line in a row 113.
#guard [0xff, 0xfe, 0xfd].map (fun latch ↦
  cyclesToIrq (writes (plug 362) (timer 362 [0, 1, 2] latch 2))) ==
  [some 114, some 228, some 341]
#guard cyclesToIrq (writes (plug 362) (timer 362 [0, 1, 2] 0xf0 6)) == some 16
#guard cyclesToIrq (writes (plug 362) (timer 362 [0, 1, 2] 0xf0 4)) 5000 == none
private def again (mapper ack : Nat) (ports : List Nat) : Option Nat :=
  let s := writes (plug mapper) (timer mapper ports 0xf0 7)
  let s := writes ((List.range 16).foldl (fun s _ ↦ s.tick) s) [(ack, 0)]
  cyclesToIrq s 5000
#guard (again 362 0xf003 [0, 1, 2], again 384 0xf00c [0, 4, 8], again 398 0xf0c3 [0, 1, 2]) ==
  (some 16, some 16, some 16)
-- With only the enable bit, a full VRC4 stops after its acknowledgment. This clone does not.
private def once (mapper ack : Nat) (ports : List Nat) : Option Nat :=
  let s := writes (plug mapper) (timer mapper ports 0xf0 6)
  cyclesToIrq (writes ((List.range 16).foldl (fun s _ ↦ s.tick) s) [(ack, 0)]) 5000
#guard (once 362 0xf003 [0, 1, 2], once 384 0xf00c [0, 4, 8]) == (some 16, none)

-- 384: lines A2 and A3, 2 KiB of RAM twice, and a register over the second copy.
private def crisis (more : List (Nat × UInt8)) :=
  konami 8 4 { prg := 1024, chr := 1024, work := 2 } 384 ((0x9008, 1) :: more)
#guard (prgBanks (crisis [(0x6800, 2)]), [0, 5].map ((chrBanks (crisis [(0x6800, 2)]))[·]!)) ==
  ([35, 37, 46, 47], [313, 356])
#guard prgBanks (crisis [(0x6fff, 0x0a), (0x6800, 1)]) == [35, 37, 46, 47]
#guard prgBanks (crisis [(0x6000, 2)]) == [3, 5, 14, 15]
#guard [0x6000, 0x6800, 0x7000].map (byteAt (crisis [(0x6000, 7)])) == [7, 7, 0xa5]
#guard cpuAt (crisis [(0x9008, 0)]) 0x6000 == none

-- 398: the address of a write chooses World Hero or a CNROM game.
private def hero (more : List (Nat × UInt8)) :=
  writes (plug 398 (image := { prg := 256, chr := 640 }))
    ([(0x8000, 0x13), (0xa000, 0x15), (0xb000, 9), (0xb001, 0x13)] ++ more)
#guard (prgBanks (hero []), (chrBanks (hero []))[0]!) == ([3, 5, 14, 15], 313)
#guard (prgBanks (plug 398), prgBanks (hero [(0x80c1, 0)])) == ([24, 25, 26, 27], [24, 25, 26, 27])
#guard prgBanks (hero [(0xb080, 6)]) == [20, 21, 22, 23]
#guard (chrBanks (hero [(0x80c1, 0)]))[0]! == 584

-- The header can wire four screens, as on any other VRC4 board.
#guard [362, 384, 398].all fun m ↦ namePages (plug m 0 { fourScreen := true }) == [0, 1, 2, 3]

/-! ## MMC1 clones -/

private def serial (addr : Nat) (v : UInt8) : List (Nat × UInt8) :=
  (List.range 5).map fun i ↦ (addr, v >>> i.toUInt8)
private def mmc1Banks : List (Nat × UInt8) :=
  serial 0x8000 0x1f ++ serial 0xa000 0x13 ++ serial 0xc000 0x05 ++ serial 0xe000 0x0a

-- 374: reset adds 128 KiB to both chips.
private def chop (resets : Nat) :=
  writes (resets.repeat afterReset (plug 374 (image := { prg := 512, chr := 512 }))) mmc1Banks
#guard (prgBanks (chop 0) 16, [0, 4].map ((chrBanks (chop 0))[·]!)) == ([2, 2, 7, 7], [76, 20])
#guard (prgBanks (chop 3) 16, [0, 4].map ((chrBanks (chop 3))[·]!)) ==
  ([26, 26, 31, 31], [460, 404])
#guard prgBanks (chop 4) 16 == [2, 2, 7, 7]
#guard namePages (chop 0) == horizontal
-- Each pair of mirroring bits, then 32 KiB mode and the switchable upper half.
#guard [0, 1, 2, 3].map (fun m ↦ namePages (writes (plug 374) (serial 0x8000 m))) ==
  [[0, 0, 0, 0], [1, 1, 1, 1], vertical, horizontal]
#guard [0x03, 0x0b].map (fun m ↦ prgBanks (writes (chop 0) (serial 0x8000 m)) 16) ==
  [[2, 2, 3, 3], [0, 0, 2, 2]]
-- Bit 7 drops the bits so far. A second write on the next cycle does not count.
#guard prgBanks (writes (chop 0) ([(0xe000, 1), (0xe000, 0x80)] ++ serial 0xe000 4)) 16 ==
  [4, 4, 7, 7]
private def rushed := (serial 0xe000 4).zipIdx.foldl (fun s ((a, v), i) ↦
  (s.cpuWrite a v (1000 + 8 * i).toUInt32).cpuWrite a 1 (1001 + 8 * i).toUInt32) (chop 0)
#guard prgBanks rushed 16 == [4, 4, 7, 7]

-- 404: line A17 from the register or from the chip, and the lock.
private def hik8 (more : List (Nat × UInt8)) := writes (plug 404 (image := big)) (more ++ mmc1Banks)
#guard (prgBanks (hik8 [(0x6000, 0x45)]) 16, (chrBanks (hik8 [(0x6000, 0x45)]))[0]!) ==
  ([42, 42, 47, 47], 716)
#guard prgBanks (hik8 [(0x6000, 0x04)]) 16 == [42, 42, 47, 47]
#guard prgBanks (hik8 [(0x6000, 0x02)]) 16 == [26, 26, 31, 31]
#guard prgBanks (hik8 [(0x7fff, 0xc5), (0x6000, 0)]) 16 == [42, 42, 47, 47]

/-! ## J.Y. Company's chip -/

private def jyBanks : List (Nat × UInt8) :=
  [(0x8000, 0x21), (0x8001, 0x22), (0x8002, 0x23), (0x8003, 0x24)] ++
  (List.range 8).flatMap fun i ↦ [(0x9000 + i, (0x10 + i).toUInt8), (0xa000 + i, 1)]
private def jy (mapper : Nat) (mode outer : UInt8) (more : List (Nat × UInt8) := [])
    (sub : Nat := 0) :=
  writes (plug mapper sub chipSet) (jyBanks ++ [(0xd000, mode), (0xd003, outer)] ++ more)

-- Program banks of every size. Mode 3 reverses seven bits, so $24 becomes $12.
#guard [0x00, 0x04, 0x01, 0x05, 0x02, 0x06, 0x03, 0x07].map (fun mode ↦ prgBanks (jy 386 mode 0)) ==
  [[28, 29, 30, 31], [16, 17, 18, 19], [4, 5, 30, 31], [4, 5, 8, 9],
   [1, 2, 3, 31], [1, 2, 3, 4], [2, 2, 2, 31], [2, 2, 2, 18]]
#guard [0x80, 0x81, 0x82].map (fun mode ↦ cpuAt (jy 386 mode 0) 0x6000) ==
  [some (.prg, 152), some (.prg, 72), some (.prg, 32)]
-- Pattern banks of 8, 4, 2 and 1 KiB, with 512 KiB to choose from.
#guard [0x00, 0x08, 0x10, 0x18].map (fun mode ↦ chrBanks (jy 386 mode 0x20)) ==
  [(List.range 8).map (128 + ·), [64, 65, 66, 67, 80, 81, 82, 83],
   [32, 33, 36, 37, 40, 41, 44, 45], (List.range 8).map (272 + ·)]
-- A latch in 4 KiB mode follows tiles $FD and $FE of each table.
private def latchedTiles (reads : List Nat) :=
  chrBanks (reads.foldl (fun s a ↦ (s.ppuFetch a).2) (jy 386 0x08 0xa0))
#guard latchedTiles [0x0fe8] == [72, 73, 74, 75, 80, 81, 82, 83]
#guard latchedTiles [0x1fef, 0x0fe8, 0x0fd8] == [64, 65, 66, 67, 88, 89, 90, 91]
#guard latchedTiles [0x0fe0, 0x1ff0] == [64, 65, 66, 67, 80, 81, 82, 83]

-- The outer bits of each board.
#guard [358, 363, 386, 388, 397].map (fun m ↦ prgBanks (jy m 2 0x0a)) ==
  [[33, 34, 35, 63], [33, 34, 35, 63], [97, 98, 99, 127], [65, 66, 67, 95], [33, 34, 35, 63]]
#guard prgBanks (jy 387 2 0x0a) == [49, 50, 51, 63]
#guard [358, 386, 387, 388, 397].map (fun m ↦ (chrBanks (jy m 0x18 0x05))[0]!) ==
  [784, 784, 784, 272, 656]
#guard [358, 386, 387, 388].map (fun m ↦ (chrBanks (jy m 0x18 0x26))[0]!) == [784, 784, 784, 784]

-- Name tables: four arrangements, single pages, then banks of the pattern ROM.
#guard [0, 1, 2, 3].map (fun m ↦ namePages (jy 386 0 0 [(0xd001, m)])) ==
  [vertical, horizontal, [0, 0, 0, 0], [1, 1, 1, 1]]
private def walls : List (Nat × UInt8) :=
  [(0xb000, 1), (0xb001, 0x80), (0xb002, 0x81), (0xb003, 0), (0xb005, 1)]
#guard namePages (jy 386 0 0 ((0xd001, 8) :: walls)) == [1, 0, 1, 0]
#guard [0x2000, 0x2400, 0x2800, 0x2c00].map (ppuAt (jy 386 0x20 0x20 walls)) ==
  [some (.names, 1), some (.chr, 384), some (.chr, 129), some (.names, 0)]
#guard ppuAt (jy 386 0x20 0x20 ((0xd002, 0x80) :: walls)) 0x2000 == some (.chr, 1)
#guard ppuAt (jy 386 0x60 0x20 walls) 0x2000 == some (.chr, 1)
-- 388 blocks both.
#guard namePages (jy 388 0x20 0x20 ((0xd001, 8) :: walls)) == vertical

-- The counter: source, direction, the short prescaler and the exclusive or.
private def jyTimer (mode prescaler count : UInt8) (xor : UInt8 := 0) : List (Nat × UInt8) :=
  [(0xc001, mode), (0xc006, xor), (0xc004, prescaler), (0xc005, count), (0xc000, 1)]
#guard [(0x40, 0, 0xff), (0x44, 0, 0xff), (0x80, 0, 0), (0x84, 0, 1), (0x44, 6, 0xfe),
  (0x00, 0, 0xff)].map (fun (m, p, c) ↦
  cyclesToIrq (jy 386 0 0 (jyTimer m p c)) 2000) ==
  [some 256, some 8, some 1, some 9, some 10, none]
#guard cyclesToIrq (jy 386 0 0 (jyTimer 0x44 0x55 0xaa 0x55)) 2000 == some 8
#guard [(0xc002, 1), (0xc000, 0)].map (fun stop ↦
  cyclesToIrq (jy 386 0 0 (jyTimer 0x44 0 0xff ++ [stop])) 2000) == [none, none]
#guard cyclesToIrq (jy 386 0 0 (jyTimer 0x44 0 0xff ++ [(0xc002, 0), (0xc803, 0)])) 2000 == some 8
-- Source 1 counts every rise of A12 and source 2 every read.
private def rises (source : UInt8) (n : Nat) : Bool :=
  ((List.range n).foldl (fun s i ↦ (s.observe 0 (4 * i)).observe 0x1000 (4 * i + 2)) (jy 386 0 0
  (jyTimer (0x44 ||| source) 0 0xff))).irq
private def fetches (source : UInt8) (n : Nat) : Bool :=
  ((List.range n).foldl (fun s i ↦ (s.ppuFetch i).2) (jy 386 0 0 (jyTimer (0x44 ||| source) 0
  0xff))).irq
#guard ([7, 8].map (rises 1), rises 2 8, [7, 8].map (fetches 2), fetches 1 8) ==
  ([false, true], false, [false, true], false)

-- Source 3 counts CPU writes, and the PPU's registers count as well.
private def stores (n : Nat) : Bool :=
  (writes (jy 386 0 0 (jyTimer 0x47 0 0xff)) (List.replicate n (0x2001, 0))).irq
#guard [7, 8].map stores == [false, true]
-- Reset clears $D000 to $D003 and stops the counter.
#guard prgBanks (jy 386 6 0x0a).softReset == [28, 29, 30, 31]
#guard cyclesToIrq (jy 386 0 0 (jyTimer 0x44 0 0xff)).softReset 2000 == none

-- The calculator and the pads.
#guard [0x5800, 0x5801, 0x5802, 0x5803, 0x5ffc].map (byteAt (jy 386 0 0 [(0x5800, 200),
  (0x5801, 100), (0x5803, 9),
  (0x5802, 7), (0x5802, 8)])) == [0x20, 0x4e, 15, 9, 0x20]
#guard byteAt (plug 386 (image := { chipSet with switches := 2 })) 0x5000 0xff == 0xbf
#guard byteAt (plug 386 (image := { chipSet with switches := 2 })) 0x5001 0xff == 0xff

-- 394: BNROM, MMC3 and the J.Y. chip, with two ways to feed pattern line A18.
private def realtecMode (sub : Nat) (mode outer : UInt8) :=
  writes (plug 394 sub chipSet) (jyBanks ++ [(0xd000, 0x1a)] ++ [(0x5009, 8)] ++
  mmc3Banks 0x1b 0x2d 0xe4 0x57 ++
    [(0x5009, mode), (0x500b, outer)])
#guard prgBanks (realtecMode 0 0x01 0x0a) == [52, 53, 54, 55]
#guard seen (realtecMode 0 0x09 0x48) == ([59, 61, 62, 63], [484, 471])
#guard seen (realtecMode 0 0x09 0x90) == ([59, 45, 62, 63], [484, 343])
-- The MMC3 also listens in BNROM mode, and a J.Y. game starts with bank 0.
#guard (chrBanks (writes (plug 394 (image := chipSet)) [(0x5009, 0), (0x8000, 2), (0x8001, 9)]))[4]! == 9
#guard (chrBanks (writes (plug 394 (image := chipSet)) [(0x5009, 0x10), (0xd000, 0x18)]))[4]! == 0
#guard (seen (realtecMode 1 0x0d 0x90)).2 == [484, 343]
#guard (seen (realtecMode 1 0x09 0x90)).2 == [228, 87]

/-! ## Chips with several faces -/

-- 351: each chip, each size of an NROM game, and programs in the pattern ROM.
private def faces (chr prg mode : UInt8) (more : List (Nat × UInt8)) :=
  writes (plug 351 (image := { prg := 512, chr := 512, chrRam := 8 }))
    ([(0x5000, chr), (0x5001, prg), (0x5002, mode)] ++ more)
#guard seen (faces 0x40 0x20 0x24 (mmc3Banks 0x1b 0x2d 0xe4 0x57)) == ([27, 29, 30, 31], [228, 215])
#guard seen (faces 0x80 0x40 0x00 (mmc3Banks 0x1b 0x0d 0xe4 0x57)) == ([59, 45, 62, 63], [484, 343])
-- Lines below the chosen size come from the chip alone. $44 is a base of 17 * 16 KiB.
#guard prgBanks (faces 0 0x44 0x00 (mmc3Banks 0x1b 0x0d 0xe4 0x57)) == [59, 45, 62, 63]
#guard (prgBanks (faces 0x02 0x40 0x04 mmc1Banks) 16,
  (chrBanks (faces 0x02 0x40 0x04 mmc1Banks))[4]!) == ([18, 18, 23, 23], 20)
#guard prgBanks (faces 0x03 0x40 0x00 [(0x8000, 3), (0xa000, 5), (0x9008, 2)]) == [62, 37, 35, 63]
#guard [0xb004, 0xb808].map (fun high ↦
  (chrBanks (faces 0x03 0 0 [(0xb000, 4), (high, 1)]))[0]!) == [20, 20]
#guard [0xb008, 0xb804].map (fun other ↦
  (chrBanks (faces 0x03 0 0 [(0xb000, 4), (other, 1)]))[1]!) == [1, 1]
#guard [0x10, 0x14, 0x18].map (fun m ↦ prgBanks (faces 0 0x2a m [])) ==
  [[20, 21, 22, 23], [20, 21, 20, 21], [21, 21, 21, 21]]
#guard chrBanks (faces 0x14 0 0x50 (mmc3Banks 0 0 9 9)) == [40, 41, 42, 43, 44, 45, 46, 47]
#guard (patternRam (faces 0 0 1 []), cpuAt (faces 0 0x88 0x15 []) 0x8000,
  cpuAt (faces 0 0x88 0x14 []) 0x8000) ==
  (true, some (.chr, 32), some (.prg, 32))
#guard [(0x10, 8), (0x10, 0), (0x00, 0)].map (fun (m, v) ↦ namePages (faces 0 0 m [(0x4025, v)])) ==
  [horizontal, vertical, horizontal]

-- 359: masks, mirroring and both counters.
private def superBoy (size base : UInt8) (more : List (Nat × UInt8) := []) :=
  writes (plug 359 (image := { prg := 512, chr := 512 }))
    ([(0x8000, 0x1b), (0x8001, 0x2d), (0x8002, 0x16), (0x8003, 0x07), (0x9000, base),
      (0x9001, size), (0x9003, 1), (0xa003, 0xe4), (0xb001, 0x57)] ++ more)
#guard [0, 1, 3].map (fun size ↦ prgBanks (superBoy size 0x10)) ==
  [[59, 45, 54, 63], [59, 45, 54, 63], [43, 45, 38, 47]]
#guard cpuAt (superBoy 3 0x10) 0x6000 == some (.prg, 312)
#guard [3, 5].map ((chrBanks (superBoy 0 0))[·]!) == [228, 215]
#guard ([0, 0x40] : List UInt8).map (fun size ↦
  (chrBanks (superBoy size 0 [(0x9003, 2)]))[3]!) == [356, 484]
#guard [0, 1, 2, 3].map (fun m ↦ namePages (superBoy 0 0 [(0x9002, m)])) ==
  [vertical, horizontal, [0, 0, 0, 0], [1, 1, 1, 1]]
#guard [[(0xc002, 1)], [(0xc003, 1)], [(0xc002, 1), (0xc003, 0)], [(0xc002, 4),
  (0xc001, 1)], [(0xc002, 4), (0xc003, 1)]].map
  (fun more ↦ cyclesToIrq (superBoy 0 0 ([(0xc000, 0x2c), (0xc001, 1)] ++ more)) 2000) ==
  [some 300, some 300, none, some 300, none]
#guard lines (superBoy 0 0) [(0xc002, 3), (0xc001, 2), (0xc000, 0)] == [false, false, false, true]

end Lemurs.NES.Boards.Probe
