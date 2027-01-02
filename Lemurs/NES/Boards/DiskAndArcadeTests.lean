import Lemurs.NES.Boards.Probe

/-! # The disk system and the Vs. mainboard against their pages

The disks are synthetic. The BIOS is a block of bytes that only marks its place. -/
namespace Lemurs.NES.Boards.DiskAndArcadeTests
open Probe

/-! ## Track -/

private def text (s : String) : ByteArray := s.toUTF8

-- The catalog's check value of CRC-16/KERMIT is $2189 for "123456789".
#guard (text "123456789").foldl DiskTrack.crc 0 == 0x2189
-- A block followed by its checksum, low byte first, leaves zero.
#guard (text "123456789" ++ ⟨#[0x89, 0x21]⟩).foldl DiskTrack.crc 0 == 0

private def zeros (n : Nat) : ByteArray := ⟨Array.replicate n 0⟩

/-- Block 1 with a few of its documented fields. -/
private def diskInfo (side : UInt8) : ByteArray :=
  ⟨#[1]⟩ ++ text "*NINTENDO-HVC*" ++ ⟨#[0xff]⟩ ++ text "LMR " ++ ⟨#[0, side, 0, 0, 0, 0x0f]⟩ ++ zeros 30

/-- Blocks 3 and 4 of one file. -/
private def file (number id : UInt8) (address : Nat) (kind : UInt8) (data : ByteArray) : ByteArray :=
  ⟨#[3, number, id]⟩ ++ text "TESTFILE" ++ ⟨#[address.toUInt8, (address >>> 8).toUInt8,
    data.size.toUInt8, (data.size >>> 8).toUInt8, kind, 4]⟩ ++ data

private def fill (b : ByteArray) : ByteArray := b ++ zeros (DiskTrack.sideBytes - b.size)

private def sideA : ByteArray := fill <| diskInfo 0 ++ ⟨#[2, 2]⟩ ++
  file 0 1 0x6000 0 ⟨#[0xa9, 0x42, 0x00]⟩ ++ file 1 2 0x0000 1 ⟨Array.range 300 |>.map (·.toUInt8)⟩
private def sideB : ByteArray := fill <| diskInfo 1 ++ ⟨#[2, 0]⟩
private def header : ByteArray := ⟨#[0x46, 0x44, 0x53, 0x1a, 2] ++ Array.replicate 11 0⟩
private def twoSides : ByteArray := header ++ sideA ++ sideB

private def good (e : Except String Bool) : Bool := e.toOption == some true

-- 28,300 bits of zeros, the end of the gap, 56 bytes of block 1, its checksum,
-- 976 bits of zeros and the end of the next gap.
#guard good do
  let t ← DiskTrack.track sideA
  let sum := (t.extract 3538 3595).foldl DiskTrack.crc 0
  return t.size == 77824 && (t.extract 0 3538).foldl (· ||| ·) 0 == 0 && t[3538]! == 0x80 &&
    t.extract 3539 3595 == sideA.extract 0 56 && t[3595]! == sum.toUInt8 &&
    t[3596]! == (sum >>> 8).toUInt8 && (t.extract 3597 3719).foldl (· ||| ·) 0 == 0 &&
    t.extract 3719 3722 == ⟨#[0x80, 2, 2]⟩

-- The file comes back byte for byte, with the header that an image may omit.
#guard good do return (← DiskTrack.image (← DiskTrack.tracks twoSides)) == twoSides
#guard good do return (← DiskTrack.image (← DiskTrack.tracks (sideA ++ sideB))) == twoSides
#guard (DiskTrack.tracks (sideA.extract 0 65499)).toOption.isNone
#guard (DiskTrack.tracks header).toOption.isNone

/-- A side whose loader hides a program behind no block code of the format. -/
private def strange (data : ByteArray) : ByteArray :=
  fill <| diskInfo 0 ++ ⟨#[2, 1]⟩ ++ file 0 1 0x6000 0 ⟨#[1, 2, 3]⟩ ++ data
#guard (List.range 40).all fun i ↦ good do
  let side := strange ⟨#[0x12, i.toUInt8, 9, (7 * i).toUInt8]⟩
  return (← DiskTrack.side (← DiskTrack.track side)) == side

/-! ## RAM adapter -/

private def bios : ByteArray := ⟨(Array.range 8192).map fun i ↦ (i >>> 5).toUInt8⟩
private def drive : State :=
  match Cartridge.parseDisk bios twoSides with
  | .ok s => s
  | .error _ => default

private def after (cycles : Nat) (s : State) : State :=
  (List.range cycles).foldl (fun s _ ↦ s.tick) s
private def look (s : State) (addr : Nat) : UInt8 := (s.cpuFetch addr 0).1
private def take (s : State) (addr : Nat) : State := (s.cpuFetch addr 0).2

