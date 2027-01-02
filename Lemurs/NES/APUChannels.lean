import Lemurs.NES.Region

/-! Sound channels of the 2A03 and the 2A07. The host supplies the frame clocks and
length gates. -/
namespace Lemurs.NES.APU.Channels

structure Envelope where
  control : UInt8 := 0
  start : Bool := false
  divider : UInt8 := 0
  decay : UInt8 := 0
  deriving Inhabited, Repr, BEq

structure Pulse where
  envelope : Envelope := {}
  period : UInt16 := 0
  timer : UInt16 := 0
  phase : UInt8 := 0
  sweep : UInt8 := 0
  divider : UInt8 := 0
  reload : Bool := false
  deriving Inhabited, Repr, BEq

structure Triangle where
  control : UInt8 := 0
  reload : Bool := false
  linear : UInt8 := 0
  period : UInt16 := 0
  timer : UInt16 := 0
  phase : UInt8 := 15  -- Choose the first zero DAC step for deterministic startup.
  deriving Inhabited, Repr, BEq

structure Noise where
  envelope : Envelope := {}
  mode : Bool := false
  period : UInt16 := 4
  timer : UInt16 := 0
  shift : UInt16 := 1
  deriving Inhabited, Repr, BEq

structure State where
  pulse1 : Pulse := {}
  pulse2 : Pulse := {}
  triangle : Triangle := {}
  noise : Noise := {}
  deriving Inhabited, Repr, BEq

structure Levels where
  pulse1 : UInt8 := 0
  pulse2 : UInt8 := 0
  triangle : UInt8 := 0
  noise : UInt8 := 0
  dmc : UInt8 := 0
  deriving Inhabited, Repr, BEq

private def low (period : UInt16) (v : UInt8) : UInt16 :=
  (period &&& 0x700) ||| v.toUInt16

private def high (period : UInt16) (v : UInt8) : UInt16 :=
  (period &&& (0xff : UInt16)) ||| ((v.toUInt16 &&& (7 : UInt16)) <<< 8)

private def Pulse.write (p : Pulse) (reg : Nat) (v : UInt8) : Pulse :=
  match reg with
  | 0 => { p with envelope.control := v }
  | 1 => { p with sweep := v, reload := true }
  | 2 => { p with period := low p.period v }
  -- The sequencer restarts immediately. The running timer keeps its count.
  | _ => { p with period := high p.period v, phase := 0, envelope.start := true }

/-- CPU cycles between noise shifts on later NTSC chips, including RP2A03G.
See https://www.nesdev.org/wiki/APU_Noise for the older chip's different final entry. -/
private def noisePeriods : Array UInt16 :=
  #[4, 8, 16, 32, 64, 96, 128, 160, 202, 254, 380, 508, 762, 1016, 2034, 4068]

private def palNoisePeriods : Array UInt16 :=
  #[4, 8, 14, 30, 60, 88, 118, 148, 188, 236, 354, 472, 708, 944, 1890, 3778]

/-- Apply a register write independently of the length counter enable bits. -/
def write (s : State) (addr : Nat) (v : UInt8) (region : Region := .ntsc) : State :=
  if addr < 0x4000 then s
  else if addr < 0x4004 then { s with pulse1 := s.pulse1.write (addr - 0x4000) v }
  else if addr < 0x4008 then { s with pulse2 := s.pulse2.write (addr - 0x4004) v }
  else
    match addr with
    | 0x4008 => { s with triangle.control := v }
    | 0x400a => { s with triangle.period := low s.triangle.period v }
    | 0x400b => { s with triangle.period := high s.triangle.period v, triangle.reload := true }
    | 0x400c => { s with noise.envelope.control := v }
    | 0x400e =>
      let periods := match region with | .pal => palNoisePeriods | _ => noisePeriods
      { s with noise.mode := v &&& 0x80 != 0, noise.period := periods[(v &&& 15).toNat]! }
    | 0x400f => { s with noise.envelope.start := true }
    | _ => s

private def Envelope.clock (e : Envelope) : Envelope :=
  let period := e.control &&& 15
  if e.start then { e with start := false, decay := 15, divider := period }
  else if e.divider != 0 then { e with divider := e.divider - 1 }
  else
    let decay := if e.decay != 0 then e.decay - 1 else if e.control &&& 32 != 0 then 15 else 0
    { e with divider := period, decay }

private def Triangle.clock (t : Triangle) : Triangle :=
  let linear := if t.reload then t.control &&& 127 else if t.linear != 0 then t.linear - 1 else 0
  { t with linear, reload := t.reload && t.control &&& 128 != 0 }

/-- The envelope still runs when constant volume overrides its output.
See https://www.nesdev.org/wiki/APU_Envelope and https://www.nesdev.org/wiki/APU_Triangle. -/
def quarter (s : State) : State :=
  { s with pulse1.envelope := s.pulse1.envelope.clock, pulse2.envelope := s.pulse2.envelope.clock,
           noise.envelope := s.noise.envelope.clock, triangle := s.triangle.clock }

