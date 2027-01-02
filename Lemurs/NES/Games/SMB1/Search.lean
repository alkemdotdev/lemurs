import Lemurs.NES.Games.SMB1.FullGame

/-! One edit per branch. Score against the same category, clock and
    finish as a complete replay, including its unchanged suffix. -/
namespace Lemurs.NES.Games.SMB1.Search
open FullGame

structure Edit where
  row : Nat
  port : Nat
  button : String
  mask : Nat
  deriving BEq, Lean.ToJson

structure Plan where
  first : Nat
  last : Nat
  budget : Nat
  actions : Array Edit
  cold : Bool

private def number (flag s : String) : Except String Nat := do
  let some n := s.toNat? | throw s!"expected a positive number for {flag}"
  if n == 0 then throw s!"expected a positive number for {flag}"
  return n

private def buttons := #["A","B","Select","Start","Up","Down","Left","Right"]

def parse (args : List String) : Except String Plan := do
  let "--from-row" :: a :: "--to-row" :: b :: "--budget" :: k :: flags := args
    | throw "expected --from-row N --to-row N --budget N"
  let first ← number "--from-row" a
  let last ← number "--to-row" b
  let budget ← number "--budget" k
  if first > last then throw "expected --from-row <= --to-row"
  if budget > 4096 then throw "budget must be 1 to 4096 proposals"
  let cold := flags.getLast? == some "--cold"
  let flags := if cold then flags.dropLast else flags
  if flags == ["--delete-row"] then
    return ⟨first, last, budget, #[⟨0,0,"delete-row",0⟩], cold⟩
  let ["--port", p, "--buttons", keys] := flags
    | throw "expected --port 1|2 --buttons A,B,... or --delete-row"
  let port ← number "--port" p
  if port > 2 then throw "expected controller port 1 or 2"
  let mut actions := #[]
  for name in keys.splitOn "," do
    let some i := buttons.findIdx? (·.toLower == name.toLower)
      | throw s!"unknown button '{name}', expected A,B,Select,Start,Up,Down,Left,Right"
    let action : Edit := ⟨0,port,buttons[i]!,1 <<< i⟩
    if actions.contains action then throw s!"duplicate button {name}"
    actions := actions.push action
  return ⟨first,last,budget,actions,cold⟩

def edits (plan : Plan) : Array Edit := Id.run do
  let mut out := #[]
  for row in [plan.first:plan.last+1] do
    for action in plan.actions do
      if out.size == plan.budget then return out
      out := out.push {action with row}
  return out

/-- One-based FM2 rows contain command, port 1, port 2. A deletion always
    removes all three bytes. Button edits preserve every other bit. -/
def change (rows : ByteArray) (edit : Edit) : ByteArray :=
  let offset := 3 * (edit.row - 1)
  if edit.port == 0 then rows.extract 0 offset ++ rows.extract (offset+3) rows.size
  else
    let i := offset + edit.port
    rows.set! i (rows[i]! ^^^ edit.mask.toUInt8)

structure Trial where
  edit : Edit
  comparison : String
  timing : Option Timing
  reason : Option String
  emulated_frames : Nat
  deriving Lean.ToJson

structure Result where
  seed : Timing
  best : Timing
  edit : Option Edit
  trials : Array Trial
  checkpoint_frames : Nat
  deriving Lean.ToJson

/-- Ties retain the original route. A shorter input must also advance
    the victory event to count as a timing gain. -/
def improves (clock : Clock) (best next : Timing) : Bool :=
  next.value < best.value && (clock == .elapsed || next.victory_row < best.victory_row)

/-- Test doubles can supply a small deterministic console. A checkpoint
    holds the full machine with the judge at the same picture boundary. -/
structure Core (σ : Type) where
  power : Unit → σ
  resume : σ → IO (FrameReplay.BranchStep × IO σ)

private structure Checkpoint (σ : Type) where
  machine : σ
  judge : Judge

private def play (core : Core σ) (rom rows : ByteArray) (target : Target)
    (category : Route) (start : Nat) (saved : Checkpoint σ) :
    IO (Except String Timing × Nat) := do
  let (advance, _) ← core.resume saved.machine
  let count := rows.size / 3
  let frames ← IO.mkRef 0
  let measured : FrameReplay.BranchStep := fun i a b capture ↦ do
    let outcome ← advance i a b capture
    if outcome.isOk then frames.modify (· + 1)
    return outcome
  let result ← (runUntil rom rows target category start true false measured saved.judge
    (lastPicture rows)).run
  return (result.bind (finish · target.clock start count), ← frames.get)

/-- Run the unmodified input up to the next fork. Row r drives picture
    r - 1, so the state before this row has just finished picture r - 2. -/
private def move (core : Core σ) (rom rows : ByteArray) (target : Target)
    (category : Route) (start : Nat) (saved : Checkpoint σ) (row : Nat) :
    IO (Checkpoint σ) := do
  if row - 2 == saved.judge.last then return saved
  let (advance, snapshot) ← core.resume saved.machine
  let judge ← IO.ofExcept (← (runUntil rom rows target category start true false
    advance saved.judge (row - 2)).run)
  unless judge.last == row - 2 do throw <| IO.userError s!"cannot reach row {row}"
  return ⟨← snapshot, judge⟩

