# Browse the Lean models and NES hardware

**TL;DR** The [Lean reference](../../../site/src/pages/docs/lean.astro) links the source of every Lemurs model and benchmark to its declarations, proofs and callers.

| NES video timing | Search the Lean reference | Read the console model |
| --- | --- | --- |
| ![Select a dot and inspect the hardware.](nes.webp) | ![Open the definition of the next dot.](reference.webp) | ![Follow a link from the console to its devices.](console.webp) |

Open `/nes/` and select **Last dot**. Switch on the odd-frame control.
The last dot moves from 340 to 339. **Read the proof** opens the exact
Lean theorem for the shorter frame. Use the [build instructions](../../../site/README.md#update-the-lean-reference)
to regenerate the source index.

## Dash walkthrough

[Previous draft](before.webp) · [Dash source](page-1080.webp) · [Proof on a phone](proof-390.webp)

## Read the source

Open `/docs/lean/dash/` to read both files in source order. Link to a
declaration by its name, such as `/docs/lean/dash/#withoutIRQ`. A reference
in the code takes the reader to its definition. A declaration name
opens that exact range on GitHub.

Astro highlights the checked-in text at build time. The line numbers
come from CSS. Copying a file keeps the whitespace and final newline.
With JavaScript off, readers can still select text and follow links.

## Update the files

1. After editing [Dash](../../../Lemurs/Toy/Games/Dash/), set
   `dashRevision` in [library.ts](../../../site/src/lib/library.ts)
   to a public commit that contains both Lean files.
2. Compare the local and published files. Update their hashes in
   [dash-docs.ts](../../../site/src/lib/dash-docs.ts) and the source
   revision in [the browser test](../../../site/tests/lean-docs.spec.ts).
3. Update the list in [Docs.lean](../../../Lemurs/Toy/Games/Dash/Docs.lean)
   when a declaration enters or leaves the reference. Regenerate the
   index at the repository root and inspect the diff.

```sh
lake build Lemurs.Toy.Games.Dash.TraceExample
lake env lean Lemurs/Toy/Games/Dash/Docs.lean > site/src/lib/dash-docs.json
git diff -- site/src/lib/dash-docs.json
```

The index records the ranges and dependencies that Lean reports. Inline
links cover names written in the source that also appear in the current
declaration's dependencies. A proof can mention a tactic argument that
does not survive elaboration. For example, follow `noIRQ` to `full`,
then follow `Dash.tick` to see the move.

## Verify the page

Run `npm ci`, `npm run check`, `npm run build` and `npm test` in
`site/`. CI regenerates the index and compares the bytes. The browser
checks both complete files, all 14 declarations, source links, keyboard
navigation, copying and reading with JavaScript disabled.
