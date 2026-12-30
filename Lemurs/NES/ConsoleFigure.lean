import Lemurs.NES.Console

/-! A synthetic NROM display check. Run from the root with
    lake env lean --run Lemurs/NES/ConsoleFigure.lean > Lemurs/NES/console-figure.svg
    after building Lemurs.NES.Console. The cartridge exists only in memory. -/
namespace Lemurs.NES.ConsoleFigure

private abbrev Bytes := List UInt8

-- Each digit is a two-bit pixel. The ship occupies four hardware sprites.
private def ship := #[
  "0000000000000000", "0000000000000000", "0000011000000000", "0000012100000000",
  "0000012210000000", "0000133333310000", "0000133322331100", "0022133322333210",
  "2222133333333211", "0022111111111100", "0000012210000000", "0000012100000000",
  "0000011000000000", "0000000000000000", "0000000000000000", "0000000000000000"]

private def tile (pixel : Nat → Nat → Nat) : Bytes :=
  [0, 1].flatMap fun plane ↦ (List.range 8).map fun y ↦
    ((List.range 8).foldl (fun byte x ↦ byte * 2 + ((pixel x y >>> plane) &&& 1)) 0).toUInt8

private def patterns : Bytes :=
  let blank := tile fun _ _ ↦ 0
  let star := tile fun x y ↦
    if x == 3 && y == 3 then 3 else if x == 3 || y == 3 then
      if x + y >= 4 && x + y <= 8 then 2 else 0
    else 0
  let dust := tile fun x y ↦ if x == 1 && y == 5 then 1 else if x == 6 && y == 1 then 2 else 0
  let floorTile := tile fun x y ↦
    if y == 0 then 3 else if y == 1 then 2 else if (x + y) % 8 < 4 then 1 else 0
  blank ++ star ++ dust ++ floorTile ++ (List.range 4).flatMap fun i ↦
    tile fun x y ↦ (ship[y + i / 2 * 8]!.toList[x + i % 2 * 8]!).toNat - '0'.toNat

-- Emit LDA #value, STA address. The CPU writes the real video and controller ports.
private def store (address : Nat) (value : UInt8) : Bytes :=
  [0xa9, value, 0x8d, address.toUInt8, (address >>> 8).toUInt8]

private def video (address : Nat) (values : Bytes) : Bytes :=
  store 0x2006 (address >>> 8).toUInt8 ++ store 0x2006 address.toUInt8 ++
    values.flatMap (store 0x2007)

private def program : Bytes :=
  let blank := [0x2c, 0x02, 0x20, 0x10, 0xfb] -- BIT $2002, BPL back to the BIT
  -- Fill the sprite page with $FF to hide unused entries.
  let hide := [0xa2, 0, 0xa9, 0xff, 0x9d, 0, 2, 0xe8, 0xd0, 0xfa]
  let pad := store 0x4016 1 ++ store 0x4016 0 ++
    (List.replicate 8 [0xad, 0x16, 0x40]).flatten ++ -- eighth read gives Right
    [0x29, 1, 0xf0, 4, 0xa9, 144, 0xd0, 2, 0xa9, 96, 0x85, 0] -- choose X and save at $00
  let sprites := (List.range 4).flatMap fun i ↦
    let base := 0x200 + 4 * i
    store base (111 + i / 2 * 8).toUInt8 ++ store (base + 1) (4 + i).toUInt8 ++
      store (base + 2) 0 ++ -- LDA $00, CLC, ADC #column, STA sprite X
      [0xa5, 0, 0x18, 0x69, (i % 2 * 8).toUInt8, 0x8d, (base + 3).toUInt8, 2]
  let sky := [[2, 0, 0, 1, 0, 2, 0, 0, 0, 2, 0, 0], [0, 2, 0, 0, 0, 0, 0, 2, 0, 0, 1, 0],
              [0, 0, 0, 0, 0, 2, 0, 0, 0, 0, 0, 2], [0, 0, 0, 0, 0, 0, 1, 0, 0, 0, 0, 0],
              [1, 0, 0, 0, 2, 0, 0, 0, 0, 0, 0, 2]]
  let scenery := (sky.zipIdx 12).flatMap fun (row, y) ↦ video (0x2000 + y * 32 + 10) row
  let body := [0x78] ++ blank ++ hide ++ blank ++ pad ++ sprites ++
    video 0x3f00 [0x0f, 0x01, 0x11, 0x21] ++ video 0x3f11 [0x16, 0x28, 0x30] ++
    scenery ++ video (0x2000 + 17 * 32 + 10) (List.replicate 12 3) ++ blank ++
    store 0x2003 0 ++ store 0x4014 2 ++ store 0x2005 0 ++ store 0x2005 0 ++ store 0x2001 0x1e
  body ++ [0x4c, body.length.toUInt8, (0x80 + (body.length >>> 8)).toUInt8]

private def image : ByteArray :=
  let header : Bytes := [0x4e, 0x45, 0x53, 0x1a, 1, 1] ++ List.replicate 10 0
  let prg := program ++ List.replicate (16380 - program.length) 0 ++ [0, 0x80, 0, 0]
  ⟨(header ++ prg ++ patterns ++ List.replicate (8192 - patterns.length) 0).toArray⟩

