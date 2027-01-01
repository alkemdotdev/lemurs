import Lemurs.NES.BenchAudio
import Lemurs.NES.BenchScene
import Lemurs.NES.FCEUX
import Lean.Data.Json

/-! Start the measured interval at the cartridge's 24th completed interrupt.
    Keep boot time, packaging and file I/O outside the timer. -/
namespace Bench.NesEmu
open Lemurs.NES

private def workload : String → IO BenchScene.Workload
  | "scroll" => pure .scroll
  | "background" => pure .background
  | "sprites" => pure .sprites
  | "headless" => pure .headless
  | "cpu" => pure .cpu
  | "dma" => pure .dma
  | "palette" => pure .palette
  | "audio" => pure .audio
  | arg => throw <| IO.userError s!"unknown case '{arg}', expected scroll, background, sprites, headless, cpu, dma, palette or audio"

private def expected (n : Nat) : ByteArray :=
  ⟨#[n.toUInt8, (n / 256).toUInt8, 0x4c, 0x4d, 1, (n * (n+1) / 2 + 17*n).toUInt8]⟩

#guard (expected 24).data == #[24,0,76,77,1,196]
#guard (expected 256).data == #[0,1,76,77,1,128]

private def advance (s : Console.State) : IO Console.State :=
  IO.ofExcept (Console.runFrame s 1 0)

private def warmup (scene : BenchScene.Workload) (video : Bool) : IO (Nat × Console.State) := do
  let board ← IO.ofExcept (Cartridge.parseWith .compatibility (BenchScene.imageFor scene))
  let mut s := Console.powerWith board FCEUX.profile video
  for i in [1:65] do
    s ← advance s
    if s.bus.ram.extract 0 6 == expected 24 then return (i,s)
  throw <| IO.userError "Lean did not reach interrupt 24 in 64 pictures"

/-- Compare the visible cartridge before timing. Only these original test
    programs are accepted. The caller removes this temporary color plane. -/
private def pixels (scene : BenchScene.Workload) (frames : Nat) (file : String) : IO Unit := do
  unless scene != .headless && 1 ≤ frames && frames ≤ 600 do
    throw <| IO.userError "expected 1–600 frames from a video case"
  let (_, initial) ← warmup scene true
  IO.FS.withFile file .writeNew fun h => do
    let mut state := initial
    for n in [25:25+frames] do
      state ← advance state
      let image := state.bus.ppu.pixels.framebuffer
      unless state.bus.ram.extract 0 6 == expected n && image.size == 61440 do
        throw <| IO.userError s!"Lean interrupt {n}: invalid marker or video"
      h.write image

private inductive Output where
  | state
  | raw
  | rgb (palette : ByteArray) (audio : Bool)

private def Output.videoFormat : Output → String
  | .state => "State"
  | .raw => "PPU"
  | .rgb _ _ => "RGBA8888"

-- The Rust driver supplies the same 8 × 64 RGB triples for all three
-- Lemurs modes. PPUMASK[7:5] selects the emphasis bank.
@[noinline] private def render (colors emphasis palette dst : ByteArray) : ByteArray := Id.run do
  let mut frame := dst
  for i in [:colors.size] do
    let offset := 3 * (colors[i]!.toNat + 64 * emphasis[i]!.toNat)
    let j := 4 * i
    frame := frame.set! j palette[offset]!
    frame := frame.set! (j+1) palette[offset+1]!
    frame := frame.set! (j+2) palette[offset+2]!
    frame := frame.set! (j+3) 255
  return frame

#guard
  let palette := ByteArray.mk (Array.range 1536 |>.map Nat.toUInt8)
  let frame := render ⟨#[1,63]⟩ ⟨#[0,7]⟩ palette ⟨Array.replicate 8 0⟩
  frame.data == #[3,4,5,255,253,254,255,255]

-- Consume the materialized RGBA frame after the timer stops, excluding alpha.
private def hasColorChange (rgba : ByteArray) : Bool := Id.run do
  for i in [4:rgba.size:4] do
    for c in [:3] do
      if rgba[i+c]! != rgba[c]! then return true
  return false

#guard hasColorChange ⟨#[1,2,3,255,1,2,4,255]⟩
#guard !hasColorChange ⟨#[1,2,3,255,1,2,3,0]⟩

