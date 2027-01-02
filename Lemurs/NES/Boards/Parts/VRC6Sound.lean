/-! # The Konami VRC6's two pulses and sawtooth

The ports are the CPU addresses $9000 to $B002 in the order of mapper 24.
See https://www.nesdev.org/wiki/VRC6_audio. -/
namespace Lemurs.NES.Boards

namespace VRC6Sound

structure Pulse where
  /-- A mode bit that ignores the duty, three duty bits and four volume bits. -/
  control : UInt8 := 0
  period : UInt16 := 0
  timer : UInt16 := 0
  on : Bool := false
  /-- Counts down from 15. The output is high from the duty value down. -/
  step : UInt8 := 15
  deriving Inhabited

structure Saw where
  rate : UInt8 := 0
  period : UInt16 := 0
  timer : UInt16 := 0
  on : Bool := false
  /-- The sum grows on every other one of 14 steps and then returns to zero. -/
  step : UInt8 := 0
  sum : UInt8 := 0
  deriving Inhabited

end VRC6Sound

structure VRC6Sound where
  pulse1 : VRC6Sound.Pulse := {}
  pulse2 : VRC6Sound.Pulse := {}
  saw : VRC6Sound.Saw := {}
  halted : Bool := false
  /-- How far $9003 shifts the periods, 0, 4 or 8 bits. -/
  shift : UInt16 := 0
  deriving Inhabited

namespace VRC6Sound

private def low (period : UInt16) (v : UInt8) : UInt16 := (period &&& 0xf00) ||| v.toUInt16
private def high (period : UInt16) (v : UInt8) : UInt16 :=
  (period &&& (0xff : UInt16)) ||| ((v.toUInt16 &&& 15) <<< 8)

private def Pulse.write (p : Pulse) (reg : UInt32) (v : UInt8) : Pulse :=
  match reg with
  | 0 => { p with control := v }
  | 1 => { p with period := low p.period v }
  | 2 =>
    let on := v &&& 0x80 != 0
    { p with period := high p.period v, on, step := if on then p.step else 15 }
  | _ => p

private def Saw.write (w : Saw) (reg : UInt32) (v : UInt8) : Saw :=
  match reg with
  | 0 => { w with rate := v &&& 63 }
  | 1 => { w with period := low w.period v }
  | 2 =>
    let on := v &&& 0x80 != 0
    { w with period := high w.period v, on
             step := if on then w.step else 0, sum := if on then w.sum else 0 }
  | _ => w

def send (c : VRC6Sound) (port value : UInt32) : VRC6Sound :=
  let v := value.toUInt8
  let reg := port &&& 3
  match port >>> 12 with
  | 9 =>
    if reg == 3 then
      { c with halted := v &&& 1 != 0
               shift := if v &&& 4 != 0 then 8 else if v &&& 2 != 0 then 4 else 0 }
    else { c with pulse1 := c.pulse1.write reg v }
  | 10 => { c with pulse2 := c.pulse2.write reg v }
  | 11 => { c with saw := c.saw.write reg v }
  | _ => c

/-- The program cannot read the chip. -/
def ask (_ : VRC6Sound) (_port : UInt32) : UInt32 := 0

-- A disabled channel keeps its divider running and waits at its first step.
private def Pulse.tick (p : Pulse) (shift : UInt16) : Pulse :=
  if p.timer != 0 then { p with timer := p.timer - 1 }
  else { p with timer := p.period >>> shift, step := if p.on then (p.step - 1) &&& 15 else 15 }

private def Saw.tick (w : Saw) (shift : UInt16) : Saw :=
  if w.timer != 0 then { w with timer := w.timer - 1 } else
  let w := { w with timer := w.period >>> shift }
  if !w.on then w
  else if w.step == 13 then { w with step := 0, sum := 0 }
  else { w with step := w.step + 1, sum := if w.step &&& 1 == 1 then w.sum + w.rate else w.sum }

/-- Advance by one CPU cycle. -/
def tick (c : VRC6Sound) : VRC6Sound :=
  if c.halted then c else
  { c with pulse1 := c.pulse1.tick c.shift, pulse2 := c.pulse2.tick c.shift
           saw := c.saw.tick c.shift }

def Pulse.level (p : Pulse) : UInt8 :=
  let high := p.control &&& 0x80 != 0 || p.step <= (p.control >>> 4) &&& 7
  if p.on && high then p.control &&& 15 else 0

/-- What the 6-bit DAC converts. -/
def steps (c : VRC6Sound) : Nat :=
  c.pulse1.level.toNat + c.pulse2.level.toNat + (c.saw.sum >>> 3).toNat

/-- What one step of the linear DAC adds to `APU.mix`. A pulse at full volume swings
as far as one of the console's, 9,789. -/
def unit : Int := 653

/-- The output level, on the scale of `APU.mix`, with the opposite sign of the
console's. -/
def level (c : VRC6Sound) : Int := -unit * c.steps

end VRC6Sound
end Lemurs.NES.Boards
