import Lemurs.NES.Games.KungFu.Physics.WizardClock
import Lemurs.NES.Games.KungFu.Physics.DoubleExit
import Lemurs.NES.Games.KungFu.Route.Loss

/-! Waiting for a double costs at least 3,189 updates from floor 4 READY.

The two-knife opening starts on movie row 487 and leaves READY on floor 4
on row 8,570. Its first and third stairs break the ordinary bonus model,
so we take that opening as a fixed prefix. All time variables below count
updates from floor 4 READY. Only the final results use absolute movie rows.
The last corollary shifts the same argument to the earlier opening at row 8,548.

Assume an ordinary camera, one timer pass per enabled frame, the normal
11-frame grid, no other writes to the countdowns and an ordinary floor 4
bonus. We grant free movement up to the walking speed limit. The bounds
need neither a knockout nor a lower bound on Thomas's health beyond zero.
They do not rule out a different way around the Wizard. -/
namespace Lemurs.NES.Games.KungFu.Physics.SkipTime

open Route DoubleExit WizardClock

/-- The sample triggering $A96B can be older than the activation update.
The Wizard starts at x = 1,568 px and his screen position must be at most
303 px. The prefix may lose any amount of movement. -/
def Activated (a : Nat) : Prop :=
  ∃ (p : Walker) (scroll offset : Int),
    (Camera.normalize .right scroll offset).legal ∧
    scroll + 128 - offset = p.x ∧ 1568 - scroll ≤ 303 ∧
    distance .right (entrance .right) - distance .right p ≤ 288 * (a : Int)

theorem earliest_activation {a : Nat} (active : Activated a) : 1124 ≤ a := by
  obtain ⟨p, scroll, offset, legal, coord, inView, travel⟩ := active
  have camera := Camera.recover legal
  simp only [Camera.normalize, Camera.State.x] at camera
  have x : 1393 ≤ p.x := by omega
  rw [show distance .right (entrance .right) = 405440 by decide,
    show distance .right p = 256 * (1713 - p.x) - p.fraction.toNat by
      simp only [distance, toward]; omega] at travel
  omega

/-- $3C starts at 156 ticks on activation. Creating the double loads 32
ticks into $38 at $D215. Both writes happen after that update's timer pass.
A later trigger can reuse a zero countdown. Neither timer can run faster
than the shared phase allows. -/
def StartsDismissal (first : Nat) : Prop :=
  ∃ (a spawn : Nat) (wait scene : List Bool), Activated a ∧
    a + wait.length = spawn ∧
    (wait.foldl step ⟨phase a, 156⟩).ticks = 0 ∧
    spawn + scene.length = first ∧
    (scene.foldl step ⟨phase spawn, 32⟩).ticks = 0

/-- A 32-tick countdown has a first decrement after the current phase
and 31 further gaps of 11 frames each. -/
theorem duration (spawn : Nat) (scene : List Bool)
    (expired : (scene.foldl step ⟨phase spawn, 32⟩).ticks = 0) :
    phase spawn + 342 ≤ scene.length := by
  have elapsed := elapsed_wait ⟨phase spawn, 32⟩ scene
  simp only [remaining, expired, if_true, show ¬(32 : Nat) = 0 by decide, if_false] at elapsed
  have : scene.count true ≤ scene.length := List.count_le_length
  omega

/-- The second timer cannot get another immediate first decrement on
the same grid. Even if the double appears on update 2,837, its first
dismissal comparison cannot run before update 3,189. -/
theorem earliest_dismissal {first : Nat} (history : StartsDismissal first) :
    3189 ≤ first := by
  obtain ⟨a, s, w, t, active, spawn, ready, endTime, expired⟩ := history
  have firstTick : 1131 ≤ a + phase a := by
    have := earliest_activation active
    unfold phase
    omega
  have firstZero : 2837 ≤ s := by
    have := minimum_wait ready
    omega
  have secondTick : 2847 ≤ s + phase s := by unfold phase; omega
  have := duration s t expired
  omega

