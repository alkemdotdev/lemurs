import Lemurs.NES.Console
import Lemurs.Hardware.MOS6502.Step

/-! Public synthetic fixtures. The timers exclude setup and output checks. -/
namespace Bench

open Lemurs.NES Lemurs.Hardware.MOS6502

-- INX, TXA, EOR #$55, STA $0200,X, JMP $8000. Sixteen full page sweeps.
private def cpuStart : Machine ByteArray :=
  let program : ByteArray := ⟨#[0xe8,0x8a,0x49,0x55,0x9d,0,2,0x4c,0,0x80]⟩
  { cpu := ⟨0x8000,0,0,0,0x24,0xfd⟩
    bus := program.copySlice 0 ⟨Array.replicate 65536 0⟩ 0x8000 program.size }

private def cpu (s : Machine ByteArray) : Machine ByteArray :=
  let memory : Lemurs.Hardware.MOS6502.Bus ByteArray := {
    read := fun bytes addr => (bytes[addr.toNat]!, bytes)
    write := fun bytes addr v => bytes.set! addr.toNat v }
  (20480 : Nat).repeat (step .nes memory) s

private def checkCPU (s : Machine ByteArray) : IO Unit := do
  unless !s.jammed && s.cpu == { cpuStart.cpu with a := 0x55 } do
    throw <| IO.userError s!"expected PC $8000, A $55, X 0 after 20480 instructions, got {repr s.cpu}"
  for i in [:256] do
    let expected := i.toUInt8 ^^^ 0x55
    let actual := s.bus[0x200+i]!
    unless expected == actual do
      throw <| IO.userError s!"CPU page 2 byte {i}: expected {expected}, got {actual}"

-- Start at pre-render dot 0. A solid 8×8 sprite covers alternating stripes.
-- A high strobe makes each LDA $4016 read the current A button.
private def scene : PPU.State := Id.run do
  let program : ByteArray := ⟨#[0xa9,1,0x8d,0x16,0x40,0xad,0x16,0x40,0x29,1,0x85,0,0x4c,5,0x80]⟩
  let mut cart : Cartridge.State := {}
  cart := { cart with prg := program.copySlice 0 cart.prg 0 program.size }
  for i in [:8] do
    cart := Cartridge.ppuWrite cart i 0xaa
    cart := Cartridge.ppuWrite cart (24+i) 0xff
  let sprite : ByteArray := ⟨#[7,1,0,12]⟩
  return { cart, mask := 0x1e, scanline := 261
           oam := sprite.copySlice 0 ⟨Array.replicate 256 0xff⟩ 0 4
           palette := ⟨(Array.range 32).map Nat.toUInt8⟩ }

private def checkPicture (s : PPU.State) (dot : Nat) : IO Unit := do
  unless s.frame == 1 && s.scanline == 240 && s.dot == dot && s.cycles == 82181 + dot do
    throw <| IO.userError s!"expected frame 1 at 240:{dot}, got {s.frame} at {s.scanline}:{s.dot} after {s.cycles} dots"
  for i in [:256*240] do
    let x := i % 256
    let y := i / 256
    let expected : UInt8 := if 12 ≤ x && x < 20 && 8 ≤ y && y < 16 then 18 else (1 - x%2).toUInt8
    let actual := s.pixels.framebuffer[i]!
    unless expected == actual && s.pixels.emphasis[i]! == 0 do
      throw <| IO.userError s!"pixel ({x},{y}): expected {expected}/0, got {actual}/{s.pixels.emphasis[i]!}"

private def console : Console.State :=
  { cpu := ⟨0x8000,0,0,0,0x24,0xfd,fun _ => 0⟩, bus := { ppu := scene } }

-- An opaque call and an observable store keep pure computation between clock reads.
@[noinline] private def timed (f : α → β) (input : α) : IO (Nat × β) := do
  let result ← IO.mkRef (none : Option β)
  let start ← IO.monoNanosNow
  result.set (some (f input))
  let stop ← IO.monoNanosNow
  let some out ← result.get | throw (IO.userError "no result")
  return (stop - start, out)

def run : IO Unit := do
  for i in [:13] do
    let (a, m) ← timed cpu cpuStart
    checkCPU m
    let (b, p) ← timed (fun s => (82181 : Nat).repeat PPU.tick s) scene
    checkPicture p 0
    let pad := (i%2).toUInt8
    let (c, result) ← timed (fun s => Console.runFrame s pad 0) console
    let s ← IO.ofExcept result
    checkPicture s.bus.ppu 1
    unless s.bus.cycles == 27394 && s.cpu.pc == 0x8008 && s.bus.ram[0]! == pad do
      throw <| IO.userError s!"expected 27394 cycles, PC 32776, RAM[0] {pad}, got {s.bus.cycles}, {s.cpu.pc}, {s.bus.ram[0]!}"
    if i > 1 then IO.println s!"{a} {b} {c}"

end Bench

def main := Bench.run
