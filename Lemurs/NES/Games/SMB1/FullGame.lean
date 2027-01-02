import Lemurs.NES.ReplayProfile
import Lemurs.NES.FrameReplay
import Lemurs.NES.Games.SMB1.ReplayIO

/-! Cold replay of NTSC recordings and new submissions. Observe the transition into victory
    and independently confirm that the game renders the closing prompt. The movie
    digest selects comparison evidence only. Every movie runs on the same machine. -/
namespace Lemurs.NES.Games.SMB1.FullGame
open ReplayIO

structure Reference where
  inputSha256 : String
  movieRows : Nat
  start : Nat
  finishes : Array Nat
  deriving Lean.FromJson

structure Listing where
  id : String
  metric : String
  excluded : Option Bool := none
  replay : Option Reference := none
  movieFrames : Option Nat := none
  elapsedFrames : Option Nat := none
  deriving Lean.FromJson

inductive Route where
  | any | axe | warpless
  deriving BEq, Repr

def route (metric : String) : Except String Route :=
  match metric with
  | "any" => .ok .any
  | "warps" => .ok .axe
  | "warpless" => .ok .warpless
  | _ => .error s!"unknown full-game metric {metric}"

inductive Clock where
  | elapsed | movie
  deriving BEq

def Clock.id : Clock → String
  | .elapsed => "elapsed"
  | .movie => "movie"

def Route.clock : Route → Clock
  | .any => .elapsed
  | .axe | .warpless => .movie

/-- This judge implements one ruleset for the NTSC World revision. -/
def ruleVersion : Nat := 1
def revisionId := "world"
def videoStandard := "NTSC"

structure Metric where
  id : String
  clock : Clock

structure Catalog where
  metrics : Array Metric
  runs : Array Listing

def clockFor (catalog : Catalog) (listing : Listing) : Except String Clock := do
  let [metric] := catalog.metrics.toList.filter (·.id == listing.metric)
    | throw s!"expected one timing rule for {listing.metric}"
  let expected := (← route metric.id).clock
  unless expected == metric.clock do
    throw s!"{metric.id}: expected clock {expected.id}, got {metric.clock.id}"
  match metric.clock, listing.movieFrames, listing.elapsedFrames with
  | .elapsed, none, some _ => return .elapsed
  | .movie, some _, none => return .movie
  | _, _, _ => throw s!"{listing.id}: frame count does not match clock '{metric.clock.id}'"

private def validate (catalog : Catalog) (r : Listing) : Except String (Reference × Clock) := do
  if r.excluded == some true then throw s!"{r.id}: excluded from ranking"
  let some ref := r.replay | throw "missing reference counters"
  unless ref.finishes.size ≥ 2 && ref.finishes.all (· == ref.finishes[0]!) &&
      ref.start > 1 && ref.start ≤ ref.finishes[0]! && ref.finishes[0]! ≤ ref.movieRows do
    throw s!"{r.id}: inconsistent reference counters"
  let clock ← clockFor catalog r
  unless (if clock == .elapsed then r.elapsedFrames == some (ref.finishes[0]! - ref.start + 1)
          else r.movieFrames == some ref.movieRows) do
    throw s!"{r.id}: published count differs from replay evidence"
  return (ref, clock)

def lookup (catalog : Catalog) (sha : String) : Except String (Listing × Reference × Clock) := do
  let [r] := catalog.runs.toList.filter (fun r ↦
    r.replay.any (fun e ↦ e.inputSha256 == sha))
    | throw s!"expected one reviewed recording in runs.json for SHA-256 {sha}"
  let (ref, clock) ← validate catalog r
  return (r, ref, clock)

/-- A replay has expected observations. A candidate has only rules and its
    own input digest. The same machine and finish detector handle both. -/
structure Target where
  id : String
  metric : String
  sha : String
  clock : Clock
  expected : Option Reference := none

structure Leader where
  id : String
  frames : Nat
  victory : Nat
  clock : Clock

def leader (catalog : Catalog) (metric : String) : Except String Leader := do
  discard <| route metric
  let mut best : Option Leader := none
  for r in catalog.runs do
    if r.metric != metric || r.excluded == some true || r.replay.isNone then continue
    let (ref, clock) ← validate catalog r
    let victory := ref.finishes[0]!
    let frames := if clock == .elapsed then victory - ref.start + 1 else ref.movieRows
    if best.all (fun b ↦ frames < b.frames || (frames == b.frames && victory < b.victory)) then
      best := some ⟨r.id, frames, victory, clock⟩
  let some b := best | throw s!"no reviewed baseline for {metric}"
  return b

