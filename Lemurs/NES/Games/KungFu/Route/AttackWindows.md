# Kung Fu · Late input changes miss the ordinary stairs by 1 frame

**TL;DR** With the 3:30.287 opening, no combination of inputs in two tested windows can save a bonus cycle on floors 1 or 4 under ordinary movement and stair rules.

The [airborne knife route](EarlyGiant.md) shows why the last qualification
matters. Change how Thomas enters the stairs and even a **later** entry
can bring the next floor forward. We used the ordinary deadlines only to
screen for improvements that keep those rules.

| Floor | Keep inputs through | Try all controls | Last useful stair entry | First possible entry from the last surviving positions |
| --- | ---: | --- | ---: | ---: |
| Staff fighter | Frame 1,734 | Frames 1,735–1,756 | Frame 1,959 | Frame 1,960 |
| Wizard | Frame 9,875 | Frames 9,876–9,895 | Frame 10,075 | Frame 10,076 |

These are lower bounds. They grant free passage after the last tested frame.
They do not establish that Thomas can reach either entry frame.

## The staff fighter’s floor admits a faster exit outside the model

Thomas is still at world x = 309 px with fraction 224/256 on frame
1,756 across all the tested inputs. In the direction of travel that
places him at x = 308⅛ px. He needs 204 full walking updates to cross
x = 79 px, and the earlier window allows only 203 updates.

The [staff fighter search](Staff.md) also tried keeping the boss alive
and moving him off screen. The ordinary removal code skips his slot.
The way to save time here was to change the stair sequence itself.

## Thomas can move sooner if he leaves the Wizard alive

Keep the original third low punch on frame 9,875. The Wizard has 23 health
points. Every one of the next 46,656 three-frame input sequences hits on
frame 9,878, leaving him with 10 points. The first knockout in these
branches comes on frame 9,888. The fireball costs Thomas 18 points on
frame 9,889 and leaves 1 point.

On frame 9,892, every branch that already beat the Wizard misses the
deadline, even with free passage afterward. The surviving branches can
still move. On frame 9,895 the furthest of those branches reaches
x = 1,509⅝ px, with the Wizard still alive. It would need
**x = 1,510½ px**, another ⅞ px, to have any chance of making the
earlier stairs. One more unit of 1/256 px matters at that boundary.

Compare the [8-frame gap between the Wizard’s last two hits](Wizard.md).
That play changes the third punch before this window starts. The
earlier [two-jump-kick bound](Boomerang.md) and the
[live Giant](GiantWall.md) leave other routes open as well.

## Check every controller row twice

The [C++ search](NativeWindows.cpp) runs the compiled headless game.
The separate [Rust check](EmulatedWindows.rs) runs the fast NES. Each
starts from power-on and requires the exact checked prefix. Use the raw
one-player input bytes from the [two-frame turn](../Tools.md). The emulator
receives two neutral pictures before the first input row. The headless
runner handles startup internally.

Each surviving state forks into 36 legal choices per update. A hash selects
possible matches. Each engine compares **all** of its own state before
combining branches on the same row. The native matcher compares all
2,048 RAM bytes and every saved register and clock field. The emulator
also keeps device state, so it can split states that the native engine joins.

| Window | Possible input sequences | Headless updates | NES updates |
| --- | ---: | ---: | ---: |
| Staff fighter | 36²² | 163,116 updates | 280,224 updates |
| Wizard | 36²⁰ | 112,032 updates | 204,264 updates |

These totals exclude the unchanged prefix. Each state carries the number
of input histories that reach it. When a prefix misses the deadline, the
search counts all 36 extensions of it at each remaining row. No such
extension can make up the lost distance under the
[Lean bound](AttackWindows.lean). At every depth the sum of rejected and
retained multiplicities must equal 36 raised to the depth.

Both programs independently grouped the reached states by the two X
bytes, walking fraction, walk request, recovery timer, player and boss
health, player action and pose. All **139 groups** and their multiplicities
matched across 42 rows. A histogram compares distributions. Identical
counts cannot establish that each individual input took the same path.
The Lean theorem checks the mathematical cutoff, with the snapshots and
ordinary crossing supplied as assumptions.

## Reproduce the comparison

Set `ROM` to the US cartridge and `BASE` to the private 3:30.287 P1 file.
Use Python 3, a C++17 compiler with 128-bit integers and the headless
build tools. Linux also needs the OpenSSL development library.

```sh
game=Lemurs/NES/Games/KungFu
mkdir -p .local
out=$(mktemp -d .local/windows.XXXXXX)
python3 -B "$game/Headless/build.py" "$out"
python3 -B "$game/Route/check_windows.py" "$ROM" "$BASE" "$out"
lake build Lemurs.NES.Games.KungFu.Route.AttackWindows
```

For the second pass, use a checkout that includes the
[exact NES state comparison](https://github.com/alkemdotdev/lemurs/pull/102)
and append `--compare` to the checker command. It builds the Rust comparator
against that engine outside the default Cargo targets. Earlier engines can
still run the first pass. The checker requires the saved SHA-256 of the
weighted result in either mode. Inputs and full states stay local.
