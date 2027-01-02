import Lemurs.NES.FrameReplay
import Lemurs.NES.BenchScene

/-! An original cartridge exercises both pads, CPU interrupts, graphics,
    sprite DMA and sample DMA without a game image or downloaded fixtures. -/
namespace Lemurs.NES.Accelerator.Check
open FrameReplay

private def image (vertical dmc : Bool) (half : Bool := false) : ByteArray := Id.run do
  let header : ByteArray := ⟨#[0x4e,0x45,0x53,0x1a,if half then 1 else 2,1,if vertical then 1 else 0,0,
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
  -- The code sits at $8000 and the vectors at $fffa on both boards.
  if half then prg := vectors.copySlice 0 (prg.extract 0 0x4000) 0x3ffa 6
  let chr : ByteArray := ⟨(Array.range 8192).map fun i ↦ (i*17+3).toUInt8⟩
  return header ++ prg ++ chr

private def exercise (engine : Engine) (vertical dmc half : Bool) : IO Unit := do
  withEngine engine (image vertical dmc half) fun advance ↦ do
    for i in [1:25] do
      let frame ← try advance i (i*71).toUInt8 (i*101+1).toUInt8 .video catch e =>
        throw <| IO.userError s!"{engine.name} vertical={vertical} dmc={dmc} half={half} frame {i}: {e}"
      if i == 24 then
        unless frame.ram[3]! > 10 && frame.colors.data.any (· != 0) do
          throw <| IO.userError "cartridge did not exercise interrupts and rendering"

/-- The same program on the other consoles. The header is an old one, so the region and
    the startup also pass through the worker's options. -/
private def checkConsole (engine : Engine) (region : Region) (startup : Option Startup) :
    IO Unit := do
  withEngine engine (image true true) (region := some region) (startup := startup) fun advance ↦ do
    let mut ends := #[]
    for i in [1:17] do
      let frame ← try advance i (i*71).toUInt8 (i*101+1).toUInt8 .video catch e =>
        throw <| IO.userError s!"{engine.name} {region.name} {repr startup} frame {i}: {e}"
      ends := ends.push (frame.boundary region)
      -- Row 0 and two pixels at either side stay black on the PAL encoders.
      let border := [0, 128, 255, 256, 511, 61184, 61439].map (frame.colors[·]!)
      if i == 16 then
        unless border.all (· == Region.borderColor) && frame.colors[130*256 + 2]! != 0 do
          throw <| IO.userError s!"{region.name}: unexpected border {border}"
    unless ends[15]! - ends[3]! == 12 * region.lines * 341 do
      throw <| IO.userError s!"{region.name}: 12 pictures last {ends[15]! - ends[3]!} dots"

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
  withEngine .compareEventDriven BenchScene.image fun advance ↦ do
    for i in [1:33] do
      let capture : Capture := match i % 4 with
        | 1 => .ram
        | 2 => .rows 144 168
        | 3 => .state
        | _ => .video
      let frame ← try advance i 1 0 capture catch e =>
        throw <| IO.userError s!"event-driven wait loop, frame {i}: {e}"
      if i == 32 then
        unless frame.ram[0]! == 28 && frame.ram[4]! == 1 do
          throw <| IO.userError "expected 28 interrupts with A held after 32 frames"

-- Both cartridges switch the first background tile between solid colors
-- each vblank. On MMC3 the sprite table also raises an IRQ in visible lines.
private def mapperImage (mmc3 : Bool) : ByteArray := Id.run do
  let header : ByteArray := ⟨#[0x4e,0x45,0x53,0x1a,2,2,if mmc3 then 0x41 else 0x31,
                              0,0,0,0,0,0,0,0,0]⟩
  let boot : ByteArray := ⟨#[
    0x78,0xd8,0xa2,0xff,0x9a,0xa9,0x40,0x8d,0x17,0x40,  -- mask APU IRQ
    0xa9,0,0x85,0,0x85,1,                               -- NMI and IRQ counts
    0x2c,2,0x20,0x10,0xfb,0x2c,2,0x20,0x10,0xfb,          -- wait out startup
    0xa9,0x3f,0x8d,6,0x20,0xa9,0,0x8d,6,0x20,
    0xa9,0x0f,0x8d,7,0x20,0x8d,7,0x20,0x8d,7,0x20,
    0xa9,0x21,0x8d,7,0x20,                              -- palette entries 0 and 3
    0xa9,0,0x8d,6,0x20,0x8d,6,0x20,
    0xa9,0x88,0x8d,0,0x20,0xa9,0x1e,0x8d,1,0x20,       -- sprite patterns at $1000
    0x58,0x4c,0x80,0xe0]⟩
  let change : ByteArray := if mmc3 then
      ⟨#[0x0a,0x0a,0x0a,0x8d,1,0x80,                    -- R0 selects bank 0 or 8
         0xa9,2,0x8d,0,0xc0,0x8d,1,0xc0,0x8d,1,0xe0]⟩  -- set latch, reload, enable
    else ⟨#[0x8d,0,0x90]⟩                                -- CNROM write sees $ff on the bus
  let nmi : ByteArray := ⟨#[0x48,0xe6,0,0xa5,0,0x29,1]⟩ ++ change ++ ⟨#[0x68,0x40]⟩
  let irq : ByteArray := ⟨#[0xe6,1,0x8d,0,0xe0,0x40]⟩  -- increment count, acknowledge
  let idle : ByteArray := ⟨#[0x4c,0x80,0xe0]⟩
  let vectors : ByteArray := ⟨#[0,0xe1,0,0xe0,0,0xe2]⟩
  let mut prg : ByteArray := ⟨Array.replicate 32768 0xff⟩
  for (offset,part) in [(0x6000,boot),(0x6080,idle),(0x6100,nmi),(0x6200,irq),(0x7ffa,vectors)] do
    prg := part.copySlice 0 prg offset part.size
  return header ++ prg ++ ⟨Array.replicate 8192 0⟩ ++ ⟨Array.replicate 8192 255⟩

