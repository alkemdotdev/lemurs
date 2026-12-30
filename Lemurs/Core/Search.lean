import Std

/-! Finite selection of valid scores, with smaller scores preferred. -/
namespace Lemurs.Search

/-- Keep the incumbent on a tie. `none` represents an absent or invalid score. -/
def select (incumbent candidate : Option Nat) : Option Nat :=
  match incumbent, candidate with
  | none, score => score
  | score, none => score
  | some old, some new => if new < old then some new else some old

/-- Fold over only the supplied candidates. -/
def bestOf (seed : Option Nat) : List (Option Nat) → Option Nat
  | [] => seed
  | candidate :: rest => bestOf (select seed candidate) rest

theorem select_tie (score : Nat) : select (some score) (some score) = some score := by
  simp [select]

theorem select_none (seed : Option Nat) : select seed none = seed := by
  cases seed <;> rfl

theorem select_le_incumbent (old new result : Nat)
    (h : select (some old) (some new) = some result) : result ≤ old := by
  simp only [select] at h
  split at h <;> simp_all <;> omega

theorem select_le_candidate (old new result : Nat)
    (h : select (some old) (some new) = some result) : result ≤ new := by
  simp only [select] at h
  split at h <;> simp_all <;> omega

theorem bestOf_le_seed (seed result : Nat) (scores : List (Option Nat))
    (h : bestOf (some seed) scores = some result) : result ≤ seed := by
  induction scores generalizing seed with
  | nil => simp [bestOf] at h; omega
  | cons score rest ih =>
    cases score with
    | none => exact ih seed (by simpa [bestOf, select] using h)
    | some score =>
      by_cases less : score < seed
      · have h' : bestOf (some score) rest = some result := by simpa [bestOf, select, less] using h
        exact Nat.le_trans (ih score h') (Nat.le_of_lt less)
      · have h' : bestOf (some seed) rest = some result := by simpa [bestOf, select, less] using h
        exact ih seed h'

/-- A valid seed continues to give a valid result, even if every new attempt fails. -/
theorem bestOf_present (seed : Nat) (scores : List (Option Nat)) :
    bestOf (some seed) scores ≠ none := by
  induction scores generalizing seed with
  | nil => simp [bestOf]
  | cons score rest ih =>
    cases score with
    | none => exact ih seed
    | some candidate =>
      by_cases h : candidate < seed <;> simp [bestOf, select, h, ih]

theorem bestOf_none (scores : List (Option Nat)) :
    bestOf none scores = none ↔ ∀ score ∈ scores, score = none := by
  induction scores with
  | nil => simp [bestOf]
  | cons score rest ih =>
    cases score with
    | none => simpa [bestOf, select] using ih
    | some score =>
      simp [bestOf, select, bestOf_present]

/-- The selected value is always an actual input. -/
theorem bestOf_observed (seed : Option Nat) (scores : List (Option Nat)) :
    bestOf seed scores = seed ∨ bestOf seed scores ∈ scores := by
  induction scores generalizing seed with
  | nil => simp [bestOf]
  | cons score rest ih =>
    change bestOf (select seed score) rest = seed ∨
      bestOf (select seed score) rest ∈ score :: rest
    rcases ih (select seed score) with same | member
    · rw [same]
      cases seed with
      | none => simp [select]
      | some old =>
        cases score with
        | none => simp [select]
        | some new =>
          by_cases h : new < old <;> simp [select, h]
    · exact Or.inr (List.mem_cons_of_mem _ member)

/-- Every supplied valid score bounds the result, if a result is returned. -/
theorem bestOf_le_member (seed : Option Nat) (scores : List (Option Nat))
    (candidate result : Nat) (member : some candidate ∈ scores)
    (h : bestOf seed scores = some result) : result ≤ candidate := by
  induction scores generalizing seed with
  | nil => simp at member
  | cons score rest ih =>
    simp only [List.mem_cons] at member
    rcases member with same | later
    · subst score
      cases seed with
      | none =>
        exact bestOf_le_seed candidate result rest (by simpa [bestOf, select] using h)
      | some old =>
        by_cases less : candidate < old
        · exact bestOf_le_seed candidate result rest (by simpa [bestOf, select, less] using h)
        · have h' : bestOf (some old) rest = some result := by simpa [bestOf, select, less] using h
          exact Nat.le_trans (bestOf_le_seed old result rest h') (by omega)
    · exact ih (select seed score) later (by simpa [bestOf] using h)

/-- Carrying the first batch’s score into the second gives the same result as a single pass. -/
theorem bestOf_append (seed : Option Nat) (xs ys : List (Option Nat)) :
    bestOf seed (xs ++ ys) = bestOf (bestOf seed xs) ys := by
  induction xs generalizing seed with
  | nil => rfl
  | cons x xs ih => exact ih (select seed x)

/-- A score wins exactly when it occurs and bounds all available scores, including the seed. -/
theorem bestOf_eq_some_iff (seed : Option Nat) (scores : List (Option Nat)) (winner : Nat) :
    bestOf seed scores = some winner ↔
      some winner ∈ seed :: scores ∧
      ∀ score, some score ∈ seed :: scores → winner ≤ score := by
  have valid (value : Nat) (result : bestOf seed scores = some value) :
      some value ∈ seed :: scores ∧
      ∀ score, some score ∈ seed :: scores → value ≤ score := by
    constructor
    · rw [← result, List.mem_cons]
      exact bestOf_observed seed scores
    · intro score member
      rcases List.mem_cons.mp member with h | h
      · subst seed
        exact bestOf_le_seed score value scores result
      · exact bestOf_le_member seed scores score value h result
  refine ⟨valid winner, ?_⟩
  rintro ⟨occurs, least⟩
  cases result : bestOf seed scores with
  | none =>
    cases seed with
    | some seed => exact (bestOf_present seed scores result).elim
    | none =>
      have mem : some winner ∈ scores := by simpa using occurs
      exact (Option.some_ne_none winner ((bestOf_none scores).mp result _ mem)).elim
  | some value =>
    obtain ⟨actual, bound⟩ := valid value result
    exact congrArg some (Nat.le_antisymm (bound winner occurs) (least value actual))

example : bestOf none [] = none := by decide
example : bestOf (some 5) [none, some 12, some 5] = some 5 := by decide
example : bestOf none [none, some 12, some 12, some 8] = some 8 := by decide
example : bestOf none [none, none] = none := by decide
example : bestOf (some 0) [none, some 2] = some 0 := by decide

end Lemurs.Search
