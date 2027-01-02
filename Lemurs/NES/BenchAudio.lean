import Lemurs.NES.Console

/-! Play a console with its 48 kHz sampler on. The samples are the sum of the
    converters before any analog filter. They have no reconstruction filter and
    no DC removal. -/
namespace Lemurs.NES.BenchAudio

/-- Sample the same frame as `Console.runFrame` and keep the state after an
    error. The sound contains 16-bit mono PCM in little-endian byte order. -/
def observeFrame (s : Console.State) (pad1 pad2 : UInt8) :
    Console.State × ByteArray × Option String := Id.run do
  let completed := fun (p : PPU.State) => p.frame + (if p.scanline >= 240 then 1 else 0)
  let start := completed s.bus.ppu
  let cycles := s.bus.cycles
  let (cycle, sample) := s.bus.ppu.region.sampleClock
  let sampler := APU.Sampler.start s.bus.ppu.region cycles
  let mut current := { s with bus := { s.bus.hold pad1 pad2 with sampler := some sampler } }
  let mut error := some "no frame boundary within 18000 instructions"
  for _ in [:18000] do
    current := Console.step current
    if current.jammed then
      error := some s!"CPU jam after {current.bus.cycles} cycles"
      break
    if current.bus.fault then
      error := some s!"unsupported DMA while sampling at cycle {current.bus.cycles}"
      break
    if completed current.bus.ppu != start then
      let count := current.bus.cycles * cycle / sample - cycles * cycle / sample
      let size := (current.bus.sampler.map (·.data.size)).getD 0
      error := if size == 2 * count then none else some s!"expected {count} samples, got {size / 2}"
      break
  let pcm := (current.bus.sampler.map (·.data)).getD .empty
  return ({ current with bus := { current.bus with sampler := none } }, pcm, error)

/-- Hold A on controller 1, as the benchmark cartridges expect. -/
def runFrame (s : Console.State) : Except String (Console.State × ByteArray) :=
  match observeFrame s 1 0 with
  | (_, _, some error) => throw error
  | (state, pcm, none) => return (state, pcm)

/-- Largest absolute sample after widening, including the signed minimum. -/
def peak (pcm : ByteArray) : Nat := Id.run do
  let mut level := 0
  for i in [:pcm.size:2] do
    let bits := pcm[i]!.toNat + 256 * pcm[i+1]!.toNat
    level := max level (min bits (65536 - bits))
  return level

#guard peak ⟨#[0,0,1,0,2,0,0xff,0xff]⟩ == 2
#guard peak ⟨#[0xff,0x7f,0,0x80]⟩ == 32768

end Lemurs.NES.BenchAudio
