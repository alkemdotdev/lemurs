import Lemurs.NES.Games.KungFu.Physics.Walk

/-! Camera motion for ordinary Game A walking. Each request is a displacement in pixels,
after the walk gate and fractional carry. The model assumes the scroll and offset rules
below. It does not establish that the cartridge executes them. -/
namespace Lemurs.NES.Games.KungFu.Physics.Camera

structure State where
  scroll : Int
  offset : Int
  deriving DecidableEq, Repr

/-- Read scroll as $12 + 256 × $65 and offset as signed $64. Put the stairs on the left. -/
def normalize (goal : Walk.Direction) (scroll offset : Int) : State :=
  match goal with
  | .left => ⟨scroll, offset⟩
  | .right => ⟨1536 - scroll, -offset⟩

def State.x (s : State) : Int := s.scroll + 128 - s.offset

theorem normalize_x (goal : Walk.Direction) (scroll offset : Int) :
    (normalize goal scroll offset).x =
      let x := scroll + 128 - offset
      match goal with
      | .left => x
      | .right => 1792 - x := by
  cases goal <;> simp only [normalize, State.x] <;> omega

/-- Thomas leaves screen center only when the camera reaches an end of the hall. -/
def State.legal (s : State) : Bool :=
  decide (64 ≤ s.scroll ∧ s.scroll ≤ 1536 ∧ -112 ≤ s.offset ∧ s.offset ≤ 112 ∧
    (0 < s.offset → s.scroll = 64) ∧ (s.offset < 0 → s.scroll = 1536))

theorem bounds {s : State} (h : s.legal) : 80 ≤ s.x ∧ s.x ≤ 1776 := by
  simp only [State.legal, decide_eq_true_eq] at h
  unfold State.x
  omega

/-- The projected coordinate determines both camera fields for legal states. -/
theorem recover {s : State} (h : s.legal) :
    s.scroll = max 64 (min 1536 (s.x - 128)) ∧ s.offset = s.scroll + 128 - s.x := by
  simp only [State.legal, decide_eq_true_eq] at h
  unfold State.x
  omega

private def closer (s : State) : State :=
  if s.offset ≠ 0 ∨ s.scroll = 64 then {s with offset := s.offset + 1}
  else {s with scroll := s.scroll - 1}

private theorem closer_eq {s : State} (h : s.legal) (room : s.offset ≠ 112) :
    (closer s).legal ∧ (closer s).x = s.x - 1 := by
  unfold closer
  split <;> simp only [State.legal, decide_eq_true_eq, State.x] at * <;> omega

/-- Move one pixel at a time. Reaching the edge consumes a pixel. Only another
attempt at that edge signals a crossing. -/
def advance (s : State) : Nat → State × Bool
  | 0 => (s, false)
  | n + 1 => if s.offset = 112 then (s, true) else advance (closer s) n

theorem advance_eq (n : Nat) {s : State} (h : s.legal) :
    (advance s n).1.legal ∧ (advance s n).1.x = max 80 (s.x - n) ∧
      ((advance s n).2 = true ↔ s.x - n < 80) := by
  induction n generalizing s with
  | zero =>
    have hx := bounds h
    simp only [advance, h, true_and, Bool.false_eq_true, false_iff]
    omega
  | succ n ih =>
    rw [advance]
    split
    · simp only [State.legal, decide_eq_true_eq, State.x, true_iff] at *
      omega
    next room =>
      obtain ⟨legal, position⟩ := closer_eq h room
      rw [show s.x - (↑(n + 1) : Int) = (closer s).x - n by omega]
      exact ih legal

/-- Swap the two ends of the normalized hall to reuse the same camera rule. -/
def State.reverse (s : State) : State := ⟨64 + 1536 - s.scroll, -s.offset⟩

private theorem reverse_legal {s : State} (h : s.legal) : s.reverse.legal := by
  simp only [State.legal, decide_eq_true_eq] at h
  simp only [State.reverse, State.legal]
  apply decide_eq_true
  omega

private theorem reverse_x (s : State) : s.reverse.x = 80 + 1776 - s.x := by
  simp only [State.reverse, State.x]
  omega

/-- Negative displacement goes toward the stairs. The other end has no exit. -/
def step (s : State) (dx : Int) : State × Bool :=
  if dx < 0 then advance s dx.natAbs
  else ((advance s.reverse dx.natAbs).1.reverse, false)

theorem step_eq (dx : Int) {s : State} (h : s.legal) :
    (step s dx).1.legal ∧ (step s dx).1.x = max 80 (min 1776 (s.x + dx)) ∧
      ((step s dx).2 = true ↔ s.x + dx < 80) := by
  have hx := bounds h
  unfold step
  split
  · have next := advance_eq dx.natAbs h
    rw [Int.min_eq_right (by omega : s.x + dx ≤ 1776),
        show s.x + dx = s.x - dx.natAbs by omega]
    exact next
  · have next := advance_eq dx.natAbs (reverse_legal h)
    refine ⟨reverse_legal next.1, ?_⟩
    simp only [reverse_x, Bool.false_eq_true, false_iff] at next ⊢
    omega

/-- Start one pixel from the stair edge, after reflecting rightward floors.
Assume the walk is permitted. Only a carry can trigger the stairs now. -/
theorem last_pixel (fraction : UInt8) :
    let pixels := (Walk.advance fraction).2
    (step ⟨64, 111⟩ (-(pixels : Int))).2 = true ↔ 224 ≤ fraction := by
  have legal : (State.mk 64 111).legal := by decide
  have speed := (Prod.mk.injEq ..).mp (Walk.advance_eq fraction)
  dsimp only
  rw [(step_eq _ legal).2.2]
  simp only [State.x, UInt8.le_iff_toNat_le, UInt8.toNat_ofNat, Nat.reducePow, Nat.reduceMod]
  omega

theorem controls :
    normalize .right 1472 (-112) = ⟨64, 112⟩ ∧ step ⟨900, 0⟩ (-1) = (⟨899, 0⟩, false) ∧
    step ⟨64, 112⟩ (-1) = (⟨64, 112⟩, true) ∧
    step ⟨65, 0⟩ (-2) = (⟨64, 1⟩, false) ∧ step ⟨64, 1⟩ 2 = (⟨65, 0⟩, false) ∧
    step ⟨64, 111⟩ (-1) = (⟨64, 112⟩, false) ∧ step ⟨64, 111⟩ (-2) = (⟨64, 112⟩, true) ∧
    step ⟨64, 112⟩ 0 = (⟨64, 112⟩, false) ∧ step ⟨1536, -112⟩ 1 = (⟨1536, -112⟩, false) ∧
    (State.mk 65 1).legal = false := by decide

end Lemurs.NES.Games.KungFu.Physics.Camera
