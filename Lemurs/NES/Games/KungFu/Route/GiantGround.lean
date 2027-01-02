import Lemurs.NES.Games.KungFu.Route.Giant

/-! Grounded attacks from the same floor 3 checkpoint. Model uninterrupted
attacks that can charge the Giant once per active window. Earlier cancellation
or damage outside those windows requires a different argument. -/
namespace Lemurs.NES.Games.KungFu.Route.Giant.Ground

open Physics.Boss

/-- Keep only the four ground attacks from the hit model. -/
def grounded : Move → Prop
  | .jumpKick | .jumpPunch => False
  | _ => True

theorem damage_cap {m : Move} (allowed : grounded m) : damage .giant m ≤ 9 := by
  cases m <;> simp_all [grounded, damage]

theorem gap {m : Move} {x p : Int} {action : Nat} (allowed : grounded m)
    (overlap : connects .giant x 135 action p false m = true) : 10 ≤ p - x := by
  cases m <;> simp [grounded] at allowed <;>
    simp [connects, strikeBox, reach, Physics.Boss.target, touches] at overlap <;>
    split at overlap <;> omega

/-- Successful ground attacks. Each step-1 window lasts seven checks, then
at least one check has to leave step 1 to clear the spent attack latch.
Allow the first charge anywhere in the window, even on the Giant's turn.
Delay between swings and healing can only help the Giant. -/
inductive Combo : Nat → Nat → Nat → Prop where
  | finish {start hp : Nat} (m : Move) (allowed : grounded m) (offset : Fin 7)
      (lethal : hp < damage .giant m) : Combo start hp (start + offset.val)
  | again {start hp nextHP nextStart hit : Nat} (m : Move) (allowed : grounded m)
      (alive : damage .giant m ≤ hp)
      (health : hp - damage .giant m ≤ nextHP)
      (reset : start + 7 + 1 ≤ nextStart)
      (later : Combo nextStart nextHP hit) : Combo start hp hit

/-- Exactly zero health survives. Every complete group of nine points
therefore forces another active window before the killing blow. -/
theorem clock {start hp hit : Nat} (h : Combo start hp hit) :
    start + 8 * (hp / 9) ≤ hit := by
  induction h with
  | finish m allowed offset lethal =>
    have cap := damage_cap allowed
    omega
  | again m allowed alive health reset later ih =>
    have cap := damage_cap allowed
    omega

/-- Give Thomas an attack on the first frame after the hit. It spends
two updates in step 2. Collision runs before the animation decreases the
step to 1, so the first active check is one update later. -/
theorem knockout {start hit : Nat} (setup : 7316 + 2 + 1 ≤ start)
    (chain : Combo start 24 hit) : 7335 ≤ hit := by
  have bound := clock chain
  omega

/-- Same retreat cap as the airborne calculation. Two stationary updates
after the last blow are an explicit assumption in the clock equation. -/
theorem no_earlier_load {start hit remaining : Nat} {opponent scroll : Int}
    {m : Move} {action : Nat} (player : Walker) (leg : Leg)
    (setup : 7316 + 2 + 1 ≤ start) (chain : Combo start 24 hit)
    (allowed : grounded m)
    (box : connects .giant (opponent - scroll) 135 action (player.x - scroll) false m = true)
    (retreat : 281 - opponent ≤ ((255 + 192 * (hit - 7326 : Nat)) / 256 : Nat))
    (path : Crosses .left player remaining)
    (timing : hit + remaining + 2 = 6057 + leg.play) :
    8444 ≤ 6057 + loadAfter 3 leg := by
  have contact := knockout setup chain
  have reach := gap allowed box
  have walk := admissible path
  have frac := player.fraction.toNat_lt
  simp only [framesLeft, distance, toward] at walk
  -- At most seven pixels of retreat by 7,335 and one per frame thereafter.
  have earliest : 284 - ((hit : Int) - 7335) ≤ player.x := by omega
  apply Giant.load_floor
  omega

/-- Three punches meet the window bound in the relaxed attack model.
This schedule grants every overlap and ignores alternating attack turns. -/
theorem earliest_example : Combo 7319 24 7335 := by
  apply Combo.again (nextHP := 15) (nextStart := 7327) .punch trivial
    (by decide) (by decide) (by decide)
  apply Combo.again (nextHP := 6) (nextStart := 7335) .punch trivial
    (by decide) (by decide) (by decide)
  exact Combo.finish (start := 7335) .punch trivial 0 (by decide)

end Lemurs.NES.Games.KungFu.Route.Giant.Ground