/-- The 31st comparison at $D9E7 uses coordinates from the previous
update. We measure the last 29 steps from the first comparison. We
assume the bodies stay fixed from the first comparison and permit extra
idle time before the final sample without granting extra walks. -/
structure Pass where
  first : Nat
  timing : StartsDismissal first
  sample : Nat
  age : first + 29 ≤ sample
  pair : Bodies
  start : Walker
  player : Walker
  motion : Path pair start 29 player
  back : pair.rear + 12 ≤ start.x
  front : start.x + 12 ≤ pair.front
  cap : pair.front ≤ 1680
  width : pair.front - pair.rear < 256
  hall : 1024 ≤ player.x
  scroll : Int
  offset : Int
  swapped : Bool
  legal : (Camera.normalize .right scroll offset).legal
  position : scroll + 128 - offset = player.x
  successful : keeps pair scroll swapped = pair.rear

/-- The exit check needs an attempt past x = 1,712 px. This statement
also covers a stopped walk or an ordinary change of direction. -/
private theorem travel_time {p : Walker} {n : Nat} (path : Crosses .right p n) :
    256 * (1713 - p.x) - p.fraction.toNat ≤ 288 * (n : Int) := by
  have h := Loss.capacity (Loss.free path)
  simp only [distance, toward] at h
  omega

theorem how_passed (s : Pass) :
    (s.pair.rear < 1472 ∧ s.pair.rear + 129 ≤ s.player.x) ∨ s.player.x ≤ 1552 := by
  have h := margins s.motion s.back s.front
  have cap := s.cap
  have endPair := (keeps_rear_iff s.pair s.player.x s.scroll s.offset s.swapped
    s.legal s.position s.hall cap (by omega) (by omega) s.width).mp s.successful
  unfold wraps at endPair
  omega

/-- Free passage on floor 5 takes at least 1,410 frames from its first
blank READY picture. Keeping the old final split charges 1,465 instead.
Use the observed 159-picture wait after the floor load in either case. -/
def finish (d : Leg) (fifth : Nat) : Nat := 8570 + loadAfter 4 d + 159 + fifth - 487

/-- Any admissible dismissal. At least 40 steps of travel remain even
if Thomas already faces right and is only 12 pixels from the capped body. -/
theorem both_edges (s : Pass) (d : Leg) (n last : Nat)
    (path : Crosses .right s.player n) (play : d.play = s.sample + n)
    (fifth : Crosses .left (entrance .left) last) :
    11828 ≤ 8570 + d.play ∧ 13184 ≤ 8570 + loadAfter 4 d ∧
    14266 ≤ finish d (last+2) ∧ 14321 ≤ finish d 1465 := by
  have travel : 40 ≤ n := by
    have := travel_time path
    have := at_least_44_short s.motion s.back s.front s.cap
    have := s.player.fraction.toNat_lt
    omega
  have stairs : 3258 ≤ d.play := by
    have := earliest_dismissal s.timing
    have := s.age
    omega
  have load := Loss.earliest 4 3258 d stairs
  rw [show loadAfter 4 (Loss.favorable 3258) = 4614 by decide] at load
  have := hall_minimum fifth
  unfold finish
  omega

/-- If the rear body is off screen, it must be left of x = 1,472 px.
A single cast can only separate Thomas from the measured Wizard by
64 px plus at most 33 walks (32 updates and one cached sample).
Counting those 33 and the 29 comparison walks together permits at most
70 extra pixels. This excludes cast restarts and forced displacement. -/
def ShortCast (s : Pass) : Prop :=
  ∃ (old : Walker) (ticks : Nat), ticks ≤ 33 ∧ old.x ≤ s.pair.rear + 64 ∧
    Cast old ticks s.start

