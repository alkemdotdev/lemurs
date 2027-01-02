import Lemurs.NES.Games.KungFu.Route.Loss
import Lemurs.NES.Games.KungFu.Physics.Jump

/-! The walk request is a one-frame pipeline. During ordinary play $87D2 consumes
the pending request *before* $87DD can call the input handler. We assume the
two intervening calls preserve the dispatch decision, no other routine starts
a walk, and no other displacement or mode change interrupts the two updates.
The model allows a new direction on every dispatch, including a jump that
recovers the previous direction at $A509. -/

namespace Lemurs.NES.Games.KungFu.Route.Freeze
open Physics Physics.Walk

/-- Observations just before $87B5. A pending redraw can inhibit input even
when the action and pose match. -/
structure Gate where
  savedAction : UInt8  -- $036F
  savedPose : UInt8    -- $036E
  action : UInt8       -- $69
  pose : UInt8         -- $68
  changed : UInt8      -- $038F

def Gate.allowed (g : Gate) : Bool :=
  Jump.dispatch g.savedAction g.savedPose g.action g.pose g.changed

/-- Permit an arbitrary replacement at input dispatch. Other causes of
cancellation, such as a grab, can still clear the request. -/
def save (g : Gate) (prior request : Option Direction) (cancel : Bool) : Option Direction :=
  if cancel then none else if g.allowed then request else prior

def walk (p : Walker) (prior : Option Direction) (actors : Fin 6 → Actor) : Walker :=
  move p (permitted prior actors)

structure Updates where
  first : Fin 6 → Actor
  second : Fin 6 → Actor
  request : Option Direction
  cancel : Bool

/-- The second input cannot affect either displacement. -/
def pair (p : Walker) (prior : Option Direction) (g : Gate) (u : Updates) : Walker :=
  walk (walk p prior u.first) (save g prior u.request u.cancel) u.second

theorem two_stops (p : Walker) (g : Gate) (u : Updates)
    (blocked : g.savedAction ≠ g.action ∨ g.changed ≠ 0) :
    walk p none u.first = p ∧ save g none u.request u.cancel = none ∧
      pair p none g u = p := by
  have skip : ¬g.allowed = true := by
    rw [Gate.allowed, Jump.dispatch_iff]
    exact fun ⟨a, _, f⟩ => blocked.elim (· a) (· f)
  simp [pair, walk, save, skip, permitted, move, Walk.step]

/-- The entrance script writes zero input ($8726), then queues the job
that erases READY ($874F). The job number replaces the saved pair ($A8F9).
The current action records floor direction ($85AB). Check the empty walk
and these bytes one picture *before* READY vanishes. -/
def start (goal : Direction) : Gate :=
  ⟨16, 16, if goal == .left then 0 else 1, 0, 0⟩

/-- The first update removes READY and starts the clock at zero. Only the
second stationary update costs a frame on that clock. -/
theorem cold_crossing {goal : Direction} {remaining : Nat} (u : Updates)
    (later : Crosses goal (pair (entrance goal) none (start goal) u) remaining) :
    1409 ≤ remaining + 1 := by
  have idle := two_stops (entrance goal) (start goal) u (by cases goal <;> decide)
  rw [idle.2.2] at later
  exact Nat.succ_le_succ (hall_minimum later)

/-- Landing clears the request ($A8D9). On a normal redraw the saved
action still has the jump bit. If a queued job overwrote that action,
we require the inhibit byte instead. -/
def Landed (g : Gate) : Prop :=
  g.action &&& 4 = 0 ∧ (g.savedAction &&& 4 ≠ 0 ∨ g.changed ≠ 0)

theorem landing (p : Walker) (g : Gate) (u : Updates) (h : Landed g) :
    walk p none u.first = p ∧ pair p none g u = p := by
  have blocked : g.savedAction ≠ g.action ∨ g.changed ≠ 0 := by
    rcases h.2 with air | inhibit
    · exact .inl fun eq => air (eq ▸ h.1)
    · exact .inr inhibit
  have idle := two_stops p g u blocked
  exact ⟨idle.1, idle.2.2⟩

/-- Consume the one stopped update after READY. The stationary update that
erases READY happens before timing starts and does not enter this cost. -/
theorem cold_cost {goal : Direction} {n cost : Nat} (u : Updates)
    (later : Loss.Crossing goal (pair (entrance goal) none (start goal) u) n cost) :
    Loss.Crossing goal (entrance goal) (1 + n) (288 + cost) := by
  have idle := two_stops (entrance goal) (start goal) u (by cases goal <;> decide)
  rw [idle.2.2] at later
  exact Loss.Crossing.segment (ticks := 1) (cost := 288) (by omega) later

/-- Consume the two updates after landing once, even if a hit or an enemy
also blocks one of them. The landing frame itself can still make progress. -/
theorem landing_cost {goal : Direction} {p : Walker} {g : Gate} {n cost : Nat}
    (u : Updates) (h : Landed g)
    (later : Loss.Crossing goal (pair p none g u) n cost) :
    Loss.Crossing goal p (2 + n) (576 + cost) := by
  rw [(landing p g u h).2] at later
  exact Loss.Crossing.segment (ticks := 2) (cost := 576) (by omega) later

