import Lemurs.NES.APU

/-! Facts behind `Apu::advance` in the Rust accelerator. Between two sequencer
    steps the chip only counts. Dividers, sample instants, the noise register and
    the mixer then have closed forms. Each one is stated here next to the rule it
    replaces. The Rust tests compare the whole chip with single ticks. -/
namespace Lemurs.NES.Accelerator
open APU.Channels (Levels)

/-! ## Dividers -/

/-- The clocks of a down counter within `n` ticks, and the ticks left until another one. -/
def dividerRun (first every n : Nat) : Nat × Nat :=
  if n < first then (0, first - n)
  else (1 + (n - first) / every, every - (n - first) % every)

theorem dividerRun_zero (first every : Nat) (h : 0 < first) :
    dividerRun first every 0 = (0, first) := by
  simp [dividerRun, h]

/-- One more tick either clocks the unit and reloads the counter, or counts down. -/
theorem dividerRun_succ (first every n : Nat) (hf : 0 < first) (he : 0 < every) :
    dividerRun first every (n + 1) =
      let (clocks, left) := dividerRun first every n
      if left = 1 then (clocks + 1, every) else (clocks, left - 1) := by
  by_cases h : n < first
  · by_cases h1 : n + 1 = first
    · subst h1; simp [dividerRun]
    · have h2 : n + 1 < first := by omega
      have h3 : first - n ≠ 1 := by omega
      simp [dividerRun, h, h2, h3]; omega
  · obtain ⟨k, rfl⟩ : ∃ k, n = first + k := ⟨n - first, by omega⟩
    have h1 : ¬ first + k + 1 < first := by omega
    have e : first + k + 1 - first = k + 1 := by omega
    have step := Nat.mod_add_mod k every 1
    have bound := Nat.mod_lt k he
    simp only [dividerRun, if_neg h, if_neg h1, e, Nat.add_sub_cancel_left]
    by_cases last : k % every + 1 = every
    · have m : (k + 1) % every = 0 := by rw [← step, last, Nat.mod_self]
      have l : every - k % every = 1 := by omega
      simp [l, m, Nat.succ_div_of_mod_eq_zero m, Nat.add_assoc]
    · have m : (k + 1) % every = k % every + 1 := by rw [← step, Nat.mod_eq_of_lt (by omega)]
      have l : every - k % every ≠ 1 := by omega
      rw [if_neg l, m, Nat.succ_div_of_mod_ne_zero (by omega)]
      simp; omega

/-! ## Samples

Each CPU cycle adds some parts to the sample clock, 352 on NTSC. A sample is due
at every 13,125 parts there. `Region.sampleClock` has the numbers of each region.
Cycles count from one, and a sample hears every clock up to its own cycle. -/

/-- Parts per cycle and parts per sample. -/
def cycleParts (r : Region) : Nat := r.sampleClock.1
def sampleParts (r : Region) : Nat := r.sampleClock.2

/-- The cycle that takes sample `n` of a stretch. -/
def sampleCycle (r : Region) (phase n : Nat) : Nat :=
  (sampleParts r * (n + 1) - phase + cycleParts r - 1) / cycleParts r

theorem sampleCycle_le (r : Region) (phase n cycle : Nat) :
    sampleCycle r phase n ≤ cycle ↔ sampleParts r * (n + 1) ≤ phase + cycleParts r * cycle := by
  cases r <;> simp only [sampleCycle, sampleParts, cycleParts, Region.sampleClock] <;> omega

/-- The first sample that hears a clock, for dividers slower than the samples. -/
theorem heard_from (r : Region) (phase n cycle : Nat) (_ : phase < sampleParts r) (_ : 0 < cycle) :
    cycle ≤ sampleCycle r phase n ↔
      (phase + cycleParts r * (cycle - 1)) / sampleParts r ≤ n := by
  cases r <;> simp only [sampleCycle, sampleParts, cycleParts, Region.sampleClock] at * <;> omega