private def Pulse.target (p : Pulse) (first : Bool) : UInt16 :=
  let delta := p.period >>> (p.sweep &&& 7).toUInt16
  if p.sweep &&& 8 == 0 then p.period + delta
  else if first && p.period > delta then p.period - delta - 1
  else p.period - delta

private def Pulse.muted (p : Pulse) (first : Bool) : Bool :=
  p.period < 8 || p.target first > 0x7ff

private def Pulse.clock (p : Pulse) (first : Bool) : Pulse :=
  let update := p.divider == 0 && p.sweep &&& 128 != 0 && p.sweep &&& 7 != 0 && !p.muted first
  let divider :=
    if p.divider == 0 || p.reload then (p.sweep >>> 4) &&& 7 else p.divider - 1
  { p with period := if update then p.target first else p.period, divider, reload := false }

/-- Clock only the sweeps. The host also calls `quarter` at half frames.
See https://www.nesdev.org/wiki/APU_Sweep for the channel-specific negative adjustment. -/
def half (s : State) : State :=
  { s with pulse1 := s.pulse1.clock true, pulse2 := s.pulse2.clock false }

private def Pulse.tick (p : Pulse) : Pulse :=
  if p.timer == 0 then { p with timer := p.period, phase := (p.phase + 1) &&& 7 }
  else { p with timer := p.timer - 1 }

private def Noise.tick (n : Noise) : Noise :=
  if n.timer != 0 then { n with timer := n.timer - 1 }
  else
    let tap : UInt16 := if n.mode then 6 else 1
    let feedback := (n.shift ^^^ (n.shift >>> tap)) &&& 1
    { n with timer := (n.period >>> 1) - 1, shift := (n.shift >>> 1) ||| (feedback <<< 14) }

private def Triangle.tick (t : Triangle) (length : Bool) : Triangle :=
  if t.timer != 0 then { t with timer := t.timer - 1 }
  else
    let phase := if length && t.linear != 0 then (t.phase + 1) &&& 31 else t.phase
    { t with timer := t.period, phase }

/-- Advance one CPU cycle. Only the triangle timer also counts odd cycles. -/
def tick (s : State) (even triLength : Bool) : State :=
  let triangle := s.triangle.tick triLength
  if even then
    { triangle, pulse1 := s.pulse1.tick, pulse2 := s.pulse2.tick, noise := s.noise.tick }
  else { s with triangle }

private def Envelope.level (e : Envelope) : UInt8 :=
  if e.control &&& 16 != 0 then e.control &&& 15 else e.decay

private def Pulse.level (p : Pulse) (first length : Bool) : UInt8 :=
  if !length || p.muted first then 0
  else
    -- Bit 0 is the first step in the waveforms at https://www.nesdev.org/wiki/APU_Pulse.
    let pattern : UInt8 := match p.envelope.control >>> 6 with
      | 0 => 0x02
      | 1 => 0x06
      | 2 => 0x1e
      | _ => 0xf9
    if (pattern >>> p.phase) &&& 1 == 0 then 0 else p.envelope.level

/-- Current DAC values. A halted triangle holds its last output. -/
def levels (s : State) (pulse1Length pulse2Length noiseLength : Bool) (dmc : UInt8) : Levels :=
  let phase := s.triangle.phase
  { pulse1 := s.pulse1.level true pulse1Length
    pulse2 := s.pulse2.level false pulse2Length
    triangle := if phase < 16 then 15 - phase else phase - 16
    noise := if noiseLength && s.noise.shift &&& 1 == 0 then s.noise.envelope.level else 0
    dmc := dmc &&& 127 }

/-- Approximate nonlinear mixer before analog filtering, resampling or DC removal.
Use the two full formulas at https://www.nesdev.org/wiki/APU_Mixer. Scale each group by
65535 and round separately. Reducing 65535/100 to 13107/20 keeps even the largest
numerator below 2^62 for 4-bit channels and a 7-bit DMC. -/
def mix (s : State) (pulse1Length pulse2Length noiseLength : Bool) (dmc : UInt8) : UInt16 :=
  let v := levels s pulse1Length pulse2Length noiseLength dmc
  let p := v.pulse1.toUInt64 + v.pulse2.toUInt64
  let pd := 20 * (8128 + 100 * p)
  let pulse := (9588 * 13107 * p + pd / 2) / pd
  let tnd := v.triangle.toUInt64 * (12241 * 22638) + v.noise.toUInt64 * (8227 * 22638)
             + v.dmc.toUInt64 * (8227 * 12241)
  let td := 20 * (8227 * 12241 * 22638 + 100 * tnd)
  (pulse + (15979 * 13107 * tnd + td / 2) / td).toUInt16

end Lemurs.NES.APU.Channels
