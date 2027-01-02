import Lemurs.NES.Cartridge

/-! Synthetic cartridge images and bus transactions. No external ROMs required. -/
namespace Lemurs.NES.Cartridge.Tests

/-- Mark each 8 KiB PRG and 1 KiB CHR bank at both ends with its index. -/
private def tagged (count size : Nat) : ByteArray := Id.run do
  let mut data : ByteArray := ⟨Array.replicate (count * size) 0⟩
  for i in [:count] do
    data := data.set! (i * size) i.toUInt8
    data := data.set! ((i+1) * size - 1) i.toUInt8
  return data

private def zeros (n : Nat) : ByteArray := ⟨Array.replicate n 0⟩

private def image (prg chr flags : UInt8) : ByteArray :=
  let header : ByteArray := ⟨#[0x4e, 0x45, 0x53, 0x1a, prg, chr, flags, 0, 0, 0, 0, 0, 0, 0, 0, 0]⟩
  let trainer := if flags &&& 4 == 0 then ByteArray.empty else tagged 2 256
  header ++ trainer ++ tagged (prg.toNat * 2) 8192 ++ tagged (chr.toNat * 8) 1024

private def rejects (rom : ByteArray) : Bool :=
  match parse rom with
  | .error _ => true
  | .ok _ => false

private def refusal (rom : ByteArray) : String :=
  match parse rom with
  | .error e => e
  | .ok c => s!"loaded {c.board.name}"

private def nrom256 : ByteArray := image 2 1 0
/-- The same program and patterns under an NES 2.0 header. -/
private def nrom256v2 : ByteArray := nrom256.set! 7 8

/-! ## Refused files

Each message says what the header asks for and what the file has. -/

#guard refusal (nrom256.extract 0 15) == "expected a header of 16 bytes, found a file of 15 bytes"
#guard refusal .empty == "expected a header of 16 bytes, found a file of 0 bytes"
#guard refusal (nrom256.set! 3 0) ==
  "expected an iNES file that starts with 4e 45 53 1a, found 4e 45 53 00"
#guard refusal ("UNIF".toUTF8 ++ nrom256) == "UNIF is unsupported, so convert the file to NES 2.0"
#guard refusal (nrom256.extract 0 40975) ==
  "the header asks for 32768 bytes of PRG ROM and 8192 bytes of CHR ROM, \
   so expected 40976 bytes in the file, found 40975"
-- The header announces a trainer that is missing.
#guard refusal (nrom256.set! 6 4) ==
  "the header asks for 32768 bytes of PRG ROM and 8192 bytes of CHR ROM, \
   so expected 41488 bytes in the file, found 40976"
-- 16 bytes that ask for 2^63 * 7 bytes of program and as much for patterns.
#guard refusal ((((nrom256v2.set! 4 255).set! 5 255).set! 9 255).extract 0 16) ==
  "the header asks for 64563604257983430656 bytes of PRG ROM and 64563604257983430656 bytes of \
   CHR ROM, so expected 129127208515966861328 bytes in the file, found 16"
#guard refusal (image 0 1 0) == "the header names no PRG ROM"
-- 2^10 bytes of program, then 2^9 bytes of patterns.
#guard refusal ((nrom256v2.set! 4 40).set! 9 15) ==
  "expected a multiple of 2048 bytes of PRG ROM, found 1024"
#guard refusal ((nrom256v2.set! 5 36).set! 9 0xf0) ==
  "expected a multiple of 1024 bytes of CHR ROM, found 512"
#guard refusal ((image 2 0 0).set! 7 8) ==
  "NROM needs CHR ROM or CHR RAM, and the header names neither"
#guard refusal (nrom256.set! 7 3) ==
  "an old header names a Vs. System and a PlayChoice-10 at once"
