import Lemurs.NES.Games.KungFu.Physics.Bytes

/-! US Kung Fu, ordinary one-player play. See Decomp/Score.md for the call sites,
the numeric domain and which inputs come from the trace. -/
namespace Lemurs.NES.Games.KungFu.Physics.Score
open Lemurs.Hardware.MOS6502

/-- One low column at $CBAA–$CBC2. Keep the ADC result on borrow, otherwise
use the SBC result. The SEC before subtraction overwrites ADC's binary carry. -/
def nesColumn (r : Registers) (b : UInt8) : Nat × Nat :=
  let raw := (adc .nes r b).a
  let sub := sbc .nes { r with a := raw, p := setFlag r.p 1 true } 10
  if sub.p &&& 1 == 0 then (raw.toNat, 0) else (sub.a.toNat, 1)

theorem nes_column (r : Registers) (b : UInt8)
    (aDigit : r.a.toNat < 10) (bDigit : b.toNat < 10) :
    let sum := r.a.toNat + b.toNat + (r.p &&& 1).toNat
    nesColumn r b = (sum % 10, sum / 10) := by
  have c : (r.p &&& 1).toNat ≤ 1 := by
    simp; omega
  simp only [nesColumn, Bytes.sbc_carry, Bytes.sbc_a, Bytes.set_carry, Bytes.adc_a,
    UInt8.toNat_ofNat]
  split <;> simp_all <;> omega

/-- Unpacked decimal at $CBA4. For six low columns subtract ten at most once.
The remaining high byte gets the last carry without a decimal correction.
Inputs encode normalized digits, with no byte overflow at the high end. -/
def cascade : Nat → Nat → Nat → Nat → Nat
  | 0, a, b, carry => a + b + carry
  | n+1, a, b, carry =>
    let raw := a % 10 + b % 10 + carry
    let tens := if raw ≥ 10 then 1 else 0
    (raw - 10 * tens) + 10 * cascade n (a / 10) (b / 10) tens

theorem cascade_eq (n a b carry : Nat) (h : carry ≤ 1) :
    cascade n a b carry = a + b + carry := by
  induction n generalizing a b carry with
  | zero => rfl
  | succ n ih =>
    simp only [cascade]
    split <;> rw [ih _ _ _ (by decide)] <;> omega

/-- The HUD copies only $0531–$0536. -/
theorem visible_add (a b : Nat) :
    cascade 6 a b 0 % 1000000 = (a + b) % 1000000 := by
  rw [cascade_eq _ _ _ _ (by decide), Nat.add_zero]

structure Stock where
  lives : Nat := 3
  awarded : Bool := false
  deriving DecidableEq, Repr

/-- $CCE8 tests the ten-thousands digit, even after a six-digit rollover. -/
def extraLife (s : Stock) (score : Nat) (demo : Bool := false) : Stock :=
  if !demo && !s.awarded && score / 10000 % 10 ≥ 5 then ⟨s.lives + 1, true⟩ else s

theorem first_award (score : Nat) (low : score < 100000) :
    (extraLife {} score).awarded = true ↔ 50000 ≤ score := by
  simp [extraLife]
  split <;> simp_all <;> omega

theorem once (s : Stock) (score : Nat) (already : s.awarded = true) :
    extraLife s score = s := by simp [extraLife, already]

/-- $8882, one live player. The last death enters game over. -/
def retry (s : Stock) : Option Stock :=
  if s.lives > 1 then some { s with lives := s.lives - 1 } else none

theorem retry_preserves_award (s t : Stock) (ok : retry s = some t) :
    t.lives + 1 = s.lives ∧ t.awarded = s.awarded := by
  unfold retry at ok
  split at ok
  · cases ok
    exact ⟨by simp; omega, rfl⟩
  · contradiction

/-- $8BD4 raises a zero to one on entry. $CC9D pays each nonnegative result
after decrement, so the subsequent negative result earns nothing. -/
def healthPoints (health : Nat) (large : Bool) : Nat :=
  max 1 health * (if large then 1000 else 100)

/-- $CCC7 tests for underflow after each of up to eight decrements. A full
batch ending on zero needs another call before the score is saved. -/
structure Batch where
  left : Nat
  points : Nat
  save : Bool
  deriving DecidableEq, Repr

def timeBatch (ticks : Nat) : Batch := ⟨ticks - 8, 10 * min ticks 8, ticks < 8⟩

