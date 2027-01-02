import Lemurs.NES.Boards.Parts
import Lemurs.NES.APU

/-!
# Check the sound chips against the numbers on their pages

Each test plays registers on one chip and measures its level. The expected numbers
come from the NESdev page of the chip, or from the measurements that it links to.
-/
namespace Lemurs.NES.Boards.SoundTests

private def highByte (n : UInt32) : UInt32 := n >>> 8

/-- Write each value to its port. -/
private def play (part : Part) (writes : List (UInt32 × UInt32)) (p : Parts := {}) : Parts :=
  writes.foldl (fun p (port, value) ↦ p.send part port value) p

private def wait (part : Part) (cycles : Nat) (p : Parts) : Parts :=
  cycles.fold (fun _ _ p ↦ p.tick [part]) p

private def level (part : Part) (p : Parts) : Int := p.level [part]

/-- The level after every `every` cycles. -/
private def levels (part : Part) (p : Parts) (every count : Nat) : List Int := Id.run do
  let mut p := p
  let mut heard := []
  for _ in [:count] do
    p := wait part every p
    heard := level part p :: heard
  return heard.reverse

/-- CPU cycles from one rise of the level to the next. -/
private def period (part : Part) (p : Parts) (limit : Nat := 30000) : Option Nat := Id.run do
  let mut p := p
  let mut old := level part p
  let mut rise := none
  for cycle in [:limit] do
    p := p.tick [part]
    let new := level part p
    if new > old then
      match rise with
      | some first => return some (cycle - first)
      | none => rise := some cycle
    old := new
  return none

/-- The swing of a console pulse at full volume. -/
private def pulse : Int :=
  (APU.Channels.mix { pulse1 := { envelope.control := 0xdf, period := 8 } } true false false 0).toNat

#guard pulse == 9789

/-- How much louder a swing is than that pulse. -/
private def decibels (swing : Int) : Float := 20 * Float.log10 (.ofInt swing.natAbs / .ofInt pulse)

private def near (x y tolerance : Float) : Bool := (x - y).abs ≤ tolerance

/-! ## VRC6, https://www.nesdev.org/wiki/VRC6_audio -/

private def vrc6Pulse (control : UInt32) (period : UInt32 := 253) : Parts :=
  play .vrc6Sound [(0x9000, control), (0x9001, period &&& 0xff), (0x9002, 0x80 ||| highByte period)]

-- f = CPU / (16 * (t + 1)). $9003 divides t by 16 or 256, and its halt bit wins.
#guard period .vrc6Sound (vrc6Pulse 0x7f) == some (16 * 254)
#guard period .vrc6Sound (play .vrc6Sound [(0x9003, 2)] (vrc6Pulse 0x7f 0xfd0)) == some (16 * 254)
#guard period .vrc6Sound (play .vrc6Sound [(0x9003, 6)] (vrc6Pulse 0x7f 0xfd0)) == some (16 * 16)
#guard period .vrc6Sound (play .vrc6Sound [(0x9003, 7)] (vrc6Pulse 0x7f)) 5000 == none
-- A duty value D is high for D + 1 steps of 16. The mode bit ignores it.
#guard (List.range 8).all fun d ↦
  ((levels .vrc6Sound (vrc6Pulse (d.toUInt32 * 16 + 15) 0) 1 16).filter (· != 0)).length == d + 1
#guard (levels .vrc6Sound (vrc6Pulse 0x8f 0) 1 16).all (· == level .vrc6Sound (vrc6Pulse 0x8f))
-- The sawtooth's table for an accumulator rate of 8. f = CPU / (14 * (t + 1)).
private def vrc6Saw (rate : UInt32) : Parts :=
  play .vrc6Sound [(0xb000, rate), (0xb001, 9), (0xb002, 0x80)]
private def sawSteps : List Nat := Id.run do
  let mut p := vrc6Saw 8
  let mut steps := []
  for _ in [:15] do
    steps := p.vrc6.steps :: steps
    p := wait .vrc6Sound 10 p
  return steps.reverse
#guard sawSteps == [0, 0, 1, 1, 2, 2, 3, 3, 4, 4, 5, 5, 6, 6, 0]
#guard period .vrc6Sound (vrc6Saw 8) == some (14 * 10)
-- Clearing E silences a channel and starts its wave again.
#guard level .vrc6Sound (play .vrc6Sound [(0xb002, 0)] (wait .vrc6Sound 100 (vrc6Saw 42))) == 0
-- A full pulse matches one of the console's with the opposite sign.
#guard near (decibels (level .vrc6Sound (vrc6Pulse 0x8f))) 0 0.1
#guard level .vrc6Sound (vrc6Pulse 0x8f) < 0

