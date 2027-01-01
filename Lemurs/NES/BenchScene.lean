/-! Original NTSC NROM-256 benchmark. Hold A on port one from power-on.
    Scroll moves the track one pixel per interrupt and copies 64 sprites.
    Background omits sprites and their DMA. Sprites omits background and scroll.
    CPU, DMA, palette and audio each vary one part of the scrolling scene.
    Headless uses the same cartridge as scroll and skips storing the image.

    The first six bytes of work RAM identify the workload at a frame boundary.
    $00–01 count interrupts in little endian, $02–03 read "LM", $04 records A,
    and $05 accumulates the low byte of the new count plus 17, modulo 256.
    Align cores on the counter because startup pictures differ between cores. -/
namespace Lemurs.NES.BenchScene

inductive Workload where
  | scroll | background | sprites | headless | cpu | dma | palette | audio
  deriving BEq

private def Workload.mask : Workload → UInt8
  | .background => 0x0a
  | .sprites => 0x14
  | .scroll | .headless | .cpu | .dma | .palette | .audio => 0x1e

private def waitBlank : ByteArray := ⟨#[0x2c,2,0x20,0x10,0xfb]⟩  -- BIT $2002, BPL

-- Enable both pulses, triangle and noise. Fixed timers and held lengths keep
-- the channels active after warmup. Leave DMC off to isolate mixing from DMA.
private def startAudio : ByteArray := Id.run do
  let registers : Array (UInt8 × UInt8) := #[
    (0x15,0x0f),                                    -- $4015 channel enables
    (0x00,0xb6),(0x01,0x08),(0x02,0xfd),(0x03,0),  -- pulse 1
    (0x04,0x76),(0x05,0x08),(0x06,0x9d),(0x07,0),  -- pulse 2
    (0x08,0xff),(0x0a,0x80),(0x0b,0),              -- triangle
    (0x0c,0x36),(0x0e,0x05),(0x0f,0)]              -- noise
  let mut code := ByteArray.empty
  for (reg, value) in registers do
    code := code ++ ⟨#[0xa9,value,0x8d,reg,0x40]⟩  -- LDA #value, STA $40xx
  return code ++ ⟨#[0x60]⟩  -- RTS

private def reset (scene : Workload) : ByteArray := Id.run do
  let init : ByteArray := ⟨#[
    0x78,0xd8,0xa2,0xff,0x9a,0xe8,    -- disable IRQ and decimal mode, set SP and X
    0x8e,0,0x20,0x8e,1,0x20,          -- disable NMI and rendering
    0x8e,0x15,0x40,0xa9,0x40,0x8d,0x17,0x40,
    0x86,0,0x86,1,0x86,4,0x86,5,0x86,6,
    0xa9,0x4c,0x85,2,0xa9,0x4d,0x85,3,
    0x2c,2,0x20]⟩
  let setup : ByteArray := ⟨#[
    0xa9,0x3f,0x8d,6,0x20,0xa9,0,0x8d,6,0x20,
    0xbd,0,0x83,0x8d,7,0x20,0xe8,0xe0,32,0xd0,0xf5, -- load the palette
    0xa9,0x20,0x8d,6,0x20,0xa2,0,0x8e,6,0x20]⟩
  let mut program := init ++ waitBlank ++ waitBlank ++ setup
  for page in [0x84:0x8c] do
    -- Copy both horizontal nametables through $2007 with rendering off.
    program := program ++ ⟨#[0xbd,0,page.toUInt8,0x8d,7,0x20,0xe8,0xd0,0xf7]⟩
  if scene != .background then
    program := program ++ ⟨#[0xbd,0,0x8c,0x9d,0,2,0xe8,0xd0,0xf7]⟩
  if scene == .audio then program := program ++ ⟨#[0x20,0x40,0x83]⟩  -- JSR $8340
  let start : ByteArray := ⟨#[
    0x8e,5,0x20,0x8e,5,0x20,           -- zero X and Y scroll
    0xa9,0x80,0x8d,0,0x20,0xa9,scene.mask,0x8d,1,0x20,
    0x4c,0,0x82]⟩
  return program ++ waitBlank ++ start

-- Rotate by one four-color group every 32 interrupts. The second copy
-- of the palette at $8320 lets X cross the end without wrapping in the loop.
private def rotatePalette : ByteArray := ⟨#[
  0x8a,0x48,0x98,0x48,                          -- save X and Y
  0xa9,0x3f,0x8d,6,0x20,0xa9,0,0x8d,6,0x20,     -- PPUADDR = $3f00
  0xa5,0,0x4a,0x4a,0x4a,0x29,0x1c,0xaa,         -- X = (interrupt >> 5) * 4
  0xa0,32,0xbd,0,0x83,0x8d,7,0x20,0xe8,0x88,0xd0,0xf6,
  0xa9,0x20,0x8d,6,0x20,0xa9,0,0x8d,6,0x20,    -- PPUADDR = $2000 before scroll
  0x68,0xa8,0x68,0xaa]⟩                         -- restore Y and X

