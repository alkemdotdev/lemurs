import Std
import Lemurs.Core.Machine

/-! First observations on an explicitly bounded recorded sequence. Indices here are zero-based;
    one-based task numbering belongs to the serialization boundary. -/
namespace Lemurs.FirstHit

/-- Earliest satisfying row in the first `bound` rows, or none within that prefix. -/
def firstHit (rows : List α) (target : α → Bool) (bound : Nat) : Option Nat :=
  (rows.take bound).findIdx? target

/-- The returned row is in the bounded prefix, satisfies the target, and no earlier row does. -/
theorem firstHit_witness (rows : List α) (target : α → Bool) (bound i : Nat)
    (h : firstHit rows target bound = some i) :
    ∃ hi : i < (rows.take bound).length,
      target (rows.take bound)[i] ∧
      ∀ j (hj : j < i), ¬ target ((rows.take bound)[j]'(Nat.lt_trans hj hi)) := by
  exact List.findIdx?_eq_some_iff_getElem.mp h

/-- A reported row is inside both the requested bound and the recorded sequence. -/
theorem firstHit_in_bounds (rows : List α) (target : α → Bool) (bound i : Nat)
    (h : firstHit rows target bound = some i) : i < bound ∧ i < rows.length := by
  obtain ⟨hi, _, _⟩ := firstHit_witness rows target bound i h
  simp only [List.length_take] at hi
  omega

/-- None means no supplied row in the prefix satisfies the target, not that a future row cannot. -/
theorem firstHit_none (rows : List α) (target : α → Bool) (bound : Nat) :
    firstHit rows target bound = none ↔ ∀ row ∈ rows.take bound, target row = false := by
  exact List.findIdx?_eq_none_iff

/-- Any other hit within the bound occurs at or after the first witness. -/
theorem firstHit_earliest (rows : List α) (target : α → Bool) (bound i j : Nat)
    (h : firstHit rows target bound = some i) (hj : j < (rows.take bound).length)
    (hit : target (rows.take bound)[j]) : i ≤ j := by
  obtain ⟨hi, _, prior⟩ := firstHit_witness rows target bound i h
  by_cases good : i ≤ j
  · exact good
  · have lt : j < i := by omega
    exact False.elim (prior j lt hit)

/-- Execute only through the first matching post-step observation or the supplied bound.
The offset starts at zero. The initial state is never a row in the trace. -/
def runUntil (m : Machine S I O) (target : O → Bool) (s : S) (inputs : List I)
    (bound : Nat) : Option Nat :=
  go s inputs bound 0
where
  go (state : S) (xs : List I) (remaining index : Nat) : Option Nat :=
    match xs, remaining with
    | [], _ | _, 0 => none
    | x :: rest, n + 1 =>
      let next := m.step state x
      if target (m.observe next) then some index else go next rest n (index + 1)

/-- Stopping the machine at the first hit gives the same index as querying its full trace. -/
theorem runUntil_eq_firstHit (m : Machine S I O) (target : O → Bool) (s : S) (inputs : List I)
    (bound : Nat) :
    runUntil m target s inputs bound = firstHit (m.trace s inputs) target bound := by
  have go (state : S) (xs : List I) (n i : Nat) :
      runUntil.go m target state xs n i =
        (firstHit (m.trace state xs) target n).map (i + ·) := by
    induction xs generalizing state n i with
    | nil => simp [runUntil.go, Machine.trace, firstHit]
    | cons x xs ih =>
      cases n with
      | zero => simp [runUntil.go, firstHit]
      | succ n =>
        rw [runUntil.go]
        simp only [Machine.trace, firstHit, List.take_succ_cons, List.findIdx?_cons]
        split
        · simp
        · rw [ih]
          simp [firstHit, Function.comp_def, Nat.add_comm, Nat.add_left_comm]
  simpa [runUntil] using go s inputs bound 0

/-- Equivalent machines agree on the first matching row for every target and bound. -/
theorem runUntil_congr (m : Machine S I O) (n : Machine T I O) (s : S) (t : T)
    (same : Machine.ObservationallyEquivalent m s n t) (target : O → Bool)
    (inputs : List I) (bound : Nat) :
    runUntil m target s inputs bound = runUntil n target t inputs bound := by
  rw [runUntil_eq_firstHit, runUntil_eq_firstHit, same inputs]

example : firstHit [] (fun (_ : Bool) ↦ true) 2 = none := by decide
example : firstHit [false, true, true] id 3 = some 1 := by decide
example : firstHit [false, true] id 1 = none := by decide
example : firstHit [true] id 0 = none := by decide

-- The first matching post-step observation is row 1, reached by the second input.
private def counter : Machine Nat Nat Nat := ⟨Nat.add, id⟩

example : runUntil counter (· >= 2) 0 [1, 1, 3] 1 = none := by decide
example : runUntil counter (· >= 2) 0 [1, 1, 3] 2 = some 1 := by decide
example : runUntil counter (· >= 2) 0 [1, 1, 3] 4 = some 1 := by decide
example : runUntil counter (· >= 2) 2 [] 1 = none := by decide
example : runUntil counter (· >= 2) 2 [1] 0 = none := by decide

end Lemurs.FirstHit