/-! ## MMC5, https://www.nesdev.org/wiki/MMC5_audio -/

private def mmc5Pulse (control period : UInt32) (length : UInt32 := 0) : Parts :=
  play .mmc5Sound [(0x5015, 3), (0x5000, control), (0x5002, period &&& 0xff),
    (0x5003, 8 * length + highByte period)]

-- The frequency is the console's, 16 * (t + 1) cycles, also where that one is silent.
#guard period .mmc5Sound (mmc5Pulse 0xbf 253) == some (16 * 254)
#guard period .mmc5Sound (mmc5Pulse 0xbf 3) == some (16 * 4)
#guard period .mmc5Sound (mmc5Pulse 0xbf 0x7ff) 70000 == some (16 * 2048)
-- The length counter runs at the CPU clock divided by 7424. Entry 3 holds 2.
private def status (p : Parts) : UInt32 := p.ask .mmc5Sound 0x5015
#guard status (wait .mmc5Sound (2 * 7424 - 1) (mmc5Pulse 0x1f 253 3)) == 1
#guard status (wait .mmc5Sound (2 * 7424) (mmc5Pulse 0x1f 253 3)) == 0
-- Its halt flag holds it. $5015 clears it.
#guard status (wait .mmc5Sound (2 * 7424) (mmc5Pulse 0x3f 253 3)) == 1
#guard status (play .mmc5Sound [(0x5015, 2)] (mmc5Pulse 0x3f 253 3)) == 0
-- One pulse is as loud as the console's, and inverted.
#guard (levels .mmc5Sound (mmc5Pulse 0xbf 253) 16 254).foldl min 0 == -pulse
-- A zero never reaches the sample port. 127 steps match the console's sample channel,
-- and the full range is twice as loud.
private def sample (v : UInt32) : Int := level .mmc5Sound (play .mmc5Sound [(0x5011, v)])
#guard sample 0 == 0 && sample 128 == 0 && sample 1 > 0 && sample 255 < 0
private def consoleSample : Int := (APU.Channels.mix {} false false false 127).toNat
#guard near (decibels (sample 1 - sample 128)) (decibels consoleSample) 0.05
#guard near (decibels (sample 1 - sample 255)) (decibels consoleSample + 6.02) 0.1

/-! ## Namco 163, https://www.nesdev.org/wiki/Namco_163_audio -/

/-- Fill the RAM from an address up. -/
private def ram (address : UInt32) (bytes : List UInt32) (p : Parts := {}) : Parts :=
  play .namco163Sound ((0, 0x80 ||| address) :: bytes.map ((1, ·))) p

-- The page's example. Waveform address 6 and a length of 32 samples make a sine.
private def sineWave : List UInt32 :=
  [0x00, 0x00, 0x00, 0xa8, 0xdc, 0xee, 0xff, 0xff, 0xef, 0xde, 0xac, 0x58, 0x23, 0x11, 0x00, 0x00,
   0x10, 0x21, 0x53]
private def sinePlayer : Parts :=
  ram 0x78 [0, 0, 0, 0, 0xe1, 0xff, 6, 1] (ram 0 sineWave)
#guard (levels .namco163Sound sinePlayer 15 33).map (· / 291 + 8) ==
  [8, 10, 12, 13, 14, 14, 15, 15, 15, 15, 15, 14, 14, 13, 12, 10, 8, 5, 3, 2, 1, 1, 0, 0, 0, 0, 0,
   1, 1, 2, 3, 5, 8]
-- f = (CPU * p) / (15 * 65536 * length * channels). Here p is 2^16 and the length 8.
private def square (channels volume : UInt32) (submapper : UInt32 := 0) : Parts :=
  ram 0x78 [0, 0, 0, 0, 0xf9, 0, 0, 16 * (channels - 1) + volume]
    (ram 0 [0xff, 0xff, 0, 0] (play .namco163Sound [(4, submapper)]))
#guard period .namco163Sound (wait .namco163Sound 15 (square 1 15)) == some (15 * 8)
#guard period .namco163Sound (wait .namco163Sound 15 (square 4 15)) == some (15 * 8 * 4)
-- The loudest square is 11 to 13, 16 to 17 and 18 to 19.5 dB louder than a pulse.
private def swing (p : Parts) : Int :=
  let heard := levels .namco163Sound p 15 64
  heard.foldl max 0 - heard.foldl min 0
