# Super Mario Bros. on NTSC NES — starting recordings

**TL;DR** We replayed three public inputs to the ending in FCEUX, and the fastest reported Any% run is 27 frames ahead of the fastest one we could replay.

Checked 31 December 2026 for the [World cartridge](cartridge.json).
Use [runs.json](runs.json) for the input hashes, authors, dates and exact counts.
These are tool-assisted runs. Real-time records use a different clock.

| Category | Fastest report found | Starting input | What the clock counts |
| --- | ---: | ---: | --- |
| Any% | [Elián](https://github.com/mikolalysenko/ratnes/blob/a5d8941e4f2c185aede2fd8209c345e8cb60a1ce/docs/optimality.md#the-3389-frame-replay) · 3,389 frames | [Mikola Lysenko](https://github.com/mikolalysenko/ratnes/tree/a5d8941e4f2c185aede2fd8209c345e8cb60a1ce#best-runs) · 3,416 frames | First Start through victory, inclusive |
| Any% (no ACE) | [HappyLee](https://toolassisted.run/runs/M1715/) · 17,868 frames | M1715 · 17,868 frames | Full movie from power-on |
| Warpless | [HappyLee and Mars608](https://toolassisted.run/runs/M3728/) · 67,117 frames | M3728 · 67,117 frames | Full movie from power-on |

Any% allows glitches and arbitrary code execution (ACE). Confirm that
the game actually displays the ending. Any% (no ACE) uses the final axe
in 8-4 and permits Warp Zones. Warpless goes through all 32 stages in order.
We used the authors’ category declarations and checked the routes. A replay
alone cannot prove the absence of ACE.

## Source comparison

| Source | Strongest result or gap |
| --- | --- |
| [ratnes results](https://github.com/mikolalysenko/ratnes/blob/a5d8941e4f2c185aede2fd8209c345e8cb60a1ce/docs/optimality.md) | Elián · 0:56.390. The team reports its replay on 28 December. The input is private. The public run takes 0:56.839. |
| [0 FPS](https://0fps.net/2026/12/30/finding-code-execution-in-world-1-2-of-super-mario-bros/) | Lysenko credits Elián with the improvement. The author and project describe the same two runs. |
| [toolAssisted.run](https://toolassisted.run/games/nes/super-mario-bros/) | M1715 leads NTSC warps. M3728 leads Warpless. We mapped warps to Any% (no ACE) for this comparison. Its unclassified demo has no timed finish. |
| [TASVideosChannel](https://www.youtube.com/watch?v=siYert4HOSo) and [Warpless publication](https://www.youtube.com/watch?v=TjVwAZRRIZA) | Same two performances. Direct access to TASVideos publications, pending submissions, UserFiles and forum results was incomplete. We could not rule out a newer submission. |
| [Runs.TAS.Bot](https://runs.tas.bot/runs.html) | Console confirmations for HappyLee at 4:57.31 and HappyLee and Mars608 at 18:36.78. Credits go to micro500 and GhostSonic respectively. |
| [HappyLee](https://www.youtube.com/watch?v=mDUmUW346sA) | M1715 takes 4:57.310 by movie time and 4:54.032 on the real-time clock. The re-upload is the same run. |
| [Warpless author notes](https://toolassisted.run/runs/M3728/) and [Bilibili](https://www.bilibili.com/video/BV1ip411o7Cz/) | The movie time rounds to 18:36.78. The authors describe a 42-frame gain at the goal despite a different change in input length. |
| [Speedrun.com](https://www.speedrun.com/smb1) and [SDA](https://kb.speeddemosarchive.com/Super_Mario_Bros./Any%25_Strategy) | Human leaderboards and timing references. Keep their starting picture, controller rules and visual endpoint separate. |
| [M663](https://toolassisted.run/runs/M663/) | Earlier Famtasia recording at 60 frames/s. Retained as history. It leads none of the surveyed categories. |

The search covered SMB1, Super Mario Bros., NES, Famicom, NTSC,
Any%, warps, Warpless, author names and exact times. Representative queries
included `"17,826" "HappyLee" axe Super Mario Bros speedrun timing World 8-4`,
`"Warpless" "67117" Super Mario Bros. TAS TASVideos faster WIP`,
`"Super Mario Bros" "3,389" "Elián" ratnes speedrun improvement`,
`スーパーマリオブラザーズ TAS ワープなし 更新` and
`超级玛丽 初代 不跳关 TAS 18分36秒 纪录 更新 全关 HappyLee Mars608`.
We found no stronger comparable public inputs. Refresh this survey before
making a new record claim. We have no evidence that these times are optimal.

## Replay evidence

Use a fresh FCEUX 2.7.0 profile, NTSC and the unedited FM2 for each
attempt. Match the full image SHA-256 in [cartridge.json](cartridge.json)
and each input SHA-256 in [runs.json](runs.json). The [pinned archive](https://github.com/ToolAssisted-run/archive/tree/e9c77f1f7e975f1d100d0d964fc6ae7e4db3d05b/games/nes/super-mario-bros)
supplied M1715 and M3728. Use the ratnes project revision above for Any%.
Do not load a save state or change the controller log.

| Input | First play counter | Victory counter | Start through victory | Route observed |
| --- | ---: | ---: | ---: | --- |
| ratnes | 42 | 3,457 | 3,416 frames | Ending from 1-2 |
| M1715 | 42 | 17,867 | 17,826 frames | 1-1, 1-2, 4-1, 4-2 and all of World 8 |
| M3728 | 42 | 67,116 | 67,075 frames | All 32 stages in order |

1. Record the movie counter after each frame. Confirm the first Start
   press and entry to play. Watch the world, stage and operation mode.
2. Require play immediately before the first transition to victory, with
   World 8 selected. For the axe finishes, require 8-4 on both sides.
   All three first transitions occurred while the movie was active.
3. Check the next frame and the later ending screen. At 880 frames after
   the transition, each run showed the completed quest and world selection.
   Two cold runs per movie matched on route, counter and ending picture.
   A stalled launch and a process that crashed on exit were discarded
   and rerun. We did not infer real-time finishes from these counters.
4. Count both endpoints for the elapsed clock. Keep the archive’s full
   movie length for the other two categories. Never subtract a constant
   from that length to estimate a visual finish.

### Cross-checks

- TetaNES 1.0.0 with the initial blank reset row treated as a marker
  reproduced the M1715 route and 17,826-frame interval twice. Warpless
  diverged in 3-1. A literal initial reset kept both runs in 1-1.
- QuickNES did not progress beyond 1-1 in either movie with the two
  tested reset conventions. These failed attempts cannot confirm either
  time. The published console checks provide independent evidence.
- These checks use FCEUX. The [Lean stage grader](Stage.md) still covers
  World 1-1. It cannot certify a full game or enforce these records in CI.