theorem one_cast (s : Pass) (d : Leg) (n : Nat)
    (cast : ShortCast s)
    (path : Crosses .right s.player n) (play : d.play = s.sample + n) :
    s.player.x ≤ 1605 ∧ 11884 ≤ 8570 + d.play ∧
    13239 ≤ 8570 + loadAfter 4 d ∧ 14376 ≤ finish d 1465 := by
  have pos : s.player.x ≤ 1605 := by
    rcases how_passed s with rear | front
    · obtain ⟨old, ticks, duration, gap, motions⟩ := cast
      have := cast_distance motions
      have := margins s.motion s.back s.front
      have := old.fraction.toNat_lt
      omega
    · omega
  have stairs : 3314 ≤ d.play := by
    have := earliest_dismissal s.timing
    have := s.age
    have := travel_time path
    have := s.player.fraction.toNat_lt
    omega
  have load := Loss.earliest 4 3314 d stairs
  rw [show loadAfter 4 (Loss.favorable 3314) = 4669 by decide] at load
  unfold finish
  omega

/-- The leftward pass pushes the leading position to screen x ≥ 256.
Even granting an instant turn to the right, this leaves 143 moves. -/
theorem left_pass (s : Pass) (d : Leg) (n : Nat)
    (wrap : s.player.x + 128 ≤ s.pair.front)
    (path : Crosses .right s.player n) (play : d.play = s.sample + n) :
    143 ≤ n ∧ 11931 ≤ 8570 + d.play ∧ 13283 ≤ 8570 + loadAfter 4 d ∧
    14420 ≤ finish d 1465 := by
  have travel : 143 ≤ n := by
    have := travel_time path
    have := s.cap
    have := s.player.fraction.toNat_lt
    omega
  have stairs : 3361 ≤ d.play := by
    have := earliest_dismissal s.timing
    have := s.age
    omega
  have load := Loss.earliest 4 3361 d stairs
  rw [show loadAfter 4 (Loss.favorable 3361) = 4713 by decide] at load
  unfold finish
  omega

/-- The game reads the previous screen coordinate on the last swap.
On the published pass Thomas still moves left on that swap update,
then left again on the saved direction before he can turn right. -/
def two_left (p : Walker) : Walker := move (move p (some .left)) (some .left)

theorem retained_left (s : Pass) (d : Leg) (n : Nat)
    (wrap : s.player.x + 128 ≤ s.pair.front)
    (path : Crosses .right (two_left s.player) n)
    (play : d.play = s.sample + 2 + n) :
    11935 ≤ 8570 + d.play ∧ 13294 ≤ 8570 + loadAfter 4 d ∧
    14431 ≤ finish d 1465 := by
  have cost (p : Walker) : (move p (some .left)).x < p.x := by
    have one := (Prod.mk.injEq ..).mp (Walk.advance_eq p.fraction)
    simp [move, Walk.step]
    omega
  have travel : 145 ≤ n := by
    have := travel_time path
    have := (two_left s.player).fraction.toNat_lt
    have := cost s.player
    have := cost (move s.player (some .left))
    have := s.cap
    unfold two_left at *
    omega
  have stairs : 3365 ≤ d.play := by
    have := earliest_dismissal s.timing
    have := s.age
    omega
  have load := Loss.earliest 4 3365 d stairs
  rw [show loadAfter 4 (Loss.favorable 3365) = 4724 by decide] at load
  unfold finish
  omega

/-- A strict four-minute target allows at most 14,423 NTSC frames.
The measured fifth floor uses 1,465. Even one frame faster would change
the finish calculation. -/
def under_four (d : Leg) : Prop :=
  finish d 1465 * 59561 < 240 * 3579546

theorem deadline (d : Leg) :
    under_four d ↔ 8570 + loadAfter 4 d ≤ 13286 := by
  unfold under_four finish
  omega

/-- With the ordinary floor 4 clock, arrivals past frame 11,934 miss
the last acceptable load. This accounts for both bonus roundings. -/
theorem last_entry (d : Leg) (target : under_four d) :
    8570 + d.play ≤ 11934 := by
  have finishBy := (deadline d).mp target
  by_cases late : 3365 ≤ d.play
  case neg => omega
  have load := Loss.earliest 4 3365 d late
  rw [show loadAfter 4 (Loss.favorable 3365) = 4724 by decide] at load
  omega

