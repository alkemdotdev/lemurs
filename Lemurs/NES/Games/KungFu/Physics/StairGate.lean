import Lemurs.NES.Games.KungFu.Route
import Lemurs.NES.Games.KungFu.Physics.Geometry

/-! The walk at $A696 uses the previous direction and six slot measurements.
All distances below are pixels. Normalize both floor orientations so smaller
coordinates lead to the stairs. The induction covers a family of ordinary
movement schedules. It does not classify all executions of the US ROM. -/
namespace Lemurs.NES.Games.KungFu.Physics.StairGate

open Walk

/-- Snapshot at the six-slot check. Use world X, not the screen coordinates.
The stored measurements must agree with these coordinates (Geometry.permitted_eq). -/
structure Scan where
  goal : Direction
  saved : Option Direction
  player : UInt16
  actor : Fin 6 → UInt16
  kind : Fin 6 → UInt8
  fraction : UInt8

def Scan.x (s : Scan) (p : UInt16) : Int := Route.toward s.goal p.toNat

def Scan.motion (s : Scan) := Geometry.permitted s.saved s.player s.actor s.kind

/-- Requested position before the screen edge stops Thomas. -/
def Scan.attempt (s : Scan) : Int :=
  Route.toward s.goal (Route.move ⟨s.player.toNat, s.fraction⟩ s.motion).x

/-- Relate the attempted coordinate to the camera's per-pixel loop. The private
cartridge proof Pixel.walk_to_stairs uses precisely this geometry and camera. -/
theorem camera_iff (s : Scan) (scroll offset : Int)
    (legal : (Camera.normalize s.goal scroll offset).legal)
    (position : scroll + 128 - offset = s.player.toNat) :
    let dx := (Walk.step s.motion s.fraction).2
    (Camera.step (Camera.normalize s.goal scroll offset)
      (if s.goal == .left then dx else -dx)).2 = true ↔ s.attempt < 80 := by
  have h := Route.stairs_equiv s.goal scroll offset s.fraction s.motion legal
  rw [position] at h
  exact h

/-- The boss slot is subject to the same test as the other five slots. -/
theorem toward_iff (s : Scan) :
    s.motion = some s.goal ↔ s.saved = some s.goal ∧
      ∀ i, ¬ (s.x (s.actor i) < s.x s.player ∧
        s.x s.player - s.x (s.actor i) ≤ (Walk.limit (s.kind i)).toNat) := by
  simp only [Scan.motion, Geometry.permitted, Option.filter_eq_some_iff, Bool.not_eq_true',
    ← Bool.not_eq_true, List.any_eq_true, List.mem_finRange, true_and, not_exists]
  apply and_congr_right
  intro _
  apply forall_congr'
  intro i
  apply not_congr
  unfold Geometry.blocks Scan.x
  cases s.goal <;> simp only [Route.toward, Bool.and_eq_true, decide_eq_true_eq,
    UInt16.lt_iff_toNat_lt] <;> omega

private theorem request (s : Scan) :
    s.x s.player - 2 ≤ s.attempt ∧
    (s.attempt < s.x s.player → s.motion = some s.goal) ∧
    (s.motion = some s.goal → s.attempt = s.x s.player - (Walk.advance s.fraction).2) := by
  have speed := (Prod.mk.injEq ..).mp (Walk.advance_eq s.fraction)
  have := s.fraction.toNat_lt
  unfold Scan.attempt Scan.x
  cases s.goal <;> rcases s.motion with _ | (_ | _) <;>
    simp [Route.toward, Route.move, Walk.step] <;> omega

/-- A legal camera, a passing six-slot scan, and one extra pixel past the
edge are required. The second pixel is the carry from $049E + 32. -/
theorem edge_iff (s : Scan) (inHall : 80 ≤ s.x s.player) :
    s.attempt < 80 ↔
      (s.saved = some s.goal ∧ ∀ i, ¬ (s.x (s.actor i) < s.x s.player ∧
        s.x s.player - s.x (s.actor i) ≤ (Walk.limit (s.kind i)).toNat)) ∧
      (s.x s.player = 80 ∨ (s.x s.player = 81 ∧ 224 ≤ s.fraction)) := by
  rw [← toward_iff]
  have speed := (Prod.mk.injEq ..).mp (Walk.advance_eq s.fraction)
  have := s.fraction.toNat_lt
  have h := request s
  simp only [UInt8.le_iff_toNat_le, UInt8.toNat_ofNat, Nat.reducePow, Nat.reduceMod]
  constructor
  · intro enter
    have move := h.2.1 (by omega)
    have count := h.2.2 move
    exact ⟨move, by omega⟩
  · rintro ⟨move, edge⟩
    have count := h.2.2 move
    omega

