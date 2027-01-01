import Lemurs.Hardware.MOS6502.Execute

/-! Ordinary walking in 1P Game A. Sample actors and direction before input dispatch. -/
namespace Lemurs.NES.Games.KungFu.Physics.Walk
open Lemurs.Hardware.MOS6502

inductive Direction where
  | right | left
  deriving DecidableEq, Repr

/-- Distance is the stored unsigned measure, not a signed coordinate difference. -/
structure Actor where
  kind : UInt8
  left : Bool
  distance : UInt16

def leftOfPlayer (playerX actorX : UInt16) : Bool := playerX >= actorX

/-- The scan at $A696 checks kinds 2 through 8. A zero limit ignores other kinds. -/
def limit (kind : UInt8) : UInt16 :=
  match kind with
  | 2 | 3 | 4 => 8
  | 5 => 10
  | 6 | 8 => 13
  | 7 => 18
  | _ => 0

def blocks (d : Direction) (a : Actor) : Bool :=
  (a.left == (d == .left)) && a.distance < limit a.kind

/-- The six slots are sampled together. The first obstruction stops the update. -/
def permitted (prior : Option Direction) (actors : Fin 6 → Actor) : Option Direction :=
  prior.filter fun d => !(List.finRange 6).any (fun i => blocks d (actors i))

/-- Binary ADC with carry clear. Include the one guaranteed pixel in the magnitude. -/
def advance (fraction : UInt8) : UInt8 × Nat :=
  let r := adc .nes ⟨0, fraction, 0, 0, 0, 0⟩ 32
  (r.a, 1 + (r.p &&& 1).toNat)

def step (motion : Option Direction) (fraction : UInt8) : UInt8 × Int :=
  match motion with
  | none => (fraction, 0)
  | some dir =>
    let (next, pixels) := advance fraction
    (next, if dir == .right then pixels else -Int.ofNat pixels)

set_option maxRecDepth 4096 in
theorem advance_eq (a : UInt8) :
    ((advance a).1.toNat, (advance a).2) =
      ((a.toNat + 32) % 256, 1 + (a.toNat + 32) / 256) := by
  have all : ∀ i : Fin 256, ((advance (.ofFin i)).1.toNat, (advance (.ofFin i)).2) =
      ((i.val + 32) % 256, 1 + (i.val + 32) / 256) := by decide
  exact all a.toFin

/-- Consecutive permitted updates. Changing direction changes the sign, not the magnitude. -/
def run (start : UInt8) : Nat → UInt8 × Nat
  | 0 => (start, 0)
  | n + 1 =>
    let (a, distance) := run start n
    let (next, pixels) := advance a
    (next, distance + pixels)

theorem run_formula (a : UInt8) (n : Nat) :
    ((run a n).1.toNat, (run a n).2) =
      ((a.toNat + 32*n) % 256, n + (a.toNat + 32*n) / 256) := by
  induction n with
  | zero => simp [run, Nat.mod_eq_of_lt a.toNat_lt, Nat.div_eq_of_lt a.toNat_lt]
  | succ n ih =>
    have update := advance_eq (run a n).1
    simp only [run, Prod.mk.injEq] at ih update ⊢
    omega

theorem period_eight (a : UInt8) : run a 8 = (a, 9) := by
  have h := run_formula a 8
  have ha := a.toNat_lt
  simp only [Prod.mk.injEq] at h
  apply Prod.ext
  · apply UInt8.toNat_inj.mp
    simp only
    omega
  · simp only
    omega

theorem magnitude_bound (a : UInt8) (n : Nat) :
    (run a n).2 ≤ n + (n + 7) / 8 := by
  have h := run_formula a n
  have ha := a.toNat_lt
  simp only [Prod.mk.injEq] at h
  omega

/-- From world X = 242, the left edge at 80 takes 162 pixels and one further
attempt. Assume constant leftward movement with no other displacement. -/
theorem last_walk :
    (run 32 145).2 = 163 ∧ ∀ n, n < 145 → (run 32 n).2 ≤ 162 := by
  constructor
  · exact (congrArg Prod.snd (run_formula 32 145)).trans (by decide)
  · intro n hn
    have h := run_formula 32 n
    simp only [Prod.mk.injEq, show (32 : UInt8).toNat = 32 from rfl] at h
    omega

theorem controls :
    step none 224 = (224, 0) ∧ step (some .right) 223 = (255, 1) ∧
    step (some .left) 224 = (0, -2) ∧ leftOfPlayer 42 42 = true ∧
    blocks .right ⟨4, false, 7⟩ = true ∧ blocks .right ⟨4, false, 8⟩ = false ∧
    blocks .left ⟨4, false, 7⟩ = false ∧ blocks .right ⟨4, false, 256⟩ = false ∧
    blocks .right ⟨6, false, 17⟩ = false ∧ blocks .right ⟨7, false, 17⟩ = true := by decide

theorem slots :
    let actors := fun i : Fin 6 => Actor.mk (if i == 5 then 4 else 0) false 7
    permitted (some .right) actors = none ∧ permitted (some .left) actors = some .left ∧
    permitted none actors = none := by decide

end Lemurs.NES.Games.KungFu.Physics.Walk
