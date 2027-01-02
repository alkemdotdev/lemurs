import Lemurs.NES.Games.KungFu.Physics.Camera
import Lemurs.NES.Games.KungFu.Model

/-! A lower bound for an ordinary five-floor Game A route. We relax combat by
allowing any movement decision on every frame. The countdown, stair trigger,
bonus and picture delays are hypotheses checked separately against replays. -/

namespace Lemurs.NES.Games.KungFu.Route
open Physics.Walk

/-- World position and the walking fraction at the end of a frame. -/
structure Walker where
  x : Int
  fraction : UInt8

/-- Mirror rightward floors so the starting coordinate is 1663 on both sides.
On the last update use the attempted position before the edge clamp. -/
def toward (goal : Direction) (x : Int) : Int :=
  match goal with
  | .left => x
  | .right => 1792 - x

def move (p : Walker) (motion : Option Direction) : Walker :=
  let (f, dx) := step motion p.fraction
  ⟨p.x + dx, f⟩

open Physics in
/-- The camera stops at the edge. The route model instead asks whether the
unclamped request would go past it. These tests agree on both orientations. -/
theorem stairs_equiv (goal : Direction) (scroll offset : Int) (f : UInt8)
    (motion : Option Direction) (h : (Camera.normalize goal scroll offset).legal) :
    let delta := (Walk.step motion f).2
    let dx := if goal == .left then delta else -delta
    let p := Walker.mk (scroll + 128 - offset) f
    (Camera.step (Camera.normalize goal scroll offset) dx).2 = true ↔
      toward goal (move p motion).x < 80 := by
  dsimp only
  rw [(Camera.step_eq _ h).2.2, Camera.normalize_x]
  have different : (Direction.right == Direction.left) = false := by decide
  cases goal <;> simp [different, move, toward] <;> omega

/-- Remaining distance to the first pixel beyond the edge, in 256ths of a pixel. -/
def distance (goal : Direction) (p : Walker) : Int :=
  256 * (toward goal p.x - 79) - p.fraction.toNat

/-- Includes a blocked frame and walking away. A two-pixel carry still costs
the fraction saved by earlier steps. -/
theorem speed_limit (goal : Direction) (p : Walker) (m : Option Direction) :
    distance goal p - distance goal (move p m) ≤ 288 := by
  have h := advance_eq p.fraction
  have hf := p.fraction.toNat_lt
  simp only [Prod.mk.injEq] at h
  rcases m with _ | (_ | _) <;> cases goal <;>
    simp [distance, toward, move, step] <;> omega

/-- The replay observer checks just these two inequalities. Permit even
non-walking steps under the speed limit. The final test precedes the clamp. -/
inductive Crosses (goal : Direction) : Walker → Nat → Prop where
  | exit {p} (near : distance goal p ≤ 288) : Crosses goal p 1
  | step {p q n} (limit : distance goal p - distance goal q ≤ 288)
      (later : Crosses goal q n) : Crosses goal p (n + 1)

theorem walk_step {goal : Direction} {p : Walker} {n : Nat} {m : Option Direction}
    (later : Crosses goal (move p m) n) : Crosses goal p (n + 1) :=
  .step (speed_limit goal p m) later

theorem walk_exit {goal : Direction} {p : Walker} {m : Option Direction}
    (edge : toward goal (move p m).x < 80) : Crosses goal p 1 := by
  apply Crosses.exit
  have limit := speed_limit goal p m
  unfold distance at limit ⊢
  omega

def framesLeft (goal : Direction) (p : Walker) : Nat :=
  ((distance goal p).toNat + 287) / 288

theorem admissible {goal : Direction} {p : Walker} {n : Nat} (h : Crosses goal p n) :
    framesLeft goal p ≤ n := by
  unfold framesLeft
  induction h <;> omega

def entrance (goal : Direction) : Walker := ⟨toward goal 1663, 64⟩

theorem hall_minimum {goal : Direction} {n : Nat} (h : Crosses goal (entrance goal) n) :
    1408 ≤ n := by
  have hmin : framesLeft goal (entrance goal) = 1408 := by cases goal <;> decide
  exact hmin ▸ admissible h

