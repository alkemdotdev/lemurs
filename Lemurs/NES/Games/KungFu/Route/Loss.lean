import Lemurs.NES.Games.KungFu.Route

/-! Measure progress once per interval, in 256ths of a pixel. The relaxed
crossing can spend less than its real loss. A useful lower bound thus needs
only a few disjoint intervals with known effects. We never charge an attack,
a pause or a collision a second time on the same step. -/
namespace Lemurs.NES.Games.KungFu.Route.Loss
open Physics.Walk

/-- One stopped frame costs 288 units. Reversing by one or two pixels
costs twice that pixel distance because the fraction still advances. -/
def lost (goal : Direction) (p q : Walker) : Nat :=
  (288 - (distance goal p - distance goal q)).toNat

theorem walking (goal : Direction) (p : Walker) (d : Direction) :
    lost goal p (move p (some d)) =
      if d = goal then 0 else 512 * (advance p.fraction).2 := by
  have h := advance_eq p.fraction
  simp only [Prod.mk.injEq] at h
  have hf := p.fraction.toNat_lt
  cases goal <;> cases d <;> simp [lost, move, step, distance, toward] <;> omega

theorem stopped (goal : Direction) (p : Walker) : lost goal p p = 288 := by
  simp [lost]

/-- Each constructor consumes its interval before the next one starts. The
last update uses only the pre-clamp position, as in Crosses.exit. -/
inductive Crossing (goal : Direction) : Walker → Nat → Nat → Prop where
  | exit {p} (near : distance goal p ≤ 288) : Crossing goal p 1 0
  | segment {p q} {ticks cost n rest : Nat}
      (spent : distance goal p - distance goal q + cost ≤ 288 * (ticks : Int))
      (later : Crossing goal q n rest) : Crossing goal p (ticks + n) (cost + rest)

theorem single {goal : Direction} {p q : Walker} {n rest : Nat}
    (legal : distance goal p - distance goal q ≤ 288)
    (later : Crossing goal q n rest) : Crossing goal p (1 + n) (lost goal p q + rest) := by
  apply Crossing.segment _ later
  unfold lost
  omega

/-- An unexamined suffix can use all 288 units on every frame. -/
theorem free {goal : Direction} {p : Walker} {n : Nat}
    (h : Crosses goal p n) : Crossing goal p n 0 := by
  induction h with
  | exit near => exact .exit near
  | step limit _ ih =>
    rw [Nat.add_comm _ 1]
    exact Crossing.segment (ticks := 1) (cost := 0) (by simpa using limit) ih

theorem capacity {goal : Direction} {p : Walker} {n cost : Nat}
    (run : Crossing goal p n cost) : distance goal p + cost ≤ 288 * (n : Int) := by
  induction run <;> omega

/-- First possible crossing time under this much lost progress. -/
def travel (cost : Nat) : Nat := (405440 + cost + 287) / 288

theorem minimum {goal : Direction} {n cost : Nat}
    (run : Crossing goal (entrance goal) n cost) : travel cost ≤ n := by
  have begin : distance goal (entrance goal) = 405440 := by cases goal <;> decide
  have h := capacity run
  rw [begin] at h
  unfold travel
  omega

/-- A later arrival can shorten a bonus. Wait until the last possible
frame in the earliest update group, and grant the lowest health cost
and a favorable stair fraction. -/
def favorable (t : Nat) : Leg := ⟨t + phase t, 1, 128⟩

private theorem aligned (x v y w : Nat) (hx : x % 11 = 9) (hy : y % 11 = 9)
    (hsum : x + v ≤ y + w) :
    x + Bonus.align v ≤ y + Bonus.align w := by
  have hw := Bonus.first_update w
  have hv := (Bonus.first_update v).2.2 (y + Bonus.align w - x) (by omega) (by omega)
  omega

theorem earliest (floor t : Nat) (c : Leg) (h : t ≤ c.play) :
    loadAfter floor (favorable t) ≤ loadAfter floor c := by
  have hx := (clocks t).2.2.2
  have hy := (clocks c.play).2.2.2
  have grid : t + phase t ≤ c.play + phase c.play := by unfold phase; omega
  have update : phase (t + phase t) = 0 := by
    unfold phase at *
    omega
  rw [load_formula, load_formula]
  simp only [favorable, update, Nat.add_zero, show ¬ (128 : Nat) < 128 by decide,
    and_false, if_false, show max 1 1 = (1 : Nat) by decide]
  simp only [← Nat.add_assoc]
  apply Nat.add_le_add_right
  apply Nat.add_le_add_right
  apply aligned _ _ _ _ hx hy
  unfold timer
  omega

/-- Floor durations include READY on the next floor, or the two pictures
between stair entry on floor five and the visible exit. -/
structure Costs where
  staff : Nat
  boomerang : Nat
  giant : Nat
  wizard : Nat
  mrX : Nat

def split (floor cost : Nat) : Nat :=
  if floor = 5 then travel cost + 2
  else loadAfter floor (favorable (travel cost)) + 159

def bound (k : Costs) : Nat :=
  split 1 k.staff + split 2 k.boomerang + split 3 k.giant + split 4 k.wizard + split 5 k.mrX

/-- Ordinary bonuses and all five crossings are hypotheses. A fight with an
unusual exit may lie outside this relation. -/
structure Ordinary (a b c d : Leg) (last : Nat) (k : Costs) : Prop where
  first : Crossing .left (entrance .left) a.play k.staff
  second : Crossing .right (entrance .right) b.play k.boomerang
  third : Crossing .left (entrance .left) c.play k.giant
  fourth : Crossing .right (entrance .right) d.play k.wizard
  fifth : Crossing .left (entrance .left) last k.mrX

theorem combined {a b c d : Leg} {last : Nat} {k : Costs}
    (route : Ordinary a b c d last k) : bound k ≤ elapsed a b c d last := by
  have ha := earliest 1 _ _ (minimum route.first)
  have hb := earliest 2 _ _ (minimum route.second)
  have hc := earliest 3 _ _ (minimum route.third)
  have hd := earliest 4 _ _ (minimum route.fourth)
  have he := minimum route.fifth
  simp [bound, split, elapsed, afterFourthLoad]
  omega

theorem split_mono (floor i j : Nat) (h : i ≤ j) : split floor i ≤ split floor j := by
  have hi : travel i ≤ travel j := by unfold travel; omega
  have best := earliest floor (travel i) (favorable (travel j)) (by simp [favorable]; omega)
  unfold split
  split <;> omega

theorem monotone {k l : Costs} (a : k.staff ≤ l.staff) (b : k.boomerang ≤ l.boomerang)
    (c : k.giant ≤ l.giant) (d : k.wizard ≤ l.wizard) (e : k.mrX ≤ l.mrX) :
    bound k ≤ bound l := by
  unfold bound
  exact Nat.add_le_add (Nat.add_le_add (Nat.add_le_add (Nat.add_le_add
    (split_mono 1 _ _ a) (split_mono 2 _ _ b)) (split_mono 3 _ _ c)) (split_mono 4 _ _ d)) (split_mono 5 _ _ e)

end Lemurs.NES.Games.KungFu.Route.Loss
