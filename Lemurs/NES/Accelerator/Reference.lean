import Lemurs.NES.BenchAudio
import Lemurs.NES.FCEUX

/-! The reference console as a worker for the differential fuzzer in
    crates/accelerator/examples/engine-fuzz. It plays the same cartridges as
    the Rust engines and reports every field of their frame contract. -/
namespace Lemurs.NES.Accelerator.Reference

private def exact (h : IO.FS.Stream) (n : Nat) : IO ByteArray := do
  let mut buf := ByteArray.emptyWithCapacity n
  while buf.size < n do
    let chunk ← h.read (n - buf.size).toUSize
    if chunk.isEmpty then throw <| IO.userError s!"truncated request: {buf.size}/{n} bytes"
    buf := buf ++ chunk
  return buf

private def word (out : ByteArray) (n bytes : Nat) : ByteArray := Id.run do
  let mut out := out
  for i in [:bytes] do out := out.push (n >>> (8 * i)).toUInt8
  return out

private def field (out data : ByteArray) : ByteArray := word out data.size 4 ++ data

/-- Keep the requested rows. Equal bounds keep none. -/
private def crop (state : Console.State) (first stop : Nat) : Console.State :=
  let blank : ByteArray := ⟨Array.replicate ((stop - first) * 256) 0⟩
  let pixels := { state.bus.ppu.pixels with firstRow := first, framebuffer := blank, emphasis := blank }
  { state with bus.ppu.pixels := pixels }

/-- A few bytes of each bank through the CPU's current map, as in engines.rs. -/
private def view (s : Console.State) : ByteArray := Id.run do
  let mut out := .empty
  for addr in [0x6000:0x10000:0x3fd] do
    out := out.push (Cartridge.cpuRead s.bus.ppu.cart addr s.bus.openBus)
  return out

/-- Clock, beam and registers, then seven sized fields. They hold RAM, cartridge
    RAM, the view, colors, emphasis, PCM and an error message. Words are little
    endian. -/
private def report (s : Console.State) (pcm : ByteArray) (error : Option String) : ByteArray :=
  let p := s.bus.ppu
  let out := word .empty s.bus.cycles 8
  let out := word (word (word out p.scanline 2) p.dot 2) s.cpu.pc 2
  let out := [s.cpu.a, s.cpu.x, s.cpu.y, s.cpu.sp, s.cpu.p].foldl (word · · 1) out
  [s.bus.ram, p.cart.wram, view s, p.pixels.framebuffer, p.pixels.emphasis, pcm,
    (error.getD "").toUTF8].foldl field out

/-- Zero keeps the revision that the header implies. -/
private def withChip (board : Cartridge.State) : UInt8 → Cartridge.State
  | 1 => { board with chip := .sharpBC }
  | 2 => { board with chip := .sharpA }
  | 3 => { board with chip := .necBC }
  | 4 => { board with chip := .necA }
  | _ => board

/-- Requests start with a tag. 0 quits. 1 boots a cartridge, given its chip, the
    second pad and the sized image. 2 and 3 play one picture, given its rows and
    both pads. 2 presses reset first, so the dots that pass during the reset
    belong to that picture. -/
partial def serve (input output : IO.FS.Stream) (state : Console.State) : IO Unit := do
  let tag := (← exact input 1)[0]!
  match tag.toNat with
  | 0 => return
  | 1 =>
    let setup ← exact input 6
    let rom ← exact input <| (setup.data.drop 2).foldr (fun b n ↦ n * 256 + b.toNat) 0
    let board ← IO.ofExcept (Cartridge.parseWith .compatibility rom)
    let profile := { FCEUX.profile with pad2Connected := setup[1]! != 0 }
    serve input output (Console.powerWith (withChip board setup[0]!) profile false)
  | 2 | 3 =>
    let request ← exact input 4
    let state := crop state request[0]!.toNat request[1]!.toNat
    let state := if tag == 2 then Console.softReset state else state
    let (state, pcm, error) := BenchAudio.observeFrame state request[2]! request[3]!
    output.write (report state pcm error)
    output.flush
    serve input output state
  | other => throw <| IO.userError s!"unknown request {other}"

end Lemurs.NES.Accelerator.Reference

open Lemurs.NES in
def main : IO Unit := do
  Accelerator.Reference.serve (← IO.getStdin) (← IO.getStdout) (FCEUX.power {})