def campaign (core : Core σ) (rom rows : ByteArray) (target : Target) (plan : Plan) :
    IO Result := do
  let some ref := target.expected | throw <| IO.userError "a reviewed seed is required"
  let start ← IO.ofExcept (checkStart rows target)
  let category ← IO.ofExcept (route target.metric)
  unless plan.first > ref.start && plan.first ≤ plan.last && plan.last ≤ ref.finishes[0]! do
    throw <| IO.userError s!"choose rows {ref.start+1} to {ref.finishes[0]!} after Start through victory"
  let cold := fun () ↦ Checkpoint.mk (core.power ()) {}
  let forkAt := move core rom rows target category start
  let mut saved ← if plan.cold then pure (cold ()) else forkAt (cold ()) plan.first
  let (seed, _) ← play core rom rows target category start saved
  let seed ← IO.ofExcept seed
  let baseline : Leader := ⟨target.id,seed.value,seed.victory_row,target.clock⟩
  let mut best := seed
  let mut winner := none
  let mut trials := #[]
  for edit in edits plan do
    if !plan.cold then saved ← forkAt saved edit.row
    let prior := if plan.cold then cold () else saved
    let action := if edit.port == 0 then "delete" else s!"pad {edit.port} {edit.button}"
    let branch := {target with id := s!"{action} on row {edit.row}", expected := none}
    let (result, steps) ← play core rom (change rows edit) branch category start prior
    match result with
    | .error why => trials := trials.push (Trial.mk edit "rejected" none (some why) steps)
    | .ok t =>
      let label := comparison baseline t.value t.victory_row
      trials := trials.push ⟨edit, label, some t, none, steps⟩
      if improves target.clock best t then
        best := t
        winner := some edit
  let selection := winner.elim rows (change rows)
  let (checked, _) ← play core rom selection {target with expected := none} category start (cold ())
  unless (← IO.ofExcept checked) == best do
    throw <| IO.userError "winning observations changed on cold replay"
  let extra := if plan.cold then 0 else saved.judge.last - (plan.first - 2)
  return ⟨seed, best, winner, trials, extra⟩

/-- A single recording can qualify under more than one clock. Resolve
    its digest only among entries in the requested category. -/
def reviewed (catalog : Catalog) (metric sha : String) : Except String Target := do
  let b ← leader catalog metric
  let entries := catalog.runs.filter (·.metric == metric)
  let (listing, ref, clock) ← (lookup {catalog with runs := entries} sha).mapError
    (fun why ↦ s!"{metric}: {why}")
  let score := if clock == .movie then ref.movieRows else ref.finishes[0]! - ref.start + 1
  unless score == b.frames && (clock == .elapsed || ref.finishes[0]! == b.victory) do
    throw s!"choose a leading input such as {b.id} for {metric}"
  return ⟨listing.id,metric,sha,clock,some ref⟩

def run (rom rows : ByteArray) (gameSha sha metric : String) (catalog : Catalog)
    (connected : Bool) (plan : Plan) : IO Lean.Json := do
  let target ← IO.ofExcept (reviewed catalog metric sha)
  let some ref := target.expected | throw <| IO.userError "missing reviewed input"
  if !connected && plan.actions.any (·.port == 2) then
    throw <| IO.userError "controller 2 is disconnected"
  let board ← IO.ofExcept (Cartridge.parseWith .compatibility rom)
  let profile := {FCEUX.profile with pad2Connected := connected}
  let core : Core Console.State := ⟨fun _ ↦ Console.powerWith board profile false, FrameReplay.resume⟩
  let before ← IO.monoNanosNow
  let result ← campaign core rom rows target plan
  let elapsed := (← IO.monoNanosNow) - before
  let proposals := result.trials.size
  let total := (plan.last - plan.first + 1) * plan.actions.size
  let work := result.trials.foldl (fun n t ↦ n + t.emulated_frames) 0
  let pictures := result.seed.pictures + work + result.checkpoint_frames + result.best.pictures
  return (Lean.toJson result).mergeObj <| Lean.Json.mkObj [
    ("game", "nes/smb1"), ("version", 1), ("game_sha256",gameSha), ("input_sha256",sha),
    ("category",metric), ("recording",target.id), ("engine","lean"), ("headless",true),
    ("rule_version",Lean.toJson ruleVersion), ("revision",revisionId),
    ("timing",videoStandard), ("clock_id",target.clock.id),
    ("clock",clockLabel target.clock), ("profile",profileLabel rows), ("unit","frames"),
    ("input_frames",Lean.toJson ref.movieRows), ("pad2_connected",Lean.toJson connected),
    ("port",Lean.toJson (plan.actions[0]?.bind fun e ↦ if e.port == 0 then none else some e.port)),
    ("actions",Lean.toJson (plan.actions.map (·.button))),
    ("verified",true), ("status","candidate"), ("start_row", Lean.toJson ref.start),
    ("from_row",Lean.toJson plan.first), ("to_row",Lean.toJson plan.last),
    ("mode", if plan.cold then "cold" else "checkpoint"),
    ("proposals",Lean.toJson proposals), ("possible",Lean.toJson total),
    ("budget",Lean.toJson plan.budget), ("exhausted",Lean.toJson (proposals == total)),
    ("emulated_frames",Lean.toJson pictures), ("elapsed_ns",Lean.toJson elapsed)]

end Lemurs.NES.Games.SMB1.Search