/-- A shorter file alone cannot establish an earlier victory. -/
def comparison (b : Leader) (frames victory : Nat) : String :=
  if frames > b.frames then "slower"
  else if b.clock == .movie && victory > b.victory then "later_victory"
  else if frames == b.frames then "tie"
  else if b.clock == .movie && victory == b.victory then "shorter_input"
  else "faster"

/-- One source row contains both controller states. Lag never consumes an
    extra row and never causes a repeated or omitted input. -/
def firstStart (rows : ByteArray) : Except String Nat := do
  FCEUX.checkRows rows
  for i in [1:rows.size / 3] do
    if rows[3*i+1]! &&& 8 != 0 then return i
  throw "the recording has no Start press on controller one"

/-- Match the font on the verified cartridge. The closing text may have a
    horizontal scroll offset and a different palette on each route. -/
private def lineMatches (rom pixels : ByteArray) (tiles : Array Nat) (x y : Nat) : Bool :=
  Id.run do
    for i in [:tiles.size] do
      for row in [:8] do
        let bits := rom[16 + 32768 + 4096 + 16 * tiles[i]! + row]!
        let pos := (y + row) * 256 + x + 8 * i
        for col in [:8] do
          let ink := bits &&& (128 >>> col.toUInt8) != 0
          if (pixels[pos + col]! != 15) != ink then return false
    return true

-- The last two lines, not the first appearance of a character or a score.
private def prompt := #[25,30,28,17,36,11,30,29,29,24,23,36,11]
private def selectWorld := #[29,24,36,28,14,21,14,12,29,36,10,36,32,24,27,21,13]

def hasEnding (rom pixels : ByteArray) (firstRow : Nat := 0) : Bool := Id.run do
  if rom.size != 40976 || firstRow > 144 || pixels.size < 256 * (168 - firstRow) then
    return false
  for x in [:256 - selectWorld.size * 8 + 1] do
    if lineMatches rom pixels selectWorld x (160-firstRow) &&
        lineMatches rom pixels prompt (x+16) (144-firstRow) then
      return true
  return false

/-- NTSC master frequency 236250000/11 Hz, four master ticks per dot.
    Round once to the nearest nanosecond. -/
def nanoseconds (dots : Nat) : Nat := (dots * 35200 + 94) / 189

structure Sample where
  mode : UInt8
  world : Nat
  stage : Nat
  deriving Inhabited

def observe (ram : ByteArray) : Sample :=
  ⟨ram[0x770]!, ram[0x75f]!.toNat + 1, ram[0x75c]!.toNat + 1⟩

structure Progress where
  stages : Array Nat := #[]
  previous : Sample := default
  victory : Option Nat := none
  prompt : Option Nat := none
  confirmed : Bool := false
  deriving Inhabited

/-- A castle in an earlier world also enters victory mode. Only a fresh
    transition in the final world starts the confirmation window. -/
def step (category : Route) (p : Progress) (picture : Nat) (sample : Sample)
    (ending : Bool) : Except String Progress := do
  if p.confirmed then return p
  if let some win := p.victory then
    unless sample.mode == 2 && sample.world == 8 do
      throw s!"left victory before the closing prompt after picture {win}"
    if ending then
      if p.prompt.isSome then return {p with confirmed := true}
      return {p with prompt := some picture}
    return {p with prompt := none}
  let mut stages := p.stages
  if sample.mode == 1 then
    unless (1 ≤ sample.world && sample.world ≤ 8 && 1 ≤ sample.stage && sample.stage ≤ 4) do
      throw s!"invalid stage {sample.world}-{sample.stage}"
    let stage := (sample.world - 1) * 4 + sample.stage
    if stages.back? != some stage then
      if stages.isEmpty && stage != 1 then throw "expected a fresh World 1-1 start"
      if category == .warpless && stage != stages.size + 1 then
        throw s!"expected stage {stages.size+1} of 32, got {sample.world}-{sample.stage}"
      stages := stages.push stage
  if sample.mode == 2 && sample.world == 8 && p.previous.mode == 1 then
    unless !stages.isEmpty do throw "victory without gameplay"
    if category != .any then
      unless p.previous.world == 8 && p.previous.stage == 4 && sample.stage == 4 do
        throw "expected a World 8-4 finish"
    if category == .warpless && stages.size != 32 then throw "missing stage before 8-4"
    return {p with stages, previous := sample, victory := some picture}
  return {p with stages, previous := sample}

