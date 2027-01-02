import Lemurs.NES.Games.KungFu.Physics.StairGate
import Lemurs.NES.Games.KungFu.Physics.DoubleTrack

/-! At the last $D9E7 compare, which body keeps the live Wizard slot?
Positions below are **rightward** world pixels. The screen bytes must
describe the same ordered pair of world coordinates used by $D9BF.
The statements describe the coordinate test, not arbitrary reachable
states of the US game. -/
namespace Lemurs.NES.Games.KungFu.Physics.DoubleExit

open StairGate

/-- Last pair of world positions. Slot 5 may be either member. -/
structure Bodies where
  rear : Int
  front : Int
  deriving DecidableEq, Repr

/-- Below one page of separation the two low bytes cannot tie, so
the result is independent of how the previous comparison assigned them. -/
def keeps (b : Bodies) (scroll : Int) (swapped : Bool) : Int :=
  if swapped then retained scroll b.front b.rear
  else retained scroll b.rear b.front

/-- Either the trailing actor passes the left edge, or the leading one
passes the right edge. In both cases the comparison favors the rear. -/
def wraps (b : Bodies) (player : Int) : Prop :=
  (b.rear < 1472 ∧ b.rear + 129 ≤ player) ∨ player + 128 ≤ b.front

/-- The camera on floor 4 centers Thomas until scroll reaches 1472.
Given two bodies less than a screen apart, the *last* comparison alone
decides the slot left alive, even if they have already exchanged places. -/
theorem keeps_rear_iff (b : Bodies) (player scroll offset : Int) (swapped : Bool)
    (legal : (Camera.normalize .right scroll offset).legal)
    (position : scroll + 128 - offset = player)
    (hall : 1024 ≤ player) (cap : b.front ≤ 1680)
    (behind : b.rear < player) (ahead : player < b.front)
    (width : b.front - b.rear < 256) :
    keeps b scroll swapped = b.rear ↔ wraps b player := by
  have c := Camera.recover legal
  simp only [Camera.normalize, Camera.State.x] at c
  have h : scroll = min 1472 (player - 128) := by omega
  unfold keeps wraps
  cases swapped <;> simp only [Bool.false_eq_true, ↓reduceIte, retained] <;>
    split <;> omega

/-- An immediate bound, before using any walk or timer assumptions. -/
theorem narrow_pair (b : Bodies) (player : Int)
    (behind : b.rear + 12 ≤ player) (ahead : player + 12 ≤ b.front)
    (width : b.front - b.rear < 140) :
    ¬ wraps b player := by
  unfold wraps
  omega

/-- Walk checks during a frozen pair. An ordinary input can wait or walk
in either direction, but not toward a blocking body within 13 px.
Use Walk.step so rejected attempts preserve the fraction. -/
inductive Path (b : Bodies) (start : Route.Walker) : Nat → Route.Walker → Prop where
  | begin : Path b start 0 start
  | step {n : Nat} {p : Route.Walker} (prev : Path b start n p)
      (motion : Option Walk.Direction)
      (left : motion = some .left → p.x - b.rear > 13)
      (right : motion = some .right → b.front - p.x > 13) :
      Path b start (n+1) (Route.move p motion)

/-- For each slot, the ordinary stored-distance rule has the exact
guards used above. The direction comes from the previous update. -/
theorem checks (s : Scan) (i j : Fin 6)
    (right : s.player < s.actor i)
    (left : s.actor j < s.player)
    (types : (s.kind i = 6 ∨ s.kind i = 8) ∧ (s.kind j = 6 ∨ s.kind j = 8)) :
    (s.motion = some .left → s.player.toNat - (s.actor j).toNat > 13) ∧
    (s.motion = some .right → (s.actor i).toNat - s.player.toNat > 13) := by
  have limit : ∀ k : UInt8, k = 6 ∨ k = 8 → Walk.limit k = 13 := by
    rintro k (rfl | rfl) <;> decide
  have clear (d : Walk.Direction) (k : Fin 6) (h : s.motion = some d) :
      Geometry.blocks d s.player (s.actor k) (s.kind k) ≠ true := by
    simp only [Scan.motion, Geometry.permitted, Option.filter_eq_some_iff, Bool.not_eq_true',
      ← Bool.not_eq_true, List.any_eq_true, List.mem_finRange, true_and, not_exists] at h
    exact h.2 k
  constructor
  · intro step
    have h := clear .left j step
    simp [Geometry.blocks, left, limit _ types.2] at h
    omega
  · intro step
    have h := clear .right i step
    simp [Geometry.blocks, right, limit _ types.1] at h
    omega

