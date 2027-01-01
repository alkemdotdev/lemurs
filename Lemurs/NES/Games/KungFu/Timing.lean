import Lean.Data.Json

/-! NTSC, 1P Game A. Row 1 is the first completed movie frame. Events
    after the last input use the same counter with both controllers released. -/
namespace Lemurs.NES.Games.KungFu.Timing

structure Sample where
  mode : Nat := 0
  floor : Nat := 0
  lives : Nat := 3
  boss : Nat := 48
  x : Nat := 0
  health : Nat := 48
  readyInk : Nat := 0
  enemyInk : Nat := 0
  deriving Inhabited

structure Progress where
  previous : Sample := {}
  ready : Array Nat := #[]
  kills : Array Nat := #[]
  stairs : Array Nat := #[]
  health : Array Nat := #[]
  loads : Array Nat := #[]
  firstBlankDue : Bool := false
  finish : Option Nat := none
  deriving Inhabited

/-- Check the ordered, deathless route. A READY edge is one picture later
    than entry into gameplay. An early gap between enemies is not a finish. -/
def step (p : Progress) (row : Nat) (s : Sample) : Except String Progress := do
  let old := p.previous
  let mut q := { p with previous := s }
  if s.lives < old.lives then throw s!"lost a life on floor {old.floor + 1}"
  if s.floor != old.floor then
    unless s.floor == old.floor + 1 && s.floor < 5 &&
        p.stairs.size == s.floor && s.mode == 1 do
      throw s!"unexpected load of floor {s.floor + 1}"
    q := {q with loads := p.loads.push row}
  if p.firstBlankDue then
    unless s.mode == 2 && s.readyInk == 0 do throw "READY did not disappear"
    q := {q with firstBlankDue := false, ready := p.ready.push row}
  if old.mode == 1 && s.mode == 2 then
    unless p.ready.size == s.floor && p.loads.size == s.floor &&
        s.readyInk == 1600 && s.boss == 48 do
      throw s!"expected READY on floor {s.floor+1}, saw {s.readyInk} foreground pixels"
    q := {q with firstBlankDue := true}
  if s.mode == 2 && old.boss ≤ 48 && s.boss ≥ 240 then
    unless p.ready.size == s.floor+1 && p.kills.size == s.floor do
      throw s!"unexpected knockout on floor {s.floor+1}"
    q := {q with kills := p.kills.push row}
  if old.mode == 2 && s.mode == 3 then
    unless p.kills.size == s.floor + 1 && p.stairs.size == s.floor && s.boss ≥ 240 do
      throw s!"stairs without a confirmed boss defeat on floor {s.floor+1}"
    -- A two-pixel update may reach 80 and attempt the next pixel in one step.
    if s.floor == 4 && (s.x != 80 || (old.x != 80 && old.x != 81)) then
      throw s!"expected far-left edge at x = 80, saw {old.x} then {s.x}"
    q := {q with stairs := p.stairs.push row, health := p.health.push s.health}
  if q.stairs.size == 5 && row ≤ q.stairs[4]! + 4 then
    unless s.mode == 3 && s.floor == 4 && s.x == 80 do throw "left final stairs"
    if p.finish.isSome then
      unless s.enemyInk == 0 do throw "temporary gap at the exit"
    else if s.enemyInk == 0 then
      unless old.enemyInk > 0 && row == q.stairs[4]! + 2 do
        throw "ambiguous enemy disappearance at the exit"
      q := {q with finish := some row}
    else if row ≥ q.stairs[4]! + 2 then
      throw s!"expected empty exit, saw {s.enemyInk} foreground pixels"
  return q

/-- Subtract the two visible edges before rounding at the recorded NTSC rate. -/
def milliseconds (frames : Nat) : Nat := (frames * 59561 * 1000 + 3579546 / 2) / 3579546

#guard milliseconds (13125 - 487) == 210287
#guard milliseconds (13147 - 487) == 210653

end Lemurs.NES.Games.KungFu.Timing
