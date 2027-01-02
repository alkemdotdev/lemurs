/-!
# One picture of input

Every device gets one typed value for each picture. A value that does not fit the
device is an error.
-/
namespace Lemurs.NES.Ports

inductive Input where
  /-- Hands off. Buttons are up, nothing moves, a knob stays and a gun points away. -/
  | idle
  /-- Bit `i` is the button that `Table.names` lists at `i`. -/
  | buttons (held : UInt32)
  /-- Bit `8 * row + 4 * column + line - 1` of a keyboard, or key number minus 1 on
  the Doremikko piano. -/
  | keys (held : Nat)
  /-- The pixel behind the sight. `trigger` is the level of the wire: a Zapper pulses
  it when the player pulls through, a Hyper Shot holds it. -/
  | gun (aim : Option (UInt8 × UInt8)) (trigger : Bool) (buttons : UInt8)
  /-- The 9-bit count that the controller would measure, higher to the right. -/
  | knob (position : UInt16) (fire : Bool)
  /-- Steps to the right and down during this picture. -/
  | motion (right down : Int8) (leftButton rightButton : Bool)
  /-- Tablet coordinates as the games receive them. -/
  | stylus (x y : UInt8) (touch click : Bool)
  /-- Twenty characters that the Barcode Battler starts to send in this picture. -/
  | barcode (text : ByteArray)
  deriving Inhabited, BEq

namespace Input

private def flag (b : Bool) (bit : UInt32) : UInt32 := if b then 1 <<< bit else 0

/-- Six words for traces and for the comparison with Rust. -/
def words : Input → Array UInt32
  | .idle => #[0, 0, 0, 0, 0, 0]
  | .buttons held => #[1, held, 0, 0, 0, 0]
  | .keys held => #[2, held.toUInt32, (held >>> 32).toUInt32, (held >>> 64).toUInt32, (held >>> 96).toUInt32, 0]
  | .gun aim trigger held =>
    let (x, y) := aim.getD (0, 0)
    #[3, x.toUInt32 ||| (y.toUInt32 <<< 8) ||| flag aim.isSome 16 ||| flag trigger 17 |||
      (held.toUInt32 <<< 24), 0, 0, 0, 0]
  | .knob position fire => #[4, position.toUInt32 ||| flag fire 16, 0, 0, 0, 0]
  | .motion right down a b =>
    #[5, right.toUInt8.toUInt32 ||| (down.toUInt8.toUInt32 <<< 8) ||| flag a 16 ||| flag b 17, 0, 0, 0, 0]
  | .stylus x y touch click =>
    #[6, x.toUInt32 ||| (y.toUInt32 <<< 8) ||| flag touch 16 ||| flag click 17, 0, 0, 0, 0]
  | .barcode text => #[(7 : UInt32)] ++ (Array.range 5).map fun i ↦
      (List.range 4).foldl (fun n j ↦ n ||| ((text[4 * i + j]!).toUInt32 <<< (8 * j).toUInt32)) 0

def ofWords (w : Array UInt32) : Except String Input := do
  let a := w[1]!
  let set := fun (bit : UInt32) ↦ (a >>> bit) &&& 1 != 0
  let byte := fun (shift : UInt32) ↦ (a >>> shift).toUInt8
  match w[0]!.toNat with
  | 0 => return .idle
  | 1 => return .buttons a
  | 2 => return .keys ((List.range 4).foldl (fun n i ↦ n ||| (w[i + 1]!.toNat <<< (32 * i))) 0)
  | 3 => return .gun (if set 16 then some (byte 0, byte 8) else none) (set 17) (byte 24)
  | 4 => return .knob a.toUInt16 (set 16)
  | 5 => return .motion (byte 0).toInt8 (byte 8).toInt8 (set 16) (set 17)
  | 6 => return .stylus (byte 0) (byte 8) (set 16) (set 17)
  | 7 => return .barcode ⟨(Array.range 20).map fun i ↦ (w[1 + i / 4]! >>> (8 * (i % 4)).toUInt32).toUInt8⟩
  | n => throw s!"unknown input kind {n}"

end Input
end Lemurs.NES.Ports
