import Std

/-! Draw the two World 1-1 runs from the numeric CSV produced by nes-smb1.
    Run with `lean --run OpeningFigure.lean opening-comparison.csv > opening-comparison.svg`. -/

private structure Sample where
  frame : Nat
  neutral : Nat
  right : Nat
  pixels : Nat
  ram : Nat
  deriving Inhabited

private def samples (csv : String) : Except String (Array Sample) := do
  let header :: lines := csv.trimAscii.toString.splitOn "\n" | throw "missing comparison"
  unless header == "frame,neutralX_px,rightX_px,differentPixels_px,differentRamBytes_B" &&
         lines.length == 365 do throw "expected the 365-frame opening comparison"
  let mut rows := #[]
  for line in lines do
    let [some f, some n, some r, some p, some b] := (line.splitOn ",").map String.toNat?
      | throw "expected five unsigned decimal fields"
    unless f == rows.size + 1 && n <= 65535 && r <= 65535 && p <= 61440 && b <= 2048 do
      throw s!"bad frame number or value near frame {rows.size + 1}"
    rows := rows.push (Sample.mk f n r p b)
  -- Check the annotation anchors before drawing this fixed-scale figure.
  unless (rows.find? (·.ram > 0)).map (·.frame) == some 300 &&
         (rows.find? (·.pixels > 0)).map (·.frame) == some 301 &&
         (rows.find? fun row => row.right != row.neutral).map (·.frame) == some 306 do
    throw "the first RAM, screen or position difference moved"
  let data := rows.extract 299 365
  unless data.all fun row => row.neutral == 40 && row.right >= 40 && row.right <= 110 do
    throw "opening positions fall outside the plotted range"
  return data

private def points (data : Array Sample) : String := Id.run do
  let mut path := "M86 663"
  for row in data do
    path := path ++ s!"H{86 + 8 * (row.frame - 300)}V{663 - 3 * (row.right - 40)}"
  return path

private def table (data : Array Sample) : String := Id.run do
  let mut out := ""
  for row in data.extract 0 7 do
    let x := 222 + 91 * (row.frame - 300)
    for (y, label, accent) in [(160, s!"{row.frame}", false),
                              (206, s!"{row.ram}B", row.frame == 300),
                              (250, s!"{row.pixels}px", row.frame == 301),
                              (294, s!"{row.right}px", row.frame == 306)] do
      if accent then
        out := out ++ s!"<rect x=\"{x - 41}\" y=\"{y - 27}\" width=\"82\" height=\"36\" rx=\"4\" fill=\"#702e22\"/>\n"
      let attrs := if accent then " fill=\"#e6cda6\" font-weight=\"bold\"" else ""
      out := out ++ s!"<text x=\"{x}\" y=\"{y}\"{attrs}>{label}</text>\n"
  return out

private def figure (data : Array Sample) : String :=
  let layout := r##"<svg xmlns="http://www.w3.org/2000/svg" width="840" height="746" viewBox="0 0 840 746" role="img" aria-labelledby="title desc">
<title id="title">Super Mario Bros. World 1-1 — Holding Right</title>
<desc id="desc">Compare holding Right from frame 300 with neutral input. Work RAM differs on frame 300. The screens first differ on frame 301, five frames before Mario’s whole-pixel X position changes on frame 306. At frame 365 Mario reaches @right@px with Right and stays at 40px with neutral input.</desc>
<defs>
  <path id="ribbon" d="M586 -30h40c92 0 73 72 176 72h45"/>
  <path id="right" d="@points@"/>
</defs>
<rect width="840" height="746" fill="#d7bf9e"/>
<g stroke-width="10" fill="none">
  <use href="#ribbon" y="-20" stroke="#c18f45"/>
  <use href="#ribbon" y="-10" stroke="#b46233"/>
  <use href="#ribbon" stroke="#a54636"/>
  <use href="#ribbon" y="10" stroke="#793f49"/>
  <use href="#ribbon" y="20" stroke="#425f65"/>
</g>
<g font-family="Fraunces, Georgia, serif" font-weight="bold" font-size="41" letter-spacing="-.6">
  <text x="34" y="61" fill="#ab5139" opacity=".5">Super Mario Bros. World 1-1</text>
  <text x="32" y="59" fill="#211b19">Super Mario Bros. World 1-1</text>
</g>
<g fill="#30221f" font-family="Chivo, Arial, sans-serif" font-size="24">
  <text x="32" y="105">Hold Right from frame 300. Compare with neutral input.</text>
  <path d="M32 129H808 M32 173H808" stroke="#30221f" stroke-width="2"/>
  <path d="M32 218H808 M32 262H808" stroke="#30221f" stroke-opacity=".23"/>
  <g font-size="23" font-weight="bold">
    <text x="32" y="160">Frame</text>
    <text x="32" y="206">RAM diff.</text>
    <text x="32" y="250">Screen diff.</text>
    <text x="32" y="294">X with Right</text>
  </g>
  <g text-anchor="middle" font-size="23">@table@</g>
  <path d="M313 311V334H371M710 334H768V311" fill="none" stroke="#702e22" stroke-width="3"/>
  <text x="541" y="342" fill="#702e22" text-anchor="middle" font-weight="bold">X changes 5 frames later</text>
  <path d="M32 366H808" stroke="#30221f" stroke-width="2"/>
  <text x="32" y="414" font-family="Fraunces, Georgia, serif" font-size="35" font-weight="bold">Mario’s horizontal position</text>
  <g fill="none" stroke="#30221f" stroke-opacity=".32" stroke-dasharray="3 5" stroke-width="1.5">
    <path d="M86 483H606M86 543H606M86 603H606"/>
  </g>
  <g text-anchor="end" font-size="22">
    <text x="76" y="491">100px</text><text x="76" y="551">80px</text>
    <text x="76" y="611">60px</text><text x="76" y="671">40px</text>
  </g>
  <path d="@points@V663Z" fill="#c18f45" opacity=".27"/>
  <use href="#right" fill="none" stroke="#a54636" stroke-width="4.5"/>
  <path d="M86 663H606" stroke="#425f65" stroke-width="4" stroke-dasharray="10 6"/>
  <circle cx="606" cy="@y@" r="8" fill="#702e22"/>
  <rect x="599" y="656" width="14" height="14" fill="#425f65"/>
  <g font-weight="bold" font-size="25">
    <text x="630" y="@yLabel@" fill="#702e22">Right · @right@px</text>
    <text x="630" y="671">Neutral · 40px</text>
  </g>
  <path d="M86 678v9 M326 678v9 M606 678v9" stroke="#30221f" stroke-width="2"/>
  <g text-anchor="middle">
    <text x="86" y="716">Frame 300</text><text x="326" y="716">Frame 330</text>
    <text x="606" y="716">Frame 365</text>
  </g>
</g>
</svg>"##
  let last := data.back!.right
  let y := 663 - 3 * (last - 40)
  layout.replace "@table@" (table data) |>.replace "@points@" (points data)
    |>.replace "@right@" (toString last) |>.replace "@y@" (toString y)
    |>.replace "@yLabel@" (toString (y + 8))

def main (args : List String) : IO Unit := do
  let [source] := args | throw <| IO.userError "usage: lean --run OpeningFigure.lean CSV"
  let data ← IO.ofExcept (samples (← IO.FS.readFile source))
  IO.println (figure data)
