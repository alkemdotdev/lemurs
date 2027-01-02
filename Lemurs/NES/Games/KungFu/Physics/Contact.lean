import Lemurs.NES.Games.KungFu.Physics.Walk

/-! Conditions for keeping the boss ahead, ordinary hit recovery and the Wizard counter. -/
namespace Lemurs.NES.Games.KungFu.Physics.Separation

/-- Only if the stored measure is gap minus one does the strict test give this bound. -/
theorem gate_iff (gap limit : Nat) (hg : 0 < gap) (hl : limit ≤ 256) :
    ((gap - 1) / 256 = 0 ∧ (gap - 1) % 256 < limit) ↔ gap ≤ limit := by omega

/-- Integers avoid coordinate wrap. Positive motion closes the directed gap. -/
def PlayerStep (limit gap motion : Int) : Prop :=
  0 < gap ∧ 2 ≤ limit ∧ motion ≤ 2 ∧ (gap ≤ limit → motion ≤ 0)

theorem player_bound (t d p : Int) (h : PlayerStep t d p) :
    min d (t - 1) ≤ d - p := by
  unfold PlayerStep at h
  omega

/-- Sufficient hypothesis on boss motion, measured from the pre-player gap.
At a gap below t−1 the boss must stay or retreat. Otherwise it can close by at most t−2. -/
def BossBound (t d b : Int) : Prop :=
  (d < t - 1 → 0 ≤ b) ∧ (t - 1 ≤ d → 2 - t ≤ b)

inductive Reach (t : Int) : Int → Int → Prop where
  | zero (d) : Reach t d d
  | next {start d p b} : Reach t start d → PlayerStep t d p →
      BossBound t d b → Reach t start (d - p + b)

theorem no_pass (t start d : Int) (hstart : 0 < start) (h : Reach t start d) : 0 < d := by
  induction h with
  | zero => exact hstart
  | @next d p b _ player boss _ =>
    have hp := player_bound t d p player
    unfold BossBound at boss
    unfold PlayerStep at player
    omega

theorem controls :
    (PlayerStep 8 9 2 ∧ BossBound 8 9 (-6) ∧ 9 - (2 : Int) - 6 = 1) ∧
    (¬ PlayerStep 8 1 2 ∧ BossBound 8 1 0 ∧ 1 - (2 : Int) + 0 ≤ 0) ∧
    (PlayerStep 8 1 0 ∧ ¬ BossBound 8 1 (-1) ∧ 1 - (0 : Int) - 1 ≤ 0) := by
  simp [PlayerStep, BossBound]

end Lemurs.NES.Games.KungFu.Physics.Separation

namespace Lemurs.NES.Games.KungFu.Physics.Contact

/-- Only ordinary hits set the observed recovery counter. A grab has its own path. -/
inductive Hit where
  | grounded
  | airborne (landing : Nat)
  | grab

/-- Counter at contact and expected first forward motion with Right held and no obstruction. -/
def recovery (frame : Nat) : Hit → Option (Nat × Nat)
  | .grounded => some (10, frame + 13)
  | .airborne landing => if frame ≤ landing then some (0, landing + 3) else none
  | .grab => none

/-- Zero health can survive. A wrapped byte leaves the ordinary domain.
No life change is inferred from this subtraction. -/
def remaining (hp damage : UInt8) : Option UInt8 :=
  if hp ≤ 48 && damage ≤ hp then some (hp - damage) else none

theorem onyx_controls :
    recovery 9121 (.airborne 9121) = some (0, 9124) ∧
    recovery 9766 .grab = none ∧ recovery 9922 .grounded = some (10, 9935) ∧
    remaining 19 18 = some 1 ∧ remaining 18 18 = some 0 ∧ remaining 17 18 = none := by decide

end Lemurs.NES.Games.KungFu.Physics.Contact

namespace Lemurs.NES.Games.KungFu.Physics.Wizard

/-- A nonlethal punch rearms the timer with 16 on the next frame.
Count unfrozen updates through the next check, assuming no other writes. -/
def countdown : Nat → Nat
  | 0 => 16
  | n + 1 => countdown n - 1

theorem countdown_eq (ticks : Nat) : countdown ticks = 16 - ticks := by
  induction ticks with
  | zero => rfl
  | succ n ih => simp [countdown, ih]; omega

def counter (lethal : Bool) (ticks : Nat) : Bool := !lethal && countdown ticks > 0

theorem counter_iff (lethal : Bool) (ticks : Nat) :
    counter lethal ticks = true ↔ lethal = false ∧ ticks < 16 := by
  simp [counter, countdown_eq]
  omega

/-- Four accepted punches, no stalls, only the last lethal. The counter
constrains the first two gaps. Keep the final gap as an explicit input. -/
theorem span_with_last_gap (first second last : Nat)
    (h₁ : counter false first = false) (h₂ : counter false second = false) :
    32 + last ≤ first + second + last := by
  simp [counter, countdown_eq] at h₁ h₂
  omega

/-- A replay with hits on frames 9,844, 9,860, 9,880 and 9,888 makes the
last gap 8 frames. The timer would prevent a nonlethal repeat at that gap.
The measurements are inputs to this calculation. See Route/Wizard.md. -/
theorem delayed_third_hit :
    counter false (9860 - 9844) = false ∧ counter false (9880 - 9860) = false ∧
    counter false (9888 - 9880) = true ∧ counter true (9888 - 9880) = false ∧
    9888 - 9880 < 10 ∧ 9888 - 9844 = 44 := by decide

/-- Applies only when the final gap is known to be at least ten updates. -/
theorem finish_lower_bound (first second last : Nat)
    (h₁ : counter false first = false) (h₂ : counter false second = false)
    (h₃ : 10 ≤ last) : 42 ≤ first + second + last := by
  have bound := span_with_last_gap first second last h₁ h₂
  omega

theorem controls :
    counter false 16 = false ∧ counter false 10 = true ∧ counter true 10 = false ∧
    16 + 16 + 10 = 42 := by decide

end Lemurs.NES.Games.KungFu.Physics.Wizard
