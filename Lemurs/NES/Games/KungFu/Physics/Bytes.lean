import Lemurs.Hardware.MOS6502.Execute

/-! The NES CPU adds in binary even when the decimal flag is set. -/
namespace Lemurs.NES.Games.KungFu.Physics.Bytes

open Lemurs.Hardware.MOS6502

private theorem mask_or (a b m : UInt8) :
    (a ||| b) &&& m = (a &&& m) ||| (b &&& m) :=
  UInt8.eq_of_toBitVec_eq (BitVec.and_or_distrib_right (x := a.toBitVec)
    (y := b.toBitVec) (z := m.toBitVec))

theorem withNZ_carry (p a : UInt8) : withNZ p a &&& 1 = p &&& 1 := by
  unfold withNZ
  split <;> simp [mask_or, UInt8.and_assoc, show (125 : UInt8) &&& 1 = 1 from rfl,
    show (128 : UInt8) &&& 1 = 0 from rfl, show (2 : UInt8) &&& 1 = 0 from rfl]

private theorem sign_bit (a : UInt8) : (a &&& 128 == 0) = decide (a < 128) := by
  apply Bool.eq_iff_iff.mpr
  simp only [beq_iff_eq, decide_eq_true_eq, ← UInt8.toNat_inj, UInt8.lt_iff_toNat_lt]
  change a.toNat &&& 128 = 0 ↔ a.toNat < 128
  have hi : (a.toNat &&& 128) / 128 = a.toNat / 128 % 2 :=
    Nat.and_div_two_pow (n := 7) |>.trans (Nat.and_two_pow_sub_one_eq_mod _ 1)
  have lo : (a.toNat &&& 128) % 128 = 0 :=
    Nat.and_mod_two_pow (n := 7) |>.trans (Nat.and_zero _)
  have := a.toNat_lt
  omega

theorem withNZ_sign (p a : UInt8) : (withNZ p a &&& 0x80 == 0) = decide (a < 128) := by
  unfold withNZ
  split <;> simp [mask_or, UInt8.and_assoc, sign_bit, show (125 : UInt8) &&& 128 = 0 from rfl,
    show (2 : UInt8) &&& 128 = 0 from rfl]

theorem withNZ_zero (p a : UInt8) : (withNZ p a &&& 2 != 0) = (a == 0) := by
  unfold withNZ
  cases a == 0 <;> simp [mask_or, UInt8.and_assoc, show (125 : UInt8) &&& 2 = 0 from rfl,
    show (128 : UInt8) &&& 2 = 0 from rfl]

theorem compare_zero (r : Registers) (a b : UInt8) :
    ((compareReg r a b).p &&& 2 != 0) = (a == b) := by
  simp only [compareReg, withNZ_zero]
  apply Bool.eq_iff_iff.mpr
  simp only [beq_iff_eq, ← UInt8.toNat_inj, UInt8.toNat_sub, UInt8.toNat_ofNat]
  have := a.toNat_lt
  have := b.toNat_lt
  omega

theorem xor_ff (a : UInt8) : a ^^^ 255 = ~~~a := UInt8.xor_neg_one

theorem set_carry (p : UInt8) : setFlag p 1 true &&& 1 = 1 := by
  apply UInt8.eq_of_toBitVec_eq
  ext i hi
  simp [setFlag]
  grind

theorem clear_carry (p : UInt8) : setFlag p 1 false &&& 1 = 0 := by
  simp [setFlag, UInt8.and_assoc]

private theorem sum_carry (p a : UInt8) (c v : Bool) :
    withNZ (setFlag (setFlag p 1 c) 0x40 v) a &&& 1 = if c then 1 else 0 := by
  rw [withNZ_carry]
  have h (x : UInt8) : setFlag x 64 v &&& 1 = x &&& 1 := by
    cases v <;>
      simp [setFlag, mask_or, UInt8.and_assoc, show (64 : UInt8) &&& 1 = 0 from rfl,
        show ~~~(64 : UInt8) &&& 1 = 1 from rfl]
  rw [h]
  cases c <;> simp [set_carry, clear_carry]

theorem adc_a (r : Registers) (d : UInt8) :
    (adc .nes r d).a.toNat = (r.a.toNat + d.toNat + (r.p &&& 1).toNat) % 256 := by
  change (r.a.toUInt16 + d.toUInt16 + (r.p &&& 1).toUInt16).toUInt8.toNat = _
  simp only [UInt16.toNat_toUInt8, UInt16.toNat_add, UInt8.toNat_toUInt16]
  omega

theorem adc_carry (r : Registers) (d : UInt8) :
    (adc .nes r d).p &&& 1 =
      if r.a.toNat + d.toNat + (r.p &&& 1).toNat > 255 then 1 else 0 := by
  refine (sum_carry _ _ _ _).trans ?_
  simp only [decide_eq_true_eq, gt_iff_lt, UInt16.lt_iff_toNat_lt, UInt16.toNat_ofNat,
    UInt16.toNat_add, UInt8.toNat_toUInt16]
  have := r.a.toNat_lt
  have := d.toNat_lt
  have := (r.p &&& 1).toNat_lt
  split <;> split <;> first | rfl | omega

theorem sbc_a (r : Registers) (d : UInt8) :
    (sbc .nes r d).a.toNat = (r.a.toNat + (255 - d.toNat) + (r.p &&& 1).toNat) % 256 := by
  change (adc .nes r (~~~d)).a.toNat = _
  rw [adc_a, UInt8.toNat_not]
  rfl

theorem sbc_carry (r : Registers) (d : UInt8) :
    (sbc .nes r d).p &&& 1 =
      if r.a.toNat + (255 - d.toNat) + (r.p &&& 1).toNat > 255 then 1 else 0 := by
  change (adc .nes r (~~~d)).p &&& 1 = _
  rw [adc_carry, UInt8.toNat_not]
  rfl

theorem sbc_sign (r : Registers) (d : UInt8) :
    ((sbc .nes r d).p &&& 0x80 == 0) = decide ((sbc .nes r d).a < 128) := by
  exact withNZ_sign _ _

end Lemurs.NES.Games.KungFu.Physics.Bytes
