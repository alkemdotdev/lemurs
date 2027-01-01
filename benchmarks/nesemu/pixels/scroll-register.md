# NES vertical scroll in x-nes 0.1.2

**TL;DR** x-nes 0.1.2 kept an old scroll bit that moved the sprite-zero test label up 2 pixels, and clearing that bit restored the expected position in a local build.

![x-nes 0.1.2 matched Lean on 27 of 64 vertical offsets. A separate build with a corrected mask matched all 64.](scroll-register.svg)

The highlighted cell shows the problem. Start at 2 px and ask for 0 px.
Lean stores 0 px. The released x-nes keeps 2 px.

## Compare the register writes

The NES picture processor stores the vertical position within a tile in
three bits called **fine Y**. Two writes to `$2005` set horizontal and
vertical scroll, in that order. Each vertical write must replace all
three bits of fine Y, including any that change from one to zero.

On the [sprite-zero basics test][rom], we traced a vertical write of
`$00` when the temporary scroll register `t` held `$20C0`. The
[x-nes mask][xnes] leaves bit 13 set. The [Lean mask][lean] clears it.

| Build | Mask | Updated `t` | Fine Y | Offsets matching Lean |
| --- | --- | --- | ---: | ---: |
| x-nes 0.1.2 | `$FC1F` | `$2000` | 2 px | 27 of 64 |
| Local x-nes control | `$0C1F` | `$0000` | 0 px | 64 of 64 |

## Check the visible result

We searched each full picture for the [384 pixels of the result label][font].
Both builds read the same result codes from `$00F8`. The table gives
the top-left position of the first complete label, counting from zero.

| Original test | First label | RAM code | x-nes 0.1.2 | Local control |
| --- | --- | --- | --- | --- |
| [Sprite-zero basics][rom] | PASSED on frame 33 | `$01` | (16 px, 46 px) | (16 px, 48 px) |
| [Sprite overflow basics][overflow] | FAILED on frame 9 | `$04` | (16 px, 46 px) | (16 px, 48 px) |

The [sprite checker][checker] requires two consecutive pictures at
(16 px, 48 px). Both released runs timed out after 3,600 frames. With
only the mask changed, the checker recorded a pass on frame 34 and
an overflow failure on frame 10. Moving the text exposed that failure.

The published benchmarks use the unmodified release. These checks
compare software. We have no physical NES recording of these tests.

<details>
<summary>Reproduce the 64 register comparisons without a cartridge</summary>

From the repository root, set the old offset, then write the new one.
Each output row starts with a different old offset from 0 px to 7 px.
The columns request 0 px through 7 px. Each digit gives the stored
offset in pixels. In Lean every row reads `01234567`.

```sh
d=$(mktemp -d)
mkdir "$d/src"
cat > "$d/Cargo.toml" <<'TOML'
[workspace]
[package]
name = "scroll"
version = "0.1.0"
edition = "2024"
[dependencies]
xnes = { package = "x-nes", version = "=0.1.2" }
TOML
cat > "$d/src/main.rs" <<'RUST'
fn main() {
    for old in 0..8 {
        for new in 0..8 {
            let mut p = xnes::ppu::Ppu::new();
            for b in [0, old, 0, new] { p.write_scroll(b); }
            print!("{}", (p.t >> 12) & 7);
        }
        println!();
    }
}
RUST
cargo run --quiet --release --manifest-path "$d/Cargo.toml"

cat > "$d/Scroll.lean" <<'LEAN'
import Lemurs.NES.PPU
open Lemurs.NES.PPU

def main : IO Unit := do
  for old in [0:8] do
    for next in [0:8] do
      let bytes : List UInt8 := [0, old.toUInt8, 0, next.toUInt8]
      let s := bytes.foldl (fun s b => cpuWrite s 0x2005 b) ({ cart := {} } : State)
      IO.print ((s.t >>> 12) &&& 7)
    IO.println ""
LEAN
lake build Lemurs.NES.PPU
lake env lean --run "$d/Scroll.lean"
```

For the control, use a private copy of the same release. On the second
scroll write, preserve only bits 0–4 and 10–11 before inserting the new
vertical position. Leave every other operation unchanged.

</details>

<details>
<summary>Run the original sprite tests</summary>

The [worker lockfile][lock] pins x-nes 0.1.2. The [manifest][manifest]
pins each complete cartridge image. This run returns a nonzero status
for the two timeouts. The other 14 tests depend on those first two.

```sh
d=$(mktemp -d)
cargo build --release --locked --manifest-path benchmarks/nesemu/extra/Cargo.toml \
  --bin bench-xnes --target-dir "$d/worker"
python3 infra/nes_diagnostics.py --fetch --group sprites --engine x-nes \
  --worker "$d/worker/release/bench-xnes" --report "$d/x-nes.json"
```

To locate the label independently, read `Ppu::frame` after each frame
in the [x-nes worker][worker]. Use neutral inputs for 90 frames. Match all
48 px × 8 px against the cartridge font at every possible origin. Repeat
the [PASSED recipe][font] with `FAILED` for the overflow label.

</details>

[xnes]: https://github.com/ChaoswareHQ/x-nes/blob/1b274f3a1e0d82bbc8cba652db764dba9442067d/src/ppu/registers.rs#L109-L120
[lean]: ../../../Lemurs/NES/PPURegisters.lean#L93-L97
[rom]: https://github.com/christopherpow/nes-test-roms/blob/95d8f621ae55cee0d09b91519a8989ae0e64753b/sprite_hit_tests_2005.10.05/01.basics.nes
[overflow]: https://github.com/christopherpow/nes-test-roms/blob/95d8f621ae55cee0d09b91519a8989ae0e64753b/sprite_overflow_tests/1.Basics.nes
[font]: ../../../Lemurs/NES/SpriteDiagnostics.md#reproduce-the-label-without-running-the-emulator
[checker]: ../../../Lemurs/NES/crates/bench-nesemu/src/bin/nes-sprites.rs
[manifest]: ../../../Lemurs/NES/Tests/sprites.sha256
[worker]: ../extra/src/bin/bench-xnes.rs
[lock]: ../extra/Cargo.lock
