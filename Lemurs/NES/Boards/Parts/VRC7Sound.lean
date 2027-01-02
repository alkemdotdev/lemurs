/-! # The Konami VRC7's six FM channels

Port 0 selects an internal register, port 1 writes it and port 2 drives the reset
pin. Each channel has two operators, and the modulator bends the carrier's phase.
The core is a cut-down YM2413. Registers and instruments come from
https://www.nesdev.org/wiki/VRC7_audio. Tables, bit widths, rates and the order of
the envelope's stages come from measurements of a YM2413 by Wouter Vermaelen,
https://www.smspower.org/Development/YM2413ReverseEngineeringNotes. -/
namespace Lemurs.NES.Boards

namespace VRC7Sound

/-! ## Tables -/

/-- `2 ^ 96 * sin (π * (2 * i + 1) / 1024)` from the Taylor series. -/
private def sine (i : Nat) : Nat := Id.run do
  let one : Int := 2 ^ 96
  let x := (2 * i + 1) * 3141592653589793238462643383279 * one / (1024 * 10 ^ 30)
  let mut term := x
  let mut sum := x
  for k in [1:24] do
    term := -(term * x / one * x / one / (2 * k * (2 * k + 1)))
    sum := sum + term
  return sum.toNat

/-- A quarter of a sine as its logarithm, `-256 * log₂ (sin x)` to the nearest
integer. A power of 512 puts the half steps on whole powers of two. -/
def logSine : Array UInt16 := (Array.range 256).map fun i ↦
  ((512 * 96 - Nat.log2 (sine i ^ 512)) / 2).toUInt16

/-- The fraction of a power of two, `1024 * 2 ^ (i / 256) - 1024` to the nearest
integer. Compare whole powers of 256 to avoid rounding errors. -/
def power : Array UInt16 := (Array.range 256).map fun i ↦
  let atLeast := fun r ↦ (2 * (1024 + r) - 1) ^ 256 ≤ 2 ^ (i + 11 * 256)
  (Nat.fold 10 (init := 0) fun bit _ r ↦
    let next := r + 1 <<< (9 - bit)
    if atLeast next then next else r).toUInt16

/-- The built-in instruments 1 to 15. -/
def instruments : Array UInt8 := #[
  0x03, 0x21, 0x05, 0x06, 0xe8, 0x81, 0x42, 0x27, 0x13, 0x41, 0x14, 0x0d, 0xd8, 0xf6, 0x23, 0x12,
  0x11, 0x11, 0x08, 0x08, 0xfa, 0xb2, 0x20, 0x12, 0x31, 0x61, 0x0c, 0x07, 0xa8, 0x64, 0x61, 0x27,
  0x32, 0x21, 0x1e, 0x06, 0xe1, 0x76, 0x01, 0x28, 0x02, 0x01, 0x06, 0x00, 0xa3, 0xe2, 0xf4, 0xf4,
  0x21, 0x61, 0x1d, 0x07, 0x82, 0x81, 0x11, 0x07, 0x23, 0x21, 0x22, 0x17, 0xa2, 0x72, 0x01, 0x17,
  0x35, 0x11, 0x25, 0x00, 0x40, 0x73, 0x72, 0x01, 0xb5, 0x01, 0x0f, 0x0f, 0xa8, 0xa5, 0x51, 0x02,
  0x17, 0xc1, 0x24, 0x07, 0xf8, 0xf8, 0x22, 0x12, 0x71, 0x23, 0x11, 0x06, 0x65, 0x74, 0x18, 0x16,
  0x01, 0x02, 0xd3, 0x05, 0xc9, 0x95, 0x03, 0x02, 0x61, 0x63, 0x0c, 0x00, 0x94, 0xc0, 0x33, 0xf6,
  0x21, 0x72, 0x0d, 0x00, 0xc1, 0xd5, 0x56, 0x06]

/-- Twice the frequency factor of an operator. -/
def multiples : Array UInt32 := #[1, 2, 4, 6, 8, 10, 12, 14, 16, 18, 20, 20, 24, 24, 30, 30]

/-- Attenuation by the top four bits of the frequency in octave 7, at 6 dB per
octave and in steps of 0.375 dB. -/
def keyLevels : Array UInt32 :=
  #[0, 48, 64, 74, 80, 86, 90, 94, 96, 100, 102, 104, 106, 108, 110, 112]

