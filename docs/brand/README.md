# Lemurs style manual

**TL;DR** Pair an ’80s rental sleeve cover with a player’s guide that lets
readers check each move in a replay.

[Illustrated manual](https://lemurs.alkem.dev/style/) · [Ember palette](https://lemurs.alkem.dev/style/#color) · [One-page reference](https://lemurs.alkem.dev/style/reference/) · [CSS and fonts](../../site/src/styles/tokens.css)

Use an ’80s rental sleeve, **Ember** at its original stripe brightness,
**Computer magazine** typography, **Player’s guide** diagrams, **Offset ink**
shadows, **Steady playback** and an **Outline** controller with separate arrows.
Use the game’s own art for visual explanations. Fraunces sets
the headlines. Chivo carries the reading and controls. Start paragraphs at
the normal reading size. Slogans and page layouts remain open for review.

Run the Astro site locally with `cd site`, `npm ci` and `npm run dev`. Then open
`/style/` or `/style/reference/`. The manual includes a draggable cartridge
label on page 2 and a Switchback comparison on page 8. Print in landscape
on US Letter with backgrounds enabled, margins off and scale at 100%.
Keep the PDF at eight pages.

![Five muted stripes curve behind Leaner and his recursive cartridge on the Ember sleeve.](../../site/public/brand/assets/sleeve.webp)

## The idea

A kid kept the game manual. Years later they came back and proved the route.

The draft opens with **“Speedruns you can take apart.”** and uses
**“Lemurs all the way down.”** for the recursive label. Keep slogans on
the sleeve. Give studies descriptive titles that work in search results.

The cover gets the swagger of an ’80s cartridge sleeve. The inside reads like
a well-used math notebook. Draw the reader in with the character, then give
them enough detail to find the trick themselves.

## Choose the artwork

| Space | Use | Keep |
| --- | --- | --- |
| Wide opening | [Ember wordmark](../../site/public/brand/assets/ember-mark.svg) · [Five stripes](../../site/public/brand/assets/ember-ribbon.svg) | Place on the dark sleeve with Leaner in front. See the [manual cover](https://lemurs.alkem.dev/style/#contents). |
| Feature or sticker | [Leaner](../../site/src/assets/cartridge.webp) · 1,254 px × 1,254 px | Transparent square, at least 160 CSS px. Allow one lens width of clear space. |
| Navigation or avatar | [Head](../../site/public/brand/assets/leaner.svg) | 32 px to 128 px. Keep both ears and the red scarf. |
| Tab | [Pixel head](../../site/public/brand/assets/tab.svg) | 16 px. Use the drawn pixel grid. |
| Study cover | [Switchback cartridge](../../site/public/brand/assets/switchback.svg) | Reassemble the game’s own art on the label. Preserve the shell and grip. |

Keep the drawn lettering in the wordmark. For a small header, pair the head
with the name **Lemurs** in type. Write **Lean Emulators with Rust** on first
expansion. Call the mascot **Leaner the Lemur**, then **Leaner**.

### Brief for a new illustration

Start with the approved sticker as the character reference. Give Leaner the
look of someone who has spotted a shortcut and wants a friend to try it.
Draw a gray ring-tailed lemur in warm black brush lines with cream cheeks,
round glasses, yellow eyes and a red scarf. Use the scarf or tail to show
direction. Limit the picture to one action, one prop and one clear silhouette.
Print grain belongs in shadows and broad ink fills. Leave open paper around
the face. Let the five stripes do the work of suggesting an old video sleeve.

For a front view, wrap the paws around the sides of a tall gray NES-style
cartridge. Show the stepped lower edge, recessed ribs on the left, small
downward triangle and label on the right. Keep the label clear. It shows
Leaner holding the same cartridge again. For a running pose, tuck it under
one arm. Omit pencils, QED lettering, literal tape props and hardware logos.
At thumbnail size, check the grip, gaze, ear silhouette and label direction.

### Player’s guide diagrams

Start with the reader’s question. Put the game on the page at the scale
where the answer becomes visible. See [the glider and the hazard](https://lemurs.alkem.dev/style/#figures).

1. **Keep the source.** Save the unmodified full frame, game revision or
   hash, emulator and video settings, inputs, clock and frame number. Use
   cleared assets. Keep private cartridges and save states out of the kit.
2. **Borrow from the game.** Cut out the actual sprites, tiles or backgrounds.
   Rearrange them for covers, articles and explanatory sequences. Keep their
   silhouettes, colors and viewing angle. Say when an image is a montage.
   If the original art is unavailable, label any reconstruction as an
   illustration. Only measure pixels from a verified capture.
3. **Enlarge the evidence.** Give the source rectangle in native coordinates,
   measured right and down from the top left. Use whole-number magnification
   and nearest-neighbor sampling. Show the surrounding frame on demand.
   Keep paper grain, color grading and scanlines off measured pixels.
4. **Show the cause.** Compare the same moment in both runs. Draw removable
   guides from watched values or measured pixels. Label coordinates, units
   and inputs beside the feature. Distinguish the frame when a value changes
   in memory from the first frame where the change becomes visible.
5. **Reveal hidden layers.** Prefer emulator layer controls or an instrumented
   replay. For a modified cartridge, document the exact change and retain the
   unmodified run. Check the program, inputs and relevant state on both runs.
   Recombine layers and compare the pixels. Keep changes to gameplay separate
   and identify any hypothetical outcome.
6. **Check small screens.** Move the caption or use a tighter crop. Keep
   markers distinct by shape or line pattern as well as color. Give the
   observation in prose so it survives grayscale, print and screen readers.

Use a plot when the question is about a quantity across many frames. Label
its scale and units. Define symbols before the first formula. Set expressions
as accessible text or MathML. Preserve exact identifiers in code. A handwritten
[margin note](../../site/public/brand/assets/arithmetic.svg) can repeat a short calculation.

## Ember

The reusable [stylesheet](../../site/src/styles/tokens.css) defines namespaced custom properties
and three local font faces. The fonts live in `site/public/brand/fonts/`.
No external font service or global element reset is required.

| Role | Specification |
| --- | --- |
| Page | Ink `#30221F` on paper `#D7BF9E` |
| Sleeve | Dark brown `#211B19` with a soft highlight `#322826`, lettering `#D4BFA3` and wordmark `#E6CDA6` |
| Five equal stripes, top to bottom | Ochre `#C18F45`, burnt orange `#B46233`, brick `#A54636`, wine `#793F49`, smoky blue `#425F65` |
| Button | Ink fill, wordmark lettering, ochre arrow and red shadow `#AB5139` |
| Text accents | Dark red `#702E22` on paper |

Ink on paper gives 8.61∶1 contrast. Smoky blue on paper gives 3.87∶1,
so use it for lines and markers and set small text in ink. Keep Leaner’s
bright scarf and yellow eyes in the illustration. Preserve native replay colors.

## Let the headline open the page

Leave out eyebrows, numbered section strips, running headers and detached
stat labels. This applies to the site, README, diagrams and illustrations.
Start the first paragraph in the same Chivo size and weight as the rest.
Omit drop caps, oversized initials and decorative first-letter treatments.

Keep numbers with their units. Write “You finish 71 racing ticks sooner than
if you boost immediately.” Put an axis title beside its scale and a control’s
name on the control. Use sentence case and the reading face for both.

Use colons to show **when** something happens (`13:26.333`). For **how
long** it takes, attach each time unit to its number, even in prose.
Write “Hold A for 83ms” or “The new route is 2.067s faster.”

## Offset ink

On paper, set large headlines in cover ink with a crisp paper offset at
`.012em .015em`, followed by a red `#AB5139` offset at `.04em .047em`
and 50% opacity. For smaller headings, use a single red offset at
`.03em .037em` and 40% opacity. Keep both edges hard, with no blur. Give
illustrated cutouts a hard ink offset of `.45cqw .58cqw` followed by a red
`.25cqw .26cqw` offset at 58% opacity. Keep native game frames and measured
figures free of this treatment. The cover retains its existing treatment.

## Type and layout

| Role | Specification |
| --- | --- |
| Headline | Fraunces, 865, SOFT 90, opsz 80, WONK 1, 36 px to 72 px, single leading, −0.013 em tracking, 0.035 em word spacing |
| Section | Fraunces with the same weight, axes and spacing, 32 px on a 35 px line |
| Reading | Chivo, 410, −0.014 em tracking, 18 px on a 27 px line, 55 characters to 70 characters per line, strong emphasis 680 |
| Code and aligned numbers | IBM Plex Mono, 500, 14 px on a 20 px line, right-align numeric columns |

Set the mobile layout first. Keep an 8 px spacing rhythm, 16 px to 24 px page
margins, 44 px controls and a visible keyboard focus state. Use a rule or
whitespace to separate ideas. Save heavy frames for a player or a piece of
box art.

## Steady playback

Start still. Play at the reader’s chosen speed, with equal time for each
recorded frame. Leave pauses to the reader. Let them drag the playhead in
either direction, step one frame at a time and replay the excerpt. A scrub
lands on a paused frame, even if playback was running. With reduced motion,
switch directly to the selected frame.

Use the same frame number to fetch the picture, controller input and watched
values. Draw the actual buttons held on that frame, including an empty pad.
Keep a one-frame press one frame long. In a comparison, give each recording
its own controller and put both on one clock. Name the unit on the playhead.

Give the controller a thin outline and four separate arrow-shaped keys.
Keep **Select** and **Start** spelled out above two short, side-by-side
buttons, with Select on the left. Put **B** and **A** inside the round
buttons. Fill each held button with amber.

## Write so someone can try it

Name the game, relevant character or stage and move in the title. Set the
TL;DR inline in Chivo. Give the action and result in **exactly one sentence**.

| Page | What comes after the answer |
| --- | --- |
| README | One worked example and links to play and reproduce it |
| Study | A comparison or annotated frame, the inputs and a link to the evidence |
| Technical note | The model, assumptions, result and how to check it |

The Switchback example below shows how to compare two recordings on the
same clock. Use it as a writing sample. Publish a competitive result with
its own reproducible inputs, rules and evidence.

### Switchback — Boost past all three hazards

**TL;DR** Wait 1 racing tick before holding Right + A to save 71 racing ticks
compared with boosting immediately.

| Input from race entry | Stalls | Race time | Finish frame |
| --- | ---: | ---: | ---: |
| Hold Right + A immediately | 3 stalls | 408 racing ticks | frame 419 |
| Wait 1 racing tick, then hold Right + A | 0 stalls | 337 racing ticks | frame 348 |

Both trials start with 10 neutral frames, then Start on frame 11.
Racing tick 1 is frame 12. Without a boost the race takes 672 racing ticks,
so the same finish saves 335 racing ticks against that different baseline.

The [finish frame](../../site/public/brand/assets/switchback-frame-348.webp) comes from TetaNES 1.0.0
with its direct palette setting, zeroed work RAM and the delayed inputs.
The timer reads `0151` in hex. The cover rearranges the captured glider on
an illustrated landscape.

At frame 92, racing tick 81, both screens look identical. Both gliders’
noses sit on row 177. The sprite moves up 1 pixel per 4 progress units.

| Boost timing | Distance | Stall remaining |
| --- | ---: | ---: |
| Immediate | 160 progress units | 23 racing ticks |
| Delayed | 161 progress units | 0 racing ticks |

Read progress at `$03–04`, stall at `$0A` and add one to the sprite Y at
`$0200` for the on-screen row.

### How we checked the diagram

The diagram shows the immediate boost. We kept the program and inputs the same.

| Check | What we did |
| --- | --- |
| Layers | We cleared tiles 8–11 for the [track](../../site/public/brand/assets/switchback-92-track.webp) and tiles 1–5 for the [glider](../../site/public/brand/assets/switchback-92-glider.webp). |
| Game state | We compared all 2,048 bytes of work RAM after each frame. Both copies matched the original through the finish in both runs. |
| Crop | We took a 32 px × 32 px crop at x = 152 px, y = 168 px. All 1,024 pixels matched the [original](../../site/public/brand/assets/switchback-92-game.webp) when we put the layers back together. |

To check the crop from the files in this manual, take pixels from the
[glider](../../site/public/brand/assets/switchback-92-glider.webp) wherever its color differs from
the background `#030303`. Elsewhere, take pixels from the
[track](../../site/public/brand/assets/switchback-92-track.webp). Compare the result against the
[original](../../site/public/brand/assets/switchback-92-game.webp). Inside the crop, 109 pixels
come from the glider. It covers 5 of the 32 red hazard pixels.

![Isolating the glider reveals five hidden red pixels on the track.](../../site/public/brand/assets/figure-preview.webp)

## Sources and maintenance

The [diagram preview](../../site/public/brand/assets/figure-preview.webp) shows the figures section
of the manual at an 8× pixel scale. Keep the complete native lossless WebP frames as
the source for measurements. Compare decoded RGBA digests, including invisible
RGB and alpha, when converting them.

For a timing diagram see [both routes at the first hazard](../../site/public/brand/assets/first-hazard.svg)
and the [narrow version](../../site/public/brand/assets/first-hazard-narrow.svg).

Use the [current sleeve](../../site/public/brand/assets/sleeve.webp) for the composition.
Edit the wordmark, ribbon, icons and cartridge shell as vectors. Regenerate
game imagery from source and keep the native frames alongside the figure.
The slider maps each copy of
Leaner onto the next at 17% scale. A new cartridge illustration needs a new
label rectangle and center in [manual-interactions.ts](../../site/src/scripts/manual-interactions.ts).

Leaner’s [original illustration](https://github.com/alkemdotdev/lemurs/blob/fd8cf2b20b8f84ffb18f99b3ee4f4e7c1ac93e26/site/src/assets/cartridge.png)
contains C2PA metadata identifying ChatGPT image generation. Git preserves
that file. The WebP copy preserves the decoded pixels. It does not carry
the original credential. See [the media manifest](../../site/media.toml)
for the original file digest and the decoded pixel digest.

The Latin WOFF2 files are unmodified Fontsource distributions. Retain each
license with its font when copying this kit.

- [Fraunces](../../site/public/brand/fonts/fraunces-LICENSE.txt) — `@fontsource-variable/fraunces` 6.0.2, full variable axes.
- [Chivo](../../site/public/brand/fonts/chivo-LICENSE.txt) — `@fontsource-variable/chivo` 6.0.1, variable weight.
- [IBM Plex Mono](../../site/public/brand/fonts/ibm-plex-mono-LICENSE.txt) — `@fontsource/ibm-plex-mono` 5.3.2, medium.
