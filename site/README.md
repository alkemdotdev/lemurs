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
| Inspect the upload list | `node scripts/release.mjs` |

Tests serve the build on the loopback interface. Set `LEMURS_TEST_PORT` if port 4321
is busy. To check the same build after release, run
`LEMURS_TEST_ORIGIN=https://lemurs.alkem.dev npm test`.

- [Read the style guide](../docs/brand/README.md) or open `/style/` locally.
- [Publish and verify a production build](../infra/README.md#publishing-and-deployment).
