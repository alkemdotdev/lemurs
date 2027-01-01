import Lemurs.NES.Accelerator.ApuStretch

/-! Generate the CPU-visible APU schedules, the audio clocks and the mixer levels
    from the executable 2A03 model. -/
namespace Lemurs.NES.Accelerator

private def list (values : List Nat) : String :=
  "[" ++ String.intercalate ", " (values.map toString) ++ "]"

private def table (name ty : String) (size : Nat) (value : Nat → Nat) : String :=
  s!"static {name}: [{ty}; {size}] = {list ((List.range size).map value)};\n"

/-- Observe one step at each legal phase, stopping at the first wrap. Keep the
    phases where a tick does more than count, each with the events it shows.
    An envelope restart reveals a quarter-frame clock. The length counter
    reveals a half-frame clock. Reading an initially cleared IRQ reveals the
    separate, transient status bit. -/
private def sequence (fiveStep : Bool) : Option (List (Nat × List String)) := Id.run do
  let mut steps := []
  for i in [:65536] do
    let s := { APU.init with fiveStep, phase := i.toUInt16, pulse1 := 1 }
    let next := APU.tick { s with channels.noise.envelope.start := true }
    let seen := [("QUARTER", !next.channels.noise.envelope.start), ("HALF", next.pulse1 == 0),
      ("RAISE", next.frameIrq), ("WRAP", next.phase == 0),
      ("PULSE", (APU.readStatus s 0).1 &&& 64 != 0)].filter (·.2)
    if !seen.isEmpty then steps := steps ++ [(i, seen.map (·.1))]
    if next.phase == 0 then return steps
  return none

/-- Look up the events of one phase, or find the next phase that has any. -/
private def schedule : Option String := do
  let four ← sequence false
  let five ← sequence true
  let (raise, _) ← four.find? (·.2.contains "RAISE")
  let phases := fun steps ↦ list (steps.map (·.1))
  let arms := fun (mode : Bool) steps ↦ String.join <| steps.map fun (phase, events) ↦
    s!"        ({phase}, {mode}) => {String.intercalate " | " events},\n"
  return s!"const FRAME_IRQ_STEP: u16 = {raise};\n" ++
    s!"static SEQUENCE_STEPS: [&[u16]; 2] = [&{phases four}, &{phases five}];\n" ++
    "#[inline]\nfn events(phase: u16, five_step: bool) -> u8 {\n" ++
    "    match (phase, five_step) {\n" ++ arms false four ++ arms true five ++
    "        _ => 0,\n    }\n}\n"

/-- Exercise register writes, reads and DMC buffer fills across three complete
    13,125-cycle sampling intervals. Out of `spread` cycles, 20 write and 4 read on
    average. The Rust unit tests compare the signed PCM words in order. -/
private def audioCheck (name : String) (getFirst : Bool) (spread : Nat) : String := Id.run do
  let mut s := if getFirst then APU.init else APU.tick APU.init
  let mut seed := 71329
  let mut samples := #[]
  for i in [:3 * 13125] do
    seed := (1664525 * seed + 1013904223) % 4294967296
    let value := (seed / 65536).toUInt8
    if seed % spread < 20 then s := APU.write s (0x4000 + (seed / 256) % 24) value
    else if seed % spread < 24 then s := (APU.readStatus s value).2
    else if (APU.fetch s).isSome then s := APU.supply s value
    s := APU.tick s
    if (i + 1) * 352 / 13125 > i * 352 / 13125 then
      samples := samples.push (APU.mix s >>> 1).toNat
  return s!"#[cfg(test)]\nstatic {name}: [i16; 1056] = {list samples.toList};\n"

/-- The frame schedule, channel lengths and DMC periods use the same
    status, write and tick paths as the reference console. -/
def apuRust : String :=
  let lengths := table "LENGTHS" "u8" 32 fun i ↦
    let enabled := APU.write APU.init 0x4015 1
    (APU.tick (APU.write enabled 0x4003 (i.toUInt8 <<< 3))).pulse1.toNat
  let periods := table "PERIODS" "u16" 16 fun i ↦
    (APU.write APU.init 0x4010 i.toUInt8).dmc.period.toNat
  let noise := table "NOISE_PERIODS" "u16" 16 fun i ↦
    (APU.tick (APU.write APU.init 0x400e i.toUInt8)).channels.noise.period.toNat
  -- Bit i of a duty is the level at step i of the waveform.
  let duty := table "DUTY" "u8" 4 fun i ↦
    (List.range 8).foldl (init := 0) fun bits phase ↦
      let pulse := { envelope.control := i.toUInt8 <<< 6 ||| 0x1f, period := 8
                     phase := phase.toUInt8 : APU.Channels.Pulse }
      let level := (APU.levels { channels.pulse1 := pulse, pulse1 := 1 }).pulse1
      if level == 0 then bits else bits ||| 1 <<< phase
  let triangle := table "TRIANGLE" "u8" 32 fun i ↦
    (APU.levels { channels.triangle.phase := i.toUInt8 }).triangle.toNat
  lengths ++ periods ++ noise ++ duty ++ triangle ++
    -- `mix_eq_tables` shows that the sum of two entries is the mixer's output.
    table "PULSE_MIX" "u16" 31 (pulseMix · |>.toNat) ++
    table "TND_MIX" "u16" 32768 (tndMix · |>.toNat) ++
    audioCheck "GET_AUDIO" true 100 ++ audioCheck "PUT_AUDIO" false 100 ++
    audioCheck "GET_SPARSE_AUDIO" true 2000 ++ audioCheck "PUT_SPARSE_AUDIO" false 2000 ++
    s!"const DMC_START_TIMER: u16 = {APU.init.dmc.timer};\n" ++
    schedule.getD "compile_error!(\"APU sequencer did not wrap\");\n"

end Lemurs.NES.Accelerator