/-- In the fast turn one left step remains on the swap frame itself.
The very next update can already use Right. With a front figure at
screen x ≥ 256 the fourth-floor corridor leaves only two target rows. -/
theorem one_left (s : Pass) (d : Leg) (n : Nat)
    (wrap : s.player.x + 128 ≤ s.pair.front)
    (path : Crosses .right (move s.player (some .left)) n)
    (play : d.play = s.sample + 1 + n) (target : under_four d) :
    11933 ≤ 8570 + d.play ∧ 8570 + d.play ≤ 11934 ∧
    8570 + s.first ≤ 11760 ∧
    1550 ≤ s.player.x ∧ (s.player.x = 1550 → 192 ≤ s.player.fraction.toNat) ∧
    1678 ≤ s.pair.front ∧ d.health ≤ 5 ∧ 8570 + loadAfter 4 d = 13283 := by
  have earliest := earliest_dismissal s.timing
  have age := s.age
  have latest := last_entry d target
  have pos : s.player.x ≤ 1552 := by have := s.cap; omega
  have moveTime :
      144 ≤ n ∧ 1550 ≤ s.player.x ∧ (s.player.x = 1550 → 192 ≤ s.player.fraction.toNat) := by
    have walks := travel_time path
    have one := (Prod.mk.injEq ..).mp (Walk.advance_eq s.player.fraction)
    have := s.player.fraction.toNat_lt
    simp [move, Walk.step] at walks
    omega
  have load : d.health ≤ 5 ∧ 8570 + loadAfter 4 d = 13283 := by
    have finishBy := (deadline d).mp target
    have early : 3363 ≤ d.play := by omega
    rw [load_formula] at finishBy ⊢
    simp only [show ¬ (4 : Nat) % 2 = 1 by decide, false_and, if_false, Bonus.align,
      timer, phase] at finishBy ⊢
    omega
  omega

/-- The clock, distance and health boundaries are all observable in the
model. These arithmetic controls do not supply a controller schedule. -/
theorem controls :
    phase 1130 = 1 ∧
    1130 + remaining ⟨1,156⟩ = 2837 ∧
    2837 + remaining ⟨phase 2837,32⟩ = 3189 ∧
    8570 + loadAfter 4 ⟨3364,5,0⟩ = 13283 ∧
    8570 + loadAfter 4 ⟨3364,6,0⟩ = 13294 ∧
    8570 + loadAfter 4 ⟨3365,1,0⟩ = 13294 ∧
    finish ⟨3364,1,0⟩ 1465 = 14420 ∧
    finish ⟨3365,1,0⟩ 1465 = 14431 := by decide

/-- Reverse the bonus clock for a target **strictly earlier** than the
13,261 load. A load below it requires stairs by row 11,901. A later
arrival can shorten a bonus without recovering the missed update. -/
theorem beat_13261 (d : Leg) (target : 8570 + loadAfter 4 d < 13261) :
    8570 + d.play ≤ 11901 ∧ (3321 ≤ d.play → d.health ≤ 4) := by
  have last : d.play ≤ 3331 := by
    by_cases h : 3332 ≤ d.play
    · have load := Loss.earliest 4 3332 d h
      rw [show loadAfter 4 (Loss.favorable 3332) = 4691 by decide] at load
      omega
    · omega
  refine ⟨by omega, ?_⟩
  intro inWindow
  have grid : d.play + phase d.play = 3331 := by unfold phase; omega
  have time : 975 ≤ timer d.play := by unfold timer; omega
  rw [load_formula] at target
  simp only [show ¬ (4 : Nat) % 2 = 1 by decide, false_and, if_false, grid, Bonus.align] at target
  omega