/-- The Wizard here is the left-facing Wizard before the double. A swap
at $D9BF can leave slot 5 behind Thomas, so the induction excludes swaps. -/
inductive Fighter where
  | staff | boomerang | giant | wizard | mrX
  deriving DecidableEq, Repr

def Fighter.kind : Fighter → UInt8
  | .staff => 3 | .boomerang => 4 | .giant => 5 | .wizard => 6 | .mrX => 7

structure Position where
  player : Int
  boss : Int
  deriving DecidableEq, Repr

def Scan.position (s : Scan) : Position := ⟨s.x s.player, s.x (s.actor 5)⟩

/-- Allow any input and pose scheduling. The boss may stand still or walk
by 1 px ($D4DF). The range test at $D505 uses the previous measurements.
The thrower and Wizard can retreat only while raw X is below 1680.
Other retreats ($D58B) can start at the 112 px boundary. -/
def walkBoss (b : Fighter) (p : Position) (start finish : Int) : Prop :=
  finish = start ∨
  (finish = start + 1 ∧
    p.player - p.boss > (if b = .boomerang then 80 else if b = .wizard then 64 else 32)) ∨
  (finish = start - 1 ∧ (if b = .boomerang ∨ b = .wizard then 112 < start else 112 ≤ start))

/-- Staff push ($CFB2), thrower push followed by a possible step ($D056),
and Mr. X's forward and backward displacements ($D380, $D438). The lunge
needs a stored gap of at least 21, or at least 22 px for a boss ahead.
During an ordinary vanish at $D910 the Wizard either stays on page 4
or reappears 28 px ahead of Thomas, capped at world X = 1680. The walk
at $87D2 precedes object updates, so use Thomas's post-walk position.
We allow these responses even when the pose or timer would forbid them. -/
def Response (b : Fighter) (p : Position) (afterWalk finish : Int) : Prop :=
  walkBoss b p p.boss finish ∨
  match b with
  | .staff => finish = max 112 (p.boss - 14)
  | .boomerang => walkBoss b p (max 112 (p.boss - 16)) finish
  | .giant => False
  | .wizard => finish = max 112 (afterWalk - 28)
  | .mrX => (finish = p.boss + 7 ∧ p.player - p.boss ≥ 22) ∨
      (finish = p.boss - 9 ∧ p.boss ≥ 112)

/-- A chain of ordinary updates from the common normalized start. Each
new scan must carry the preceding positions. All other actors, direction
requests and walking fractions can change arbitrarily at every scan.
Slot 5 retains its live type. No forced displacement of Thomas is modeled. -/
inductive Live (b : Fighter) : Position → Prop where
  | start : Live b ⟨1663, 224⟩
  | update {s : Scan} {next : Int} (prior : Live b s.position)
      (slot : s.kind 5 = b.kind) (reaction : Response b s.position (max 80 (min 1776 s.attempt)) next) :
      Live b ⟨max 80 (min 1776 s.attempt), next⟩

def Fighter.bossMin : Fighter → Int
  | .staff => 111 | .boomerang => 112 | .giant => 111 | .wizard => 112 | .mrX => 103

def Fighter.gapMin : Fighter → Int
  | .staff => 6 | .boomerang => 7 | .giant => 9 | .wizard => 12 | .mrX => 13

def Fighter.playerMin : Fighter → Int
  | .staff => 118 | .boomerang => 119 | .giant => 120 | .wizard => 124 | .mrX => 120

