import Lean.Data.Json
import Lemurs.NES.Games.KungFu.Route

/-! Compare whole floors on each recording's visible clock, including the FM2
whose first READY disappears on frame 489. Eligibility comes from runs.json. -/
namespace Lemurs.NES.Games.KungFu.Route
open Lean

structure Splits where
  ready : Array Nat
  boss : Array Nat
  stairs : Array Nat
  health : Array Nat
  loads : Array Nat
  finish : Nat
  rescue : Nat
  deriving FromJson

structure Run where
  id : String
  sha : String
  rows : Nat
  splits : Splits

def recordings (runs splits : String) : Except String (Array Run) := do
  let data ← Json.parse splits
  let mut result := #[]
  for row in ← (← Json.parse runs).getObjValAs? (Array Json) "runs" do
    if (← row.getObj?).get? "excluded" == some (toJson true) then continue
    let id ← row.getObjValAs? String "id"
    let s ← data.getObjValAs? Splits id
    let replay ← row.getObjVal? "replay"
    let sha ← replay.getObjValAs? String "inputSha256"
    let rows ← replay.getObjValAs? Nat "movieRows"
    unless s.ready.size == 5 && s.boss.size == 5 && s.stairs.size == 5 &&
        s.health.size == 5 && s.loads.size == 4 do throw s!"{id}: incomplete splits"
    unless s.ready[0]! == (← replay.getObjValAs? Nat "start") &&
        s.finish - s.ready[0]! == (← row.getObjValAs? Nat "elapsedFrames") &&
        (← replay.getObjValAs? (Array Nat) "finishes") == #[s.finish, s.finish] &&
        s.finish == s.stairs[4]! + 2 && s.finish < s.rescue do
      throw s!"{id}: visible start or finish does not match the receipt"
    for i in [:5] do
      unless s.ready[i]! < s.boss[i]! && s.boss[i]! < s.stairs[i]! &&
          s.ready[i]! + 1408 ≤ s.stairs[i]! do
        throw s!"{id}, floor {i+1}: check the crossing and boss order"
      if i < 4 then
        unless s.stairs[i]! < s.loads[i]! && s.loads[i]! + 159 == s.ready[i+1]! do
          throw s!"{id}, floor {i+1}: expected stairs, load and 159 frames to READY disappearing"
    result := result.push ({id, sha, rows, splits := s} : Run)
  unless !result.isEmpty do throw "no eligible runs"
  return result

/-- Permit a different recording on each floor. This deliberately ignores
whether the end state of one recording can start another recording's leg. -/
def survey (runs splits : String) : Except String Json := do
  let data ← recordings runs splits
  let mut minima : Array Nat := #[]
  for i in [:5] do
    let times : Array Nat := data.map fun r ↦
      let s := r.splits
      (s.ready[i+1]?.getD s.finish) - s.ready[i]!
    let some best := times.min? | throw s!"no times on floor {i+1}"
    minima := minima.push best
  let tied := data.filter fun r ↦ r.splits.finish - r.splits.ready[0]! == minima.sum
  let tails : Array Nat := data.map fun r ↦ r.splits.finish - r.splits.loads[2]!
  let some shortest := tails.min? | throw "no recorded tails"
  let walk := framesLeft .left (entrance .left)
  let fast : Leg := ⟨walk, 1, 128⟩
  return Json.mkObj [("version", toJson 1), ("runs", toJson data.size),
    ("floorMinima", toJson minima), ("matchingRuns", toJson tied.size),
    ("shortestTail", toJson shortest), ("matchingTails", toJson (tails.count shortest)),
    ("modelFrames", toJson (elapsed fast fast fast fast walk))]

end Lemurs.NES.Games.KungFu.Route
