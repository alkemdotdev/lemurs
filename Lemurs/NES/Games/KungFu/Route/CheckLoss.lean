import Lemurs.NES.Games.KungFu.Route.Fights
import Lemurs.NES.Games.KungFu.Route.Survey

/-! Check private fight_cost receipts against the ranked floor splits.
A comparison with the lower bound is a trace check, not a proof that all
plays obey the relaxed model. -/
open Lean Lemurs.NES.Games.KungFu.Route Lemurs.NES.Games.KungFu.Route.Loss

private structure Floor where
  ready : Nat
  stairs : Nat
  boss : Nat
  initial : Bool
  ordinary : Bool
  loss : Nat
  zero : Nat
  free : Nat
  away1 : Nat
  away2 : Nat
  other : Nat
  landings : Nat
  missedLandings : Array Nat
  deriving FromJson

private structure Report where
  id : String
  trace : Bool
  sha256 : String
  floors : Array Floor
  deriving FromJson

private structure Totals where
  steps : Nat := 0
  landings : Nat := 0
  ordinary : Nat := 0
  tight : Nat := 0
  traces : Nat := 0

private def verify (splits : Json) (run : Run) (r : Report) (totals : Totals) :
    Except String Totals := do
  let digest ← if r.trace then
    (← splits.getObjVal? run.id).getObjValAs? String "ramSha256"
    else pure run.sha
  unless r.id == run.id && r.sha256 == digest && r.floors.size == 5 do
    throw s!"{run.id}: wrong input identity or incomplete floors"
  let mut count := { totals with traces := totals.traces + if r.trace then 1 else 0 }
  let s := run.splits
  for f in r.floors, i in [:5] do
    let label := s!"{run.id}, floor {i+1}"
    unless (f.ready, f.boss, f.stairs) == (s.ready[i]!, s.boss[i]!, s.stairs[i]!) do
      throw s!"{label}: expected READY/boss/stairs from splits.json"
    let play := f.stairs - f.ready
    let steps := f.zero + f.free + f.away1 + f.away2
    unless f.initial && f.zero > 0 && f.missedLandings.isEmpty do
      throw s!"{label}: check cold start or landings {f.missedLandings}"
    unless steps + 1 == play && f.other == 0 do
      throw s!"{label}: expected {play - 1} classified steps, saw {steps}"
    let units := charge f.zero (f.away1 + 2*f.away2)
    unless units == f.loss do throw s!"{label}: expected {units} units, saw {f.loss}"
    unless travel units == play do
      throw s!"{label}: expected {travel units} frames through stair entry, saw {play}"
    if r.id == "Skim" then
      let want := #[reference.staff, reference.boomerang, reference.giant,
        reference.wizard, reference.mrX][i]!
      unless units == want do throw s!"{label}: expected {want} units, saw {units}"
    count := { count with steps := count.steps + steps, landings := count.landings + f.landings }
    unless f.ordinary == (s.health[i]! ≤ 48) do throw s!"{label}: unexpected exit type"
    if !f.ordinary then continue
    let actual := s.ready[i+1]?.getD s.finish - f.ready
    let minTime := split (i+1) units
    unless minTime ≤ actual do
      throw s!"{label}: expected at least {minTime} frames, saw {actual}"
    count := { count with ordinary := count.ordinary + 1,
                          tight := count.tight + if minTime == actual then 1 else 0 }
  return count

private def estimate (values : List String) : IO Unit := do
  let costs ← values.mapM fun field => do
    let some n := field.toNat? | throw <| IO.userError s!"expected a loss in units, saw {field}"
    pure n
  let [a, b, c, d, e] := costs | throw <| IO.userError "expected five losses in floor order"
  let k : Costs := ⟨a, b, c, d, e⟩
  for cost in costs, i in [:5] do
    IO.println s!"Floor {i+1}: {travel cost} frames to stairs, {split (i+1) cost} frames for split"
  IO.println s!"Ordinary route: at least {bound k} frames, {recovered k} units recovered"

def main (args : List String) : IO Unit := do
  if let "--units" :: values := args then return ← estimate values
  let [dir] := args | throw <| IO.userError "expected a directory of fight_cost reports by ID"
  let game : System.FilePath := "Lemurs/NES/Games/KungFu"
  let runs ← IO.FS.readFile (game / "runs.json")
  let file ← IO.FS.readFile (game / "splits.json")
  let splits ← IO.ofExcept (Json.parse file)
  let data ← IO.ofExcept (recordings runs file)
  let mut totals := {}
  for run in data do
    let raw ← IO.FS.readFile (System.FilePath.mk dir / (run.id ++ ".json"))
    let report ← IO.ofExcept ((Json.parse raw).bind fromJson?)
    totals ← IO.ofExcept (verify splits run report totals)
  IO.println s!"{data.size} runs ({totals.traces} archived traces), {5*data.size} cold starts, \
    {totals.landings} landings, {totals.steps} pre-clamp updates"
  IO.println s!"{totals.ordinary} ordinary splits met the bound, {totals.tight} matched it, \
    {5*data.size - totals.ordinary} outside the bonus model"
