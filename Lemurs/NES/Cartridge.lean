import Lemurs.NES.Boards
import Lemurs.NES.Boards.DiskTrack

/-!
# NES cartridges

Read an iNES or NES 2.0 image, or the sides of a disk, and plug the board into
the console. `Boards/` describes the boards. The PPU presents addresses with `observe` separately from
transferring data. Save files and battery persistence across power cycles are
outside the machine state.

* https://www.nesdev.org/wiki/INES
* https://www.nesdev.org/wiki/NES_2.0
* https://www.nesdev.org/wiki/Submapper
* https://www.nesdev.org/wiki/FDS_file_format
-/

namespace Lemurs.NES.Cartridge
open Boards

abbrev MMC3Chip := Boards.MMC3Chip
abbrev State := Boards.State

@[inline] def cpuRead (c : State) (addr : Nat) (openBus : UInt8) : UInt8 :=
  (c.cpuFetch addr openBus).1
@[inline] def cpuFetch (c : State) (addr : Nat) (openBus : UInt8) (cycle : UInt32 := 0) :
    UInt8 × State := c.cpuFetch addr openBus cycle
@[inline] def cpuWrite (c : State) (addr : Nat) (v : UInt8) (cycle : UInt32 := 0) : State :=
  Boards.State.cpuWrite c addr v cycle
@[inline] def ppuRead (c : State) (addr : Nat) : UInt8 := Boards.State.ppuRead c addr
@[inline] def ppuFetch (c : State) (addr : Nat) : UInt8 × State := Boards.State.ppuFetch c addr
@[inline] def ppuWrite (c : State) (addr : Nat) (v : UInt8) : State :=
  Boards.State.ppuWrite c addr v
@[inline] def observe (c : State) (addr dot : Nat) : State := Boards.State.observe c addr dot
@[inline] def tick (c : State) (addr : Nat := 0) : State := Boards.State.tick c addr
@[inline] def irq (c : State) : Bool := Boards.State.irq c
/-- What the sound chips on the board add to `APU.mix`. -/
def level (c : State) : Int := c.parts.level c.board.parts
def softReset (c : State) : State := Boards.State.softReset c

private def zeros (n : Nat) : ByteArray := ⟨Array.replicate n 0⟩

/-- A blank development board with 32 KiB of program memory, 8 KiB of pattern
RAM and 8 KiB of work RAM, unless the caller supplies other chips. -/
def blank (mapper : Nat := 0) (submapper : Nat := 0) (prg : ByteArray := zeros 32768)
    (chrRom : ByteArray := .empty) (wram : ByteArray := zeros 8192) : State :=
  let board := (Boards.find mapper submapper).getD nrom
  Boards.State.powerOn {
    board, prg, chrRom, wram, chrRam := if chrRom.isEmpty then zeros 8192 else .empty
    ciram := zeros 2048, inner := zeros board.innerBytes }

instance : EmptyCollection State := ⟨blank⟩

/-- Choose the revision of a counter whose chip is known. -/
def withChip (c : State) (chip : MMC3Chip) : State :=
  { c with parts.a12.chip := chip }

/-- Shift the edges of the CPU clock M2 against the PPU's dots. -/
def alignClock (c : State) (phase : Nat) : State :=
  { c with parts.a12.m2Phase := phase }

/-- Plug the cartridge into the usual console of another region. -/
def withRegion (c : State) (region : Region) : State :=
  { c with region, parts.a12.region := region
           startup := c.board.startup.getD (Startup.ofRegion region) }

/-- Choose what the power switch and the reset button do. Do so after the region. -/
def withStartup (c : State) (startup : Startup) : State := { c with startup }

/-- iNES byte 8 seldom distinguishes absent RAM from one 8 KiB bank.
Compatibility follows the iNES convention on every supported mapper. Board
default omits unrequested WRAM unless every board of that type had it. Both honor
battery, trainer and explicit sizes.
NES 2.0 always uses the sizes in the header. -/
inductive LegacyRAM where
  | compatibility
  | boardDefault
  deriving BEq, Repr

private def romBytes (unit lo hi : Nat) : Nat :=
  if hi == 15 then (1 <<< (lo >>> 2)) * (2 * (lo &&& 3) + 1)
  else (hi * 256 + lo) * unit

/-- Volatile and battery-backed chips together. -/
private def ramBytes (b : Nat) : Nat :=
  let size := fun shift ↦ if shift == 0 then 0 else 64 <<< shift
  size (b &&& 15) + size (b >>> 4)

