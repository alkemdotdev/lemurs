/-!
NTSC NROM, CNROM, PxROM (MMC2), TxROM (Sharp and NEC MMC3) and HKROM (MMC6).
The PPU presents addresses with `observe` separately from transferring data.
The profile starts with zero RAM, linear MMC3 CHR slots and enabled WRAM except on MMC6. Save files
and battery persistence across power cycles are outside the machine state.

* https://www.nesdev.org/wiki/INES
* https://www.nesdev.org/wiki/NES_2.0
* https://www.nesdev.org/wiki/Submapper
* https://www.nesdev.org/wiki/NROM
* https://www.nesdev.org/wiki/CNROM
* https://www.nesdev.org/wiki/MMC2
* https://www.nesdev.org/wiki/MMC6
* https://www.nesdev.org/wiki/MMC3#IRQ_Specifics
* https://forums.nesdev.org/viewtopic.php?p=310935#p310935
* https://forums.nesdev.org/viewtopic.php?p=311338#p311338 (the MMC6 counter)
-/

namespace Lemurs.NES.Cartridge

private def zeros (n : Nat) : ByteArray := ⟨Array.replicate n 0⟩

/-- Each half of the pattern table has two bank registers. Power-on values
are a profile choice. Both halves start on FD, with all banks set to zero. -/
structure MMC2 where
  prg : UInt8 := 0
  lowFD : UInt8 := 0
  lowFE : UInt8 := 0
  highFD : UInt8 := 0
  highFE : UInt8 := 0
  lowSelectFE : Bool := false
  highSelectFE : Bool := false
  deriving Inhabited

/-- Headers distinguish the common IRQ types but cannot identify every
    die revision. Set this field explicitly for a known revision A. MMC6
    interrupts at zero like Sharp B/C and clears its counter like NEC B/C. -/
inductive MMC3Chip where
  | sharpBC | sharpA | necBC | necA | mmc6
  deriving Inhabited, BEq, Repr

private def MMC3Chip.reloadBits : MMC3Chip → UInt8
  | .sharpBC | .sharpA => 0x80
  | .necA => 0xf0
  | .necBC | .mmc6 => 0xff

/-- Whether a clock that leaves the counter at zero interrupts again.
    The other chips need a transition to zero. -/
private def MMC3Chip.interruptsAtZero (chip : MMC3Chip) : Bool :=
  chip == .sharpBC || chip == .mmc6

/-- The default is a blank NROM-256 development board with CHR RAM. -/
structure State where
  mapper : Nat := 0
  submapper : Nat := 0
  prg : ByteArray := zeros 32768
  chr : ByteArray := zeros 8192
  chrRam : Bool := true
  wram : ByteArray := zeros 8192
  ciram : ByteArray := zeros 2048
  vertical : Bool := false
  fourScreen : Bool := false
  conflicts : Bool := true
  chrBank : UInt8 := 0
  mmc2 : MMC2 := {}
  chip : MMC3Chip := .sharpBC
  select : UInt8 := 0
  banks : ByteArray := ⟨#[0, 2, 4, 5, 6, 7, 0, 1]⟩
  ramControl : UInt8 := 0x80
  latch : UInt8 := 0
  counter : UInt8 := 0
  -- A forced reload needs one more qualified edge before it can re-arm.
  reload : Bool := false
  reloadBlocked : Bool := false
  enabled : Bool := false
  pending : Bool := false
  a12 : Bool := false
  lowSince : Nat := 0
  /-- Falling M2 edges at dots 3, 6, … for phase 0. Phases 1 and 2 shift them later. -/
  m2Phase : Nat := 0
  deriving Inhabited

