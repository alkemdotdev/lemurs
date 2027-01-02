import Lemurs.NES.Games.KungFu.Physics.Walk

/-! Ordinary walking from world X coordinates at the time of the six-slot scan. -/
namespace Lemurs.NES.Games.KungFu.Physics.Geometry

/-- The distance update at $B9D8–$BA0C complements a negative difference.
Otherwise it decrements only the low byte, so a tie stores 255. -/
def stored (player actor : UInt16) : UInt16 :=
  let delta := actor - player
  if delta ≥ 0x8000 then ~~~delta
  else delta / 256 * 256 + (delta.toUInt8 - 1).toUInt16

/-- An actor blocks only when strictly ahead and within the inclusive limit for its kind. -/
def blocks (d : Walk.Direction) (player actor : UInt16) (kind : UInt8) : Bool :=
  match d with
  | .right => player < actor && actor.toNat - player.toNat ≤ (Walk.limit kind).toNat
  | .left => actor < player && player.toNat - actor.toNat ≤ (Walk.limit kind).toNat

private theorem limit_bound (kind : UInt8) : Walk.limit kind ≤ 18 := by
  unfold Walk.limit
  split <;> decide

/-- With both coordinates below 32768 the sign bit gives the order for unequal X.
A low byte that wraps to 255 always exceeds the largest walking limit. -/
private theorem below_iff (player actor limit : UInt16)
    (hp : player < 32768) (ha : actor < 32768) (hl : limit ≤ 18) :
    stored player actor < limit ↔
      (player < actor ∧ actor.toNat - player.toNat ≤ limit.toNat) ∨
      (actor < player ∧ player.toNat - actor.toNat ≤ limit.toNat) := by
  unfold stored
  dsimp only
  split <;>
    simp only [ge_iff_le, UInt16.lt_iff_toNat_lt, UInt16.le_iff_toNat_le, UInt16.toNat_add,
      UInt16.toNat_mul, UInt16.toNat_div, UInt16.toNat_not, UInt8.toNat_toUInt16, UInt8.toNat_sub,
      UInt16.toNat_toUInt8, UInt16.toNat_sub, UInt16.toNat_ofNat, UInt8.toNat_ofNat,
      UInt16.size, Nat.reducePow, Nat.reduceMod] at * <;>
    omega

/-- A tie counts as left in the side test but cannot pass the distance test. -/
theorem blocks_iff (d : Walk.Direction) (player actor : UInt16) (kind : UInt8)
    (hp : player < 32768) (ha : actor < 32768) :
    Walk.blocks d ⟨kind, Walk.leftOfPlayer player actor, stored player actor⟩ = true ↔
      blocks d player actor kind = true := by
  have opposite : (Walk.Direction.right == Walk.Direction.left) = false := by decide
  cases d <;>
    simp [Walk.blocks, Walk.leftOfPlayer, blocks, opposite,
      below_iff player actor _ hp ha (limit_bound kind)] <;>
    simp only [UInt16.lt_iff_toNat_lt, UInt16.le_iff_toNat_le] <;> omega

def permitted (prior : Option Walk.Direction) (player : UInt16)
    (actors : Fin 6 → UInt16) (kinds : Fin 6 → UInt8) : Option Walk.Direction :=
  prior.filter fun d => !(List.finRange 6).any (fun i => blocks d player (actors i) (kinds i))

/-- Assume all six stored distances and side flags come from the same positions. -/
theorem permitted_eq (prior : Option Walk.Direction) (player : UInt16)
    (actors : Fin 6 → UInt16) (kinds : Fin 6 → UInt8)
    (hp : player < 32768) (ha : ∀ i, actors i < 32768) :
    Walk.permitted prior (fun i =>
      ⟨kinds i, Walk.leftOfPlayer player (actors i), stored player (actors i)⟩) =
      permitted prior player actors kinds := by
  unfold Walk.permitted permitted
  congr 1
  funext d
  have same (i : Fin 6) :
      Walk.blocks d ⟨kinds i, Walk.leftOfPlayer player (actors i), stored player (actors i)⟩ =
        blocks d player (actors i) (kinds i) :=
    Bool.eq_iff_iff.mpr (blocks_iff d player (actors i) (kinds i) hp (ha i))
  simp only [same]

theorem controls :
    Walk.leftOfPlayer 300 300 = true ∧ stored 300 300 = 255 ∧
    blocks .left 300 300 7 = false ∧ blocks .right 300 300 7 = false ∧
    stored 300 556 = 511 ∧ stored 300 44 = 255 ∧
    blocks .right 300 556 7 = false ∧ blocks .left 300 44 7 = false ∧
    blocks .right 300 318 6 = false ∧ blocks .right 300 318 7 = true ∧
    blocks .left 300 282 7 = true ∧ blocks .left 300 281 7 = false := by decide

end Lemurs.NES.Games.KungFu.Physics.Geometry