/-- What the 16 header bytes say. -/
structure Header where
  nes2 : Bool
  mapper : Nat
  submapper : Nat
  prgSize : Nat
  chrSize : Nat
  /-- `none` if the format cannot tell. -/
  workSize : Option Nat
  chrRamSize : Option Nat
  /-- Another ROM follows the patterns. -/
  extraRom : Bool
  region : Region
  pins : Pins
  video : VideoChip
  console : ConsoleKind
  /-- The expansion device that byte 15 names, or zero. -/
  device : Nat
  deriving Repr

/-- Consoles of the extended list, from 3 up, that need chips of their own. -/
private def extended : List String := [
  "a famiclone with decimal mode", "an EPSM sound module", "a VT01", "a VT02", "a VT03",
  "a VT09", "a VT32", "a VT369", "a UM6578", "a Famicom Network System"]

/-- Whether an image is for a Vs. System, and the picture processor of its
console. An old header cannot name the chip of a Vs. System, so it gets a 2C03.
Mapper 99 is the mainboard of a Vs. System whatever an old header says. -/
private def console (nes2 : Bool) (mapper kind detail : Nat) : Except String (Bool × VideoChip) := do
  match kind with
  | 0 => return if mapper == 99 && !nes2 then (true, .type2C03) else (false, .composite)
  | 1 =>
    if !nes2 then return (true, .type2C03)
    let some chip := VideoChip.ofVs (detail &&& 15)
      | throw s!"unknown Vs. System video chip {detail &&& 15}"
    match detail >>> 4 with
    | 0 => return (true, chip)
    | 5 | 6 => throw "a Vs. DualSystem needs two consoles"
    | n => throw s!"unsupported Vs. System protection {n}"
  | 2 => return (false, .type2C03)
  | _ =>
    if !nes2 then throw "an old header names a Vs. System and a PlayChoice-10 at once"
    return (false, .composite)

/-- The famiclone that an image asks for. -/
private def famiclone (nes2 : Bool) (mapper kind detail : Nat) : Except String ConsoleKind := do
  let n := detail &&& 15
  let named := if kind == 3 then ConsoleKind.ofHeader n else none
  if let some clone := ConsoleKind.ofMapper mapper then
    if kind == 0 || named == some clone then return clone
    throw s!"mapper {mapper} belongs to another console than byte 7 and byte 13 name"
  if !nes2 || kind != 3 then return .standard
  if named == some .um6578 then throw s!"no UM6578 console uses mapper {mapper}"
  match named.filter (·.features.supported) with
  | some clone => return clone
  | none =>
    throw s!"unsupported console type {n}, {((extended[n - 3]?).filter fun _ ↦ n ≥ 3).getD "reserved"}"

/-- Byte 12 of NES 2.0. A game for several regions starts on an NTSC console. -/
private def timing : Nat → Region
  | 1 => .pal
  | 3 => .dendy
  | _ => .ntsc

private def hex (b : UInt8) : String := b.toBitVec.toHex

