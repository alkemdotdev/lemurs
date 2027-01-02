import Init

/-! Earliest stairs after a second jump kick on floor 5.
The hypotheses in SecondKick.md concern the actual movement rules.
This proof combines accounting inequalities, without assuming that every
reachable NES state satisfies them. -/
namespace Lemurs.NES.Games.KungFu.Route.SecondKick

/-- There are no backward walking updates at the end of a retreat or on the
following approach update. We only need to account for one such pair. -/
def disjointPair (launch t : Nat) : Prop :=
  t + 1 < launch ∨ launch + 21 < t

/-- A 22-update jump starting on an even update cannot cover any part of
*both* the first and last intermediate retreat ticks plus their next updates. -/
theorem pair (launch : Nat) (even : launch % 2 = 0) :
    disjointPair launch 12924 ∨ disjointPair launch 12946 := by
  unfold disjointPair
  omega

/-- The last slow update before the attack is 12,957 + 11 × delay.
All partial retreat distance counts towards a possible whole pixel.
For the first window, if the only displacement is one jump, reserve
each pair of idle rows outside the jump as described in SecondKick.md. -/
structure Flight where
  delay : Nat
  guards : Nat
  jumps : Nat
  walks : Nat
  idle : Nat
  barrier : Nat
  phase : Nat
  notice : Nat
  ko : Nat
  controls : 14 * guards + 22 * jumps + walks + idle < 42 + 11 * delay
  lastBlock : 14 * guards + 34 ≤ 42 + 11 * delay
  oneJump : delay = 0 → guards = 0 → jumps = 1 →
    ∃ launch, launch % 2 = 0 ∧
      (disjointPair launch 12924 → 2 ≤ idle) ∧ (disjointPair launch 12946 → 2 ≤ idle)
  retreat : 254 ≤ barrier + 9 * (guards + jumps) + (64 + 85 * walks) / 256
  choose : 12957 + 11 * delay ≤ phase
  overlap : phase ≤ notice
  duck : phase = 12957 → phase < notice
  turn : notice % 2 = 1
  damage : notice + 2 ≤ ko

theorem firstWindow (b : Flight) : 12961 ≤ b.ko ∧ 12957 + 11 * b.delay + 2 ≤ b.ko := by
  have choose := b.choose
  have overlap := b.overlap
  have duck := b.duck
  have turn := b.turn
  have damage := b.damage
  omega

/-- At the first retreat Thomas is at 281 px with fraction 224. On
later updates he either loses no distance or has to start outside the
18 px gate. Distances are in units of 1/256 px from the trigger at 79 px. -/
inductive Behind (x : Nat) : Nat → Prop where
  | begin (start : x ≤ 254) : Behind x ((281 - 79) * 256 - 224)
  | stay {d e} (prior : Behind x d) (stationary : d ≤ e) : Behind x e
  | approach {d e} (prior : Behind x d)
      (gate : 256 * (x + 19) ≤ 256 * 79 + 255 + d)
      (speed : d ≤ 288 + e) : Behind x e

theorem margin {x d} (path : Behind x d) :
    256 * (x + 19) ≤ 256 * 79 + 255 + 288 + d := by
  induction path <;> omega

/-- Grant one last full-speed step over the barrier, two landing stalls
and unrestricted forward movement for every other step after the KO. -/
theorem earliest (b : Flight) (stairs remaining : Nat)
    (landing : stairs = b.ko + 1 + 2 + remaining)
    (speed : 256 * (b.barrier + 19) ≤ 256 * 79 + 255 + 288 * (1 + remaining)) :
    13123 ≤ stairs := by
  have timeline := b.controls
  have boss := b.retreat
  obtain ⟨crouch, contact⟩ := firstWindow b
  have timer := b.lastBlock
  by_cases initial : b.delay = 0
  · have g : b.guards = 0 := by omega
    by_cases j : b.jumps = 1
    · obtain ⟨f, even, h, k⟩ := b.oneJump initial g j
      have gap := (pair _ even).elim h k
      omega
    · omega
  · by_cases d : b.delay = 1
    · by_cases g : b.guards = 0 <;> omega
    · omega

/-- After the lethal hit, one more walk still sees the old barrier.
Then both ordinary landing updates must be spent before stair entry. -/
theorem finish (b : Flight) (remaining d : Nat)
    (throughNextWalk : Behind b.barrier d)
    (speed : d ≤ 288 * remaining) :
    13125 ≤ b.ko + 1 + 2 + remaining + 2 := by
  have h := margin throughNextWalk
  have stairs := earliest b (b.ko + 1 + 2 + remaining) remaining rfl (by omega)
  omega

/-- The actual attack schedule attains the arithmetic minimum. -/
theorem observed :
    ∃ b : Flight, b.delay = 0 ∧ b.guards = 0 ∧ b.jumps = 1 ∧
      b.walks = 17 ∧ b.barrier = 240 ∧ b.ko = 12961 ∧
      13123 = b.ko + 1 + 2 + 159 ∧
      256 * (b.barrier + 19) ≤ 256 * 79 + 255 + 288 * (1 + 159) := by
  let flight : Flight :=
    ⟨0, 0, 1, 17, 2, 240, 12958, 12959, 12961, by decide, by decide,
     fun _ _ _ => ⟨12930, rfl, fun _ => by decide, fun _ => by decide⟩,
     by decide, by decide, by decide, by decide, by decide, by decide⟩
  exact ⟨flight, by decide⟩

end Lemurs.NES.Games.KungFu.Route.SecondKick
