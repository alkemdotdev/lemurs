import Lemurs.NES.Console

/-! A 48kHz sampler for the original NTSC benchmark cartridges. Keeps the
    normal console path unchanged. The model's DAC mixer precedes analog
    filtering. These samples have no reconstruction filter or DC removal. -/
namespace Lemurs.NES.BenchAudio

-- The NTSC CPU frequency is 236250000 / (11 * 12) Hz. Accumulate an
-- exact 48kHz sample clock. Each sample takes the first DAC level
-- at or after its deadline, even if DMA has stalled the CPU.
#guard 48000 * (11 * 12) * 13125 == 236250000 * 352

private structure Stream where
  phase : Nat
  data : ByteArray

private def init (cycles : Nat) : Stream :=
  ⟨(cycles * 352) % 13125, ByteArray.emptyWithCapacity 1600⟩

private def Stream.tick (s : Stream) (apu : APU.State) : Stream :=
  let phase := s.phase + 352
  if phase < 13125 then { s with phase }
  else
    -- The unipolar DAC fits in the positive half of a signed 16-bit sample.
    let x := APU.mix apu >>> 1
    ⟨phase - 13125, (s.data.push x.toUInt8).push (x >>> 8).toUInt8⟩

private structure Timed where
  machine : Console.Devices
  sound : Stream

-- The ordinary interface reports a sprite DMA as one long read. Our
-- cartridges only copy CPU RAM page 2 into OAM, never enable DMC, and
-- stall on the fetch of the next opcode in PRG ROM. Consequently all
-- APU transitions in that span are plain ticks. Reconstruct them locally
-- and check the final APU state. Reject other transfers.
private def observeRead (s : Timed) (first last : Nat) (op : Console.Devices → Nat × Console.Devices) :
    Nat × Timed := Id.run do
  let start := s.machine.cycles
  let initial := s.machine.apu
  let page := s.machine.oamPage
  let (v, dev) := op s.machine
  if dev.cycles == start + 1 then return (v, ⟨dev, s.sound.tick dev.apu⟩)
  if page != some 2 || first < 0x8000 || last < 0x8000 || initial.dmc.remaining != 0 ||
       initial.enabled &&& 16 != 0 then
    return (v, ⟨{ dev with fault := true }, s.sound⟩)
  let mut apu := initial
  let mut stream := s.sound
  for _ in [start:dev.cycles] do
    apu := APU.tick apu
    stream := stream.tick apu
  return (v, ⟨{ dev with fault := dev.fault || dev.apu != apu }, stream⟩)

private def interface : Bus.Interface Timed where
  read s a := observeRead s a a (Console.interface.read · a)
  readHeld := Console.interface.readHeld.map fun read s a b => observeRead s a b (read · a b)
  write s a v :=
    let dev := Console.interface.write s.machine a v
    ⟨dev, s.sound.tick dev.apu⟩
  signals s := Console.interface.signals s.machine
  dma s := Console.interface.dma s.machine
  lxaMask := Console.interface.lxaMask

/-- Sample the same frame as Console.runFrame with A held on controller 1.
The sound stream contains 16-bit mono PCM in little-endian byte order. -/
def runFrame (s : Console.State) : Except String (Console.State × ByteArray) := do
  let completed := fun (p : PPU.State) => p.frame + (if p.scanline >= 240 then 1 else 0)
  let start := completed s.bus.ppu
  let cycles := s.bus.cycles
  let initial : Timed := ⟨{ s.bus with pad1 := 1, pad2 := 0 }, init cycles⟩
  let mut current : Bus.Machine Timed := ⟨s.cpu, initial, s.poll, s.jammed⟩
  for _ in [:16000] do
    current := ((Bus.step interface).run current).2
    let dev := current.bus.machine
    if current.jammed then throw s!"CPU jam after {dev.cycles} cycles"
    if dev.fault then throw s!"unsupported DMA while sampling at cycle {dev.cycles}"
    if completed dev.ppu != start then
      let pcm := current.bus.sound.data
      let count := dev.cycles * 352 / 13125 - cycles * 352 / 13125
      unless pcm.size == 2 * count do throw s!"expected {count} samples, got {pcm.size/2}"
      return (⟨current.cpu, dev, current.poll, current.jammed⟩, pcm)
  throw "no frame boundary within 16000 instructions"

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