/-- An old image leaves bytes 12 to 15 clear. Anything else there is a signature
that a tool wrote over the header, and then byte 7 means nothing either. Letters
in bytes 7 to 15 can look like NES 2.0, as in `Ni0330`. They set bits of bytes 12
and 14 that NES 2.0 leaves clear. Old headers mean NTSC unless the caller names a
region. Hardly any dump sets the PAL bit in byte 9, so an image that does needs a
decision by the caller.
https://www.nesdev.org/wiki/INES#Variant_comparison -/
def header (rom : ByteArray) (region : Option Region := none) : Except String Header := do
  if rom.size < 16 then throw s!"expected a header of 16 bytes, found a file of {rom.size} bytes"
  if rom.extract 0 4 == "UNIF".toUTF8 then throw "UNIF is unsupported, so convert the file to NES 2.0"
  if rom.extract 0 4 != ⟨#[0x4e, 0x45, 0x53, 0x1a]⟩ then
    let found := String.intercalate " " ((rom.extract 0 4).toList.map hex)
    throw s!"expected an iNES file that starts with 4e 45 53 1a, found {found}"
  let b := fun (i : Nat) => rom[i]!.toNat
  let nes2 := b 7 &&& 0x0c == 8 && (b 12 ||| b 14) &&& 0xfc == 0
  let archaic := !nes2 && (b 7 &&& 0x0c != 0 || b 12 + b 13 + b 14 + b 15 != 0)
  let b7 := if archaic then 0 else b 7
  if !nes2 && region.isNone && !archaic && b 9 &&& 1 != 0 then
    throw "an old header asks for PAL, so name a region"
  let hi := if nes2 then b 9 else 0
  let mapper := (b 6 >>> 4) ||| (b7 &&& 240) ||| (if nes2 then (b 8 &&& 15) <<< 8 else 0)
  let (arcade, video) ← console nes2 mapper (b7 &&& 3) (b 13)
  let clone ← famiclone nes2 mapper (b7 &&& 3) (b 13)
  let device := if nes2 then b 15 &&& 127 else 0
  return {
    nes2, mapper, video, console := clone, device
    -- Old images of Magic Card games mean submapper 1, and so do those of mapper 191
    -- with 256 KiB of patterns.
    -- https://www.nesdev.org/wiki/INES_Mapper_006
    -- https://www.nesdev.org/wiki/INES_Mapper_191
    submapper := if nes2 then b 8 >>> 4
      else if mapper == 6 || (mapper == 191 && b 5 == 32) then 1 else 0
    prgSize := romBytes 16384 (b 4) (hi &&& 15)
    chrSize := romBytes 8192 (b 5) (hi >>> 4)
    workSize := if nes2 then some (ramBytes (b 10))
      else if archaic || b 8 == 0 then none else some (b 8 * 8192)
    chrRamSize := if nes2 then some (ramBytes (b 11)) else none
    extraRom := nes2 && b 14 &&& 3 != 0 && b7 &&& 3 != 2
    region := region.getD (if nes2 then timing (b 12 &&& 3) else .ntsc)
    pins := { vertical := b 6 &&& 1 != 0, battery := b 6 &&& 2 != 0
              fourScreen := b 6 &&& 8 != 0 || arcade, trainer := b 6 &&& 4 != 0
              arcade, crossed := arcade && device == 5 } }

/-- No dump comes close. Slots hold offsets of 32 bits. -/
private def largest : Nat := 1 <<< 28

/-- Parse one home-console image. Reject unsupported board combinations before
allocating memory. The chips are never larger than the file, and RAM has at most
8 MiB. Ignore what follows the patterns, such as the title of an old image, unless
byte 14 announces another ROM. A given region replaces the one in the header. A
given startup replaces the usual one of the board or the region. -/
def parseWith (policy : LegacyRAM) (rom : ByteArray) (region : Option Region := none)
    (startup : Option Startup := none) : Except String State := do
  let h ← header rom region
  let some board := Boards.find h.mapper h.submapper
    | throw s!"unsupported mapper {h.mapper}.{h.submapper}"
  if h.extraRom && !board.extraRom then
    throw s!"{board.name} has no use for the extra ROM that byte 14 of the header announces"
  let prgStart := if h.pins.trainer then 528 else 16
  let chrStart := prgStart + h.prgSize
  let endPos := chrStart + h.chrSize
  if rom.size > largest then throw s!"expected at most {largest} bytes, found {rom.size}"
  if endPos > rom.size then
    throw s!"the header asks for {h.prgSize} bytes of PRG ROM and {h.chrSize} bytes of CHR ROM, \
      so expected {endPos} bytes in the file, found {rom.size}"
  if endPos == rom.size && h.extraRom && !board.speechRom then
    throw "byte 14 of the header announces another ROM, but the file ends after CHR ROM"
  if !h.extraRom && board.needsExtraRom then
    throw s!"{board.name} needs an extra ROM, and byte 14 of the header announces none"
  if h.prgSize == 0 then throw "the header names no PRG ROM"
  if h.prgSize % 2048 != 0 then
    throw s!"expected a multiple of 2048 bytes of PRG ROM, found {h.prgSize}"
  if h.chrSize % 1024 != 0 then
    throw s!"expected a multiple of 1024 bytes of CHR ROM, found {h.chrSize}"
  let absent := policy == .boardDefault && !board.alwaysWork && !h.pins.battery && !h.pins.trainer
  let workSize := h.workSize.getD (if h.pins.arcade then 2048 else if absent then 0 else board.legacyWork)
  let chrRamSize := h.chrRamSize.getD
    (if h.chrSize == 0 then max board.legacyPatterns board.legacyChrRam else board.legacyChrRam)
  let chrRamSize := max chrRamSize board.alwaysPatterns
  if h.chrSize + chrRamSize == 0 && State.needsPatterns board then
    throw s!"{board.name} needs CHR ROM or CHR RAM, and the header names neither"
  let ram := zeros workSize
  let inner := zeros board.innerBytes
  -- A trainer below $6000 can cross into the work RAM.
  let low := min 512 (0x6000 - board.trainerAt)
  let start := board.trainerAt - 0x6000
  -- Each byte goes where a program would store it. Without RAM there it is lost.
  let inRam := h.pins.trainer && workSize != 0
  let cart := withRegion (region := h.region) <| Boards.State.powerOn {
    board, pins := h.pins, video := h.video, console := h.console
    prg := rom.extract prgStart chrStart
    chrRom := rom.extract chrStart endPos
    chrRam := zeros chrRamSize
    wram := if !inRam then ram else (List.range (512 - low)).foldl (init := ram) fun ram i ↦
      ram.set! ((start + i) % workSize) rom[16 + low + i]!
    ciram := zeros (if h.pins.fourScreen then 4096 else 2048)
    inner := if h.pins.trainer then rom.copySlice 16 inner (board.trainerAt - 0x5000) low else inner
    disk := if h.extraRom then rom.extract endPos rom.size else .empty }
  return (startup.map (withStartup cart)).getD cart

