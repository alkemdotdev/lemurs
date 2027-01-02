import Lemurs.NES.Games.KungFu.Route.Loss
import Lemurs.NES.Games.KungFu.Physics.Geometry

/-! Local movement costs during the Mr. X fight. Each interval starts after
the hit frame's walk and ends after the last walk it can constrain. -/
namespace Lemurs.NES.Games.KungFu.Route.MrX
open Physics.Walk

/-- The signed distance to Mr. X's 18 px stop line, in 256ths of a pixel.
A positive value permits walking left if the other slots allow it. -/
def room (boss : Int) (p : Walker) : Int :=
  256 * (p.x - boss - 18) - p.fraction.toNat

/-- Slot 5 has kind 7. Other actors and the pad can still stop a legal move.
Allow arbitrary idle and rightward steps, even during a jump. -/
def allowed (boss : Int) (p : Walker) (motion : Option Direction) : Prop :=
  motion = some .left → ¬(boss < p.x ∧ p.x - boss ≤ 18)

theorem geometry (player boss : UInt16) (f : UInt8) :
    allowed boss.toNat ⟨player.toNat, f⟩ (some .left) ↔
      Physics.Geometry.blocks .left player boss 7 = false := by
  simp [allowed, Physics.Geometry.blocks, show limit 7 = 18 by decide, UInt16.lt_iff_toNat_lt]
  omega

/-- Mr. X holds the same world coordinate *before* each of these scans.
The retreat on the last update comes after its walk, at $D42A. -/
inductive Held (boss : Int) : Walker → Walker → Nat → Prop where
  | start (p) : Held boss p p 0
  | step {p q n m} (earlier : Held boss p q n) (ok : allowed boss q m) :
      Held boss p (move q m) (n + 1)

/-- Each moving step adds 32 to the fraction. Every pixel moved right
instead of left takes 512 units off the forward progress. -/
private theorem movement (p : Walker) (m : Option Direction) :
    ∃ steps back : Nat, steps ≤ 1 ∧
      distance .left p - distance .left (move p m) =
        288 * (steps : Int) - 512 * (back : Int) := by
  have h := advance_eq p.fraction
  simp only [Prod.mk.injEq] at h
  match m with
  | none =>
    exact ⟨0, 0, by decide, by simp [move, step]⟩
  | some .left =>
    refine ⟨1, 0, by decide, ?_⟩
    simp [distance, toward, move, step]
    omega
  | some .right =>
    refine ⟨1, (advance p.fraction).2, by decide, ?_⟩
    simp [distance, toward, move, step]
    omega

private theorem lattice {boss : Int} {p q : Walker} {n : Nat} (path : Held boss p q n) :
    ∃ steps back : Nat, steps ≤ n ∧
      distance .left p - distance .left q = 288 * (steps : Int) - 512 * (back : Int) := by
  induction path with
  | start => exact ⟨0, 0, by decide, by simp⟩
  | @step q n m _ _ ih =>
    obtain ⟨a, b, _, _⟩ := ih
    obtain ⟨c, d, _, _⟩ := movement q m
    exact ⟨a + c, b + d, by omega, by omega⟩

/-- A leftward step starts strictly outside the stop line. It can overrun
that line by at most 287 units, even when the carried step moves 2 px.
If the initial gap was already smaller, Thomas can keep that position. -/
theorem barrier {boss : Int} {p q : Walker} {n : Nat}
    (ahead : boss < p.x) (path : Held boss p q n) :
    boss < q.x ∧ min (room boss p) (-287) ≤ room boss q := by
  induction path with
  | start => exact ⟨ahead, by omega⟩
  | @step q n m _ ok ih =>
    obtain ⟨ahead', prior⟩ := ih
    have hf := q.fraction.toNat_lt
    have speed := speed_limit .left q m
    have h := advance_eq q.fraction
    simp only [Prod.mk.injEq] at h
    cases m with
    | none => simpa [move, step] using And.intro ahead' prior
    | some dir =>
      cases dir with
      | left =>
        have outside := ok rfl
        simp only [distance, toward] at speed
        unfold room at prior ⊢
        omega
      | right =>
        unfold room at prior ⊢
        simp [move, step]
        omega

/-- A nonlethal hit ($0495) selects phase 7 on the following update,
loading 7 into $30 at $D307. The timer ticks *before* each later handler.
The movement scan precedes the handler, including on the retreat update. -/
def hitTimer : Nat → Nat
  | 0 => 0
  | 1 => 7
  | n + 2 => hitTimer (n + 1) - 1

theorem countdown :
    (∀ i : Fin 7, 0 < hitTimer (i.val + 1)) ∧ hitTimer 8 = 0 := by decide

theorem near_iff (boss : Int) (p : Walker) :
    room boss p ≤ 928 ↔ p.x - boss ≤ 21 ∨
      (p.x - boss = 22 ∧ 96 ≤ p.fraction.toNat) := by
  have hf := p.fraction.toNat_lt
  unfold room
  omega

/-- From any first-hit gap of 1–21 px, or 22 px with fraction ≥ 96,
an ordinary 8-update hit reaction loses at least 4 full steps.
This does not require Thomas to keep holding Left. -/
theorem reaction {boss : Int} {p q : Walker} (ahead : boss < p.x)
    (near : room boss p ≤ 928) (path : Held boss p q 8) :
    288 * (8 : Int) - (distance .left p - distance .left q) ≥ 288 * 4 := by
  have h := (barrier ahead path).2
  obtain ⟨steps, back, count, travel⟩ := lattice path
  unfold room at near h
  simp only [distance, toward] at travel ⊢
  omega

