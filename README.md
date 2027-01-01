# Lemurs · Lean Emulators with Rust

**TL;DR** Lemurs uses Lean to model how games work and Rust to replay controller inputs and test faster routes.

[![Leaner holds a cartridge with the same scene on its label. Open the Lemurs style manual.](site/public/brand/assets/sleeve.webp)](docs/brand/README.md)

Explore the [Lemurs site](https://lemurs.alkem.dev/) and [style manual](https://lemurs.alkem.dev/style/). To run the site locally, use Node.js 24.22.2, then run `cd site`, `npm ci` and `npm run dev`.

## What makes a run faster?

Suppose you release Right one frame earlier. You cross the line sooner, but
the game waits for the next clock tick to record the finish. Did you save time?

That depends on the event the race uses. A Lemurs result should let you
replay both inputs, inspect the finish and check the answer yourself.

| Question | What to check |
| --- | --- |
| Did both runs start equally? | Game revision, hardware settings and starting state |
| Was the input legal? | The full controller recording and the category rules |
| When did the run finish? | The exact event in the game and the clock that measured it |
| Can someone repeat it? | Replay instructions, expected result and a case that must fail |

## Start here

Run `cargo lemurs check toy/dash` from the root or [check a game from its folder](AGENTS.md#run-a-game-locally).
This toy machine shows why skipping the display can change where you land.
It needs no game image.

Run `cargo lemurs check nes/kungfu` to test the
[Kung Fu stair model](Lemurs/NES/Games/KungFu/) against 598 observations.
With a local NTSC cartridge, you can also replay the first clear through Mr. X.

Run `./check` with Git and Python 3.10 or newer. It works offline.

- [How to contribute](CONTRIBUTING.md)
- [Media sources and evidence](docs/media.md)
- [Repository settings and releases](infra/README.md)
- [MIT license](LICENSE) for original code
