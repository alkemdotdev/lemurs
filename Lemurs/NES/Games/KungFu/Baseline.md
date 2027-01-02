# Kung Fu on NTSC NES · Stop at the far-left stairs after beating Mr. X

**TL;DR** After beating Mr. X, keep moving left and stop the Any% Game A timer when you lose control at the edge.

Checked 2 January 2027 (UTC) for the first trip through all five floors on the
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

| QuickNES event | Two-frame turn | Jump on floor 3 | Both jumps | Both jumps and turn right |
| --- | ---: | ---: | ---: | ---: |
| READY disappears | 487f | 487f | 487f | 487f |
| Mr. X falls | 12,961f | 12,939f | 12,928f | 12,906f |
| Thomas takes the stairs | 13,123f | 13,101f | 13,090f | 13,068f |
| Enemies disappear | 13,125f | 13,103f | 13,092f | 13,070f |
| The rescue message appears | 13,865f | 13,843f | 13,832f | 13,810f |
| Elapsed | 12,638f | 12,616f | 12,605f | **12,583f** |
| Visible time | 3:30.287 | 3:29.921 | 3:29.738 | **3:29.372** |

Each f is one frame. The two knife jumps save 33 frames against the
[two-frame turn](Tools.md). The [faster Giant fight and right turn](Search.md#turn-right-in-the-floor-3-jump)
save another **22 frames** (366ms). Subtract frame 487 from frame 13,070
and use the [Lemurs NTSC clock](Timing.lean)
of 3,579,546 / 59,561 frames per second. Round only the elapsed time.
The knockout would stop the timer 164 frames early. The rescue message
confirms completion 740 frames later. We compare one-player, power-on Game A
inputs with a neutral second port, no resets, no opposing directions and
no lives lost. These are local replay restrictions. Rank by elapsed frames
and keep ties. A TAS cannot enter the human leaderboard.

## Compare the human leaderboard and published tool-assisted runs

| Source | Strongest lead or limit |
| --- | --- |
| Lemurs · [turn right on floor 3](Book/Inputs/reverse.csv) (`ReverseJump`) | **12,583 frames (3:29.372)**. Our fastest local Game A replay beats all five bosses and loses no lives. |
| Lemurs · two stair jumps (`DoubleStairs`) | 12,605 frames (3:29.738). The lethal knife hits on floors 1 and 3 cost no lives. |
| Lemurs · floor 3 jump (`AirStairs`) | 12,616 frames (3:29.921). Adding the floor 1 jump brings the floor 2 load forward by 11 frames and preserves that lead through the finish. |
| [Any% Game A](https://www.speedrun.com/api/v1/leaderboards/yd4oex1e/category/5dw54ndg?embed=players) | [MisterKimble](https://www.speedrun.com/kung_fu/runs/yw9p6q0m) · 3:32.600, verified 27 November 2026 on NTSC NES with an Everdrive N8 Pro. [Video](https://www.youtube.com/watch?v=yOnTE8ePLt4) only. The [pending list](https://www.speedrun.com/api/v1/runs?category=5dw54ndg&status=new) showed one run, [Xaipho’s 3:33.900](https://www.speedrun.com/kung_fu/runs/yw9kn00m) on Mesen 2.1.1. |
| [Joecurr’s TAS](https://www.youtube.com/watch?v=yenPEP7UOTw) | The title reports 3:31.567. Joecurr credits Ouijiiwii for floors 1 and 5, Slackanater for floor 2 and eien86 for floor 4, and played floor 3. The [visible counter comparison](First330/Joecurr/README.md) measures 12,715 frames, 132 more than our 12,583. The video clock and game counter differ. No original inputs are linked. |
| [TASVideos 6908M](https://tasvideos.org/6908M) · [input](https://tasvideos.org/6908M?handler=Download) | eien86 and Phil · 13,256 recorded frames (03:40.570) from power-on. We measured 12,803 frames on the visible clock. Left and Right overlap on 5 frames, so use this as a timing reference only. |
| [toolAssisted.run](https://toolassisted.run/games/nes/kung-fu/) · [archive](https://raw.githubusercontent.com/ToolAssisted-run/archive/main/games/nes/kung-fu/runs/M6908/M6908.bk2) | The only [movie](https://toolassisted.run/runs/M6908/) matches the TASVideos BK2 byte for byte. The [forum](https://forum.toolassisted.run/t/706) and [channel](https://www.youtube.com/watch?v=8fyIiu5rShI) cover that same run. |
| [Submissions](https://tasvideos.org/Subs-List?GameId=45) · [UserFiles](https://tasvideos.org/UserFiles/Game/45) · [game forum](https://tasvideos.org/Forum/Topics/28) · [judging](https://tasvideos.org/Forum/Topics/26809) | 6908M leads the 8 submissions by movie time. The sole UserFile is eien86’s RAM map. No newer complete input surfaced in either thread. |
| [JaffarPlus](https://github.com/ToolAssisted-run/jaffarPlus/tree/4f32530f6f6410665526fc857abc4e9a6845bcbb/examples/nes/kungFu) · [QuickerNES](https://github.com/ToolAssisted-run/QuickerNES) | [The authors](https://tasvideos.org/10077S) report saving 11 frames on floor 1 and 22 frames on floor 3 by shortening the health bonus. The solver examples target individual sections. No stronger complete movie found in GitHub or GitLab searches. |
| [Runs.TAS.Bot](https://runs.tas.bot/runs.html) | No Kung Fu or Spartan X confirmation listed. We have no console verification of these movies. |
| [Speed Demos Archive](https://speeddemosarchive.com/KungFu.html) · [NES World Records](https://jfred99.com/neswrs/) | Frezy_man · 0:03:54, Game A, exact boundaries unclear. The second index links [joecurr’s older 3:33.617](https://www.speedrun.com/kung_fu/runs/z0oo2gez). Both are human runs. |
| [Nico Live RTA](https://niconamarta.sakura.ne.jp/wiki.php?game=%E3%82%B9%E3%83%91%E3%83%AB%E3%82%BF%E3%83%B3X) · [Time Attack](https://w.atwiki.jp/timeattack/pages/37.html) | コールちゃん · 4:15 to the rescue text. `>>829(仮)` · 4:37 to the screen change. Both start at the title screen. The Time Attack page returned HTTP 403 on this check. [茶豆](https://www.nicovideo.jp/watch/sm45299331) reports 4:11 without a matching input. |
| Other searches | No stronger matching input surfaced on Twitch, Bilibili or Twin Galaxies. [MARP](https://replay.marpirc.net/r/kungfum) failed certificate validation. Arcade Kung-Fu Master, Game B, PAL and [keyboard runs](https://www.speedrun.com/kung_fu/runs/zxko72qm) fall outside this comparison. |

## The high knife appears in an earlier Famicom account

In a [ファミコン魂 reply to 藤原光成](https://midilin.cloudfree.jp/midilin/yasuda/famicon_rev/famcon_rev004.php),
the author explains how to climb the invisible stairs (透明階段). Leave
Thomas one hit from death, then jump into a high knife as the floor clears.
[A second Famicom account](https://ameblo.jp/retrogames-play/entry-12783280181.html)
describes stepping into the exit as a knife lands.
[Joecurr’s video](https://www.youtube.com/watch?v=yenPEP7UOTw) inspired
our [earlier test of a knife from behind](Search.md). That grounded hit
delayed the next load by 55 frames. We measured the airborne version on
the US cartridge and timed both jumps together through the first clear.

## Check the original inputs

For the 3:29.372 clear, Lean, native Rust and [QuickNES](Independent/README.md)
agree on the visible start, exit and rescue. The P1 input has 14,234 rows.
The exit clears on frame 13,070. The rescue appears on frame 13,810
and stays visible through the last check on frame 13,850.

For the 3:29.921 and 3:29.738 clears, two QuickNES starts, two rendered
fast replays and one rendered native replay per input agreed on those
same events. In both runs QuickNES counted 720 foreground pixels in the exit area one
frame before the finish and zero on the finish and the next 5 frames.
The stair health byte of 255 marks the lethal hit. These transitions
fall outside the [ordinary bonus model](Model.lean). We timed the full runs.

Each of those two earlier P1 digests covers 14,256 one-byte controller
rows. Lemurs supplies two neutral pictures before row 1. QuickNES and
the headless model differ on row 1 at startup. All 2,048 RAM bytes agree
on every row from 2 through 14,256 in both earlier runs.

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
the input. The two oldest movies require Famtasia. Three earlier
[3:30.287 runs](Tools.md) differ in when and how long Thomas turns right
after the first fight.

| Unpacked input | SHA-256 |
| --- | --- |
| [Turn right · P1](Book/Inputs/reverse.csv) | `e46655e7808ef08e9f990561997392db9ac8449c4d83b87b076144a32a2a0f49` |
| Two jumps · P1 | `97dce51ecbafd4dc807ff930daf20d704e9387c184af5834993299a56f59918f` |
| Floor 3 jump · P1 | `13f867dc0d36d704b922aebb0ade8380d63c25ccdbafeec3e117b690367d3310` |
| [6908M BK2](https://tasvideos.org/6908M?handler=Download) | `46e23086ba9707045cc6612c1a098e36bb58db7ba69a7626ccf903cf2fe15154` |
| [1358M FM2](https://tasvideos.org/1358M?handler=Download) | `395f89a83e462b8cd672109d2d50afe608d3feb1a8451ebcbf198e9f1c80c80c` |
| [340M FCM](https://tasvideos.org/340M?handler=Download) | `b3fb008d8d7298d8c8bddafac2f1eef6036fa7b764f2d4fe4203aee7efbe569d` |

The 2 January refresh found no faster matching input. We checked the
leaderboards and TASVideos archive again and searched for
`"Kung Fu" NES TAS "3:29.372" 12583 joystick improvement`,
`"スパルタンX" TAS ファミコン ナイフ 3分29秒 階段 更新` and
`"成龙踢馆" "FC" TAS 3分29秒 速通`.

Earlier queries included `"Kung Fu" NES TAS "3:29.738" 12605 speedrun improvement joecurr`,
`"Kung Fu" "3:29.921" NES tool assisted speedrun stairs`,
`"スパルタンX" TAS "透明階段" スピードラン ナイフ ジャンプ ファミコン`,
`"Spartan X" "3:29" FC NES TAS final boss staircase damage skip`,
`"Kung Fu" NES TAS eien86 Phil 13256 WIP improvement speedrun 3:40.570 faster`,
`"Kung Fu" "Joecurr" 3:31.567 TAS improvement "Game A" Slackanater`,
`"Kung Fu" NES "3:32" MisterKimble 3:31 moonkick Any% speedrun`,
`スパルタンX ファミコン TAS 更新 3分 2026 ニコニコ` and
`site:bilibili.com "FC" "成龙踢馆" "速通" TAS 3分`.
Refresh the search and replay each new lead twice before ranking it.
