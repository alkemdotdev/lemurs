import Lemurs.NES.Games.PunchOut.Mechanics.Report
import Lemurs.NES.Games.PunchOut.Timing

/-! Public checks that need no cartridge. Run the clock for a number of frames,
    predict every clock reading in `splits.csv`, or ask the fight models. -/
open Lean Lemurs.NES.Games.PunchOut Clock Timing

/-- Run the clock from the bell. `finishSeconds` lists the clock frames that end
    with a jump to the next second. -/
private def predict (rate frames : Nat) (jumps : List Nat) : Reading := Id.run do
  let mut r : Reading := {}
  for n in [1:frames + 1] do
    r := tick rate r
    if jumps.contains n then r := finishSecond r
  return r

private structure SplitRow where
  run : String
  fight : Nat
  event : String
  clockFrame : Nat
  memory : Nat
  parts : Nat
  drawn : Nat
  rate : Nat

private def parse (line : String) : Except String SplitRow := do
  let [run, fight, opponent, event, _, frame, memory, parts, drawn, rate, _, _, _] := line.splitOn ","
    | throw "expected 13 columns"
  let num := fun (s : String) ↦ (s.toNat?.map Except.ok).getD (throw s!"expected a number, got {s}")
  let row : SplitRow := {
    run, event, fight := ← num fight, clockFrame := ← num frame, memory := ← num memory
    parts := ← num parts, drawn := ← num drawn, rate := ← num rate }
  unless opponent == opponentName row.fight do throw s!"fight {row.fight} is not {opponent}"
  return row

/-- Predict every reading from the rate and the clock frame alone. Count how many
    knockdowns the same model misses if every fight ran at Glass Joe's rate. -/
private def audit (csv : String) : Except String Json := do
  let header :: lines := csv.trimAscii.toString.splitOn "\n" | throw "empty splits.csv"
  unless header == csvHeader do throw "unexpected columns in splits.csv"
  let mut runs : Array (String × Nat) := #[]
  let mut jumps : List Nat := []
  let mut downs := 0
  let mut missed := 0
  for line in lines, i in [2:lines.length + 2] do
    let label := s!"splits.csv row {i}"
    let r ← (parse line).mapError fun e ↦ s!"{label}: {e}"
    if r.event == "bell" then jumps := []
    if r.event == "next-second" then jumps := r.clockFrame :: jumps
    let want := predict r.rate r.clockFrame jumps
    unless want.memory == r.memory && want.parts == r.parts && want.drawn == r.drawn do
      throw s!"{label}: predicted {want.memory} hundredths and {want.parts} parts, saw {r.memory} and {r.parts}"
    if r.event == "down" then
      downs := downs + 1
      if (predict 1273 r.clockFrame jumps).memory != r.memory then missed := missed + 1
    if r.event == "win" then
      runs := match runs.back? with
        | some (name, total) =>
          if name == r.run then runs.pop.push (name, total + r.drawn) else runs.push (r.run, r.drawn)
        | none => #[(r.run, r.drawn)]
  return Json.mkObj [("version", 1), ("readings", toJson lines.length), ("knockdowns", toJson downs),
    ("missedAtOneRate", toJson missed),
    ("drawn", Json.mkObj (runs.toList.map fun (name, total) ↦ (name, toJson (Clock.format total))))]

private def check (line : String) : Except String Json := do
  let json ← Json.parse line
  let size := (← json.getObj?).size
  unless (← json.getObjValAs? Nat "version") == 1 do throw "unsupported request version"
  match ← json.getObjValAs? String "check" with
  | "splits" =>
    unless size == 2 do throw "expected version and check"
    audit (include_str "splits.csv")
  | "clock" =>
    unless size == 5 do throw "expected version, check, rate, frames and finishSeconds"
    let rate ← json.getObjValAs? Nat "rate"
    let frames ← json.getObjValAs? Nat "frames"
    unless 0 < rate && rate < 25600 && frames ≤ 100000 do
      throw "expected a rate in 1..25599 and at most 100,000 clock frames"
    let r := predict rate frames (← json.getObjValAs? (List Nat) "finishSeconds")
    return Json.mkObj [("version", 1), ("memory", toJson (Clock.format r.memory)),
      ("drawn", toJson (Clock.format r.drawn))]
  | other =>
    let data := Mechanics.Report.answer (include_str "Mechanics/fights.csv") (include_str "Mechanics/mechanics.json")
    let some reply ← data json size | throw s!"unknown check {other}"
    return reply

def main : IO Unit := do
  let line ← (← IO.getStdin).getLine
  IO.println (← IO.ofExcept (check line)).compress
