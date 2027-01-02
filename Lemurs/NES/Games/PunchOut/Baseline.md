# Mike Tyson's Punch-Out!! on NTSC NES — starting recordings

**TL;DR** Start a real-time search from danielx's run at 62,785 frames and a game-clock search from McHazard's 4226M at 12:55.73.

Checked 2 January 2027 for the [Japan and USA cartridge, revision 1](cartridge.json).
[splits.csv](splits.csv) holds the fights. [runs.json](runs.json) stays empty
until the Lean reference has replayed a full recording.

## Rules

| | Real time | Game clock |
| --- | --- | --- |
| Start | End of the first picture after power-on | Each bell |
| Finish | Mike Tyson's health reaches 0 for the last time | The last knockdown of each fight |
| Score | Completed pictures in between | Sum of 14 times in the game's own rounding |
| Clock-stop glitch | Allowed | Banned |

Both require 14 wins in order from power-on, each in round 1, without a
password, a reset or a loss. Opposite directions are allowed. 4226M holds
them on 9 rows and danielx on 129 rows. Ties stay ties.

- **Real time** follows cycle-perfect, which counts to the last knockdown.
  toolAssisted.run counts to the last input instead. That gives danielx 62,775
  frames, 10 fewer than ours. A recording can't gain here by ending early.
