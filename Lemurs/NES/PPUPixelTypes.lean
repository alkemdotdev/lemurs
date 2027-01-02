/-! Registers and visible output of the PPU rendering pipeline. -/
namespace Lemurs.NES.PPU

structure PixelState where
  -- Output begins at this scanline. Empty planes request state only.
  firstRow : Nat := 0
  -- Row-major visible output. Color codes include greyscale. Bits 0, 1 and 2 of
  -- the other plane emphasize red, green and blue in every region.
  framebuffer : ByteArray := ByteArray.mk (Array.replicate (256 * 240) 0)
  emphasis : ByteArray := ByteArray.mk (Array.replicate (256 * 240) 0)
  -- Address presented on the first dot of each two-dot memory fetch.
  fetchAddr : Nat := 0
  tile : UInt8 := 0
  tileAttr : UInt8 := 0
  pattern : UInt8 := 0
  bgLo : UInt16 := 0
  bgHi : UInt16 := 0
  attrLo : UInt16 := 0
  attrHi : UInt16 := 0
  -- Secondary OAM is filled while the previous scanline's sprite rows shift out.
  secondary : ByteArray := ByteArray.mk (Array.replicate 32 0xff)
  used : Nat := 0
  evalDone : Bool := false
  overflowReads : Nat := 0
  zeroSelected : Bool := false
  oam2Addr : Nat := 0
  oam2Full : Bool := false
  oam2Inc : Bool := false
  spriteY : UInt8 := 0xff
  spriteTile : UInt8 := 0xff
  spriteAttr : UInt8 := 0xff
  -- Each byte lane represents one of the eight independent sprite units.
  spriteX : UInt64 := 0
  spriteCounting : Bool := false
  spriteLo : UInt64 := 0
  spriteHi : UInt64 := 0
  spriteFlags : UInt64 := 0
  hitPending : Bool := false

end Lemurs.NES.PPU
