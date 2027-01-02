import Lemurs.NES.APUTypes

/-!
RP2A03G and its PAL relative RP2A07. Perform a bus access first and then call `tick` once,
including DMA stalls.
Cycle zero of `init` is a DMA get cycle. Use `power` for the other power-on alignment.
Use the earlier G revision's DMC behavior. It has the one-cycle aborted halt but lacks the
late G and H revisions' duplicate fetch on an implicit stop in the reload cycle.
The DMC's output clocks on gets and requests the next byte on a put. Reset alone decides the
cycle of the first output clock (see `timerAfterReset`).
A get on the shifter reload cycle leaves the buffer full. We model silence for that
output cycle. Bus timing tests alone cannot identify the bits played.
The 2A07 has other tables. A Dendy's clone of the 2A03G keeps the original ones.

* https://www.nesdev.org/wiki/APU_Frame_Counter
* https://www.nesdev.org/wiki/APU_Length_Counter
* https://www.nesdev.org/wiki/APU_DMC
* https://www.nesdev.org/wiki/DMA
-/
namespace Lemurs.NES.APU


/-- What the top five bits of a fourth channel register load. -/
def lengths : Array UInt8 :=
  #[10, 254, 20, 2, 40, 4, 80, 6, 160, 8, 60, 10, 14, 12, 26, 14,
    12, 16, 24, 18, 48, 20, 96, 22, 192, 24, 72, 26, 16, 28, 32, 30]

private def periods : Array UInt16 :=
  #[428, 380, 340, 320, 286, 254, 226, 214, 190, 160, 142, 128, 106, 84, 72, 54]

private def palPeriods : Array UInt16 :=
  #[398, 354, 316, 298, 276, 236, 210, 198, 176, 148, 132, 118, 98, 78, 66, 50]

private def dmcPeriod (region : Region) (rate : UInt8) : UInt16 :=
  let periods := match region with | .pal => palPeriods | _ => periods
  periods[(rate &&& 15).toNat]!

/-- Power-on before the CPU's reset sequence. -/
def init (region : Region := .ntsc) : State :=
  { region, dmc.period := dmcPeriod region 0 }

/-- The cycle of each step, counted from the first get after the sequencer resets.
    The interrupt rises one cycle before the last step of the short sequence. Either
    sequence wraps one cycle after its last step. -/
structure Steps where
  quarter : UInt16
  half : UInt16
  threeQuarters : UInt16
  last : UInt16
  /-- The last step of the five-step sequence. -/
  fifth : UInt16
  deriving BEq

private def ntscSteps : Steps := ⟨7457, 14913, 22371, 29829, 37281⟩
private def palSteps : Steps := ⟨8313, 16627, 24939, 33253, 41565⟩

/-- The frame counter's tables count APU cycles of two CPU cycles each. A clock
    comes one CPU cycle after the put that the table names. -/
@[inline] def steps (region : Region) : Steps :=
  match region with | .pal => palSteps | _ => ntscSteps

private def restart (d : DMC) : DMC :=
  { d with address := d.start, remaining := d.size }

private def enable (d : DMC) (on even : Bool) : DMC :=
  let d := { d with pending := false }
  if !on then
    -- A stop in the preceding APU cycle can allow just the halt of a reload.
    let t := if even then 3 else 2
    let abort := d.remaining != 0 && d.full && d.bits == 1 && d.timer == t
    -- A stop on the reload get or the halt put is too late to cancel the bus transfer.
    -- Clear the readable length now but let the in-flight request finish.
    let finishing := d.finishing || (d.remaining != 0 && d.loadDelay == 0 &&
                     (!d.full || (d.bits == 1 && d.timer == 1)))
    { d with remaining := 0, loadDelay := 0, finishing,
             abortDelay := if abort then t.toUInt8 + 1 else d.abortDelay }
  else if d.remaining != 0 then d
  else
    -- The reader is gated until the second following get, including when the
    -- previous sample still occupies the buffer and drains during this delay.
    { restart d with loadDelay := if even then 4 else 3 }

/-- This request expires after one CPU cycle, even when a write prevents the halt. -/
@[inline] def abortHalt (s : State) : Bool := s.dmc.abortDelay == 1

/-- The DMA controller may need to defer the halt through CPU writes. -/
@[inline] def fetch (s : State) : Option Nat :=
  let d := s.dmc
  if (d.remaining != 0 || d.finishing) && !d.full && d.loadDelay == 0 then
    some d.address.toNat
  else none

/-- Complete the sample get. IRQ and looping depend on the final fetch, before playback ends. -/
def supply (s : State) (v : UInt8) : State :=
  if (fetch s).isNone then s else
  let d := { s.dmc with full := true, justFilled := true, buffer := v }
  if d.finishing then { s with dmc := { d with finishing := false } } else
  let d := { d with remaining := d.remaining - 1, address := (d.address + 1) ||| 0x8000 }
  let d := if d.remaining != 0 then d
    else if d.loopSample then restart d
    else
      -- A one-byte sample can also stop implicitly one APU cycle before a reload.
      let abort := d.size == 1 && d.bits == 1 && d.timer == 3
      { d with pending := d.irqEnabled, abortDelay := if abort then 4 else 0 }
  { s with dmc := d }

