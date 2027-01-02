import Lemurs.NES.Accelerator.Synthetic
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

/-- Keep the requested rows. Equal bounds keep none. A transfer of a UM6578 can end a few
rows into the next picture, so copy those that the beam has drawn. -/
private def crop (state : Console.State) (first stop : Nat) : Console.State := Id.run do
  let old := state.bus.ppu
  let mut ppu := PPU.selectRows old first stop
  if old.cart.console == .um6578 && old.scanline < 240 then
    let from_ := max first old.pixels.firstRow
    let end_ := min (min stop (old.scanline + 1)) (old.pixels.firstRow + old.pixels.framebuffer.size / 256)
    let take := fun (kept new : ByteArray) ↦
      kept.copySlice ((from_ - old.pixels.firstRow) * 256) new ((from_ - first) * 256)
        ((end_ - from_) * 256)
    ppu := { ppu with
      pixels.framebuffer := take old.pixels.framebuffer ppu.pixels.framebuffer
      pixels.emphasis := take old.pixels.emphasis ppu.pixels.emphasis }
  return { state with bus.ppu := ppu }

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
  | 1 => Cartridge.withChip board .sharpBC
  | 2 => Cartridge.withChip board .sharpA
  | 3 => Cartridge.withChip board .necBC
  | 4 => Cartridge.withChip board .necA
  | 5 => Cartridge.withChip board .mcAcc
  | _ => board

/-- One picture without sound. The sampler repeats each DMA stall from the
    cartridge alone, so it refuses samples from an open bus or a register. -/
private def quietFrame (s : Console.State) (pad1 pad2 : UInt8) :
    Console.State × ByteArray × Option String := Id.run do
  let completed := fun (p : PPU.State) ↦ p.frame + (if p.scanline >= 240 then 1 else 0)
  let start := completed s.bus.ppu
  let mut current := { s with bus := { s.bus with pad1, pad2 } }
  -- An instruction takes at least two cycles and a picture at most 35,464.
  for _ in [:18000] do
    current := Console.step current
    if current.jammed then
      return (current, .empty, some s!"CPU jam after {current.bus.cycles} cycles")
    if current.bus.fault then return (current, .empty, some "DMA failed to finish")
    if completed current.bus.ppu != start then return (current, .empty, none)
  return (current, .empty, some "no frame boundary within 18000 instructions")

/-- Requests start with a tag. 0 quits. 1 boots a cartridge, given its chip, the
    ports, whether to produce sound and the sized image. Bit 0 of the ports connects
    the second pad. Bits 1 and 2 choose the startup of an NES-001, a Famicom or a clone,
    and the bits above them one of six clock phases. 2 and 3 play one picture, given its rows and both pads. 2 presses reset first, so the dots
    that pass during the reset belong to that picture. -/
partial def serve (synthetic : List Boards.Entry) (input output : IO.FS.Stream)
    (state : Console.State) (sound : Bool) : IO Unit := do
  let tag := (← exact input 1)[0]!
  match tag.toNat with
  | 0 => return
  | 1 =>
    let setup ← exact input 7
    let rom ← exact input <| (setup.data.drop 3).foldr (fun b n ↦ n * 256 + b.toNat) 0
    let startup : Option Startup := match (setup[1]! >>> 1 &&& 3).toNat with
      | 1 => some .nes001
      | 2 => some .famicom
      | 3 => some .clone
      | _ => none
    let board ← IO.ofExcept (Synthetic.parse synthetic rom startup)
    let profile := { FCEUX.profile with pad2Connected := setup[1]! &&& 1 != 0 }
    let profile := match (setup[1]! >>> 3).toNat with
      | 0 => profile
      | n + 1 => { profile with dot := .ofNat 3 n, getFirst := n ≥ 3 }
    serve synthetic input output (Console.powerWith (withChip board setup[0]!) profile false)
      (setup[2]! != 0)
  | 2 | 3 =>
    let request ← exact input 4
    let state := crop state request[0]!.toNat request[1]!.toNat
    let state := if tag == 2 then Console.softReset state else state
    let play := if sound then BenchAudio.observeFrame else quietFrame
    let (state, pcm, error) := play state request[2]! request[3]!
    output.write (report state pcm error)
    output.flush
    serve synthetic input output state sound
  | other => throw <| IO.userError s!"unknown request {other}"

end Lemurs.NES.Accelerator.Reference

open Lemurs.NES in
def main : IO Unit := do
  let synthetic ← Accelerator.Synthetic.chosen
  Accelerator.Reference.serve synthetic (← IO.getStdin) (← IO.getStdout) (FCEUX.power {}) false
