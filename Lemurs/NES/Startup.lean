import Lemurs.NES.Region

/-!
# What the power switch and the reset button do

A front-loading NES resets its CPU and its PPU together. The PPU then ignores
$2000, $2001, $2005 and $2006 for most of a picture. A Famicom starts its PPU
about one picture before the CPU, and its reset button reaches only the CPU.
Magic John and The Lord of King write $2000 early and depend on that.

No header says which one a game expects, so the usual console of a region is only a
default. `Startup::suggested` in the accelerator finds programs that need the other
one. It looks for a write that the blocked registers lost.

https://www.nesdev.org/wiki/PPU_power_up_state#Famicom
-/
namespace Lemurs.NES

inductive Startup where
  /-- The registers stay blocked until the first pre-render line. -/
  | nes001
  /-- The registers work from the first CPU cycle, and a reset leaves the PPU alone.
      Nobody has measured how far ahead the PPU is. This model starts the CPU at the
      top of a picture, like an NES-001. -/
  | famicom
  deriving Inhabited, BEq, DecidableEq, Repr

namespace Startup

def all : List Startup := [.nes001, .famicom]

def name : Startup → String
  | .nes001 => "nes001"
  | .famicom => "famicom"

def parse (text : String) : Except String Startup :=
  match all.find? (·.name == text) with
  | some startup => .ok startup
  | none => .error s!"unknown startup '{text}', expected nes001 or famicom"

/-- The usual console of a region. Nobody documents this for the Dendy. It is inferred
    from eight Chinese images for it that enable the NMI once within the first 27,000
    CPU cycles and hang if the PPU ignores that. -/
def ofRegion : Region → Startup
  | .dendy => .famicom
  | _ => .nes001

end Startup
end Lemurs.NES
