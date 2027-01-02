import Lake.Toml.Load
import Lemurs.Core.Fixture
import Lemurs.NES.FrameReplay
import Lemurs.NES.ReplayProfile
import Lemurs.NES.Games.PunchOut.Timing

/-! Play a BizHawk recording from power-on and let the judge read work RAM.
    The movie supplies buttons only. Every split comes from the run. -/
namespace Lemurs.NES.Games.PunchOut.Replay
open Timing

private structure CartridgeId where
  name : String
  mapper : Nat
  file_sha256 : String
  payload_sha256 : String
  deriving Lean.FromJson

/-- Decode one controller byte per row. Reject a second pad, resets and power cycles. -/
private def decode (bytes : ByteArray) : IO ByteArray := do
  let env ← cargoEnv
  let child ← do
    let (input, child) ← (← IO.Process.spawn {
      cmd := "cargo", env
      args := #["run", "--quiet", "--release", "--locked", "-p", "lemurs-nes-movie", "--bin", "bk2-pad1"]
      stdin := .piped, stdout := .piped
    }).takeStdin
    input.write bytes
    input.flush
    pure child
  let pads ← child.stdout.readBinToEnd
  unless (← child.wait) == 0 && pads.size > 0 do
    throw <| IO.userError "expected an NTSC NesHawk .bk2 with one pad and no resets"
  return pads

structure Receipt where
  game_sha256 : String
  input_sha256 : String
  engine : String
  headless : Bool
  clock : String
  movie_rows : Nat
  startup_pictures : Nat := startupPictures
  /-- The movie row of each fight's bell and last knockdown. -/
  bells : Array Nat
  last_knockdowns : Array Nat
  /-- The 14 times the game draws, in hundredths of a second. -/
  drawn_times : Array Nat
  game_clock : String
  longest_halt : Nat
  deriving Lean.ToJson

/-- Recheck the manifest for a direct Lake call. A changed rule needs a new judge. -/
private def checkRules (category : Category) : IO Unit := do
  let file := "Lemurs/NES/Games/PunchOut/game.toml"
  let input := Lean.Parser.mkInputContext (← IO.FS.readFile file) file
  let manifest ← match ← (Lake.Toml.loadToml input).toBaseIO with
    | .ok t => pure t
    | .error _ => throw <| IO.userError s!"{file}: invalid TOML"
  let some (.table _ categories) := manifest.find? `categories
    | throw <| IO.userError s!"{file}: missing categories"
  let some (.table _ rule) := categories.find? (Lean.Name.mkSimple category.id)
    | throw <| IO.userError s!"{file}: missing category {category.id}"
  let unit := if category == .realTime then "frames" else "hundredths"
  for (key, expected) in [(`revision, "usa-rev1"), (`timing, "NTSC"), (`clock, "edges"),
      (`score_unit, unit), (`direction, "min")] do
    let some (.string _ actual) := rule.find? key | throw <| IO.userError s!"{file}: missing {key}"
    unless actual == expected do
      throw <| IO.userError s!"{file}: expected {key} = {expected}, got {actual}"
  for (key, expected) in [(`rule_version, 1), (`max_neutral_frames, maxNeutralFrames)] do
    let some (.integer _ n) := rule.find? key | throw <| IO.userError s!"{file}: missing {key}"
    unless n == Int.ofNat expected do
      throw <| IO.userError s!"{file}: expected {key} = {expected}, got {n}"

private def grade (category : Category) (r : Receipt) (s : Score) : Lean.Json :=
  let unit := if category == .realTime then "frames" else "hundredths"
  ((Lean.toJson r).mergeObj (Lean.toJson s)).mergeObj <| Lean.Json.mkObj [
    ("game", "nes/punchout"), ("version", 1), ("category", category.id), ("revision", "usa-rev1"),
    ("timing", "NTSC"), ("rule_version", 1), ("clock_id", "edges"),
    ("profile", "NTSC / power-on / NesHawk BK2 after 1 neutral picture"),
    ("unit", unit), ("objective", "minimize"), ("status", "candidate")]

/-- Play until the 14th win, or the win in `stop` if the caller wants one fight.
    Return the judge's record and the row it stopped on. -/
private def play (rom pads : ByteArray) (engine : FrameReplay.Engine) (headless : Bool)
    (profile : Option System.FilePath) (stop : Nat) : IO (Progress × Nat) := do
  let (p, row, costs) ← FrameReplay.withEngine engine rom (pad2Connected := false) fun advance ↦ do
    let mut p : Progress := {}
    let mut costs : ReplayProfile.Data := {}
    let capture : FrameReplay.Capture := if headless then .ram else .state
    for i in [1:startupPictures + pads.size + maxNeutralFrames + 1] do
      let row := i - startupPictures
      let pad := if row ≥ 1 && row ≤ pads.size then pads[row - 1]! else 0
      let begin ← if profile.isSome then IO.monoNanosNow else pure 0
      let f ← try advance i pad 0 capture catch e => throw <| IO.userError s!"movie row {row}: {e}"
      let after ← if profile.isSome then IO.monoNanosNow else pure 0
      p ← IO.ofExcept ((step p row (.ofRam f.ram)).mapError fun e ↦ s!"movie row {row}: {e}")
      if profile.isSome then
        costs := ReplayProfile.record costs i (after - begin) ((← IO.monoNanosNow) - after)
      if p.fight == stop && !p.active then return (p, row, costs)
    throw <| IO.userError s!"expected {stop} wins, saw {p.fight} bells in {pads.size} rows and {maxNeutralFrames} released frames"
  if let some path := profile then ReplayProfile.save path engine.name "punchout" headless costs
  return (p, row)

