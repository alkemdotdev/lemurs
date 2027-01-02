import Init

/-! A lower bound from the first Mr. X hit of the 3:30.287 run.
A budget ends after the walk just before a possible second hit. It can also
describe an earlier prefix before the first distance reset. See Retreat.md
for the cartridge assumptions. We allow both odd and even hit rows. -/
namespace Lemurs.NES.Games.KungFu.Route.Retreat

/-- The first retreat ended on frame 12,915 at x = 254 px and fraction 64.
A completed block or jump can move Mr. X back 9 px. Each remaining update
may add 85/256 px. The field bossX bounds the entire path from below. -/
structure Budget where
  row : Nat
  guards : Nat
  jumps : Nat
  walks : Nat
  bossX : Nat
  elapsed : row = 12915 + 14 * guards + 22 * jumps + walks
  leftmost : 254 ≤ bossX + 9 * (guards + jumps) + (64 + 85 * walks) / 256

/-- On any prefix that leaves enough time to improve the recorded stairs,
the gap cannot reach the 65 px threshold that clears the remaining wait. -/
theorem gap (b : Budget) (playerX : Nat)
    (moving : 256 * playerX ≤ 256 * 79 + 255 + 288 * (13122 - b.row))
    (inTime : b.row ≤ 13122) :
    playerX ≤ b.bossX + 58 := by
  have time := b.elapsed
  have position := b.leftmost
  by_cases noWalk : b.walks = 0 <;> omega

/-- The timer runs before a new wait is written. The first tick after the
initial retreat falls on frame 12,924. A reset on that row misses the tick. -/
def fourthTick (reset : Nat) : Nat :=
  12924 + 11 * ((reset + 11 - 12924) / 11) + 33

/-- A leftward step starts at least 19 px ahead of the lowest possible
boss position. Give Thomas the maximum fraction (255), then grant full
speed even on the hit row and every later update through the stairs.
Assume the fourth tick is due by the time of the hit. -/
theorem bound (b : Budget) (stairs reset : Nat)
    (blocks : 12915 + 14 * b.guards ≤ reset)
    (waited : fourthTick reset ≤ b.row + 1)
    (after : b.row < stairs)
    (moving : 256 * (b.bossX + 19) ≤ 256 * 79 + 255 + 288 * (stairs - b.row)) :
    13115 ≤ stairs := by
  have time := b.elapsed
  have position := b.leftmost
  have timer : 12957 + 11 * ((2 + 14 * b.guards) / 11) ≤ b.row + 1 := by
    unfold fourthTick at waited
    omega
  clear blocks waited
  have guards : b.guards = 0 ∨ b.guards = 1 ∨ 2 ≤ b.guards := by omega
  have jumps : b.jumps = 0 ∨ b.jumps = 1 ∨ b.jumps = 2 ∨ 3 ≤ b.jumps := by omega
  rcases guards with g | g | g <;> rcases jumps with j | j | j | j <;> try omega
  -- With no blocks and one jump, separate the first eligible walk count
  -- so that the whole-pixel carry rounds in the right direction.
  by_cases edge : b.walks = 19 <;> omega

/-- The arithmetic alone admits these numbers. A legal sequence of
controller inputs would still have to realize the corresponding motion. -/
theorem relaxed_example :
    ∃ b : Budget, b.row = 12956 ∧ b.bossX = 239 ∧
      12915 + 14 * b.guards ≤ 12915 ∧ fourthTick 12915 ≤ b.row + 1 ∧
      256 * (b.bossX + 19) ≤ 256 * 79 + 255 + 288 * (13115 - b.row) := by
  exact ⟨⟨12956, 0, 1, 19, 239, rfl, by decide⟩, by decide⟩

end Lemurs.NES.Games.KungFu.Route.Retreat