theorem charge_reaction {boss : Int} {p q : Walker} {n rest : Nat}
    (ahead : boss < p.x) (near : room boss p ≤ 928) (path : Held boss p q 8)
    (later : Loss.Crossing .left q n rest) :
    Loss.Crossing .left p (8 + n) (288 * 4 + rest) := by
  have spent := reaction ahead near path
  exact Loss.Crossing.segment (by omega) later

private def checkSteps (boss : Int) (p : Walker) : List (Option Direction) → Walker → Prop
  | [], q => p.x = q.x ∧ p.fraction = q.fraction
  | m :: ms, q => allowed boss p m ∧ checkSteps boss (move p m) ms q

private theorem checked {boss : Int} {p q : Walker} {n : Nat} (h : Held boss p q n)
    (ms : List (Option Direction)) (r : Walker) (valid : checkSteps boss q ms r) :
    Held boss p r (n + ms.length) := by
  induction ms generalizing q n with
  | nil =>
    simp only [checkSteps] at valid
    have eq : q = r := by cases q; cases r; simp_all
    subst r
    exact h
  | cons m ms ih =>
    simp only [checkSteps] at valid
    simpa [Nat.add_assoc, Nat.add_comm, Nat.add_left_comm] using
      ih (h.step valid.1) valid.2

/-- In the recorded first reaction, four left steps followed by four stops
attain this bound. In the relaxed model a different starting fraction and
one reverse step can move 64 extra units. These are steps, not pad samples. -/
theorem reaction_controls :
    Held 263 ⟨285, 96⟩ ⟨281, 224⟩ 8 ∧
    distance .left ⟨285, 96⟩ - distance .left ⟨281, 224⟩ = 1152 ∧
    Held 263 ⟨285, 64⟩ ⟨280, 0⟩ 8 ∧
    distance .left ⟨285, 64⟩ - distance .left ⟨280, 0⟩ = 1216 := by
  let l := some Direction.left
  refine ⟨checked (Held.start _) [l, l, l, l, none, none, none, none] _ ?_, by decide,
    checked (Held.start _) [none, none, l, l, l, l, some .right, l] _ ?_, by decide⟩
  all_goals simp only [l, checkSteps, allowed]; decide

/-- Grounded hit, $A847–$A86A. The handler clears $67 and sets $23 to 10.
Each unfrozen update decrements the timer, walks, then checks input.
After the lock, grant any next motion, even when a pose change would
suppress it. Assume no other displacement or write restarting movement. -/
structure Recovery where
  player : Walker
  lock : Nat
  saved : Option Direction

def recover (s : Recovery) (request : Option Direction) : Recovery :=
  let timer := s.lock - 1
  ⟨move s.player s.saved, timer, if timer = 0 then request else s.saved⟩

def afterHit (p : Walker) (requests : Nat → Option Direction) : Nat → Recovery
  | 0 => ⟨p, 10, none⟩
  | n + 1 => recover (afterHit p requests n) (requests n)

/-- On update 10, even a successful input comes after that update's walk. -/
theorem recovery (p : Walker) (requests : Nat → Option Direction) (n : Nat) (h : n ≤ 10) :
    let r := afterHit p requests n
    r.player = p ∧ r.lock = 10 - n ∧ (n < 10 → r.saved = none) := by
  induction n with
  | zero => simp [afterHit]
  | succ n ih =>
    obtain ⟨still, timer, saved⟩ := ih (by omega)
    simp only [afterHit, recover, still, timer, saved (by omega), move, step]
    simp
    omega

theorem recovery_cost (p : Walker) (requests : Nat → Option Direction) :
    288 * (10 : Int) -
      (distance .left p - distance .left (afterHit p requests 10).player) = 288 * 10 := by
  rw [(recovery p requests 10 (by decide)).1]
  omega

theorem charge_recovery (p : Walker) (requests : Nat → Option Direction) {n rest : Nat}
    (later : Loss.Crossing .left (afterHit p requests 10).player n rest) :
    Loss.Crossing .left p (10 + n) (288 * 10 + rest) := by
  have spent := recovery_cost p requests
  exact Loss.Crossing.segment (by omega) later

/-- Frame 12,932 in the 3:30.287 run. The uncharged walk just meets the
deadline. If the exit follows at least ten ordinary recovery updates and
a crossing, the first clear picture is too late even with free passage. -/
theorem deadline (requests : Nat → Option Direction) (n : Nat)
    (remaining : Crosses .left (afterHit ⟨274, 160⟩ requests 10).player n) :
    12932 + framesLeft .left ⟨274, 160⟩ + 2 = 13107 ∧
    13117 ≤ 12932 + 10 + n + 2 ∧ ¬under330 (12932 + 10 + n + 2 - 487) := by
  have bound := Loss.capacity (charge_recovery _ requests (Loss.free remaining))
  have dist : distance .left ⟨274, 160⟩ = 49760 := by decide
  rw [dist] at bound
  refine ⟨by decide, ?_⟩
  rw [target]
  omega

end Lemurs.NES.Games.KungFu.Route.MrX
