# [![Lemurs · Lean Emulators with Rust](docs/brand/readme-cover.webp)](https://lemurs.alkem.dev/)

**TL;DR** We build emulators to find faster speedruns and prove when a record can’t be beaten.

Speedrunners can spend years chasing a single frame. A replay shows that a time is possible. Proving it’s the fastest means ruling out every earlier finish under the same rules.

We started with the [Nintendo Entertainment System](https://lemurs.alkem.dev/nes/). We can replay complete runs and prove timing limits for individual moves. Our next goal is to prove the fastest way through a stage. Eventually, we want to do the same for an entire game.

[Games](https://lemurs.alkem.dev/games/) · [Guide](https://lemurs.alkem.dev/guide/) · [Docs](https://lemurs.alkem.dev/docs/) · [Contribute](https://lemurs.alkem.dev/guide/contribute/)

## From a record to a proof

- **Prove a limit.** We [model consoles and games in Lean](https://lemurs.alkem.dev/docs/lean/), a programming language that checks mathematical proofs. A proof can show that no legal sequence of inputs reaches the goal before a given frame.
- **Find a faster run.** Our Rust tools replay controller inputs, compare routes and measure how much time a change saves at the finish.

![A stronger proof raises the minimum time. A faster replay lowers the best known time. The fastest possible finish lies between them.](docs/brand/speedrun-bounds.svg)

When a run matches that lower bound, it’s optimal for that model and rule set.

## Elián uses controller 2 for five frames in Super Mario Bros.

[Open Elián’s Any% replay on frame 3,426](https://lemurs.alkem.dev/nes/games/smb1/replay/?run=elian&frame=3426). Step back one frame and controller 2 goes idle. It sends inputs from frame 3,426 through frame 3,430, when the game enters victory mode.

[![The gold column shows both controllers on frame 3,426 of Elián’s Super Mario Bros. Any% replay.](docs/contributing/smb1-replay/controllers-1260.webp)](https://lemurs.alkem.dev/nes/games/smb1/replay/?run=elian&frame=3426)

We tried four changes on controller 2, toggling A or B on either frame 3,429 or frame 3,430. Three recordings ended before victory. The fourth stopped the CPU. [None of the four edits saved a frame](Lemurs/NES/Games/SMB1/Search.md).

You can inspect the inputs without a ROM. For synchronized video, open your own copy of Super Mario Bros. (World). The file stays in your browser.

## Explore the project

| Area | Start here |
| --- | --- |
| Speedruns | [See how the first four floors of Kung Fu save 165 frames](https://lemurs.alkem.dev/nes/games/kungfu/articles/first-clear/). |
| Emulation | [Step through an NES program](https://lemurs.alkem.dev/docs/nes/) or [compare emulator speed and accuracy](https://lemurs.alkem.dev/docs/nes-benchmarks/). |
| Mathematics | [Read the Lean proof that Dash can skip drawing with interrupts off](https://lemurs.alkem.dev/docs/lean/dash/#withoutIRQ). |

## Check a game locally

Install Git, [Rust](https://rustup.rs/) and [Lean](https://lean-lang.org/install/). These checks need no game cartridge.

```sh
git clone https://github.com/alkemdotdev/lemurs.git
cd lemurs
cargo lemurs list
cargo lemurs check nes/kungfu
```

Expect `nes/kungfu: 10 cases passed`. To work on one game, run the check from its directory.

```sh
cd Lemurs/NES/Games/KungFu
cargo lemurs check
```

[Contribution guide](CONTRIBUTING.md) · [Style manual](https://lemurs.alkem.dev/style/) · [MIT license for original code](LICENSE)
