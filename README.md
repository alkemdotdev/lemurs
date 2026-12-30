# Lemurs · Lean Emulators with Rust

**TL;DR** Lemurs uses Lean to model how games work and Rust to replay controller inputs and test faster routes.

[![Leaner holds a cartridge with the same scene on its label. Open the Lemurs style manual.](docs/brand/assets/sleeve.png)](docs/brand/README.md)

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

We're starting with one platform and one game. This repository contains
the checks contributors will use. It includes no games yet.

Run `./check` with Git and Python 3.10 or newer. It works offline.

- [How to contribute](CONTRIBUTING.md)
- [Repository settings and releases](infra/README.md)
- [MIT license](LICENSE) for original code
