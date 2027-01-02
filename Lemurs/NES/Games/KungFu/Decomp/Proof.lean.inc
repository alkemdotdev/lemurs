import Lean
import Lemurs.Hardware.MOS6502.Step
import Lemurs.NES.Games.KungFu.Physics.Geometry
import Lemurs.NES.Games.KungFu.Physics.Camera
import Lemurs.NES.Games.KungFu.Physics.Jump
import Lemurs.NES.Games.KungFu.Physics.Progress
import Lemurs.NES.Games.KungFu.Physics.Bytes

/-! Local kernel check for one iteration of each slot calculation, the
six-slot decision, the unblocked walking increment and the two stair checks.
Verify.lean supplies the selected cartridge windows. The hypotheses are an
instruction boundary, ordinary RAM, the
specified slot, no interrupt service and a running NES CPU. All other
registers and data are arbitrary. We compare only the named outputs. -/
namespace Lemurs.NES.Games.KungFu.Decomp
open Lemurs.Hardware.MOS6502
open Lemurs.NES.Games.KungFu.Physics
open Bytes
set_option maxHeartbeats 5000000
set_option maxRecDepth 12000

abbrev Store := UInt16 → UInt8

def put (ram : Store) (a : UInt16) (v : UInt8) : Store :=
  fun p ↦ if p == a then v else ram p

/-- Flat, side-effect-free reads. Outside the code window, reads see the supplied store. -/
def mem (base : UInt16) (code : List UInt8) : Bus Store where
  read ram a := ((code[(a-base).toNat]?).getD (ram a), ram)
  write := put

def run (bus : Bus Store) (m : Machine Store) : Nat → Machine Store
  | 0 => m
  | n+1 => step .nes bus (run bus m n)

theorem combine (b : Bus Store) (m : Machine Store) (n k : Nat) :
    run b m (n + k) = run b (run b m n) k := by
  induction k with
  | zero => rfl
  | succ k ih => exact congrArg (step .nes b) ih

open Lean Elab Tactic Meta
/-- Give a reflexivity proof directly to the kernel. The normal elaborator hits its
recursion limit reducing even one decoded instruction. The kernel must find the two
sides definitionally equal, including the instruction fetches. -/
elab "core_rfl" : tactic => liftMetaTactic fun g => do
  let some (_, _, rhs) := (← g.getType).eq? | throwError "expected equality"
  g.assign (← mkEqRefl rhs)
  return []

/-- Factor the CPU branch tail so symbolic flags need only two cases.
Each use below is checked by reduction of MOS6502.step. -/
def rel (b : Bus Store) (delta : UInt8) (taken : Bool) : Run Store Unit := do
  if taken then
    let pc := (← get).cpu.pc
    let target := pc + (if delta < 128 then delta.toUInt16 else delta.toUInt16 ||| 0xff00)
    discard <| readCycle b pc
    let first := wrongPage pc target
    if first != target then
      discard <| dummyRead { toBus := b } first (if delta < 128 then target else first)
    modifyCPU fun r ↦ {r with pc:=target}

def jump (b : Bus Store) (offset : UInt8) (m : Machine Store) (c : Bool) : Machine Store :=
  (rel b offset c m).2

def walkBus := mem 0xa6d1 REPLACE_WALK
def sideBus := mem 0xba0f REPLACE_SIDE
def gapBus := mem 0xb9da REPLACE_GAP

abbrev Slot := Fin 6
def index (k : Slot) : UInt8 := k.val.toUInt8
def offset (k : Slot) : UInt16 := k.val.toUInt16

