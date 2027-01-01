import Lemurs.NES.FrameReplay
import Lemurs.NES.BenchScene

/-! An original cartridge exercises both pads, CPU interrupts, graphics,
    sprite DMA and sample DMA without a game image or downloaded fixtures. -/
namespace Lemurs.NES.Accelerator.Check
open FrameReplay

private def image (vertical dmc : Bool) : ByteArray := Id.run do
  let header : ByteArray := ⟨#[0x4e,0x45,0x53,0x1a,2,1,if vertical then 1 else 0,0,
                                0,0,0,0,0,0,0,0]⟩
  let boot : ByteArray := ⟨#[
    0x78,0xd8,0xa2,0xff,0x9a,       -- SEI, CLD, initialize the stack
    0x2c,2,0x20,0x10,0xfb,          -- wait through the two startup vblanks
    0x2c,2,0x20,0x10,0xfb,
    0xa9,0x3f,0x8d,6,0x20,0xa9,0,0x8d,6,0x20,  -- palette
    0xa2,0,0x8a,0x8d,7,0x20,0xe8,0xe0,32,0xd0,0xf7,
    0xa9,0,0x8d,6,0x20,0x8d,6,0x20,
    0xa9,0x8f,0x8d,0x10,0x40,       -- fastest sample clock
    0xa9,0x20,0x8d,0x13,0x40,
    0xa9,if dmc then 16 else 0,0x8d,0x15,0x40,
    0xa9,0x80,0x8d,0,0x20,          -- enable vblank interrupts
    0xa9,0x1e,0x8d,1,0x20,
    0x4c,0,0x81]⟩
  let loopCode : ByteArray := ⟨#[
    0xa9,1,0x8d,0x16,0x40,0xa9,0,0x8d,0x16,0x40, -- strobe
    0xad,0x16,0x40,0x85,0,0xad,0x17,0x40,0x85,1,  -- read both A buttons
    0xad,0x15,0x40,0x85,2,0x4c,0,0x81]⟩
  let nmi : ByteArray := ⟨#[
    0x48,0xe6,3,0xa5,3,0x8d,0,2,   -- count interrupts and move the sprite
    0xa9,2,0x8d,0x14,0x40,          -- OAM DMA
    0xa5,3,0x8d,5,0x20,0xa9,0,0x8d,5,0x20,
    0x68,0x40]⟩
  let mut prg : ByteArray := ⟨Array.replicate 32768 0xea⟩
  prg := boot.copySlice 0 prg 0 boot.size
  prg := loopCode.copySlice 0 prg 0x100 loopCode.size
  prg := nmi.copySlice 0 prg 0x200 nmi.size
  let vectors : ByteArray := ⟨#[0,0x82,0,0x80,0,0x82]⟩
  prg := vectors.copySlice 0 prg 0x7ffa 6
  let chr : ByteArray := ⟨(Array.range 8192).map fun i ↦ (i*17+3).toUInt8⟩
  return header ++ prg ++ chr

private def exercise (engine : Engine) (vertical dmc : Bool) : IO Unit := do
  withEngine engine (image vertical dmc) fun advance ↦ do
    for i in [1:25] do
      let frame ← try advance i (i*71).toUInt8 (i*101+1).toUInt8 .video catch e =>
        throw <| IO.userError s!"{engine.name} vertical={vertical} dmc={dmc} frame {i}: {e}"
      if i == 24 then
        unless frame.ram[3]! > 10 && frame.colors.data.any (· != 0) do
          throw <| IO.userError "cartridge did not exercise interrupts and rendering"

private def test : Picture := ⟨default,⟨#[0]⟩,⟨#[1]⟩,⟨#[2]⟩⟩
#guard (check test test).isOk
#guard !(check test { test with timing.pc := 1 }).isOk
#guard !(check test { test with timing.cycles := 1 }).isOk
#guard !(check test { test with ram := ⟨#[1]⟩ }).isOk
#guard !(check test { test with emphasis := ⟨#[1]⟩ }).isOk
#guard !(check test { test with colors := ⟨#[0]⟩ }).isOk
#guard !(decode 1 ⟨#[]⟩).isOk

-- Four output choices must produce the same CPU-visible state. Switching
-- back to full video catches stale or skipped background and sprite shifts.
private def checkCapture (engine : Engine) : IO Unit := do
  let rom := image true true
  withEngine .lean rom fun full ↦ do
    withEngine .lean rom fun selective ↦ do
      withEngine engine rom fun worker ↦ do
        for i in [1:17] do
          let one := (i * 13).toUInt8
          let two := (i + 1).toUInt8
          let capture : Capture := match i % 4 with
            | 1 => .ram
            | 2 => .rows 24 48
            | 3 => .state
            | _ => .video
          let a ← full i one two .video
          let (first, stop) ← IO.ofExcept capture.range
          let crop := fun (v : ByteArray) ↦ v.extract (first*256) (stop*256)
          let expected := {a with colors := crop a.colors, emphasis := crop a.emphasis}
          IO.ofExcept (check expected (← selective i one two capture))
          let returned := if capture == .state then
              {expected with colors := ByteArray.empty, emphasis := ByteArray.empty}
            else expected
          IO.ofExcept (check returned (← worker i one two capture) first engine.name)

#guard !(Capture.range (.rows 30 30)).isOk
#guard !(Capture.range (.rows 1 241)).isOk
#guard !(decode 1 ⟨Array.replicate 2067 0⟩ 0).isOk

-- The DMA test polls the controllers in a loop, so it cannot exercise a
-- read-only wait. This scene waits for a counter to change at each interrupt.
private def checkWaitLoop : IO Unit := do
  withEngine .compareBatched BenchScene.image fun advance ↦ do
    for i in [1:33] do
      let capture : Capture := match i % 4 with
        | 1 => .ram
        | 2 => .rows 144 168
        | 3 => .state
        | _ => .video
      let frame ← try advance i 1 0 capture catch e =>
        throw <| IO.userError s!"batched wait loop, frame {i}: {e}"
      if i == 32 then
        unless frame.ram[0]! == 28 && frame.ram[4]! == 1 do
          throw <| IO.userError "expected 28 interrupts with A held after 32 frames"

def run : IO Unit := do
  for engine in [Engine.compare, .compareBatched] do
    for vertical in [false, true] do
      for dmc in [false, true] do exercise engine vertical dmc
  for engine in [Engine.native, .batched] do checkCapture engine
  checkWaitLoop
  IO.println "Native and batched matched Lean on 96 full frames and 16 mixed requests each"
  IO.println "Batched also matched Lean on 32 frames with a read-only wait loop"

end Lemurs.NES.Accelerator.Check

def main := Lemurs.NES.Accelerator.Check.run
