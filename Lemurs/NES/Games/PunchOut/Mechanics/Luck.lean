import Std

/-! The random byte at `$18`. The program rewrites it once per picture from a
    picture counter and a running sum of the buttons (`$85E9` in bank 7).
    Every chance in a fight reads this byte. Nothing else is random. -/
namespace Lemurs.NES.Games.PunchOut.Mechanics

/-- Reorder the bits of a byte. Bit `i` of the result copies bit `w[i]` of `b`. -/
def wire (w : List Nat) (b : Nat) : Nat :=
  (w.zipIdx.map fun (source, i) ↦ ((b >>> source) &&& 1) <<< i).sum

def frameWire : List Nat := [1, 3, 5, 7, 6, 4, 2, 0]
def buttonWire : List Nat := [0, 2, 4, 6, 7, 3, 5, 1]
def sumWire : List Nat := [0, 4, 1, 5, 2, 6, 3, 7]

/-- `frame` is the picture counter at `$1E`. `sum` is the button sum at `$19`. -/
structure Luck where
  frame : Nat
  sum : Nat
  deriving BEq, DecidableEq, Repr

/-- One picture. `buttons` is `$D0` from the picture before, with Right in bit 0,
    then Left, Down, Up, Start, Select, B and A. -/
def Luck.step (l : Luck) (buttons : Nat) : Luck :=
  ⟨(l.frame + 1) % 256, (l.sum + wire buttonWire buttons) % 256⟩

/-- The value of `$18` before anything in the picture uses it. -/
def Luck.byte (l : Luck) : Nat := (wire sumWire l.sum + wire frameWire l.frame) % 256

/-- Each use turns the byte right three times through the carry flag, so a second
    use in the same picture sees the same bits in other places. -/
def turn (carry : Bool) (b : Nat) : Nat :=
  b >>> 3 ||| carry.toNat <<< 5 ||| (b &&& 1) <<< 6 ||| ((b >>> 1) &&& 1) <<< 7

/-- The chance test at `$AEAB` (mask 15), `$AEC8` (mask 127) and `$AECE` (mask 255).
    A level equal to the mask always succeeds. -/
def chance (mask level b : Nat) : Bool := level == mask || (b &&& mask) < level

/-- Choose between two delays by bit 1 (`$B212`). True takes the first delay. -/
def coin (b : Nat) : Bool := b.testBit 1

/-- Choose one of eight entries (`$B1E3`, `$B344`). -/
def eighth (b : Nat) : Nat := b &&& 7

/-- How many of the 256 bytes pass a test. -/
def count (p : Nat → Bool) : Nat := (List.range 256).countP p

-- Three bytes from cycle-perfect's Tyson fight. Delays 16 and 24, then 32 and 8.
#guard (Luck.mk 0 0).byte == 0 && (Luck.mk 255 255).byte == 254
#guard coin 114 && !coin 112 && coin 150
#guard turn false 0b10110101 == 0b01010110 && turn true 0 == 32

/-! ## Exact odds -/

theorem coin_odds : count coin = 128 := by decide +kernel

theorem eighth_odds : ∀ i < 8, count (eighth · == i) = 32 := by decide +kernel

private theorem count_below (n m : Nat) : (List.range n).countP (· < m) = min m n := by
  induction n with
  | zero => simp
  | succ n ih =>
    rw [List.range_succ, List.countP_append, ih]
    by_cases h : n < m <;> simp [h] <;> omega

private theorem count_mod (k m q : Nat) :
    (List.range (q * k)).countP (· % k < m) = q * min m k := by
  induction q with
  | zero => simp
  | succ q ih =>
    rw [Nat.succ_mul, List.range_add, List.countP_append, ih, List.countP_map, Nat.succ_mul]
    congr 1
    rw [← count_below k m]
    apply List.countP_congr
    intro x hx
    have : x < k := List.mem_range.mp hx
    simp [Nat.mod_eq_of_lt this]

/-- A level below the mask succeeds for `level` masked values out of `mask + 1`. -/
theorem chance_odds (bits level : Nat) (h : bits ≤ 8) (below : level < 2 ^ bits - 1) :
    count (chance (2 ^ bits - 1) level) = 2 ^ (8 - bits) * level := by
  have power : 256 = 2 ^ (8 - bits) * 2 ^ bits := by rw [← Nat.pow_add, Nat.sub_add_cancel h]
  have same : ∀ b, chance (2 ^ bits - 1) level b = decide (b % 2 ^ bits < level) := by
    intro b
    simp [chance, Nat.and_two_pow_sub_one_eq_mod, Nat.ne_of_lt below]
  unfold count
  rw [power, List.countP_congr (fun b _ ↦ by rw [same b]), count_mod]
  rw [Nat.min_eq_left (by omega)]

theorem chance_sure (mask b : Nat) : chance mask mask b = true := by simp [chance]

-- Tyson repeats his first pair of uppercuts on 5 of 16 masked values.
#guard count (chance 15 5) == 80 && count (chance 15 15) == 256 && count (chance 15 14) == 224

/-! ## What the buttons can do

The wires have inverses, so a player who picks the right buttons picks the byte. -/

private def inverse (w : List Nat) : List Nat := (List.range 8).map fun i ↦ w.idxOf i