macro "each_slot " k:ident : tactic => `(tactic|
  (revert $k; refine Fin.cases ?_ (Fin.cases ?_ (Fin.cases ?_ (Fin.cases ?_
    (Fin.cases ?_ (Fin.cases ?_ (fun i ↦ Fin.elim0 i)))))) <;> core_rfl))

def enter (pc : UInt16) (k : Slot) (r : Registers) (s : Store) : Machine Store :=
  ⟨{r with pc, x := index k}, s, false⟩

/-! The two subtractions and the sign branch. Work with the projected registers
until the low and high bytes can be combined into one world coordinate. -/
def lowDiff (p a flags : UInt8) : Registers :=
  sbc .nes ⟨0, a, 0, 0, setFlag (withNZ (withNZ flags 0) a) 1 true, 0⟩ p

def highDiff (p a : UInt8) (lo : Registers) : Registers :=
  sbc .nes ⟨0, a, 0, 0, withNZ lo.p a, 0⟩ p

def subResult (k : Slot) (r : Registers) (s : Store) : Machine Store :=
  let lo := lowDiff (s 0xd4) (s (0xce + offset k)) r.p
  let hi := highDiff (s 0xe5) (s (0xdf + offset k)) lo
  let data := put (put (put s 0 0) 1 0) (0x04dc + offset k) lo.a
  enter 0xb9ec k {r with a := hi.a, p := hi.p} data

def highClear (k : Slot) (r : Registers) (s : Store) : Bool :=
  (subResult k r s).cpu.p &&& 0x80 == 0

theorem toArm (k : Slot) (r : Registers) (s : Store) :
    run gapBus (enter 0xb9da k r s) 10 =
      jump gapBus 6 (enter 0xb9ee k (subResult k r s).cpu (subResult k r s).bus)
        (highClear k r s) := by
  each_slot k

def intermediate (k : Slot) (m : Machine Store) :=
  (m.cpu.pc, m.jammed, m.cpu.x, m.cpu.a, m.bus 1, m.bus (0x04e3 + offset k))

def lo (k : Slot) (r : Registers) (s : Store) :=
  lowDiff (s 0xd4) (s (0xce + offset k)) r.p
def hi (k : Slot) (r : Registers) (s : Store) :=
  highDiff (s 0xe5) (s (0xdf + offset k)) (lo k r s)

def beforeAdd (k : Slot) (r : Registers) (s : Store) (clear : Bool) :=
  let a := (lo k r s).a
  let b := (hi k r s).a
  let mask : UInt8 := if clear then 0 else 255
  ((0xba03 : UInt16), false, index k, a ^^^ mask, (if clear then 255 else 0 : UInt8), b ^^^ mask)

theorem arms (k : Slot) (r : Registers) (s : Store) (clear : Bool) :
    intermediate k (run gapBus
      (jump gapBus 6 (enter 0xb9ee k (subResult k r s).cpu (subResult k r s).bus) clear)
      (if clear then 6 else 7)) = beforeAdd k r s clear := by
  cases clear <;> each_slot k

def outcome (k : Slot) (m : Machine Store) :=
  (m.cpu.pc, m.jammed, m.bus (0x04dc + offset k), m.bus (0x04e3 + offset k))

theorem sumStep (k : Slot) (r : Registers) (s : Store) :
    outcome k (run gapBus (enter 0xba03 k r s) 3) =
      (0xba09, false, (adc .nes {r with p:=setFlag r.p 1 false} (s 1)).a,
        s (0x04e3 + offset k)) := by
  each_slot k
def word (l h : UInt8) : UInt16 := l.toUInt16 + 256 * h.toUInt16
def playerX (s : Store) := word (s 0xd4) (s 0xe5)
def actorX (k : Slot) (s : Store) := word (s (0xce + offset k)) (s (0xdf + offset k))
def high (x : UInt16) := (x / 256).toUInt8

theorem subtraction (k : Slot) (r : Registers) (s : Store) :
    (lo k r s).a = (actorX k s - playerX s).toUInt8 ∧
    (hi k r s).a = high (actorX k s - playerX s) := by
  simp only [hi, lo, lowDiff, highDiff, high, actorX, playerX, word, ← UInt8.toNat_inj,
    sbc_a, withNZ_carry, set_carry, sbc_carry, UInt16.toNat_toUInt8, UInt16.toNat_sub,
    UInt16.toNat_add, UInt16.toNat_mul, UInt8.toNat_toUInt16, UInt16.toNat_div,
    UInt16.toNat_ofNat, UInt8.toNat_ofNat, Nat.reducePow, Nat.reduceMod]
  have := (s 0xd4).toNat_lt
  have := (s 0xe5).toNat_lt
  have := (s (0xce + offset k)).toNat_lt
  have := (s (0xdf + offset k)).toNat_lt
  split <;> simp only [UInt8.toNat_ofNat, Nat.reducePow, Nat.reduceMod] <;> omega

theorem sign (k : Slot) (r : Registers) (s : Store) :
    highClear k r s = decide (actorX k s - playerX s < 0x8000) := by
  change ((hi k r s).p &&& 0x80 == 0) = _
  rw [show ((hi k r s).p &&& 0x80 == 0) = decide ((hi k r s).a < 128) from
        sbc_sign _ _, (subtraction k r s).2]
  simp only [high, UInt8.lt_iff_toNat_lt, UInt16.lt_iff_toNat_lt, UInt16.toNat_toUInt8,
    UInt16.toNat_div, UInt16.toNat_ofNat, UInt8.toNat_ofNat, Nat.reducePow, Nat.reduceMod]
  have := (actorX k s - playerX s).toNat_lt
  apply decide_eq_decide.mpr
  omega

theorem finishAdd (k : Slot) (m : Machine Store) (a b d : UInt8)
    (h : intermediate k m = ((0xba03 : UInt16),false,index k,a,d,b)) :
    outcome k (run gapBus m 3) = (0xba09,false,a + d,b) := by
  simp only [intermediate, Prod.mk.injEq] at h
  obtain ⟨pc, jam, x, ha, hd, hb⟩ := h
  have hm : m = enter 0xba03 k m.cpu m.bus := by
    unfold enter
    rw [← pc, ← x, ← jam]
  conv => lhs; arg 2; arg 2; rw [hm]
  rw [sumStep, hb, ← ha, ← hd]
  simp only [Prod.mk.injEq, and_true, ← UInt8.toNat_inj, adc_a, clear_carry,
    UInt8.toNat_add, UInt8.toNat_ofNat, Nat.zero_mod, Nat.add_zero, Nat.reducePow]

/-- Starting at the distance loop body, the two stored bytes equal Geometry.stored. -/
theorem distance_exact (k : Slot) (r : Registers) (s : Store) :
    let p := playerX s
    let a := actorX k s
    let d := Geometry.stored p a
    outcome k (run gapBus (enter 0xb9da k r s) (if a - p < 0x8000 then 19 else 20)) =
      (0xba09, false, d.toUInt8, high d) := by
  have ha := arms k r s (highClear k r s)
  rw [← toArm] at ha
  dsimp only [beforeAdd] at ha
  have endStep := finishAdd _ _ _ _ _ ha
  rw [← combine, ← combine, sign, (subtraction k r s).1, (subtraction k r s).2] at endStep
  dsimp only
  have := (actorX k s - playerX s).toNat_lt
  by_cases h : actorX k s - playerX s < 0x8000
  · have ng : ¬ (actorX k s - playerX s ≥ 0x8000) := by
      simp only [ge_iff_le, UInt16.le_iff_toNat_le, UInt16.lt_iff_toNat_lt] at h ⊢
      omega
    simp only [h, Geometry.stored, ng, ↓reduceIte, decide_true, UInt8.xor_zero] at endStep ⊢
    refine endStep.trans ?_
    simp only [high, Prod.mk.injEq, ← UInt8.toNat_inj, UInt16.toNat_toUInt8,
      UInt16.toNat_mul, UInt16.toNat_div, UInt8.toNat_toUInt16, UInt8.toNat_sub,
      UInt16.toNat_add, UInt16.toNat_ofNat, UInt8.toNat_add, UInt8.toNat_ofNat,
      Nat.reducePow, Nat.reduceMod]
    simp only [true_and]
    omega
  · have ge : actorX k s - playerX s ≥ 0x8000 := by
      simp only [ge_iff_le, UInt16.le_iff_toNat_le, UInt16.lt_iff_toNat_lt] at h ⊢
      omega
    simp only [h, Geometry.stored, ge, ↓reduceIte, decide_false, Bool.false_eq_true,
      xor_ff, UInt8.add_zero] at endStep ⊢
    refine endStep.trans ?_
    simp only [high, Prod.mk.injEq, ← UInt8.toNat_inj, UInt16.toNat_toUInt8,
      UInt16.toNat_div, UInt16.toNat_ofNat, UInt16.toNat_not, UInt8.toNat_not,
      UInt16.size, UInt8.size, Nat.reducePow, Nat.reduceMod]
    simp only [true_and]
    omega

def cmpHigh (k : Slot) (r : Registers) (s : Store) :=
  let h := s 0xe5
  compareReg { r with a := h, p := withNZ r.p h } h (s (0xdf + offset k))

theorem chooseByte (k : Slot) (r : Registers) (s : Store) :
    run sideBus (enter 0xba0f k r s) 3 =
      jump sideBus 16 (enter 0xba15 k (cmpHigh k r s) s)
        ((cmpHigh k r s).p &&& 2 != 0) := by
  each_slot k

def sideByte (player actor flags : UInt8) :=
  let diff := sbc .nes ⟨0,player,0,0,setFlag (withNZ flags player) 1 true,0⟩ actor
  (adc .nes ⟨0,0,0,0,withNZ diff.p 0,0⟩ 0).a

def sideOutput (k : Slot) (m : Machine Store) :=
  (m.cpu.pc, m.jammed, m.bus (0x04ea + offset k))

theorem sideArm (k : Slot) (r : Registers) (s : Store) (same : Bool) :
    let x := if same then s 0xd4 else s 0xe5
    let y := if same then s (0xce + offset k) else s (0xdf + offset k)
    sideOutput k (run sideBus (jump sideBus 16 (enter 0xba15 k r s) same)
      (if same then 7 else 8)) = (0xba36, false, sideByte x y r.p) := by
  dsimp only
  cases same <;> each_slot k

theorem sideByte_eq (x y p : UInt8) :
    sideByte x y p = if x ≥ y then 1 else 0 := by
  simp only [sideByte, ← UInt8.toNat_inj, adc_a, withNZ_carry, sbc_carry,
    set_carry, UInt8.toNat_ofNat, ge_iff_le, UInt8.le_iff_toNat_le, Nat.reducePow, Nat.reduceMod]
  have := x.toNat_lt
  have := y.toNat_lt
  split <;> split <;> simp only [UInt8.toNat_ofNat, Nat.reducePow, Nat.reduceMod] <;> omega

theorem unsigned_side (pl ph al ah : UInt8) :
    (if (if ph == ah then pl else ph) ≥ (if ph == ah then al else ah)
      then (1 : UInt8) else 0) =
    (if Walk.leftOfPlayer (word pl ph) (word al ah) then 1 else 0) := by
  have := pl.toNat_lt
  have := ph.toNat_lt
  have := al.toNat_lt
  have := ah.toNat_lt
  by_cases h : ph = ah
  · subst ah
    simp [Walk.leftOfPlayer, word, UInt16.le_iff_toNat_le, UInt8.le_iff_toNat_le] <;>
      split <;> split <;> first | rfl | omega
  · have hn : ph.toNat ≠ ah.toNat := fun e ↦ h (UInt8.toNat_inj.mp e)
    simp [Walk.leftOfPlayer, word, h, UInt16.le_iff_toNat_le, UInt8.le_iff_toNat_le,
      UInt16.toNat_add, UInt16.toNat_mul] <;>
    split <;> split <;> first | rfl | omega

/-- The final side flag is one exactly when the actor is at or left of Thomas. -/
theorem side_exact (k : Slot) (r : Registers) (s : Store) :
    let count := if s 0xe5 == s (0xdf + offset k) then 10 else 11
    sideOutput k (run sideBus (enter 0xba0f k r s) count) =
      (0xba36, false, if Walk.leftOfPlayer (playerX s) (actorX k s) then 1 else 0) := by
  have h := sideArm k (cmpHigh k r s) s ((cmpHigh k r s).p &&& 2 != 0)
  rw [← chooseByte, ← combine] at h
  have cond : ((cmpHigh k r s).p &&& 2 != 0) = (s 0xe5 == s (0xdf + offset k)) :=
    compare_zero _ _ _
  dsimp only at h
  rw [cond, sideByte_eq, unsigned_side] at h
  dsimp only
  rw [show (if s 0xe5 == s (0xdf + offset k) then 10 else 11) =
      3 + (if s 0xe5 == s (0xdf + offset k) then 7 else 8) by split <;> rfl]
  exact h

def addFraction (x flags : UInt8) :=
  adc .nes ⟨0,x,0,0,setFlag (withNZ (withNZ flags 1) x) 1 false,0⟩ 32

def afterMove (r : Registers) (s : Store) : Machine Store :=
  let z := addFraction (s 0x049e) r.p
  ⟨{r with pc := 0xa6de, x := 1, a := z.a, p := z.p}, put s 0x049e z.a, false⟩

theorem toCarry (r : Registers) (s : Store) :
    run walkBus ⟨{r with pc := 0xa6d1}, s, false⟩ 6 =
      jump walkBus 1 (afterMove r s) ((addFraction (s 0x049e) r.p).p &&& 1 == 0) := by
  core_rfl

def motion (m : Machine Store) := (m.cpu.pc, m.jammed, m.bus 0x049e, m.bus 0, m.bus 2)

theorem carryArm (r : Registers) (s : Store) (clear : Bool) :
    motion (run walkBus (jump walkBus 1 (afterMove r s) clear) (if clear then 2 else 3)) =
      (0xa6e3, false, (addFraction (s 0x049e) r.p).a,
        (if clear then 1 else 2), (if clear then 1 else 2)) := by
  cases clear <;> core_rfl

theorem fraction_math (x p : UInt8) :
    (addFraction x p).a = (Walk.advance x).1 ∧
    ((addFraction x p).p &&& 1 == 0) = decide ((Walk.advance x).2 = 1) := by
  have hx := Walk.advance_eq x
  simp only [Prod.mk.injEq] at hx
  constructor
  · apply UInt8.toNat_inj.mp
    rw [hx.1]
    simp only [addFraction, adc_a, clear_carry, UInt8.toNat_ofNat, Nat.reducePow,
      Nat.reduceMod, Nat.add_zero]
  · simp only [addFraction, adc_carry, clear_carry, UInt8.toNat_ofNat, Nat.reducePow,
      Nat.reduceMod, Nat.add_zero, hx.2]
    have := x.toNat_lt
    split
    · rw [show ((1 : UInt8) == 0) = false from rfl]
      symm
      apply decide_eq_false
      omega
    · simp
      omega

/-- The fraction and both step counters agree with the one- or two-pixel update. -/
theorem walk_exact (r : Registers) (s : Store) :
    let (f, d) := Walk.advance (s 0x049e)
    motion (run walkBus ⟨{r with pc := 0xa6d1}, s, false⟩ (7 + d)) =
      (0xa6e3, false, f, d.toUInt8, d.toUInt8) := by
  have h := carryArm r s ((addFraction (s 0x049e) r.p).p &&& 1 == 0)
  rw [← toCarry, ← combine, (fraction_math _ _).1, (fraction_math _ _).2] at h
  have hx := Walk.advance_eq (s 0x049e)
  have := (s 0x049e).toNat_lt
  simp only [Prod.mk.injEq] at hx
  have cases : (Walk.advance (s 0x049e)).2 = 1 ∨ (Walk.advance (s 0x049e)).2 = 2 := by omega
  dsimp only
  rcases cases with d | d <;> rw [d] at h ⊢ <;> exact h

/-! Derive the six-slot decision from the conditional branches in the code window.
The table and code have separate PRG addresses. -/
def limits : List UInt8 := REPLACE_LIMITS

def gateBus : Bus Store where
  read s a :=
    let code := (mem 0xa696 REPLACE_GATE).read s a
    ((limits[(a - 0x9ba7).toNat]?).getD code.1, s)
  write := put

/-- Stop at the first transfer outside this routine. No later code can make
a wrong branch look right by jumping back. -/
def nextInstruction (m : Machine Store) : Machine Store :=
  if 0xa696 ≤ m.cpu.pc && m.cpu.pc < 0xa6d1 then step .nes gateBus m else m

def scan (m : Machine Store) : Nat → Machine Store
  | 0 => m
  | n+1 => nextInstruction (scan m n)

theorem scan_add (m : Machine Store) (n k : Nat) : scan m (n + k) = scan (scan m n) k := by
  induction k with
  | zero => rfl
  | succ k ih => exact congrArg nextInstruction ih

def dir (d : Walk.Direction) : UInt8 := if d == .right then 1 else 2
def kind (s : Store) (k : Slot) := s (0x87 + offset k)
def low (s : Store) (k : Slot) := s (0x04dc + offset k)
def upper (s : Store) (k : Slot) := s (0x04e3 + offset k)
def side (s : Store) (k : Slot) := s (0x04ea + offset k)
def left (s : Store) (k : Slot) := (side s k &&& 1) != 0
def cached (s : Store) (k : Slot) : Walk.Actor :=
  ⟨kind s k, left s k, word (low s k) (upper s k)⟩

theorem branchEnd (pc : UInt16) (delta : UInt8) (r : Registers) (s : Store) (c : Bool) :
    jump gateBus delta ⟨{r with pc}, s, false⟩ c =
      ⟨{r with pc := if c then pc + (if delta < 128 then delta.toUInt16 else
        delta.toUInt16 ||| 0xff00) else pc}, s, false⟩ := by
  cases c with
  | false => rfl
  | true =>
    simp only [jump, rel, bind, pure, StateT.bind, StateT.pure, modifyCPU,
      readCycle, get, set, modify, modifyGet, StateT.get, StateT.set,
      dummyRead, gateBus, ↓reduceIte, discard, getThe, Functor.mapConst,
      Function.comp_apply, Function.const_apply, StateT.map, MonadStateOf.get,
      MonadStateOf.set, MonadStateOf.modifyGet]
    split <;> split <;> rfl

theorem turn (pc : UInt16) (delta : UInt8) (k : Slot) (r : Registers) (s : Store) (c : Bool) :
    jump gateBus delta (enter pc k r s) c =
      enter (if c then pc + (if delta < 128 then delta.toUInt16 else
        delta.toUInt16 ||| 0xff00) else pc) k r s := by
  exact branchEnd pc delta { r with x := index k } s c

def readA (r : Registers) (a : UInt8) : Registers := {r with a, p := withNZ r.p a}

abbrev KindIndex := Fin 7
def ofKind (i : KindIndex) := i.val.toUInt8 + 2

macro "each_kind " y:ident : tactic => `(tactic|
  (revert $y; refine Fin.cases ?_ (Fin.cases ?_ (Fin.cases ?_ (Fin.cases ?_
    (Fin.cases ?_ (Fin.cases ?_ (Fin.cases ?_ (fun i ↦ Fin.elim0 i))))))) <;> core_rfl))

