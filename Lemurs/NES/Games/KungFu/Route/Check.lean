import Lemurs.NES.Games.KungFu.Route.Survey

/-! Compare private observations from the Rust route binary with independent
graded splits. Retain off-model entries instead of fitting them to the bonus. -/
open Lemurs.NES.Games.KungFu Lemurs.NES.Games.KungFu.Route Lean

private structure Event where
  kind : String
  frame : Nat
  floor : Nat
  x : Nat
  fraction : Nat
  health : Nat
  timer : Nat
  phase : Nat
  actor : Nat
  deriving FromJson

private structure Report where
  inputSha256 : String
  startup : Nat
  through : Nat
  events : Array Event
  violations : Array Event
  clockRows : Nat
  motionSteps : Nat
  deriving FromJson

private def checkEvent (r : Report) (idx : Nat) (kind : String) (floor frame : Nat) :
    Except String Event := do
  let want := s!"{kind} on floor {floor}, frame {frame}"
  let some e := r.events[idx]? | throw s!"expected {want}, event stream ended"
  unless (e.kind, e.floor, e.frame) == (kind, floor, frame) do
    throw s!"expected {want}, saw {e.kind} on floor {e.floor}, frame {e.frame}"
  return e

private def check (run : Run) (r : Report) : Except String (Array String) := do
  let s := run.splits
  unless r.inputSha256 == run.sha && r.through == run.rows + 1200 &&
      r.startup == (if run.id == "M1358" then 0 else 2) do
    throw "wrong recording, startup pictures or observation length"
  let mut exceptions := #[]
  let mut steps := 0
  for i in [:5] do
    let floor := i + 1
    let ready := s.ready[i]!
    let _ ← checkEvent r (4*i) "play" floor (ready - 1)
    let boss ← checkEvent r (4*i+1) "boss" floor s.boss[i]!
    let stair ← checkEvent r (4*i+2) "stairs" floor s.stairs[i]!
    let goal := if floor % 2 == 1 then Physics.Walk.Direction.left else .right
    let p : Walker := ⟨boss.x, boss.fraction.toUInt8⟩
    unless boss.fraction ≤ 255 && inTime goal boss.frame stair.frame p do
      throw <| s!"floor {floor}: from frame {boss.frame}, expected stairs no earlier than " ++
        s!"{boss.frame + framesLeft goal p}, saw {stair.frame}"
    for e in [boss, stair] do
      let c := readClock (e.frame - ready)
      unless (e.timer, e.phase) == (c.units, c.wait) do
        throw s!"frame {e.frame}: expected timer/phase {c.units}/{c.wait}, saw {e.timer}/{e.phase}"
    unless stair.health == s.health[i]! do
      throw s!"frame {stair.frame}: expected health {s.health[i]!}, saw {stair.health}"
    let dt := stair.frame - ready
    steps := steps + dt
    if floor == 5 then break
    let load ← checkEvent r (4*i+3) "load" (floor+1) s.loads[i]!
    let leg : Leg := ⟨dt, stair.health, stair.actor⟩
    if stair.health > 48 then
      exceptions := exceptions.push
        s!"floor {floor}, frame {stair.frame}: health {stair.health}, observed load {load.frame}"
    else
      let _ ← Bonus.predict (entry floor leg)
      let expected := ready + loadAfter floor leg
      unless expected == load.frame do
        throw s!"floor {floor}: expected load on frame {expected}, saw {load.frame}"
  -- A second loop can follow. Only compare the first rescue.
  let _ ← checkEvent r 19 "rescue" 5 (s.rescue - 6)
  unless r.motionSteps == steps && r.clockRows == steps + 5 do
    throw s!"expected {steps} steps and {steps+5} clock rows, saw {r.motionSteps} and {r.clockRows}"
  for e in r.violations do
    unless e.kind == "clamp" && e.health > 48 &&
        r.events.any (fun z ↦ z.kind == "stairs" && z.frame == e.frame &&
          z.floor == e.floor && z.health == e.health && z.x == e.x) do
      throw s!"{e.kind} mismatch on floor {e.floor}, frame {e.frame}"
  return exceptions

def main (args : List String) : IO Unit := do
  let [dir] := args | throw <| IO.userError "expected a directory of ID.json route reports"
  let game : System.FilePath := "Lemurs/NES/Games/KungFu"
  let runs ← IO.FS.readFile (game / "runs.json")
  let splits ← IO.FS.readFile (game / "splits.json")
  let data ← IO.ofExcept (recordings runs splits)
  let mut steps := 0
  let mut rows := 0
  let mut outside := 0
  for run in data do
    let raw ← IO.FS.readFile (System.FilePath.mk dir / (run.id ++ ".json"))
    let report : Report ← IO.ofExcept ((Json.parse raw).bind fromJson?)
    let exceptions ← IO.ofExcept ((check run report).mapError fun e ↦ s!"{run.id}: {e}")
    for e in exceptions do IO.println s!"Outside the bonus model on {e}"
    for e in report.violations do
      IO.println s!"{e.kind} exception on frame {e.frame}, x = {e.x} px"
    outside := outside + exceptions.size
    steps := steps + report.motionSteps
    rows := rows + report.clockRows
  IO.println <| s!"{data.size} runs, {rows} clock rows, {steps} movement steps, " ++
    s!"{4*data.size-outside} load predictions matched, {outside} outside the model"