/-- Which of eight turns move the envelope, by the low two bits of its rate. -/
private def turns : Array UInt8 := #[0xaa, 0xba, 0xee, 0xfe]

/-! ## State -/

/-- A new note first fades out the old one. Key off releases the carrier from any
stage, so it needs no stage of its own. -/
inductive Stage where
  | damp | attack | decay | sustain
  deriving Inhabited, BEq, Repr

structure Operator where
  /-- The top 10 of 19 bits select one of 1,024 steps through a sine. -/
  phase : UInt32 := 0
  stage : Stage := .damp
  /-- The envelope's attenuation in 127 steps of 0.375 dB. -/
  fade : UInt32 := 127
  deriving Inhabited

structure Channel where
  /-- The registers $10, $20 and $30 of this channel. -/
  low : UInt8 := 0
  control : UInt8 := 0
  voice : UInt8 := 0
  modulator : Operator := {}
  carrier : Operator := {}
  /-- The modulator's last two outputs bend its own phase. -/
  last : Int32 := 0
  before : Int32 := 0
  output : Int32 := 0
  deriving Inhabited

end VRC7Sound

structure VRC7Sound where
  select : UInt8 := 0
  /-- Instrument 0. -/
  custom : Array UInt8 := Array.replicate 8 0
  test : UInt8 := 0
  held : Bool := false
  channels : Array VRC7Sound.Channel := Array.replicate 6 {}
  /-- CPU cycles until the next sample. -/
  wait : UInt8 := 35
  /-- Samples since power-on, which time the envelopes. -/
  time : UInt32 := 0
  /-- Samples in the current period of each oscillator, 13,440 and 8,192 long. -/
  tremolo : UInt32 := 0
  vibrato : UInt32 := 0
  deriving Inhabited

namespace VRC7Sound

private def keyed (ch : Channel) : Bool := ch.control &&& 0x10 != 0

private def setControl (ch : Channel) (v : UInt8) : Channel :=
  let starts := v &&& 0x10 != 0 && !keyed ch
  let ch := { ch with control := v }
  if starts then { ch with modulator.stage := .damp, carrier.stage := .damp } else ch

private def write (c : VRC7Sound) (v : UInt8) : VRC7Sound :=
  let i := (c.select &&& 15).toNat
  let change := fun (f : Channel → Channel) ↦ { c with channels := c.channels.modify i f }
  if c.select < 8 then { c with custom := c.custom.set! i v }
  else if c.select == 15 then { c with test := v &&& 15 }
  else if i ≥ 6 then c
  else match c.select >>> 4 with
  | 1 => change ({ · with low := v })
  | 2 => change (setControl · v)
  | 3 => change ({ · with voice := v })
  | _ => c

/-- The reset pin clears everything except the envelopes' clock and the vibrato. -/
def send (c : VRC7Sound) (port value : UInt32) : VRC7Sound :=
  match port with
  | 0 => if c.held then c else { c with select := value.toUInt8 }
  | 1 => if c.held then c else c.write value.toUInt8
  | 2 =>
    if value == 0 then { c with held := false }
    else { held := true, wait := c.wait, time := c.time, vibrato := c.vibrato }
  | _ => c

/-- The program cannot read the chip. -/
def ask (_ : VRC7Sound) (_port : UInt32) : UInt32 := 0

/-! ## One sample -/

/-- What an operator takes from its channel, its instrument and the oscillators. -/
private structure Setting where
  /-- Tremolo, vibrato, sustain, key rate scaling and the frequency factor. -/
  flags : UInt8
  /-- The attenuation that the envelope adds to. -/
  base : UInt32
  attack : UInt8
  decay : UInt8
  /-- The level that ends the decay, and the release rate. -/
  sustain : UInt8
  release : UInt8
  /-- The negative half of the sine is silent. -/
  half : Bool
  frequency : UInt32
  octave : UInt32

/-- An envelope's rate from 0 to 63. Higher notes run faster. -/
private def Setting.rate (s : Setting) (nibble : UInt8) : UInt32 :=
  if nibble == 0 then 0 else
  let key := (s.octave <<< 1) ||| (s.frequency >>> 8)
  let key := if s.flags &&& 0x10 != 0 then key else key >>> 2
  min 63 (nibble.toUInt32 * 4 + key)

private def turn (rate place : UInt32) : UInt32 :=
  (turns[(rate &&& 3).toNat]!.toUInt32 >>> (place &&& 7)) &&& 1