/-- Keep the floor and gap bounds separately. A push can move the staff
fighter from 111 px to the clamp at 112 px. Mr. X can close 7 px at once. -/
def Barrier (b : Fighter) (p : Position) : Prop :=
  b.bossMin ≤ p.boss ∧ b.gapMin ≤ p.player - p.boss ∧ b.playerMin ≤ p.player ∧ p.player ≤ 1776

private theorem preserved (b : Fighter) (p : Position) (attempt next : Int)
    (prior : Barrier b p) (reaction : Response b p (max 80 (min 1776 attempt)) next)
    (stride : p.player - 2 ≤ attempt)
    (allowed : attempt < p.player →
      ¬ (p.boss < p.player ∧ p.player - p.boss ≤ (Walk.limit b.kind).toNat)) :
    Barrier b ⟨max 80 (min 1776 attempt), next⟩ ∧ b.playerMin ≤ attempt := by
  cases b <;>
    simp [Barrier, Fighter.bossMin, Fighter.gapMin, Fighter.playerMin, Fighter.kind,
      Response, walkBoss, Walk.limit] at * <;> omega

/-- For every finite chain in Live, the boss remains strictly between
Thomas and the stairs. No restriction on the number of updates is needed. -/
theorem live_bounds {b : Fighter} {p : Position} (h : Live b p) : Barrier b p := by
  induction h with
  | start => cases b <;> unfold Barrier <;> decide
  | @update s next _ slot reaction prior =>
    apply (preserved b s.position s.attempt next prior reaction (request s).1 _).1
    intro walk
    rw [← slot]
    exact ((toward_iff s).mp ((request s).2.1 walk)).2 5

/-- Even the attempted coordinate before the clamp cannot pass 80 px.
A live-boss stair entry would require a break in this movement history. -/
theorem no_live_entry {b : Fighter} {s : Scan} (prior : Live b s.position) :
    ¬ s.attempt < 80 := by
  have lo := (live_bounds prior).2.2.1
  have stride := (request s).1
  unfold Scan.position at lo
  cases b <;> simp [Fighter.playerMin] at lo <;> omega

/-- In the range used by the cartridge proof, reading the fresh six-slot
side and distance fields gives exactly the motion used in this induction. -/
theorem measured_motion (s : Scan) (hp : s.player < 32768)
    (ha : ∀ i, s.actor i < 32768) :
    Walk.permitted s.saved (fun i => ⟨s.kind i, Walk.leftOfPlayer s.player (s.actor i),
      Geometry.stored s.player (s.actor i)⟩) = s.motion :=
  Geometry.permitted_eq s.saved s.player s.actor s.kind hp ha

set_option maxRecDepth 4096 in
/-- This last-step test also includes the Wizard’s double. At entry
every in-hall blocker must be level with Thomas or behind.
It applies to each of the six slots, even after a position swap. -/
theorem must_pass (s : Scan) (i : Fin 6) (inHall : 80 ≤ s.x s.player)
    (inside : 80 ≤ s.x (s.actor i)) (kind : 2 ≤ s.kind i ∧ s.kind i ≤ 8)
    (enter : s.attempt < 80) : s.x s.player ≤ s.x (s.actor i) := by
  obtain ⟨⟨_, clear⟩, near⟩ := (edge_iff s inHall).mp enter
  have chosen := clear i
  have limit : 1 ≤ (Walk.limit (s.kind i)).toNat := by
    have nonzero : ∀ k : Fin 256, 2 ≤ UInt8.ofFin k ∧ UInt8.ofFin k ≤ 8 →
        1 ≤ (Walk.limit (UInt8.ofFin k)).toNat := by decide
    exact nonzero (s.kind i).toFin kind
  omega

/-- A chain in Live cannot set the camera's stair signal on the next scan. -/
theorem no_live_camera {b : Fighter} {s : Scan} (prior : Live b s.position)
    (scroll offset : Int) (legal : (Camera.normalize s.goal scroll offset).legal)
    (position : scroll + 128 - offset = s.player.toNat) :
    let dx := (Walk.step s.motion s.fraction).2
    (Camera.step (Camera.normalize s.goal scroll offset)
      (if s.goal == .left then dx else -dx)).2 = false := by
  rw [← Bool.not_eq_true]
  exact mt (camera_iff s scroll offset legal position).mp (no_live_entry prior)

