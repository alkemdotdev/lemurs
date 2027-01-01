import Lemurs.NES.Console

/-! Explicit NTSC FCEUX startup for movies beginning with a neutral power-on or reset row.
    See the source references in Playback.md. -/
namespace Lemurs.NES.FCEUX

/-- FCEUX alternates four clear and four set bytes at power-on. -/
def profile : Console.PowerOn :=
  { ram := fun i ↦ if i.val &&& 4 == 0 then 0 else 255
    getFirst := false }

def power (cart : Cartridge.State) : Console.State := Console.powerWith cart profile

/-- FCEUX holds the PPU inactive for two startup pictures. In this profile
    the first completed Lean picture corresponds to FCEUX movie row 2. -/
def movieRow (picture : Nat) : Nat := picture + 1

/-- No non-neutral input can disappear into the single startup interval. -/
def checkRows (rows : ByteArray) : Except String Unit := do
  unless rows.size ≥ 6 && rows.size % 3 == 0 do
    throw "expected at least two complete controller rows"
  unless rows[0]! ≤ 1 && rows[1]! == 0 && rows[2]! == 0 do
    throw "FM2 row 1: expected neutral pads and no command or reset"
  for i in [1:rows.size / 3] do
    unless rows[3*i]! == 0 do
      throw s!"FM2 row {i+1}: unexpected command {rows[3*i]!} after startup"

#guard (checkRows ⟨#[1,0,0,0,128,64]⟩).isOk
#guard !(checkRows ⟨#[1,0,1,0,0,0]⟩).isOk
#guard (checkRows ⟨#[0,0,0,0,0,0]⟩).isOk
#guard !(checkRows ⟨#[2,0,0,0,0,0]⟩).isOk
#guard !(checkRows ⟨#[1,0,0,1,0,0]⟩).isOk
#guard !(checkRows ⟨#[1,0,0,0,0]⟩).isOk
#guard (power {}).bus.ram.extract 0 9 == ⟨#[0,0,0,0,255,255,255,255,0]⟩
#guard (power {}).bus.cycles == 7 && (Console.power {}).bus.ram[4]! == 0

end Lemurs.NES.FCEUX
