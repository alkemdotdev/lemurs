/-! # The Famicom Disk System's wavetable channel

The ports are the CPU addresses $4023 and $4040 to $4097. Answers include the bits
that the open bus supplies. See https://www.nesdev.org/wiki/FDS_audio. -/
namespace Lemurs.NES.Boards

namespace FDSSound

/-- The volume and the modulator's gain each have an envelope. -/
structure Envelope where
  /-- Off, rising and six bits of speed. -/
  control : UInt8 := 0x80
  gain : UInt8 := 0
  /-- CPU cycles since the last step. -/
  elapsed : UInt32 := 0
  deriving Inhabited

end FDSSound

structure FDSSound where
  wave : ByteArray := ⟨Array.replicate 64 0⟩
  table : ByteArray := ⟨Array.replicate 32 0⟩
  volume : FDSSound.Envelope := {}
  modulator : FDSSound.Envelope := {}
  /-- $408A slows both envelopes. Zero stops them. -/
  speed : UInt8 := 0
  pitch : UInt16 := 0
  /-- Bits 7 and 6 of $4083. Bit 7 also stops the modulator. The page names two
  effects of bit 7 on the envelopes. Take the measured one, which stops them. -/
  waveHalted : Bool := false
  envelopesHalted : Bool := false
  /-- The top 6 of these 24 bits select the sample. -/
  position : UInt32 := 0
  modPitch : UInt16 := 0
  /-- Bits 7 and 6 of $4087. -/
  modHalted : Bool := false
  modForced : Bool := false
  /-- The top 5 of these 18 bits select the table entry. -/
  modPosition : UInt32 := 0
  /-- A signed number of 7 bits. -/
  counter : UInt8 := 0
  /-- Bit 1 of $4023. -/
  on : Bool := true
  /-- The program owns the waveform RAM and the output holds its sample. -/
  writable : Bool := false
  master : UInt8 := 0
  /-- The volume that the output uses. It follows the gain at the first sample. -/
  loudness : UInt8 := 0
  sample : UInt8 := 0
  /-- Divides the CPU clock by 16 for the units and by 32 for the volume's pulses,
  whose phase is a choice. -/
  divider : UInt8 := 0
  /-- The output of the low-pass filter in 1/256 steps of `APU.mix`. -/
  filtered : Int := 0
  deriving Inhabited

namespace FDSSound

@[inline] private def index (c : FDSSound) : Nat := (c.position >>> 18).toNat

/-- What the output takes over from the other units. -/
private def settle (c : FDSSound) : FDSSound :=
  { c with loudness := if c.position >>> 18 == 0 then c.volume.gain else c.loudness
           sample := if c.writable then c.sample else c.wave[c.index]! }

private def Envelope.write (e : Envelope) (v : UInt8) : Envelope :=
  { control := v, gain := if v &&& 0x80 != 0 then v &&& 63 else e.gain, elapsed := 0 }

private def silence (c : FDSSound) : FDSSound :=
  { c with volume := {}, loudness := 0, position := 0, counter := 0 }

private def write (c : FDSSound) (port : UInt32) (v : UInt8) : FDSSound :=
  let high := fun (old : UInt16) ↦ (old &&& (0xff : UInt16)) ||| ((v.toUInt16 &&& 15) <<< 8)
  if port >= 0x4040 && port < 0x4080 then
    if c.writable then { c with wave := c.wave.set! (port - 0x4040).toNat (v &&& 63) } else c
  else match port with
  | 0x4023 => if v &&& 2 == 0 then { c with on := false }.silence else { c with on := true }
  | 0x4080 =>
    if !c.on then c else
    -- Silence does not wait for the first sample.
    { c with volume := c.volume.write v, loudness := if v &&& 0xbf == 0x80 then 0 else c.loudness }
  | 0x4082 => { c with pitch := (c.pitch &&& 0xf00) ||| v.toUInt16 }
  | 0x4083 =>
    let waveHalted := v &&& 0x80 != 0
    let envelopesHalted := v &&& 0x40 != 0
    let c := { c with pitch := high c.pitch, waveHalted, envelopesHalted
                      position := if waveHalted then 0 else c.position }
    if envelopesHalted then { c with volume.elapsed := 0, modulator.elapsed := 0 } else c
  | 0x4084 => { c with modulator := c.modulator.write v }
  | 0x4085 => if c.on then { c with counter := v &&& 127 } else c
  | 0x4086 => { c with modPitch := (c.modPitch &&& 0xf00) ||| v.toUInt16 }
  | 0x4087 =>
    let modHalted := v &&& 0x80 != 0
    { c with modPitch := high c.modPitch, modHalted, modForced := v &&& 0x40 != 0
             modPosition := if modHalted then c.modPosition &&& 0x3e000 else c.modPosition }
  | 0x4088 =>
    if !c.modHalted then c else
    { c with table := c.table.set! (c.modPosition >>> 13).toNat (v &&& 7)
             modPosition := (c.modPosition + 0x2000) &&& 0x3ffff }
  | 0x4089 => { c with writable := v &&& 0x80 != 0, master := v &&& 3 }
  | 0x408a => { c with speed := v }
  | _ => c

def send (c : FDSSound) (port value : UInt32) : FDSSound := (c.write port value.toUInt8).settle

