import Lemurs.NES.Games.KungFu.Physics.StairGate

/-! On floor 4 the double's entry at $D1C3 requires $3C to be zero.
This model starts after $A96B loads 156. Between that write and the
first double, each frame holds both timers or executes one timer pass
at $8321–$8334. A shorter reload, a jump into the middle of a routine,
or more than one pass in a frame is outside this claim. -/
namespace Lemurs.NES.Games.KungFu.Physics.WizardClock

open Route

structure Wait where
  phase : Nat
  ticks : Nat
  deriving DecidableEq, Repr

/-- $20 counts down to zero. Underflow reloads 10 and includes $3C
in the timer loop. With the clocks frozen, neither byte changes. -/
def step (s : Wait) (enabled : Bool) : Wait :=
  if enabled then
    if s.phase = 0 then ⟨10, s.ticks - 1⟩ else ⟨s.phase - 1, s.ticks⟩
  else s

def remaining (s : Wait) : Nat :=
  if s.ticks = 0 then 0 else s.phase + 1 + 11 * (s.ticks - 1)

theorem one_frame (s : Wait) (enabled : Bool) :
    remaining (step s enabled) = remaining s - (if enabled then 1 else 0) := by
  cases enabled
  · simp [step]
  · by_cases h : s.phase = 0 <;> simp [step, h, remaining] <;>
      (repeat' split) <;> omega

theorem elapsed_wait (s : Wait) (frames : List Bool) :
    remaining (frames.foldl step s) = remaining s - frames.count true := by
  induction frames generalizing s with
  | nil => simp
  | cons h t ih =>
    rw [List.foldl_cons, ih, one_frame]
    cases h <;> simp <;> omega

/-- Count enabled frames after the activation write. This is a necessary
condition on the timer alone. The other spawn checks can delay the double. -/
theorem double_ready (phase : Nat) (frames : List Bool) :
    (frames.foldl step ⟨phase, 156⟩).ticks = 0 ↔ phase + 1706 ≤ frames.count true := by
  have h := elapsed_wait ⟨phase, 156⟩ frames
  unfold remaining at h
  dsimp only at h
  simp only [if_neg (by decide : ¬(156 : Nat) = 0)] at h
  split at h <;> omega

theorem minimum_wait {phase : Nat} {frames : List Bool}
    (ready : (frames.foldl step ⟨phase, 156⟩).ticks = 0) :
    phase + 1706 ≤ frames.length :=
  Nat.le_trans ((double_ready phase frames).mp ready) List.count_le_length

/-- Give the Wizard his countdown at READY, allow instant passage on
expiry and grant Thomas every favorable bonus alignment. Even so,
the next floor must load at least 3,129 frames after floor 4 READY. -/
theorem fourth_load (d : Leg) (held : 1706 ≤ d.play) : 3129 ≤ loadAfter 4 d := by
  have formula : loadAfter 4 d =
      d.play + phase d.play + (Bonus.align (650 + 2 * max 1 d.health +
        (timer d.play + 8) / 8) + 568) := by
    have inter : Bonus.intermission 43 = 500 := by decide
    simp only [loadAfter, Bonus.events, entry, Bonus.walkFrames, inter]
    by_cases h : 128 ≤ d.actor <;> simp [h, Bonus.align] <;> omega
  rw [formula]
  by_cases early : d.play ≤ 1714
  · have grid : 1714 ≤ d.play + phase d.play := by unfold phase; omega
    have time : 1472 ≤ timer d.play := by unfold timer; omega
    unfold Bonus.align
    omega
  · have grid : 1725 ≤ d.play + phase d.play := by unfold phase; omega
    unfold Bonus.align timer phase at *
    omega

/-- The double first becomes possible between READY and stair entry.
Floors 1, 2, 3 and 5 use the movement limit from Route.Crosses.
No assumption about boss placement or walking speed on floor 4. -/
theorem double_cost (a b c d : Leg) (last : Nat)
    (ha : Crosses .left (entrance .left) a.play)
    (hb : Crosses .right (entrance .right) b.play)
    (hc : Crosses .left (entrance .left) c.play)
    (he : Crosses .left (entrance .left) last)
    (startPhase : Nat) (frames : List Bool)
    (during : frames.length ≤ d.play)
    (spawn : (frames.foldl step ⟨startPhase, 156⟩).ticks = 0) :
    12704 ≤ elapsed a b c d last := by
  have h1 : 2343 ≤ loadAfter 1 a := load_minimum 1 a (hall_minimum ha)
  have h2 : 2843 ≤ loadAfter 2 b := load_minimum 2 b (hall_minimum hb)
  have h3 : 2343 ≤ loadAfter 3 c := load_minimum 3 c (hall_minimum hc)
  have h4 := fourth_load d (by have h := minimum_wait spawn; omega)
  have h5 := hall_minimum he
  unfold elapsed afterFourthLoad
  omega

/-- At a proposed live-boss exit assume either the ordinary motion history,
or the Wizard's double, with its actual timer constraints. A route as fast
as the observed clear cannot enter here. Cases outside this disjunction
(such as an unmodeled displacement) still need independent investigation. -/
theorem no_fast_live_entry (a b c d : Leg) (last : Nat)
    (ha : Crosses .left (entrance .left) a.play)
    (hb : Crosses .right (entrance .right) b.play)
    (hc : Crosses .left (entrance .left) c.play)
    (he : Crosses .left (entrance .left) last)
    (fast : elapsed a b c d last ≤ 12638)
    (boss : StairGate.Fighter) (s : StairGate.Scan)
    (history : StairGate.Live boss s.position ∨
      (boss = .wizard ∧ ∃ (startPhase : Nat) (frames : List Bool), frames.length ≤ d.play ∧
        (frames.foldl step ⟨startPhase, 156⟩).ticks = 0)) :
    ¬ s.attempt < 80 := by
  rcases history with live | ⟨_, startPhase, frames, during, spawn⟩
  · exact StairGate.no_live_entry live
  · have late := double_cost a b c d last ha hb hc he startPhase frames during spawn
    omega

theorem controls :
    step ⟨1, 1⟩ true = ⟨0, 1⟩ ∧ step ⟨0, 1⟩ true = ⟨10, 0⟩ ∧
    step ⟨0, 1⟩ false = ⟨0, 1⟩ ∧
    remaining ⟨1, 156⟩ + 9733 = 11440 ∧
    loadAfter 4 ⟨1706, 1, 0⟩ = 3129 := by decide

end Lemurs.NES.Games.KungFu.Physics.WizardClock