/-- One slot ends at either the blocking jump or the loop counter. -/
def Stop (m : Machine Store) (s : Store) (k : Slot) (block : Bool) : Prop :=
  ∃ n r, scan m n = enter (if block then 0xa6cb else 0xa6ce) k r s

theorem Stop.earlier {m s k block} (n : Nat) (h : Stop (scan m n) s k block) :
    Stop m s k block := by
  obtain ⟨j,r,hit⟩ := h
  exact ⟨n+j,r, (scan_add _ _ _).trans hit⟩

def loadCmp (r : Registers) (a b : UInt8) :=
  compareReg {r with a, p := withNZ r.p a} a b

theorem cmp_carry (r : Registers) (a b : UInt8) :
    ((compareReg r a b).p &&& 1 != 0) = decide (b ≤ a) := by
  simp only [compareReg, withNZ_carry, ge_iff_le]
  cases decide (b ≤ a) <;> simp [clear_carry, set_carry]

theorem lowRead (k : Slot) (r : Registers) (s : Store) :
    scan (enter 0xa6c3 k r s) 1 = enter 0xa6c6 k (readA r (low s k)) s := by
  each_slot k

theorem lowCheck (k : Slot) (r : Registers) (s : Store) (i : KindIndex) :
    let z := {r with y := i.val.toUInt8}
    let cmp := compareReg z z.a (Walk.limit (ofKind i)).toUInt8
    scan (enter 0xa6c6 k z s) 2 =
      jump gateBus 3 (enter 0xa6cb k cmp s) (cmp.p &&& 1 != 0) := by
  dsimp only
  each_kind i

