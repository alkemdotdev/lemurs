import Init

namespace Lemurs.NES.Games.KungFu.Physics.Jump

/-- Branches between the compare at $87c5 and the call to $a482.
    The middle routines must preserve the flag. -/
def dispatch (savedPose savedStep pose step flag : UInt8) : Bool :=
  let inhibit := if savedPose != pose then 1 else if savedStep == step then flag else 1
  inhibit == 0

theorem dispatch_iff (p s p' s' f : UInt8) :
    dispatch p s p' s' f = true ↔ p = p' ∧ s = s' ∧ f = 0 := by
  by_cases hp : p = p' <;> by_cases hs : s = s' <;> simp [dispatch, hp, hs]

/-- One attack bit. The poll runs before the optional handler.
    For an eligible, unblocked attack, $a587 computes (held xor latch) and held. -/
def poll (held latch : Bool) := held && latch
def fresh (held latch : Bool) := xor held (poll held latch) && held

theorem fresh_iff (held latch : Bool) :
    fresh held latch = true ↔ held = true ∧ latch = false := by
  cases held <;> cases latch <;> decide

theorem release_on_skip (latch : Bool) : fresh true (poll false latch) = true := by
  cases latch <;> decide

theorem hold_on_skip : fresh true (poll true true) = false := by decide

/-- An uninterrupted, previously accepted jump with no attack, hit, grip or
    freeze. Offset 1 is the first frame after the launch input. -/
structure State where
  previous : Nat
  step : Nat
  timer : Nat

def duration : Nat → Nat
  | 4 => 12
  | 5 | 3 | 2 => 3
  | _ => 2

def advance (a : State) : State :=
  if a.timer > 1 then ⟨a.step, a.step, a.timer - 1⟩
  else ⟨a.step, a.step - 1, duration (a.step - 1)⟩

/-- Offset 0 is the internal launch seed, after setting the step and
    clearing the timer. Its previous step is never used. At offset 1 the
    saved ground step may vary, but step 9 is outside the attack window. -/
def state (ground : Nat) : Nat → State
  | 0 => ⟨ground, 10, 0⟩
  | 1 => { advance ⟨ground, 10, 0⟩ with previous := ground }
  | n+2 => advance (state ground (n+1))

def acceptsFrom (ground n : Nat) : Bool :=
  let a := state ground n
  dispatch 4 a.previous.toUInt8 4 a.step.toUInt8 0 &&
    !(a.step < 4) && !(a.step ≥ 6)

def accepts := acceptsFrom 0

theorem ground_independent (g n : Nat) : acceptsFrom g n = accepts n := by
  match n with
  | 0 => simp [acceptsFrom, accepts, state]
  | 1 => simp [acceptsFrom, accepts, state, advance]
  | m+2 =>
    have h : state g (m+2) = state 0 (m+2) := by
      induction m with
      | zero => rfl
      | succ m ih => exact congrArg advance ih
    simp only [accepts, acceptsFrom, h]

def strike (n : Nat) (held latch : Bool) := accepts n && fresh held latch

theorem strike_iff (n : Nat) (held latch : Bool) :
    strike n held latch = true ↔ accepts n = true ∧ held = true ∧ latch = false := by
  simp only [strike, Bool.and_eq_true, fresh_iff]

theorem release_at_twelve (latch : Bool) :
    strike 12 false latch = false ∧ strike 13 true (poll false latch) = true := by
  cases latch <;> decide

theorem air_window : ((List.range 34).filter accepts) =
    [10, 11, 13, 14, 15, 16, 17, 18, 19, 20, 21, 22, 23] := by decide

theorem first_air (n : Fin 10) : accepts n.val = false := by
  revert n
  decide

theorem skip_control : (state 0 12).step = 4 ∧ accepts 12 = false ∧
    accepts 13 = true := by decide

end Lemurs.NES.Games.KungFu.Physics.Jump
