/-! A toy machine. A lit pixel at x = 1 can block a movement through an interrupt. -/
namespace Dash

structure State where
  x : Nat
  screen : List Bool

def tick (irq : Bool) (s : State) (right : Bool) : State :=
  let blocked := irq && s.screen[1]?.getD false
  let x := if right && !blocked then s.x + 1 else s.x
  ⟨x, (List.range 256).map fun pixel ↦ pixel == x⟩

def fullTrace (irq : Bool) (s : State) : List Bool → List Nat
  | [] => []
  | b :: bs =>
    let next := tick irq s b
    next.x :: fullTrace irq next bs

def positions (x : Nat) : List Bool → List Nat
  | [] => []
  | b :: bs =>
    let next := if b then x + 1 else x
    next :: positions next bs

/-- Skipping pixels preserves every sampled position while interrupts are disabled. -/
theorem withoutIRQ (s : State) (bs : List Bool) :
    fullTrace false s bs = positions s.x bs := by
  induction bs generalizing s with
  | nil => rfl
  | cons b bs ih =>
    rw [fullTrace, ih]
    simp [tick, positions]

/-- Observe positions only, retaining the full model as the specification. -/
def observedTrace (irq : Bool) (s : State) (bs : List Bool) := fullTrace irq s bs

def specialized (irq : Bool) (s : State) (bs : List Bool) :=
  if irq then fullTrace true s bs else positions s.x bs

/-- The compiler may replace observedTrace by the case split for every input. -/
@[csimp] theorem useSpecialized : observedTrace = specialized := by
  funext irq s bs
  cases irq
  · exact withoutIRQ s bs
  · rfl

/-- Dropping the guard gives a wrong answer after just two steps. -/
theorem counterexample :
    fullTrace true ⟨0, []⟩ [true, true] ≠ positions 0 [true, true] := by decide

end Dash