/-- The clocks that a sample has heard, for dividers faster than the samples. -/
theorem clocks_by_sample (r : Region) (first every phase n : Nat) (_ : phase < sampleParts r)
    (_ : 0 < first) (he : 0 < every) :
    (dividerRun first every (sampleCycle r phase n)).1 =
      (sampleParts r * (n + 1) - phase - 1 + cycleParts r * (every + 1) - cycleParts r * first) /
        (cycleParts r * every) := by
  have whole :
      (sampleParts r * (n + 1) - phase - 1 + cycleParts r * (every + 1) - cycleParts r * first) /
        cycleParts r = sampleCycle r phase n + every - first := by
    cases r <;> simp only [sampleCycle, sampleParts, cycleParts, Region.sampleClock] at * <;> omega
  rw [← Nat.div_div_eq_div_mul, whole]
  unfold dividerRun
  by_cases h : sampleCycle r phase n < first
  · rw [if_pos h, Nat.div_eq_of_lt (by omega)]
  · rw [if_neg h, show sampleCycle r phase n + every - first =
      sampleCycle r phase n - first + every by omega, Nat.add_div_right _ he, Nat.add_comm]

/-- That division as a multiplication by the reciprocal, rounded up. -/
theorem reciprocal_exact (x d : Nat) (hd : 0 < d) (h : x * d < 2 ^ 48) :
    x * (2 ^ 48 / d + 1) / 2 ^ 48 = x / d := by
  generalize 2 ^ 48 = one at *
  have hq := Nat.div_add_mod one d
  have hr := Nat.mod_lt one hd
  have hx := Nat.div_add_mod x d
  have hm := Nat.mod_lt x hd
  generalize one / d = q at *
  generalize one % d = r at *
  generalize x / d = k at *
  generalize x % d = m at *
  subst hq hx
  have near : d * k + m < q + r := by
    apply Nat.lt_of_not_le
    intro far
    have := Nat.mul_le_mul_right d far
    have : r ≤ r * d := Nat.le_mul_of_pos_right r hd
    have : (q + r) * d = d * q + r * d := by rw [Nat.add_mul, Nat.mul_comm q d]
    omega
  have kr : k * r ≤ k * d := Nat.mul_le_mul_left k (Nat.le_of_lt hr)
  have mq : (m + 1) * q ≤ d * q := Nat.mul_le_mul_right q hm
  have swap : d * k * q = k * (d * q) := by rw [Nat.mul_comm d k, Nat.mul_assoc]
  apply Nat.div_eq_of_lt_le <;> simp only [Nat.mul_add, Nat.add_mul, Nat.mul_one, Nat.one_mul] at * <;>
    rw [swap] <;> have := Nat.mul_comm d k <;> omega

/-! ## Noise -/

/-- Every bit that leaves the register is the sum of two earlier ones. Adding the
    rule to itself, moved by its own distances, cancels the middle terms. -/
theorem rule_doubles (b : Nat → Bool) (far near : Nat) (h : ∀ n, b (n + far) = (b n ^^ b (n + near)))
    (n : Nat) : b (n + 2 * far) = (b n ^^ b (n + 2 * near)) := by
  have e1 := h (n + far)
  have e2 := h (n + near)
  rw [show n + far + far = n + 2 * far by omega] at e1
  rw [show n + near + far = n + far + near by omega,
    show n + near + near = n + 2 * near by omega] at e2
  rw [e1, h n, e2]
  cases b n <;> cases b (n + near) <;> cases b (n + 2 * near) <;> rfl

/-- The register after many clocks, 32 at a time. `rule_doubles` applied twice to the
    distances 15 and `tap` gives 60 and `4 * tap`. -/
