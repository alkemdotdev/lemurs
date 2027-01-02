# Super Mario Bros. on NTSC NES — starting recordings

**TL;DR** Lean and FCEUX reproduced three public Any% movies in 3,389 frames, improving our starting input by 27 frames.

Checked 1 January 2027 for the [World cartridge](cartridge.json).
[runs.json](runs.json) lists the original input hashes, credits and dates.
These are the fastest comparable tool-assisted runs we reproduced.

| Category | Movie files | Ranked count | Clock |
| --- | --- | ---: | --- |
| Any% | [Elián][original], [Elite][elite] and [Elite Plus][plus] | 3,389 frames · 0:56.390 | First Start through World 8 victory, inclusive |
| Any% (no ACE) | [HappyLee · M1715][m1715] | 17,868 frames · 4:57.310 | Full movie from power-on |
| Warpless | [HappyLee and Mars608 · M3728][m3728] | 67,117 frames · 18:36.777 | Full movie from power-on |

[original]: https://gist.githubusercontent.com/AIOvernight/65898d18d25662f37e641ae35c3b9e48/raw/2cc76754920f180c24ee0b3cf2400add8a3910db/3389.fm2
[elite]: https://raw.githubusercontent.com/hoodbroskillson/SMB1-Elite-3389/dd78f082fac1e4eefe0fef1127ad324229277d75/elite-3389.fm2
[plus]: https://raw.githubusercontent.com/hoodbroskillson/SMB1-Elite-3389/dd78f082fac1e4eefe0fef1127ad324229277d75/elite-plus/elite-plus-3389.fm2
[m1715]: https://raw.githubusercontent.com/ToolAssisted-run/archive/356ab895fcfd01440e3d810640516bde65d81c7a/games/nes/super-mario-bros/runs/M1715/M1715.fm2
[m3728]: https://raw.githubusercontent.com/ToolAssisted-run/archive/3c85fd3d6a7f81a071b477424c7e70198326e324/games/nes/super-mario-bros/runs/M3728/M3728.fm2

Any% allows glitches and arbitrary code execution (ACE). The other two
routes finish at the World 8-4 axe. Any% (no ACE) allows Warp Zones.
Warpless requires all 32 stages in order. Review the route separately.
A victory transition alone cannot establish that a player avoided ACE.

## Source comparison