/-- Progress at the last screen sample, in 256ths of a pixel.
At the first possible sample the minimum is x = 1,585 px plus 224/256.
Every additional update of delay increases it by 288 units. -/
theorem right_target (s : Pass) (d : Leg) (n : Nat)
    (cast : ShortCast s) (path : Crosses .right s.player n) (play : d.play = s.sample + n)
    (target : 8570 + loadAfter 4 d < 13261) :
    8570 + s.first ≤ 11776 ∧ s.pair.rear < 1472 ∧ s.pair.rear + 129 ≤ s.player.x ∧
    256 * 1585 + 224 + 288 * (s.sample - 3218 : Int) ≤
      256 * s.player.x + s.player.fraction.toNat := by
  have earliest := earliest_dismissal s.timing
  have age := s.age
  have last := (beat_13261 d target).1
  have travel := travel_time path
  have frac := s.player.fraction.toNat_lt
  have := how_passed s
  have := (one_cast s d n cast path play).1
  omega

/-- To load on row 13,239 or earlier the rightward case must reach
x = 1,598 px plus 64/256 at the earliest sample. Each frame of delay
costs another 288 units, and Thomas must have at most 4 HP if his
departure followed a single short cast. -/
theorem right_best_window (s : Pass) (d : Leg) (n : Nat)
    (cast : ShortCast s) (path : Crosses .right s.player n)
    (play : d.play = s.sample + n)
    (target : 8570 + loadAfter 4 d ≤ 13239) :
    8570 + loadAfter 4 d = 13239 ∧ 8570 + d.play ≤ 11890 ∧
    d.health ≤ 4 ∧ 8570 + s.first ≤ 11765 ∧
    256 * 1598 + 64 + 288 * (s.sample - 3218 : Int) ≤
      256 * s.player.x + s.player.fraction.toNat := by
  have last : d.play ≤ 3320 := by
    by_cases h : 3321 ≤ d.play
    · have load := Loss.earliest 4 3321 d h
      rw [show loadAfter 4 (Loss.favorable 3321) = 4680 by decide] at load
      omega
    · omega
  have bounds := one_cast s d n cast path play
  have hp : d.health ≤ 4 := by
    have early : 3314 ≤ d.play := by omega
    have grid : d.play + phase d.play = 3320 := by unfold phase; omega
    have time : 979 ≤ timer d.play := by unfold timer; omega
    rw [load_formula] at target
    simp only [show ¬ (4 : Nat) % 2 = 1 by decide, false_and, if_false, grid, Bonus.align] at target
    omega
  have frac := s.player.fraction.toNat_lt
  have age := s.age
  have travel := travel_time path
  omega

/-- The rightward replay was exactly 102 walks from the stairs on
row 11,809. With that prefix and the ordinary bonus, no remaining
controller choice loads floor 5 sooner than 13,261. -/
theorem right_replay (d : Leg) (n : Nat)
    (path : Crosses .right ⟨1598,128⟩ n) (play : 8570 + d.play = 11809 + n) :
    102 ≤ n ∧ 13261 ≤ 8570 + loadAfter 4 d ∧ 14398 ≤ finish d 1465 := by
  have minimum := admissible path
  rw [show framesLeft .right ⟨1598,128⟩ = 102 by decide] at minimum
  have load := Loss.earliest 4 3341 d (by omega)
  rw [show loadAfter 4 (Loss.favorable 3341) = 4691 by decide] at load
  unfold finish
  omega

/-- The second countdown must also have started early enough. The latest
summon for the 13,250 and 13,239 targets differs by one timer update. -/
theorem summon_deadlines (spawn : Nat) (scene : List Bool)
    (expired : (scene.foldl step ⟨phase spawn, 32⟩).ticks = 0) :
    (8570 + spawn + scene.length ≤ 11776 → 8570 + spawn ≤ 11428) ∧
    (8570 + spawn + scene.length ≤ 11765 → 8570 + spawn ≤ 11417) := by
  have := duration spawn scene expired
  unfold phase at *
  omega

