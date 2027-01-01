/-!
Kung Fu, NTSC Game A. Predict ordinary stair transitions on floors 1–4 from
one-based completed frames. See the bonus and intermission observations under
`phase2/longplay/decomp/kungfu` in lemurs-proto. The proofs concern these
recurrences. Pauses, death, timeouts and score rollover are outside them.
-/
namespace Lemurs.NES.Games.KungFu.Bonus

/-- Each active step adds half a pixel. The pair records fraction and whole pixels. -/
def walk (fraction : Nat) : Nat → Nat × Nat
  | 0 => (fraction, 0)
  | n + 1 =>
    let (m, pixels) := walk fraction n
    ((m + 128) % 256, pixels + if 256 ≤ m + 128 then 1 else 0)

theorem walk_position (m n : Nat) (hm : m < 256) :
    walk m n = ((m + 128 * n) % 256, (m + 128 * n) / 256) := by
  induction n with
  | zero => simp [walk, Nat.mod_eq_of_lt hm, Nat.div_eq_of_lt hm]
  | succ n ih =>
    rw [walk, ih]
    have hmod := Nat.mod_lt (m + 128 * n) (by decide : 0 < 256)
    have hdiv := Nat.mod_add_div (m + 128 * n) 256
    simp only [Prod.mk.injEq]
    split <;> omega

def walkFrames (m distance : Nat) : Nat :=
  2 * distance - if 128 ≤ m then 1 else 0

theorem first_reach (m d : Nat) (hm : m < 256) (hd : 0 < d) :
    d ≤ (walk m (walkFrames m d)).2 ∧
    ∀ n, n < walkFrames m d → (walk m n).2 < d := by
  constructor
  · rw [walk_position m _ hm]
    unfold walkFrames
    split <;> omega
  · intro n hn
    rw [walk_position m n hm]
    unfold walkFrames at hn
    split at hn <;> omega

/-- After the first decrement, the countdown ticks every 11 frames.
The six-frame animation starts at phase zero and runs uninterrupted. -/
def countdown : Nat → Nat × Nat
  | 0 => (0, 0)
  | n + 1 =>
    let (elapsed, phase) := countdown n
    (elapsed + 11, (phase + 11) % 6)

theorem countdown_closed (n : Nat) : countdown n = (11 * n, 11 * n % 6) := by
  induction n with
  | zero => rfl
  | succ n ih =>
    simp only [countdown, ih, Prod.mk.injEq]
    omega

/-- For n + 1 initial ticks, the first tick takes 27 frames.
At phase zero the animation defers the expiry check by one frame. -/
def intermission (remainingAfterFirst : Nat) : Nat :=
  let (elapsed, phase) := countdown remainingAfterFirst
  27 + elapsed + if phase = 0 then 1 else 0

theorem intermission_closed (n : Nat) :
    intermission n = 27 + 11 * n + if n % 6 = 0 then 1 else 0 := by
  simp only [intermission, countdown_closed]
  split <;> split <;> omega

-- Game A starts with 44 ticks. The 43-tick diagnostic caught a false 489-frame prediction.
#guard intermission 43 == 500 && intermission 42 == 490

/-- Round a relative frame up to the next update, including an update due now. -/
def align (elapsed : Nat) : Nat :=
  elapsed + (11 - elapsed % 11) % 11

theorem first_update (n : Nat) :
    n ≤ align n ∧ align n % 11 = 0 ∧ ∀ k, n ≤ k → k % 11 = 0 → align n ≤ k := by
  unfold align
  refine ⟨by omega, by omega, ?_⟩
  intro k hk hphase
  omega

/-- Sample when $51 changes from 2 to 3. Use the actor fraction at $049D,
not the walking fraction at $049E. The timer is the four digits read as decimal. -/
structure Entry where
  floor : Nat
  frame : Nat
  phase : Nat
  health : Nat
  timer : Nat
  fraction : Nat

structure Events where
  walkStart : Nat
  walkFraction : Nat
  edge : Nat
  flag : Nat
  bonus : Nat
  firstHealth : Nat
  timerEnd : Nat
  nextFloor : Nat

/-- Work in offsets from the next $20 update to keep phase differences nonnegative.
The flag follows the last carry by one frame. Even zero health costs one pair of frames. -/
def events (e : Entry) : Events :=
  let origin := e.frame + e.phase
  let odd := e.floor % 2 = 1
  let edge := 102 + walkFrames e.fraction (if odd then 37 else 36)
  let flag := edge + 1
  let bonus := flag + 220
  let first := align bonus + 254
  let timerEnd := first + 2 * max 1 e.health + (e.timer + 8) / 8
  let next := align timerEnd + 68 + (if odd then 0 else intermission 43)
  ⟨origin + 102, e.fraction, origin + edge, origin + flag, origin + bonus,
    origin + first, origin + timerEnd, origin + next⟩

/-- With the other fields fixed, missing the first carry costs a full update
on odd floors and no time on even floors. This compares modeled load frames. -/
theorem fraction_cost (e : Entry) (low high : Nat)
    (hl : low < 128) (hh : 128 ≤ high) :
    (events {e with fraction := low}).nextFloor =
      (events {e with fraction := high}).nextFloor + (if e.floor % 2 = 1 then 11 else 0) := by
  simp only [events, walkFrames, if_pos hh, if_neg (Nat.not_le.mpr hl)]
  split <;> unfold align <;> omega

/-- Work backwards from a floor-load deadline. Keep the same 11-frame
update grid, health, timer and fractional byte as the sampled entry.
Zero means no positive stair frame can meet this deadline. -/
def latestStairs (e : Entry) (deadline : Nat) : Nat :=
  let cost := (events {e with frame := 0, phase := 0}).nextFloor
  let last := deadline - cost
  last - ((last + 11 - (e.frame + e.phase) % 11) % 11)

/-- On this grid the last possible stair frame is itself an update.
This is an inverse of the model. A controller sequence may never reach it. -/
theorem meets_deadline (e : Entry) (deadline frame phase : Nat) (hf : 0 < frame)
    (hp : phase < 11) (grid : (frame + phase) % 11 = (e.frame + e.phase) % 11) :
    (events {e with frame, phase}).nextFloor ≤ deadline ↔ frame ≤ latestStairs e deadline := by
  simp only [latestStairs, events, Nat.zero_add]
  omega

#guard latestStairs ⟨3,7532,8,12,1550,192⟩ 8477 == 7540
#guard latestStairs ⟨3,7532,8,12,1550,64⟩ 8477 == 7529
#guard latestStairs ⟨3,7532,8,12,1550,64⟩ 1 == 0

def predict (e : Entry) : Except String Events := do
  unless 1 ≤ e.floor && e.floor ≤ 4 do throw s!"floor {e.floor} outside 1..4"
  unless 1 ≤ e.frame do throw "frame must be one-based"
  unless e.phase ≤ 10 do throw s!"phase {e.phase} outside 0..10"
  unless e.health ≤ 48 do throw s!"health {e.health} outside 0..48"
  unless 1 ≤ e.timer && e.timer ≤ 9999 do throw s!"timer {e.timer} outside 1..9999"
  unless e.fraction ≤ 255 do throw s!"fraction {e.fraction} outside 0..255"
  return events e

-- The knife-at-exit trial wrapped the health byte. Its load requires a replay.
#guard !(predict ⟨3, 7568, 5, 255, 1539, 128⟩).isOk
#guard !(predict ⟨5, 1, 0, 1, 1544, 128⟩).isOk

end Lemurs.NES.Games.KungFu.Bonus