theorem lowStop (k : Slot) (r : Registers) (s : Store) (i : KindIndex) :
    Stop (enter 0xa6c3 k {r with y := i.val.toUInt8} s) s k
      (low s k < (Walk.limit (ofKind i)).toUInt8) := by
  apply Stop.earlier 1
  rw [lowRead]
  apply Stop.earlier 2
  change Stop (scan (enter _ _ {readA r (low s k) with y := i.val.toUInt8} _) 2) _ _ _
  rw [lowCheck]
  dsimp only
  rw [turn, cmp_carry]
  simp only [readA]
  by_cases h : (Walk.limit (ofKind i)).toUInt8 ≤ low s k
  · have n : ¬low s k < (Walk.limit (ofKind i)).toUInt8 := by
      simp only [UInt8.lt_iff_toNat_lt, UInt8.le_iff_toNat_le] at *
      omega
    simp only [h,n,decide_true,decide_false,↓reduceIte]
    exact ⟨0, _, rfl⟩
  · have l : low s k < (Walk.limit (ofKind i)).toUInt8 := by
      simp only [UInt8.lt_iff_toNat_lt, UInt8.le_iff_toNat_le] at *
      omega
    simp only [l,h,decide_true,decide_false,↓reduceIte,Bool.false_eq_true]
    exact ⟨0, _, rfl⟩

def near (s : Store) (k : Slot) (i : KindIndex) : Bool :=
  (upper s k == 0) && low s k < (Walk.limit (ofKind i)).toUInt8

theorem highCheck (k : Slot) (r : Registers) (s : Store) :
    let z := readA r (upper s k)
    scan (enter 0xa6be k r s) 2 =
      jump gateBus 11 (enter 0xa6c3 k z s) (z.p &&& 2 == 0) := by
  dsimp only
  each_slot k

theorem zeroFlag (p : UInt8) : (p &&& 2 == 0) = !(p &&& 2 != 0) := by
  exact (Bool.not_not _).symm

theorem distanceStop (k : Slot) (r : Registers) (s : Store) (i : KindIndex) :
    Stop (enter 0xa6be k {r with y := i.val.toUInt8} s) s k (near s k i) := by
  apply Stop.earlier 2
  rw [highCheck]
  rw [turn, zeroFlag]
  simp only [readA, withNZ_zero, near]
  cases upper s k == 0
  · exact ⟨0, _, rfl⟩
  · exact lowStop k (readA r (upper s k)) s i

theorem compareEnd (r : Registers) (a b : UInt8) :
    ((compareReg r a b).p &&& 2 == 0) = !(a == b) := by rw [zeroFlag, compare_zero]

