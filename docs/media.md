# Check media before you commit it

**TL;DR** Store raster images as lossless WebP and audio as FLAC, then verify the decoded pixels or samples against the source.

| Content | Keep with its owner | Deliver to the reader |
| --- | --- | --- |
| Diagrams, plots and marks | SVG or data and the generator | Accessible SVG with a short explanation |
| Artwork | Editable original and lossless WebP | Responsive lossless WebP |
| Screenshots and replay sheets | Lossless WebP at the native pixel grid | Unchanged frames, exact crops and controller data |
| Audio | FLAC at the original PCM sample rate, bit depth and channel layout | FLAC for evidence, optional Opus for listening |
| Video | FFV1 in Matroska with native timing and pixel format | MP4 with H.264 and AAC for playback |
| Fonts | WOFF2, version and license | Locally served WOFF2 |

## Convert one image

Install the WebP tools with `brew install webp` or `sudo apt install webp`.
You only need `cwebp` to encode a new file. From the repository root, try
this example with the first hazard in Switchback.

```sh
mkdir -p .local
src=site/public/brand/assets/switchback-92-game.webp
cargo lemurs media inspect "$src"
cargo lemurs media optimize "$src" .local/hazard.webp
cargo lemurs media compare "$src" .local/hazard.webp
```

The encoder accepts a still PNG or lossless WebP. It writes a new file,
checks the dimensions, pixels and ICC profile, then publishes the candidate
at the requested path. It refuses to overwrite an existing file. Use
`--fast` for effort 6 during iteration. The default uses effort 9.
Both use [exact transparent RGB](https://developers.google.com/speed/webp/docs/cwebp).

- Preserve the original, its rights and any embedded provenance. A pixel
  match says nothing about metadata. See [Leaner’s source](brand/README.md#sources-and-maintenance).
- Keep 16-bit sources and animated originals intact. The still-image importer
  rejects both. Use a timed frame sequence to explain a replay.
- Keep game revisions, controller input, clock and frame mapping with each run.
  Enlarge measured pixels by whole steps using nearest-neighbor sampling.
  Browser readback can round partially transparent colors. Check native pixels too.

## Register a source

Put a `media.toml` beside the assets or in their owner’s directory. Paths
start at the manifest. Use the output of `inspect` to fill in the dimensions
and SHA-256 of row-major RGBA8 from the top left, including RGB under zero
alpha. Include `icc_sha256` when the image has a color profile.

```toml
[[source]]
credit = "Cade Brown and Lemurs"
origin = "Switchback, first hazard, frame 92"
rights = "Original Lemurs capture approved for publication"

[source.images]
"public/brand/assets/switchback-92-game.webp" = { width = 256, height = 240, rgba_sha256 = "b8f39ed133495b9c81abf3bdb318bef7b749ecf71cca21247bee2513eefaab8e" }
```

See the [Switchback sheets](../Lemurs/NES/Games/Switchback/media.toml) and
[site credits](../site/media.toml). List SVGs, fonts and Matroska files
in `files` on the source. Use a separate `[source.audio."clip.flac"]`
table for a FLAC file. Record `sample_rate`, `channels`, `bits_per_sample`,
`samples_per_channel` and `pcm_sha256` from `inspect`. The digest covers
interleaved samples, each written as a signed 32-bit little-endian integer.
Give the channel order in the source description.

## Review changes

| Command | What it checks |
| --- | --- |
| `cargo lemurs media check` | Missing credits, duplicate assets, file formats and recorded pixel or audio changes |
| `cargo lemurs media check --base origin/main` | Compare newly converted WebPs to the PNGs at the same path and stem in the base revision |
| `cargo lemurs media stats` | Current file counts and sizes, including new files outside ignored directories |
| `cargo lemurs media stats --base origin/main` | Change in source bytes by media type |
| `cd site && npm run build && npm test` | Built WebP variants, exact replay pixels, input bytes and the 32px × 32px hazard diagram |

CI checks the submitted manifest and compares PNG to WebP conversions
against the base revision. Changing a pixel and then updating its digest
can satisfy the manifest alone. The base check still names the first
mismatched pixel, even at zero alpha.

The automatic comparison pairs files with the same folder and stem,
such as `frames/run.png` and `frames/run.webp`. For a rename, extract the
original with `git show` and run `media compare` on the two paths. Inspect
the origin and any deliberate changes to reference values. Matroska checks
use `ffprobe` to identify codecs. Compare timestamps, pixel format, frame
digests and audio separately before using video as evidence.

Keep small sources in Git. Generate delivery sizes during the site build.
Store large recordings in object storage under a content-addressed key.
Commit the SHA-256, byte count, rights, media properties and retrieval
instructions. Keep normal checks independent of storage credentials.
Never publish commercial game images, saves, raw memory or private inputs.
