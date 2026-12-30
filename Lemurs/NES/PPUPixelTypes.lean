/-! Registers and visible output of the NTSC PPU rendering pipeline. -/
namespace Lemurs.NES.PPU

structure PixelState where
  -- Row-major visible output. Color codes include greyscale. Emphasis is PPUMASK[7:5].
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
  spriteLo : UInt8 := 0
  sprites : ByteArray := ByteArray.mk (Array.replicate 256 0)
  spriteX : Nat := 0
  hitPending : Bool := false

end Lemurs.NES.PPU
