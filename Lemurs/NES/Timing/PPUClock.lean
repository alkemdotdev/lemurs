import Std
/-! NTSC positions are represented before the next tick. Vblank events label arrival
at scanline 241/261 dot 1. Rendering is supplied at the transition. -/
namespace Lemurs.NES.Timing.PPUClock
structure Clock where
  scanline : Nat
  dot : Nat
  odd : Bool
  deriving Repr, BEq, DecidableEq
def Valid (c : Clock) : Prop := c.scanline < 262 ∧ c.dot < 341
def next (rendering : Bool) (c : Clock) : Clock :=
  if c.scanline = 261 ∧ (c.dot = 340 ∨ (c.dot = 339 ∧ c.odd = true ∧ rendering = true)) then
    ⟨0, 0, !c.odd⟩
  else if c.dot = 340 then ⟨c.scanline + 1, 0, c.odd⟩
  else ⟨c.scanline, c.dot + 1, c.odd⟩
def vblankSet (c : Clock) : Bool := c.scanline == 241 && c.dot == 1
def vblankClear (c : Clock) : Bool := c.scanline == 261 && c.dot == 1
theorem next_valid (rendering : Bool) (c : Clock) (h : Valid c) : Valid (next rendering c) := by
  rcases c with ⟨line, dot, odd⟩
  change line < 262 ∧ dot < 341 at h
  unfold next
  split
  · exact ⟨(by decide : 0 < 262), (by decide : 0 < 341)⟩
  · rename_i notWrap
    split
    · rename_i lastDot
      have lineNe : line ≠ 261 := fun same ↦ notWrap ⟨same, Or.inl lastDot⟩
      have lineLt : line < 261 := Nat.lt_of_le_of_ne (Nat.le_of_lt_succ h.1) lineNe
      exact ⟨Nat.succ_lt_succ lineLt, (by decide : 0 < 341)⟩
    · rename_i notLast
      have dotLt : dot < 340 := Nat.lt_of_le_of_ne (Nat.le_of_lt_succ h.2) notLast
      exact ⟨h.1, Nat.succ_lt_succ dotLt⟩
theorem odd_render_skip : next true ⟨261, 339, true⟩ = ⟨0, 0, false⟩ := by decide
theorem odd_no_render_no_skip : next false ⟨261, 339, true⟩ = ⟨261, 340, true⟩ := by decide
theorem even_no_skip : next true ⟨261, 339, false⟩ = ⟨261, 340, false⟩ := by decide
theorem frame_wrap_flips (rendering odd : Bool) : next rendering ⟨261, 340, odd⟩ = ⟨0, 0, !odd⟩ := by
  cases rendering <;> cases odd <;> rfl
theorem vblank_set_arrival (r odd : Bool) : vblankSet (next r ⟨241, 0, odd⟩) = true := by
  cases r <;> cases odd <;> rfl
theorem vblank_clear_arrival (r odd : Bool) : vblankClear (next r ⟨261, 0, odd⟩) = true := by
  cases r <;> cases odd <;> rfl

def rank (c : Clock) : Nat := 341 * c.scanline + c.dot
def period (rendering odd : Bool) : Nat := if rendering && odd then 89341 else 89342

def run (rendering : Bool) : Nat → Clock → Clock
  | 0, c => c
  | n + 1, c => next rendering (run rendering n c)

theorem next_before_wrap (r : Bool) (c : Clock) (h : Valid c)
    (before : rank c + 1 < period r c.odd) :
    rank (next r c) = rank c + 1 ∧ (next r c).odd = c.odd := by
  rcases c with ⟨line, dot, odd⟩
  cases r <;> cases odd <;>
    simp_all [Valid, rank, period, next] <;> (try split) <;> (try simp_all) <;> (try split) <;> (try simp_all) <;> omega

theorem next_at_wrap (r : Bool) (c : Clock) (h : Valid c)
    (atEnd : rank c + 1 = period r c.odd) : next r c = ⟨0, 0, !c.odd⟩ := by
  rcases c with ⟨line, dot, odd⟩
  cases r <;> cases odd <;>
    simp_all [Valid, rank, period, next] <;> (try split) <;> (try simp_all) <;> (try split) <;> (try simp_all) <;> omega


theorem run_before_wrap (r odd : Bool) (k : Nat) (hk : k < period r odd) :
    Valid (run r k ⟨0, 0, odd⟩) ∧ rank (run r k ⟨0, 0, odd⟩) = k ∧
      (run r k ⟨0, 0, odd⟩).odd = odd := by
  induction k with
  | zero => exact ⟨⟨(by decide : 0 < 262), (by decide : 0 < 341)⟩, rfl, rfl⟩
  | succ k ih =>
    have prior : k < period r odd := by omega
    obtain ⟨valid, ranked, parity⟩ := ih prior
    have before : rank (run r k ⟨0, 0, odd⟩) + 1 <
        period r (run r k ⟨0, 0, odd⟩).odd := by rw [ranked, parity]; omega
    obtain ⟨rankedNext, parityNext⟩ := next_before_wrap r _ valid before
    change Valid (next r (run r k ⟨0, 0, odd⟩)) ∧
      rank (next r (run r k ⟨0, 0, odd⟩)) = k + 1 ∧
      (next r (run r k ⟨0, 0, odd⟩)).odd = odd
    exact ⟨next_valid r _ valid, by simpa [ranked] using rankedNext, parityNext.trans parity⟩

theorem first_wrap (r odd : Bool) : run r (period r odd) ⟨0, 0, odd⟩ = ⟨0, 0, !odd⟩ := by
  have positive : 0 < period r odd := by cases r <;> cases odd <;> decide
  let k := period r odd - 1
  have prior : k < period r odd := by dsimp [k]; omega
  have last : k + 1 = period r odd := by dsimp [k]; omega
  obtain ⟨valid, ranked, parity⟩ := run_before_wrap r odd k prior
  have atEnd : rank (run r k ⟨0, 0, odd⟩) + 1 =
      period r (run r k ⟨0, 0, odd⟩).odd := by rw [ranked, parity]; exact last
  have finish := next_at_wrap r _ valid atEnd
  calc
    run r (period r odd) ⟨0, 0, odd⟩ = run r (k + 1) ⟨0, 0, odd⟩ := by rw [last]
    _ = next r (run r k ⟨0, 0, odd⟩) := rfl
    _ = ⟨0, 0, !odd⟩ := by simpa [parity] using finish

theorem no_earlier_wrap (r odd : Bool) (k : Nat) (positive : 0 < k)
    (before : k < period r odd) :
    (run r k ⟨0, 0, odd⟩).scanline ≠ 0 ∨ (run r k ⟨0, 0, odd⟩).dot ≠ 0 := by
  have ranked := (run_before_wrap r odd k before).2.1
  by_cases hs : (run r k ⟨0, 0, odd⟩).scanline = 0
  · right
    intro hd
    have zero : rank (run r k ⟨0, 0, odd⟩) = 0 := by simp [rank, hs, hd]
    omega
  · exact Or.inl hs

theorem odd_render_frame_length : run true 89341 ⟨0, 0, true⟩ = ⟨0, 0, false⟩ :=
  first_wrap true true

theorem other_frame_length (r odd : Bool) (notShort : (r && odd) = false) :
    run r 89342 ⟨0, 0, odd⟩ = ⟨0, 0, !odd⟩ := by
  have hp : period r odd = 89342 := by unfold period; rw [notShort]; rfl
  have h := first_wrap r odd
  rw [hp] at h
  exact h

end Lemurs.NES.Timing.PPUClock