/-- The fast rates take their turns at this pace instead. -/
private def fastTurn (rate time : UInt32) : UInt32 := turn rate ((time &&& 12) >>> 1)

/-- Steps of 0.375 dB that a decay or release takes at this time. -/
def falls (rate time : UInt32) : UInt32 :=
  let group := rate >>> 2
  if group == 0 then 0
  else if group < 13 then
    let shift := 13 - group
    if time &&& ((1 <<< shift) - 1) != 0 then 0 else turn rate (time >>> shift)
  else if group == 13 then turn rate (((time &&& 12) >>> 1) ||| (time &&& 1))
  else if group == 14 then 1 + fastTurn rate time
  else 2

/-- The attack moves by a share of the distance. It makes up to three of every four
steps right after one another. Rate 15 works only at the start of a note. -/
def rises (rate time fade : UInt32) : UInt32 :=
  let group := rate >>> 2
  if group == 0 || group == 15 || fade == 0 then fade
  else if group < 12 then
    let shift := 13 - group
    if time &&& ((1 <<< shift) - 1) &&& 0xfffffffc != 0 || turn rate (time >>> shift) == 0 then fade
    else fade - (fade >>> 4) - 1
  else fade - (fade >>> (16 - group - fastTurn rate time)) - 1

/-- A note starts once the carrier has faded out. -/
private def Operator.start (o : Operator) (s : Setting) : Operator :=
  if s.rate s.attack >= 60 then { phase := 0, stage := .decay, fade := 0 }
  else { o with phase := 0, stage := .attack }

/-- Choose the stage, then move the envelope. `released` is the rate after key off,
which only the carrier has. -/
private def Operator.fadeStep (o : Operator) (s : Setting) (time : UInt32)
    (released : Option UInt8) : Operator :=
  let stage := match o.stage with
    | .attack => if o.fade == 0 then .decay else .attack
    | .decay => if (o.fade >>> 3).toUInt8 == s.sustain then .sustain else .decay
    | stage => stage
  let fall := fun nibble ↦ min 127 (o.fade + falls (s.rate nibble) time)
  let fade := match released, stage with
    | some nibble, _ => fall nibble
    | none, .damp => fall 12
    | none, .attack => rises (s.rate s.attack) time o.fade
    | none, .decay => fall s.decay
    | none, .sustain => if s.flags &&& 0x20 != 0 then o.fade else fall s.release
  { o with stage, fade }

/-- The sine of a position among 1,024 steps, as a one's complement number of 12
bits. Every step of the attenuation takes off 0.375 dB. -/
def wave (half : Bool) (position attenuation : UInt32) : Int32 :=
  let quarter := if position &&& 256 != 0 then 255 - (position &&& 255) else position &&& 255
  let negative := position &&& 512 != 0
  let depth := if half && negative then 0xfff
    else logSine[quarter.toNat]!.toUInt32 + 16 * attenuation
  let size := ((power[(255 - (depth &&& 255)).toNat]!.toUInt32 + 1024) <<< 1) >>> (depth >>> 8)
  if negative then -1 - size.toInt32 else size.toInt32

/-- How far the phase moves in one sample. The vibrato changes the frequency by up
to 14 cents, depending on its top three bits. -/
private def Setting.stride (s : Setting) (vibrato : UInt32) : UInt32 :=
  let depth := s.frequency >>> 6
  let swing := match (vibrato >>> 10) &&& 3 with
    | 0 => 0
    | 2 => depth
    | _ => depth >>> 1
  let twice := 2 * s.frequency
  let bent := if s.flags &&& 0x40 == 0 then twice
    else if vibrato &&& 0x1000 == 0 then twice + swing else twice - swing
  ((bent * multiples[(s.flags &&& 15).toNat]!) <<< s.octave) >>> 2

private def Operator.move (o : Operator) (s : Setting) (c : VRC7Sound) : Operator :=
  { o with phase := if c.test &&& 4 != 0 then 0 else (o.phase + s.stride c.vibrato) &&& 0x7ffff }

/-- The tremolo's attenuation, a triangle from 0 to 13 and back. -/
def tremoloLevel (c : VRC7Sound) : UInt32 :=
  let t := c.tremolo >>> 6
  (if t < 7 then 0 else if t < 107 then 1 + (t - 7) / 4 else if t < 110 then 26
    else 25 - (t - 110) / 4) >>> 1

