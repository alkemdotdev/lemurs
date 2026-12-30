# Check media before you commit it

**TL;DR** Serve illustrations as lossy WebP, keep exact images as lossless WebP and preserve audio samples in FLAC.

| Content | Keep with its owner | Deliver to the reader |
| --- | --- | --- |
| Diagrams, plots and marks | SVG or data and the generator | Accessible SVG with a short explanation |
| One-off photo or illustration | One lossy WebP | Serve the same file |
| Reusable artwork | Editable original and lossless WebP master | Responsive lossy WebP, starting at quality 85 |
| Screenshots and replay sheets | Lossless WebP at the native pixel grid | Unchanged frames, exact crops and controller data |
| Audio | FLAC at the original PCM sample rate, bit depth and channel layout | FLAC for evidence, optional Opus for listening |
| Video | FFV1 in Matroska with native timing and pixel format | MP4 with H.264 and AAC for playback |
| Fonts | WOFF2, version and license | Locally served WOFF2 |

## Add a one-off picture

A blog photo or decorative illustration needs just one WebP. Start at
quality 85 and inspect it at the size readers will see. If you already
have a suitable WebP, use it directly. For example, save a photo as
`site/public/art/meetup.webp`, then add this entry to `site/media.toml`
with the actual credit and permissions.

```toml
[[source]]
credit = "Example photographer"
origin = "Photo from the meetup"
rights = "Photographer approved publication on the Lemurs site"
artwork = ["public/art/meetup.webp"]
```

Link to `/art/meetup.webp` from the page. Group additional pictures under
the same credit when they share the same origin and rights. The checker
decodes each file and checks for duplicates. You can omit a separate
master, dimensions and pixel digest.

To convert a photo once, use `cwebp -q 85 meetup.jpg -o meetup.webp`
with a new output path. Run `cargo lemurs media inspect meetup.webp` to
see the encoding and dimensions. The `optimize` command below is for
lossless conversions.

If a reader needs to count pixels, compare frames or inspect a screenshot,
use [an exact source](#register-a-source). Keep the editable source for
art that needs future sizes or revisions, such as Leaner.

## Choose an illustration size

Use [the artwork settings](../site/src/lib/artwork.ts) for the homepage
and blog. Astro resizes the master and encodes the result once. Check
what the browser selects with `img.currentSrc` at each viewport. Keep
generated variants out of Git.

The same 390×844px Chromium viewport at 1× selected a 320px image in
both builds. Inspect the scarf edge and the tiny cartridge label.
These two 179×180px screenshots preserve the rendered differences.

| Lossless delivery · 111,484B | Quality 85 · 36,352B |
| --- | --- |
| ![Leaner before compression](contributing/webp/lossless.webp) | ![Leaner with lossy WebP delivery](contributing/webp/quality-85.webp) |

For a full-resolution zoom, screenshot or replay, serve the native file
directly. The [site tests](../site/tests/webp.spec.ts) check the original
sticker and public files byte for byte. Among generated variants, only
marked Astro illustrations can use lossy WebP.

## Convert an exact image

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
start at the manifest. For exact images, use `inspect` to fill in the dimensions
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
| `cargo lemurs media check --base origin/main` | Compare same-stem PNG conversions and reject moving a pinned image to `artwork` at the same path |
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