#guard refusal ((nrom256v2.set! 7 9).set! 13 6) == "unknown Vs. System video chip 6"
#guard refusal (nrom256v2.set! 8 15) == "unsupported mapper 3840.0"
#guard refusal (nrom256v2.set! 8 0xf0) == "unsupported mapper 0.15"
#guard refusal (nrom256.set! 9 1) == "an old header asks for PAL, so name a region"
#guard [nrom256v2.set! 9 1, nrom256v2.set! 14 1].all rejects

/-! ## Sizes

https://www.nesdev.org/wiki/NES_2.0#PRG-ROM_Area gives the largest sizes of both
notations, and the RAM sizes as `64 << shift`. -/

private def sizes (prg chr high work patterns : UInt8) : Option (Nat × Nat × Option Nat × Option Nat) :=
  (header ⟨#[0x4e, 0x45, 0x53, 0x1a, prg, chr, 0, 8, 0, high, work, patterns, 0, 0, 0, 0]⟩).toOption.map
    fun h ↦ (h.prgSize, h.chrSize, h.workSize, h.chrRamSize)

#guard sizes 0xff 0xff 0xee 0 0 == some (62898176, 31449088, some 0, some 0)
#guard sizes 0x36 0x28 0xff 0x07 0x70 == some (40960, 1024, some 8192, some 8192)
#guard sizes 1 1 0 0x21 0xff == some (16384, 8192, some 384, some 4194304)

/-! ## Data after the patterns

A title of 127 or 128 bytes, the instructions of a PlayChoice-10 game, or anything
else that no header byte announces. -/

#guard [nrom256, nrom256v2].all fun rom ↦ [1, 127, 128, 8224].all fun more ↦
  match parse rom, parse (rom ++ zeros more) with
  | .ok a, .ok b => a.prg == b.prg && a.chrRom == b.chrRom && b.disk.isEmpty
  | _, _ => false

-- Byte 12 of NES 2.0 names the console. Several regions mean NTSC. An old header
-- means NTSC too, unless its byte 9 asks for PAL. Then the caller has to decide.
#guard
  let old := image 2 1 0
  let new := old.set! 7 8
  let region := fun (rom : ByteArray) (given : Option Region) ↦
    (parseWith .compatibility rom given).toOption.map fun c ↦ (c.region, c.parts.a12.region)
  let both := fun (r : Region) ↦ some (r, r)
  (List.range 4).map (fun n ↦ region (new.set! 12 n.toUInt8) none) ==
      [both .ntsc, both .pal, both .ntsc, both .dendy] &&
    region old none == both .ntsc && region (old.set! 9 1) none == none &&
    Region.all.all fun r ↦ [old, old.set! 9 1, new.set! 12 1].all fun rom ↦
      region rom (some r) == both r

private def cpuBanks (c : State) : List UInt8 :=
  [0x8000, 0xbfff, 0xc000, 0xffff].map (fun a => cpuRead c a 0xee)

private def chrBanks (c : State) : List UInt8 :=
  [0, 0x07ff, 0x800, 0x0fff, 0x1000, 0x17ff, 0x1800, 0x1fff].map (ppuRead c)

private def nrom : Bool := Id.run do
  let .ok a := parse (image 1 1 4) | return false
  let .ok b := parseWith .compatibility (image 2 0 0) | return false
  let .ok stock := parse (image 2 0 0) | return false
  let b := cpuWrite (ppuWrite b 0x1fff 0xaa) 0x7fff 0x65
  return cpuBanks (cpuWrite a 0x8000 9) == [0, 1, 0, 1] &&
    cpuRead (cpuWrite stock 0x6000 1) 0x6000 0xaa == 0xaa &&
    cpuRead a 0x71ff 0 == 1 && cpuRead a 0x7200 0 == 0 &&
    cpuRead a 0x5fff 9 == 9 && cpuRead b 0x7fff 0 == 0x65 &&
    cpuBanks b == [0, 1, 2, 3] && ppuRead b 0x1fff == 0xaa &&
    chrBanks (ppuWrite a 0 9) == [0, 1, 2, 3, 4, 5, 6, 7]

#guard nrom

private def nes2 : Bool := Id.run do
  -- Exponent encoding: 2^14 bytes of PRG, 2^13 bytes of CHR.
  let r := ((((image 1 1 0).set! 7 8).set! 4 56).set! 5 52).set! 9 0xff
  let .ok a := parseWith .compatibility r | return false
  let .ok b := parse (((image 1 0 0).set! 7 8).set! 11 7) | return false
  let .ok d := parse ((r.set! 6 2).set! 10 0x50) | return false
  return a.wram.isEmpty && cpuRead (cpuWrite a 0x6000 5) 0x6000 9 == 9 &&
    cpuBanks a == [0, 1, 0, 1] && ppuRead a 0x1fff == 7 &&
    ppuRead (ppuWrite b 0x811 5) 0x811 == 5 &&
    d.wram.size == 2048 && cpuRead (cpuWrite d 0x60aa 7) 0x78aa 0 == 7

#guard nes2

private def cnrom : Bool := Id.run do
  let r := image 1 4 0x31
  let .ok stock := parse r | return false
  let .ok compat := parseWith .compatibility r | return false
  let .ok explicit := parse (r.set! 8 1) | return false
  let .ok unlocked := parse ((r.set! 7 8).set! 8 0x10) | return false
  let .ok wired := parse ((r.set! 7 8).set! 8 0x20) | return false
  let readBack := fun c => cpuRead (cpuWrite c 0x6000 0x72) 0x6000 0x99
  let bank := fun c => ppuRead (cpuWrite c 0xffff 3) 0
  return readBack stock == 0x99 && readBack compat == 0x72 && readBack explicit == 0x72 &&
    bank stock == 8 && bank wired == 8 && bank unlocked == 24 &&
    ppuRead (ppuWrite (cpuWrite unlocked 0x8000 6) 0 9) 0 == 16

#guard cnrom

private def nametables (c : State) : List UInt8 :=
  let c := ppuWrite (ppuWrite (ppuWrite (ppuWrite c 0x2001 1) 0x2401 2) 0x2801 3) 0x2c01 4
  [0x3001, 0x2401, 0x3801, 0x2c01].map (ppuRead c)

private def mirroring : Bool := Id.run do
  let .ok a := parse (image 2 1 0x41) | return false
  let .ok b := parse (image 2 1 0x48) | return false
  let .ok d := parse (((image 2 1 0x41).set! 7 8).set! 8 0x20) | return false
  let h := cpuWrite a 0xbffe 1
  return nametables a == [3, 4, 3, 4] && nametables h == [2, 2, 4, 4] &&
    nametables (cpuWrite h 0xa000 0) == [3, 4, 3, 4] &&
    nametables (cpuWrite b 0xa000 0) == [1, 2, 3, 4] &&
    nametables (cpuWrite d 0xa000 1) == [3, 4, 3, 4] &&
    ppuRead (ppuWrite a 0x3f00 3) 0x2f00 == 0

#guard mirroring

-- PxROM has one 8 KiB PRG window. Check all four slot boundaries after
-- writing a mirrored address in $Axxx.
#guard Id.run do
  let r := image 8 16 0x90
  let .ok c := parse r | return false
  let .ok d := parseWith .compatibility r | return false
  let .ok n := parse (r.set! 7 8) | return false
  let b := cpuWrite (cpuWrite c 0xafff 0xfa) 0x9fff 0xff
  let boundaries := [0x8000, 0x9fff, 0xa000, 0xbfff, 0xc000, 0xdfff, 0xe000, 0xffff]
  let v := cpuWrite b 0xf000 0xfe
  let h := cpuWrite v 0xffff 0xff
  return cpuBanks c == [0, 13, 14, 15] && !c.board.conflicts && c.wram.isEmpty &&
    d.wram.size == 8192 && n.wram.isEmpty && cpuRead (cpuWrite c 0x6000 1) 0x6000 42 == 42 &&
    boundaries.map (fun a => cpuRead b a 0) == [10, 10, 13, 13, 14, 14, 15, 15] &&
    nametables v == [3, 4, 3, 4] && nametables h == [2, 2, 4, 4] &&
    cpuBanks (softReset h) == [10, 13, 14, 15] && !irq h

#guard rejects (((image 2 1 0x90).set! 7 8).set! 8 0x10)

-- Mapper 413 keeps recorded sound in the extra ROM, where a drive has its disk.
#guard Id.run do
  let rom := ((((image 2 1 0xd0).set! 7 0x98).set! 8 1).set! 14 1) ++ zeros (2 * Boards.DiskTrack.trackCells)
  let .ok c := parse rom | return false
  return c.disk.size == 2 * Boards.DiskTrack.trackCells && diskSides c == 0 &&
    !(insertSide c 0).isOk && !(diskImage c).isOk

/-! ## Signatures

A tool that signed the header also overwrote byte 7. Keep the low digit of the
mapper number alone. Bytes 7 to 15 hold `DiskDude!`, `aster` and `Ni0330`, which
looks like NES 2.0 after some values of byte 7. -/

private def signed (rest : List UInt8) : Option (String × Bool × Nat) :=
  let rom := rest.zipIdx.foldl (init := image 2 1 0x31) fun rom (b, i) ↦ rom.set! (7 + i) b
  (parse rom).toOption.map fun c ↦ (c.board.name, c.pins.vertical, c.wram.size)

#guard [[0x44, 0x69, 0x73, 0x6b, 0x44, 0x75, 0x64, 0x65, 0x21],
  [0, 0, 0, 0, 0x61, 0x73, 0x74, 0x65, 0x72],
  [0xc9, 0xc0, 0x90, 0x4e, 0x69, 0x30, 0x33, 0x33, 0x30],
  [0x08, 0, 0, 0x4e, 0x69, 0x30, 0x33, 0x33, 0x30],
  [0x8b, 0, 2, 0x4e, 0x69, 0x30, 0x33, 0x33, 0x30]].all (signed · == some ("CNROM", true, 0))

