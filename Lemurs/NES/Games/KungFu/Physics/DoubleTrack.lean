import Lemurs.NES.Games.KungFu.Physics.Bytes
import Lemurs.NES.Games.KungFu.Physics.Geometry

/-! Floor 4, movement path at $D2A3–$D2F6. Only the double's world position
is observed. The caller has already tested Thomas's walk flag at $D293. -/
namespace Lemurs.NES.Games.KungFu.Physics.DoubleTrack

open Lemurs.Hardware.MOS6502

/-- The two CLC / ADC pairs both ignore the incoming carry. -/
private def add (a b : UInt8) : Registers :=
  adc .nes ⟨0, a, 0, 0, 0, 0⟩ b

/-- $D2AC–$D2BC. A nonzero facing byte selects the negated low
byte. The sign of that result determines whether the page decrements. -/
private def bias (hi offset facing : UInt8) : UInt8 × UInt8 :=
  if facing = 0 then (hi, offset)
  else
    let neg := add (offset ^^^ 255) 1
    (if neg.p &&& 128 = 0 then hi else hi - 1, neg.a)

/-- $D2BE–$D2C7. A low-byte carry increments the adjusted page. -/
def place (hi lo offset facing : UInt8) : UInt8 × UInt8 :=
  let (page, delta) := bias hi offset facing
  let sum := add delta lo
  (if sum.p &&& 1 = 0 then page else page + 1, sum.a)

def world (p : UInt8 × UInt8) : Int := 256 * (p.1.toNat : Int) + p.2.toNat

/-- $D2D1–$D2F6. BNE at $D2DB skips the upper cap on every page except 6. -/
def clamp (p : UInt8 × UInt8) : Int :=
  if p.1 < 4 then 1024
  else if p.1 = 6 ∧ 144 ≤ p.2 then 1680
  else world p

def follow (player : Int) (offset : Nat) (facing : UInt8) : Int :=
  clamp (place (player.toNat / 256).toUInt8 player.toNat.toUInt8 offset.toUInt8 facing)

theorem clamp_exact (p : UInt8 × UInt8) :
    clamp p = if 1792 ≤ world p then world p else max 1024 (min 1680 (world p)) := by
  have := p.2.toNat_lt
  simp only [clamp, world, UInt8.lt_iff_toNat_lt, UInt8.le_iff_toNat_le, ← UInt8.toNat_inj,
    UInt8.toNat_ofNat, Nat.reducePow, Nat.reduceMod]
  repeat' first | omega | split

private theorem add_eq (a b : UInt8) :
    (add a b).a.toNat = (a.toNat + b.toNat) % 256 ∧
    ((add a b).p &&& 1 = 0 ↔ a.toNat + b.toNat < 256) := by
  simp only [add, Bytes.adc_a, Bytes.adc_carry, UInt8.zero_and, UInt8.toNat_zero, Nat.add_zero]
  split <;> simp <;> omega

private theorem neg_eq (offset : UInt8) :
    let neg := add (offset ^^^ 255) 1
    neg.a.toNat = (256 - offset.toNat) % 256 ∧
    (neg.p &&& 128 = 0 ↔ neg.a.toNat < 128) := by
  constructor
  · rw [(add_eq _ _).1, Bytes.xor_ff, UInt8.toNat_not]
    have := offset.toNat_lt
    simp only [UInt8.toNat_ofNat, UInt8.size, Nat.reducePow, Nat.reduceMod]
    omega
  · let neg := add (offset ^^^ 255) 1
    have sign : (neg.p &&& 128 == 0) = decide (neg.a < 128) := by
      exact Bytes.withNZ_sign _ _
    simpa only [beq_iff_eq, decide_eq_true_eq, UInt8.lt_iff_toNat_lt,
      UInt8.toNat_ofNat, Nat.reducePow, Nat.reduceMod] using Bool.eq_iff_iff.mp sign

/-- The front figure adds the unsigned byte. The rear figure uses a
sign-extended negation. A value above 128 would put it in front. -/
def shift (offset facing : UInt8) : Int :=
  if facing = 0 then offset.toNat
  else if offset.toNat ≤ 128 then -(offset.toNat : Int) else 256 - offset.toNat

private theorem bias_eq (hi offset facing : UInt8) :
    world (bias hi offset facing) =
      (256 * (hi.toNat : Int) + shift offset facing) % 65536 := by
  have h := hi.toNat_lt
  have k := offset.toNat_lt
  have neg := neg_eq offset
  dsimp only at neg
  simp only [bias, shift, world, neg.2]
  split
  · simp only
    omega
  · simp only [neg.1]
    split <;> split <;> try simp only [UInt8.toNat_sub, UInt8.toNat_ofNat, Nat.reducePow, Nat.reduceMod]
    all_goals omega

private theorem carry_eq (page delta lo : UInt8) :
    let sum := add delta lo
    world (if sum.p &&& 1 = 0 then page else page + 1, sum.a) =
      (world (page, delta) + lo.toNat) % 65536 := by
  have := page.toNat_lt
  have := delta.toNat_lt
  have := lo.toNat_lt
  simp only [world, (add_eq _ _).1, (add_eq _ _).2]
  split <;> try simp only [UInt8.toNat_add, UInt8.toNat_ofNat, Nat.reducePow, Nat.reduceMod]
  all_goals omega

theorem place_eq (hi lo offset facing : UInt8) :
    world (place hi lo offset facing) =
      (world (hi, lo) + shift offset facing) % 65536 := by
  unfold place
  have h := carry_eq (bias hi offset facing).1 (bias hi offset facing).2 lo
  rw [bias_eq] at h
  simp only [world] at h ⊢
  omega