theorem after_landing {goal : Direction} {remaining : Nat} {p : Walker}
    {g : Gate} (u : Updates) (h : Landed g)
    (later : Crosses goal (pair p none g u) remaining) :
    2 + framesLeft goal p ≤ 2 + remaining := by
  rw [(landing p g u h).2] at later
  exact Nat.add_le_add_left (admissible later) 2

/-- On frame 12,976 of the 3:30.287 clear, landing leaves x = 242 px
and a fraction of 32. The next two updates cannot advance Thomas. -/
def lastPosition : Walker := ⟨242, 32⟩
def lastGate : Gate := ⟨4, 0, 0, 2, 0⟩

theorem last_landing {remaining : Nat} (u : Updates)
    (later : Crosses .left (pair lastPosition none lastGate u) remaining) :
    13123 ≤ 12976 + 2 + remaining := by
  have h := after_landing u (by unfold Landed; decide : Landed lastGate) later
  rw [show framesLeft .left lastPosition = 145 by decide] at h
  omega

/-- With the same landing state, start on frame 487 and two pictures
from stairs to the visible exit, a sub-3:30 run needs an earlier landing. -/
theorem last_landing_cut {frame remaining : Nat} (u : Updates)
    (later : Crosses .left (pair lastPosition none lastGate u) remaining)
    (finish : under330 (frame + 2 + remaining + 2 - 487)) :
    frame ≤ 12958 := by
  have bound := last_landing u later
  rw [target] at finish
  omega

/-- A direct walk uses the entire allowance, including on a carry. -/
private theorem forward (goal : Direction) (p : Walker) :
    distance goal p - distance goal (move p (some goal)) = 288 := by
  have h := Loss.walking goal p goal
  simp only [Loss.lost, ↓reduceIte] at h
  have cap := speed_limit goal p (some goal)
  omega

/-- Without blockers, walking straight reaches the relaxed exit in exactly
the rounded-up number of frames. This constructs a path in Crosses only. -/
theorem clear_path {goal : Direction} {p : Walker} {n : Nat}
    (far : 0 < distance goal p) (enough : framesLeft goal p = n) :
    Crosses goal p n := by
  induction n generalizing p with
  | zero => unfold framesLeft at enough; omega
  | succ n ih =>
    cases n with
    | zero => apply Crosses.exit; unfold framesLeft at enough; omega
    | succ m =>
      apply walk_step (m := some goal)
      have h := forward goal p
      unfold framesLeft at enough
      apply ih
      · omega
      · unfold framesLeft; omega

/-- An exact test for the relaxed final walk. Start on frame 487 and keep
two pictures between the stairs and the visible exit. The backward direction
constructs a path with no blockers, not a legal controller recording. -/
theorem landing_frontier (frame : Nat) (p : Walker) (g : Gate) (u : Updates)
    (inside : 80 ≤ p.x) (h : Landed g) :
    (∃ n, Crosses .left (pair p none g u) n ∧ under330 (frame + 2 + n + 2 - 487)) ↔
      frame + 2 + framesLeft .left p + 2 ≤ 13107 := by
  rw [(landing p g u h).2]
  constructor
  · rintro ⟨n, route, finish⟩
    have lower := admissible route
    rw [target] at finish
    omega
  · intro time
    have far : 0 < distance .left p := by
      have hf := p.fraction.toNat_lt
      simp only [distance, toward]
      omega
    exact ⟨_, clear_path far rfl, (target _).2 (by omega)⟩

/-- At the recorded landing time the 127 remaining walk updates permit
x = 222 px only with at least 32 in the fraction. From x = 223 px no
fraction works. A different landing time changes this cutoff. -/
theorem landing_position (p : Walker) (g : Gate) (u : Updates)
    (inside : 80 ≤ p.x) (h : Landed g) :
    (∃ n, Crosses .left (pair p none g u) n ∧ under330 (12976 + 2 + n + 2 - 487)) ↔
      p.x < 222 ∨ (p.x = 222 ∧ 32 ≤ p.fraction.toNat) := by
  rw [landing_frontier 12976 p g u inside h]
  have hf := p.fraction.toNat_lt
  simp only [framesLeft, distance, toward]
  omega

/-- At that position all 145 remaining steps can be taken at the speed limit
in the relaxed model, and the recorded clock uses exactly that many. -/
theorem last_landing_tight (u : Updates) :
    Crosses .left (pair lastPosition none lastGate u) 145 ∧
      12976 + 2 + 145 = 13123 := by
  rw [(landing lastPosition lastGate u (by unfold Landed; decide)).2]
  exact ⟨clear_path (by decide) (by decide), rfl⟩

/-- Match the saved action and pose to a standing Thomas. With six empty
slots and Left available, Thomas moves on the second update. An already saved
Left request even moves on the first update despite the skipped handler. -/
theorem controls :
    let empty := fun _ : Fin 6 => Actor.mk 0 false 0
    let u := Updates.mk empty empty (some .left) false
    let standing := { lastGate with savedAction := 0, savedPose := 2 }
    (pair lastPosition none lastGate u).x = 242 ∧
    (pair lastPosition none standing u).x = 241 ∧
    (walk lastPosition (some .left) empty).x = 241 ∧
    framesLeft .left ⟨222, 31⟩ = 128 ∧ framesLeft .left ⟨222, 32⟩ = 127 ∧
    framesLeft .left ⟨223, 255⟩ = 128 := by decide

end Lemurs.NES.Games.KungFu.Route.Freeze
