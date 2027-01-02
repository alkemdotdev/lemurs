import Lemurs.NES.APU

/-! # The MMC5's two pulses and sample port

The ports are the CPU addresses $5000 to $5007, $5011 and $5015. The board decides
which bytes reach the sample port and raises its interrupt.
See https://www.nesdev.org/wiki/MMC5_audio. -/
namespace Lemurs.NES.Boards

structure MMC5Sound where
  /-- The console's pulse channels. Only the two pulses are in use. -/
  channels : APU.Channels.State := {}
  length1 : UInt8 := 0
  length2 : UInt8 := 0
  enabled : UInt8 := 0
  /-- The pulse timers count every other cycle. -/
  even : Bool := true
  /-- CPU cycles since the last clock of the envelopes and length counters. -/
  frame : UInt16 := 0
  /-- Tested chips power on near full scale. A capacitor hides a constant level, so
  start at the center. -/
  sample : UInt8 := 128
  deriving Inhabited

namespace MMC5Sound

/-- This chip has no frame sequencer. It divides the CPU clock to 241 Hz. -/
def frameCycles : UInt16 := 7424

def send (c : MMC5Sound) (port value : UInt32) : MMC5Sound :=
  let v := value.toUInt8
  let length := APU.lengths[(v >>> 3).toNat]!
  match port with
  -- There is no sweep unit behind $5001 and $5005.
  | 0x5000 | 0x5002 | 0x5004 | 0x5006 =>
    { c with channels := APU.Channels.write c.channels (port.toNat - 0x1000) v }
  | 0x5003 =>
    { c with channels := APU.Channels.write c.channels 0x4003 v
             length1 := if c.enabled &&& 1 != 0 then length else c.length1 }
  | 0x5007 =>
    { c with channels := APU.Channels.write c.channels 0x4007 v
             length2 := if c.enabled &&& 2 != 0 then length else c.length2 }
  -- A zero leaves the level alone.
  | 0x5011 => { c with sample := if v == 0 then c.sample else v }
  | 0x5015 =>
    { c with enabled := v &&& 3, length1 := if v &&& 1 == 0 then 0 else c.length1
             length2 := if v &&& 2 == 0 then 0 else c.length2 }
  | _ => c

/-- $5015 tells which length counters still run. -/
def ask (c : MMC5Sound) (port : UInt32) : UInt32 :=
  if port != 0x5015 then 0
  else (if c.length1 != 0 then 1 else 0) ||| (if c.length2 != 0 then 2 else 0)

private def count (length control : UInt8) : UInt8 :=
  if length == 0 || control &&& 0x20 != 0 then length else length - 1

/-- The length counters run twice as fast as the console's. -/
private def clockFrame (c : MMC5Sound) : MMC5Sound :=
  { c with frame := 0, channels := APU.Channels.quarter c.channels
           length1 := count c.length1 c.channels.pulse1.envelope.control
           length2 := count c.length2 c.channels.pulse2.envelope.control }

/-- Advance by one CPU cycle. -/
def tick (c : MMC5Sound) : MMC5Sound :=
  let channels := if c.even then APU.Channels.tick c.channels true false else c.channels
  let c := { c with channels, even := !c.even, frame := c.frame + 1 }
  if c.frame == frameCycles then c.clockFrame else c

/-- The console's pulse mixer. Without a sweep unit no period is silent. -/
def pulses (c : MMC5Sound) : UInt16 :=
  let heard := { c.channels with pulse1.period := 8, pulse1.sweep := 0
                                 pulse2.period := 8, pulse2.sweep := 0 }
  APU.Channels.mix heard (c.length1 != 0) (c.length2 != 0) false 0

/-- What one step of the sample port adds to `APU.mix`. 127 steps swing as far as
the console's sample channel, 37,634. -/
def unit : Int := 296

/-- The output level, on the scale of `APU.mix`. All channels have the opposite
sign of the console's. The capacitor behind the sample port removes its center. -/
def level (c : MMC5Sound) : Int := unit * (128 - (c.sample.toNat : Int)) - c.pulses.toNat

end MMC5Sound
end Lemurs.NES.Boards
