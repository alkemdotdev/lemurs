# Grade Super Mario Bros. World 1-1 from power-on

**TL;DR** Replay a local controller recording in Lean and TetaNES to time the first visible World 1-2 card after a deathless World 1-1.

Set `SMB1_ROM` to the [World cartridge](README.md) and `PADS` to a local
binary recording. Run either command from the repository root.

```sh
cargo lemurs grade nes/smb1 --rom "$SMB1_ROM" --input "$PADS"
lake exe smb1-stage "$SMB1_ROM" "$PADS"
```

Both replay programs read the current [cartridge manifest](cartridge.json)
from the workspace root at each launch. The CLI checks that the grader
returned one receipt for the selected game, that both SHA-256 digests
match the supplied files and that the finish falls within the recording.

Success prints one JSON object. Save the original recording, the output
and the checkout revision from `git rev-parse HEAD` together, privately.
An error exits nonzero and awards no time. The [opening comparison](LeanReplay.md)
remains a separate test.

## Digital World 1-1 rules, version 1

- Start both machines fresh with the exact 40,976-byte [image](cartridge.json),
  mapper 0, zero RAM and [NTSC timing](../../Console.md). One byte drives
  controller one for each frame. Controller two stays neutral. No reset,
  save state, extra commands, external observations or implied continuation.
- Supply 1 to 4,096 bytes. From least to most significant bit the buttons
  are A, B, Select, Start, Up, Down, Left and Right. Simultaneous directions
  are legal in this digital category. Physical controller eligibility is a
  separate question.
- Stay neutral until pressing Start alone for one frame on the ready title
  screen. That press must launch a one-player World 1-1 game with three
  lives. Never press Start again or press Select, even in the unused tail.
- Reach player control, then the end-of-level routine. Pipes and flagpole
  tricks are eligible if these events still occur. Remain Mario in World 1.
  A death, lost life, wrong level, interrupted ending or return to the title
  invalidates the attempt.
- Minimize elapsed frames from power-on through the first confirmed card
  picture, counting the first completed picture as frame 1. Count title,
  loading, lag and bonus frames. Equal counts tie only under the same
  game image, profile, category, version and clock.

## Read the finish

The [judge](Stage.lean) checks the game mode and task at `$0770` and `$0772`.
It reads player, lives and number of players at `$0753`, `$075A` and `$077A`.
With world `$075F` at 0, level `$075C` and area `$0760` must advance together
from 0 to 1 after player control and the castle sequence (routine `$000E`,
values 8 and 5). The transition alone earns no time.

World 1-2 must move from loading (task 0, routine 5) to intermission
(task 1, routine 0). Either phase may last several frames. Returning to
loading or entering gameplay before the card disqualifies the run. A
later card cannot repair the missed transition.

The grader reads the font from the verified cartridge and matches all
576 palette indices in the central WORLD 1-2 label. The rectangle starts
at x = 88px, y = 80px and measures 72px × 8px. The next recorded picture
must repeat the label in the same intermission state.

| JSON field | Meaning |
| --- | --- |
| `start_button_frame` | Start press, with the clock already running |
| `transition_frame` | First World 1-2 level and area in RAM |
| `finish_frame`, `value` | First matching card, in elapsed frames |
| `confirmed_frame` | Next matching picture, one frame later |
| `input_frames` | Entire recording, including any unused tail |

The [driver](StageMain.lean) compares all 2,048 work RAM bytes and the
card test with a separate [TetaNES 1.0.0 process](crates/reference/src/stage.rs)
on every frame through confirmation. It also requires every palette index
to agree from the picture before the transition through confirmation.
Earlier picture differences outside the card decision appear in
`earlier_picture_differences` (frames) and `first_picture_difference`.
A private check found 1,039 differing pixels on 80 earlier frames. Two
local experiments isolated the sources in TetaNES 1.0.0.

| Diagnostic change | Remaining differences |
| --- | --- |
| Unmodified reference | 1,039 pixels on 80 frames |
| Restore sprite coverage at x = 255px for origins x = 248–254px | 120 pixels on 16 frames |
| Also exclude stale, out-of-range sprites during pre-render | 0 pixels on 0 frames |

The first change restored 919 sprite pixels at the right edge. The
remaining 120 pixels fell on y = 0px and matched the previous frame’s
sprite data. Both effects occurred on 14 frames. All 12 pictures around
the finish agreed before either change. The grader uses the unmodified
reference. These experiments isolate the disagreement in this replay
and leave physical hardware behavior open.

## Repeat the boundary checks

Run `lake build Lemurs.NES.Games.SMB1.StageTests` without a cartridge.
In the [synthetic sequence](StageTests.lean), RAM changes on frame 5.
The card appears on frame 6 and stays visible on frame 7. Cutting the
recording to 6 frames withholds the time. Keeping all 7 earns 6 frames.
A wrong pixel, one-frame flash or missing castle sequence also fails.

Build `smb1-stage` and run
`lake env lean --run Lemurs/NES/Games/SMB1/RevisionCheck.lean` from the
workspace root. The check changes a synthetic manifest between launches
of the same executable. The old image must fail its hash check and the
new one must reach controller validation.

For a local control, truncate a copy of your recording to exactly
`finish_frame` bytes. Expect “recording ended before card confirmation”.
Keep one more byte and expect the original finish. Never publish private
recordings or emulator dumps.

## Scope and sources

This local checkpoint carries no leaderboard or hardware claim. On
2026-12-31 UTC we checked the [game routine and level labels](https://6502disassembly.com/nes-smb/SuperMarioBros.html)
and the [SDA account of transition timing](https://kb.speeddemosarchive.com/Super_Mario_Bros.).
The delay between flag contact and the next stage can vary. A flag-touch
split, in-game timer or whole-game recording length cannot establish this
checkpoint. The queries were “Super Mario Bros NES 1-1 level ending frame
rule transition speedrun wiki flagpole glitch 1-2” and “Super Mario Bros
NES AreaNumber LevelNumber WorldNumber 075c Flagpole game engine subroutine
04 05”. TASVideos blocked access. We did not establish a comparable record.