private def capture (buttons : UInt8) : Except String ByteArray := do
  let mut s ← Console.load image
  for _ in [:4] do s ← Console.runFrame s buttons 0
  let x := if buttons &&& 0x80 == 0 then 96 else 144
  unless s.bus.ram[0]! == x && s.bus.ppu.oam[3]! == x do throw "wrong CPU or sprite X"
  let frame := s.bus.ppu.pixels.framebuffer
  for j in [:16] do
    for i in [:16] do
      let color := ship[j]!.toList[i]!.toNat - '0'.toNat
      let code := #[0x0f, 0x16, 0x28, 0x30][color]!
      let actual := frame[(112+j)*256 + x.toNat + i]!
      unless actual == code do throw s!"ship ({i},{j}) expected {code}, got {actual}"
  return frame

-- One display color per distinct six-bit code, with no filtering.
private def palette : List (UInt8 × String) :=
  [(0x0f, "#141a2c"), (0x01, "#244464"), (0x11, "#497c9d"), (0x21, "#9dc9d0"),
   (0x16, "#ef593a"), (0x28, "#ffc350"), (0x30, "#fff0ca")]

-- Horizontal runs in native pixels. Both panels use x = 80..175 and y = 88..143.
private def panel (frame : ByteArray) (x : Nat) : String := Id.run do
  let mut svg := s!"<g transform=\"translate({x} 144) scale(4)\" shape-rendering=\"crispEdges\">\n"
  for (code, rgb) in palette do
    let mut path := ""
    for j in [:56] do
      let mut start := 0
      for i in [:97] do
        if i == 96 || frame[(j + 88) * 256 + i + 80]! != code then
          if start < i then path := path ++ s!"M{start} {j}h{i-start}v1H{start}Z"
          start := i + 1
    svg := svg ++ s!"<path fill=\"{rgb}\" d=\"{path}\"/>\n"
  return svg ++ "</g>\n"

private def figure (neutral right : ByteArray) : Except String String := do
  let mut changes := 0
  for i in [:256 * 240] do
    if neutral[i]! != right[i]! then
      let x := i % 256
      let y := i / 256
      unless y >= 112 && y < 128 && ((96 <= x && x < 112) || (144 <= x && x < 160)) do
        throw s!"unexpected change at ({x},{y})"
      changes := changes + 1
  unless changes == 154 do throw s!"expected 154 changed pixels, got {changes}"
  return r##"<svg xmlns="http://www.w3.org/2000/svg" width="864" height="452" viewBox="0 0 864 452">
<title>Right moves the ship 48px</title>
<desc>Frame 4 from two cold starts of a synthetic NES cartridge. The ship moves from X 96px to 144px. Each crop starts at 80px, 88px and measures 96 by 56 native pixels.</desc>
<rect width="864" height="452" fill="#d7bf9e"/>
<path d="M721 0h22l-32 62h-22z" fill="#c18f45"/>
<path d="M743 0h22l-32 62h-22z" fill="#b46233"/>
<path d="M765 0h22l-32 62h-22z" fill="#a54636"/>
<path d="M787 0h22l-32 62h-22z" fill="#793f49"/>
<path d="M809 0h22l-32 62h-22z" fill="#425f65"/>
<g fill="#30221f" font-family="Chivo, Arial, sans-serif">
<text x="32" y="60" font-family="Fraunces, Georgia, serif" font-size="42" font-weight="bold">Right moves the ship 48px</text>
<g font-size="31" font-weight="bold">
<text x="32" y="122">Neutral</text>
<text x="448" y="122">Hold Right</text>
</g>
<g fill="#702e22" font-size="28" text-anchor="end">
<text x="416" y="122">X = 96px</text>
<text x="832" y="122">X = 144px</text>
</g>
<path d="M36 148h388v228H36z M452 148h388v228H452z" fill="#ab5139"/>
<path d="M29 141h390v230H29z M445 141h390v230H445z"/>
"## ++ panel neutral 32 ++ panel right 448 ++ r##"<g font-size="27">
<text x="32" y="424">Synthetic NES cartridge</text>
<text x="832" y="424" text-anchor="end">Frame 4 at 4×</text>
</g>
</g>
</svg>"##

-- Each child boots independently. The PPU's six-bit color codes are single-byte UTF-8.
private def boot (pad : String) : IO ByteArray := do
  let result ← IO.Process.output {
    cmd := "lean", args := #["--run", "Lemurs/NES/ConsoleFigure.lean", pad] }
  unless result.exitCode == 0 do throw <| IO.userError result.stderr
  let data := result.stdout.toUTF8
  unless data.size == 256 * 240 && data.data.all (fun v ↦ palette.any (·.1 == v)) do
    throw <| IO.userError "incomplete frame or unexpected color"
  return data

def run (args : List String) : IO Unit := do
  match args with
  | [] => IO.println (← IO.ofExcept (figure (← boot "neutral") (← boot "right")))
  | [pad] =>
    let some input := [("neutral", 0), ("right", 0x80)].lookup pad
      | throw <| IO.userError "expected neutral or right"
    (← IO.getStdout).write (← IO.ofExcept (capture input))
  | _ => throw <| IO.userError "expected no arguments"

end Lemurs.NES.ConsoleFigure

def main := Lemurs.NES.ConsoleFigure.run
