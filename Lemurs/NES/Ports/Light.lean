/-!
# What a light gun sees

The Zap Ruder measurements on the Zapper page say for how long a screen of white
(26 scanlines), light gray (24) or dark gray (19) keeps the sensor on. The other
colors are interpolated by the brightness that the composite signal gives them.
Emphasis is ignored.

https://www.nesdev.org/wiki/Zapper
https://www.nesdev.org/wiki/NTSC_video#Brightness_Levels
-/
namespace Lemurs.NES.Ports

/-- Scanlines for which a screen of this color keeps the sensor on. -/
def glow (color : UInt8) : Nat :=
  let hue := (color &&& 15).toNat
  if hue ≥ 14 then 0 else
  let (gray, colored, dark) := match (color >>> 4) &&& 3 with
    | 0 => (19, 10, 0)
    | 1 => (24, 18, 0)
    | 2 => (26, 24, 17)
    | _ => (26, 25, 24)
  if hue == 0 then gray else if hue == 13 then dark else colored

/-- The gun sees a square of this many pixels to each side of its target. The
page gives no size. -/
def spotRadius : Nat := 3

/-- Scanlines for which the sensor stays on after one pixel. The beam needs the
rest of the time to cross the spot. -/
def hold (color : UInt8) : Nat := glow color - 2 * spotRadius

/-- Counted in PPU dots, so that every engine can ask at any time. -/
structure Sensor where
  /-- The pixel that the gun points at, or none away from the screen. -/
  aim : Option (Nat × Nat) := none
  litUntil : Nat := 0
  deriving Inhabited, BEq

/-- The beam draws one pixel on this dot. -/
def Sensor.see (s : Sensor) (x y : Nat) (color : UInt8) (now : Nat) : Sensor :=
  match s.aim with
  | none => s
  | some (ax, ay) =>
    if x ≤ ax + spotRadius && ax ≤ x + spotRadius && y ≤ ay + spotRadius && ay ≤ y + spotRadius then
      { s with litUntil := max s.litUntil (now + 341 * hold color) }
    else s

end Lemurs.NES.Ports