private def nmi (scene : Workload) : ByteArray := Id.run do
  let mut code : ByteArray := ⟨#[0x48]⟩  -- save A
  if scene != .background then
    -- Four 256-byte transfers still fit in one NTSC vertical blank.
    let copies := if scene == .dma then 4 else 1
    for _ in [:copies] do
      code := code ++ ⟨#[0xa9,0,0x8d,3,0x20,0xa9,2,0x8d,0x14,0x40]⟩  -- DMA from $0200
  code := code ++ ⟨#[
    0xa9,1,0x8d,0x16,0x40,0xa9,0,0x8d,0x16,0x40,
    0xad,0x16,0x40,0x29,1,0x85,4,                -- latch and read A
    0xe6,0,0xd0,2,0xe6,1,                        -- interrupt count
    0xa5,5,0x18,0x65,0,0x18,0x69,17,0x85,5]⟩     -- checksum, discarding both carries
  if scene == .palette then code := code ++ rotatePalette
  if scene != .sprites then
    code := code ++ ⟨#[
      0xa5,0,0x8d,5,0x20,0xa9,0,0x8d,5,0x20,    -- horizontal scroll
      0xa5,1,0x29,1,0x09,0x80,0x8d,0,0x20]⟩      -- nametable
  return code ++ ⟨#[0x68,0x40]⟩

-- With X initially zero, transform 256 bytes and finish with X zero.
private def mix (page : UInt8) : ByteArray := ⟨#[
  0xbd,0,page,0x45,5,0x18,0x65,0,0x2a,0x9d,0,3,
  0xe8,0xd0,0xf1]⟩

private def foreground (scene : Workload) : ByteArray := Id.run do
  let mut code : ByteArray := ⟨#[0xa5,0,0xc5,6,0xf0,0xfa,0x85,6,0xa2,0]⟩ -- wait for NMI
  if scene != .background then
    code := code ++ ⟨#[
      0xbd,3,2,0x38,0xe9,2,0x9d,3,2,            -- move sprites two pixels left
      0xe8,0xe8,0xe8,0xe8,0xd0,0xf1]⟩
  -- Mix 256 bytes into $0300. Use the track's first page instead of OAM
  -- if the background is running alone.
  let page : UInt8 := if scene == .background then 0x84 else 2
  code := code ++ mix page
  if scene == .cpu then
    -- Three more passes over the previous result replace most idle cycles.
    for _ in [:3] do code := code ++ mix 3
  return code ++ ⟨#[0x4c,0,0x82]⟩

private def palette : ByteArray := ⟨#[
  0x0f,0x01,0x11,0x21,0x0f,0x06,0x16,0x26,0x0f,0x0c,0x1c,0x2c,0x0f,0x03,0x13,0x23,
  0x0f,0x17,0x27,0x37,0x0f,0x14,0x24,0x34,0x0f,0x09,0x19,0x29,0x0f,0x10,0x20,0x30]⟩

private def track : ByteArray := ⟨(Array.range 2048).map fun i ↦
  let x := i / 1024 * 32 + i % 32
  let y := i % 1024 / 32
  if y ≥ 30 then ((i / 8 % 4) * 0x55).toUInt8  -- attribute rows
  else if y % 4 == 0 then 1
  else if x % 8 == 0 then 2
  else if (x + y) % 5 == 0 then 3
  else 0⟩

private def racers : ByteArray := ⟨(Array.range 256).map fun i ↦
  let lane := i / 32
  match i % 4 with
  | 0 => (10 + lane * 31).toUInt8
  | 1 => 4
  | 2 => (lane % 4).toUInt8
  | _ => (i / 4 % 8 * 32 + lane * 11).toUInt8⟩

-- Two eight-row bit planes per tile. Both sprites and background use table 0.
private def patterns : ByteArray := ⟨#[
  0,0,0,0,0,0,0,0, 0,0,0,0,0,0,0,0,
  0xff,0,0,0,0xff,0,0,0, 0xff,0xff,0,0,0,0,0,0,
  0x80,0x40,0x20,0x10,8,4,2,1, 0,0,0,0,0,0,0,0,
  0,0,0,0x18,0x18,0,0,0, 0,0,0,0,0,0,0,0,
  0,0x1e,0x38,0x7f,0xff,0x7c,0x1e,0, 0,0,0x18,0x3e,0x7e,0x18,0,0]⟩

#guard startAudio.size ≤ 0xc0
#guard [Workload.scroll, .background, .sprites, .headless, .cpu, .dma, .palette, .audio].all
  fun w => (reset w).size ≤ 256 && (nmi w).size ≤ 256 && (foreground w).size ≤ 256

/-- The same public cartridge bytes for every benchmark participant. -/
def imageFor (scene : Workload) : ByteArray := Id.run do
  let header : ByteArray := ⟨#[0x4e,0x45,0x53,0x1a,2,1,1,0,0,0,0,0,0,0,0,0]⟩
  let mut prg : ByteArray := ⟨Array.replicate 32768 0xea⟩
  let colors := if scene == .palette then palette ++ palette else palette
  let vectors : ByteArray := ⟨#[0,0x81,0,0x80,0,0x81]⟩
  for (offset, part) in [(0, reset scene), (0x100, nmi scene), (0x200, foreground scene),
                          (0x300, colors), (0x400, track), (0xc00, racers), (0x7ffa, vectors)] do
    prg := part.copySlice 0 prg offset part.size
  if scene == .audio then prg := startAudio.copySlice 0 prg 0x340 startAudio.size
  let chr := patterns.copySlice 0 ⟨Array.replicate 8192 0⟩ 0 patterns.size
  return header ++ prg ++ chr

def image := imageFor .scroll

#guard imageFor .headless == image

end Lemurs.NES.BenchScene
