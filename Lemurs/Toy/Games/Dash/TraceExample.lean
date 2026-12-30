import Lemurs.Core.Machine
import Lemurs.Toy.Games.Dash.Model

/-! Instantiate the shared trace API with Dash's full and pixel-free states. -/
namespace Lemurs.DashExample

open Machine

def full (irq : Bool) : Machine Dash.State Bool Nat := ⟨Dash.tick irq, Dash.State.x⟩
def compact : Machine Nat Bool Nat := ⟨fun x right ↦ if right then x + 1 else x, id⟩

theorem noIRQ : Simulation (full false) compact (fun s x ↦ s.x = x) where
  observation := by intro s x h; exact h
  step := by
    intro s x h i
    simp [full, compact, Dash.tick] at *
    simp [h]

/-- Every finite input list has the same sampled positions when interrupts are off. -/
theorem equivalent (s : Dash.State) : ObservationallyEquivalent (full false) s compact s.x :=
  noIRQ.equivalent rfl

/-- With interrupts on, the two representations differ after the second input. -/
theorem irqCounterexample :
    (full true).trace ⟨0, []⟩ [true, true] ≠ compact.trace 0 [true, true] := by decide

end Lemurs.DashExample