theorem leftChoice (k : Slot) (r : Registers) (s : Store) :
    let z := compareReg r r.a 1
    scan (enter 0xa6ba k r s) 2 =
      jump gateBus 16 (enter 0xa6be k z s) (z.p &&& 2 != 0) := by
  dsimp only
  core_rfl

theorem rightChoice (k : Slot) (r : Registers) (s : Store) :
    let z := compareReg r r.a 2
    scan (enter 0xa6b4 k r s) 2 =
      jump gateBus 22 (enter 0xa6b8 k z s) (z.p &&& 2 != 0) := by
  dsimp only
  core_rfl

theorem rightNext (k : Slot) (r : Registers) (s : Store) :
    scan (enter 0xa6b8 k r s) 1 =
      jump gateBus 4 (enter 0xa6ba k r s) (r.p &&& 2 == 0) := by
  core_rfl

def facing (d : Walk.Direction) (i : KindIndex) (r : Registers) :=
  { r with a := dir d, y := i.val.toUInt8 }

theorem directionStop (k : Slot) (r : Registers) (s : Store) (i : KindIndex)
    (d : Walk.Direction) (sideLeft : Bool) :
    Stop (enter (if sideLeft then 0xa6ba else 0xa6b4) k (facing d i r) s) s k
      ((sideLeft == (d == .left)) && near s k i) := by
  cases sideLeft with
  | true =>
    apply Stop.earlier 2
    simp only [↓reduceIte]
    rw [leftChoice, turn, compare_zero]
    cases d with
    | right => exact ⟨0,_,rfl⟩
    | left => exact distanceStop k (compareReg (facing .left i r) 2 1) s i
  | false =>
    apply Stop.earlier 2
    simp only [Bool.false_eq_true, ↓reduceIte]
    rw [rightChoice, turn, compare_zero]
    cases d with
    | left => exact ⟨0,_,rfl⟩
    | right =>
      apply Stop.earlier 1
      change Stop (scan (enter 0xa6b8 k (compareReg (facing .right i r) 1 2) s) 1) _ _ _
      rw [rightNext, turn, compareEnd]
      exact distanceStop k (compareReg (facing .right i r) 1 2) s i

def prep (k : Slot) (r : Registers) (s : Store) : Registers :=
  let p := withNZ (withNZ (withNZ r.p r.a) (r.a - 1)) (r.a - 1 - 1)
  let flags := withNZ (setFlag (withNZ p (side s k)) 1 (left s k)) (side s k >>> 1)
  {r with a := s 0x67, y := r.a - 1 - 1, p := withNZ flags (s 0x67)}

theorem prepCarry (k : Slot) (r : Registers) (s : Store) :
    ((prep k r s).p &&& 1 != 0) = left s k := by
  simp only [prep, withNZ_carry]
  cases left s k <;> simp [set_carry, clear_carry]

theorem sideChoice (k : Slot) (r : Registers) (s : Store) :
    let z := prep k r s
    scan (enter 0xa6a9 k r s) 7 =
      jump gateBus 6 (enter 0xa6b4 k z s) (z.p &&& 1 != 0) := by
  dsimp only
  each_slot k

theorem faceStop (k : Slot) (r : Registers) (s : Store) (i : KindIndex)
    (d : Walk.Direction) (hd : s 0x67 = dir d) (ha : r.a = ofKind i) :
    Stop (enter 0xa6a9 k r s) s k ((left s k == (d == .left)) && near s k i) := by
  apply Stop.earlier 7
  rw [sideChoice, turn, prepCarry]
  have z : prep k r s = facing d i (prep k r s) := by
    simp only [prep, facing, hd, ha, ofKind]
    have h : i.val.toUInt8 + 2 - 1 - 1 = i.val.toUInt8 := by
      exact (by decide : ∀ j : Fin 7, j.val.toUInt8 + 2 - 1 - 1 = j.val.toUInt8) i
    rw [h]
  rw [z]
  exact directionStop k (prep k r s) s i d (left s k)

theorem firstKind (k : Slot) (r : Registers) (s : Store) :
    let z := loadCmp r (kind s k) 2
    scan (enter 0xa69f k r s) 3 =
      jump gateBus 41 (enter 0xa6a5 k z s) (z.p &&& 1 == 0) := by
  dsimp only
  each_slot k

theorem lastKind (k : Slot) (r : Registers) (s : Store) :
    let z := compareReg r r.a 9
    scan (enter 0xa6a5 k r s) 2 =
      jump gateBus 37 (enter 0xa6a9 k z s) (z.p &&& 1 != 0) := by
  dsimp only
  core_rfl

theorem outside (d : Walk.Direction) (s : Store) (k : Slot)
    (h : ¬(2 ≤ kind s k ∧ kind s k < 9)) : Walk.blocks d (cached s k) = false := by
  have zero : Walk.limit (kind s k) = 0 := by
    have all : ∀ n : Fin 256, ¬(2 ≤ UInt8.ofFin n ∧ UInt8.ofFin n < 9) →
      Walk.limit (UInt8.ofFin n) = 0 := by decide
    exact all (kind s k).toFin h
  simp [Walk.blocks, cached, zero, UInt16.lt_iff_toNat_lt]

theorem range_eq (s : Store) (k : Slot) (i : KindIndex) (h : kind s k = ofKind i) :
    decide (word (low s k) (upper s k) < Walk.limit (kind s k)) = near s k i := by
  have hl : (Walk.limit (ofKind i)).toNat ≤ 18 := by
    exact (by decide : ∀ j : Fin 7, (Walk.limit (ofKind j)).toNat ≤ 18) i
  rw [h]
  apply Bool.eq_iff_iff.mpr
  simp only [near, word, Bool.and_eq_true, decide_eq_true_eq, beq_iff_eq,
    UInt16.lt_iff_toNat_lt, UInt8.lt_iff_toNat_lt, UInt16.toNat_toUInt8, UInt16.toNat_mul,
    UInt16.toNat_add, UInt8.toNat_toUInt16, UInt16.toNat_ofNat, Nat.reducePow, Nat.reduceMod]
  have := (low s k).toNat_lt
  have := (upper s k).toNat_lt
  rw [← UInt8.toNat_inj]
  change _ ↔ (upper s k).toNat = 0 ∧ _
  omega

