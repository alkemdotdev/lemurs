import Lemurs.NES.Console

/-! Private pipe for the playback CLI. Parse every row before starting the machine.
    Each completed frame goes to the parent for hashing, never to a trace file. -/
namespace Lemurs.NES.Playback

inductive Command where
  | hold | reset | power
  deriving Inhabited, BEq

structure Frame where
  command : Command
  pad1 : UInt8
  pad2 : UInt8
  deriving Inhabited

/-- The parent sends exactly three bytes per frame, in NES button order. -/
def decode (bytes : ByteArray) (count : Nat) : Except String (Array Frame) := do
  if count == 0 || bytes.size != count * 3 then
    throw s!"expected {count} nonempty command/pad rows, got {bytes.size} bytes"
  let mut rows := #[]
  for i in [:count] do
    let command ← match bytes[3 * i]! with
      | 0 => pure Command.hold
      | 1 => pure Command.reset
      | 2 => pure Command.power
      | n => throw s!"frame {i + 1}: expected command 0, 1 or 2, got {n}"
    rows := rows.push ⟨command, bytes[3 * i + 1]!, bytes[3 * i + 2]!⟩
  return rows

#guard !(decode ⟨#[]⟩ 0).isOk
#guard !(decode ⟨#[0, 0]⟩ 1).isOk
#guard !(decode ⟨#[0, 0, 0, 0]⟩ 1).isOk
#guard !(decode ⟨#[0, 0, 0, 3, 1, 2]⟩ 2).isOk

/-- A power command clears the latch, but does not replace the physical PPU. -/
private def beforeFrame (board : Cartridge.State) (s : Console.State) : Command → Console.State
  | .hold => s
  | .reset => Console.softReset s
  | .power => { Console.power board with bus.ppu.retention := s.bus.ppu.retention }

#guard Id.run do
  let cold := Console.power {}
  let warm := { cold with bus.ppu.retention.d4 := 88956, bus.ppu.latch := 0x10 }
  let start := beforeFrame {} warm
  return (start .power).bus.ppu.latch == 0 &&
    [Command.hold, .reset, .power].all fun c => (start c).bus.ppu.retention.d4 == 88956

/-- Apply the command before the row. Power always starts with the original board. -/
def advance (board : Cartridge.State) (s : Console.State) (row : Frame) :
    Except String Console.State :=
  Console.runFrame (beforeFrame board s row.command) row.pad1 row.pad2

private def replay (out : IO.FS.Stream) (image : ByteArray) (rows : Array Frame) (region : Region) :
    IO Unit := do
  let board ← IO.ofExcept (Cartridge.parseWith .compatibility image (region := some region))
  let mut s := Console.power board
  for i in [:rows.size] do
    s ← IO.ofExcept ((advance board s rows[i]!).mapError fun e ↦ s!"frame {i + 1}: {e}")
    let p := s.bus.ppu
    unless s.bus.ram.size == 2048 && p.pixels.framebuffer.size == 61440 &&
        p.pixels.emphasis.size == 61440 do
      throw <| IO.userError s!"frame {i + 1}: incomplete RAM or video"
    -- Same five timing fields as the game-owned SMB1 opening comparison.
    let pc := s.cpu.pc.toUInt16.toBitVec.toHex
    out.putStrLn s!"{i + 1} {pc} {s.bus.cycles} {p.scanline} {p.dot}"
    out.write s.bus.ram
    out.write p.pixels.framebuffer
    out.write p.pixels.emphasis
  out.flush

/-- A recording names its region, not the image header. Without a name it is NTSC. -/
def serve (args : List String) : IO UInt32 := do
  try
    let "--pipe-v1" :: size :: count :: rest := args | throw <| IO.userError "use lemurs playback"
    let region ← match rest with
      | [] => pure .ntsc
      | [name] => IO.ofExcept (Region.parse name)
      | _ => throw <| IO.userError "use lemurs playback"
    let some n := size.toNat? | throw <| IO.userError "invalid image size"
    let some frames := count.toNat? | throw <| IO.userError "invalid frame count"
    let bytes ← (← IO.getStdin).readBinToEnd
    unless bytes.size == n + frames * 3 do throw <| IO.userError "wrong playback request length"
    let rows ← IO.ofExcept (decode (bytes.extract n bytes.size) frames)
    replay (← IO.getStdout) (bytes.extract 0 n) rows region
    return 0
  catch e =>
    match e with
    | .userError msg => IO.eprintln msg
    | _ => IO.eprintln "playback pipe failed"
    return 1

end Lemurs.NES.Playback

def main := Lemurs.NES.Playback.serve
