import Lemurs.NES.Games.KungFu.Route.Loss

/-! Floor-load cutoffs with the openings of the 3:30.287 recording.
The search supplies a snapshot and its input row. The proof covers later
ordinary crossings and payouts in the model, including changes of health. -/
namespace Lemurs.NES.Games.KungFu.Route.AttackWindows

open Loss

/-- Both next-floor loads can improve only if the player reaches the stairs
within 1,472 updates. This follows from the most favorable payout across
all later timer values. A later stair entry can shorten an actual payout. -/
theorem deadline (floor : Nat) (c : Leg)
    (known : floor = 1 ∨ floor = 4)
    (gain : loadAfter floor c < (if floor = 1 then 2398 else 2898)) :
    c.play ≤ 1472 := by
  by_cases early : c.play ≤ 1472
  · exact early
  have minimum := earliest floor 1473 c (by omega)
  have bound : loadAfter floor (favorable 1473) =
      (if floor = 1 then 2398 else 2898) := by
    rcases known with h | h <;> rw [h] <;> decide
  omega

/-- The branch test at any intermediate position, in either direction. -/
theorem cut (c : Leg) (floor row left : Nat) (p : Walker)
    (known : floor = 1 ∨ floor = 4)
    (clock : row + left = (if floor = 1 then 487 else 8603) + c.play)
    (path : Crosses (if floor = 1 then .left else .right) p left)
    (late : (if floor = 1 then 1959 else 10075) <
        row + framesLeft (if floor = 1 then .left else .right) p) :
    (if floor = 1 then 2885 else 11501) ≤
        (if floor = 1 then 487 else 8603) + loadAfter floor c := by
  have bound := admissible path
  by_cases gain : loadAfter floor c < (if floor = 1 then 2398 else 2898)
  · have early := deadline floor c known gain
    by_cases h : floor = 1 <;> simp [h] at late clock bound <;> omega
  by_cases h : floor = 1 <;> simp [h] at gain ⊢ <;> omega

/-- Floor 1 needs 204 more walking updates, with only 203 available. -/
theorem staff :
    framesLeft .left ⟨309, 224⟩ = 204 ∧
    487 + loadAfter 1 ⟨1472, 1, 128⟩ = 2874 ∧
    487 + loadAfter 1 ⟨1473, 1, 128⟩ = 2885 := by decide

/-- The furthest surviving Wizard position on row 9,895 and the first
position that could still reach the preceding stair window. -/
theorem wizard :
    framesLeft .right ⟨1509, 160⟩ = 181 ∧
    framesLeft .right ⟨1510, 127⟩ = 181 ∧
    framesLeft .right ⟨1510, 128⟩ = 180 ∧
    8603 + loadAfter 4 ⟨1472, 1, 0⟩ = 11490 ∧
    8603 + loadAfter 4 ⟨1473, 1, 0⟩ = 11501 := by decide

end Lemurs.NES.Games.KungFu.Route.AttackWindows