-- An old header cannot name a submapper, so two numbers have a rule.
#guard [(0x60, 0x00, 1, 1), (0xf0, 0xb0, 32, 1), (0xf0, 0xb0, 16, 0), (0x40, 0x00, 32, 0)].all
  fun (low, high, chr, expected) ↦ (header (((image 2 1 low).set! 7 high).set! 5 chr)).toOption.any
    (·.submapper == expected)

/-! ## Trainers

The loader stores 512 bytes at $7000, as a program would. Small RAM repeats there, so
the end of a trainer can wrap around. A cartridge without RAM loses it. -/

/-- Each trainer page starts and ends with its number, so a byte of $01 ends the trainer. -/
private def trained (work : UInt8) : Option (Nat × List Nat) :=
  let rom := ((image 1 1 4).set! 7 8).set! 10 work
  (parse rom).toOption.map fun c ↦ (c.wram.size, (List.range c.wram.size).filter (c.wram[·]! == 1))

#guard trained 0x07 == some (8192, [0x1100, 0x11ff])
#guard trained 0x05 == some (2048, [0x100, 0x1ff])
#guard trained 0x10 == some (128, [127])
#guard trained 0x13 == some (640, [127, 512])
#guard trained 0x61 == some (4224, [128, 383])
#guard trained 0 == some (0, [])

