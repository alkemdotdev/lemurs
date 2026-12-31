import Lemurs.NES.Console

namespace Lemurs.NES.SpriteEdges

private def fill (n : Nat) (v : UInt8) : ByteArray := ⟨Array.replicate n v⟩

/-- NROM-128. Clear the nametable, set background $22 and sprite $17, copy OAM
from PRG page $81 during vblank and render both layers without scrolling. -/
private def image (oam : ByteArray) : ByteArray :=
  let header : ByteArray := ⟨#[0x4e,0x45,0x53,0x1a,1,1,0,0,0,0,0,0,0,0,0,0]⟩
  let code : ByteArray := ⟨#[
    0x78,0xd8,0xa2,0xff,0x9a,0xe8,0x8e,0,0x20,0x8e,1,0x20, -- SEI, CLD, SP, blank
    0x2c,2,0x20,0x2c,2,0x20,0x10,0xfb,0x2c,2,0x20,0x10,0xfb, -- wait two vblanks
    0xa9,0x20,0x8d,6,0x20,0x8e,6,0x20, -- point PPUADDR to $2000
    0x8a,0xa0,4,0x8d,7,0x20,0xe8,0xd0,0xfa,0x88,0xd0,0xf7, -- clear nametable
    0xa9,0x3f,0x8d,6,0x20,0x8e,6,0x20, -- point PPUADDR to $3F00
    0xa9,0x22,0xa0,17,0x8d,7,0x20,0x88,0xd0,0xfa, -- background $22
    0xa9,0x17,0x8d,7,0x20, -- sprite $17
    0x2c,2,0x20,0x10,0xfb,0x8e,3,0x20,0xa9,0x81,0x8d,0x14,0x40, -- DMA page $81
    0x8e,5,0x20,0x8e,5,0x20,0xa9,0x1e,0x8d,1,0x20, -- scroll 0, show both layers
    0xd0,0xfe]⟩ -- BNE self
  let prg := code ++ fill (256 - code.size) 0xea ++ oam ++ fill (256 - oam.size) 255 ++
    fill (16384 - 512 - 6) 0xea ++ ByteArray.mk #[0,128,0,128,0,128]
  let chr := fill 8 255 ++ fill 8 0 ++ fill 8 1 ++ fill (8192 - 24) 0
  header ++ prg ++ chr

/-- Tile 1 lights only its final pixel. Tile 0 is opaque. -/
private def side (x : UInt8) : ByteArray :=
  image ⟨#[47,1,0,x,63,0,0,247,79,0,0,248,95,0,0,254,111,0,0,255]⟩

private def run (rom : ByteArray) : Except String PPU.State := do
  let mut s ← Console.load rom
  for _ in [:5] do s ← Console.runFrame s 0 0
  return s.bus.ppu

private def expected (rects : List (Nat × Nat × Nat × Nat)) : ByteArray := Id.run do
  let mut b := fill (256 * 240) 0x22
  for (x,y,w,h) in rects do
    for row in [y:y+h] do
      for col in [x:x+w] do b := b.set! (row * 256 + col) 0x17
  return b

private def reference (exe : String) (rom : ByteArray) : IO ByteArray := do
  let child ← do
    let (input, child) ← (← IO.Process.spawn {
      cmd := exe, stdin := .piped, stdout := .piped }).takeStdin
    input.write rom
    input.flush
    pure child
  let bytes ← child.stdout.readBinToEnd
  unless (← child.wait) == 0 do throw <| IO.userError "TetaNES replay failed"
  unless bytes.size == 1 + 256 * 240 do
    throw <| IO.userError s!"expected PPUSTATUS bit 6 and one frame, got {bytes.size} bytes"
  return bytes

private def check (name : String) (hit : Bool) (status : UInt8)
    (actual want : ByteArray) : Except String Unit := do
  unless (status &&& 0x40 != 0) == hit do
    throw s!"{name} expected sprite zero hit {hit}, got status {status}"
  unless actual.size == want.size do throw s!"{name} bad frame length {actual.size}"
  unless actual == want do
    for i in [:want.size] do
      if actual[i]! != want[i]! then
        throw s!"{name} ({i % 256},{i / 256}) expected {want[i]!}, got {actual[i]!}"

#guard (check "blank" false 0 (fill 1 34) (fill 1 34)).isOk
#guard !(check "color" false 0 (fill 1 23) (fill 1 34)).isOk
#guard !(check "status" true 0 (fill 1 34) (fill 1 34)).isOk
#guard !(check "short" false 0 (fill 0 34) (fill 1 34)).isOk

private structure Pair where
  lean : ByteArray
  teta : ByteArray

