# Kung Fu · Find a routine in assembly and C

**TL;DR** Both source files carry the same 451 notes covering all 378 named instruction starts.

Links open at the comment above the instruction. Visits count executions at that
address in the [original ten cases](../Coverage.md). Zero means unobserved in those cases.
A dash means the address has no separate count. An entry can be an internal branch target.
The names are interpretations. See [working memory](Memory.md) for references by field.

Edit [Notes.tsv](Notes.tsv) and run [the checker](../check_source.py) with `--write`
to refresh these links. See [the map](../Map.md) for credits and limits.

## Start the machine and prepare the first floor

| CPU | Label and behavior | Visits | Source |
| --- | --- | ---: | --- |
| `$8258` | `Reset`<br>Wait for two vertical blanks before initializing RAM, then enable NMI to drive the game. | 10 | [Assembly](kungfu.s#L740) · [C](kungfu.c#L1199) |
| `$8287` | After clearing page `$06`, the loop reloads A from the page number and fills page `$07` with `$07`. | — | [Assembly](kungfu.s#L771) · [C](kungfu.c#L1254) |
| `$8298` | A valid warm boot signature leaves the top scores at `$0510` intact by starting the clear at offset `$0F`. | — | [Assembly](kungfu.s#L781) · [C](kungfu.c#L1272) |
| `$82D3` | The main thread spins here while NMI drives each game update. | — | [Assembly](kungfu.s#L810) · [C](kungfu.c#L1326) |
| `$82D6` | `Nmi`<br>Copy the previous sprite buffer to OAM and send one PPU job before polling the pads and running the mode. | 135,450 | [Assembly](kungfu.s#L813) · [C](kungfu.c#L1331) |
| `$8319` | Unless pause or its lock freezes the clocks, the slow timers tick once every 11 frames. | — | [Assembly](kungfu.s#L843) · [C](kungfu.c#L1376) |
| `$8338` | The pads and the 8-byte random state still update while the game timers are frozen. | — | [Assembly](kungfu.s#L862) · [C](kungfu.c#L1420) |
| `$836C` | A fresh Start or Select during the demo requests the title after the current mode has run. | — | [Assembly](kungfu.s#L891) · [C](kungfu.c#L1475) |
| `$8392` | `RunGameMode`<br>Dispatch active modes through `$8000` or, with rendering off, wait for `$35` to expire and step the script from `$800E`. | 135,450 | [Assembly](kungfu.s#L912) · [C](kungfu.c#L1525) |
| `$83C7` | Advance `$4F` before dispatch but index the script with its old value. | — | [Assembly](kungfu.s#L941) · [C](kungfu.c#L1579) |
| `$83E3` | `InitPpu`<br>Clear both nametables, hide all buffered sprites and reset both scroll axes. | 114 | [Assembly](kungfu.s#L960) · [C](kungfu.c#L1610) |
| `$83EC` | `ScriptPalette`<br>Queue palette job `$0C` and draw the title pair from actor slots 0 and 6 at the same height. | 36 | [Assembly](kungfu.s#L965) · [C](kungfu.c#L1625) |
| `$841A` | `ScriptPaletteRts`<br>The setup delay also exits here once `$6F` shows that the screen has already been cleared. | 1,778 | [Assembly](kungfu.s#L989) · [C](kungfu.c#L1656) |
| `$8427` | `TitleInit`<br>Reset lives, floors and laps for both players and lock the menu until Start and Select are both released. | 36 | [Assembly](kungfu.s#L998) · [C](kungfu.c#L1662) |
| `$844E` | `PutTitleCursor`<br>Copy three title sprites, set the cursor Y from the menu choice and restart the 56-tick demo wait. | 42 | [Assembly](kungfu.s#L1017) · [C](kungfu.c#L1684) |
| `$8466` | `TitleHandler`<br>Timeout starts the demo before either button is tested, and a fresh Select wins over Start. | 16,125 | [Assembly](kungfu.s#L1031) · [C](kungfu.c#L1708) |
| `$84AA` | Give player 1 three lives and do the same for player 2 if bit 1 of the menu choice is set. | — | [Assembly](kungfu.s#L1069) · [C](kungfu.c#L1783) |
| `$84CF` | `InitRun`<br>Reset both frame counters and seed all 8 random bytes with `$06` in play or `$0F` in the demo. | 144 | [Assembly](kungfu.s#L1088) · [C](kungfu.c#L1816) |
| `$84F0` | `ClearGameRam`<br>Clear `$60` through `$FF` and RAM pages `$03`, `$04`, `$06` and `$07`, preserving the player records and scores. | 114 | [Assembly](kungfu.s#L1107) · [C](kungfu.c#L1849) |
| `$8522` | `LoadPlayerState`<br>Load the active lap and floor, cap the difficulty index at 3 and patch four palette bytes for this floor. | 136 | [Assembly](kungfu.s#L1139) · [C](kungfu.c#L1916) |
| `$8552` | `ScriptNop`<br>This exit from the palette copy also serves as an empty step at five positions in the entrance script. | 476 | [Assembly](kungfu.s#L1169) · [C](kungfu.c#L1966) |
| `$8553` | `ScriptFloorAttrs`<br>Queue the floor attributes. Demos force `$6B` to 1 without changing the game choice at `$53`. | 68 | [Assembly](kungfu.s#L1172) · [C](kungfu.c#L1972) |
| `$8563` | `SetupFloor`<br>Set direction from floor index parity, choose the boss by floor and give both fighters 48 health points. | 68 | [Assembly](kungfu.s#L1183) · [C](kungfu.c#L1993) |
| `$860E` | `SetNormalFloorEvents`<br>Floors 2 and 4 switch future event calls back to the ordinary boss and spawn handler at `$A93E`. | 10 | [Assembly](kungfu.s#L1271) · [C](kungfu.c#L2123) |
| `$8610` | `SetFloorEvent`<br>Use the byte offset in Y to copy a pointer from `$80F8` for the indirect jump through `$5A`. | 78 | [Assembly](kungfu.s#L1274) · [C](kungfu.c#L2129) |
| `$861C` | `PutHud`<br>Queue lives, lap, game and scores, loading the active score last to keep it in the working buffer. | 68 | [Assembly](kungfu.s#L1282) · [C](kungfu.c#L2140) |
| `$866F` | `LoadScoreP1`<br>Copy all 7 bytes of the player 1 score into working RAM and select PPU address `$2064`. | 68 | [Assembly](kungfu.s#L1319) · [C](kungfu.c#L2203) |
| `$867E` | `LoadScoresP1First`<br>When player 2 is active, queue the score for player 1 first so the next copy restores the active score. | 6 | [Assembly](kungfu.s#L1329) · [C](kungfu.c#L2223) |
| `$8681` | `LoadScoreP2`<br>Copy all 7 bytes of the player 2 score into working RAM and select PPU address `$2078`. | 68 | [Assembly](kungfu.s#L1332) · [C](kungfu.c#L2229) |
| `$868E` | `PutScoreAt`<br>Use A as the low address byte on PPU page `$20` and append six score digits to the display list. | 136 | [Assembly](kungfu.s#L1341) · [C](kungfu.c#L2248) |
| `$8699` | `ScriptFloorText`<br>Set the banner flag even in demos, but queue the player and floor text only for a real game. | 68 | [Assembly](kungfu.s#L1347) · [C](kungfu.c#L2256) |
| `$86A3` | `ScriptFloorRows`<br>Both the floor entrance and the Sylvia intermission use job `$23` to lay out the floor rows. | 78 | [Assembly](kungfu.s#L1354) · [C](kungfu.c#L2270) |
| `$86A5` | `SetPpuJob`<br>Store A as the job selector for the next NMI, replacing any earlier choice. | 121 | [Assembly](kungfu.s#L1357) · [C](kungfu.c#L2276) |
| `$86A8` | `ScriptFloorBanner`<br>Mark the floor and, on the first non-demo banner only, start a 28-tick introduction. | 68 | [Assembly](kungfu.s#L1361) · [C](kungfu.c#L2283) |
| `$86F7` | After floor 1, a clear `$6B` adds two eligible arrivals to each knife thrower counter. | — | [Assembly](kungfu.s#L1405) · [C](kungfu.c#L2359) |
| `$8718` | `ScriptEnd`<br>Reseed the random state, enable display and reset `$4F` so the next update runs the active handler. | 119 | [Assembly](kungfu.s#L1425) · [C](kungfu.c#L2389) |

## Run a floor, pause, lose a life or rescue Sylvia

| CPU | Label and behavior | Visits | Source |
| --- | --- | ---: | --- |
| `$8723` | `FloorStartHandler`<br>After the intro, keep reloading the 8-tick READY timer while the low scroll byte is zero and Thomas walks in. | 12,465 | [Assembly](kungfu.s#L1433) · [C](kungfu.c#L2404) |
| `$8753` | Enter play one NMI before the display receives the job that removes READY. | — | [Assembly](kungfu.s#L1456) · [C](kungfu.c#L2450) |
| `$8786` | `PlayHandler`<br>Read input and update scrolling and actors. A pose redraw can skip the input handler while animation continues. | 73,203 | [Assembly](kungfu.s#L1483) · [C](kungfu.c#L2508) |
| `$881D` | The frame counter selects boss hit checks on odd updates and player hit checks on even updates. | — | [Assembly](kungfu.s#L1551) · [C](kungfu.c#L2702) |
| `$8852` | A pending loss waits for both player slot 6 and the mode timer to clear before saving the score. | — | [Assembly](kungfu.s#L1578) · [C](kungfu.c#L2785) |
| `$8882` | Spending the last life starts a 36-tick game over wait even if the other player still has lives. | — | [Assembly](kungfu.s#L1605) · [C](kungfu.c#L2841) |
| `$88B7` | `GoFloorStart`<br>Select mode 1 to load the current player record through the floor entrance script. | 34 | [Assembly](kungfu.s#L1636) · [C](kungfu.c#L2897) |
| `$88B9` | `SetGameMode`<br>Select the mode in A and wait two slow ticks before running its setup script. | 70 | [Assembly](kungfu.s#L1639) · [C](kungfu.c#L2903) |
| `$88BF` | `RestartModeScript`<br>Blank the display, reset the script and pause flags, and keep the delay supplied by the caller. | 109 | [Assembly](kungfu.s#L1644) · [C](kungfu.c#L2911) |
| `$88CD` | `RestartModeScriptRts`<br>Play also exits here without spending a life when no loss is pending or the fall is still in progress. | 73,096 | [Assembly](kungfu.s#L1652) · [C](kungfu.c#L2922) |
| `$88CE` | `CheckPause`<br>Outside demos and final game over, Start toggles pause and locks the button latch for 40 frames. | 103,712 | [Assembly](kungfu.s#L1655) · [C](kungfu.c#L2928) |
| `$8913` | `CheckPauseRts`<br>Game over shares this exit while its countdown is still running, leaving the current player unchanged. | 2,372 | [Assembly](kungfu.s#L1694) · [C](kungfu.c#L3012) |
| `$8914` | `GameOverHandler`<br>A fresh Start dismisses game over early only when both players are out of lives. | 2,376 | [Assembly](kungfu.s#L1697) · [C](kungfu.c#L3018) |
| `$894F` | `BackToTitle`<br>Clear the demo flag and start title setup with a delay that the demo button path shortens. | 26 | [Assembly](kungfu.s#L1729) · [C](kungfu.c#L3089) |
| `$8957` | `ScriptPaletteAll`<br>Select the full palette at `$DBB8` for the intermission before the floor rows are queued. | 10 | [Assembly](kungfu.s#L1734) · [C](kungfu.c#L3096) |
| `$895C` | `SylviaSceneInit`<br>Set scroll to `$C0` on nametable 1, install sprite 0 and spawn Sylvia with 44 slow ticks on the scene clock. | 10 | [Assembly](kungfu.s#L1739) · [C](kungfu.c#L3104) |
| `$897A` | `SylviaHandler`<br>After the sprite 0 hit, change scroll and check for the job `$13` cue at `$39` = `$10` and `$20` = `$01`. | 4,740 | [Assembly](kungfu.s#L1756) · [C](kungfu.c#L3130) |
| `$89B4` | `PutSylviaSprites`<br>Write tile `$F5` to one OAM entry at `$0208` plus X, taking the horizontal coordinate from A and vertical byte from Y. | 410 | [Assembly](kungfu.s#L1787) · [C](kungfu.c#L3194) |
| `$89C5` | `PutSylviaSpritesRts`<br>The animation also branches here while `$39` is nonzero, postponing the next floor entrance. | 4,340 | [Assembly](kungfu.s#L1796) · [C](kungfu.c#L3206) |
| `$89C6` | `SylviaSceneAnimate`<br>When `$21` expires, toggle the pose, restart its 6-frame timer and skip the scene timeout check this update. | 4,730 | [Assembly](kungfu.s#L1799) · [C](kungfu.c#L3212) |

## Climb the stairs and update the display

| CPU | Label and behavior | Visits | Source |
| --- | --- | ---: | --- |
| `$8A03` | `BuildOam`<br>Reserve the first 6 sprites, swap lists A and B on alternate frame counts, then append C and clear the lengths. | 103,816 | [Assembly](kungfu.s#L1833) · [C](kungfu.c#L3275) |
| `$8A2E` | `CopySprListA`<br>Append list A from `$0600` using the length at `$4B`. Check the `$FC` limit after each write to the OAM buffer. | 103,816 | [Assembly](kungfu.s#L1856) · [C](kungfu.c#L3333) |
| `$8A4D` | `CopySprListB`<br>Use the length at `$4C` to append list B from `$06D0`. Even at offset `$FC` a nonempty list writes its first byte. | 103,816 | [Assembly](kungfu.s#L1877) · [C](kungfu.c#L3367) |
| `$8A6C` | `CopySprListC`<br>After list C, fill the rest of the OAM page with the byte at `$052F`, even when the list was empty. | 103,816 | [Assembly](kungfu.s#L1898) · [C](kungfu.c#L3401) |
| `$8AA7` | `FloorClearHandler`<br>Pause and its 40-frame lock freeze the stair step while the extra life check and drawing still run. | 21,626 | [Assembly](kungfu.s#L1937) · [C](kungfu.c#L3463) |
| `$8AB2` | Place list A sprites with a stored Y below 108 px behind opaque background pixels before building OAM. | — | [Assembly](kungfu.s#L1943) · [C](kungfu.c#L3476) |
| `$8AD6` | `RunFloorClearStep`<br>Double step `$60` to index the pointer table at `$813E`. Both routes share the scroll, tally and save handlers. | 21,626 | [Assembly](kungfu.s#L1965) · [C](kungfu.c#L3525) |
| `$8AE8` | `FloorClearWait`<br>While `$38` runs, stop walking, update the action and request a redraw when the step changes. | 1,221 | [Assembly](kungfu.s#L1976) · [C](kungfu.c#L3538) |
| `$8B1F` | Set the walk speed to half a pixel per update without clearing `$049D`. Floor 5 jumps to step 6 with Sylvia. | — | [Assembly](kungfu.s#L2007) · [C](kungfu.c#L3605) |
| `$8B43` | `FloorClearStairs`<br>Queue background job `$0A` for a leftward floor or `$0B` for a rightward floor, then advance to scrolling. | 20 | [Assembly](kungfu.s#L2025) · [C](kungfu.c#L3629) |
| `$8B4D` | `FloorClearScroll`<br>Move the edge offset 2 px toward zero per update. Reaching zero starts a 4-tick wait on `$38`. | 1,400 | [Assembly](kungfu.s#L2032) · [C](kungfu.c#L3639) |
| `$8B80` | `NextFloorClearStep`<br>Advance the stair step and clear `$053B` so the next handler starts in its first phase. | 115 | [Assembly](kungfu.s#L2061) · [C](kungfu.c#L3687) |
| `$8B87` | `FloorClearStepRts`<br>The scroll and climb branches can stop here for this update without changing the stair step. | 7,131 | [Assembly](kungfu.s#L2066) · [C](kungfu.c#L3695) |
| `$8B88` | `FloorClearClimb`<br>Walk before testing the previous screen X at `$94`. Start climbing below 92 px or at 164 px and above. | 5,861 | [Assembly](kungfu.s#L2069) · [C](kungfu.c#L3701) |
| `$8BB5` | After the first 4-frame wait, alternate poses every 12 frames. Only pose 1 checks the height. | — | [Assembly](kungfu.s#L2097) · [C](kungfu.c#L3761) |
| `$8BD4` | `StartFloorClearMusic`<br>Raise exactly zero health to 1 point, leave `$FF` alone and wait 24 slow ticks before the tally. | 25 | [Assembly](kungfu.s#L2115) · [C](kungfu.c#L3794) |
| `$8BE6` | `ClimbStairsStep`<br>With carry set by the 64 px height check, move Thomas up 8 px and advance 8 px along the floor. | 180 | [Assembly](kungfu.s#L2126) · [C](kungfu.c#L3815) |
| `$8BF5` | `FloorClearTally`<br>After `$38` expires, spend 1 health point every 2 frames until a negative result selects the time bonus. | 11,707 | [Assembly](kungfu.s#L2136) · [C](kungfu.c#L3834) |
| `$8C1B` | `FloorClearTallyRts`<br>Wait here between payout updates. Even when health runs out, the time bonus starts on a later update. | 13,069 | [Assembly](kungfu.s#L2156) · [C](kungfu.c#L3888) |
| `$8C1C` | `FloorClearTimeBonus`<br>Try up to 8 timer decrements per update. Underflow saves all 7 score bytes and starts a 5-tick wait. | 4,848 | [Assembly](kungfu.s#L2159) · [C](kungfu.c#L3894) |
| `$8C3C` | `FloorClearNext`<br>Wait for both timers, then advance the saved floor while `$5F` still names the loaded floor. | 1,202 | [Assembly](kungfu.s#L2178) · [C](kungfu.c#L3937) |
| `$8C6B` | `FloorClearFloor5`<br>When `$38` expires on floor 5, set both rescue poses and enter the shared bonus sequence without climbing. | 215 | [Assembly](kungfu.s#L2204) · [C](kungfu.c#L3985) |
| `$8CC1` | `EndingHandler`<br>Advance the rescue stage when `$39` expires. After stage 2, wait 3 slow ticks before floor setup. | 1,767 | [Assembly](kungfu.s#L2231) · [C](kungfu.c#L4012) |
| `$8D8C` | `PutEndingSpritePair`<br>Copy the Y, tile or attribute byte to matching offsets in two groups of 13 sprites. | 0 | [Assembly](kungfu.s#L2337) · [C](kungfu.c#L4201) |
| `$8D8F` | `PutEndingSprite`<br>Store the second copy and advance X by 1 byte. A direct call supplies the X coordinate mirrored about 124 px. | 0 | [Assembly](kungfu.s#L2340) · [C](kungfu.c#L4207) |
| `$8D94` | `EndingInit`<br>Fill PPU addresses `$2120` through `$23BF` with tile `$FC` and hide sprite zero in the OAM buffer. | 5 | [Assembly](kungfu.s#L2345) · [C](kungfu.c#L4215) |
| `$8DCF` | `ScriptCongratulations`<br>Reset the animation timer, give the first rescue stage 27 slow ticks and select job `$21`. | 5 | [Assembly](kungfu.s#L2376) · [C](kungfu.c#L4267) |
| `$8DD9` | `SetPpuJob2`<br>Store the job number in `$52` for the next NMI to look up in the split pointer tables. | 10 | [Assembly](kungfu.s#L2383) · [C](kungfu.c#L4277) |
| `$8DDC` | `ScriptFloorMarker`<br>Clear both blink bytes so the marker toggles immediately and starts a fresh 2-tick interval. | 23 | [Assembly](kungfu.s#L2387) · [C](kungfu.c#L4284) |
| `$8DE5` | `ReadDemoInput`<br>Repeat the demo action for its stored duration. A zero length on the next entry sends the game to the title. | 26,514 | [Assembly](kungfu.s#L2393) · [C](kungfu.c#L4292) |
| `$8E0D` | `ResetScroll`<br>Reset the PPU write latch and both scroll axes, then clear the low 4 bits of PPUCTRL and its shadow. | 147,847 | [Assembly](kungfu.s#L2413) · [C](kungfu.c#L4324) |
| `$8E1C` | `WritePpuCtrlAndShadow`<br>Write A to PPUCTRL and `$10` together so later scroll changes preserve the selected NMI state. | 283,307 | [Assembly](kungfu.s#L2421) · [C](kungfu.c#L4335) |
| `$8E22` | `WaitSprite0Hit`<br>Poll bit 6 of PPUSTATUS for sprite zero overlap before switching from the scoreboard to the hall scroll. | 43,773,672 | [Assembly](kungfu.s#L2426) · [C](kungfu.c#L4343) |
| `$8E50` | Build OAM and update the score. A pose change skips both alternating HUD jobs during this split. | — | [Assembly](kungfu.s#L2448) · [C](kungfu.c#L4408) |
| `$8E85` | `SetGameScroll`<br>Set horizontal scroll from `$12`, use page bit 0 of `$61` and include the extra control bits from `$63`. | 224,080 | [Assembly](kungfu.s#L2474) · [C](kungfu.c#L4490) |
| `$8E9B` | `SetEdgeScroll`<br>Give the player strip its own horizontal scroll from `$64` and page bit from `$62`, with zero vertical scroll. | 109,670 | [Assembly](kungfu.s#L2485) · [C](kungfu.c#L4503) |
| `$8EAF` | `SetPpuCtrlNametable`<br>Clear the low 3 bits of the PPUCTRL shadow, merge the requested bits and write both copies. | 333,750 | [Assembly](kungfu.s#L2495) · [C](kungfu.c#L4515) |
| `$8EBD` | `DelayLoop`<br>For nonzero X, the loop takes 86 CPU cycles per count minus 1 cycle for the final branch, excluding RTS. | 6,657,440 | [Assembly](kungfu.s#L2504) · [C](kungfu.c#L4527) |
| `$8EC6` | `DrawMetasprite`<br>Reverse the column positions when bit 6 is set and skip columns marked `$FF` before writing list A. | 113,580 | [Assembly](kungfu.s#L2513) · [C](kungfu.c#L4550) |
| `$8F54` | `ClearNametables`<br>Discard the pending RAM command list and clear the nametables at `$2000` and `$2400` in order. | 114 | [Assembly](kungfu.s#L2603) · [C](kungfu.c#L4719) |
| `$8F63` | `ClearNametable`<br>Fill 1,024 bytes with tile `$FC`, then overwrite the last 64 bytes with zeroes for the attributes. | 228 | [Assembly](kungfu.s#L2611) · [C](kungfu.c#L4734) |
| `$8FA0` | `DisplayOff`<br>Blank rendering through PPUMASK without changing the saved mask at `$11`. | 3,148 | [Assembly](kungfu.s#L2644) · [C](kungfu.c#L4788) |
| `$8FA6` | `HideAllSprites`<br>Fill all 256 bytes of the OAM buffer with `$F8` so the next DMA puts every sprite offscreen. | 114 | [Assembly](kungfu.s#L2649) · [C](kungfu.c#L4796) |
| `$8FB1` | `InitPpuCtrlScroll`<br>Select the upper background pattern table with NMI disabled and zero both saved and hardware scroll values. | 119 | [Assembly](kungfu.s#L2658) · [C](kungfu.c#L4815) |
| `$8FC5` | `ReadJoypads`<br>Clear the two match counters, call the reader for port 1 and fall through for port 2, even on paused frames. | 135,450 | [Assembly](kungfu.s#L2669) · [C](kungfu.c#L4829) |
| `$8FD9` | `ReadJoypad`<br>Compare each sample with the previous accumulator value. Two matches suffice even with a mismatch between them. | 654,948 | [Assembly](kungfu.s#L2680) · [C](kungfu.c#L4847) |
| `$8FE7` | OR the low 2 port bits for each button and rotate 8 reads into one byte with button A in bit 7. | — | [Assembly](kungfu.s#L2688) · [C](kungfu.c#L4858) |
| `$9019` | Outside demos, clear released attack latches and suppress a held A only in the second copy of the pad byte. | — | [Assembly](kungfu.s#L2716) · [C](kungfu.c#L4902) |

## Read movement, jumps and attacks

| CPU | Label and behavior | Visits | Source |
| --- | --- | ---: | --- |
| `$A482` | `UpdatePlayer`<br>Skip input during recovery, a pending hit or an action lock, and when the health byte is negative. | 69,117 | [Assembly](kungfu.s#L3184) · [C](kungfu.c#L4931) |
| `$A4C0` | Save the horizontal input for the next walk check. If both directions are held, Right wins. | — | [Assembly](kungfu.s#L3215) · [C](kungfu.c#L5009) |
| `$A4CD` | Only jump steps 4 and 5 test for an air strike. Other steps copy the held buttons into the latch. | — | [Assembly](kungfu.s#L3226) · [C](kungfu.c#L5033) |
| `$A4E6` | `CheckPlayerJump`<br>A fresh Up press can launch a jump unless a grab or the Wizard trick blocks it. | 60,710 | [Assembly](kungfu.s#L3241) · [C](kungfu.c#L5061) |
| `$A4FF` | If the walk request is idle, a jump can reuse the last direction while the carry timer is live. | — | [Assembly](kungfu.s#L3253) · [C](kungfu.c#L5081) |
| `$A515` | `SetPlayerPoseSec`<br>Store the starting animation step and set carry to signal an accepted jump or strike. | 817 | [Assembly](kungfu.s#L3267) · [C](kungfu.c#L5109) |
| `$A519` | `CheckJumpAction`<br>Outside a crouching attack, update the crouch bit from Down and report changed bits in A. | 60,403 | [Assembly](kungfu.s#L3272) · [C](kungfu.c#L5117) |
| `$A542` | `ReturnClc`<br>Clear carry without changing the zero flag used by the caller to detect a change of stance. | 123,235 | [Assembly](kungfu.s#L3297) · [C](kungfu.c#L5167) |
| `$A544` | `PlayerFaceInput`<br>A ground attack can repeat at step 0 only if the held buttons match the current attack. | 6,270 | [Assembly](kungfu.s#L3301) · [C](kungfu.c#L5174) |
| `$A568` | `CheckPlayerAttack`<br>Start a new ground strike at step 3. The repeat path enters below with step 2. | 57,005 | [Assembly](kungfu.s#L3321) · [C](kungfu.c#L5221) |
| `$A56A` | `CheckAttackButtons`<br>Save the proposed step. A grab or Wizard trick latches the held attack buttons without striking. | 59,046 | [Assembly](kungfu.s#L3324) · [C](kungfu.c#L5227) |
| `$A587` | Keep pressed bits absent from the port latch. A release can clear a bit even when the handler is skipped. | — | [Assembly](kungfu.s#L3339) · [C](kungfu.c#L5253) |
| `$A59A` | When both attack buttons are fresh, latch both but select the B kick. | — | [Assembly](kungfu.s#L3350) · [C](kungfu.c#L5268) |
| `$A5C0` | `ShakeOffGrabbers`<br>While grabbed, count changes to nonzero input. Ignore Select and Start. Check for escape at count 4. | 57,718 | [Assembly](kungfu.s#L3374) · [C](kungfu.c#L5315) |
| `$A655` | `SetPlayerFacing`<br>Right takes priority over Left. Near a boss the game can refuse a turn away from the stairs. | 62,827 | [Assembly](kungfu.s#L3452) · [C](kungfu.c#L5471) |
| `$A696` | `UpdateFloorScroll`<br>Use the saved walk direction. If moving, check enemy kinds 2 through 8 from slot 5 down to slot 0. | 85,498 | [Assembly](kungfu.s#L3492) · [C](kungfu.c#L5554) |
| `$A6C6` | At a gap of 18 px ahead, Mr. X blocks the step. The Giant lets the scan continue. | — | [Assembly](kungfu.s#L3521) · [C](kungfu.c#L5618) |
| `$A6D1` | Request 1 px plus 1 px on carry from adding `$20` to the fraction. A blocked walk skips the addition. | — | [Assembly](kungfu.s#L3528) · [C](kungfu.c#L5635) |
| `$A6EF` | Check each requested pixel separately. From x = 81 px, a 2 px walk left can reach the stairs and enter. | — | [Assembly](kungfu.s#L3547) · [C](kungfu.c#L5664) |
| `$A6F6` | Only a nonzero edge signal pointing toward the stairs advances the mode. This test reads no boss flag. | — | [Assembly](kungfu.s#L3551) · [C](kungfu.c#L5676) |
| `$A797` | `CheckFloorEnd`<br>Scroll while centered unless the camera has reached the limit for this floor and walk direction. | 58,017 | [Assembly](kungfu.s#L3646) · [C](kungfu.c#L5867) |
| `$A7BE` | `ScrollFloor`<br>During play, scroll by 1 px and accumulate the opposite displacement for objects on screen. | 52,240 | [Assembly](kungfu.s#L3666) · [C](kungfu.c#L5913) |
| `$A7D9` | `ScrollCheckBossArea`<br>With no active boss, compare the scroll page group with the floor direction before testing the edge. | 7,177 | [Assembly](kungfu.s#L3683) · [C](kungfu.c#L5946) |
| `$A7E9` | Only an attempt past the 112 px offset limit writes the direction to `$05`. Reaching the limit is not enough. | — | [Assembly](kungfu.s#L3693) · [C](kungfu.c#L5967) |
| `$A7F5` | `MovePlayerEdge`<br>During play, moving Thomas right by 1 px decreases the signed offset by 1 px. Moving left increases it. | 8,552 | [Assembly](kungfu.s#L3700) · [C](kungfu.c#L5980) |
| `$A805` | `AddScrollStep`<br>Accumulate actual travel, remember the walk direction for 6 ticks and update world X. | 60,792 | [Assembly](kungfu.s#L3711) · [C](kungfu.c#L6005) |
| `$A825` | `MovePlayerEdgeDone`<br>The edge signal path also returns here, leaving world X and the walk timer unchanged. | 60,817 | [Assembly](kungfu.s#L3730) · [C](kungfu.c#L6038) |
| `$A826` | `UpdatePlayerAction`<br>After the health and lock checks, handle a pending hit or dispatch on action bits 1 through 3. | 82,191 | [Assembly](kungfu.s#L3733) · [C](kungfu.c#L6044) |
| `$A86D` | `PlayerStand`<br>Advance a ground attack only when its timer expires. A step below zero ends the attack. | 72,527 | [Assembly](kungfu.s#L3772) · [C](kungfu.c#L6113) |
| `$A884` | `EndPlayerAttack`<br>Keep only facing and crouch when a ground attack ends or Thomas lands. | 566 | [Assembly](kungfu.s#L3785) · [C](kungfu.c#L6141) |
| `$A886` | `ClearPlayerActionBits`<br>Mask the action and select a rest step. Clearing an air strike preserves the jump bit. | 762 | [Assembly](kungfu.s#L3788) · [C](kungfu.c#L6147) |
| `$A891` | `SetActionTimer`<br>Load the animation delay from A, which holds the rest step after an action reset. | 1,659 | [Assembly](kungfu.s#L3796) · [C](kungfu.c#L6158) |
| `$A894` | `PlayerStandWalk`<br>While walking, advance the pose every 6 ticks and wrap from step 0 to step 1. | 66,248 | [Assembly](kungfu.s#L3800) · [C](kungfu.c#L6165) |
| `$A8A8` | `EndPlayerAttackDone`<br>Waiting and walking paths leave the current action bits intact. | 71,370 | [Assembly](kungfu.s#L3812) · [C](kungfu.c#L6192) |
| `$A8A9` | `PlayerJump`<br>Wait for the timer to expire before advancing the jump or the airborne strike. | 9,289 | [Assembly](kungfu.s#L3815) · [C](kungfu.c#L6198) |
| `$A8B3` | An uninterrupted strike holds height for 7 ticks here and 3 more ticks after the attack clears. | — | [Assembly](kungfu.s#L3821) · [C](kungfu.c#L6212) |
| `$A8C4` | Use the old step for both duration and Y. Step 0 restores ground Y at 135 px before landing. | — | [Assembly](kungfu.s#L3831) · [C](kungfu.c#L6228) |
| `$A8D7` | `StopPlayerWalk`<br>Clear the walk request on landing, crouching or starting a ground attack. Keep the last direction. | 2,410 | [Assembly](kungfu.s#L3841) · [C](kungfu.c#L6245) |
| `$A8DB` | `PlayerJumpDone`<br>An airborne timer wait leaves the walk request intact, so horizontal travel can continue. | 11,197 | [Assembly](kungfu.s#L3845) · [C](kungfu.c#L6252) |
| `$A8DC` | `PlayerHitRecover`<br>Discard the hit and attack bits. Restore step 1 only if Thomas is standing. | 25 | [Assembly](kungfu.s#L3848) · [C](kungfu.c#L6258) |
| `$A8EA` | `PlayerHitRecoverDone`<br>The crouching path skips the pose write. The frame selector also exits here on knockout. | 25 | [Assembly](kungfu.s#L3857) · [C](kungfu.c#L6274) |
| `$A8EB` | `SetPlayerFrameJob`<br>Respect a queued display job. Otherwise select the player job by attack, stance, step and facing. | 25,227 | [Assembly](kungfu.s#L3860) · [C](kungfu.c#L6280) |
| `$A935` | `SetPlayerFrameJobDone`<br>The player job is queued and `$038F` is clear. The floor dispatcher also exits here on negative health. | 29,619 | [Assembly](kungfu.s#L3903) · [C](kungfu.c#L6344) |
| `$A936` | `RunFloorEvents`<br>Dispatch through the current floor event pointer unless the health byte is negative. | 73,203 | [Assembly](kungfu.s#L3906) · [C](kungfu.c#L6350) |

## Schedule arrivals and update objects

| CPU | Label and behavior | Visits | Source |
| --- | --- | ---: | --- |
| `$A93E` | `UpdateBossAndSpawns`<br>A nearby boss can hold up the ordinary spawn queue and pause the group rest timer. | 61,225 | [Assembly](kungfu.s#L3911) · [C](kungfu.c#L6361) |
| `$A9CA` | An empty queue can schedule a group here. Its first fighter must wait for another call. | — | [Assembly](kungfu.s#L3989) · [C](kungfu.c#L6523) |
| `$A9FE` | Try the preferred edge first, then the opposite edge if the first fails the placement checks. | — | [Assembly](kungfu.s#L4023) · [C](kungfu.c#L6589) |
| `$AB1F` | `BossSpawnsDone`<br>Floor 2 also exits here when its drop timer is running or all four ordinary slots are busy. | 4,243 | [Assembly](kungfu.s#L4190) · [C](kungfu.c#L6905) |
| `$AB20` | `MarkSpawnBit`<br>Reserve this side for a knife thrower, reload its arrival counter and change the new fighter to kind 2. | 33 | [Assembly](kungfu.s#L4193) · [C](kungfu.c#L6911) |
| `$AB3F` | `Floor2Events`<br>At scroll page 3 or later, switch future calls to normal events but still check for a drop this time. | 3,465 | [Assembly](kungfu.s#L4207) · [C](kungfu.c#L6927) |
| `$AC29` | `PlayerObjHandler`<br>The kind 9 vector points to this bare return. Floor 2 drops and paused floor 4 events also exit here. | 35 | [Assembly](kungfu.s#L4347) · [C](kungfu.c#L7192) |
| `$AC2A` | `Floor4Events`<br>Check four flyer sources with separate delays. At world X of 1,024 px or more, restore normal events. | 4,010 | [Assembly](kungfu.s#L4350) · [C](kungfu.c#L7198) |
| `$ACD4` | `FindFreeEnemySlot`<br>Start at slot 3 so ordinary spawns take the highest free slot among the first four. | 4,594 | [Assembly](kungfu.s#L4441) · [C](kungfu.c#L7378) |
| `$ACD6` | `FindFreeSlotDown`<br>Scan down from X until state bit 0 is clear. The flyer path includes slot 4. | 16,890 | [Assembly](kungfu.s#L4444) · [C](kungfu.c#L7384) |
| `$ACDE` | `FindFreeSlotDone`<br>For a slot search, carry clear means X is free. Carry set means the scan ran out of slots. | 8,654 | [Assembly](kungfu.s#L4451) · [C](kungfu.c#L7398) |
| `$ACDF` | `UpdateObjects`<br>Scan slots 0 through 6 in order, starting at player slot 6 if Thomas has negative health. | 73,033 | [Assembly](kungfu.s#L4454) · [C](kungfu.c#L7404) |
| `$ACFD` | Type `$0E` bypasses this check. The dragon tests its own health at `$B133`. | — | [Assembly](kungfu.s#L4473) · [C](kungfu.c#L7445) |
| `$AD0E` | Restore the slot after dispatch and skip hit checks if the handler cleared its state. | — | [Assembly](kungfu.s#L4482) · [C](kungfu.c#L7465) |
| `$AD4D` | Outside screen page 1, keep a 40 px margin at each end of the low byte before freeing the slot. | — | [Assembly](kungfu.s#L4517) · [C](kungfu.c#L7545) |
| `$AD6F` | With negative health, types below `$0A` fall while higher types reaching here spawn an effect and exit. | — | [Assembly](kungfu.s#L4539) · [C](kungfu.c#L7596) |
| `$AD94` | Apply the fall step capped at index 23, then average 1.5 px of drift per update except in player slot 6. | — | [Assembly](kungfu.s#L4558) · [C](kungfu.c#L7633) |
| `$ADC7` | Test Y after the fall so a fighter crossing 216 px frees a slot for a spawn on this update. | — | [Assembly](kungfu.s#L4591) · [C](kungfu.c#L7705) |
| `$ADDA` | `CallObjectHandler`<br>Use twice the type as a byte offset into the handler table, then pass the floor in Y and the slot in X. | 119,996 | [Assembly](kungfu.s#L4602) · [C](kungfu.c#L7729) |
| `$ADEA` | `SmallEnemyHandler`<br>Step and update the hop first. Only try a grab with no hop active and Thomas at Y &gt;= 112 px. | 16,468 | [Assembly](kungfu.s#L4611) · [C](kungfu.c#L7740) |
| `$ADFE` | `GripperHandler`<br>Advance the walk before testing a grab. The test reads screen X even though the step changed world X. | 71,331 | [Assembly](kungfu.s#L4621) · [C](kungfu.c#L7768) |
| `$AE01` | `GripperOnScreen`<br>On screen page 1, require X strictly above the first facing-dependent bound and at or below the second. | 86,080 | [Assembly](kungfu.s#L4624) · [C](kungfu.c#L7774) |
| `$AE1D` | `GripperNoGrab`<br>Clear carry on a missed grab without adding this slot to either side. | 87,562 | [Assembly](kungfu.s#L4640) · [C](kungfu.c#L7801) |
| `$AE1F` | `GripperGrab`<br>Stop Thomas, append this slot to its side in 2 bits and use the previous count to place the grabber. | 237 | [Assembly](kungfu.s#L4644) · [C](kungfu.c#L7808) |
| `$AE61` | When two type 0 grabbers join the same side in succession, set pose 7 and advance the previous pose. | — | [Assembly](kungfu.s#L4680) · [C](kungfu.c#L7858) |
| `$AE7B` | `GripperGrabbedSec`<br>Set carry after a grab. Flyers also use this exit when they skip their movement update. | 3,083 | [Assembly](kungfu.s#L4696) · [C](kungfu.c#L7889) |
| `$AE7D` | `FlyerHandler`<br>Set the pose from frame bit 2, then skip dispatch if the low 2 frame bits equal the slot index. | 15,609 | [Assembly](kungfu.s#L4700) · [C](kungfu.c#L7896) |
| `$AEA1` | `FlyerStateWait`<br>Wait for the action timer to expire, then set state 1 and start flight in mode 2. | 645 | [Assembly](kungfu.s#L4720) · [C](kungfu.c#L7922) |
| `$AEAB` | `FlyerPickMove`<br>Read the low 2 random bits for this slot. Both `$00` and `$02` select mode 2. | 75 | [Assembly](kungfu.s#L4727) · [C](kungfu.c#L7936) |
| `$AEB1` | `FlyerPickMode2`<br>Use mode 2 for both the first flight and a zero draw when choosing another move. | 60 | [Assembly](kungfu.s#L4732) · [C](kungfu.c#L7944) |
| `$AEB3` | `FlyerSetMode`<br>Set the timer to 8 slow ticks, 16 slow ticks or 24 slow ticks, reset dive progress and aim upward at Y &gt;= 152 px. | 130 | [Assembly](kungfu.s#L4735) · [C](kungfu.c#L7950) |
| `$AED1` | `FlyerHandlerDone`<br>Leave the position unchanged while waiting or setting up the next move. | 720 | [Assembly](kungfu.s#L4751) · [C](kungfu.c#L7980) |
| `$AED2` | `FlyerStateMove`<br>Modes 1 through 3 advance world X by 1 px plus the fractional speed for this pattern. | 9,878 | [Assembly](kungfu.s#L4754) · [C](kungfu.c#L7986) |
| `$AEDB` | `MoveFlyer`<br>Advance wave phase by the step in `$0A`. At 24 px or more, store the flipped direction as the new phase. | 11,333 | [Assembly](kungfu.s#L4759) · [C](kungfu.c#L7994) |
| `$AF48` | After vertical motion, steer both wave and dive down at Y &lt; 108 px and up at Y &gt;= 180 px. | — | [Assembly](kungfu.s#L4813) · [C](kungfu.c#L8094) |
| `$AF9B` | Start mode 4 with the speed byte at `$FF` and choose the wave direction using Y = 144 px as the cutoff. | — | [Assembly](kungfu.s#L4861) · [C](kungfu.c#L8200) |
| `$AFB3` | `FlyerStateInc`<br>Mode 5 adds 10 units to the fractional speed byte and picks a new move on overflow. | 390 | [Assembly](kungfu.s#L4877) · [C](kungfu.c#L8229) |
| `$AFC0` | `FlyerStateDec`<br>Mode 4 subtracts 10 units from the fractional speed byte until a borrow triggers the turn. | 390 | [Assembly](kungfu.s#L4885) · [C](kungfu.c#L8244) |
| `$AFCB` | `FlyerCheckMode5`<br>On leaving mode 4, reverse facing and copy the new facing bit into the speed byte for mode 5. | 30 | [Assembly](kungfu.s#L4892) · [C](kungfu.c#L8254) |
| `$AFE1` | `FlyerWalk`<br>Use A as the entire fractional X speed with no whole pixel, then add a 3/4 px vertical wave step. | 765 | [Assembly](kungfu.s#L4904) · [C](kungfu.c#L8275) |
| `$AFEA` | `AddFlyerWave`<br>On fractional carry, add or subtract 1 px from the signed Y step already supplied by the caller. | 12,053 | [Assembly](kungfu.s#L4910) · [C](kungfu.c#L8288) |
| `$AFFE` | `FlyerStateHover`<br>Hold world X fixed and feed 0 px or 2 px into the wave. Change moves on timeout or a dive reversal. | 1,460 | [Assembly](kungfu.s#L4923) · [C](kungfu.c#L8314) |
| `$B01A` | `MissileBackHandler`<br>Step first. On the target page, burst at X &gt; target going right or X &lt;= target going left. | 420 | [Assembly](kungfu.s#L4938) · [C](kungfu.c#L8342) |
| `$B049` | `AnimateFlip2`<br>Toggle pose bit 1 only when both low frame bits are clear. | 415 | [Assembly](kungfu.s#L4962) · [C](kungfu.c#L8398) |
| `$B055` | `AnimateFlip2Done`<br>Share this exit with a hovering flyer that kept its dive direction and a burst object still falling. | 2,170 | [Assembly](kungfu.s#L4970) · [C](kungfu.c#L8413) |
| `$B056` | `BurstObjHandler`<br>At Y &gt;= 120 px, wobble for 16 slow ticks before launching 3 fragments from 4 px left of the object. | 1,980 | [Assembly](kungfu.s#L4973) · [C](kungfu.c#L8419) |
| `$B103` | `DragonHandler`<br>Wait for both timers to clear unless negative health in mode 3 starts the retreat early. | 939 | [Assembly](kungfu.s#L5066) · [C](kungfu.c#L8609) |
| `$B175` | `DragonDone`<br>End the dragon step here. A falling ball also takes this exit while its updated Y is below 170 px. | 799 | [Assembly](kungfu.s#L5131) · [C](kungfu.c#L8749) |
| `$B176` | `DragonBallHandler`<br>Apply the fall before checking Y so landing at exactly 170 px opens the ball immediately. | 775 | [Assembly](kungfu.s#L5134) · [C](kungfu.c#L8755) |
| `$B17D` | `DragonBallOpen`<br>Reuse the ball or Wizard missile slot for a hidden type `$0E` dragon at Y = 137 px with 7 steps in mode 5. | 11 | [Assembly](kungfu.s#L5139) · [C](kungfu.c#L8767) |
| `$B194` | `PotHandler`<br>Once the landing timer expires, clear the step and advance from type `$0F` to snake type `$10` in place. | 584 | [Assembly](kungfu.s#L5153) · [C](kungfu.c#L8784) |
| `$B1A1` | `ShowObject`<br>Clear state bit 3 to restore the main sprite, then refresh facing from the saved side. | 16 | [Assembly](kungfu.s#L5161) · [C](kungfu.c#L8803) |
| `$B1A7` | `FacePlayer`<br>Copy the saved side. A tie faces right because the side test at `$BA25` includes equality. | 16 | [Assembly](kungfu.s#L5166) · [C](kungfu.c#L8811) |
| `$B1AD` | `PotFall`<br>At Y &gt;= 170 px, snap the pot to Y = 168 px and start a 14-tick wait with the main sprite hidden. | 514 | [Assembly](kungfu.s#L5171) · [C](kungfu.c#L8819) |
| `$B1C7` | `HideObjectAtY`<br>Use the Y coordinate in A for the transition before hiding the main sprite. | 16 | [Assembly](kungfu.s#L5185) · [C](kungfu.c#L8844) |
| `$B1C9` | `HideObject`<br>Set state bit 3 to skip the main sprite. The draw pass can still render a nonzero animation step. | 21 | [Assembly](kungfu.s#L5188) · [C](kungfu.c#L8850) |
| `$B1CF` | `HideObjectDone`<br>Keep the pot type while it falls or waits for its landing timer. | 595 | [Assembly](kungfu.s#L5193) · [C](kungfu.c#L8858) |
| `$B1D0` | `BecomeSnake`<br>The Wizard missile can switch directly to snake type `$10` and face Thomas without a pot delay. | 0 | [Assembly](kungfu.s#L5196) · [C](kungfu.c#L8864) |
| `$B1D6` | `SnakeHandler`<br>Select the pose with frame bit 3 and advance by 1 px plus 169/256 px per update. | 316 | [Assembly](kungfu.s#L5201) · [C](kungfu.c#L8872) |
| `$B1E3` | `AnimateWalker`<br>Set pose bit 1 on screen page 1 when the stored distance byte is below `$40`. Toggle bit 0 every 6 ticks. | 87,799 | [Assembly](kungfu.s#L5211) · [C](kungfu.c#L8885) |

## Move and draw the fighters

| CPU | Label and behavior | Visits | Source |
| --- | --- | ---: | --- |
| `$B204` | `WalkStepNormal`<br>Walkers and type `$0B` missiles add 136/256 px to the 1 px base step on each call. | 91,531 | [Assembly](kungfu.s#L5230) · [C](kungfu.c#L8922) |
| `$B206` | `WalkStepFrac`<br>Keep the fraction in A and start Y at 1 px. A carry from the subpixel sum adds another pixel. | 101,725 | [Assembly](kungfu.s#L5233) · [C](kungfu.c#L8928) |
| `$B208` | `WalkStep`<br>Add A to the X fraction and carry into Y. Save the whole step before applying the facing sign. | 102,812 | [Assembly](kungfu.s#L5236) · [C](kungfu.c#L8934) |
| `$B21F` | `AddObjWorldXY`<br>Treat register Y as a signed horizontal step. The vertical coordinate stays unchanged. | 104,957 | [Assembly](kungfu.s#L5252) · [C](kungfu.c#L8964) |
| `$B220` | `AddObjWorldX`<br>Sign-extend A into the world X high byte, then add the low byte and propagate its carry. | 106,617 | [Assembly](kungfu.s#L5255) · [C](kungfu.c#L8970) |
| `$B231` | `SinkObject`<br>Add 255/256 px to the sinking fraction. Move down 1 px plus another 1 px on carry. | 1,609 | [Assembly](kungfu.s#L5269) · [C](kungfu.c#L9001) |
| `$B23F` | `AddObjYFromY`<br>Pass the vertical step in register Y to the byte addition at `$C7A5`. | 13,662 | [Assembly](kungfu.s#L5278) · [C](kungfu.c#L9017) |
| `$B243` | `FreeObject`<br>Slot 5 clears the boss flag. Slot 6 starts the loss sequence or returns a demo to the title. | 808 | [Assembly](kungfu.s#L5282) · [C](kungfu.c#L9023) |
| `$B276` | Removing a kind below 3 decrements the live count. Kind 2 also toggles its thrower side bit. | — | [Assembly](kungfu.s#L5309) · [C](kungfu.c#L9078) |
| `$B2BA` | `DrawPlayerOnly`<br>Set up a short pass that checks slot 0 first and player slot 6 second. | 23,429 | [Assembly](kungfu.s#L5344) · [C](kungfu.c#L9134) |
| `$B2C8` | `DrawObjects`<br>Start at draw index 6 and visit all seven entries in reverse order. | 77,943 | [Assembly](kungfu.s#L5352) · [C](kungfu.c#L9145) |
| `$B2CA` | `DrawObjectLoop`<br>Skip inactive slots. State bit 3 bypasses the body and goes straight to the extra sprite check. | 592,459 | [Assembly](kungfu.s#L5355) · [C](kungfu.c#L9151) |
| `$B2F8` | `DrawObjectAttr`<br>Use kind for the X offset and animation table, pose for the sprite pattern and facing for the flip. | 113,580 | [Assembly](kungfu.s#L5381) · [C](kungfu.c#L9210) |
| `$B33D` | `DrawObjectExtra`<br>Recover the slot from the saved draw index. A nonzero step requests extra sprites. | 117,164 | [Assembly](kungfu.s#L5421) · [C](kungfu.c#L9271) |
| `$B34B` | `DrawObjectNext`<br>Decrement the saved draw index independently of the slot number. Stop when it wraps to `$FF`. | 592,459 | [Assembly](kungfu.s#L5429) · [C](kungfu.c#L9285) |
| `$B355` | `DrawSmallObject`<br>Kinds `$0C` and `$0F` clip each column separately. Kind `$0D` tests the anchor once for all four sprites. | 14,538 | [Assembly](kungfu.s#L5437) · [C](kungfu.c#L9302) |
| `$B467` | `DrawObjectSprites`<br>Draw kinds `$0A` and `$0B` as two adjacent tiles. Facing changes both tile order and horizontal flip. | 16,004 | [Assembly](kungfu.s#L5571) · [C](kungfu.c#L9486) |
| `$B4BE` | `DrawObjectState`<br>Append extras to list B. Mode 3 draws dragon breath in up to four vertically mirrored pairs. | 669 | [Assembly](kungfu.s#L5622) · [C](kungfu.c#L9574) |
| `$B62A` | `DrawGripper`<br>Build the gripper from one or two columns of five tiles. Facing and edge clipping select the columns. | 105,037 | [Assembly](kungfu.s#L5818) · [C](kungfu.c#L9894) |
| `$B714` | `DrawGripperDown`<br>For pose 9, use facing and distance to the edge to trim the sprite list, then read it backwards. | 18,542 | [Assembly](kungfu.s#L5922) · [C](kungfu.c#L10066) |
| `$B789` | `UpdateFragments`<br>Test each of three fragments before moving it. A hit or a new Y of at least 176 px clears the slot. | 68,530 | [Assembly](kungfu.s#L5989) · [C](kungfu.c#L10175) |
| `$B7FA` | `Boss4MissileHandler`<br>Move 2 px horizontally and apply the fall step. Check the ground before the horizontal target. | 322 | [Assembly](kungfu.s#L6058) · [C](kungfu.c#L10300) |
| `$B85A` | On the target page, moving left triggers at equality while moving right must pass the target. | — | [Assembly](kungfu.s#L6108) · [C](kungfu.c#L10400) |
| `$B889` | `FindDragon`<br>Set carry if any of slots 5 through 0 holds kind `$0E`. The caller then chooses a snake. | 0 | [Assembly](kungfu.s#L6135) · [C](kungfu.c#L10459) |
| `$B899` | `UpdateEffects`<br>Use tile `$DC` below 12 ticks before decrement. Tile `$F0` takes over below 6 ticks after decrement. | 73,033 | [Assembly](kungfu.s#L6149) · [C](kungfu.c#L10490) |
| `$B8CD` | `SpawnEffect`<br>Place an effect 8 px left of the source for 18 ticks. Drop it if all three slots are busy. | 54 | [Assembly](kungfu.s#L6178) · [C](kungfu.c#L10551) |
| `$B8FD` | `DrawEffects`<br>Build a 16 px by 16 px effect from one tile and its horizontal, vertical and combined flips. | 73,203 | [Assembly](kungfu.s#L6206) · [C](kungfu.c#L10603) |
| `$B976` | `DrawFragments`<br>Append one tile `$E4` to list B for each active fragment with screen X high byte `$01`. | 73,203 | [Assembly](kungfu.s#L6264) · [C](kungfu.c#L10682) |
| `$B9A4` | `SortSlotsByDistance`<br>Sort slots 0 through 3 by ascending distance low byte. Equal neighbors swap too. | 68,530 | [Assembly](kungfu.s#L6291) · [C](kungfu.c#L10730) |
| `$B9D8` | `CalcPlayerDistances`<br>Complement negative differences. Otherwise decrement only the low byte, so a tie stores `$00FF`. | 109,670 | [Assembly](kungfu.s#L6322) · [C](kungfu.c#L10792) |
| `$BA0D` | `CalcSideOfPlayer`<br>Compare world X high bytes first and low bytes on a tie. Equal positions count as left of Thomas. | 109,670 | [Assembly](kungfu.s#L6353) · [C](kungfu.c#L10841) |
| `$BA3A` | `DrawFloor4Sprites`<br>Only event `$AC2A` adds the mirrored tile pairs to list C, with the lower sprite 5 px below the upper. | 7,413 | [Assembly](kungfu.s#L6382) · [C](kungfu.c#L10892) |
| `$BAA5` | `DrawPagePlaque`<br>Queue two rows of three tiles once per scroll window. Reset the latch when bits 4 and 5 of scroll X are clear. | 28,432 | [Assembly](kungfu.s#L6442) · [C](kungfu.c#L10993) |
| `$BB48` | `SpawnSylvia`<br>Activate Sylvia in slot 0 at world X 64 px and Y 151 px. Mode 5 also sets her screen X directly. | 15 | [Assembly](kungfu.s#L6533) · [C](kungfu.c#L11148) |

## Throw knives and check contact

| CPU | Label and behavior | Visits | Source |
| --- | --- | ---: | --- |
| `$BDC4` | `SetKnifeThrowParams`<br>Difficulty sets the turn delay and throw quota. Tiers 2 and 3 use fixed low-throw thresholds `$66` and `$80`. | 33 | [Assembly](kungfu.s#L6689) · [C](kungfu.c#L11181) |
| `$BDEB` | `KnifeThrowerHandler`<br>Offscreen throwers take the walking path. Only screen X high byte `$01` allows the throw sequence. | 7,797 | [Assembly](kungfu.s#L6711) · [C](kungfu.c#L11223) |
| `$BE4F` | A strike bypasses the range and cooldown checks, but a knife still in flight blocks a fresh wind-up. | — | [Assembly](kungfu.s#L6768) · [C](kungfu.c#L11335) |
| `$BE7B` | Choose low only when the random byte is below the value at `$0383`. Equality selects high. | — | [Assembly](kungfu.s#L6793) · [C](kungfu.c#L11395) |
| `$BEAC` | Poses 4 and 6 release the knife 8 px ahead of the thrower using the stored screen X. | — | [Assembly](kungfu.s#L6821) · [C](kungfu.c#L11452) |
| `$BEDB` | Load 14 ticks for both wind-up and release poses. An uninterrupted wind-up releases after 14 updates. | — | [Assembly](kungfu.s#L6847) · [C](kungfu.c#L11491) |
| `$BEE0` | Count the throw when the release pose expires. Reaching the quota reverses facing and sets the turn delay. | — | [Assembly](kungfu.s#L6852) · [C](kungfu.c#L11499) |
| `$BF15` | `KnifeThrowerKeepRange`<br>Return 0 to walk, 1 to try a throw or 2 to wait. Test only the low byte of the stored distance. | 5,576 | [Assembly](kungfu.s#L6879) · [C](kungfu.c#L11536) |
| `$BF4F` | Away from walls, gaps of 12 px through 80 px can start a throw when the cooldown is clear. | — | [Assembly](kungfu.s#L6913) · [C](kungfu.c#L11609) |
| `$BFB2` | `UpdateKnives`<br>Test four slots in descending order before moving each knife. Even a newly released knife can hit. | 68,530 | [Assembly](kungfu.s#L6973) · [C](kungfu.c#L11740) |
| `$BFE4` | A knife hit requests 12 damage points in Game A or 18 damage points in Game B. | — | [Assembly](kungfu.s#L6998) · [C](kungfu.c#L11802) |
| `$C010` | Clear both activity and the fractional step after a hit or a moved X of at least 248 px. | — | [Assembly](kungfu.s#L7021) · [C](kungfu.c#L11846) |
| `$C01F` | `SpawnHitSpark`<br>Copy Y from `$00` and X from `$01` to the spark slot. If all slots are full, the unchecked index is `$FF`. | 574 | [Assembly](kungfu.s#L7032) · [C](kungfu.c#L11869) |
| `$C034` | `DrawKnives`<br>Queue tile `$0A` at the current position before the collision and movement pass at `$8834`. | 73,203 | [Assembly](kungfu.s#L7043) · [C](kungfu.c#L11887) |
| `$C05E` | `MoveKnife`<br>Skip motion if health has bit 7 set. Otherwise add fractional carry before applying the direction. | 2,119 | [Assembly](kungfu.s#L7067) · [C](kungfu.c#L11928) |
| `$C087` | Add signed travel and camera correction to screen X with byte wrap before checking the edge. | — | [Assembly](kungfu.s#L7088) · [C](kungfu.c#L11967) |
| `$C094` | `PointHitBox`<br>Store X probes at +3 px and +5 px, but Y probes at +7 px and +4 px in that order. | 3,330 | [Assembly](kungfu.s#L7098) · [C](kungfu.c#L11983) |
| `$C0B6` | `PlayerBodyBox`<br>Start with horizontal bounds 5 px on either side of Thomas. Jumping replaces both endpoints. | 24,263 | [Assembly](kungfu.s#L7121) · [C](kungfu.c#L12013) |
| `$C0D7` | Use jump step for vertical bounds. The second X endpoint lies 4 px left or right of the first. | — | [Assembly](kungfu.s#L7141) · [C](kungfu.c#L12040) |
| `$C0F3` | `CheckHitBox`<br>Test each axis in the supplied order. Equality at the first bound counts even if the bounds run backwards. | 17,255 | [Assembly](kungfu.s#L7157) · [C](kungfu.c#L12059) |
| `$C119` | Only a first probe above the target reaches this test. For a knife the second probe is 3 px higher still. | — | [Assembly](kungfu.s#L7180) · [C](kungfu.c#L12123) |
| `$C125` | `SmallObjectHitBox`<br>Use X plus or minus 4 px for small objects. Floor 1 boss phase 3 lowers only the top edge by 16 px. | 10,522 | [Assembly](kungfu.s#L7191) · [C](kungfu.c#L12143) |
| `$C169` | `EnemyHitBox`<br>Index horizontal offsets by slot and vertical offsets by kind when building the target for a player strike. | 2,629 | [Assembly](kungfu.s#L7229) · [C](kungfu.c#L12195) |
| `$C1B9` | `DrawHitSparks`<br>Start each new spark with 6 timer ticks and free its slot when the timer reaches zero. | 73,203 | [Assembly](kungfu.s#L7273) · [C](kungfu.c#L12263) |
| `$C1F7` | `FindFreeSpark`<br>Scan the three spark slots backwards and leave the free index or `$FF` in `$0F` while preserving X. | 603 | [Assembly](kungfu.s#L7308) · [C](kungfu.c#L12329) |

## Resolve hits and damage

| CPU | Label and behavior | Visits | Source |
| --- | --- | ---: | --- |
| `$C208` | `CheckPlayerHits`<br>Scan slots 5 through 0 for a strike. Ground attacks need pose 1, but jumping attacks skip that test. | 34,247 | [Assembly](kungfu.s#L7323) · [C](kungfu.c#L12357) |
| `$C218` | Leaving the active pose clears the hit flag and chain count but preserves pending damage at `$037A`. | — | [Assembly](kungfu.s#L7333) · [C](kungfu.c#L12378) |
| `$C26A` | The first overlap alerts Mr. X and ends the scan. A later overlap can hurt him below phase 5. | — | [Assembly](kungfu.s#L7377) · [C](kungfu.c#L12484) |
| `$C295` | A spent strike skips both subtraction and cleanup, leaving the new damage available to the boss. | — | [Assembly](kungfu.s#L7400) · [C](kungfu.c#L12537) |
| `$C2F8` | `PlayHitSound`<br>Queue noise for types below 10 except type 8, the Wizard double. | 646 | [Assembly](kungfu.s#L7450) · [C](kungfu.c#L12640) |
| `$C306` | `PlayHitSoundDone`<br>The slot scan ends here when X goes negative. Type 8 also exits here without queuing noise. | 2,484 | [Assembly](kungfu.s#L7459) · [C](kungfu.c#L12660) |
| `$C307` | `PlayObjHitSound`<br>Types 10 through 13 and type 17 cue pulse effect 1. Type 15 cues effect 2. | 14 | [Assembly](kungfu.s#L7462) · [C](kungfu.c#L12666) |
| `$C322` | `GetHitDamage`<br>The attack and target select damage before the repeat check. A punch against the Giant writes 9 HP to `$037A`. | 646 | [Assembly](kungfu.s#L7482) · [C](kungfu.c#L12710) |
| `$C336` | `CheckSmallObjectHits`<br>Test active small objects against Thomas and clear the contact flag on separation so they can hit again. | 141,944 | [Assembly](kungfu.s#L7494) · [C](kungfu.c#L12725) |
| `$C433` | `EnemyAttackBox`<br>Only mode 3 with a nonzero step uses the facing offsets. Otherwise both horizontal bounds become zero. | 735 | [Assembly](kungfu.s#L7638) · [C](kungfu.c#L13031) |
| `$C462` | `DamageObject`<br>Subtract pending damage once. Exactly 0 HP survives and only a negative result starts defeat. | 3,325 | [Assembly](kungfu.s#L7664) · [C](kungfu.c#L13071) |
| `$C4F8` | `PlayDefeatSound`<br>Timeout and lethal damage both stop the clock, set the knockout flag and move Thomas down 8 px. | 40 | [Assembly](kungfu.s#L7741) · [C](kungfu.c#L13232) |
| `$C541` | `ClearHitDamage`<br>Clear the shared damage byte even if the target already had negative health. | 3,325 | [Assembly](kungfu.s#L7783) · [C](kungfu.c#L13295) |
| `$C547` | `AwardPoints`<br>Skip player slot 6. For enemy defeats, add the chain offset to the attack tier before looking up points. | 489 | [Assembly](kungfu.s#L7788) · [C](kungfu.c#L13303) |
| `$C56E` | Only type 0 at count 12 resets `$03B1`. A jump kick then overrides the award with 5,000 points. | — | [Assembly](kungfu.s#L7809) · [C](kungfu.c#L13332) |
| `$C5AC` | Demo mode skips the score deposit but still sets the popup position and lifetime. | — | [Assembly](kungfu.s#L7846) · [C](kungfu.c#L13390) |
| `$C5FD` | `DrawScorePopups`<br>Count down each active popup and draw its tiles 8 px apart, including the final tick. | 73,203 | [Assembly](kungfu.s#L7893) · [C](kungfu.c#L13475) |
| `$C65B` | `PlayerAttackBox`<br>Jumping takes priority over crouching when choosing the strike box. Facing mirrors its horizontal reach. | 2,629 | [Assembly](kungfu.s#L7945) · [C](kungfu.c#L13558) |
| `$C6FD` | `PlayerAttackBoxDone`<br>The strike box restores X before this exit. The clock also exits here when no tick is due. | 103,872 | [Assembly](kungfu.s#L8043) · [C](kungfu.c#L13726) |
| `$C6FE` | `TickFloorTimer`<br>While the clock runs, add 16 fractional units per update and spend 52 units per timer tick. | 68,530 | [Assembly](kungfu.s#L8046) · [C](kungfu.c#L13732) |
| `$C715` | `DecFloorTime`<br>Borrow through four decimal digits. A tick below zero ends the bonus or knocks Thomas out during play. | 59,773 | [Assembly](kungfu.s#L8059) · [C](kungfu.c#L13756) |
| `$C772` | `PutFloorTime`<br>Queue all four timer digits at `$20DA`, including leading zeros. | 97,273 | [Assembly](kungfu.s#L8108) · [C](kungfu.c#L13857) |
| `$C79E` | `ApplyObjectFall`<br>Use the current fall step to select a vertical offset without advancing the step here. | 22,697 | [Assembly](kungfu.s#L8132) · [C](kungfu.c#L13891) |
| `$C7A5` | `AddObjY`<br>Add the offset in A to the slot Y coordinate with byte wrap and no incoming carry. | 37,491 | [Assembly](kungfu.s#L8137) · [C](kungfu.c#L13899) |
| `$C7AA` | `AddObjYDone`<br>The vertical move leaves the new Y in A. An expired clock also exits here before the bars update. | 37,491 | [Assembly](kungfu.s#L8142) · [C](kungfu.c#L13907) |
| `$C7AB` | `UpdateHud`<br>When the heal timer expires during play, a boss with 0 HP to 47 HP gains 1 HP and waits 13 slow ticks. | 38,248 | [Assembly](kungfu.s#L8145) · [C](kungfu.c#L13913) |
| `$C85E` | `PutBarEndSprite`<br>Add the health remainder to the adjusted bar base. At 24 HP, the cap sprite exposes one extra pixel. | 76,496 | [Assembly](kungfu.s#L8237) · [C](kungfu.c#L14078) |
| `$C88B` | `CheckBossHitsDone`<br>The bar tip writer shares this exit with skipped boss checks, including the Giant at exactly 0 HP. | 88,339 | [Assembly](kungfu.s#L8261) · [C](kungfu.c#L14112) |
| `$C88C` | `CheckBossHits`<br>The staff fighter and Giant can hit on step 1 from phase 2 onward. A miss clears the hit flag. | 34,283 | [Assembly](kungfu.s#L8264) · [C](kungfu.c#L14118) |
| `$C931` | Add pending damage to the boss attack. The Giant can deal 21 HP by adding 9 HP from a spent punch to a 12 HP kick. | — | [Assembly](kungfu.s#L8351) · [C](kungfu.c#L14279) |
| `$C93D` | `CheckBoomerangHits`<br>Each boomerang checks its last damaging state. A new hit costs 12 HP in Game A or 18 HP in Game B. | 68,530 | [Assembly](kungfu.s#L8359) · [C](kungfu.c#L14293) |
| `$C995` | Without a free spark slot the boomerang skips recording the hit even though Thomas already lost health. | — | [Assembly](kungfu.s#L8400) · [C](kungfu.c#L14387) |
| `$C9BB` | `SmallEnemyContact`<br>A prepared small fighter can hop when Thomas crouches and the stored distance byte is 46 through 49. | 16,468 | [Assembly](kungfu.s#L8419) · [C](kungfu.c#L14420) |
| `$CAD4` | A fresh crouching contact reverses hop progress and costs Thomas 5 HP in Game A or 10 HP in Game B. | — | [Assembly](kungfu.s#L8566) · [C](kungfu.c#L14693) |
| `$CB15` | `HopYRise`<br>Start the second ascent 30 px above takeoff and subtract another 1 px per step. | 0 | [Assembly](kungfu.s#L8601) · [C](kungfu.c#L14756) |
| `$CB22` | `HopYFall`<br>Measure descent from 40 px above takeoff, adding 1 px per step. | 0 | [Assembly](kungfu.s#L8610) · [C](kungfu.c#L14768) |
| `$CB2F` | `HopYStart`<br>Recompute early ascent from the saved takeoff height at 2 px per step. | 0 | [Assembly](kungfu.s#L8619) · [C](kungfu.c#L14780) |
| `$CB3E` | `HopYLand`<br>Resume descent at 2 px per step from 30 px above the saved takeoff position. | 0 | [Assembly](kungfu.s#L8629) · [C](kungfu.c#L14793) |
| `$CB50` | `CheckFragmentHits`<br>Set carry on fragment contact after charging Thomas 19 HP in Game A or 25 HP in Game B. | 840 | [Assembly](kungfu.s#L8641) · [C](kungfu.c#L14808) |

## Count points, lives and bonuses

| CPU | Label and behavior | Visits | Source |
| --- | --- | ---: | --- |
| `$CBA4` | `AddScore`<br>Carry decimal digits right to left, keep the raw sum in the seventh byte and clear all pending digits. | 135,954 | [Assembly](kungfu.s#L8686) · [C](kungfu.c#L14897) |
| `$CBCF` | `PutScore`<br>Send the six low digits to the player score display, omitting the high byte at `$0530`. | 39,397 | [Assembly](kungfu.s#L8714) · [C](kungfu.c#L14952) |
| `$CBFF` | `UpdateTopScore`<br>Compare all seven bytes from most significant to least and replace the Game A or B record only on a gain. | 77,942 | [Assembly](kungfu.s#L8740) · [C](kungfu.c#L14988) |
| `$CC31` | `PutTopScore`<br>Display only the low six digits of the high score for the selected game mode. | 39,329 | [Assembly](kungfu.s#L8773) · [C](kungfu.c#L15059) |
| `$CC6B` | `PutLives`<br>Display reserve lives for the active player. Three lives show as two reserves and zero stays zero. | 39,302 | [Assembly](kungfu.s#L8805) · [C](kungfu.c#L15108) |
| `$CC91` | `SetHudSprites`<br>Copy three fixed HUD sprite records into the sprite buffer starting at `$020C`. | 68 | [Assembly](kungfu.s#L8827) · [C](kungfu.c#L15140) |
| `$CC9D` | `HealthBonus`<br>Spend 1 HP and queue 100 points or 1,000 points unless the subtraction went below zero. | 245 | [Assembly](kungfu.s#L8836) · [C](kungfu.c#L15159) |
| `$CCC5` | `BonusDoneSec`<br>Set carry on bonus underflow. Spending the last health point or timer tick still leaves carry clear. | 50 | [Assembly](kungfu.s#L8858) · [C](kungfu.c#L15198) |
| `$CCC7` | `TimeBonus`<br>Attempt up to eight clock ticks, adding 10 points and checking the high score after each paid tick. | 4,848 | [Assembly](kungfu.s#L8862) · [C](kungfu.c#L15205) |
| `$CCE8` | `CheckExtraLife`<br>Outside demos, grant one extra life per player when the ten-thousands digit is at least 5. | 94,829 | [Assembly](kungfu.s#L8880) · [C](kungfu.c#L15249) |
| `$CD05` | `BlinkFloorMarker`<br>Flip the marker tile when the timer expires and queue a write to the current floor position every call. | 39,257 | [Assembly](kungfu.s#L8896) · [C](kungfu.c#L15283) |
| `$CD5A` | `CheckBoss5Hits`<br>Mr. X tests contact on step 2 of phases 2 through 5 and replaces pending damage with his own. | 34,283 | [Assembly](kungfu.s#L8942) · [C](kungfu.c#L15341) |

## Choose boss actions

| CPU | Label and behavior | Visits | Source |
| --- | --- | ---: | --- |
| `$CFA0` | `Boss1Handler`<br>A hit on step 3 pushes the staff fighter back 14 px before the position clamp and counterattack. | 588 | [Assembly](kungfu.s#L9108) · [C](kungfu.c#L15460) |
| `$CFCC` | `BossFight`<br>Phase 0 approaches and phase 1 retreats. Later phases count down attack steps as the delay expires. | 1,259 | [Assembly](kungfu.s#L9132) · [C](kungfu.c#L15516) |
| `$CFEF` | `BossStartAttack`<br>The staff fighter and Giant take the phase from Y and start ordinary attacks at stage 2. | 11 | [Assembly](kungfu.s#L9153) · [C](kungfu.c#L15569) |
| `$CFF6` | `BossSetAttack`<br>A sets the stage while Y selects the pose, so a counter can change the pose without changing the phase. | 22 | [Assembly](kungfu.s#L9158) · [C](kungfu.c#L15581) |
| `$CFFD` | `BossAttackStepTime`<br>Cap difficulty at index 2 for timing, then handle the stage 2 windup separately. | 44 | [Assembly](kungfu.s#L9163) · [C](kungfu.c#L15589) |
| `$D018` | The low two bits of `$1A` give the first-loop Giant a windup of 19, 20, 22 or 21 updates in that order. | — | [Assembly](kungfu.s#L9181) · [C](kungfu.c#L15625) |
| `$D038` | `BossFightDone`<br>Keep the current stage until `$30` expires. Only entry into stage 1 queues noise effect 2. | 426 | [Assembly](kungfu.s#L9203) · [C](kungfu.c#L15670) |
| `$D039` | `BossEndAttacks`<br>After the last attack, use difficulty and the low two bits of `$1A` to time the retreat. | 5 | [Assembly](kungfu.s#L9206) · [C](kungfu.c#L15676) |
| `$D03C` | `Boss2Handler`<br>The first hit opens a 16-update window. A second hit can push the thrower 16 px right, up to `$0690` on page 6. | 636 | [Assembly](kungfu.s#L9209) · [C](kungfu.c#L15681) |
| `$D0E6` | `Boss3Handler`<br>A jump hit forces a counter. A grounded hit starts an attack only if the Giant is walking or retreating. | 682 | [Assembly](kungfu.s#L9299) · [C](kungfu.c#L15873) |
| `$D103` | `BossCounterAttack`<br>Reset the attack count and start at stage 3. The counter pose index is two entries beyond the chosen phase. | 11 | [Assembly](kungfu.s#L9313) · [C](kungfu.c#L15905) |
| `$D115` | `Boss3Fight`<br>The Giant shares the staff fighter attack sequence, with a separate timing table selected by floor. | 677 | [Assembly](kungfu.s#L9324) · [C](kungfu.c#L15926) |
| `$D118` | `Boss4Handler`<br>Check the double first. An active trick takes priority over hit reactions and casting. | 773 | [Assembly](kungfu.s#L9327) · [C](kungfu.c#L15931) |
| `$D143` | A second hit while `$32` and `$039A` are set selects trick 3, which sends slot 5 to the vanish routine. | — | [Assembly](kungfu.s#L9348) · [C](kungfu.c#L15980) |
| `$D1C3` | `Boss4TryDouble`<br>Require `$3C`, `$25` and `$7D` to be zero, the range flag set and the upper four bits of `$69` clear. | 773 | [Assembly](kungfu.s#L9422) · [C](kungfu.c#L16133) |
| `$D217` | `StartBoss4Double`<br>Give the new double 11 updates on its action timer and clear the walk flag for Thomas. | 0 | [Assembly](kungfu.s#L9462) · [C](kungfu.c#L16204) |
| `$D21F` | `SetBossTimers`<br>Callers supply zero in A to cancel pending attacks, retreat, cast delay and the active cast timer together. | 0 | [Assembly](kungfu.s#L9468) · [C](kungfu.c#L16213) |
| `$D23E` | `Boss4DoubleDone`<br>Failed checks leave the trick alone. Once `$38` expires, an existing double can switch the pair to trick 8. | 773 | [Assembly](kungfu.s#L9487) · [C](kungfu.c#L16245) |
| `$D23F` | `Boss4DoubleHandler`<br>Outside active tricks, animate the double's cast and track Thomas using the offset at `$039F` when he walks. | 0 | [Assembly](kungfu.s#L9490) · [C](kungfu.c#L16251) |
| `$D2E3` | `ClampToFloorEnd`<br>Both initial placement and tracking cap positions on page 6 at world X `$0690`. | 0 | [Assembly](kungfu.s#L9581) · [C](kungfu.c#L16420) |
| `$D2E9` | `StoreWorldXStand`<br>Store the low byte supplied by either boundary and reset the walking pose to pose 0. | 0 | [Assembly](kungfu.s#L9586) · [C](kungfu.c#L16428) |
| `$D2EF` | `ClampDone`<br>Skip repositioning when Thomas is still, or keep the current pose when neither boundary applies. | 0 | [Assembly](kungfu.s#L9591) · [C](kungfu.c#L16436) |
| `$D2F0` | `ClampToPage4`<br>A tracked double below page 4 snaps to world X `$0400` and resets to pose 0. | 0 | [Assembly](kungfu.s#L9594) · [C](kungfu.c#L16442) |
| `$D2F8` | `Boss5Handler`<br>A hit overrides the phase table and puts Mr. X in phase 7 for 7 updates with pose `$15`. | 776 | [Assembly](kungfu.s#L9600) · [C](kungfu.c#L16451) |
| `$D325` | Adding B on frame 12,899 of the 3:30.287 run sends this jump to `$D475` on frame 12,913. | — | [Assembly](kungfu.s#L9624) · [C](kungfu.c#L16482) |

## Move Mr. X and the other bosses

| CPU | Label and behavior | Visits | Source |
| --- | --- | ---: | --- |
| `$D328` | `Boss5Walk`<br>Mr. X clears the retreat phase and wait timer when the stored distance byte is at least 64. | 606 | [Assembly](kungfu.s#L9627) · [C](kungfu.c#L16487) |
| `$D33A` | When `$05` is below 32, an alert skips the guard roll and goes straight to the jump or block decision. | — | [Assembly](kungfu.s#L9637) · [C](kungfu.c#L16505) |
| `$D38A` | `Boss5Attack`<br>An alert selects a guard threshold by player action, attack phase and difficulty. Game A subtracts `$19`. | 25 | [Assembly](kungfu.s#L9686) · [C](kungfu.c#L16592) |
| `$D3C2` | In the first Game A loop, an alerted Mr. X in phase 3 guards against a jump kick when `$1C` &lt;= 78. | — | [Assembly](kungfu.s#L9718) · [C](kungfu.c#L16650) |
| `$D3C6` | `Boss5StartJump`<br>Cancel the attack timer and stage. Mr. X jumps only with bit 1 set and bit 5 clear in `$69`. Otherwise he blocks. | 5 | [Assembly](kungfu.s#L9722) · [C](kungfu.c#L16657) |
| `$D3E6` | `Boss5WalkDone`<br>A walk with carry clear and a newly armed jump both skip attack selection for this update. | 496 | [Assembly](kungfu.s#L9740) · [C](kungfu.c#L16686) |
| `$D3E7` | `Boss5Block`<br>Load `$30` with 13 updates and shift that value right to select phase 6, then queue noise effect 1. | 0 | [Assembly](kungfu.s#L9743) · [C](kungfu.c#L16692) |
| `$D3F6` | `Boss5BlockDone`<br>A timed attack also exits here with its pose and stage unchanged while `$30` is nonzero. | 25 | [Assembly](kungfu.s#L9753) · [C](kungfu.c#L16705) |
| `$D3F7` | `Boss5AttackStep`<br>When the stage counter underflows, chain another attack only with attacks left and `$05` below 32. | 25 | [Assembly](kungfu.s#L9756) · [C](kungfu.c#L16711) |
| `$D40F` | `Boss5NextAttack`<br>Take the attack phase from A and use it to select the opening pose for stage 3. | 10 | [Assembly](kungfu.s#L9770) · [C](kungfu.c#L16740) |
| `$D41E` | `Boss5SetStepTime`<br>All three attack phases share a delay table indexed by stage. Only stage 2 can hit Thomas. | 10 | [Assembly](kungfu.s#L9779) · [C](kungfu.c#L16756) |
| `$D426` | `Boss5EndAttacks`<br>Load `$3C` with 4 slow ticks before retreating. A stored distance byte of 64 or more can end the wait early. | 5 | [Assembly](kungfu.s#L9785) · [C](kungfu.c#L16765) |
| `$D42A` | `Boss5BackOff`<br>Shift Mr. X left by 9 px unless his world X is already below `$0070`. The test precedes the move. | 10 | [Assembly](kungfu.s#L9789) · [C](kungfu.c#L16772) |
| `$D43B` | `Boss5StartBackOff`<br>Clear the contact alert and enter phase 1 with one slow tick on the retreat timer. | 15 | [Assembly](kungfu.s#L9800) · [C](kungfu.c#L16793) |
| `$D445` | `Boss5JumpPhase`<br>Count jump steps down before reading height and delay. At step 3 only `$1B` &gt;= `$CD` enables the stage 2 strike. | 105 | [Assembly](kungfu.s#L9806) · [C](kungfu.c#L16801) |
| `$D474` | `Boss5JumpDone`<br>A running timer or a failed step 3 strike roll leaves the current pose alone. | 95 | [Assembly](kungfu.s#L9832) · [C](kungfu.c#L16849) |
| `$D475` | `Boss5BlockPhase`<br>After 13 updates Mr. X keeps blocking while Thomas has both a nonzero pose and a nonzero action. | 0 | [Assembly](kungfu.s#L9835) · [C](kungfu.c#L16855) |
| `$D482` | `Boss5HitPhase`<br>The hit reaction ends when `$30` reaches zero, with the same wait and retreat as a completed attack. | 35 | [Assembly](kungfu.s#L9844) · [C](kungfu.c#L16879) |
| `$D487` | `DrawBoss5Part`<br>Offset two sprites by pose, space them 8 px apart and check each X high byte separately before drawing. | 7,320 | [Assembly](kungfu.s#L9849) · [C](kungfu.c#L16891) |
| `$D4DD` | `ObjWalkClc`<br>Clear carry even when drawing was skipped. A walk with no fractional overflow also exits here. | 8,526 | [Assembly](kungfu.s#L9898) · [C](kungfu.c#L16979) |
| `$D4DF` | `BossWalkLeft`<br>Load Y with -1 px so the next whole step reduces world X. | 710 | [Assembly](kungfu.s#L9902) · [C](kungfu.c#L16986) |
| `$D4E3` | `BossWalkRight`<br>Load Y with +1 px and let the walk accumulator decide whether to move. | 985 | [Assembly](kungfu.s#L9906) · [C](kungfu.c#L16993) |
| `$D4E5` | `BossWalk`<br>Select boss slot 5 while preserving the signed horizontal step in Y. | 1,695 | [Assembly](kungfu.s#L9909) · [C](kungfu.c#L16999) |
| `$D4E7` | `ObjWalkStep`<br>Toggle the pose when `$30` expires and apply Y to world X only when the fraction at `$049D` overflows. | 3,156 | [Assembly](kungfu.s#L9912) · [C](kungfu.c#L17005) |
| `$D505` | `BossApproach`<br>Set carry and choose an attack count only when the stored 16-bit distance is below the floor threshold. | 1,849 | [Assembly](kungfu.s#L9928) · [C](kungfu.c#L17034) |
| `$D51A` | `SetBossAttackCount`<br>Compute twice the difficulty in `$00` but read the first two count thresholds for the floor regardless. | 128 | [Assembly](kungfu.s#L9939) · [C](kungfu.c#L17056) |
| `$D53C` | Override the random count with 3 attacks for the boomerang thrower on floor index 1. | — | [Assembly](kungfu.s#L9959) · [C](kungfu.c#L17087) |
| `$D548` | `BossWalkToPlayer`<br>Wait from the floor's stop page through page 4 unless the Wizard faces right. | 1,818 | [Assembly](kungfu.s#L9969) · [C](kungfu.c#L17107) |
| `$D563` | `BossGoLeft`<br>Walk left for a left-facing approach or a right-facing retreat. | 710 | [Assembly](kungfu.s#L9986) · [C](kungfu.c#L17141) |
| `$D566` | `BossGoRight`<br>Walk right for a right-facing approach or a left-facing retreat. | 985 | [Assembly](kungfu.s#L9989) · [C](kungfu.c#L17146) |
| `$D569` | `BossBackOff`<br>Retreat opposite the facing direction until `$44` expires or a world position limit stops the boss. | 164 | [Assembly](kungfu.s#L9992) · [C](kungfu.c#L17151) |
| `$D59E` | `BossWalkDone`<br>Carry distinguishes a completed retreat from an approach stalled on the wait page. | 287 | [Assembly](kungfu.s#L10025) · [C](kungfu.c#L17223) |
| `$D59F` | Provisional code after RTS selects a delay from `$CDF6`. The map traversal and ten original runs never entered here. | — | [Assembly](kungfu.s#L10027) · [C](kungfu.c#L17229) |

## Move projectiles and the Wizard’s double

| CPU | Label and behavior | Visits | Source |
| --- | --- | ---: | --- |
| `$D5A9` | `StartBossBackOff`<br>Combine difficulty with the low two bits of `$1A` to pick one of four retreat delays per level. | 5 | [Assembly](kungfu.s#L10034) · [C](kungfu.c#L17239) |
| `$D5BA` | `SetBossBackOff`<br>Store the delay in `$44`, enter phase 1 and reset the step. Mr. X starts in pose 2. | 20 | [Assembly](kungfu.s#L10046) · [C](kungfu.c#L17254) |
| `$D5CE` | `ChooseBossAttack`<br>Compare `$19` with the floor's threshold pair for this difficulty. A roll of `$FF` skips attack 4. | 52 | [Assembly](kungfu.s#L10060) · [C](kungfu.c#L17278) |
| `$D5FE` | `WorldToScreenX`<br>Subtract scroll from all 17 world positions, biasing the visible screen page to 1. | 109,670 | [Assembly](kungfu.s#L10089) · [C](kungfu.c#L17325) |
| `$D615` | `BoomerangDone`<br>Exit after projecting the last slot or when the second boomerang cannot start. | 110,051 | [Assembly](kungfu.s#L10106) · [C](kungfu.c#L17355) |
| `$D616` | `SpawnBoomerang`<br>Arm the first throw if both slots are idle. A second needs `$30` clear, a nonzero step and slot 0 in state 3. | 386 | [Assembly](kungfu.s#L10109) · [C](kungfu.c#L17361) |
| `$D658` | `RandomByDifficulty`<br>Use three difficulty thresholds to choose a pair of results, the throw kind in A and arc index in `$00`. | 5 | [Assembly](kungfu.s#L10140) · [C](kungfu.c#L17424) |
| `$D67C` | `SetBoomerangThrowPose`<br>Skip idle slots and hold the pose while `$30` runs, except in catch state 5. | 772 | [Assembly](kungfu.s#L10162) · [C](kungfu.c#L17464) |
| `$D689` | `SetBoomerangPose`<br>Index the thrower's pose table with the sum of the boomerang state and kind. | 361 | [Assembly](kungfu.s#L10170) · [C](kungfu.c#L17483) |
| `$D696` | `SetBoomerangPoseDone`<br>Leave X on the current slot so the caller can check both throws in descending order. | 777 | [Assembly](kungfu.s#L10178) · [C](kungfu.c#L17494) |
| `$D697` | `UpdateBoomerangs`<br>Update slot 1 before slot 0. Both throws share `$30` for release and catch delays. | 68,530 | [Assembly](kungfu.s#L10181) · [C](kungfu.c#L17500) |
| `$D6AB` | Subtract 22 px from the boss's low X byte and copy the high byte without propagating a borrow. | — | [Assembly](kungfu.s#L10192) · [C](kungfu.c#L17526) |
| `$D6E6` | Turn after at least 128 px of outbound travel and apply the next vertical arc offset. | — | [Assembly](kungfu.s#L10224) · [C](kungfu.c#L17588) |
| `$D787` | `MoveBoomerang`<br>Add 1 px plus the carry from a 160/256 px fraction to distance, then apply direction and scroll to X. | 1,217 | [Assembly](kungfu.s#L10307) · [C](kungfu.c#L17749) |
| `$D7F9` | `MoveBoomerangDone`<br>Exit after the high byte adjustment or once both boomerang slots have been processed. | 69,747 | [Assembly](kungfu.s#L10371) · [C](kungfu.c#L17877) |
| `$D7FA` | `DrawBoomerangs`<br>Append a four-byte sprite to list B for each boomerang in flight on screen page 1. | 73,203 | [Assembly](kungfu.s#L10374) · [C](kungfu.c#L17883) |
| `$D840` | `Boss4Trick`<br>Dispatch the Wizard's trick by `$7D`. Phase 3 starts the vanish sequence and phase 4 brings him back. | 0 | [Assembly](kungfu.s#L10411) · [C](kungfu.c#L17949) |
| `$D8F0` | `ObjVanish`<br>Set state bit 3 at step 4. At step 7 skip relocation for trick 8 or world page 4. | 0 | [Assembly](kungfu.s#L10507) · [C](kungfu.c#L18122) |
| `$D930` | `PlaceNearPlayerDone`<br>Keep the computed position when the page differs from 6 or the low X byte is below `$90`. | 0 | [Assembly](kungfu.s#L10544) · [C](kungfu.c#L18194) |
| `$D931` | `PlaceNearPlayer`<br>Offset Thomas's world X by `$00`, subtracting for a right-facing object. Clamp at `$0690` on page 6. | 0 | [Assembly](kungfu.s#L10547) · [C](kungfu.c#L18200) |
| `$D968` | `ObjAppear`<br>Clear state bit 3 on step 5 and advance the trick on step 7. | 0 | [Assembly](kungfu.s#L10579) · [C](kungfu.c#L18260) |
| `$D99B` | `ObjAppearDone`<br>Skip the swap while the double is appearing or when the low bit of `$19` is clear. | 0 | [Assembly](kungfu.s#L10610) · [C](kungfu.c#L18322) |
| `$D99C` | `Boss4DoublePhase`<br>Run the double's appearance through phase 7, then clear the timers and let bit 0 of `$19` decide the swap. | 0 | [Assembly](kungfu.s#L10613) · [C](kungfu.c#L18328) |
| `$D9BF` | `SwapBossAndDouble`<br>Exchange facing and both world X bytes between the Wizard and his double. Their object types stay put. | 0 | [Assembly](kungfu.s#L10631) · [C](kungfu.c#L18365) |
| `$D9E6` | `SwapDone`<br>After a swap or an incomplete vanish, keep the double's slot allocated. | 0 | [Assembly](kungfu.s#L10652) · [C](kungfu.c#L18389) |
| `$D9E7` | `Boss4DoubleEnd`<br>Swap positions if the double's low screen X is at least the Wizard's, then vanish and free the double at phase 9. | 0 | [Assembly](kungfu.s#L10655) · [C](kungfu.c#L18395) |
| `$DA0E` | `Boss4CheckRange`<br>Mark the Wizard in range only on screen page 1 with a stored distance byte below 64. | 398 | [Assembly](kungfu.s#L10674) · [C](kungfu.c#L18435) |
| `$DA51` | `Boss4Cast`<br>When the cast step drops to 2, try to allocate a missile. A full slot list also skips the pose update. | 380 | [Assembly](kungfu.s#L10715) · [C](kungfu.c#L18513) |
| `$DAB8` | `SetMissileTarget`<br>Aim 128 px along the facing direction from the current world X, before the Wizard offsets the missile. | 25 | [Assembly](kungfu.s#L10775) · [C](kungfu.c#L18617) |

## Write screen updates

| CPU | Label and behavior | Visits | Source |
| --- | --- | ---: | --- |
| `$DAEA` | `WritePpuRecord`<br>Bit 7 selects a 32-byte stride, bit 6 repeats one byte and a zero six-bit count requests 64 writes. | 474,021 | [Assembly](kungfu.s#L10807) · [C](kungfu.c#L18664) |
| `$DB21` | After a destination high byte of `$3F`, point the PPU at `$3F00` and then `$0000`. | — | [Assembly](kungfu.s#L10847) · [C](kungfu.c#L18739) |
| `$DB3E` | `WritePpuStrings`<br>Read PPU status to reset the address latch for each record. A zero destination high byte ends the list. | 609,471 | [Assembly](kungfu.s#L10864) · [C](kungfu.c#L18766) |

## Update the sound hardware

| CPU | Label and behavior | Visits | Source |
| --- | --- | ---: | --- |
| `$F831` | `UpdateSound`<br>Run the four effect handlers before the sequencer, then clear all five request bytes at `$FB` through `$FF`. | 135,450 | [Assembly](kungfu.s#L10891) · [C](kungfu.c#L18780) |
| `$F852` | `Sq1SetRegs`<br>Write Y to the first pulse sweep register before X sets control, keeping A for the timer lookup. | 960 | [Assembly](kungfu.s#L10907) · [C](kungfu.c#L18819) |
| `$F858` | `SetSq1Freq`<br>Set X to zero so the shared timer writes target `$4002` and `$4003`. | 1,323 | [Assembly](kungfu.s#L10911) · [C](kungfu.c#L18826) |
| `$F85A` | `SetChannelFreq`<br>If the low byte is zero, skip both writes and leave Z set. Otherwise set bit 3 in the high byte. | 10,861 | [Assembly](kungfu.s#L10914) · [C](kungfu.c#L18832) |
| `$F86C` | `Sq2SetRegs`<br>Write X and Y to the second pulse control and sweep registers without touching its timer. | 7,296 | [Assembly](kungfu.s#L10925) · [C](kungfu.c#L18853) |
| `$F873` | `Sq2SetRegsFreq`<br>Write control from X before the sweep and timer setup overwrites X. | 1,274 | [Assembly](kungfu.s#L10930) · [C](kungfu.c#L18861) |
| `$F876` | `Sq2SetSweepFreq`<br>Write Y to `$4005` and continue with the timer lookup, leaving `$4004` alone at this entry. | 1,274 | [Assembly](kungfu.s#L10934) · [C](kungfu.c#L18867) |
| `$F879` | `SetSq2Freq`<br>Loading X with a 4-byte offset selects the second pulse and guarantees the branch. | 8,575 | [Assembly](kungfu.s#L10937) · [C](kungfu.c#L18873) |
| `$F87D` | `SetTriFreq`<br>Use an 8-byte offset to redirect the shared timer writes to `$400A` and `$400B`. | 963 | [Assembly](kungfu.s#L10941) · [C](kungfu.c#L18880) |
| `$F887` | `Sq1PuffStart`<br>Start a 21-tick countdown and set up the triangle before the first pulse update. | 45 | [Assembly](kungfu.s#L10952) · [C](kungfu.c#L18887) |
| `$F895` | `Sq1Puff`<br>Use the remaining tick count to overwrite the control byte that the shared setup just wrote. | 945 | [Assembly](kungfu.s#L10960) · [C](kungfu.c#L18898) |
| `$F8A6` | `Sq1PotStart`<br>Start a 14-tick countdown and run the noise check before the first decrement. | 10 | [Assembly](kungfu.s#L10969) · [C](kungfu.c#L18914) |
| `$F8B3` | `Sq1Pot`<br>Above 10 ticks, skip noise writes if another effect owns noise. At 10 ticks, change the pulse sweep. | 140 | [Assembly](kungfu.s#L10977) · [C](kungfu.c#L18925) |
| `$F8DC` | `Sq1SfxTick`<br>When the countdown expires, clear the active flag and triangle control before silencing pulse and noise. | 1,110 | [Assembly](kungfu.s#L10998) · [C](kungfu.c#L18967) |
| `$F8E7` | `SilenceSq1Noise`<br>Write `$90` to both control registers and leave it in A for the caller at `$FBCC`. | 144 | [Assembly](kungfu.s#L11005) · [C](kungfu.c#L18981) |
| `$F8EF` | `Sq1SfxRts`<br>Both the running and expired paths leave Z clear, so the caller cannot test expiry with BEQ. | 1,194 | [Assembly](kungfu.s#L11010) · [C](kungfu.c#L18989) |
| `$F8F0` | `UpdateSq1Sfx`<br>Save the full request before shifting it. The lowest set bit among bits 0 through 2 wins. | 135,450 | [Assembly](kungfu.s#L11013) · [C](kungfu.c#L18995) |
| `$F92A` | `Sq2Sfx1Start`<br>Save the request from Y and count this update as the first of 54 ticks. | 5 | [Assembly](kungfu.s#L11050) · [C](kungfu.c#L19078) |
| `$F93A` | `Sq2Sfx1`<br>Only change the pulse timer when the countdown reaches 24 ticks, before the decrement. | 270 | [Assembly](kungfu.s#L11059) · [C](kungfu.c#L19090) |
| `$F948` | `Sq2TallyStart`<br>Each accepted tally request resets the countdown to 8 ticks, even if a tally is already running. | 1,269 | [Assembly](kungfu.s#L11068) · [C](kungfu.c#L19109) |
| `$F958` | `Sq2SfxTick`<br>At expiry, clear the second pulse effect flag and write `$90` to its control register. | 5,440 | [Assembly](kungfu.s#L11077) · [C](kungfu.c#L19121) |
| `$F967` | `UpdateSq2Sfx`<br>Request `$04` takes priority over an active bit 0 effect, which in turn blocks both start requests. | 135,450 | [Assembly](kungfu.s#L11087) · [C](kungfu.c#L19141) |
| `$F97E` | `Sq2StopMusic`<br>Jump to the stop routine so its RTS resumes the driver at the noise update. | 43 | [Assembly](kungfu.s#L11103) · [C](kungfu.c#L19179) |
| `$F9B9` | `NoiseHitStart`<br>Load 12 ticks and use that full count as the first lookup index. | 265 | [Assembly](kungfu.s#L11117) · [C](kungfu.c#L19184) |
| `$F9BE` | `NoiseHit`<br>Use the current countdown for both lookups. A zero control byte falls through to swing setup. | 2,197 | [Assembly](kungfu.s#L11121) · [C](kungfu.c#L19191) |
| `$F9C9` | `NoiseSwingStart`<br>Replace the noise countdown with 10 ticks and apply the first settings immediately. | 5 | [Assembly](kungfu.s#L11127) · [C](kungfu.c#L19200) |
| `$F9CE` | `NoiseSwing`<br>Use the same countdown index for both lookups. The second load sets Z for the branch. | 35 | [Assembly](kungfu.s#L11131) · [C](kungfu.c#L19207) |
| `$F9D7` | `NoiseSetRegsJmp1`<br>Forward nonzero control values to `$FA10` without changing X or A. Zero falls into dispatch. | 2,232 | [Assembly](kungfu.s#L11136) · [C](kungfu.c#L19215) |
| `$F9D9` | `UpdateNoiseSfx`<br>Save the request mask before shifting it. An empty queue resumes the saved effect by lowest bit. | 135,450 | [Assembly](kungfu.s#L11139) · [C](kungfu.c#L19221) |
| `$FA10` | `NoiseSetRegsJmp2`<br>Branch around step setup when A is nonzero, keeping the selected period in X. | 2,719 | [Assembly](kungfu.s#L11172) · [C](kungfu.c#L19301) |
| `$FA12` | `NoiseStepStart`<br>Set up 3 ticks of noise. The remaining ticks only advance the countdown. | 981 | [Assembly](kungfu.s#L11175) · [C](kungfu.c#L19307) |
| `$FA1B` | `NoiseSetRegs`<br>Write control and period before reloading the length register, then count this tick. | 3,700 | [Assembly](kungfu.s#L11181) · [C](kungfu.c#L19316) |
| `$FA26` | `NoiseSfxTick`<br>When the timer reaches zero, write `$F0` to `$400C` and clear the active noise mask. | 5,662 | [Assembly](kungfu.s#L11187) · [C](kungfu.c#L19325) |
| `$FA35` | `NoiseSfxRts`<br>Z is set on expiry by the final zero load and clear while the countdown is still running. | 5,662 | [Assembly](kungfu.s#L11195) · [C](kungfu.c#L19340) |
| `$FA8A` | `UpdateDmcSfx`<br>An active DMC effect bypasses the request queue, so the driver discards any new request this tick. | 135,450 | [Assembly](kungfu.s#L11215) · [C](kungfu.c#L19346) |
| `$FB3C` | `UpdateMusic`<br>A pending request takes priority over the active sequence. If both are zero, leave all timers alone. | 135,450 | [Assembly](kungfu.s#L11308) · [C](kungfu.c#L19527) |
| `$FBC2` | `StopMusic`<br>Clear the active sequence and triangle control, then reuse the value left in A by the shared mute routine. | 84 | [Assembly](kungfu.s#L11381) · [C](kungfu.c#L19669) |
| `$FBD0` | `MusicSq2NoteLen`<br>Save the new countdown length and advance the second pulse cursor once more before checking ownership. | 3,243 | [Assembly](kungfu.s#L11389) · [C](kungfu.c#L19684) |
| `$FBDC` | `MusicSq2Note`<br>An active effect blocks the second pulse register writes but still lets the software timer reload. | 7,303 | [Assembly](kungfu.s#L11396) · [C](kungfu.c#L19698) |
| `$FC09` | `MusicSq2Envelope`<br>Skip the second pulse envelope while an effect owns the channel. Otherwise test bits 0 and 1 of `$F5`. | 56,119 | [Assembly](kungfu.s#L11422) · [C](kungfu.c#L19759) |
| `$FCD9` | `GetNoteLenPacked`<br>Keep the original byte in X and rotate bits 0, 7 and 6 into the low three bits of A, highest first. | 6,062 | [Assembly](kungfu.s#L11529) · [C](kungfu.c#L20000) |
| `$FCDF` | `GetNoteLen`<br>Discard incoming carry before adding the low three bits to the base index in `$F7`. | 9,598 | [Assembly](kungfu.s#L11537) · [C](kungfu.c#L20011) |
| `$FCE8` | `GetNoteLenRts`<br>Leave the selected tick count in A and the table index in Y for either lookup path. | 9,598 | [Assembly](kungfu.s#L11544) · [C](kungfu.c#L20021) |