/-- Before the last cast of that same replay, Thomas already needed
160 moves on row 11,742. On row 11,741 the same position still allows
the 11,901 deadline in the free-passage relaxation. -/
theorem before_cast (d : Leg) (n : Nat)
    (path : Crosses .right ⟨1533,64⟩ n) (play : 8570 + d.play = 11742 + n) :
    160 ≤ n ∧ 13261 ≤ 8570 + loadAfter 4 d := by
  have minimum := admissible path
  rw [show framesLeft .right ⟨1533,64⟩ = 160 by decide] at minimum
  by_cases improved : 8570 + loadAfter 4 d < 13261
  · have := beat_13261 d improved
    omega
  · omega

theorem right_controls :
    11741 + framesLeft .right ⟨1533,64⟩ = 11901 ∧
    11742 + framesLeft .right ⟨1533,64⟩ = 11902 ∧
    DoubleExit.keeps ⟨1469,1647⟩ 1470 true = 1469 ∧
    8570 + loadAfter 4 ⟨3341,1,192⟩ = 13261 ∧
    8570 + loadAfter 4 ⟨3331,4,0⟩ = 13250 ∧
    8570 + loadAfter 4 ⟨3331,5,0⟩ = 13261 ∧
    8570 + loadAfter 4 ⟨3332,1,0⟩ = 13261 ∧
    8570 + loadAfter 4 ⟨3364,1,0⟩ = 13283 ∧
    8570 + loadAfter 4 ⟨3353,4,0⟩ = 13272 ∧
    8570 + loadAfter 4 ⟨3353,5,0⟩ = 13283 ∧
    8570 + loadAfter 4 ⟨3354,1,0⟩ = 13283 := by decide


/-- A necessary progress budget for the 13,239 load. In the single-cast
model the old measurement is at most 1,535 px. From there at most
33 + 29 ordinary walks fit before the deciding sample. Count only
non-overlapping lost motion in `cost`. Seven stopped walks would cost
2,016 units and miss this target, even on the earliest dismissal. -/
theorem recovery_budget (s : Pass) (d : Leg) (n cost : Nat)
    (cast : ShortCast s) (path : Crosses .right s.player n)
    (lost : Loss.Crossing .right s.player n cost)
    (play : d.play = s.sample + n)
    (target : 8570 + loadAfter 4 d ≤ 13239) :
    cost + 288 * (s.sample - 3218) ≤ 1919 ∧ cost < 7 * 288 := by
  have last := (right_best_window s d n cast path play target).2.1
  have leftEdge := (right_target s d n cast path play (by omega)).2.1
  have earliest := earliest_dismissal s.timing
  have age := s.age
  have time := Loss.capacity lost
  simp only [distance, toward] at time
  obtain ⟨old, ticks, duration, range, pathStart⟩ := cast
  have := cast_distance pathStart
  have := margins s.motion s.back s.front
  have := old.fraction.toNat_lt
  omega

/-- The 13,250 replay samples x = 1,602 px and fraction 32 on row
11,789. It can afford just two full stops to catch the previous load.
A grounded hit on row 11,793 leaves x = 1,606 px and a 10-update
movement lock, enough to exclude the 13,239 load after that hit. -/
theorem fireball_controls :
    11789 + framesLeft .right ⟨1602,32⟩ = 11888 ∧
    11793 + 10 + framesLeft .right ⟨1606,160⟩ = 11898 ∧
    8570 + loadAfter 4 ⟨3330,1,0⟩ = 13250 ∧
    finish ⟨3330,1,0⟩ 1465 = 14387 := by decide

theorem after_hit (d : Leg) (n : Nat)
    (path : Crosses .right ⟨1606,160⟩ n) (play : 8570 + d.play = 11793 + 10 + n) :
    11898 ≤ 8570 + d.play ∧ 13250 ≤ 8570 + loadAfter 4 d := by
  have minimum := admissible path
  rw [show framesLeft .right ⟨1606,160⟩ = 95 by decide] at minimum
  have load := Loss.earliest 4 3328 d (by omega)
  rw [show loadAfter 4 (Loss.favorable 3328) = 4680 by decide] at load
  omega


/-! ## The 13,239 witness

Take the game states at the measured boundaries as hypotheses. The
following construction checks the camera, timers, 33 cast updates,
29 walks to the comparison and the walk to the stairs in the model.
It does not construct these observations from the controller stream. -/

