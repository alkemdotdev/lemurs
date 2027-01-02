import Lemurs.NES.Games.PunchOut.Clock

/-! When each second of a fight starts. One clock frame adds the fight's rate,
    in 1/256 of a hundredth of a second, so a second holds 25,600 parts. -/
namespace Lemurs.NES.Games.PunchOut.Mechanics
open Clock

/-- The clock frame on which second `s` appears. This is ⌈25600 s / rate⌉. -/
def secondStarts (rate s : Nat) : Nat := (25600 * s + rate - 1) / rate

private theorem tick_bound (rate : Nat) (r : Reading) (h : r.hundredths < 100) (p : r.parts < 256)
    (slow : rate ≤ 25600) : (tick rate r).hundredths < 100 ∧ (tick rate r).parts < 256 := by
  simp only [tick]
  split <;> simp only [] <;> omega

private theorem run_bound (rate n : Nat) (r : Reading) (h : r.hundredths < 100) (p : r.parts < 256)
    (slow : rate ≤ 25600) : (run rate n r).hundredths < 100 ∧ (run rate n r).parts < 256 := by
  induction n generalizing r with
  | zero => exact ⟨h, p⟩
  | succ n ih =>
    obtain ⟨h', p'⟩ := tick_bound rate r h p slow
    exact ih _ h' p'

/-- From the bell the clock shows `⌊n · rate / 25600⌋` seconds after `n` clock frames. -/
theorem seconds_eq (rate n : Nat) (slow : rate ≤ 25600) :
    (run rate n {}).seconds = n * rate / 25600 := by
  obtain ⟨h, p⟩ := run_bound rate n {} (by decide) (by decide) slow
  have total := run_total rate n {}
  simp only [Reading.total] at total
  omega

/-- The clock shows second `s` from clock frame `secondStarts rate s` on, and not before. -/
theorem second_iff (rate n s : Nat) (slow : rate ≤ 25600) (runs : 0 < rate) :
    s ≤ (run rate n {}).seconds ↔ secondStarts rate s ≤ n := by
  rw [seconds_eq rate n slow, Nat.le_div_iff_mul_le (by decide), secondStarts,
    Nat.div_le_iff_le_mul_add_pred runs, Nat.mul_comm n rate]
  omega

/-- The time drawn after a win can end in only seven ways. -/
theorem drawn_endings (r : Reading) (h : r.hundredths < 112) :
    r.drawn % 100 ∈ [0, 25, 48, 61, 82, 97, 99] := by
  have : ∀ g < 7, (r.seconds * 100 + endings.getD g 99) % 100 = endings.getD g 99 := by
    intro g hg
    have : endings.getD g 99 < 100 := by
      revert g; decide
    omega
  rw [Reading.drawn, this _ (by omega)]
  have : ∀ g < 7, endings.getD g 99 ∈ [0, 25, 48, 61, 82, 97, 99] := by decide
  exact this _ (by omega)

-- Mike Tyson changes at 1:30. His clock reaches it on clock frame 1,810.
#guard secondStarts 1273 90 == 1810 && secondStarts 1273 1 == 21
-- Mr. Sandman's clock is the slowest of round 1. Soda Popinski's is the fastest.
#guard secondStarts 954 90 == 2416 && secondStarts 1528 90 == 1508

end Lemurs.NES.Games.PunchOut.Mechanics