private def buttons (pad : UInt8) : String :=
  let names := ["A", "B", "Select", "Start", "Up", "Down", "Left", "Right"]
  let held := (names.zipIdx.filter fun (_, i) ↦ (pad >>> i.toUInt8) &&& 1 == 1).map (·.1)
  if held.isEmpty then "released" else " + ".intercalate held

/-- Print one fight from its bell to its last knockdown. Consecutive rows with the
    same buttons share a line. -/
private def report (p : Progress) (pads : ByteArray) (fight : Nat) : IO Unit := do
  let events := p.events.filter (·.fight == fight)
  let some bell := events[0]? | throw <| IO.userError "missing bell"
  IO.println s!"Fight {fight}, {opponentName fight}. Bell on movie row {bell.row}."
  for e in events do
    let rises := if e.kind == .down && e.count > 0 then s!", rises on {e.count}" else ""
    IO.println s!"  {e.kind.name}: row {e.row}, {e.row - bell.row} rows and {e.clockFrame} clock frames after the bell, memory {Clock.format e.clock.memory}, drawn {Clock.format e.clock.drawn}, health {e.macHealth} to {e.opponentHealth}{rises}"
  IO.println "first_row,rows,buttons"
  let mut first := bell.row
  for row in [bell.row + 1:p.lastDown + 2] do
    let pad := fun r ↦ if r ≤ pads.size then pads[r - 1]! else 0
    if row > p.lastDown || pad row != pad first then
      IO.println s!"{first},{row - first},{buttons (pad first)}"
      first := row

private inductive Output where
  | receipt | grade (category : Category) | splits (name : String) | fight (number : Nat)

def cli (args : List String) : IO Unit := do
  let usage := "usage: nes-punchout IMAGE (--movie FILE [--fight 1..14 | --splits NAME] | --candidate FILE --category real-time|game-clock) [--engine lean|native|event-driven|compare|compare-event-driven] [--profile FILE] [--headless]"
  let image :: rest := args | throw <| IO.userError usage
  let (movie, output, flags) ← match rest with
    | "--movie" :: path :: "--fight" :: n :: tail => do
      let some fight := n.toNat? | throw <| IO.userError usage
      unless 1 ≤ fight && fight ≤ roster.size do throw <| IO.userError "expected a fight from 1 to 14"
      pure (path, Output.fight fight, tail)
    | "--movie" :: path :: "--splits" :: name :: tail => pure (path, .splits name, tail)
    | "--movie" :: path :: tail => pure (path, .receipt, tail)
    | "--candidate" :: path :: "--category" :: name :: tail => do
      pure (path, .grade (← IO.ofExcept (Category.parse name)), tail)
    | _ => throw <| IO.userError usage
  let (engine, rest) ← match flags with
    | "--engine" :: name :: tail => do pure (← IO.ofExcept (FrameReplay.parse name), tail)
    | _ => pure (FrameReplay.Engine.lean, flags)
  let (profile, rest) := match rest with
    | "--profile" :: path :: tail => (some (System.FilePath.mk path), tail)
    | _ => (none, rest)
  unless rest.isEmpty || rest == ["--headless"] do throw <| IO.userError usage
  let headless := !rest.isEmpty
  if let .grade category := output then checkRules category
  let json ← IO.FS.readFile "Lemurs/NES/Games/PunchOut/cartridge.json"
  let id ← IO.ofExcept <| (Lean.Json.parse json).bind (Lean.fromJson? (α := CartridgeId))
  let rom ← Lemurs.Fixture.load image id.name 262160 id.file_sha256
  Lemurs.Fixture.verify (rom.extract 16 rom.size) "PRG and CHR" id.payload_sha256
  let limit := 32 * 1024 * 1024
  let bytes ← IO.FS.withFile movie .read fun h ↦ h.read (limit + 1).toUSize
  unless bytes.size ≤ limit do throw <| IO.userError "recording exceeds 32 MiB"
  let pads ← decode bytes
  let stop := if let .fight n := output then n else roster.size
  let (p, row) ← play rom pads engine headless profile stop
  let category := if let .grade c := output then c else .realTime
  let wins := p.events.filter (·.kind == .win)
  let receipt : Receipt := {
    game_sha256 := id.file_sha256, input_sha256 := ← Lemurs.Fixture.sha256 bytes
    engine := engine.name, headless, movie_rows := pads.size
    clock := if category == .realTime then "Power-on to the last knockdown, in completed pictures"
      else "Sum of the 14 drawn fight times"
    bells := (p.events.filter (·.kind == .bell)).map (·.row)
    last_knockdowns := wins.filterMap fun w ↦
      ((p.events.filter fun e ↦ e.fight == w.fight && e.kind == .down).back?).map (·.row)
    drawn_times := wins.map (·.clock.drawn), game_clock := Clock.format p.drawn
    longest_halt := p.longestHalt }
  match output with
  | .fight n => report p pads n
  | .splits name =>
    for e in p.events do IO.println (e.csv name)
  | .receipt => IO.println (Lean.toJson receipt).compress
  | .grade c => IO.println (grade c receipt (← IO.ofExcept (score c pads.size p row))).compress

end Lemurs.NES.Games.PunchOut.Replay

def main (args : List String) : IO UInt32 := do
  try
    Lemurs.NES.Games.PunchOut.Replay.cli args
    return 0
  catch e =>
    match e with
    | .userError message => IO.eprintln message
    | _ => IO.eprintln "cannot read local cartridge or movie"
    return 1
