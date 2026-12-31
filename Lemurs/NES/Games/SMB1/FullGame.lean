import Lemurs.NES.ReplayProfile
import Lemurs.NES.FrameReplay
import Lemurs.NES.Games.SMB1.ReplayIO

/-! Cold replay of the checked NTSC inputs. Observe the transition into victory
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
  replay : Option Reference := none
  movieFrames : Option Nat := none
  elapsedFrames : Option Nat := none
  deriving Lean.FromJson

structure Metric where
  id : String
  version : String
  clock : String
  unit : String
  deriving Lean.FromJson

structure Catalog where
  metrics : Array Metric
  runs : Array Listing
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

def clockFor (catalog : Catalog) (listing : Listing) : Except String Clock := do
  let [metric] := catalog.metrics.toList.filter (·.id == listing.metric)
    | throw s!"expected one timing rule for {listing.metric}"
  unless metric.version == "NTSC" && metric.unit == "ms" do
    throw s!"{metric.id}: expected an NTSC timing category"
  match metric.clock, listing.movieFrames, listing.elapsedFrames with
  | "elapsed", none, some _ => return .elapsed
  | "movie", some _, none => return .movie
  | _, _, _ => throw s!"{listing.id}: frame count does not match clock '{metric.clock}'"

def lookup (catalog : Catalog) (sha : String) : Except String (Listing × Reference × Clock) := do
  let [r] := catalog.runs.toList.filter (fun r ↦
    r.replay.any (fun e ↦ e.inputSha256 == sha))
    | throw s!"expected one reviewed recording in runs.json for SHA-256 {sha}"
  let some ref := r.replay | throw "missing reference counters"
  unless ref.finishes.size ≥ 2 && ref.finishes.all (· == ref.finishes[0]!) &&
      ref.start > 1 && ref.start ≤ ref.finishes[0]! && ref.finishes[0]! ≤ ref.movieRows do
    throw s!"{r.id}: inconsistent reference counters"
  return (r, ref, ← clockFor catalog r)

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
  headless : Bool
  game_sha256 : String
  input_sha256 : String
  profile : String
  clock : String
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

/-- A continued neutral tail confirms the end screen only. It cannot score
    a victory after the recording has stopped. -/
def replay (rom rows : ByteArray) (gameSha : String) (listing : Listing)
    (ref : Reference) (clock : Clock) (engine : FrameReplay.Engine)
    (profile : Option System.FilePath) (headless : Bool) : IO Receipt := do
  let start ← IO.ofExcept (firstStart rows)
  let count := rows.size / 3
  let category ← IO.ofExcept (route listing.metric)
  unless count == ref.movieRows && FCEUX.movieRow start == ref.start do
    throw <| IO.userError s!"expected {ref.movieRows} rows and Start on row {ref.start}, got {count} and {start+1}"
  let result ← FrameReplay.withEngine engine rom fun advance ↦ do
    let mut stats : ReplayProfile.Data := {}
    let mut p : Progress := {}
    let mut beginDots := 0
    let mut elapsedDots := 0
    let mut last := 0
    for i in [1:count + 900] do
      if i ≥ count && p.confirmed then break
      let row := FCEUX.movieRow i
      let where_ := s!"{listing.id} picture {i}, FM2 row {row}"
      let one := if i < count then rows[3*i+1]! else 0
      let two := if i < count then rows[3*i+2]! else 0
      let needPrompt := p.victory.isSome && !p.confirmed
      let capture : FrameReplay.Capture := match headless, needPrompt with
        | false, false => .state
        | false, true => .video
        | true, false => .ram
        | true, true => .rows 144 168
      let before ← if profile.isSome then IO.monoNanosNow else pure 0
      let frame ← try advance i one two capture catch e =>
        throw <| IO.userError s!"{where_}: {e}"
      let after ← if profile.isSome then IO.monoNanosNow else pure 0
      if i + 1 == start then beginDots := frame.boundary
      last := i
      let sample := observe frame.ram
      if i ≤ start && sample.mode != (if i == start then 1 else 0) then
        throw <| IO.userError s!"{where_}: Start and first gameplay disagree"
      let ending := needPrompt && hasEnding rom frame.colors (if headless then 144 else 0)
      p ← IO.ofExcept ((step category p i sample ending).mapError fun e ↦ s!"{where_}: {e}")
      if p.victory == some i then
        elapsedDots := frame.boundary - beginDots
        unless row == ref.finishes[0]! do
          throw <| IO.userError s!"{where_}: expected victory on FM2 row {ref.finishes[0]!}"
      if row == ref.finishes[0]! && p.victory.isNone then
        throw <| IO.userError s!"{where_}: expected victory, got {sample.world}-{sample.stage} mode {sample.mode}"
      if profile.isSome then
        let stop ← IO.monoNanosNow
        stats := ReplayProfile.record stats i (after - before) (stop - after)
    let some victory := p.victory | throw <| IO.userError "recording ended before victory"
    let some shown := p.prompt | throw <| IO.userError "missing closing prompt"
    unless p.confirmed do throw <| IO.userError "unconfirmed closing prompt"
    let elapsed := victory - start + 1
    let interval := clock == .elapsed
    let value := if interval then elapsed else count
    unless (if interval then listing.elapsedFrames else listing.movieFrames) == some value do
      throw <| IO.userError s!"{listing.id}: published count differs from {value} frames"
    let receipt : Receipt := {
      recording := listing.id, metric := listing.metric, engine := engine.name, headless
      game_sha256 := gameSha, input_sha256 := ref.inputSha256
      profile := "NTSC / FCEUX idle reset / put first / dot 0"
      clock := if interval then "first Start through victory inclusive" else "complete FM2 recording"
      value_frames := value, movie_rows := count, pictures := last
      start_row := start + 1, victory_row := victory + 1
      start_picture := start, victory_picture := victory, prompt_picture := shown
      start_to_victory_frames := elapsed, start_to_victory_ppu_dots := elapsedDots
      start_to_victory_ns := nanoseconds elapsedDots
    }
    return (receipt, stats)
  if let some path := profile then
    ReplayProfile.save path engine.name listing.id headless result.2
  return result.1

end Lemurs.NES.Games.SMB1.FullGame