#guard near (decibels (swing (square 1 15 3))) 12 0.1
#guard near (decibels (swing (square 1 15 4))) 16.5 0.1
#guard near (decibels (swing (square 1 15 5))) 18.75 0.1
-- Boards without the resistors stay silent, and their RAM keeps working.
#guard swing (square 1 15 2) == 0
#guard (ram 0x10 [0x5a] (square 1 15 2)).namco163.ram[0x10]! == 0x5a
-- Each access steps the address up to $7F, if bit 7 asked for it. A plain look does not.
private def look (p : Parts) : UInt32 := p.ask .namco163Sound 1
#guard look (play .namco163Sound [(0, 0x80), (2, 0), (2, 0)] (ram 0 [1, 2, 3])) == 3
#guard look (play .namco163Sound [(0, 0x00), (2, 0), (2, 0)] (ram 0 [1, 2, 3])) == 1
#guard look (ram 0x7e [1, 2, 3, 4]) == 4
#guard (ram 0x7e [1, 2, 3, 4]).namco163.ram[0]! == 0
-- A halted chip leaves its RAM alone. A running one keeps its phase there.
#guard (wait .namco163Sound 600 (play .namco163Sound [(3, 1)] (square 1 15))).namco163.ram[0x7d]! == 0
#guard (wait .namco163Sound 45 (square 1 15)).namco163.ram[0x7d]! == 3

/-! ## Sunsoft 5B, https://www.nesdev.org/wiki/Sunsoft_5B_audio -/

private def psg (registers : List (UInt32 × UInt32)) (p : Parts := {}) : Parts :=
  play .sunsoft5BSound (registers.flatMap fun (reg, v) ↦ [(0, reg), (1, v)]) p

-- f = CPU / (32 * period), and a period of zero sounds like one.
private def tone (period : UInt32) : Parts :=
  psg [(7, 0x3e), (0, period &&& 0xff), (1, highByte period), (8, 15)]
#guard [0, 1, 2, 127, 0x1ff].map (fun p ↦ period .sunsoft5BSound (tone p) 50000) ==
  [32, 32, 64, 32 * 127, 32 * 0x1ff].map some
-- A select value above 15 disables writes.
#guard level .sunsoft5BSound (play .sunsoft5BSound [(0, 0x18), (1, 0)] (psg [(7, 0x3f), (8, 15)])) > 0
-- Volumes lie 3 dB apart, the envelope's levels 1.5 dB. Volume 0 is silent.
private def volume (v : UInt32) : Int := level .sunsoft5BSound (psg [(7, 0x3f), (8, v)])
#guard volume 0 == 0
#guard (List.range 14).all fun v ↦
  near (decibels (volume (v.toUInt32 + 2)) - decibels (volume (v.toUInt32 + 1))) 3 0.05
#guard Sunsoft5BSound.dac[0]! == 0 && Sunsoft5BSound.dac[1]! == 0
#guard (List.range 29).all fun i ↦ near (decibels (Sunsoft5BSound.dac[i + 3]!.toNat)
  - decibels (Sunsoft5BSound.dac[i + 2]!.toNat)) 1.5 0.05
#guard near (decibels (volume 12)) (-1.3) 0.05
-- Each of an envelope's 32 steps takes 16 * period cycles. Show the page's shapes by
-- the level at the start, the middle and the end of three ramps.
private def shape (s : UInt32) : List UInt8 := Id.run do
  let mut p := psg [(11, 2), (13, s)]
  let mut seen := []
  for _ in [:3] do
    for cycles in [0, 16 * 2 * 16, 16 * 2 * 15] do
      p := wait .sunsoft5BSound cycles p
      seen := p.sunsoft5B.envelope :: seen
    p := wait .sunsoft5BSound (16 * 2) p
  return seen.reverse
private def down : List UInt8 := [31, 15, 0]
private def up : List UInt8 := [0, 16, 31]
private def low : List UInt8 := [0, 0, 0]
private def high : List UInt8 := [31, 31, 31]
#guard [0, 3].all fun s ↦ shape s == down ++ low ++ low
#guard [4, 7].all fun s ↦ shape s == up ++ low ++ low
#guard shape 8 == down ++ down ++ down
#guard shape 9 == down ++ low ++ low
#guard shape 10 == down ++ up ++ down
#guard shape 11 == down ++ high ++ high
#guard shape 12 == up ++ up ++ up
#guard shape 13 == up ++ high ++ high
#guard shape 14 == up ++ down ++ up
#guard shape 15 == up ++ low ++ low
-- The noise makes a new bit every 32 * period cycles.
#guard ((List.range 200).foldl (init := (psg [(6, 3)], 0)) fun (p, changes) _ ↦
  let next := wait .sunsoft5BSound 96 p
  (next, if next.sunsoft5B.noise != p.sunsoft5B.noise then changes + 1 else changes)).2 == 200

