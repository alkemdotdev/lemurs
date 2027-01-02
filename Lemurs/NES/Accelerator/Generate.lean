import Lemurs.NES.Accelerator.Apu
import Lemurs.NES.Accelerator.Cpu
import Lemurs.NES.Accelerator.Ppu
import Lemurs.NES.FCEUX

/-! Lower the bounded parts of the reference machine into the Rust build
    directory. No cartridge data or movie contributes to generated code. -/
namespace Lemurs.NES.Accelerator

private def boot : String :=
  let bytes := (List.finRange 2048).map (fun i ↦ toString (FCEUX.profile.ram i))
  s!"const BOOT_DOT: u16 = {FCEUX.profile.dot.val};\n" ++
  s!"const GET_FIRST: bool = {FCEUX.profile.getFirst};\n" ++
    "const RAM: [u8; 2048] = [" ++ String.intercalate ", " bytes ++ "];\n"

def generate (dir : System.FilePath) : IO Unit := do
  for (name, src) in [("cpu", cpuRust), ("calm", calmRust), ("apu", apuRust),
                      ("ppu", ppuRust), ("boot", boot)] do
    IO.FS.writeFile (dir / (name ++ "_generated.rs")) src

end Lemurs.NES.Accelerator

def main (args : List String) : IO Unit := do
  let [dir] := args | throw (IO.userError "usage: nes-codegen OUTPUT_DIRECTORY")
  Lemurs.NES.Accelerator.generate dir