private def alone (x boss : UInt16) (kind f : UInt8) : Scan :=
  ⟨.left, some .left, x, fun _ => boss, fun i => if i == 5 then kind else 0, f⟩

/-- At the end of frame 12,904 of the 3:30.287 recording the other slots
are empty. Thomas advances 1 px while Mr. X lunges 7 px. -/
theorem lunge :
    let s := alone 288 256 7 0
    s.attempt = 287 ∧ Response .mrX s.position 287 263 ∧ Barrier .mrX ⟨287, 263⟩ := by
  simp only [Response, walkBoss, Barrier]
  decide

/-- Synthetic scans. A tie with Mr. X does not block. At x = 81 a boss at
80 prevents even a carry, while a boss behind leaves the carry decisive.
The tie is incompatible with the live movement history. -/
theorem controls :
    (alone 80 80 7 0).attempt = 79 ∧ (alone 81 80 7 224).attempt = 81 ∧
    (alone 81 82 7 223).attempt = 80 ∧ (alone 81 82 7 224).attempt = 79 ∧
    ¬ Live .mrX (alone 80 80 7 0).position := by
  refine ⟨by decide, by decide, by decide, by decide, ?_⟩
  intro h
  have lo : (120 : Int) ≤ 80 := (live_bounds h).2.2.1
  omega

/-- Both figures stay in the six-slot scan during the double phase.
Positions here still use 1792 minus world X, so the smaller X leads. -/
structure Pair where
  player : Int
  wizard : Int
  double : Int

def Scan.pair (s : Scan) (i : Fin 6) : Pair :=
  ⟨s.x s.player, s.x (s.actor 5), s.x (s.actor i)⟩

/-- At $D9BF the figures exchange X. Otherwise follow the leading figure.
A leading Wizard can use his ordinary rules. A leading double can hold or
track Thomas with a positive offset at $D293–$D2F6 and a clamp to world
X = 1024 through 1680. The other figure can move anywhere up to that cap.
A zero offset, a wrapped placement and freeing a slot are outside this rule. -/
def Pair.responds (p : Pair) (afterWalk w d : Int) : Prop :=
  (w = p.double ∧ d = p.wizard) ∨
  if p.wizard ≤ p.double then
    Response .wizard ⟨p.player, p.wizard⟩ afterWalk w ∧ 112 ≤ d
  else
    112 ≤ w ∧ (d = p.double ∨ ∃ offset : Int, 0 < offset ∧
      d = max 112 (min 768 (afterWalk - offset)))

/-- The leading slot can change at every update. -/
inductive Together : Pair → Prop where
  | appear {x w d : Int} (prior : Live .wizard ⟨x, w⟩) (cap : 112 ≤ d) : Together ⟨x, w, d⟩
  | update {s : Scan} {i : Fin 6} {w d : Int} (prior : Together (s.pair i))
      (real : s.kind 5 = 6) (copy : s.kind i = 8)
      (response : (s.pair i).responds (max 80 (min 1776 s.attempt)) w d) :
      Together ⟨max 80 (min 1776 s.attempt), w, d⟩

def Pair.covered (p : Pair) : Prop :=
  124 ≤ p.player ∧ p.player ≤ 1776 ∧ 112 ≤ min p.wizard p.double ∧
    min p.wizard p.double < p.player

private theorem pair_step (p : Pair) (x w d : Int) (prior : p.covered)
    (stride : p.player - 2 ≤ x)
    (clear : x < p.player →
      ¬ (p.wizard < p.player ∧ p.player - p.wizard ≤ 13) ∧
      ¬ (p.double < p.player ∧ p.player - p.double ≤ 13))
    (reaction : p.responds (max 80 (min 1776 x)) w d) :
    (Pair.mk (max 80 (min 1776 x)) w d).covered := by
  unfold Pair.covered at prior ⊢
  dsimp only
  have before : 124 ≤ max 80 (min 1776 x) ∧ min p.wizard p.double < max 80 (min 1776 x) := by
    omega
  unfold Pair.responds at reaction
  rcases reaction with swap | response
  · omega
  split at response
  · simp only [Response, walkBoss, ↓reduceIte, or_true, reduceCtorEq] at response
    omega
  · rcases response with ⟨_, rfl | ⟨_, _, rfl⟩⟩ <;> omega