private def noiseAfter (tap shift : UInt64) (clocks : Nat) : UInt64 := Id.run do
  let mut window := shift
  for i in [:6] do
    let next := (window ^^^ (window >>> tap)) >>> (9 * i).toUInt64 &&& 0x1ff
    window := window ||| next <<< (15 + 9 * i).toUInt64
  for _ in [:clocks / 32] do
    window := window >>> 32 ||| ((window ^^^ (window >>> (4 * tap))) >>> 4) <<< 32
  return window >>> (clocks % 32).toUInt64 &&& 0x7fff

-- Both sides only move and add bits. The 15 registers with a single bit cover the rest.
#guard [true, false].all fun mode ↦ (List.range 15).all fun bit ↦ Id.run do
  let shift : UInt16 := 1 <<< bit.toUInt16
  let mut s : APU.Channels.State := { noise := { mode, shift, period := 2 } }
  for clocks in [:100] do
    if noiseAfter (if mode then 6 else 1) shift.toUInt64 clocks != s.noise.shift.toUInt64 then
      return false
    s := APU.Channels.tick s true false
  return true

/-! ## Mixer -/

/-- A state whose five converters hold the given levels. Constant volume drives
    the pulses at their last duty, and the noise while its register is even. -/
def sounding (v : Levels) : APU.State :=
  let pulse := fun (volume : UInt8) ↦
    { envelope.control := 0xd0 ||| volume, period := 8 : APU.Channels.Pulse }
  { channels := { pulse1 := pulse v.pulse1, pulse2 := pulse v.pulse2
                  triangle.phase := 15 - v.triangle
                  noise := { envelope.control := 0x10 ||| v.noise, shift := 0 } }
    pulse1 := 1, pulse2 := 1, noise := 1, dmc.output := v.dmc }

/-- The pulse pair reaches the mixer as one sum from 0 to 30. -/
def pulseMix (sum : Nat) : UInt16 :=
  let first := min sum 15
  APU.mix (sounding { pulse1 := first.toUInt8, pulse2 := (sum - first).toUInt8 })

/-- The triangle, noise and DMC share the other half of the mixer. -/
def tndMix (index : Nat) : UInt16 :=
  APU.mix (sounding { triangle := (index % 16).toUInt8, noise := (index / 16 % 16).toUInt8
                      dmc := (index / 256).toUInt8 })

/-- What a converter can hold. The envelopes and the DMC never exceed it. -/
structure InRange (v : Levels) : Prop where
  pulse1 : v.pulse1.toNat < 16
  pulse2 : v.pulse2.toNat < 16
  triangle : v.triangle.toNat < 16
  noise : v.noise.toNat < 16
  dmc : v.dmc.toNat < 128

private theorem each {n : Nat} {p : UInt8 → Prop} (h : ∀ i : Fin n, p (UInt8.ofNat i)) (x : UInt8)
    (hx : x.toNat < n) : p x := by
  simpa using h ⟨x.toNat, hx⟩

private theorem levels_sounding (v : Levels) (h : InRange v) : APU.levels (sounding v) = v := by
  obtain ⟨a, b, t, n, d⟩ := v
  have ha := each (p := fun x ↦ (APU.levels (sounding ⟨x, 0, 0, 0, 0⟩)).pulse1 = x) (by decide) a h.pulse1
  have hb := each (p := fun x ↦ (APU.levels (sounding ⟨0, x, 0, 0, 0⟩)).pulse2 = x) (by decide) b h.pulse2
  have ht := each (p := fun x ↦ (APU.levels (sounding ⟨0, 0, x, 0, 0⟩)).triangle = x) (by decide) t h.triangle
  have hn := each (p := fun x ↦ (APU.levels (sounding ⟨0, 0, 0, x, 0⟩)).noise = x) (by decide) n h.noise
  have hd := each (p := fun x ↦ (APU.levels (sounding ⟨0, 0, 0, 0, x⟩)).dmc = x) (by decide) d h.dmc
  exact congr (congr (congr (congr (congrArg Levels.mk ha) hb) ht) hn) hd

