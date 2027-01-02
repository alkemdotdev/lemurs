import Lemurs.NES.Ports.Gun
import Lemurs.NES.Ports.Input
import Lemurs.NES.Ports.Keyboard
import Lemurs.NES.Ports.Light
import Lemurs.NES.Ports.Mouse
import Lemurs.NES.Ports.Paddle
import Lemurs.NES.Ports.Storage
import Lemurs.NES.Ports.Tablet

/-!
# What is plugged into the console

There are four sockets. Sockets 0 and 1 are the controller ports, which the
CPU reads at $4016 and $4017. Socket 2 is the Famicom's expansion port. Socket 3
is a second expansion socket, which an adapter or an Arkanoid II controller
offers. A wire that no device drives reads 0.

A device sees three things: the OUT pins, the end of each read and its input.
Clocks follow the NES-001 and the AV Famicom, where neighboring reads of one
register count once. The first Famicom clocks a pad on every cycle.

https://www.nesdev.org/wiki/Input_devices
https://www.nesdev.org/wiki/Controller_reading
-/
namespace Lemurs.NES

namespace Ports

inductive Device
  | empty | pad | famicomPad | snesPad | virtualBoyPad | networkPad | tvNet | tvNetRank2
  | horiTrack | pachinko | powerPad | topRider | partyTap | fourScore | horiHub | portTest
  | paddlePrototype | mahjong | familyTrainer | konamiHyperShot | excitingBoxing
  | zapper | bandaiHyperShot | vsZapper | paddle | mouse | suborMouse
  | keyboard | suborKeyboard | piano | tablet | turboFile | battleBox | barcode
  | patrolmanGun
  deriving Repr, BEq, DecidableEq, Inhabited

namespace Device

/-- In the order of the constructors. -/
def all : List Device :=
  [.empty, .pad, .famicomPad, .snesPad, .virtualBoyPad, .networkPad, .tvNet, .tvNetRank2,
    .horiTrack, .pachinko, .powerPad, .topRider, .partyTap, .fourScore, .horiHub, .portTest,
    .paddlePrototype, .mahjong, .familyTrainer, .konamiHyperShot, .excitingBoxing,
    .zapper, .bandaiHyperShot, .vsZapper, .paddle, .mouse, .suborMouse,
    .keyboard, .suborKeyboard, .piano, .tablet, .turboFile, .battleBox, .barcode,
    .patrolmanGun]

def table? : Device → Option Table
  | .pad => some Ports.pad | .famicomPad => some Ports.famicomPad | .snesPad => some Ports.snesPad
  | .virtualBoyPad => some Ports.virtualBoyPad | .networkPad => some Ports.networkPad
  | .tvNet => some Ports.tvNet | .tvNetRank2 => some Ports.tvNetRank2
  | .horiTrack => some Ports.horiTrack | .pachinko => some Ports.pachinko
  | .powerPad => some Ports.powerPad | .topRider => some Ports.topRider
  | .partyTap => some Ports.partyTap | .fourScore => some Ports.fourScore
  | .horiHub => some Ports.horiHub | .portTest => some Ports.portTest
  | .paddlePrototype => some Ports.paddlePrototype | .mahjong => some Ports.mahjong
  | .familyTrainer => some Ports.familyTrainer | .konamiHyperShot => some Ports.konamiHyperShot
  | .excitingBoxing => some Ports.excitingBoxing
  | _ => none

/-- The sockets that a plug fits. A plug that only uses D0 also fits the expansion
sockets, where it answers on D1. -/
def sockets : Device → List Nat
  | .empty | .pad | .snesPad | .virtualBoyPad | .networkPad | .tvNet | .tvNetRank2 | .horiTrack
  | .mouse | .suborMouse | .paddle => [0, 1, 2, 3]
  | .famicomPad => [1]
  | .powerPad => [0, 1]
  | .fourScore | .portTest | .vsZapper => [0]
  | .zapper => [0, 1, 2]
  | _ => [2]

/-- Whether the next socket can hold `b` beside this device. An Arkanoid II
controller only takes another Arkanoid controller, and an adapter takes none. -/
private def leavesRoom (a : Device) (socket : Nat) (b : Device) : Bool :=
  b == .empty || if socket == 0 then a != .fourScore && a != .portTest
    else a.sockets.contains 3 && (a == .paddle) == (b == .paddle)

end Device

/-- A device with its state. -/
inductive Plug
  | empty
  | buttons (b : Buttons)
  | gun (g : Gun)
  | paddle (p : Paddle)
  | mouse (m : Mouse)
  | keyboard (k : Keyboard)
  | piano (k : Piano)
  | tablet (t : Tablet)
  | turboFile (f : TurboFile)
  | battleBox (b : BattleBox)
  | barcode (b : Barcode)
  deriving Inhabited

namespace Plug