structure Receipt where
  recording : String
  metric : String
  engine : String
  pad2_connected : Bool
  headless : Bool
  game_sha256 : String
  input_sha256 : String
  profile : String
  clock : String
  clock_id : String
  rule_version : Nat := ruleVersion
  revision : String := revisionId
  timing : String := videoStandard
  value_frames : Nat
  movie_rows : Nat
  pictures : Nat
  start_row : Nat
  victory_row : Nat
  start_picture : Nat
  victory_picture : Nat
  prompt_picture : Nat
  start_to_victory_frames : Nat
  start_to_victory_ppu_dots : Nat
  start_to_victory_ns : Nat
  deriving Lean.ToJson

/-- Display the Start-to-victory dots in whole milliseconds. For complete
    movies use the NTSC movie clock, rounded once to the nearest millisecond.
    The ranked score remains an exact frame count on both clocks. -/
def scoreMilliseconds (elapsed : Bool) (dots frames : Nat) : Nat :=
  if elapsed then dots * 35200 / 189000000
  else (frames * 59561 * 1000 + 3579546 / 2) / 3579546

/-- Keep the standard grade fields alongside the observations that explain
    the score. A candidate needs independent review before publication. -/
def grade (b : Leader) (r : Receipt) : Lean.Json :=
  (Lean.toJson r).mergeObj <| Lean.Json.mkObj [
    ("game", "nes/smb1"), ("version", 1), ("category", r.metric),
    ("unit", "frames"), ("objective", "minimize"), ("value", Lean.toJson r.value_frames),
    ("input_frames", Lean.toJson r.movie_rows), ("finish_frame", Lean.toJson r.victory_row),
    ("score_ms", Lean.toJson (scoreMilliseconds (r.clock_id == "elapsed")
      r.start_to_victory_ppu_dots r.value_frames)),
    ("prompt_row", Lean.toJson (FCEUX.movieRow r.prompt_picture)),
    ("confirmation_row", Lean.toJson (FCEUX.movieRow (r.prompt_picture + 1))),
    ("baseline", b.id), ("baseline_frames", Lean.toJson b.frames),
    ("baseline_victory_row", Lean.toJson b.victory),
    ("ranked_frame_delta", Lean.toJson (Int.ofNat r.value_frames - Int.ofNat b.frames)),
    ("victory_row_delta", Lean.toJson (Int.ofNat r.victory_row - Int.ofNat b.victory)),
    ("comparison", comparison b r.value_frames r.victory_row), ("status", "candidate")]

/-- After the final input, only a recorded victory permits confirmation. -/
def needsConfirmation (p : Progress) (count : Nat) : Except String Bool := do
  if p.victory.isNone then throw s!"recording ended before victory at FM2 row {count}"
  return !p.confirmed

def clockLabel (clock : Clock) : String :=
  if clock == .elapsed then "first Start through victory inclusive" else "complete FM2 recording"

def profileLabel (rows : ByteArray) : String :=
  if rows[0]! == 1 then "NTSC / FCEUX idle reset / put first / dot 0"
  else "NTSC / FCEUX power on / put first / dot 0"

/-- Picture n uses row n + 1. Allow 900 more pictures to confirm a recorded finish. -/
def lastPicture (rows : ByteArray) := rows.size / 3 - 1 + 900

def checkStart (rows : ByteArray) (target : Target) : Except String Nat := do
  let start ← firstStart rows
  if let some ref := target.expected then
    let count := rows.size / 3
    unless count == ref.movieRows && FCEUX.movieRow start == ref.start do
      throw s!"expected {ref.movieRows} rows and Start on row {ref.start}, got {count} and {start+1}"
  return start

/-- Save the timing and route observations together with a machine checkpoint. -/
structure Judge where
  last : Nat := 0
  progress : Progress := {}
  beginDots : Nat := 0
  elapsedDots : Nat := 0
  stats : ReplayProfile.Data := {}

/-- Stop at an inclusive picture boundary. A failed route is a rejected
    candidate. Emulator failures stay in IO and stop the whole search. -/