private def prgOffset (c : State) (addr : Nat) : Nat :=
  if c.mapper == 9 then
    if addr < 0xa000 then ((c.mmc2.prg.toNat <<< 13) + (addr &&& 0x1fff)) % c.prg.size
    else c.prg.size - (0x10000 - addr)
  else if c.mapper != 4 then (addr - 0x8000) % c.prg.size
  else
    let slot := (addr >>> 13) &&& 3
    let count := c.prg.size >>> 13
    let bank := if slot == 3 then count - 1
      else if slot == 1 then c.banks[7]!.toNat &&& 63
      else if (slot == 0) == (c.select &&& 0x40 == 0) then c.banks[6]!.toNat &&& 63
      else count - 2
    ((bank % count) <<< 13) + (addr &&& 0x1fff)

private def isMMC6 (c : State) : Bool := c.mapper == 4 && c.submapper == 1

-- A9 selects the half. A10 and A11 are unconnected on the internal RAM.
private def mmc6Permissions (c : State) (offset : Nat) : UInt8 :=
  if offset < 512 then c.ramControl >>> 4 else c.ramControl >>> 6

private def mmc6Read (c : State) (offset : Nat) (openBus : UInt8) : UInt8 :=
  if c.ramControl &&& 0xa0 == 0 then openBus
  else if mmc6Permissions c offset &&& 2 == 0 then 0
  else c.wram[offset]!

def cpuRead (c : State) (addr : Nat) (openBus : UInt8) : UInt8 :=
  if addr >= 0x8000 && addr <= 0xffff then c.prg[prgOffset c addr]!
  else if isMMC6 c then
    if addr < 0x7000 || addr >= 0x8000 then openBus else mmc6Read c (addr % 1024) openBus
  else if addr >= 0x6000 && addr < 0x8000 && c.ramControl &&& 0x80 != 0 && !c.wram.isEmpty then
    c.wram[(addr - 0x6000) % c.wram.size]!
  else openBus

/-- At one value on the bus, all four 1 KiB windows read alike in every
permission state. Two reads in a program can find different values there,
because the last address byte stays on the bus. -/
theorem mmc6_read_mirror (c : State) (mapper : c.mapper = 4) (sub : c.submapper = 1)
    (bus : UInt8) (offset : Fin 1024) (window : Fin 4) :
    cpuRead c (0x7000 + window.val * 1024 + offset.val) bus =
      cpuRead c (0x7000 + offset.val) bus := by
  have read (n : Nat) (lo : 0x7000 ≤ n) (hi : n < 0x8000) :
      cpuRead c n bus = mmc6Read c (n % 1024) bus := by
    simp [cpuRead, isMMC6, mapper, sub, Nat.not_lt.mpr lo, Nat.not_le.mpr hi]
  rw [read _ (by omega) (by omega), read _ (by omega) (by omega)]
  congr 1
  omega

private def writeMMC2 (c : State) (addr : Nat) (v : UInt8) : State :=
  let m := c.mmc2
  let bank := v &&& 0x1f
  match addr >>> 12 with
  | 0xa => { c with mmc2 := { m with prg := v &&& 0xf } }
  | 0xb => { c with mmc2 := { m with lowFD := bank } }
  | 0xc => { c with mmc2 := { m with lowFE := bank } }
  | 0xd => { c with mmc2 := { m with highFD := bank } }
  | 0xe => { c with mmc2 := { m with highFE := bank } }
  | 0xf => { c with vertical := v &&& 1 == 0 }
  | _ => c

