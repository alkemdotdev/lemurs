import Lemurs.NES.APU

/-! Generate the CPU-visible APU schedules from the executable 2A03 model.
    The frame accelerator does not produce sound samples. -/
namespace Lemurs.NES.Accelerator

private def table (name ty : String) (size : Nat) (value : UInt8 → Nat) : String :=
  let entries := (List.range size).map fun i ↦ toString (value i.toUInt8)
  s!"const {name}: [{ty}; {size}] = [" ++ String.intercalate ", " entries ++ "];\n"

/-- Observe one step at each legal phase, stopping at the first wrap.
    A nonzero pulse length reveals a half-frame clock. Reading an initially
    cleared IRQ reveals the separate, transient status bit. -/
private def sequenceArms (fiveStep : Bool) : String × Nat := Id.run do
  let mut arms := ""
  for i in [:65536] do
    let s := { APU.init with fiveStep, phase := i.toUInt16, pulse1 := 1 }
    let next := APU.tick s
    let mut events := #[]
    if next.pulse1 == 0 then events := events.push "HALF"
    if next.frameIrq then events := events.push "RAISE"
    if next.phase == 0 then events := events.push "WRAP"
    if (APU.readStatus s 0).1 &&& 64 != 0 then events := events.push "PULSE"
    if !events.isEmpty then
      let mask := String.intercalate " | " events.toList
      arms := arms ++ s!"        ({i}, {fiveStep}) => {mask},\n"
    if next.phase == 0 then return (arms, i + 1)
  return ("compile_error!(\"APU sequencer did not wrap\");", 0)

/-- The frame schedule, channel lengths and DMC periods use the same
    status, write and tick paths as the reference console. -/
def apuRust : String :=
  let lengths := table "LENGTHS" "u8" 32 fun i ↦
    let enabled := APU.write APU.init 0x4015 1
    (APU.tick (APU.write enabled 0x4003 (i <<< 3))).pulse1.toNat
  let periods := table "PERIODS" "u16" 16 fun i ↦
    (APU.write APU.init 0x4010 i).dmc.period.toNat
  let (four, fourLength) := sequenceArms false
  let (five, fiveLength) := sequenceArms true
  lengths ++ periods ++
    s!"const SEQUENCE_LENGTH: [u32; 2] = [{fourLength}, {fiveLength}];\n" ++
    s!"const DMC_START_TIMER: u16 = {APU.init.dmc.timer};\n" ++
    "#[inline]\nfn events(phase: u16, five_step: bool) -> u8 {\n" ++
    "    match (phase, five_step) {\n" ++ four ++ five ++
    "        _ => 0,\n    }\n}\n"

end Lemurs.NES.Accelerator
