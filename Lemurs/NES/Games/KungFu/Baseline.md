# Kung Fu on NTSC NES · Stop at the far-left stairs after beating Mr. X

**TL;DR** After beating Mr. X, keep moving left and stop the Any% Game A timer when you lose control at the edge.

Checked 1 January 2027 for the first trip through all five floors on the
[US cartridge](cartridge.json). The [Speedrun.com rules](https://www.speedrun.com/api/v1/categories/5dw54ndg)
start the clock when you gain control as the main music begins. The human
board requires video and a standard D-pad. Moonkicks need a controller
camera. It excludes turbo, save states and movie playback.

## Time the run from READY disappearing to the last enemies vanishing

Start on the first picture without READY on floor 1. Stop on the first
picture without enemies at the exit. [davidtki](https://www.speedrun.com/kung_fu/runs/m7gnqlem)
describes stepping to the disappearance of the enemies.
[hirexen’s timing correction](https://www.speedrun.com/kung_fu/runs/yon8k40z)
uses the start of control. The rules specify control changes and leave the
exact pictures open. These visible cues are our approximation.

| Two-frame turn after the staff fight · QuickNES | Frame from power-on |
| --- | ---: |
| READY disappears | frame 487 |
| Mr. X falls in the game state | frame 12,961 |
| Thomas enters the stair sequence | frame 13,123 |
| Enemies disappear | frame 13,125 |
| The full rescue message appears | frame 13,865 |

[The full run](Search.md) takes **12,638 frames** (13,125 − 487), or 3:30.287
at the [NTSC rate](https://tasvideos.org/10077S).
The knockout would stop the timer 164 frames early. The rescue message
confirms completion 740 frames later. We compare one-player, power-on Game A
inputs with a neutral second port, no resets, no opposing directions and
no lives lost. These are local replay restrictions. Rank by elapsed frames
and keep ties. A TAS cannot enter the human leaderboard.

## Compare the human leaderboard and published tool-assisted runs

| Source | Strongest lead or limit |
| --- | --- |
| [Any% Game A](https://www.speedrun.com/api/v1/leaderboards/yd4oex1e/category/5dw54ndg?embed=players) | [MisterKimble](https://www.speedrun.com/kung_fu/runs/yw9p6q0m) · 3:32.600, verified 27 November 2026 on NTSC NES with an Everdrive N8 Pro. [Video](https://www.youtube.com/watch?v=yOnTE8ePLt4) only. The [pending list](https://www.speedrun.com/api/v1/runs?category=5dw54ndg&status=new) was empty. |
| [Joecurr’s TAS](https://www.youtube.com/watch?v=yenPEP7UOTw) | The title reports 3:31.567. Joecurr credits Ouijiiwii for floors 1 and 5, Slackanater for floor 2 and eien86 for floor 4, and played floor 3. No original input linked. Our reconstruction takes 12,715 frames. It cannot verify the original. |
| [TASVideos 6908M](https://tasvideos.org/6908M) · [input](https://tasvideos.org/6908M?handler=Download) | eien86 and Phil · 13,256 recorded frames (03:40.570) from power-on. We measured 12,803 frames on the visible clock. Left and Right overlap on 5 frames, so use this as a timing reference only. |
| [toolAssisted.run](https://toolassisted.run/runs/M6908/) · [archive](https://raw.githubusercontent.com/ToolAssisted-run/archive/main/games/nes/kung-fu/runs/M6908/M6908.bk2) | The BK2 matches the TASVideos download byte for byte. The [forum](https://forum.toolassisted.run/t/706) and [channel](https://www.youtube.com/watch?v=8fyIiu5rShI) cover that same run. |
| [Submissions](https://tasvideos.org/Subs-List?GameId=45) · [UserFiles](https://tasvideos.org/UserFiles/Game/45) · [game forum](https://tasvideos.org/Forum/Topics/28) · [judging](https://tasvideos.org/Forum/Topics/26809) | 6908M leads the 8 submissions by movie time. The sole UserFile is eien86’s RAM map. No newer complete input surfaced in either thread. |
| [JaffarPlus](https://github.com/ToolAssisted-run/jaffarPlus/tree/4f32530f6f6410665526fc857abc4e9a6845bcbb/examples/nes/kungFu) · [QuickerNES](https://github.com/ToolAssisted-run/QuickerNES) | [The authors](https://tasvideos.org/10077S) report saving 11 frames on floor 1 and 22 frames on floor 3 by shortening the health bonus. The solver examples target individual sections. No stronger complete movie found in GitHub or GitLab searches. |
| [Runs.TAS.Bot](https://runs.tas.bot/runs.html) | No Kung Fu or Spartan X confirmation listed. We have no console verification of these movies. |
| [Speed Demos Archive](https://speeddemosarchive.com/KungFu.html) · [NES World Records](https://jfred99.com/neswrs/) | Frezy_man · 0:03:54, Game A, exact boundaries unclear. The second index links [joecurr’s older 3:33.617](https://www.speedrun.com/kung_fu/runs/z0oo2gez). Both are human runs. |
| [Nico Live RTA](https://niconamarta.sakura.ne.jp/wiki.php?game=%E3%82%B9%E3%83%91%E3%83%AB%E3%82%BF%E3%83%B3X) · [Time Attack](https://w.atwiki.jp/timeattack/pages/37.html) | コールちゃん · 4:15 to the rescue text. `>>829(仮)` · 4:37 to the screen change. Both start at the title screen. [茶豆](https://www.nicovideo.jp/watch/sm45299331) reports 4:11 without a matching input. |
| Other searches | No stronger matching input surfaced on Twitch, Bilibili or Twin Galaxies. [MARP](https://replay.marpirc.net/r/kungfum) failed certificate validation. Arcade Kung-Fu Master, Game B, PAL and [keyboard runs](https://www.speedrun.com/kung_fu/runs/zxko72qm) fall outside this comparison. |

## Check the original inputs

Two fresh QuickNES runs retained Left + Right on one-based rows 1,792,
1,810, 7,505, 7,523 and 7,565 of 6908M. Both reached the visible exit on
frame 13,290 from frame 487. Filtering the pad changes the RAM trace.

We also tested the [earlier publications](https://tasvideos.org/Games/PublicationHistory/45).
[Phil’s 1358M](https://tasvideos.org/2401S) uses FCEUX 2.1.1 and targets
in-game time. Its 13,290-row FM2 contains no state, commands or opposing
directions. From power-on, Lemurs and two FCEUmm runs (`dac51b8`) matched all
five READY cues, knockouts, stairs and health readings. READY disappears on
frame 489. The visible exit on frame 13,325 gives **12,836 frames** (3:33.582).
The rescue appears on frame 14,065. Keep the original row 1 as picture 1.
QuickNES lost a life on frame 1,113. TetaNES 1.0.0, Nestopia and Mesen
lost a life on frame 1,356. Use 1358M as the public replay example.

[Deviance’s 340M](https://tasvideos.org/676S)
uses FCEU 0.98.12. Both QuickNES runs of its 13,353 rows lost a life on
frame 2,246. Check the original cores before attributing either failure to
the input. The two oldest movies require Famtasia. Our [three fastest
verified runs](Tools.md) differ in when and how long Thomas turns right
after the first fight. All three recordings are private.

| Unpacked input | SHA-256 |
| --- | --- |
| [6908M BK2](https://tasvideos.org/6908M?handler=Download) | `46e23086ba9707045cc6612c1a098e36bb58db7ba69a7626ccf903cf2fe15154` |
| [1358M FM2](https://tasvideos.org/1358M?handler=Download) | `395f89a83e462b8cd672109d2d50afe608d3feb1a8451ebcbf198e9f1c80c80c` |
| [340M FCM](https://tasvideos.org/340M?handler=Download) | `b3fb008d8d7298d8c8bddafac2f1eef6036fa7b764f2d4fe4203aee7efbe569d` |

Queries included `"Kung Fu" NES TAS eien86 Phil 13256 WIP improvement speedrun 3:40.570 faster`,
`"Kung Fu" "Joecurr" 3:31.567 TAS improvement "Game A" Slackanater`,
`"Kung Fu" NES "3:32" MisterKimble 3:31 moonkick Any% speedrun`,
`スパルタンX ファミコン TAS 更新 3分 2026 ニコニコ` and
`site:bilibili.com "FC" "成龙踢馆" "速通" TAS 3分`.
Refresh the search and replay each new lead twice before ranking it.
