# Taking apart Kung Fu on the NES

**TL;DR** Fourteen chapters trace a 3:30.287 first clear from the US cartridge to the controller, fights, score and last step, with replay controls and the corresponding Lean results.

Start the [development server](../../../../../site/README.md) and open
`/blog/kung-fu/`. The chapters use the [public replay sheets](../film/README.md).
Chapter 13 adds [two frame-by-frame replays](GateReplay/README.md).
Open each Lean section to see
the checked-in declarations. You can read the series without supplying a
cartridge or a recording.

| Part | Read the chapter source | Check the result |
| ---: | --- | --- |
| 1 | [Rebuild the cartridge and look up a US address](program.astro) | [Map](../Decomp/Map.md), [assembly](../Decomp/Disassemble.md) and [C replay](../Decomp/ReplayC/README.md) |
| 2 | [When the game picks the next floor](boot.astro) | [Mode changes](../Decomp/Modes.md) |
| 3 | [Why the health bar lags behind the kick](display.astro) | [Display jobs and pixel checks](../Decomp/Display.md) |
| 4 | [Which press of B beats Mr. X](inputs.astro) | [Controller and attack latch](../Decomp/Dispatch.md) |
| 5 | [Landing 17 frames after a kick](jump.astro) | [Jump arcs](../Decomp/Arc.md) |
| 6 | [How one gap becomes two different numbers](spacing.astro) | [Distance and blocking](../Physics/Geometry.lean) |
| 7 | [When a fighter can enter](spawns.astro) | [Group scheduling](../Decomp/Spawns.md) |
| 8 | [A knife lands on the stairs](knife.astro) | [Projectiles](../Decomp/Knife.md) |
| 9 | [How Thomas makes the Giant’s kick hurt more](bosses.astro) | [Contact order and damage](../Decomp/Boss.md) |
| 10 | [The extra life arrives before the score changes](score.astro) | [Decimal arithmetic](../Decomp/Score.md) |
| 11 | [When arriving later loads the next floor sooner](stairs.astro) | [Timer and bonus](../Route.lean) |
| 12 | [Proving the final step against the US program](proof.astro) | [Per-pixel calls and stair decision](../Decomp/Pixel.md) |
| 13 | [The Wizard trades places with his double](barrier.astro) | [Five boss bounds](../BossBarrier.md), [the double](../Wizard.md), [stair writes](../StairTrace/README.md), [floor changes](../FloorWrites.md) and [searches](../GateSearch.md) |
| 14 | [Leave the undefeated Wizard behind](pass.astro) | [One-frame comparison and full climb](PassReplay/README.md), [final comparison in Lean](../Physics/DoubleExit.lean) |

## Check a change

The [series order](../../../../../site/src/lib/kung-fu-series.ts) supplies the
contents, chapter links and search results. Each chapter supplies its own
title, summary and thumbnail. [Frame](Frame.astro) uses the original sheet
coordinates. [Scenes](Scenes.astro) switches between measured frames.
[Lean](Lean.astro) extracts the named declarations in source order.
The article’s static text should still make sense with scripts disabled.

Run `cargo lemurs check nes/kungfu` from the root. In `site/` run
`npm run check`, `npm run build` and
`npm test -- tests/nes-kungfu-book.spec.ts tests/nes-kungfu-series.spec.ts`.
The [private instructions](../Decomp/README.md) explain which checks
require a local image. Keep recording files, RAM traces, assembly and
generated C outside the public site.
