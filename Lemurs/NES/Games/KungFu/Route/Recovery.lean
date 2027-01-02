import Lemurs.NES.Games.KungFu.Route.Loss

/-! How much movement a faster route must recover from the 3:30.287 run.
Each floor has its own rounding, so a late floor cannot borrow an unused
fraction from a fast one. -/
namespace Lemurs.NES.Games.KungFu.Route.Loss

/-- Count stationary updates and pixels traveled away from the exit.
Apply this shorthand only after checking every other step advances at full speed. -/
def charge (stops awayPixels : Nat) : Nat := 288 * stops + 512 * awayPixels

def reference : Costs :=
  ⟨charge 60 8, charge 29 0, charge 50 8, charge 74 0, charge 55 0⟩

/-- Measure only reductions. A new delay on a different floor may be
absorbed by the bonus clock, so it may not cancel a real saving. -/
def recovered (k : Costs) : Nat :=
  (reference.staff - k.staff) + (reference.boomerang - k.boomerang) +
  (reference.giant - k.giant) + (reference.wizard - k.wizard) + (reference.mrX - k.mrX)

theorem reference_bound :
    split 1 reference.staff = 2557 ∧ split 2 reference.boomerang = 3013 ∧
    split 3 reference.giant = 2546 ∧ split 4 reference.wizard = 3057 ∧
    split 5 reference.mrX = 1465 ∧ bound reference = 12638 := by decide

/-- Test one side of a movement threshold using monotonicity of the best split. -/
private theorem cutoff (floor x start output : Nat) (test : split floor start = output) :
    x < start ∨ output ≤ split floor x := by
  by_cases h : start ≤ x
  · exact .inr (test ▸ split_mono floor start x h)
  · exact .inl (by omega)

/-- To gain 18 frames, recovering 4,767 units or less cannot move two
of the first four splits. Moving even one costs at least 2,816 units.
The remaining seven frames on floor 5 need another 1,952 units. -/
theorem required (k : Costs) (fast : under330 (bound k)) : 4768 ≤ recovered k := by
  have a₁ := cutoff 1 k.staff 18497 2557 (by decide)
  have a₂ := cutoff 1 k.staff 15329 2546 (by decide)
  have b₁ := cutoff 2 k.boomerang 2657 3013 (by decide)
  have c₁ := cutoff 3 k.giant 15329 2546 (by decide)
  have c₂ := cutoff 3 k.giant 12161 2535 (by decide)
  have d₁ := cutoff 4 k.wizard 18497 3057 (by decide)
  have d₂ := cutoff 4 k.wizard 15329 3046 (by decide)
  have e : 405440 + k.mrX ≤ 288 * (split 5 k.mrX - 2) := by
    simp [split, travel]
    omega
  rw [target] at fast
  unfold bound at fast
  change 4768 ≤ (21376 - k.staff) + (8352 - k.boomerang) +
    (18496 - k.giant) + (21312 - k.wizard) + (15840 - k.mrX)
  omega

theorem must_recover {a b c d : Leg} {last : Nat} {k : Costs}
    (route : Ordinary a b c d last k)
    (fast : under330 (elapsed a b c d last)) : 4768 ≤ recovered k := by
  apply required
  rw [target] at fast ⊢
  exact Nat.le_trans (combined route) fast

/-- The relaxed arithmetic accepts this allocation. No reachability claim
is made for its attacks, health or inputs. -/
def threshold : Costs := { reference with wizard := 18496, mrX := 13888 }

theorem boundary :
    recovered threshold = 4768 ∧ bound threshold = 12620 ∧
    bound { threshold with wizard := 18497 } = 12631 ∧
    bound { threshold with mrX := 13889 } = 12621 ∧
    bound { reference with mrX := charge 37 0 } = 12620 := by decide

end Lemurs.NES.Games.KungFu.Route.Loss
