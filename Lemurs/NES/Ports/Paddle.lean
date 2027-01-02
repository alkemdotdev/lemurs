/-!
# The Arkanoid controller

A rising OUT0 starts a timer that runs for longer the further the knob is turned.
A counter counts until the timer ends. Bits 8 to 1 of the count then move into a
shift register and bit 0 feeds its serial input.

https://www.nesdev.org/wiki/Arkanoid_controller
-/
namespace Lemurs.NES.Ports

/-- CPU cycles for each count. A conversion takes up to 7 ms and 512 counts. -/
def countCycles : Nat := 24

structure Paddle where
  position : Nat := 0
  fire : Bool := false
  /-- The cycle on which the conversion in progress ends. -/
  ends : Option Nat := none
  /-- OUT0 held the counter at zero until this cycle. -/
  cleared : Nat := 0
  count : Nat := 0
  shift : UInt8 := 0

namespace Paddle

/-- Finish a conversion whose time has come. It cannot end while OUT0 is high. -/
def settle (p : Paddle) (pins : UInt8) (now : Nat) : Paddle :=
  match p.ends with
  | none => p
  | some ends =>
    if pins &&& 1 != 0 || now < ends then p else
    let count := (ends - p.cleared) / countCycles
    { p with ends := none, count, shift := (count >>> 1).toUInt8 }

def drive (p : Paddle) (old new : UInt8) (now : Nat) : Paddle :=
  let p := p.settle old now
  if old &&& 1 == 0 && new &&& 1 != 0 then
    match p.ends with
    | some _ => p
    | none => { p with ends := some (now + countCycles * (p.position + 1)) }
  else if old &&& 1 != 0 && new &&& 1 == 0 then { p with cleared := now }
  else p

/-- Bit 0 of the counter, which moves during a conversion. -/
private def serialIn (p : Paddle) (pins : UInt8) (now : Nat) : Bool :=
  match p.ends with
  | none => p.count &&& 1 != 0
  | some _ => pins &&& 1 == 0 && ((now - p.cleared) / countCycles) &&& 1 != 0

def clock (p : Paddle) (pins : UInt8) (now : Nat) : Paddle :=
  let p := p.settle pins now
  { p with shift := (p.shift <<< 1) ||| if p.serialIn pins now then 1 else 0 }

/-- The port and the lines of the knob and of the button in each socket. The last
one is the socket in an Arkanoid II controller. -/
private def wiring : Nat → (Nat × UInt8) × (Nat × UInt8)
  | 0 => ((0, 16), (0, 8))
  | 1 => ((1, 16), (1, 8))
  | 2 => ((1, 2), (0, 2))
  | _ => ((1, 16), (1, 8))

/-- The register whose reads move the knob's data. -/
def knobPort (socket : Nat) : Nat := (wiring socket).1.1

def lines (p : Paddle) (socket port : Nat) (pins : UInt8) (now : Nat) : UInt8 :=
  let (knob, fire) := wiring socket
  let p := p.settle pins now
  (if port == knob.1 && p.shift &&& 0x80 == 0 then knob.2 else 0) |||
    if port == fire.1 && p.fire then fire.2 else 0

end Paddle
end Lemurs.NES.Ports