theorem time_accounted (ticks : Nat) :
    (timeBatch ticks).points + 10 * (timeBatch ticks).left = 10 * ticks := by
  simp [timeBatch]
  omega

theorem boundaries :
    timeBatch 8 = ⟨0, 80, false⟩ ∧ timeBatch 0 = ⟨0, 0, true⟩ ∧
    timeBatch 7 = ⟨0, 70, true⟩ ∧ healthPoints 0 false = 100 ∧
    extraLife {} 50000 true = {} ∧ extraLife {} 100000 = {} ∧
    retry ⟨1, true⟩ = none ∧ retry (extraLife {} 50000) = some ⟨3, true⟩ := by decide

/-- Identify the point tier before the per-attack chain offset. At $C678
attack indices 0–5 pair punch and kick for standing, crouching and jumping. -/
private def tier (kind attack : Nat) : Option Nat :=
  let kick := attack % 2 == 1
  match kind with
  | 0 | 8 | 9 | 16 => some (if attack == 5 || (!kick && attack < 4) then 1 else 0)
  | 1 => some (if attack ≥ 4 then 6 else if attack == 2 then 5 else 4)
  | 2 => some (if attack == 4 then 0 else if attack == 5 then 9 else if kick then 7 else 8)
  | 3 | 11 | 14 | 17 => some 10
  | 4 | 5 => some 11
  | 6 => some (if attack == 2 then 12 else 0)
  | 7 => some (if attack == 4 then 0 else 13)
  | 10 => some (if kick then 14 else 15)
  | 12 => some (if attack ≥ 4 then 16 else 0)
  | 13 | 15 => some (if kick then 17 else 21)
  | _ => none

/-- Points after the ordinal, chain and random adjustments.
Reject out-of-range indices instead of reading through the end of a table. -/
def award (kind attack chain random ordinal : Nat) : Option Nat := do
  guard (attack < 6)
  let base ← tier kind attack
  let special := kind == 0 && ordinal == 12 && attack == 5
  let variation := if kind == 13 || kind == 15 then random % 4 else 0
  let index := if special then 25 else base + chain + variation
  let hundreds ← match index with
    | 0 | 17 | 20 => some 1
    | 1 | 4 | 18 | 21 | 24 => some 2
    | 5 | 22 => some 3
    | 2 | 6 | 19 => some 4
    | 7 | 14 => some 5
    | 15 | 23 => some 6
    | 3 | 8 => some 8
    | 9 | 16 => some 10
    | 10 => some 20
    | 11 => some 30
    | 12 | 25 => some 50
    | 13 => some 100
    | _ => none
  return 100 * hundreds

theorem chain_controls :
    award 0 5 0 0 1 = some 200 ∧ award 0 5 1 0 2 = some 400 ∧
    award 0 5 0 0 12 = some 5000 ∧ award 0 4 0 0 12 = some 100 ∧
    award 13 5 0 2 1 = some 400 ∧ award 6 2 0 0 1 = some 5000 := by decide

private abbrev Row := Nat → Nat

private def check (frame : Nat) (field : String) (expected actual : Nat) : IO Unit := do
  unless expected == actual do
    throw <| IO.userError s!"frame {frame}, {field}: expected {expected}, saw {actual}"

/-- Compare individual digits. Distinct noncanonical digit strings can have the same value. -/
private def digits (frame : Nat) (r : Row) (base : Nat) (field : String)
    (expected : Nat) (width : Nat := 7) : IO Unit := do
  unless expected < 10 ^ width do
    throw <| IO.userError s!"frame {frame}, {field}: {expected} exceeds {width} digits"
  let mut remaining := expected
  for i in [0:width] do
    let j := width - 1 - i
    if r (base+j) != remaining % 10 then
      check frame s!"{field} + {j}" (remaining % 10) (r (base+j))
    remaining := remaining / 10

/-- A newly set popup timer identifies a scoring call independently of the score
and popup graphic. Process simultaneous contacts from high slot to low slot. -/
private def contacts (frame : Nat) (p r : Row) : IO (Nat × Nat) := do
  if p 0x51 != 2 || r 0x51 != 2 then return (0, 0)
  let mut total := 0
  let mut calls := 0
  let mut ordinal := p 0x3b1
  for i in [0:6] do
    let slot := 5 - i
    let timer := 0x3a2 + slot
    if r timer != (if slot == 5 then 80 else 11) || p timer == r timer then continue
    let kind := r (0x87 + slot)
    let attack := r 0x379
    let chain := r (0x4d5 + slot)
    ordinal := (ordinal + 1) % 256
    let some value := award kind attack chain (r 0x1a) ordinal
      | throw <| IO.userError s!"frame {frame}, slot {slot}: invalid kind {kind}, attack {attack} or chain {chain}"
    if kind == 0 && ordinal == 12 then ordinal := 0
    total := total + value
    calls := calls + 1
  check frame "award counter $03B1" ordinal (r 0x3b1)
  return (total, calls)

