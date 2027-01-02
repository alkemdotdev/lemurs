import Std

/-! What Mac's punch takes from an opponent who is not hitting back in the same
    picture (`$81B2` in bank 7). -/
namespace Lemurs.NES.Games.PunchOut.Mechanics

structure Punch where
  /-- `$75`. Mac's scripts set it when the punch reaches. -/
  strength : Nat
  /-- The opponent's guard against this punch, from `$B6`–`$B9`. -/
  guard : Nat := 0
  /-- `$5B`. Mac started this punch during a stun with hits left. -/
  followUp : Bool := false
  /-- `$4A`, the pictures of stun that are left. -/
  stun : Nat := 0
  /-- `$05C5`, what each follow-up takes during a stun. -/
  combo : Nat := 1
  deriving Repr

/-- The points the opponent loses. A guard of 8 or more stops any ordinary punch. -/
def damage (p : Punch) : Nat :=
  if p.followUp && p.stun != 0 then if p.guard == 0 then p.combo else 0
  else if p.guard ≥ 128 then 0
  else p.strength - p.guard

/-- The opponent's health after the punch. He falls at 0. -/
def healthAfter (health : Nat) (p : Punch) : Nat := health - damage p

/-- During a stun the strength of a follow-up does not matter. -/
theorem follow_up (p : Punch) (f : p.followUp = true) (s : p.stun ≠ 0) (g : p.guard = 0) :
    damage p = p.combo := by simp [damage, f, s, g]

/-- A follow-up does full damage once the stun timer reaches 0. -/
theorem stun_over (p : Punch) (s : p.stun = 0) (g : p.guard < 128) :
    damage p = p.strength - p.guard := by
  simp [damage, s, Nat.not_le.mpr g]

-- Mac's punch to the face has strength 5 against Tyson.
#guard damage { strength := 5, followUp := true, stun := 1 } == 1
#guard damage { strength := 5, followUp := true, stun := 0 } == 5
#guard damage { strength := 5, stun := 0xbd } == 5
#guard damage { strength := 5, guard := 8 } == 0

end Lemurs.NES.Games.PunchOut.Mechanics