set_option maxRecDepth 18000 in
theorem slot_exact (k : Slot) (r : Registers) (s : Store) (d : Walk.Direction)
    (hd : s 0x67 = dir d) :
    Stop (enter 0xa69f k r s) s k (Walk.blocks d (cached s k)) := by
  apply Stop.earlier 3
  have noCarry (p : UInt8) : (p &&& 1 == 0) = !(p &&& 1 != 0) := (Bool.not_not _).symm
  rw [firstKind, turn, noCarry]
  unfold loadCmp
  rw [cmp_carry]
  by_cases h : 2 ≤ kind s k
  · simp only [h, decide_true, Bool.not_true, Bool.false_eq_true, ↓reduceIte]
    apply Stop.earlier 2
    rw [lastKind, turn, cmp_carry]
    change Stop (enter (if decide (9 ≤ kind s k) then _ else _) _ _ _) _ _ _
    by_cases upper : 9 ≤ kind s k
    · rw [outside d s k (by simp only [UInt8.le_iff_toNat_le, UInt8.lt_iff_toNat_lt] at *; omega)]
      simp only [upper, decide_true, ↓reduceIte]
      exact ⟨0,_,rfl⟩
    · have reprKind : ∃ i : KindIndex, kind s k = ofKind i := by
        have all : ∀ n : Fin 256, 2 ≤ UInt8.ofFin n → ¬9 ≤ UInt8.ofFin n →
            ∃ i : KindIndex, UInt8.ofFin n = ofKind i := by decide
        exact all (kind s k).toFin h upper
      obtain ⟨i, hi⟩ := reprKind
      simp only [upper, decide_false, Bool.false_eq_true, ↓reduceIte]
      have eq : Walk.blocks d (cached s k) = ((left s k == (d == .left)) && near s k i) := by
        exact congrArg (fun v ↦ (left s k == (d == .left)) && v) (range_eq s k i hi)
      rw [eq]
      apply faceStop _ _ _ _ _ hd
      exact hi
  · rw [outside d s k (fun c ↦ h c.1)]
    simp only [h, decide_false, Bool.not_false, ↓reduceIte]
    exact ⟨0,_,rfl⟩

def exitPC (blocked : Bool) : UInt16 := if blocked then 0xa76b else 0xa6d1

def Arrives (m : Machine Store) (s : Store) (pc : UInt16) : Prop :=
  ∃ n, ∃ r : Registers, scan m n = (⟨{r with pc}, s, false⟩ : Machine Store)

theorem Arrives.earlier {m s pc} (n : Nat) (h : Arrives (scan m n) s pc) :
    Arrives m s pc := by
  obtain ⟨j,r,hit⟩ := h
  exact ⟨n+j,r, (scan_add _ _ _).trans hit⟩

def nextReg (k : Slot) (r : Registers) : Registers :=
  {r with pc := 0xa6d1, p := withNZ r.p (index k - 1), x := index k - 1}

theorem decrement (k : Slot) (r : Registers) (s : Store) :
    scan (enter 0xa6ce k r s) 2 =
      jump gateBus 206 ⟨nextReg k r,s,false⟩ ((nextReg k r).p &&& 0x80 == 0) := by
  core_rfl

theorem nextSlot (k : Slot) (r : Registers) (s : Store) :
    scan (enter 0xa6ce k r s) 2 =
    ⟨{nextReg k r with pc := if k.val = 0 then 0xa6d1 else 0xa69f},s,false⟩ := by
  rw [decrement]
  have endOf := branchEnd 0xa6d1 206 (nextReg k r) s
  refine (endOf _).trans ?_
  simp only [nextReg, withNZ_sign]
  clear endOf
  each_slot k

theorem blockedJump (k : Slot) (r : Registers) (s : Store) :
    scan (enter 0xa6cb k r s) 1 = enter 0xa76b k r s := by core_rfl

theorem addSlot (k : Slot) (r : Registers) (s : Store) (d : Walk.Direction)
    (hd : s 0x67 = dir d) (rest : Bool)
    (tail : ∀ r, Arrives (scan (enter 0xa6ce k r s) 2) s (exitPC rest)) :
    Arrives (enter 0xa69f k r s) s (exitPC (Walk.blocks d (cached s k) || rest)) := by
  obtain ⟨n,z,h⟩ := slot_exact k r s d hd
  apply Arrives.earlier n
  rw [h]
  cases Walk.blocks d (cached s k)
  · exact Arrives.earlier 2 (tail z)
  · exact ⟨1,{z with x := index k},blockedJump k z s⟩

/-- The hardware visits slots 5 through 0. Reversal preserves the Boolean result,
while the first matching slot and cycle count can depend on the order. -/
theorem allSlots (r : Registers) (s : Store) (d : Walk.Direction) (hd : s 0x67 = dir d) :
    Arrives (enter 0xa69f 5 r s) s
      (exitPC ((List.finRange 6).any (fun i ↦ Walk.blocks d (cached s i)))) := by
  have rev (f : Slot → Bool) : (List.finRange 6).any f = [5,4,3,2,1,0].any f := by
    rw [show ([5,4,3,2,1,0] : List Slot) = (List.finRange 6).reverse from by decide]
    apply Bool.eq_iff_iff.mpr
    simp
  rw [rev]
  simp only [List.any_cons, List.any_nil]
  apply addSlot _ _ _ _ hd
  intro r4
  rw [nextSlot]
  change Arrives (enter 0xa69f 4 (nextReg 5 r4) s) _ _
  apply addSlot _ _ _ _ hd
  intro r3
  rw [nextSlot]
  change Arrives (enter 0xa69f 3 (nextReg 4 r3) s) _ _
  apply addSlot _ _ _ _ hd
  intro r2
  rw [nextSlot]
  change Arrives (enter 0xa69f 2 (nextReg 3 r2) s) _ _
  apply addSlot _ _ _ _ hd
  intro r1
  rw [nextSlot]
  change Arrives (enter 0xa69f 1 (nextReg 2 r1) s) _ _
  apply addSlot _ _ _ _ hd
  intro r0
  rw [nextSlot]
  change Arrives (enter 0xa69f 0 (nextReg 1 r0) s) _ _
  apply addSlot _ _ _ _ hd
  intro last
  rw [nextSlot]
  exact ⟨0, nextReg 0 last, rfl⟩

def heading : Option Walk.Direction → UInt8
  | none => 0
  | some d => dir d

def entryReg (r : Registers) (s : Store) :=
  {r with pc := 0xa69a, y := s 0x67, p := withNZ r.p (s 0x67)}

def startGate (r : Registers) (s : Store) : Machine Store := ⟨{r with pc := 0xa696},s,false⟩

theorem firstDirection (r : Registers) (s : Store) :
    scan (startGate r s) 2 =
      jump gateBus 3 ⟨entryReg r s,s,false⟩ ((entryReg r s).p &&& 2 == 0) := by
  core_rfl

theorem noWalk (r : Registers) (s : Store) :
    scan ⟨{r with pc := 0xa69a},s,false⟩ 1 =
      ⟨{r with pc := 0xa734},s,false⟩ := by core_rfl

theorem startScan (r : Registers) (s : Store) :
    scan ⟨{r with pc := 0xa69d},s,false⟩ 1 =
      enter 0xa69f 5 {r with p := withNZ r.p 5} s := by core_rfl

