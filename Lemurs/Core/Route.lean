import Lemurs.Core.FirstHit
import Lemurs.Core.Search

/-! Finite route certificates. One machine step consumes one input frame.
Rules and the candidate list come from the verifier, never from the certificate. -/
namespace Lemurs.Route

structure Rules (S I O : Type) where
  machine : Machine S I O
  start : S
  legal : List I → Bool
  finish : O → Bool

structure Certificate (I O : Type) where
  inputs : List I
  observations : List O
  elapsed : Nat

variable {S I O : Type} (rules : Rules S I O)

/-- Replay each legal candidate from the same start, stopping at the first finish. -/
def score (inputs : List I) : Option Nat :=
  if rules.legal inputs then
    (FirstHit.runUntil rules.machine rules.finish rules.start inputs inputs.length).map Nat.succ
  else none

/-- The full replay reaches the finish for the first time after exactly `elapsed` frames. -/
def Finishes (inputs : List I) (elapsed : Nat) : Prop :=
  let trace := rules.machine.trace rules.start inputs
  rules.legal inputs ∧ ∃ i, elapsed = i + 1 ∧ ∃ hi : i < trace.length,
    rules.finish trace[i] ∧ ∀ j (hj : j < i), ¬ rules.finish (trace[j]'(Nat.lt_trans hj hi))

theorem score_iff (inputs : List I) (elapsed : Nat) :
    score rules inputs = some elapsed ↔ Finishes rules inputs elapsed := by
  unfold score Finishes
  rw [FirstHit.runUntil_eq_firstHit]
  unfold FirstHit.firstHit
  rw [← rules.machine.trace_length rules.start inputs, List.take_length]
  split
  · rename_i legal
    simp only [legal, true_and, Option.map_eq_some_iff, List.findIdx?_eq_some_iff_getElem]
    exact exists_congr fun i ↦ by rw [and_comm, eq_comm (a := i.succ)]
  · rename_i illegal
    simp [illegal]

/-- Check the entire supplied trace, including observations after the first finish. -/
def replay [DecidableEq O] (cert : Certificate I O) : Bool :=
  decide (rules.machine.trace rules.start cert.inputs = cert.observations ∧
    rules.legal cert.inputs ∧
    (cert.observations.findIdx? rules.finish).map Nat.succ = some cert.elapsed)

theorem replay_iff [DecidableEq O] (cert : Certificate I O) :
    replay rules cert ↔ rules.machine.trace rules.start cert.inputs = cert.observations ∧
      Finishes rules cert.inputs cert.elapsed := by
  simp only [replay, decide_eq_true_eq, ← score_iff, score, FirstHit.runUntil_eq_firstHit,
    FirstHit.firstHit]
  rw [← rules.machine.trace_length rules.start cert.inputs, List.take_length]
  by_cases same : rules.machine.trace rules.start cert.inputs = cert.observations
  · rw [same]
    split <;> simp_all
  · simp [same]

/-- A route outside the declared list cannot win, even with a valid replay or a tied score. -/
def optimal [DecidableEq I] [DecidableEq O] (domain : List (List I))
    (cert : Certificate I O) : Bool :=
  replay rules cert && decide (cert.inputs ∈ domain ∧
    Search.bestOf none (domain.map (score rules)) = some cert.elapsed)

/-- Acceptance is equivalent to a faithful, legal first finish and a bound on every legal
finish in this domain. The theorem makes no assumption that the list covers all possible play. -/
theorem optimal_iff [DecidableEq I] [DecidableEq O] (domain : List (List I))
    (cert : Certificate I O) :
    optimal rules domain cert ↔
      (rules.machine.trace rules.start cert.inputs = cert.observations ∧
       Finishes rules cert.inputs cert.elapsed) ∧
      cert.inputs ∈ domain ∧
      ∀ inputs ∈ domain, ∀ t, Finishes rules inputs t → cert.elapsed ≤ t := by
  simp only [optimal, Bool.and_eq_true, replay_iff, decide_eq_true_eq, Search.bestOf_eq_some_iff,
    List.mem_cons, Option.some_ne_none, false_or, List.mem_map, score_iff]
  constructor
  · rintro ⟨valid, member, _, bound⟩
    exact ⟨valid, member, fun inputs hin t finish ↦ bound t ⟨inputs, hin, finish⟩⟩
  · rintro ⟨valid, member, bound⟩
    refine ⟨valid, member, ⟨cert.inputs, member, valid.2⟩, ?_⟩
    rintro t ⟨inputs, hin, finish⟩
    exact bound inputs hin t finish

end Lemurs.Route