/-- A 2 px carry can bring either gap from 14 px to 12 px. After that
the scan refuses further inward steps. Each admitted walk contributes
at most 288 units to displacement when measured in 256ths of a pixel. -/
theorem margins {b : Bodies} {start p : Route.Walker} {n : Nat} (path : Path b start n p)
    (rear : b.rear + 12 ≤ start.x) (front : start.x + 12 ≤ b.front) :
    b.rear + 12 ≤ p.x ∧ p.x + 12 ≤ b.front ∧
    256 * (start.x - p.x) + p.fraction.toNat ≤ 288 * (n : Int) + start.fraction.toNat ∧
    256 * (p.x - start.x) + p.fraction.toNat ≤ 288 * (n : Int) + start.fraction.toNat := by
  induction path with
  | begin => simp [rear, front]
  | @step n q prev m left right ih =>
    have a := Walk.advance_eq q.fraction
    have h := q.fraction.toNat_lt
    simp only [Prod.mk.injEq] at a
    rcases m with _ | (_ | _) <;>
      simp [Route.move, Walk.step] at * <;> omega


/-- The same gate preserves a 12 px buffer even through direction
changes. With no forced displacement, the leader lies at or before
1,680 px so every player coordinate is at most 1,668 px. -/
theorem at_least_44_short {b : Bodies} {start p : Route.Walker} {n : Nat}
    (path : Path b start n p) (rear : b.rear + 12 ≤ start.x)
    (front : start.x + 12 ≤ b.front) (cap : b.front ≤ 1680) : 44 ≤ 1712 - p.x := by
  have := margins path rear front
  omega

/-- $D1CB can reuse a positive result from $DA1F. Each approach below
models walking while the Wizard stays stationary through one cast.
The screen player and Wizard differ by at most 64 px when sampled. -/
inductive Cast (start : Route.Walker) : Nat → Route.Walker → Prop where
  | begin : Cast start 0 start
  | step {n : Nat} {p : Route.Walker} (prev : Cast start n p)
      (motion : Option Walk.Direction) : Cast start (n+1) (Route.move p motion)

theorem cast_distance {start p : Route.Walker} {n : Nat} (path : Cast start n p) :
    256 * (start.x - p.x) + p.fraction.toNat ≤ 288 * (n : Int) + start.fraction.toNat ∧
    256 * (p.x - start.x) + p.fraction.toNat ≤ 288 * (n : Int) + start.fraction.toNat := by
  induction path with
  | begin => simp
  | @step n q prev m ih =>
    have a := Walk.advance_eq q.fraction
    have h := q.fraction.toNat_lt
    simp only [Prod.mk.injEq] at a
    rcases m with _ | (_ | _) <;> simp [Route.move, Walk.step] at * <;> omega

/-- The largest possible displacement during a single 32-update cast
is 36 px. An initially visible Wizard 64 px away may now be 100 px away. -/
theorem stale_range {start p : Route.Walker} {n : Nat} (path : Cast start n p)
    (duration : n ≤ 32) (wizard : Int) (near : -64 ≤ wizard - start.x ∧ wizard - start.x ≤ 64) :
    -100 ≤ wizard - p.x ∧ wizard - p.x ≤ 100 := by
  have := cast_distance path
  have := start.fraction.toNat_lt
  omega

/-- Body positions are held after the first $D9E7 comparison. On the
recorded schedule there are 31 comparisons. The last one reads the preceding update’s
screen positions, after at most 29 more walks from the first placement.
If a body vanishes early or moves independently, this bound does not apply. -/
theorem escape_budget {b : Bodies} {start p : Route.Walker} {n : Nat}
    (path : Path b start n p) (duration : n ≤ 29)
    (rear : b.rear + 12 ≤ start.x) (front : start.x + 12 ≤ b.front)
    (escape : wraps b p.x) :
    (b.rear < 1472 ∧ 96 ≤ start.x - b.rear ∧ 141 ≤ b.front - b.rear) ∨
    (95 ≤ b.front - start.x ∧ 140 ≤ b.front - b.rear) := by
  have := margins path rear front
  have := start.fraction.toNat_lt
  unfold wraps at escape
  omega

