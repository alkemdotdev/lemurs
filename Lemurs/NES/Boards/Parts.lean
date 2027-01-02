import Lemurs.NES.Boards.Syntax
import Lemurs.NES.Boards.Parts.A12Counter
import Lemurs.NES.Boards.Parts.Eeprom
import Lemurs.NES.Boards.Parts.MMC5Sound
import Lemurs.NES.Boards.Parts.VRC6Sound
import Lemurs.NES.Boards.Parts.VRC7Sound
import Lemurs.NES.Boards.Parts.Namco163Sound
import Lemurs.NES.Boards.Parts.Sunsoft5BSound
import Lemurs.NES.Boards.Parts.FDSSound
import Lemurs.NES.Boards.Parts.PIC16C54
import Lemurs.NES.Um6578Types

/-! # The devices that a board can carry -/
namespace Lemurs.NES.Boards

/-- Every part exists in every state. A board only reaches those that it names. -/
structure Parts where
  a12 : A12Counter := {}
  eeprom : Eeprom := {}
  mmc5 : MMC5Sound := {}
  vrc6 : VRC6Sound := {}
  vrc7 : VRC7Sound := {}
  namco163 : Namco163Sound := {}
  sunsoft5B : Sunsoft5BSound := {}
  fds : FDSSound := {}
  pic : PIC16C54 := {}
  /-- The registers of a console in one chip. Only `Um6578.lean` touches them. They live
  here because a console copies its larger states on most dots. -/
  um6578 : Um6578.State := {}
  deriving Inhabited

namespace Parts

/-- Hand the extra ROM of the image to a part that holds it. -/
def install (p : Parts) (named : List Part) (rom : ByteArray) : Parts :=
  if named.contains .pic16c54 then { p with pic := .withProgram rom } else p

def send (p : Parts) (part : Part) (port value : UInt32) : Parts :=
  match part with
  | .a12Counter => { p with a12 := p.a12.send port value }
  | .eeprom => { p with eeprom := p.eeprom.send port value }
  | .mmc5Sound => { p with mmc5 := p.mmc5.send port value }
  | .vrc6Sound => { p with vrc6 := p.vrc6.send port value }
  | .vrc7Sound => { p with vrc7 := p.vrc7.send port value }
  | .namco163Sound => { p with namco163 := p.namco163.send port value }
  | .sunsoft5BSound => { p with sunsoft5B := p.sunsoft5B.send port value }
  | .fdsSound => { p with fds := p.fds.send port value }
  | .pic16c54 => { p with pic := p.pic.send port value }

def ask (p : Parts) (part : Part) (port : UInt32) : UInt32 :=
  match part with
  | .a12Counter => if p.a12.pending then 1 else 0
  | .eeprom => p.eeprom.ask port
  | .mmc5Sound => p.mmc5.ask port
  | .vrc6Sound => p.vrc6.ask port
  | .vrc7Sound => p.vrc7.ask port
  | .namco163Sound => p.namco163.ask port
  | .sunsoft5BSound => p.sunsoft5B.ask port
  | .fdsSound => p.fds.ask port
  | .pic16c54 => p.pic.ask port

private def tickOne (p : Parts) : Part → Parts
  | .a12Counter | .pic16c54 => p
  | .eeprom => { p with eeprom := p.eeprom.tick }
  | .mmc5Sound => { p with mmc5 := p.mmc5.tick }
  | .vrc6Sound => { p with vrc6 := p.vrc6.tick }
  | .vrc7Sound => { p with vrc7 := p.vrc7.tick }
  | .namco163Sound => { p with namco163 := p.namco163.tick }
  | .sunsoft5BSound => { p with sunsoft5B := p.sunsoft5B.tick }
  | .fdsSound => { p with fds := p.fds.tick }

/-- Advance the named parts by one CPU cycle. -/
def tick (p : Parts) (named : List Part) : Parts := named.foldl tickOne p

/-- What the sound chips add to the console's mixer. -/
def level (p : Parts) (named : List Part) : Int :=
  named.foldl (init := 0) fun sum part ↦ sum + match part with
    | .a12Counter | .eeprom | .pic16c54 => 0
    | .mmc5Sound => p.mmc5.level
    | .vrc6Sound => p.vrc6.level
    | .vrc7Sound => p.vrc7.level
    | .namco163Sound => p.namco163.level
    | .sunsoft5BSound => p.sunsoft5B.level
    | .fdsSound => p.fds.level

end Parts
end Lemurs.NES.Boards