-- Tag every byte with its 4 KiB bank so a premature switch changes the
-- triggering byte itself. The upper table responds on all eight rows.
private def pxrom : State :=
  let chr : ByteArray := ⟨(Array.range 131072).map fun i => (i >>> 12).toUInt8⟩
  let c := cpuWrite (blank 9 (chrRom := chr)) 0xbfff 0xe1
  cpuWrite (cpuWrite (cpuWrite c 0xc000 0xe2) 0xdabc 0xe3) 0xefff 0xff

private def pair (c : State) : List UInt8 := [ppuRead c 0, ppuRead c 0x1fff]

#guard (List.range 8).all fun row =>
  let (a, c) := ppuFetch pxrom (0x1fe8 + row)
  let (b, d) := ppuFetch c (0x1fd8 + row)
  let (_, e) := ppuFetch pxrom (0x0fe8 + row)
  let (_, f) := ppuFetch (ppuFetch pxrom 0x0fe8).2 (0x0fd8 + row)
  a == 3 && b == 31 && pair c == [1, 31] && pair d == [1, 3] &&
    pair e == [if row == 0 then 2 else 1, 3] && pair f == [if row == 0 then 1 else 2, 3]

#guard
  let e := (ppuFetch (ppuFetch pxrom 0x0fe8).2 0x1fe8).2
  let misses := fun c addresses => addresses.all fun a => pair (ppuFetch c a).2 == pair c
  misses pxrom [0x0fe7, 0x0ff0, 0x1fe7, 0x1ff0, 0x2fe8] &&
    misses e [0x0fd7, 0x0fe0, 0x1fd7, 0x1fe0, 0x2fd8] &&
    pair (observe (ppuWrite pxrom 0x0fe8 99) 0x1fe8 10) == [1, 3] &&
    ppuRead (ppuWrite pxrom 0x0fe8 99) 0x0fe8 == 1 &&
    pair (softReset (cpuWrite e 0xb000 7)) == [2, 31] &&
    pair (cpuWrite e 0xe000 7) == [2, 7]

