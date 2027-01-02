import Lean.Data.Json
import Lemurs.NES.Games.PunchOut.Mechanics.Hit
import Lemurs.NES.Games.PunchOut.Mechanics.Knockdown
import Lemurs.NES.Games.PunchOut.Mechanics.Seconds
import Lemurs.NES.Games.PunchOut.Mechanics.Tyson

/-! `mechanics.json`, derived from the models and `fights.csv`, and the public checks
    that need no cartridge. -/
namespace Lemurs.NES.Games.PunchOut.Mechanics.Report
open Lean Mechanics Tyson

private def fraction (n d : Nat) : Json :=
  let g := Nat.gcd n d
  toJson [n / g, d / g]

private def actName : Nat → String
  | 0x17 => "uppercut at Mac's left side"
  | 0x1d => "uppercut at Mac's right side"
  | 0x1c => "hook at Mac's right side"
  | 0x15 => "hook at Mac's left side"
  | _ => "?"

private def graph (script : List Op) (chain : List Edge) : Json := Json.mkObj [
  ("firstWait", toJson (((nextPunch (codeOf (bytes script)) 0 1).map (·.1)).getD 0 0)),
  ("nodes", toJson ((punches script).map fun (i, rest, act) ↦
    Json.mkObj [("id", toJson i), ("act", toJson act), ("punch", actName act), ("rest", toJson rest)])),
  ("edges", toJson (chain.map fun e ↦ Json.mkObj [("from", toJson e.source), ("to", toJson e.target),
    ("pictures", toJson e.wait), ("odds", fraction e.weight 65536)]))]

/-- The first total wait that at least `percent` of the plays reach. -/
private def quantile (waits : List (Nat × Nat)) (percent : Nat) : Nat := Id.run do
  let total := (waits.map (·.2)).sum
  let mut seen := 0
  for (wait, weight) in waits do
    seen := seen + weight
    if seen * 100 ≥ total * percent then return wait
  return 0

private def plan (name : String) (chain : List Edge) (punches : Nat) : Json :=
  let n := punches - 1
  let (wait, weight) := fastest chain n 3
  let all := waits chain n 3
  Json.mkObj [("plan", name), ("punches", toJson punches), ("shortest", toJson wait),
    ("odds", fraction weight (65536 ^ n)), ("median", toJson (quantile all 50)),
    ("p90", toJson (quantile all 90)), ("longest", toJson ((all.getLast?.map (·.1)).getD 0))]

/-- Plays in a million for every ten pictures of waiting, from `start` on. -/
private def histogram (waits : List (Nat × Nat)) (start : Nat) : List Nat :=
  let total := (waits.map (·.2)).sum
  let bins := ((waits.getLast?.map (·.1)).getD start - start) / 10 + 1
  (List.range bins).map fun i ↦
    (((waits.filter fun w ↦ (w.1 - start) / 10 == i).map (·.2)).sum * 1000000 + total / 2) / total

private structure Fight where
  name : String
  rates : List Nat
  cells : List String

private def parse (csv : String) : Except String (List Fight) := do
  let _ :: lines := csv.trimAscii.toString.splitOn "\n" | throw "fights.csv is empty"
  lines.mapM fun line ↦ do
    let cells := line.splitOn ","
    unless cells.length == 15 do throw s!"fights.csv: expected 15 columns in {line}"
    let rates ← (cells.drop 2 |>.take 3).mapM fun s ↦
      (s.toNat?.map Except.ok).getD (throw s!"fights.csv: expected a rate, got {s}")
    return ⟨cells.getD 1 "", rates, cells⟩

