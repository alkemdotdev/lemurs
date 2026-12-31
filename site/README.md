# Run the Lemurs website

**TL;DR** Use the Node version in `.nvmrc` and run `npm ci` and `npm run dev` from this directory.

Astro builds a static site. Keep the pages and shared components here.
Put game articles and replay evidence [beside their game](../Lemurs/NES/Games/Switchback/).
Only named frame sheets and the public trace go into the replay download.

| Task | Command |
| --- | --- |
| Edit pages | `npm run dev` |
| Check types | `npm run check` |
| Build the release | `npm run build` |
| Install the browser once | `npx playwright install chromium` |
| Test the build with Chromium | `npm test` |

Tests serve the build on the loopback interface. Set `LEMURS_TEST_PORT` if port 4321
is busy.

- [Read the style guide](../docs/brand/README.md) or open `/style/` locally.
- [Check automatic deployment](../infra/README.md#publishing-and-deployment).

## Check the NES measurement guide

Open [the guide](src/pages/guide/nes-measurements/index.astro) at
`/guide/nes-measurements/`. Astro assembles the [original Latch cartridge](../Lemurs/NES/Instruments/Latch/)
with the pinned WebAssembly versions of ca65 and ld65. The build checks
its SHA-256 against the record schema before it writes the download.
No local ROM or system assembler is needed.

Open [the TetaNES record](../Lemurs/NES/Instruments/Latch/tetanes.json)
with **Open saved JSON**. The page should mark POST, LATE and CROSS in
the Lean column. Download the JSON and reopen it to repeat the comparison.
The page keeps the data in the tab. The [desktop and mobile tests](tests/nes-measurements.spec.ts)
repeat this workflow offline and check that invalid files leave the form intact.

## Check a release

`npm run build` checks only the finished `dist/` tree for hidden files, links,
unexpected file types, iNES headers and common local paths. A save copied
from `public/` fails the build. The original Latch cartridge needs both its
exact route and its [reviewed SHA-256](scripts/public-output.ts). Review new
formats and cartridge revisions here. The check cannot identify arbitrary
private data inside an allowed format.

After deployment, build the same revision locally and run
`node scripts/smoke.ts https://lemurs.alkem.dev`. This optional check compares
HTTP status, content type and bytes for the Switchback trace, one frame sheet
and any built WebAssembly modules. It also checks the status and bytes of
Latch when present. To test interactions on the live site, run
`LEMURS_TEST_ORIGIN=https://lemurs.alkem.dev npm test`.