private def bankWrite (c : State) (reg value : UInt8) : State :=
  cpuWrite (cpuWrite c 0x9ffe reg) 0x9fff value

private def mmc3Banks : Bool := Id.run do
  let .ok c := parse (image 4 2 0x40) | return false
  let c := bankWrite (bankWrite c 6 0xc3) 7 0x0c
  let d := bankWrite (bankWrite (bankWrite c 0 9) 1 13) 2 15
  let d := bankWrite (bankWrite (bankWrite d 3 2) 4 3) 5 4
  let inverted := cpuWrite d 0x8000 0xc0
  let .ok ram := parse (image 2 0 0x40) | return false
  let ram := ppuWrite (bankWrite ram 5 0) 0x1dbe 77
  return cpuBanks c == [3, 4, 6, 7] && cpuBanks inverted == [6, 4, 3, 7] &&
    chrBanks d == [8, 9, 12, 13, 15, 2, 3, 4] &&
    chrBanks inverted == [15, 2, 3, 4, 8, 9, 12, 13] &&
    ppuRead ram 0x1be == 77 && ppuRead (bankWrite ram 5 1) 0x1dbe == 0

#guard mmc3Banks

private def protection : Bool := Id.run do
  let .ok c := parse (image 2 1 0x40) | return false
  let locked := cpuWrite (cpuWrite c 0x6000 9) 0xbfff 0xc0
  let off := cpuWrite (cpuWrite locked 0x6000 7) 0xa001 0
  let on := cpuWrite (cpuWrite off 0x6000 8) 0xa001 0x80
  return cpuRead locked 0x6000 0 == 9 && cpuRead off 0x6000 3 == 3 &&
    cpuRead on 0x6000 0 == 9 && cpuRead (cpuWrite on 0x6000 5) 0x6000 0 == 5 &&
    -- Only MMC6 ties the RAM to a bit of the bank select register.
    cpuRead (cpuWrite on 0x8000 6) 0x6000 0 == 9

#guard protection

