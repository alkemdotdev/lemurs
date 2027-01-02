import Lemurs.Core.Cargo
import Lemurs.NES.FCEUX
import Lemurs.NES.FrameEnd

/-! One input per picture, with Lean in charge of the clock and the comparison.
    The native runner is an optional projection of the NES. -/
namespace Lemurs.NES.FrameReplay

inductive Engine where
  | lean | native | eventDriven | compare | compareEventDriven
  deriving BEq

def Engine.name : Engine → String
  | .lean => "lean"
  | .native => "native"
  | .eventDriven => "event-driven"
  | .compare => "compare"
  | .compareEventDriven => "compare-event-driven"

def parse : String → Except String Engine
  | "lean" => .ok .lean
  | "native" => .ok .native
  | "event-driven" => .ok .eventDriven
  | "compare" => .ok .compare
  | "compare-event-driven" => .ok .compareEventDriven
  | other => .error s!"unknown engine '{other}', expected lean, native, event-driven, compare or compare-event-driven"

private def Engine.compares (engine : Engine) : Bool :=
  engine == .compare || engine == .compareEventDriven

private def Engine.workerArgs (engine : Engine) (pad2Connected : Bool)
    (region : Option Region := none) (startup : Option Startup := none) : Array String :=
  let args := if engine == .eventDriven || engine == .compareEventDriven then #["--frames-v2", "--event-driven"]
              else #["--frames-v2"]
  let args := match region with
    | none => args
    | some region => args.push s!"--region={region.name}"
  let args := match startup with
    | none => args
    | some startup => args.push s!"--startup={startup.name}"
  if pad2Connected then args else args.push "--no-pad2"

#guard [Engine.lean, .native, .eventDriven, .compare, .compareEventDriven].all fun e =>
  (parse e.name).toOption == some e
#guard Engine.compareEventDriven.compares && !Engine.eventDriven.compares
#guard Engine.compareEventDriven.workerArgs true == #["--frames-v2", "--event-driven"]
#guard Engine.compare.workerArgs true == #["--frames-v2"]
#guard Engine.compareEventDriven.workerArgs false == #["--frames-v2", "--event-driven", "--no-pad2"]
#guard Engine.eventDriven.workerArgs false (some .pal) (some .famicom) ==
  #["--frames-v2", "--event-driven", "--region=pal", "--startup=famicom", "--no-pad2"]

structure Picture where
  timing : FrameEnd
  ram : ByteArray
  colors : ByteArray
  emphasis : ByteArray

/-- The dot of the last 240:0, counted from power-on. -/
def Picture.boundary (f : Picture) (region : Region := .ntsc) : Nat :=
  let t := f.timing
  FCEUX.profile.dot.val + region.dotsIn t.cycles - ((t.scanline - 240) * 341 + t.dot)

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
  return { state with bus.ppu := PPU.selectRows state.bus.ppu first stop }

/-- A CPU jam ends a branch without producing a picture. Transport errors,
    DMA faults and all other emulator failures still throw in IO. -/
abbrev BranchStep := Nat → UInt8 → UInt8 → Capture → IO (Except Nat Picture)

/-- Resume an immutable console checkpoint. Each branch owns its step cursor.
    Reading the snapshot again gives the most recent instruction boundary. -/
def resume (initial : Console.State) : IO (BranchStep × IO Console.State) := do
  let cell ← IO.mkRef (some initial)
  let advance : BranchStep := fun n one two capture ↦ do
    let some prior ← cell.swap none | throw (IO.userError "missing reference state")
    let prior ← IO.ofExcept (prepare prior capture)
    let state ← IO.ofExcept (Console.runFrameOrJam prior one two)
    if state.jammed then return .error state.bus.cycles
    cell.set (some state)
    let p := state.bus.ppu.pixels
    return .ok ⟨FrameEnd.observe n state, state.bus.ram, p.framebuffer, p.emphasis⟩

  let snapshot : IO Console.State := do
    let some state ← cell.get | throw (IO.userError "missing reference state")
    return state
  return (advance, snapshot)

private def reference (board : Cartridge.State) (pad2Connected : Bool) : IO Step := do
  let profile := { FCEUX.profile with pad2Connected }
  let (advance, _) ← resume (Console.powerWith board profile false)
  return fun n one two capture ↦ do
    match ← advance n one two capture with
    | .error cycles => throw <| IO.userError s!"CPU jam after {cycles} cycles"
    | .ok frame => return frame

