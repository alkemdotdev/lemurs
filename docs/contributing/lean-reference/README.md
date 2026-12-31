# Show the Dash source and proofs

**TL;DR** The [Lean page](../../../site/src/pages/docs/lean.astro) shows the complete model and trace proof with links to their definitions.

[Previous draft](before.webp) · [Current page](page-1080.webp) · [Proof on a phone](proof-390.webp)

## Read the source

Open `/docs/lean/` to read both files in source order. Link to a
declaration by its name, such as `/docs/lean/#withoutIRQ`. A reference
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