def new (d : Device) : Plug :=
  match d.table? with
  | some table => .buttons { table }
  | none => match d with
    | .zapper => .gun (.new .zapper)
    | .bandaiHyperShot => .gun (.new .hyperShot)
    | .vsZapper => .gun (.new .vs)
    | .patrolmanGun => .gun (.new .patrolman)
    | .paddle => .paddle {}
    | .mouse => .mouse {}
    | .suborMouse => .mouse { subor := true }
    | .keyboard | .suborKeyboard => .keyboard {}
    | .piano => .piano {}
    | .tablet => .tablet {}
    | .turboFile => .turboFile {}
    | .battleBox => .battleBox {}
    | .barcode => .barcode {}
    | _ => .empty

/-- The five data lines that this device drives on one register. -/
def lines (d : Plug) (socket port : Nat) (pins : UInt8) (now : Nat) (lit : Bool) : UInt8 :=
  match d with
  | .empty => 0
  | .buttons b => b.lines socket port pins
  | .gun g => g.lines socket port pins lit
  | .paddle p => p.lines socket port pins now
  | .mouse m => m.lines socket port pins
  | .keyboard k => k.lines port pins
  | .piano k => k.lines port
  | .tablet t => t.lines port pins
  | .turboFile f => f.lines port
  | .battleBox b => b.lines port
  | .barcode b => b.lines port now

/-- The OUT pins change from `old` to `new`. -/
def drive (d : Plug) (old new : UInt8) (now : Nat) : Plug :=
  match d with
  | .buttons b => .buttons (b.drive old new)
  | .gun g => .gun (g.drive old new)
  | .paddle p => .paddle (p.drive old new now)
  | .mouse m => .mouse (m.drive old new)
  | .keyboard k => .keyboard (k.drive old new)
  | .piano k => .piano (k.drive old new)
  | .tablet t => .tablet (t.drive old new)
  | .turboFile f => .turboFile (f.drive old new)
  | .battleBox b => .battleBox (b.drive old new)
  | .empty | .barcode _ => d

/-- A read of one register ends. -/
def clock (d : Plug) (socket port : Nat) (pins : UInt8) (now : Nat) : Plug :=
  match d with
  | .buttons b => .buttons (b.clock port pins)
  | .gun g => .gun (g.clock port pins)
  | .paddle p => if port == Paddle.knobPort socket then .paddle (p.clock pins now) else d
  | .mouse m => if port == socket &&& 1 then .mouse (m.clock pins) else d
  | .piano k => .piano (k.clock port)
  | .battleBox b => .battleBox (b.clock port pins)
  | .empty | .keyboard _ | .tablet _ | .turboFile _ | .barcode _ => d

private def release (d : Plug) : Plug :=
  match d with
  | .buttons b => .buttons { b with held := 0 }
  | .gun g => .gun { g.restart with aim := none, trigger := false, serial.held := 0 }
  | .paddle p => .paddle { p with fire := false }
  | .mouse m => .mouse { m with leftButton := false, rightButton := false }
  | .keyboard k => .keyboard { k with held := 0 }
  | .piano k => .piano { k with held := 0 }
  | .tablet t => .tablet { t with touch := false, click := false }
  | .empty | .turboFile _ | .battleBox _ | .barcode _ => d

/-- Take the input of the next picture. -/
def press (d : Plug) (input : Input) (now : Nat) : Except String Plug :=
  match d, input with
  | d, .idle => return d.release
  | .buttons b, .buttons held =>
    if held.toNat < 2 ^ b.table.names.length then return .buttons { b with held }
    else throw s!"the device has only {b.table.names.length} buttons"
  | .gun g, .gun aim trigger held =>
    if aim.any (·.2 ≥ 240) then throw "the gun aims below the picture"
    else if g.kind != .hyperShot && held != 0 then throw "only the Hyper Shot has other buttons"
    else
      let held := if g.kind == .vs then (if trigger then 1 else 0) else held.toUInt32
      return .gun { g.restart with trigger, aim := aim.map fun (x, y) ↦ (x.toNat, y.toNat), serial.held := held }
  | .paddle p, .knob position fire =>
    if position < 512 then return .paddle { p with position := position.toNat, fire }
    else throw "a knob counts to 511"
  | .mouse m, .motion right down a b => return .mouse (m.move right.toInt down.toInt a b)
  | .keyboard k, .keys held =>
    if held < 2 ^ 72 then return .keyboard { k with held } else throw "a keyboard has 72 keys"
  | .piano k, .keys held =>
    if held < 2 ^ 36 then return .piano { k with held } else throw "the piano has 36 keys"
  | .tablet t, .stylus x y touch click => return .tablet { t with x, y, touch, click }
  | .barcode _, .barcode text =>
    if text.size == 20 then return .barcode { text, start := now } else throw "a barcode has 20 characters"
  | _, _ => throw "the input does not fit the device"

end Plug
end Ports

/-- Everything that is plugged in, and the OUT pins. -/
structure Ports where
  sockets : Array Ports.Plug := #[]
  /-- The last write to $4016. -/
  written : UInt8 := 0
  /-- What the devices see. It follows a write on the next get-to-put edge. -/
  pins : UInt8 := 0
  deriving Inhabited

namespace Ports

