import Lemurs.NES.Ports.Table

/-!
# Light guns

The picture unit keeps the sensor, which `Light.lean` describes. This file wires
its output. https://www.nesdev.org/wiki/Zapper
-/
namespace Lemurs.NES.Ports

inductive GunKind | zapper | hyperShot | vs
  deriving BEq

structure Gun where
  kind : GunKind
  aim : Option (Nat × Nat) := none
  trigger : Bool := false
  /-- The pad in the Hyper Shot or the shift register in the Vs. Zapper. -/
  serial : Buttons

def Gun.new (kind : GunKind) : Gun :=
  { kind, serial := { table := if kind == .vs then vsZapper else hyperShotPad } }

/-- D3 is 0 while the gun sees light. The Famicom's Zapper answers on $4017. The
Vs. Zapper puts the opposite level into the seventh bit of its report. We sample
it on that read and not at the strobe. -/
def Gun.lines (g : Gun) (socket port : Nat) (pins : UInt8) (lit : Bool) : UInt8 :=
  let wires : UInt8 := (if lit then 0 else 8) ||| if g.trigger then 16 else 0
  let here := port == (if socket == 2 then 1 else socket)
  match g.kind with
  | .zapper => if here then wires else 0
  | .hyperShot => if here then wires else g.serial.lines socket port pins
  | .vs =>
    let seventh := port == 0 && pins &&& 1 == 0 && g.serial.reads.1 == 6
    g.serial.lines socket port pins ||| if seventh && lit then 1 else 0

end Lemurs.NES.Ports
