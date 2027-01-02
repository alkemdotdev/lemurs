/-!
# Which console an image asks for

Byte 7 of an NES 2.0 header can name an extended console, and byte 13 then says which
one. Most of them are famiclones with registers, colors or memory of their own.
https://www.nesdev.org/wiki/NES_2.0#Extended_Console_Type
-/
namespace Lemurs.NES

inductive ConsoleKind where
  | standard
  /-- A famiclone whose CPU keeps the decimal mode. -/
  | decimal
  | vt01 | vt02 | vt03
  /-- UMC's UM6578 and the UM6576, its predecessor. See `Um6578.lean`. -/
  | um6578
  deriving Inhabited, BEq, DecidableEq, Repr

namespace ConsoleKind

def all : List ConsoleKind := [.standard, .decimal, .vt01, .vt02, .vt03, .um6578]

/-- The number that the Rust engines use. -/
def code : ConsoleKind → Nat
  | .standard => 0 | .decimal => 1 | .vt01 => 2 | .vt02 => 3 | .vt03 => 4 | .um6578 => 5

/-- The console behind the low half of byte 13. -/
def ofHeader : Nat → Option ConsoleKind
  | 3 => some .decimal
  | 5 => some .vt01 | 6 => some .vt02 | 7 => some .vt03
  | 11 => some .um6578
  | _ => none

/-- What a console has that an NES lacks. -/
structure Features where
  /-- It has a bus of its own, so the chips run in step on a path of their own. -/
  ownBus : Bool := false
  /-- The engines play it. -/
  supported : Bool := true
  deriving Repr

/-- The one place that says what each console has. -/
def features : ConsoleKind → Features
  | .standard => {}
  | .um6578 => { ownBus := true }
  | _ => { supported := false }

/-- The pages of these numbers describe one console only, whatever byte 13 says. Nothing
else can run their programs.
https://www.nesdev.org/wiki/NES_2.0_Mapper_405, and also 600, 601 and 602. -/
def ofMapper : Nat → Option ConsoleKind
  | 405 | 600 | 601 | 602 => some .um6578
  | _ => none

#guard all.zipIdx.all fun (k, i) ↦ k.code == i
#guard (List.range 16).filterMap ofHeader == [.decimal, .vt01, .vt02, .vt03, .um6578]

end ConsoleKind
end Lemurs.NES