/-! ## Famicom Disk System, https://www.nesdev.org/wiki/FDS_audio -/

private def disk (writes : List (UInt32 × UInt32)) : Parts :=
  play .fdsSound ([(0x4023, 0x83), (0x4089, 0x80)] ++
    (List.range 64).map (fun i ↦ (0x4040 + i.toUInt32, if i < 32 then 63 else 0)) ++
    [(0x4089, 0)] ++ writes)

-- The wave turns once in 2^22 / pitch cycles without modulation.
#guard (disk [(0x4082, 0), (0x4083, 4)]).fds.wavePitch == 0x400 * 64
private def turned (cycles : Nat) : UInt32 :=
  (wait .fdsSound cycles (disk [(0x4082, 0), (0x4083, 4)])).fds.position
#guard turned (4096 - 16) != 0 && turned 4096 == 0
-- A positive product rounds up and a negative one rounds down.
private def bent (counter gain : UInt32) : UInt32 :=
  (disk [(0x4087, 0x80), (0x4084, 0x80 ||| gain), (0x4085, counter), (0x4082, 1)]).fds.wavePitch
#guard [bent 0 63, bent 1 1, bent 127 1, bent 16 1, bent 112 1] == [64, 66, 63, 65, 63]
-- An envelope steps every 8 * (speed + 1) * (master speed + 1) cycles.
private def gain (writes : List (UInt32 × UInt32)) (cycles : Nat) : UInt32 :=
  (wait .fdsSound cycles (disk writes)).ask .fdsSound 0x4090
private def fading : List (UInt32 × UInt32) := [(0x408a, 4), (0x4080, 0xa0), (0x4080, 2)]
#guard gain fading (8 * 3 * 5 - 1) == 0x60 && gain fading (8 * 3 * 5) == 0x5f
#guard gain [(0x408a, 1), (0x4080, 0x9f), (0x4080, 0x40)] 200 == 0x60
-- A gain above 32 can be set but only falls. Halting the wave stops the envelopes.
#guard gain [(0x408a, 1), (0x4080, 0xbf), (0x4080, 0x40)] 200 == 0x7f
#guard gain (fading ++ [(0x4083, 0x80)]) 200 == 0x60
#guard gain (fading ++ [(0x4083, 0x40)]) 200 == 0x60
-- The full square swings 2.4 times as far as a pulse. $4089 takes 2/3, 2/4 or 2/5.
private def loudness (master gain : UInt32) : Int :=
  level .fdsSound (wait .fdsSound 4000 (disk [(0x4089, master), (0x4080, 0x80 ||| gain)]))
#guard near (decibels (loudness 0 32)) (20 * Float.log10 2.4) 0.02
#guard [(1, 2 / 3), (2, 2 / 4), (3, 2 / 5)].all fun (master, share) ↦
  near (Float.ofInt (loudness master 32) / .ofInt (loudness 0 32)) share 0.001
#guard loudness 0 63 == loudness 0 32 && near (.ofInt (loudness 0 16) * 2) (.ofInt (loudness 0 32)) 2
-- The table is a ring of 32 entries, and each of them counts twice.
private def modulated (cycles : Nat) (pitch : UInt32 := 0) : UInt32 :=
  (wait .fdsSound cycles (disk ([(0x4083, pitch), (0x4087, 0x80)] ++
    (List.range 32).map (fun i ↦ (0x4088, if i == 0 then 3 else if i == 1 then 7 else 0)) ++
    [(0x4086, 0), (0x4087, 8)]))).ask .fdsSound 0x4097
#guard [31, 32, 64, 96, 128, 160].map modulated == [0, 4, 8, 7, 6, 6]
-- Bit 7 of $4083 stops the modulator and bit 6 does not.
#guard [0x80, 0x40].map (modulated 160 ·) == [0, 6]
-- The program reads its waveform while it owns the RAM and the current sample otherwise.
private def waveAt (writable : UInt32) (port : UInt32) : UInt32 :=
  (disk [(0x4089, writable)]).ask .fdsSound port
#guard [waveAt 0x80 0x4040, waveAt 0x80 0x4060, waveAt 0 0x4060] == [0x7f, 0x40, 0x7f]
-- Writes need that permission, and $4023 silences the channel.
#guard (disk [(0x4041, 5)]).fds.wave[1]! == 63
#guard (disk [(0x4080, 0xa0), (0x4023, 1)]).ask .fdsSound 0x4090 == 0x40

