/-!
# Three consoles for two television standards

An image asks for the console that it was made for. All three run the same CPU
and draw the same 240 lines. They differ in clocks, blanking and a few repairs.

| | NTSC | PAL | Dendy |
| --- | --- | --- | --- |
| CPU and PPU | 2A03 and 2C02 | 2A07 and 2C07 | UA6527P and UA6538 |
| Dots per CPU cycle | 3 | 3.2 | 3 |
| Lines per picture | 262 | 312 | 312 |
| Line that starts vertical blank | 241 | 241 | 291 |
| CPU cycles per picture | 29,780.5 | 33,247.5 | 35,464 |
| Sound tables | 2A03 | 2A07 | 2A03 |

"Dendy" stands for the famiclones that play NTSC games on a 50 Hz television.
Many of their CPUs also swap two pulse duties. This model keeps the 2A03's.

* https://www.nesdev.org/wiki/Cycle_reference_chart
* https://www.nesdev.org/wiki/PPU_frame_timing
* https://www.nesdev.org/wiki/PPU_rendering
* https://www.nesdev.org/wiki/PAL_video
* https://www.nesdev.org/wiki/NES_2.0#CPU/PPU_Timing
-/
namespace Lemurs.NES

inductive Region where
  | ntsc | pal | dendy
  deriving Inhabited, BEq, DecidableEq, Repr

namespace Region

def all : List Region := [.ntsc, .pal, .dendy]

def name : Region → String
  | .ntsc => "ntsc"
  | .pal => "pal"
  | .dendy => "dendy"

def parse (text : String) : Except String Region :=
  match all.find? (·.name == text) with
  | some region => .ok region
  | none => .error s!"unknown region '{text}', expected ntsc, pal or dendy"

/-! ## Beam -/

/-- The line whose dot 1 sets the vertical blank flag. -/
@[inline] def vblankLine : Region → Nat
  | .dendy => 291
  | _ => 241

/-- The last line. Its dot 1 clears the flags. -/
@[inline] def preRenderLine : Region → Nat
  | .ntsc => 261
  | _ => 311

def lines (r : Region) : Nat := r.preRenderLine + 1

/-- An odd rendered picture is one dot shorter, which moves the color pattern. -/
@[inline] def skipsDot : Region → Bool
  | .ntsc => true
  | _ => false

/-- The PAL encoders black out the first line and two pixels at either side.
    Palette, greyscale and emphasis do not reach this border. -/
@[inline] def isBorder : Region → Nat → Nat → Bool
  | .ntsc, _, _ => false
  | _, x, line => line == 0 || x < 2 || x ≥ 254

/-- The color code of the border. -/
def borderColor : UInt8 := 0x0e

/-- The emphasis bits of $2001 as red, green and blue from bit 0 up. Both PAL
    encoders have red and green the other way around. -/
@[inline] def emphasis : Region → UInt8 → UInt8
  | .ntsc, mask => mask >>> 5
  | _, mask =>
    let red : UInt8 := if mask &&& 0x40 != 0 then 1 else 0
    let green : UInt8 := if mask &&& 0x20 != 0 then 2 else 0
    let blue : UInt8 := if mask &&& 0x80 != 0 then 4 else 0
    red ||| green ||| blue

/-- The 2C07 reads through sprite memory in the long vertical blank to keep its
    charge. It starts 24 lines after the flag, whether or not rendering is on.
    https://www.nesdev.org/wiki/PPU_OAM#Dynamic_RAM_decay -/
@[inline] def refreshes : Region → Nat → Bool
  | .pal, line => 265 ≤ line && line < 311
  | _, _ => false

/-- Rendering that starts with a stray OAM address copies eight bytes of sprite
    memory on the 2C02 and the UA6538. The 2C07 has no such fault.
    https://www.nesdev.org/wiki/PPU_registers#OAMADDR_precautions -/
@[inline] def corruptsSprites : Region → Bool
  | .pal => false
  | _ => true

/-! ## Clocks

A dot takes 4 master clocks on NTSC and 5 on the others. A CPU cycle takes 12 on
NTSC, 16 on PAL and 15 on a Dendy. PAL thus fits 16 dots into 5 cycles. In this
alignment the last of the five has the extra dot. -/

/-- Master clocks per second, as a fraction. -/
def masterClock : Region → Nat × Nat
  | .ntsc => (236250000, 11)
  | _ => (53203425, 2)

def clocksPerDot : Region → Nat
  | .ntsc => 4
  | _ => 5

def clocksPerCycle : Region → Nat
  | .ntsc => 12
  | .pal => 16
  | .dendy => 15

/-- Whether CPU cycle `n`, counted from zero, lasts a fourth dot. -/
@[inline] def hasFourthDot : Region → Nat → Bool
  | .pal, n => n % 5 == 4
  | _, _ => false

/-- Dots in the first `n` CPU cycles. -/
@[inline] def dotsIn : Region → Nat → Nat
  | .pal, n => 16 * n / 5
  | _, n => 3 * n

/-- CPU cycles that have ended by a dot. -/
@[inline] def cyclesIn : Region → Nat → Nat
  | .pal, dots => (5 * dots + 4) / 16
  | _, dots => dots / 3

theorem dotsIn_le (r : Region) (n dots : Nat) : r.dotsIn n ≤ dots ↔ n ≤ r.cyclesIn dots := by
  cases r <;> simp only [dotsIn, cyclesIn] <;> omega

theorem dotsIn_succ (r : Region) (n : Nat) :
    r.dotsIn (n + 1) = r.dotsIn n + 3 + (if r.hasFourthDot n then 1 else 0) := by
  cases r
  case pal =>
    obtain ⟨k, i, _, rfl⟩ : ∃ k i, i < 5 ∧ n = 5 * k + i := ⟨n / 5, n % 5, by omega⟩
    simp only [dotsIn, hasFourthDot, beq_iff_eq]
    rcases i with _ | _ | _ | _ | _ | _ <;> split <;> omega
  all_goals simp only [dotsIn, hasFourthDot, Bool.false_eq_true, if_false]; omega

/-- Each CPU cycle adds the first number of parts to the 48 kHz sample clock. A
    sample is due whenever the second number has passed. -/
@[inline] def sampleClock : Region → Nat × Nat
  | .ntsc => (352, 13125)
  | .pal => (20480, 709379)
  | .dendy => (19200, 709379)

-- parts per cycle / parts per sample = 48,000 / CPU frequency, without rounding.
#guard all.all fun r ↦
  let (cycle, sample) := r.sampleClock
  let (clock, scale) := r.masterClock
  48000 * (r.clocksPerCycle * scale) * sample == clock * cycle && Nat.gcd cycle sample == 1

-- Dots per cycle follow from the two dividers.
#guard all.all fun r ↦ r.dotsIn 15 * r.clocksPerDot == 15 * r.clocksPerCycle

-- The Cycle reference chart counts two pictures as 59,561, 66,495 and 70,928 cycles.
#guard all.map (fun r ↦ r.cyclesIn (2 * r.lines * 341 - (if r.skipsDot then 1 else 0))) ==
  [59561, 66495, 70928]

-- Its second table counts 20, 70 and 20 lines from the flag to the pre-render line.
#guard all.map (fun r ↦ r.preRenderLine - r.vblankLine) == [20, 70, 20]

-- D5, D6 and D7 emphasize red, green and blue on NTSC and green, red and blue on PAL.
#guard all.map (fun r ↦ [0x20, 0x40, 0x80, 0xff].map r.emphasis) ==
  [[1, 2, 4, 7], [2, 1, 4, 7], [2, 1, 4, 7]]

end Region
end Lemurs.NES