-- HKROM has two 512-byte halves with a read bit and a write bit each. With
-- both unreadable the bus floats. With one readable the other drives zero.
private def mmc6 : Bool := Id.run do
  let rom := (((image 2 1 0x42).set! 7 8).set! 8 0x10).set! 10 0x40
  let .ok c := parse rom | return false
  let read := fun (b : State) a => cpuRead b a 0x55
  let on := cpuWrite (cpuWrite c 0xa001 0xff) 0x9ffe 0x20
  let both := cpuWrite on 0xbfff 0xf0
  let saved := cpuWrite (cpuWrite both 0x7000 0x5a) 0x7fff 0x63
  let lower := cpuWrite (cpuWrite saved 0xa001 0x60) 0x7400 0x11
  let upper := cpuWrite (cpuWrite lower 0xa001 0x90) 0x73ff 0x22
  let off := cpuWrite upper 0x8000 0
  let again := cpuWrite (cpuWrite off 0xa001 0xf0) 0x8000 0x20
  let restored := softReset (cpuWrite again 0xa001 0xb0)
  return c.wram.size == 1024 && read c 0x7000 == 0x55 && read on 0x7000 == 0x55 &&
    read (cpuWrite saved 0x6000 1) 0x6000 == 0x55 && read saved 0x6fff == 0x55 &&
    read lower 0x7400 == 0x5a && read lower 0x73ff == 0 &&
    read upper 0x7000 == 0 && read upper 0x77ff == 0x63 &&
    read off 0x73ff == 0x55 && read again 0x7000 == 0x55 &&
    read restored 0x7c00 == 0x5a && read restored 0x7bff == 0x63 &&
    rejects (rom.set! 8 0x60)

#guard mmc6

-- Every permission mask at both ends of both halves. A half takes a write only
-- while it is readable, and nothing below $7000 reaches the RAM.
#guard Id.run do
  let .ok c := parse ((((image 2 1 0x42).set! 7 8).set! 8 0x10).set! 10 0x40) | return false
  let cells := [(0x7000, 0, (1 : UInt8)), (0x71ff, 0, 2), (0x7200, 2, 3), (0x73ff, 2, 4)]
  let mut full := cpuWrite (cpuWrite c 0x8000 0x20) 0xa001 0xf0
  for (addr, _, value) in cells do full := cpuWrite full addr value
  for mask in [:16] do
    let board := cpuWrite (cpuWrite full 0xa001 (mask <<< 4).toUInt8) 0x8000 0x26
    for (addr, half, value) in cells do
      let readable := mask >>> half &&& 2 != 0
      let writable := readable && mask >>> half &&& 1 != 0
      let seen := if readable then value else if mask &&& 10 == 0 then 0x55 else 0
      let after := cpuWrite (cpuWrite board (addr + 1024) 0x99) (addr - 0x1000) 0x77
      if cpuRead board addr 0x55 != seen ||
          after.wram[addr - 0x7000]! != (if writable then 0x99 else value) then
        return false
  return true

#guard Id.run do
  let old := image 2 1 0x46
  let .ok legacy := parse old | return false
  let .ok tagged := legacyMMC6Image old | return false
  let .ok c := parse tagged | return false
  let .ok plain := legacyMMC6Image (image 2 0 0x40) | return false
  let .ok ram := parse plain | return false
  let on := cpuWrite (cpuWrite c 0x8000 0x20) 0xa001 0x20
  return legacy.parts.a12.chip == .sharpBC && legacy.wram.size == 8192 &&
    c.parts.a12.chip == .mmc6 && c.wram.size == 1024 && tagged[10]! == 0x40 &&
    c.prg == legacy.prg && c.chrRom == legacy.chrRom && cpuRead on 0x75ff 0 == 1 &&
    ram.chrRom.isEmpty && plain[10]! == 4 && plain[11]! == 7 &&
    !(legacyMMC6Image tagged).isOk && !(legacyMMC6Image (image 2 1 0)).isOk &&
    !(legacyMMC6Image (image 2 1 0x4a)).isOk