/-- Count from the first picture without READY at t = 0. The two clocks run
independently until stair entry. One loses four units per 13 frames, the
other counts frames to the next update on an eleven-frame cycle. -/
def timer (t : Nat) : Nat := 2000 - 4 * (t + 1) / 13
def phase (t : Nat) : Nat := (20 - t % 11) % 11

structure Clock where
  units : Nat
  carry : Nat
  wait : Nat

def readClock (t : Nat) : Clock := ⟨timer t, (4 * (t + 1)) % 13, phase t⟩

def Clock.tick (s : Clock) : Clock :=
  ⟨s.units - (s.carry + 4) / 13, (s.carry + 4) % 13, (s.wait + 10) % 11⟩

theorem tick (t : Nat) : (readClock t).tick = readClock (t + 1) := by
  simp only [readClock, Clock.tick, timer, phase, Clock.mk.injEq]
  omega

theorem clocks (t : Nat) :
    timer (t + 13) = timer t - 4 ∧ phase (t + 11) = phase t ∧
    phase t < 11 ∧ (t + phase t) % 11 = 9 := by
  unfold timer phase
  omega

/-- For the bonus, use the automatic walker's fraction, never Thomas's walking fraction. -/
structure Leg where
  play : Nat
  health : Nat
  actor : Nat

def entry (floor : Nat) (c : Leg) : Bonus.Entry :=
  ⟨floor, c.play, phase c.play, c.health, timer c.play, c.actor⟩

def loadAfter (floor : Nat) (c : Leg) : Nat :=
  (Bonus.events (entry floor c)).nextFloor

/-- The arithmetic also holds for inputs outside the prediction domain. Only
use it on routes that obey the ordinary bonus rules. -/
private theorem load_formula (floor : Nat) (c : Leg) :
    loadAfter floor c =
      c.play + phase c.play +
      (Bonus.align (650 + (if floor % 2 = 1 ∧ c.actor < 128 then 11 else 0)
        + 2 * max 1 c.health + (timer c.play + 8) / 8)
        + 68 + (if floor % 2 = 1 then 0 else 500)) := by
  have delay : Bonus.intermission 43 = 500 := by decide
  simp only [loadAfter, Bonus.events, entry, Bonus.walkFrames, delay]
  by_cases odd : floor % 2 = 1 <;> by_cases high : 128 ≤ c.actor <;>
    simp [odd, high, ← Nat.not_le, Bonus.align] <;> omega

/-- The earliest ordinary load includes two roundings. A later stair entry
can have a *shorter* bonus, so we bound the sum instead of minimizing each
part separately. -/
theorem load_minimum (floor : Nat) (c : Leg) (walk : 1408 ≤ c.play) :
    2343 + (if floor % 2 = 1 then 0 else 500) ≤ loadAfter floor c := by
  rw [load_formula]
  by_cases early : c.play ≤ 1417
  · have grid : 1417 ≤ c.play + phase c.play := by
      unfold phase
      omega
    have remaining : 1560 ≤ timer c.play := by
      unfold timer
      omega
    unfold Bonus.align
    omega
  · unfold Bonus.align timer phase
    omega

/-- The ordinary route starts each leg when READY disappears. The next
READY disappears 159 frames after a load. On floor 5, enemies vanish
two pictures after stair entry. -/
def afterFourthLoad (d : Leg) (last : Nat) : Nat :=
  159 + loadAfter 4 d + 159 + last + 2

def elapsed (a b c d : Leg) (last : Nat) : Nat :=
  loadAfter 1 a + 159 + loadAfter 2 b + 159 + loadAfter 3 c + afterFourthLoad d last

theorem tail_minimum (d : Leg) (last : Nat)
    (hd : Crosses .right (entrance .right) d.play)
    (he : Crosses .left (entrance .left) last) :
    4571 ≤ afterFourthLoad d last := by
  have h4 : 2843 ≤ loadAfter 4 d := load_minimum 4 d (hall_minimum hd)
  have h5 := hall_minimum he
  unfold afterFourthLoad
  omega