private def Fight.json (f : Fight) : Json :=
  let cell := fun i ↦ f.cells.getD i ""
  let fall := fun i ↦ Json.mkObj [("rule", cell i), ("fixed", cell (i + 1)),
    ("random", toJson ((cell (i + 2)).splitOn "/"))]
  Json.mkObj [("opponent", f.name), ("rates", toJson f.rates),
    ("secondStarts", Json.mkObj (([30, 60, 90, 120].map fun s ↦
      (toString s, toJson (secondStarts (f.rates.getD 0 0) s))))),
    ("falls", toJson [fall 8, fall 11]), ("counts", toJson (((cell 14).splitOn "/").filterMap (·.toNat?)))]

private def document (csv : String) : Except String Json := do
  let fights ← parse csv
  return Json.mkObj [("version", 1),
    ("units", "Waits are pictures. Rates are 1/256 of a hundredth of a second per clock frame. Odds are fractions. Healths are points, with @count if the count is fixed and :eighths for random falls."),
    ("drawnEndings", toJson Clock.endings),
    ("tyson", Json.mkObj [("switchSecond", 90), ("switchClockFrame", toJson (secondStarts 1273 90)),
      ("early", graph early earlyEdges), ("late", graph late lateEdges),
      ("plans", toJson [plan "first knockdown" earlyEdges 10, plan "second knockdown" earlyEdges 6,
        plan "last 30 points after 1:30" lateEdges 6]),
      ("firstKnockdownWaits", Json.mkObj [("from", 80), ("step", 10),
        ("perMillion", toJson (histogram (waits earlyEdges 9 3) 80))]),
      ("consecutiveCoins", fraction bothCoins 65536)]),
    ("fights", toJson (fights.map (·.json)))]

/-- Compare the committed file with the models. -/
private def check (csv saved : String) : Except String Json := do
  let saved ← Json.parse saved
  unless saved == (← document csv) do
    throw "mechanics.json differs from the models. Write it again with the mechanics-json check"
  let plans ← (← saved.getObjVal? "tyson").getObjVal? "plans"
  return Json.mkObj [("version", 1), ("fights", toJson (← parse csv).length),
    ("choices", toJson ((replayed.map fun c ↦ c.luck.countP (c.agrees ·.byte)).sum)), ("plans", plans)]

private def small (json : Json) (key : String) : Except String Nat := do
  let n ← json.getObjValAs? Nat key
  unless n < 256 do throw s!"expected {key} from 0 through 255, got {n}"
  return n

/-- Answer one public request, or return `none` for a check that is not ours.
    Lake only tracks data files for the program's root, so `Main.lean` passes them in. -/
def answer (csv saved : String) (json : Json) (size : Nat) : Except String (Option Json) := do
  let fields := fun n ↦ unless size == n + 2 do throw s!"expected version, check and {n} more fields"
  match ← json.getObjValAs? String "check" with
  | "mechanics" => fields 0; return some (← check csv saved)
  | "mechanics-json" => fields 0; return some (← document csv)
  | "luck" =>
    fields 3
    let l := Luck.step ⟨← small json "counter", ← small json "sum"⟩ (← small json "buttons")
    return some <| Json.mkObj [("version", 1), ("byte", toJson l.byte), ("sum", toJson l.sum),
      ("coin", if coin l.byte then "first" else "second"), ("eighth", toJson (eighth l.byte))]
  | "punch" =>
    fields 5
    let p : Punch := { strength := ← small json "strength", guard := ← small json "guard"
                       followUp := ← json.getObjValAs? Bool "followUp"
                       stun := ← small json "stun", combo := ← small json "combo" }
    unless p.strength < 128 do throw "expected a strength below 128"
    return some <| Json.mkObj [("version", 1), ("damage", toJson (damage p))]
  | "rise" =>
    fields 3
    let f : Fall := { number := ← small json "fall", macHealth := ← small json "macHealth", luck := ← small json "luck" }
    unless f.number == 1 || f.number == 2 do throw "expected fall 1 or 2"
    let some r := tysonRise f | throw "no result"
    return some <| Json.mkObj [("version", 1), ("health", toJson r.health), ("count", toJson r.count)]
  | _ => return none

end Lemurs.NES.Games.PunchOut.Mechanics.Report
