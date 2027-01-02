import Lemurs.NES.Games.KungFu.Route.Recovery
import Lemurs.NES.Games.KungFu.Route.Freeze
import Lemurs.NES.Games.KungFu.Route.Wizard
import Lemurs.NES.Games.KungFu.Route.MrX

/-! Two optional restrictions on ordinary routes. They describe fight
sequences, not the set of all ways to reach the stairs. -/
namespace Lemurs.NES.Games.KungFu.Route.Loss

/-- Mark only the Wizard's stopped walks after the initial update.
Unmarked steps have the usual speed limit. -/
inductive Marked : Walker → Nat → Nat → Prop where
  | exit {p} (near : distance .right p ≤ 288) : Marked p 1 0
  | walk {p q n k} (legal : distance .right p - distance .right q ≤ 288)
      (later : Marked q n k) : Marked p (1 + n) k
  | wait {p n k} (later : Marked p n k) : Marked p (1 + n) (1 + k)

theorem marked_cost {p n k} (steps : Marked p n k) :
    Crossing .right p n (288 * k) := by
  induction steps with
  | exit near => exact .exit near
  | walk legal _ ih =>
    simpa using Crossing.segment (ticks := 1) (cost := 0) (by simpa using legal) ih
  | wait _ ih =>
    rw [Nat.mul_add, Nat.mul_one]
    exact Crossing.segment (ticks := 1) (cost := 288) (by omega) ih

/-- The first timed update consumes the empty saved direction. Every
stopped walk in the punch sequence has a distinct mark in the remaining
crossing. The timing of all other motion is unrestricted. -/
def Fourth (play : Nat) : Prop :=
  ∃ (u : Freeze.Updates) (n k : Nat), play = 1 + n ∧ Wizard.Knockout k ∧
    Marked (Freeze.pair (entrance .right) none (Freeze.start .right) u) n k

theorem fourth_minimum (d : Leg) (path : Fourth d.play) :
    3035 ≤ loadAfter 4 d + 159 := by
  obtain ⟨u, n, k, clock, fight, steps⟩ := path
  have cost := minimum (Freeze.cold_cost u (marked_cost steps))
  have count := Wizard.minimum fight
  have timing : travel (charge 43 0) ≤ d.play := by
    unfold travel charge at *
    omega
  have best := earliest 4 _ _ timing
  have floor : loadAfter 4 (favorable (travel (charge 43 0))) = 2876 := by decide
  omega

/-- Permit uninterrupted progress outside the selected fight intervals. -/
def between (p q : Walker) (frames : Nat) : Prop :=
  distance .left p - distance .left q ≤ 288 * (frames : Int)

private theorem before {p q : Walker} {m n k : Nat}
    (gap : between p q m) (later : Crossing .left q n k) :
    Crossing .left p (m + n) k := by
  simpa using Crossing.segment (ticks := m) (cost := 0) (by simpa [between] using gap) later

/-- Walk through a cold start, eight scans with Mr. X holding his ground,
ten updates recovering from a grounded hit and two updates after a later
landing. Each interval ends at or before the next one begins. A route
that avoids the hit or jumps differently can fall outside this family. -/
def Fifth (play : Nat) : Prop :=
  ∃ (u v : Freeze.Updates) (g : Freeze.Gate) (boss : Int) (p q r s : Walker)
      (requests : Nat → Option Physics.Walk.Direction) (a b c z : Nat),
    play = 1 + (a + (8 + (b + (10 + (c + (2 + z)))))) ∧
    between (Freeze.pair (entrance .left) none (Freeze.start .left) u) p a ∧
    boss < p.x ∧ MrX.room boss p ≤ 928 ∧ MrX.Held boss p q 8 ∧
    between q r b ∧ between (MrX.afterHit r requests 10).player s c ∧
    Freeze.Landed g ∧ Crosses .left (Freeze.pair s none g v) z

theorem fifth_minimum {play} (path : Fifth play) : 1427 ≤ play + 2 := by
  obtain ⟨u, v, g, boss, p, q, r, s, requests, a, b, c, z, rfl,
    first, ahead, room, held, second, third, landed, last⟩ := path
  have landing := Freeze.landing_cost v landed (free last)
  have locked := MrX.charge_recovery r requests (before third landing)
  have reaction := MrX.charge_reaction ahead room held (before second locked)
  have total := minimum (Freeze.cold_cost u (before first reaction))
  unfold travel at total
  omega

/-- Keep free passage on floors 1–3. The two later floors cost at least
33 and 17 extra frames respectively on this class of routes. -/
theorem two_fights {a b c d : Leg} {last : Nat}
    (first : Crosses .left (entrance .left) a.play)
    (second : Crosses .right (entrance .right) b.play)
    (third : Crosses .left (entrance .left) c.play)
    (fourth : Fourth d.play) (fifth : Fifth last) :
    12468 ≤ elapsed a b c d last := by
  have h1 : 2343 ≤ loadAfter 1 a := load_minimum 1 a (hall_minimum first)
  have h2 : 2843 ≤ loadAfter 2 b := load_minimum 2 b (hall_minimum second)
  have h3 : 2343 ≤ loadAfter 3 c := load_minimum 3 c (hall_minimum third)
  have h4 := fourth_minimum d fourth
  have h5 := fifth_minimum fifth
  unfold elapsed afterFourthLoad
  omega

theorem controls :
    split 4 (charge 42 0) = 3024 ∧ split 4 (charge 43 0) = 3035 ∧
    split 5 (charge 17 0) = 1427 ∧
    bound ⟨0, 0, 0, charge 43 0, charge 17 0⟩ = 12468 ∧
    bound ⟨0, 0, 0, 0, 0⟩ = 12418 := by decide

end Lemurs.NES.Games.KungFu.Route.Loss
