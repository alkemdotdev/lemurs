import Lemurs.NES.Region

/-!
# What the power switch and the reset button do

A front-loading NES resets its CPU and its PPU together. The PPU then ignores
$2000, $2001, $2005 and $2006 for most of a picture. A Famicom starts its PPU
about one picture before the CPU, and its reset button reaches only the CPU.
Magic John and The Lord of King write $2000 early and depend on that.

Some clones also power on with the frame interrupt of the sound chip masked. A genuine
chip raises it from the first picture on. A few pirate games enable interrupts without
masking it and never acknowledge it, so a genuine console only runs their handler.

No header says which one a game expects, so the usual console of a region is only a
default. `Startup::suggested` in the accelerator finds programs that need another one.
It looks for a write that the blocked registers lost, at power-on or after a reset, and for
a frame interrupt that nobody acknowledges.

* https://www.nesdev.org/wiki/PPU_power_up_state#Famicom
* https://www.nesdev.org/wiki/NES_2.0_Mapper_263, where several versions of a pirate
  game "fail to disable the frame IRQ"
* https://www.nesdev.org/wiki/NES_2.0_Mapper_269, a game that runs properly on its own
  clone and freezes with the interrupt of a normal NES
-/
namespace Lemurs.NES

inductive Startup where
  /-- The registers stay blocked until the first pre-render line. -/
  | nes001
  /-- The registers work from the first CPU cycle, and a reset leaves the PPU alone.
      Nobody has measured how far ahead the PPU is. This model starts the CPU at the
      top of a picture, like an NES-001. -/
  | famicom
  /-- A Famicom whose frame interrupt stays masked until a program writes $4017. The
      games above show that such clones exist. Which chips they are is not documented. -/
  | clone
  deriving Inhabited, BEq, DecidableEq, Repr

namespace Startup

def all : List Startup := [.nes001, .famicom, .clone]

def name : Startup → String
  | .nes001 => "nes001"
  | .famicom => "famicom"
  | .clone => "clone"

def parse (text : String) : Except String Startup :=
  match all.find? (·.name == text) with
  | some startup => .ok startup
  | none => .error s!"unknown startup '{text}', expected nes001, famicom or clone"

/-- The usual console of a region. Nobody documents this for the Dendy. It is inferred
    from eight Chinese images for it that enable the NMI once within the first 27,000
    CPU cycles and hang if the PPU ignores that. -/
def ofRegion : Region → Startup
  | .dendy => .famicom
  | _ => .nes001

end Startup
end Lemurs.NES