def cpuWrite (c : State) (addr : Nat) (v : UInt8) : State :=
  if addr < 0x6000 || addr > 0xffff then c
  else if addr < 0x8000 then
    if isMMC6 c then
      if addr < 0x7000 || mmc6Permissions c (addr % 1024) &&& 3 != 3 then c
      else { c with wram := c.wram.set! (addr % 1024) v }
    else if c.wram.isEmpty || c.ramControl &&& 0xc0 != 0x80 then c
    else { c with wram := c.wram.set! ((addr - 0x6000) % c.wram.size) v }
  else if c.mapper == 3 then
    { c with chrBank := if c.conflicts then v &&& cpuRead c addr 0 else v }
  else if c.mapper == 9 then writeMMC2 c addr v
  else if c.mapper != 4 then c
  else match addr &&& 0xe001 with
    -- MMC6 holds the permission register clear while bank select bit 5 is low.
    | 0x8000 =>
      let control := if isMMC6 c && v &&& 0x20 == 0 then 0 else c.ramControl
      { c with select := v, ramControl := control }
    | 0x8001 => { c with banks := c.banks.set! (c.select.toNat &&& 7) v }
    | 0xa000 => if c.fourScreen || c.submapper == 2 then c else { c with vertical := v &&& 1 == 0 }
    | 0xa001 =>
      if isMMC6 c && c.select &&& 0x20 == 0 then c else { c with ramControl := v }
    | 0xc000 => { c with latch := v }
    | 0xc001 =>
      -- Every write sets the high bits, including during the inhibit window.
      { c with counter := c.counter ||| c.chip.reloadBits, reload := !c.reloadBlocked }
    | 0xe000 => { c with enabled := false, pending := false }
    | _ => { c with enabled := true }

private def chrOffset (c : State) (addr : Nat) : Nat :=
  if c.mapper == 4 then
    let slot := (addr >>> 10) ^^^ (if c.select &&& 0x80 == 0 then 0 else 4)
    let bank := if slot < 4 then
        (c.banks[slot >>> 1]!.toNat &&& 0xfe) ||| (slot &&& 1)
      else c.banks[slot - 2]!.toNat
    ((bank <<< 10) + (addr &&& 0x3ff)) % c.chr.size
  else if c.mapper == 3 then ((c.chrBank.toNat <<< 13) + addr) % c.chr.size
  else if c.mapper == 9 then
    let m := c.mmc2
    let bank := if addr < 0x1000 then (if m.lowSelectFE then m.lowFE else m.lowFD)
      else if m.highSelectFE then m.highFE else m.highFD
    ((bank.toNat <<< 12) + (addr &&& 0xfff)) % c.chr.size
  else addr % c.chr.size

private def ntOffset (c : State) (addr : Nat) : Nat :=
  if c.fourScreen then addr &&& 0xfff
  else if c.vertical then addr &&& 0x7ff
  else ((addr >>> 1) &&& 0x400) ||| (addr &&& 0x3ff)

/-- Inspect the current mapping without asserting the read strobe. -/
def ppuRead (c : State) (addr : Nat) : UInt8 :=
  let a := addr &&& 0x3fff
  if a < 0x2000 then c.chr[chrOffset c a]!
  else if a < 0x3f00 then c.ciram[ntOffset c a]!
  else 0

private def latchMMC2 (c : State) (a : Nat) : State :=
  let m := c.mmc2
  if a == 0x0fd8 then { c with mmc2 := { m with lowSelectFE := false } }
  else if a == 0x0fe8 then { c with mmc2 := { m with lowSelectFE := true } }
  else if a >= 0x1fd8 && a <= 0x1fdf then { c with mmc2 := { m with highSelectFE := false } }
  else if a >= 0x1fe8 && a <= 0x1fef then { c with mmc2 := { m with highSelectFE := true } }
  else c

/-- Complete a PPU read. The triggering byte comes from the old bank.
Only the next transfer sees the new MMC2 selection. -/
@[inline] def ppuFetch (c : State) (addr : Nat) : UInt8 × State :=
  (ppuRead c addr, if c.mapper == 9 then latchMMC2 c (addr &&& 0x3fff) else c)

def ppuWrite (c : State) (addr : Nat) (v : UInt8) : State :=
  let a := addr &&& 0x3fff
  if a < 0x2000 then
    if c.chrRam then { c with chr := c.chr.set! (chrOffset c a) v } else c
  else if a < 0x3f00 then { c with ciram := c.ciram.set! (ntOffset c a) v }
  else c