/-- The mixer sees a state only through its five levels. -/
private theorem mix_of_levels (s r : APU.State) (h : APU.levels s = APU.levels r) :
    APU.mix s = APU.mix r := by
  unfold APU.mix APU.Channels.mix
  unfold APU.levels at h
  rw [h]

private theorem mix_split (v : Levels) (h : InRange v) :
    APU.mix (sounding v) = APU.mix (sounding { pulse1 := v.pulse1, pulse2 := v.pulse2 }) +
      APU.mix (sounding { triangle := v.triangle, noise := v.noise, dmc := v.dmc }) := by
  have e := levels_sounding v h
  have e1 := levels_sounding { pulse1 := v.pulse1, pulse2 := v.pulse2 }
    ⟨h.pulse1, h.pulse2, by simp, by simp, by simp⟩
  have e2 := levels_sounding { triangle := v.triangle, noise := v.noise, dmc := v.dmc }
    ⟨by simp, by simp, h.triangle, h.noise, h.dmc⟩
  unfold APU.mix APU.Channels.mix
  unfold APU.levels at e e1 e2
  rw [e, e1, e2, ← UInt64.toUInt16_add]
  simp

private theorem mix_pulses (a b : UInt8) (ha : a.toNat < 16) (hb : b.toNat < 16) :
    pulseMix (a.toNat + b.toNat) = APU.mix (sounding { pulse1 := a, pulse2 := b }) := by
  have same : ∀ c d : UInt8, c.toNat < 16 → d.toNat < 16 → c.toNat + d.toNat = a.toNat + b.toNat →
      APU.mix (sounding { pulse1 := c, pulse2 := d }) =
        APU.mix (sounding { pulse1 := a, pulse2 := b }) := by
    intro c d hc hd h
    have sum : c.toUInt64 + d.toUInt64 = a.toUInt64 + b.toUInt64 := by
      apply UInt64.toNat_inj.mp
      simp only [UInt64.toNat_add, UInt8.toNat_toUInt64, h]
    have e := levels_sounding { pulse1 := a, pulse2 := b } ⟨ha, hb, by simp, by simp, by simp⟩
    have e1 := levels_sounding { pulse1 := c, pulse2 := d } ⟨hc, hd, by simp, by simp, by simp⟩
    unfold APU.mix APU.Channels.mix
    unfold APU.levels at e e1
    simp only [e, e1, sum]
  apply same <;> simp <;> omega

/-- Two lookups replace both divisions of the mixer, whatever the state. -/
theorem mix_eq_tables (s : APU.State) (h : InRange (APU.levels s)) :
    let v := APU.levels s
    APU.mix s = pulseMix (v.pulse1.toNat + v.pulse2.toNat) +
      tndMix (v.triangle.toNat + 16 * v.noise.toNat + 256 * v.dmc.toNat) := by
  intro v
  have others : tndMix (v.triangle.toNat + 16 * v.noise.toNat + 256 * v.dmc.toNat) =
      APU.mix (sounding { triangle := v.triangle, noise := v.noise, dmc := v.dmc }) := by
    have ht : v.triangle.toNat < 16 := h.triangle
    have hn : v.noise.toNat < 16 := h.noise
    have unpack : ∀ n (x : UInt8), n = x.toNat → n.toUInt8 = x := by rintro _ x rfl; simp
    unfold tndMix
    rw [unpack _ v.triangle (by omega), unpack _ v.noise (by omega), unpack _ v.dmc (by omega)]
  rw [mix_pulses _ _ h.pulse1 h.pulse2, others, ← mix_split v h]
  exact mix_of_levels _ _ (levels_sounding v h).symm

-- The loudest state uses the whole range. Its two halves still fit 16 bits.
#guard (pulseMix 30).toNat + (tndMix 32767).toNat == 65535
#guard (List.range 31).all fun p ↦ pulseMix p ≤ pulseMix 30
#guard (List.range 128).all fun d ↦ tndMix (256 * d + 255) ≤ tndMix 32767

end Lemurs.NES.Accelerator
