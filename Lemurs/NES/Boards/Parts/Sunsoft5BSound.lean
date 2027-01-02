/-! # The Sunsoft 5B's three tones, noise and envelope

Port 0 selects one of the 16 registers of the built-in YM2149F. Port 1 writes it.
See https://www.nesdev.org/wiki/Sunsoft_5B_audio and the YM2149 datasheet. -/
namespace Lemurs.NES.Boards

namespace Sunsoft5BSound

structure Tone where
  period : UInt16 := 0
  count : UInt16 := 0
  high : Bool := false
  /-- An envelope bit and four volume bits. -/
  volume : UInt8 := 0
  deriving Inhabited

end Sunsoft5BSound

structure Sunsoft5BSound where
  select : UInt8 := 0
  tone1 : Sunsoft5BSound.Tone := {}
  tone2 : Sunsoft5BSound.Tone := {}
  tone3 : Sunsoft5BSound.Tone := {}
  /-- Bits 0 to 2 turn off the tones and bits 3 to 5 the noise. -/
  disabled : UInt8 := 0
  noisePeriod : UInt8 := 0
  noiseCount : UInt8 := 0
  noise : UInt32 := 1
  envelopePeriod : UInt16 := 0
  envelopeCount : UInt16 := 0
  /-- Continue, attack, alternate and hold, from bit 3 down. -/
  shape : UInt8 := 0
  /-- Steps since the shape was written. From 64 up, only the low 6 bits matter. -/
  ramp : UInt8 := 0
  /-- Divides the CPU clock by 16, and by 32 for the noise. -/
  divider : UInt8 := 0
  deriving Inhabited

namespace Sunsoft5BSound

private def Tone.low (t : Tone) (v : UInt8) : Tone :=
  { t with period := (t.period &&& 0xf00) ||| v.toUInt16 }
private def Tone.top (t : Tone) (v : UInt8) : Tone :=
  { t with period := (t.period &&& (0xff : UInt16)) ||| ((v.toUInt16 &&& 15) <<< 8) }

def send (c : Sunsoft5BSound) (port value : UInt32) : Sunsoft5BSound :=
  let v := value.toUInt8
  if port == 0 then { c with select := v } else
  if port != 1 then c else
  -- A select value above 15 matches no register.
  match c.select with
  | 0 => { c with tone1 := c.tone1.low v }
  | 1 => { c with tone1 := c.tone1.top v }
  | 2 => { c with tone2 := c.tone2.low v }
  | 3 => { c with tone2 := c.tone2.top v }
  | 4 => { c with tone3 := c.tone3.low v }
  | 5 => { c with tone3 := c.tone3.top v }
  | 6 => { c with noisePeriod := v &&& 31 }
  | 7 => { c with disabled := v }
  | 8 => { c with tone1.volume := v &&& 31 }
  | 9 => { c with tone2.volume := v &&& 31 }
  | 10 => { c with tone3.volume := v &&& 31 }
  | 11 => { c with envelopePeriod := (c.envelopePeriod &&& 0xff00) ||| v.toUInt16 }
  | 12 => { c with envelopePeriod := (c.envelopePeriod &&& (0xff : UInt16)) ||| (v.toUInt16 <<< 8) }
  | 13 => { c with shape := v &&& 15, ramp := 0, envelopeCount := 0 }
  | _ => c

/-- The program cannot read the chip. -/
def ask (_ : Sunsoft5BSound) (_port : UInt32) : UInt32 := 0

-- Each counter counts up and starts over once it reaches its period. A period of
-- zero therefore acts like one, and a shorter period can take effect at once.
private def Tone.tick (t : Tone) : Tone :=
  let count := t.count + 1
  if count >= t.period then { t with count := 0, high := !t.high } else { t with count }

private def tickNoise (c : Sunsoft5BSound) : Sunsoft5BSound :=
  let noiseCount := c.noiseCount + 1
  if noiseCount < c.noisePeriod then { c with noiseCount } else
  let bit := ((c.noise >>> 16) ^^^ (c.noise >>> 13)) &&& 1
  { c with noiseCount := 0, noise := ((c.noise <<< 1) ||| bit) &&& 0x1ffff }

private def tickEnvelope (c : Sunsoft5BSound) : Sunsoft5BSound :=
  let envelopeCount := c.envelopeCount + 1
  if envelopeCount < c.envelopePeriod then { c with envelopeCount } else
  { c with envelopeCount := 0, ramp := if c.ramp == 127 then 64 else c.ramp + 1 }

/-- Advance by one CPU cycle. Nothing stops the generators. -/
def tick (c : Sunsoft5BSound) : Sunsoft5BSound :=
  let c := { c with divider := (c.divider + 1) &&& 31 }
  if c.divider &&& 15 != 0 then c else
  let c := { c with tone1 := c.tone1.tick, tone2 := c.tone2.tick, tone3 := c.tone3.tick }.tickEnvelope
  if c.divider == 0 then c.tickNoise else c

/-- The envelope's 5-bit level. Each ramp takes 32 steps. -/
def envelope (c : Sunsoft5BSound) : UInt8 :=
  let (goes, attack, alternate, hold) :=
    (c.shape &&& 8 != 0, c.shape &&& 4 != 0, c.shape &&& 2 != 0, c.shape &&& 1 != 0)
  let ramp := c.ramp >>> 5
  let rising := fun (up : Bool) ↦ if up then c.ramp &&& 31 else 31 - (c.ramp &&& 31)
  if ramp == 0 then rising attack
  else if !goes then 0
  else if hold then (if attack != alternate then 31 else 0)
  else rising (attack != (alternate && ramp &&& 1 == 1))

/-- The swing of one channel at full volume, on the scale of `APU.mix`. A tone at
volume 12 measured 1.3 dB below a pulse of the console, 9,789. Volume 15 lies 9 dB
above it. https://forums.nesdev.org/viewtopic.php?t=17741 -/
def full : Nat := 23754

/-- The DAC falls by 1.5 dB with each step below 31, and the two lowest are silent.
Find `full * 10 ^ (-3 * n / 40)` to the nearest integer without rounding errors. -/
def dac : Array UInt16 := (Array.range 32).map fun level ↦
  if level < 2 then 0 else
  let drop := 10 ^ (3 * (31 - level))
  let atLeast := fun r ↦ (2 * r - 1) ^ 40 * drop ≤ (2 * full) ^ 40
  (Nat.fold 15 (init := 0) fun i _ r ↦
    let next := r + 1 <<< (14 - i)
    if atLeast next then next else r).toUInt16

private def Tone.level (t : Tone) (silent noiseSilent noise : Bool) (envelope : UInt8) : Nat :=
  if !((t.high || silent) && (noise || noiseSilent)) then 0 else
  let volume := t.volume &&& 15
  dac[(if t.volume &&& 16 != 0 then envelope
       else if volume == 0 then 0 else 2 * volume + 1).toNat]!.toNat

/-- The output level, on the scale of `APU.mix`. The three channels add up. Leave
out the amplifier's compression, which starts near one channel at volume 14. -/
def level (c : Sunsoft5BSound) : Int :=
  let noise := c.noise &&& 1 == 1
  let envelope := c.envelope
  let off := fun bit ↦ c.disabled &&& bit != 0
  c.tone1.level (off 1) (off 8) noise envelope + c.tone2.level (off 2) (off 16) noise envelope
    + c.tone3.level (off 4) (off 32) noise envelope

end Sunsoft5BSound
end Lemurs.NES.Boards
