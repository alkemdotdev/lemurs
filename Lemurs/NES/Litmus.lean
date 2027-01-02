import Lemurs.NES.FCEUX
import Lemurs.NES.FrameEnd

/-! Print one digest per picture for a directory of synthetic cartridges. Each
    `name.nes` may come with a `name.script`. A script lists one picture per line as
    `pad1 pad2` in decimal, followed by `r` to press reset before that picture. -/
namespace Lemurs.NES.Litmus

/-- FNV-1a over bytes, the same constants as the Rust runner. -/
private def digest (b : ByteArray) : UInt64 := Id.run do
  let mut h : UInt64 := 0xcbf29ce484222325
  for x in b do h := (h ^^^ x.toUInt64) * 0x100000001b3
  return h

private structure Picture where
  one : UInt8
  two : UInt8
  reset : Bool

private def script (text : String) : Array Picture :=
  (text.splitOn "\n").foldl (init := #[]) fun rows line ↦
    match (line.splitOn " ").filter (· ≠ "") with
    | a :: b :: rest => rows.push ⟨a.toNat!.toUInt8, b.toNat!.toUInt8, rest == ["r"]⟩
    | _ => rows

private def run (path : System.FilePath) : IO Unit := do
  let name := path.fileStem.getD "?"
  let rom ← IO.FS.readBinFile path
  let plan := path.withExtension "script"
  let pictures ← if ← plan.pathExists then script <$> IO.FS.readFile plan
    else pure (Array.replicate 4 ⟨0, 0, false⟩)
  let board ← IO.ofExcept (Cartridge.parseWith .compatibility rom)
  let mut state := FCEUX.power board
  let mut n := 0
  for p in pictures do
    n := n + 1
    if p.reset then state := Console.softReset state
    match Console.runFrame state p.one p.two with
    | .error e =>
      IO.println s!"{name} {n} error {e}"
      return
    | .ok next =>
      state := next
      let r := FrameEnd.observe n state
      let bus := state.bus
      let planes := bus.ppu.pixels
      let numbers := [r.cycles, r.scanline, r.dot, r.pc, r.a, r.x, r.y, r.sp, r.p].map toString
      let digests := [bus.ram, bus.ppu.cart.wram, planes.framebuffer, planes.emphasis].map
        (toString ∘ digest)
      let fields := String.intercalate " " (numbers ++ digests)
      IO.println s!"{name} {n} {fields} {bus.ram[0]!}/{bus.ram[1]!}"

end Lemurs.NES.Litmus

def main (args : List String) : IO Unit := do
  for dir in args do
    let entries ← System.FilePath.readDir dir
    let roms := (entries.map (·.path)).filter (·.extension == some "nes")
    for rom in roms.qsort (·.toString < ·.toString) do Lemurs.NES.Litmus.run rom
