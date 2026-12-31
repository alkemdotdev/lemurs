import Lemurs.NES.PPUTypes

/-! CPU access to the eight mirrored PPU registers on a palette-readable 2C02.
Writes reach the mask and live address register two dots after the port transfer.
While rendering, a PPUDATA read starts a delayed refill from the fetch bus.
Outside rendering the port performs the transfer directly. This model omits
analog decay of OAM and sub-dot contention between consecutive CPU transfers.

https://www.nesdev.org/wiki/PPU_registers
https://www.nesdev.org/wiki/PPU_scrolling
https://github.com/christopherpow/nes-test-roms/blob/95d8f621/ppu_open_bus/readme.txt
-/
namespace Lemurs.NES.PPU

/-- Approximate 600ms at the NTSC dot clock. Actual decay varies by bit and temperature. -/
def decayDots : Nat := 3221591

def openBus (s : State) : UInt8 :=
  let low := if s.cycles < s.lowAt + decayDots then s.latch &&& 0x1f else 0
  let mid := if s.cycles < s.bit5At + decayDots then s.latch &&& 0x20 else 0
  let high := if s.cycles < s.highAt + decayDots then s.latch &&& 0xc0 else 0
  low ||| mid ||| high

private def drive (s : State) (value : UInt8) : State :=
  { s with latch := value, lowAt := s.cycles, bit5At := s.cycles, highAt := s.cycles }

/-- True denotes assertion of the active-low NMI pin. Sampling belongs to the CPU. -/
@[inline] def nmi (s : State) : Bool := s.ctrl &&& s.status &&& 0x80 != 0

/-- While rendering, the fetch sequencer owns the bus even when the CPU changes v. -/
def presentV (s : State) : State :=
  if rendering s && renderLine s then s else observe s s.v

private def increment (s : State) : State :=
  if rendering s && renderLine s then { s with v := incY (incX s.v) }
  else
    let delta := if s.ctrl &&& 4 == 0 then 1 else 32
    presentV { s with v := (s.v + delta) &&& 0x7fff }

private def readData (s : State) : UInt8 × State :=
  let addr := s.v &&& 0x3fff
  if rendering s && renderLine s then
    let value := s.buffer
    -- One more dot to M2 falling, then four dots to the external read strobe.
    (value, drive { s with refillAt := s.cycles + 5 } value)
  else if addr >= 0x3f00 then
    -- Palette RAM drives D5..0 directly while the external read refills the buffer.
    let mask := if s.mask &&& 1 == 0 then 0x3f else 0x30
    let value := (openBus s &&& 0xc0) ||| (s.palette[paletteIndex addr]! &&& mask)
    let buffer := Cartridge.ppuRead s.cart (addr - 0x1000)
    (value, increment { s with buffer, latch := value, lowAt := s.cycles, bit5At := s.cycles })
  else
    let value := s.buffer
    let (buffer, cart) := Cartridge.ppuFetch s.cart addr
    (value, increment (drive { s with buffer, cart } value))

private def writeData (s : State) (value : UInt8) : State :=
  let addr := s.v &&& 0x3fff
  if addr >= 0x3f00 then
    increment { s with palette := s.palette.set! (paletteIndex addr) (value &&& 0x3f) }
  else
    increment { s with cart := Cartridge.ppuWrite s.cart addr value }

private def readStatus (s : State) : UInt8 × State :=
  let value := (s.status &&& 0xe0) ||| (openBus s &&& 0x1f)
  let suppress := s.suppress || (s.scanline == 241 && s.dot == 0)
  (value, { s with suppress, status := s.status &&& 0x60, w := false
                   latch := value, bit5At := s.cycles, highAt := s.cycles })

private def writeOAM (s : State) (value : UInt8) : State :=
  if rendering s && renderLine s then
    -- Rendering blocks writes. Advancing the object index also clears its byte select.
    { s with oamAddr := (s.oamAddr + 4) &&& 0xfc }
  else
    let value := if s.oamAddr &&& 3 == 2 then value &&& 0xe3 else value
    { s with oam := s.oam.set! s.oamAddr value, oamAddr := (s.oamAddr + 1) &&& 255 }

private def scroll (s : State) (b : Nat) : State :=
  if s.w then
    let t := (s.t &&& 0x0c1f) ||| ((b >>> 3) <<< 5) ||| ((b &&& 7) <<< 12)
    { s with t, w := false }
  else { s with t := (s.t &&& 0x7fe0) ||| (b >>> 3), fineX := b &&& 7, w := true }

private def address (s : State) (b : Nat) : State :=
  if s.w then
    let t := (s.t &&& 0x7f00) ||| b
    { s with t, pendingAddr := t, addrAt := s.cycles + 2, w := false }
  else { s with t := (s.t &&& 255) ||| ((b &&& 63) <<< 8), w := true }

def cpuRead (s : State) (addr : Nat) : UInt8 × State :=
  match addr &&& 7 with
  | 2 => readStatus s
  | 4 =>
    let value := if rendering s && renderLine s then s.oamData else s.oam[s.oamAddr]!
    (value, drive s value)
  | 7 => readData s
  | _ => (openBus s, s)

def cpuWrite (s : State) (addr : Nat) (value : UInt8) : State :=
  let s := drive s value
  match addr &&& 7 with
  | 0 => if s.warming then s else
      { s with ctrl := value, t := (s.t &&& 0x73ff) ||| ((value.toNat &&& 3) <<< 10) }
  -- The CPU transfers on its second dot. Rendering changes on the fourth dot
  -- from that cycle boundary, two dots after the port transfer.

  | 1 => if s.warming then s else { s with pendingMask := value, maskAt := s.cycles + 2 }
  | 3 => { s with oamAddr := value.toNat }
  | 4 => writeOAM s value
  | 5 => if s.warming then s else scroll s value.toNat
  | 6 => if s.warming then s else address s value.toNat
  | 7 => writeData s value
  | _ => s

end Lemurs.NES.PPU
