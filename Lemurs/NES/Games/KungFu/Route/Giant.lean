import Lemurs.NES.Games.KungFu.Physics.Boss
import Lemurs.NES.Games.KungFu.Route

/-! Floor 3 of the 3:30.287 run, with the original inputs through frame 7,315.
The launch observation, attack turn, retreat cap and landing cost are hypotheses.
The proof concerns ordinary jump-kick finishes from this checkpoint. -/
namespace Lemurs.NES.Games.KungFu.Route.Giant

open Physics

/-- On floor 3 the stairs are to the left. Both attack models charge
the same distance, rounded up to whole movement updates. -/
theorem left_frames (p : Walker) :
    framesLeft .left p = ((256 * (p.x - 79) - p.fraction.toNat : Int).toNat + 287) / 288 := rfl

/-- A successful turn in the jump and melee models. Use world coordinates
for movement and subtract the same camera scroll from both collision boxes. -/
structure Contact where
  launch : Nat
  delay : Nat
  hit : Nat
  player : Walker
  giantX : Int
  scroll : Int
  /-- The short input search finds only stationary launches before 7,319.
  For that case, assume Thomas stays at X = 299 through the hit. -/
  takeoff : 7319 ≤ launch ∨ (launch = 7318 ∧ player.x = 299)
  kick : Jump.accepts delay = true
  order : launch + delay ≤ hit
  /-- $49 is 123 on frame 7,315. Count one update per frame until contact.
  Reduction modulo 256 preserves parity. -/
  turn : (123 + (hit - 7315)) % 2 = 0
  /-- The Giant stays at X = 281 through frame 7,326. A retreat adds at
  most 192/256 px per frame to a fraction initially at most 255/256 px. -/
  retreat : 281 - giantX ≤ ((255 + 192 * (hit - 7326 : Nat)) / 256 : Nat)
  inside : 26 ≤ player.x - scroll
  overlap : Boss.connects .giant (giantX - scroll) 135 3
    (player.x - scroll) false .jumpKick = true

theorem contact_floor (c : Contact) :
    7519 ≤ c.hit + framesLeft .left c.player + 2 := by
  have first : 10 ≤ c.delay := by
    apply Nat.le_of_not_lt
    intro h
    have nope := Jump.first_air ⟨c.delay, by omega⟩
    exact Bool.noConfusion (c.kick.symm.trans nope)
  have order := c.order
  have turn := c.turn
  have retreat := c.retreat
  have gap := ((Boss.jump_kick_left _ _ c.inside).mp c.overlap).1
  have frac := c.player.fraction.toNat_lt
  rw [left_frames]
  rcases c.takeoff with late | early <;> omega

/-- Even an ideal bonus cannot advance the fourth floor if Thomas misses
the last earlier stair update. A later arrival can reduce the timer payout. -/
theorem load_floor (c : Leg) (late : 7519 ≤ 6057 + c.play) :
    8444 ≤ 6057 + loadAfter 3 c := by
  rw [load_formula]
  have grid : 1472 ≤ c.play + phase c.play := by
    unfold phase
    omega
  by_cases close : c.play ≤ 1500
  · have time : 1538 ≤ timer c.play := by unfold timer; omega
    unfold Bonus.align
    omega
  · unfold Bonus.align timer
    omega

/-- Remove two stationary updates after contact. The remaining updates
must obey the speed limit and end with the ordinary stair trigger. -/
theorem no_earlier_load (c : Contact) (leg : Leg) (remaining : Nat)
    (path : Crosses .left c.player remaining)
    (clock : c.hit + remaining + 2 = 6057 + leg.play) :
    8444 ≤ 6057 + loadAfter 3 leg := by
  apply load_floor
  have bound := contact_floor c
  have walk := admissible path
  omega

/-- A boundary case in the relaxed model, without a claim of reachability.
An entry one frame later misses the earlier load even at zero health. -/
theorem boundary :
    7330 + framesLeft .left ⟨290, 224⟩ + 2 = 7519 ∧
    6057 + loadAfter 3 ⟨1461, 0, 128⟩ = 8433 ∧
    6057 + loadAfter 3 ⟨1462, 0, 128⟩ = 8444 ∧
    6057 + loadAfter 3 ⟨1472, 1, 128⟩ = 8444 := by decide

end Lemurs.NES.Games.KungFu.Route.Giant
