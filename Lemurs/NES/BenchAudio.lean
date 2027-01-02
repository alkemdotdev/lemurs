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

/-- Repeat the audio side of `Console.transfer`, sampling every cycle. A get
    delivers a sample byte or a sprite byte that the next put stores. `byte`
    receives the number of earlier sample bytes and the address. -/
private def stall (start : APU.State) (sprites : Bool) (cycles : Nat)
    (byte : Nat → Nat → UInt8) (sound : Stream) : APU.State × Stream × Nat := Id.run do
  let mut apu := start
  let mut sound := sound
  let mut left := if sprites then 256 else 0
  let mut holding := false
  let mut dmc := APU.fetch apu
  let mut delay := 1
  let mut count := 0
  for i in [:cycles] do
    -- The first cycle halts the CPU. The last one completes its read.
    if 0 < i && i + 1 < cycles then
      if dmc.isNone then
        dmc := APU.fetch apu
        delay := 2
      if apu.even then
        if dmc.isSome && delay == 0 then
          apu := APU.supply apu (byte count (dmc.getD 0))
          count := count + 1
          dmc := none
        else if left > 0 then holding := true
      else if holding then
        holding := false
        left := left - 1
      delay := delay - 1
    apu := APU.tick apu
    sound := sound.tick apu
  return (apu, sound, count)

-- The ordinary interface reports a DMA stall as one long read. Only the audio
-- clock and arriving sample bytes change the sound meanwhile, so follow those
-- locally and check the final APU state. A CPU address at $4000–$401F can
-- replace the sample with a port's value. Such a stall fetches at most two
-- bytes, and the output unit still holds both. Reading $4015 on every stalled
-- cycle also acknowledges the frame interrupt, which makes no sound.
private def observeRead (s : Timed) (resume : Nat) (op : Console.Devices → Nat × Console.Devices) :
    Nat × Timed :=
  let initial := s.machine
  let (v, dev) := op initial
  let cycles := dev.cycles - initial.cycles
  if cycles == 1 then (v, ⟨dev, s.sound.tick dev.apu⟩) else
  let run := stall initial.apu initial.oamPage.isSome cycles
  let rom := fun _ addr ↦ Cartridge.cpuRead initial.ppu.cart addr 0
  let conflict := resume &&& 0xffe0 == 0x4000
  let count := if conflict then (run rom s.sound).2.2 else 0
  let port := fun n _ ↦ if n + 1 == count then dev.apu.dmc.buffer else dev.apu.dmc.shift
  let (apu, sound, _) := run (if conflict then port else rom) s.sound
  let heard := { apu with frameIrq := dev.apu.frameIrq, frameHold := dev.apu.frameHold }
  (v, ⟨{ dev with fault := dev.fault || dev.apu != heard }, sound⟩)

private def interface : Bus.Interface Timed where
  read s a := observeRead s a (Console.interface.read · a)
  readHeld := Console.interface.readHeld.map fun read s a b => observeRead s b (read · a b)
  write s a v :=
    let dev := Console.interface.write s.machine a v
    ⟨dev, s.sound.tick dev.apu⟩
  signals s := Console.interface.signals s.machine
  dma s := Console.interface.dma s.machine
  lxaMask := Console.interface.lxaMask

/-- Sample the same frame as `Console.runFrame` and keep the state after an
    error. The sound contains 16-bit mono PCM in little-endian byte order. -/
def observeFrame (s : Console.State) (pad1 pad2 : UInt8) :
    Console.State × ByteArray × Option String := Id.run do
  let completed := fun (p : PPU.State) => p.frame + (if p.scanline >= 240 then 1 else 0)
  let start := completed s.bus.ppu
  let cycles := s.bus.cycles
  let mut current : Bus.Machine Timed :=
    ⟨s.cpu, ⟨{ s.bus with pad1, pad2 }, init cycles⟩, s.poll, s.jammed⟩
  let mut error := some "no frame boundary within 16000 instructions"
  for _ in [:16000] do
    current := ((Bus.step interface).run current).2
    let dev := current.bus.machine
    if current.jammed then
      error := some s!"CPU jam after {dev.cycles} cycles"
      break
    if dev.fault then
      error := some s!"unsupported DMA while sampling at cycle {dev.cycles}"
      break
    if completed dev.ppu != start then
      let count := dev.cycles * 352 / 13125 - cycles * 352 / 13125
      let size := current.bus.sound.data.size
      error := if size == 2 * count then none else some s!"expected {count} samples, got {size / 2}"
      break
  return (⟨current.cpu, current.bus.machine, current.poll, current.jammed⟩,
    current.bus.sound.data, error)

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