def parse (rom : ByteArray) : Except String State := parseWith .boardDefault rom

/-- Explicit opt-in for a known legacy HKROM board. Return an in-memory NES 2.0
image for either engine. Preserve the payload and omit any trailing iNES title. -/
def legacyMMC6Image (rom : ByteArray) : Except String ByteArray := do
  let h ← header rom
  let _ ← parse rom
  if h.nes2 then throw s!"expected a legacy iNES image, got NES 2.0 mapper {h.mapper}.{h.submapper}"
  if h.mapper != 4 then throw s!"expected mapper 4, got mapper {h.mapper}"
  if h.pins.fourScreen then throw "expected two-screen mirroring, got four screens"
  let start := if h.pins.trainer then 528 else 16
  let image := rom.extract 0 (start + h.prgSize + h.chrSize)
  let image := ((image.set! 7 8).set! 8 0x10).set! 9 0
  let image := image.set! 10 (if h.pins.battery then 0x40 else 4)
  let image := image.set! 11 (if h.chrSize == 0 then 7 else 0)
  return (List.range 4).foldl (init := image) fun image i ↦ image.set! (12 + i) 0

/-! ## Disks -/

/-- A disk system with the caller's BIOS, 8 KiB, and the sides of a `.fds` file.
The first side is in the drive. -/
def parseDisk (bios image : ByteArray) : Except String State := do
  if bios.size != 8192 then
    throw s!"expected 8192 bytes of Disk System BIOS, found {bios.size} bytes"
  let disk ← DiskTrack.tracks image
  let drive := withRegion (region := .ntsc) <| Boards.State.powerOn {
    board := famicomDiskSystem, prg := bios, disk
    chrRam := zeros 8192, wram := zeros 32768, ciram := zeros 2048 }
  return drive.insertSide 1

/-- Other boards can have a ROM where a drive has its disk. -/
def hasDrive (c : State) : Bool := !c.board.insert.isEmpty

def diskSides (c : State) : Nat := if hasDrive c then c.disk.size / DiskTrack.trackCells else 0

/-- Put a side in the drive, counted from 1. Zero ejects the disk. -/
def insertSide (c : State) (side : Nat) : Except String State := do
  if !hasDrive c then throw s!"{c.board.name} has no disk drive"
  if side > diskSides c then throw s!"expected a side from 0 to {diskSides c}, found {side}"
  return Boards.State.insertSide c side

/-- The disk with everything that the program wrote, as a `.fds` file. -/
def diskImage (c : State) : Except String ByteArray := do
  if !hasDrive c then throw s!"{c.board.name} has no disk drive"
  DiskTrack.image c.disk

/-- Send one byte from a keyboard that is plugged into the cartridge. -/
def typeKey (c : State) (code : UInt8) : Except String State := do
  if c.board.typed.isEmpty then throw s!"{c.board.name} has no keyboard"
  return Boards.State.typeKey c code

/-! ## What the operator of an arcade machine chooses -/

/-- Set the DIP switches, or the solder pads of a board. Bit 0 is switch 1. -/
def withSwitches (c : State) (switches : UInt32) : State :=
  Boards.State.remap { c with pins.switches := switches }

/-- Choose the picture processor if the header cannot name it. -/
def withVideoChip (c : State) (video : VideoChip) : State := { c with video }

end Lemurs.NES.Cartridge
