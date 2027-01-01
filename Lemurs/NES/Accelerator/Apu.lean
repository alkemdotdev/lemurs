import Lemurs.NES.APU

/-! Generate the CPU-visible APU schedules and audio clocks from the executable 2A03 model. -/
namespace Lemurs.NES.Accelerator

private def table (name ty : String) (size : Nat) (value : UInt8 → Nat) : String :=
  let entries := (List.range size).map fun i ↦ toString (value i.toUInt8)
  s!"const {name}: [{ty}; {size}] = [" ++ String.intercalate ", " entries ++ "];\n"

/-- Observe one step at each legal phase, stopping at the first wrap.
    An envelope restart reveals a quarter-frame clock. The length counter
    reveals a half-frame clock. Reading an initially cleared IRQ reveals the
    separate, transient status bit. -/
private def sequenceArms (fiveStep : Bool) : String × Nat := Id.run do
  let mut arms := ""
  for i in [:65536] do
    let s := { APU.init with fiveStep, phase := i.toUInt16, pulse1 := 1 }
    let next := APU.tick { s with channels.noise.envelope.start := true }
    let mut events := #[]
    if !next.channels.noise.envelope.start then events := events.push "QUARTER"
    if next.pulse1 == 0 then events := events.push "HALF"
    if next.frameIrq then events := events.push "RAISE"
    if next.phase == 0 then events := events.push "WRAP"
    if (APU.readStatus s 0).1 &&& 64 != 0 then events := events.push "PULSE"
    if !events.isEmpty then
      let mask := String.intercalate " | " events.toList
      arms := arms ++ s!"        ({i}, {fiveStep}) => {mask},\n"
    if next.phase == 0 then return (arms, i + 1)
  return ("compile_error!(\"APU sequencer did not wrap\");", 0)

/-- Exercise register writes, reads and DMC buffer fills across three complete
    13,125-cycle sampling intervals. The Rust unit test compares the signed PCM words in order. -/
private def audioCheck (name : String) (getFirst : Bool) : String := Id.run do
  let mut s := if getFirst then APU.init else APU.tick APU.init
  let mut seed := 71329
  let mut samples := #[]
  for i in [:3 * 13125] do
    seed := (1664525 * seed + 1013904223) % 4294967296
    let value := (seed / 65536).toUInt8
    if seed % 100 < 20 then s := APU.write s (0x4000 + (seed / 256) % 24) value
    else if seed % 100 < 24 then s := (APU.readStatus s value).2
    else if (APU.fetch s).isSome then s := APU.supply s value
    s := APU.tick s
    if (i + 1) * 352 / 13125 > i * 352 / 13125 then
      samples := samples.push (toString (APU.mix s >>> 1))
  return s!"#[cfg(test)]\nconst {name}: [i16; 1056] = [" ++ String.intercalate ", " samples.toList ++ "];\n"

/-- The frame schedule, channel lengths and DMC periods use the same
    status, write and tick paths as the reference console. -/
def apuRust : String :=
  let lengths := table "LENGTHS" "u8" 32 fun i ↦
    let enabled := APU.write APU.init 0x4015 1
    (APU.tick (APU.write enabled 0x4003 (i <<< 3))).pulse1.toNat
  let periods := table "PERIODS" "u16" 16 fun i ↦
    (APU.write APU.init 0x4010 i).dmc.period.toNat
  let noise := table "NOISE_PERIODS" "u16" 16 fun i ↦
    (APU.tick (APU.write APU.init 0x400e i)).channels.noise.period.toNat
  let (four, fourLength) := sequenceArms false
  let (five, fiveLength) := sequenceArms true
  lengths ++ periods ++ noise ++
    audioCheck "GET_AUDIO" true ++ audioCheck "PUT_AUDIO" false ++
    s!"const SEQUENCE_LENGTH: [u32; 2] = [{fourLength}, {fiveLength}];\n" ++
    s!"const DMC_START_TIMER: u16 = {APU.init.dmc.timer};\n" ++
    "#[inline]\nfn events(phase: u16, five_step: bool) -> u8 {\n" ++
    "    match (phase, five_step) {\n" ++ four ++ five ++
    "        _ => 0,\n    }\n}\n"

end Lemurs.NES.Accelerator
