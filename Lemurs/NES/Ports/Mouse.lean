/-!
# Mice

A strobe puts the movement since the last one into a report.

https://www.nesdev.org/wiki/Super_NES_Mouse
https://www.nesdev.org/wiki/Subor_Mouse
-/
namespace Lemurs.NES.Ports

structure Mouse where
  subor : Bool := false
  leftButton : Bool := false
  rightButton : Bool := false
  /-- Steps to the right and down that no report has shown, within 127. -/
  right : Int := 0
  down : Int := 0
  sensitivity : Nat := 0
  /-- A report of no movement repeats the last direction. -/
  wentLeft : Bool := false
  wentUp : Bool := false
  /-- 32 bits, the next one on top. Ones follow. -/
  report : UInt32 := 0

namespace Mouse

def move (m : Mouse) (right down : Int) (leftButton rightButton : Bool) : Mouse :=
  let add := fun (a b : Int) ↦ max (-127) (min 127 (a + b))
  { m with leftButton, rightButton, right := add m.right right, down := add m.down down }

/-- The mouse speeds up at its two higher sensitivities. -/
def scaled (sensitivity steps : Nat) : Nat :=
  match sensitivity with
  | 0 => min steps 63
  | 1 => #[0, 1, 2, 3, 8, 10, 12, 21][min steps 7]!
  | _ => #[0, 1, 4, 9, 12, 20, 24, 28][min steps 7]!

private def bit (b : Bool) (n : Nat) : Nat := if b then 1 <<< n else 0

private def superReport (m : Mouse) : Nat :=
  let amount := fun (n : Int) ↦ scaled m.sensitivity n.natAbs
  bit m.rightButton 23 ||| bit m.leftButton 22 ||| (m.sensitivity <<< 20) ||| (1 <<< 16) |||
    bit m.wentUp 15 ||| (amount m.down <<< 8) ||| bit m.wentLeft 7 ||| amount m.right

/-- The first eight bits look like a pad to a program that knows no mouse. -/
private def suborReport (m : Mouse) : Nat :=
  let extended := m.right.natAbs > 1 || m.down.natAbs > 1
  let amount := fun (n : Int) ↦ if extended then n.natAbs else 0
  bit m.leftButton 31 ||| bit m.rightButton 30 ||| bit extended 29 |||
    bit (m.down < 0) 27 ||| bit (m.down > 0) 26 ||| bit (m.right < 0) 25 ||| bit (m.right > 0) 24 |||
    (amount m.right <<< 16) ||| (amount m.down <<< 8) ||| 0xff

def drive (m : Mouse) (old new : UInt8) : Mouse :=
  if old &&& 1 == 0 || new &&& 1 != 0 then m else
  let m := { m with wentLeft := if m.right == 0 then m.wentLeft else m.right < 0
                    wentUp := if m.down == 0 then m.wentUp else m.down < 0 }
  let report := if m.subor then m.suborReport else m.superReport
  { m with report := report.toUInt32, right := 0, down := 0 }

/-- A read while OUT0 is high changes the sensitivity of Nintendo's mouse. -/
def clock (m : Mouse) (pins : UInt8) : Mouse :=
  if pins &&& 1 == 0 then { m with report := (m.report <<< 1) ||| 1 }
  else if m.subor then m
  else { m with sensitivity := (m.sensitivity + 1) % 3 }

def lines (m : Mouse) (socket port : Nat) (pins : UInt8) : UInt8 :=
  if port != socket &&& 1 then 0 else
  let value := if pins &&& 1 == 0 then m.report &&& 0x80000000 != 0 else m.subor && m.leftButton
  if value then (if socket ≥ 2 then 2 else 1) else 0

end Mouse
end Lemurs.NES.Ports