#guard drive.board.name == "Famicom Disk System"
#guard [0x6000, 0x8000, 0xa000, 0xc000, 0xdc00].map (cpuAt drive) ==
  [0, 8, 16, 24, 31].map fun kib ↦ some (.work, kib)
#guard cpuAt drive 0xe000 == some (.prg, 0) && cpuAt drive 0xfc00 == some (.prg, 7)
#guard look (writes drive [(0xdfff, 0x5a), (0xe000, 0x5a)]) 0xdfff == 0x5a
#guard look (writes drive [(0xe000, 0x5a)]) 0xe000 == 0
#guard ppuAt drive 0x1c00 == some (.chrRam, 7)
#guard [8191, 8193].all fun n ↦ (Cartridge.parseDisk (zeros n) twoSides).toOption.isNone

-- $4025 bit 3 stacks the tables. Nothing changes while $4023 disables the disk.
#guard namePages (writes drive [(0x4023, 1), (0x4025, 0x2e)]) == [0, 0, 1, 1]
#guard namePages (writes drive [(0x4023, 1), (0x4025, 0x26)]) == [0, 1, 0, 1]
#guard namePages (writes drive [(0x4023, 2), (0x4025, 0x2e)]) == [0, 1, 0, 1]
#guard namePages (writes drive [(0x4023, 1), (0x4025, 0x2e), (0x4023, 0)]) == [0, 1, 0, 1]
#guard look (writes drive [(0x4023, 1), (0x4025, 0x2e)]) 0x4030 == 0x08

-- The external port returns $4026 until the disk registers switch off.
#guard look drive 0x4033 == 0x7f
#guard look (writes drive [(0x4023, 1), (0x4026, 0x15), (0x4025, 0x25)]) 0x4033 == 0x95
#guard look (writes drive [(0x4023, 1), (0x4026, 0x15), (0x4023, 0)]) 0x4033 == 0x7f

/-! Timer: the count takes one cycle per step and one more at zero. -/

private def timer (reload : Nat) (control : UInt8) (master : UInt8 := 0x83) : State :=
  writes drive [(0x4023, master), (0x4020, reload.toUInt8), (0x4021, (reload >>> 8).toUInt8),
    (0x4022, control)]
#guard cyclesToIrq (timer 300 2) 900 == some 301
#guard cyclesToIrq (timer 0 2) 900 == some 1
#guard cyclesToIrq (timer 300 1) 900 == none
#guard cyclesToIrq (timer 300 2 0x82) 900 == none
-- Reading $4030 acknowledges. Only the repeat bit starts another count.
#guard look (after 301 (timer 300 2)) 0x4030 == 1
#guard cyclesToIrq (take (after 301 (timer 300 2)) 0x4030) 900 == none
#guard cyclesToIrq (take (after 301 (timer 300 3)) 0x4030) 900 == some 301
-- So do $4022 without the enable bit and $4023 without the disk, but not $4024.
#guard [(0x4022, 0), (0x4023, 2), (0x4024, 0)].map
  (fun w ↦ (writes (after 301 (timer 300 3)) [w]).irq) == [false, false, true]
-- The reload value stays writable while the disk registers are off.
#guard cyclesToIrq (writes (timer 300 2) [(0x4023, 0), (0x4020, 9), (0x4021, 0), (0x4023, 1),
  (0x4022, 2)]) 900 == some 10

/-! Drive: $4025 is $2D while it reads and $6D or $ED inside a block. -/

private def spinning : State := writes drive [(0x4023, 0x83), (0x4025, 0x2d)]
/-- Skip the time that the head needs to reach a cell. -/
private def seek (cell : Nat) (s : State) : State := { s with regs := s.regs.set! 11 cell.toUInt32 }

/-- $4030 bit 6 and the low bits of $4032: end of head, protected, not ready, empty. -/
private def driveBits (s : State) : Nat × Nat :=
  ((look s 0x4030 >>> 6 &&& 1).toNat, (look s 0x4032 &&& 7).toNat)
#guard driveBits drive == (0, 2)
#guard driveBits spinning == (1, 2)
#guard driveBits (seek 0 spinning) == (0, 0)
#guard driveBits (seek 0 (spinning.insertSide 0)) == (0, 7)
#guard [0x2f, 0x2c].map (fun v ↦ driveBits (writes (seek 0 spinning) [(0x4025, v)])) == [(0, 2), (0, 2)]
-- The head leaves the side after its last cell and is back after 7 seconds.
#guard driveBits (after 150 (seek 77823 spinning)) == (1, 2)
#guard driveBits (after 150 (seek 83894 spinning)) == (0, 0)

/-- Wait for the interrupt of the next byte. Count the cycles and take the byte. -/
private def nextByte (s : State) : Nat × UInt8 × State := Id.run do
  let mut s := s
  for i in [:20000] do
    if s.irq then return (i, look s 0x4031, take s 0x4031)
    s := s.tick
  return (20000, 0, s)

