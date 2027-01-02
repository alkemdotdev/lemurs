import Lemurs.NES.APUChannels

/-! State of the audio processing unit in a 2A03 or 2A07 at a CPU bus boundary. -/
namespace Lemurs.NES.APU

/-- CPU cycles until the DMC's first output clock, counted from the first of the seven reset
reads. Reset clears the nine-bit shift register that divides this clock. From zero it shifts
511 times, once on each put, and the next put reloads it. If the reads begin on a get, it has
already shifted twice.
https://github.com/emu-russia/breaks/blob/ae0f1726ce972065adcbc236b2d22db31be752f6/HDL/APU/dpcm.v#L397-L423 -/
def timerAfterReset (getFirst : Bool) : UInt16 := if getFirst then 1019 else 1022

/-- The reader and output unit share a single byte of storage. The output clock
continues running even when the reader has no bytes left. -/
structure DMC where
  period : UInt16 := 428
  timer : UInt16 := timerAfterReset true
  output : UInt8 := 0
  shift : UInt8 := 0
  bits : UInt8 := 8
  silent : Bool := true
  buffer : UInt8 := 0
  full : Bool := false
  start : UInt16 := 0xc000
  size : UInt16 := 1
  address : UInt16 := 0xc000
  remaining : UInt16 := 0
  loadDelay : UInt8 := 0
  abortDelay : UInt8 := 0
  finishing : Bool := false
  justFilled : Bool := false
  loopSample : Bool := false
  irqEnabled : Bool := false
  pending : Bool := false
  deriving Inhabited, Repr, BEq

structure State where
  region : Region := .ntsc
  channels : Channels.State := {}
  dmc : DMC := {}
  pulse1 : UInt8 := 0
  pulse2 : UInt8 := 0
  triangle : UInt8 := 0
  noise : UInt8 := 0
  enabled : UInt8 := 0
  -- A write can coincide with a half-frame clock. Preserve the previous controls until then.
  channelWrite : UInt16 := 0
  value : UInt8 := 0
  even : Bool := true
  phase : UInt16 := 0
  fiveStep : Bool := false
  inhibit : Bool := false
  frameIrq : Bool := false
  frameHold : Bool := false
  resetDelay : UInt8 := 0
  nextFiveStep : Bool := false
  deriving Inhabited, Repr, BEq

end Lemurs.NES.APU