def runUntil (rom rows : ByteArray) (target : Target) (category : Route) (start : Nat)
    (headless profiling : Bool) (advance : FrameReplay.BranchStep) (old : Judge)
    (limit : Nat) : ExceptT String IO Judge := do
  let count := rows.size / 3
  let mut stats := old.stats
  let mut p := old.progress
  let mut beginDots := old.beginDots
  let mut elapsedDots := old.elapsedDots
  let mut last := old.last
  for i in [old.last+1:min limit (lastPicture rows) + 1] do
    if i ≥ count then
      unless ← needsConfirmation p count do break
    let row := FCEUX.movieRow i
    let where_ := s!"{target.id} picture {i}, FM2 row {row}"
    let one := if i < count then rows[3*i+1]! else 0
    let two := if i < count then rows[3*i+2]! else 0
    let needPrompt := p.victory.isSome && !p.confirmed
    let capture : FrameReplay.Capture := match headless, needPrompt with
      | false, false => .state
      | false, true => .video
      | true, false => .ram
      | true, true => .rows 144 168
    let before ← if profiling then liftM (m := IO) IO.monoNanosNow else pure 0
    let frame ← liftM (m := IO) do
      try advance i one two capture catch e =>
        throw <| IO.userError s!"{where_}: {e}"
    let frame ← frame.mapError (fun cycles ↦ s!"{where_}: CPU jam after {cycles} cycles")
    let after ← if profiling then liftM (m := IO) IO.monoNanosNow else pure 0
    if i + 1 == start then beginDots := frame.boundary
    last := i
    let sample := observe frame.ram
    if i ≤ start && sample.mode != (if i == start then 1 else 0) then
      throw s!"{where_}: Start and first gameplay disagree"
    let ending := needPrompt && hasEnding rom frame.colors (if headless then 144 else 0)
    p ← (step category p i sample ending).mapError fun e ↦ s!"{where_}: {e}"
    if p.victory == some i then
      elapsedDots := frame.boundary - beginDots
    if let some ref := target.expected then
      let win := ref.finishes[0]!
      if p.victory == some i && row != win then
        throw s!"{where_}: expected victory on FM2 row {win}"
      if row == win && p.victory.isNone then
        throw s!"{where_}: expected victory, got {sample.world}-{sample.stage} mode {sample.mode}"
    if profiling then
      let stop ← liftM (m := IO) IO.monoNanosNow
      stats := ReplayProfile.record stats i (after - before) (stop - after)
  return ⟨last, p, beginDots, elapsedDots, stats⟩

structure Timing where
  value : Nat
  victory_row : Nat
  prompt_picture : Nat
  start_to_victory_ppu_dots : Nat
  pictures : Nat
  deriving BEq, Lean.ToJson

def finish (state : Judge) (clock : Clock) (start count : Nat) : Except String Timing := do
  let p := state.progress
  let some victory := p.victory | throw "recording ended before victory"
  let some shown := p.prompt | throw "missing closing prompt"
  unless p.confirmed do throw "unconfirmed closing prompt"
  let value := if clock == .elapsed then victory - start + 1 else count
  return ⟨value, victory + 1, shown, state.elapsedDots, state.last⟩

/-- A continued neutral tail confirms the end screen only. It cannot score
    a victory after the recording has stopped. -/
def replay (rom rows : ByteArray) (gameSha : String) (target : Target)
    (pad2Connected : Bool) (engine : FrameReplay.Engine)
    (profile : Option System.FilePath) (headless : Bool) : IO Receipt := do
  let start ← IO.ofExcept (checkStart rows target)
  let count := rows.size / 3
  let category ← IO.ofExcept (route target.metric)
  let state ← FrameReplay.withEngine engine rom (pad2Connected := pad2Connected) fun advance ↦ do
    let step : FrameReplay.BranchStep := fun i a b c ↦ Except.ok <$> advance i a b c
    IO.ofExcept (← (runUntil rom rows target category start headless profile.isSome
      step {} (lastPicture rows)).run)
  let timing ← IO.ofExcept (finish state target.clock start count)
  let victory := timing.victory_row - 1
  let elapsedDots := state.elapsedDots
  let receipt : Receipt := {
    recording := target.id, metric := target.metric, engine := engine.name, headless, pad2_connected := pad2Connected
    game_sha256 := gameSha, input_sha256 := target.sha
    profile := profileLabel rows, clock := clockLabel target.clock, clock_id := target.clock.id
    value_frames := timing.value, movie_rows := count, pictures := state.last
    start_row := start + 1, victory_row := timing.victory_row
    start_picture := start, victory_picture := victory, prompt_picture := timing.prompt_picture
    start_to_victory_frames := victory - start + 1, start_to_victory_ppu_dots := elapsedDots
    start_to_victory_ns := nanoseconds elapsedDots
  }
  if let some path := profile then
    ReplayProfile.save path engine.name target.id headless state.stats
  return receipt

end Lemurs.NES.Games.SMB1.FullGame