private def tally (r : Row) : Bool := r 0x51 == 3 && (r 0x60 == 4 || r 0x60 == 8)

/-- The clock, health, and delay timers at the start of the update determine
the payout. A time payout runs its own high-score comparison before the HUD. -/
private def bonus (frame : Nat) (p r : Row) : IO Batch := do
  if !tally p then
    if tally r then
      check frame "starting bonus health $04A6" (max 1 (p 0x4a6)) (r 0x4a6)
      check frame "bonus phase $053B" 0 (r 0x53b)
    return ⟨0, 0, false⟩
  let ticks := 1000 * p 0x390 + 100 * p 0x391 + 10 * p 0x392 + p 0x393
  let ready := p 0x38 == 0 || (p 0x38 == 1 && p 0x20 == 0)
  if p 0x53b == 1 then
    let b := timeBatch ticks
    check frame "time underflow $0368" (if b.save then 2 else 0) (r 0x368)
    check frame "clear step $60" (p 0x60 + b.save.toNat) (r 0x60)
    digits frame r 0x390 "time $0390" b.left 4
    return b
  digits frame r 0x390 "time $0390" ticks 4
  let debit := ready && p 0x34 ≤ 1
  let hp := p 0x4a6
  check frame "health $04A6" ((hp + 256 - debit.toNat) % 256) (r 0x4a6)
  check frame "bonus phase $053B" (debit && hp == 0).toNat (r 0x53b)
  let points := if debit && hp > 0 then healthPoints 1 (p 0x3b2 != 0) else 0
  return ⟨ticks, points, false⟩

/-- Check a deathless first tower from cold boot. Caller pins the controller
and RAM digests. Frame 2 is the first initialized observation. -/
def checkTrace (pads ram : ByteArray) : IO String := do
  unless pads.size ≥ 2 && ram.size == pads.size * 2048 do
    throw <| IO.userError s!"expected at least two complete frames, saw {pads.size} pads and {ram.size} RAM bytes"
  let row (frame : Nat) : Row := fun a => ram[(frame - 1) * 2048 + a]!.toNat
  let mut score := 0
  let mut saved := 0
  let mut top := 0
  let mut stock : Stock := ⟨0, false⟩
  let mut pending := 0
  let mut calls := 0
  let mut bonuses := 0
  let mut saves := 0
  for frame in [2:pads.size+1] do
    let r := row frame
    let p := row (max 2 (frame-1))
    check frame "Game A $53" 0 (r 0x53)
    check frame "player $55" 0 (r 0x55)
    check frame "demo $0537" 0 (r 0x537)
    if p 0x51 == 0 && r 0x51 == 1 then
      check frame "Start button" 8 (pads[frame-1]! &&& 8).toNat
      stock := {}
    let b ← bonus frame p r
    bonuses := bonuses + b.points
    score := cascade 6 score (pending + b.points) 0
    if b.save then
      saved := score
      saves := saves + 1
    if (p 0x70 == 0 && r 0x70 == 1) || (tally p && p 0x53b == 1) then
      top := max top score
    let (newPoints, newCalls) ← contacts frame p r
    pending := newPoints
    calls := calls + newCalls
    if p 0x51 == 2 then stock := extraLife stock score
    if p 0x51 == 3 then
      -- Floor clear checks after the time loop but before merging a health payment.
      stock := extraLife stock (if tally p && p 0x53b == 0 then score - b.points else score)
    digits frame r 0x520 "pending $0520" pending
    digits frame r 0x530 "score $0530" score
    digits frame r 0x510 "top $0510" top
    digits frame r 0x500 "saved $0500" saved
    check frame "lives $5C" stock.lives (r 0x5c)
    check frame "extra life $052D" stock.awarded.toNat (r 0x52d)
  check pads.size "completed payouts" 5 saves
  return s!"{calls} awards, {bonuses} bonus points, {saved} saved points, {stock.lives} lives"

end Lemurs.NES.Games.KungFu.Physics.Score
