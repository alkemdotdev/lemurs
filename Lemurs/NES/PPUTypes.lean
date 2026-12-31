import Lemurs.NES.Cartridge
import Lemurs.NES.PPUPixelTypes

/-! State shared by the CPU interface and rendering circuits of an NTSC 2C02.
The position names the last dot reached. `cycles` counts actual dots, including
blanking and excluding the missing dot on odd rendered frames. -/
namespace Lemurs.NES.PPU

/-- Approximate 600ms at the NTSC dot clock. -/
def decayDots : Nat := 3221591

/-- Lifetime of each PPU data latch bit in dots since the last drive.
    The defaults are estimates. Use a fixed profile throughout a run. -/
structure LatchRetention where
  d0 : Nat := decayDots
  d1 : Nat := decayDots
  d2 : Nat := decayDots
  d3 : Nat := decayDots
  d4 : Nat := decayDots
  d5 : Nat := decayDots
  d6 : Nat := decayDots
  d7 : Nat := decayDots

structure State where
  cart : Cartridge.State
  frame : Nat := 0
  odd : Bool := false
  scanline : Nat := 0
  dot : Nat := 0
  cycles : Nat := 0
  pixels : PixelState := {}
  ctrl : UInt8 := 0
  mask : UInt8 := 0
  status : UInt8 := 0
  suppress : Bool := false
  warming : Bool := false
  -- Current and temporary scroll registers share the CPU address port.
  v : Nat := 0
  t : Nat := 0
  fineX : Nat := 0
  w : Bool := false
  pendingAddr : Nat := 0
  addrAt : Nat := 0
  pendingMask : UInt8 := 0
  maskAt : Nat := 0
  buffer : UInt8 := 0
  refillAt : Nat := 0
  retention : LatchRetention := {}
  -- Three timestamps suffice because each CPU read drives either D7..5, D5..0 or all bits.
  latch : UInt8 := 0
  lowAt : Nat := 0
  bit5At : Nat := 0
  highAt : Nat := 0
  oamAddr : Nat := 0
  oamData : UInt8 := 0
  -- Row left selected when rendering stopped during secondary OAM clear.
  frozenOamRow : Nat := 0
  oam : ByteArray := ByteArray.mk (Array.replicate 256 0)
  palette : ByteArray := ByteArray.mk (Array.replicate 32 0)

@[inline] def rendering (s : State) : Bool := s.mask &&& 0x18 != 0

@[inline] def renderLine (s : State) : Bool := s.scanline < 240 || s.scanline == 261

/-- Present the external address lines even for a fetch whose data will be discarded. -/
@[inline] def observe (s : State) (addr : Nat) : State :=
  { s with cart := Cartridge.observe s.cart (addr &&& 0x3fff) s.cycles }

/-- The four sprite color-zero entries alias their background counterparts. -/
@[inline] def paletteIndex (addr : Nat) : Nat :=
  if addr &&& 3 == 0 then addr &&& 15 else addr &&& 31

@[inline] def incX (v : Nat) : Nat :=
  if v &&& 31 == 31 then (v &&& 0x7fe0) ^^^ 0x0400 else v + 1

/-- Coarse Y wraps at row 29 with a nametable toggle, or at 31 without one. -/
@[inline] def incY (v : Nat) : Nat :=
  if v &&& 0x7000 != 0x7000 then v + 0x1000
  else
    match (v >>> 5) &&& 31 with
    | 29 => (v &&& 0x0c1f) ^^^ 0x0800
    | 31 => v &&& 0x0c1f
    | _ => (v &&& 0x0fff) + 32

end Lemurs.NES.PPU
