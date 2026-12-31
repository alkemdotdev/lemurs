import Lemurs.NES.Console

/-! An original PxROM probe for the independent TetaNES comparison in Console.md. -/
namespace Lemurs.NES.Tests.MMC2

private def write (addr : Nat) (value : UInt8) : ByteArray :=
  ⟨#[0xa9, value, 0x8d, addr.toUInt8, (addr >>> 8).toUInt8]⟩

private def point (addr : Nat) : ByteArray :=
  write 0x2006 (addr >>> 8).toUInt8 ++ write 0x2006 addr.toUInt8

-- LDA absolute, STA zero page,X, INX. Preserve the samples in execution order.
private def sample (addr : Nat) : ByteArray :=
  ⟨#[0xad, addr.toUInt8, (addr >>> 8).toUInt8, 0x95, 0, 0xe8]⟩

private def program : ByteArray := Id.run do
  let waitVBlank : ByteArray := ⟨#[0x2c, 2, 0x20, 0x10, 0xfb]⟩
  let mut code : ByteArray := ⟨#[0x78, 0xa2, 0]⟩ -- SEI, LDX #0
  code := code ++ waitVBlank ++ waitVBlank ++ sample 0x8000 ++ write 0xafff 0xfa
  for addr in [0x8000, 0xa000, 0xc000, 0xe000] do code := code ++ sample addr
  code := code ++ write 0xb000 1 ++ write 0xc000 2 ++ write 0xd000 3 ++ write 0xe000 31
  -- Present FE but read elsewhere, then explicitly read FD to resynchronize.
  let discard : ByteArray := ⟨#[0xad, 7, 0x20]⟩
  code := code ++ point 0x0fe8 ++ point 0 ++ discard ++ sample 0x2007
  code := code ++ point 0x0fd8 ++ discard
  for addr in [0x0fe8, 0x0fd9, 0x0fd8, 0x0fe9, 0x1fef, 0x1fd8, 0x1fe8, 0x1fdf] do
    -- Discard the old buffer. Sample the requested byte and its successor.
    code := code ++ point addr ++ discard
    code := code ++ sample 0x2007 ++ sample 0x2007
  -- Fetch FE, 00, FD, 00 from the upper pattern table on each of eight rows.
  code := code ++ point 0x3f00 ++ write 0x2007 0x0f ++ write 0x2007 1
  code := code ++ write 0x2007 2 ++ write 0x2007 0x21
  code := code ++ point 0x2000 ++ write 0x2007 0xfe ++ write 0x2007 0 ++ write 0x2007 0xfd
  code := code ++ point 0 ++ write 0x2000 0x10 ++ write 0x2001 0x0a
  let loop := 0xe100 + code.size
  return code ++ (⟨#[0x4c, loop.toUInt8, (loop >>> 8).toUInt8]⟩ : ByteArray)

def image : ByteArray :=
  let header : ByteArray := ⟨#[0x4e,0x45,0x53,0x1a,8,16,0x90,0,0,0,0,0,0,0,0,0]⟩
  let prg : ByteArray := ⟨(Array.range 131072).map fun i => (i >>> 13).toUInt8⟩
  let prg := program.copySlice 0 prg 0x1e100 program.size
  let chr : ByteArray := ⟨(Array.range 131072).map fun i => (i >>> 12).toUInt8⟩
  header ++ ((prg.set! 0x1fffc 0).set! 0x1fffd 0xe1) ++ chr

def trace (rom : ByteArray) : Except String ByteArray := do
  let mut s ← Console.load rom
  for _ in [:4] do s ← Console.runFrame s 0 0
  let expected : ByteArray := ⟨#[0,10,13,14,15, 1, 1,2,2,2,2,1,1,1, 3,31,31,3,3,31,31,3]⟩
  let samples := s.bus.ram.extract 0 expected.size
  for i in [:samples.size] do
    if samples[i]! != expected[i]! then
      throw s!"sample {i}: expected {expected[i]!}, got {samples[i]!}"
  return samples ++ s.bus.ppu.pixels.framebuffer

end Lemurs.NES.Tests.MMC2

open Lemurs.NES.Tests.MMC2

def main : IO Unit := do
  let data ← IO.ofExcept (trace image)
  (← IO.getStdout).write (image ++ data)
