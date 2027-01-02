import Lemurs.NES.FCEUX
import Lemurs.NES.FrameEnd

/-! Print one digest per picture for a directory of synthetic cartridges. Each
    `name.nes` may come with a `name.script`. A script lists one picture per line as
    `pad1 pad2` in decimal, and what else happens before that picture. `r` presses
    reset. `s2` puts side 2 of a disk in the drive and `s0` ejects it. On a Vs. System
    `d3` turns DIP switches 1 and 2 on, and `p36` sets the lines of the coin slots
    (32 and 64) and of the service button (4). A disk is a `name.fds` with the 8 KiB
    BIOS of the test next to it in `name.bios`.

    The first line may be `ports` and four places in `Ports.Device.all`. Each later
    line then starts with the six `Input.words` of every socket instead of the pads. -/
namespace Lemurs.NES.Litmus

/-- FNV-1a over bytes, the same constants as the Rust runner. -/
private def digest (b : ByteArray) : UInt64 := Id.run do
  let mut h : UInt64 := 0xcbf29ce484222325
  for x in b do h := (h ^^^ x.toUInt64) * 0x100000001b3
  return h

private structure Picture where
  one : UInt8 := 0
  two : UInt8 := 0
  inputs : List Ports.Input := []
  events : List (Char × Nat) := []

private structure Script where
  devices : Option (List Ports.Device) := none
  pictures : Array Picture := #[]

private def script (text : String) : Except String Script :=
  (text.splitOn "\n").foldlM (init := {}) fun script line ↦ do
    let words := (line.splitOn " ").filter (· ≠ "")
    let numbers := ((words.takeWhile (·.isNat)).map String.toNat!).toArray
    let events := (words.drop numbers.size).map fun s ↦ (s.front, (s.drop 1).toNat?.getD 0)
    if let "ports" :: devices := words then
      return { script with devices := some (devices.map fun d ↦ Ports.Device.all[d.toNat!]!) }
    else if numbers.size == 24 then
      let inputs ← (List.range 4).mapM fun i ↦
        Ports.Input.ofWords ((numbers.extract (6 * i) (6 * i + 6)).map (·.toUInt32))
      return { script with pictures := script.pictures.push { inputs, events } }
    else if numbers.size == 2 then
      let (one, two) := (numbers[0]!.toUInt8, numbers[1]!.toUInt8)
      return { script with pictures := script.pictures.push { one, two, events } }
    else return script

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
  let script ← if ← plan.pathExists then IO.ofExcept (script (← IO.FS.readFile plan))
    else pure { pictures := .replicate 4 {} }
  let board ← if path.extension == some "fds" then do
      let bios ← IO.FS.readBinFile (path.withExtension "bios")
      IO.ofExcept (Cartridge.parseDisk bios rom)
    else IO.ofExcept (Cartridge.parseWith .compatibility rom)
  let mut state := FCEUX.power board
  if let some devices := script.devices then state ← IO.ofExcept (Console.connect state devices)
  let mut n := 0
  for p in script.pictures do
    n := n + 1
    state ← IO.ofExcept (p.events.foldlM happen state)
    if script.devices.isSome then state ← IO.ofExcept (Console.press state p.inputs)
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