/-! ## VRC7, https://www.nesdev.org/wiki/VRC7_audio -/

private def fm (registers : List (UInt32 × UInt32)) (p : Parts := {}) : Parts :=
  play .vrc7Sound (registers.flatMap fun (reg, v) ↦ [(0, reg), (1, v)]) p

/-- A sine from the carrier. The modulator is as quiet as it gets and keeps in step. -/
private def sine : List (UInt32 × UInt32) :=
  [(0, 0x21), (1, 0x21), (2, 0x3f), (3, 0), (4, 0xf0), (5, 0xf0), (6, 0x0f), (7, 0x0f)]
private def note (volume : UInt32) (octave : UInt32 := 4) : Parts :=
  fm (sine ++ [(0x30, volume), (0x10, 0), (0x20, 0x11 + 2 * octave)])

-- The chip takes 36 CPU cycles for a sample. Fade out first, then start at full level.
private def outputs (p : Parts) (skip count : Nat) : List Int := Id.run do
  let mut p := wait .vrc7Sound (36 * skip) p
  let mut heard := []
  for _ in [:count] do
    p := wait .vrc7Sound 36 p
    heard := p.vrc7.channels[0]!.output.toInt :: heard
  return heard.reverse
-- F = 49716 * freq / 2^(19 - octave). A frequency of 256 takes 128 samples in octave 4.
#guard outputs (note 0) 10 128 == outputs (note 0) 138 128
#guard outputs (note 0) 10 64 != outputs (note 0) 74 64
#guard outputs (note 0 5) 10 64 == outputs (note 0 5) 74 64
-- The measured peak of a YM2413 at every volume, 3 dB apart.
#guard (List.range 16).map (fun v ↦ (outputs (note v.toUInt32) 4 128).foldl max 0) ==
  [255, 180, 127, 90, 63, 45, 31, 22, 15, 11, 7, 5, 3, 2, 1, 1]
-- Levels of the slow attack, one of the fast ones, and the decay's pace.
private def climb (rate : UInt32) (from_ : UInt32) (time : UInt32) : List UInt32 :=
  (List.range 12).scanl (fun fade i ↦ VRC7Sound.rises rate (time + i.toUInt32) fade) from_
#guard climb 48 127 0 == [127, 119, 111, 104, 97, 90, 84, 78, 73, 68, 63, 59, 55]
#guard (climb 59 127 4).take 8 == [127, 63, 31, 15, 7, 3, 1, 0]
private def paces (rate : UInt32) (samples : Nat) : UInt32 :=
  (List.range samples).foldl (fun sum i ↦ sum + VRC7Sound.falls rate i.toUInt32) 0
-- Rate 48 falls once in 4 samples, then 5/4, 6/4 and 7/4 as often. Each group of four
-- doubles the pace, up to two steps in every sample.
#guard [48, 49, 50, 51, 52, 53, 54, 55, 56, 57, 58, 59, 60, 63].map (paces · 32) ==
  [8, 10, 12, 14, 16, 20, 24, 28, 32, 40, 48, 56, 64, 64]
#guard [0, 1, 2, 3].all fun rate ↦ paces rate 1000 == 0
#guard [4, 5, 6, 7].map (paces · 32768) == [4, 5, 6, 7]
-- The tremolo takes 13,440 samples. It rests 960 samples at 0 and 192 at 13.
private def tremolo (step : Nat) : UInt32 :=
  { tremolo := 64 * step.toUInt32 : VRC7Sound }.tremoloLevel
#guard (List.range 210).countP (tremolo · == 0) == 15
#guard (List.range 210).countP (tremolo · == 13) == 3
#guard (List.range 12).all fun v ↦ (List.range 210).countP (tremolo · == v.toUInt32 + 1) == 16
-- The reset pin clears the registers and ignores writes while it is high.
#guard (outputs (play .vrc7Sound [(2, 0x40)] (note 0)) 4 64).all (· == 0)
#guard (outputs (play .vrc7Sound [(2, 0)] (fm [(0x20, 0x19)] (play .vrc7Sound [(2, 1)] (note 0)))) 4 64).all
  (· == 0)
-- Key off at release rate 15 silences the sine within 64 samples.
#guard (outputs (fm [(0x20, 9)] (wait .vrc7Sound 3600 (note 0))) 64 128).all (· == 0)

end Lemurs.NES.Boards.SoundTests