def decision (prior result : Option Walk.Direction) : UInt16 :=
  if prior.isNone then 0xa734 else exitPC result.isNone

/-- The cached-field version needs no assumptions about the actor coordinates. -/
theorem gate_cached (r : Registers) (s : Store) (prior : Option Walk.Direction)
    (hd : s 0x67 = heading prior) :
    Arrives (startGate r s) s (decision prior (Walk.permitted prior (cached s))) := by
  apply Arrives.earlier 2
  rw [firstDirection]
  have hj := branchEnd 0xa69a 3 (entryReg r s) s
  have same : entryReg r s = {entryReg r s with pc := 0xa69a} := rfl
  have h := hj ((entryReg r s).p &&& 2 == 0)
  rw [← same] at h
  rw [h, zeroFlag, show ((entryReg r s).p &&& 2 != 0) = (s 0x67 == 0)
    from withNZ_zero _ _, hd]
  cases prior with
  | none => exact ⟨1,entryReg r s,noWalk (entryReg r s) s⟩
  | some d =>
    have moving : (heading (some d) == 0) = false := by cases d <;> decide
    rw [moving]
    apply Arrives.earlier 1
    change Arrives (scan ⟨{entryReg r s with pc := 0xa69d},s,false⟩ 1) _ _
    rw [startScan]
    have a := allSlots {entryReg r s with p := withNZ (entryReg r s).p 5} s d hd
    simp only [Walk.permitted, decision, Option.isNone_some, Bool.false_eq_true,
      ↓reduceIte, Option.filter]
    have rule (b : Bool) : (if !b then some d else none).isNone = b := by cases b <;> rfl
    rw [rule]
    exact a

/-- Apply the actual per-slot distance and side calculations to the positions
seen by the scan. The instruction counts stop before the loop counters. -/
def measured (r : Registers) (s : Store) (k : Slot) : Walk.Actor :=
  let gapSteps := if actorX k s - playerX s < 0x8000 then 19 else 20
  let sideSteps := if s 0xe5 == s (0xdf + offset k) then 10 else 11
  let (_,_,l,h) := outcome k (run gapBus (enter 0xb9da k r s) gapSteps)
  let (_,_,flag) := sideOutput k (run sideBus (enter 0xba0f k r s) sideSteps)
  ⟨kind s k, flag != 0, word l h⟩

theorem join_bytes (x : UInt16) : word x.toUInt8 (high x) = x := by
  apply UInt16.toNat_inj.mp
  have := x.toNat_lt
  simp only [word, high, UInt8.toNat_toUInt16, UInt16.toNat_toUInt8,
    UInt16.toNat_add, UInt16.toNat_mul, UInt16.toNat_div, UInt16.toNat_ofNat,
    Nat.reducePow, Nat.reduceMod]
  omega

theorem measured_eq (r : Registers) (s : Store) (k : Slot) :
    measured r s k = ⟨kind s k, Walk.leftOfPlayer (playerX s) (actorX k s),
      Geometry.stored (playerX s) (actorX k s)⟩ := by
  unfold measured
  dsimp only
  rw [distance_exact, side_exact]
  dsimp only
  rw [join_bytes]
  cases Walk.leftOfPlayer (playerX s) (actorX k s) <;> rfl

/-- Empty slots are ignored even if their old measurements linger. -/
def Fresh (r : Registers) (s : Store) : Prop :=
  ∀ k, kind s k ≠ 0 → cached s k = measured r s k

theorem same_gate (prior : Option Walk.Direction) (r : Registers) (s : Store)
    (h : Fresh r s) : Walk.permitted prior (cached s) = Walk.permitted prior (measured r s) := by
  unfold Walk.permitted
  congr 1
  funext d
  have each (k : Slot) : Walk.blocks d (cached s k) = Walk.blocks d (measured r s k) := by
    by_cases hz : kind s k = 0
    · simp [measured_eq, cached, Walk.blocks, hz, Walk.limit, UInt16.lt_iff_toNat_lt]
    · rw [h k hz]
  simp only [each]

/-- The complete six-slot decision. The cached measurements must still
describe these positions. The CPU reaches the predicted first exit with
data memory unchanged. No assumption about the order of the actors. -/
theorem gate_exact (r : Registers) (s : Store) (prior : Option Walk.Direction)
    (hd : s 0x67 = heading prior) (fresh : Fresh r s)
    (hp : playerX s < 32768) (ha : ∀ i, actorX i s < 32768) :
    Arrives (startGate r s) s
      (decision prior (Geometry.permitted prior (playerX s) (fun i ↦ actorX i s) (kind s))) := by
  have h := gate_cached r s prior hd
  rw [same_gate prior r s fresh, show measured r s = fun k ↦
        ⟨kind s k, Walk.leftOfPlayer (playerX s) (actorX k s),
          Geometry.stored (playerX s) (actorX k s)⟩ from funext (measured_eq r s),
      Geometry.permitted_eq prior (playerX s) (fun i ↦ actorX i s) (kind s) hp ha] at h
  exact h

/-- When walking is allowed, follow the actual gate exit into the walking
increment. The next routine still has to try each requested pixel. -/
theorem request_exact (r : Registers) (s : Store) (d : Walk.Direction)
    (hd : s 0x67 = dir d) (fresh : Fresh r s)
    (hp : playerX s < 32768) (ha : ∀ i, actorX i s < 32768)
    (ok : Geometry.permitted (some d) (playerX s) (fun i ↦ actorX i s) (kind s) = some d) :
    let (f, pixels) := Walk.advance (s 0x049e)
    ∃ n, ∃ z : Registers,
      scan (startGate r s) n = ⟨{z with pc := 0xa6d1}, s, false⟩ ∧
      motion (run walkBus (scan (startGate r s) n) (7 + pixels)) =
      (0xa6e3, false, f, pixels.toUInt8, pixels.toUInt8) := by
  have move := gate_exact r s (some d) hd fresh hp ha
  rw [ok] at move
  obtain ⟨n,z,arrived⟩ := move
  refine ⟨n, z, arrived, ?_⟩
  rw [arrived]
  exact walk_exact z s

/-! The edge comparison writes a probe on a match. A later routine decides
whether to enter the stairs. These two entry points are verified separately. -/

def exitBus := mem 0xa6f6 REPLACE_STAIRS
def edgeTable : List UInt8 := REPLACE_EDGES
def edgeBus : Bus Store where
  read s a :=
    let code := (mem 0xa7e9 REPLACE_PROBE).read s a
    ((edgeTable[(a - 0x9b7a).toNat]?).getD code.1, s)
  write := put

def token : Walk.Direction → UInt8
  | .left => 1
  | .right => 2

def threshold : Walk.Direction → UInt8
  | .left => 112
  | .right => 144

def edgeHere (d : Walk.Direction) (r : Registers) (s : Store) : Machine Store :=
  ⟨{r with pc := 0xa7e9, x := token d},s,false⟩

