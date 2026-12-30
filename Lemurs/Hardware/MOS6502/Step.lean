import Lemurs.Hardware.MOS6502.Unofficial

/-! One instruction on a caller-supplied bus. -/
namespace Lemurs.Hardware.MOS6502

private def executeOne (v : Variant) (b : RdyBus α) (nmi : α → Bool) (lxaMask : UInt8) : Run α Unit := do
  let op ← fetch b
  unless ← officialWithNmi v b op nmi do
    let some action := unofficial? v b op lxaMask | unreachable!
    action

/-- Run one opcode with the platform's NMI latch available to BRK on cycle 4. -/
def stepWithNmi (v : Variant) (b : RdyBus α) (nmi : α → Bool) (m : Machine α)
    (lxaMask : UInt8 := 0xee) : Machine α :=
  if m.jammed then m else (executeOne v b nmi lxaMask m).2

/-- Fetch exactly once, then execute the instruction. KIL returns a jammed machine after
the finite trace used by SingleStepTests v1. Further calls leave even the bus unchanged. -/
def step (v : Variant) (b : Bus α) (m : Machine α) : Machine α :=
  stepWithNmi v { toBus := b } (fun _ ↦ false) m

/-- Once a chip jams, more instructions cannot change the CPU or access the bus. -/
theorem jam_stops (v : Variant) (b : Bus α) (m : Machine α) (h : m.jammed = true) :
    step v b m = m := by simp [step, stepWithNmi, h]

set_option maxRecDepth 4096 in
private theorem toggling_decimal_preserves_carry (p : UInt8) :
    (p ^^^ 8) &&& 1 = p &&& 1 := by
  have aux : ∀ n : Fin 256, (UInt8.ofFin n ^^^ 8) &&& 1 = UInt8.ofFin n &&& 1 := by decide
  exact aux p.toFin

/-- The 2A03 stores the decimal flag but it cannot change the ADC result byte. -/
theorem nes_adc_binary (r : Registers) (d : UInt8) :
    (adc .nes {r with p := r.p ^^^ 8} d).a = (adc .nes r d).a := by
  simp [adc, show (Variant.nes == Variant.nmos) = false from rfl, toggling_decimal_preserves_carry]

/-- The same independence holds when subtracting with borrow. -/
theorem nes_sbc_binary (r : Registers) (d : UInt8) :
    (sbc .nes {r with p := r.p ^^^ 8} d).a = (sbc .nes r d).a := by
  simp [sbc, show (Variant.nes == Variant.nmos) = false from rfl, toggling_decimal_preserves_carry]

-- Exercise the decoder boundary on a bus that counts every access. A miss in the
-- documented decoder must leave the post-fetch state untouched for the second decoder.
#guard
  let b : Bus Nat := ⟨fun n _ ↦ (0, n + 1), fun n _ _ ↦ n + 1⟩
  let m : Machine Nat := ⟨⟨1, 0, 0, 0, 0x20, 0xfd⟩, 1, false⟩
  let ops := (List.range 256).map Nat.toUInt8
  [Variant.nes, Variant.nmos].all fun v ↦
    let undocumented := fun op ↦ (unofficial? v { toBus := b } op).isSome
    ops.countP undocumented == 105 && ops.all fun op ↦
      let (recognized, next) := official v b op m
      recognized != undocumented op && (recognized || next == m)

-- A halted machine must never fetch another instruction, even across a PC wrap.
#guard
  let b : Bus Nat := ⟨fun n _ ↦ (0x02, n + 1), fun n _ _ ↦ n + 1⟩
  let m : Machine Nat := ⟨⟨0xffff, 0, 0, 0, 0x20, 0xfd⟩, 0, false⟩
  let halted := step .nes b m
  halted.jammed && halted.bus == 11 && halted.cpu.pc == 0 && step .nes b halted == halted

end Lemurs.Hardware.MOS6502