/-- Read `n` bytes of a block and the cycles between them. -/
private def readBytes (n : Nat) (s : State) : List (Nat × UInt8) × State :=
  (List.range n).foldl (init := ([], s)) fun (out, s) _ ↦
    let (wait, v, s) := nextByte s
    (out ++ [(wait, v)], s)

private def startBlock (s : State) : State := writes s [(0x4025, 0xed)]

/-- Read the checksum of a block like the BIOS, with bit 4 of $4025 for its end.
Return the error flag. -/
private def checksum (s : State) : UInt8 × State :=
  let (_, _, s) := nextByte s
  let (_, _, s) := nextByte (writes s [(0x4025, 0xfd)])
  (look s 0x4030 &&& 0x10, s)

-- Blocks 1 and 2. The gaps raise no flag, and a byte takes 149 1/3 cycles.
#guard Id.run do
  let (first, s) := readBytes 56 (startBlock (seek 3530 spinning))
  let (error, s) := checksum s
  let (second, s) := readBytes 2 (startBlock (after 9000 (writes s [(0x4025, 0x2d)])))
  let waits := (first.drop 1).map (·.1)
  return first.map (·.2) == (sideA.extract 0 56).toList && error == 0 &&
    waits.all (fun n ↦ n == 149 || n == 150) && waits.foldl (· + ·) 0 == 55 * 448 / 3 &&
    second.map (·.2) == [2, 2] && (checksum s).1 == 0

-- One wrong bit on the disk sets the error flag.
#guard Id.run do
  let bad := { spinning with disk := spinning.disk.set! 3550 (spinning.disk[3550]! ^^^ 4) }
  return (checksum (readBytes 56 (startBlock (seek 3530 bad))).2).1 == 0x10

-- The second side has side number 1.
#guard ((readBytes 22 (startBlock (seek 3530 (spinning.insertSide 2)))).1.map (·.2)) ==
  (sideB.extract 0 22).toList

-- Bit 7 of $4025 alone lets the flag interrupt. $4031 and $4024 clear the flag, as do
-- $4025 without bit 6 and $4023, but not $4030.
#guard Id.run do
  let s := (List.range 2000).foldl (init := startBlock (seek 3530 spinning)) fun s _ ↦
    if s.irq then s else s.tick
  let state := fun (s : State) ↦ (s.irq, look s 0x4030 >>> 7)
  return [s, take s 0x4030, writes s [(0x4025, 0x6d)], take s 0x4031, writes s [(0x4024, 0)],
      writes s [(0x4025, 0xad)], writes s [(0x4023, 0)]].map state ==
    [(true, 1), (true, 1), (false, 1), (false, 0), (false, 0), (false, 0), (false, 0)]

/-! Writing: $4025 is $29 in the gap, $E9 in the block and $F9 for the checksum. -/

private def put (s : State) (v : UInt8) : State :=
  let (_, _, s) := nextByte s
  writes s [(0x4024, v)]

/-- Replace block 2, so the file count becomes 7. Block 1 ends at cell 3597, and a
gap of 976 bits takes 18,219 cycles. -/
private def rewritten : State :=
  let s := after 18219 (writes (seek 3597 spinning) [(0x4025, 0x29), (0x4024, 0)])
  let s := [(0x80 : UInt8), 2, 7].foldl put (writes s [(0x4025, 0xe9)])
  -- The last byte has to leave $4024 before the checksum follows.
  let (_, _, s) := nextByte s
  writes (after 900 (writes s [(0x4025, 0xf9)])) [(0x4025, 0x2d)]

-- The export holds the change, and the program reads its block with a good checksum.
#guard good do return (← Cartridge.diskImage rewritten) == twoSides.set! (16 + 57) 7
#guard Id.run do
  let (bytes, s) := readBytes 2 (startBlock (seek 3700 rewritten))
  return bytes.map (·.2) == [2, 7] && (checksum s).1 == 0
-- The flag keeps its pace in write mode even with the motor off. Nothing reaches the
-- disk then, or from an empty drive.
#guard Id.run do
  let off := writes (seek 0 drive) [(0x4023, 0x83), (0x4024, 9), (0x4025, 0xea)]
  let (bytes, s) := readBytes 4 off
  return (bytes.drop 1).all (fun (n, _) ↦ n == 149 || n == 150) && s.disk == drive.disk
#guard (after 500 (writes (seek 0 (spinning.insertSide 0)) [(0x4024, 9), (0x4025, 0xe9)])).disk
  == drive.disk

/-! ## Console types in the header -/

