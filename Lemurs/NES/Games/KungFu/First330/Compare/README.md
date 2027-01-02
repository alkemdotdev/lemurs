# Kung Fu · Align both recordings when READY clears on each floor

**TL;DR** Thomas enters the first stairs 51 frames later in the 3:29.372 run but starts the next floor 88 frames sooner than in our replay of [6908M](https://tasvideos.org/6908M) by eien86 and Phil.

[The comparison](../Compare.astro) pairs pictures at the same elapsed
frame count after each floor’s first picture without READY. Frame labels
below the pictures use the original one-based movie rows. The
[recording ledger](../../splits.json) identifies the inputs as `M6908`
and `ReverseJump`. Keep the original five simultaneous Left + Right
rows for this comparison. They exclude 6908M from our standard D-pad
ranking. The quoted 3:29.372 uses the visible exit, not the movie end.

| Floor | 6908M READY clears | Lemurs READY clears | Elapsed frames shown |
| --- | ---: | ---: | --- |
| 1 | Frame 487 | Frame 487 | 1,261f, 1,458f, 1,509f |
| 2 | Frame 3,121 | Frame 3,033 | 1,214f, 1,268f, 1,437f |
| 3 | Frame 6,156 | Frame 6,046 | 1,279f, 1,459f, 1,469f |
| 4 | Frame 8,757 | Frame 8,548 | 1,287f, 1,479f, 1,482f |
| 5 | Frame 11,825 | Frame 11,605 | 793f, 1,303f, 1,465f |

Here f means frames. Across the 1,466 sampled pictures from the fifth
READY edge through the visible exit inclusive, 29 button rows differ.
World X and the walking fraction differ on 409 rows apiece. Both agree
from elapsed frame 1,145 onward. The boss health byte agrees throughout.

## Rebuild from the captures

Supply your original US image as `ROM`. Use `OLD` for the 14,256-row
6908M P1 file, including the neutral tail, and `NEW` for the 14,234-row
reverse-jump P1 file. The normal capture command enforces legal directions.
In a temporary source copy, give **only** the exact 6908M recording a
separate comparison capture. The following changes the input loader of
that temporary copy only. Both captures run from power-on with two neutral
pictures before the first row. Neither capture awards a score.

```sh
set -e
umask 077
game=Lemurs/NES/Games/KungFu
work=$(mktemp -d)
git archive HEAD | tar -x -C "$work"
cargo build --release --locked -p lemurs-nes-kungfu-search --bin capture
target/release/capture "$ROM" "$NEW" paired new 1 14234
python3 - "$work/$game/crates/search/src/bin/capture.rs" <<'PY'
import sys
from pathlib import Path
p = Path(sys.argv[1])
s = p.read_text()
start = 'let (rom, pads) = load(Path::new(image), Path::new(movie))?;'
assert s.count(start) == 1
p.write_text(s.replace(start, '''
    let rom = fs::read(image)?;
    let pads = fs::read(movie)?;
    assert_eq!(hex::encode(Sha256::digest(&rom)), "ba57badd19db565481c5d9d7f86bfa0a919725a9661144d69925f501c9a0f4a1");
    assert_eq!(hex::encode(Sha256::digest(&pads)), "a7128d8f5ddf56eb3c2ea1d456acac3f333b3acbb8124fc6a182c8015802b176");
'''))
PY
cargo build --manifest-path "$work/Cargo.toml" --release --locked -p lemurs-nes-kungfu-search --bin capture --target-dir "$work/out"
"$work/out/release/capture" "$ROM" "$OLD" paired old 1 14256
python3 "$game/First330/Compare/export.py" "$game/splits.json" \
  .local/kungfu/paired/raw/old .local/kungfu/paired/raw/new
```

Use Python 3.11 or later and the WebP command-line tools. The exporter
checks both full input and pixel digests and all ten READY edges. It
packs two 256 px × 240 px pictures per row in a 512 px × 3,600 px sheet
and compares every decoded RGBA byte. Remove the temporary source copy
when you finish. Keep the private inputs and raw captures local.
