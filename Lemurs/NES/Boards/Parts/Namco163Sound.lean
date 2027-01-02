/-! # The Namco 163's wavetable channels and their RAM

The chip has 128 bytes of RAM for the program, the waveforms and the channel
registers. Port 0 selects an address and port 1 writes there. After a CPU read,
port 2 steps the address. Port 3 halts the sound, and the board sends the
submapper to port 4. See https://www.nesdev.org/wiki/Namco_163_audio. -/
namespace Lemurs.NES.Boards

structure Namco163Sound where
  ram : ByteArray := ⟨Array.replicate 128 0⟩
  address : UInt8 := 0
  /-- Accesses step the address, which stops at $7F. -/
  steps : Bool := false
  halted : Bool := false
  /-- CPU cycles until the next channel update. -/
  wait : UInt8 := 14
  /-- The channel to update next, 7 for the one whose registers start at $78. -/
  channel : UInt8 := 7
  /-- Every channel holds its output until its next update. -/
  outputs : Array Int := Array.replicate 8 0
  /-- What one step of a single channel adds to `APU.mix`. -/
  gain : Int := 291
  deriving Inhabited

namespace Namco163Sound

/-- The resistors on the board set the volume. The loudest square swings 225 steps.
It measured from 11 dB to 13 dB louder than a pulse of the console on boards of
submapper 3, 16 to 17 dB on submapper 4 and 18 to 19.5 dB on submapper 5. Take the
middle of each range, and the middle class if the image does not say. -/
def gainOf : UInt32 → Int
  | 2 => 0
  | 3 => 173
  | 5 => 377
  | _ => 291

private def step (c : Namco163Sound) : Namco163Sound :=
  { c with address := if c.steps && c.address < 127 then c.address + 1 else c.address }

def send (c : Namco163Sound) (port value : UInt32) : Namco163Sound :=
  let v := value.toUInt8
  match port with
  | 0 => { c with address := v &&& 127, steps := v &&& 128 != 0 }
  | 1 => { c with ram := c.ram.set! c.address.toNat v }.step
  | 2 => c.step
  | 3 => { c with halted := v &&& 1 != 0 }
  | 4 => { c with gain := gainOf value }
  | _ => c

/-- Port 1 reads the RAM without a step. -/
def ask (c : Namco163Sound) (port : UInt32) : UInt32 :=
  if port == 1 then c.ram[c.address.toNat]!.toUInt32 else 0

/-- How many channels share the output, from the last one down. -/
def active (c : Namco163Sound) : Nat := ((c.ram[0x7f]! >>> 4) &&& 7).toNat + 1

/-- Move one channel along its waveform. The phase lives in the chip's RAM. -/
private def update (c : Namco163Sound) : Namco163Sound :=
  let base := 64 + 8 * c.channel.toNat
  let reg := fun i ↦ c.ram[base + i]!.toUInt32
  let frequency := ((reg 4 &&& 3) <<< 16) ||| (reg 2 <<< 8) ||| reg 0
  let phase := (reg 5 <<< 16) ||| (reg 3 <<< 8) ||| reg 1
  let length := 256 - (reg 4 &&& 0xfc)
  let phase := (phase + frequency) % (length <<< 16)
  let at_ := ((phase >>> 16) + reg 6) &&& 0xff
  let ram := ((c.ram.set! (base + 5) (phase >>> 16).toUInt8).set! (base + 3)
    (phase >>> 8).toUInt8).set! (base + 1) phase.toUInt8
  let pair := ram[(at_ >>> 1).toNat]!
  let sample := if at_ &&& 1 == 1 then pair >>> 4 else pair &&& 15
  let volume := ram[base + 7]! &&& 15
  { c with ram, outputs := c.outputs.set! c.channel.toNat ((sample.toNat - 8 : Int) * volume.toNat)
           channel := if c.channel.toNat + c.active ≤ 8 then 7 else c.channel - 1 }

/-- Advance by one CPU cycle. The chip updates one channel every 15 cycles. The page
does not say what a halted chip does. Leave its RAM alone, because games save there. -/
def tick (c : Namco163Sound) : Namco163Sound :=
  if c.halted then c
  else if c.wait != 0 then { c with wait := c.wait - 1 }
  else { c with wait := 14 }.update

/-- The output level, on the scale of `APU.mix`. The chip plays its channels in
turn. Play their mean instead, as the page suggests, because the 48 kHz samples
cannot hold the switching. -/
def level (c : Namco163Sound) : Int :=
  if c.halted then 0 else
  let n := c.active
  let sum := (List.range n).foldl (init := (0 : Int)) fun sum i ↦ sum + c.outputs[7 - i]!
  (c.gain * sum).tdiv n

end Namco163Sound
end Lemurs.NES.Boards