private def checkMapper (engine : Engine) (mmc3 : Bool) : IO Unit := do
  let board := if mmc3 then "MMC3" else "CNROM"
  withEngine engine (mapperImage mmc3) fun advance ↦ do
    for i in [1:13] do
      let headless := i % 4 == 3
      let f ← try advance i 0 0 (if headless then .ram else .video) catch e =>
        throw <| IO.userError s!"{engine.name} {board} frame {i}: {e}"
      if i ≥ 4 then
        let count := (i - 3).toUInt8
        let irq := if mmc3 then count else 0
        let color : UInt8 := if count % 2 == 1 then 0x21 else 0x0f
        unless f.ram[0]! == count && f.ram[1]! == irq do
          throw <| IO.userError s!"{board} frame {i}: expected NMI/IRQ {count}/{irq}, got {f.ram[0]!}/{f.ram[1]!}"
        unless headless || f.colors[64*256 + 64]! == color do
          throw <| IO.userError s!"{board} frame {i}: expected color {color} at (64,64), got {f.colors[64*256 + 64]!}"

-- Run the same 6502 program through the reference and each Rust path. X counts
-- 128 cases. Bits 7-4 hold the permission mask, bits 3-2 one of the four windows
-- and bit 1 the half. Page 3 gets what a read and a write left behind.
private def checkMMC6 (engine : Engine) : IO Unit := do
  let rom ← IO.ofExcept (Cartridge.legacyMMC6Image (mapperImage true))
  let boot : ByteArray := ⟨#[
    0xa9,0x20,0x8d,0,0x80, 0xa2,0, 0xa0,0,        -- enable the RAM
    0xa9,0xf0,0x8d,1,0xa0,                        -- for each case, open both halves
    0x8a,0x85,0x10,0x29,0x0e,0x09,0x70,0x85,0x11, -- point at one byte in one window
    0x8a,0x09,1,0x91,0x10, 0x8a,0x8d,1,0xa0,      -- fill it, then apply the mask
    0xb1,0x10,0x9d,0,3, 0xa9,0xaa,0x91,0x10,      -- keep what it reads, try to write
    0xa9,0xf0,0x8d,1,0xa0, 0xb1,0x10,0x9d,1,3,    -- open both halves, keep the byte
    0xe8,0xe8,0xd0,0xd2, 0x4c,0x80,0xe0]⟩         -- next case, then the idle loop
  withEngine engine (boot.copySlice 0 rom (16 + 0x6000) boot.size) fun advance ↦ do
    let f ← advance 1 0 0 .ram
    for case in [:128] do
      let x := 2 * case
      let allowed := fun bit ↦ x >>> (4 + bit + (x &&& 2)) &&& 1 == 1
      -- With both halves closed the last address byte stays on the bus.
      let seen := if allowed 1 then x ||| 1 else if x &&& 0xa0 != 0 then 0 else 0x70 ||| (x &&& 14)
      let kept := if allowed 1 && allowed 0 then 0xaa else x ||| 1
      unless f.ram[0x300 + x]!.toNat == seen && f.ram[0x301 + x]!.toNat == kept do
        throw <| IO.userError s!"MMC6 case {x}: expected {seen}/{kept}, got {f.ram[0x300 + x]!}/{f.ram[0x301 + x]!}"

def run : IO Unit := do
  for engine in [Engine.compare, .compareEventDriven] do
    checkMMC6 engine
    for mmc3 in [false, true] do checkMapper engine mmc3
    for vertical in [false, true] do
      for dmc in [false, true] do
        for half in [false, true] do exercise engine vertical dmc half
  for engine in [Engine.compare, .compareEventDriven] do
    for region in [Region.pal, .dendy] do
      for startup in [none, some .nes001, some .famicom] do checkConsole engine region startup
  for engine in [Engine.native, .eventDriven] do checkCapture engine
  checkWaitLoop
  IO.println "Native and event-driven matched Lean on 192 full NROM frames and 16 mixed requests each"
  IO.println "Native and event-driven matched Lean on 12 CNROM frames and 12 MMC3 frames each"
  IO.println "Native and event-driven matched Lean on 128 MMC6 RAM cases"
  IO.println "Event-driven also matched Lean on 32 frames with a read-only wait loop"
  IO.println "Native and event-driven matched Lean on 96 frames each of PAL and Dendy consoles"

end Lemurs.NES.Accelerator.Check

def main := Lemurs.NES.Accelerator.Check.run
