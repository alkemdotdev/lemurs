import Lemurs.NES.Ports.Table

/-!
# Light guns

The picture unit keeps the sensor, which `Light.lean` describes. This file wires
its output. https://www.nesdev.org/wiki/Zapper

The gun of City Patrolman has no sensor in the program's sight. It sends the place that
it points at. NES 2.0 lists the gun as device $2F, and no page describes it. The wires
below are inferred from the program, which reads 10 pairs of bits in each picture.
-/
namespace Lemurs.NES.Ports

inductive GunKind | zapper | hyperShot | vs | patrolman
  deriving BEq

structure Gun where
  kind : GunKind
  aim : Option (Nat × Nat) := none
  trigger : Bool := false
  /-- The pad in the Hyper Shot or the shift register in the Vs. Zapper. The first
  count is the next bit of the other gun. -/
  serial : Buttons

def Gun.new (kind : GunKind) : Gun :=
  { kind, serial := { table := if kind == .vs then vsZapper else hyperShotPad } }

/-- D0 sends X and D1 sends Y from the low bit up, and both are 255 away from the
screen. The trigger follows on D0, once for the menus and once for a shot. The program
would also take a reload button on D1, but aiming away does the same. -/
private def Gun.report (g : Gun) : UInt8 :=
  let (x, y) := g.aim.getD (255, 255)
  let i := g.serial.reads.1
  if i < 8 then ((x >>> i) &&& 1 ||| ((y >>> i) &&& 1) <<< 1).toUInt8
  else if i < 10 && g.trigger then 1 else 0

/-- OUT1 steps the report of the one gun. OUT0 is the strobe of the others. -/
def Gun.drive (g : Gun) (old new : UInt8) : Gun :=
  if g.kind != .patrolman then { g with serial := g.serial.drive old new }
  else if old &&& 2 != 0 && new &&& 2 == 0 then { g with serial.reads := (g.serial.reads.1 + 1, 0) }
  else g

def Gun.clock (g : Gun) (port : Nat) (pins : UInt8) : Gun :=
  if g.kind == .patrolman then g else { g with serial := g.serial.clock port pins }

/-- A new report starts with the input of each picture. -/
def Gun.restart (g : Gun) : Gun :=
  if g.kind == .patrolman then { g with serial.reads := (0, 0) } else g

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
  | .patrolman => if port == 0 then g.report else 0

end Lemurs.NES.Ports
