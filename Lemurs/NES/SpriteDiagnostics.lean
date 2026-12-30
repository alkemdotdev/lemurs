import Lemurs.NES.DiagnosticCLI
import Lemurs.NES.Console

/-! Read the sprite diagnostic result and verify its rendered glyphs. See SpriteDiagnostics.md. -/
namespace Lemurs.NES.SpriteDiagnostics

private def manifest := include_str "Tests/sprites.sha256"
private def cases := (DiagnosticCLI.parseManifest manifest).getD []

#guard cases.length == 16

-- console.a starts at $2081, increments before a character, and advances two
-- rows for debug_newline. The result occupies tiles 2–31 of nametable row 6.
private def resultLine (cart : Cartridge.State) : String := Id.run do
  let mut text := ""
  for i in [0:30] do
    let b := Cartridge.ppuRead cart (0x20c2 + i)
    if b < 32 || b > 126 then return ""
    text := text.push (Char.ofNat b.toNat)
  return text.trimAsciiEnd.toString

/-- Check the actual color and emphasis of every pixel in one result tile.
The test console writes a zero low plane and stores the font in the high plane.
A uniformly blank or solid tile cannot stand in for a letter. -/
private def glyphMatches (ppu : PPU.State) (letter : UInt8) (column : Nat) : Bool := Id.run do
  let tile := letter.toNat * 16
  let mut ink := 0
  for y in [0:8] do
    if Cartridge.ppuRead ppu.cart (tile + y) != 0 then return false
    let bits := (Cartridge.ppuRead ppu.cart (tile + 8 + y)).toNat
    for x in [0:8] do
      let on := (bits >>> (7 - x)) &&& 1
      ink := ink + on
      let i := (48 + y) * 256 + 16 + column * 8 + x
      let expected : UInt8 := if on == 0 then 0x0f else 0x30
      if ppu.pixels.framebuffer[i]! != expected || ppu.pixels.emphasis[i]! != 0 then return false
  return ink != 0 && ink < 64

private def checkDisplay (ppu : PPU.State) : Bool :=
  let letters := "PASSED".toUTF8
  (List.range letters.size).all fun i ↦ glyphMatches ppu letters[i]! i

private def stablePass (previous current : String) (code : UInt8) : Bool :=
  previous == "PASSED" && current == "PASSED" && code == 1

#guard stablePass "PASSED" "PASSED" 1 && !stablePass "" "PASSED" 1 &&
  !stablePass "PASSED" "PASSED" 2 && !stablePass "PASSED" "PASSED!" 1

-- A one-pixel error or an emphasis mismatch disqualifies the result.
#guard
  let cart := Cartridge.ppuWrite {} 8 0x80
  let i := 48 * 256 + 16
  let frame := ByteArray.mk (Array.replicate (256 * 240) 0x0f)
  let pixels : PPU.PixelState := { framebuffer := frame.set! i 0x30 }
  let ppu : PPU.State := { cart, pixels }
  glyphMatches ppu 0 0 && !glyphMatches { ppu with cart := {} } 0 0 &&
    !glyphMatches { ppu with pixels := { pixels with framebuffer := frame } } 0 0 &&
    !glyphMatches { ppu with pixels := { pixels with emphasis := pixels.emphasis.set! i 2 } } 0 0

-- Reconstruct the expected label from the pinned files' font, independently
-- of the emulated upload to CHR RAM. See SpriteDiagnostics.md for the recipe.
private def labelSHA := "a5e03be9daf906eaf240b20b327e866671159cebd1b7464d6afe9e57dec54b89"

private def labelPixels (frame : ByteArray) : ByteArray := Id.run do
  let mut pixels := ByteArray.emptyWithCapacity 384
  for y in [48:56] do
    let start := y * 256 + 16
    pixels := pixels ++ frame.extract start (start + 48)
  return pixels

#guard
  let start := 48 * 256 + 16
  let frame := ByteArray.mk (Array.replicate (256 * 240) 0)
  let frame := ((frame.set! start 1).set! (start + 48) 2).set! (start + 7 * 256 + 47) 3
  let label := labelPixels frame
  label.size == 384 && label[0]! == 1 && label[48]! == 0 && label[383]! == 3

private def run (rom : ByteArray) (limit : Nat) : Except String (Nat × ByteArray) := do
  let mut nes ← Console.load rom
  let mut previous := ""
  for frame in [1:limit + 1] do
    nes ← (Console.runFrame nes 0 0).mapError fun e ↦ s!"frame {frame} {e}"
    let ppu := nes.bus.ppu
    let text := resultLine ppu.cart
    let code := Console.peek nes 0xf8
    if text.startsWith "FAILED" || text.startsWith "INTERNAL ERROR" then
      throw s!"{frame}f code={code} {repr text}"
    if stablePass previous text code then
      unless checkDisplay ppu do throw s!"{frame}f PASSED text disagrees with the rendered pixels"
      return (frame, labelPixels ppu.pixels.framebuffer)
    previous := text
  throw s!"timeout {limit}f code={Console.peek nes 0xf8} text={repr previous}"

def cli : List String → IO UInt32 :=
  DiagnosticCLI.cli "nes-sprites" "sprites.sha256" cases fun _ image limit ↦ do
    let (frame, pixels) ← IO.ofExcept (run image limit)
    Lemurs.Fixture.verify pixels s!"{frame}f PASSED label" labelSHA
    return s!"{frame}f code=$01 PASSED 384 pixels checked"

end Lemurs.NES.SpriteDiagnostics

def main := Lemurs.NES.SpriteDiagnostics.cli
