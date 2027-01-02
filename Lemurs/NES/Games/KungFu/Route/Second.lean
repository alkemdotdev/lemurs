import Lemurs.NES.Games.KungFu.Route

/-! The second floor of the 3:30.287 run. READY disappears on frame 3,044.
A later floor entry or a different clock requires a different deadline. -/
namespace Lemurs.NES.Games.KungFu.Route

/-- To beat the measured floor 3 load on frame 5,898, an ordinary crossing
must end by frame 4,461. Quantify over the whole bonus, including the later
timer drop. Simply asserting that a later crossing costs more would be false. -/
theorem second_deadline (c : Leg) (faster : 3044 + loadAfter 2 c < 5898) :
    3044 + c.play ≤ 4461 := by
  rw [load_formula] at faster
  simp only [show ¬ 2 % 2 = 1 by decide, false_and, if_false] at faster
  by_cases h : 3044 + c.play ≤ 4461
  · exact h
  have grid : 1428 ≤ c.play + phase c.play := by
    unfold phase
    omega
  have align := Bonus.first_update
    (650 + 0 + 2 * max 1 c.health + (timer c.play + 8) / 8)
  by_cases dropped : c.play ≤ 1432
  · have time : 1560 ≤ timer c.play := by
      unfold timer
      omega
    omega
  · have later : 1439 ≤ c.play + phase c.play := by
      unfold phase
      omega
    unfold timer at *
    omega

/-- Check any later continuation, including stops, reversals and fights.
The position is the world coordinate before reflection. -/
theorem second_cut (c : Leg) (frame remaining : Nat) (p : Walker)
    (clock : frame + remaining = 3044 + c.play) (path : Crosses .right p remaining)
    (late : inTime .right frame 4461 p = false) :
    5898 ≤ 3044 + loadAfter 2 c := by
  have bound := admissible path
  simp only [inTime, decide_eq_false_iff_not] at late
  by_cases h : 5898 ≤ 3044 + loadAfter 2 c
  · exact h
  have early := second_deadline c (by omega)
  omega

/-- The world position and fraction are measured inputs to this theorem.
Nothing here requires a particular health, attack or boss state. -/
theorem second_prefix (c : Leg) (remaining : Nat)
    (clock : 3607 + remaining = 3044 + c.play)
    (path : Crosses .right ⟨751, 96⟩ remaining) :
    5898 ≤ 3044 + loadAfter 2 c :=
  second_cut c 3607 remaining ⟨751, 96⟩ clock path (by decide)

theorem second_examples :
    framesLeft .right ⟨751, 96⟩ = 855 ∧
    inTime .right 3606 4461 ⟨751, 96⟩ = true ∧
    3044 + loadAfter 2 ⟨1417, 0, 0⟩ = 5887 ∧
    3044 + loadAfter 2 ⟨1429, 0, 0⟩ = 5909 ∧
    3044 + loadAfter 2 ⟨1433, 0, 0⟩ = 5898 ∧
    3044 + loadAfter 2 ⟨1437, 0, 128⟩ = 5898 := by decide

end Lemurs.NES.Games.KungFu.Route