private def measure (scene : BenchScene.Workload) (frames : Nat) (output : Output) : IO Lean.Json := do
  let headless := output matches .state
  let audio := output matches .rgb _ true
  let mut samples := 0
  let mut peak := 0
  let (warm, initial) ← warmup scene (!headless)
  let mut rgba := match output with
    | .rgb _ _ => ByteArray.mk (Array.replicate (61440 * 4) 0)
    | _ => ByteArray.empty
  let mut state := initial
  let start ← IO.monoNanosNow
  for n in [25:25+frames] do
    if audio then
      let (next, pcm) ← IO.ofExcept (BenchAudio.runFrame state)
      samples := samples + pcm.size / 2
      peak := max peak (BenchAudio.peak pcm)
      state := next
    else
      state ← advance state
    let got := state.bus.ram.extract 0 6
    unless got == expected n do
      throw <| IO.userError s!"Lean interrupt {n}: expected {(expected n).data}, got {got.data}"
    if let .rgb palette _ := output then
      let p := state.bus.ppu.pixels
      unless p.framebuffer.size == 61440 && p.emphasis.size == 61440 do
        throw <| IO.userError s!"Lean interrupt {n}: incomplete color or emphasis plane"
      rgba := render p.framebuffer p.emphasis palette rgba
  let stop ← IO.monoNanosNow
  let p := state.bus.ppu.pixels
  if headless then
    unless p.framebuffer.isEmpty && p.emphasis.isEmpty do
      throw <| IO.userError "headless Lean replay stored video"
  else
    unless p.framebuffer.size == 61440 && p.emphasis.size == 61440 &&
        p.framebuffer.data.any (· != p.framebuffer[0]!) do
      throw <| IO.userError "missing or blank Lean picture"
  if let .rgb _ _ := output then
    unless hasColorChange rgba do
      throw <| IO.userError "blank Lean RGB picture"
  if audio && ((scene == .audio) != (peak > 0)) then
    throw <| IO.userError s!"unexpected PCM peak {peak} for benchmark cartridge"
  return Lean.Json.mkObj [
    ("name", .str "Lemurs Lean"), ("elapsed_ns", Lean.toJson (stop - start)),
    ("warmup", Lean.toJson warm),
    ("width", .num (if headless then 0 else 256)), ("height", .num (if headless then 0 else 240)),
    ("audio_frames", Lean.toJson samples), ("audio_rate_hz", .num (if audio then 48000 else 0)),
    ("audio_peak", Lean.toJson peak),
    ("video_format", .str output.videoFormat)]

-- Independent check for these cartridges. They finish their audio writes
-- before the warmup ends. Clock a second APU in isolation and select samples
-- by absolute CPU cycle. Compare with both the sampler and normal playback.
private def checkAudio (name : String) : IO Nat := do
  let scene ← workload name
  let (_, initial) ← warmup scene true
  let mut state := initial
  let mut apu := state.bus.apu
  let mut sample := state.bus.cycles * 352 / 13125 + 1
  let mut active := 0
  let mut count := 0
  for n in [25:29] do
    let (observed, pcm) ← IO.ofExcept (BenchAudio.runFrame state)
    let start := state.bus.cycles
    state ← advance state
    unless observed.bus.ram == state.bus.ram && observed.cpu.pc == state.cpu.pc &&
        observed.bus.apu == state.bus.apu && observed.bus.cycles == state.bus.cycles &&
        observed.bus.ppu.pixels.framebuffer == state.bus.ppu.pixels.framebuffer &&
        observed.bus.ppu.pixels.emphasis == state.bus.ppu.pixels.emphasis do
      throw <| IO.userError s!"{name} interrupt {n}: sampling changed console state"
    let mut expectedPCM := ByteArray.empty
    for cycle in [start+1:state.bus.cycles+1] do
      apu := APU.tick apu
      if cycle == (sample * 13125 + 351) / 352 then
        let v := APU.levels apu
        if v.pulse1 != 0 then active := active ||| 1
        if v.pulse2 != 0 then active := active ||| 2
        if v.triangle != 0 then active := active ||| 4
        if v.noise != 0 then active := active ||| 8
        let x := APU.mix apu >>> 1
        expectedPCM := (expectedPCM.push x.toUInt8).push (x >>> 8).toUInt8
        sample := sample + 1
    unless pcm == expectedPCM && apu == state.bus.apu do
      throw <| IO.userError s!"{name} interrupt {n}: PCM disagrees with the independent APU clock"
    count := count + pcm.size / 2
  unless active == (if scene == .audio then 15 else 0) do
    throw <| IO.userError s!"{name}: unexpected active channel mask {active}"
  return count

def cli (args : List String) : IO Unit := do
  match args with
  | ["check-audio"] =>
    let mut count := 0
    for name in ["scroll", "background", "sprites", "cpu", "dma", "palette", "audio"] do
      count := count + (← checkAudio name)
    IO.println s!"Lean NES: {count} samples matched at 48kHz across 7 scenes."
  | ["image", name, file] =>
    let scene ← workload name
    IO.FS.withFile file .writeNew fun h => h.write (BenchScene.imageFor scene)
  | ["pixels", name, count, file] =>
    let some n := count.toNat? | throw <| IO.userError "expected a frame count"
    pixels (← workload name) n file
  | "measure" :: name :: count :: file :: mode =>
    let scene ← workload name
    let output : Output ← match mode with
      | [] => pure (if scene == .headless then .state else .raw)
      | ["state"] => pure .state
      | [kind, path] => do
        unless kind == "rgb" || kind == "av" do throw <| IO.userError "expected rgb or av with a palette"
        if scene == .headless then throw <| IO.userError "headless mode cannot output RGB"
        let palette ← IO.FS.withFile path .read fun h => h.read 1537
        unless palette.size == 1536 do
          throw <| IO.userError s!"expected 512 RGB triples (1536 bytes), read {palette.size} bytes"
        pure (.rgb palette (kind == "av"))
      | _ => throw <| IO.userError "expected measure CASE FRAMES FILE [state|rgb PALETTE|av PALETTE]"
    let some n := count.toNat? | throw <| IO.userError "expected a frame count"
    unless 1 ≤ n && n ≤ 65511 do throw <| IO.userError "expected 1–65511 frames"
    let sample ← measure scene n output
    IO.FS.withFile file .writeNew fun h => h.putStrLn sample.compress
  | _ => throw <| IO.userError "expected image, pixels, measure or check-audio"

end Bench.NesEmu

def main := Bench.NesEmu.cli