/-- Count falling M2 edges in (lowSince, dot]. Present the raw PPU address
before mirroring, including addresses from CPU-driven PPU accesses. -/
def observe (c : State) (addr : Nat) (dot : Nat) : State :=
  if c.mapper != 4 then c
  else
    let high := addr &&& 0x1000 != 0
    if high == c.a12 then c
    else if !high then { c with a12 := false, lowSince := dot }
    else if (dot - c.m2Phase) / 3 < (c.lowSince - c.m2Phase) / 3 + 3 then
      { c with a12 := true }
    else
      let next := if c.counter == 0 || c.reload then c.latch else c.counter - 1
      let fire := next == 0 && (c.chip.interruptsAtZero || c.counter != 0)
      { c with a12 := true, counter := next, reload := false, reloadBlocked := c.reload
               pending := c.pending || (c.enabled && fire) }

def irq (c : State) : Bool := c.pending

/-- The console's reset button does not drive a reset pin on these boards. -/
def softReset (c : State) : State := c

/-- iNES byte 8 seldom distinguishes absent RAM from one 8 KiB bank.
Compatibility follows the iNES convention on every supported mapper. Board
default omits unrequested WRAM on NROM, CNROM and PxROM and assumes one bank
on TxROM. Both honor battery, trainer and explicit sizes.
NES 2.0 always uses the sizes in the header. -/
inductive LegacyRAM where
  | compatibility
  | boardDefault
  deriving BEq, Repr

private def romBytes (unit lo hi : Nat) : Nat :=
  if hi == 15 then (1 <<< (lo >>> 2)) * (2 * (lo &&& 3) + 1)
  else (hi * 256 + lo) * unit

private def ramBytes (b : Nat) : Except String Nat := do
  if b &&& 15 != 0 && b >>> 4 != 0 then
    throw "separate volatile and nonvolatile RAM chips are unsupported"
  let shift := (b &&& 15) ||| (b >>> 4)
  return if shift == 0 then 0 else 64 <<< shift

private def chipSize (n lo hi : Nat) : Bool :=
  n >= lo && n <= hi && n &&& (n - 1) == 0