[AIOvernight posted the FM2](https://gist.github.com/AIOvernight/65898d18d25662f37e641ae35c3b9e48/2cc76754920f180c24ee0b3cf2400add8a3910db)
on 26 December 2026. Its SHA-256 matches the copy [RatNES credits to Elián](https://github.com/mikolalysenko/ratnes/blob/255b4129f56b58e6c44c18bc94bae727d0bb9dbf/docs/optimality.md#the-3389-frame-replay)
on 28 December. We count it once. [hoodbroskillson’s two variants](https://github.com/hoodbroskillson/SMB1-Elite-3389/tree/dd78f082fac1e4eefe0fef1127ad324229277d75)
show the closing prompt 1 frame earlier. All three reach victory on the same frame.

| Source | Strongest match or exclusion |
| --- | --- |
| [RatNES inputs](https://github.com/mikolalysenko/ratnes/blob/255b4129f56b58e6c44c18bc94bae727d0bb9dbf/runs/README.md) and [0 FPS](https://0fps.net/2026/12/30/finding-code-execution-in-world-1-2-of-super-mario-bros/) | Both describe Elián’s 3,389 frames and Mikola Lysenko’s [3,416-frame FM2](https://raw.githubusercontent.com/mikolalysenko/ratnes/255b4129f56b58e6c44c18bc94bae727d0bb9dbf/runs/mario-3416.fm2). |
| [TASVideos](https://tasvideos.org/1G) and [toolAssisted.run](https://toolassisted.run/games/nes/super-mario-bros/) | [M1715](https://tasvideos.org/1715M) leads NTSC warps and [M3728](https://tasvideos.org/3728M) leads Warpless. Both archives supply identical copies of each movie. |
| [194 submissions](https://tasvideos.org/Subs-List?GameId=1) and [302 UserFiles](https://tasvideos.org/UserFiles/Game/1) | No faster qualifying input found. [4032S](https://tasvideos.org/4032S) misses the ending, [10555S](https://tasvideos.org/10555S) starts from a save and [10859S](https://tasvideos.org/10859S) changes the game. |
| [Warpless forum](https://tasvideos.org/Forum/Posts/538432) and [HappyLee’s reply](https://tasvideos.org/Forum/Posts/538747) | The proposed 5-1 improvement lacks a faster complete movie. |
| [Runs.TAS.Bot](https://runs.tas.bot/runs.html) and [hardware discussion](https://tasvideos.org/Forum/Posts/546723) | micro500 verified M1715 on console and GhostSonic verified M3728. We could not match a hardware run to the 3,389-frame hash. |
| [HappyLee](https://www.youtube.com/watch?v=mDUmUW346sA), [Speedrun.com](https://www.speedrun.com/smb1) and [SDA](https://kb.speeddemosarchive.com/Super_Mario_Bros./Any%25_Strategy) | M1715 takes 4:57.310 on the movie clock and 4:54.032 on the real-time clock. Human records use different rules. |
| [Warpless notes](https://tasvideos.org/5975S), [Bilibili](https://www.bilibili.com/video/BV1ip411o7Cz/) and [Japanese coverage](https://www.appbank.net/2026/12/26/game/3216228.php) | The Warpless authors saved 41 input rows and reached the goal 42 frames sooner than [M3665](https://tasvideos.org/3665M). The Japanese article covers Lysenko’s earlier Any% run. |
| [M663](https://toolassisted.run/runs/M663/) | Historical Famtasia movie at 60 frames/s. Excluded from ranking. |

<details>
<summary>Search terms and gaps</summary>

We checked public repositories, Gists, forum posts, leaderboards and
video descriptions. Repeat the search before making a record claim.
Some social posts were inaccessible. Private and unindexed work remains unknown.

- `"Super Mario Bros" ratnes "3389" input fm2 download Mikola Lysenko Elián`
- `"スーパーマリオブラザーズ" 56秒 "3389" 入力 TAS 任意コード実行 記録 更新`
- `site:tasvideos.org "Super Mario Bros." "warps" HappyLee NES 17868 2026 improvements`
- `"67117" OR "67116" "SMB1" warpless frame TAS Aknell download`
- `超级玛丽 初代 不跳关 TAS 18分36秒 纪录 更新 全关 HappyLee Mars608 无法跳关`

</details>

### Short recordings and ties

We replayed [20 distinct inputs](survey-2027-01-01.csv) twice each in
FCEUX 2.7.0 and graded the originals with `--engine event-driven --headless`.
The survey uses one-based FM2 rows throughout. It records timing evidence.
Only [reviewed runs](runs.json) can set a baseline.

- All 12 scored inputs matched FCEUX on Start, victory and the closing prompt.
- Seven inputs ended before victory. We continued in FCEUX with neutral
  input to locate the finish. The grader stops at the last recorded row.
- One recording pressed Start on row 15 and entered play on row 36. The
  grader rejected the mismatch.

| Candidate | Movie rows | Victory row | Comparison |
| --- | ---: | ---: | --- |
| [N1](https://github.com/mrwatts88/smb1-tas/blob/f64848d9a9419161930ef735e66d3024da7722ac/docs/experiments/N1-bowser-reroll.md#result) | 17,846 | 17,868 | Victory comes 22 frames after the file ends and 1 frame later than M1715. |
| [DarkMatrix · 6485S](https://tasvideos.org/6485S) | 17,847 | 17,868 | Also 1 frame later than M1715. |
| [Bobo the King](https://tasvideos.org/UserFiles/Info/10250678766083200) | 17,849 | 17,867 | Same victory as M1715, 18 frames after input ends. |
| [Same length, later victory](https://tasvideos.org/UserFiles/Info/72467714410344781) | 17,868 | 17,868 | Ties M1715 on movie time but reaches victory 1 frame later. |
| [7110S](https://tasvideos.org/7110S) and [Aknell’s upload](https://tasvideos.org/UserFiles/Info/638402414833450012) | 17,868 | 17,867 | Match M1715 on both counts. |
| [Aknell’s Warpless upload](https://tasvideos.org/UserFiles/Info/638909616499952431) | 67,117 | 67,116 | Matches M3728 through all 32 stages. Start falls on row 34 with one pad connected. |

The tied recordings still need category review before joining the list
of starting inputs.

## Replay evidence

Set `SMB1_ROM` to your [World image](cartridge.json) and `MOVIE` to an
original FM2. Use [replay](FullGame.lean) to check the catalog hash and
counters. Use [grade](README.md#grade-a-new-full-game-recording) to time
a new file against a reviewed result.

```sh
cargo lemurs replay nes/smb1 --rom "$SMB1_ROM" --movie "$MOVIE"
cargo lemurs grade nes/smb1 --rom "$SMB1_ROM" --input "$MOVIE" --category any
```

### Which clock?

| Observation | Definition |
| --- | --- |
| Ranked frames | `value_frames` in a replay or `value` in a grade. Compare the integer counts before rounding. |
| Movie rows | Every recorded row, including the idle startup row and recorded tail. |
| Start through victory | Victory row minus Start row plus one. Lag counts. |
| Video dots | From the boundary preceding Start to the boundary ending victory, at scanline 240, dot 0. Subtract any part of the last instruction past that boundary. |
| Closing prompt | First of two consecutive pictures showing both lines of the world-selection prompt. Allow up to 900 neutral pictures after the movie to confirm it. |

[FM2 row 2 drives Lean picture 1](../../Playback.md#match-an-fceux-cold-start).
Both counters start at 1. Any% takes **3,430 − 42 + 1 = 3,389 frames**.
Lean counts 302,778,405 video dots at 35,200/189 nanoseconds per dot
and rounds once to 56,390,475,429ns. The source displays 0:56.390.

The [real-time rule](https://www.speedrun.com/smb1/runs/yve0xj6m) starts
on the first picture with 400 in 1-1 and stops on the first picture without
sprites after the 8-4 axe. The grader reports no real-time score.

### Lean results

| Input | Start picture | Victory picture | First closing prompt | Start through victory |
| --- | ---: | ---: | ---: | ---: |
| Elián | 41 | 3,429 | 4,158 | 3,389 frames |
| Elite and Elite Plus | 41 | 3,429 | 4,157 | 3,389 frames |
| ratnes | 41 | 3,456 | 4,184 | 3,416 frames |
| M1715 | 41 | 17,866 | 18,576 | 17,826 frames |
| M3728 | 41 | 67,115 | 67,826 | 67,075 frames |

For each 3,389-frame movie, we checked the Rust native and event-driven
engines against Lean from separate cold starts with `--headless`.
Both matched the observed state and ending on every requested picture.

The earlier comparison covered ratnes, M1715 and M3728. Two Lean
processes agreed on Start, victory and video dots. Of 92,839 RAM snapshots
compared with FCEUX, 92,837 matched on all 2,048 bytes. The remaining
[two samples](#two-samples-straddle-a-sprite-update) straddled sprite writes.

### Independent replay

1. Use a fresh FCEUX 2.7.0 profile, NTSC, legacy video and the original
   controller settings. Check the image and input SHA-256 before replay.
2. Confirm the first Start press enters gameplay. Record the one-based
   movie counter, world, stage and operation mode after each frame.
3. Require a transition from gameplay (mode 1) to victory (mode 2) in
   World 8 during the recording. For the axe routes, check 8-4 on both sides.
4. Check the closing prompt against the cartridge font. Repeat from
   power-on. Compare the route and counters across both runs.

| Input | First play counter | Victory counter | Route observed |
| --- | ---: | ---: | --- |
| All three Any% leaders | 42 | 3,430 | Ending from 1-2 |
| ratnes | 42 | 3,457 | Ending from 1-2 |
| M1715 | 42 | 17,867 | 1-1, 1-2, 4-1, 4-2 and all of World 8 |
| M3728 | 42 | 67,116 | All 32 stages in order |

### Cross-checks

- TetaNES 1.0.0 with the initial blank reset row treated as a marker
  reproduced the M1715 route and 17,826-frame interval twice. Warpless
  diverged in 3-1. A literal initial reset kept both runs in 1-1.
- QuickNES did not progress beyond 1-1 in either movie with the two
  tested reset conventions. These failed attempts cannot confirm either
  time. The published console checks provide independent evidence.
- The [stage grader](Stage.md) still covers World 1-1. Public CI runs the
  [synthetic full-game checks](FullGameTests.lean) without a cartridge.
  Full replays require local files.

## Why Warpless can lose one update in World 3-1

The NES transfers sprite memory on alternating read and write cycles.
The first half-cycle after power-on can vary. A [transfer](https://www.nesdev.org/wiki/DMA)
takes 513 or 514 CPU cycles depending on that alignment. One CPU cycle
moves the video chip by three dots.

In M3728 the game reads the video status register (`$2002`) just as
vertical blanking begins. The video chip sets a flag at scanline 241,
dot 1. Reading the register clears the flag. Mario’s next update
depends on whether the flag is still set when the game enables interrupts.

| First DMA phase | Status read | Frame counter on Lean picture 17,408 | Outcome |
| --- | --- | --- | --- |
| Get | Scanline 241, dot 2 | 80 → 80 | The read clears the flag and the game misses the controller poll. |
| Put | Scanline 240, dot 340 | 80 → 81 | The flag rises after the read. The interrupt runs and the game reads the controller. |

The input file advances in both cases. At the first missed poll,
289 of the 2,048 RAM bytes disagree with the legacy FCEUX recording.
With put first, all 2,048 agree at that boundary. We select that fixed
[boot profile](../../FCEUX.lean) for every replay. The standard
[console](../../Console.md) still uses get first. We never change phase
or add a controller row during a run.

The instruction at `$8178` starts at scanline 240, dot 332 on get first
and dot 329 on put first. Its fourth CPU cycle samples status 11 dots
after the instruction begins. On put first, the interrupt line rises
when the write to `$2000` enables it. On get first, the read already
cleared the flag. The [synthetic controls](../../ConsoleTests.lean)
cover both phases and a read exactly one dot before the flag rises.

FCEUX 2.7.0 also changes the outcome when switching between its legacy
and new video models. The [legacy scheduler](https://github.com/TASEmulators/fceux/blob/a6d03e7968bd77a8156a7c9b628a673753f2f4c6/src/ppu.cpp#L1771-L1799)
finishes a CPU instruction before setting the flag. Its read sees the
flag clear. The new model misses the same poll as get-first Lean.
The [ratnes and Mesen comparison](https://github.com/mikolalysenko/ratnes/blob/a5d8941e4f2c185aede2fd8209c345e8cb60a1ce/docs/compare-sweep.md#L1402-L1432)
also found phase-dependent results. This does not pin the startup
phase of a particular physical console.


### Two samples straddle a sprite update

In Warpless, Lean pictures 40,037 and 47,538 each differ from the
matching FCEUX sample at one byte, `$0230`. FCEUX stopped just before
the store at `$90DC`. Lean had already executed it and stopped at
`$90DE`. After the store all 2,048 bytes agree in both cases. They
also agree on the next picture without changing the replay. This is
a difference in when we observe memory, with no lost update.
