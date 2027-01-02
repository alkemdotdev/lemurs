import Lemurs.NES.FCEUX
import Lemurs.NES.FrameEnd

/-! Print one digest per picture for a directory of synthetic cartridges. Each
    `name.nes` may come with a `name.script`. A script lists one picture per line as
    `pad1 pad2` in decimal, and what else happens before that picture. `r` presses
    reset. `s2` puts side 2 of a disk in the drive and `s0` ejects it. On a Vs. System
    `d3` turns DIP switches 1 and 2 on, and `p36` sets the lines of the coin slots
    (32 and 64) and of the service button (4). A disk is a `name.fds` with the 8 KiB
    BIOS of the test next to it in `name.bios`. -/
namespace Lemurs.NES.Litmus

/-- FNV-1a over bytes, the same constants as the Rust runner. -/
private def digest (b : ByteArray) : UInt64 := Id.run do
  let mut h : UInt64 := 0xcbf29ce484222325
  for x in b do h := (h ^^^ x.toUInt64) * 0x100000001b3
  return h

private structure Picture where
  one : UInt8
  two : UInt8
  events : List (Char × Nat) := []

private def script (text : String) : Array Picture :=
  (text.splitOn "\n").foldl (init := #[]) fun rows line ↦
    match (line.splitOn " ").filter (· ≠ "") with
    | a :: b :: rest =>
      let events := rest.map fun s ↦ (s.front, (s.drop 1).toNat?.getD 0)
      rows.push ⟨a.toNat!.toUInt8, b.toNat!.toUInt8, events⟩
    | _ => rows

private def happen (s : Console.State) : Char × Nat → Except String Console.State
  | ('r', _) => .ok (Console.softReset s)
  | ('s', side) => Console.insertSide s side
  | ('d', switches) => .ok (Console.setSwitches s switches.toUInt8)
  | ('p', lines) => .ok { s with bus.panel := lines.toUInt8 }
  | (c, _) => .error s!"unknown event {c}"

private def run (path : System.FilePath) : IO Unit := do
  let name := path.fileStem.getD "?"
  let rom ← IO.FS.readBinFile path
  let plan := path.withExtension "script"
  let pictures ← if ← plan.pathExists then script <$> IO.FS.readFile plan
    else pure (Array.replicate 4 { one := 0, two := 0 })
  let board ← if path.extension == some "fds" then do
      let bios ← IO.FS.readBinFile (path.withExtension "bios")
      IO.ofExcept (Cartridge.parseDisk bios rom)
    else IO.ofExcept (Cartridge.parseWith .compatibility rom)
  let mut state := FCEUX.power board
  let mut n := 0
  for p in pictures do
    n := n + 1
    state ← IO.ofExcept (p.events.foldlM happen state)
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
  if Cartridge.hasDrive state.bus.ppu.cart then
    let disk ← IO.ofExcept (Cartridge.diskImage state.bus.ppu.cart)
    IO.println s!"{name} disk {digest disk}"

end Lemurs.NES.Litmus

def main (args : List String) : IO Unit := do
  for dir in args do
    let entries ← System.FilePath.readDir dir
    let roms := (entries.map (·.path)).filter fun p ↦ p.extension == some "nes" || p.extension == some "fds"
    for rom in roms.qsort (·.toString < ·.toString) do Lemurs.NES.Litmus.run rom