/-- If the leading copy tracks Thomas on the first dismissal frame,
a small tracking offset cannot go off the right side. At exactly 95,
all 29 ordinary moves and a sufficiently large initial fraction are
necessary for the extra pixel of displacement. -/
theorem last_carry {b : Bodies} {start p : Route.Walker} {n offset : Nat}
    (path : Path b start n p) (duration : n ≤ 29)
    (rear : b.rear + 12 ≤ start.x) (front : start.x + 12 ≤ b.front)
    (hall : 1024 ≤ start.x) (endX : start.x ≤ 1668)
    (track : b.front = DoubleTrack.follow start.x offset 0)
    (small : offset ≤ 95) (offscreen : p.x + 128 ≤ b.front) :
    offset = 95 ∧ n = 29 ∧ 96 ≤ start.fraction.toNat ∧
    p.x + 33 = start.x ∧ start.x ≤ 1585 ∧ 140 ≤ b.front - b.rear := by
  rw [DoubleTrack.follow_front _ _ hall endX (by omega)] at track
  have := margins path rear front
  have := start.fraction.toNat_lt
  omega

/-- The 40 px tracking experiment has no way to wrap at dismissal.
If the same body stays in front all the way to the last comparison,
it remains in front whichever slot held it on the previous update. -/
theorem ordinary_dismissal {b : Bodies} {start p : Route.Walker} {n : Nat}
    (path : Path b start n p) (rear : b.rear + 12 ≤ start.x)
    (front : start.x + 12 ≤ b.front) (width : b.front - b.rear < 140)
    (scroll offset : Int) (swapped : Bool)
    (legal : (Camera.normalize .right scroll offset).legal)
    (position : scroll + 128 - offset = p.x)
    (hall : 1024 ≤ p.x) (cap : b.front ≤ 1680) :
    keeps b scroll swapped = b.front := by
  have h := margins path rear front
  have notRear := mt (keeps_rear_iff b p.x scroll offset swapped legal position hall cap
    (by omega) (by omega) (by omega)).mp (narrow_pair b p.x h.1 h.2.1 width)
  unfold keeps retained at *
  cases swapped <;> simp only [Bool.false_eq_true, ↓reduceIte] at notRear ⊢ <;>
    split <;> grind

/-- Reproduce both recorded comparisons from inputs left through frame
10,023, then neutral through 11,463. The second control turns left after
11,747. Both survivors stay ahead. -/
theorem recorded :
    keeps ⟨1603,1680⟩ 1472 false = 1680 ∧
    keeps ⟨1603,1680⟩ 1472 true = 1680 ∧
    keeps ⟨1279,1352⟩ 1164 true = 1352 ∧
    keeps ⟨1279,1352⟩ 1164 false = 1352 := by decide


/-- The screen-room test at $DA10 and a fresh low distance below 64
place an approaching Wizard at most 64 px ahead. The two samples can
differ by a full cast before $D206 copies the current distance byte.
This statement excludes a reset of the cast timer without a range check. -/
theorem summon_offset (old player wizard : UInt16) (scroll : Int)
    (ahead : old < wizard) (visible : (wizard.toNat : Int) < scroll + 256)
    (onScreen : scroll ≤ old.toNat)
    (inside : (Geometry.stored old wizard).toUInt8.toNat < 64)
    (f g : UInt8) (n : Nat) (duration : n ≤ 32)
    (cast : Cast ⟨old.toNat, f⟩ n ⟨player.toNat, g⟩)
    (guarded : player.toNat + 12 ≤ wizard.toNat) :
    let d := (Geometry.stored player wizard).toUInt8.toNat
    11 ≤ d ∧ d ≤ 99 ∧ (95 ≤ d ↔ player.toNat + 96 ≤ wizard.toNat) := by
  have gap := DoubleTrack.cached_gap old wizard ahead (by omega)
  have h := UInt16.lt_iff_toNat_lt.mp ahead
  have dist := stale_range cast duration wizard.toNat (by dsimp; omega)
  dsimp only at dist
  exact DoubleTrack.cached_limits player wizard guarded (by omega)