/-- 32 KiB of program and 16 KiB of patterns. Bytes 7 to 15 follow. -/
private def rom (mapper : Nat) (rest : List UInt8) : ByteArray :=
  let first : List UInt8 := [0x4e, 0x45, 0x53, 0x1a, 2, 2, ((mapper &&& 15) <<< 4).toUInt8]
  ⟨(first ++ rest ++ List.replicate (9 - rest.length) 0).toArray⟩ ++ zeros (32768 + 16384)

private def arcade (rom : ByteArray) : Option (Bool × VideoChip × Bool × Nat × Nat) :=
  (Cartridge.parse rom).toOption.map fun s ↦
    (s.pins.arcade, s.video, s.pins.crossed, s.ciram.size, s.wram.size)
private def refusal (rom : ByteArray) : String :=
  match Cartridge.parse rom with | .ok _ => "" | .error e => e

-- NES 2.0 byte 13 names the chip. Device 5 seats player 1 at $4017.
#guard arcade (rom 99 [0x69, 0, 0, 5, 0, 0, 2, 0, 4]) ==
  some (true, .type2C04 1, false, 4096, 2048)
#guard arcade (rom 99 [0x69, 0, 0, 5, 0, 0, 9, 0, 5]) == some (true, .type2C05 2, true, 4096, 2048)
-- An old header names the console at most.
#guard arcade (rom 99 [0x61]) == some (true, .type2C03, false, 4096, 2048)
#guard arcade (rom 99 [0x60]) == some (true, .type2C03, false, 4096, 2048)
#guard arcade (rom 0 [0]) == some (false, .composite, false, 2048, 0)
-- The console's four tables replace the wiring of any other board.
#guard (Cartridge.parse (rom 3 [0x01])).toOption.map namePages == some [0, 1, 2, 3]
#guard (Cartridge.parse (rom 3 [0x00])).toOption.map namePages == some [0, 0, 1, 1]
-- The PlayChoice-10 is a home console with a 2C03 and a few more ROMs.
#guard arcade (rom 0 [0x0a, 0, 0, 0, 0, 0, 0, 3] ++ zeros 8224) ==
  some (false, .type2C03, false, 2048, 0)
#guard refusal (rom 0 [0x08, 0, 0, 0, 0, 0, 0, 1]) ==
  "NROM has no use for the extra ROM that byte 14 of the header announces"
#guard refusal (rom 99 [0x69, 0, 0, 5, 0, 0, 0x50]) == "a Vs. DualSystem needs two consoles"
#guard refusal (rom 99 [0x69, 0, 0, 5, 0, 0, 0x20]) == "unsupported Vs. System protection 2"
#guard refusal (rom 0 [0x0b, 0, 0, 0, 0, 0, 3]) ==
  "unsupported console type 3, a famiclone with decimal mode"
#guard refusal (rom 0 [0x0b, 0, 0, 0, 0, 0, 15]) == "unsupported console type 15, reserved"

/-! ## Vs. mainboard -/

private def vs (prg chr : Nat) : State := plug 99 0 { prg, chr, work := 2, fourScreen := true }
private def banksOf (s : State) : List (Option (Memory × Nat)) :=
  [0x8000, 0xa000, 0xc000, 0xe000].map (cpuAt s)
private def sockets (banks : List Nat) : List (Option (Memory × Nat)) :=
  banks.map fun n ↦ some (.prg, 8 * n)

#guard banksOf (vs 32 16) == sockets [0, 1, 2, 3]
#guard banksOf (writes (vs 32 16) [(0x4016, 4)]) == sockets [0, 1, 2, 3]
#guard chrBanks (vs 32 16) == List.range 8
#guard chrBanks (writes (vs 32 16) [(0x4016, 4)]) == (List.range 8).map (· + 8)
#guard chrBanks (writes (vs 32 16) [(0x4016, 3)]) == List.range 8
#guard chrBanks (writes (vs 32 16) [(0x4017, 4)]) == List.range 8
-- Gumshoe keeps its fifth program ROM behind the same bit.
#guard banksOf (writes (vs 40 16) [(0x4016, 4)]) == sockets [4, 1, 2, 3]
#guard banksOf (writes (vs 40 16) [(0x4016, 4), (0x4016, 0)]) == sockets [0, 1, 2, 3]
-- Empty sockets: 24 KiB start at $A000, and the second pattern ROM is missing.
#guard banksOf (vs 24 8) == none :: sockets [0, 1, 2]
#guard banksOf (vs 8 8) == [none, none, none, some (.prg, 0)]
#guard ppuAt (writes (vs 32 8) [(0x4016, 4)]) 0x0000 == none
#guard ppuAt (writes (vs 32 8) [(0x4016, 0)]) 0x0000 == some (.chr, 0)
#guard namePages (vs 32 16) == [0, 1, 2, 3]
#guard look (writes (vs 32 16) [(0x6001, 0x77)]) 0x7801 == 0x77

end Lemurs.NES.Boards.DiskAndArcadeTests