-- Neither leftover header bytes nor a title after the patterns survive the copy.
#guard Id.run do
  let old := image 2 1 0x42
  let .ok clean := legacyMMC6Image old | return false
  let used := ((old.set! 9 0xf2).set! 10 0x30).set! 11 0xff
  let .ok same := legacyMMC6Image (used ++ ⟨Array.replicate 128 0x41⟩) | return false
  return same == clean

private def edge (c : State) (dot : Nat) : State :=
  observe (observe c 0x2000 (dot-9)) 0x1000 dot

private def filter : Bool :=
  let c := cpuWrite (blank 4) 0xe001 0
  let short := observe c 0x1000 8
  let falling := observe short 0x2000 11
  let shifted := alignClock falling 1
  !irq short && !irq (observe short 0x1000 80) &&
    !irq (observe falling 0x1000 17) && irq (observe (observe falling 0 16) 0x3000 18) &&
    !irq (observe shifted 0x1000 18) && irq (observe shifted 0x1000 19) &&
    !irq (edge (cpuWrite {} 0xe001 0) 30)

#guard filter

private def interrupts : Bool :=
  let start := cpuWrite (blank 4) 0xc000 2
  let first := edge start 9
  let second := edge (cpuWrite first 0xe001 0) 21
  let pending := edge second 33
  let cleared := cpuWrite pending 0xfffe 0xff
  let reload := cpuWrite (cpuWrite second 0xdfff 0) 0xc000 3
  let zero := cpuWrite (cpuWrite cleared 0xc000 0) 0xffff 0
  first.parts.a12.counter == 2 && second.parts.a12.counter == 1 && !irq second && irq pending &&
    irq (edge pending 45) && irq (softReset pending) && !irq cleared &&
    !irq (edge cleared 45) && (edge reload 33).parts.a12.counter == 3 && !irq (edge reload 33) &&
    !irq zero && irq (edge zero 45) && !irq (cpuWrite (edge zero 45) 0xe000 0)

#guard interrupts

-- Two writes separated by one filtered rise, using the latch from the
-- published hardware test. The second write changes the count, but cannot
-- request another reload until one more qualified rise has passed.
private def consecutive (chip : MMC3Chip) (clocks : Nat) : Bool := Id.run do
  let c := cpuWrite (cpuWrite (withChip (blank 4) chip) 0xc000 0x28) 0xe001 0
  let first := edge (cpuWrite c 0xc001 0) 9
  let mut s := cpuWrite first 0xc001 0
  if first.parts.a12.counter != 0x28 || s.parts.a12.counter.toNat != clocks then return false
  for n in [:clocks] do
    if irq s then return false
    s := edge s (21 + 12*n)
  return irq s && s.parts.a12.counter == 0

#guard consecutive .sharpBC 0xa8 && consecutive .sharpA 0xa8
#guard consecutive .necBC 0xff && consecutive .necA 0xf8 && consecutive .mmc6 0xff

#guard Id.run do
  let known := [(0, (0 : UInt8), (.sharpBC : MMC3Chip)), (1, 4, .mmc6), (2, 0, .sharpBC),
    (3, 0, .mcAcc), (4, 0, .necBC)]
  for (sub, ram, chip) in known do
    let rom := ((image 2 1 0x40).set! 7 8).set! 8 (sub <<< 4).toUInt8
    let .ok c := parse (rom.set! 10 ram) | return false
    if c.parts.a12.chip != chip then return false
  return true

private def zeroLatch (chip : MMC3Chip) : Bool :=
  let start := cpuWrite (withChip (blank 4) chip) 0xe001 0
  let first := edge (cpuWrite start 0xc001 0) 9
  let ack := cpuWrite (cpuWrite first 0xe000 0) 0xe001 0
  let second := edge ack 21
  irq first && !irq ack && (irq second == [.sharpBC, .mmc6].contains chip) &&
    irq (edge (cpuWrite second 0xc001 0) 33)

#guard [(.sharpBC : MMC3Chip), .sharpA, .necBC, .necA, .mmc6].all zeroLatch

end Lemurs.NES.Cartridge.Tests
