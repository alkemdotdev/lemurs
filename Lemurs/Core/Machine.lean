/-! Deterministic machines and their post-step observations. -/
namespace Lemurs

structure Machine (State Input Observation : Type) where
  step : State → Input → State
  observe : State → Observation

namespace Machine

variable {S T I O : Type}

/-- State after consuming all inputs, including the unchanged state for an empty list. -/
def run (m : Machine S I O) (s : S) : List I → S
  | [] => s
  | i :: is => run m (m.step s i) is

/-- One observation after each input; the initial state is not sampled. -/
def trace (m : Machine S I O) (s : S) : List I → List O
  | [] => []
  | i :: is =>
    let next := m.step s i
    m.observe next :: trace m next is

@[simp] theorem run_append (m : Machine S I O) (s : S) (xs ys : List I) :
    m.run s (xs ++ ys) = m.run (m.run s xs) ys := by
  induction xs generalizing s with
  | nil => rfl
  | cons x xs ih => simp [run, ih]

@[simp] theorem trace_append (m : Machine S I O) (s : S) (xs ys : List I) :
    m.trace s (xs ++ ys) = m.trace s xs ++ m.trace (m.run s xs) ys := by
  induction xs generalizing s with
  | nil => rfl
  | cons x xs ih => simp [trace, run, ih]

@[simp] theorem trace_length (m : Machine S I O) (s : S) (xs : List I) :
    (m.trace s xs).length = xs.length := by
  induction xs generalizing s with
  | nil => rfl
  | cons x xs ih => simp [trace, ih]

/-- Related states produce the same observation and remain related after every input. -/
structure Simulation (a : Machine S I O) (b : Machine T I O) (rel : S → T → Prop) : Prop where
  observation : ∀ s t, rel s t → a.observe s = b.observe t
  step : ∀ s t, rel s t → ∀ i, rel (a.step s i) (b.step t i)

/-- A simulation preserves the final relation for every finite input list. -/
theorem Simulation.run {a : Machine S I O} {b : Machine T I O} {rel : S → T → Prop}
    (h : Simulation a b rel) (s : S) (t : T) (related : rel s t) (xs : List I) :
    rel (a.run s xs) (b.run t xs) := by
  induction xs generalizing s t with
  | nil => exact related
  | cons x xs ih => exact ih _ _ (h.step s t related x)

/-- A simulation preserves every post-step observation for every finite input list. -/
theorem Simulation.trace {a : Machine S I O} {b : Machine T I O} {rel : S → T → Prop}
    (h : Simulation a b rel) (s : S) (t : T) (related : rel s t) (xs : List I) :
    a.trace s xs = b.trace t xs := by
  induction xs generalizing s t with
  | nil => rfl
  | cons x xs ih =>
    have next := h.step s t related x
    simp only [Machine.trace]
    rw [h.observation _ _ next, ih _ _ next]

/-- Equality of all finite post-step traces from two initial states. -/
def ObservationallyEquivalent (a : Machine S I O) (s : S) (b : Machine T I O) (t : T) : Prop :=
  ∀ xs, a.trace s xs = b.trace t xs

/-- A simulation witnesses observational equivalence across representations. -/
theorem Simulation.equivalent {a : Machine S I O} {b : Machine T I O}
    {rel : S → T → Prop} (h : Simulation a b rel) {s : S} {t : T} (related : rel s t) :
    ObservationallyEquivalent a s b t :=
  fun xs ↦ h.trace s t related xs

end Machine
end Lemurs
