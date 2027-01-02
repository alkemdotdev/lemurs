import Lemurs.NES.Accelerator.Apu
import Lemurs.NES.Accelerator.Boards
import Lemurs.NES.Accelerator.Cpu
import Lemurs.NES.Accelerator.Loader
import Lemurs.NES.Accelerator.Microcontroller
import Lemurs.NES.Accelerator.Ports
import Lemurs.NES.Accelerator.Ppu
import Lemurs.NES.Accelerator.Sound
import Lemurs.NES.FCEUX

/-! Lower the bounded parts of the reference machine into the Rust build
    directory. No cartridge data or movie contributes to generated code. -/
namespace Lemurs.NES.Accelerator

private def boot : String :=
  let bytes := (List.finRange 2048).map (fun i ↦ toString (FCEUX.profile.ram i))
  s!"const BOOT_DOT: u8 = {FCEUX.profile.dot.val};\n" ++
  s!"const GET_FIRST: bool = {FCEUX.profile.getFirst};\n" ++
    "const RAM: [u8; 2048] = [" ++ String.intercalate ", " bytes ++ "];\n"

/-- The sources. The tests also need boards that nobody built and the random accesses
that they repeat. -/
def generate (dir : System.FilePath) (withVectors : Bool) : IO Unit := do
  if withVectors then
    let synthetic ← Synthetic.chosen
    IO.FS.writeFile (dir / "synthetic_generated.rs") (Boards.syntheticRust synthetic)
    IO.FS.writeBinFile (dir / "board_vectors.bin") (Boards.vectors synthetic)
    IO.FS.writeBinFile (dir / "sound_vectors.bin") Sound.vectors
    IO.FS.writeBinFile (dir / "microcontroller_vectors.bin") Microcontroller.vectors
    IO.FS.writeBinFile (dir / "port_vectors.bin") Ports.vectors
    IO.FS.writeBinFile (dir / "loader_vectors.bin") Loader.vectors
  for (name, src) in [("cpu", cpuRust), ("calm", calmRust), ("apu", apuRust),
                      ("ppu", ppuRust), ("boards", Boards.boardsRust), ("sound", Sound.soundRust),
                      ("ports", Ports.portsRust), ("boot", boot)] do
    IO.FS.writeFile (dir / (name ++ "_generated.rs")) src

end Lemurs.NES.Accelerator

def main (args : List String) : IO Unit := do
  match args with
  | [dir] => Lemurs.NES.Accelerator.generate dir false
  | ["--vectors", dir] => Lemurs.NES.Accelerator.generate dir true
  | _ => throw (IO.userError "usage: nes-codegen [--vectors] OUTPUT_DIRECTORY")