/-- The counter as a signed number. -/
def bias (c : FDSSound) : Int := if c.counter < 64 then c.counter.toNat else c.counter.toNat - 128

/-- The change that the modulator makes next, modulo 128. Entry 4 clears the counter. -/
private def entry (c : FDSSound) : UInt8 := c.table[(c.modPosition >>> 13).toNat]!

/-- The CPU reads the pulse width of the volume as a sample that comes and goes. -/
private def pulsed (c : FDSSound) : UInt8 := if c.divider < c.loudness then c.sample else 0

def ask (c : FDSSound) (port : UInt32) : UInt32 :=
  if port >= 0x4040 && port < 0x4080 then
    (0x40 ||| c.wave[if c.writable then (port - 0x4040).toNat else c.index]!).toUInt32
  else match port with
  | 0x4090 => (0x40 ||| c.volume.gain).toUInt32
  | 0x4091 => (c.position >>> 12) &&& 0xff
  | 0x4092 => (0x40 ||| c.modulator.gain).toUInt32
  | 0x4093 => (c.modPosition >>> 5) &&& 0x7f
  | 0x4094 => ((c.bias * c.modulator.gain.toNat + 0x1000) % 0x1000).toNat.toUInt32 >>> 4
  | 0x4095 => #[0, 1, 2, 4, 12, 12, 14, 15][c.entry.toNat]!
  | 0x4096 => (0x40 ||| c.pulsed).toUInt32
  | 0x4097 => c.counter.toUInt32
  | _ => 0

/-- One CPU cycle. Each step takes 8 * (speed + 1) * (master speed + 1) cycles. The
program can set a gain above 32, but an envelope only raises it up to there. -/
private def Envelope.tick (e : Envelope) (speed : UInt8) : Envelope :=
  let elapsed := e.elapsed + 1
  if elapsed < 8 * ((e.control &&& 63).toUInt32 + 1) * (speed.toUInt32 + 1) then { e with elapsed }
  else
    let gain := if e.control &&& 0x40 != 0 then (if e.gain < 32 then e.gain + 1 else e.gain)
      else if e.gain != 0 then e.gain - 1 else 0
    { e with elapsed := 0, gain }

private def tickEnvelopes (c : FDSSound) : FDSSound :=
  let off := c.volume.control &&& c.modulator.control &&& 0x80 != 0
  if off || c.speed == 0 || c.waveHalted || c.envelopesHalted || !c.on then c else
  let run := fun (e : Envelope) ↦ if e.control &&& 0x80 != 0 then e else e.tick c.speed
  let volume := run c.volume
  let c := { c with volume, modulator := run c.modulator }
  if volume.elapsed == 0 then c.settle else c

private def tickModulator (c : FDSSound) : FDSSound :=
  if c.modHalted || c.waveHalted then c else
  let low := (c.modPosition &&& 0xfff) + c.modPitch.toUInt32
  let carry := low > 0xfff || c.modForced
  let modPosition :=
    ((c.modPosition &&& 0x3f000) + (if carry then 0x1000 else 0) ||| (low &&& 0xfff)) &&& 0x3ffff
  if !carry then { c with modPosition } else
  let counter := if c.entry == 4 then 0
    else (c.counter + #[0, 1, 2, 4, 0, 124, 126, 127][c.entry.toNat]!) &&& 127
  { c with modPosition, counter := if c.on then counter else 0 }

/-- How far the waveform moves every 16 cycles. The chip rounds a positive product
up and centers the factor on 64. -/
def wavePitch (c : FDSSound) : UInt32 :=
  let product := c.bias * c.modulator.gain.toNat
  let bits := ((product + 0x1000) % 0x1000).toNat.toUInt32
  let rounded := if bits &&& 15 != 0 && bits &&& 0x800 == 0 then bits + 0x20 else bits
  c.pitch.toUInt32 * (((rounded + 0x400) >>> 4) &&& 0xff) &&& 0xfffff

/-- The loudest square swings 2.4 times as far as a pulse of the console, 9,789 on
the scale of `APU.mix`. The DAC has 63 steps and the volume 32. The master volume
takes 2/2, 2/3, 2/4 or 2/5 of that. In units of 1/256. -/
def weight (master : UInt8) : Int := #[2983, 1989, 1492, 1193][master.toNat]!

/-- The amplifier acts like a low-pass filter near 2 kHz. Move 27/256 of the way to
the new level every 16 cycles. -/
private def tickFilter (c : FDSSound) : FDSSound :=
  let target := c.sample.toNat * min c.loudness.toNat 32
  { c with filtered := c.filtered + (weight c.master * target - c.filtered) * 27 / 256 }

/-- Advance by one CPU cycle. -/
def tick (c : FDSSound) : FDSSound :=
  let c := { c.tickEnvelopes with divider := (c.divider + 1) &&& 31 }
  if c.divider &&& 15 != 0 then c else
  let c := c.tickModulator
  let c := if c.waveHalted || !c.on then c
    else { c with position := (c.position + c.wavePitch) &&& 0xffffff }
  c.settle.tickFilter

/-- The output level, on the scale of `APU.mix`. Treat the volume's pulse width of
56 kHz as a linear volume. -/
def level (c : FDSSound) : Int := c.filtered / 256

end FDSSound
end Lemurs.NES.Boards
