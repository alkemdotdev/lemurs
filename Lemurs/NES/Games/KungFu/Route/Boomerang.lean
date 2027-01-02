import Lemurs.NES.Games.KungFu.Route.Freeze
import Lemurs.NES.Games.KungFu.Route.Second
import Lemurs.NES.Games.KungFu.Physics.Boss
import Lemurs.NES.Games.KungFu.Physics.Arc

/-! The stationary boomerang thrower. Costs concern the two jump kicks,
with unimpeded walking through all other obstacles. -/
namespace Lemurs.NES.Games.KungFu.Route.Boomerang
open Physics Physics.Walk

/-- A jump kick becomes active immediately. The melee check precedes the
animation update that ends the attack. Count offsets within the first flight. -/
def active (y i : Nat) : Prop :=
  i = 0 ∨ (Arc.coast (Arc.tick (Arc.strike ⟨.jumping, 4, 0, y⟩)) (i - 1)).phase = .attacking

instance (y i : Nat) : Decidable (active y i) := by unfold active; infer_instance

theorem last_hit (y : Nat) (height : y = 108 ∨ y = 112) :
    ∀ i : Fin 17, active y i.val → i.val ≤ 7 := by
  rcases height with h | h <;> subst y <;> decide

/-- Time from the first active kick through landing. A changed pose inhibits
the first opportunity to relaunch. The new kick can hit on acceptance. -/
structure Kicks (gap : Nat) where
  offset : Fin 17
  y : Nat
  height : y = 108 ∨ y = 112
  first : active y offset.val
  relaunch : Nat
  redraw : 2 ≤ relaunch
  delay : Nat
  kick : Jump.accepts delay = true
  second : Nat
  clock : offset.val + gap = 17 + relaunch + delay + second

theorem separation {gap : Nat} (k : Kicks gap) : 22 ≤ gap := by
  have h : 10 ≤ k.delay := by
    by_cases early : 10 ≤ k.delay
    · exact early
    have bad := Jump.first_air ⟨k.delay, by omega⟩
    exact Bool.noConfusion (k.kick.symm.trans bad)
  have last := last_hit _ k.height k.offset k.first
  have redraw := k.redraw
  have clock := k.clock
  omega

/-- Right moves are permitted only when the stationary thrower is more
than 8 px ahead. Other slots may stop Thomas earlier. -/
inductive Held (boss : Int) : Walker → Walker → Nat → Prop where
  | start (p : Walker) : Held boss p p 0
  | step {p q n d} (earlier : Held boss p q n)
      (allowed : d = some Direction.right → q.x + 8 < boss) :
      Held boss p (move q d) (n + 1)

theorem wall {p q n boss} (steps : Held boss p q n) :
    q.x ≤ max p.x (boss - 7) := by
  induction steps with
  | start => omega
  | @step q n d _ allowed ih =>
    have h := (Prod.mk.injEq ..).mp (advance_eq q.fraction)
    have hf := q.fraction.toNat_lt
    rcases d with _ | (_ | _) <;> simp [move, step] at * <;> omega

/-- On the first contact Thomas can be 23 px away. On the last step
before the knockout he can be at most 16 px farther right. Even crediting
255 units of fraction gives 4,351 units of progress. In 22 frames that
costs at least 1,985 units. Charge the cold start and the final landing
separately. The first landing is already inside the contact interval. -/
theorem no_earlier_load (c : Leg) (p q r : Walker) (boss scroll : Int)
    (a k b n : Nat) (u v : Freeze.Updates) (g : Freeze.Gate)
    (clock : c.play = 1 + a + k + b + 2 + n)
    (approach : distance .right (Freeze.pair (entrance .right) none (Freeze.start .right) u)
      - distance .right p ≤ 288 * (a : Int))
    (inside : p.x - scroll < 230)
    (contact : Boss.connects .boomerang (boss - scroll) 135 2
      (p.x - scroll) true .jumpKick = true)
    (attacks : Kicks k) (guard : Held boss p q k)
    (coast : distance .right q - distance .right r ≤ 288 * (b : Int))
    (land : Freeze.Landed g)
    (finish : Crosses .right (Freeze.pair r none g v) n) :
    5898 ≤ 3044 + loadAfter 2 c := by
  have delay := separation attacks
  have reach := ((Boss.jump_kick_right _ _ inside).mp contact).2
  have stop := wall guard
  have edge : distance .right p - distance .right q + 1985 ≤ 288 * (k : Int) := by
    have fp := p.fraction.toNat_lt
    have fq := q.fraction.toNat_lt
    simp only [distance, toward]
    omega
  have s₁ := Freeze.landing_cost v land (Loss.free finish)
  have s₂ := Loss.Crossing.segment (ticks := b) (cost := 0) (by simpa using coast) s₁
  have s₃ := Loss.Crossing.segment (ticks := k) (cost := 1985) (by simpa using edge) s₂
  have s₄ := Loss.Crossing.segment (ticks := a) (cost := 0) (by simpa using approach) s₃
  have minimum := Loss.minimum (Freeze.cold_cost u s₄)
  unfold Loss.travel at minimum
  by_cases earlier : 5898 ≤ 3044 + loadAfter 2 c
  · exact earlier
  have deadline := second_deadline c (by omega)
  omega

/-- The fastest ordinary schedule under these timing assumptions. -/
def tight : Kicks 22 :=
  ⟨⟨7, by decide⟩, 112, .inr rfl, by decide, 2, by decide, 10, by decide, 0, rfl⟩

/-- In the reference, Thomas starts the kick on frame 4,278 and hits on
frame 4,285. He lands on frame 4,295, jumps again on frame 4,298 and
hits on frame 4,309. -/
def observed : Kicks 24 :=
  ⟨⟨7, by decide⟩, 112, .inr rfl, by decide, 3, by decide, 11, by decide, 0, rfl⟩

theorem boundary :
    Loss.travel (288 + 1985 + 576) = 1418 ∧
    Loss.travel (288 + 1985 + 288) = 1417 := by decide

end Lemurs.NES.Games.KungFu.Route.Boomerang