- **Game clock** follows [Speedrun.com](https://www.speedrun.com/mtpo), which
  adds the 14 in-game times and bans the clock-stop glitch. McHazard
  [aims for](https://tasvideos.org/6741S) in-game time, then real time.

## Line up the recording

BizHawk row 1 drives our second picture. We let one neutral picture pass
first. We tried 4226M with 0, 1 and 2 neutral pictures. With 1, all 14 fights
are won and every knockdown falls on the row cycle-perfect reports from
BizHawk 2.11.1. With 0 and 2 Little Mac loses fights.

| Last knockdown in 4226M | Reported | Our replay |
| --- | ---: | ---: |
| Bald Bull | 26,906 | 26,906 |
| Piston Honda II | 32,630 | 32,630 |
| Soda Popinski | 36,170 | 36,170 |
| Bald Bull II | 40,799 | 40,799 |
| Don Flamenco II | 45,367 | 45,367 |
| Mr. Sandman | 52,490 | 52,490 |
| Super Macho Man | 57,316 | 57,316 |
| Mike Tyson | 63,585 | 63,585 |

The drawn times match all 14 that [TASVideos lists](https://tasvideos.org/4226M).
We also read six of them from the result screen, for fights 2, 3, 6, 7, 12
and 13. Cycle-perfect gives Tyson's memory clock as 1:58.50. The digits in
memory read 1:58.49, and 1:58.50 rounds the fraction behind them.

## Compare the sources

| Source | Strongest match or exclusion |
| --- | --- |
| [toolAssisted.run](https://toolassisted.run/games/nes/mike-tysons-punch-out/) | [M100292](https://toolassisted.run/runs/M100292/) by danielx, 28 December 2026, **leads real time**. Another person reproduced it in BizHawk 2.11.1. The in-game time board is empty. |
| [cycle-perfect](https://github.com/jfulfo/cycle-perfect/tree/13d74759b5727d87d5353c1ca34cc9ef5b368758/punch-out) | jfulfo and Claude changed two fights in 4226M. The last knockdown is on row 63,169, 384 frames after danielx. |
| [TASVideos publications](https://tasvideos.org/Games/PublicationHistory/56) | [4226M](https://tasvideos.org/4226M) by McHazard **leads the game clock** without the glitch at 12:55.73. [Bigbass](https://runs.tas.bot/runs.html) verified a 17:37.84 McHazard run on a console. |
| [Clock-stop branch, 6931M](https://tasvideos.org/6931M) | McHazard, 18:52.918 movie time. Our replay adds up to 12:18.78. The glitch lowers Don Flamenco to 0:11.97, Soda Popinski to 0:31.48, Don Flamenco II to 0:44.48 and Super Macho Man to 0:34.82. A separate category, banned here. |
| [22 submissions](https://tasvideos.org/Subs-List?GameId=56) | No faster qualifying input. [6740S](https://tasvideos.org/6740S) was canceled for 4226M. [5459S](https://tasvideos.org/5459S) starts from a password. |
| [UserFiles](https://tasvideos.org/UserFiles/Game/56) | [DJ_Incendration's FM2](https://tasvideos.org/UserFiles/Info/64589792519317086) of 9 July 2020 ties 4226M on both clocks. See below. [p0008874's movie](https://tasvideos.org/UserFiles/Info/637857034682592864) of 2022 introduced the Piston Honda II ending. Its page says it desyncs, and in our replay Little Mac loses to Soda Popinski. |
| [RatNES](https://github.com/mikolalysenko/ratnes/issues/83) | Tyson from his password in 5,856 frames and the credits by password in 926 frames. Both skip the other fights. |
| [cycle-perfect, Tyson only](https://github.com/jfulfo/cycle-perfect/tree/13d74759b5727d87d5353c1ca34cc9ef5b368758/punch-out-tyson) | Its model search found no Tyson fight that ends before clock frame 2,383. The author calls it searched, not proved. All our replays end on 2,383. |
| [European Punch-Out!!, 6563M](https://tasvideos.org/6563M) | Excluded. It is another cartridge with other timing. The same goes for the European Mike Tyson's Punch-Out!! submission of 4 July 2025. |
| Bears Gaming Den | cycle-perfect cites a [video](https://www.youtube.com/watch?v=3zjOkjKt1ss) claiming 12 of the 14 clock times can't improve. We did not watch it and found no code or data. |

### People play to the game's clock

Keep these apart from tool-assisted runs.

| Board | Best listed time |
| --- | --- |
| [All 14 fights](https://www.speedrun.com/mtpo/runs/y98qv0kz) | Summoning Salt, 14:46.48, 21 August 2023 |
| [Mike Tyson alone](https://www.speedrun.com/mtpo/runs/ydvg5gjy) | Summoning Salt, 1:59.97, 8 February 2025 |

One new full-game run was waiting for verification, at 17:24.74.

### The FM2 tie

The July 2020 FM2 wins on the same picture as 4226M, 63,586 counted from
power-on. Its 14 drawn times match too. In memory King Hippo and Soda Popinski
fall one clock frame later. Our movie reader rejects the file's `port2 2`
header. We replayed a scratch copy with `port2 0` and the same rows. It can
join the run table once the reader accepts the original.

## Replay evidence

All scores here come from the event-driven engine, headless. We graded
M100292, cycle-perfect's run and 4226M twice, each time in a fresh process.
Both grades agree.

The Lean reference checked the start of one recording. We ran it beside the
event-driven engine on 4226M from power-on through Glass Joe's win, movie row
4,015. After each of these 4,016 pictures the CPU cycle count, beam position,
CPU registers and all 2,048 bytes of work RAM agreed. Pixels were not
compared. **Rows after 4,015 and the other recordings rest on the event-driven
engine alone.**

```sh
lake exe nes-punchout "$ROM" --movie "$MOVIE" --fight 1 --engine compare-event-driven --headless
```

| Recording | SHA-256 |
| --- | --- |
| M100292 | `95a57c2d6d658c538d5c5990e8827d324ac130da8be61fac714bf090adc25bf1` |
| cycle-perfect | `8a5b3bdb3aef81e193c0f79cf3217a6cc9a24497bc3032b173cc17583e4944c6` |
| 4226M | `68b4ad727ed8a3b3bfc07711a87e5f106beb7a84b3f1c4453e3a8c921ffe7bfb` |
| 6931M, unpacked BK2 | `6db46fbdba1663018f2ca22c5f8c989c9d73a0f754ffcae1151657eec1ae40cd` |
| DJ_Incendration, unpacked FM2 | `b6f20e8f9e9f3e8a5f524234ea6d88f762f6b431801bf41f680b2f51fa3a8de5` |

## Gaps

- TASVideos forum threads were not read beyond the submission pages.
- Discord servers, private work and videos without inputs remain unknown.
- No Japanese or Chinese source with a matching input surfaced. We searched
  the web and did not search Niconico or Bilibili directly.
- We did not replay any recording on a console or in BizHawk.

<details>
<summary>Search terms</summary>

- `Mike Tyson's Punch-Out!! NES TAS danielx 62775 real time 17:24 improvement December 2026`
- `Mike Tyson's Punch-Out!! TAS "clock stop" OR "in-game time" improvement 2026 Bears Gaming Den King Hippo Mr. Sandman faster than 12:55.73`
- `Summoning Salt Mike Tyson 1:59.97 world record Punch-Out sub 2 minute faster 2026`
- `マイクタイソン・パンチアウト!! ファミコン TAS 最速 更新 2026`
- `マイクタイソンパンチアウト TAS ニコニコ動画 12分55秒 McHazard 更新 WIP`
- `"拳无虚发" OR "泰森拳击" FC TAS 最速 通关 17分 纪录 Punch-Out bilibili`

</details>