private def exact (h : IO.FS.Handle) (n : Nat) : IO ByteArray := do
  let mut buf := ByteArray.emptyWithCapacity n
  while buf.size < n do
    let chunk ← h.read (n - buf.size).toUSize
    if chunk.isEmpty then throw <| IO.userError s!"truncated native frame: {buf.size}/{n} bytes"
    buf := buf ++ chunk
  return buf

-- v2 prefixes the entire cartridge with a little-endian byte count.
-- The limits are those of the loader.
private def imageLength (n : Nat) : Except String ByteArray := do
  let (least, most) := (16 + 2048, 1 <<< 28)
  unless least ≤ n && n ≤ most do
    throw s!"expected an image of {least} to {most} bytes, found {n} bytes"
  return ⟨#[n.toUInt8, (n >>> 8).toUInt8, (n >>> 16).toUInt8, (n >>> 24).toUInt8]⟩

#guard (imageLength 49168).toOption == some ⟨#[16,192,0,0]⟩
#guard (imageLength 2130448).toOption == some ⟨#[16,130,32,0]⟩
#guard (imageLength 67108880).isOk
#guard !(imageLength (2 ^ 28 + 1)).isOk && !(imageLength 2063).isOk

-- Frame packets stay identical to v1. CPU cycles, scanline, dot, PC, A, X, Y, SP and status,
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
  -- A picture ends within 5 lines of line 240 in every region.
  unless 240 ≤ r.scanline && r.scanline < 262 && r.dot ≤ 340 do
    throw s!"invalid native boundary {r.scanline}:{r.dot}"
  let ram := packet.extract 19 2067
  if area == 0 then return ⟨r, ram, ByteArray.empty, ByteArray.empty⟩
  return ⟨r, ram, packet.extract 2067 (2067+area), packet.extract (2067+area) size⟩

private def checkBytes (name : String) (a b : ByteArray) (candidate : String)
    (firstRow := 0) : Except String Unit := do
  if a == b then return
  unless a.size == b.size do throw s!"{name} length mismatch: {a.size}/{b.size}"
  for i in [:a.size] do
    if a[i]! != b[i]! then
      let pos := if name == "RAM" then s!"${i.toUInt16.toBitVec.toHex}"
                 else s!"({i%256}, {firstRow + i/256})"
      throw s!"{name} {pos}: Lean {a[i]!}, {candidate} {b[i]!}"

def check (a b : Picture) (firstRow := 0) (candidate := "native") : Except String Unit := do
  if a.timing != b.timing then
    throw s!"Lean/{candidate} {FrameEnd.differences a.timing b.timing}"
  checkBytes "RAM" a.ram b.ram candidate
  checkBytes "color" a.colors b.colors candidate firstRow
  checkBytes "emphasis" a.emphasis b.emphasis candidate firstRow

/-- The comparison engine checks all observations before exposing a picture
    to the judge. A protocol failure or a disagreement never returns a score.
    The header chooses the region and its usual startup unless the caller does. -/
def withEngine (engine : Engine) (rom : ByteArray)
    (run : Step → IO α) (pad2Connected : Bool := true) (region : Option Region := none)
    (startup : Option Startup := none) : IO α := do
  let board ← IO.ofExcept (Cartridge.parseWith .compatibility rom region startup)
  if engine == .lean then return ← run (← reference board pad2Connected)
  let size ← IO.ofExcept (imageLength rom.size)
  let oracle ← if engine.compares then some <$> reference board pad2Connected else pure none
  let candidate := if engine == .compareEventDriven then "event-driven" else "native"
  let env ← cargoEnv
  let child ← IO.Process.spawn {
    cmd := "cargo", env
    args := #["run", "--release", "--quiet", "--locked", "-p", "lemurs-nes-accelerator",
              "--"] ++ engine.workerArgs pad2Connected region startup
    stdin := .piped, stdout := .piped
  }
  try
    child.stdin.write size
    child.stdin.write rom
    let result ← run fun n one two capture ↦ do
      unless pad2Connected || two == 0 do throw <| IO.userError "controller 2 is disconnected"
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
        IO.ofExcept (check expected frame first candidate)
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