/-- Uninterrupted leftward steps starting just after $D2A3 placed
the double for the last time, on frame 11,803 of the swap recording. -/
def leftward (start : Route.Walker) (n : Nat) : Route.Walker :=
  ⟨start.x - (Walk.run start.fraction n).2, (Walk.run start.fraction n).1⟩

/-- Both attacks on the barrier take 30 left steps during the remaining
comparisons. With a rear figure at 1,121 px none can be stopped by it. -/
theorem edge_path (n : Nat) (window : n ≤ 30) (x : Int) (position : 1182 ≤ x)
    (f : UInt8) :
    Path ⟨1121,x + 95⟩ ⟨x,f⟩ n (leftward ⟨x,f⟩ n) := by
  induction n with
  | zero => simp [leftward, Walk.run]; exact Path.begin
  | succ n ih =>
    have prior := ih (by omega)
    have allowed : (leftward ⟨x,f⟩ n).x - 1121 > 13 := by
      have walk := Walk.magnitude_bound f n
      dsimp only [leftward]
      omega
    have step := Path.step prior (some .left) (fun _ => allowed) (by simp)
    have advance :
        leftward ⟨x,f⟩ (n+1) = Route.move (leftward ⟨x,f⟩ n) (some .left) := by
      simp [leftward, Route.move, Walk.step, Walk.run]
      omega
    rw [advance]
    exact step

/-- The last comparison reads the previous frame, after 29 walks.
Center Thomas, project the leading figure, take the low byte and
compare. On this path the Wizard was in front after the first swap. -/
def decision (start : Route.Walker) (n : Nat) : Nat × Int × Int :=
  let scroll := (leftward start n).x - 128
  let lead := DoubleTrack.follow start.x 95 0
  ((lead - scroll) % 256 |>.toNat, (1121 - scroll) % 256, keeps ⟨1121,lead⟩ scroll true)

/-- Frame 11,798 decides between 96 and 64 at first placement.
The first two lines are the actual decisions at $D9E7 on frame 11,833.
The third shows why a checker using the *current* camera would wrongly
predict a second success, even in the one-frame-later control. -/
theorem edge_switch :
    decision ⟨1182,96⟩ 29 = (0,100,1121) ∧
    decision ⟨1183,64⟩ 29 = (255,98,1278) ∧
    decision ⟨1183,64⟩ 30 = (1,100,1121) ∧
    (leftward ⟨1182,96⟩ 30).x = 1148 ∧
    (leftward ⟨1182,96⟩ 30).fraction = 32 := by
  have x (p : Int) (f : UInt8) (n : Nat) :
      (leftward ⟨p,f⟩ n).x = p - ((n + (f.toNat + 32 * n) / 256 : Nat) : Int) :=
    congrArg (fun z : Nat => p - z) ((Prod.mk.injEq ..).mp (Walk.run_formula f n)).2
  have frac := ((Prod.mk.injEq ..).mp (Walk.run_formula 96 30)).1
  unfold decision
  simp only [x]
  refine ⟨by decide, by decide, by decide, by decide, ?_⟩
  apply UInt8.toNat_inj.mp
  exact frac.trans (by decide)

/-- The first Right input still executes the saved Left. From then on
the clear path needs exactly 503 walks to request a pixel past the edge.
Even a different continuation cannot improve that time under the ordinary
movement bound. This excludes forced displacements. -/
theorem exit_clock :
    (Route.move ⟨1148,32⟩ (some .left)).x = 1147 ∧
    (Route.move ⟨1148,32⟩ (some .left)).fraction = 64 ∧
    1147 + (Walk.run 64 502).2 = 1712 ∧
    1147 + (Walk.run 64 503).2 = 1713 ∧
    ∀ n, Route.Crosses .right ⟨1147,64⟩ n → 12337 ≤ 11834 + n := by
  refine ⟨by decide, by decide, ?_, ?_, ?_⟩
  · rw [((Prod.mk.injEq ..).mp (Walk.run_formula 64 502)).2]
    decide
  · rw [((Prod.mk.injEq ..).mp (Walk.run_formula 64 503)).2]
    decide
  · intro n path
    have h := Route.admissible path
    rw [show Route.framesLeft .right ⟨1147,64⟩ = 503 by decide] at h
    omega

end Lemurs.NES.Games.KungFu.Physics.DoubleExit
