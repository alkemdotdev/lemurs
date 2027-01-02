import Lemurs.NES.Games.PunchOut.Mechanics.Luck

/-! How an opponent gets up (`$B2F0`). Each fall reads one row of eight bytes.
    The first byte is a condition. The second is the fixed result when it holds.
    The other six are drawn at random. -/
namespace Lemurs.NES.Games.PunchOut.Mechanics

structure Fall where
  /-- Which fall of this round it is, from 1. -/
  number : Nat := 1
  round : Nat := 1
  minute : Nat := 0
  macHealth : Nat := 96
  /-- Mac's act at `$50`. A star punch is act 13. -/
  macAct : Nat := 0x0b
  luck : Nat := 0
  deriving Repr

structure Rise where
  health : Nat
  count : Nat
  deriving BEq, DecidableEq, Repr

def starPunch : Nat := 0x0d

/-- Does the row's condition give the fixed result? The second part is the carry
    flag that a later turn of the random byte takes in. -/
def fixed (condition : Nat) (f : Fall) : Bool × Bool :=
  if condition == 0 then (f.macAct == starPunch, f.macAct ≥ starPunch)
  else if condition < 128 then (condition ≤ f.macHealth, true)
  else if f.round == 1 && f.minute == 0 then (condition - 128 ≤ f.macHealth, true)
  else (false, false)

/-- Two of the eight values share an entry with two others, so the first two random
    entries come up twice as often. -/
def entryIndex (luck : Nat) : Nat :=
  let r := eighth luck
  2 + if r ≥ 6 then r % 2 else r

/-- `none` means that he stays down. `counts` is the table of eight at `$05E0`. -/
def rise (row counts : List Nat) (f : Fall) : Option Rise :=
  if f.number ≥ 3 then none
  else
    let (isFixed, carry) := fixed (row.getD 0 0) f
    let entry := row.getD (if isFixed then 1 else entryIndex f.luck) 0
    let luck := if isFixed then f.luck else turn carry f.luck
    if entry == 0 then none
    else some {
      health := entry % 16 * 8
      count := if entry < 16 then counts.getD (luck / 32) 0 else entry / 16 }

/-- Every result with the number of random bytes that give it. -/
def riseOdds (row counts : List Nat) (f : Fall) : List (Option Rise × Nat) :=
  (List.range 256).foldl (init := []) fun odds luck ↦
    let r := rise row counts { f with luck }
    if odds.any (·.1 == r) then odds.map fun (x, n) ↦ (x, if x == r then n + 1 else n)
    else odds ++ [(r, 1)]

/-! ## Mike Tyson in round 1 -/

/-- He rises with 56 or 40 if Mac has all 96 points, and with one of six entries
    in units of 8 points otherwise. -/
def tysonRows : List (List Nat) := [[96, 7, 11, 9, 11, 11, 10, 10], [96, 5, 10, 8, 10, 10, 9, 9]]

/-- The count on which he rises. Most opponents share this table. -/
def tysonCounts : List Nat := [2, 3, 4, 5, 6, 8, 3, 4]

def tysonRise (f : Fall) : Option Rise := rise (tysonRows.getD (f.number - 1) []) tysonCounts f

/-- With full health for Mac, no random byte changes Tyson's health. -/
theorem tyson_full : ∀ luck < 256,
    (tysonRise { number := 1, luck }).map (·.health) = some 56 ∧
    (tysonRise { number := 2, luck }).map (·.health) = some 40 := by decide +kernel

/-- One lost point changes that. He then gets 72 points or more, and 64 or more. -/
theorem tyson_hurt : ∀ luck < 256,
    (tysonRise { number := 1, macHealth := 95, luck }).any (72 ≤ ·.health) ∧
    (tysonRise { number := 2, macHealth := 95, luck }).any (64 ≤ ·.health) := by decide +kernel

/-- The count after a random health takes two bits from the same byte. The carry
    flag fills the third, so counts 2 and 6 never come up. -/
theorem tyson_hurt_count : ∀ luck < 256,
    (tysonRise { number := 1, macHealth := 95, luck }).any (·.count ∈ [3, 4, 5, 8]) := by
  decide +kernel

theorem third_fall (row counts : List Nat) (f : Fall) (h : 3 ≤ f.number) :
    rise row counts f = none := by simp [rise, h]

#guard (riseOdds (tysonRows.getD 0 []) tysonCounts {}).map (fun (r, n) ↦ (r.map (·.count), n)) ==
  [(some 2, 32), (some 3, 64), (some 4, 64), (some 5, 32), (some 6, 32), (some 8, 32)]
#guard (List.range 256).countP (fun luck ↦
  (tysonRise { macHealth := 95, luck }).any (·.health == 72)) == 64

end Lemurs.NES.Games.PunchOut.Mechanics
