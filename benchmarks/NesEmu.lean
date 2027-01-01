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
  | arg => throw <| IO.userError s!"unknown case '{arg}', expected scroll, background, sprites or headless"

private def expected (n : Nat) : ByteArray :=
  ⟨#[n.toUInt8, (n / 256).toUInt8, 0x4c, 0x4d, 1, (n * (n+1) / 2 + 17*n).toUInt8]⟩

#guard (expected 24).data == #[24,0,76,77,1,196]
#guard (expected 256).data == #[0,1,76,77,1,128]

private def advance (s : Console.State) : IO Console.State :=
  IO.ofExcept (Console.runFrame s 1 0)

private def warmup (scene : BenchScene.Workload) : IO (Nat × Console.State) := do
  let board ← IO.ofExcept (Cartridge.parseWith .compatibility (BenchScene.imageFor scene))
  let mut s := Console.powerWith board FCEUX.profile (scene != .headless)
  for i in [1:65] do
    s ← advance s
    if s.bus.ram.extract 0 6 == expected 24 then return (i,s)
  throw <| IO.userError "Lean did not reach interrupt 24 in 64 pictures"

/-- Compare the visible cartridge before timing. Only these original test
    programs are accepted. The caller removes this temporary color plane. -/
private def pixels (scene : BenchScene.Workload) (frames : Nat) (file : String) : IO Unit := do
  unless scene != .headless && 1 ≤ frames && frames ≤ 600 do
    throw <| IO.userError "expected 1–600 frames from a video case"
  let (_, initial) ← warmup scene
  IO.FS.withFile file .writeNew fun h => do
    let mut state := initial
    for n in [25:25+frames] do
      state ← advance state
      let image := state.bus.ppu.pixels.framebuffer
      unless state.bus.ram.extract 0 6 == expected n && image.size == 61440 do
        throw <| IO.userError s!"Lean interrupt {n}: invalid marker or video"
      h.write image

private def measure (scene : BenchScene.Workload) (frames : Nat) : IO Lean.Json := do
  let (warm, initial) ← warmup scene
  let mut state := initial
  let start ← IO.monoNanosNow
  for n in [25:25+frames] do
    state ← advance state
    let got := state.bus.ram.extract 0 6
    unless got == expected n do
      throw <| IO.userError s!"Lean interrupt {n}: expected {(expected n).data}, got {got.data}"
  let stop ← IO.monoNanosNow
  let p := state.bus.ppu.pixels
  let headless := scene == .headless
  if headless then
    unless p.framebuffer.isEmpty && p.emphasis.isEmpty do
      throw <| IO.userError "headless Lean replay stored video"
  else
    unless p.framebuffer.size == 61440 && p.emphasis.size == 61440 &&
        p.framebuffer.data.any (· != p.framebuffer[0]!) do
      throw <| IO.userError "missing or blank Lean picture"
  return Lean.Json.mkObj [
    ("name", .str "Lemurs Lean"), ("elapsed_ns", Lean.toJson (stop - start)),
    ("warmup", Lean.toJson warm),
    ("width", .num (if headless then 0 else 256)), ("height", .num (if headless then 0 else 240)),
    ("audio_frames", .num 0), ("audio_rate_hz", .num 0),
    ("video_format", .str (if headless then "State" else "PPU"))]

def cli (args : List String) : IO Unit := do
  match args with
  | ["image", name, file] =>
    let scene ← workload name
    IO.FS.withFile file .writeNew fun h => h.write (BenchScene.imageFor scene)
  | ["pixels", name, count, file] =>
    let some n := count.toNat? | throw <| IO.userError "expected a frame count"
    pixels (← workload name) n file
  | ["measure", name, count, file] =>
    let some n := count.toNat? | throw <| IO.userError "expected a frame count"
    unless 1 ≤ n && n ≤ 65511 do throw <| IO.userError "expected 1–65511 frames"
    let sample ← measure (← workload name) n
    IO.FS.withFile file .writeNew fun h => h.putStrLn sample.compress
  | _ => throw <| IO.userError "expected image CASE FILE or (measure|pixels) CASE FRAMES FILE"

end Bench.NesEmu

def main := Bench.NesEmu.cli