private theorem wire_lt (w : List Nat) (h : w = frameWire ∨ w = sumWire ∨ w = buttonWire) :
    ∀ b < 256, wire w b < 256 := by
  rcases h with h | h | h <;> subst h <;> decide +kernel

private theorem frame_onto : ∀ b < 256,
    wire (inverse frameWire) b < 256 ∧ wire frameWire (wire (inverse frameWire) b) = b := by decide +kernel

private theorem sum_onto : ∀ b < 256,
    wire (inverse sumWire) b < 256 ∧ wire sumWire (wire (inverse sumWire) b) = b := by decide +kernel

private theorem button_onto : ∀ b < 256,
    wire (inverse buttonWire) b < 256 ∧ wire buttonWire (wire (inverse buttonWire) b) = b := by decide +kernel

private theorem frame_back : ∀ b < 256, wire (inverse frameWire) (wire frameWire b) = b := by decide +kernel

/-- Some button byte gives any value you want on the next picture. It may need
    opposite directions, which a real pad cannot press. -/
theorem steer (l : Luck) (target : Nat) (h : target < 256) :
    ∃ buttons < 256, (l.step buttons).byte = target := by
  let f := wire frameWire ((l.frame + 1) % 256)
  have hf : f < 256 := wire_lt _ (.inl rfl) _ (Nat.mod_lt _ (by decide))
  obtain ⟨hs, es⟩ := sum_onto ((target + 256 - f) % 256) (Nat.mod_lt _ (by decide))
  let s := wire (inverse sumWire) ((target + 256 - f) % 256)
  obtain ⟨hb, eb⟩ := button_onto ((s + 256 - l.sum % 256) % 256) (Nat.mod_lt _ (by decide))
  refine ⟨_, hb, ?_⟩
  have sum : (l.sum + (s + 256 - l.sum % 256) % 256) % 256 = s := by omega
  show (wire sumWire ((l.sum + wire buttonWire _) % 256) + f) % 256 = target
  rw [eb, sum, es]
  omega

/-- Release every button for `n` pictures. -/
def Luck.wait (l : Luck) : Nat → Luck
  | 0 => l
  | n + 1 => (l.step 0).wait n

private theorem wait_eq (n : Nat) (l : Luck) (h : l.sum < 256) (g : l.frame < 256) :
    l.wait n = ⟨(l.frame + n) % 256, l.sum⟩ := by
  induction n generalizing l with
  | zero => simp [Luck.wait, Nat.mod_eq_of_lt g]
  | succ n ih =>
    have zero : wire buttonWire 0 = 0 := by decide +kernel
    rw [Luck.wait, ih _ (Nat.mod_lt _ (by decide)) (Nat.mod_lt _ (by decide))]
    simp only [Luck.step, zero, Nat.add_zero, Nat.mod_eq_of_lt h, Luck.mk.injEq, and_true]
    omega

/-- With released buttons the byte repeats after 256 pictures. -/
theorem released_period (l : Luck) (h : l.sum < 256) (g : l.frame < 256) : l.wait 256 = l := by
  rw [wait_eq 256 l h g, Nat.add_mod_right, Nat.mod_eq_of_lt g]

/-- In those 256 pictures the byte takes every value exactly once. -/
theorem released_once (l : Luck) (h : l.sum < 256) (g : l.frame < 256) (target : Nat)
    (t : target < 256) :
    ∃ n < 256, (l.wait n).byte = target ∧ ∀ m < 256, (l.wait m).byte = target → m = n := by
  let s := wire sumWire l.sum
  have hs : s < 256 := wire_lt _ (.inr (.inl rfl)) _ h
  obtain ⟨hf, ef⟩ := frame_onto ((target + 256 - s) % 256) (Nat.mod_lt _ (by decide))
  let f := wire (inverse frameWire) ((target + 256 - s) % 256)
  have byte : ∀ n, (l.wait n).byte = (s + wire frameWire ((l.frame + n) % 256)) % 256 := by
    intro n; rw [wait_eq n l h g]; rfl
  refine ⟨(f + 256 - l.frame) % 256, Nat.mod_lt _ (by decide), ?_, ?_⟩
  · rw [byte, show (l.frame + (f + 256 - l.frame) % 256) % 256 = f by omega, ef]
    omega
  · intro m hm e
    rw [byte] at e
    have hw := wire_lt _ (.inl rfl) ((l.frame + m) % 256) (Nat.mod_lt _ (by decide))
    have same : wire frameWire ((l.frame + m) % 256) = (target + 256 - s) % 256 := by omega
    have back := frame_back ((l.frame + m) % 256) (Nat.mod_lt _ (by decide))
    rw [same] at back
    have : f = (l.frame + m) % 256 := back
    omega

/-- Count the 65,536 pairs of counter and sum for which two coins on consecutive
    pictures both pass, if no button changes the sum between them. Independent
    coins would give 16,384. -/
def bothCoins : Nat :=
  ((List.range 256).map fun sum ↦ (List.range 256).countP fun frame ↦
    coin (Luck.mk frame sum).byte && coin ((Luck.mk frame sum).step 0).byte).sum

#guard bothCoins == 24576

end Lemurs.NES.Games.PunchOut.Mechanics