/-- Plug in one device for each socket. Missing ones stay empty. -/
def connect (devices : List Device) : Except String Ports := do
  let devices := devices ++ .replicate (4 - devices.length) .empty
  unless devices.length == 4 do throw "the console has four sockets"
  for (d, i) in devices.zipIdx do
    unless d.sockets.contains i do throw s!"socket {i} cannot hold {repr d}"
  for i in [0, 2] do
    unless devices[i]!.leavesRoom i devices[i + 1]! do
      throw s!"{repr devices[i]!} leaves no room for {repr devices[i + 1]!}"
  return { sockets := (devices.map Plug.new).toArray }

def press (p : Ports) (inputs : List Input) (now : Nat) : Except String Ports := do
  let sockets ← p.sockets.zipIdx.mapM fun (d, i) ↦ d.press (inputs.getD i .idle) now
  return { p with sockets }

/-- What the CPU reads on D0 to D4 of $4016, which is port 0, or of $4017. -/
def lines (p : Ports) (port now : Nat) (lit : Nat → Bool) : UInt8 :=
  p.sockets.zipIdx.foldl (init := 0) fun sum (d, i) ↦ sum ||| d.lines i port p.pins now (lit i)

def clock (p : Ports) (port now : Nat) : Ports :=
  { p with sockets := p.sockets.mapIdx fun i d ↦ d.clock i port p.pins now }

/-- The lines of the port at $4026 of a UM6578 that a device pulls low. The gun of City
Patrolman says on line 4 that it has a report. -/
def pullsLow (p : Ports) : UInt8 :=
  if p.sockets.any fun | .gun g => g.kind == .patrolman | _ => false then 0x10 else 0

/-- Bring the last write to the devices. -/
def settle (p : Ports) (now : Nat) : Ports :=
  if p.written == p.pins then p else
  { p with pins := p.written, sockets := p.sockets.map (·.drive p.pins p.written now) }

/-- The sensor of each socket, or nothing without a gun. -/
def sensors (p : Ports) (before : Array Sensor) : Array Sensor :=
  let aims := p.sockets.map fun | .gun g => some g.aim | _ => none
  if aims.all (·.isNone) then #[] else
  aims.mapIdx fun i aim ↦ { before.getD i {} with aim := aim.getD none }

/-- The devices that the NES 2.0 header names in byte 15, or none if it names
nothing that we know. The caller may choose others.

A Zapper sits in port 2. `$2A` is a multicart, for which the page advises a Zapper
beside two pads. `$11` leaves out the tape recorder. `$31` has the usual pads, with
other buttons under the thumbs. `$50` answers on `$4016`, where Operation Wolf
looks for it, although the page's table of pins names `$4017`. `$2F` is a console with
no other controller, and a pad would answer on the gun's line.
https://www.nesdev.org/wiki/NES_2.0#Default_Expansion_Device -/
def suggested (device : UInt8) : Option (List Device) :=
  let beside := fun (d : Device) ↦ some [.pad, .pad, d]
  match device.toNat with
  | 0x01 | 0x04 | 0x05 | 0x1d | 0x1f | 0x2e | 0x31 => some [.pad, .pad]
  | 0x02 | 0x1c => some [.fourScore]
  | 0x03 => some [.pad, .pad, .pad, .pad]
  | 0x06 => some [.fourScore, .empty, .horiHub]
  | 0x07 => some [.vsZapper, .pad]
  | 0x08 => some [.pad, .zapper]
  | 0x09 => some [.zapper, .zapper]
  | 0x0a => beside .bandaiHyperShot
  | 0x0b | 0x0c => some [.pad, .powerPad]
  | 0x0d | 0x0e | 0x1a => beside .familyTrainer
  | 0x0f => some [.pad, .paddle]
  | 0x10 => beside .paddle
  | 0x11 => some [.pad, .pad, .paddle, .paddle]
  | 0x12 => beside .konamiHyperShot
  | 0x13 => beside .pachinko
  | 0x14 => beside .excitingBoxing
  | 0x15 => beside .mahjong
  | 0x16 => beside .partyTap
  | 0x17 => beside .tablet
  | 0x18 => beside .barcode
  | 0x1b => beside .topRider
  | 0x1e => beside .piano
  | 0x20 | 0x23 => beside .keyboard
  | 0x21 => beside .turboFile
  | 0x22 => beside .battleBox
  | 0x26 => beside .suborKeyboard
  | 0x28 => some [.suborMouse, .pad, .suborKeyboard]
  | 0x29 => some [.mouse, .pad]
  | 0x2a => beside .zapper
  | 0x2b => some [.snesPad, .snesPad]
  | 0x2f => some [.empty, .empty, .patrolmanGun]
  | 0x36 => some [.pad, .suborMouse, .suborKeyboard]
  | 0x37 => some [.portTest]
  | 0x3b => beside .networkPad
  | 0x48 => some [.pad, .mouse]
  | 0x49 => some [.zapper, .pad]
  | 0x4a => beside .paddlePrototype
  | 0x50 => beside .horiTrack
  | _ => none

/-- Byte 15 of an NES 2.0 image, or 0. -/
def headerDevice (image : ByteArray) : UInt8 :=
  if image.size ≥ 16 && image[7]! &&& 12 == 8 then image[15]! &&& 0x7f else 0

end Ports
end Lemurs.NES