def edgeComparison (d : Walk.Direction) (r : Registers) (s : Store) :=
  loadCmp {r with x := token d} (threshold d) (s 0x64)

theorem edgeBranch (d : Walk.Direction) (r : Registers) (s : Store) :
    let z := edgeComparison d r s
    run edgeBus (edgeHere d r s) 3 =
      jump edgeBus 5 ⟨{z with pc := 0xa7f0},s,false⟩ (z.p &&& 2 == 0) := by
  dsimp only
  cases d <;> core_rfl

def probeObservation (m : Machine Store) := (m.cpu.pc, m.jammed, m.bus 5)

theorem edgeArm (d : Walk.Direction) (r : Registers) (s : Store) (miss : Bool) :
    let z := edgeComparison d r s
    probeObservation (run edgeBus (jump edgeBus 5 ⟨{z with pc := 0xa7f0},s,false⟩ miss)
      (if miss then 0 else 2)) =
    (if miss then 0xa7f5 else 0xa825, false, if miss then s 5 else token d) := by
  dsimp only
  cases miss <;> core_rfl

theorem probe_exact (d : Walk.Direction) (r : Registers) (s : Store) :
    let hit := threshold d == s 0x64
    probeObservation (run edgeBus (edgeHere d r s) (if hit then 5 else 3)) =
      (if hit then 0xa825 else 0xa7f5, false, if hit then token d else s 5) := by
  have h := edgeArm d r s ((edgeComparison d r s).p &&& 2 == 0)
  dsimp only at h
  rw [← edgeBranch, ← combine] at h
  unfold edgeComparison loadCmp at h
  rw [compareEnd] at h
  dsimp only
  cases hEq : threshold d == s 0x64 <;> rw [hEq] at h <;> exact h

def exitHere (r : Registers) (s : Store) : Machine Store :=
  ⟨{r with pc := 0xa6f6},s,false⟩

def probeReg (r : Registers) (s : Store) := readA r (s 5)

theorem hasProbe (r : Registers) (s : Store) :
    let z := probeReg r s
    run exitBus (exitHere r s) 2 =
      jump exitBus 28 ⟨{z with pc := 0xa6fa}, s, false⟩ (z.p &&& 2 != 0) := by
  dsimp only
  core_rfl

def gateReg (r : Registers) (s : Store) :=
  let a := r.a >>> 1
  let p := withNZ (setFlag r.p 1 (r.a &&& 1 != 0)) a
  compareReg {r with a,p} a (s 0x372)

theorem probeDirection (r : Registers) (s : Store) :
    let z := gateReg r s
    run exitBus ⟨{r with pc := 0xa6fa},s,false⟩ 3 =
      jump exitBus 22 ⟨{z with pc := 0xa700},s,false⟩ (z.p &&& 2 == 0) := by
  dsimp only
  core_rfl

def exits (m : Machine Store) := (m.cpu.pc, m.jammed, m.bus 0x51, m.bus 0x67, m.bus 0x80)

theorem lastArm (r : Registers) (s : Store) (miss : Bool) :
    exits (run exitBus (jump exitBus 22 ⟨{r with pc := 0xa700},s,false⟩ miss)
      (if miss then 0 else 4)) =
      if miss then (0xa716, false, s 0x51, s 0x67, s 0x80)
      else (0xa708, false, s 0x51 + 1, 0, 0) := by
  cases miss <;> core_rfl

def matched (s : Store) : Bool := s 5 ≠ 0 && (s 5).toNat / 2 == (s 0x372).toNat

theorem stairs_exact (r : Registers) (s : Store) :
    exits (run exitBus (exitHere r s) (if s 5 == 0 then 2 else if matched s then 9 else 5)) =
      if matched s then (0xa708, false, s 0x51 + 1, 0, 0)
      else (0xa716, false, s 0x51, s 0x67, s 0x80) := by
  have h := hasProbe r s
  dsimp only at h
  have flag : ((probeReg r s).p &&& 2 != 0) = (s 5 == 0) := withNZ_zero _ _
  rw [flag] at h
  by_cases zero : s 5 = 0
  · have miss : matched s = false := by simp [matched, zero]
    simp only [miss, zero, beq_self_eq_true, ↓reduceIte, Bool.false_eq_true]
    rw [h, zero]
    have idle (z : Registers) : exits (jump exitBus 28 ⟨{z with pc := 0xa6fa},s,false⟩ true) =
        (0xa716, false, s 0x51, s 0x67, s 0x80) := by core_rfl
    exact idle (probeReg r s)
  · have cond : (s 5 == 0) = false := by simp [zero]
    rw [cond] at h
    have next : run exitBus (exitHere r s) 2 = ⟨{probeReg r s with pc := 0xa6fa},s,false⟩ :=
      h.trans (by core_rfl)
    have j := lastArm (gateReg (probeReg r s) s) s ((gateReg (probeReg r s) s).p &&& 2 == 0)
    rw [← probeDirection, ← next, ← combine, ← combine] at j
    have dirEq : ((gateReg (probeReg r s) s).p &&& 2 == 0) = !(matched s) := by
      unfold gateReg
      dsimp only
      rw [compareEnd]
      have halves (a : UInt8) : (a >>> 1).toNat = a.toNat / 2 :=
        (by decide : ∀ i : Fin 256, (UInt8.ofFin i >>> 1).toNat = i.val / 2) a.toFin
      simp [matched, zero, probeReg, readA]
      apply Bool.eq_iff_iff.mpr
      simp only [beq_iff_eq, ← UInt8.toNat_inj, halves]
    rw [dirEq] at j
    rw [cond]
    cases hm : matched s <;> rw [hm] at j <;> exact j

/-- Connect a single edge test to the later mode check. The caller must
supply a cleared probe, carry the result through the intervening code
and preserve the floor direction. Neither test reads a boss flag. -/
theorem exit_join (d : Walk.Direction) (r : Registers) (s t : Store)
    (clear : s 5 = 0)
    (probe : t 5 = (probeObservation (run edgeBus (edgeHere d r s)
      (if threshold d == s 0x64 then 5 else 3))).2.2)
    (same : t 0x372 = s 0x372) :
    matched t = Progress.Gate.open
      ⟨(token d).toNat, (s 0x372).toNat, (threshold d).toNat, (s 0x64).toNat⟩ := by
  rw [probe_exact] at probe
  have equal : ((threshold d).toNat == (s 0x64).toNat) = (threshold d == s 0x64) := by
    apply Bool.eq_iff_iff.mpr
    simp [UInt8.toNat_inj]
  simp only [matched, Progress.Gate.open, probe, same, equal, clear]
  cases e : threshold d == s 0x64 <;> cases d <;> simp [token]

end Lemurs.NES.Games.KungFu.Decomp