theorem five_floors (a b c d : Leg) (last : Nat)
    (ha : Crosses .left (entrance .left) a.play)
    (hb : Crosses .right (entrance .right) b.play)
    (hc : Crosses .left (entrance .left) c.play)
    (hd : Crosses .right (entrance .right) d.play)
    (he : Crosses .left (entrance .left) last) :
    12418 ≤ elapsed a b c d last := by
  have h1 : 2343 ≤ loadAfter 1 a := load_minimum 1 a (hall_minimum ha)
  have h2 : 2843 ≤ loadAfter 2 b := load_minimum 2 b (hall_minimum hb)
  have h3 : 2343 ≤ loadAfter 3 c := load_minimum 3 c (hall_minimum hc)
  have tail := tail_minimum d last hd he
  unfold elapsed
  omega

/-- Use the exact NTSC rate and strict comparison before rounding. -/
def under330 (frames : Nat) : Prop := frames * 59561 < 210 * 3579546

theorem target (frames : Nat) : under330 frames ↔ frames ≤ 12620 := by
  unfold under330
  omega

/-- For the 3:30.287 opening, floor 3 begins 5,570 frames after READY.
A faster final pair of floors would change this deadline. -/
theorem third_stairs (c : Leg) (tail : Nat) (later : 4681 ≤ tail)
    (finish : under330 (5570 + loadAfter 3 c + tail)) : c.play ≤ 1450 := by
  rw [target, load_formula] at finish
  unfold Bonus.align timer phase at finish
  omega

/-- When also searching the final two floors, keep branches beyond the
recorded-tail deadline. The ordinary model permits up to frame 7,617. -/
theorem third_stairs_free_tail (c d : Leg) (last : Nat)
    (hd : Crosses .right (entrance .right) d.play)
    (he : Crosses .left (entrance .left) last)
    (finish : under330 (5570 + loadAfter 3 c + afterFourthLoad d last)) :
    6057 + c.play ≤ 7617 := by
  have tail := tail_minimum d last hd he
  rw [target, load_formula] at finish
  by_cases early : c.play ≤ 1560
  · omega
  have grid : 1571 ≤ c.play + phase c.play := by
    unfold phase
    omega
  unfold Bonus.align timer at finish
  omega

/-- The last eleven candidate frames are 7,497 through 7,507. At the recorded
tail length, only this combination of health and stair fraction makes the cut. -/
theorem last_window (c : Leg) (first : 1440 ≤ c.play) (last : c.play ≤ 1450) :
    under330 (5570 + loadAfter 3 c + 4681) ↔ c.health ≤ 1 ∧ 128 ≤ c.actor := by
  have update : c.play + phase c.play = 1450 := by
    unfold phase
    omega
  have time : (timer c.play + 8) / 8 = 195 := by
    unfold timer
    omega
  rw [target, load_formula, update, time]
  by_cases high : 128 ≤ c.actor <;> simp [← Nat.not_le, high, Bonus.align] <;> omega

/-- If a branch fails this test, no continuation in this movement model
can reach the stairs by the deadline. Passing it does not certify a clear. -/
def inTime (goal : Direction) (frame deadline : Nat) (p : Walker) : Bool :=
  frame + framesLeft goal p ≤ deadline

theorem third_floor_cut (c : Leg) (tail frame remaining : Nat) (p : Walker)
    (later : 4681 ≤ tail) (finish : under330 (5570 + loadAfter 3 c + tail))
    (clock : frame + remaining = 6057 + c.play) (path : Crosses .left p remaining) :
    inTime .left frame 7507 p = true := by
  have last := third_stairs c tail later finish
  have bound := admissible path
  simp only [inTime, decide_eq_true_eq]
  omega

theorem controls :
    loadAfter 3 ⟨1432, 1, 128⟩ = 2365 ∧ loadAfter 3 ⟨1433, 1, 128⟩ = 2354 ∧
    loadAfter 3 ⟨1450, 1, 128⟩ = 2365 ∧ loadAfter 3 ⟨1451, 1, 128⟩ = 2376 ∧
    loadAfter 3 ⟨1461, 1, 128⟩ = 2376 ∧ loadAfter 3 ⟨1560, 1, 128⟩ = 2475 ∧
    inTime .left 7312 7507 ⟨299, 224⟩ = true ∧ inTime .left 7313 7507 ⟨299, 224⟩ = false ∧
    framesLeft .left ⟨289, 192⟩ = 186 := by decide

end Lemurs.NES.Games.KungFu.Route
