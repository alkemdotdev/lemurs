/-!
# The Oeka Kids tablet

OUT0 starts a report. Each rising OUT1 moves to its next bit. The chip inside needs
up to 200 cycles to answer. Ours answers at once.

The page's register diagram and its text disagree about D2. The text, and the
games, wait for a 0 after OUT1 rises and for a 1 after it falls.

https://www.nesdev.org/wiki/Oeka_Kids_tablet
-/
namespace Lemurs.NES.Ports

structure Tablet where
  x : UInt8 := 0
  y : UInt8 := 0
  touch : Bool := false
  click : Bool := false
  /-- X, Y, touch and click from bit 17 to bit 0. -/
  report : UInt32 := 0
  /-- Bits taken since the strobe. -/
  taken : Nat := 0

namespace Tablet

def drive (t : Tablet) (old new : UInt8) : Tablet :=
  if new &&& 1 == 0 then t else
  let t := if old &&& 1 != 0 then t else
    { t with taken := 0, report := (t.x.toUInt32 <<< 10) ||| (t.y.toUInt32 <<< 2) |||
        (if t.touch then 2 else 0) ||| if t.click then 1 else 0 }
  if old &&& 2 == 0 && new &&& 2 != 0 then { t with taken := t.taken + 1 } else t

/-- D3 is the inverted bit. -/
def lines (t : Tablet) (port : Nat) (pins : UInt8) : UInt8 :=
  if port == 0 || pins &&& 1 == 0 then 0 else
  let position := max t.taken 1
  let bit := position ≤ 18 && (t.report >>> (18 - position).toUInt32) &&& 1 != 0
  (if pins &&& 2 == 0 then 4 else 0) ||| if bit then 0 else 8

end Tablet
end Lemurs.NES.Ports
