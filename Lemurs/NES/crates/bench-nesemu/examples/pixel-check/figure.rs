//! Draw actual palette codes from the first scroll picture. Use integer pixels
//! and keep labels outside the crop so they never conceal a difference.
use lemurs_nes_tetanes::Frame;
use std::fmt::Write;

fn panel(x: u32, engine: &str, plane: &[u8]) -> String {
    let value = plane[43 * 256 + 255];
    let mut runs = String::new();
    for y in 41..51 {
        let row = &plane[y * 256 + 246..(y + 1) * 256];
        let mut start = 0;
        while start < row.len() {
            let code = row[start];
            let width = row[start..].iter().take_while(|&&p| p == code).count();
            let i = usize::from(code) * 3;
            let rgb = hex::encode(&Frame::NTSC_PALETTE[i..i + 3]);
            writeln!(
                runs,
                r##"<rect x="{start}" y="{}" width="{width}" height="1" fill="#{rgb}"/>"##,
                y - 41
            )
            .unwrap();
            start += width;
        }
    }
    format!(
        r##"<g transform="translate({x} 0)">
<text y="183" font-size="27" font-weight="700">{engine}</text>
<g transform="translate(0 216) scale(32)" shape-rendering="crispEdges">
{runs}</g>
<path d="M288 209h32M328 280v32" stroke="#913d2d" stroke-width="5"/>
<path d="M333 296h45" stroke="#913d2d" stroke-width="3"/>
<path d="M332 296l12 -8v16z" fill="#913d2d"/>
<text x="390" y="305" font-size="26" font-weight="700" fill="#783225">${value:02X}</text>
<text y="564">246 px</text>
<text x="320" y="564" text-anchor="end">255 px</text>
</g>"##
    )
}

pub fn render(lean: &[u8], tetanes: &[u8]) -> String {
    let a = panel(48, "Lemurs Lean", lean);
    let b = panel(568, "TetaNES 1.0.0", tetanes);
    let left = lean[43 * 256 + 255];
    let right = tetanes[43 * 256 + 255];
    format!(
        r##"<svg xmlns="http://www.w3.org/2000/svg" width="1080" height="656" viewBox="0 0 1080 656" role="img" aria-labelledby="title desc" font-family="Chivo,Arial,sans-serif" font-size="19" fill="#30221f">
<title id="title">NES sprite colors at the right edge</title>
<desc id="desc">At x 255 and y 43, Lean reports color ${left:02X} and TetaNES 1.0.0 reports ${right:02X}. Each crop shows the same ten rows and columns at 32 times the original size.</desc>
<rect width="1080" height="656" fill="#d7bf9e"/>
<rect width="1080" height="120" fill="#211b19"/>
<g fill="#f0d6ad">
<text x="48" y="53" font-family="Fraunces,Georgia,serif" font-size="37" font-weight="700">NES sprite colors at the right edge</text>
<text x="48" y="92" font-size="21">NTSC · Scrolling with 64 sprites · First measured frame · Interrupt 25</text>
</g>
<path d="M0 123H216" stroke-width="6" stroke="#c18f45"/><path d="M216 123H432" stroke-width="6" stroke="#b46233"/><path d="M432 123H648" stroke-width="6" stroke="#a54636"/><path d="M648 123H864" stroke-width="6" stroke="#793f49"/><path d="M864 123H1080" stroke-width="6" stroke="#425f65"/>
{a}
{b}
<path d="M48 589H1032" stroke="#6d5544"/>
<text x="48" y="628" font-size="21" font-weight="700">Color at x = 255 px, y = 43 px</text>
<text x="1032" y="628" font-size="20" text-anchor="end">32× crop · Rows 41–50 · TetaNES NTSC palette</text>
</svg>
"##
    )
}
