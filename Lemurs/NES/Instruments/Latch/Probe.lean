import Lemurs.NES.Console

/-! Verify CPU and PPU transfer times, then capture the eight displayed bytes
    and every native color code. The caller checks the image and the display. -/
open Lemurs.NES

private structure Transfer where
  cycle : Nat
  line : Nat
  dot : Nat
  opcode : UInt8
  port : UInt8
  d4 : UInt8
  deriving BEq, Repr

-- One-based CPU cycles including reset. Zero-based line and dot.
-- $8D is STA absolute. $AD is LDA absolute.
private def transfers : Array Transfer := #[
  ⟨17, 0, 50, 0x8d, 0, 16⟩,
  ⟨25, 0, 74, 0xad, 2, 16⟩,
  ⟨29662, 260, 325, 0xad, 2, 16⟩,
  ⟨29669, 261, 5, 0xad, 2, 16⟩,
  ⟨57060, 239, 338, 0xad, 2, 16⟩,
  ⟨57069, 240, 24, 0x8d, 0, 0⟩,
  ⟨86976, 241, 62, 0x8d, 2, 16⟩,
  ⟨87176, 242, 321, 0xad, 2, 16⟩,
  ⟨118922, 260, 79, 0x8d, 2, 16⟩,
  ⟨119122, 261, 338, 0xad, 2, 16⟩]

private def checkTiming (start : Console.State) : Except String Unit := do
  let mut s := start
  for expected in transfers do
    for _ in [:expected.cycle - s.bus.cycles] do
      if s.bus.cycles >= expected.cycle then break
      let next := Console.step s
      if next.jammed || next.bus.fault || next.bus.cycles <= s.bus.cycles then
        throw s!"machine stopped after cycle {s.bus.cycles}"
      if next.bus.cycles >= expected.cycle then
        let pc := s.cpu.pc
        unless Console.peek s (pc + 2) == 0x20 do
          throw s!"cycle {expected.cycle}: expected an absolute PPU access"
        -- Console performs the transfer just before the last PPU tick.
        let p := next.bus.ppu
        let actual : Transfer := ⟨next.bus.cycles, p.scanline, p.dot - 1,
          Console.peek s pc, Console.peek s (pc + 1), next.cpu.a.toUInt8 &&& 16⟩
        unless actual == expected do throw s!"expected {repr expected}, got {repr actual}"
      s := next

private def capture (s : Console.State) : ByteArray :=
  s.bus.ram.extract 0 8 ++ s.bus.ppu.pixels.framebuffer

def main (args : List String) : IO Unit := do
  let [image, output] := args | throw (IO.userError "expected latch.nes output.bin")
  let mut s ← IO.ofExcept (Console.load (← IO.FS.readBinFile image))
  IO.ofExcept (checkTiming s)
  for _ in [:8] do s ← IO.ofExcept (Console.runFrame s 0 0)
  let screen := capture s
  s ← IO.ofExcept (Console.runFrame s 0 0)
  unless screen == capture s do throw (IO.userError "display changed after frame 8")
  IO.FS.writeBinFile output screen
