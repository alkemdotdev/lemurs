import Std

/-! A one-player projection of the ordinary exit path. The log is a model observation. -/
namespace Lemurs.NES.Games.KungFu.Physics.Progress

inductive Phase where
  | play | stairs | tally | rescued
  deriving DecidableEq, Repr

structure State where
  index : Nat := 0
  phase : Phase := .play
  completed : List Nat := []
  deriving DecidableEq, Repr

structure Gate where
  probe : Nat
  direction : Nat
  threshold : Nat
  position : Nat

/-- The threshold match must supply the tested probe. No boss flag is tested here. -/
def Gate.open (g : Gate) : Bool :=
  g.probe != 0 && g.probe / 2 == g.direction && g.threshold == g.position

inductive Event where
  | wait | restart | death | exit (gate : Gate) | tally | advance

/-- Ordinary death leaves the floor unchanged. Simultaneous events are outside this model. -/
def step (s : State) : Event → Option State
  | .wait => some s
  | .restart => some {}
  | .death => if s.phase == .play then some s else none
  | .exit g =>
    if s.phase == .play && g.open then
      some { s with phase := if s.index == 4 then .rescued else .stairs }
    else none
  | .tally => if s.phase == .stairs then some { s with phase := .tally } else none
  | .advance =>
    if s.phase == .tally && s.index < 4 then
      some ⟨s.index + 1, .play, s.completed ++ [s.index + 1]⟩
    else none

def ordered (s : State) : Prop :=
  s.index ≤ 4 ∧ s.completed = [1, 2, 3, 4].take s.index ∧ (s.phase = .rescued → s.index = 4)

theorem preserved {s t : State} (e : Event) (h : ordered s) (ok : step s e = some t) :
    ordered t := by
  cases e <;> simp only [step] at ok <;> (repeat' split at ok) <;>
    simp only [Option.some.injEq, reduceCtorEq] at ok <;> try contradiction
  all_goals subst t
  all_goals try exact h
  all_goals try simp [ordered, h.1, h.2.1, *]
  · exact eq_of_beq (by assumption)
  rename_i he
  have hi : s.index < 4 := by simpa using (Bool.and_eq_true _ _).mp he |>.2
  have cases : s.index = 0 ∨ s.index = 1 ∨ s.index = 2 ∨ s.index = 3 := by omega
  rcases cases with hi | hi | hi | hi <;> simp [hi]

theorem invariant (events : List Event) {s t : State} (h : ordered s)
    (ok : events.foldlM step s = some t) : ordered t := by
  induction events generalizing s with
  | nil => simp at ok; exact ok ▸ h
  | cons e es ih =>
    cases hstep : step s e with
    | none => simp [hstep] at ok
    | some next => exact ih (preserved e h hstep) (by simpa [hstep] using ok)

theorem rescue_order (events : List Event) {t : State} (ok : events.foldlM step {} = some t)
    (rescued : t.phase = .rescued) : t.completed = [1, 2, 3, 4] := by
  have h := invariant events (by simp [ordered]) ok
  rw [h.2.1, h.2.2 rescued]
  rfl

theorem controls :
    let exit := Event.exit ⟨2, 1, 42, 42⟩
    let floor := [exit, Event.tally, Event.advance]
    step {} (.exit ⟨0, 0, 42, 42⟩) = none ∧
    step {} exit = some ⟨0, .stairs, []⟩ ∧
    step {} .advance = none ∧
    (floor ++ [Event.restart] ++ floor ++ floor ++ floor ++ floor ++ [exit]).foldlM step {} =
      some ⟨4, .rescued, [1, 2, 3, 4]⟩ := by decide

end Lemurs.NES.Games.KungFu.Physics.Progress
