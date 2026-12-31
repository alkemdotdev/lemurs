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
is busy. To check the same build after release, run
`LEMURS_TEST_ORIGIN=https://lemurs.alkem.dev npm test`.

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
