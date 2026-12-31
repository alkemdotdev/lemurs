import Lemurs.Core.Cargo
import Lemurs.NES.FCEUX
import Lemurs.NES.FrameEnd

/-! One input per picture, with Lean in charge of the clock and the comparison.
    The native runner is an optional projection of the NTSC NROM machine. -/
namespace Lemurs.NES.FrameReplay

inductive Engine where
  | lean | native | compare
  deriving BEq

def Engine.name : Engine → String
  | .lean => "lean"
  | .native => "native"
  | .compare => "compare"

def parse : String → Except String Engine
  | "lean" => .ok .lean
  | "native" => .ok .native
  | "compare" => .ok .compare
  | other => .error s!"unknown engine '{other}', expected lean, native or compare"

structure Picture where
  timing : FrameEnd
  ram : ByteArray
  colors : ByteArray
  emphasis : ByteArray

def Picture.boundary (f : Picture) : Nat :=
  let t := f.timing
  FCEUX.profile.dot.val + t.cycles * 3 - ((t.scanline - 240) * 341 + t.dot)

/-- Full rendering supports either both planes or just transferring state.
    Headless requests keep no pixels, or only a half-open interval of rows. -/
inductive Capture where
  | state | video | ram | rows (first stop : Nat)
  deriving BEq

def Capture.range : Capture → Except String (Nat × Nat)
  | .ram => .ok (0, 0)
  | .rows first stop =>
    if first < stop && stop ≤ 240 then .ok (first, stop)
    else .error "expected a nonempty scanline interval within 0..240"
  | _ => .ok (0, 240)

abbrev Step := Nat → UInt8 → UInt8 → Capture → IO Picture

private def prepare (state : Console.State) (capture : Capture) : Except String Console.State := do
  let (first, stop) ← capture.range
  let size := (stop - first) * 256
  let pixels := state.bus.ppu.pixels
  if pixels.firstRow == first && pixels.framebuffer.size == size then return state
  let blank : ByteArray := ⟨Array.replicate size 0⟩
  let next := { pixels with firstRow := first, framebuffer := blank, emphasis := blank }
  return { state with bus.ppu.pixels := next }

private def reference (rom : ByteArray) : IO Step := do
  let board ← IO.ofExcept (Cartridge.parseWith .compatibility rom)
  let cell ← IO.mkRef (some (Console.powerWith board FCEUX.profile false))
  return fun n one two capture ↦ do
    let some prior ← cell.swap none | throw (IO.userError "missing reference state")
    let prior ← IO.ofExcept (prepare prior capture)
    let state ← IO.ofExcept (Console.runFrame prior one two)
    cell.set (some state)
    let p := state.bus.ppu.pixels
    return ⟨FrameEnd.observe n state, state.bus.ram, p.framebuffer, p.emphasis⟩

private def exact (h : IO.FS.Handle) (n : Nat) : IO ByteArray := do
  let mut buf := ByteArray.emptyWithCapacity n
  while buf.size < n do
    let chunk ← h.read (n - buf.size).toUSize
    if chunk.isEmpty then throw <| IO.userError s!"truncated native frame: {buf.size}/{n} bytes"
    buf := buf ++ chunk
  return buf

-- Wire format v1. CPU cycles, scanline, dot, PC, A, X, Y, SP and status,
-- followed by RAM and optionally both 256 × 240 planes. Words are little endian.
private def packetSize (area : Nat) : Nat := 19 + 2048 + 2 * area

def decode (n : Nat) (packet : ByteArray) (area : Nat := 61440) : Except String Picture := do
  let size := packetSize area
  unless packet.size == size do throw s!"expected {size} bytes, got {packet.size}"
  let byte := fun i ↦ packet[i]!.toNat
  let word := fun i ↦ byte i + byte (i+1) * 256
  let mut cycles := 0
  for i in [:8] do cycles := cycles * 256 + byte (7-i)
  let r : FrameEnd :=
    ⟨n, word 12, cycles, word 8, word 10, byte 14, byte 15, byte 16, byte 18, byte 17⟩
  unless 240 ≤ r.scanline && r.scanline < 262 && r.dot ≤ 340 do
    throw s!"invalid native boundary {r.scanline}:{r.dot}"
  let ram := packet.extract 19 2067
  if area == 0 then return ⟨r, ram, ByteArray.empty, ByteArray.empty⟩
  return ⟨r, ram, packet.extract 2067 (2067+area), packet.extract (2067+area) size⟩

private def checkBytes (name : String) (a b : ByteArray) (firstRow := 0) : Except String Unit := do
  if a == b then return
  unless a.size == b.size do throw s!"{name} length mismatch: {a.size}/{b.size}"
  for i in [:a.size] do
    if a[i]! != b[i]! then
      let pos := if name == "RAM" then s!"${i.toUInt16.toBitVec.toHex}"
                 else s!"({i%256}, {firstRow + i/256})"
      throw s!"{name} {pos}: Lean {a[i]!}, native {b[i]!}"

def check (a b : Picture) (firstRow := 0) : Except String Unit := do
  if a.timing != b.timing then
    throw s!"Lean/native {FrameEnd.differences a.timing b.timing}"
  checkBytes "RAM" a.ram b.ram
  checkBytes "color" a.colors b.colors firstRow
  checkBytes "emphasis" a.emphasis b.emphasis firstRow

/-- The comparison engine checks all observations before exposing a picture
    to the judge. A protocol failure or a disagreement never returns a score. -/
def withEngine (engine : Engine) (rom : ByteArray)
    (run : Step → IO α) : IO α := do
  if engine == .lean then return ← run (← reference rom)
  unless rom.size == 40976 do throw <| IO.userError "native playback requires NROM-256"
  let oracle ← if engine == .compare then some <$> reference rom else pure none
  let env ← cargoEnv
  let child ← IO.Process.spawn {
    cmd := "cargo", env
    args := #["run", "--release", "--quiet", "--locked", "-p", "lemurs-nes-accelerator",
              "--", "--frames-v1"]
    stdin := .piped, stdout := .piped
  }
  try
    child.stdin.write rom
    let result ← run fun n one two capture ↦ do
      let capture := if oracle.isSome && capture == .state then Capture.video else capture
      let (first, stop) ← IO.ofExcept capture.range
      let area := if capture == .state then 0 else (stop - first) * 256
      let request : ByteArray := match capture with
        | .video => ⟨#[1,one,two]⟩
        | .state => ⟨#[2,one,two]⟩
        | .ram => ⟨#[3,one,two]⟩
        | .rows a b => ⟨#[4,a.toUInt8,b.toUInt8,one,two]⟩
      child.stdin.write request
      child.stdin.flush
      let frame ← IO.ofExcept (decode n (← exact child.stdout (packetSize area)) area)
      if let some lean := oracle then
        let expected ← lean n one two capture
        IO.ofExcept (check expected frame first)
        return expected
      return frame
    child.stdin.write ⟨#[0]⟩
    child.stdin.flush
    unless (← child.stdout.read 1).isEmpty do throw <| IO.userError "extra native frame data"
    unless (← child.wait) == 0 do throw <| IO.userError "native engine failed"
    return result
  catch err =>
    try child.kill catch _ => pure ()
    discard child.wait
    throw err

end Lemurs.NES.FrameReplay
