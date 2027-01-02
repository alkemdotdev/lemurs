import Lean.Data.Json
import Lemurs.NES.Games.KungFu.Model
import Lemurs.NES.Games.KungFu.Physics.Geometry
import Lemurs.NES.Games.KungFu.Route.Survey
import Lemurs.NES.Games.KungFu.Route.Second
import Lemurs.NES.Games.KungFu.Route.GiantGround
import Lemurs.NES.Games.KungFu.Route.Boomerang
import Lemurs.NES.Games.KungFu.Route.AttackWindows
import Lemurs.NES.Games.KungFu.Physics.Contact

open Lean Lemurs.NES.Games.KungFu.Bonus

deriving instance FromJson for Entry
deriving instance ToJson for Events

-- Each row combines identical entries. Compare all eight observed events
-- and run the old shortcut as a negative control on the very same states.
private def audit (csv : String) : Except String Json := do
  let header :: rows := csv.trimAscii.toString.splitOn "\n" | throw "empty bonus.csv"
  let names := header.splitOn ","
  unless names == ["floor","trigger","phase","health","timer","fraction","walk_start",
    "walk_fraction","edge","flag","bonus","first_health","timer_end","next_floor","count"] do
    throw "unexpected columns in bonus.csv"
  let mut total := 0
  let mut missed := 0
  for line in rows, i in [2:rows.length + 2] do
    let label := s!"bonus.csv row {i}"
    let some cells := (line.splitOn ",").mapM String.toNat?
      | throw s!"{label}: expected natural numbers"
    let [floor,frame,phase,health,timer,fraction,w,m,x,f,b,h,t,n,count] := cells
      | throw s!"{label}: expected 15 fields"
    let entry : Entry := ⟨floor,frame,phase,health,timer,fraction⟩
    let r ← (predict entry).mapError fun e => s!"{label}: {e}"
    let actual := [r.walkStart,r.walkFraction,r.edge,r.flag,r.bonus,r.firstHealth,r.timerEnd,r.nextFloor]
    for key in names.drop 6, want in [w,m,x,f,b,h,t,n], got in actual do
      unless want == got do throw s!"{label}, {key}: expected {want}, saw {got}"
    unless count > 0 do throw s!"{label}: zero observations"
    total := total + count
    if (events {entry with fraction := 128}).nextFloor != n then missed := missed + count
  return Json.mkObj [("version", toJson 1), ("entries", toJson rows.length),
    ("observations", toJson total), ("wrongLoadsWithoutFraction", toJson missed)]

open Lemurs.NES.Games.KungFu.Physics

/-- Predict the request before the game tries each pixel against the floor edge.
The direction is the one saved by the previous update. Empty slots have kind 0. -/
private def walkingStep (json : Json) : Except String Json := do
  let player ← json.getObjValAs? Nat "playerX"
  let fraction ← json.getObjValAs? Nat "fraction"
  let prior : Option Walk.Direction ← match ← json.getObjValAs? String "prior" with
    | "left" => pure (some .left)
    | "right" => pure (some .right)
    | "idle" => pure none
    | _ => throw "expected prior to be left, right or idle"
  unless player < 32768 do throw s!"playerX {player} outside 0..32767"
  unless fraction < 256 do throw s!"fraction {fraction} outside 0..255"
  let actors ← json.getObjValAs? (Array Json) "actors"
  unless actors.size ≤ 6 do throw s!"expected up to 6 actors, got {actors.size}"
  let mut slots : Array (UInt16 × UInt8) := #[]
  for a in actors, i in [:actors.size] do
    let x ← a.getObjValAs? Nat "x"
    let kind ← a.getObjValAs? Nat "kind"
    unless (← a.getObj?).size == 2 && x < 32768 && kind < 256 do
      throw s!"actor {i}: expected only x in 0..32767 and kind in 0..255"
    slots := slots.push (x.toUInt16, kind.toUInt8)
  let slot := fun i : Fin 6 ↦ slots[i.val]?.getD (0, 0)
  let motion := Geometry.permitted prior player.toUInt16 (fun i ↦ (slot i).1) (fun i ↦ (slot i).2)
  let (next, pixels) := Walk.step motion fraction.toUInt8
  return Json.mkObj [("version", toJson 1), ("requestedPixels", toJson pixels),
    ("fraction", toJson next.toNat)]

private def check (line : String) : Except String Json := do
  let json ← Json.parse line
  let fields ← json.getObj?
  let version : Nat ← json.getObjValAs? Nat "version"
  unless version == 1 do throw "unsupported request version"
  if fields.get? "check" == some (.str "walk") then
    unless fields.size == 6 do throw "expected version, check, prior, playerX, fraction and actors"
    return ← walkingStep json
  if fields.size == 2 && fields.get? "check" == some (.str "bonus") then
    return ← audit (include_str "bonus.csv")
  if fields.size == 2 && fields.get? "check" == some (.str "route") then
    return ← Lemurs.NES.Games.KungFu.Route.survey (include_str "runs.json")
      (include_str "splits.json")
  let deadline := fields.get? "deadline"
  unless fields.size == 7 + (if deadline.isSome then 1 else 0) do
    throw "expected version, floor, frame, phase, health, timer and fraction"
  let entry : Entry ← fromJson? json
  let result ← predict entry
  if let some target := deadline then
    let last := latestStairs entry (← target.getNat?)
    return Json.mkObj [("version", toJson version), ("latestStairs", toJson last)]
  return (toJson result).setObjVal! "version" (toJson version)

def main : IO Unit := do
  let line ← (← IO.getStdin).getLine
  let reply ← IO.ofExcept (check line)
  IO.println reply.compress