/-- Parse one NTSC home-console image. Reject unsupported board combinations
before allocating memory. Traditional iNES images may contain a trailing title. -/
def parseWith (policy : LegacyRAM) (rom : ByteArray) : Except String State := do
  let b := fun (i : Nat) => rom[i]!.toNat
  if rom.size < 16 then throw "truncated iNES header"
  if b 0 != 0x4e || b 1 != 0x45 || b 2 != 0x53 || b 3 != 0x1a then
    throw "missing iNES signature"
  let nes2 := b 7 &&& 0x0c == 8
  if b 7 &&& 3 != 0 then throw "expected a standard NES or Famicom"
  if nes2 then
    if b 12 != 0 && b 12 != 2 then throw "image does not support NTSC"
    if b 13 != 0 || b 15 >= 64 then throw "reserved NES 2.0 header bits set"
    let battery := b 6 &&& 2 != 0
    if battery != (b 10 >= 16 || b 11 >= 16) then throw "inconsistent NES 2.0 battery flag"
    if b 14 != 0 then throw "miscellaneous ROMs are unsupported"
  else
    if b 7 &&& 0x0c != 0 || b 12 + b 13 + b 14 + b 15 != 0 then
      throw "ambiguous legacy iNES header"
    if b 9 &&& 1 != 0 then throw "expected NTSC iNES"
  let mapper := (b 6 >>> 4) ||| (b 7 &&& 240) ||| (if nes2 then (b 8 &&& 15) <<< 8 else 0)
  let submapper := if nes2 then b 8 >>> 4 else 0
  unless (mapper == 0 && submapper == 0) || (mapper == 3 && submapper <= 2) ||
      (mapper == 4 && (submapper <= 2 || submapper == 4)) ||
      (mapper == 9 && submapper == 0) do
    throw s!"unsupported mapper {mapper}.{submapper}"
  let hi := if nes2 then b 9 else 0
  let prgSize := romBytes 16384 (b 4) (hi &&& 15)
  let chrSize := romBytes 8192 (b 5) (hi >>> 4)
  let trainer := b 6 &&& 4 != 0
  let prgStart := if trainer then 528 else 16
  let chrStart := prgStart + prgSize
  let endPos := chrStart + chrSize
  if endPos > rom.size then throw "truncated trainer, PRG ROM or CHR ROM"
  let extra := rom.size - endPos
  if extra != 0 && (nes2 || (extra != 127 && extra != 128)) then
    throw "unexpected data after CHR"
  let noDefault := policy == .boardDefault && mapper != 4 && b 6 &&& 6 == 0
  let wramSize ← if nes2 then ramBytes (b 10) else
    pure (if b 8 == 0 && noDefault then 0 else max 1 (b 8) * 8192)
  let chrRamSize ← if nes2 then ramBytes (b 11) else pure (if chrSize == 0 then 8192 else 0)
  if wramSize > 8192 || (trainer && wramSize < 512) then throw "unsupported WRAM size"
  let mmc6 := mapper == 4 && submapper == 1
  if mmc6 && (wramSize != 1024 || b 6 &&& 8 != 0) then
    throw "MMC6 requires 1 KiB of work RAM and two-screen mirroring"
  if mapper == 9 && (chrSize == 0 || b 6 &&& 8 != 0) then
    throw "MMC2 requires CHR ROM and switchable two-screen mirroring"
  let (prgMin, prgMax, chrMax) := match mapper with
    | 3 => (16384, 32768, 2097152)
    | 4 => (32768, 524288, 262144)
    | 9 => (32768, 131072, 131072)
    | _ => (16384, 32768, 8192)
  if !chipSize prgSize prgMin prgMax then throw "unsupported PRG ROM size"
  if (chrSize == 0) == (chrRamSize == 0) ||
      !chipSize (chrSize + chrRamSize) 8192 chrMax then
    throw "expected one addressable CHR ROM or CHR RAM"
  let ram := zeros wramSize
  let fourScreen := b 6 &&& 8 != 0
  return {
    ramControl := if mmc6 then 0 else 0x80
    mapper, submapper, fourScreen, vertical := b 6 &&& 1 != 0
    chip := if mmc6 then .mmc6 else if mapper == 4 && submapper == 4 then .necBC else .sharpBC
    prg := rom.extract prgStart chrStart
    chr := if chrSize == 0 then zeros chrRamSize else rom.extract chrStart endPos
    chrRam := chrSize == 0
    ciram := zeros (if fourScreen then 4096 else 2048)
    wram := if trainer then rom.copySlice 16 ram (0x1000 % wramSize) 512 else ram
    conflicts := mapper == 3 && submapper != 1
  }

def parse (rom : ByteArray) : Except String State := parseWith .boardDefault rom

/-- Explicit opt-in for a known legacy HKROM board. Return an in-memory NES 2.0
image for either engine. Preserve the payload and omit any trailing iNES title. -/
def legacyMMC6Image (rom : ByteArray) : Except String ByteArray := do
  let c ← parse rom
  if rom[7]! != 0 then
    throw s!"expected a legacy iNES image, got NES 2.0 mapper {c.mapper}.{c.submapper}"
  if c.mapper != 4 then throw s!"expected mapper 4, got mapper {c.mapper}"
  if c.fourScreen then throw "expected two-screen mirroring, got four screens"
  let start := if rom[6]! &&& 4 != 0 then 528 else 16
  let image := rom.extract 0 (start + c.prg.size + (if c.chrRam then 0 else c.chr.size))
  let image := ((image.set! 7 8).set! 8 0x10).set! 9 0
  let image := image.set! 10 (if rom[6]! &&& 2 != 0 then 0x40 else 4)
  return image.set! 11 (if c.chrRam then 7 else 0)

end Lemurs.NES.Cartridge