/-- While both slots follow these rules, at least one stays strictly ahead.
This holds for any number of swaps and for every saved direction and fraction. -/
theorem pair_barrier {p : Pair} (h : Together p) : p.covered := by
  induction h with
  | appear prior cap =>
    have h := live_bounds prior
    simp only [Barrier, Fighter.bossMin, Fighter.playerMin, Fighter.gapMin] at h
    unfold Pair.covered
    dsimp only
    omega
  | @update s i w d _ real copy response prior =>
    apply pair_step (s.pair i) s.attempt w d prior (request s).1 _ response
    intro step
    have clear := ((toward_iff s).mp ((request s).2.1 step)).2
    have a := clear 5
    have b := clear i
    rw [real] at a
    rw [copy] at b
    exact ⟨a, b⟩

theorem no_pair_entry {s : Scan} {i : Fin 6} (prior : Together (s.pair i)) :
    ¬ s.attempt < 80 := by
  have lo : 124 ≤ s.x s.player := (pair_barrier prior).1
  have stride := (request s).1
  omega

/-- $D9E7 compares the low screen bytes. The common-page hypothesis is
about the coordinates used for that comparison, before any stale update.
This function takes raw rightward world coordinates, without reflection. -/
def retained (scroll wizard double : Int) : Int :=
  if (wizard - scroll) % 256 ≤ (double - scroll) % 256 then double else wizard

theorem retain_leader (scroll wizard double : Int)
    (page : (wizard - scroll) / 256 = (double - scroll) / 256) :
    retained scroll wizard double = max wizard double := by
  unfold retained
  split <;> omega

/-- In an active pair, a same-page dismissal keeps a figure between
Thomas and the stairs. This assumes current screen positions at $D9E7.
A different page or stale low byte requires a separate control-flow check. -/
theorem dismissal {p : Pair} (h : Together p) (scroll : Int)
    (page : (1792 - p.wizard - scroll) / 256 = (1792 - p.double - scroll) / 256) :
    let kept := retained scroll (1792 - p.wizard) (1792 - p.double)
    1792 - p.player < kept ∧ kept ≤ 1680 := by
  have cover := pair_barrier h
  unfold Pair.covered at cover
  dsimp only
  rw [retain_leader _ _ _ page]
  omega

/-- At dismissal the range flag requires the Wizard on screen. For a
tracked double near Thomas, the camera and the cap then force a common
page. The screen coordinates must be current when the comparison runs.
The bound allows twice the ordinary 63 px cast radius, plus one pixel. -/
theorem visible_dismissal {p : Pair} (h : Together p) (scroll offset : Int)
    (legal : (Camera.normalize .right scroll offset).legal)
    (position : scroll + 128 - offset = 1792 - p.player)
    (visible : 0 ≤ 1792 - p.wizard - scroll ∧ 1792 - p.wizard - scroll < 256)
    (tracked : 1024 ≤ 1792 - p.double ∧ -127 ≤ p.double - p.player ∧
        p.double - p.player ≤ 127) :
    let kept := retained scroll (1792 - p.wizard) (1792 - p.double)
    1792 - p.player < kept ∧ kept ≤ 1680 := by
  apply dismissal h
  have cover := pair_barrier h
  unfold Pair.covered at cover
  have camera := Camera.recover legal
  simp only [Camera.normalize, Camera.State.x] at camera
  have doubleOn : 0 ≤ 1792 - p.double - scroll ∧ 1792 - p.double - scroll < 256 := by omega
  omega

/-- Frames 11,800 and 11,920 of the delayed approach reproduce a wrapped
comparison, but the range guard blocks dismissal. Both objects are on the
same page at frame 12,133, immediately before the second swap. -/
theorem wrapped_screen :
    retained 1379 1354 1547 = 1354 ∧ retained 1472 1444 1680 = 1444 ∧
    retained 1472 1603 1680 = 1680 := by decide

end Lemurs.NES.Games.KungFu.Physics.StairGate