private def right (p : Walker) (n : Nat) : Walker :=
  ⟨p.x + (Walk.run p.fraction n).2, (Walk.run p.fraction n).1⟩

private theorem right_step (p : Walker) (n : Nat) :
    right p (n+1) = move (right p n) (some .right) := by
  simp [right, move, Walk.step, Walk.run]
  omega

private theorem right_eq (p : Walker) (n : Nat) :
    right p n = ⟨p.x + (n + (p.fraction.toNat + 32 * n) / 256 : Nat),
      ((p.fraction.toNat + 32 * n) % 256).toUInt8⟩ := by
  have h := (Prod.mk.injEq ..).mp (Walk.run_formula p.fraction n)
  unfold right
  rw [h.2]
  congr 1
  apply UInt8.toNat_inj.mp
  rw [h.1]
  simp [Nat.toUInt8, UInt8.toNat_ofNat']

private theorem zero_after (s : Wait) (n : Nat) (enough : remaining s ≤ n) :
    ((List.replicate n true).foldl step s).ticks = 0 := by
  have h := elapsed_wait s (List.replicate n true)
  have zero : remaining ((List.replicate n true).foldl step s) = 0 := by
    rw [h]
    simp [Nat.sub_eq_zero_of_le enough]
  unfold remaining at zero
  split at zero <;> omega

private theorem clocks_witness : StartsDismissal 3190 := by
  have sum (a n : Nat) : a + (List.replicate n true).length = a + n := by simp
  exact ⟨1130, 2842, List.replicate 1712 true, List.replicate 348 true,
    ⟨⟨1393,192⟩,1265,0,by decide,by decide,by decide,by decide⟩,
    sum 1130 1712, zero_after _ _ (by decide), sum 2842 348, zero_after _ _ (by decide)⟩

private theorem walks_witness (n : Nat) (bound : n ≤ 29) :
    Path ⟨1470,1654⟩ ⟨1569,128⟩ n (right ⟨1569,128⟩ n) := by
  induction n with
  | zero => exact .begin
  | succ n ih =>
    rw [right_step]
    apply Path.step (ih (by omega)) (some .right)
    · simp
    · rw [right_eq]
      simp
      omega

/-- The figure at x = 1,470 px is two pixels off the left edge.
The final low-byte comparison selects it over x = 1,654 px. -/
def witness : Pass where
  first := 3190
  timing := clocks_witness
  sample := 3219
  age := by decide
  pair := ⟨1470,1654⟩
  start := ⟨1569,128⟩
  player := ⟨1602,32⟩
  motion := by
    have h := walks_witness 29 (by decide)
    rw [right_eq] at h
    exact h
  back := by decide
  front := by decide
  cap := by decide
  width := by decide
  hall := by decide
  scroll := 1472
  offset := -2
  swapped := false
  legal := by decide
  position := by decide
  successful := by decide

/-- Thomas waits two updates after the Wizard measures his range.
The subsequent 31 steps carry him to the beginning of dismissal. -/
theorem cast_witness : ShortCast witness := by
  let p : Walker := ⟨1534,160⟩
  have moves (n : Nat) : Cast p (n+2) (right p n) := by
    induction n with
    | zero => exact Cast.step (Cast.step Cast.begin none) none
    | succ n ih => rw [right_step]; exact Cast.step ih (some .right)
  have h := moves 31
  have eq : right p 31 = witness.start := by
    rw [right_eq]
    simp [p,witness]
  rw [eq] at h
  exact ⟨p, 33, by decide, by decide, h⟩

private theorem advance_right (p : Walker) (n : Nat) {later : Nat}
    (h : Crosses .right (right p n) later) : Crosses .right p (n + later) := by
  induction n generalizing later with
  | zero => simpa [right, Walk.run] using h
  | succ n ih =>
    rw [right_step] at h
    rw [show n+1+later = n+(later+1) by omega]
    exact ih (walk_step h)

/-- From the sample on row 11,789, walk right 35 times, stop twice
(rows 11,825 and 11,826), then take 64 right steps including an attempt
at x = 1,713 px. The ordinary camera clamps it to x = 1,712 px. -/
theorem exit_witness : Crosses .right witness.player 101 := by
  have last : Crosses .right (right ⟨1641,128⟩ 63) 1 := by
    rw [right_eq]
    exact .exit (by decide)
  have finalWalk := advance_right ⟨1641,128⟩ 63 last
  have after : Crosses .right (right ⟨1602,32⟩ 35) 66 := by
    rw [right_eq]
    exact walk_step (m := none) (walk_step (m := none) finalWalk)
  exact advance_right ⟨1602,32⟩ 35 after

/-- The sample has the observed two screen bytes, the timer shows 979
and the floor-load grid is exact. This replay attains the single-cast
minimum with the given opening and last-floor duration. -/
theorem attained :
    (1470 - 1472 : Int) % 256 = 254 ∧ (1654 - 1472 : Int) % 256 = 182 ∧
    timer 3320 = 979 ∧ phase 3320 = 0 ∧
    8570 + witness.sample + 101 = 11890 ∧
    8570 + loadAfter 4 ⟨3320,1,128⟩ = 13239 ∧
    finish ⟨3320,1,128⟩ 1465 = 14376 ∧
    ∀ (s : Pass) (d : Leg) (n : Nat), ShortCast s → Crosses .right s.player n →
      d.play = s.sample + n → 14376 ≤ finish d 1465 := by
  refine ⟨by decide, by decide, by decide, by decide, by decide, by decide,
    by decide, ?_⟩
  intro s d n cast path play
  exact (one_cast s d n cast path play).2.2.2


/-- Two other measured fractions reach the first row allowed by
`one_cast`. The Wizard is at x = 1,471, just off the left edge of a
camera at 1,472. His low byte 255 beats both front positions. -/
theorem first_stair_controls :
    framesLeft .right ⟨1535,255⟩ = 158 ∧
    11726 + framesLeft .right ⟨1535,128⟩ = 11884 ∧
    11726 + framesLeft .right ⟨1535,192⟩ = 11884 ∧
    11788 + framesLeft .right ⟨1605,64⟩ = 11884 ∧
    11788 + framesLeft .right ⟨1605,128⟩ = 11884 ∧
    keeps ⟨1471,1635⟩ 1472 false = 1471 ∧
    keeps ⟨1471,1669⟩ 1472 false = 1471 ∧
    phase 3314 = 6 ∧ 8570 + loadAfter 4 ⟨3314,1,64⟩ = 13239 := by decide

/-- The faster opening starts the same fourth floor 22 frames earlier.
The timers, geometry and speed assumptions in `one_cast` count from
READY, so there is no change to the floor-relative lower bound. -/
theorem shifted_bound (s : Pass) (d : Leg) (n : Nat)
    (cast : ShortCast s) (path : Crosses .right s.player n)
    (play : d.play = s.sample + n) :
    11862 ≤ 8548 + d.play ∧ 13217 ≤ 8548 + loadAfter 4 d ∧
    14354 ≤ 8548 + loadAfter 4 d + 159 + 1465 - 487 := by
  obtain ⟨_, stairs, load, _⟩ := one_cast s d n cast path play
  omega

/-- The two recorded stair entries meet the same load. The final floor
takes 1,465 frames on both recordings. The opening, this split and the
observed checkpoints are inputs to the model. -/
theorem shifted_witness :
    8389 + 159 = 8548 ∧ 8548 + witness.sample + 101 = 11868 ∧
    8548 + 3314 = 11862 ∧
    8548 + loadAfter 4 ⟨3314,1,64⟩ = 13217 ∧
    8548 + loadAfter 4 ⟨3320,1,128⟩ = 13217 ∧
    13217 + 159 + 1465 = 14841 ∧ 14841 - 487 = 14354 := by decide

end Lemurs.NES.Games.KungFu.Physics.SkipTime