private def outputBit (d : DMC) : DMC :=
  let v := d.output
  let output := if d.silent then v
    else if d.shift &&& 1 == 1 then (if v < 126 then v + 2 else v)
    else if v > 1 then v - 2 else v
  if d.bits == 1 then
    -- The shifter samples the old buffer. A concurrent get leaves the new byte for later.
    { d with output, bits := 8, shift := d.buffer, silent := !d.full || d.justFilled,
             full := d.justFilled }
  else
    { d with output, bits := d.bits - 1, shift := d.shift >>> 1 }

private def dmcTick (d : DMC) : DMC :=
  let loadDelay := if d.loadDelay == 0 then 0 else d.loadDelay - 1
  let abortDelay := if d.abortDelay == 0 then 0 else d.abortDelay - 1
  let next := if d.timer > 1 then { d with timer := d.timer - 1 }
              else outputBit { d with timer := d.period }
  { next with loadDelay, abortDelay, justFilled := false }

private def count (n control mask : UInt8) : UInt8 :=
  if n == 0 || control &&& mask != 0 then n else n - 1

private def half (s : State) : State :=
  let c := s.channels
  { s with
    pulse1 := count s.pulse1 c.pulse1.envelope.control 0x20
    pulse2 := count s.pulse2 c.pulse2.envelope.control 0x20
    triangle := count s.triangle c.triangle.control 0x80
    noise := count s.noise c.noise.envelope.control 0x20
    channels := Channels.half c }

@[inline] private def loaded (s : State) : Bool :=
  match s.channelWrite.toNat with
  | 0x4003 => s.pulse1 != 0
  | 0x4007 => s.pulse2 != 0
  | 0x400b => s.triangle != 0
  | 0x400f => s.noise != 0
  | _ => false

private def latchChannel (s : State) (blocked : Bool) : State :=
  let addr := s.channelWrite.toNat
  let v := s.value
  let channels := Channels.write s.channels addr v s.region
  let s := { s with channels, channelWrite := 0, value := 0 }
  if blocked || addr % 4 != 3 then s else
  let n := lengths[(v >>> 3).toNat]!
  let load := fun (old mask : UInt8) ↦
    if s.enabled &&& mask == 0 then old else n
  match addr with
  | 0x4003 => { s with pulse1 := load s.pulse1 1 }
  | 0x4007 => { s with pulse2 := load s.pulse2 2 }
  | 0x400b => { s with triangle := load s.triangle 4 }
  | _ => { s with noise := load s.noise 8 }

private def setEnabled (s : State) (v : UInt8) : State :=
  { s with
    enabled := v &&& 15
    pulse1 := if v &&& 1 == 0 then 0 else s.pulse1
    pulse2 := if v &&& 2 == 0 then 0 else s.pulse2
    triangle := if v &&& 4 == 0 then 0 else s.triangle
    noise := if v &&& 8 == 0 then 0 else s.noise
    dmc := enable s.dmc (v &&& 16 != 0) s.even }

def write (s : State) (addr : Nat) (v : UInt8) : State :=
  let d := s.dmc
  if addr >= 0x4000 && addr <= 0x400f then { s with channelWrite := addr.toUInt16, value := v }
  else match addr with
  | 0x4010 =>
    let irqEnabled := v &&& 0x80 != 0
    { s with dmc := { d with period := dmcPeriod s.region v, irqEnabled,
                             loopSample := v &&& 0x40 != 0, pending := d.pending && irqEnabled } }
  | 0x4011 => { s with dmc := { d with output := v &&& 0x7f } }
  | 0x4012 => { s with dmc := { d with start := 0xc000 + v.toUInt16 * 64 } }
  | 0x4013 => { s with dmc := { d with size := v.toUInt16 * 16 + 1 } }
  | 0x4015 => setEnabled s v
  | 0x4017 =>
    let inhibit := v &&& 0x40 != 0
    { s with inhibit, frameIrq := s.frameIrq && !inhibit, frameHold := s.frameHold && !inhibit,
             nextFiveStep := v &&& 0x80 != 0,
             resetDelay := if s.even then 4 else 3 }
  | _ => s

/-- Reading status acknowledges only the frame interrupt. Bit 5 is undriven. -/
def readStatus (s : State) (openBus : UInt8) : UInt8 × State :=
  let flag := fun (b : Bool) (mask : UInt8) ↦ if b then mask else 0
  -- The four-step sequence briefly drives bit 6 even when $4017 inhibits the IRQ pin.
  let last := (steps s.region).last
  let pulse := !s.fiveStep && (s.phase == last - 1 || s.phase == last)
  let status := s.frameIrq || s.frameHold || pulse
  let v := (openBus &&& 0x20) ||| flag s.dmc.pending 128 ||| flag status 64 |||
    flag (s.dmc.remaining != 0) 16 ||| flag (s.noise != 0) 8 ||| flag (s.triangle != 0) 4 |||
    flag (s.pulse2 != 0) 2 ||| flag (s.pulse1 != 0) 1
  -- The pin is acknowledged now. The status bit remains readable until the next get.
  (v, { s with frameIrq := false, frameHold := s.even && status })