/-- The page clamp applies after the 16-bit position has wrapped. -/
theorem follow_eq (player : Int) (offset : Nat) (facing : UInt8)
    (low : 0 ≤ player) (high : player < 65536) :
    follow player offset facing =
      let pos := (player + shift offset.toUInt8 facing) % 65536
      if 1792 ≤ pos then pos else max 1024 (min 1680 pos) := by
  have original : world ((player.toNat / 256).toUInt8, player.toNat.toUInt8) = player := by
    simp only [world, Nat.toUInt8, UInt8.toNat_ofNat']
    omega
  rw [follow, clamp_exact, place_eq, original]

/-- The largest safe offset depends on Thomas's current position. -/
theorem safe_iff (player : Int) (offset : Nat) (low : 1024 ≤ player)
    (high : player ≤ 1668) (byte : offset < 256) :
    follow player offset 0 ≤ 1680 ↔ player + (offset : Int) < 1792 := by
  rw [follow_eq _ _ _ (by omega) (by omega)]
  simp only [shift, if_true, Nat.toUInt8, UInt8.toNat_ofNat', Nat.reducePow,
    Nat.mod_eq_of_lt byte]
  split <;> omega

/-- A player no farther than 1,668 px from the left and any offset up
through 123 px remain on page 6 or below. -/
theorem follow_front (player : Int) (offset : Nat)
    (low : 1024 ≤ player) (high : player ≤ 1668) (small : offset ≤ 123) :
    follow player offset 0 = min 1680 (player + (offset : Int)) := by
  rw [follow_eq _ _ _ (by omega) (by omega)]
  simp only [shift, if_true, Nat.toUInt8, UInt8.toNat_ofNat', Nat.reducePow,
    Nat.mod_eq_of_lt (show offset < 256 by omega)]
  split <;> omega

theorem front_between (player : Int) (offset : Nat)
    (low : 1024 ≤ player) (high : player ≤ 1668) (small : offset ≤ 123)
    (positive : 0 < offset) :
    player < follow player offset 0 ∧ follow player offset 0 ≤ 1680 := by
  rw [follow_front _ _ low high small]
  omega

theorem follow_back (player : Int) (offset : Nat) (facing : UInt8)
    (low : 1024 ≤ player) (high : player ≤ 1668) (small : offset ≤ 128)
    (away : facing ≠ 0) :
    follow player offset facing = max 1024 (player - (offset : Int)) := by
  rw [follow_eq _ _ _ (by omega) (by omega)]
  simp only [shift, away, if_false, Nat.toUInt8, UInt8.toNat_ofNat', Nat.reducePow,
    Nat.mod_eq_of_lt (show offset < 256 by omega), small, if_true]
  split <;> omega

/-- $D201–$D206 copy only the low byte of the last measured gap.
A positive gap of exactly one page stores 511, whose low byte is 255. -/
theorem cached_gap (player wizard : UInt16) (ahead : player < wizard)
    (near : wizard.toNat ≤ player.toNat + 256) :
    (Geometry.stored player wizard).toUInt8.toNat + 1 = wizard.toNat - player.toNat := by
  have p := player.toNat_lt
  have w := wizard.toNat_lt
  simp only [Geometry.stored, ge_iff_le, UInt16.lt_iff_toNat_lt, UInt16.le_iff_toNat_le,
    UInt16.toNat_sub, UInt16.toNat_ofNat, Nat.reducePow, Nat.reduceMod] at *
  split
  · omega
  · simp only [UInt16.toNat_toUInt8, UInt16.toNat_add, UInt16.toNat_mul, UInt16.toNat_div,
      UInt16.toNat_sub, UInt16.toNat_ofNat, UInt8.toNat_toUInt16, UInt8.toNat_sub,
      UInt8.toNat_ofNat, Nat.reducePow, Nat.reduceMod]
    omega

/-- The distance flag is sampled before the double is created. A 96 px
gap at the later measurement already suffices to store 95 px. -/
theorem cached_limits (player wizard : UInt16)
    (far : player.toNat + 12 ≤ wizard.toNat) (near : wizard.toNat ≤ player.toNat + 100) :
    let offset := (Geometry.stored player wizard).toUInt8.toNat
    11 ≤ offset ∧ offset ≤ 99 ∧ (95 ≤ offset ↔ player.toNat + 96 ≤ wizard.toNat) := by
  have h := cached_gap player wizard (UInt16.lt_iff_toNat_lt.mpr (by omega)) (by omega)
  dsimp only
  omega

/-- The initial offset persists in $039F. While the double tracks on
Thomas's right, it leaves 11 to 99 px of room under these bounds. -/
theorem cached_front (player wizard : UInt16) (now : Int)
    (far : player.toNat + 12 ≤ wizard.toNat) (near : wizard.toNat ≤ player.toNat + 100)
    (low : 1024 ≤ now) (high : now ≤ 1668) :
    let x := follow now (Geometry.stored player wizard).toUInt8.toNat 0
    now + 11 ≤ x ∧ x ≤ now + 99 ∧ x ≤ 1680 := by
  obtain ⟨lb, ub, _⟩ := cached_limits player wizard far near
  dsimp only
  rw [follow_front _ _ low high (by omega)]
  omega

/-- The 40 px example uses the delayed approach. Larger offsets are
synthetic controls for the branches at $D2BA and $D2DB. -/
theorem controls :
    follow 1667 40 0 = 1680 ∧ follow 1668 123 0 = 1680 ∧
    follow 1668 124 0 = 1792 ∧ follow 1668 0 0 = 1668 ∧
    follow 1408 128 1 = 1280 ∧ follow 1408 129 1 = 1535 := by decide

end Lemurs.NES.Games.KungFu.Physics.DoubleTrack