-- Check the model against the drawn rectangles. Record the independent
-- 1.0.0 observation separately so a new version forces a fresh comparison.
private def compare (exe name : String) (rom : ByteArray) (hit : Bool)
    (model recorded : List (Nat × Nat × Nat × Nat)) : IO Pair := do
  let p ← IO.ofExcept (run rom)
  let lean := p.pixels.framebuffer
  IO.ofExcept (check s!"Lean {name}" hit p.status lean (expected model))
  let bytes ← reference exe rom
  let teta := bytes.extract 1 bytes.size
  IO.ofExcept (check s!"TetaNES {name}" hit bytes[0]! teta (expected recorded))
  return { lean, teta }

-- Ten consecutive palette indices per strip. One square per native pixel.
private def strip (frame : ByteArray) (x y : Nat) : String := Id.run do
  let mut path := ""
  for i in [:10] do
    if frame[y * 256 + x + i]! == 0x17 then
      path := path ++ s!"M{24*i} 0h24v24h-24Z"
  return "<rect width=\"240\" height=\"24\" fill=\"#e1e9e7\"/>" ++
    (if path.isEmpty then "" else s!"<path fill=\"#9c361d\" d=\"{path}\"/>") ++
    "<rect width=\"240\" height=\"24\" fill=\"url(#grid)\"/>"

private def row (pair : Pair) (label : String) (top x y : Nat) : String :=
  s!"<g transform=\"translate(0 {top})\"><text x=\"28\" y=\"20\">{label}</text>" ++
  s!"<g transform=\"translate(270 0)\">{strip pair.lean x y}</g>" ++
  s!"<g transform=\"translate(544 0)\">{strip pair.teta x y}</g></g>\n"

private def figure (edge moved bottom : Pair) : String :=
  r##"<svg xmlns="http://www.w3.org/2000/svg" width="816" height="548" viewBox="0 0 816 548">
<title>NES sprite pixels at the right and top edges</title>
<desc>Frame 5 of three synthetic programs. Each strip shows ten pixels. TetaNES misses the last pixel for sprites starting at 248 and 254, and repeats a bottom sprite on the top line.</desc>
<defs><pattern id="grid" width="24" height="24" patternUnits="userSpaceOnUse">
<rect width="24" height="24" fill="none" stroke="white" stroke-width="2"/></pattern></defs>
<rect width="816" height="548" fill="#fffaf0"/>
<g fill="#282523" font-family="Arial,sans-serif" font-size="21">
<text x="28" y="44" font-size="33" font-weight="bold">Where the sprite pixels differ</text>
<rect x="28" y="65" width="20" height="20" fill="#9c361d"/>
<text x="58" y="83">Sprite ($17)</text>
<rect x="205" y="65" width="20" height="20" fill="#e1e9e7"/>
<text x="235" y="83">Background ($22)</text>
<text x="784" y="83" text-anchor="end">Synthetic NROM · Frame 5</text>
<g font-weight="bold">
<text x="28" y="132">X = 246–255</text>
<text x="270" y="132">Lean</text>
<text x="544" y="132">TetaNES 1.0.0</text>
<text x="28" y="429">X = 63–72</text>
</g>
<path stroke="#acaba6" d="M28 391H784"/>
"## ++
  row edge "Last bit · X = 248" 150 246 48 ++
  row moved "Last bit · X = 247" 188 246 48 ++
  row edge "Solid · X = 247" 226 246 64 ++
  row edge "Solid · X = 248" 264 246 80 ++
  row edge "Solid · X = 254" 302 246 96 ++
  row edge "Solid · X = 255" 340 246 112 ++
  row bottom "Bottom · Y = 239" 448 63 239 ++
  row bottom "Top · Y = 0" 486 63 0 ++
  "</g>\n</svg>"

def draw (exe : String) : IO String := do
  let solid := [(247,64,8,8), (248,80,8,8), (254,96,2,8), (255,112,1,8)]
  let observed := [(247,64,8,8), (248,80,7,8), (254,96,1,8), (255,112,1,8)]
  let edge ← compare exe "edge" (side 248) false ((255,48,1,8) :: solid) observed
  let moved ← compare exe "moved" (side 247) true
    ((254,48,1,8) :: solid) ((254,48,1,8) :: observed)
  let bottom ← compare exe "bottom" (image ⟨#[255,255,255,255,238,0,0,64]⟩) false
    [(64,239,8,1)] [(64,239,8,1), (64,0,8,1)]
  return figure edge moved bottom

end Lemurs.NES.SpriteEdges

def main (args : List String) : IO Unit := do
  let [exe] := args | throw <| IO.userError "expected the sprite-edges example executable"
  IO.println (← Lemurs.NES.SpriteEdges.draw exe)