@[inline] def irq (s : State) : Bool := s.frameIrq || s.dmc.pending

/-- One CPU cycle. Phase zero is the first get after the sequencer resets. -/
def tick (s : State) : State :=
  let p := s.phase + 1
  let reset := s.resetDelay == 1
  let at_ := steps s.region
  let last := if s.fiveStep then at_.fifth else at_.last
  let h := p == at_.half || p == last || (reset && s.nextFiveStep)
  let q := h || p == at_.quarter || p == at_.threeQuarters
  let wrap := reset || p == last + 1
  let raise := !s.inhibit && !s.fiveStep && p >= last - 1
  -- Test the old count. A reload during a decrement from one to zero is still blocked.
  let blocked := h && s.channelWrite != 0 && loaded s
  let channels := Channels.tick s.channels s.even (s.triangle != 0)
  let s := { s with
    even := !s.even
    phase := if wrap then 0 else p
    fiveStep := if reset then s.nextFiveStep else s.fiveStep
    resetDelay := if s.resetDelay == 0 then 0 else s.resetDelay - 1
    frameIrq := s.frameIrq || raise
    frameHold := s.even && s.frameHold
    dmc := dmcTick s.dmc
    channels := if q then Channels.quarter channels else channels }
  let s := if h then half s else s
  if s.channelWrite == 0 then s else latchChannel s blocked

/-- Power-on with a get or a put in cycle zero. One tick moves the channels and the sequencer
to the other half-cycle. Flipping just `even` would leave them on the wrong one. -/
def power (region : Region) (getFirst : Bool) : State :=
  let s := init region
  if getFirst then s else { tick s with dmc.timer := timerAfterReset false }

/-- Keep the programmed DMC registers and frame mode. The DAC retains only bit 0.
The DMC divider starts over as it does at power-on.
See https://www.nesdev.org/wiki/CPU_power_up_state for revision-dependent behavior.

The bits that halt the length counters survive as well. They have no reset line in
[the circuit traced from the chip](https://github.com/emu-russia/breaks/blob/701aeae3/HDL/APU/env.v).
So a program that waits for a counter after a reset has to clear its bit first. -/
def softReset (s : State) : State :=
  let s := setEnabled s 0
  let d := s.dmc
  { s with
    phase := if s.even then 0 else 1
    resetDelay := 0
    fiveStep := s.nextFiveStep
    frameIrq := false
    frameHold := false
    channelWrite := 0
    value := 0
    channels.triangle.phase := 0
    dmc := { period := d.period, timer := timerAfterReset s.even, output := d.output &&& 1,
             start := d.start, size := d.size, loopSample := d.loopSample,
             irqEnabled := d.irqEnabled } }

def levels (s : State) : Channels.Levels :=
  Channels.levels s.channels (s.pulse1 != 0) (s.pulse2 != 0) (s.noise != 0) s.dmc.output

def mix (s : State) : UInt16 :=
  Channels.mix s.channels (s.pulse1 != 0) (s.pulse2 != 0) (s.noise != 0) s.dmc.output

/-- Collect 16-bit mono samples at 48 kHz in little-endian byte order. Each CPU
cycle adds some parts to a clock. `Region.sampleClock` derives both of its numbers
from the CPU's frequency. -/
structure Sampler where
  phase : Nat
  data : ByteArray := ByteArray.emptyWithCapacity 2000

/-- Start on this CPU cycle since power-on. -/
def Sampler.start (region : Region) (cycles : Nat) : Sampler :=
  let (cycle, sample) := region.sampleClock
  { phase := (cycles * cycle) % sample }

/-- Add the sound of the cartridge to the console's. The console's converters only
produce positive levels, which fill the upper half of the range. -/
def blend (console : UInt16) (cartridge : Int) : Int16 :=
  Int16.ofInt (max (-32768) (min 32767 ((console >>> 1).toNat + cartridge / 2)))

/-- Take the first level at or after each deadline. Call this after every CPU cycle
of both chips, including DMA. -/
@[inline] def Sampler.tick (r : Sampler) (s : State) (cartridge : Unit → Int) : Sampler :=
  let (cycle, sample) := s.region.sampleClock
  let phase := r.phase + cycle
  if phase < sample then { r with phase } else
  let x := (blend (mix s) (cartridge ())).toUInt16
  { phase := phase - sample, data := (r.data.push x.toUInt8).push (x >>> 8).toUInt8 }

end Lemurs.NES.APU