/-- From 124 up, the envelope turns the operator off. -/
private def Operator.sound (o : Operator) (s : Setting) (c : VRC7Sound) (bend : Int32) : Int32 :=
  let fade := if c.test &&& 1 != 0 then 0 else o.fade
  if fade >= 124 then 0 else
  let tremolo := if s.flags &&& 0x80 != 0 then c.tremoloLevel else 0
  wave s.half (((o.phase >>> 9) + bend.toUInt32) &&& 1023) (min 127 (s.base + fade + tremolo))

private def settings (c : VRC7Sound) (ch : Channel) : Setting × Setting × UInt8 :=
  let instrument := (ch.voice >>> 4).toNat
  let byte := fun i ↦
    if instrument == 0 then c.custom[i]! else instruments[8 * (instrument - 1) + i]!
  let frequency := ((ch.control.toUInt32 &&& 1) <<< 8) ||| ch.low.toUInt32
  let octave := (ch.control.toUInt32 >>> 1) &&& 7
  let keyLevel := fun (bits : UInt8) ↦
    let level := keyLevels[(frequency >>> 5).toNat]! + 16 * octave
    if bits == 0 || level <= 112 then 0 else (level - 112) >>> (3 - bits.toUInt32)
  let setting := fun i base half ↦
    { flags := byte i, base := base + keyLevel (byte (2 + i) >>> 6), half
      attack := byte (4 + i) >>> 4, decay := byte (4 + i) &&& 15
      sustain := byte (6 + i) >>> 4, release := byte (6 + i) &&& 15, frequency, octave }
  (setting 0 (2 * (byte 2 &&& 63).toUInt32) (byte 3 &&& 8 != 0),
   setting 1 (8 * (ch.voice &&& 15).toUInt32) (byte 3 &&& 16 != 0), byte 3 &&& 7)

private def play (c : VRC7Sound) (ch : Channel) : Channel :=
  let (m, s, feedback) := settings c ch
  let on := keyed ch
  let starts := on && ch.carrier.stage == .damp && ch.carrier.fade >= 124
  let (modulator, carrier) :=
    if starts then (ch.modulator.start m, ch.carrier.start s) else (ch.modulator, ch.carrier)
  let released : Option UInt8 := if on then none
    else if ch.control &&& 0x20 != 0 then some 5
    else if s.flags &&& 0x20 != 0 then some s.release else some 7
  -- The modulator ignores key off. Its phase lags the carrier's by one sample.
  let modulator := modulator.fadeStep m c.time none
  let carrier := (carrier.fadeStep s c.time released).move s c
  let bend := if feedback == 0 then 0 else (ch.last + ch.before) >>> (8 - feedback.toUInt32.toInt32)
  let last := modulator.sound m c bend >>> 1
  { ch with modulator := modulator.move m c, carrier, last, before := ch.last
            output := carrier.sound s c (2 * last) >>> 4 }

private def sample (c : VRC7Sound) : VRC7Sound :=
  let advance := fun (t fast period : UInt32) ↦
    if c.test &&& 2 != 0 then 0 else (t + if c.test &&& 8 != 0 then fast else 1) % period
  let c := { c with time := c.time + 1, vibrato := advance c.vibrato 1024 8192
                    tremolo := if c.held then 0 else advance c.tremolo 64 13440 }
  if c.held then c else
  let channels := c.channels
  { c with channels := channels.map (play c) }

/-- Advance by one CPU cycle. The chip's own resonator runs at twice the CPU clock
and takes 72 cycles for a sample. Keep both in step. -/
def tick (c : VRC7Sound) : VRC7Sound :=
  if c.wait != 0 then { c with wait := c.wait - 1 } else sample { c with wait := 35 }

/-- What one step of the 9-bit DAC adds to `APU.mix`. The near-square wave of the
volume survey measured 10.9 dB and 11.3 dB louder than a pulse of the console.
https://forums.nesdev.org/viewtopic.php?t=17741 -/
def gain : Int := 75

/-- The output level, on the scale of `APU.mix`. The amplifier clips two channels at
full volume. https://forums.nesdev.org/viewtopic.php?p=224897 -/
def level (c : VRC7Sound) : Int :=
  let sum := c.channels.foldl (fun sum ch ↦ sum + ch.output.toInt) 0
  gain * max (-510) (min 510 sum)

end VRC7Sound
end Lemurs.NES.Boards
