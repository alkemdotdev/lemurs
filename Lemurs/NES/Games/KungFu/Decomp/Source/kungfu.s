; Kung Fu (USA). Rebuild with the original cartridge data. See ../README.md.
; Source image SHA-256: ba57badd19db565481c5d9d7f86bfa0a919725a9661144d69925f501c9a0f4a1
; Labels adapted in Lemurs from https://github.com/ghostdogtm/spartan_x_disassembly/tree/e415392a46b6f1b99a60e24d2a9d1f627fdc7ca0
; The following license covers the adapted Spartan X labels only.
; MIT License
;
; Copyright (c) 2026 GhostDog
;
; Permission is hereby granted, free of charge, to any person obtaining a copy
; of this software and associated documentation files (the "Software"), to deal
; in the Software without restriction, including without limitation the rights
; to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
; copies of the Software, and to permit persons to whom the Software is
; furnished to do so, subject to the following conditions:
;
; The above copyright notice and this permission notice shall be included in all
; copies or substantial portions of the Software.
;
; THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
; IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
; FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
; AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
; LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
; OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
; SOFTWARE.

.setcpu "6502"
L0000 = $0000
L0001 = $0001
L0002 = $0002
L0003 = $0003
L0004 = $0004
L0005 = $0005
L0006 = $0006
L0007 = $0007
L0008 = $0008
L000A = $000A
L000B = $000B
L000D = $000D
L000E = $000E
L000F = $000F
L0010_ppuCtrlShadow = $0010
L0011_ppuMaskShadow = $0011
L0012_scrollX = $0012
L0013_scrollY = $0013
L0014_joypads = $0014
L0015 = $0015
L0018_rngState = $0018
L0019 = $0019
L001A = $001A
L001B = $001B
L001C = $001C
L001D = $001D
L001E = $001E
L001F = $001F
L0020_timerTick = $0020
L0021_timersFast = $0021
L0023_actionLockTimer = $0023
L0024_walkCarryTimer = $0024
L0025_boss4CastTimer = $0025
L0026 = $0026
L002A_scrollTimer = $002A
L002B_objActTimer = $002B
L0030 = $0030
L0032_bossHitWindow = $0032
L0033_spawnGapTimer = $0033
L0034 = $0034
L0035_timersSlow = $0035
L0036_modeWaitTimer = $0036
L0037_floorStartTimer = $0037
L0038_sceneTimer = $0038
L0039 = $0039
L003A = $003A
L003B_scrollActiveTimer = $003B
L003C_bossWaitTimer = $003C
L003D_floor2DropTimer = $003D
L003E_bossHealTimer = $003E
L003F_objSlowTimer = $003F
L0044 = $0044
L0047_floorMarkerTimer = $0047
L0049_frameCounter = $0049
L004A_groupWait = $004A
L004B_sprLenA = $004B
L004C_sprLenB = $004C
L004D_sprLenC = $004D
L004E_oamIndex = $004E
L004F_modeStep = $004F
L0050_displayOn = $0050
L0051_gameMode = $0051
L0052_ppuJob = $0052
L0053_gameB = $0053
L0054_gameSelect = $0054
L0055_currentPlayer = $0055
L0056_defeatCount = $0056
L0057 = $0057
L0058_playerFloor = $0058
L0059 = $0059
L005A_floorEvent = $005A
L005B = $005B
L005C_lives = $005C
L005D = $005D
L005E_curDefeatCount = $005E
L005F_floor = $005F
L0060_floorClearStep = $0060
L0061_scrollNametable = $0061
L0062_playerEdgeXHi = $0062
L0063_ppuCtrlExtra = $0063
L0064_playerEdgeX = $0064
L0065_scrollPage = $0065
L0066_scrollMoved = $0066
L0067_playerWalk = $0067
L0068_playerPose = $0068
L0069_playerAction = $0069
L006A_playerInput = $006A
L006B_hardRules = $006B
L006C_timerMode = $006C
L006D_titleClearUnused = $006D
L006E_lastStep = $006E
L006F_scriptInitDone = $006F
L0070_hudToggle = $0070
L0071_floorBanner = $0071
L0072_lastWalk = $0072
L0073_spawnStepFine = $0073
L0074_spawnStep = $0074
L0075_spawnLeft = $0075
L0076_spawnDelaySet = $0076
L0077_spawnSides = $0077
L0078_floor2ObjCount = $0078
L0079_floorMarkerBlink = $0079
L007A_bossStep = $007A
L007B_bossPhase = $007B
L007C_bossAttacksLeft = $007C
L007D_boss4Trick = $007D
L007E_bossActive = $007E
L007F_boss5JumpStep = $007F
L0080_objState = $0080
L0085 = $0085
L0086 = $0086
L0087_objType = $0087
L008C = $008C
L008D = $008D
L008E_objX = $008E
L0093 = $0093
L0094 = $0094
L0095 = $0095
L0099 = $0099
L009C = $009C
L009F_objXHi = $009F
L00A4 = $00A4
L00A5 = $00A5
L00A6 = $00A6
L00AA = $00AA
L00AD = $00AD
L00B0_objY = $00B0
L00B5 = $00B5
L00B6 = $00B6
L00B7_objPose = $00B7
L00BC = $00BC
L00BD = $00BD
L00BE_difficulty = $00BE
L00C0_objFacing = $00C0
L00C5 = $00C5
L00C6 = $00C6
L00C7_objStep = $00C7
L00CE_objWorldX = $00CE
L00D3 = $00D3
L00D4 = $00D4
L00D5 = $00D5
L00D9 = $00D9
L00DC = $00DC
L00DF_objWorldXHi = $00DF
L00E4 = $00E4
L00E5 = $00E5
L00E6 = $00E6
L00EA = $00EA
L00ED = $00ED
L00F0_musicSq2Pos = $00F0
L00F1_sq1SfxPlaying = $00F1
L00F2_sq2SfxPlaying = $00F2
L00F3_pausedSong = $00F3
L00F4_musicSq1Pos = $00F4
L00F5_musicPlaying = $00F5
L00F6_sq1SfxTimer = $00F6
L00F7_noteLenOffset = $00F7
L00F8_musicTriPos = $00F8
L00F9_musicData = $00F9
L00FA = $00FA
L00FB_musicQueue = $00FB
L00FC_noiseSfxQueue = $00FC
L00FD_dmcSfxQueue = $00FD
L00FE_sq2SfxQueue = $00FE
L00FF_sq1SfxQueue = $00FF
L0200_oamBuffer = $0200
L0204 = $0204
L0205 = $0205
L0206 = $0206
L0207 = $0207
L0208 = $0208
L0209 = $0209
L020A = $020A
L020B = $020B
L020C = $020C
L0300_ppuBufLen = $0300
L0301_ppuBuffer = $0301
L0302 = $0302
L0303 = $0303
L0304 = $0304
L0305 = $0305
L0306 = $0306
L0307 = $0307
L0308 = $0308
L0309 = $0309
L030A = $030A
L030B = $030B
L030C = $030C
L030D = $030D
L0320 = $0320
L035F_metaColumnX = $035F
L0360 = $0360
L0366_paused = $0366
L0367_pauseDelay = $0367
L0368_timeOver = $0368
L0369_startHeld = $0369
L036A_lastUpButton = $036A
L036B_attackLatch = $036B
L036D_curSlot = $036D
L036E_lastPlayerPose = $036E
L036F_lastPlayerAction = $036F
L0372_floorGoesRight = $0372
L0373_grabbers = $0373
L0374 = $0374
L0375_grabberSlots = $0375
L0377_grabTimer = $0377
L0378_shakeOffCount = $0378
L0379_attackKind = $0379
L037A_hitDamage = $037A
L037B_floorGoesRightCopy = $037B
L037C_liveEnemies = $037C
L037D_drawIndex = $037D
L037E_throwerTimer = $037E
L037F = $037F
L0380_throwerSides = $0380
L0381_throwsPerTurn = $0381
L0382_throwerTurnDelay = $0382
L0383_lowThrowChance = $0383
L0384_plaqueColumn = $0384
L0385_plaqueDrawn = $0385
L0386_multiHitCount = $0386
L0387_spawnSlot = $0387
L0388_playerLost = $0388
L038A_walkPoseTime = $038A
L038B_walkSpeedFrac = $038B
L038C_boss5Alert = $038C
L038D_playerKnockedOut = $038D
L038F_playerFrameChanged = $038F
L0390_floorTime = $0390
L0391 = $0391
L0392 = $0392
L0393 = $0393
L0394_hopUnused = $0394
L0398_boss4PieceX = $0398
L0399_boss4PieceY = $0399
L039A_bossHitAgain = $039A
L039B_boss4DoubleOn = $039B
L039C_boss4DoubleSlot = $039C
L039D_boss4InRange = $039D
L039E_boss4DoubleCastStep = $039E
L039F_boss4DoubleDist = $039F
L03A0_endingStep = $03A0
L03A1_endingAnim = $03A1
L03A2_popupTimer = $03A2
L03AA_throwerDelay = $03AA
L03AB_timerFrac = $03AB
L03AC_shakeLastInput = $03AC
L03AD_knifeFracX = $03AD
L03B1_killCount = $03B1
L03B2_bigHealthBonus = $03B2
L03C2_drawOrder = $03C2
L03C3 = $03C3
L03C9_sparkAttr = $03C9
L03CD_demoInputIndex = $03CD
L03CF_floor4EventsOn = $03CF
L03D0_knifeY = $03D0
L03D4_knifeX = $03D4
L03D8_sparkState = $03D8
L03DC_sparkY = $03DC
L03E0_sparkX = $03E0
L03E4_throwerHold = $03E4
L03E8_knifeThrowStep = $03E8
L03EC_knifeState = $03EC
L03F0_knifeThrowCount = $03F0
L03F4_throwerTurnedBack = $03F4
L03F8_boomerangState = $03F8
L03F9 = $03F9
L03FA_boomerangFracX = $03FA
L03FC_burstWobble = $03FC
L0400_boomerangX = $0400
L0402_boomerangXHi = $0402
L0404_boomerangY = $0404
L0406_boomerangKind = $0406
L0407 = $0407
L0408_boomerangSpeed = $0408
L040A_boomerangFrame = $040A
L040C_boomerangArcStep = $040C
L040D = $040D
L040E_boomerangLive = $040E
L0410_hopState = $0410
L0414_hopStep = $0414
L0418_hopStartY = $0418
L041C_hopRise = $041C
L0420_bossAttackWait = $0420
L0421_fragmentY = $0421
L0424_fragmentSpeedX = $0424
L0427_fragmentSpeedY = $0427
L042A_fragmentFracX = $042A
L042D_fragmentFracY = $042D
L0430_fragmentActive = $0430
L0433_knifeAttr = $0433
L0437_effectTile = $0437
L043A_effectTimer = $043A
L043D_effectY = $043D
L0440_flyerPointWait = $0440
L0444_flyerMode = $0444
L044A_flyerWaveDir = $044A
L0450_flyerPointY = $0450
L0454_flyerPattern = $0454
L045A_flyerDiveStep = $045A
L0460_flyerDiveDir = $0460
L0466_flyerWavePhase = $0466
L046C_flyerWaveFrac = $046C
L0472_flyerState = $0472
L0478_objSubStep = $0478
L0480_objSubY = $0480
L0486_objFallStep = $0486
L048E_hurryOn = $048E
L048F_bossDmcSfx = $048F
L0490_objWasHit = $0490
L0495 = $0495
L0496_playerHit = $0496
L0498_objSubX = $0498
L049D = $049D
L049E = $049E
L04A0_objHealth = $04A0
L04A5_bossHealth = $04A5
L04A6_playerHealth = $04A6
L04A8_objHitFacing = $04A8
L04AE = $04AE
L04B0_objHitPlayer = $04B0
L04B5_hitThisFrame = $04B5
L04B6_attackLanded = $04B6
L04B8_objMode = $04B8
L04C0_popupPoints = $04C0
L04C7_popupX = $04C7
L04CE_popupY = $04CE
L04D5_objPointsStep = $04D5
L04DC_objDistance = $04DC
L04E3_objDistanceHi = $04E3
L04EA_objLeftOfPlayer = $04EA
L04F1 = $04F1
L04F6_missileTargetX = $04F6
L04FB_missileTargetXHi = $04FB
L0500_scoreP1 = $0500
L0507_scoreP2 = $0507
L0510_topScores = $0510
L0511 = $0511
L051E_warmBootSig = $051E
L051F = $051F
L0520_scoreAdd = $0520
L0521 = $0521
L0523 = $0523
L0524 = $0524
L0525 = $0525
L0527_scoreCarryDummy = $0527
L0528_scorePpuHi = $0528
L0529_scorePpuLo = $0529
L052A_topScorePpuHi = $052A
L052B_topScorePpuLo = $052B
L052D_extraLifeGiven = $052D
L052E = $052E
L052F_oamFillByte = $052F
L0530_score = $0530
L0531 = $0531
L0532 = $0532
L0537_demoMode = $0537
L0538_gameStartedUnused = $0538
L0539_demoInputTime = $0539
L053B_modeFlag = $053B
L053C_startMusicPlayed = $053C
L0600_sprListA = $0600
L0601 = $0601
L0602 = $0602
L0603 = $0603
L0604 = $0604
L0605 = $0605
L0606 = $0606
L0607 = $0607
L0608 = $0608
L0609 = $0609
L060A = $060A
L060B = $060B
L060C = $060C
L060D = $060D
L060E = $060E
L060F = $060F
L0634 = $0634
L06D0_sprListB = $06D0
L06D1 = $06D1
L06D2 = $06D2
L06D3 = $06D3
L06D4 = $06D4
L06D5 = $06D5
L06D6 = $06D6
L06D7 = $06D7
L06D8 = $06D8
L06D9 = $06D9
L06DA = $06DA
L06DB = $06DB
L06DC = $06DC
L06DD = $06DD
L06DE = $06DE
L06DF = $06DF
L0730_sprListC = $0730
L0731 = $0731
L0732 = $0732
L0733 = $0733
L0734 = $0734
L0735 = $0735
L0736 = $0736
L0737 = $0737
L07C0_sq2NoteLen = $07C0
L07C2_sq2NoteTimer = $07C2
L07C3_sq1EnvStep = $07C3
L07C6_sq1NoteTimer = $07C6
L07C8_triNoteLen = $07C8
L07CA_triNoteTimer = $07CA
L07D8_noiseSfxPlaying = $07D8
L07D9_dmcSfxPlaying = $07D9
L07DA_dmcSfxTimer = $07DA
L07DC_musicNoisePos = $07DC
L07DD_noiseNoteTimer = $07DD
L07DF_sq2EnvStep = $07DF
L07E3_sq2SfxTimer = $07E3
L07E8_bgmPart = $07E8
L07E9_noiseSfxTimer = $07E9
L07EB_dmcSfxStep = $07EB
L2000 = $2000
L2001 = $2001
L2002 = $2002
L2003 = $2003
L2005 = $2005
L2006 = $2006
L2007 = $2007
L4000 = $4000
L4001 = $4001
L4002 = $4002
L4003 = $4003
L4004 = $4004
L4005 = $4005
L4008 = $4008
L400C = $400C
L400E = $400E
L400F = $400F
L4010 = $4010
L4011 = $4011
L4012 = $4012
L4013 = $4013
L4014 = $4014
L4015 = $4015
L4016 = $4016
L4017 = $4017

.segment "HEADER"
    .incbin "assets.bin", 0, 16
.segment "CODE"

; $8000 pointers
L8000_GameModeHandlers:
    .word L8466_TitleHandler             ; $8000
    .word L8723_FloorStartHandler        ; $8002
    .word L8786_PlayHandler              ; $8004
    .word L8AA7_FloorClearHandler        ; $8006
    .word L8914_GameOverHandler          ; $8008
    .word L897A_SylviaHandler            ; $800A
    .word L8CC1_EndingHandler            ; $800C
L800E_ModeScripts:
    .word L801C_TitleScript              ; $800E
    .word L8024_FloorStartScript         ; $8010
    .word L8024_FloorStartScript         ; $8012
    .word L8024_FloorStartScript         ; $8014
    .word L8024_FloorStartScript         ; $8016
    .word L8044_SylviaScript             ; $8018
    .word L804E_EndingScript             ; $801A
L801C_TitleScript:
    .word L84F0_ClearGameRam             ; $801C
    .word L83EC_ScriptPalette            ; $801E
    .word L8427_TitleInit                ; $8020
    .word L8718_ScriptEnd                ; $8022
L8024_FloorStartScript:
    .word L84F0_ClearGameRam             ; $8024
    .word L8522_LoadPlayerState          ; $8026
    .word L8552_ScriptNop                ; $8028
    .word L8553_ScriptFloorAttrs         ; $802A
    .word L8552_ScriptNop                ; $802C
    .word L86A3_ScriptFloorRows          ; $802E
    .word L8552_ScriptNop                ; $8030
    .word L8563_SetupFloor               ; $8032
    .word L8552_ScriptNop                ; $8034
    .word LA8EB_SetPlayerFrameJob        ; $8036
    .word L861C_PutHud                   ; $8038
    .word L8699_ScriptFloorText          ; $803A
    .word L86A8_ScriptFloorBanner        ; $803C
    .word L8552_ScriptNop                ; $803E
    .word L8522_LoadPlayerState          ; $8040
    .word L8718_ScriptEnd                ; $8042
L8044_SylviaScript:
    .word L84F0_ClearGameRam             ; $8044
    .word L8957_ScriptPaletteAll         ; $8046
    .word L86A3_ScriptFloorRows          ; $8048
    .word L895C_SylviaSceneInit          ; $804A
    .word L8718_ScriptEnd                ; $804C
L804E_EndingScript:
    .word L8D94_EndingInit               ; $804E
    .word L8DCF_ScriptCongratulations    ; $8050
    .word L8DDC_ScriptFloorMarker        ; $8052
    .word L8718_ScriptEnd                ; $8054

; $8056 split
L8056_PpuJobLo:
    .lobytes L0301_ppuBuffer             ; $8056
    .lobytes L0301_ppuBuffer             ; $8057
    .lobytes L0301_ppuBuffer             ; $8058
    .lobytes L0301_ppuBuffer             ; $8059
    .lobytes L0301_ppuBuffer             ; $805A
    .lobytes LDB6C_JobSprPal23           ; $805B
    .lobytes L9703_JobFloorAttrs         ; $805C
    .lobytes L97C1_JobFloorScenery       ; $805D
    .lobytes L9839_JobFloorScenery1      ; $805E
    .lobytes L98A2_JobFloorScenery2      ; $805F
    .lobytes L990B_JobStairs             ; $8060
    .lobytes L9940_JobStairs1            ; $8061
    .lobytes LDB90_JobPalette            ; $8062
    .lobytes L9AC4_JobTimeOver           ; $8063
    .lobytes L9ADB_JobPlayerFloor        ; $8064
    .lobytes L9AF1_JobReady              ; $8065
    .lobytes L9AFC_JobClearText          ; $8066
    .lobytes L99F4_JobSylviaAttrs        ; $8067
    .lobytes L9A28_JobHelpMe             ; $8068
    .lobytes L9A3C_JobSylvia             ; $8069
    .lobytes L9A46_JobHelpMeClear        ; $806A
    .lobytes LDB88_JobSprPal0            ; $806B
    .lobytes LDB80_JobSprPal3            ; $806C
    .lobytes L0301_ppuBuffer             ; $806D
    .lobytes L95A3_JobTitleAttrs         ; $806E
    .lobytes LDBB8_JobPaletteAll         ; $806F
    .lobytes LDBB0_JobSprPal2            ; $8070
    .lobytes L957E_JobErasePlayer        ; $8071
    .lobytes L0301_ppuBuffer             ; $8072
    .lobytes LDB5C_JobBossPal2           ; $8073
    .lobytes L0301_ppuBuffer             ; $8074
    .lobytes LDB64_JobBossPal4           ; $8075
    .lobytes LDB78_JobBossPal5           ; $8076
    .lobytes L9A4F_JobCongratulations    ; $8077
    .lobytes L9A93_JobEndingText         ; $8078
    .lobytes L9975_JobFloorRows          ; $8079
    .lobytes L0301_ppuBuffer             ; $807A
    .lobytes L9032_PpuStrings            ; $807B
    .lobytes L9053_PlayerFrame01         ; $807C
    .lobytes L9074_PlayerFrame02         ; $807D
    .lobytes L9090_PlayerFrame03         ; $807E
    .lobytes L90AC_PlayerFrame04         ; $807F
    .lobytes L90D1_PlayerFrame05         ; $8080
    .lobytes L90F6_PlayerFrame06         ; $8081
    .lobytes L9117_PlayerFrame07         ; $8082
    .lobytes L9138_PlayerFrame08         ; $8083
    .lobytes L9158_PlayerFrame09         ; $8084
    .lobytes L9178_PlayerFrame0A         ; $8085
    .lobytes L9194_PlayerFrame0B         ; $8086
    .lobytes L91B0_PlayerFrame0C         ; $8087
    .lobytes L91D2_PlayerFrame0D         ; $8088
    .lobytes L91F4_PlayerFrame0E         ; $8089
    .lobytes L920F_PlayerFrame0F         ; $808A
    .lobytes L922A_PlayerFrame10         ; $808B
    .lobytes L9245_PlayerFrame11         ; $808C
    .lobytes L9260_PlayerFrame12         ; $808D
    .lobytes L9279_PlayerFrame13         ; $808E
    .lobytes L9292_PlayerFrame14         ; $808F
    .lobytes L92B7_PlayerFrame15         ; $8090
    .lobytes L92DC_PlayerFrame16         ; $8091
    .lobytes L92FD_PlayerFrame17         ; $8092
    .lobytes L931E_PlayerFrame18         ; $8093
    .lobytes L9343_PlayerFrame19         ; $8094
    .lobytes L9368_PlayerFrame1A         ; $8095
    .lobytes L9389_PlayerFrame1B         ; $8096
    .lobytes L93AA_PlayerFrame1C         ; $8097
    .lobytes L93CF_PlayerFrame1D         ; $8098
    .lobytes L93F4_PlayerFrame1E         ; $8099
    .lobytes L9416_PlayerFrame1F         ; $809A
    .lobytes L9438_PlayerFrame20         ; $809B
    .lobytes L9456_PlayerFrame21         ; $809C
    .lobytes L9474_PlayerFrame22         ; $809D
    .lobytes L9494_PlayerFrame23         ; $809E
    .lobytes L94B4_PlayerFrame24         ; $809F
    .lobytes L94D3_PlayerFrame25         ; $80A0
    .lobytes L94F2_PlayerFrame26         ; $80A1
    .lobytes L9519_PlayerFrame27         ; $80A2
    .lobytes L9540_PlayerFrame28         ; $80A3
    .lobytes L955F_PlayerFrame29         ; $80A4
L80A5_PpuJobHi:
    .hibytes L0301_ppuBuffer             ; $80A5
    .hibytes L0301_ppuBuffer             ; $80A6
    .hibytes L0301_ppuBuffer             ; $80A7
    .hibytes L0301_ppuBuffer             ; $80A8
    .hibytes L0301_ppuBuffer             ; $80A9
    .hibytes LDB6C_JobSprPal23           ; $80AA
    .hibytes L9703_JobFloorAttrs         ; $80AB
    .hibytes L97C1_JobFloorScenery       ; $80AC
    .hibytes L9839_JobFloorScenery1      ; $80AD
    .hibytes L98A2_JobFloorScenery2      ; $80AE
    .hibytes L990B_JobStairs             ; $80AF
    .hibytes L9940_JobStairs1            ; $80B0
    .hibytes LDB90_JobPalette            ; $80B1
    .hibytes L9AC4_JobTimeOver           ; $80B2
    .hibytes L9ADB_JobPlayerFloor        ; $80B3
    .hibytes L9AF1_JobReady              ; $80B4
    .hibytes L9AFC_JobClearText          ; $80B5
    .hibytes L99F4_JobSylviaAttrs        ; $80B6
    .hibytes L9A28_JobHelpMe             ; $80B7
    .hibytes L9A3C_JobSylvia             ; $80B8
    .hibytes L9A46_JobHelpMeClear        ; $80B9
    .hibytes LDB88_JobSprPal0            ; $80BA
    .hibytes LDB80_JobSprPal3            ; $80BB
    .hibytes L0301_ppuBuffer             ; $80BC
    .hibytes L95A3_JobTitleAttrs         ; $80BD
    .hibytes LDBB8_JobPaletteAll         ; $80BE
    .hibytes LDBB0_JobSprPal2            ; $80BF
    .hibytes L957E_JobErasePlayer        ; $80C0
    .hibytes L0301_ppuBuffer             ; $80C1
    .hibytes LDB5C_JobBossPal2           ; $80C2
    .hibytes L0301_ppuBuffer             ; $80C3
    .hibytes LDB64_JobBossPal4           ; $80C4
    .hibytes LDB78_JobBossPal5           ; $80C5
    .hibytes L9A4F_JobCongratulations    ; $80C6
    .hibytes L9A93_JobEndingText         ; $80C7
    .hibytes L9975_JobFloorRows          ; $80C8
    .hibytes L0301_ppuBuffer             ; $80C9
    .hibytes L9032_PpuStrings            ; $80CA
    .hibytes L9053_PlayerFrame01         ; $80CB
    .hibytes L9074_PlayerFrame02         ; $80CC
    .hibytes L9090_PlayerFrame03         ; $80CD
    .hibytes L90AC_PlayerFrame04         ; $80CE
    .hibytes L90D1_PlayerFrame05         ; $80CF
    .hibytes L90F6_PlayerFrame06         ; $80D0
    .hibytes L9117_PlayerFrame07         ; $80D1
    .hibytes L9138_PlayerFrame08         ; $80D2
    .hibytes L9158_PlayerFrame09         ; $80D3
    .hibytes L9178_PlayerFrame0A         ; $80D4
    .hibytes L9194_PlayerFrame0B         ; $80D5
    .hibytes L91B0_PlayerFrame0C         ; $80D6
    .hibytes L91D2_PlayerFrame0D         ; $80D7
    .hibytes L91F4_PlayerFrame0E         ; $80D8
    .hibytes L920F_PlayerFrame0F         ; $80D9
    .hibytes L922A_PlayerFrame10         ; $80DA
    .hibytes L9245_PlayerFrame11         ; $80DB
    .hibytes L9260_PlayerFrame12         ; $80DC
    .hibytes L9279_PlayerFrame13         ; $80DD
    .hibytes L9292_PlayerFrame14         ; $80DE
    .hibytes L92B7_PlayerFrame15         ; $80DF
    .hibytes L92DC_PlayerFrame16         ; $80E0
    .hibytes L92FD_PlayerFrame17         ; $80E1
    .hibytes L931E_PlayerFrame18         ; $80E2
    .hibytes L9343_PlayerFrame19         ; $80E3
    .hibytes L9368_PlayerFrame1A         ; $80E4
    .hibytes L9389_PlayerFrame1B         ; $80E5
    .hibytes L93AA_PlayerFrame1C         ; $80E6
    .hibytes L93CF_PlayerFrame1D         ; $80E7
    .hibytes L93F4_PlayerFrame1E         ; $80E8
    .hibytes L9416_PlayerFrame1F         ; $80E9
    .hibytes L9438_PlayerFrame20         ; $80EA
    .hibytes L9456_PlayerFrame21         ; $80EB
    .hibytes L9474_PlayerFrame22         ; $80EC
    .hibytes L9494_PlayerFrame23         ; $80ED
    .hibytes L94B4_PlayerFrame24         ; $80EE
    .hibytes L94D3_PlayerFrame25         ; $80EF
    .hibytes L94F2_PlayerFrame26         ; $80F0
    .hibytes L9519_PlayerFrame27         ; $80F1
    .hibytes L9540_PlayerFrame28         ; $80F2
    .hibytes L955F_PlayerFrame29         ; $80F3

; $80F4 data
L80F4_TitleCursorY:
    .incbin "assets.bin", 16, 4

; $80F8 pointers
L80F8_FloorEventHandlers:
    .word LA93E_UpdateBossAndSpawns      ; $80F8
    .word LAB3F_Floor2Events             ; $80FA
    .word LA93E_UpdateBossAndSpawns      ; $80FC
    .word LAC2A_Floor4Events             ; $80FE
    .word LA93E_UpdateBossAndSpawns      ; $8100

; $8102 data
L8102_Floor4FlyerX:
L8106_Floor4FlyerXHi = * + 4
L810A_Floor4FlyerY = * + 8
L810E_Sprite0Init = * + 12
L8112_FloorSpawnStep = * + 16
L8114_FloorStartPage = * + 18
L8117_BossStartXHi = * + 21
L8119_BossStartX = * + 23
L811B_PlaqueColumn = * + 25
L811D_PlayerStartX = * + 27
L811F_WalkInInput = * + 29
L8121_BannerPlayerFloor = * + 31
L812A_ThrowerSpawnDelay = * + 40
    .incbin "assets.bin", 20, 60

; $813E pointers
L813E_FloorClearSteps:
    .word L8AE8_FloorClearWait           ; $813E
    .word L8B43_FloorClearStairs         ; $8140
    .word L8B4D_FloorClearScroll         ; $8142
    .word L8B88_FloorClearClimb          ; $8144
    .word L8BF5_FloorClearTally          ; $8146
    .word L8C3C_FloorClearNext           ; $8148
    .word L8B4D_FloorClearScroll         ; $814A
    .word L8C6B_FloorClearFloor5         ; $814C
    .word L8BF5_FloorClearTally          ; $814E
    .word L8C3C_FloorClearNext           ; $8150

; $8152 data
L8152_SylviaSprite0:
L8156_BannerTemplate = * + 4
L8163_GameOverText = * + 17
L8184_DemoInputs = * + 50
L81EE_DemoInputTimes = * + 156
    .incbin "assets.bin", 80, 262

; $8258 code
L8258_Reset:
    ; @8258 Wait for two vertical blanks before initializing RAM, then enable NMI to drive the game.
    SEI                                  ; $8258
    CLD                                  ; $8259
    LDA #$00                             ; $825A
    STA a:L2000                          ; $825C
    LDX #$FF                             ; $825F
    TXS                                  ; $8261
L8262:
    LDA a:L2002                          ; $8262
    ASL a                                ; $8265
    BCC L8262                            ; $8266
L8268:
    LDA a:L2002                          ; $8268
    ASL a                                ; $826B
    BCC L8268                            ; $826C
    LDA #$04                             ; $826E
    STA L0001                            ; $8270
    LDA #$00                             ; $8272
    STA L0000                            ; $8274
    TAY                                  ; $8276
L8277:
    STA (L0000),y                        ; $8277
    DEY                                  ; $8279
    BNE L8277                            ; $827A
    DEC L0001                            ; $827C
    BPL L8277                            ; $827E
    LDA #$06                             ; $8280
    STA L0001                            ; $8282
    LDA #$00                             ; $8284
    TAY                                  ; $8286
L8287:
    ; @8287 After clearing page $06, the loop reloads A from the page number and fills page $07 with $07.
    STA (L0000),y                        ; $8287
    DEY                                  ; $8289
    BNE L8287                            ; $828A
    INC L0001                            ; $828C
    LDA L0001                            ; $828E
    CMP #$08                             ; $8290
    BCC L8287                            ; $8292
    LDA #$05                             ; $8294
    STA L0001                            ; $8296
    ; @8298 A valid warm boot signature leaves the top scores at $0510 intact by starting the clear at offset $0F.
    LDA a:L051E_warmBootSig              ; $8298
    CMP #$A5                             ; $829B
    BNE L82A8                            ; $829D
    LDA a:L051F                          ; $829F
    CMP #$5A                             ; $82A2
    BNE L82A8                            ; $82A4
    LDY #$0F                             ; $82A6
L82A8:
    LDA #$00                             ; $82A8
L82AA:
    STA (L0000),y                        ; $82AA
    DEY                                  ; $82AC
    BNE L82AA                            ; $82AD
    STA a:L0537_demoMode                 ; $82AF
    LDA #$A5                             ; $82B2
    STA a:L051E_warmBootSig              ; $82B4
    LDA #$5A                             ; $82B7
    STA a:L051F                          ; $82B9
    LDA #$00                             ; $82BC
    STA a:L4011                          ; $82BE
    LDA #$06                             ; $82C1
    STA a:L2001                          ; $82C3
    LDA #$0F                             ; $82C6
    STA a:L4015                          ; $82C8
    JSR a:L83E3_InitPpu                  ; $82CB
    LDA #$90                             ; $82CE
    JSR a:L8E1C_WritePpuCtrlAndShadow    ; $82D0
L82D3:
    ; @82D3 The main thread spins here while NMI drives each game update.
    JMP a:L82D3                          ; $82D3
L82D6_Nmi:
    ; @82D6 Copy the previous sprite buffer to OAM and send one PPU job before polling the pads and running the mode.
    LDA L0010_ppuCtrlShadow              ; $82D6
    AND #$7F                             ; $82D8
    STA a:L2000                          ; $82DA
    STA L0010_ppuCtrlShadow              ; $82DD
    LDA #$00                             ; $82DF
    STA a:L2001                          ; $82E1
    LDA #$00                             ; $82E4
    STA a:L2003                          ; $82E6
    LDA #$02                             ; $82E9
    STA a:L4014                          ; $82EB
    LDX L0052_ppuJob                     ; $82EE
    LDA a:L8056_PpuJobLo,x               ; $82F0
    STA L0000                            ; $82F3
    LDA a:L80A5_PpuJobHi,x               ; $82F5
    STA L0001                            ; $82F8
    JSR a:LDB3E_WritePpuStrings          ; $82FA
    JSR a:L8E0D_ResetScroll              ; $82FD
    LDA L0050_displayOn                  ; $8300
    BEQ L830D                            ; $8302
    LDA L0011_ppuMaskShadow              ; $8304
    ORA #$1A                             ; $8306
    STA a:L2001                          ; $8308
    STA L0011_ppuMaskShadow              ; $830B
L830D:
    LDA #$00                             ; $830D
    STA a:L0300_ppuBufLen                ; $830F
    STA a:L0301_ppuBuffer                ; $8312
    STA L0052_ppuJob                     ; $8315
    STA L0066_scrollMoved                ; $8317
    ; @8319 Unless pause or its lock freezes the clocks, the slow timers tick once every 11 frames.
    LDA a:L0366_paused                   ; $8319
    ORA a:L0367_pauseDelay               ; $831C
    BNE L8338                            ; $831F
    LDX #$13                             ; $8321
    DEC L0020_timerTick                  ; $8323
    BPL L832D                            ; $8325
    LDA #$0A                             ; $8327
    STA L0020_timerTick                  ; $8329
    LDX #$27                             ; $832B
L832D:
    LDA L0021_timersFast,x               ; $832D
    BEQ L8333                            ; $832F
    DEC L0021_timersFast,x               ; $8331
L8333:
    DEX                                  ; $8333
    BPL L832D                            ; $8334
    INC L0049_frameCounter               ; $8336
L8338:
    ; @8338 The pads and the 8-byte random state still update while the game timers are frozen.
    JSR a:L8FC5_ReadJoypads              ; $8338
    LDA L0018_rngState                   ; $833B
    AND #$02                             ; $833D
    STA L0000                            ; $833F
    LDA L0019                            ; $8341
    AND #$02                             ; $8343
    EOR L0000                            ; $8345
    CLC                                  ; $8347
    BEQ L834B                            ; $8348
    SEC                                  ; $834A
L834B:
    ROR L0018_rngState                   ; $834B
    ROR L0019                            ; $834D
    ROR L001A                            ; $834F
    ROR L001B                            ; $8351
    ROR L001C                            ; $8353
    ROR L001D                            ; $8355
    ROR L001E                            ; $8357
    ROR L001F                            ; $8359
    JSR a:L8392_RunGameMode              ; $835B
    LDA a:L0537_demoMode                 ; $835E
    BEQ L8384                            ; $8361
    LDA #$00                             ; $8363
    LDX #$F0                             ; $8365
L8367:
    STA L0000,x                          ; $8367
    INX                                  ; $8369
    BNE L8367                            ; $836A
    ; @836C A fresh Start or Select during the demo requests the title after the current mode has run.
    LDA L0014_joypads                    ; $836C
    AND #$30                             ; $836E
    BEQ L8381                            ; $8370
    LDA a:L0369_startHeld                ; $8372
    BNE L8381                            ; $8375
    JSR a:L894F_BackToTitle              ; $8377
    LDA #$01                             ; $837A
    STA L0035_timersSlow                 ; $837C
    ASL a                                ; $837E
    STA L0020_timerTick                  ; $837F
L8381:
    STA a:L0369_startHeld                ; $8381
L8384:
    JSR a:LF831_UpdateSound              ; $8384
    LDA a:L2002                          ; $8387
    LDA L0010_ppuCtrlShadow              ; $838A
    ORA #$80                             ; $838C
    JSR a:L8E1C_WritePpuCtrlAndShadow    ; $838E
    RTI                                  ; $8391
L8392_RunGameMode:
    ; @8392 Dispatch active modes through $8000 or, with rendering off, wait for $35 to expire and step the script from $800E.
    LDA L0050_displayOn                  ; $8392
    BEQ L83B1                            ; $8394
    LDA L0051_gameMode                   ; $8396
    BEQ L83A1                            ; $8398
    CMP #$01                             ; $839A
    BEQ L83A1                            ; $839C
    JSR a:L88CE_CheckPause               ; $839E
L83A1:
    LDA L0051_gameMode                   ; $83A1
    ASL a                                ; $83A3
    TAY                                  ; $83A4
    LDA a:L8000_GameModeHandlers,y       ; $83A5
    STA L0000                            ; $83A8
    INY                                  ; $83AA
    LDA a:L8000_GameModeHandlers,y       ; $83AB
    JMP a:L83D4                          ; $83AE
L83B1:
    JSR a:L8FA0_DisplayOff               ; $83B1
    LDA L0035_timersSlow                 ; $83B4
    BNE L83D9                            ; $83B6
    LDA L0051_gameMode                   ; $83B8
    ASL a                                ; $83BA
    TAX                                  ; $83BB
    LDA a:L800E_ModeScripts,x            ; $83BC
    STA L0002                            ; $83BF
    INX                                  ; $83C1
    LDA a:L800E_ModeScripts,x            ; $83C2
    STA L0003                            ; $83C5
    ; @83C7 Advance $4F before dispatch but index the script with its old value.
    LDA L004F_modeStep                   ; $83C7
    INC L004F_modeStep                   ; $83C9
    ASL a                                ; $83CB
    TAY                                  ; $83CC
    LDA (L0002),y                        ; $83CD
    STA L0000                            ; $83CF
    INY                                  ; $83D1
    LDA (L0002),y                        ; $83D2
L83D4:
    STA L0001                            ; $83D4
    JMP (L0000)                          ; $83D6
L83D9:
    LDA L006F_scriptInitDone             ; $83D9
    BNE L841A_ScriptPaletteRts           ; $83DB
    STA L0063_ppuCtrlExtra               ; $83DD
    LDA #$01                             ; $83DF
    STA L006F_scriptInitDone             ; $83E1
L83E3_InitPpu:
    ; @83E3 Clear both nametables, hide all buffered sprites and reset both scroll axes.
    JSR a:L8F54_ClearNametables          ; $83E3
    JSR a:L8FA6_HideAllSprites           ; $83E6
    JMP a:L8FB1_InitPpuCtrlScroll        ; $83E9
L83EC_ScriptPalette:
    ; @83EC Queue palette job $0C and draw the title pair from actor slots 0 and 6 at the same height.
    LDA #$0C                             ; $83EC
    STA L0052_ppuJob                     ; $83EE
    LDA #$01                             ; $83F0
    STA L0080_objState                   ; $83F2
    STA L0086                            ; $83F4
    STA L009F_objXHi                     ; $83F6
    STA L00A5                            ; $83F8
    STA L00C0_objFacing                  ; $83FA
    LDA #$0E                             ; $83FC
    STA L0087_objType                    ; $83FE
    STA L008D                            ; $8400
    LDA #$70                             ; $8402
    STA L00B0_objY                       ; $8404
    STA L00B6                            ; $8406
    LDA #$28                             ; $8408
    STA L008E_objX                       ; $840A
    LDA #$D8                             ; $840C
    STA L0094                            ; $840E
    LDA #$10                             ; $8410
    STA L004B_sprLenA                    ; $8412
    JSR a:LB2BA_DrawPlayerOnly           ; $8414
    JSR a:L8A03_BuildOam                 ; $8417
L841A_ScriptPaletteRts:
    ; @841A The setup delay also exits here once $6F shows that the screen has already been cleared.
    RTS                                  ; $841A

; $841B data
L841B_TitleSprites:
    .incbin "assets.bin", 342, 12

; $8427 code
L8427_TitleInit:
    ; @8427 Reset lives, floors and laps for both players and lock the menu until Start and Select are both released.
    LDA #$18                             ; $8427
    STA L0052_ppuJob                     ; $8429
    STA a:L053B_modeFlag                 ; $842B
    LDA #$00                             ; $842E
    STA L006D_titleClearUnused           ; $8430
    STA L0056_defeatCount                ; $8432
    STA L0057                            ; $8434
    STA L0058_playerFloor                ; $8436
    STA L0059                            ; $8438
    STA a:L052D_extraLifeGiven           ; $843A
    STA a:L052E                          ; $843D
    STA L0055_currentPlayer              ; $8440
    STA a:L053C_startMusicPlayed         ; $8442
    STA L005C_lives                      ; $8445
    STA L005D                            ; $8447
    LDA #$0F                             ; $8449
    STA a:L4015                          ; $844B
L844E_PutTitleCursor:
    ; @844E Copy three title sprites, set the cursor Y from the menu choice and restart the 56-tick demo wait.
    LDX #$0B                             ; $844E
L8450:
    LDA a:L841B_TitleSprites,x           ; $8450
    STA a:L0200_oamBuffer,x              ; $8453
    DEX                                  ; $8456
    BPL L8450                            ; $8457
    LDX L0054_gameSelect                 ; $8459
    LDA a:L80F4_TitleCursorY,x           ; $845B
    STA a:L0200_oamBuffer                ; $845E
    LDA #$38                             ; $8461
    STA L0036_modeWaitTimer              ; $8463
    RTS                                  ; $8465
L8466_TitleHandler:
    ; @8466 Timeout starts the demo before either button is tested, and a fresh Select wins over Start.
    LDA L0036_modeWaitTimer              ; $8466
    BNE L8471                            ; $8468
    LDA #$0F                             ; $846A
    STA a:L0537_demoMode                 ; $846C
    BNE L84AA                            ; $846F
L8471:
    LDA L0014_joypads                    ; $8471
    AND #$30                             ; $8473
    BNE L847B                            ; $8475
    STA a:L053B_modeFlag                 ; $8477
L847A:
    RTS                                  ; $847A
L847B:
    LDX a:L053B_modeFlag                 ; $847B
    BNE L847A                            ; $847E
    AND #$20                             ; $8480
    BEQ L8492                            ; $8482
    STA a:L053B_modeFlag                 ; $8484
    INC L0054_gameSelect                 ; $8487
    LDA L0054_gameSelect                 ; $8489
    AND #$03                             ; $848B
    STA L0054_gameSelect                 ; $848D
    JMP a:L844E_PutTitleCursor           ; $848F
L8492:
    LDA L0054_gameSelect                 ; $8492
    AND #$01                             ; $8494
    STA L0053_gameB                      ; $8496
    LDX #$06                             ; $8498
    LDA #$00                             ; $849A
L849C:
    STA a:L0500_scoreP1,x                ; $849C
    STA a:L0507_scoreP2,x                ; $849F
    DEX                                  ; $84A2
    BPL L849C                            ; $84A3
    LDA #$01                             ; $84A5
    STA a:L0538_gameStartedUnused        ; $84A7
L84AA:
    ; @84AA Give player 1 three lives and do the same for player 2 if bit 1 of the menu choice is set.
    LDX #$03                             ; $84AA
    STX L005C_lives                      ; $84AC
    LDA L0054_gameSelect                 ; $84AE
    AND #$02                             ; $84B0
    BEQ L84B6                            ; $84B2
    STX L005D                            ; $84B4
L84B6:
    LDA #$02                             ; $84B6
    STA L0035_timersSlow                 ; $84B8
    STA a:L0369_startHeld                ; $84BA
    INC L0051_gameMode                   ; $84BD
    LDA a:L0537_demoMode                 ; $84BF
    EOR #$0F                             ; $84C2
    STA a:L4015                          ; $84C4
    JSR a:L88BF_RestartModeScript        ; $84C7
    LDA a:L0537_demoMode                 ; $84CA
    BEQ L847A                            ; $84CD
L84CF_InitRun:
    ; @84CF Reset both frame counters and seed all 8 random bytes with $06 in play or $0F in the demo.
    LDA #$00                             ; $84CF
    STA a:L03CD_demoInputIndex           ; $84D1
    STA L0020_timerTick                  ; $84D4
    STA L0049_frameCounter               ; $84D6
    STA L004A_groupWait                  ; $84D8
    TAY                                  ; $84DA
    LDA a:L81EE_DemoInputTimes,y         ; $84DB
    STA a:L0539_demoInputTime            ; $84DE
    LDX #$07                             ; $84E1
    LDA a:L0537_demoMode                 ; $84E3
    BNE L84EA                            ; $84E6
    LDA #$06                             ; $84E8
L84EA:
    STA L0018_rngState,x                 ; $84EA
    DEX                                  ; $84EC
    BPL L84EA                            ; $84ED
    RTS                                  ; $84EF
L84F0_ClearGameRam:
    ; @84F0 Clear $60 through $FF and RAM pages $03, $04, $06 and $07, preserving the player records and scores.
    LDY #$60                             ; $84F0
    LDA #$00                             ; $84F2
L84F4:
    STA a:L0000,y                        ; $84F4
    INY                                  ; $84F7
    BNE L84F4                            ; $84F8
    LDX #$03                             ; $84FA
    STX L0001                            ; $84FC
    STA L0000                            ; $84FE
L8500:
    STA (L0000),y                        ; $8500
    INY                                  ; $8502
    BNE L8500                            ; $8503
    INC L0001                            ; $8505
    LDX L0001                            ; $8507
    CPX #$05                             ; $8509
    BNE L850F                            ; $850B
    INC L0001                            ; $850D
L850F:
    CPX #$08                             ; $850F
    BCC L8500                            ; $8511
    LDX #$06                             ; $8513
L8515:
    TXA                                  ; $8515
    STA a:L03C2_drawOrder,x              ; $8516
    DEX                                  ; $8519
    BPL L8515                            ; $851A
    LDA #$F8                             ; $851C
    STA a:L052F_oamFillByte              ; $851E
    RTS                                  ; $8521
L8522_LoadPlayerState:
    ; @8522 Load the active lap and floor, cap the difficulty index at 3 and patch four palette bytes for this floor.
    LDX L0055_currentPlayer              ; $8522
    LDA L0056_defeatCount,x              ; $8524
    STA L005E_curDefeatCount             ; $8526
    CMP #$03                             ; $8528
    BCC L852E                            ; $852A
    LDA #$03                             ; $852C
L852E:
    STA L00BE_difficulty                 ; $852E
    LDA L0058_playerFloor,x              ; $8530
    STA L005F_floor                      ; $8532
    LDY #$24                             ; $8534
L8536:
    LDA a:LDBDC_PaletteTemplate,y        ; $8536
    STA a:L0301_ppuBuffer,y              ; $8539
    DEY                                  ; $853C
    BPL L8536                            ; $853D
    LDA L005F_floor                      ; $853F
    ASL a                                ; $8541
    ASL a                                ; $8542
    TAY                                  ; $8543
    LDX #$00                             ; $8544
L8546:
    LDA a:LDB48_Palettes,y               ; $8546
    STA a:L0320,x                        ; $8549
    INY                                  ; $854C
    INX                                  ; $854D
    CPX #$04                             ; $854E
    BCC L8546                            ; $8550
L8552_ScriptNop:
    ; @8552 This exit from the palette copy also serves as an empty step at five positions in the entrance script.
    RTS                                  ; $8552
L8553_ScriptFloorAttrs:
    ; @8553 Queue the floor attributes. Demos force $6B to 1 without changing the game choice at $53.
    LDA #$06                             ; $8553
    STA L0052_ppuJob                     ; $8555
    LDA L0053_gameB                      ; $8557
    LDX a:L0537_demoMode                 ; $8559
    BEQ L8560                            ; $855C
    LDA #$01                             ; $855E
L8560:
    STA L006B_hardRules                  ; $8560
    RTS                                  ; $8562
L8563_SetupFloor:
    ; @8563 Set direction from floor index parity, choose the boss by floor and give both fighters 48 health points.
    LDX #$08                             ; $8563
    LDA #$FF                             ; $8565
L8567:
    STA a:L04C0_popupPoints,x            ; $8567
    DEX                                  ; $856A
    BPL L8567                            ; $856B
    LDX #$07                             ; $856D
    LDA L005F_floor                      ; $856F
    BEQ L8578                            ; $8571
    INX                                  ; $8573
    LSR a                                ; $8574
    BCC L8578                            ; $8575
    INX                                  ; $8577
L8578:
    STX L0052_ppuJob                     ; $8578
    LDX #$03                             ; $857A
L857C:
    LDA a:L810E_Sprite0Init,x            ; $857C
    STA a:L0200_oamBuffer,x              ; $857F
    DEX                                  ; $8582
    BPL L857C                            ; $8583
    LDA #$87                             ; $8585
    STA L00B5                            ; $8587
    STA L00B6                            ; $8589
    LDX L005F_floor                      ; $858B
    TXA                                  ; $858D
    CLC                                  ; $858E
    ADC #$03                             ; $858F
    STA L008C                            ; $8591
    LDA #$09                             ; $8593
    STA L008D                            ; $8595
    STA a:L038A_walkPoseTime             ; $8597
    LDA #$C0                             ; $859A
    STA a:L038B_walkSpeedFrac            ; $859C
    LDA a:L8114_FloorStartPage,x         ; $859F
    STA L0065_scrollPage                 ; $85A2
    TXA                                  ; $85A4
    ASL a                                ; $85A5
    TAY                                  ; $85A6
    JSR a:L8610_SetFloorEvent            ; $85A7
    TXA                                  ; $85AA
    AND #$01                             ; $85AB
    STA a:L0372_floorGoesRight           ; $85AD
    STA a:L037B_floorGoesRightCopy       ; $85B0
    STA L0069_playerAction               ; $85B3
    TAY                                  ; $85B5
    EOR #$01                             ; $85B6
    STA L00C5                            ; $85B8
    STA L0062_playerEdgeXHi              ; $85BA
    LDA #$01                             ; $85BC
    STA L0085                            ; $85BE
    ASL a                                ; $85C0
    STA L007E_bossActive                 ; $85C1
    STA a:L0390_floorTime                ; $85C3
    LDA a:L8117_BossStartXHi,y           ; $85C6
    STA L00E4                            ; $85C9
    LDA a:L8119_BossStartX,y             ; $85CB
    STA L00D3                            ; $85CE
    LDA a:L811D_PlayerStartX,y           ; $85D0
    STA L0064_playerEdgeX                ; $85D3
    LDA a:L8112_FloorSpawnStep,y         ; $85D5
    STA L0074_spawnStep                  ; $85D8
    LDA a:L8114_FloorStartPage,y         ; $85DA
    STA L00E5                            ; $85DD
    LDA a:L811D_PlayerStartX,y           ; $85DF
    STA L00D4                            ; $85E2
    LDA a:L811B_PlaqueColumn,y           ; $85E4
    STA a:L0384_plaqueColumn             ; $85E7
    LDA #$30                             ; $85EA
    STA a:L04A5_bossHealth               ; $85EC
    STA a:L04A6_playerHealth             ; $85EF
    LDA L005F_floor                      ; $85F2
    CMP #$03                             ; $85F4
    BNE L860D                            ; $85F6
    LDX #$03                             ; $85F8
L85FA:
    LDA a:L8102_Floor4FlyerX,x           ; $85FA
    STA L00D5,x                          ; $85FD
    LDA a:L8106_Floor4FlyerXHi,x         ; $85FF
    STA L00E6,x                          ; $8602
    LDA a:L810A_Floor4FlyerY,x           ; $8604
    STA a:L0450_flyerPointY,x            ; $8607
    DEX                                  ; $860A
    BPL L85FA                            ; $860B
L860D:
    RTS                                  ; $860D
L860E_SetNormalFloorEvents:
    ; @860E Floors 2 and 4 switch future event calls back to the ordinary boss and spawn handler at $A93E.
    LDY #$00                             ; $860E
L8610_SetFloorEvent:
    ; @8610 Use the byte offset in Y to copy a pointer from $80F8 for the indirect jump through $5A.
    LDA a:L80F8_FloorEventHandlers,y     ; $8610
    STA L005A_floorEvent                 ; $8613
    INY                                  ; $8615
    LDA a:L80F8_FloorEventHandlers,y     ; $8616
    STA L005B                            ; $8619
    RTS                                  ; $861B
L861C_PutHud:
    ; @861C Queue lives, lap, game and scores, loading the active score last to keep it in the working buffer.
    JSR a:LCC6B_PutLives                 ; $861C
    LDY a:L0300_ppuBufLen                ; $861F
    LDA #$20                             ; $8622
    STA a:L0301_ppuBuffer,y              ; $8624
    STA a:L0305,y                        ; $8627
    LDA #$F7                             ; $862A
    STA a:L0302,y                        ; $862C
    LDA #$01                             ; $862F
    STA a:L0303,y                        ; $8631
    STA a:L0307,y                        ; $8634
    LDA L005E_curDefeatCount             ; $8637
    STA a:L0304,y                        ; $8639
    LDA #$FC                             ; $863C
    STA a:L0306,y                        ; $863E
    LDA #$0A                             ; $8641
    LDX L0053_gameB                      ; $8643
    BEQ L8649                            ; $8645
    LDA #$FA                             ; $8647
L8649:
    STA a:L0308,y                        ; $8649
    LDA #$00                             ; $864C
    STA a:L0309,y                        ; $864E
    TYA                                  ; $8651
    CLC                                  ; $8652
    ADC #$08                             ; $8653
    STA a:L0300_ppuBufLen                ; $8655
    JSR a:LCC91_SetHudSprites            ; $8658
    LDA #$20                             ; $865B
    STA a:L052A_topScorePpuHi            ; $865D
    LDA #$6F                             ; $8660
    STA a:L052B_topScorePpuLo            ; $8662
    JSR a:LCC31_PutTopScore              ; $8665
    LDA L0055_currentPlayer              ; $8668
    BNE L867E_LoadScoresP1First          ; $866A
    JSR a:L8681_LoadScoreP2              ; $866C
L866F_LoadScoreP1:
    ; @866F Copy all 7 bytes of the player 1 score into working RAM and select PPU address $2064.
    LDX #$06                             ; $866F
L8671:
    LDA a:L0500_scoreP1,x                ; $8671
    STA a:L0530_score,x                  ; $8674
    DEX                                  ; $8677
    BPL L8671                            ; $8678
    LDA #$64                             ; $867A
    BNE L868E_PutScoreAt                 ; $867C
L867E_LoadScoresP1First:
    ; @867E When player 2 is active, queue the score for player 1 first so the next copy restores the active score.
    JSR a:L866F_LoadScoreP1              ; $867E
L8681_LoadScoreP2:
    ; @8681 Copy all 7 bytes of the player 2 score into working RAM and select PPU address $2078.
    LDX #$06                             ; $8681
L8683:
    LDA a:L0507_scoreP2,x                ; $8683
    STA a:L0530_score,x                  ; $8686
    DEX                                  ; $8689
    BPL L8683                            ; $868A
    LDA #$78                             ; $868C
L868E_PutScoreAt:
    ; @868E Use A as the low address byte on PPU page $20 and append six score digits to the display list.
    STA a:L0529_scorePpuLo               ; $868E
    LDA #$20                             ; $8691
    STA a:L0528_scorePpuHi               ; $8693
    JMP a:LCBCF_PutScore                 ; $8696
L8699_ScriptFloorText:
    ; @8699 Set the banner flag even in demos, but queue the player and floor text only for a real game.
    LDA #$0E                             ; $8699
    STA L0071_floorBanner                ; $869B
    LDX a:L0537_demoMode                 ; $869D
    BEQ L86A5_SetPpuJob                  ; $86A0
    RTS                                  ; $86A2
L86A3_ScriptFloorRows:
    ; @86A3 Both the floor entrance and the Sylvia intermission use job $23 to lay out the floor rows.
    LDA #$23                             ; $86A3
L86A5_SetPpuJob:
    ; @86A5 Store A as the job selector for the next NMI, replacing any earlier choice.
    STA L0052_ppuJob                     ; $86A5
    RTS                                  ; $86A7
L86A8_ScriptFloorBanner:
    ; @86A8 Mark the floor and, on the first non-demo banner only, start a 28-tick introduction.
    LDY #$0D                             ; $86A8
L86AA:
    LDA a:L8156_BannerTemplate,y         ; $86AA
    STA a:L0301_ppuBuffer,y              ; $86AD
    DEY                                  ; $86B0
    BPL L86AA                            ; $86B1
    LDY L005F_floor                      ; $86B3
    LDX #$00                             ; $86B5
    STX a:L053B_modeFlag                 ; $86B7
    LDA #$FD                             ; $86BA
L86BC:
    STA a:L0304,x                        ; $86BC
    INX                                  ; $86BF
    INX                                  ; $86C0
    DEY                                  ; $86C1
    BPL L86BC                            ; $86C2
    LDA a:L0537_demoMode                 ; $86C4
    BNE L86F7                            ; $86C7
    LDX #$0C                             ; $86C9
    LDY #$08                             ; $86CB
L86CD:
    LDA a:L8121_BannerPlayerFloor,y      ; $86CD
    STA a:L0301_ppuBuffer,x              ; $86D0
    INX                                  ; $86D3
    DEY                                  ; $86D4
    BPL L86CD                            ; $86D5
    LDX #$0C                             ; $86D7
    LDY L0055_currentPlayer              ; $86D9
    INY                                  ; $86DB
    TYA                                  ; $86DC
    STA a:L0304,x                        ; $86DD
    LDY L005F_floor                      ; $86E0
    INY                                  ; $86E2
    TYA                                  ; $86E3
    STA a:L0308,x                        ; $86E4
    LDA a:L053C_startMusicPlayed         ; $86E7
    BNE L86F7                            ; $86EA
    LDA #$1C                             ; $86EC
    STA L003A                            ; $86EE
    STA a:L053C_startMusicPlayed         ; $86F0
    LDA #$08                             ; $86F3
    STA L00FB_musicQueue                 ; $86F5
L86F7:
    ; @86F7 After floor 1, a clear $6B adds two eligible arrivals to each knife thrower counter.
    LDA L005F_floor                      ; $86F7
    ASL a                                ; $86F9
    ASL a                                ; $86FA
    STA L0000                            ; $86FB
    LDA L00BE_difficulty                 ; $86FD
    ORA L0000                            ; $86FF
    TAX                                  ; $8701
    LDA L005F_floor                      ; $8702
    BEQ L870A                            ; $8704
    LDA L006B_hardRules                  ; $8706
    EOR #$01                             ; $8708
L870A:
    ASL a                                ; $870A
    ADC a:L812A_ThrowerSpawnDelay,x      ; $870B
    STA a:L03AA_throwerDelay             ; $870E
    STA a:L037E_throwerTimer             ; $8711
    STA a:L037F                          ; $8714
    RTS                                  ; $8717
L8718_ScriptEnd:
    ; @8718 Reseed the random state, enable display and reset $4F so the next update runs the active handler.
    JSR a:L84CF_InitRun                  ; $8718
    LDA #$01                             ; $871B
    STA L0050_displayOn                  ; $871D
    LSR a                                ; $871F
    STA L004F_modeStep                   ; $8720
    RTS                                  ; $8722
L8723_FloorStartHandler:
    ; @8723 After the intro, keep reloading the 8-tick READY timer while the low scroll byte is zero and Thomas walks in.
    LDX a:L0372_floorGoesRight           ; $8723
    LDA #$00                             ; $8726
    STA L006A_playerInput                ; $8728
    LDA L003A                            ; $872A
    ORA a:L0366_paused                   ; $872C
    ORA a:L0367_pauseDelay               ; $872F
    BNE L8777                            ; $8732
    LDA L0012_scrollX                    ; $8734
    BEQ L8763                            ; $8736
    LDA a:L053B_modeFlag                 ; $8738
    BNE L874B                            ; $873B
    LDA #$0F                             ; $873D
    STA a:L053B_modeFlag                 ; $873F
    LDX a:L0537_demoMode                 ; $8742
    BNE L8777                            ; $8745
    STA L0052_ppuJob                     ; $8747
    BNE L8777                            ; $8749
L874B:
    LDA L0037_floorStartTimer            ; $874B
    BNE L8777                            ; $874D
    LDA #$10                             ; $874F
    STA L0052_ppuJob                     ; $8751
    ; @8753 Enter play one NMI before the display receives the job that removes READY.
    INC L0051_gameMode                   ; $8753
    LDA #$01                             ; $8755
    STA L006C_timerMode                  ; $8757
    STA a:L0369_startHeld                ; $8759
    STA L00FB_musicQueue                 ; $875C
    LSR a                                ; $875E
    STA L0071_floorBanner                ; $875F
    BEQ L8777                            ; $8761
L8763:
    LDA L0021_timersFast                 ; $8763
    BNE L876B                            ; $8765
    LDA #$08                             ; $8767
    STA L00FC_noiseSfxQueue              ; $8769
L876B:
    LDA #$08                             ; $876B
    STA L0037_floorStartTimer            ; $876D
    STA a:L038F_playerFrameChanged       ; $876F
    LDA a:L811F_WalkInInput,x            ; $8772
    STA L006A_playerInput                ; $8775
L8777:
    JSR a:LA482_UpdatePlayer             ; $8777
    JSR a:LA826_UpdatePlayerAction       ; $877A
    JSR a:LA696_UpdateFloorScroll        ; $877D
    JSR a:L8E22_WaitSprite0Hit           ; $8780
    JMP a:LA8EB_SetPlayerFrameJob        ; $8783
L8786_PlayHandler:
    ; @8786 Read input and update scrolling and actors. A pose redraw can skip the input handler while animation continues.
    LDA a:L0537_demoMode                 ; $8786
    BEQ L8791                            ; $8789
    JSR a:L8DE5_ReadDemoInput            ; $878B
    JMP a:L87B5                          ; $878E
L8791:
    LDA L005F_floor                      ; $8791
    CMP #$03                             ; $8793
    BNE L879A                            ; $8795
    JSR a:LBA3A_DrawFloor4Sprites        ; $8797
L879A:
    LDA a:L0537_demoMode                 ; $879A
    BEQ L87A5                            ; $879D
    JSR a:L8DE5_ReadDemoInput            ; $879F
    JMP a:L87B5                          ; $87A2
L87A5:
    LDA a:L0366_paused                   ; $87A5
    ORA a:L0367_pauseDelay               ; $87A8
    BNE L87E0                            ; $87AB
    LDA L0055_currentPlayer              ; $87AD
    ASL a                                ; $87AF
    TAX                                  ; $87B0
    LDA L0014_joypads,x                  ; $87B1
    STA L006A_playerInput                ; $87B3
L87B5:
    LDX a:L036F_lastPlayerAction         ; $87B5
    LDY a:L036E_lastPlayerPose           ; $87B8
    LDA L0069_playerAction               ; $87BB
    STA a:L036F_lastPlayerAction         ; $87BD
    LDA L0068_playerPose                 ; $87C0
    STA a:L036E_lastPlayerPose           ; $87C2
    CPX L0069_playerAction               ; $87C5
    BNE L87CD                            ; $87C7
    CPY L0068_playerPose                 ; $87C9
    BEQ L87D2                            ; $87CB
L87CD:
    LDA #$01                             ; $87CD
    STA a:L038F_playerFrameChanged       ; $87CF
L87D2:
    JSR a:LA696_UpdateFloorScroll        ; $87D2
    JSR a:LACDF_UpdateObjects            ; $87D5
    LDA a:L038F_playerFrameChanged       ; $87D8
    BNE L87E0                            ; $87DB
    JSR a:LA482_UpdatePlayer             ; $87DD
L87E0:
    JSR a:LC034_DrawKnives               ; $87E0
    JSR a:LD7FA_DrawBoomerangs           ; $87E3
    JSR a:LC1B9_DrawHitSparks            ; $87E6
    LDA L005F_floor                      ; $87E9
    CMP #$04                             ; $87EB
    BNE L87F2                            ; $87ED
    JSR a:LD487_DrawBoss5Part            ; $87EF
L87F2:
    JSR a:LB2C8_DrawObjects              ; $87F2
    JSR a:LB976_DrawFragments            ; $87F5
    JSR a:LA936_RunFloorEvents           ; $87F8
    JSR a:L8E22_WaitSprite0Hit           ; $87FB
    JSR a:LCCE8_CheckExtraLife           ; $87FE
    JSR a:LB8FD_DrawEffects              ; $8801
    JSR a:LC5FD_DrawScorePopups          ; $8804
    LDA a:L0366_paused                   ; $8807
    ORA a:L0367_pauseDelay               ; $880A
    BNE L883D                            ; $880D
    JSR a:LB899_UpdateEffects            ; $880F
    LDA a:L04A6_playerHealth             ; $8812
    BMI L884F                            ; $8815
    JSR a:LB9A4_SortSlotsByDistance      ; $8817
    JSR a:LC93D_CheckBoomerangHits       ; $881A
    ; @881D The frame counter selects boss hit checks on odd updates and player hit checks on even updates.
    LDA L0049_frameCounter               ; $881D
    LSR a                                ; $881F
    BCC L882B                            ; $8820
    JSR a:LC88C_CheckBossHits            ; $8822
    JSR a:LCD5A_CheckBoss5Hits           ; $8825
    JMP a:L882E                          ; $8828
L882B:
    JSR a:LC208_CheckPlayerHits          ; $882B
L882E:
    JSR a:LA826_UpdatePlayerAction       ; $882E
    JSR a:LC6FE_TickFloorTimer           ; $8831
    JSR a:LBFB2_UpdateKnives             ; $8834
    JSR a:LD697_UpdateBoomerangs         ; $8837
    JSR a:LB789_UpdateFragments          ; $883A
L883D:
    LDA a:L038F_playerFrameChanged       ; $883D
    BEQ L8848                            ; $8840
    JSR a:LA8EB_SetPlayerFrameJob        ; $8842
    JMP a:L8852                          ; $8845
L8848:
    LDA L0070_hudToggle                  ; $8848
    BNE L8852                            ; $884A
    JSR a:LBAA5_DrawPagePlaque           ; $884C
L884F:
    JSR a:LC7AB_UpdateHud                ; $884F
L8852:
    ; @8852 A pending loss waits for both player slot 6 and the mode timer to clear before saving the score.
    LDA a:L0388_playerLost               ; $8852
    BEQ L88CD_RestartModeScriptRts       ; $8855
    LDA L0086                            ; $8857
    ORA L0036_modeWaitTimer              ; $8859
    BEQ L886C                            ; $885B
    CMP #$0A                             ; $885D
    BNE L88CD_RestartModeScriptRts       ; $885F
    LDA a:L048F_bossDmcSfx               ; $8861
    STA L00FD_dmcSfxQueue                ; $8864
    LDA #$00                             ; $8866
    STA a:L048F_bossDmcSfx               ; $8868
    RTS                                  ; $886B
L886C:
    LDX L0055_currentPlayer              ; $886C
    BEQ L8872                            ; $886E
    LDX #$07                             ; $8870
L8872:
    LDY #$00                             ; $8872
L8874:
    LDA a:L0530_score,y                  ; $8874
    STA a:L0500_scoreP1,x                ; $8877
    INY                                  ; $887A
    INX                                  ; $887B
    CPY #$07                             ; $887C
    BCC L8874                            ; $887E
    LDX L0055_currentPlayer              ; $8880
    ; @8882 Spending the last life starts a 36-tick game over wait even if the other player still has lives.
    DEC L005C_lives,x                    ; $8882
    BNE L88A7                            ; $8884
    LDX #$20                             ; $8886
L8888:
    LDA a:L8163_GameOverText,x           ; $8888
    STA a:L0300_ppuBufLen,x              ; $888B
    DEX                                  ; $888E
    BPL L8888                            ; $888F
    LDX L0055_currentPlayer              ; $8891
    INX                                  ; $8893
    STX a:L0305                          ; $8894
    LDA #$10                             ; $8897
    STA L00FB_musicQueue                 ; $8899
    STA a:L053B_modeFlag                 ; $889B
    LDA #$04                             ; $889E
    STA L0051_gameMode                   ; $88A0
    LDA #$24                             ; $88A2
    STA L0036_modeWaitTimer              ; $88A4
    RTS                                  ; $88A6
L88A7:
    LDA L0054_gameSelect                 ; $88A7
    AND #$02                             ; $88A9
    BEQ L88B7_GoFloorStart               ; $88AB
    TXA                                  ; $88AD
    EOR #$01                             ; $88AE
    TAX                                  ; $88B0
    LDA L005C_lives,x                    ; $88B1
    BEQ L88B7_GoFloorStart               ; $88B3
    STX L0055_currentPlayer              ; $88B5
L88B7_GoFloorStart:
    ; @88B7 Select mode 1 to load the current player record through the floor entrance script.
    LDA #$01                             ; $88B7
L88B9_SetGameMode:
    ; @88B9 Select the mode in A and wait two slow ticks before running its setup script.
    STA L0051_gameMode                   ; $88B9
    LDA #$02                             ; $88BB
    STA L0035_timersSlow                 ; $88BD
L88BF_RestartModeScript:
    ; @88BF Blank the display, reset the script and pause flags, and keep the delay supplied by the caller.
    LDA #$00                             ; $88BF
    STA L0050_displayOn                  ; $88C1
    STA L004F_modeStep                   ; $88C3
    STA a:L0366_paused                   ; $88C5
    STA a:L0367_pauseDelay               ; $88C8
    STA L006F_scriptInitDone             ; $88CB
L88CD_RestartModeScriptRts:
    ; @88CD Play also exits here without spending a life when no loss is pending or the fall is still in progress.
    RTS                                  ; $88CD
L88CE_CheckPause:
    ; @88CE Outside demos and final game over, Start toggles pause and locks the button latch for 40 frames.
    LDA a:L0537_demoMode                 ; $88CE
    BNE L8905                            ; $88D1
    LDA L0051_gameMode                   ; $88D3
    CMP #$04                             ; $88D5
    BNE L88DF                            ; $88D7
    LDA L005C_lives                      ; $88D9
    ORA L005D                            ; $88DB
    BEQ L8905                            ; $88DD
L88DF:
    LDA a:L0367_pauseDelay               ; $88DF
    BNE L8902                            ; $88E2
    LDA L0015                            ; $88E4
    AND #$10                             ; $88E6
    BEQ L8906                            ; $88E8
    LDA a:L0369_startHeld                ; $88EA
    BNE L8906                            ; $88ED
    LDA #$80                             ; $88EF
    STA a:L0369_startHeld                ; $88F1
    LDA a:L0366_paused                   ; $88F4
    EOR #$01                             ; $88F7
    STA a:L0366_paused                   ; $88F9
    BNE L890A                            ; $88FC
    LDA #$80                             ; $88FE
    BNE L890C                            ; $8900
L8902:
    DEC a:L0367_pauseDelay               ; $8902
L8905:
    RTS                                  ; $8905
L8906:
    STA a:L0369_startHeld                ; $8906
    RTS                                  ; $8909
L890A:
    LDA #$40                             ; $890A
L890C:
    STA L00FB_musicQueue                 ; $890C
    LDA #$28                             ; $890E
    STA a:L0367_pauseDelay               ; $8910
L8913_CheckPauseRts:
    ; @8913 Game over shares this exit while its countdown is still running, leaving the current player unchanged.
    RTS                                  ; $8913
L8914_GameOverHandler:
    ; @8914 A fresh Start dismisses game over early only when both players are out of lives.
    LDA a:L2002                          ; $8914
    AND #$40                             ; $8917
    BNE L8914_GameOverHandler            ; $8919
    LDA L005F_floor                      ; $891B
    CMP #$03                             ; $891D
    BNE L8924                            ; $891F
    JSR a:LBA3A_DrawFloor4Sprites        ; $8921
L8924:
    JSR a:L8E22_WaitSprite0Hit           ; $8924
    LDA L005C_lives                      ; $8927
    ORA L005D                            ; $8929
    BNE L893B                            ; $892B
    LDA L0014_joypads                    ; $892D
    AND #$10                             ; $892F
    BEQ L8938                            ; $8931
    LDA a:L053B_modeFlag                 ; $8933
    BEQ L894F_BackToTitle                ; $8936
L8938:
    STA a:L053B_modeFlag                 ; $8938
L893B:
    LDA L0036_modeWaitTimer              ; $893B
    BNE L8913_CheckPauseRts              ; $893D
    LDA L005C_lives                      ; $893F
    ORA L005D                            ; $8941
    BEQ L894F_BackToTitle                ; $8943
    LDA L0055_currentPlayer              ; $8945
    EOR #$01                             ; $8947
    STA L0055_currentPlayer              ; $8949
    TAX                                  ; $894B
    JMP a:L88B7_GoFloorStart             ; $894C
L894F_BackToTitle:
    ; @894F Clear the demo flag and start title setup with a delay that the demo button path shortens.
    LDA #$00                             ; $894F
    STA a:L0537_demoMode                 ; $8951
    JMP a:L88B9_SetGameMode              ; $8954
L8957_ScriptPaletteAll:
    ; @8957 Select the full palette at $DBB8 for the intermission before the floor rows are queued.
    LDA #$19                             ; $8957
    STA L0052_ppuJob                     ; $8959
    RTS                                  ; $895B
L895C_SylviaSceneInit:
    ; @895C Set scroll to $C0 on nametable 1, install sprite 0 and spawn Sylvia with 44 slow ticks on the scene clock.
    LDA #$11                             ; $895C
    STA L0052_ppuJob                     ; $895E
    LDA #$01                             ; $8960
    STA L0061_scrollNametable            ; $8962
    LDA #$C0                             ; $8964
    STA L0012_scrollX                    ; $8966
    LDX #$03                             ; $8968
L896A:
    LDA a:L8152_SylviaSprite0,x          ; $896A
    STA a:L0200_oamBuffer,x              ; $896D
    DEX                                  ; $8970
    BPL L896A                            ; $8971
    LDA #$2C                             ; $8973
    STA L0039                            ; $8975
    JMP a:LBB48_SpawnSylvia              ; $8977
L897A_SylviaHandler:
    ; @897A After the sprite 0 hit, change scroll and check for the job $13 cue at $39 = $10 and $20 = $01.
    LDA #$10                             ; $897A
    STA L004B_sprLenA                    ; $897C
    LDA #$00                             ; $897E
    STA L004C_sprLenB                    ; $8980
    JSR a:LB2C8_DrawObjects              ; $8982
    JSR a:L8A03_BuildOam                 ; $8985
L8988:
    LDA a:L2002                          ; $8988
    AND #$40                             ; $898B
    BEQ L8988                            ; $898D
    JSR a:L8E85_SetGameScroll            ; $898F
    LDA L0038_sceneTimer                 ; $8992
    BNE L899E                            ; $8994
    LDA #$05                             ; $8996
    STA L0038_sceneTimer                 ; $8998
    LDA #$10                             ; $899A
    STA L00FD_dmcSfxQueue                ; $899C
L899E:
    LDA L0039                            ; $899E
    CMP #$10                             ; $89A0
    BNE L89C6_SylviaSceneAnimate         ; $89A2
    LDA L0020_timerTick                  ; $89A4
    CMP #$01                             ; $89A6
    BNE L89C6_SylviaSceneAnimate         ; $89A8
    LDA #$13                             ; $89AA
    STA L0052_ppuJob                     ; $89AC
    LDY #$6F                             ; $89AE
    LDA #$C8                             ; $89B0
    LDX #$04                             ; $89B2
L89B4_PutSylviaSprites:
    ; @89B4 Write tile $F5 to one OAM entry at $0208 plus X, taking the horizontal coordinate from A and vertical byte from Y.
    STA a:L020B,x                        ; $89B4
    TYA                                  ; $89B7
    STA a:L0208,x                        ; $89B8
    LDA #$F5                             ; $89BB
    STA a:L0209,x                        ; $89BD
    LDA #$02                             ; $89C0
    STA a:L020A,x                        ; $89C2
L89C5_PutSylviaSpritesRts:
    ; @89C5 The animation also branches here while $39 is nonzero, postponing the next floor entrance.
    RTS                                  ; $89C5
L89C6_SylviaSceneAnimate:
    ; @89C6 When $21 expires, toggle the pose, restart its 6-frame timer and skip the scene timeout check this update.
    LDA L0021_timersFast                 ; $89C6
    BNE L89D7                            ; $89C8
    LDA #$06                             ; $89CA
    STA L0021_timersFast                 ; $89CC
    LDA L0068_playerPose                 ; $89CE
    EOR #$01                             ; $89D0
    STA L0068_playerPose                 ; $89D2
    JMP a:LA8EB_SetPlayerFrameJob        ; $89D4
L89D7:
    LDA L0026                            ; $89D7
    BNE L89FC                            ; $89D9
    LDA #$0C                             ; $89DB
    STA L0026                            ; $89DD
    LDA a:L053B_modeFlag                 ; $89DF
    EOR #$01                             ; $89E2
    STA a:L053B_modeFlag                 ; $89E4
    BNE L89EF                            ; $89E7
    LDA #$12                             ; $89E9
    LDY #$6F                             ; $89EB
    BNE L89F3                            ; $89ED
L89EF:
    LDA #$14                             ; $89EF
    LDY #$F8                             ; $89F1
L89F3:
    STA L0052_ppuJob                     ; $89F3
    LDA #$58                             ; $89F5
    LDX #$00                             ; $89F7
    JSR a:L89B4_PutSylviaSprites         ; $89F9
L89FC:
    LDA L0039                            ; $89FC
    BNE L89C5_PutSylviaSpritesRts        ; $89FE
    JMP a:L88B7_GoFloorStart             ; $8A00
L8A03_BuildOam:
    ; @8A03 Reserve the first 6 sprites, swap lists A and B on alternate frame counts, then append C and clear the lengths.
    LDA #$18                             ; $8A03
    STA L004E_oamIndex                   ; $8A05
    LDA L0049_frameCounter               ; $8A07
    LSR a                                ; $8A09
    BCC L8A18                            ; $8A0A
    JSR a:L8A2E_CopySprListA             ; $8A0C
    JSR a:L8A4D_CopySprListB             ; $8A0F
    JSR a:L8A6C_CopySprListC             ; $8A12
    JMP a:L8A25                          ; $8A15
L8A18:
    NOP                                  ; $8A18
    JSR a:L8A4D_CopySprListB             ; $8A19
    JSR a:L8A2E_CopySprListA             ; $8A1C
    JSR a:L8A6C_CopySprListC             ; $8A1F
    JMP a:L8A25                          ; $8A22
L8A25:
    LDA #$00                             ; $8A25
    STA L004B_sprLenA                    ; $8A27
    STA L004C_sprLenB                    ; $8A29
    STA L004D_sprLenC                    ; $8A2B
    RTS                                  ; $8A2D
L8A2E_CopySprListA:
    ; @8A2E Append list A from $0600 using the length at $4B. Check the $FC limit after each write to the OAM buffer.
    LDX L004E_oamIndex                   ; $8A2E
    LDY #$00                             ; $8A30
    LDA L004B_sprLenA                    ; $8A32
    BEQ L8A4A                            ; $8A34
L8A36:
    LDA a:L0600_sprListA,y               ; $8A36
    STA a:L0200_oamBuffer,x              ; $8A39
    INX                                  ; $8A3C
    CPX #$FC                             ; $8A3D
    BCS L8A4A                            ; $8A3F
    TYA                                  ; $8A41
    CLC                                  ; $8A42
    ADC #$01                             ; $8A43
    TAY                                  ; $8A45
    CPY L004B_sprLenA                    ; $8A46
    BNE L8A36                            ; $8A48
L8A4A:
    STX L004E_oamIndex                   ; $8A4A
    RTS                                  ; $8A4C
L8A4D_CopySprListB:
    ; @8A4D Use the length at $4C to append list B from $06D0. Even at offset $FC a nonempty list writes its first byte.
    LDX L004E_oamIndex                   ; $8A4D
    LDY #$00                             ; $8A4F
    LDA L004C_sprLenB                    ; $8A51
    BEQ L8A69                            ; $8A53
L8A55:
    LDA a:L06D0_sprListB,y               ; $8A55
    STA a:L0200_oamBuffer,x              ; $8A58
    INX                                  ; $8A5B
    CPX #$FC                             ; $8A5C
    BCS L8A69                            ; $8A5E
    TYA                                  ; $8A60
    CLC                                  ; $8A61
    ADC #$01                             ; $8A62
    TAY                                  ; $8A64
    CPY L004C_sprLenB                    ; $8A65
    BNE L8A55                            ; $8A67
L8A69:
    STX L004E_oamIndex                   ; $8A69
    RTS                                  ; $8A6B
L8A6C_CopySprListC:
    ; @8A6C After list C, fill the rest of the OAM page with the byte at $052F, even when the list was empty.
    LDX L004E_oamIndex                   ; $8A6C
    LDY #$00                             ; $8A6E
    LDA L004D_sprLenC                    ; $8A70
    BEQ L8A8A                            ; $8A72
L8A74:
    LDA a:L0730_sprListC,y               ; $8A74
    STA a:L0200_oamBuffer,x              ; $8A77
    INX                                  ; $8A7A
    CPX #$FC                             ; $8A7B
    BCS L8A88                            ; $8A7D
    TYA                                  ; $8A7F
    CLC                                  ; $8A80
    ADC #$01                             ; $8A81
    TAY                                  ; $8A83
    CPY L004D_sprLenC                    ; $8A84
    BNE L8A74                            ; $8A86
L8A88:
    STX L004E_oamIndex                   ; $8A88
L8A8A:
    LDX L004E_oamIndex                   ; $8A8A
    LDY #$00                             ; $8A8C
    LDA L0000                            ; $8A8E
    BNE L8A92                            ; $8A90
L8A92:
    LDA a:L052F_oamFillByte,y            ; $8A92
    STA a:L0200_oamBuffer,x              ; $8A95
    TXA                                  ; $8A98
    CLC                                  ; $8A99
    ADC #$01                             ; $8A9A
    TAX                                  ; $8A9C
    TYA                                  ; $8A9D
    CLC                                  ; $8A9E
    ADC #$00                             ; $8A9F
    TAY                                  ; $8AA1
    CPX #$00                             ; $8AA2
    BNE L8A92                            ; $8AA4
    RTS                                  ; $8AA6
L8AA7_FloorClearHandler:
    ; @8AA7 Pause and its 40-frame lock freeze the stair step while the extra life check and drawing still run.
    LDA a:L0366_paused                   ; $8AA7
    ORA a:L0367_pauseDelay               ; $8AAA
    BNE L8AB2                            ; $8AAD
    JSR a:L8AD6_RunFloorClearStep        ; $8AAF
L8AB2:
    ; @8AB2 Place list A sprites with a stored Y below 108 px behind opaque background pixels before building OAM.
    JSR a:LCCE8_CheckExtraLife           ; $8AB2
    LDX #$00                             ; $8AB5
L8AB7:
    CPX L004B_sprLenA                    ; $8AB7
    BCS L8AD0                            ; $8AB9
    LDA a:L0600_sprListA,x               ; $8ABB
    CMP #$6C                             ; $8ABE
    BCS L8ACA                            ; $8AC0
    LDA a:L0602,x                        ; $8AC2
    ORA #$20                             ; $8AC5
    STA a:L0602,x                        ; $8AC7
L8ACA:
    INX                                  ; $8ACA
    INX                                  ; $8ACB
    INX                                  ; $8ACC
    INX                                  ; $8ACD
    BNE L8AB7                            ; $8ACE
L8AD0:
    JSR a:L8E22_WaitSprite0Hit           ; $8AD0
    JMP a:LB2BA_DrawPlayerOnly           ; $8AD3
L8AD6_RunFloorClearStep:
    ; @8AD6 Double step $60 to index the pointer table at $813E. Both routes share the scroll, tally and save handlers.
    LDA L0060_floorClearStep             ; $8AD6
    ASL a                                ; $8AD8
    TAY                                  ; $8AD9
    LDA a:L813E_FloorClearSteps,y        ; $8ADA
    STA L0000                            ; $8ADD
    INY                                  ; $8ADF
    LDA a:L813E_FloorClearSteps,y        ; $8AE0
    STA L0001                            ; $8AE3
    JMP (L0000)                          ; $8AE5
L8AE8_FloorClearWait:
    ; @8AE8 While $38 runs, stop walking, update the action and request a redraw when the step changes.
    LDA L0038_sceneTimer                 ; $8AE8
    BEQ L8B1F                            ; $8AEA
    LDA #$00                             ; $8AEC
    STA L0067_playerWalk                 ; $8AEE
    STA L0063_ppuCtrlExtra               ; $8AF0
    JSR a:LA826_UpdatePlayerAction       ; $8AF2
    LDA L0069_playerAction               ; $8AF5
    LSR a                                ; $8AF7
    BNE L8B06                            ; $8AF8
    LDA L0068_playerPose                 ; $8AFA
    BEQ L8B06                            ; $8AFC
    LDA #$01                             ; $8AFE
    STA a:L036E_lastPlayerPose           ; $8B00
    LSR a                                ; $8B03
    STA L0068_playerPose                 ; $8B04
L8B06:
    LDA a:L036E_lastPlayerPose           ; $8B06
    LDX L0068_playerPose                 ; $8B09
    STX a:L036E_lastPlayerPose           ; $8B0B
    CMP L0068_playerPose                 ; $8B0E
    BNE L8B16                            ; $8B10
    LDA #$00                             ; $8B12
    BEQ L8B1B                            ; $8B14
L8B16:
    JSR a:LA8EB_SetPlayerFrameJob        ; $8B16
    LDA #$01                             ; $8B19
L8B1B:
    STA a:L038F_playerFrameChanged       ; $8B1B
    RTS                                  ; $8B1E
L8B1F:
    ; @8B1F Set the walk speed to half a pixel per update without clearing $049D. Floor 5 jumps to step 6 with Sylvia.
    LDA a:L0372_floorGoesRight           ; $8B1F
    STA L00C6                            ; $8B22
    LDA #$09                             ; $8B24
    STA a:L038A_walkPoseTime             ; $8B26
    LDA #$80                             ; $8B29
    STA a:L038B_walkSpeedFrac            ; $8B2B
    LDA #$15                             ; $8B2E
    STA L0052_ppuJob                     ; $8B30
    LDA L005F_floor                      ; $8B32
    CMP #$04                             ; $8B34
    BNE L8B80_NextFloorClearStep         ; $8B36
    LDA #$06                             ; $8B38
    STA L0060_floorClearStep             ; $8B3A
    LDA #$16                             ; $8B3C
    STA L0052_ppuJob                     ; $8B3E
    JMP a:LBB48_SpawnSylvia              ; $8B40
L8B43_FloorClearStairs:
    ; @8B43 Queue background job $0A for a leftward floor or $0B for a rightward floor, then advance to scrolling.
    LDA #$0A                             ; $8B43
    CLC                                  ; $8B45
    ADC a:L0372_floorGoesRight           ; $8B46
    STA L0052_ppuJob                     ; $8B49
    BNE L8B80_NextFloorClearStep         ; $8B4B
L8B4D_FloorClearScroll:
    ; @8B4D Move the edge offset 2 px toward zero per update. Reaching zero starts a 4-tick wait on $38.
    LDA #$04                             ; $8B4D
    SEC                                  ; $8B4F
    SBC a:L0372_floorGoesRight           ; $8B50
    TAY                                  ; $8B53
    TAX                                  ; $8B54
    JSR a:LA7BE_ScrollFloor              ; $8B55
    LDA L0065_scrollPage                 ; $8B58
    AND #$01                             ; $8B5A
    STA L0061_scrollNametable            ; $8B5C
    TYA                                  ; $8B5E
    EOR #$07                             ; $8B5F
    TAY                                  ; $8B61
    JSR a:LA7F5_MovePlayerEdge           ; $8B62
    LDA L0064_playerEdgeX                ; $8B65
    BNE L8B87_FloorClearStepRts          ; $8B67
    DEC L00CE_objWorldX                  ; $8B69
    LDA #$04                             ; $8B6B
    STA L00FE_sq2SfxQueue                ; $8B6D
    STA L0038_sceneTimer                 ; $8B6F
    CMP L005F_floor                      ; $8B71
    BEQ L8B80_NextFloorClearStep         ; $8B73
    ASL a                                ; $8B75
    STA L0063_ppuCtrlExtra               ; $8B76
    LDA #$1B                             ; $8B78
    STA L0052_ppuJob                     ; $8B7A
    LDA #$01                             ; $8B7C
    STA L0086                            ; $8B7E
L8B80_NextFloorClearStep:
    ; @8B80 Advance the stair step and clear $053B so the next handler starts in its first phase.
    INC L0060_floorClearStep             ; $8B80
    LDA #$00                             ; $8B82
    STA a:L053B_modeFlag                 ; $8B84
L8B87_FloorClearStepRts:
    ; @8B87 The scroll and climb branches can stop here for this update without changing the stair step.
    RTS                                  ; $8B87
L8B88_FloorClearClimb:
    ; @8B88 Walk before testing the previous screen X at $94. Start climbing below 92 px or at 164 px and above.
    LDX #$06                             ; $8B88
    LDA a:L053B_modeFlag                 ; $8B8A
    BNE L8BB5                            ; $8B8D
    LDY L00C6                            ; $8B8F
    BNE L8B94                            ; $8B91
    DEY                                  ; $8B93
L8B94:
    LDA L0030                            ; $8B94
    BNE L8B9C                            ; $8B96
    LDA #$08                             ; $8B98
    STA L00FC_noiseSfxQueue              ; $8B9A
L8B9C:
    JSR a:LD4E7_ObjWalkStep              ; $8B9C
    LDA L0094                            ; $8B9F
    CMP #$5C                             ; $8BA1
    BCC L8BA9                            ; $8BA3
    CMP #$A4                             ; $8BA5
    BCC L8B87_FloorClearStepRts          ; $8BA7
L8BA9:
    LDA #$01                             ; $8BA9
    STA a:L053B_modeFlag                 ; $8BAB
    ASL a                                ; $8BAE
    STA L00BD                            ; $8BAF
    ASL a                                ; $8BB1
    STA L0021_timersFast                 ; $8BB2
    RTS                                  ; $8BB4
L8BB5:
    ; @8BB5 After the first 4-frame wait, alternate poses every 12 frames. Only pose 1 checks the height.
    LDA L0021_timersFast                 ; $8BB5
    BNE L8B87_FloorClearStepRts          ; $8BB7
    LDA #$08                             ; $8BB9
    STA L00FC_noiseSfxQueue              ; $8BBB
    LDA #$0C                             ; $8BBD
    STA L0021_timersFast                 ; $8BBF
    LDA L00BD                            ; $8BC1
    EOR #$03                             ; $8BC3
    STA L00BD                            ; $8BC5
    LSR a                                ; $8BC7
    BNE L8B87_FloorClearStepRts          ; $8BC8
    LDA L00B6                            ; $8BCA
    CMP #$40                             ; $8BCC
    BCS L8BE6_ClimbStairsStep            ; $8BCE
    LDA #$00                             ; $8BD0
    STA L0086                            ; $8BD2
L8BD4_StartFloorClearMusic:
    ; @8BD4 Raise exactly zero health to 1 point, leave $FF alone and wait 24 slow ticks before the tally.
    LDA a:L04A6_playerHealth             ; $8BD4
    BNE L8BDC                            ; $8BD7
    INC a:L04A6_playerHealth             ; $8BD9
L8BDC:
    LDA #$18                             ; $8BDC
    STA L0038_sceneTimer                 ; $8BDE
    LDA #$04                             ; $8BE0
    STA L00FB_musicQueue                 ; $8BE2
    BNE L8B80_NextFloorClearStep         ; $8BE4
L8BE6_ClimbStairsStep:
    ; @8BE6 With carry set by the 64 px height check, move Thomas up 8 px and advance 8 px along the floor.
    SBC #$08                             ; $8BE6
    STA L00B6                            ; $8BE8
    LDY #$08                             ; $8BEA
    LDA L00C6                            ; $8BEC
    BNE L8BF2                            ; $8BEE
    LDY #$F8                             ; $8BF0
L8BF2:
    JMP a:LB21F_AddObjWorldXY            ; $8BF2
L8BF5_FloorClearTally:
    ; @8BF5 After $38 expires, spend 1 health point every 2 frames until a negative result selects the time bonus.
    LDA L0038_sceneTimer                 ; $8BF5
    BNE L8C1B_FloorClearTallyRts         ; $8BF7
    JSR a:LC7AB_UpdateHud                ; $8BF9
    LDA L0049_frameCounter               ; $8BFC
    AND #$03                             ; $8BFE
    BNE L8C06                            ; $8C00
    LDA #$02                             ; $8C02
    STA L00FE_sq2SfxQueue                ; $8C04
L8C06:
    LDA a:L053B_modeFlag                 ; $8C06
    BNE L8C1C_FloorClearTimeBonus        ; $8C09
    LDA L0034                            ; $8C0B
    BNE L8C1B_FloorClearTallyRts         ; $8C0D
    LDA #$02                             ; $8C0F
    STA L0034                            ; $8C11
    JSR a:LCC9D_HealthBonus              ; $8C13
    BCC L8C1B_FloorClearTallyRts         ; $8C16
    INC a:L053B_modeFlag                 ; $8C18
L8C1B_FloorClearTallyRts:
    ; @8C1B Wait here between payout updates. Even when health runs out, the time bonus starts on a later update.
    RTS                                  ; $8C1B
L8C1C_FloorClearTimeBonus:
    ; @8C1C Try up to 8 timer decrements per update. Underflow saves all 7 score bytes and starts a 5-tick wait.
    JSR a:LCCC7_TimeBonus                ; $8C1C
    BCC L8C1B_FloorClearTallyRts         ; $8C1F
    LDA #$05                             ; $8C21
    STA L0038_sceneTimer                 ; $8C23
    LDX L0055_currentPlayer              ; $8C25
    BEQ L8C2B                            ; $8C27
    LDX #$07                             ; $8C29
L8C2B:
    LDY #$00                             ; $8C2B
L8C2D:
    LDA a:L0530_score,y                  ; $8C2D
    STA a:L0500_scoreP1,x                ; $8C30
    INY                                  ; $8C33
    INX                                  ; $8C34
    CPY #$07                             ; $8C35
    BCC L8C2D                            ; $8C37
    JMP a:L8B80_NextFloorClearStep       ; $8C39
L8C3C_FloorClearNext:
    ; @8C3C Wait for both timers, then advance the saved floor while $5F still names the loaded floor.
    LDA L0038_sceneTimer                 ; $8C3C
    ORA L0039                            ; $8C3E
    BNE L8C1B_FloorClearTallyRts         ; $8C40
    LDX L0055_currentPlayer              ; $8C42
    INC L0058_playerFloor,x              ; $8C44
    LDA L0058_playerFloor,x              ; $8C46
    CMP #$05                             ; $8C48
    BCC L8C5B                            ; $8C4A
    LDA #$00                             ; $8C4C
    STA L0058_playerFloor,x              ; $8C4E
    STA L0035_timersSlow                 ; $8C50
    INC L0056_defeatCount,x              ; $8C52
    LDA #$06                             ; $8C54
    STA L0051_gameMode                   ; $8C56
    JMP a:L88BF_RestartModeScript        ; $8C58
L8C5B:
    CMP #$02                             ; $8C5B
    BEQ L8C66                            ; $8C5D
    CMP #$04                             ; $8C5F
    BEQ L8C66                            ; $8C61
    JMP a:L88B7_GoFloorStart             ; $8C63
L8C66:
    LDA #$05                             ; $8C66
    JMP a:L88B9_SetGameMode              ; $8C68
L8C6B_FloorClearFloor5:
    ; @8C6B When $38 expires on floor 5, set both rescue poses and enter the shared bonus sequence without climbing.
    LDA L0038_sceneTimer                 ; $8C6B
    BNE L8C1B_FloorClearTallyRts         ; $8C6D
    STA L0069_playerAction               ; $8C6F
    LDA #$01                             ; $8C71
    STA L0068_playerPose                 ; $8C73
    JSR a:LA8EB_SetPlayerFrameJob        ; $8C75
    LDA #$01                             ; $8C78
    STA L00B7_objPose                    ; $8C7A
    LSR a                                ; $8C7C
    STA L00DF_objWorldXHi                ; $8C7D
    LDA #$50                             ; $8C7F
    STA L00CE_objWorldX                  ; $8C81
    LDA #$8F                             ; $8C83
    STA L00B0_objY                       ; $8C85
    JMP a:L8BD4_StartFloorClearMusic     ; $8C87

; $8C8A data
L8C8A_EndingSprites:
L8C8E_EndingSpritesA = * + 4
L8CA2_EndingBlinkOffset = * + 24
L8CA7_EndingSpriteY = * + 29
L8CB4_EndingSpriteX = * + 42
    .incbin "assets.bin", 354, 55

; $8CC1 code
L8CC1_EndingHandler:
    ; @8CC1 Advance the rescue stage when $39 expires. After stage 2, wait 3 slow ticks before floor setup.
    LDA L0039                            ; $8CC1
    BNE L8CE7                            ; $8CC3
    INC a:L03A0_endingStep               ; $8CC5
    LDX a:L03A0_endingStep               ; $8CC8
    CPX #$03                             ; $8CCB
    BNE L8CDF                            ; $8CCD
    STX L0035_timersSlow                 ; $8CCF
    LDX #$00                             ; $8CD1
    STX a:L03A0_endingStep               ; $8CD3
    STX a:L03A1_endingAnim               ; $8CD6
    INX                                  ; $8CD9
    STX L0051_gameMode                   ; $8CDA
    JMP a:L88BF_RestartModeScript        ; $8CDC
L8CDF:
    LDA #$22                             ; $8CDF
    STA L0052_ppuJob                     ; $8CE1
    LDA #$18                             ; $8CE3
    STA L0039                            ; $8CE5
L8CE7:
    JSR a:LB2BA_DrawPlayerOnly           ; $8CE7
    LDX L004B_sprLenA                    ; $8CEA
    LDY a:L03A0_endingStep               ; $8CEC
    BNE L8CFF                            ; $8CEF
L8CF1:
    LDA a:L8C8A_EndingSprites,y          ; $8CF1
    STA a:L0600_sprListA,x               ; $8CF4
    INX                                  ; $8CF7
    INY                                  ; $8CF8
    CPY #$04                             ; $8CF9
    BNE L8CF1                            ; $8CFB
    STX L004B_sprLenA                    ; $8CFD
L8CFF:
    LDY #$00                             ; $8CFF
    LDA L005E_curDefeatCount             ; $8D01
    BNE L8D3C                            ; $8D03
L8D05:
    LDA a:L8C8E_EndingSpritesA,y         ; $8D05
    STA a:L0600_sprListA,x               ; $8D08
    INX                                  ; $8D0B
    INY                                  ; $8D0C
    CPY #$14                             ; $8D0D
    BNE L8D05                            ; $8D0F
    LDA L0033_spawnGapTimer              ; $8D11
    BNE L8D28                            ; $8D13
    LDA #$10                             ; $8D15
    STA L0033_spawnGapTimer              ; $8D17
    INC a:L03A1_endingAnim               ; $8D19
    LDA a:L03A1_endingAnim               ; $8D1C
    CMP #$05                             ; $8D1F
    BCC L8D28                            ; $8D21
    LDA #$00                             ; $8D23
    STA a:L03A1_endingAnim               ; $8D25
L8D28:
    LDY a:L03A1_endingAnim               ; $8D28
    LDA a:L8CA2_EndingBlinkOffset,y      ; $8D2B
    CLC                                  ; $8D2E
    ADC L004B_sprLenA                    ; $8D2F
    TAY                                  ; $8D31
L8D32:
    STX L004B_sprLenA                    ; $8D32
    LDA #$F8                             ; $8D34
    STA a:L0600_sprListA,y               ; $8D36
    JMP a:L8A03_BuildOam                 ; $8D39
L8D3C:
    LDA a:L8CA7_EndingSpriteY,y          ; $8D3C
    JSR a:L8D8C_PutEndingSpritePair      ; $8D3F
    LDA #$09                             ; $8D42
    JSR a:L8D8C_PutEndingSpritePair      ; $8D44
    LDA #$01                             ; $8D47
    JSR a:L8D8C_PutEndingSpritePair      ; $8D49
    LDA a:L8CB4_EndingSpriteX,y          ; $8D4C
    STA a:L0600_sprListA,x               ; $8D4F
    SEC                                  ; $8D52
    SBC #$7C                             ; $8D53
    STA L0000                            ; $8D55
    LDA #$7C                             ; $8D57
    SEC                                  ; $8D59
    SBC L0000                            ; $8D5A
    JSR a:L8D8F_PutEndingSprite          ; $8D5C
    INY                                  ; $8D5F
    CPY #$0D                             ; $8D60
    BNE L8D3C                            ; $8D62
    TXA                                  ; $8D64
    CLC                                  ; $8D65
    ADC #$34                             ; $8D66
    TAX                                  ; $8D68
    LDA a:L03A1_endingAnim               ; $8D69
    LDY L0033_spawnGapTimer              ; $8D6C
    BNE L8D7D                            ; $8D6E
    LDY #$03                             ; $8D70
    STY L0033_spawnGapTimer              ; $8D72
    CLC                                  ; $8D74
    ADC #$04                             ; $8D75
    CMP #$34                             ; $8D77
    BCC L8D7D                            ; $8D79
    LDA #$00                             ; $8D7B
L8D7D:
    STA a:L03A1_endingAnim               ; $8D7D
    CLC                                  ; $8D80
    ADC L004B_sprLenA                    ; $8D81
    TAY                                  ; $8D83
    LDA #$F8                             ; $8D84
    STA a:L0634,y                        ; $8D86
    JMP a:L8D32                          ; $8D89
L8D8C_PutEndingSpritePair:
    ; @8D8C Copy the Y, tile or attribute byte to matching offsets in two groups of 13 sprites.
    STA a:L0600_sprListA,x               ; $8D8C
L8D8F_PutEndingSprite:
    ; @8D8F Store the second copy and advance X by 1 byte. A direct call supplies the X coordinate mirrored about 124 px.
    STA a:L0634,x                        ; $8D8F
    INX                                  ; $8D92
    RTS                                  ; $8D93
L8D94_EndingInit:
    ; @8D94 Fill PPU addresses $2120 through $23BF with tile $FC and hide sprite zero in the OAM buffer.
    JSR a:L8FB1_InitPpuCtrlScroll        ; $8D94
    LDA a:L2002                          ; $8D97
    LDA L0010_ppuCtrlShadow              ; $8D9A
    AND #$FB                             ; $8D9C
    STA a:L2000                          ; $8D9E
    LDA #$21                             ; $8DA1
    STA a:L2006                          ; $8DA3
    LDA #$20                             ; $8DA6
    STA a:L2006                          ; $8DA8
    LDX #$02                             ; $8DAB
    LDY #$20                             ; $8DAD
    LDA #$FC                             ; $8DAF
L8DB1:
    STA a:L2007                          ; $8DB1
    INY                                  ; $8DB4
    BNE L8DB1                            ; $8DB5
    DEX                                  ; $8DB7
    BNE L8DB1                            ; $8DB8
L8DBA:
    STA a:L2007                          ; $8DBA
    INY                                  ; $8DBD
    CPY #$C0                             ; $8DBE
    BCC L8DBA                            ; $8DC0
    LDA #$20                             ; $8DC2
    STA L00FB_musicQueue                 ; $8DC4
    LDA #$F8                             ; $8DC6
    STA a:L0200_oamBuffer                ; $8DC8
    LDA #$1A                             ; $8DCB
    BNE L8DD9_SetPpuJob2                 ; $8DCD
L8DCF_ScriptCongratulations:
    ; @8DCF Reset the animation timer, give the first rescue stage 27 slow ticks and select job $21.
    LDA #$00                             ; $8DCF
    STA L0033_spawnGapTimer              ; $8DD1
    LDA #$1B                             ; $8DD3
    STA L0039                            ; $8DD5
    LDA #$21                             ; $8DD7
L8DD9_SetPpuJob2:
    ; @8DD9 Store the job number in $52 for the next NMI to look up in the split pointer tables.
    STA L0052_ppuJob                     ; $8DD9
    RTS                                  ; $8DDB
L8DDC_ScriptFloorMarker:
    ; @8DDC Clear both blink bytes so the marker toggles immediately and starts a fresh 2-tick interval.
    LDA #$00                             ; $8DDC
    STA L0047_floorMarkerTimer           ; $8DDE
    STA L0079_floorMarkerBlink           ; $8DE0
    JMP a:LCD05_BlinkFloorMarker         ; $8DE2
L8DE5_ReadDemoInput:
    ; @8DE5 Repeat the demo action for its stored duration. A zero length on the next entry sends the game to the title.
    LDY a:L03CD_demoInputIndex           ; $8DE5
    LDA a:L0539_demoInputTime            ; $8DE8
    BNE L8DF9                            ; $8DEB
    INY                                  ; $8DED
    INC a:L03CD_demoInputIndex           ; $8DEE
    LDA a:L81EE_DemoInputTimes,y         ; $8DF1
    STA a:L0539_demoInputTime            ; $8DF4
    BEQ L8E0A                            ; $8DF7
L8DF9:
    LDA a:L8184_DemoInputs,y             ; $8DF9
    STA L006A_playerInput                ; $8DFC
    AND #$C0                             ; $8DFE
    AND a:L036B_attackLatch              ; $8E00
    STA a:L036B_attackLatch              ; $8E03
    DEC a:L0539_demoInputTime            ; $8E06
    RTS                                  ; $8E09
L8E0A:
    JMP a:L894F_BackToTitle              ; $8E0A
L8E0D_ResetScroll:
    ; @8E0D Reset the PPU write latch and both scroll axes, then clear the low 4 bits of PPUCTRL and its shadow.
    LDA a:L2002                          ; $8E0D
    LDA #$00                             ; $8E10
    STA a:L2005                          ; $8E12
    STA a:L2005                          ; $8E15
    LDA L0010_ppuCtrlShadow              ; $8E18
    AND #$F0                             ; $8E1A
L8E1C_WritePpuCtrlAndShadow:
    ; @8E1C Write A to PPUCTRL and $10 together so later scroll changes preserve the selected NMI state.
    STA a:L2000                          ; $8E1C
    STA L0010_ppuCtrlShadow              ; $8E1F
    RTS                                  ; $8E21
L8E22_WaitSprite0Hit:
    ; @8E22 Poll bit 6 of PPUSTATUS for sprite zero overlap before switching from the scoreboard to the hall scroll.
    LDA a:L2002                          ; $8E22
    AND #$40                             ; $8E25
    BEQ L8E22_WaitSprite0Hit             ; $8E27
    NOP                                  ; $8E29
    NOP                                  ; $8E2A
    NOP                                  ; $8E2B
    JSR a:L8E85_SetGameScroll            ; $8E2C
    JSR a:LD5FE_WorldToScreenX           ; $8E2F
    JSR a:LB9D8_CalcPlayerDistances      ; $8E32
    JSR a:LBA0D_CalcSideOfPlayer         ; $8E35
    LDX #$22                             ; $8E38
    JSR a:L8EBD_DelayLoop                ; $8E3A
    LDA L0071_floorBanner                ; $8E3D
    BEQ L8E50                            ; $8E3F
    JSR a:L8E0D_ResetScroll              ; $8E41
    LDX #$30                             ; $8E44
    JSR a:L8EBD_DelayLoop                ; $8E46
    JSR a:L8E9B_SetEdgeScroll            ; $8E49
    LDX #$42                             ; $8E4C
    BNE L8E82                            ; $8E4E
L8E50:
    ; @8E50 Build OAM and update the score. A pose change skips both alternating HUD jobs during this split.
    JSR a:L8E9B_SetEdgeScroll            ; $8E50
    JSR a:L8A03_BuildOam                 ; $8E53
    JSR a:LCBA4_AddScore                 ; $8E56
    JSR a:LC772_PutFloorTime             ; $8E59
    LDA a:L038F_playerFrameChanged       ; $8E5C
    BNE L8E80                            ; $8E5F
    LDA L0070_hudToggle                  ; $8E61
    EOR #$01                             ; $8E63
    STA L0070_hudToggle                  ; $8E65
    BEQ L8E76                            ; $8E67
    JSR a:LCBFF_UpdateTopScore           ; $8E69
    JSR a:LCC31_PutTopScore              ; $8E6C
    JSR a:LCBCF_PutScore                 ; $8E6F
    LDX #$0E                             ; $8E72
    BNE L8E82                            ; $8E74
L8E76:
    JSR a:LCC6B_PutLives                 ; $8E76
    JSR a:LCD05_BlinkFloorMarker         ; $8E79
    LDX #$10                             ; $8E7C
    BNE L8E82                            ; $8E7E
L8E80:
    LDX #$12                             ; $8E80
L8E82:
    JSR a:L8EBD_DelayLoop                ; $8E82
L8E85_SetGameScroll:
    ; @8E85 Set horizontal scroll from $12, use page bit 0 of $61 and include the extra control bits from $63.
    LDA a:L2002                          ; $8E85
    LDA L0012_scrollX                    ; $8E88
    STA a:L2005                          ; $8E8A
    LDA #$00                             ; $8E8D
    STA a:L2005                          ; $8E8F
    LDA L0061_scrollNametable            ; $8E92
    AND #$01                             ; $8E94
    ORA L0063_ppuCtrlExtra               ; $8E96
    JMP a:L8EAF_SetPpuCtrlNametable      ; $8E98
L8E9B_SetEdgeScroll:
    ; @8E9B Give the player strip its own horizontal scroll from $64 and page bit from $62, with zero vertical scroll.
    LDA a:L2002                          ; $8E9B
    LDA L0064_playerEdgeX                ; $8E9E
    STA a:L2005                          ; $8EA0
    LDA #$00                             ; $8EA3
    STA a:L2005                          ; $8EA5
    LDA L0062_playerEdgeXHi              ; $8EA8
    AND #$01                             ; $8EAA
    JMP a:L8EAF_SetPpuCtrlNametable      ; $8EAC
L8EAF_SetPpuCtrlNametable:
    ; @8EAF Clear the low 3 bits of the PPUCTRL shadow, merge the requested bits and write both copies.
    STA L0000                            ; $8EAF
    LDA L0010_ppuCtrlShadow              ; $8EB1
    AND #$F8                             ; $8EB3
    ORA L0000                            ; $8EB5
    STA a:L2000                          ; $8EB7
    STA L0010_ppuCtrlShadow              ; $8EBA
    RTS                                  ; $8EBC
L8EBD_DelayLoop:
    ; @8EBD For nonzero X, the loop takes 86 CPU cycles per count minus 1 cycle for the final branch, excluding RTS.
    LDY #$10                             ; $8EBD
L8EBF:
    DEY                                  ; $8EBF
    BNE L8EBF                            ; $8EC0
    DEX                                  ; $8EC2
    BNE L8EBD_DelayLoop                  ; $8EC3
    RTS                                  ; $8EC5
L8EC6_DrawMetasprite:
    ; @8EC6 Reverse the column positions when bit 6 is set and skip columns marked $FF before writing list A.
    LDY #$06                             ; $8EC6
    LDA #$FF                             ; $8EC8
L8ECA:
    STA a:L035F_metaColumnX,y            ; $8ECA
    DEY                                  ; $8ECD
    BNE L8ECA                            ; $8ECE
    LDA (L0003),y                        ; $8ED0
    STA L0007                            ; $8ED2
    LDX L0001                            ; $8ED4
    LDA L0005                            ; $8ED6
    AND #$40                             ; $8ED8
    BNE L8EF2                            ; $8EDA
    LDA L0000                            ; $8EDC
L8EDE:
    CPX #$01                             ; $8EDE
    BNE L8EE5                            ; $8EE0
    STA a:L0360,y                        ; $8EE2
L8EE5:
    CLC                                  ; $8EE5
    ADC #$08                             ; $8EE6
    BCC L8EEB                            ; $8EE8
    INX                                  ; $8EEA
L8EEB:
    INY                                  ; $8EEB
    CPY L0007                            ; $8EEC
    BNE L8EDE                            ; $8EEE
    BEQ L8F06                            ; $8EF0
L8EF2:
    LDY L0007                            ; $8EF2
    LDA L0000                            ; $8EF4
L8EF6:
    CPX #$01                             ; $8EF6
    BNE L8EFD                            ; $8EF8
    STA a:L035F_metaColumnX,y            ; $8EFA
L8EFD:
    CLC                                  ; $8EFD
    ADC #$08                             ; $8EFE
    BCC L8F03                            ; $8F00
    INX                                  ; $8F02
L8F03:
    DEY                                  ; $8F03
    BNE L8EF6                            ; $8F04
L8F06:
    LDY #$01                             ; $8F06
    LDA (L0003),y                        ; $8F08
    STA L0007                            ; $8F0A
    INY                                  ; $8F0C
    LDA (L0003),y                        ; $8F0D
    STA L0008                            ; $8F0F
L8F11:
    LDX L0008                            ; $8F11
    LDA a:L0360,x                        ; $8F13
    CMP #$FF                             ; $8F16
    BEQ L8F4D                            ; $8F18
    STA L0000                            ; $8F1A
    INY                                  ; $8F1C
    LDA (L0003),y                        ; $8F1D
    STA L000A                            ; $8F1F
    INY                                  ; $8F21
    LDA (L0003),y                        ; $8F22
    CLC                                  ; $8F24
    ADC L0002                            ; $8F25
    LDX L0006                            ; $8F27
L8F29:
    STA L0001                            ; $8F29
    STA a:L0600_sprListA,x               ; $8F2B
    INY                                  ; $8F2E
    LDA (L0003),y                        ; $8F2F
    STA a:L0601,x                        ; $8F31
    LDA L0000                            ; $8F34
    STA a:L0603,x                        ; $8F36
    LDA L0005                            ; $8F39
    STA a:L0602,x                        ; $8F3B
    INX                                  ; $8F3E
    INX                                  ; $8F3F
    INX                                  ; $8F40
    INX                                  ; $8F41
    LDA #$08                             ; $8F42
    CLC                                  ; $8F44
    ADC L0001                            ; $8F45
    DEC L000A                            ; $8F47
    BNE L8F29                            ; $8F49
    STX L0006                            ; $8F4B
L8F4D:
    INC L0008                            ; $8F4D
    DEC L0007                            ; $8F4F
    BNE L8F11                            ; $8F51
    RTS                                  ; $8F53
L8F54_ClearNametables:
    ; @8F54 Discard the pending RAM command list and clear the nametables at $2000 and $2400 in order.
    LDA #$00                             ; $8F54
    STA a:L0300_ppuBufLen                ; $8F56
    STA a:L0301_ppuBuffer                ; $8F59
    LDA #$20                             ; $8F5C
    JSR a:L8F63_ClearNametable           ; $8F5E
    LDA #$24                             ; $8F61
L8F63_ClearNametable:
    ; @8F63 Fill 1,024 bytes with tile $FC, then overwrite the last 64 bytes with zeroes for the attributes.
    STA L0000                            ; $8F63
    LDA a:L2002                          ; $8F65
    LDA L0010_ppuCtrlShadow              ; $8F68
    AND #$FB                             ; $8F6A
    STA a:L2000                          ; $8F6C
    LDA L0000                            ; $8F6F
    STA a:L2006                          ; $8F71
    LDA #$00                             ; $8F74
    STA a:L2006                          ; $8F76
    LDX #$04                             ; $8F79
    LDY #$00                             ; $8F7B
    LDA #$FC                             ; $8F7D
L8F7F:
    STA a:L2007                          ; $8F7F
    DEY                                  ; $8F82
    BNE L8F7F                            ; $8F83
    DEX                                  ; $8F85
    BNE L8F7F                            ; $8F86
    LDA L0000                            ; $8F88
    CLC                                  ; $8F8A
    ADC #$03                             ; $8F8B
    STA a:L2006                          ; $8F8D
    LDA #$C0                             ; $8F90
    STA a:L2006                          ; $8F92
    LDY #$40                             ; $8F95
    LDA #$00                             ; $8F97
L8F99:
    STA a:L2007                          ; $8F99
    DEY                                  ; $8F9C
    BNE L8F99                            ; $8F9D
    RTS                                  ; $8F9F
L8FA0_DisplayOff:
    ; @8FA0 Blank rendering through PPUMASK without changing the saved mask at $11.
    LDA #$00                             ; $8FA0
    STA a:L2001                          ; $8FA2
    RTS                                  ; $8FA5
L8FA6_HideAllSprites:
    ; @8FA6 Fill all 256 bytes of the OAM buffer with $F8 so the next DMA puts every sprite offscreen.
    LDA #$F8                             ; $8FA6
    LDY #$00                             ; $8FA8
L8FAA:
    STA a:L0200_oamBuffer,y              ; $8FAA
    DEY                                  ; $8FAD
    BNE L8FAA                            ; $8FAE
    RTS                                  ; $8FB0
L8FB1_InitPpuCtrlScroll:
    ; @8FB1 Select the upper background pattern table with NMI disabled and zero both saved and hardware scroll values.
    LDA #$10                             ; $8FB1
    STA a:L2000                          ; $8FB3
    STA L0010_ppuCtrlShadow              ; $8FB6
    LDA #$00                             ; $8FB8
    STA L0012_scrollX                    ; $8FBA
    STA a:L2005                          ; $8FBC
    STA L0013_scrollY                    ; $8FBF
    STA a:L2005                          ; $8FC1
    RTS                                  ; $8FC4
L8FC5_ReadJoypads:
    ; @8FC5 Clear the two match counters, call the reader for port 1 and fall through for port 2, even on paused frames.
    LDA #$01                             ; $8FC5
    STA a:L4016                          ; $8FC7
    LDX #$00                             ; $8FCA
    LDA #$00                             ; $8FCC
    STA a:L4016                          ; $8FCE
    STA L0003                            ; $8FD1
    STA L0004                            ; $8FD3
    JSR a:L8FD9_ReadJoypad               ; $8FD5
    INX                                  ; $8FD8
L8FD9_ReadJoypad:
    ; @8FD9 Compare each sample with the previous accumulator value. Two matches suffice even with a mismatch between them.
    LDY #$08                             ; $8FD9
    STA L0002                            ; $8FDB
    LDA #$01                             ; $8FDD
    STA a:L4016                          ; $8FDF
    LDA #$00                             ; $8FE2
    STA a:L4016                          ; $8FE4
L8FE7:
    ; @8FE7 OR the low 2 port bits for each button and rotate 8 reads into one byte with button A in bit 7.
    PHA                                  ; $8FE7
    LDA a:L4016,x                        ; $8FE8
    STA L0000                            ; $8FEB
    LSR a                                ; $8FED
    ORA L0000                            ; $8FEE
    LSR a                                ; $8FF0
    PLA                                  ; $8FF1
    ROL a                                ; $8FF2
    DEY                                  ; $8FF3
    BNE L8FE7                            ; $8FF4
    CMP L0002                            ; $8FF6
    BNE L8FD9_ReadJoypad                 ; $8FF8
    INC L0003,x                          ; $8FFA
    LDY L0003,x                          ; $8FFC
    CPY #$02                             ; $8FFE
    BCC L8FD9_ReadJoypad                 ; $9000
    STX L0000                            ; $9002
    ASL L0000                            ; $9004
    LDX L0000                            ; $9006
    LDY L0014_joypads,x                  ; $9008
    STY L0001                            ; $900A
    LSR L0000                            ; $900C
    LDY L0000                            ; $900E
    STA L0014_joypads,x                  ; $9010
    STA L0015,x                          ; $9012
    LDA a:L0537_demoMode                 ; $9014
    BNE L9031                            ; $9017
    ; @9019 Outside demos, clear released attack latches and suppress a held A only in the second copy of the pad byte.
    LDA L0015,x                          ; $9019
    AND #$C0                             ; $901B
    AND a:L036B_attackLatch,y            ; $901D
    STA a:L036B_attackLatch,y            ; $9020
    LDA L0014_joypads,x                  ; $9023
    AND #$FF                             ; $9025
    BPL L9031                            ; $9027
    BIT L0001                            ; $9029
    BPL L9031                            ; $902B
    AND #$7F                             ; $902D
    STA L0015,x                          ; $902F
L9031:
    RTS                                  ; $9031

; $9032 data
L9032_PpuStrings:
L9053_PlayerFrame01 = * + 33
L9074_PlayerFrame02 = * + 66
L9090_PlayerFrame03 = * + 94
L90AC_PlayerFrame04 = * + 122
L90D1_PlayerFrame05 = * + 159
L90F6_PlayerFrame06 = * + 196
L9117_PlayerFrame07 = * + 229
L9138_PlayerFrame08 = * + 262
L9158_PlayerFrame09 = * + 294
L9178_PlayerFrame0A = * + 326
L9194_PlayerFrame0B = * + 354
L91B0_PlayerFrame0C = * + 382
L91D2_PlayerFrame0D = * + 416
L91F4_PlayerFrame0E = * + 450
L920F_PlayerFrame0F = * + 477
L922A_PlayerFrame10 = * + 504
L9245_PlayerFrame11 = * + 531
L9260_PlayerFrame12 = * + 558
L9279_PlayerFrame13 = * + 583
L9292_PlayerFrame14 = * + 608
L92B7_PlayerFrame15 = * + 645
L92DC_PlayerFrame16 = * + 682
L92FD_PlayerFrame17 = * + 715
L931E_PlayerFrame18 = * + 748
L9343_PlayerFrame19 = * + 785
L9368_PlayerFrame1A = * + 822
L9389_PlayerFrame1B = * + 855
L93AA_PlayerFrame1C = * + 888
L93CF_PlayerFrame1D = * + 925
L93F4_PlayerFrame1E = * + 962
L9416_PlayerFrame1F = * + 996
L9438_PlayerFrame20 = * + 1030
L9456_PlayerFrame21 = * + 1060
L9474_PlayerFrame22 = * + 1090
L9494_PlayerFrame23 = * + 1122
L94B4_PlayerFrame24 = * + 1154
L94D3_PlayerFrame25 = * + 1185
L94F2_PlayerFrame26 = * + 1216
L9519_PlayerFrame27 = * + 1255
L9540_PlayerFrame28 = * + 1294
L955F_PlayerFrame29 = * + 1325
L957E_JobErasePlayer = * + 1356
L95A3_JobTitleAttrs = * + 1393
L9703_JobFloorAttrs = * + 1745
L97C1_JobFloorScenery = * + 1935
L9839_JobFloorScenery1 = * + 2055
L98A2_JobFloorScenery2 = * + 2160
L990B_JobStairs = * + 2265
L9940_JobStairs1 = * + 2318
L9975_JobFloorRows = * + 2371
L99F4_JobSylviaAttrs = * + 2498
L9A28_JobHelpMe = * + 2550
L9A3C_JobSylvia = * + 2570
L9A46_JobHelpMeClear = * + 2580
L9A4F_JobCongratulations = * + 2589
L9A93_JobEndingText = * + 2657
L9AC4_JobTimeOver = * + 2706
L9ADB_JobPlayerFloor = * + 2729
L9AF1_JobReady = * + 2751
L9AFC_JobClearText = * + 2762
    .incbin "assets.bin", 409, 2775

; $9B09 pointers
L9B09_PlayerFrameSets:
L9B0A = * + 1
    .word L9B0F_PlayerFramesNormal       ; $9B09
    .word L9B19_PlayerFramesKick         ; $9B0B
    .word L9B1F_PlayerFramesPunch        ; $9B0D
L9B0F_PlayerFramesNormal:
    .word L9B25_PlayerFramesStand        ; $9B0F
    .word L9B3B_PlayerFramesCrouch       ; $9B11
    .word L9B41_PlayerFramesJump         ; $9B13
    .word L9B41_PlayerFramesJump         ; $9B15
    .word L9B59_PlayerFramesHit          ; $9B17
L9B19_PlayerFramesKick:
    .word L9B2F_PlayerFramesStandKick    ; $9B19
    .word L9B35_PlayerFramesCrouchKick   ; $9B1B
    .word L9B4D_PlayerFramesJumpKick     ; $9B1D
L9B1F_PlayerFramesPunch:
    .word L9B29_PlayerFramesStandPunch   ; $9B1F
    .word L9B3B_PlayerFramesCrouch       ; $9B21
    .word L9B4F_PlayerFramesJumpPunch    ; $9B23

; $9B25 data
L9B25_PlayerFramesStand:
L9B29_PlayerFramesStandPunch = * + 4
L9B2F_PlayerFramesStandKick = * + 10
L9B35_PlayerFramesCrouchKick = * + 16
L9B3B_PlayerFramesCrouch = * + 22
L9B41_PlayerFramesJump = * + 28
L9B4D_PlayerFramesJumpKick = * + 40
L9B4F_PlayerFramesJumpPunch = * + 42
L9B59_PlayerFramesHit = * + 52
L9B5D_BitMasks = * + 56
L9B5E_BitMask02 = * + 57
L9B5F_BitMask04 = * + 58
    .incbin "assets.bin", 3184, 60

; $9B61 pointers
L9B61_PlayerActionHandlers:
    .word LA86D_PlayerStand              ; $9B61
    .word LA86D_PlayerStand              ; $9B63
    .word LA8A9_PlayerJump               ; $9B65
    .word LA8A9_PlayerJump               ; $9B67
    .word LA8DC_PlayerHitRecover         ; $9B69

; $9B6B data
L9B6B_PlayerRestPose:
L9B6E_ScrollStopPageL = * + 3
L9B71_ScrollStopXL = * + 6
L9B74_ScrollStopPageR = * + 9
L9B77_ScrollStopXR = * + 12
L9B7A_PlayerEdgeLimit = * + 15
L9B7D_ScrollStep = * + 18
L9B82_JumpStepTime = * + 23
L9B8E_AttackPoseTime = * + 35
L9B93_GrabDrainTime = * + 40
L9B9C_JumpY = * + 49
L9BA7_EnemyStopDist = * + 60
    .incbin "assets.bin", 3244, 67

; $9BAE pointers
L9BAE_ObjectHandlers:
    .word LADFE_GripperHandler           ; $9BAE
    .word LADEA_SmallEnemyHandler        ; $9BB0
    .word LBDEB_KnifeThrowerHandler      ; $9BB2
    .word LCFA0_Boss1Handler             ; $9BB4
    .word LD03C_Boss2Handler             ; $9BB6
    .word LD0E6_Boss3Handler             ; $9BB8
    .word LD118_Boss4Handler             ; $9BBA
    .word LD2F8_Boss5Handler             ; $9BBC
    .word LD23F_Boss4DoubleHandler       ; $9BBE
    .word LAC29_PlayerObjHandler         ; $9BC0
    .word LAE7D_FlyerHandler             ; $9BC2
    .word LB01A_MissileBackHandler       ; $9BC4
    .word LB056_BurstObjHandler          ; $9BC6
    .word LB176_DragonBallHandler        ; $9BC8
    .word LB103_DragonHandler            ; $9BCA
    .word LB194_PotHandler               ; $9BCC
    .word LB1D6_SnakeHandler             ; $9BCE
    .word LB7FA_Boss4MissileHandler      ; $9BD0
L9BD2_ObjectAnimSets:
    .word L9BF8_AnimSetGripper           ; $9BD2
    .word L9C0C_AnimSetSmallEnemy        ; $9BD4
    .word L9C26_AnimSetKnifeThrower      ; $9BD6
    .word L9C36_AnimSetBoss1             ; $9BD8
    .word L9C4C_AnimSetBoss2             ; $9BDA
    .word L9C5A_AnimSetBoss3             ; $9BDC
    .word L9C70_AnimSetBoss4             ; $9BDE
    .word L9C80_AnimSetBoss5             ; $9BE0
    .word L9CAE_AnimSetBoss4Double       ; $9BE2
    .word L9CB8_AnimSetPlayer            ; $9BE4
    .word L9CC4_AnimSetFlyer             ; $9BE6
    .word L9CC4_AnimSetFlyer             ; $9BE8
    .word L9CC4_AnimSetFlyer             ; $9BEA
    .word L9CC6_AnimSetDragonBall        ; $9BEC
    .word L9CC8_AnimSetDragon            ; $9BEE
    .word L9CCA_AnimSetPot               ; $9BF0
    .word L9CCC_AnimSetSnake             ; $9BF2
    .word L9CD0_AnimSetBoss4Missile      ; $9BF4
    .word L9CD4_AnimSetSylvia            ; $9BF6
L9BF8_AnimSetGripper:
    .word L9FD9_GripperTiles             ; $9BF8
    .word L9FE8                          ; $9BFA
    .word L9FF7                          ; $9BFC
    .word LA006                          ; $9BFE
    .word LA015                          ; $9C00
    .word LA015                          ; $9C02
    .word LA024                          ; $9C04
    .word LA029                          ; $9C06
    .word LA038                          ; $9C08
    .word LA0F7_MetaKnifeThrower_7       ; $9C0A
L9C0C_AnimSetSmallEnemy:
    .word LA03D_MetaSmallEnemy_0         ; $9C0C
    .word LA049_MetaSmallEnemy_1         ; $9C0E
    .word LA03D_MetaSmallEnemy_0         ; $9C10
    .word LA049_MetaSmallEnemy_1         ; $9C12
    .word LA051_MetaSmallEnemy_4         ; $9C14
    .word LA051_MetaSmallEnemy_4         ; $9C16
    .word LA051_MetaSmallEnemy_4         ; $9C18
    .word LA051_MetaSmallEnemy_4         ; $9C1A
    .word LA051_MetaSmallEnemy_4         ; $9C1C
    .word LA05C_MetaSmallEnemy_9         ; $9C1E
    .word LA067_MetaSmallEnemy_10        ; $9C20
    .word LA072_MetaSmallEnemy_11        ; $9C22
    .word LA07D_MetaSmallEnemy_12        ; $9C24
L9C26_AnimSetKnifeThrower:
    .word LA089_MetaKnifeThrower_0       ; $9C26
    .word LA09A_MetaKnifeThrower_1       ; $9C28
    .word LA09A_MetaKnifeThrower_1       ; $9C2A
    .word LA0AB_MetaKnifeThrower_3       ; $9C2C
    .word LA0BD_MetaKnifeThrower_4       ; $9C2E
    .word LA0D0_MetaKnifeThrower_5       ; $9C30
    .word LA0E4_MetaKnifeThrower_6       ; $9C32
    .word LA0F7_MetaKnifeThrower_7       ; $9C34
L9C36_AnimSetBoss1:
    .word L9CD8_MetaBoss1_0              ; $9C36
    .word L9CE9_MetaBoss1_1              ; $9C38
    .word L9CFA_MetaBoss1_2              ; $9C3A
    .word L9D0F_MetaBoss1_3              ; $9C3C
    .word L9CFA_MetaBoss1_2              ; $9C3E
    .word L9CFA_MetaBoss1_2              ; $9C40
    .word L9D26_MetaBoss1_6              ; $9C42
    .word L9D3D_MetaBoss1_7              ; $9C44
    .word L9D26_MetaBoss1_6              ; $9C46
    .word L9D26_MetaBoss1_6              ; $9C48
    .word LA0F7_MetaKnifeThrower_7       ; $9C4A
L9C4C_AnimSetBoss2:
    .word L9D55_MetaBoss2_0              ; $9C4C
    .word L9D67_MetaBoss2_1              ; $9C4E
    .word L9D55_MetaBoss2_0              ; $9C50
    .word LA0BD_MetaKnifeThrower_4       ; $9C52
    .word L9D79_MetaBoss2_4              ; $9C54
    .word LA0E4_MetaKnifeThrower_6       ; $9C56
    .word LA0F7_MetaKnifeThrower_7       ; $9C58
L9C5A_AnimSetBoss3:
    .word L9D8D_MetaBoss3_0              ; $9C5A
    .word L9D9F_MetaBoss3_1              ; $9C5C
    .word L9DB1_MetaBoss3_2              ; $9C5E
    .word L9DC3_MetaBoss3_3              ; $9C60
    .word L9DB1_MetaBoss3_2              ; $9C62
    .word L9DB1_MetaBoss3_2              ; $9C64
    .word L9DDB_MetaBoss3_6              ; $9C66
    .word L9DEC_MetaBoss3_7              ; $9C68
    .word L9DDB_MetaBoss3_6              ; $9C6A
    .word L9DDB_MetaBoss3_6              ; $9C6C
    .word L9E04_MetaBoss3_10             ; $9C6E
L9C70_AnimSetBoss4:
    .word L9E19_MetaBoss4_0              ; $9C70
    .word L9E29_MetaBoss4_1              ; $9C72
    .word L9E3A_MetaBoss4_2              ; $9C74
    .word L9E4B_MetaBoss4_3              ; $9C76
    .word L9E5D_MetaBoss4_4              ; $9C78
    .word L9E70_MetaBoss4_5              ; $9C7A
    .word L9E7D_MetaBoss4_6              ; $9C7C
    .word LA119_MetaBoss4_7              ; $9C7E
L9C80_AnimSetBoss5:
    .word L9E8A_MetaBoss5_0              ; $9C80
    .word L9E9B_MetaBoss5_1              ; $9C82
    .word L9EAC_MetaBoss5_2              ; $9C84
    .word L9EC0_MetaBoss5_3              ; $9C86
    .word L9ED4_MetaBoss5_4              ; $9C88
    .word L9F0A_MetaBoss5_5              ; $9C8A
    .word L9EE5_MetaBoss5_6              ; $9C8C
    .word L9EF5_MetaBoss5_7              ; $9C8E
    .word L9EE5_MetaBoss5_6              ; $9C90
    .word L9F0A_MetaBoss5_5              ; $9C92
    .word L9F0A_MetaBoss5_5              ; $9C94
    .word L9F1B_MetaBoss5_11             ; $9C96
    .word L9F0A_MetaBoss5_5              ; $9C98
    .word L9F2F_MetaBoss5_13             ; $9C9A
    .word L9F54_MetaBoss5_14             ; $9C9C
    .word L9F3E_MetaBoss5_15             ; $9C9E
    .word L9F54_MetaBoss5_14             ; $9CA0
    .word L9F63_MetaBoss5_17             ; $9CA2
    .word L9F63_MetaBoss5_17             ; $9CA4
    .word L9F74_MetaBoss5_19             ; $9CA6
    .word L9F63_MetaBoss5_17             ; $9CA8
    .word L9F87_MetaBoss5_21             ; $9CAA
    .word LA108_MetaBoss5_22             ; $9CAC
L9CAE_AnimSetBoss4Double:
    .word L9E19_MetaBoss4_0              ; $9CAE
    .word L9E29_MetaBoss4_1              ; $9CB0
    .word L9E3A_MetaBoss4_2              ; $9CB2
    .word L9E4B_MetaBoss4_3              ; $9CB4
    .word L9E5D_MetaBoss4_4              ; $9CB6
L9CB8_AnimSetPlayer:
    .word L9E8A_MetaBoss5_0              ; $9CB8
    .word L9E9B_MetaBoss5_1              ; $9CBA
    .word L9F97_MetaPlayer_2             ; $9CBC
    .word L9F97_MetaPlayer_2             ; $9CBE
    .word LA108_MetaBoss5_22             ; $9CC0
    .word L9FA7_MetaPlayer_5             ; $9CC2
L9CC4_AnimSetFlyer:
    .word LA1D8_MetaFlyerDragonBallAndDragon ; $9CC4
L9CC6_AnimSetDragonBall:
    .word LA1D8_MetaFlyerDragonBallAndDragon ; $9CC6
L9CC8_AnimSetDragon:
    .word LA1D8_MetaFlyerDragonBallAndDragon ; $9CC8
L9CCA_AnimSetPot:
    .word LA1EA_MetaPotAndSnake          ; $9CCA
L9CCC_AnimSetSnake:
    .word LA1EA_MetaPotAndSnake          ; $9CCC
    .word LA1F4_MetaSnake_1              ; $9CCE
L9CD0_AnimSetBoss4Missile:
    .word LA1FE_MetaMissile_0            ; $9CD0
    .word LA204_MetaMissile_1            ; $9CD2
L9CD4_AnimSetSylvia:
    .word L9FB7_MetaSylvia_0             ; $9CD4
    .word L9FC6_MetaSylvia_1             ; $9CD6

; $9CD8 data
L9CD8_MetaBoss1_0:
L9CE9_MetaBoss1_1 = * + 17
L9CFA_MetaBoss1_2 = * + 34
L9D0F_MetaBoss1_3 = * + 55
L9D26_MetaBoss1_6 = * + 78
L9D3D_MetaBoss1_7 = * + 101
L9D55_MetaBoss2_0 = * + 125
L9D67_MetaBoss2_1 = * + 143
L9D79_MetaBoss2_4 = * + 161
L9D8D_MetaBoss3_0 = * + 181
L9D9F_MetaBoss3_1 = * + 199
L9DB1_MetaBoss3_2 = * + 217
L9DC3_MetaBoss3_3 = * + 235
L9DDB_MetaBoss3_6 = * + 259
L9DEC_MetaBoss3_7 = * + 276
L9E04_MetaBoss3_10 = * + 300
L9E19_MetaBoss4_0 = * + 321
L9E29_MetaBoss4_1 = * + 337
L9E3A_MetaBoss4_2 = * + 354
L9E4B_MetaBoss4_3 = * + 371
L9E5D_MetaBoss4_4 = * + 389
L9E70_MetaBoss4_5 = * + 408
L9E7D_MetaBoss4_6 = * + 421
L9E8A_MetaBoss5_0 = * + 434
L9E9B_MetaBoss5_1 = * + 451
L9EAC_MetaBoss5_2 = * + 468
L9EC0_MetaBoss5_3 = * + 488
L9ED4_MetaBoss5_4 = * + 508
L9EE5_MetaBoss5_6 = * + 525
L9EF5_MetaBoss5_7 = * + 541
L9F0A_MetaBoss5_5 = * + 562
L9F1B_MetaBoss5_11 = * + 579
L9F2F_MetaBoss5_13 = * + 599
L9F3E_MetaBoss5_15 = * + 614
L9F54_MetaBoss5_14 = * + 636
L9F63_MetaBoss5_17 = * + 651
L9F74_MetaBoss5_19 = * + 668
L9F87_MetaBoss5_21 = * + 687
L9F97_MetaPlayer_2 = * + 703
L9FA7_MetaPlayer_5 = * + 719
L9FB7_MetaSylvia_0 = * + 735
L9FC6_MetaSylvia_1 = * + 750
L9FD0_GripperPoseTiles = * + 760
L9FD9_GripperTiles = * + 769
L9FE8 = * + 784
L9FF7 = * + 799
LA006 = * + 814
LA015 = * + 829
LA024 = * + 844
LA029 = * + 849
LA038 = * + 864
LA03D_MetaSmallEnemy_0 = * + 869
LA049_MetaSmallEnemy_1 = * + 881
LA051_MetaSmallEnemy_4 = * + 889
LA05C_MetaSmallEnemy_9 = * + 900
LA067_MetaSmallEnemy_10 = * + 911
LA072_MetaSmallEnemy_11 = * + 922
LA07D_MetaSmallEnemy_12 = * + 933
LA089_MetaKnifeThrower_0 = * + 945
LA09A_MetaKnifeThrower_1 = * + 962
LA0AB_MetaKnifeThrower_3 = * + 979
LA0BD_MetaKnifeThrower_4 = * + 997
LA0D0_MetaKnifeThrower_5 = * + 1016
LA0E4_MetaKnifeThrower_6 = * + 1036
LA0F7_MetaKnifeThrower_7 = * + 1055
LA108_MetaBoss5_22 = * + 1072
LA119_MetaBoss4_7 = * + 1089
LA126_ObjDownPose = * + 1102
LA130_ObjSprAttr = * + 1112
LA143_GrabOffsetX = * + 1131
LA14B_GripperGrabDX = * + 1139
LA14D_GripperGrabDX2 = * + 1141
LA14F_ObjSprOffsetX = * + 1143
    .incbin "assets.bin", 3311, 1162

; $A162 pointers
LA162_FlyerStateHandlers:
    .word LAEA1_FlyerStateWait           ; $A162
    .word LAED2_FlyerStateMove           ; $A164
    .word LAED2_FlyerStateMove           ; $A166
    .word LAED2_FlyerStateMove           ; $A168
    .word LAFC0_FlyerStateDec            ; $A16A
    .word LAFB3_FlyerStateInc            ; $A16C
    .word LAFFE_FlyerStateHover          ; $A16E

; $A170 data
LA170_EnemyAltChance:
LA180_Floor2ObjDelay = * + 16
LA184_Floor2ObjTypes = * + 20
LA199_Floor2DropXRight = * + 41
LA1A1_Floor2DropXLeft = * + 49
LA1A9_Floor2DropXWalk = * + 57
LA1B9_FlyerDiveLimit = * + 73
LA1BC_FlyerSpeed = * + 76
LA1C3_FlyerWaveA = * + 83
LA1CA_FlyerWaveB = * + 90
LA1D1_DragonStepCount = * + 97
LA1D8_MetaFlyerDragonBallAndDragon = * + 104
LA1EA_MetaPotAndSnake = * + 122
LA1F4_MetaSnake_1 = * + 132
LA1FE_MetaMissile_0 = * + 142
LA204_MetaMissile_1 = * + 148
LA20A_DragonBreathTiles = * + 154
LA212_DragonBreathDXLeft = * + 162
LA217_DragonBreathDXRight = * + 167
LA21C_DragonBreathTileL = * + 172
LA221_DragonBreathTileR = * + 177
LA226_DragonStepTime = * + 182
LA22D_SmokeColumns = * + 189
LA22E_SmokeTiles = * + 190
LA24F_SmokeRec2 = * + 223
LA256_SmokeY2 = * + 230
LA25D_SmokeRec5 = * + 237
LA264_SmokeRec6 = * + 244
LA26A_SmokeY5 = * + 250
LA271_SmokeY6 = * + 257
LA277_FragmentStepFrac = * + 263
LA27E_FragmentStep = * + 270
LA288_MissileFallDY = * + 280
LA28B_FragmentVelA = * + 283
LA28E_FragmentVelB = * + 286
LA296_SpawnOffsetX = * + 294
LA298_SpawnRightEndPage = * + 296
LA29A_SpawnRightEndX = * + 298
LA29C_SpawnLeftStartPage = * + 300
LA29E_SpawnLeftStartX = * + 302
LA2A0_GroupDelays = * + 304
LA2B4_SpawnDelays = * + 324
LA2D4_SpawnSides = * + 356
    .incbin "assets.bin", 4473, 380

; $A2EC split
LA2EC_SpawnTablesLo:
    .lobytes LA2F6_SpawnFloor1           ; $A2EC
    .lobytes LA340_SpawnFloor2           ; $A2ED
    .lobytes LA38A_SpawnFloor3           ; $A2EE
    .lobytes LA3D4_SpawnFloor4           ; $A2EF
    .lobytes LA41E_SpawnFloor5           ; $A2F0
LA2F1_SpawnTablesHi:
    .hibytes LA2F6_SpawnFloor1           ; $A2F1
    .hibytes LA340_SpawnFloor2           ; $A2F2
    .hibytes LA38A_SpawnFloor3           ; $A2F3
    .hibytes LA3D4_SpawnFloor4           ; $A2F4
    .hibytes LA41E_SpawnFloor5           ; $A2F5

; $A2F6 data
LA2F6_SpawnFloor1:
LA340_SpawnFloor2 = * + 74
LA38A_SpawnFloor3 = * + 148
LA3D4_SpawnFloor4 = * + 222
LA41E_SpawnFloor5 = * + 296
LA468_PlaqueNumeralTop = * + 370
LA469_PlaqueNumeralBottom = * + 371
LA476_PlaqueSidesTop = * + 384
LA47C_PlaqueSidesBottom = * + 390
    .incbin "assets.bin", 4853, 396

; $A482 code
LA482_UpdatePlayer:
    ; @A482 Skip input during recovery, a pending hit or an action lock, and when the health byte is negative.
    LDA L0069_playerAction               ; $A482
    AND #$08                             ; $A484
    ORA L0023_actionLockTimer            ; $A486
    ORA a:L0496_playerHit                ; $A488
    BNE LA4CC                            ; $A48B
    LDA a:L04A6_playerHealth             ; $A48D
    BMI LA4CC                            ; $A490
    LDA L0069_playerAction               ; $A492
    CMP #$0F                             ; $A494
    BCC LA49B                            ; $A496
    JMP a:LA544_PlayerFaceInput          ; $A498
LA49B:
    AND #$04                             ; $A49B
    BNE LA4CD                            ; $A49D
    LDA L007D_boss4Trick                 ; $A49F
    BNE LA4A6                            ; $A4A1
    JSR a:LA5C0_ShakeOffGrabbers         ; $A4A3
LA4A6:
    JSR a:LA4E6_CheckPlayerJump          ; $A4A6
    BNE LA4CC                            ; $A4A9
    JSR a:LA568_CheckPlayerAttack        ; $A4AB
    BCC LA4B3                            ; $A4AE
    JMP a:LA8D7_StopPlayerWalk           ; $A4B0
LA4B3:
    LDA L0069_playerAction               ; $A4B3
    LSR a                                ; $A4B5
    ORA a:L0373_grabbers                 ; $A4B6
    ORA a:L0374                          ; $A4B9
    ORA L007D_boss4Trick                 ; $A4BC
    BNE LA4CC                            ; $A4BE
    ; @A4C0 Save the horizontal input for the next walk check. If both directions are held, Right wins.
    LDA L006A_playerInput                ; $A4C0
    AND #$03                             ; $A4C2
    CMP #$03                             ; $A4C4
    BNE LA4CA                            ; $A4C6
    LDA #$01                             ; $A4C8
LA4CA:
    STA L0067_playerWalk                 ; $A4CA
LA4CC:
    RTS                                  ; $A4CC
LA4CD:
    ; @A4CD Only jump steps 4 and 5 test for an air strike. Other steps copy the held buttons into the latch.
    LDA L0068_playerPose                 ; $A4CD
    CMP #$04                             ; $A4CF
    BCC LA4DC                            ; $A4D1
    CMP #$06                             ; $A4D3
    BCS LA4DC                            ; $A4D5
    LDA #$05                             ; $A4D7
    JMP a:LA56A_CheckAttackButtons       ; $A4D9
LA4DC:
    LDX L0055_currentPlayer              ; $A4DC
    LDA L006A_playerInput                ; $A4DE
    AND #$C0                             ; $A4E0
    STA a:L036B_attackLatch,x            ; $A4E2
    RTS                                  ; $A4E5
LA4E6_CheckPlayerJump:
    ; @A4E6 A fresh Up press can launch a jump unless a grab or the Wizard trick blocks it.
    LDY a:L036A_lastUpButton             ; $A4E6
    LDA L006A_playerInput                ; $A4E9
    AND #$08                             ; $A4EB
    STA a:L036A_lastUpButton             ; $A4ED
    BEQ LA519_CheckJumpAction            ; $A4F0
    TYA                                  ; $A4F2
    ORA a:L0373_grabbers                 ; $A4F3
    ORA a:L0374                          ; $A4F6
    ORA L007D_boss4Trick                 ; $A4F9
    BNE LA519_CheckJumpAction            ; $A4FB
    STA L0021_timersFast                 ; $A4FD
    ; @A4FF If the walk request is idle, a jump can reuse the last direction while the carry timer is live.
    LDA L0067_playerWalk                 ; $A4FF
    BNE LA50B                            ; $A501
    LDA L0024_walkCarryTimer             ; $A503
    BEQ LA50B                            ; $A505
    LDA L0072_lastWalk                   ; $A507
    STA L0067_playerWalk                 ; $A509
LA50B:
    LDA L0069_playerAction               ; $A50B
    AND #$01                             ; $A50D
    ORA #$04                             ; $A50F
    STA L0069_playerAction               ; $A511
    LDA #$0A                             ; $A513
LA515_SetPlayerPoseSec:
    ; @A515 Store the starting animation step and set carry to signal an accepted jump or strike.
    STA L0068_playerPose                 ; $A515
    SEC                                  ; $A517
    RTS                                  ; $A518
LA519_CheckJumpAction:
    ; @A519 Outside a crouching attack, update the crouch bit from Down and report changed bits in A.
    LDA L0069_playerAction               ; $A519
    CMP #$0F                             ; $A51B
    BCC LA527                            ; $A51D
    BIT a:L9B5E_BitMask02                ; $A51F
    BEQ LA527                            ; $A522
    LDA #$00                             ; $A524
    RTS                                  ; $A526
LA527:
    TAY                                  ; $A527
    AND #$FD                             ; $A528
    STA L0069_playerAction               ; $A52A
    LDA L006A_playerInput                ; $A52C
    AND #$04                             ; $A52E
    BEQ LA53B                            ; $A530
    JSR a:LA8D7_StopPlayerWalk           ; $A532
    STA L0021_timersFast                 ; $A535
    STA L0068_playerPose                 ; $A537
    LDA #$02                             ; $A539
LA53B:
    ORA L0069_playerAction               ; $A53B
    STA L0069_playerAction               ; $A53D
    TYA                                  ; $A53F
    EOR L0069_playerAction               ; $A540
LA542_ReturnClc:
    ; @A542 Clear carry without changing the zero flag used by the caller to detect a change of stance.
    CLC                                  ; $A542
    RTS                                  ; $A543
LA544_PlayerFaceInput:
    ; @A544 A ground attack can repeat at step 0 only if the held buttons match the current attack.
    AND #$04                             ; $A544
    BNE LA542_ReturnClc                  ; $A546
    JSR a:LA655_SetPlayerFacing          ; $A548
    LDA L0068_playerPose                 ; $A54B
    BNE LA542_ReturnClc                  ; $A54D
    JSR a:LA4E6_CheckPlayerJump          ; $A54F
    BNE LA542_ReturnClc                  ; $A552
    LDA L006A_playerInput                ; $A554
    AND #$C0                             ; $A556
    LSR a                                ; $A558
    LSR a                                ; $A559
    STA L0000                            ; $A55A
    LDA L0069_playerAction               ; $A55C
    AND #$30                             ; $A55E
    EOR L0000                            ; $A560
    BNE LA542_ReturnClc                  ; $A562
    LDA #$02                             ; $A564
    BNE LA56A_CheckAttackButtons         ; $A566
LA568_CheckPlayerAttack:
    ; @A568 Start a new ground strike at step 3. The repeat path enters below with step 2.
    LDA #$03                             ; $A568
LA56A_CheckAttackButtons:
    ; @A56A Save the proposed step. A grab or Wizard trick latches the held attack buttons without striking.
    STA L0001                            ; $A56A
    LDX L0055_currentPlayer              ; $A56C
    LDA L006A_playerInput                ; $A56E
    AND #$C0                             ; $A570
    STA L0002                            ; $A572
    BEQ LA542_ReturnClc                  ; $A574
    LDA a:L0373_grabbers                 ; $A576
    ORA a:L0374                          ; $A579
    ORA L007D_boss4Trick                 ; $A57C
    BEQ LA587                            ; $A57E
    LDA L0002                            ; $A580
    STA a:L036B_attackLatch,x            ; $A582
    BNE LA542_ReturnClc                  ; $A585
LA587:
    ; @A587 Keep pressed bits absent from the port latch. A release can clear a bit even when the handler is skipped.
    LDA L0002                            ; $A587
    EOR a:L036B_attackLatch,x            ; $A589
    AND L0002                            ; $A58C
    BEQ LA542_ReturnClc                  ; $A58E
    PHA                                  ; $A590
    ORA a:L036B_attackLatch,x            ; $A591
    STA a:L036B_attackLatch,x            ; $A594
    PLA                                  ; $A597
    LSR a                                ; $A598
    LSR a                                ; $A599
    ; @A59A When both attack buttons are fresh, latch both but select the B kick.
    CMP #$30                             ; $A59A
    BNE LA5A0                            ; $A59C
    LDA #$10                             ; $A59E
LA5A0:
    ORA L0069_playerAction               ; $A5A0
    STA L0069_playerAction               ; $A5A2
    AND #$10                             ; $A5A4
    BEQ LA5B3                            ; $A5A6
    LDY #$02                             ; $A5A8
    LDA L0069_playerAction               ; $A5AA
    AND #$04                             ; $A5AC
    BEQ LA5B5                            ; $A5AE
    DEY                                  ; $A5B0
    BNE LA5B5                            ; $A5B1
LA5B3:
    LDY #$20                             ; $A5B3
LA5B5:
    STY L00FD_dmcSfxQueue                ; $A5B5
    LDA #$00                             ; $A5B7
    STA L0021_timersFast                 ; $A5B9
    LDA L0001                            ; $A5BB
    JMP a:LA515_SetPlayerPoseSec         ; $A5BD
LA5C0_ShakeOffGrabbers:
    ; @A5C0 While grabbed, count changes to nonzero input. Ignore Select and Start. Check for escape at count 4.
    LDA a:L0373_grabbers                 ; $A5C0
    ORA a:L0374                          ; $A5C3
    BNE LA5CB                            ; $A5C6
    JMP a:LA64D                          ; $A5C8
LA5CB:
    INC a:L0377_grabTimer                ; $A5CB
    BMI LA64D                            ; $A5CE
    LDA a:L03AC_shakeLastInput           ; $A5D0
    STA L0006                            ; $A5D3
    LDA L006A_playerInput                ; $A5D5
    AND #$CF                             ; $A5D7
    STA a:L03AC_shakeLastInput           ; $A5D9
    BEQ LA655_SetPlayerFacing            ; $A5DC
    CMP L0006                            ; $A5DE
    BEQ LA655_SetPlayerFacing            ; $A5E0
    INC a:L0378_shakeOffCount            ; $A5E2
    LDA a:L0378_shakeOffCount            ; $A5E5
    CMP #$04                             ; $A5E8
    BCC LA655_SetPlayerFacing            ; $A5EA
    LDX #$01                             ; $A5EC
    LDA a:L0377_grabTimer                ; $A5EE
    CMP #$48                             ; $A5F1
    BCS LA64D                            ; $A5F3
    INX                                  ; $A5F5
    CMP #$30                             ; $A5F6
    BCS LA600                            ; $A5F8
    INX                                  ; $A5FA
    CMP #$20                             ; $A5FB
    BCS LA600                            ; $A5FD
    INX                                  ; $A5FF
LA600:
    STX L0001                            ; $A600
    LDX #$01                             ; $A602
LA604:
    STX L0000                            ; $A604
    LDY L0001                            ; $A606
LA608:
    STY L0002                            ; $A608
    LDA a:L0373_grabbers,x               ; $A60A
    BEQ LA644                            ; $A60D
    DEC a:L0373_grabbers,x               ; $A60F
    LDA a:L0375_grabberSlots,x           ; $A612
    AND #$03                             ; $A615
    LSR a:L0375_grabberSlots,x           ; $A617
    LSR a:L0375_grabberSlots,x           ; $A61A
    TAX                                  ; $A61D
    DEC a:L04A0_objHealth,x              ; $A61E
    LDA #$04                             ; $A621
    STA L00B7_objPose,x                  ; $A623
    LDA L008E_objX,x                     ; $A625
    CMP L0094                            ; $A627
    BCS LA630                            ; $A629
    LDA #$01                             ; $A62B
    STA a:L04A8_objHitFacing,x           ; $A62D
LA630:
    LDX L0000                            ; $A630
    LDY L0002                            ; $A632
    DEY                                  ; $A634
    BPL LA608                            ; $A635
    LDA a:L0373_grabbers,x               ; $A637
    BEQ LA644                            ; $A63A
    LDA a:L0375_grabberSlots,x           ; $A63C
    AND #$03                             ; $A63F
    TAX                                  ; $A641
    DEC L00B7_objPose,x                  ; $A642
LA644:
    LDX L0000                            ; $A644
    DEX                                  ; $A646
    BPL LA604                            ; $A647
    LDA #$02                             ; $A649
    BNE LA652                            ; $A64B
LA64D:
    LDA #$00                             ; $A64D
    STA a:L0377_grabTimer                ; $A64F
LA652:
    STA a:L0378_shakeOffCount            ; $A652
LA655_SetPlayerFacing:
    ; @A655 Right takes priority over Left. Near a boss the game can refuse a turn away from the stairs.
    LDY #$01                             ; $A655
    LDA L006A_playerInput                ; $A657
    LSR a                                ; $A659
    BCS LA660                            ; $A65A
    DEY                                  ; $A65C
    LSR a                                ; $A65D
    BCC LA695                            ; $A65E
LA660:
    STY L0000                            ; $A660
    CPY a:L0372_floorGoesRight           ; $A662
    BEQ LA68D                            ; $A665
    LDA L007E_bossActive                 ; $A667
    BEQ LA68D                            ; $A669
    LDX L00A4                            ; $A66B
    DEX                                  ; $A66D
    BNE LA68D                            ; $A66E
    LDA L0093                            ; $A670
    SEC                                  ; $A672
    SBC L0094                            ; $A673
    BCS LA67B                            ; $A675
    EOR #$FF                             ; $A677
    ADC #$01                             ; $A679
LA67B:
    CMP #$30                             ; $A67B
    BCS LA68D                            ; $A67D
    LDA L005F_floor                      ; $A67F
    CMP #$04                             ; $A681
    BEQ LA695                            ; $A683
    LDA a:L037C_liveEnemies              ; $A685
    ORA a:L039B_boss4DoubleOn            ; $A688
    BEQ LA695                            ; $A68B
LA68D:
    LDA L0069_playerAction               ; $A68D
    AND #$FE                             ; $A68F
    ORA L0000                            ; $A691
    STA L0069_playerAction               ; $A693
LA695:
    RTS                                  ; $A695
LA696_UpdateFloorScroll:
    ; @A696 Use the saved walk direction. If moving, check enemy kinds 2 through 8 from slot 5 down to slot 0.
    LDY L0067_playerWalk                 ; $A696
    BNE LA69D                            ; $A698
    JMP a:LA734                          ; $A69A
LA69D:
    LDX #$05                             ; $A69D
LA69F:
    LDA L0087_objType,x                  ; $A69F
    CMP #$02                             ; $A6A1
    BCC LA6CE                            ; $A6A3
    CMP #$09                             ; $A6A5
    BCS LA6CE                            ; $A6A7
    TAY                                  ; $A6A9
    DEY                                  ; $A6AA
    DEY                                  ; $A6AB
    LDA a:L04EA_objLeftOfPlayer,x        ; $A6AC
    LSR a                                ; $A6AF
    LDA L0067_playerWalk                 ; $A6B0
    BCS LA6BA                            ; $A6B2
    CMP #$02                             ; $A6B4
    BEQ LA6CE                            ; $A6B6
    BNE LA6BE                            ; $A6B8
LA6BA:
    CMP #$01                             ; $A6BA
    BEQ LA6CE                            ; $A6BC
LA6BE:
    LDA a:L04E3_objDistanceHi,x          ; $A6BE
    BNE LA6CE                            ; $A6C1
    LDA a:L04DC_objDistance,x            ; $A6C3
    ; @A6C6 At a gap of 18 px ahead, Mr. X blocks the step. The Giant lets the scan continue.
    CMP a:L9BA7_EnemyStopDist,y          ; $A6C6
    BCS LA6CE                            ; $A6C9
    JMP a:LA76B                          ; $A6CB
LA6CE:
    DEX                                  ; $A6CE
    BPL LA69F                            ; $A6CF
    ; @A6D1 Request 1 px plus 1 px on carry from adding $20 to the fraction. A blocked walk skips the addition.
    LDX #$01                             ; $A6D1
    LDA a:L049E                          ; $A6D3
    CLC                                  ; $A6D6
    ADC #$20                             ; $A6D7
    STA a:L049E                          ; $A6D9
    BCC LA6DF                            ; $A6DC
    INX                                  ; $A6DE
LA6DF:
    STX L0000                            ; $A6DF
    STX L0002                            ; $A6E1
    LDY L0067_playerWalk                 ; $A6E3
    TYA                                  ; $A6E5
    EOR #$03                             ; $A6E6
    TAX                                  ; $A6E8
    LDA #$00                             ; $A6E9
    STA L0005                            ; $A6EB
    STA L0006                            ; $A6ED
LA6EF:
    ; @A6EF Check each requested pixel separately. From x = 81 px, a 2 px walk left can reach the stairs and enter.
    JSR a:LA797_CheckFloorEnd            ; $A6EF
    DEC L0000                            ; $A6F2
    BNE LA6EF                            ; $A6F4
    ; @A6F6 Only a nonzero edge signal pointing toward the stairs advances the mode. This test reads no boss flag.
    LDA L0005                            ; $A6F6
    BEQ LA716                            ; $A6F8
    LSR a                                ; $A6FA
    CMP a:L0372_floorGoesRight           ; $A6FB
    BNE LA716                            ; $A6FE
    LDA #$00                             ; $A700
    STA L0067_playerWalk                 ; $A702
    STA L0080_objState                   ; $A704
    INC L0051_gameMode                   ; $A706
    LDA #$05                             ; $A708
    STA L0038_sceneTimer                 ; $A70A
    LDA a:L048E_hurryOn                  ; $A70C
    BEQ LA715                            ; $A70F
    LDA #$04                             ; $A711
    STA L00FE_sq2SfxQueue                ; $A713
LA715:
    RTS                                  ; $A715
LA716:
    LDA L0006                            ; $A716
    CLC                                  ; $A718
    ADC L0073_spawnStepFine              ; $A719
    BPL LA724                            ; $A71B
    LDA #$17                             ; $A71D
    DEC L0074_spawnStep                  ; $A71F
    JMP a:LA72C                          ; $A721
LA724:
    CMP #$18                             ; $A724
    BCC LA732                            ; $A726
    SBC #$18                             ; $A728
    INC L0074_spawnStep                  ; $A72A
LA72C:
    PHA                                  ; $A72C
    LDA #$1A                             ; $A72D
    STA L003B_scrollActiveTimer          ; $A72F
    PLA                                  ; $A731
LA732:
    STA L0073_spawnStepFine              ; $A732
LA734:
    LDA L0065_scrollPage                 ; $A734
    AND #$01                             ; $A736
    STA L0061_scrollNametable            ; $A738
    LDA L005F_floor                      ; $A73A
    CMP #$04                             ; $A73C
    BNE LA76B                            ; $A73E
    LDA a:L04A5_bossHealth               ; $A740
    BMI LA75F                            ; $A743
    LDA L0065_scrollPage                 ; $A745
    BEQ LA753                            ; $A747
    CMP #$02                             ; $A749
    BCS LA75F                            ; $A74B
    LDA L0012_scrollX                    ; $A74D
    CMP #$10                             ; $A74F
    BCS LA75F                            ; $A751
LA753:
    LDA L0063_ppuCtrlExtra               ; $A753
    BNE LA75B                            ; $A755
    LDA #$20                             ; $A757
    STA L0052_ppuJob                     ; $A759
LA75B:
    LDA #$08                             ; $A75B
    BNE LA769                            ; $A75D
LA75F:
    LDA L0063_ppuCtrlExtra               ; $A75F
    BEQ LA76B                            ; $A761
    LDA #$05                             ; $A763
    STA L0052_ppuJob                     ; $A765
    LDA #$00                             ; $A767
LA769:
    STA L0063_ppuCtrlExtra               ; $A769
LA76B:
    LDA L002A_scrollTimer                ; $A76B
    BNE LA796                            ; $A76D
    LDA a:L0373_grabbers                 ; $A76F
    CLC                                  ; $A772
    ADC a:L0374                          ; $A773
    STA L0000                            ; $A776
    BEQ LA796                            ; $A778
    LDA L006B_hardRules                  ; $A77A
    BNE LA785                            ; $A77C
    LDA L0000                            ; $A77E
    CLC                                  ; $A780
    ADC #$04                             ; $A781
    STA L0000                            ; $A783
LA785:
    LDY L0000                            ; $A785
    LDA a:L9B93_GrabDrainTime,y          ; $A787
    STA L002A_scrollTimer                ; $A78A
    LDA #$01                             ; $A78C
    STA a:L037A_hitDamage                ; $A78E
    LDX #$06                             ; $A791
    JMP a:LC462_DamageObject             ; $A793
LA796:
    RTS                                  ; $A796
LA797_CheckFloorEnd:
    ; @A797 Scroll while centered unless the camera has reached the limit for this floor and walk direction.
    LDA L0064_playerEdgeX                ; $A797
    BNE LA7D9_ScrollCheckBossArea        ; $A799
    LDA a:L0372_floorGoesRight           ; $A79B
    BNE LA7B0                            ; $A79E
    LDA a:L9B6E_ScrollStopPageL,y        ; $A7A0
    CMP L0065_scrollPage                 ; $A7A3
    BNE LA7BE_ScrollFloor                ; $A7A5
    LDA L0012_scrollX                    ; $A7A7
    CMP a:L9B71_ScrollStopXL,y           ; $A7A9
    BNE LA7BE_ScrollFloor                ; $A7AC
    BEQ LA7D9_ScrollCheckBossArea        ; $A7AE
LA7B0:
    LDA a:L9B74_ScrollStopPageR,y        ; $A7B0
    CMP L0065_scrollPage                 ; $A7B3
    BNE LA7BE_ScrollFloor                ; $A7B5
    LDA L0012_scrollX                    ; $A7B7
    CMP a:L9B77_ScrollStopXR,y           ; $A7B9
    BEQ LA7D9_ScrollCheckBossArea        ; $A7BC
LA7BE_ScrollFloor:
    ; @A7BE During play, scroll by 1 px and accumulate the opposite displacement for objects on screen.
    LDA a:L9B7D_ScrollStep,x             ; $A7BE
    CLC                                  ; $A7C1
    ADC L0066_scrollMoved                ; $A7C2
    STA L0066_scrollMoved                ; $A7C4
    LDA a:L9B7D_ScrollStep,y             ; $A7C6
    BPL LA7CD                            ; $A7C9
    DEC L0065_scrollPage                 ; $A7CB
LA7CD:
    CLC                                  ; $A7CD
    ADC L0012_scrollX                    ; $A7CE
    STA L0012_scrollX                    ; $A7D0
    BCC LA7D6                            ; $A7D2
    INC L0065_scrollPage                 ; $A7D4
LA7D6:
    JMP a:LA805_AddScrollStep            ; $A7D6
LA7D9_ScrollCheckBossArea:
    ; @A7D9 With no active boss, compare the scroll page group with the floor direction before testing the edge.
    LDA L007E_bossActive                 ; $A7D9
    BNE LA7E9                            ; $A7DB
    LDA L0065_scrollPage                 ; $A7DD
    LSR a                                ; $A7DF
    LSR a                                ; $A7E0
    EOR a:L0372_floorGoesRight           ; $A7E1
    BEQ LA7E9                            ; $A7E4
    STA a:L03B2_bigHealthBonus           ; $A7E6
LA7E9:
    ; @A7E9 Only an attempt past the 112 px offset limit writes the direction to $05. Reaching the limit is not enough.
    LDA a:L9B7A_PlayerEdgeLimit,x        ; $A7E9
    CMP L0064_playerEdgeX                ; $A7EC
    BNE LA7F5_MovePlayerEdge             ; $A7EE
    STX L0005                            ; $A7F0
    JMP a:LA825_MovePlayerEdgeDone       ; $A7F2
LA7F5_MovePlayerEdge:
    ; @A7F5 During play, moving Thomas right by 1 px decreases the signed offset by 1 px. Moving left increases it.
    LDA a:L9B7D_ScrollStep,x             ; $A7F5
    BPL LA7FC                            ; $A7F8
    DEC L0062_playerEdgeXHi              ; $A7FA
LA7FC:
    CLC                                  ; $A7FC
    ADC L0064_playerEdgeX                ; $A7FD
    STA L0064_playerEdgeX                ; $A7FF
    BCC LA805_AddScrollStep              ; $A801
    INC L0062_playerEdgeXHi              ; $A803
LA805_AddScrollStep:
    ; @A805 Accumulate actual travel, remember the walk direction for 6 ticks and update world X.
    LDA a:L9B7D_ScrollStep,y             ; $A805
    CLC                                  ; $A808
    ADC L0006                            ; $A809
    STA L0006                            ; $A80B
    LDA #$06                             ; $A80D
    STA L0024_walkCarryTimer             ; $A80F
    LDA L0067_playerWalk                 ; $A811
    STA L0072_lastWalk                   ; $A813
    LDA a:L9B7D_ScrollStep,y             ; $A815
    BPL LA81C                            ; $A818
    DEC L00E5                            ; $A81A
LA81C:
    CLC                                  ; $A81C
    ADC L00D4                            ; $A81D
    STA L00D4                            ; $A81F
    BCC LA825_MovePlayerEdgeDone         ; $A821
    INC L00E5                            ; $A823
LA825_MovePlayerEdgeDone:
    ; @A825 The edge signal path also returns here, leaving world X and the walk timer unchanged.
    RTS                                  ; $A825
LA826_UpdatePlayerAction:
    ; @A826 After the health and lock checks, handle a pending hit or dispatch on action bits 1 through 3.
    LDA a:L04A6_playerHealth             ; $A826
    BMI LA825_MovePlayerEdgeDone         ; $A829
    LDA L0023_actionLockTimer            ; $A82B
    BNE LA86C                            ; $A82D
    LDA a:L0496_playerHit                ; $A82F
    BNE LA847                            ; $A832
LA834:
    LDA L0069_playerAction               ; $A834
    AND #$0E                             ; $A836
    TAY                                  ; $A838
    LDA a:L9B61_PlayerActionHandlers,y   ; $A839
    STA L0000                            ; $A83C
    INY                                  ; $A83E
    LDA a:L9B61_PlayerActionHandlers,y   ; $A83F
    STA L0001                            ; $A842
    JMP (L0000)                          ; $A844
LA847:
    LDA #$04                             ; $A847
    STA L00FD_dmcSfxQueue                ; $A849
    LDA #$00                             ; $A84B
    STA a:L0496_playerHit                ; $A84D
    STA L0067_playerWalk                 ; $A850
    LDA L0069_playerAction               ; $A852
    BIT a:L9B5F_BitMask04                ; $A854
    BNE LA834                            ; $A857
    AND #$03                             ; $A859
    BIT a:L9B5E_BitMask02                ; $A85B
    BNE LA862                            ; $A85E
    ORA #$08                             ; $A860
LA862:
    STA L0069_playerAction               ; $A862
    LDA #$0A                             ; $A864
    STA L0023_actionLockTimer            ; $A866
    LDA #$00                             ; $A868
    STA L0068_playerPose                 ; $A86A
LA86C:
    RTS                                  ; $A86C
LA86D_PlayerStand:
    ; @A86D Advance a ground attack only when its timer expires. A step below zero ends the attack.
    LDA L0023_actionLockTimer            ; $A86D
    BNE LA8A8_EndPlayerAttackDone        ; $A86F
    LDA L0069_playerAction               ; $A871
    AND #$F0                             ; $A873
    BEQ LA894_PlayerStandWalk            ; $A875
    LDA L0021_timersFast                 ; $A877
    BNE LA8A8_EndPlayerAttackDone        ; $A879
    LDY L0068_playerPose                 ; $A87B
    LDA a:L9B8E_AttackPoseTime,y         ; $A87D
    DEC L0068_playerPose                 ; $A880
    BPL LA891_SetActionTimer             ; $A882
LA884_EndPlayerAttack:
    ; @A884 Keep only facing and crouch when a ground attack ends or Thomas lands.
    LDA #$03                             ; $A884
LA886_ClearPlayerActionBits:
    ; @A886 Mask the action and select a rest step. Clearing an air strike preserves the jump bit.
    AND L0069_playerAction               ; $A886
    STA L0069_playerAction               ; $A888
    LSR a                                ; $A88A
    TAY                                  ; $A88B
    LDA a:L9B6B_PlayerRestPose,y         ; $A88C
    STA L0068_playerPose                 ; $A88F
LA891_SetActionTimer:
    ; @A891 Load the animation delay from A, which holds the rest step after an action reset.
    STA L0021_timersFast                 ; $A891
    RTS                                  ; $A893
LA894_PlayerStandWalk:
    ; @A894 While walking, advance the pose every 6 ticks and wrap from step 0 to step 1.
    LDA L0067_playerWalk                 ; $A894
    BEQ LA8A8_EndPlayerAttackDone        ; $A896
    LDA L0021_timersFast                 ; $A898
    BNE LA8A8_EndPlayerAttackDone        ; $A89A
    LDA #$06                             ; $A89C
    STA L0021_timersFast                 ; $A89E
    DEC L0068_playerPose                 ; $A8A0
    BPL LA8A8_EndPlayerAttackDone        ; $A8A2
    LDA #$01                             ; $A8A4
    STA L0068_playerPose                 ; $A8A6
LA8A8_EndPlayerAttackDone:
    ; @A8A8 Waiting and walking paths leave the current action bits intact.
    RTS                                  ; $A8A8
LA8A9_PlayerJump:
    ; @A8A9 Wait for the timer to expire before advancing the jump or the airborne strike.
    LDA L0021_timersFast                 ; $A8A9
    BNE LA8DB_PlayerJumpDone             ; $A8AB
    LDA L0069_playerAction               ; $A8AD
    AND #$F0                             ; $A8AF
    BEQ LA8C4                            ; $A8B1
    ; @A8B3 An uninterrupted strike holds height for 7 ticks here and 3 more ticks after the attack clears.
    LDA #$07                             ; $A8B3
    STA L0021_timersFast                 ; $A8B5
    DEC L0068_playerPose                 ; $A8B7
    LDA L0068_playerPose                 ; $A8B9
    CMP #$04                             ; $A8BB
    BCS LA8DB_PlayerJumpDone             ; $A8BD
    LDA #$0F                             ; $A8BF
    JMP a:LA886_ClearPlayerActionBits    ; $A8C1
LA8C4:
    ; @A8C4 Use the old step for both duration and Y. Step 0 restores ground Y at 135 px before landing.
    LDY L0068_playerPose                 ; $A8C4
    LDA a:L9B82_JumpStepTime,y           ; $A8C6
    STA L0021_timersFast                 ; $A8C9
    LDA a:L9B9C_JumpY,y                  ; $A8CB
    STA L00B6                            ; $A8CE
    DEC L0068_playerPose                 ; $A8D0
    BPL LA8DB_PlayerJumpDone             ; $A8D2
    JSR a:LA884_EndPlayerAttack          ; $A8D4
LA8D7_StopPlayerWalk:
    ; @A8D7 Clear the walk request on landing, crouching or starting a ground attack. Keep the last direction.
    LDA #$00                             ; $A8D7
    STA L0067_playerWalk                 ; $A8D9
LA8DB_PlayerJumpDone:
    ; @A8DB An airborne timer wait leaves the walk request intact, so horizontal travel can continue.
    RTS                                  ; $A8DB
LA8DC_PlayerHitRecover:
    ; @A8DC Discard the hit and attack bits. Restore step 1 only if Thomas is standing.
    LDA L0069_playerAction               ; $A8DC
    AND #$03                             ; $A8DE
    STA L0069_playerAction               ; $A8E0
    AND #$02                             ; $A8E2
    BNE LA8EA_PlayerHitRecoverDone       ; $A8E4
    LDA #$01                             ; $A8E6
    STA L0068_playerPose                 ; $A8E8
LA8EA_PlayerHitRecoverDone:
    ; @A8EA The crouching path skips the pose write. The frame selector also exits here on knockout.
    RTS                                  ; $A8EA
LA8EB_SetPlayerFrameJob:
    ; @A8EB Respect a queued display job. Otherwise select the player job by attack, stance, step and facing.
    LDA L0052_ppuJob                     ; $A8EB
    BEQ LA900                            ; $A8ED
    CMP #$1B                             ; $A8EF
    BNE LA8F9                            ; $A8F1
    LDA #$00                             ; $A8F3
    STA L0064_playerEdgeX                ; $A8F5
    STA L0062_playerEdgeXHi              ; $A8F7
LA8F9:
    STA a:L036E_lastPlayerPose           ; $A8F9
    STA a:L036F_lastPlayerAction         ; $A8FC
    RTS                                  ; $A8FF
LA900:
    LDA a:L038D_playerKnockedOut         ; $A900
    BNE LA8EA_PlayerHitRecoverDone       ; $A903
    LDA L0069_playerAction               ; $A905
    AND #$F0                             ; $A907
    LSR a                                ; $A909
    LSR a                                ; $A90A
    LSR a                                ; $A90B
    TAY                                  ; $A90C
    LDA a:L9B09_PlayerFrameSets,y        ; $A90D
    STA L0000                            ; $A910
    LDA a:L9B0A,y                        ; $A912
    STA L0001                            ; $A915
    LDA L0069_playerAction               ; $A917
    AND #$0E                             ; $A919
    TAY                                  ; $A91B
    LDA (L0000),y                        ; $A91C
    STA L0002                            ; $A91E
    INY                                  ; $A920
    LDA (L0000),y                        ; $A921
    STA L0003                            ; $A923
    LDA L0069_playerAction               ; $A925
    LSR a                                ; $A927
    LDA L0068_playerPose                 ; $A928
    ROL a                                ; $A92A
    TAY                                  ; $A92B
    LDA (L0002),y                        ; $A92C
    STA L0052_ppuJob                     ; $A92E
    LDA #$00                             ; $A930
    STA a:L038F_playerFrameChanged       ; $A932
LA935_SetPlayerFrameJobDone:
    ; @A935 The player job is queued and $038F is clear. The floor dispatcher also exits here on negative health.
    RTS                                  ; $A935
LA936_RunFloorEvents:
    ; @A936 Dispatch through the current floor event pointer unless the health byte is negative.
    LDA a:L04A6_playerHealth             ; $A936
    BMI LA935_SetPlayerFrameJobDone      ; $A939
    JMP (L005A_floorEvent)               ; $A93B
LA93E_UpdateBossAndSpawns:
    ; @A93E A nearby boss can hold up the ordinary spawn queue and pause the group rest timer.
    LDA L007E_bossActive                 ; $A93E
    BEQ LA9AA                            ; $A940
    LDA L00A4                            ; $A942
    BEQ LA955                            ; $A944
    CMP #$03                             ; $A946
    BCS LA9AA                            ; $A948
    LSR a                                ; $A94A
    BCS LA95B                            ; $A94B
    LDA L0093                            ; $A94D
    CMP #$30                             ; $A94F
    BCC LA95B                            ; $A951
    BCS LA9AA                            ; $A953
LA955:
    LDA L0093                            ; $A955
    CMP #$D0                             ; $A957
    BCC LA9AA                            ; $A959
LA95B:
    LDX L007E_bossActive                 ; $A95B
    DEX                                  ; $A95D
    BEQ LA974                            ; $A95E
    LDA a:L038F_playerFrameChanged       ; $A960
    BNE LA974                            ; $A963
    LDA #$01                             ; $A965
    STA L007E_bossActive                 ; $A967
    LDA #$9C                             ; $A969
    STA L003C_bossWaitTimer              ; $A96B
    LDA L005F_floor                      ; $A96D
    CLC                                  ; $A96F
    ADC #$1C                             ; $A970
    STA L0052_ppuJob                     ; $A972
LA974:
    LDX #$FF                             ; $A974
    LDY a:L037C_liveEnemies              ; $A976
    LDA L005E_curDefeatCount             ; $A979
    BEQ LA987                            ; $A97B
    LDA L005F_floor                      ; $A97D
    CMP #$04                             ; $A97F
    BEQ LA98B                            ; $A981
    CPY #$02                             ; $A983
    BCC LA9AA                            ; $A985
LA987:
    CPY #$03                             ; $A987
    BCC LA9FD                            ; $A989
LA98B:
    INX                                  ; $A98B
    CPX #$04                             ; $A98C
    BCS LA9FD                            ; $A98E
    LDA L0087_objType,x                  ; $A990
    CMP #$02                             ; $A992
    BCS LA98B                            ; $A994
    LDA L0080_objState,x                 ; $A996
    BEQ LA98B                            ; $A998
    BIT a:L9B5F_BitMask04                ; $A99A
    BNE LA98B                            ; $A99D
    AND #$02                             ; $A99F
    LSR a                                ; $A9A1
    EOR #$01                             ; $A9A2
    STA L00C0_objFacing,x                ; $A9A4
    DEY                                  ; $A9A6
    JMP a:LA987                          ; $A9A7
LA9AA:
    LDA a:L039B_boss4DoubleOn            ; $A9AA
    BNE LA9FD                            ; $A9AD
    STA L0001                            ; $A9AF
    LDY L005F_floor                      ; $A9B1
    LDA a:LA2EC_SpawnTablesLo,y          ; $A9B3
    STA L0005                            ; $A9B6
    LDA a:LA2F1_SpawnTablesHi,y          ; $A9B8
    STA L0006                            ; $A9BB
    LDY L0074_spawnStep                  ; $A9BD
    LDA L0033_spawnGapTimer              ; $A9BF
    BNE LA9FD                            ; $A9C1
    LDA L004A_groupWait                  ; $A9C3
    BEQ LA9CA                            ; $A9C5
    DEC L004A_groupWait                  ; $A9C7
    RTS                                  ; $A9C9
LA9CA:
    ; @A9CA An empty queue can schedule a group here. Its first fighter must wait for another call.
    LDA L0075_spawnLeft                  ; $A9CA
    BNE LA9FE                            ; $A9CC
    LDA (L0005),y                        ; $A9CE
    BIT a:L9B5F_BitMask04                ; $A9D0
    BNE LA9FD                            ; $A9D3
    PHA                                  ; $A9D5
    AND #$03                             ; $A9D6
    BEQ LA9DC                            ; $A9D8
    LDA #$10                             ; $A9DA
LA9DC:
    STA L0002                            ; $A9DC
    LDA L001B                            ; $A9DE
    AND #$0C                             ; $A9E0
    ORA L0002                            ; $A9E2
    STA L0076_spawnDelaySet              ; $A9E4
    PLA                                  ; $A9E6
    LSR a                                ; $A9E7
    LSR a                                ; $A9E8
    LSR a                                ; $A9E9
    AND #$07                             ; $A9EA
    STA L0077_spawnSides                 ; $A9EC
    LDX #$04                             ; $A9EE
    LDA L005E_curDefeatCount             ; $A9F0
    BNE LA9FB                            ; $A9F2
    LDA L005F_floor                      ; $A9F4
    CMP #$02                             ; $A9F6
    BCS LA9FB                            ; $A9F8
    DEX                                  ; $A9FA
LA9FB:
    STX L0075_spawnLeft                  ; $A9FB
LA9FD:
    RTS                                  ; $A9FD
LA9FE:
    ; @A9FE Try the preferred edge first, then the opposite edge if the first fails the placement checks.
    LDX L0075_spawnLeft                  ; $A9FE
    DEX                                  ; $AA00
    STX L0004                            ; $AA01
    LDA L0077_spawnSides                 ; $AA03
    LDY L003B_scrollActiveTimer          ; $AA05
    BNE LAA0B                            ; $AA07
    LDA #$02                             ; $AA09
LAA0B:
    ASL a                                ; $AA0B
    ASL a                                ; $AA0C
    ORA L0004                            ; $AA0D
    TAY                                  ; $AA0F
    LDA a:LA2D4_SpawnSides,y             ; $AA10
    EOR L0069_playerAction               ; $AA13
    AND #$01                             ; $AA15
    TAY                                  ; $AA17
LAA18:
    STY L0000                            ; $AA18
    TYA                                  ; $AA1A
    EOR #$01                             ; $AA1B
    TAY                                  ; $AA1D
    STY L0007                            ; $AA1E
    LDA a:L9B5D_BitMasks,y               ; $AA20
    BIT a:L0380_throwerSides             ; $AA23
    BNE LAA5E                            ; $AA26
    LDX a:L0387_spawnSlot                ; $AA28
    LDA L0080_objState,x                 ; $AA2B
    BEQ LAA35                            ; $AA2D
    LDA L009F_objXHi,x                   ; $AA2F
    CMP #$01                             ; $AA31
    BNE LAA5E                            ; $AA33
LAA35:
    LDY a:L0372_floorGoesRight           ; $AA35
    LDA L0000                            ; $AA38
    BEQ LAA4E                            ; $AA3A
    LDA L0065_scrollPage                 ; $AA3C
    CMP a:LA298_SpawnRightEndPage,y      ; $AA3E
    BCC LAA6D                            ; $AA41
    BNE LAA5E                            ; $AA43
    LDA L0012_scrollX                    ; $AA45
    CMP a:LA29A_SpawnRightEndX,y         ; $AA47
    BCC LAA6D                            ; $AA4A
    BCS LAA5E                            ; $AA4C
LAA4E:
    LDA L0065_scrollPage                 ; $AA4E
    CMP a:LA29C_SpawnLeftStartPage,y     ; $AA50
    BCC LAA5E                            ; $AA53
    BNE LAA6D                            ; $AA55
    LDA L0012_scrollX                    ; $AA57
    CMP a:LA29E_SpawnLeftStartX,y        ; $AA59
    BCS LAA6D                            ; $AA5C
LAA5E:
    LDA L0001                            ; $AA5E
    BNE LAA72                            ; $AA60
    LDY L0007                            ; $AA62
    STY L0000                            ; $AA64
    LDA #$FF                             ; $AA66
    STA L0001                            ; $AA68
    JMP a:LAA18                          ; $AA6A
LAA6D:
    JSR a:LACD4_FindFreeEnemySlot        ; $AA6D
    BCC LAA73                            ; $AA70
LAA72:
    RTS                                  ; $AA72
LAA73:
    STX a:L0387_spawnSlot                ; $AA73
    INC a:L037C_liveEnemies              ; $AA76
    LDA L0074_spawnStep                  ; $AA79
    CLC                                  ; $AA7B
    ADC L0000                            ; $AA7C
    CMP #$4A                             ; $AA7E
    BCC LAA84                            ; $AA80
    LDA #$4A                             ; $AA82
LAA84:
    TAY                                  ; $AA84
    LDA (L0005),y                        ; $AA85
    AND #$C0                             ; $AA87
    BEQ LAA97                            ; $AA89
    LDY #$01                             ; $AA8B
    AND #$80                             ; $AA8D
    BEQ LAA96                            ; $AA8F
    LDA L0018_rngState,x                 ; $AA91
    AND #$01                             ; $AA93
    TAY                                  ; $AA95
LAA96:
    TYA                                  ; $AA96
LAA97:
    STA L0087_objType,x                  ; $AA97
    LDA L0007                            ; $AA99
    STA L00C0_objFacing,x                ; $AA9B
    TAY                                  ; $AA9D
    ASL a                                ; $AA9E
    ORA #$01                             ; $AA9F
    STA L0080_objState,x                 ; $AAA1
    LDA #$87                             ; $AAA3
    STA L00B0_objY,x                     ; $AAA5
    LDA L0065_scrollPage                 ; $AAA7
    CPY #$01                             ; $AAA9
    BEQ LAAB0                            ; $AAAB
    CLC                                  ; $AAAD
    ADC #$02                             ; $AAAE
LAAB0:
    STA L00DF_objWorldXHi,x              ; $AAB0
    LDA L0012_scrollX                    ; $AAB2
    SEC                                  ; $AAB4
    SBC a:LA296_SpawnOffsetX,y           ; $AAB5
    STA L00CE_objWorldX,x                ; $AAB8
    BCS LAABE                            ; $AABA
    DEC L00DF_objWorldXHi,x              ; $AABC
LAABE:
    LDA #$38                             ; $AABE
    LDY L003B_scrollActiveTimer          ; $AAC0
    BEQ LAACC                            ; $AAC2
    LDA L0076_spawnDelaySet              ; $AAC4
    ORA L0004                            ; $AAC6
    TAY                                  ; $AAC8
    LDA a:LA2B4_SpawnDelays,y            ; $AAC9
LAACC:
    STA L0033_spawnGapTimer              ; $AACC
    DEC L0075_spawnLeft                  ; $AACE
    BNE LAAE9                            ; $AAD0
    LDA L005F_floor                      ; $AAD2
    ASL a                                ; $AAD4
    ASL a                                ; $AAD5
    STA L0003                            ; $AAD6
    LDA L00BE_difficulty                 ; $AAD8
    ORA L0003                            ; $AADA
    TAY                                  ; $AADC
    LDA a:LA2A0_GroupDelays,y            ; $AADD
    LDX L006B_hardRules                  ; $AAE0
    BNE LAAE7                            ; $AAE2
    CLC                                  ; $AAE4
    ADC #$30                             ; $AAE5
LAAE7:
    STA L004A_groupWait                  ; $AAE7
LAAE9:
    LDX L0007                            ; $AAE9
    LDA L005F_floor                      ; $AAEB
    CMP #$04                             ; $AAED
    BNE LAAF7                            ; $AAEF
    LDA L0065_scrollPage                 ; $AAF1
    CMP #$02                             ; $AAF3
    BCC LAB1F_BossSpawnsDone             ; $AAF5
LAAF7:
    LDA #$02                             ; $AAF7
    DEC a:L037E_throwerTimer,x           ; $AAF9
    BEQ LAB20_MarkSpawnBit               ; $AAFC
    LDX a:L0387_spawnSlot                ; $AAFE
    LDA L0087_objType,x                  ; $AB01
    BEQ LAB1F_BossSpawnsDone             ; $AB03
    LDA L00BE_difficulty                 ; $AB05
    ASL a                                ; $AB07
    ASL a                                ; $AB08
    STA L0000                            ; $AB09
    LDY L005F_floor                      ; $AB0B
    DEY                                  ; $AB0D
    TYA                                  ; $AB0E
    ORA L0000                            ; $AB0F
    BEQ LAB1F_BossSpawnsDone             ; $AB11
    TAY                                  ; $AB13
    LDA L0018_rngState,x                 ; $AB14
    CMP a:LA170_EnemyAltChance,y         ; $AB16
    BCC LAB1F_BossSpawnsDone             ; $AB19
    LDA #$11                             ; $AB1B
    STA L0080_objState,x                 ; $AB1D
LAB1F_BossSpawnsDone:
    ; @AB1F Floor 2 also exits here when its drop timer is running or all four ordinary slots are busy.
    RTS                                  ; $AB1F
LAB20_MarkSpawnBit:
    ; @AB20 Reserve this side for a knife thrower, reload its arrival counter and change the new fighter to kind 2.
    LDY L0007                            ; $AB20
    LDA a:L9B5D_BitMasks,y               ; $AB22
    ORA a:L0380_throwerSides             ; $AB25
    STA a:L0380_throwerSides             ; $AB28
    LDA a:L03AA_throwerDelay             ; $AB2B
    STA a:L037E_throwerTimer,y           ; $AB2E
    LDX a:L0387_spawnSlot                ; $AB31
    LDA #$02                             ; $AB34
    STA L0087_objType,x                  ; $AB36
    LSR a                                ; $AB38
    STA a:L04A0_objHealth,x              ; $AB39
    JMP a:LBDC4_SetKnifeThrowParams      ; $AB3C
LAB3F_Floor2Events:
    ; @AB3F At scroll page 3 or later, switch future calls to normal events but still check for a drop this time.
    LDA L0065_scrollPage                 ; $AB3F
    CMP #$03                             ; $AB41
    BCC LAB48                            ; $AB43
    JSR a:L860E_SetNormalFloorEvents     ; $AB45
LAB48:
    LDA L003D_floor2DropTimer            ; $AB48
    BNE LAB1F_BossSpawnsDone             ; $AB4A
    JSR a:LACD4_FindFreeEnemySlot        ; $AB4C
    BCS LAB1F_BossSpawnsDone             ; $AB4F
    LDY L0078_floor2ObjCount             ; $AB51
    CPY #$05                             ; $AB53
    BCS LAB5D                            ; $AB55
    LDA L0049_frameCounter               ; $AB57
    CMP #$F8                             ; $AB59
    BCC LAB65                            ; $AB5B
LAB5D:
    LDA L0018_rngState,x                 ; $AB5D
    AND #$0F                             ; $AB5F
    CLC                                  ; $AB61
    ADC #$05                             ; $AB62
    TAY                                  ; $AB64
LAB65:
    INC L0078_floor2ObjCount             ; $AB65
    LDA a:LA184_Floor2ObjTypes,y         ; $AB67
    CMP #$0D                             ; $AB6A
    BNE LAB90                            ; $AB6C
    STA L0000                            ; $AB6E
    TXA                                  ; $AB70
    PHA                                  ; $AB71
    LDX #$03                             ; $AB72
    LDY #$00                             ; $AB74
LAB76:
    LDA L0087_objType,x                  ; $AB76
    CMP #$0D                             ; $AB78
    BEQ LAB80                            ; $AB7A
    CMP #$0E                             ; $AB7C
    BNE LAB81                            ; $AB7E
LAB80:
    INY                                  ; $AB80
LAB81:
    DEX                                  ; $AB81
    BPL LAB76                            ; $AB82
    CPY #$02                             ; $AB84
    BCC LAB8C                            ; $AB86
    LDA #$0F                             ; $AB88
    STA L0000                            ; $AB8A
LAB8C:
    PLA                                  ; $AB8C
    TAX                                  ; $AB8D
    LDA L0000                            ; $AB8E
LAB90:
    STA L0087_objType,x                  ; $AB90
    LDA L0019,x                          ; $AB92
    AND #$0F                             ; $AB94
    TAY                                  ; $AB96
    LDA L00E5                            ; $AB97
    STA L00DF_objWorldXHi,x              ; $AB99
    LDA L0067_playerWalk                 ; $AB9B
    BEQ LABB6                            ; $AB9D
    LDA a:LA1A9_Floor2DropXWalk,y        ; $AB9F
    STA L0000                            ; $ABA2
    LDA L0069_playerAction               ; $ABA4
    AND #$01                             ; $ABA6
    BNE LABCE                            ; $ABA8
LABAA:
    LDA L00D4                            ; $ABAA
    SEC                                  ; $ABAC
    SBC L0000                            ; $ABAD
    BCS LABD7                            ; $ABAF
    DEC L00DF_objWorldXHi,x              ; $ABB1
    JMP a:LABD7                          ; $ABB3
LABB6:
    TYA                                  ; $ABB6
    AND #$07                             ; $ABB7
    TAY                                  ; $ABB9
    LDA a:LA199_Floor2DropXRight,y       ; $ABBA
    STA L0000                            ; $ABBD
    LDA L0069_playerAction               ; $ABBF
    AND #$01                             ; $ABC1
    BNE LABCA                            ; $ABC3
    LDA a:LA1A1_Floor2DropXLeft,y        ; $ABC5
    STA L0000                            ; $ABC8
LABCA:
    CPY #$04                             ; $ABCA
    BCS LABAA                            ; $ABCC
LABCE:
    LDA L00D4                            ; $ABCE
    CLC                                  ; $ABD0
    ADC L0000                            ; $ABD1
    BCC LABD7                            ; $ABD3
    INC L00DF_objWorldXHi,x              ; $ABD5
LABD7:
    AND #$F8                             ; $ABD7
    ORA #$08                             ; $ABD9
    STA L00CE_objWorldX,x                ; $ABDB
    AND #$F0                             ; $ABDD
    STA L0001                            ; $ABDF
    LDA L00DF_objWorldXHi,x              ; $ABE1
    BMI LABFD                            ; $ABE3
    STX L0000                            ; $ABE5
    LDY #$03                             ; $ABE7
LABE9:
    CPY L0000                            ; $ABE9
    BEQ LAC02                            ; $ABEB
    LDA a:L00DF_objWorldXHi,y            ; $ABED
    CMP L00DF_objWorldXHi,x              ; $ABF0
    BNE LAC02                            ; $ABF2
    LDA a:L00CE_objWorldX,y              ; $ABF4
    AND #$F0                             ; $ABF7
    CMP L0001                            ; $ABF9
    BNE LAC02                            ; $ABFB
LABFD:
    LDA #$FF                             ; $ABFD
    STA L00DF_objWorldXHi,x              ; $ABFF
    RTS                                  ; $AC01
LAC02:
    DEY                                  ; $AC02
    BPL LABE9                            ; $AC03
    LDA #$01                             ; $AC05
    STA L0080_objState,x                 ; $AC07
    LSR a                                ; $AC09
    STA a:L0478_objSubStep,x             ; $AC0A
    LDA #$38                             ; $AC0D
    STA L00B0_objY,x                     ; $AC0F
    LDA L00BE_difficulty                 ; $AC11
    STA L0000                            ; $AC13
    LDA L0019,x                          ; $AC15
    AND #$03                             ; $AC17
    TAY                                  ; $AC19
    LDA a:LA180_Floor2ObjDelay,y         ; $AC1A
    SEC                                  ; $AC1D
    SBC L0000                            ; $AC1E
    LDX L0053_gameB                      ; $AC20
    BNE LAC27                            ; $AC22
    CLC                                  ; $AC24
    ADC #$03                             ; $AC25
LAC27:
    STA L003D_floor2DropTimer            ; $AC27
LAC29_PlayerObjHandler:
    ; @AC29 The kind 9 vector points to this bare return. Floor 2 drops and paused floor 4 events also exit here.
    RTS                                  ; $AC29
LAC2A_Floor4Events:
    ; @AC2A Check four flyer sources with separate delays. At world X of 1,024 px or more, restore normal events.
    LDA L00E5                            ; $AC2A
    CMP #$04                             ; $AC2C
    BCC LAC38                            ; $AC2E
    LDA #$00                             ; $AC30
    STA a:L03CF_floor4EventsOn           ; $AC32
    JMP a:L860E_SetNormalFloorEvents     ; $AC35
LAC38:
    LDX #$03                             ; $AC38
    STX a:L03CF_floor4EventsOn           ; $AC3A
LAC3D:
    STX L0005                            ; $AC3D
    LDA a:L0366_paused                   ; $AC3F
    ORA a:L0367_pauseDelay               ; $AC42
    BNE LAC29_PlayerObjHandler           ; $AC45
    LDA a:L0440_flyerPointWait,x         ; $AC47
    BEQ LAC52                            ; $AC4A
    DEC a:L0440_flyerPointWait,x         ; $AC4C
    JMP a:LACB0                          ; $AC4F
LAC52:
    LDY L00A6,x                          ; $AC52
    DEY                                  ; $AC54
    BNE LACB0                            ; $AC55
    LDA L0095,x                          ; $AC57
    CMP #$08                             ; $AC59
    BCC LACB0                            ; $AC5B
    CMP #$F8                             ; $AC5D
    BCS LACB0                            ; $AC5F
    LDX #$04                             ; $AC61
    JSR a:LACD6_FindFreeSlotDown         ; $AC63
    BCS LACB8                            ; $AC66
    LDA #$50                             ; $AC68
    LDY L0053_gameB                      ; $AC6A
    BNE LAC70                            ; $AC6C
    LDA #$68                             ; $AC6E
LAC70:
    LDY L0005                            ; $AC70
    STA a:L0440_flyerPointWait,y         ; $AC72
    LDA a:L0450_flyerPointY,y            ; $AC75
    CLC                                  ; $AC78
    ADC #$04                             ; $AC79
    STA L00B0_objY,x                     ; $AC7B
    LDA a:L00D5,y                        ; $AC7D
    STA L00CE_objWorldX,x                ; $AC80
    LDA a:L00E6,y                        ; $AC82
    STA L00DF_objWorldXHi,x              ; $AC85
    LDA L0018_rngState,x                 ; $AC87
    AND #$01                             ; $AC89
    CLC                                  ; $AC8B
    ADC L005E_curDefeatCount             ; $AC8C
    CMP #$06                             ; $AC8E
    BCC LAC94                            ; $AC90
    LDA #$06                             ; $AC92
LAC94:
    STA a:L0454_flyerPattern,x           ; $AC94
    LDA #$03                             ; $AC97
    STA L0080_objState,x                 ; $AC99
    LDA #$0A                             ; $AC9B
    STA L0087_objType,x                  ; $AC9D
    LDA #$00                             ; $AC9F
    STA a:L0444_flyerMode,x              ; $ACA1
    STA a:L0478_objSubStep,x             ; $ACA4
    LDA #$0E                             ; $ACA7
    STA L002B_objActTimer,x              ; $ACA9
    LDA a:L04F1,y                        ; $ACAB
    STA L00C0_objFacing,x                ; $ACAE
LACB0:
    LDX L0005                            ; $ACB0
    DEX                                  ; $ACB2
    BMI LACDE_FindFreeSlotDone           ; $ACB3
    JMP a:LAC3D                          ; $ACB5
LACB8:
    LDX #$04                             ; $ACB8
LACBA:
    LDY L009F_objXHi,x                   ; $ACBA
    CPY #$03                             ; $ACBC
    BCS LACCD                            ; $ACBE
    DEY                                  ; $ACC0
    BEQ LACD0                            ; $ACC1
    LDA L008E_objX,x                     ; $ACC3
    CMP #$28                             ; $ACC5
    BCC LACD0                            ; $ACC7
    CMP #$D8                             ; $ACC9
    BCS LACD0                            ; $ACCB
LACCD:
    JMP a:LB243_FreeObject               ; $ACCD
LACD0:
    DEX                                  ; $ACD0
    BPL LACBA                            ; $ACD1
    RTS                                  ; $ACD3
LACD4_FindFreeEnemySlot:
    ; @ACD4 Start at slot 3 so ordinary spawns take the highest free slot among the first four.
    LDX #$03                             ; $ACD4
LACD6_FindFreeSlotDown:
    ; @ACD6 Scan down from X until state bit 0 is clear. The flyer path includes slot 4.
    LDA L0080_objState,x                 ; $ACD6
    LSR a                                ; $ACD8
    BCC LACDE_FindFreeSlotDone           ; $ACD9
    DEX                                  ; $ACDB
    BPL LACD6_FindFreeSlotDown           ; $ACDC
LACDE_FindFreeSlotDone:
    ; @ACDE For a slot search, carry clear means X is free. Carry set means the scan ran out of slots.
    RTS                                  ; $ACDE
LACDF_UpdateObjects:
    ; @ACDF Scan slots 0 through 6 in order, starting at player slot 6 if Thomas has negative health.
    LDX #$06                             ; $ACDF
    LDA a:L04A6_playerHealth             ; $ACE1
    BMI LACE8                            ; $ACE4
    LDX #$00                             ; $ACE6
LACE8:
    CPX #$05                             ; $ACE8
    BNE LACF1                            ; $ACEA
    LDA L007E_bossActive                 ; $ACEC
    LSR a                                ; $ACEE
    BCC LAD66                            ; $ACEF
LACF1:
    LDA L0080_objState,x                 ; $ACF1
    BEQ LAD66                            ; $ACF3
    LDA L0087_objType,x                  ; $ACF5
    ASL a                                ; $ACF7
    TAY                                  ; $ACF8
    CMP #$1C                             ; $ACF9
    BEQ LAD02                            ; $ACFB
    ; @ACFD Type $0E bypasses this check. The dragon tests its own health at $B133.
    LDA a:L04A0_objHealth,x              ; $ACFD
    BMI LAD6F                            ; $AD00
LAD02:
    LDA L0080_objState,x                 ; $AD02
    AND #$04                             ; $AD04
    BNE LAD66                            ; $AD06
    STX a:L036D_curSlot                  ; $AD08
    JSR a:LADDA_CallObjectHandler        ; $AD0B
    ; @AD0E Restore the slot after dispatch and skip hit checks if the handler cleared its state.
    LDX a:L036D_curSlot                  ; $AD0E
    LDA L0080_objState,x                 ; $AD11
    BEQ LAD66                            ; $AD13
    LDA L0087_objType,x                  ; $AD15
    CMP #$02                             ; $AD17
    BCC LAD2E                            ; $AD19
    CMP #$0A                             ; $AD1B
    BNE LAD26                            ; $AD1D
    LDA a:L03CF_floor4EventsOn           ; $AD1F
    BEQ LAD4D                            ; $AD22
    BNE LAD63                            ; $AD24
LAD26:
    CMP #$0D                             ; $AD26
    BCC LAD63                            ; $AD28
    CMP #$11                             ; $AD2A
    BEQ LAD63                            ; $AD2C
LAD2E:
    LDA L005F_floor                      ; $AD2E
    CMP #$04                             ; $AD30
    BNE LAD4D                            ; $AD32
    LDA L007E_bossActive                 ; $AD34
    BEQ LAD4D                            ; $AD36
    LDA L00DF_objWorldXHi,x              ; $AD38
    CMP #$02                             ; $AD3A
    BNE LAD4D                            ; $AD3C
    LDA L00CE_objWorldX,x                ; $AD3E
    CMP #$18                             ; $AD40
    BCS LAD4D                            ; $AD42
    LDA L0080_objState,x                 ; $AD44
    LSR a                                ; $AD46
    EOR #$01                             ; $AD47
    AND #$01                             ; $AD49
    STA L00C0_objFacing,x                ; $AD4B
LAD4D:
    ; @AD4D Outside screen page 1, keep a 40 px margin at each end of the low byte before freeing the slot.
    LDA L009F_objXHi,x                   ; $AD4D
    CMP #$01                             ; $AD4F
    BEQ LAD63                            ; $AD51
    LDA L008E_objX,x                     ; $AD53
    CMP #$28                             ; $AD55
    BCC LAD63                            ; $AD57
    CMP #$D8                             ; $AD59
    BCS LAD63                            ; $AD5B
LAD5D:
    JSR a:LB243_FreeObject               ; $AD5D
    JMP a:LAD66                          ; $AD60
LAD63:
    JSR a:LC336_CheckSmallObjectHits     ; $AD63
LAD66:
    INX                                  ; $AD66
    CPX #$07                             ; $AD67
    BCS LAD6E                            ; $AD69
    JMP a:LACE8                          ; $AD6B
LAD6E:
    RTS                                  ; $AD6E
LAD6F:
    ; @AD6F With negative health, types below $0A fall while higher types reaching here spawn an effect and exit.
    LDA L0087_objType,x                  ; $AD6F
    CMP #$0A                             ; $AD71
    BCS LADD4                            ; $AD73
    LDA a:L04A8_objHitFacing,x           ; $AD75
    STA L00C0_objFacing,x                ; $AD78
    LDY L0087_objType,x                  ; $AD7A
    CPX #$06                             ; $AD7C
    BEQ LAD85                            ; $AD7E
    LDA a:LA126_ObjDownPose,y            ; $AD80
    STA L00B7_objPose,x                  ; $AD83
LAD85:
    INC a:L0486_objFallStep,x            ; $AD85
    LDA a:L0486_objFallStep,x            ; $AD88
    CMP #$17                             ; $AD8B
    BCC LAD94                            ; $AD8D
    LDA #$17                             ; $AD8F
    STA a:L0486_objFallStep,x            ; $AD91
LAD94:
    ; @AD94 Apply the fall step capped at index 23, then average 1.5 px of drift per update except in player slot 6.
    JSR a:LC79E_ApplyObjectFall          ; $AD94
    LDY #$01                             ; $AD97
    LDA #$80                             ; $AD99
    CPX #$06                             ; $AD9B
    BNE LADA3                            ; $AD9D
    LDY #$00                             ; $AD9F
    LDA #$00                             ; $ADA1
LADA3:
    CLC                                  ; $ADA3
    ADC a:L0498_objSubX,x                ; $ADA4
    STA a:L0498_objSubX,x                ; $ADA7
    BCC LADAD                            ; $ADAA
    INY                                  ; $ADAC
LADAD:
    LDA a:L04A8_objHitFacing,x           ; $ADAD
    BEQ LADB7                            ; $ADB0
    TYA                                  ; $ADB2
    EOR #$FF                             ; $ADB3
    TAY                                  ; $ADB5
    INY                                  ; $ADB6
LADB7:
    TYA                                  ; $ADB7
    CMP #$00                             ; $ADB8
    BPL LADBE                            ; $ADBA
    DEC L00DF_objWorldXHi,x              ; $ADBC
LADBE:
    CLC                                  ; $ADBE
    ADC L00CE_objWorldX,x                ; $ADBF
    STA L00CE_objWorldX,x                ; $ADC1
    BCC LADC7                            ; $ADC3
    INC L00DF_objWorldXHi,x              ; $ADC5
LADC7:
    ; @ADC7 Test Y after the fall so a fighter crossing 216 px frees a slot for a spawn on this update.
    LDA L00B0_objY,x                     ; $ADC7
    CMP #$D8                             ; $ADC9
    BCC LAD63                            ; $ADCB
    LDA #$00                             ; $ADCD
    STA a:L0486_objFallStep,x            ; $ADCF
    BEQ LAD5D                            ; $ADD2
LADD4:
    JSR a:LB8CD_SpawnEffect              ; $ADD4
    JMP a:LAD5D                          ; $ADD7
LADDA_CallObjectHandler:
    ; @ADDA Use twice the type as a byte offset into the handler table, then pass the floor in Y and the slot in X.
    LDA a:L9BAE_ObjectHandlers,y         ; $ADDA
    STA L0000                            ; $ADDD
    INY                                  ; $ADDF
    LDA a:L9BAE_ObjectHandlers,y         ; $ADE0
    STA L0001                            ; $ADE3
    LDY L005F_floor                      ; $ADE5
    JMP (L0000)                          ; $ADE7
LADEA_SmallEnemyHandler:
    ; @ADEA Step and update the hop first. Only try a grab with no hop active and Thomas at Y >= 112 px.
    JSR a:LB1E3_AnimateWalker            ; $ADEA
    JSR a:LC9BB_SmallEnemyContact        ; $ADED
    LDA a:L0410_hopState,x               ; $ADF0
    BNE LAE1D_GripperNoGrab              ; $ADF3
    LDA L00B6                            ; $ADF5
    CMP #$70                             ; $ADF7
    BCC LAE1D_GripperNoGrab              ; $ADF9
    JMP a:LAE01_GripperOnScreen          ; $ADFB
LADFE_GripperHandler:
    ; @ADFE Advance the walk before testing a grab. The test reads screen X even though the step changed world X.
    JSR a:LB1E3_AnimateWalker            ; $ADFE
LAE01_GripperOnScreen:
    ; @AE01 On screen page 1, require X strictly above the first facing-dependent bound and at or below the second.
    LDA L009F_objXHi,x                   ; $AE01
    CMP #$01                             ; $AE03
    BNE LAE1D_GripperNoGrab              ; $AE05
    LDY L00C0_objFacing,x                ; $AE07
    LDA L0094                            ; $AE09
    CLC                                  ; $AE0B
    ADC a:LA14B_GripperGrabDX,y          ; $AE0C
    CMP L008E_objX,x                     ; $AE0F
    BCS LAE1D_GripperNoGrab              ; $AE11
    LDA L0094                            ; $AE13
    CLC                                  ; $AE15
    ADC a:LA14D_GripperGrabDX2,y         ; $AE16
    CMP L008E_objX,x                     ; $AE19
    BCS LAE1F_GripperGrab                ; $AE1B
LAE1D_GripperNoGrab:
    ; @AE1D Clear carry on a missed grab without adding this slot to either side.
    CLC                                  ; $AE1D
    RTS                                  ; $AE1E
LAE1F_GripperGrab:
    ; @AE1F Stop Thomas, append this slot to its side in 2 bits and use the previous count to place the grabber.
    LDA #$00                             ; $AE1F
    STA L0067_playerWalk                 ; $AE21
    LDA L00E5                            ; $AE23
    STA L00DF_objWorldXHi,x              ; $AE25
    LDY L00C0_objFacing,x                ; $AE27
    BEQ LAE2D                            ; $AE29
    DEC L00DF_objWorldXHi,x              ; $AE2B
LAE2D:
    LDA a:L0373_grabbers,y               ; $AE2D
    STA L0001                            ; $AE30
    CLC                                  ; $AE32
    ADC #$01                             ; $AE33
    STA a:L0373_grabbers,y               ; $AE35
    LDA a:L0375_grabberSlots,y           ; $AE38
    STA L0000                            ; $AE3B
    ASL a                                ; $AE3D
    ASL a                                ; $AE3E
    ORA a:L036D_curSlot                  ; $AE3F
    STA a:L0375_grabberSlots,y           ; $AE42
    LDA #$05                             ; $AE45
    STA L00B7_objPose,x                  ; $AE47
    LDA #$04                             ; $AE49
    ORA L0080_objState,x                 ; $AE4B
    STA L0080_objState,x                 ; $AE4D
    LDA L0001                            ; $AE4F
    ASL a                                ; $AE51
    ORA L00C0_objFacing,x                ; $AE52
    TAY                                  ; $AE54
    LDA L00D4                            ; $AE55
    CLC                                  ; $AE57
    ADC a:LA143_GrabOffsetX,y            ; $AE58
    STA L00CE_objWorldX,x                ; $AE5B
    BCC LAE61                            ; $AE5D
    INC L00DF_objWorldXHi,x              ; $AE5F
LAE61:
    ; @AE61 When two type 0 grabbers join the same side in succession, set pose 7 and advance the previous pose.
    LDA L0087_objType,x                  ; $AE61
    BNE LAE7B_GripperGrabbedSec          ; $AE63
    LDA L0001                            ; $AE65
    BEQ LAE7B_GripperGrabbedSec          ; $AE67
    LDA L0000                            ; $AE69
    AND #$03                             ; $AE6B
    TAY                                  ; $AE6D
    LDA a:L0087_objType,y                ; $AE6E
    BNE LAE7B_GripperGrabbedSec          ; $AE71
    LDA #$07                             ; $AE73
    STA L00B7_objPose,x                  ; $AE75
    TYA                                  ; $AE77
    TAX                                  ; $AE78
    INC L00B7_objPose,x                  ; $AE79
LAE7B_GripperGrabbedSec:
    ; @AE7B Set carry after a grab. Flyers also use this exit when they skip their movement update.
    SEC                                  ; $AE7B
    RTS                                  ; $AE7C
LAE7D_FlyerHandler:
    ; @AE7D Set the pose from frame bit 2, then skip dispatch if the low 2 frame bits equal the slot index.
    LDA L0049_frameCounter               ; $AE7D
    AND #$04                             ; $AE7F
    LSR a                                ; $AE81
    STA L00B7_objPose,x                  ; $AE82
    STX L0000                            ; $AE84
    LDA L0049_frameCounter               ; $AE86
    AND #$03                             ; $AE88
    CMP L0000                            ; $AE8A
    BEQ LAE7B_GripperGrabbedSec          ; $AE8C
    LDA a:L0444_flyerMode,x              ; $AE8E
    ASL a                                ; $AE91
    TAY                                  ; $AE92
    LDA a:LA162_FlyerStateHandlers,y     ; $AE93
    STA L0000                            ; $AE96
    INY                                  ; $AE98
    LDA a:LA162_FlyerStateHandlers,y     ; $AE99
    STA L0001                            ; $AE9C
    JMP (L0000)                          ; $AE9E
LAEA1_FlyerStateWait:
    ; @AEA1 Wait for the action timer to expire, then set state 1 and start flight in mode 2.
    LDA L002B_objActTimer,x              ; $AEA1
    BNE LAED1_FlyerHandlerDone           ; $AEA3
    LDA #$01                             ; $AEA5
    STA L0080_objState,x                 ; $AEA7
    BNE LAEB1_FlyerPickMode2             ; $AEA9
LAEAB_FlyerPickMove:
    ; @AEAB Read the low 2 random bits for this slot. Both $00 and $02 select mode 2.
    LDA L0018_rngState,x                 ; $AEAB
    AND #$03                             ; $AEAD
    BNE LAEB3_FlyerSetMode               ; $AEAF
LAEB1_FlyerPickMode2:
    ; @AEB1 Use mode 2 for both the first flight and a zero draw when choosing another move.
    LDA #$02                             ; $AEB1
LAEB3_FlyerSetMode:
    ; @AEB3 Set the timer to 8 slow ticks, 16 slow ticks or 24 slow ticks, reset dive progress and aim upward at Y >= 152 px.
    STA a:L0444_flyerMode,x              ; $AEB3
    LDA L0018_rngState,x                 ; $AEB6
    AND #$18                             ; $AEB8
    BNE LAEBE                            ; $AEBA
    LDA #$18                             ; $AEBC
LAEBE:
    STA L003F_objSlowTimer,x             ; $AEBE
    LDA #$00                             ; $AEC0
    STA a:L045A_flyerDiveStep,x          ; $AEC2
    STA a:L0460_flyerDiveDir,x           ; $AEC5
    LDA L00B0_objY,x                     ; $AEC8
    CMP #$98                             ; $AECA
    BCC LAED1_FlyerHandlerDone           ; $AECC
    INC a:L0460_flyerDiveDir,x           ; $AECE
LAED1_FlyerHandlerDone:
    ; @AED1 Leave the position unchanged while waiting or setting up the next move.
    RTS                                  ; $AED1
LAED2_FlyerStateMove:
    ; @AED2 Modes 1 through 3 advance world X by 1 px plus the fractional speed for this pattern.
    LDY a:L0454_flyerPattern,x           ; $AED2
    LDA a:LA1BC_FlyerSpeed,y             ; $AED5
    JSR a:LB206_WalkStepFrac             ; $AED8
LAEDB_MoveFlyer:
    ; @AEDB Advance wave phase by the step in $0A. At 24 px or more, store the flipped direction as the new phase.
    LDA a:L0466_flyerWavePhase,x         ; $AEDB
    CLC                                  ; $AEDE
    ADC L000A                            ; $AEDF
    CMP #$18                             ; $AEE1
    BCC LAEED                            ; $AEE3
    LDA a:L044A_flyerWaveDir,x           ; $AEE5
    EOR #$01                             ; $AEE8
    STA a:L044A_flyerWaveDir,x           ; $AEEA
LAEED:
    STA a:L0466_flyerWavePhase,x         ; $AEED
    LDY a:L0454_flyerPattern,x           ; $AEF0
    LDA a:LA1C3_FlyerWaveA,y             ; $AEF3
    STA L0000                            ; $AEF6
    STA L0001                            ; $AEF8
    LDA a:L0444_flyerMode,x              ; $AEFA
    CMP #$02                             ; $AEFD
    BEQ LAF06                            ; $AEFF
    LDA a:LA1CA_FlyerWaveB,y             ; $AF01
    STA L0000                            ; $AF04
LAF06:
    LDY a:L0444_flyerMode,x              ; $AF06
    DEY                                  ; $AF09
    BEQ LAF42                            ; $AF0A
    LDA a:L045A_flyerDiveStep,x          ; $AF0C
    CLC                                  ; $AF0F
    ADC L000A                            ; $AF10
    CMP a:LA1B9_FlyerDiveLimit,y         ; $AF12
    BCC LAF2A                            ; $AF15
    LDA a:L0478_objSubStep,x             ; $AF17
    BNE LAF22                            ; $AF1A
    INC a:L0478_objSubStep,x             ; $AF1C
    JMP a:LAEAB_FlyerPickMove            ; $AF1F
LAF22:
    LDA a:L0460_flyerDiveDir,x           ; $AF22
    EOR #$01                             ; $AF25
    STA a:L0460_flyerDiveDir,x           ; $AF27
LAF2A:
    STA a:L045A_flyerDiveStep,x          ; $AF2A
    LDY #$00                             ; $AF2D
    LDA L0000                            ; $AF2F
    CLC                                  ; $AF31
    ADC a:L0480_objSubY,x                ; $AF32
    STA a:L0480_objSubY,x                ; $AF35
    BCC LAF42                            ; $AF38
    INY                                  ; $AF3A
    LDA a:L0460_flyerDiveDir,x           ; $AF3B
    BEQ LAF42                            ; $AF3E
    DEY                                  ; $AF40
    DEY                                  ; $AF41
LAF42:
    LDA L0001                            ; $AF42
    LSR a                                ; $AF44
    JSR a:LAFEA_AddFlyerWave             ; $AF45
    ; @AF48 After vertical motion, steer both wave and dive down at Y < 108 px and up at Y >= 180 px.
    LDY #$00                             ; $AF48
    LDA L00B0_objY,x                     ; $AF4A
    CMP #$6C                             ; $AF4C
    BCC LAF55                            ; $AF4E
    INY                                  ; $AF50
    CMP #$B4                             ; $AF51
    BCC LAF5F                            ; $AF53
LAF55:
    TYA                                  ; $AF55
    STA a:L045A_flyerDiveStep,x          ; $AF56
    STA a:L0460_flyerDiveDir,x           ; $AF59
    STA a:L044A_flyerWaveDir,x           ; $AF5C
LAF5F:
    LDA a:L0444_flyerMode,x              ; $AF5F
    CMP #$04                             ; $AF62
    BCS LAF7C                            ; $AF64
    LDA L003F_objSlowTimer,x             ; $AF66
    BNE LAF7D                            ; $AF68
    LDA L0018_rngState,x                 ; $AF6A
    CMP #$E0                             ; $AF6C
    BCC LAF7D                            ; $AF6E
    CMP #$F0                             ; $AF70
    BCS LAF9B                            ; $AF72
    LDA #$06                             ; $AF74
    STA a:L0444_flyerMode,x              ; $AF76
    ASL a                                ; $AF79
    STA L003F_objSlowTimer,x             ; $AF7A
LAF7C:
    RTS                                  ; $AF7C
LAF7D:
    LDA L00DF_objWorldXHi,x              ; $AF7D
    BEQ LAF91                            ; $AF7F
    CMP #$03                             ; $AF81
    BNE LAFB2                            ; $AF83
    LDA L00C0_objFacing,x                ; $AF85
    BEQ LAFB2                            ; $AF87
    LDA L00CE_objWorldX,x                ; $AF89
    CMP #$E0                             ; $AF8B
    BCS LAF9B                            ; $AF8D
    BCC LAFB2                            ; $AF8F
LAF91:
    LDA L00C0_objFacing,x                ; $AF91
    BNE LAFB2                            ; $AF93
    LDA L00CE_objWorldX,x                ; $AF95
    CMP #$40                             ; $AF97
    BCS LAFB2                            ; $AF99
LAF9B:
    ; @AF9B Start mode 4 with the speed byte at $FF and choose the wave direction using Y = 144 px as the cutoff.
    LDY #$00                             ; $AF9B
    LDA L00B0_objY,x                     ; $AF9D
    CMP #$90                             ; $AF9F
    BCC LAFA4                            ; $AFA1
    INY                                  ; $AFA3
LAFA4:
    TYA                                  ; $AFA4
    STA a:L044A_flyerWaveDir,x           ; $AFA5
    LDA #$04                             ; $AFA8
    STA a:L0444_flyerMode,x              ; $AFAA
    LDA #$FF                             ; $AFAD
    STA a:L0472_flyerState,x             ; $AFAF
LAFB2:
    RTS                                  ; $AFB2
LAFB3_FlyerStateInc:
    ; @AFB3 Mode 5 adds 10 units to the fractional speed byte and picks a new move on overflow.
    LDA #$0A                             ; $AFB3
    CLC                                  ; $AFB5
    ADC a:L0472_flyerState,x             ; $AFB6
    STA a:L0472_flyerState,x             ; $AFB9
    BCS LAFCB_FlyerCheckMode5            ; $AFBC
    BCC LAFE1_FlyerWalk                  ; $AFBE
LAFC0_FlyerStateDec:
    ; @AFC0 Mode 4 subtracts 10 units from the fractional speed byte until a borrow triggers the turn.
    LDA a:L0472_flyerState,x             ; $AFC0
    SEC                                  ; $AFC3
    SBC #$0A                             ; $AFC4
    STA a:L0472_flyerState,x             ; $AFC6
    BCS LAFE1_FlyerWalk                  ; $AFC9
LAFCB_FlyerCheckMode5:
    ; @AFCB On leaving mode 4, reverse facing and copy the new facing bit into the speed byte for mode 5.
    LDA #$05                             ; $AFCB
    CMP a:L0444_flyerMode,x              ; $AFCD
    BNE LAFD5                            ; $AFD0
    JMP a:LAEAB_FlyerPickMove            ; $AFD2
LAFD5:
    STA a:L0444_flyerMode,x              ; $AFD5
    LDA L00C0_objFacing,x                ; $AFD8
    EOR #$01                             ; $AFDA
    STA L00C0_objFacing,x                ; $AFDC
    STA a:L0472_flyerState,x             ; $AFDE
LAFE1_FlyerWalk:
    ; @AFE1 Use A as the entire fractional X speed with no whole pixel, then add a 3/4 px vertical wave step.
    LDY #$00                             ; $AFE1
    JSR a:LB208_WalkStep                 ; $AFE3
    LDY #$00                             ; $AFE6
    LDA #$C0                             ; $AFE8
LAFEA_AddFlyerWave:
    ; @AFEA On fractional carry, add or subtract 1 px from the signed Y step already supplied by the caller.
    CLC                                  ; $AFEA
    ADC a:L046C_flyerWaveFrac,x          ; $AFEB
    STA a:L046C_flyerWaveFrac,x          ; $AFEE
    BCC LAFFB                            ; $AFF1
    INY                                  ; $AFF3
    LDA a:L044A_flyerWaveDir,x           ; $AFF4
    BEQ LAFFB                            ; $AFF7
    DEY                                  ; $AFF9
    DEY                                  ; $AFFA
LAFFB:
    JMP a:LB23F_AddObjYFromY             ; $AFFB
LAFFE_FlyerStateHover:
    ; @AFFE Hold world X fixed and feed 0 px or 2 px into the wave. Change moves on timeout or a dive reversal.
    LDA L003F_objSlowTimer,x             ; $AFFE
    BEQ LB017                            ; $B000
    LDA a:L0460_flyerDiveDir,x           ; $B002
    STA L0003                            ; $B005
    LDA L0049_frameCounter               ; $B007
    AND #$02                             ; $B009
    STA L000A                            ; $B00B
    JSR a:LAEDB_MoveFlyer                ; $B00D
    LDA a:L0460_flyerDiveDir,x           ; $B010
    CMP L0003                            ; $B013
    BEQ LB055_AnimateFlip2Done           ; $B015
LB017:
    JMP a:LAEAB_FlyerPickMove            ; $B017
LB01A_MissileBackHandler:
    ; @B01A Step first. On the target page, burst at X > target going right or X <= target going left.
    JSR a:LB204_WalkStepNormal           ; $B01A
    LDA L00C0_objFacing,x                ; $B01D
    BEQ LB031                            ; $B01F
    LDA a:L04FB_missileTargetXHi,x       ; $B021
    CMP L00DF_objWorldXHi,x              ; $B024
    BNE LB049_AnimateFlip2               ; $B026
    LDA a:L04F6_missileTargetX,x         ; $B028
    CMP L00CE_objWorldX,x                ; $B02B
    BCC LB03F                            ; $B02D
    BCS LB049_AnimateFlip2               ; $B02F
LB031:
    LDA a:L04FB_missileTargetXHi,x       ; $B031
    CMP L00DF_objWorldXHi,x              ; $B034
    BNE LB049_AnimateFlip2               ; $B036
    LDA a:L04F6_missileTargetX,x         ; $B038
    CMP L00CE_objWorldX,x                ; $B03B
    BCS LB049_AnimateFlip2               ; $B03D
LB03F:
    LDA #$01                             ; $B03F
    STA L00FF_sq1SfxQueue                ; $B041
    JSR a:LB8CD_SpawnEffect              ; $B043
    JMP a:LB243_FreeObject               ; $B046
LB049_AnimateFlip2:
    ; @B049 Toggle pose bit 1 only when both low frame bits are clear.
    LDA L0049_frameCounter               ; $B049
    AND #$03                             ; $B04B
    BNE LB055_AnimateFlip2Done           ; $B04D
    LDA L00B7_objPose,x                  ; $B04F
    EOR #$02                             ; $B051
    STA L00B7_objPose,x                  ; $B053
LB055_AnimateFlip2Done:
    ; @B055 Share this exit with a hovering flyer that kept its dive direction and a burst object still falling.
    RTS                                  ; $B055
LB056_BurstObjHandler:
    ; @B056 At Y >= 120 px, wobble for 16 slow ticks before launching 3 fragments from 4 px left of the object.
    LDA a:L0478_objSubStep,x             ; $B056
    BNE LB069                            ; $B059
    JSR a:LB231_SinkObject               ; $B05B
    CMP #$78                             ; $B05E
    BCC LB055_AnimateFlip2Done           ; $B060
    LDA #$10                             ; $B062
    STA L003F_objSlowTimer,x             ; $B064
    INC a:L0478_objSubStep,x             ; $B066
LB069:
    LDA L003F_objSlowTimer,x             ; $B069
    BNE LB0A7                            ; $B06B
    LDA #$01                             ; $B06D
    STA L00FF_sq1SfxQueue                ; $B06F
    LDY #$02                             ; $B071
LB073:
    LDA L00DF_objWorldXHi,x              ; $B073
    STA L0000                            ; $B075
    LDA L00CE_objWorldX,x                ; $B077
    SEC                                  ; $B079
    SBC #$04                             ; $B07A
    STA a:L00D9,y                        ; $B07C
    BCS LB083                            ; $B07F
    DEC L0000                            ; $B081
LB083:
    LDA L0000                            ; $B083
    STA a:L00EA,y                        ; $B085
    LDA L00B0_objY,x                     ; $B088
    STA a:L0421_fragmentY,y              ; $B08A
    LDA #$01                             ; $B08D
    STA a:L0430_fragmentActive,y         ; $B08F
    LDA a:LA28B_FragmentVelA,y           ; $B092
    STA a:L0424_fragmentSpeedX,y         ; $B095
    LDA a:LA28E_FragmentVelB,y           ; $B098
    STA a:L0427_fragmentSpeedY,y         ; $B09B
    DEY                                  ; $B09E
    BPL LB073                            ; $B09F
    JSR a:LB8CD_SpawnEffect              ; $B0A1
    JMP a:LB243_FreeObject               ; $B0A4
LB0A7:
    LDA a:L03FC_burstWobble,x            ; $B0A7
    BNE LB0C8                            ; $B0AA
    LDA #$03                             ; $B0AC
    STA a:L03FC_burstWobble,x            ; $B0AE
    LDA L0019,x                          ; $B0B1
    AND #$10                             ; $B0B3
    STA L0000                            ; $B0B5
    LDA L00C0_objFacing,x                ; $B0B7
    AND #$10                             ; $B0B9
    BNE LB0C3                            ; $B0BB
    LDA L0000                            ; $B0BD
    ORA #$20                             ; $B0BF
    STA L0000                            ; $B0C1
LB0C3:
    LDA L0000                            ; $B0C3
    JMP a:LB0CE                          ; $B0C5
LB0C8:
    CMP #$01                             ; $B0C8
    BNE LB0D2                            ; $B0CA
    LDA #$01                             ; $B0CC
LB0CE:
    EOR L00C0_objFacing,x                ; $B0CE
    STA L00C0_objFacing,x                ; $B0D0
LB0D2:
    LDY #$01                             ; $B0D2
    LDA L00C0_objFacing,x                ; $B0D4
    AND #$10                             ; $B0D6
    BNE LB0E6                            ; $B0D8
    LDA L00C0_objFacing,x                ; $B0DA
    AND #$20                             ; $B0DC
    BNE LB0E2                            ; $B0DE
    LDY #$FF                             ; $B0E0
LB0E2:
    TYA                                  ; $B0E2
    JSR a:LC7A5_AddObjY                  ; $B0E3
LB0E6:
    LDY #$01                             ; $B0E6
    LDA a:L03FC_burstWobble,x            ; $B0E8
    LSR a                                ; $B0EB
    EOR L00C0_objFacing,x                ; $B0EC
    AND #$01                             ; $B0EE
    BEQ LB0F4                            ; $B0F0
    LDY #$FF                             ; $B0F2
LB0F4:
    TYA                                  ; $B0F4
    JSR a:LB220_AddObjWorldX             ; $B0F5
    LDA #$00                             ; $B0F8
    DEC a:L03FC_burstWobble,x            ; $B0FA
    BPL LB102                            ; $B0FD
    STA a:L03FC_burstWobble,x            ; $B0FF
LB102:
    RTS                                  ; $B102
LB103_DragonHandler:
    ; @B103 Wait for both timers to clear unless negative health in mode 3 starts the retreat early.
    LDY a:L04B8_objMode,x                ; $B103
    LDA L003F_objSlowTimer,x             ; $B106
    ORA L002B_objActTimer,x              ; $B108
    BNE LB12F                            ; $B10A
    LDA L00C7_objStep,x                  ; $B10C
    BEQ LB142                            ; $B10E
    LDA #$05                             ; $B110
    STA L002B_objActTimer,x              ; $B112
    CPY #$06                             ; $B114
    BEQ LB11F                            ; $B116
    CPY #$05                             ; $B118
    BEQ LB148                            ; $B11A
    JMP a:LB15D                          ; $B11C
LB11F:
    DEC L00C7_objStep,x                  ; $B11F
    LDA L00C7_objStep,x                  ; $B121
    BEQ LB12C                            ; $B123
    CMP #$04                             ; $B125
    BNE LB15C                            ; $B127
    JMP a:LB1C9_HideObject               ; $B129
LB12C:
    JMP a:LB243_FreeObject               ; $B12C
LB12F:
    CPY #$06                             ; $B12F
    BEQ LB15C                            ; $B131
    LDA a:L04A0_objHealth,x              ; $B133
    BPL LB15C                            ; $B136
    CPY #$03                             ; $B138
    BNE LB15C                            ; $B13A
    LDA #$00                             ; $B13C
    STA L003F_objSlowTimer,x             ; $B13E
    BEQ LB16C                            ; $B140
LB142:
    LDA a:LA1D1_DragonStepCount,y        ; $B142
    STA L00C7_objStep,x                  ; $B145
    RTS                                  ; $B147
LB148:
    DEC L00C7_objStep,x                  ; $B148
    LDA L00C7_objStep,x                  ; $B14A
    BEQ LB153                            ; $B14C
    CMP #$03                             ; $B14E
    BEQ LB1A1_ShowObject                 ; $B150
    RTS                                  ; $B152
LB153:
    LDA #$03                             ; $B153
    STA a:L04B8_objMode,x                ; $B155
    LDA #$02                             ; $B158
    STA L003F_objSlowTimer,x             ; $B15A
LB15C:
    RTS                                  ; $B15C
LB15D:
    LDY L00C7_objStep,x                  ; $B15D
    LDA a:LA226_DragonStepTime,y         ; $B15F
    STA L002B_objActTimer,x              ; $B162
    DEC L00C7_objStep,x                  ; $B164
    BNE LB175_DragonDone                 ; $B166
    LDA #$03                             ; $B168
    STA L003F_objSlowTimer,x             ; $B16A
LB16C:
    LDA #$06                             ; $B16C
    STA a:L04B8_objMode,x                ; $B16E
    LDA #$00                             ; $B171
    STA L00C7_objStep,x                  ; $B173
LB175_DragonDone:
    ; @B175 End the dragon step here. A falling ball also takes this exit while its updated Y is below 170 px.
    RTS                                  ; $B175
LB176_DragonBallHandler:
    ; @B176 Apply the fall before checking Y so landing at exactly 170 px opens the ball immediately.
    JSR a:LB231_SinkObject               ; $B176
    CMP #$AA                             ; $B179
    BCC LB175_DragonDone                 ; $B17B
LB17D_DragonBallOpen:
    ; @B17D Reuse the ball or Wizard missile slot for a hidden type $0E dragon at Y = 137 px with 7 steps in mode 5.
    LDA #$01                             ; $B17D
    STA L00FF_sq1SfxQueue                ; $B17F
    LSR a                                ; $B181
    STA L00B7_objPose,x                  ; $B182
    LDA #$0E                             ; $B184
    STA L0087_objType,x                  ; $B186
    LSR a                                ; $B188
    STA L00C7_objStep,x                  ; $B189
    LDA #$05                             ; $B18B
    STA a:L04B8_objMode,x                ; $B18D
    LDA #$89                             ; $B190
    BNE LB1C7_HideObjectAtY              ; $B192
LB194_PotHandler:
    ; @B194 Once the landing timer expires, clear the step and advance from type $0F to snake type $10 in place.
    LDA a:L0478_objSubStep,x             ; $B194
    BEQ LB1AD_PotFall                    ; $B197
    LDA L002B_objActTimer,x              ; $B199
    BNE LB1CF_HideObjectDone             ; $B19B
    STA L00C7_objStep,x                  ; $B19D
    INC L0087_objType,x                  ; $B19F
LB1A1_ShowObject:
    ; @B1A1 Clear state bit 3 to restore the main sprite, then refresh facing from the saved side.
    LDA L0080_objState,x                 ; $B1A1
    AND #$F7                             ; $B1A3
    STA L0080_objState,x                 ; $B1A5
LB1A7_FacePlayer:
    ; @B1A7 Copy the saved side. A tie faces right because the side test at $BA25 includes equality.
    LDA a:L04EA_objLeftOfPlayer,x        ; $B1A7
    STA L00C0_objFacing,x                ; $B1AA
    RTS                                  ; $B1AC
LB1AD_PotFall:
    ; @B1AD At Y >= 170 px, snap the pot to Y = 168 px and start a 14-tick wait with the main sprite hidden.
    JSR a:LB231_SinkObject               ; $B1AD
    CMP #$AA                             ; $B1B0
    BCC LB1CF_HideObjectDone             ; $B1B2
    LDA #$02                             ; $B1B4
    STA L00FF_sq1SfxQueue                ; $B1B6
    LSR a                                ; $B1B8
    STA L00C7_objStep,x                  ; $B1B9
    STA a:L04B8_objMode,x                ; $B1BB
    STA a:L0478_objSubStep,x             ; $B1BE
    LDA #$0E                             ; $B1C1
    STA L002B_objActTimer,x              ; $B1C3
    LDA #$A8                             ; $B1C5
LB1C7_HideObjectAtY:
    ; @B1C7 Use the Y coordinate in A for the transition before hiding the main sprite.
    STA L00B0_objY,x                     ; $B1C7
LB1C9_HideObject:
    ; @B1C9 Set state bit 3 to skip the main sprite. The draw pass can still render a nonzero animation step.
    LDA L0080_objState,x                 ; $B1C9
    ORA #$08                             ; $B1CB
    STA L0080_objState,x                 ; $B1CD
LB1CF_HideObjectDone:
    ; @B1CF Keep the pot type while it falls or waits for its landing timer.
    RTS                                  ; $B1CF
LB1D0_BecomeSnake:
    ; @B1D0 The Wizard missile can switch directly to snake type $10 and face Thomas without a pot delay.
    LDA #$10                             ; $B1D0
    STA L0087_objType,x                  ; $B1D2
    BNE LB1A7_FacePlayer                 ; $B1D4
LB1D6_SnakeHandler:
    ; @B1D6 Select the pose with frame bit 3 and advance by 1 px plus 169/256 px per update.
    LDA L0049_frameCounter               ; $B1D6
    LSR a                                ; $B1D8
    LSR a                                ; $B1D9
    LSR a                                ; $B1DA
    AND #$01                             ; $B1DB
    STA L00B7_objPose,x                  ; $B1DD
    LDA #$A9                             ; $B1DF
    BNE LB206_WalkStepFrac               ; $B1E1
LB1E3_AnimateWalker:
    ; @B1E3 Set pose bit 1 on screen page 1 when the stored distance byte is below $40. Toggle bit 0 every 6 ticks.
    LDA L009F_objXHi,x                   ; $B1E3
    CMP #$01                             ; $B1E5
    BNE LB1F6                            ; $B1E7
    LDA a:L04DC_objDistance,x            ; $B1E9
    CMP #$40                             ; $B1EC
    BCS LB1F6                            ; $B1EE
    LDA L00B7_objPose,x                  ; $B1F0
    ORA #$02                             ; $B1F2
    STA L00B7_objPose,x                  ; $B1F4
LB1F6:
    LDA L002B_objActTimer,x              ; $B1F6
    BNE LB204_WalkStepNormal             ; $B1F8
    LDA #$06                             ; $B1FA
    STA L002B_objActTimer,x              ; $B1FC
    LDA L00B7_objPose,x                  ; $B1FE
    EOR #$01                             ; $B200
    STA L00B7_objPose,x                  ; $B202
LB204_WalkStepNormal:
    ; @B204 Walkers and type $0B missiles add 136/256 px to the 1 px base step on each call.
    LDA #$88                             ; $B204
LB206_WalkStepFrac:
    ; @B206 Keep the fraction in A and start Y at 1 px. A carry from the subpixel sum adds another pixel.
    LDY #$01                             ; $B206
LB208_WalkStep:
    ; @B208 Add A to the X fraction and carry into Y. Save the whole step before applying the facing sign.
    CLC                                  ; $B208
    ADC a:L0498_objSubX,x                ; $B209
    STA a:L0498_objSubX,x                ; $B20C
    BCC LB212                            ; $B20F
    INY                                  ; $B211
LB212:
    STY L000A                            ; $B212
    STY L006E_lastStep                   ; $B214
    LDA L00C0_objFacing,x                ; $B216
    BNE LB21F_AddObjWorldXY              ; $B218
    TYA                                  ; $B21A
    EOR #$FF                             ; $B21B
    TAY                                  ; $B21D
    INY                                  ; $B21E
LB21F_AddObjWorldXY:
    ; @B21F Treat register Y as a signed horizontal step. The vertical coordinate stays unchanged.
    TYA                                  ; $B21F
LB220_AddObjWorldX:
    ; @B220 Sign-extend A into the world X high byte, then add the low byte and propagate its carry.
    CMP #$00                             ; $B220
    BPL LB226                            ; $B222
    DEC L00DF_objWorldXHi,x              ; $B224
LB226:
    CLC                                  ; $B226
    ADC L00CE_objWorldX,x                ; $B227
    STA L00CE_objWorldX,x                ; $B229
    BCC LB22F                            ; $B22B
    INC L00DF_objWorldXHi,x              ; $B22D
LB22F:
    CLC                                  ; $B22F
    RTS                                  ; $B230
LB231_SinkObject:
    ; @B231 Add 255/256 px to the sinking fraction. Move down 1 px plus another 1 px on carry.
    LDY #$01                             ; $B231
    LDA #$FF                             ; $B233
    CLC                                  ; $B235
    ADC a:L0480_objSubY,x                ; $B236
    STA a:L0480_objSubY,x                ; $B239
    BCC LB23F_AddObjYFromY               ; $B23C
    INY                                  ; $B23E
LB23F_AddObjYFromY:
    ; @B23F Pass the vertical step in register Y to the byte addition at $C7A5.
    TYA                                  ; $B23F
    JMP a:LC7A5_AddObjY                  ; $B240
LB243_FreeObject:
    ; @B243 Slot 5 clears the boss flag. Slot 6 starts the loss sequence or returns a demo to the title.
    CPX #$05                             ; $B243
    BCC LB276                            ; $B245
    BNE LB253                            ; $B247
    LDA #$00                             ; $B249
    STA L00D3                            ; $B24B
    STA L00E4                            ; $B24D
    STA L007E_bossActive                 ; $B24F
    BEQ LB292                            ; $B251
LB253:
    LDA a:L0537_demoMode                 ; $B253
    BEQ LB25B                            ; $B256
    JMP a:L894F_BackToTitle              ; $B258
LB25B:
    JSR a:L8DDC_ScriptFloorMarker        ; $B25B
    LDX #$06                             ; $B25E
    LDA #$10                             ; $B260
    STA L0036_modeWaitTimer              ; $B262
    STA a:L0388_playerLost               ; $B264
    LDA #$00                             ; $B267
    STA L0064_playerEdgeX                ; $B269
    STA L0062_playerEdgeXHi              ; $B26B
    LDA a:L0368_timeOver                 ; $B26D
    BEQ LB276                            ; $B270
    LDA #$0D                             ; $B272
    STA L0052_ppuJob                     ; $B274
LB276:
    ; @B276 Removing a kind below 3 decrements the live count. Kind 2 also toggles its thrower side bit.
    LDA L0087_objType,x                  ; $B276
    CMP #$03                             ; $B278
    BCS LB292                            ; $B27A
    DEC a:L037C_liveEnemies              ; $B27C
    CMP #$02                             ; $B27F
    BNE LB292                            ; $B281
    LDA L0080_objState,x                 ; $B283
    LSR a                                ; $B285
    AND #$01                             ; $B286
    TAY                                  ; $B288
    LDA a:L0380_throwerSides             ; $B289
    EOR a:L9B5D_BitMasks,y               ; $B28C
    STA a:L0380_throwerSides             ; $B28F
LB292:
    LDA #$7F                             ; $B292
    STA L00DF_objWorldXHi,x              ; $B294
    LDA #$00                             ; $B296
    STA L009F_objXHi,x                   ; $B298
    STA L0080_objState,x                 ; $B29A
    STA L0087_objType,x                  ; $B29C
    STA L00B7_objPose,x                  ; $B29E
    STA L00C7_objStep,x                  ; $B2A0
    STA a:L0490_objWasHit,x              ; $B2A2
    STA L00C0_objFacing,x                ; $B2A5
    STA a:L04A8_objHitFacing,x           ; $B2A7
    STA L003F_objSlowTimer,x             ; $B2AA
    CPX #$05                             ; $B2AC
    BCS LB2B9                            ; $B2AE
    STA a:L04A0_objHealth,x              ; $B2B0
    STA a:L045A_flyerDiveStep,x          ; $B2B3
    STA a:L0410_hopState,x               ; $B2B6
LB2B9:
    RTS                                  ; $B2B9
LB2BA_DrawPlayerOnly:
    ; @B2BA Set up a short pass that checks slot 0 first and player slot 6 second.
    LDA #$06                             ; $B2BA
    STA a:L03C2_drawOrder                ; $B2BC
    LDA #$00                             ; $B2BF
    STA a:L03C3                          ; $B2C1
    LDX #$01                             ; $B2C4
    BNE LB2CA_DrawObjectLoop             ; $B2C6
LB2C8_DrawObjects:
    ; @B2C8 Start at draw index 6 and visit all seven entries in reverse order.
    LDX #$06                             ; $B2C8
LB2CA_DrawObjectLoop:
    ; @B2CA Skip inactive slots. State bit 3 bypasses the body and goes straight to the extra sprite check.
    STX a:L037D_drawIndex                ; $B2CA
    LDA a:L03C2_drawOrder,x              ; $B2CD
    TAX                                  ; $B2D0
    LDA L0080_objState,x                 ; $B2D1
    BEQ LB34B_DrawObjectNext             ; $B2D3
    AND #$08                             ; $B2D5
    BNE LB33D_DrawObjectExtra            ; $B2D7
    LDY L0087_objType,x                  ; $B2D9
    BNE LB2E9                            ; $B2DB
    LDA L00B7_objPose,x                  ; $B2DD
    CMP #$09                             ; $B2DF
    BEQ LB2E6                            ; $B2E1
    JMP a:LB62A_DrawGripper              ; $B2E3
LB2E6:
    JMP a:LB714_DrawGripperDown          ; $B2E6
LB2E9:
    CPY #$0C                             ; $B2E9
    BCS LB355_DrawSmallObject            ; $B2EB
    CPY #$0A                             ; $B2ED
    BEQ LB2F5                            ; $B2EF
    CPY #$0B                             ; $B2F1
    BNE LB2F8_DrawObjectAttr             ; $B2F3
LB2F5:
    JMP a:LB467_DrawObjectSprites        ; $B2F5
LB2F8_DrawObjectAttr:
    ; @B2F8 Use kind for the X offset and animation table, pose for the sprite pattern and facing for the flip.
    LDA L00C0_objFacing,x                ; $B2F8
    BEQ LB2FE                            ; $B2FA
    LDA #$40                             ; $B2FC
LB2FE:
    ORA a:LA130_ObjSprAttr,y             ; $B2FE
    STA L0005                            ; $B301
    LDA L009F_objXHi,x                   ; $B303
    STA L0001                            ; $B305
    LDA L008E_objX,x                     ; $B307
    SEC                                  ; $B309
    SBC a:LA14F_ObjSprOffsetX,y          ; $B30A
    STA L0000                            ; $B30D
    BCS LB313                            ; $B30F
    DEC L0001                            ; $B311
LB313:
    LDA L00B0_objY,x                     ; $B313
    STA L0002                            ; $B315
    TYA                                  ; $B317
    ASL a                                ; $B318
    TAY                                  ; $B319
    LDA a:L9BD2_ObjectAnimSets,y         ; $B31A
    STA L0007                            ; $B31D
    INY                                  ; $B31F
    LDA a:L9BD2_ObjectAnimSets,y         ; $B320
    STA L0008                            ; $B323
    LDA L00B7_objPose,x                  ; $B325
    ASL a                                ; $B327
    TAY                                  ; $B328
    LDA (L0007),y                        ; $B329
    STA L0003                            ; $B32B
    INY                                  ; $B32D
    LDA (L0007),y                        ; $B32E
    STA L0004                            ; $B330
    LDA L004B_sprLenA                    ; $B332
    STA L0006                            ; $B334
    JSR a:L8EC6_DrawMetasprite           ; $B336
    LDA L0006                            ; $B339
    STA L004B_sprLenA                    ; $B33B
LB33D_DrawObjectExtra:
    ; @B33D Recover the slot from the saved draw index. A nonzero step requests extra sprites.
    LDX a:L037D_drawIndex                ; $B33D
    LDA a:L03C2_drawOrder,x              ; $B340
    TAX                                  ; $B343
    LDY L00C7_objStep,x                  ; $B344
    BEQ LB34B_DrawObjectNext             ; $B346
    JMP a:LB4BE_DrawObjectState          ; $B348
LB34B_DrawObjectNext:
    ; @B34B Decrement the saved draw index independently of the slot number. Stop when it wraps to $FF.
    LDX a:L037D_drawIndex                ; $B34B
    DEX                                  ; $B34E
    BMI LB354                            ; $B34F
    JMP a:LB2CA_DrawObjectLoop           ; $B351
LB354:
    RTS                                  ; $B354
LB355_DrawSmallObject:
    ; @B355 Kinds $0C and $0F clip each column separately. Kind $0D tests the anchor once for all four sprites.
    BEQ LB362                            ; $B355
    CPY #$0D                             ; $B357
    BEQ LB37D                            ; $B359
    CPY #$0F                             ; $B35B
    BEQ LB3D0                            ; $B35D
    JMP a:LB2F8_DrawObjectAttr           ; $B35F
LB362:
    LDA #$E3                             ; $B362
    STA L0002                            ; $B364
    STA L0003                            ; $B366
    LDA #$23                             ; $B368
    STA L0004                            ; $B36A
    ORA #$40                             ; $B36C
    STA L0006                            ; $B36E
    ORA #$80                             ; $B370
    STA L0007                            ; $B372
    LDA L0004                            ; $B374
    ORA #$80                             ; $B376
    STA L0005                            ; $B378
    JMP a:LB3E7                          ; $B37A
LB37D:
    LDA L009F_objXHi,x                   ; $B37D
    CMP #$01                             ; $B37F
    BNE LB3CD                            ; $B381
    LDY L004B_sprLenA                    ; $B383
    LDA L00B0_objY,x                     ; $B385
    STA a:L0600_sprListA,y               ; $B387
    STA a:L0604,y                        ; $B38A
    CLC                                  ; $B38D
    ADC #$08                             ; $B38E
    STA a:L0608,y                        ; $B390
    STA a:L060C,y                        ; $B393
    LDA #$D9                             ; $B396
    STA a:L0601,y                        ; $B398
    STA a:L060D,y                        ; $B39B
    LDA #$DA                             ; $B39E
    STA a:L0605,y                        ; $B3A0
    STA a:L0609,y                        ; $B3A3
    LDA #$21                             ; $B3A6
    STA a:L0602,y                        ; $B3A8
    STA a:L060A,y                        ; $B3AB
    ORA #$C0                             ; $B3AE
    STA a:L0606,y                        ; $B3B0
    STA a:L060E,y                        ; $B3B3
    LDA L008E_objX,x                     ; $B3B6
    STA a:L0607,y                        ; $B3B8
    STA a:L060F,y                        ; $B3BB
    SEC                                  ; $B3BE
    SBC #$08                             ; $B3BF
    STA a:L0603,y                        ; $B3C1
    STA a:L060B,y                        ; $B3C4
    TYA                                  ; $B3C7
    CLC                                  ; $B3C8
    ADC #$10                             ; $B3C9
    STA L004B_sprLenA                    ; $B3CB
LB3CD:
    JMP a:LB33D_DrawObjectExtra          ; $B3CD
LB3D0:
    LDA #$E1                             ; $B3D0
    STA L0002                            ; $B3D2
    LDA #$E2                             ; $B3D4
    STA L0003                            ; $B3D6
    LDA #$23                             ; $B3D8
    STA L0004                            ; $B3DA
    STA L0005                            ; $B3DC
    ORA #$40                             ; $B3DE
    STA L0006                            ; $B3E0
    STA L0007                            ; $B3E2
    JMP a:LB3E7                          ; $B3E4
LB3E7:
    LDA L00B0_objY,x                     ; $B3E7
    STA L0001                            ; $B3E9
    LDA L009F_objXHi,x                   ; $B3EB
    STA L000F                            ; $B3ED
    LDA L008E_objX,x                     ; $B3EF
    SEC                                  ; $B3F1
    SBC #$08                             ; $B3F2
    STA L0000                            ; $B3F4
    BCS LB3FA                            ; $B3F6
    DEC L000F                            ; $B3F8
LB3FA:
    LDA L000F                            ; $B3FA
    CMP #$01                             ; $B3FC
    BNE LB42F                            ; $B3FE
    LDY L004B_sprLenA                    ; $B400
    LDA L0001                            ; $B402
    STA a:L0600_sprListA,y               ; $B404
    CLC                                  ; $B407
    ADC #$08                             ; $B408
    STA a:L0604,y                        ; $B40A
    LDA L0002                            ; $B40D
    STA a:L0601,y                        ; $B40F
    LDA L0003                            ; $B412
    STA a:L0605,y                        ; $B414
    LDA L0004                            ; $B417
    STA a:L0602,y                        ; $B419
    LDA L0005                            ; $B41C
    STA a:L0606,y                        ; $B41E
    LDA L0000                            ; $B421
    STA a:L0603,y                        ; $B423
    STA a:L0607,y                        ; $B426
    TYA                                  ; $B429
    CLC                                  ; $B42A
    ADC #$08                             ; $B42B
    STA L004B_sprLenA                    ; $B42D
LB42F:
    LDA L009F_objXHi,x                   ; $B42F
    CMP #$01                             ; $B431
    BNE LB464                            ; $B433
    LDY L004B_sprLenA                    ; $B435
    LDA L0001                            ; $B437
    STA a:L0600_sprListA,y               ; $B439
    CLC                                  ; $B43C
    ADC #$08                             ; $B43D
    STA a:L0604,y                        ; $B43F
    LDA L0002                            ; $B442
    STA a:L0601,y                        ; $B444
    LDA L0003                            ; $B447
    STA a:L0605,y                        ; $B449
    LDA L0006                            ; $B44C
    STA a:L0602,y                        ; $B44E
    LDA L0007                            ; $B451
    STA a:L0606,y                        ; $B453
    LDA L008E_objX,x                     ; $B456
    STA a:L0603,y                        ; $B458
    STA a:L0607,y                        ; $B45B
    TYA                                  ; $B45E
    CLC                                  ; $B45F
    ADC #$08                             ; $B460
    STA L004B_sprLenA                    ; $B462
LB464:
    JMP a:LB33D_DrawObjectExtra          ; $B464
LB467_DrawObjectSprites:
    ; @B467 Draw kinds $0A and $0B as two adjacent tiles. Facing changes both tile order and horizontal flip.
    LDA #$01                             ; $B467
    STA L0004                            ; $B469
    LDY L004B_sprLenA                    ; $B46B
    LDA L00B7_objPose,x                  ; $B46D
    CLC                                  ; $B46F
    ADC #$DE                             ; $B470
    STA L0002                            ; $B472
    LDA L00C0_objFacing,x                ; $B474
    BEQ LB47C                            ; $B476
    DEC L0002                            ; $B478
    LDA #$40                             ; $B47A
LB47C:
    ORA #$03                             ; $B47C
    STA L0003                            ; $B47E
    LDA L009F_objXHi,x                   ; $B480
    STA L0001                            ; $B482
    LDA L008E_objX,x                     ; $B484
LB486:
    STA a:L0603,y                        ; $B486
    LDA L0001                            ; $B489
    CMP #$01                             ; $B48B
    BNE LB4A2                            ; $B48D
    LDA L00B0_objY,x                     ; $B48F
    STA a:L0600_sprListA,y               ; $B491
    LDA L0002                            ; $B494
    STA a:L0601,y                        ; $B496
    LDA L0003                            ; $B499
    STA a:L0602,y                        ; $B49B
    INY                                  ; $B49E
    INY                                  ; $B49F
    INY                                  ; $B4A0
    INY                                  ; $B4A1
LB4A2:
    DEC L0002                            ; $B4A2
    LDA L00C0_objFacing,x                ; $B4A4
    BEQ LB4AC                            ; $B4A6
    INC L0002                            ; $B4A8
    INC L0002                            ; $B4AA
LB4AC:
    LDA L008E_objX,x                     ; $B4AC
    SEC                                  ; $B4AE
    SBC #$08                             ; $B4AF
    BCS LB4B5                            ; $B4B1
    DEC L0001                            ; $B4B3
LB4B5:
    DEC L0004                            ; $B4B5
    BPL LB486                            ; $B4B7
    STY L004B_sprLenA                    ; $B4B9
    JMP a:LB34B_DrawObjectNext           ; $B4BB
LB4BE_DrawObjectState:
    ; @B4BE Append extras to list B. Mode 3 draws dragon breath in up to four vertically mirrored pairs.
    LDA a:L04B8_objMode,x                ; $B4BE
    CMP #$01                             ; $B4C1
    BNE LB4C8                            ; $B4C3
    JMP a:LB5E7                          ; $B4C5
LB4C8:
    CMP #$03                             ; $B4C8
    BEQ LB4CF                            ; $B4CA
    JMP a:LB560                          ; $B4CC
LB4CF:
    LDY L0087_objType,x                  ; $B4CF
    LDA a:LA130_ObjSprAttr,y             ; $B4D1
    LDY L00C0_objFacing,x                ; $B4D4
    BEQ LB4DA                            ; $B4D6
    ORA #$40                             ; $B4D8
LB4DA:
    STA L0002                            ; $B4DA
    ORA #$80                             ; $B4DC
    STA L0006                            ; $B4DE
    LDY L00C7_objStep,x                  ; $B4E0
    DEY                                  ; $B4E2
    LDA #$03                             ; $B4E3
    STA L0004                            ; $B4E5
    LDA L009F_objXHi,x                   ; $B4E7
    STA L0001                            ; $B4E9
    LDA L00C0_objFacing,x                ; $B4EB
    BNE LB4FB                            ; $B4ED
    LDA a:LA21C_DragonBreathTileL,y      ; $B4EF
    STA L0005                            ; $B4F2
    LDA a:LA212_DragonBreathDXLeft,y     ; $B4F4
    STA L0000                            ; $B4F7
    BNE LB507                            ; $B4F9
LB4FB:
    LDA a:LA221_DragonBreathTileR,y      ; $B4FB
    STA L0005                            ; $B4FE
    LDA a:LA217_DragonBreathDXRight,y    ; $B500
    STA L0000                            ; $B503
    INC L0001                            ; $B505
LB507:
    LDA L008E_objX,x                     ; $B507
    SEC                                  ; $B509
    SBC L0000                            ; $B50A
    STA L0000                            ; $B50C
    BCS LB512                            ; $B50E
    DEC L0001                            ; $B510
LB512:
    LDA #$8E                             ; $B512
    STA L0003                            ; $B514
    LDA L0001                            ; $B516
    CMP #$01                             ; $B518
    BNE LB54C                            ; $B51A
    LDX L004C_sprLenB                    ; $B51C
    LDA L0003                            ; $B51E
    STA a:L06D0_sprListB,x               ; $B520
    CLC                                  ; $B523
    ADC #$08                             ; $B524
    STA a:L06D4,x                        ; $B526
    LDY L0005                            ; $B529
    LDA a:LA20A_DragonBreathTiles,y      ; $B52B
    STA a:L06D1,x                        ; $B52E
    STA a:L06D5,x                        ; $B531
    LDA L0002                            ; $B534
    STA a:L06D2,x                        ; $B536
    LDA L0006                            ; $B539
    STA a:L06D6,x                        ; $B53B
    LDA L0000                            ; $B53E
    STA a:L06D3,x                        ; $B540
    STA a:L06D7,x                        ; $B543
    TXA                                  ; $B546
    CLC                                  ; $B547
    ADC #$08                             ; $B548
    STA L004C_sprLenB                    ; $B54A
LB54C:
    LDA L0000                            ; $B54C
    CLC                                  ; $B54E
    ADC #$08                             ; $B54F
    STA L0000                            ; $B551
    BCC LB557                            ; $B553
    INC L0001                            ; $B555
LB557:
    INC L0005                            ; $B557
    DEC L0004                            ; $B559
    BPL LB512                            ; $B55B
    JMP a:LB34B_DrawObjectNext           ; $B55D
LB560:
    DEY                                  ; $B560
    CMP #$05                             ; $B561
    BEQ LB57F                            ; $B563
    CMP #$06                             ; $B565
    BEQ LB574                            ; $B567
    LDA a:LA24F_SmokeRec2,y              ; $B569
    STA L0006                            ; $B56C
    LDA a:LA256_SmokeY2,y                ; $B56E
    JMP a:LB587                          ; $B571
LB574:
    LDA a:LA264_SmokeRec6,y              ; $B574
    STA L0006                            ; $B577
    LDA a:LA271_SmokeY6,y                ; $B579
    JMP a:LB587                          ; $B57C
LB57F:
    LDA a:LA25D_SmokeRec5,y              ; $B57F
    STA L0006                            ; $B582
    LDA a:LA26A_SmokeY5,y                ; $B584
LB587:
    CLC                                  ; $B587
    ADC L00B0_objY,x                     ; $B588
    STA L0002                            ; $B58A
    LDA #$01                             ; $B58C
    STA L0004                            ; $B58E
    LDA #$00                             ; $B590
    STA L0007                            ; $B592
    LDA L009F_objXHi,x                   ; $B594
    STA L0001                            ; $B596
    LDA L008E_objX,x                     ; $B598
LB59A:
    STA L0000                            ; $B59A
    LDA L0007                            ; $B59C
    EOR #$40                             ; $B59E
    STA L0007                            ; $B5A0
    LDX L0006                            ; $B5A2
    LDY L0001                            ; $B5A4
    DEY                                  ; $B5A6
    BNE LB5D9                            ; $B5A7
    LDA L0002                            ; $B5A9
    STA L0003                            ; $B5AB
    LDY L004C_sprLenB                    ; $B5AD
    LDA a:LA22D_SmokeColumns,x           ; $B5AF
    STA L0005                            ; $B5B2
LB5B4:
    LDA L0003                            ; $B5B4
    STA a:L06D0_sprListB,y               ; $B5B6
    CLC                                  ; $B5B9
    ADC #$08                             ; $B5BA
    STA L0003                            ; $B5BC
    INY                                  ; $B5BE
    LDA a:LA22E_SmokeTiles,x             ; $B5BF
    STA a:L06D0_sprListB,y               ; $B5C2
    INY                                  ; $B5C5
    INX                                  ; $B5C6
    LDA L0007                            ; $B5C7
    STA a:L06D0_sprListB,y               ; $B5C9
    INY                                  ; $B5CC
    LDA L0000                            ; $B5CD
    STA a:L06D0_sprListB,y               ; $B5CF
    INY                                  ; $B5D2
    DEC L0005                            ; $B5D3
    BNE LB5B4                            ; $B5D5
    STY L004C_sprLenB                    ; $B5D7
LB5D9:
    SEC                                  ; $B5D9
    SBC #$08                             ; $B5DA
    BCS LB5E0                            ; $B5DC
    DEC L0001                            ; $B5DE
LB5E0:
    DEC L0004                            ; $B5E0
    BPL LB59A                            ; $B5E2
    JMP a:LB34B_DrawObjectNext           ; $B5E4
LB5E7:
    LDY L004C_sprLenB                    ; $B5E7
    LDA #$41                             ; $B5E9
    STA L0003                            ; $B5EB
    LDA L009F_objXHi,x                   ; $B5ED
    STA L0001                            ; $B5EF
    LDA L008E_objX,x                     ; $B5F1
    LDX #$01                             ; $B5F3
LB5F5:
    STA L0000                            ; $B5F5
    STA a:L06D3,y                        ; $B5F7
    LDA L0001                            ; $B5FA
    CMP #$01                             ; $B5FC
    BNE LB613                            ; $B5FE
    LDA #$AF                             ; $B600
    STA a:L06D0_sprListB,y               ; $B602
    LDA #$E7                             ; $B605
    STA a:L06D1,y                        ; $B607
    LDA L0003                            ; $B60A
    STA a:L06D2,y                        ; $B60C
    INY                                  ; $B60F
    INY                                  ; $B610
    INY                                  ; $B611
    INY                                  ; $B612
LB613:
    LDA L0003                            ; $B613
    EOR #$40                             ; $B615
    STA L0003                            ; $B617
    LDA L0000                            ; $B619
    SEC                                  ; $B61B
    SBC #$08                             ; $B61C
    BCS LB622                            ; $B61E
    DEC L0001                            ; $B620
LB622:
    DEX                                  ; $B622
    BPL LB5F5                            ; $B623
    STY L004C_sprLenB                    ; $B625
    JMP a:LB34B_DrawObjectNext           ; $B627
LB62A_DrawGripper:
    ; @B62A Build the gripper from one or two columns of five tiles. Facing and edge clipping select the columns.
    LDY L009F_objXHi,x                   ; $B62A
    DEY                                  ; $B62C
    BEQ LB632                            ; $B62D
LB62F:
    JMP a:LB34B_DrawObjectNext           ; $B62F
LB632:
    LDA L00B0_objY,x                     ; $B632
    CLC                                  ; $B634
    ADC #$08                             ; $B635
    STA L000A                            ; $B637
    LDA L00B7_objPose,x                  ; $B639
    TAY                                  ; $B63B
    LDA a:L9FD0_GripperPoseTiles,y       ; $B63C
    LDY L00C0_objFacing,x                ; $B63F
    BEQ LB64F                            ; $B641
    CMP #$4B                             ; $B643
    BEQ LB64D                            ; $B645
    CMP #$5F                             ; $B647
    BEQ LB64D                            ; $B649
    ADC #$05                             ; $B64B
LB64D:
    LDY #$40                             ; $B64D
LB64F:
    STY L0000                            ; $B64F
    TAY                                  ; $B651
    LDA L00C0_objFacing,x                ; $B652
    BNE LB65C                            ; $B654
    LDA L008E_objX,x                     ; $B656
    CMP #$08                             ; $B658
    BCC LB62F                            ; $B65A
LB65C:
    LDA L008E_objX,x                     ; $B65C
    SEC                                  ; $B65E
    SBC #$08                             ; $B65F
    STA L0001                            ; $B661
    LDX #$05                             ; $B663
    CPY #$4B                             ; $B665
    BEQ LB67E                            ; $B667
    CPY #$5F                             ; $B669
    BEQ LB67E                            ; $B66B
    LDX #$0A                             ; $B66D
    CMP #$F0                             ; $B66F
    BCC LB67E                            ; $B671
    LDX #$05                             ; $B673
    CMP #$F8                             ; $B675
    BCC LB67E                            ; $B677
    TYA                                  ; $B679
    CLC                                  ; $B67A
    ADC #$05                             ; $B67B
    TAY                                  ; $B67D
LB67E:
    STX L0002                            ; $B67E
    CPX #$05                             ; $B680
    BNE LB68F                            ; $B682
    LDA L0000                            ; $B684
    BEQ LB68F                            ; $B686
    LDA L0001                            ; $B688
    CLC                                  ; $B68A
    ADC #$08                             ; $B68B
    STA L0001                            ; $B68D
LB68F:
    LDX L004B_sprLenA                    ; $B68F
    LDA L000A                            ; $B691
LB693:
    STA a:L0600_sprListA,x               ; $B693
    CLC                                  ; $B696
    ADC #$08                             ; $B697
    STA L000B                            ; $B699
    INX                                  ; $B69B
    LDA a:L9FD9_GripperTiles,y           ; $B69C
    STA a:L0600_sprListA,x               ; $B69F
    INX                                  ; $B6A2
    LDA L0000                            ; $B6A3
    ORA #$02                             ; $B6A5
    STA a:L0600_sprListA,x               ; $B6A7
    INX                                  ; $B6AA
    LDA L0001                            ; $B6AB
    STA a:L0600_sprListA,x               ; $B6AD
    INX                                  ; $B6B0
    INY                                  ; $B6B1
    LDA L0002                            ; $B6B2
    CMP #$06                             ; $B6B4
    BNE LB6C2                            ; $B6B6
    LDA L0001                            ; $B6B8
    ADC #$07                             ; $B6BA
    STA L0001                            ; $B6BC
    LDA L000A                            ; $B6BE
    STA L000B                            ; $B6C0
LB6C2:
    LDA L000B                            ; $B6C2
    DEC L0002                            ; $B6C4
    BNE LB693                            ; $B6C6
    STX L004B_sprLenA                    ; $B6C8
    JMP a:LB34B_DrawObjectNext           ; $B6CA

; $B6CD data
LB6CD_GripperDownEnd:
LB6D0_GripperDownEndL = * + 3
LB6D4_GripperDownSprites = * + 7
    .incbin "assets.bin", 5249, 71

; $B714 code
LB714_DrawGripperDown:
    ; @B714 For pose 9, use facing and distance to the edge to trim the sprite list, then read it backwards.
    LDY L009F_objXHi,x                   ; $B714
    DEY                                  ; $B716
    BNE LB786                            ; $B717
    LDA L00B0_objY,x                     ; $B719
    STA L0001                            ; $B71B
    LDA L00C0_objFacing,x                ; $B71D
    BNE LB73C                            ; $B71F
    LDA a:LB6CD_GripperDownEnd           ; $B721
    STA L000E                            ; $B724
    LDA #$02                             ; $B726
    STA L000F                            ; $B728
    LDY #$03                             ; $B72A
    LDA L008E_objX,x                     ; $B72C
    STA L0000                            ; $B72E
    CMP #$10                             ; $B730
    BCS LB755                            ; $B732
    DEY                                  ; $B734
    CMP #$08                             ; $B735
    BCS LB755                            ; $B737
    DEY                                  ; $B739
    BCC LB755                            ; $B73A
LB73C:
    LDA a:LB6D0_GripperDownEndL          ; $B73C
    STA L000E                            ; $B73F
    LDA #$42                             ; $B741
    STA L000F                            ; $B743
    LDY #$06                             ; $B745
    LDA L008E_objX,x                     ; $B747
    STA L0000                            ; $B749
    CMP #$E9                             ; $B74B
    BCC LB755                            ; $B74D
    DEY                                  ; $B74F
    CMP #$F1                             ; $B750
    BCC LB755                            ; $B752
    DEY                                  ; $B754
LB755:
    LDA a:LB6CD_GripperDownEnd,y         ; $B755
    TAY                                  ; $B758
    LDX L004B_sprLenA                    ; $B759
LB75B:
    LDA L0000                            ; $B75B
    CLC                                  ; $B75D
    ADC a:LB6D4_GripperDownSprites,y     ; $B75E
    STA a:L0603,x                        ; $B761
    DEY                                  ; $B764
    LDA L000F                            ; $B765
    STA a:L0602,x                        ; $B767
    DEY                                  ; $B76A
    LDA a:LB6D4_GripperDownSprites,y     ; $B76B
    STA a:L0601,x                        ; $B76E
    DEY                                  ; $B771
    LDA L0001                            ; $B772
    CLC                                  ; $B774
    ADC a:LB6D4_GripperDownSprites,y     ; $B775
    STA a:L0600_sprListA,x               ; $B778
    INX                                  ; $B77B
    INX                                  ; $B77C
    INX                                  ; $B77D
    INX                                  ; $B77E
    DEY                                  ; $B77F
    CPY L000E                            ; $B780
    BNE LB75B                            ; $B782
    STX L004B_sprLenA                    ; $B784
LB786:
    JMP a:LB34B_DrawObjectNext           ; $B786
LB789_UpdateFragments:
    ; @B789 Test each of three fragments before moving it. A hit or a new Y of at least 176 px clears the slot.
    LDX #$02                             ; $B789
LB78B:
    LDY a:L0430_fragmentActive,x         ; $B78B
    BEQ LB7F6                            ; $B78E
    JSR a:LCB50_CheckFragmentHits        ; $B790
    BCS LB7ED                            ; $B793
    LDA a:L0424_fragmentSpeedX,x         ; $B795
    LSR a                                ; $B798
    LSR a                                ; $B799
    LSR a                                ; $B79A
    LSR a                                ; $B79B
    TAY                                  ; $B79C
    LDA a:LA277_FragmentStepFrac,y       ; $B79D
    PHA                                  ; $B7A0
    LDA a:L0424_fragmentSpeedX,x         ; $B7A1
    AND #$0F                             ; $B7A4
    TAY                                  ; $B7A6
    PLA                                  ; $B7A7
    CLC                                  ; $B7A8
    ADC a:L042A_fragmentFracX,x          ; $B7A9
    STA a:L042A_fragmentFracX,x          ; $B7AC
    BCC LB7B2                            ; $B7AF
    INY                                  ; $B7B1
LB7B2:
    LDA a:LA27E_FragmentStep,y           ; $B7B2
    BPL LB7B9                            ; $B7B5
    DEC L00EA,x                          ; $B7B7
LB7B9:
    CLC                                  ; $B7B9
    ADC L00D9,x                          ; $B7BA
    STA L00D9,x                          ; $B7BC
    BCC LB7C2                            ; $B7BE
    INC L00EA,x                          ; $B7C0
LB7C2:
    LDA a:L0427_fragmentSpeedY,x         ; $B7C2
    LSR a                                ; $B7C5
    LSR a                                ; $B7C6
    LSR a                                ; $B7C7
    LSR a                                ; $B7C8
    TAY                                  ; $B7C9
    LDA a:LA277_FragmentStepFrac,y       ; $B7CA
    PHA                                  ; $B7CD
    LDA a:L0427_fragmentSpeedY,x         ; $B7CE
    AND #$0F                             ; $B7D1
    TAY                                  ; $B7D3
    PLA                                  ; $B7D4
    CLC                                  ; $B7D5
    ADC a:L042D_fragmentFracY,x          ; $B7D6
    STA a:L042D_fragmentFracY,x          ; $B7D9
    BCC LB7DF                            ; $B7DC
    INY                                  ; $B7DE
LB7DF:
    LDA a:LA27E_FragmentStep,y           ; $B7DF
    CLC                                  ; $B7E2
    ADC a:L0421_fragmentY,x              ; $B7E3
    STA a:L0421_fragmentY,x              ; $B7E6
    CMP #$B0                             ; $B7E9
    BCC LB7F6                            ; $B7EB
LB7ED:
    LDA #$00                             ; $B7ED
    STA a:L0430_fragmentActive,x         ; $B7EF
    STA L00D9,x                          ; $B7F2
    STA L00EA,x                          ; $B7F4
LB7F6:
    DEX                                  ; $B7F6
    BPL LB78B                            ; $B7F7
    RTS                                  ; $B7F9
LB7FA_Boss4MissileHandler:
    ; @B7FA Move 2 px horizontally and apply the fall step. Check the ground before the horizontal target.
    LDA #$00                             ; $B7FA
    LDY #$02                             ; $B7FC
    JSR a:LB208_WalkStep                 ; $B7FE
    LDY a:L0478_objSubStep,x             ; $B801
    LDA a:LA288_MissileFallDY,y          ; $B804
    JSR a:LC7A5_AddObjY                  ; $B807
    LDA L00B0_objY,x                     ; $B80A
    CMP #$B0                             ; $B80C
    BCC LB85A                            ; $B80E
    LDA L0018_rngState                   ; $B810
    LSR a                                ; $B812
    BCC LB82D                            ; $B813
    LDA #$A8                             ; $B815
    STA L00B0_objY,x                     ; $B817
    LDA L0019                            ; $B819
    LSR a                                ; $B81B
    BCC LB826                            ; $B81C
    JSR a:LB889_FindDragon               ; $B81E
    BCS LB826                            ; $B821
    JMP a:LB17D_DragonBallOpen           ; $B823
LB826:
    LDA #$01                             ; $B826
    STA L00FF_sq1SfxQueue                ; $B828
    JMP a:LB1D0_BecomeSnake              ; $B82A
LB82D:
    JSR a:LB8CD_SpawnEffect              ; $B82D
    LDA #$01                             ; $B830
    STA L00FF_sq1SfxQueue                ; $B832
    JMP a:LB243_FreeObject               ; $B834
LB837:
    JSR a:LB8CD_SpawnEffect              ; $B837
    LDA #$01                             ; $B83A
    STA L00FF_sq1SfxQueue                ; $B83C
    LDA L0018_rngState                   ; $B83E
    LSR a                                ; $B840
    BCC LB857                            ; $B841
    LDA L00C0_objFacing,x                ; $B843
    EOR #$01                             ; $B845
    STA L00C0_objFacing,x                ; $B847
    LDA #$01                             ; $B849
    STA L0080_objState,x                 ; $B84B
    LSR a                                ; $B84D
    STA L00B7_objPose,x                  ; $B84E
    LDA #$0B                             ; $B850
    STA L0087_objType,x                  ; $B852
    JMP a:LDAB8_SetMissileTarget         ; $B854
LB857:
    JMP a:LB243_FreeObject               ; $B857
LB85A:
    ; @B85A On the target page, moving left triggers at equality while moving right must pass the target.
    LDA L00C0_objFacing,x                ; $B85A
    BEQ LB86E                            ; $B85C
    LDA a:L04FB_missileTargetXHi,x       ; $B85E
    CMP L00DF_objWorldXHi,x              ; $B861
    BNE LB87C                            ; $B863
    LDA a:L04F6_missileTargetX,x         ; $B865
    CMP L00CE_objWorldX,x                ; $B868
    BCC LB837                            ; $B86A
    BCS LB87C                            ; $B86C
LB86E:
    LDA a:L04FB_missileTargetXHi,x       ; $B86E
    CMP L00DF_objWorldXHi,x              ; $B871
    BNE LB87C                            ; $B873
    LDA a:L04F6_missileTargetX,x         ; $B875
    CMP L00CE_objWorldX,x                ; $B878
    BCS LB837                            ; $B87A
LB87C:
    LDA L0049_frameCounter               ; $B87C
    AND #$03                             ; $B87E
    BNE LB888                            ; $B880
    LDA L00B7_objPose,x                  ; $B882
    EOR #$01                             ; $B884
    STA L00B7_objPose,x                  ; $B886
LB888:
    RTS                                  ; $B888
LB889_FindDragon:
    ; @B889 Set carry if any of slots 5 through 0 holds kind $0E. The caller then chooses a snake.
    LDY #$05                             ; $B889
LB88B:
    LDA a:L0087_objType,y                ; $B88B
    CMP #$0E                             ; $B88E
    BEQ LB897                            ; $B890
    DEY                                  ; $B892
    BPL LB88B                            ; $B893
    CLC                                  ; $B895
    RTS                                  ; $B896
LB897:
    SEC                                  ; $B897
    RTS                                  ; $B898
LB899_UpdateEffects:
    ; @B899 Use tile $DC below 12 ticks before decrement. Tile $F0 takes over below 6 ticks after decrement.
    LDX #$02                             ; $B899
LB89B:
    LDA a:L0437_effectTile,x             ; $B89B
    BEQ LB8BF                            ; $B89E
    LDA a:L043A_effectTimer,x            ; $B8A0
    BEQ LB8BF                            ; $B8A3
    DEC a:L043A_effectTimer,x            ; $B8A5
    CMP #$0C                             ; $B8A8
    BCS LB8C9                            ; $B8AA
    LDA #$DC                             ; $B8AC
    STA a:L0437_effectTile,x             ; $B8AE
    LDA a:L043A_effectTimer,x            ; $B8B1
    CMP #$06                             ; $B8B4
    BCS LB8C9                            ; $B8B6
    LDA #$F0                             ; $B8B8
    STA a:L0437_effectTile,x             ; $B8BA
    BNE LB8C9                            ; $B8BD
LB8BF:
    LDA #$80                             ; $B8BF
    STA L00DC,x                          ; $B8C1
    STA L00ED,x                          ; $B8C3
    ASL a                                ; $B8C5
    STA a:L0437_effectTile,x             ; $B8C6
LB8C9:
    DEX                                  ; $B8C9
    BPL LB89B                            ; $B8CA
    RTS                                  ; $B8CC
LB8CD_SpawnEffect:
    ; @B8CD Place an effect 8 px left of the source for 18 ticks. Drop it if all three slots are busy.
    LDY #$02                             ; $B8CD
LB8CF:
    LDA a:L0437_effectTile,y             ; $B8CF
    BEQ LB8D8                            ; $B8D2
    DEY                                  ; $B8D4
    BPL LB8CF                            ; $B8D5
    RTS                                  ; $B8D7
LB8D8:
    LDA #$DB                             ; $B8D8
    STA a:L0437_effectTile,y             ; $B8DA
    LDA #$12                             ; $B8DD
    STA a:L043A_effectTimer,y            ; $B8DF
    LDA L00DF_objWorldXHi,x              ; $B8E2
    STA L0008                            ; $B8E4
    LDA L00CE_objWorldX,x                ; $B8E6
    SEC                                  ; $B8E8
    SBC #$08                             ; $B8E9
    STA a:L00DC,y                        ; $B8EB
    BCS LB8F2                            ; $B8EE
    DEC L0008                            ; $B8F0
LB8F2:
    LDA L0008                            ; $B8F2
    STA a:L00ED,y                        ; $B8F4
    LDA L00B0_objY,x                     ; $B8F7
    STA a:L043D_effectY,y                ; $B8F9
    RTS                                  ; $B8FC
LB8FD_DrawEffects:
    ; @B8FD Build a 16 px by 16 px effect from one tile and its horizontal, vertical and combined flips.
    LDX #$02                             ; $B8FD
LB8FF:
    LDA L00AD,x                          ; $B8FF
    CMP #$01                             ; $B901
    BNE LB972                            ; $B903
    LDA a:L0437_effectTile,x             ; $B905
    BEQ LB972                            ; $B908
    LDA #$00                             ; $B90A
    STA L0004                            ; $B90C
    ORA #$40                             ; $B90E
    STA L0005                            ; $B910
    ORA #$80                             ; $B912
    STA L0007                            ; $B914
    LDA L0004                            ; $B916
    ORA #$80                             ; $B918
    STA L0006                            ; $B91A
    LDA L009C,x                          ; $B91C
    STA L0000                            ; $B91E
    LDA a:L043D_effectY,x                ; $B920
    STA L0001                            ; $B923
    LDY L004C_sprLenB                    ; $B925
    LDA L0001                            ; $B927
    STA a:L06D0_sprListB,y               ; $B929
    STA a:L06D4,y                        ; $B92C
    CLC                                  ; $B92F
    ADC #$08                             ; $B930
    STA a:L06D8,y                        ; $B932
    STA a:L06DC,y                        ; $B935
    LDA a:L0437_effectTile,x             ; $B938
    STA a:L06D1,y                        ; $B93B
    STA a:L06D5,y                        ; $B93E
    STA a:L06D9,y                        ; $B941
    STA a:L06DD,y                        ; $B944
    LDA L0004                            ; $B947
    STA a:L06D2,y                        ; $B949
    LDA L0005                            ; $B94C
    STA a:L06D6,y                        ; $B94E
    LDA L0006                            ; $B951
    STA a:L06DA,y                        ; $B953
    LDA L0007                            ; $B956
    STA a:L06DE,y                        ; $B958
    LDA L0000                            ; $B95B
    STA a:L06D3,y                        ; $B95D
    STA a:L06DB,y                        ; $B960
    CLC                                  ; $B963
    ADC #$08                             ; $B964
    STA a:L06D7,y                        ; $B966
    STA a:L06DF,y                        ; $B969
    TYA                                  ; $B96C
    CLC                                  ; $B96D
    ADC #$10                             ; $B96E
    STA L004C_sprLenB                    ; $B970
LB972:
    DEX                                  ; $B972
    BPL LB8FF                            ; $B973
    RTS                                  ; $B975
LB976_DrawFragments:
    ; @B976 Append one tile $E4 to list B for each active fragment with screen X high byte $01.
    LDX #$02                             ; $B976
LB978:
    LDA L00AA,x                          ; $B978
    CMP #$01                             ; $B97A
    BNE LB9A0                            ; $B97C
    LDY a:L0430_fragmentActive,x         ; $B97E
    BEQ LB9A0                            ; $B981
    LDY L004C_sprLenB                    ; $B983
    LDA a:L0421_fragmentY,x              ; $B985
    STA a:L06D0_sprListB,y               ; $B988
    INY                                  ; $B98B
    LDA #$E4                             ; $B98C
    STA a:L06D0_sprListB,y               ; $B98E
    INY                                  ; $B991
    LDA #$03                             ; $B992
    STA a:L06D0_sprListB,y               ; $B994
    INY                                  ; $B997
    LDA L0099,x                          ; $B998
    STA a:L06D0_sprListB,y               ; $B99A
    INY                                  ; $B99D
    STY L004C_sprLenB                    ; $B99E
LB9A0:
    DEX                                  ; $B9A0
    BPL LB978                            ; $B9A1
    RTS                                  ; $B9A3
LB9A4_SortSlotsByDistance:
    ; @B9A4 Sort slots 0 through 3 by ascending distance low byte. Equal neighbors swap too.
    LDX #$03                             ; $B9A4
LB9A6:
    TXA                                  ; $B9A6
    STA a:L03C2_drawOrder,x              ; $B9A7
    LDA a:L04DC_objDistance,x            ; $B9AA
    STA L0000,x                          ; $B9AD
    DEX                                  ; $B9AF
    BPL LB9A6                            ; $B9B0
    LDX #$03                             ; $B9B2
    STX L0005                            ; $B9B4
LB9B6:
    LDY #$00                             ; $B9B6
LB9B8:
    LDX a:L03C2_drawOrder,y              ; $B9B8
    LDA L0000,x                          ; $B9BB
    LDX a:L03C3,y                        ; $B9BD
    CMP L0000,x                          ; $B9C0
    BCC LB9CE                            ; $B9C2
    LDA a:L03C2_drawOrder,y              ; $B9C4
    STA a:L03C3,y                        ; $B9C7
    TXA                                  ; $B9CA
    STA a:L03C2_drawOrder,y              ; $B9CB
LB9CE:
    INY                                  ; $B9CE
    CPY L0005                            ; $B9CF
    BNE LB9B8                            ; $B9D1
    DEC L0005                            ; $B9D3
    BNE LB9B6                            ; $B9D5
    RTS                                  ; $B9D7
LB9D8_CalcPlayerDistances:
    ; @B9D8 Complement negative differences. Otherwise decrement only the low byte, so a tie stores $00FF.
    LDX #$05                             ; $B9D8
LB9DA:
    LDA #$00                             ; $B9DA
    STA L0000                            ; $B9DC
    STA L0001                            ; $B9DE
    LDA L00CE_objWorldX,x                ; $B9E0
    SEC                                  ; $B9E2
    SBC L00D4                            ; $B9E3
    STA a:L04DC_objDistance,x            ; $B9E5
    LDA L00DF_objWorldXHi,x              ; $B9E8
    SBC L00E5                            ; $B9EA
    BPL LB9F4                            ; $B9EC
    NOP                                  ; $B9EE
    DEC L0000                            ; $B9EF
    JMP a:LB9F9                          ; $B9F1
LB9F4:
    DEC L0001                            ; $B9F4
    JMP a:LB9F9                          ; $B9F6
LB9F9:
    EOR L0000                            ; $B9F9
    STA a:L04E3_objDistanceHi,x          ; $B9FB
    LDA a:L04DC_objDistance,x            ; $B9FE
    EOR L0000                            ; $BA01
    CLC                                  ; $BA03
    ADC L0001                            ; $BA04
    STA a:L04DC_objDistance,x            ; $BA06
    DEX                                  ; $BA09
    BPL LB9DA                            ; $BA0A
    RTS                                  ; $BA0C
LBA0D_CalcSideOfPlayer:
    ; @BA0D Compare world X high bytes first and low bytes on a tie. Equal positions count as left of Thomas.
    LDX #$0A                             ; $BA0D
LBA0F:
    LDA L00E5                            ; $BA0F
    CMP L00DF_objWorldXHi,x              ; $BA11
    BEQ LBA25                            ; $BA13
    NOP                                  ; $BA15
    LDA L00E5                            ; $BA16
    SEC                                  ; $BA18
    SBC L00DF_objWorldXHi,x              ; $BA19
    LDA #$00                             ; $BA1B
    ADC #$00                             ; $BA1D
    STA a:L04EA_objLeftOfPlayer,x        ; $BA1F
    JMP a:LBA36                          ; $BA22
LBA25:
    LDA L00D4                            ; $BA25
    SEC                                  ; $BA27
    SBC L00CE_objWorldX,x                ; $BA28
    LDA #$00                             ; $BA2A
    ADC #$00                             ; $BA2C
    STA a:L04EA_objLeftOfPlayer,x        ; $BA2E
    JMP a:LBA36                          ; $BA31
    NOP                                  ; $BA34
    NOP                                  ; $BA35
LBA36:
    DEX                                  ; $BA36
    BPL LBA0F                            ; $BA37
    RTS                                  ; $BA39
LBA3A_DrawFloor4Sprites:
    ; @BA3A Only event $AC2A adds the mirrored tile pairs to list C, with the lower sprite 5 px below the upper.
    LDA L005A_floorEvent                 ; $BA3A
    CMP #$2A                             ; $BA3C
    BNE LBAA4                            ; $BA3E
    LDA L005B                            ; $BA40
    CMP #$AC                             ; $BA42
    BNE LBAA4                            ; $BA44
    LDX #$03                             ; $BA46
LBA48:
    LDA #$02                             ; $BA48
    STA L0000                            ; $BA4A
    LDA #$20                             ; $BA4C
    STA L0005                            ; $BA4E
    LDA #$02                             ; $BA50
    BNE LBA88                            ; $BA52
LBA54:
    LDY L004D_sprLenC                    ; $BA54
    STA a:L0733,y                        ; $BA56
    STA a:L0737,y                        ; $BA59
    LDA L0001                            ; $BA5C
    CMP #$01                             ; $BA5E
    BNE LBA86                            ; $BA60
    LDA a:L0450_flyerPointY,x            ; $BA62
    STA a:L0730_sprListC,y               ; $BA65
    CLC                                  ; $BA68
    ADC #$05                             ; $BA69
    STA a:L0734,y                        ; $BA6B
    LDA #$F1                             ; $BA6E
    STA a:L0731,y                        ; $BA70
    STA a:L0735,y                        ; $BA73
    LDA L0005                            ; $BA76
    STA a:L0732,y                        ; $BA78
    EOR #$80                             ; $BA7B
    STA a:L0736,y                        ; $BA7D
    TYA                                  ; $BA80
    CLC                                  ; $BA81
    ADC #$08                             ; $BA82
    STA L004D_sprLenC                    ; $BA84
LBA86:
    LDA #$06                             ; $BA86
LBA88:
    STA L0003                            ; $BA88
    LDA L0005                            ; $BA8A
    EOR #$40                             ; $BA8C
    STA L0005                            ; $BA8E
    LDA L00A6,x                          ; $BA90
    STA L0001                            ; $BA92
    LDA L0095,x                          ; $BA94
    SEC                                  ; $BA96
    SBC L0003                            ; $BA97
    BCS LBA9D                            ; $BA99
    DEC L0001                            ; $BA9B
LBA9D:
    DEC L0000                            ; $BA9D
    BPL LBA54                            ; $BA9F
    DEX                                  ; $BAA1
    BPL LBA48                            ; $BAA2
LBAA4:
    RTS                                  ; $BAA4
LBAA5_DrawPagePlaque:
    ; @BAA5 Queue two rows of three tiles once per scroll window. Reset the latch when bits 4 and 5 of scroll X are clear.
    LDA L0012_scrollX                    ; $BAA5
    AND #$70                             ; $BAA7
    BEQ LBAAF                            ; $BAA9
    AND #$30                             ; $BAAB
    BEQ LBAB5                            ; $BAAD
LBAAF:
    LDA #$00                             ; $BAAF
    STA a:L0385_plaqueDrawn              ; $BAB1
LBAB4:
    RTS                                  ; $BAB4
LBAB5:
    LDA a:L0385_plaqueDrawn              ; $BAB5
    BNE LBAB4                            ; $BAB8
    LDA a:L0372_floorGoesRight           ; $BABA
    BNE LBAD0                            ; $BABD
    LDA L0065_scrollPage                 ; $BABF
    EOR #$07                             ; $BAC1
    TAX                                  ; $BAC3
    LDA L0012_scrollX                    ; $BAC4
    BPL LBACA                            ; $BAC6
    DEX                                  ; $BAC8
    DEX                                  ; $BAC9
LBACA:
    DEX                                  ; $BACA
    LDA L0061_scrollNametable            ; $BACB
    JMP a:LBADD                          ; $BACD
LBAD0:
    LDX L0065_scrollPage                 ; $BAD0
    LDA L0012_scrollX                    ; $BAD2
    BMI LBAD8                            ; $BAD4
    DEX                                  ; $BAD6
    DEX                                  ; $BAD7
LBAD8:
    INX                                  ; $BAD8
    LDA L0061_scrollNametable            ; $BAD9
    EOR #$01                             ; $BADB
LBADD:
    STA L0000                            ; $BADD
    CPX #$07                             ; $BADF
    BCS LBB47                            ; $BAE1
    STX L0001                            ; $BAE3
    LDA #$03                             ; $BAE5
    STA L0002                            ; $BAE7
    CPX #$06                             ; $BAE9
    BEQ LBAEF                            ; $BAEB
    LDA #$00                             ; $BAED
LBAEF:
    TAX                                  ; $BAEF
    LDY a:L0300_ppuBufLen                ; $BAF0
LBAF3:
    LDA a:LA476_PlaqueSidesTop,x         ; $BAF3
    STA a:L0304,y                        ; $BAF6
    LDA a:LA47C_PlaqueSidesBottom,x      ; $BAF9
    STA a:L030A,y                        ; $BAFC
    INX                                  ; $BAFF
    INY                                  ; $BB00
    DEC L0002                            ; $BB01
    BNE LBAF3                            ; $BB03
    LDA L0001                            ; $BB05
    ASL a                                ; $BB07
    TAX                                  ; $BB08
    LDY a:L0300_ppuBufLen                ; $BB09
    LDA L0000                            ; $BB0C
    ASL a                                ; $BB0E
    ASL a                                ; $BB0F
    ORA #$21                             ; $BB10
    STA a:L0301_ppuBuffer,y              ; $BB12
    STA a:L0307,y                        ; $BB15
    LDA a:L0384_plaqueColumn             ; $BB18
    STA a:L0302,y                        ; $BB1B
    CLC                                  ; $BB1E
    ADC #$20                             ; $BB1F
    STA a:L0308,y                        ; $BB21
    LDA #$03                             ; $BB24
    STA a:L0303,y                        ; $BB26
    STA a:L0309,y                        ; $BB29
    LDA a:LA468_PlaqueNumeralTop,x       ; $BB2C
    STA a:L0305,y                        ; $BB2F
    LDA a:LA469_PlaqueNumeralBottom,x    ; $BB32
    STA a:L030B,y                        ; $BB35
    LDA #$00                             ; $BB38
    STA a:L030D,y                        ; $BB3A
    TYA                                  ; $BB3D
    CLC                                  ; $BB3E
    ADC #$12                             ; $BB3F
    STA a:L0300_ppuBufLen                ; $BB41
    STA a:L0385_plaqueDrawn              ; $BB44
LBB47:
    RTS                                  ; $BB47
LBB48_SpawnSylvia:
    ; @BB48 Activate Sylvia in slot 0 at world X 64 px and Y 151 px. Mode 5 also sets her screen X directly.
    LDA #$12                             ; $BB48
    STA L0087_objType                    ; $BB4A
    LDA #$01                             ; $BB4C
    STA L0080_objState                   ; $BB4E
    LDA #$97                             ; $BB50
    STA L00B0_objY                       ; $BB52
    LDA #$00                             ; $BB54
    STA L00DF_objWorldXHi                ; $BB56
    LDA #$40                             ; $BB58
    STA L00CE_objWorldX                  ; $BB5A
    LDA #$00                             ; $BB5C
    STA L00B7_objPose                    ; $BB5E
    LDA L0051_gameMode                   ; $BB60
    CMP #$05                             ; $BB62
    BNE LBB6E                            ; $BB64
    LDA #$01                             ; $BB66
    STA L009F_objXHi                     ; $BB68
    LDA #$40                             ; $BB6A
    STA L008E_objX                       ; $BB6C
LBB6E:
    RTS                                  ; $BB6E

; $BB6F padding
LBB6F:
    .res 6, $FF                          ; $BB6F

; $BB75 data
LBB75_KnifeY:
LBB77_KnifeThrowDelay = * + 2
LBB7B_KnifeLowChance = * + 6
LBB80_KnifeTurnDelay = * + 11
LBB84_KnifeSpeed = * + 15
LBB88_KnifeSpeedFrac = * + 19
LBB8C_KnifeThrowsPerTurn = * + 23
LBB90_KnifeThrowPoses = * + 27
LBB94_PlayerBoxTopAct = * + 31
LBB99_PlayerBoxBottomAct = * + 36
LBB9E_PlayerBoxTopJump = * + 41
LBBA8_PlayerBoxBottomJump = * + 51
LBBB2_PlayerBoxRight = * + 61
LBBB4_SmallBoxTop = * + 63
LBBBC_SmallBoxBottom = * + 71
LBBC4_EnemyBoxTop = * + 79
LBBD6_EnemyBoxBottom = * + 97
LBBE8_EnemyBoxLeft = * + 115
LBBFA_EnemyBoxRight = * + 133
LBC0C_AttackBoxTop = * + 151
LBC12_AttackBoxBottom = * + 157
LBC18_AttackBoxReach = * + 163
LBC1E_AttackBoxWidth = * + 169
LBC24_HitSparkY = * + 175
LBC34_EnemyDamage = * + 191
LBC58_HitDamageRow = * + 227
LBC6A_HitDamage = * + 245
LBCA0_PopupDX = * + 299
LBCA2_BossBoxTop = * + 301
LBCA4_BossBoxBottom = * + 303
LBCA6_BossBoxLeft = * + 305
LBCA8_BossBoxRight = * + 307
LBCAA_FallSteps = * + 309
    .incbin "assets.bin", 5320, 342

; $BCCB split
LBCCB_PointsRowLo:
    .lobytes LBCEF_PointsRows            ; $BCCB
    .lobytes LBCF5                       ; $BCCC
    .lobytes LBCFB                       ; $BCCD
    .lobytes LBD01                       ; $BCCE
    .lobytes LBD07                       ; $BCCF
    .lobytes LBD07                       ; $BCD0
    .lobytes LBD0D                       ; $BCD1
    .lobytes LBD13                       ; $BCD2
    .lobytes LBCEF_PointsRows            ; $BCD3
    .lobytes LBCEF_PointsRows            ; $BCD4
    .lobytes LBD19                       ; $BCD5
    .lobytes LBD01                       ; $BCD6
    .lobytes LBD1F                       ; $BCD7
    .lobytes LBD25                       ; $BCD8
    .lobytes LBD01                       ; $BCD9
    .lobytes LBD25                       ; $BCDA
    .lobytes LBCEF_PointsRows            ; $BCDB
    .lobytes LBD01                       ; $BCDC
LBCDD_PointsRowHi:
    .hibytes LBCEF_PointsRows            ; $BCDD
    .hibytes LBCF5                       ; $BCDE
    .hibytes LBCFB                       ; $BCDF
    .hibytes LBD01                       ; $BCE0
    .hibytes LBD07                       ; $BCE1
    .hibytes LBD07                       ; $BCE2
    .hibytes LBD0D                       ; $BCE3
    .hibytes LBD13                       ; $BCE4
    .hibytes LBCEF_PointsRows            ; $BCE5
    .hibytes LBCEF_PointsRows            ; $BCE6
    .hibytes LBD19                       ; $BCE7
    .hibytes LBD01                       ; $BCE8
    .hibytes LBD1F                       ; $BCE9
    .hibytes LBD25                       ; $BCEA
    .hibytes LBD01                       ; $BCEB
    .hibytes LBD25                       ; $BCEC
    .hibytes LBCEF_PointsRows            ; $BCED
    .hibytes LBD01                       ; $BCEE

; $BCEF data
LBCEF_PointsRows:
LBCF5 = * + 6
LBCFB = * + 12
LBD01 = * + 18
LBD07 = * + 24
LBD0D = * + 30
LBD13 = * + 36
LBD19 = * + 42
LBD1F = * + 48
LBD25 = * + 54
LBD2B_ScoreIndex = * + 60
LBD45_ScoreEntries = * + 86
LBD76_EnemyAttackLeft = * + 135
LBD78_EnemyAttackRight = * + 137
LBD7A_EnemyAttackBottom = * + 139
LBD7C_EnemyAttackTop = * + 141
LBD7E_HudSprites = * + 143
    .incbin "assets.bin", 5662, 155

; $BD8A split
LBD8A_FloorMarkerLo:
    .lobytes LBD94_FloorMarkerAddr       ; $BD8A
    .lobytes LBD96                       ; $BD8B
    .lobytes LBD98                       ; $BD8C
    .lobytes LBD9A                       ; $BD8D
    .lobytes LBD9C                       ; $BD8E
LBD8F_FloorMarkerHi:
    .hibytes LBD94_FloorMarkerAddr       ; $BD8F
    .hibytes LBD96                       ; $BD90
    .hibytes LBD98                       ; $BD91
    .hibytes LBD9A                       ; $BD92
    .hibytes LBD9C                       ; $BD93

; $BD94 data
LBD94_FloorMarkerAddr:
LBD96 = * + 2
LBD98 = * + 4
LBD9A = * + 6
LBD9C = * + 8
LBD9E_FloorMarkerTiles = * + 10
LBDA0_Boss5BoxTop = * + 12
LBDA4_Boss5BoxBottom = * + 16
LBDA8_Boss5BoxLeft = * + 20
LBDAC_Boss5BoxRight = * + 24
LBDB0_BossHitDmc = * + 28
LBDB5_HitPoseMap = * + 33
LBDC0_KnifeThrowerMinX = * + 44
LBDC2_KnifeThrowerMaxX = * + 46
    .incbin "assets.bin", 5817, 48

; $BDC4 code
LBDC4_SetKnifeThrowParams:
    ; @BDC4 Difficulty sets the turn delay and throw quota. Tiers 2 and 3 use fixed low-throw thresholds $66 and $80.
    LDX L00BE_difficulty                 ; $BDC4
    LDA a:LBB80_KnifeTurnDelay,x         ; $BDC6
    STA a:L0382_throwerTurnDelay         ; $BDC9
    LDA a:LBB8C_KnifeThrowsPerTurn,x     ; $BDCC
    STA a:L0381_throwsPerTurn            ; $BDCF
    LDY L005F_floor                      ; $BDD2
    CPX #$02                             ; $BDD4
    BCS LBDDD                            ; $BDD6
    LDA a:LBB7B_KnifeLowChance,y         ; $BDD8
    BNE LBDE7                            ; $BDDB
LBDDD:
    CPX #$02                             ; $BDDD
    BNE LBDE5                            ; $BDDF
    LDA #$66                             ; $BDE1
    BNE LBDE7                            ; $BDE3
LBDE5:
    LDA #$80                             ; $BDE5
LBDE7:
    STA a:L0383_lowThrowChance           ; $BDE7
    RTS                                  ; $BDEA
LBDEB_KnifeThrowerHandler:
    ; @BDEB Offscreen throwers take the walking path. Only screen X high byte $01 allows the throw sequence.
    LDA #$01                             ; $BDEB
    CMP L009F_objXHi,x                   ; $BDED
    BEQ LBE4F                            ; $BDEF
LBDF1:
    LDA L002B_objActTimer,x              ; $BDF1
    BNE LBDFF                            ; $BDF3
    LDA L00B7_objPose,x                  ; $BDF5
    EOR #$01                             ; $BDF7
    STA L00B7_objPose,x                  ; $BDF9
    LDA #$07                             ; $BDFB
    STA L002B_objActTimer,x              ; $BDFD
LBDFF:
    LDA #$00                             ; $BDFF
    STA a:L03E4_throwerHold,x            ; $BE01
    LDA L005F_floor                      ; $BE04
    CMP #$04                             ; $BE06
    BNE LBE1C                            ; $BE08
    LDA L0085                            ; $BE0A
    BEQ LBE1C                            ; $BE0C
    LDA L00C0_objFacing,x                ; $BE0E
    BNE LBE1C                            ; $BE10
    LDA L00DF_objWorldXHi,x              ; $BE12
    CMP #$03                             ; $BE14
    BCS LBE43                            ; $BE16
    LDA #$03                             ; $BE18
    BNE LBE30                            ; $BE1A
LBE1C:
    LDY a:L0372_floorGoesRight           ; $BE1C
    LDA L00C0_objFacing,x                ; $BE1F
    BEQ LBE38                            ; $BE21
    LDA L00DF_objWorldXHi,x              ; $BE23
    CMP #$06                             ; $BE25
    BNE LBE43                            ; $BE27
    LDA L00CE_objWorldX,x                ; $BE29
    CMP a:LBDC0_KnifeThrowerMinX,y       ; $BE2B
    BCC LBE43                            ; $BE2E
LBE30:
    STA a:L03E4_throwerHold,x            ; $BE30
    LDA #$00                             ; $BE33
    STA L00B7_objPose,x                  ; $BE35
    RTS                                  ; $BE37
LBE38:
    LDA L00DF_objWorldXHi,x              ; $BE38
    BNE LBE43                            ; $BE3A
    LDA L00CE_objWorldX,x                ; $BE3C
    CMP a:LBDC2_KnifeThrowerMaxX,y       ; $BE3E
    BCC LBE46                            ; $BE41
LBE43:
    JMP a:LB204_WalkStepNormal           ; $BE43
LBE46:
    LDA #$01                             ; $BE46
    STA a:L03E4_throwerHold,x            ; $BE48
    LSR a                                ; $BE4B
    STA L00B7_objPose,x                  ; $BE4C
    RTS                                  ; $BE4E
LBE4F:
    ; @BE4F A strike bypasses the range and cooldown checks, but a knife still in flight blocks a fresh wind-up.
    LDA a:L0490_objWasHit,x              ; $BE4F
    BNE LBE64                            ; $BE52
    LDA L00B7_objPose,x                  ; $BE54
    CMP #$03                             ; $BE56
    BCS LBE8A                            ; $BE58
    JSR a:LBF15_KnifeThrowerKeepRange    ; $BE5A
    BEQ LBDF1                            ; $BE5D
    CMP #$02                             ; $BE5F
    BNE LBE64                            ; $BE61
LBE63:
    RTS                                  ; $BE63
LBE64:
    LDA a:L03EC_knifeState,x             ; $BE64
    BEQ LBE6C                            ; $BE67
    JMP a:LBF0B                          ; $BE69
LBE6C:
    STA L002B_objActTimer,x              ; $BE6C
    STA a:L0490_objWasHit,x              ; $BE6E
    STA L00C0_objFacing,x                ; $BE71
    LDA L0080_objState,x                 ; $BE73
    AND #$02                             ; $BE75
    BEQ LBE7B                            ; $BE77
    INC L00C0_objFacing,x                ; $BE79
LBE7B:
    ; @BE7B Choose low only when the random byte is below the value at $0383. Equality selects high.
    LDY #$00                             ; $BE7B
    LDA L0018_rngState                   ; $BE7D
    CMP a:L0383_lowThrowChance           ; $BE7F
    BCS LBE86                            ; $BE82
    INY                                  ; $BE84
    INY                                  ; $BE85
LBE86:
    TYA                                  ; $BE86
    STA a:L03E8_knifeThrowStep,x         ; $BE87
LBE8A:
    LDA L002B_objActTimer,x              ; $BE8A
    BNE LBE63                            ; $BE8C
    LDA L00B7_objPose,x                  ; $BE8E
    CMP #$04                             ; $BE90
    BEQ LBEE0                            ; $BE92
    CMP #$06                             ; $BE94
    BEQ LBEE0                            ; $BE96
    LDA a:L03E8_knifeThrowStep,x         ; $BE98
    TAY                                  ; $BE9B
    INC a:L03E8_knifeThrowStep,x         ; $BE9C
    LDA a:LBB90_KnifeThrowPoses,y        ; $BE9F
    STA L00B7_objPose,x                  ; $BEA2
    CMP #$04                             ; $BEA4
    BEQ LBEAC                            ; $BEA6
    CMP #$06                             ; $BEA8
    BNE LBEDB                            ; $BEAA
LBEAC:
    ; @BEAC Poses 4 and 6 release the knife 8 px ahead of the thrower using the stored screen X.
    LDA L00C0_objFacing,x                ; $BEAC
    BNE LBEB9                            ; $BEAE
    LDA #$01                             ; $BEB0
    STA a:L03EC_knifeState,x             ; $BEB2
    LDA #$F8                             ; $BEB5
    BNE LBEC0                            ; $BEB7
LBEB9:
    LDA #$11                             ; $BEB9
    STA a:L03EC_knifeState,x             ; $BEBB
    LDA #$08                             ; $BEBE
LBEC0:
    CLC                                  ; $BEC0
    ADC L008E_objX,x                     ; $BEC1
    STA a:L03D4_knifeX,x                 ; $BEC3
    LDA a:L03E8_knifeThrowStep,x         ; $BEC6
    LSR a                                ; $BEC9
    LSR a                                ; $BECA
    TAY                                  ; $BECB
    LDA a:LBB75_KnifeY,y                 ; $BECC
    STA a:L03D0_knifeY,x                 ; $BECF
    LDA #$F0                             ; $BED2
    STA a:L03E8_knifeThrowStep,x         ; $BED4
    LDA #$04                             ; $BED7
    STA L00FC_noiseSfxQueue              ; $BED9
LBEDB:
    ; @BEDB Load 14 ticks for both wind-up and release poses. An uninterrupted wind-up releases after 14 updates.
    LDA #$0E                             ; $BEDB
    STA L002B_objActTimer,x              ; $BEDD
    RTS                                  ; $BEDF
LBEE0:
    ; @BEE0 Count the throw when the release pose expires. Reaching the quota reverses facing and sets the turn delay.
    LDA L0019                            ; $BEE0
    AND #$03                             ; $BEE2
    TAY                                  ; $BEE4
    LDA a:LBB77_KnifeThrowDelay,y        ; $BEE5
    STA L003F_objSlowTimer,x             ; $BEE8
    INC a:L03F0_knifeThrowCount,x        ; $BEEA
    LDA a:L03F0_knifeThrowCount,x        ; $BEED
    CMP a:L0381_throwsPerTurn            ; $BEF0
    BNE LBF0B                            ; $BEF3
    LDA a:L0382_throwerTurnDelay         ; $BEF5
    STA L003F_objSlowTimer,x             ; $BEF8
    LDA L00C0_objFacing,x                ; $BEFA
    EOR #$01                             ; $BEFC
    STA L00C0_objFacing,x                ; $BEFE
    LDA #$00                             ; $BF00
    STA a:L03F0_knifeThrowCount,x        ; $BF02
    STA a:L03E8_knifeThrowStep,x         ; $BF05
    STA L00B7_objPose,x                  ; $BF08
    RTS                                  ; $BF0A
LBF0B:
    LDA #$00                             ; $BF0B
    STA a:L03E8_knifeThrowStep,x         ; $BF0D
    LDA #$02                             ; $BF10
    STA L00B7_objPose,x                  ; $BF12
    RTS                                  ; $BF14
LBF15_KnifeThrowerKeepRange:
    ; @BF15 Return 0 to walk, 1 to try a throw or 2 to wait. Test only the low byte of the stored distance.
    LDA L0080_objState,x                 ; $BF15
    AND #$02                             ; $BF17
    LSR a                                ; $BF19
    STA L0000                            ; $BF1A
    LDA a:L03E4_throwerHold,x            ; $BF1C
    BNE LBF96                            ; $BF1F
    LDA a:L04DC_objDistance,x            ; $BF21
    BMI LBF42                            ; $BF24
    CMP #$50                             ; $BF26
    BCC LBF4F                            ; $BF28
    LDA a:L03F0_knifeThrowCount,x        ; $BF2A
    CMP #$01                             ; $BF2D
    BNE LBF36                            ; $BF2F
    LDA #$01                             ; $BF31
    STA a:L03F4_throwerTurnedBack,x      ; $BF33
LBF36:
    LDA L0000                            ; $BF36
    CMP L00C0_objFacing,x                ; $BF38
    BEQ LBF42                            ; $BF3A
    LDA L00C0_objFacing,x                ; $BF3C
LBF3E:
    EOR #$01                             ; $BF3E
    STA L00C0_objFacing,x                ; $BF40
LBF42:
    LDA L00B7_objPose,x                  ; $BF42
    CMP #$02                             ; $BF44
    BCC LBF4C                            ; $BF46
    LDA #$00                             ; $BF48
    STA L00B7_objPose,x                  ; $BF4A
LBF4C:
    LDA #$00                             ; $BF4C
    RTS                                  ; $BF4E
LBF4F:
    ; @BF4F Away from walls, gaps of 12 px through 80 px can start a throw when the cooldown is clear.
    CMP #$4A                             ; $BF4F
    BCS LBF7E                            ; $BF51
    CMP #$0B                             ; $BF53
    BCS LBF61                            ; $BF55
    LDA a:L0382_throwerTurnDelay         ; $BF57
    STA L003F_objSlowTimer,x             ; $BF5A
LBF5C:
    LDA L0000                            ; $BF5C
    JMP a:LBF3E                          ; $BF5E
LBF61:
    LDA L003F_objSlowTimer,x             ; $BF61
    BNE LBF68                            ; $BF63
LBF65:
    LDA #$01                             ; $BF65
    RTS                                  ; $BF67
LBF68:
    LDA a:L03F0_knifeThrowCount,x        ; $BF68
    BEQ LBF76                            ; $BF6B
    CMP #$01                             ; $BF6D
    BNE LBF7E                            ; $BF6F
    LDA a:L03F4_throwerTurnedBack,x      ; $BF71
    BEQ LBF7E                            ; $BF74
LBF76:
    LDA L0000                            ; $BF76
    CMP L00C0_objFacing,x                ; $BF78
    BEQ LBF5C                            ; $BF7A
    BNE LBF42                            ; $BF7C
LBF7E:
    LDA a:L03F0_knifeThrowCount,x        ; $BF7E
    CMP #$01                             ; $BF81
    BEQ LBF8A                            ; $BF83
    LDA #$00                             ; $BF85
    STA a:L03F4_throwerTurnedBack,x      ; $BF87
LBF8A:
    LDA L003F_objSlowTimer,x             ; $BF8A
    BEQ LBF65                            ; $BF8C
    LDA L0000                            ; $BF8E
    CMP L00C0_objFacing,x                ; $BF90
    BNE LBF42                            ; $BF92
    BEQ LBFAB                            ; $BF94
LBF96:
    LDA L005F_floor                      ; $BF96
    CMP #$04                             ; $BF98
    BNE LBFA3                            ; $BF9A
    LDA a:L04DC_objDistance,x            ; $BF9C
    CMP #$50                             ; $BF9F
    BCS LBFA7                            ; $BFA1
LBFA3:
    LDA L003F_objSlowTimer,x             ; $BFA3
    BEQ LBF65                            ; $BFA5
LBFA7:
    LDA L0000                            ; $BFA7
    STA L00C0_objFacing,x                ; $BFA9
LBFAB:
    LDA #$00                             ; $BFAB
    STA L00B7_objPose,x                  ; $BFAD
    LDA #$02                             ; $BFAF
    RTS                                  ; $BFB1
LBFB2_UpdateKnives:
    ; @BFB2 Test four slots in descending order before moving each knife. Even a newly released knife can hit.
    LDX #$03                             ; $BFB2
LBFB4:
    LDA a:L03EC_knifeState,x             ; $BFB4
    BEQ LC018                            ; $BFB7
    AND #$10                             ; $BFB9
    BEQ LBFBF                            ; $BFBB
    LDA #$40                             ; $BFBD
LBFBF:
    STA L0004                            ; $BFBF
    INC L0004                            ; $BFC1
    STA a:L0433_knifeAttr,x              ; $BFC3
    LDA a:L03D4_knifeX,x                 ; $BFC6
    STA L000A                            ; $BFC9
    LDA a:L03D0_knifeY,x                 ; $BFCB
    STA L000B                            ; $BFCE
    JSR a:LC094_PointHitBox              ; $BFD0
    JSR a:LC0F3_CheckHitBox              ; $BFD3
    BNE LBFE4                            ; $BFD6
    JSR a:LC05E_MoveKnife                ; $BFD8
    LDA a:L03D4_knifeX,x                 ; $BFDB
    CMP #$F8                             ; $BFDE
    BCC LC018                            ; $BFE0
    BCS LC010                            ; $BFE2
LBFE4:
    ; @BFE4 A knife hit requests 12 damage points in Game A or 18 damage points in Game B.
    LDA L0053_gameB                      ; $BFE4
    BEQ LBFEC                            ; $BFE6
    LDA #$12                             ; $BFE8
    BNE LBFEE                            ; $BFEA
LBFEC:
    LDA #$0C                             ; $BFEC
LBFEE:
    STA a:L037A_hitDamage                ; $BFEE
    STX L0000                            ; $BFF1
    LDX #$06                             ; $BFF3
    JSR a:LC462_DamageObject             ; $BFF5
    LDX L0000                            ; $BFF8
    LDA a:L03D0_knifeY,x                 ; $BFFA
    STA L0000                            ; $BFFD
    LDA a:L03D4_knifeX,x                 ; $BFFF
    STA L0001                            ; $C002
    JSR a:LC01F_SpawnHitSpark            ; $C004
    STA a:L0496_playerHit                ; $C007
    STA a:L03C9_sparkAttr,y              ; $C00A
    LSR a                                ; $C00D
    STA L0067_playerWalk                 ; $C00E
LC010:
    ; @C010 Clear both activity and the fractional step after a hit or a moved X of at least 248 px.
    LDA #$00                             ; $C010
    STA a:L03EC_knifeState,x             ; $C012
    STA a:L03AD_knifeFracX,x             ; $C015
LC018:
    DEX                                  ; $C018
    BMI LC01E                            ; $C019
    JMP a:LBFB4                          ; $C01B
LC01E:
    RTS                                  ; $C01E
LC01F_SpawnHitSpark:
    ; @C01F Copy Y from $00 and X from $01 to the spark slot. If all slots are full, the unchecked index is $FF.
    JSR a:LC1F7_FindFreeSpark            ; $C01F
    LDY L000F                            ; $C022
    LDA L0000                            ; $C024
    STA a:L03DC_sparkY,y                 ; $C026
    LDA L0001                            ; $C029
    STA a:L03E0_sparkX,y                 ; $C02B
    LDA #$01                             ; $C02E
    STA a:L03D8_sparkState,y             ; $C030
    RTS                                  ; $C033
LC034_DrawKnives:
    ; @C034 Queue tile $0A at the current position before the collision and movement pass at $8834.
    LDX #$03                             ; $C034
LC036:
    LDA a:L03EC_knifeState,x             ; $C036
    BEQ LC05A                            ; $C039
    LDY L004C_sprLenB                    ; $C03B
    LDA a:L03D0_knifeY,x                 ; $C03D
    STA a:L06D0_sprListB,y               ; $C040
    INY                                  ; $C043
    LDA #$0A                             ; $C044
    STA a:L06D0_sprListB,y               ; $C046
    INY                                  ; $C049
    LDA a:L0433_knifeAttr,x              ; $C04A
    STA a:L06D0_sprListB,y               ; $C04D
    INY                                  ; $C050
    LDA a:L03D4_knifeX,x                 ; $C051
    STA a:L06D0_sprListB,y               ; $C054
    INY                                  ; $C057
    STY L004C_sprLenB                    ; $C058
LC05A:
    DEX                                  ; $C05A
    BPL LC036                            ; $C05B
    RTS                                  ; $C05D
LC05E_MoveKnife:
    ; @C05E Skip motion if health has bit 7 set. Otherwise add fractional carry before applying the direction.
    LDA a:L04A6_playerHealth             ; $C05E
    BMI LC093                            ; $C061
    LDY L00BE_difficulty                 ; $C063
    LDA a:LBB84_KnifeSpeed,y             ; $C065
    STA L0003                            ; $C068
    LDA a:L03AD_knifeFracX,x             ; $C06A
    CLC                                  ; $C06D
    ADC a:LBB88_KnifeSpeedFrac,y         ; $C06E
    STA a:L03AD_knifeFracX,x             ; $C071
    BCC LC078                            ; $C074
    INC L0003                            ; $C076
LC078:
    LDA a:L03EC_knifeState,x             ; $C078
    AND #$10                             ; $C07B
    BNE LC087                            ; $C07D
    LDA L0003                            ; $C07F
    EOR #$FF                             ; $C081
    STA L0003                            ; $C083
    INC L0003                            ; $C085
LC087:
    ; @C087 Add signed travel and camera correction to screen X with byte wrap before checking the edge.
    LDA L0003                            ; $C087
    CLC                                  ; $C089
    ADC a:L03D4_knifeX,x                 ; $C08A
    CLC                                  ; $C08D
    ADC L0066_scrollMoved                ; $C08E
    STA a:L03D4_knifeX,x                 ; $C090
LC093:
    RTS                                  ; $C093
LC094_PointHitBox:
    ; @C094 Store X probes at +3 px and +5 px, but Y probes at +7 px and +4 px in that order.
    TXA                                  ; $C094
    PHA                                  ; $C095
    LDA L000A                            ; $C096
    CLC                                  ; $C098
    ADC #$03                             ; $C099
    STA L0000                            ; $C09B
    CLC                                  ; $C09D
    ADC #$02                             ; $C09E
    STA L0002                            ; $C0A0
    LDA L000B                            ; $C0A2
    CLC                                  ; $C0A4
    ADC #$04                             ; $C0A5
    STA L0003                            ; $C0A7
    CLC                                  ; $C0A9
    ADC #$03                             ; $C0AA
    STA L0001                            ; $C0AC
    LDX #$04                             ; $C0AE
    JSR a:LC0B6_PlayerBodyBox            ; $C0B0
    PLA                                  ; $C0B3
    TAX                                  ; $C0B4
    RTS                                  ; $C0B5
LC0B6_PlayerBodyBox:
    ; @C0B6 Start with horizontal bounds 5 px on either side of Thomas. Jumping replaces both endpoints.
    LDA L0094                            ; $C0B6
    SEC                                  ; $C0B8
    SBC #$05                             ; $C0B9
    STA L0000,x                          ; $C0BB
    CLC                                  ; $C0BD
    ADC #$0A                             ; $C0BE
    STA L0002,x                          ; $C0C0
    LDA L0069_playerAction               ; $C0C2
    AND #$0F                             ; $C0C4
    LSR a                                ; $C0C6
    CMP #$02                             ; $C0C7
    BEQ LC0D7                            ; $C0C9
    TAY                                  ; $C0CB
    LDA a:LBB94_PlayerBoxTopAct,y        ; $C0CC
    STA L0001,x                          ; $C0CF
    LDA a:LBB99_PlayerBoxBottomAct,y     ; $C0D1
    STA L0003,x                          ; $C0D4
    RTS                                  ; $C0D6
LC0D7:
    ; @C0D7 Use jump step for vertical bounds. The second X endpoint lies 4 px left or right of the first.
    LDY L0068_playerPose                 ; $C0D7
    LDA a:LBB9E_PlayerBoxTopJump,y       ; $C0D9
    STA L0001,x                          ; $C0DC
    LDA a:LBBA8_PlayerBoxBottomJump,y    ; $C0DE
    STA L0003,x                          ; $C0E1
    LDA L0069_playerAction               ; $C0E3
    AND #$01                             ; $C0E5
    TAY                                  ; $C0E7
    LDA L0094                            ; $C0E8
    STA L0000,x                          ; $C0EA
    CLC                                  ; $C0EC
    ADC a:LBBB2_PlayerBoxRight,y         ; $C0ED
    STA L0002,x                          ; $C0F0
    RTS                                  ; $C0F2
LC0F3_CheckHitBox:
    ; @C0F3 Test each axis in the supplied order. Equality at the first bound counts even if the bounds run backwards.
    LDA L0000                            ; $C0F3
    CMP L0004                            ; $C0F5
    BCC LC103                            ; $C0F7
    BEQ LC109                            ; $C0F9
    CMP L0006                            ; $C0FB
    BCC LC109                            ; $C0FD
    BEQ LC109                            ; $C0FF
    BCS LC122                            ; $C101
LC103:
    LDA L0002                            ; $C103
    CMP L0004                            ; $C105
    BCC LC122                            ; $C107
LC109:
    LDA L0001                            ; $C109
    CMP L0005                            ; $C10B
    BCC LC119                            ; $C10D
    BEQ LC11F                            ; $C10F
    CMP L0007                            ; $C111
    BCC LC11F                            ; $C113
    BEQ LC11F                            ; $C115
    BCS LC122                            ; $C117
LC119:
    ; @C119 Only a first probe above the target reaches this test. For a knife the second probe is 3 px higher still.
    LDA L0003                            ; $C119
    CMP L0005                            ; $C11B
    BCC LC122                            ; $C11D
LC11F:
    LDA #$01                             ; $C11F
    RTS                                  ; $C121
LC122:
    LDA #$00                             ; $C122
    RTS                                  ; $C124
LC125_SmallObjectHitBox:
    ; @C125 Use X plus or minus 4 px for small objects. Floor 1 boss phase 3 lowers only the top edge by 16 px.
    LDY L000F                            ; $C125
    LDA L008E_objX,x                     ; $C127
    SEC                                  ; $C129
    SBC #$04                             ; $C12A
    STA a:L0000,y                        ; $C12C
    CLC                                  ; $C12F
    ADC #$08                             ; $C130
    STA a:L0002,y                        ; $C132
    LDA L0087_objType,x                  ; $C135
    SEC                                  ; $C137
    SBC #$0A                             ; $C138
    TAY                                  ; $C13A
    LDA a:LBBB4_SmallBoxTop,y            ; $C13B
    CLC                                  ; $C13E
    ADC L00B0_objY,x                     ; $C13F
    STA L000D                            ; $C141
    LDA L005F_floor                      ; $C143
    BNE LC154                            ; $C145
    LDA L007B_bossPhase                  ; $C147
    CMP #$03                             ; $C149
    BNE LC154                            ; $C14B
    LDA L000D                            ; $C14D
    CLC                                  ; $C14F
    ADC #$10                             ; $C150
    STA L000D                            ; $C152
LC154:
    LDA L00B0_objY,x                     ; $C154
    CLC                                  ; $C156
    ADC a:LBBBC_SmallBoxBottom,y         ; $C157
    STA L000E                            ; $C15A
    LDY L000F                            ; $C15C
    LDA L000D                            ; $C15E
    STA a:L0001,y                        ; $C160
    LDA L000E                            ; $C163
    STA a:L0003,y                        ; $C165
    RTS                                  ; $C168
LC169_EnemyHitBox:
    ; @C169 Index horizontal offsets by slot and vertical offsets by kind when building the target for a player strike.
    LDY L000F                            ; $C169
    LDA L008E_objX,x                     ; $C16B
    SEC                                  ; $C16D
    SBC a:LBBE8_EnemyBoxLeft,x           ; $C16E
    STA a:L0000,y                        ; $C171
    LDA L008E_objX,x                     ; $C174
    CLC                                  ; $C176
    ADC a:LBBFA_EnemyBoxRight,x          ; $C177
    STA a:L0002,y                        ; $C17A
    LDY L0087_objType,x                  ; $C17D
    LDA a:LBBC4_EnemyBoxTop,y            ; $C17F
    CLC                                  ; $C182
    ADC L00B0_objY,x                     ; $C183
    STA L000D                            ; $C185
    LDA L005F_floor                      ; $C187
    BEQ LC197                            ; $C189
    CMP #$04                             ; $C18B
    BNE LC1A4                            ; $C18D
    LDA L007B_bossPhase                  ; $C18F
    CMP #$04                             ; $C191
    BNE LC1A4                            ; $C193
    BEQ LC19D                            ; $C195
LC197:
    LDA L007B_bossPhase                  ; $C197
    CMP #$03                             ; $C199
    BNE LC1A4                            ; $C19B
LC19D:
    LDA L000D                            ; $C19D
    CLC                                  ; $C19F
    ADC #$10                             ; $C1A0
    STA L000D                            ; $C1A2
LC1A4:
    LDA L00B0_objY,x                     ; $C1A4
    CLC                                  ; $C1A6
    ADC a:LBBD6_EnemyBoxBottom,y         ; $C1A7
    STA L000E                            ; $C1AA
    LDY L000F                            ; $C1AC
    LDA L000D                            ; $C1AE
    STA a:L0001,y                        ; $C1B0
    LDA L000E                            ; $C1B3
    STA a:L0003,y                        ; $C1B5
    RTS                                  ; $C1B8
LC1B9_DrawHitSparks:
    ; @C1B9 Start each new spark with 6 timer ticks and free its slot when the timer reaches zero.
    LDX #$02                             ; $C1B9
LC1BB:
    LDA a:L03D8_sparkState,x             ; $C1BB
    BEQ LC1F3                            ; $C1BE
    CMP #$01                             ; $C1C0
    BNE LC1CB                            ; $C1C2
    LDA #$06                             ; $C1C4
    STA L0026,x                          ; $C1C6
    INC a:L03D8_sparkState,x             ; $C1C8
LC1CB:
    LDA L0026,x                          ; $C1CB
    BNE LC1D4                            ; $C1CD
    STA a:L03D8_sparkState,x             ; $C1CF
    BEQ LC1F3                            ; $C1D2
LC1D4:
    LDY L004C_sprLenB                    ; $C1D4
    LDA a:L03DC_sparkY,x                 ; $C1D6
    STA a:L06D0_sprListB,y               ; $C1D9
    INY                                  ; $C1DC
    LDA #$0B                             ; $C1DD
    STA a:L06D0_sprListB,y               ; $C1DF
    INY                                  ; $C1E2
    LDA a:L03C9_sparkAttr,x              ; $C1E3
    STA a:L06D0_sprListB,y               ; $C1E6
    INY                                  ; $C1E9
    LDA a:L03E0_sparkX,x                 ; $C1EA
    STA a:L06D0_sprListB,y               ; $C1ED
    INY                                  ; $C1F0
    STY L004C_sprLenB                    ; $C1F1
LC1F3:
    DEX                                  ; $C1F3
    BPL LC1BB                            ; $C1F4
    RTS                                  ; $C1F6
LC1F7_FindFreeSpark:
    ; @C1F7 Scan the three spark slots backwards and leave the free index or $FF in $0F while preserving X.
    TXA                                  ; $C1F7
    PHA                                  ; $C1F8
    LDX #$02                             ; $C1F9
LC1FB:
    LDA a:L03D8_sparkState,x             ; $C1FB
    BEQ LC203                            ; $C1FE
    DEX                                  ; $C200
    BPL LC1FB                            ; $C201
LC203:
    STX L000F                            ; $C203
    PLA                                  ; $C205
    TAX                                  ; $C206
    RTS                                  ; $C207
LC208_CheckPlayerHits:
    ; @C208 Scan slots 5 through 0 for a strike. Ground attacks need pose 1, but jumping attacks skip that test.
    LDA L0069_playerAction               ; $C208
    CMP #$0F                             ; $C20A
    BCC LC218                            ; $C20C
    AND #$04                             ; $C20E
    BNE LC224                            ; $C210
    LDA L0068_playerPose                 ; $C212
    CMP #$01                             ; $C214
    BEQ LC224                            ; $C216
LC218:
    ; @C218 Leaving the active pose clears the hit flag and chain count but preserves pending damage at $037A.
    LDA #$00                             ; $C218
    STA a:L04B6_attackLanded             ; $C21A
    STA a:L0386_multiHitCount            ; $C21D
    RTS                                  ; $C220
LC221:
    JMP a:LC2F2                          ; $C221
LC224:
    LDX #$05                             ; $C224
LC226:
    LDA L009F_objXHi,x                   ; $C226
    CMP #$01                             ; $C228
    BNE LC221                            ; $C22A
    LDA a:L04A0_objHealth,x              ; $C22C
    BMI LC221                            ; $C22F
    LDA L0080_objState,x                 ; $C231
    BEQ LC221                            ; $C233
    LDA L0087_objType,x                  ; $C235
    CMP #$0F                             ; $C237
    BEQ LC241                            ; $C239
    LDA L0080_objState,x                 ; $C23B
    AND #$08                             ; $C23D
    BNE LC221                            ; $C23F
LC241:
    LDA L0080_objState,x                 ; $C241
    AND #$04                             ; $C243
    BNE LC221                            ; $C245
    STA L000A                            ; $C247
    JSR a:LC65B_PlayerAttackBox          ; $C249
    LDA #$04                             ; $C24C
    STA L000F                            ; $C24E
    JSR a:LC169_EnemyHitBox              ; $C250
    JSR a:LC0F3_CheckHitBox              ; $C253
    BEQ LC221                            ; $C256
    LDA L0087_objType,x                  ; $C258
    CMP #$07                             ; $C25A
    BNE LC270                            ; $C25C
    LDA a:L038C_boss5Alert               ; $C25E
    BEQ LC26A                            ; $C261
    LDA L007B_bossPhase                  ; $C263
    CMP #$05                             ; $C265
    BCC LC270                            ; $C267
    RTS                                  ; $C269
LC26A:
    ; @C26A The first overlap alerts Mr. X and ends the scan. A later overlap can hurt him below phase 5.
    LDA #$01                             ; $C26A
    STA a:L038C_boss5Alert               ; $C26C
    RTS                                  ; $C26F
LC270:
    JSR a:LC2F8_PlayHitSound             ; $C270
    JSR a:LC322_GetHitDamage             ; $C273
    LDA L0087_objType,x                  ; $C276
    CMP #$02                             ; $C278
    BCC LC2AA                            ; $C27A
    CMP #$06                             ; $C27C
    BNE LC291                            ; $C27E
    LDA a:L0379_attackKind               ; $C280
    CMP #$02                             ; $C283
    BEQ LC291                            ; $C285
    LDA #$00                             ; $C287
    STA L0067_playerWalk                 ; $C289
    LDA #$01                             ; $C28B
    STA L007D_boss4Trick                 ; $C28D
    BNE LC2F2                            ; $C28F
LC291:
    CMP #$08                             ; $C291
    BEQ LC2F2                            ; $C293
    ; @C295 A spent strike skips both subtraction and cleanup, leaving the new damage available to the boss.
    LDA a:L04B6_attackLanded             ; $C295
    BNE LC2F2                            ; $C298
    LDA L0087_objType,x                  ; $C29A
    CMP #$0A                             ; $C29C
    BCS LC2AA                            ; $C29E
    CMP #$02                             ; $C2A0
    BEQ LC2AA                            ; $C2A2
    LDA L00FD_dmcSfxQueue                ; $C2A4
    ORA #$04                             ; $C2A6
    STA L00FD_dmcSfxQueue                ; $C2A8
LC2AA:
    LDA a:L04B6_attackLanded             ; $C2AA
    BEQ LC2B2                            ; $C2AD
    INC a:L0386_multiHitCount            ; $C2AF
LC2B2:
    LDA a:L0386_multiHitCount            ; $C2B2
    STA a:L04D5_objPointsStep,x          ; $C2B5
    LDA L0087_objType,x                  ; $C2B8
    CMP #$0A                             ; $C2BA
    BCS LC2EF                            ; $C2BC
    LDA L00C0_objFacing,x                ; $C2BE
    AND #$01                             ; $C2C0
    BNE LC2C6                            ; $C2C2
    LDA #$F8                             ; $C2C4
LC2C6:
    CLC                                  ; $C2C6
    ADC L008E_objX,x                     ; $C2C7
    STA L0001                            ; $C2C9
    LDY a:L0379_attackKind               ; $C2CB
    LDA a:LBC24_HitSparkY,y              ; $C2CE
    STA L0000                            ; $C2D1
    JSR a:LC01F_SpawnHitSpark            ; $C2D3
    STA a:L0490_objWasHit,x              ; $C2D6
    STA a:L04B6_attackLanded             ; $C2D9
    LDA #$00                             ; $C2DC
    STA a:L03C9_sparkAttr,y              ; $C2DE
    LDA #$01                             ; $C2E1
    STA a:L04A8_objHitFacing,x           ; $C2E3
    LDA L008E_objX,x                     ; $C2E6
    CMP L0094                            ; $C2E8
    BCC LC2EF                            ; $C2EA
    DEC a:L04A8_objHitFacing,x           ; $C2EC
LC2EF:
    JSR a:LC462_DamageObject             ; $C2EF
LC2F2:
    DEX                                  ; $C2F2
    BMI LC306_PlayHitSoundDone           ; $C2F3
    JMP a:LC226                          ; $C2F5
LC2F8_PlayHitSound:
    ; @C2F8 Queue noise for types below 10 except type 8, the Wizard double.
    LDA L0087_objType,x                  ; $C2F8
    CMP #$0A                             ; $C2FA
    BCS LC307_PlayObjHitSound            ; $C2FC
    CMP #$08                             ; $C2FE
    BEQ LC306_PlayHitSoundDone           ; $C300
    LDA #$01                             ; $C302
    STA L00FC_noiseSfxQueue              ; $C304
LC306_PlayHitSoundDone:
    ; @C306 The slot scan ends here when X goes negative. Type 8 also exits here without queuing noise.
    RTS                                  ; $C306
LC307_PlayObjHitSound:
    ; @C307 Types 10 through 13 and type 17 cue pulse effect 1. Type 15 cues effect 2.
    CMP #$0E                             ; $C307
    BCS LC310                            ; $C309
    LDA #$01                             ; $C30B
    STA L00FF_sq1SfxQueue                ; $C30D
    RTS                                  ; $C30F
LC310:
    CMP #$0F                             ; $C310
    BNE LC319                            ; $C312
    LDA #$02                             ; $C314
    STA L00FF_sq1SfxQueue                ; $C316
    RTS                                  ; $C318
LC319:
    CMP #$11                             ; $C319
    BNE LC321                            ; $C31B
    LDA #$01                             ; $C31D
    STA L00FF_sq1SfxQueue                ; $C31F
LC321:
    RTS                                  ; $C321
LC322_GetHitDamage:
    ; @C322 The attack and target select damage before the repeat check. A punch against the Giant writes 9 HP to $037A.
    LDA L0087_objType,x                  ; $C322
    TAY                                  ; $C324
    LDA a:LBC58_HitDamageRow,y           ; $C325
    STA L0000                            ; $C328
    CLC                                  ; $C32A
    ADC a:L0379_attackKind               ; $C32B
    TAY                                  ; $C32E
    LDA a:LBC6A_HitDamage,y              ; $C32F
    STA a:L037A_hitDamage                ; $C332
    RTS                                  ; $C335
LC336_CheckSmallObjectHits:
    ; @C336 Test active small objects against Thomas and clear the contact flag on separation so they can hit again.
    LDA L0087_objType,x                  ; $C336
    CMP #$0A                             ; $C338
    BCS LC33D                            ; $C33A
    RTS                                  ; $C33C
LC33D:
    LDA #$00                             ; $C33D
    STA a:L04B5_hitThisFrame             ; $C33F
    STX L000A                            ; $C342
    LDX #$00                             ; $C344
    JSR a:LC0B6_PlayerBodyBox            ; $C346
    LDX L000A                            ; $C349
    LDA L009F_objXHi,x                   ; $C34B
    CMP #$01                             ; $C34D
    BNE LC355                            ; $C34F
    LDA L0080_objState,x                 ; $C351
    BNE LC358                            ; $C353
LC355:
    JMP a:LC429                          ; $C355
LC358:
    LDA L0087_objType,x                  ; $C358
    CMP #$0E                             ; $C35A
    BNE LC364                            ; $C35C
    JSR a:LC433_EnemyAttackBox           ; $C35E
    JMP a:LC36B                          ; $C361
LC364:
    LDA #$04                             ; $C364
    STA L000F                            ; $C366
    JSR a:LC125_SmallObjectHitBox        ; $C368
LC36B:
    JSR a:LC0F3_CheckHitBox              ; $C36B
    BEQ LC355                            ; $C36E
    LDA L0087_objType,x                  ; $C370
    CMP #$10                             ; $C372
    BNE LC37C                            ; $C374
    LDA L0069_playerAction               ; $C376
    AND #$04                             ; $C378
    BNE LC38E                            ; $C37A
LC37C:
    CMP #$0A                             ; $C37C
    BNE LC389                            ; $C37E
    LDA L0080_objState,x                 ; $C380
    AND #$02                             ; $C382
    BEQ LC389                            ; $C384
    JMP a:LC432                          ; $C386
LC389:
    LDA a:L04B0_objHitPlayer,x           ; $C389
    BEQ LC391                            ; $C38C
LC38E:
    JMP a:LC432                          ; $C38E
LC391:
    LDA L0087_objType,x                  ; $C391
    TAY                                  ; $C393
    CMP #$10                             ; $C394
    BEQ LC39C                            ; $C396
    CMP #$0A                             ; $C398
    BNE LC3A2                            ; $C39A
LC39C:
    LDA #$04                             ; $C39C
    STA L00FF_sq1SfxQueue                ; $C39E
    BNE LC3C2                            ; $C3A0
LC3A2:
    CMP #$0C                             ; $C3A2
    BEQ LC3AA                            ; $C3A4
    CMP #$0D                             ; $C3A6
    BNE LC3B0                            ; $C3A8
LC3AA:
    LDA #$01                             ; $C3AA
    STA L00FC_noiseSfxQueue              ; $C3AC
    BNE LC3C2                            ; $C3AE
LC3B0:
    CMP #$0F                             ; $C3B0
    BNE LC3BA                            ; $C3B2
    LDA #$02                             ; $C3B4
    STA L00FF_sq1SfxQueue                ; $C3B6
    BNE LC3C2                            ; $C3B8
LC3BA:
    CMP #$11                             ; $C3BA
    BNE LC3C2                            ; $C3BC
    LDA #$01                             ; $C3BE
    STA L00FC_noiseSfxQueue              ; $C3C0
LC3C2:
    LDA L0053_gameB                      ; $C3C2
    BNE LC3CB                            ; $C3C4
    TYA                                  ; $C3C6
    CLC                                  ; $C3C7
    ADC #$12                             ; $C3C8
    TAY                                  ; $C3CA
LC3CB:
    LDA a:LBC34_EnemyDamage,y            ; $C3CB
    STA a:L037A_hitDamage                ; $C3CE
    LDA L00B0_objY,x                     ; $C3D1
    CLC                                  ; $C3D3
    ADC #$04                             ; $C3D4
    STA L0000                            ; $C3D6
    LDA L0094                            ; $C3D8
    STA L0001                            ; $C3DA
    JSR a:LC01F_SpawnHitSpark            ; $C3DC
    STA a:L0496_playerHit                ; $C3DF
    STA a:L04B0_objHitPlayer,x           ; $C3E2
    LSR a                                ; $C3E5
    STA L0067_playerWalk                 ; $C3E6
    LDA #$01                             ; $C3E8
    STA a:L03C9_sparkAttr,y              ; $C3EA
    STX L000A                            ; $C3ED
    LDA L005F_floor                      ; $C3EF
    CMP #$03                             ; $C3F1
    BNE LC408                            ; $C3F3
    LDA L0087_objType,x                  ; $C3F5
    CMP #$0B                             ; $C3F7
    BEQ LC403                            ; $C3F9
    CMP #$0E                             ; $C3FB
    BEQ LC403                            ; $C3FD
    CMP #$10                             ; $C3FF
    BCC LC408                            ; $C401
LC403:
    LDA #$01                             ; $C403
    STA a:L04B5_hitThisFrame             ; $C405
LC408:
    LDX #$06                             ; $C408
    JSR a:LC462_DamageObject             ; $C40A
    LDX L000A                            ; $C40D
    LDA L0087_objType,x                  ; $C40F
    CMP #$0E                             ; $C411
    BCS LC41E                            ; $C413
LC415:
    JSR a:LB8CD_SpawnEffect              ; $C415
    JSR a:LB243_FreeObject               ; $C418
    JMP a:LC429                          ; $C41B
LC41E:
    CMP #$0F                             ; $C41E
    BEQ LC415                            ; $C420
    CMP #$11                             ; $C422
    BEQ LC415                            ; $C424
    JMP a:LC430                          ; $C426
LC429:
    STX L000A                            ; $C429
    LDA #$00                             ; $C42B
    STA a:L04B0_objHitPlayer,x           ; $C42D
LC430:
    LDX L000A                            ; $C430
LC432:
    RTS                                  ; $C432
LC433_EnemyAttackBox:
    ; @C433 Only mode 3 with a nonzero step uses the facing offsets. Otherwise both horizontal bounds become zero.
    LDA a:L04B8_objMode,x                ; $C433
    CMP #$03                             ; $C436
    BNE LC45B                            ; $C438
    LDA L00C7_objStep,x                  ; $C43A
    BEQ LC45B                            ; $C43C
    LDY L00C0_objFacing,x                ; $C43E
    LDA a:LBD76_EnemyAttackLeft,y        ; $C440
    CLC                                  ; $C443
    ADC L008E_objX,x                     ; $C444
    STA L0004                            ; $C446
    LDA a:LBD78_EnemyAttackRight,y       ; $C448
    CLC                                  ; $C44B
    ADC L008E_objX,x                     ; $C44C
    STA L0006                            ; $C44E
    LDA a:LBD7C_EnemyAttackTop,y         ; $C450
    STA L0005                            ; $C453
    LDA a:LBD7A_EnemyAttackBottom,y      ; $C455
    STA L0007                            ; $C458
    RTS                                  ; $C45A
LC45B:
    LDA #$00                             ; $C45B
    STA L0004                            ; $C45D
    STA L0006                            ; $C45F
    RTS                                  ; $C461
LC462_DamageObject:
    ; @C462 Subtract pending damage once. Exactly 0 HP survives and only a negative result starts defeat.
    LDA a:L04A0_objHealth,x              ; $C462
    BPL LC46A                            ; $C465
LC467:
    JMP a:LC541_ClearHitDamage           ; $C467
LC46A:
    LDA #$FF                             ; $C46A
    STA a:L04C0_popupPoints,x            ; $C46C
    LDA a:L04A0_objHealth,x              ; $C46F
    SEC                                  ; $C472
    SBC a:L037A_hitDamage                ; $C473
    STA a:L04A0_objHealth,x              ; $C476
    BMI LC497                            ; $C479
    CPX #$06                             ; $C47B
    BNE LC467                            ; $C47D
    LDA L0069_playerAction               ; $C47F
    AND #$04                             ; $C481
    BEQ LC467                            ; $C483
    LDY L0068_playerPose                 ; $C485
    CPY #$04                             ; $C487
    BCC LC467                            ; $C489
    LDA a:LBDB5_HitPoseMap,y             ; $C48B
    STA L0068_playerPose                 ; $C48E
    LDA #$00                             ; $C490
    STA L0021_timersFast                 ; $C492
    JMP a:LC541_ClearHitDamage           ; $C494
LC497:
    LDA L0087_objType,x                  ; $C497
    CMP #$0E                             ; $C499
    BNE LC4A3                            ; $C49B
    LDA #$01                             ; $C49D
    STA L00FF_sq1SfxQueue                ; $C49F
    BNE LC4AB                            ; $C4A1
LC4A3:
    CMP #$0F                             ; $C4A3
    BNE LC4AB                            ; $C4A5
    LDA #$02                             ; $C4A7
    STA L00FF_sq1SfxQueue                ; $C4A9
LC4AB:
    JSR a:LC547_AwardPoints              ; $C4AB
    CPX #$05                             ; $C4AE
    BCC LC467                            ; $C4B0
    BNE LC4E5                            ; $C4B2
    LDA #$00                             ; $C4B4
    STA L007A_bossStep                   ; $C4B6
    STA L007B_bossPhase                  ; $C4B8
    LDA #$08                             ; $C4BA
    STA L00FD_dmcSfxQueue                ; $C4BC
    LDA L0087_objType,x                  ; $C4BE
    CMP #$06                             ; $C4C0
    BEQ LC4CE                            ; $C4C2
    CMP #$07                             ; $C4C4
    BNE LC4E2                            ; $C4C6
    LDA #$05                             ; $C4C8
    STA L0052_ppuJob                     ; $C4CA
    BNE LC4E2                            ; $C4CC
LC4CE:
    LDA a:L039B_boss4DoubleOn            ; $C4CE
    BEQ LC541_ClearHitDamage             ; $C4D1
    STX L000F                            ; $C4D3
    LDA #$00                             ; $C4D5
    STA a:L039B_boss4DoubleOn            ; $C4D7
    LDX a:L039C_boss4DoubleSlot          ; $C4DA
    JSR a:LB243_FreeObject               ; $C4DD
    LDX L000F                            ; $C4E0
LC4E2:
    JMP a:LC541_ClearHitDamage           ; $C4E2
LC4E5:
    LDA L006C_timerMode                  ; $C4E5
    CMP #$02                             ; $C4E7
    BEQ LC541_ClearHitDamage             ; $C4E9
    LDY L005F_floor                      ; $C4EB
    LDA a:L04B5_hitThisFrame             ; $C4ED
    BEQ LC4F8_PlayDefeatSound            ; $C4F0
    LDA a:LBDB0_BossHitDmc,y             ; $C4F2
    STA a:L048F_bossDmcSfx               ; $C4F5
LC4F8_PlayDefeatSound:
    ; @C4F8 Timeout and lethal damage both stop the clock, set the knockout flag and move Thomas down 8 px.
    LDA #$08                             ; $C4F8
    STA L00FD_dmcSfxQueue                ; $C4FA
    LSR a                                ; $C4FC
    STA L00FE_sq2SfxQueue                ; $C4FD
    STA L00BD                            ; $C4FF
    LDY #$04                             ; $C501
    LDA #$01                             ; $C503
    STA L0086                            ; $C505
    LDA L0069_playerAction               ; $C507
    AND #$01                             ; $C509
    STA a:L04AE                          ; $C50B
    BEQ LC517                            ; $C50E
    TYA                                  ; $C510
    EOR #$FF                             ; $C511
    TAY                                  ; $C513
    INY                                  ; $C514
    DEC L00E5                            ; $C515
LC517:
    TYA                                  ; $C517
    CLC                                  ; $C518
    ADC L00D4                            ; $C519
    STA L00D4                            ; $C51B
    BCC LC521                            ; $C51D
    INC L00E5                            ; $C51F
LC521:
    LDA L00B6                            ; $C521
    CLC                                  ; $C523
    ADC #$08                             ; $C524
    STA L00B6                            ; $C526
    LDA #$00                             ; $C528
    STA L006C_timerMode                  ; $C52A
    LDA #$FF                             ; $C52C
    STA a:L04A6_playerHealth             ; $C52E
    STA a:L038F_playerFrameChanged       ; $C531
    STA a:L038D_playerKnockedOut         ; $C534
    LDA #$1B                             ; $C537
    STA L0052_ppuJob                     ; $C539
    LDA L0063_ppuCtrlExtra               ; $C53B
    BEQ LC541_ClearHitDamage             ; $C53D
    INC L00BD                            ; $C53F
LC541_ClearHitDamage:
    ; @C541 Clear the shared damage byte even if the target already had negative health.
    LDA #$00                             ; $C541
    STA a:L037A_hitDamage                ; $C543
    RTS                                  ; $C546
LC547_AwardPoints:
    ; @C547 Skip player slot 6. For enemy defeats, add the chain offset to the attack tier before looking up points.
    TXA                                  ; $C547
    PHA                                  ; $C548
    CPX #$06                             ; $C549
    BEQ LC5BC                            ; $C54B
    INC a:L03B1_killCount                ; $C54D
    LDA L0087_objType,x                  ; $C550
    TAY                                  ; $C552
    LDA a:LBCCB_PointsRowLo,y            ; $C553
    STA L0000                            ; $C556
    LDA a:LBCDD_PointsRowHi,y            ; $C558
    STA L0001                            ; $C55B
    LDA a:L0379_attackKind               ; $C55D
    TAY                                  ; $C560
    LDA (L0000),y                        ; $C561
    STA L0004                            ; $C563
    CLC                                  ; $C565
    ADC a:L04D5_objPointsStep,x          ; $C566
    TAY                                  ; $C569
    LDA L0087_objType,x                  ; $C56A
    BNE LC585                            ; $C56C
    ; @C56E Only type 0 at count 12 resets $03B1. A jump kick then overrides the award with 5,000 points.
    LDA a:L03B1_killCount                ; $C56E
    CMP #$0C                             ; $C571
    BNE LC585                            ; $C573
    LDA #$00                             ; $C575
    STA a:L03B1_killCount                ; $C577
    LDA a:L0379_attackKind               ; $C57A
    CMP #$05                             ; $C57D
    BNE LC585                            ; $C57F
    LDY #$19                             ; $C581
    BNE LC59A                            ; $C583
LC585:
    LDA L0087_objType,x                  ; $C585
    CMP #$0D                             ; $C587
    BEQ LC58F                            ; $C589
    CMP #$0F                             ; $C58B
    BNE LC59A                            ; $C58D
LC58F:
    LDA L001A                            ; $C58F
    AND #$03                             ; $C591
    STA L000F                            ; $C593
    TYA                                  ; $C595
    CLC                                  ; $C596
    ADC L000F                            ; $C597
    TAY                                  ; $C599
LC59A:
    LDA a:LBD2B_ScoreIndex,y             ; $C59A
    STA L0006                            ; $C59D
    TAY                                  ; $C59F
    LDA a:LBD45_ScoreEntries,y           ; $C5A0
    STA L0005                            ; $C5A3
    AND #$F0                             ; $C5A5
    LSR a                                ; $C5A7
    LSR a                                ; $C5A8
    LSR a                                ; $C5A9
    LSR a                                ; $C5AA
    TAX                                  ; $C5AB
    ; @C5AC Demo mode skips the score deposit but still sets the popup position and lifetime.
    LDA a:L0537_demoMode                 ; $C5AC
    BNE LC5BC                            ; $C5AF
    LDA L0005                            ; $C5B1
    AND #$0F                             ; $C5B3
    CLC                                  ; $C5B5
    ADC a:L0521,x                        ; $C5B6
    STA a:L0521,x                        ; $C5B9
LC5BC:
    PLA                                  ; $C5BC
    TAX                                  ; $C5BD
    CPX #$06                             ; $C5BE
    BEQ LC5FC                            ; $C5C0
    LDA L00C0_objFacing,x                ; $C5C2
    AND #$01                             ; $C5C4
    TAY                                  ; $C5C6
    LDA L008E_objX,x                     ; $C5C7
    CLC                                  ; $C5C9
    ADC a:LBCA0_PopupDX,y                ; $C5CA
    STA a:L04C7_popupX,x                 ; $C5CD
    LDA #$04                             ; $C5D0
    STA L0000                            ; $C5D2
    LDA L0087_objType,x                  ; $C5D4
    CMP #$01                             ; $C5D6
    BNE LC5E4                            ; $C5D8
    LDA L00B0_objY,x                     ; $C5DA
    CMP #$84                             ; $C5DC
    BCS LC5E4                            ; $C5DE
    LDA #$88                             ; $C5E0
    BNE LC5E9                            ; $C5E2
LC5E4:
    LDA L00B0_objY,x                     ; $C5E4
    SEC                                  ; $C5E6
    SBC L0000                            ; $C5E7
LC5E9:
    STA a:L04CE_popupY,x                 ; $C5E9
    LDA L0006                            ; $C5EC
    STA a:L04C0_popupPoints,x            ; $C5EE
    LDA #$0B                             ; $C5F1
    CPX #$05                             ; $C5F3
    BNE LC5F9                            ; $C5F5
    LDA #$50                             ; $C5F7
LC5F9:
    STA a:L03A2_popupTimer,x             ; $C5F9
LC5FC:
    RTS                                  ; $C5FC
LC5FD_DrawScorePopups:
    ; @C5FD Count down each active popup and draw its tiles 8 px apart, including the final tick.
    LDA #$05                             ; $C5FD
    STA L0000                            ; $C5FF
LC601:
    LDX L0000                            ; $C601
    LDA a:L03A2_popupTimer,x             ; $C603
    BEQ LC651                            ; $C606
    DEC a:L03A2_popupTimer,x             ; $C608
    LDA a:L04C0_popupPoints,x            ; $C60B
    BMI LC656                            ; $C60E
    TAY                                  ; $C610
    INY                                  ; $C611
    LDA a:LBD45_ScoreEntries,y           ; $C612
    STA L0001                            ; $C615
    INY                                  ; $C617
    STY L0002                            ; $C618
    LDA a:L04C7_popupX,x                 ; $C61A
    STA L0003                            ; $C61D
    LDA a:L04CE_popupY,x                 ; $C61F
    STA L0004                            ; $C622
LC624:
    LDY L004C_sprLenB                    ; $C624
    LDA L0004                            ; $C626
    STA a:L06D0_sprListB,y               ; $C628
    INY                                  ; $C62B
    LDX L0002                            ; $C62C
    LDA a:LBD45_ScoreEntries,x           ; $C62E
    STA a:L06D0_sprListB,y               ; $C631
    INY                                  ; $C634
    INX                                  ; $C635
    STX L0002                            ; $C636
    LDA #$00                             ; $C638
    STA a:L06D0_sprListB,y               ; $C63A
    INY                                  ; $C63D
    LDA L0003                            ; $C63E
    STA a:L06D0_sprListB,y               ; $C640
    CLC                                  ; $C643
    ADC #$08                             ; $C644
    STA L0003                            ; $C646
    INY                                  ; $C648
    STY L004C_sprLenB                    ; $C649
    DEC L0001                            ; $C64B
    BNE LC624                            ; $C64D
    BEQ LC656                            ; $C64F
LC651:
    LDA #$FF                             ; $C651
    STA a:L04C0_popupPoints,x            ; $C653
LC656:
    DEC L0000                            ; $C656
    BPL LC601                            ; $C658
    RTS                                  ; $C65A
LC65B_PlayerAttackBox:
    ; @C65B Jumping takes priority over crouching when choosing the strike box. Facing mirrors its horizontal reach.
    STX L000B                            ; $C65B
    LDX L000A                            ; $C65D
    LDY #$00                             ; $C65F
    LDA L0069_playerAction               ; $C661
    AND #$02                             ; $C663
    BEQ LC669                            ; $C665
    LDY #$02                             ; $C667
LC669:
    LDA L0069_playerAction               ; $C669
    AND #$04                             ; $C66B
    BEQ LC671                            ; $C66D
    LDY #$04                             ; $C66F
LC671:
    LDA L0069_playerAction               ; $C671
    AND #$10                             ; $C673
    BEQ LC678                            ; $C675
    INY                                  ; $C677
LC678:
    STY a:L0379_attackKind               ; $C678
    LDA a:LBC0C_AttackBoxTop,y           ; $C67B
    STA L0001,x                          ; $C67E
    LDA a:LBC12_AttackBoxBottom,y        ; $C680
    STA L0003,x                          ; $C683
    LDA a:LBC18_AttackBoxReach,y         ; $C685
    STA L000A                            ; $C688
    LDA L0069_playerAction               ; $C68A
    LSR a                                ; $C68C
    BCS LC6A0                            ; $C68D
    LDA L000A                            ; $C68F
    EOR #$FF                             ; $C691
    STA L000A                            ; $C693
    INC L000A                            ; $C695
    LDA L0094                            ; $C697
    CLC                                  ; $C699
    ADC L000A                            ; $C69A
    STA L0002,x                          ; $C69C
    BNE LC6A7                            ; $C69E
LC6A0:
    LDA L0094                            ; $C6A0
    CLC                                  ; $C6A2
    ADC L000A                            ; $C6A3
    STA L0000,x                          ; $C6A5
LC6A7:
    LDA L0069_playerAction               ; $C6A7
    LSR a                                ; $C6A9
    BCS LC6BA                            ; $C6AA
    LDA L0094                            ; $C6AC
    CMP #$1A                             ; $C6AE
    BCS LC6C0                            ; $C6B0
LC6B2:
    LDA #$00                             ; $C6B2
    STA L0001,x                          ; $C6B4
    STA L0003,x                          ; $C6B6
    BEQ LC6FB                            ; $C6B8
LC6BA:
    LDA L0094                            ; $C6BA
    CMP #$E6                             ; $C6BC
    BCS LC6B2                            ; $C6BE
LC6C0:
    LDA a:LBC1E_AttackBoxWidth,y         ; $C6C0
    STA L000A                            ; $C6C3
    LDA L0069_playerAction               ; $C6C5
    LSR a                                ; $C6C7
    BCS LC6DB                            ; $C6C8
    LDA L000A                            ; $C6CA
    EOR #$FF                             ; $C6CC
    STA L000A                            ; $C6CE
    INC L000A                            ; $C6D0
    LDA L0002,x                          ; $C6D2
    CLC                                  ; $C6D4
    ADC L000A                            ; $C6D5
    STA L0000,x                          ; $C6D7
    BNE LC6E2                            ; $C6D9
LC6DB:
    LDA L0000,x                          ; $C6DB
    CLC                                  ; $C6DD
    ADC L000A                            ; $C6DE
    STA L0002,x                          ; $C6E0
LC6E2:
    LDA L0069_playerAction               ; $C6E2
    LSR a                                ; $C6E4
    BCS LC6F5                            ; $C6E5
    LDA L0094                            ; $C6E7
    CMP #$1A                             ; $C6E9
    BCS LC6FB                            ; $C6EB
LC6ED:
    LDA #$00                             ; $C6ED
    STA L0001,x                          ; $C6EF
    STA L0003,x                          ; $C6F1
    BEQ LC6FB                            ; $C6F3
LC6F5:
    LDA L0094                            ; $C6F5
    CMP #$E6                             ; $C6F7
    BCS LC6ED                            ; $C6F9
LC6FB:
    LDX L000B                            ; $C6FB
LC6FD_PlayerAttackBoxDone:
    ; @C6FD The strike box restores X before this exit. The clock also exits here when no tick is due.
    RTS                                  ; $C6FD
LC6FE_TickFloorTimer:
    ; @C6FE While the clock runs, add 16 fractional units per update and spend 52 units per timer tick.
    LDA L006C_timerMode                  ; $C6FE
    BEQ LC6FD_PlayerAttackBoxDone        ; $C700
    LDA a:L03AB_timerFrac                ; $C702
    CLC                                  ; $C705
    ADC #$10                             ; $C706
    STA a:L03AB_timerFrac                ; $C708
    CMP #$34                             ; $C70B
    BCC LC6FD_PlayerAttackBoxDone        ; $C70D
    SEC                                  ; $C70F
    SBC #$34                             ; $C710
    STA a:L03AB_timerFrac                ; $C712
LC715_DecFloorTime:
    ; @C715 Borrow through four decimal digits. A tick below zero ends the bonus or knocks Thomas out during play.
    DEC a:L0393                          ; $C715
    BPL LC6FD_PlayerAttackBoxDone        ; $C718
LC71A:
    DEC a:L0392                          ; $C71A
    BMI LC725                            ; $C71D
    LDA #$09                             ; $C71F
    STA a:L0393                          ; $C721
    RTS                                  ; $C724
LC725:
    DEC a:L0391                          ; $C725
    BMI LC74A                            ; $C728
    LDA a:L0390_floorTime                ; $C72A
    BNE LC743                            ; $C72D
    LDA L006C_timerMode                  ; $C72F
    CMP #$02                             ; $C731
    BEQ LC743                            ; $C733
    LDA a:L0391                          ; $C735
    CMP #$03                             ; $C738
    BNE LC743                            ; $C73A
    LDA #$02                             ; $C73C
    STA L00FB_musicQueue                 ; $C73E
    STA a:L048E_hurryOn                  ; $C740
LC743:
    LDA #$0A                             ; $C743
    STA a:L0392                          ; $C745
    BNE LC71A                            ; $C748
LC74A:
    DEC a:L0390_floorTime                ; $C74A
    BMI LC756                            ; $C74D
    LDA #$0A                             ; $C74F
    STA a:L0391                          ; $C751
    BNE LC725                            ; $C754
LC756:
    LDA #$02                             ; $C756
    STA a:L0368_timeOver                 ; $C758
    LDX #$03                             ; $C75B
    LDA #$00                             ; $C75D
LC75F:
    STA a:L0390_floorTime,x              ; $C75F
    DEX                                  ; $C762
    BPL LC75F                            ; $C763
    LDA L006C_timerMode                  ; $C765
    CMP #$02                             ; $C767
    BEQ LC6FD_PlayerAttackBoxDone        ; $C769
    LDA #$00                             ; $C76B
    STA L0067_playerWalk                 ; $C76D
    JMP a:LC4F8_PlayDefeatSound          ; $C76F
LC772_PutFloorTime:
    ; @C772 Queue all four timer digits at $20DA, including leading zeros.
    LDY a:L0300_ppuBufLen                ; $C772
    LDA #$20                             ; $C775
    STA a:L0301_ppuBuffer,y              ; $C777
    INY                                  ; $C77A
    LDA #$DA                             ; $C77B
    STA a:L0301_ppuBuffer,y              ; $C77D
    INY                                  ; $C780
    LDA #$04                             ; $C781
    STA a:L0301_ppuBuffer,y              ; $C783
    INY                                  ; $C786
    LDX #$00                             ; $C787
LC789:
    LDA a:L0390_floorTime,x              ; $C789
    STA a:L0301_ppuBuffer,y              ; $C78C
    INY                                  ; $C78F
    INX                                  ; $C790
    CPX #$04                             ; $C791
    BCC LC789                            ; $C793
    LDA #$00                             ; $C795
    STA a:L0301_ppuBuffer,y              ; $C797
    STY a:L0300_ppuBufLen                ; $C79A
    RTS                                  ; $C79D
LC79E_ApplyObjectFall:
    ; @C79E Use the current fall step to select a vertical offset without advancing the step here.
    LDA a:L0486_objFallStep,x            ; $C79E
    TAY                                  ; $C7A1
    LDA a:LBCAA_FallSteps,y              ; $C7A2
LC7A5_AddObjY:
    ; @C7A5 Add the offset in A to the slot Y coordinate with byte wrap and no incoming carry.
    CLC                                  ; $C7A5
    ADC L00B0_objY,x                     ; $C7A6
    STA L00B0_objY,x                     ; $C7A8
LC7AA_AddObjYDone:
    ; @C7AA The vertical move leaves the new Y in A. An expired clock also exits here before the bars update.
    RTS                                  ; $C7AA
LC7AB_UpdateHud:
    ; @C7AB When the heal timer expires during play, a boss with 0 HP to 47 HP gains 1 HP and waits 13 slow ticks.
    LDA a:L0368_timeOver                 ; $C7AB
    BNE LC7AA_AddObjYDone                ; $C7AE
    LDA a:L0366_paused                   ; $C7B0
    ORA a:L0367_pauseDelay               ; $C7B3
    BNE LC7CC                            ; $C7B6
    LDA a:L04A5_bossHealth               ; $C7B8
    BMI LC7CC                            ; $C7BB
    CMP #$30                             ; $C7BD
    BCS LC7CC                            ; $C7BF
    LDA L003E_bossHealTimer              ; $C7C1
    BNE LC7CC                            ; $C7C3
    LDA #$0D                             ; $C7C5
    STA L003E_bossHealTimer              ; $C7C7
    INC a:L04A5_bossHealth               ; $C7C9
LC7CC:
    LDY a:L0300_ppuBufLen                ; $C7CC
    LDX #$05                             ; $C7CF
LC7D1:
    LDA #$FC                             ; $C7D1
    STA a:L0304,y                        ; $C7D3
    STA a:L030D,y                        ; $C7D6
    INY                                  ; $C7D9
    DEX                                  ; $C7DA
    BPL LC7D1                            ; $C7DB
    LDY a:L0300_ppuBufLen                ; $C7DD
    LDA #$20                             ; $C7E0
    STA a:L0301_ppuBuffer,y              ; $C7E2
    STA a:L030A,y                        ; $C7E5
    LDA #$A8                             ; $C7E8
    STA a:L0302,y                        ; $C7EA
    LDA #$E8                             ; $C7ED
    STA a:L030B,y                        ; $C7EF
    LDA #$06                             ; $C7F2
    STA a:L0303,y                        ; $C7F4
    STA a:L030C,y                        ; $C7F7
    LDA #$17                             ; $C7FA
    STA L0003                            ; $C7FC
    LDA #$04                             ; $C7FE
    STA L0004                            ; $C800
    LDX #$01                             ; $C802
LC804:
    LDA #$38                             ; $C804
    STA L0002                            ; $C806
    LDA #$00                             ; $C808
    STA L0001                            ; $C80A
    LDA a:L04A5_bossHealth,x             ; $C80C
    BEQ LC834                            ; $C80F
    BMI LC841                            ; $C811
    LSR a                                ; $C813
    LSR a                                ; $C814
    LSR a                                ; $C815
    STA L0000                            ; $C816
    LDA a:L04A5_bossHealth,x             ; $C818
    AND #$07                             ; $C81B
    STA L0001                            ; $C81D
LC81F:
    LDA L0000                            ; $C81F
    BEQ LC841                            ; $C821
    LDA #$FD                             ; $C823
    STA a:L0304,y                        ; $C825
    INY                                  ; $C828
    LDA #$08                             ; $C829
    CLC                                  ; $C82B
    ADC L0002                            ; $C82C
    STA L0002                            ; $C82E
    DEC L0000                            ; $C830
    BNE LC81F                            ; $C832
LC834:
    LDA a:L0388_playerLost               ; $C834
    BNE LC841                            ; $C837
    LDA L006C_timerMode                  ; $C839
    CMP #$02                             ; $C83B
    BEQ LC841                            ; $C83D
    INC L0002                            ; $C83F
LC841:
    JSR a:LC85E_PutBarEndSprite          ; $C841
    LDA a:L0300_ppuBufLen                ; $C844
    CLC                                  ; $C847
    ADC #$09                             ; $C848
    TAY                                  ; $C84A
    DEX                                  ; $C84B
    BPL LC804                            ; $C84C
    LDA a:L0300_ppuBufLen                ; $C84E
    CLC                                  ; $C851
    ADC #$12                             ; $C852
    STA a:L0300_ppuBufLen                ; $C854
    TAY                                  ; $C857
    LDA #$00                             ; $C858
    STA a:L0301_ppuBuffer,y              ; $C85A
    RTS                                  ; $C85D
LC85E_PutBarEndSprite:
    ; @C85E Add the health remainder to the adjusted bar base. At 24 HP, the cap sprite exposes one extra pixel.
    LDY L0004                            ; $C85E
    LDA #$10                             ; $C860
    CLC                                  ; $C862
    ADC L0003                            ; $C863
    STA L0003                            ; $C865
    STA a:L0204,y                        ; $C867
    LDA #$21                             ; $C86A
    STA a:L0206,y                        ; $C86C
    LDA #$FE                             ; $C86F
    CPX #$01                             ; $C871
    BEQ LC87C                            ; $C873
    LDA #$20                             ; $C875
    STA a:L0206,y                        ; $C877
    LDA #$FD                             ; $C87A
LC87C:
    STA a:L0205,y                        ; $C87C
    LDA L0002                            ; $C87F
    CLC                                  ; $C881
    ADC L0001                            ; $C882
    STA a:L0207,y                        ; $C884
    LDA #$00                             ; $C887
    STA L0004                            ; $C889
LC88B_CheckBossHitsDone:
    ; @C88B The bar tip writer shares this exit with skipped boss checks, including the Giant at exactly 0 HP.
    RTS                                  ; $C88B
LC88C_CheckBossHits:
    ; @C88C The staff fighter and Giant can hit on step 1 from phase 2 onward. A miss clears the hit flag.
    LDA L0085                            ; $C88C
    BEQ LC88B_CheckBossHitsDone          ; $C88E
    LDA L008C                            ; $C890
    CMP #$03                             ; $C892
    BEQ LC8A1                            ; $C894
    CMP #$05                             ; $C896
    BNE LC88B_CheckBossHitsDone          ; $C898
    LDA a:L04A5_bossHealth               ; $C89A
    BEQ LC88B_CheckBossHitsDone          ; $C89D
    BMI LC88B_CheckBossHitsDone          ; $C89F
LC8A1:
    LDA L00A4                            ; $C8A1
    LSR a                                ; $C8A3
    BCS LC8AC                            ; $C8A4
LC8A6:
    LDA #$00                             ; $C8A6
    STA a:L04B5_hitThisFrame             ; $C8A8
    RTS                                  ; $C8AB
LC8AC:
    LDA L007B_bossPhase                  ; $C8AC
    CMP #$02                             ; $C8AE
    BCC LC8A6                            ; $C8B0
    LDA L007A_bossStep                   ; $C8B2
    CMP #$01                             ; $C8B4
    BNE LC8A6                            ; $C8B6
    JSR a:LC1F7_FindFreeSpark            ; $C8B8
    LDY L000F                            ; $C8BB
    LDX #$00                             ; $C8BD
    LDA L007B_bossPhase                  ; $C8BF
    CMP #$03                             ; $C8C1
    BNE LC8C6                            ; $C8C3
    INX                                  ; $C8C5
LC8C6:
    LDA a:LBCA6_BossBoxLeft,x            ; $C8C6
    STA L000F                            ; $C8C9
    LDA a:LBCA2_BossBoxTop,x             ; $C8CB
    STA L0001                            ; $C8CE
    CLC                                  ; $C8D0
    ADC #$08                             ; $C8D1
    STA a:L03DC_sparkY,y                 ; $C8D3
    LDA a:LBCA4_BossBoxBottom,x          ; $C8D6
    STA L0003                            ; $C8D9
    LDA L008C                            ; $C8DB
    CMP #$05                             ; $C8DD
    BNE LC8E5                            ; $C8DF
    LDA #$08                             ; $C8E1
    STA L000F                            ; $C8E3
LC8E5:
    LDA L0093                            ; $C8E5
    CLC                                  ; $C8E7
    ADC L000F                            ; $C8E8
    STA L0000                            ; $C8EA
    LDA L0093                            ; $C8EC
    CLC                                  ; $C8EE
    ADC a:LBCA8_BossBoxRight,x           ; $C8EF
    STA L0002                            ; $C8F2
    LDA L0094                            ; $C8F4
    SEC                                  ; $C8F6
    SBC #$04                             ; $C8F7
    STA a:L03E0_sparkX,y                 ; $C8F9
    LDA #$01                             ; $C8FC
    STA a:L03C9_sparkAttr,y              ; $C8FE
    STY L000A                            ; $C901
    LDX #$04                             ; $C903
    JSR a:LC0B6_PlayerBodyBox            ; $C905
    JSR a:LC0F3_CheckHitBox              ; $C908
    BEQ LC8A6                            ; $C90B
    LDA a:L04B5_hitThisFrame             ; $C90D
    BNE LC93C                            ; $C910
    LDY L000A                            ; $C912
    LDA #$01                             ; $C914
    STA a:L03D8_sparkState,y             ; $C916
    STA a:L0496_playerHit                ; $C919
    STA a:L04B5_hitThisFrame             ; $C91C
    LSR a                                ; $C91F
    STA L0067_playerWalk                 ; $C920
    LDX L008C                            ; $C922
    LDA L0053_gameB                      ; $C924
    BNE LC92D                            ; $C926
    TXA                                  ; $C928
    CLC                                  ; $C929
    ADC #$12                             ; $C92A
    TAX                                  ; $C92C
LC92D:
    LDA a:LBC34_EnemyDamage,x            ; $C92D
    CLC                                  ; $C930
    ; @C931 Add pending damage to the boss attack. The Giant can deal 21 HP by adding 9 HP from a spent punch to a 12 HP kick.
    ADC a:L037A_hitDamage                ; $C931
    STA a:L037A_hitDamage                ; $C934
    LDX #$06                             ; $C937
    JSR a:LC462_DamageObject             ; $C939
LC93C:
    RTS                                  ; $C93C
LC93D_CheckBoomerangHits:
    ; @C93D Each boomerang checks its last damaging state. A new hit costs 12 HP in Game A or 18 HP in Game B.
    LDX #$01                             ; $C93D
LC93F:
    LDA a:L03F8_boomerangState,x         ; $C93F
    BEQ LC9B7                            ; $C942
    LDA a:L03F8_boomerangState,x         ; $C944
    CMP #$01                             ; $C947
    BEQ LC9B7                            ; $C949
    CMP #$05                             ; $C94B
    BEQ LC9B7                            ; $C94D
    LDA #$00                             ; $C94F
    STA a:L04B5_hitThisFrame             ; $C951
    LDA a:L0402_boomerangXHi,x           ; $C954
    CMP #$01                             ; $C957
    BNE LC9B7                            ; $C959
    LDA a:L0400_boomerangX,x             ; $C95B
    STA L000A                            ; $C95E
    LDA a:L0404_boomerangY,x             ; $C960
    STA L000B                            ; $C963
    JSR a:LC094_PointHitBox              ; $C965
    JSR a:LC0F3_CheckHitBox              ; $C968
    BEQ LC9B7                            ; $C96B
    LDA a:L03F8_boomerangState,x         ; $C96D
    CMP a:L040E_boomerangLive,x          ; $C970
    BEQ LC9B7                            ; $C973
    LDA L0053_gameB                      ; $C975
    BEQ LC97D                            ; $C977
    LDA #$12                             ; $C979
    BNE LC97F                            ; $C97B
LC97D:
    LDA #$0C                             ; $C97D
LC97F:
    STA a:L037A_hitDamage                ; $C97F
    LDA #$01                             ; $C982
    STA a:L04B5_hitThisFrame             ; $C984
    STX L0000                            ; $C987
    LDX #$06                             ; $C989
    JSR a:LC462_DamageObject             ; $C98B
    LDX L0000                            ; $C98E
    JSR a:LC1F7_FindFreeSpark            ; $C990
    LDY L000F                            ; $C993
    ; @C995 Without a free spark slot the boomerang skips recording the hit even though Thomas already lost health.
    BMI LC9B7                            ; $C995
    LDA a:L0404_boomerangY,x             ; $C997
    STA a:L03DC_sparkY,y                 ; $C99A
    LDA a:L0400_boomerangX,x             ; $C99D
    STA a:L03E0_sparkX,y                 ; $C9A0
    LDA #$01                             ; $C9A3
    STA a:L03D8_sparkState,y             ; $C9A5
    STA a:L0496_playerHit                ; $C9A8
    STA a:L03C9_sparkAttr,y              ; $C9AB
    LSR a                                ; $C9AE
    STA L0067_playerWalk                 ; $C9AF
    LDA a:L03F8_boomerangState,x         ; $C9B1
    STA a:L040E_boomerangLive,x          ; $C9B4
LC9B7:
    DEX                                  ; $C9B7
    BPL LC93F                            ; $C9B8
    RTS                                  ; $C9BA
LC9BB_SmallEnemyContact:
    ; @C9BB A prepared small fighter can hop when Thomas crouches and the stored distance byte is 46 through 49.
    LDA a:L0410_hopState,x               ; $C9BB
    BNE LC9FE                            ; $C9BE
    LDA L005F_floor                      ; $C9C0
    CMP #$04                             ; $C9C2
    BNE LC9CC                            ; $C9C4
    LDA L00DF_objWorldXHi,x              ; $C9C6
    CMP #$03                             ; $C9C8
    BCC LC9FD                            ; $C9CA
LC9CC:
    LDA L0080_objState,x                 ; $C9CC
    AND #$10                             ; $C9CE
    BEQ LC9F7                            ; $C9D0
    LDA a:L04DC_objDistance,x            ; $C9D2
    CMP #$32                             ; $C9D5
    BCS LC9FD                            ; $C9D7
    CMP #$2E                             ; $C9D9
    BCC LC9F7                            ; $C9DB
    LDA L0069_playerAction               ; $C9DD
    AND #$02                             ; $C9DF
    BEQ LC9F7                            ; $C9E1
    LDA #$01                             ; $C9E3
    STA a:L0410_hopState,x               ; $C9E5
    LSR a                                ; $C9E8
    STA a:L0414_hopStep,x                ; $C9E9
    STA a:L041C_hopRise,x                ; $C9EC
    STA a:L0394_hopUnused,x              ; $C9EF
    LDA L00B0_objY,x                     ; $C9F2
    STA a:L0418_hopStartY,x              ; $C9F4
LC9F7:
    LDA L0080_objState,x                 ; $C9F7
    AND #$0F                             ; $C9F9
    STA L0080_objState,x                 ; $C9FB
LC9FD:
    RTS                                  ; $C9FD
LC9FE:
    LDA L006E_lastStep                   ; $C9FE
    CLC                                  ; $CA00
    ADC a:L0414_hopStep,x                ; $CA01
    STA a:L0414_hopStep,x                ; $CA04
    CMP #$0E                             ; $CA07
    BCS LCA22                            ; $CA09
    LDA #$00                             ; $CA0B
    STA L00B7_objPose,x                  ; $CA0D
    CMP #$08                             ; $CA0F
    BCS LCA17                            ; $CA11
    LDA #$0B                             ; $CA13
    STA L00B7_objPose,x                  ; $CA15
LCA17:
    LDA a:L0414_hopStep,x                ; $CA17
    STA a:L041C_hopRise,x                ; $CA1A
    JSR a:LCB2F_HopYStart                ; $CA1D
    BNE LCA80                            ; $CA20
LCA22:
    CMP #$18                             ; $CA22
    BCS LCA38                            ; $CA24
    LDA #$09                             ; $CA26
    STA L00B7_objPose,x                  ; $CA28
    LDA a:L0414_hopStep,x                ; $CA2A
    SEC                                  ; $CA2D
    SBC #$0E                             ; $CA2E
    STA a:L041C_hopRise,x                ; $CA30
    JSR a:LCB15_HopYRise                 ; $CA33
    BNE LCA80                            ; $CA36
LCA38:
    CMP #$20                             ; $CA38
    BCS LCA42                            ; $CA3A
    LDA #$09                             ; $CA3C
    STA L00B7_objPose,x                  ; $CA3E
    BNE LCA80                            ; $CA40
LCA42:
    CMP #$2A                             ; $CA42
    BCS LCA58                            ; $CA44
    LDA #$0A                             ; $CA46
    STA L00B7_objPose,x                  ; $CA48
    LDA a:L0414_hopStep,x                ; $CA4A
    SEC                                  ; $CA4D
    SBC #$20                             ; $CA4E
    STA a:L041C_hopRise,x                ; $CA50
    JSR a:LCB22_HopYFall                 ; $CA53
    BNE LCA80                            ; $CA56
LCA58:
    CMP #$38                             ; $CA58
    BCS LCA6E                            ; $CA5A
    LDA #$0B                             ; $CA5C
    STA L00B7_objPose,x                  ; $CA5E
    LDA a:L0414_hopStep,x                ; $CA60
    SEC                                  ; $CA63
    SBC #$2A                             ; $CA64
    STA a:L041C_hopRise,x                ; $CA66
    JSR a:LCB3E_HopYLand                 ; $CA69
    BNE LCA80                            ; $CA6C
LCA6E:
    LDA #$87                             ; $CA6E
    STA L00B0_objY,x                     ; $CA70
    LDA L0080_objState,x                 ; $CA72
    AND #$0F                             ; $CA74
    STA L0080_objState,x                 ; $CA76
    LDA #$00                             ; $CA78
    STA a:L0410_hopState,x               ; $CA7A
    STA L00B7_objPose,x                  ; $CA7D
    RTS                                  ; $CA7F
LCA80:
    LDA L00B0_objY,x                     ; $CA80
    CLC                                  ; $CA82
    ADC #$20                             ; $CA83
    STA L0001                            ; $CA85
    CLC                                  ; $CA87
    ADC #$08                             ; $CA88
    STA L0003                            ; $CA8A
    LDA L008E_objX,x                     ; $CA8C
    SEC                                  ; $CA8E
    SBC #$04                             ; $CA8F
    STA L0000                            ; $CA91
    CLC                                  ; $CA93
    ADC #$08                             ; $CA94
    STA L0002                            ; $CA96
    STX L000F                            ; $CA98
    LDX #$04                             ; $CA9A
    JSR a:LC0B6_PlayerBodyBox            ; $CA9C
    LDX L000F                            ; $CA9F
    JSR a:LC0F3_CheckHitBox              ; $CAA1
    BEQ LCACE                            ; $CAA4
    LDA #$01                             ; $CAA6
    STA L00FC_noiseSfxQueue              ; $CAA8
    LDA L0069_playerAction               ; $CAAA
    AND #$02                             ; $CAAC
    BNE LCAD4                            ; $CAAE
    DEC a:L04A0_objHealth,x              ; $CAB0
    LDY #$00                             ; $CAB3
    LDA L0069_playerAction               ; $CAB5
    AND #$04                             ; $CAB7
    BEQ LCABD                            ; $CAB9
    LDY #$04                             ; $CABB
LCABD:
    TYA                                  ; $CABD
    STA a:L0379_attackKind               ; $CABE
    LDA #$00                             ; $CAC1
    STA a:L04D5_objPointsStep,x          ; $CAC3
    LDA L00C0_objFacing,x                ; $CAC6
    STA a:L04A8_objHitFacing,x           ; $CAC8
    JSR a:LC547_AwardPoints              ; $CACB
LCACE:
    LDA #$00                             ; $CACE
    STA a:L04B0_objHitPlayer,x           ; $CAD0
    RTS                                  ; $CAD3
LCAD4:
    ; @CAD4 A fresh crouching contact reverses hop progress and costs Thomas 5 HP in Game A or 10 HP in Game B.
    LDA a:L04B0_objHitPlayer,x           ; $CAD4
    BNE LCB14                            ; $CAD7
    LDA L0053_gameB                      ; $CAD9
    BEQ LCAE1                            ; $CADB
    LDA #$0A                             ; $CADD
    BNE LCAE3                            ; $CADF
LCAE1:
    LDA #$05                             ; $CAE1
LCAE3:
    STA a:L037A_hitDamage                ; $CAE3
    LDA #$38                             ; $CAE6
    SEC                                  ; $CAE8
    SBC a:L0414_hopStep,x                ; $CAE9
    STA a:L0414_hopStep,x                ; $CAEC
    LDA #$98                             ; $CAEF
    STA L0000                            ; $CAF1
    LDA L0094                            ; $CAF3
    SEC                                  ; $CAF5
    SBC #$04                             ; $CAF6
    STA L0001                            ; $CAF8
    JSR a:LC01F_SpawnHitSpark            ; $CAFA
    STA a:L0496_playerHit                ; $CAFD
    STA a:L04B0_objHitPlayer,x           ; $CB00
    LSR a                                ; $CB03
    STA L0067_playerWalk                 ; $CB04
    LDA #$01                             ; $CB06
    STA a:L03C9_sparkAttr,y              ; $CB08
    STX L000A                            ; $CB0B
    LDX #$06                             ; $CB0D
    JSR a:LC462_DamageObject             ; $CB0F
    LDX L000A                            ; $CB12
LCB14:
    RTS                                  ; $CB14
LCB15_HopYRise:
    ; @CB15 Start the second ascent 30 px above takeoff and subtract another 1 px per step.
    LDA a:L0418_hopStartY,x              ; $CB15
    SEC                                  ; $CB18
    SBC #$1E                             ; $CB19
    SEC                                  ; $CB1B
    SBC a:L041C_hopRise,x                ; $CB1C
    STA L00B0_objY,x                     ; $CB1F
    RTS                                  ; $CB21
LCB22_HopYFall:
    ; @CB22 Measure descent from 40 px above takeoff, adding 1 px per step.
    LDA a:L0418_hopStartY,x              ; $CB22
    SEC                                  ; $CB25
    SBC #$28                             ; $CB26
    CLC                                  ; $CB28
    ADC a:L041C_hopRise,x                ; $CB29
    STA L00B0_objY,x                     ; $CB2C
    RTS                                  ; $CB2E
LCB2F_HopYStart:
    ; @CB2F Recompute early ascent from the saved takeoff height at 2 px per step.
    LDA a:L041C_hopRise,x                ; $CB2F
    ASL a                                ; $CB32
    STA L0000                            ; $CB33
    LDA a:L0418_hopStartY,x              ; $CB35
    SEC                                  ; $CB38
    SBC L0000                            ; $CB39
    STA L00B0_objY,x                     ; $CB3B
    RTS                                  ; $CB3D
LCB3E_HopYLand:
    ; @CB3E Resume descent at 2 px per step from 30 px above the saved takeoff position.
    LDA a:L041C_hopRise,x                ; $CB3E
    ASL a                                ; $CB41
    STA L0000                            ; $CB42
    LDA a:L0418_hopStartY,x              ; $CB44
    SEC                                  ; $CB47
    SBC #$1E                             ; $CB48
    CLC                                  ; $CB4A
    ADC L0000                            ; $CB4B
    STA L00B0_objY,x                     ; $CB4D
    RTS                                  ; $CB4F
LCB50_CheckFragmentHits:
    ; @CB50 Set carry on fragment contact after charging Thomas 19 HP in Game A or 25 HP in Game B.
    LDA L00AA,x                          ; $CB50
    CMP #$01                             ; $CB52
    BNE LCBA2                            ; $CB54
    LDA a:L0430_fragmentActive,x         ; $CB56
    BEQ LCBA2                            ; $CB59
    LDA L0099,x                          ; $CB5B
    STA L000A                            ; $CB5D
    LDA a:L0421_fragmentY,x              ; $CB5F
    STA L000B                            ; $CB62
    JSR a:LC094_PointHitBox              ; $CB64
    JSR a:LC0F3_CheckHitBox              ; $CB67
    BEQ LCBA2                            ; $CB6A
    LDA L0053_gameB                      ; $CB6C
    BEQ LCB74                            ; $CB6E
    LDA #$19                             ; $CB70
    BNE LCB76                            ; $CB72
LCB74:
    LDA #$13                             ; $CB74
LCB76:
    STA a:L037A_hitDamage                ; $CB76
    STX L000A                            ; $CB79
    LDX #$06                             ; $CB7B
    JSR a:LC462_DamageObject             ; $CB7D
    LDX L000A                            ; $CB80
    LDA a:L0421_fragmentY,x              ; $CB82
    CLC                                  ; $CB85
    ADC #$04                             ; $CB86
    STA L0000                            ; $CB88
    LDA L0094                            ; $CB8A
    STA L0001                            ; $CB8C
    JSR a:LC01F_SpawnHitSpark            ; $CB8E
    STA a:L0496_playerHit                ; $CB91
    LSR a                                ; $CB94
    STA L0067_playerWalk                 ; $CB95
    LDA #$01                             ; $CB97
    STA a:L03C9_sparkAttr,y              ; $CB99
    LDA #$01                             ; $CB9C
    STA L00FC_noiseSfxQueue              ; $CB9E
    SEC                                  ; $CBA0
    RTS                                  ; $CBA1
LCBA2:
    CLC                                  ; $CBA2
    RTS                                  ; $CBA3
LCBA4_AddScore:
    ; @CBA4 Carry decimal digits right to left, keep the raw sum in the seventh byte and clear all pending digits.
    LDX #$06                             ; $CBA4
    CLC                                  ; $CBA6
LCBA7:
    LDA a:L0530_score,x                  ; $CBA7
    ADC a:L0520_scoreAdd,x               ; $CBAA
    STA a:L0530_score,x                  ; $CBAD
    DEX                                  ; $CBB0
    BMI LCBC4                            ; $CBB1
    SEC                                  ; $CBB3
    SBC #$0A                             ; $CBB4
    BCC LCBBE                            ; $CBB6
    STA a:L0531,x                        ; $CBB8
    SEC                                  ; $CBBB
    BCS LCBA7                            ; $CBBC
LCBBE:
    STA a:L0527_scoreCarryDummy          ; $CBBE
    CLC                                  ; $CBC1
    BCC LCBA7                            ; $CBC2
LCBC4:
    LDA #$00                             ; $CBC4
    LDX #$06                             ; $CBC6
LCBC8:
    STA a:L0520_scoreAdd,x               ; $CBC8
    DEX                                  ; $CBCB
    BPL LCBC8                            ; $CBCC
    RTS                                  ; $CBCE
LCBCF_PutScore:
    ; @CBCF Send the six low digits to the player score display, omitting the high byte at $0530.
    LDY a:L0300_ppuBufLen                ; $CBCF
    INY                                  ; $CBD2
    LDA a:L0528_scorePpuHi               ; $CBD3
    STA a:L0300_ppuBufLen,y              ; $CBD6
    INY                                  ; $CBD9
    LDA a:L0529_scorePpuLo               ; $CBDA
    STA a:L0300_ppuBufLen,y              ; $CBDD
    INY                                  ; $CBE0
    LDA #$06                             ; $CBE1
    STA a:L0300_ppuBufLen,y              ; $CBE3
    INY                                  ; $CBE6
    LDX #$00                             ; $CBE7
LCBE9:
    LDA a:L0531,x                        ; $CBE9
    STA a:L0300_ppuBufLen,y              ; $CBEC
    INY                                  ; $CBEF
    INX                                  ; $CBF0
    CPX #$06                             ; $CBF1
    BNE LCBE9                            ; $CBF3
    LDA #$00                             ; $CBF5
    STA a:L0300_ppuBufLen,y              ; $CBF7
    DEY                                  ; $CBFA
    STY a:L0300_ppuBufLen                ; $CBFB
    RTS                                  ; $CBFE
LCBFF_UpdateTopScore:
    ; @CBFF Compare all seven bytes from most significant to least and replace the Game A or B record only on a gain.
    LDX #$00                             ; $CBFF
    LDY #$00                             ; $CC01
    LDA L0053_gameB                      ; $CC03
    BEQ LCC09                            ; $CC05
    LDY #$07                             ; $CC07
LCC09:
    LDA a:L0530_score,x                  ; $CC09
    CMP a:L0510_topScores,y              ; $CC0C
    BEQ LCC15                            ; $CC0F
    BCS LCC1C                            ; $CC11
    BCC LCC30                            ; $CC13
LCC15:
    INY                                  ; $CC15
    INX                                  ; $CC16
    CPX #$07                             ; $CC17
    BNE LCC09                            ; $CC19
    RTS                                  ; $CC1B
LCC1C:
    LDX #$06                             ; $CC1C
    LDY #$06                             ; $CC1E
    LDA L0053_gameB                      ; $CC20
    BEQ LCC26                            ; $CC22
    LDY #$0D                             ; $CC24
LCC26:
    LDA a:L0530_score,x                  ; $CC26
    STA a:L0510_topScores,y              ; $CC29
    DEY                                  ; $CC2C
    DEX                                  ; $CC2D
    BPL LCC26                            ; $CC2E
LCC30:
    RTS                                  ; $CC30
LCC31_PutTopScore:
    ; @CC31 Display only the low six digits of the high score for the selected game mode.
    LDA #$06                             ; $CC31
    STA L0000                            ; $CC33
    LDX #$00                             ; $CC35
    LDA L0053_gameB                      ; $CC37
    BEQ LCC3D                            ; $CC39
    LDX #$07                             ; $CC3B
LCC3D:
    LDY a:L0300_ppuBufLen                ; $CC3D
    INY                                  ; $CC40
    LDA a:L052A_topScorePpuHi            ; $CC41
    STA a:L0300_ppuBufLen,y              ; $CC44
    INY                                  ; $CC47
    LDA a:L052B_topScorePpuLo            ; $CC48
    STA a:L0300_ppuBufLen,y              ; $CC4B
    INY                                  ; $CC4E
    LDA #$06                             ; $CC4F
    STA a:L0300_ppuBufLen,y              ; $CC51
    INY                                  ; $CC54
LCC55:
    LDA a:L0511,x                        ; $CC55
    STA a:L0300_ppuBufLen,y              ; $CC58
    INY                                  ; $CC5B
    INX                                  ; $CC5C
    DEC L0000                            ; $CC5D
    BNE LCC55                            ; $CC5F
    LDA #$00                             ; $CC61
    STA a:L0300_ppuBufLen,y              ; $CC63
    DEY                                  ; $CC66
    STY a:L0300_ppuBufLen                ; $CC67
    RTS                                  ; $CC6A
LCC6B_PutLives:
    ; @CC6B Display reserve lives for the active player. Three lives show as two reserves and zero stays zero.
    LDY a:L0300_ppuBufLen                ; $CC6B
    LDA #$20                             ; $CC6E
    STA a:L0301_ppuBuffer,y              ; $CC70
    LDA #$F1                             ; $CC73
    STA a:L0302,y                        ; $CC75
    LDA #$01                             ; $CC78
    STA a:L0303,y                        ; $CC7A
    LDX L0055_currentPlayer              ; $CC7D
    LDA L005C_lives,x                    ; $CC7F
    TAX                                  ; $CC81
    BEQ LCC85                            ; $CC82
    DEX                                  ; $CC84
LCC85:
    TXA                                  ; $CC85
    STA a:L0304,y                        ; $CC86
    TYA                                  ; $CC89
    CLC                                  ; $CC8A
    ADC #$04                             ; $CC8B
    STA a:L0300_ppuBufLen                ; $CC8D
    RTS                                  ; $CC90
LCC91_SetHudSprites:
    ; @CC91 Copy three fixed HUD sprite records into the sprite buffer starting at $020C.
    LDX #$0B                             ; $CC91
LCC93:
    LDA a:LBD7E_HudSprites,x             ; $CC93
    STA a:L020C,x                        ; $CC96
    DEX                                  ; $CC99
    BPL LCC93                            ; $CC9A
    RTS                                  ; $CC9C
LCC9D_HealthBonus:
    ; @CC9D Spend 1 HP and queue 100 points or 1,000 points unless the subtraction went below zero.
    LDA #$02                             ; $CC9D
    STA L006C_timerMode                  ; $CC9F
    LDA #$01                             ; $CCA1
    STA a:L037A_hitDamage                ; $CCA3
    LDA a:L04A6_playerHealth             ; $CCA6
    SEC                                  ; $CCA9
    SBC a:L037A_hitDamage                ; $CCAA
    STA a:L04A6_playerHealth             ; $CCAD
    BMI LCCC5_BonusDoneSec               ; $CCB0
    LDA a:L03B2_bigHealthBonus           ; $CCB2
    BNE LCCBE                            ; $CCB5
    LDA #$01                             ; $CCB7
    STA a:L0524                          ; $CCB9
    BNE LCCC3                            ; $CCBC
LCCBE:
    LDA #$01                             ; $CCBE
    STA a:L0523                          ; $CCC0
LCCC3:
    CLC                                  ; $CCC3
    RTS                                  ; $CCC4
LCCC5_BonusDoneSec:
    ; @CCC5 Set carry on bonus underflow. Spending the last health point or timer tick still leaves carry clear.
    SEC                                  ; $CCC5
    RTS                                  ; $CCC6
LCCC7_TimeBonus:
    ; @CCC7 Attempt up to eight clock ticks, adding 10 points and checking the high score after each paid tick.
    LDA #$02                             ; $CCC7
    STA L006C_timerMode                  ; $CCC9
    LDA #$07                             ; $CCCB
    STA L0000                            ; $CCCD
LCCCF:
    JSR a:LC715_DecFloorTime             ; $CCCF
    LDA a:L0368_timeOver                 ; $CCD2
    BNE LCCC5_BonusDoneSec               ; $CCD5
    LDA #$01                             ; $CCD7
    STA a:L0525                          ; $CCD9
    JSR a:LCBA4_AddScore                 ; $CCDC
    JSR a:LCBFF_UpdateTopScore           ; $CCDF
    DEC L0000                            ; $CCE2
    BPL LCCCF                            ; $CCE4
    CLC                                  ; $CCE6
    RTS                                  ; $CCE7
LCCE8_CheckExtraLife:
    ; @CCE8 Outside demos, grant one extra life per player when the ten-thousands digit is at least 5.
    LDA a:L0537_demoMode                 ; $CCE8
    BNE LCD04                            ; $CCEB
    LDX L0055_currentPlayer              ; $CCED
    LDA a:L052D_extraLifeGiven,x         ; $CCEF
    BNE LCD04                            ; $CCF2
    LDA a:L0532                          ; $CCF4
    CMP #$05                             ; $CCF7
    BCC LCD04                            ; $CCF9
    LDA #$01                             ; $CCFB
    STA L00FE_sq2SfxQueue                ; $CCFD
    INC L005C_lives,x                    ; $CCFF
    INC a:L052D_extraLifeGiven,x         ; $CD01
LCD04:
    RTS                                  ; $CD04
LCD05_BlinkFloorMarker:
    ; @CD05 Flip the marker tile when the timer expires and queue a write to the current floor position every call.
    LDY L005F_floor                      ; $CD05
    LDA L0047_floorMarkerTimer           ; $CD07
    BNE LCD18                            ; $CD09
    LDA L0079_floorMarkerBlink           ; $CD0B
    EOR #$01                             ; $CD0D
    STA L0079_floorMarkerBlink           ; $CD0F
    LDA #$02                             ; $CD11
    STA L0047_floorMarkerTimer           ; $CD13
    JMP a:LCD26                          ; $CD15
LCD18:
    NOP                                  ; $CD18
    LDA L0079_floorMarkerBlink           ; $CD19
    ORA #$00                             ; $CD1B
    STA L0079_floorMarkerBlink           ; $CD1D
    LDA #$02                             ; $CD1F
    STA L0000                            ; $CD21
    NOP                                  ; $CD23
    NOP                                  ; $CD24
    NOP                                  ; $CD25
LCD26:
    LDA a:LBD8A_FloorMarkerLo,y          ; $CD26
    STA L0001                            ; $CD29
    LDA a:LBD8F_FloorMarkerHi,y          ; $CD2B
    STA L0002                            ; $CD2E
    LDY #$00                             ; $CD30
    LDX a:L0300_ppuBufLen                ; $CD32
    LDA (L0001),y                        ; $CD35
    STA a:L0301_ppuBuffer,x              ; $CD37
    INY                                  ; $CD3A
    INX                                  ; $CD3B
    LDA (L0001),y                        ; $CD3C
    STA a:L0301_ppuBuffer,x              ; $CD3E
    INX                                  ; $CD41
    LDA #$01                             ; $CD42
    STA a:L0301_ppuBuffer,x              ; $CD44
    INX                                  ; $CD47
    LDY L0079_floorMarkerBlink           ; $CD48
    LDA a:LBD9E_FloorMarkerTiles,y       ; $CD4A
    STA a:L0301_ppuBuffer,x              ; $CD4D
    INX                                  ; $CD50
    LDA #$00                             ; $CD51
    STA a:L0301_ppuBuffer,x              ; $CD53
    STX a:L0300_ppuBufLen                ; $CD56
    RTS                                  ; $CD59
LCD5A_CheckBoss5Hits:
    ; @CD5A Mr. X tests contact on step 2 of phases 2 through 5 and replaces pending damage with his own.
    LDA L008C                            ; $CD5A
    CMP #$07                             ; $CD5C
    BEQ LCD61                            ; $CD5E
LCD60:
    RTS                                  ; $CD60
LCD61:
    LDA L007B_bossPhase                  ; $CD61
    CMP #$02                             ; $CD63
    BCC LCDD7                            ; $CD65
    CMP #$06                             ; $CD67
    BCS LCDD7                            ; $CD69
    LDA L007A_bossStep                   ; $CD6B
    CMP #$02                             ; $CD6D
    BNE LCDD7                            ; $CD6F
    LDY L007B_bossPhase                  ; $CD71
    DEY                                  ; $CD73
    DEY                                  ; $CD74
    LDA L0093                            ; $CD75
    CLC                                  ; $CD77
    ADC a:LBDA8_Boss5BoxLeft,y           ; $CD78
    STA L0000                            ; $CD7B
    LDA a:LBDA0_Boss5BoxTop,y            ; $CD7D
    STA L0001                            ; $CD80
    LDA L0000                            ; $CD82
    CLC                                  ; $CD84
    ADC a:LBDAC_Boss5BoxRight,y          ; $CD85
    STA L0002                            ; $CD88
    LDA a:LBDA4_Boss5BoxBottom,y         ; $CD8A
    STA L0003                            ; $CD8D
    STY L000A                            ; $CD8F
    LDX #$04                             ; $CD91
    JSR a:LC0B6_PlayerBodyBox            ; $CD93
    JSR a:LC0F3_CheckHitBox              ; $CD96
    BEQ LCDD7                            ; $CD99
    LDA a:L04B5_hitThisFrame             ; $CD9B
    BNE LCD60                            ; $CD9E
    LDY L008C                            ; $CDA0
    LDA L0053_gameB                      ; $CDA2
    BNE LCDAB                            ; $CDA4
    TYA                                  ; $CDA6
    CLC                                  ; $CDA7
    ADC #$12                             ; $CDA8
    TAY                                  ; $CDAA
LCDAB:
    LDA a:LBC34_EnemyDamage,y            ; $CDAB
    STA a:L037A_hitDamage                ; $CDAE
    LDY L000A                            ; $CDB1
    LDA a:LBDA0_Boss5BoxTop,y            ; $CDB3
    STA L0000                            ; $CDB6
    LDA L0094                            ; $CDB8
    SEC                                  ; $CDBA
    SBC #$04                             ; $CDBB
    STA L0001                            ; $CDBD
    JSR a:LC01F_SpawnHitSpark            ; $CDBF
    STA a:L0496_playerHit                ; $CDC2
    STA a:L04B5_hitThisFrame             ; $CDC5
    LSR a                                ; $CDC8
    STA L0067_playerWalk                 ; $CDC9
    LDA #$01                             ; $CDCB
    STA a:L03C9_sparkAttr,y              ; $CDCD
    STA L00FC_noiseSfxQueue              ; $CDD0
    LDX #$06                             ; $CDD2
    JMP a:LC462_DamageObject             ; $CDD4
LCDD7:
    LDA #$00                             ; $CDD7
    STA a:L04B5_hitThisFrame             ; $CDD9
    RTS                                  ; $CDDC

; $CDDD padding
LCDDD:
    .res 15, $FF                         ; $CDDD

; $CDEC data
LCDEC_BossAttackRange:
LCDF1_BossWaitPage = * + 5
LCDF6_BossBackOffTimeUnused = * + 10
LCDFA_Boss1AttackTime = * + 14
LCE0E_BossAttackPoses = * + 34
LCE14_BossBackOffTime = * + 40
LCE24_BoomerangDelay = * + 56
LCE28_BoomerangThrowPoses = * + 60
LCE3C_BoomerangArcDY = * + 80
LCE4E_DifficultyThresholds = * + 98
LCE4F = * + 99
LCE50 = * + 100
LCE5E_RandomResultA = * + 114
LCE62_RandomResultB = * + 118
LCE66_BoomerangTiles = * + 122
LCE6A_BoomerangAttrs = * + 126
LCE6E_BossAttackTime = * + 130
LCE82_Boss4CastTime = * + 150
LCE86_Boss4CastPoses = * + 154
LCE9B_Boss4MissileY = * + 175
LCE9E_Boss4CastDelay = * + 178
LCEAE_Boss4BackOffTime = * + 194
LCEB0_Boss4SparkDY = * + 196
LCEC1_Boss4SparkAttr = * + 213
    .incbin "assets.bin", 5865, 221

; $CEC9 pointers
LCEC9_Boss5Phases:
    .word LD328_Boss5Walk                ; $CEC9
    .word LD328_Boss5Walk                ; $CECB
    .word LD38A_Boss5Attack              ; $CECD
    .word LD38A_Boss5Attack              ; $CECF
    .word LD38A_Boss5Attack              ; $CED1
    .word LD445_Boss5JumpPhase           ; $CED3
    .word LD475_Boss5BlockPhase          ; $CED5
    .word LD482_Boss5HitPhase            ; $CED7

; $CED9 data
LCED9_Boss5AttackPoses:
LCEDE_Boss5StepTime = * + 5
LCEE2_Boss5JumpY = * + 9
LCEE8_Boss5JumpTime = * + 15
LCEEE_Boss5GuardChance = * + 21
LCF1E_Boss5PartDY = * + 69
LCF34_Boss5PartDX = * + 91
LCF4A_Boss5PartTiles = * + 113
    .incbin "assets.bin", 6086, 115

; $CF4C split
LCF4C_BossChoiceLo:
    .lobytes LCF56_BossChoiceF1          ; $CF4C
    .lobytes LCF56_BossChoiceF1          ; $CF4D
    .lobytes LCF5E_BossChoiceF3          ; $CF4E
    .lobytes LCF66_BossChoiceF4          ; $CF4F
    .lobytes LCF6E_BossChoiceF5          ; $CF50
LCF51_BossChoiceHi:
    .hibytes LCF56_BossChoiceF1          ; $CF51
    .hibytes LCF56_BossChoiceF1          ; $CF52
    .hibytes LCF5E_BossChoiceF3          ; $CF53
    .hibytes LCF66_BossChoiceF4          ; $CF54
    .hibytes LCF6E_BossChoiceF5          ; $CF55

; $CF56 data
LCF56_BossChoiceF1:
LCF5E_BossChoiceF3 = * + 8
LCF66_BossChoiceF4 = * + 16
LCF6E_BossChoiceF5 = * + 24
    .incbin "assets.bin", 6201, 32

; $CF76 split
LCF76_BossCountLo:
    .lobytes LCF80_BossCountF1           ; $CF76
    .lobytes LCF80_BossCountF1           ; $CF77
    .lobytes LCF88_BossCountF3           ; $CF78
    .lobytes LCF90_BossCountF4           ; $CF79
    .lobytes LCF98_BossCountF5           ; $CF7A
LCF7B_BossCountHi:
    .hibytes LCF80_BossCountF1           ; $CF7B
    .hibytes LCF80_BossCountF1           ; $CF7C
    .hibytes LCF88_BossCountF3           ; $CF7D
    .hibytes LCF90_BossCountF4           ; $CF7E
    .hibytes LCF98_BossCountF5           ; $CF7F

; $CF80 data
LCF80_BossCountF1:
LCF88_BossCountF3 = * + 8
LCF90_BossCountF4 = * + 16
LCF98_BossCountF5 = * + 24
    .incbin "assets.bin", 6233, 32

; $CFA0 code
LCFA0_Boss1Handler:
    ; @CFA0 A hit on step 3 pushes the staff fighter back 14 px before the position clamp and counterattack.
    LDA a:L0495                          ; $CFA0
    BEQ LCFCC_BossFight                  ; $CFA3
    LDA #$00                             ; $CFA5
    STA a:L0495                          ; $CFA7
    LDA L007A_bossStep                   ; $CFAA
    CMP #$03                             ; $CFAC
    BNE LCFC9                            ; $CFAE
    LDY #$F2                             ; $CFB0
    JSR a:LB21F_AddObjWorldXY            ; $CFB2
    LDA L00E4                            ; $CFB5
    BNE LCFC1                            ; $CFB7
    LDA #$70                             ; $CFB9
    CMP L00D3                            ; $CFBB
    BCC LCFC1                            ; $CFBD
    STA L00D3                            ; $CFBF
LCFC1:
    JSR a:LD103_BossCounterAttack        ; $CFC1
    LDA #$1C                             ; $CFC4
    STA L0030                            ; $CFC6
    RTS                                  ; $CFC8
LCFC9:
    JMP a:LD103_BossCounterAttack        ; $CFC9
LCFCC_BossFight:
    ; @CFCC Phase 0 approaches and phase 1 retreats. Later phases count down attack steps as the delay expires.
    LDA L007B_bossPhase                  ; $CFCC
    BEQ LCFD7                            ; $CFCE
    CMP #$02                             ; $CFD0
    BCS LCFDD                            ; $CFD2
    JMP a:LD569_BossBackOff              ; $CFD4
LCFD7:
    JSR a:LD505_BossApproach             ; $CFD7
    BCS LCFEF_BossStartAttack            ; $CFDA
    RTS                                  ; $CFDC
LCFDD:
    LDA L0030                            ; $CFDD
    BNE LD038_BossFightDone              ; $CFDF
    DEC L00BC                            ; $CFE1
    DEC L007A_bossStep                   ; $CFE3
    BPL LCFFD_BossAttackStepTime         ; $CFE5
    STA L007A_bossStep                   ; $CFE7
    STA L00BC                            ; $CFE9
    DEC L007C_bossAttacksLeft            ; $CFEB
    BEQ LD039_BossEndAttacks             ; $CFED
LCFEF_BossStartAttack:
    ; @CFEF The staff fighter and Giant take the phase from Y and start ordinary attacks at stage 2.
    JSR a:LD5CE_ChooseBossAttack         ; $CFEF
    STY L007B_bossPhase                  ; $CFF2
    LDA #$02                             ; $CFF4
LCFF6_BossSetAttack:
    ; @CFF6 A sets the stage while Y selects the pose, so a counter can change the pose without changing the phase.
    STA L007A_bossStep                   ; $CFF6
    LDA a:LCE0E_BossAttackPoses,y        ; $CFF8
    STA L00BC                            ; $CFFB
LCFFD_BossAttackStepTime:
    ; @CFFD Cap difficulty at index 2 for timing, then handle the stage 2 windup separately.
    LDA L00BE_difficulty                 ; $CFFD
    CMP #$02                             ; $CFFF
    BCC LD005                            ; $D001
    LDA #$02                             ; $D003
LD005:
    ASL a                                ; $D005
    ASL a                                ; $D006
    LDX L007A_bossStep                   ; $D007
    CPX #$02                             ; $D009
    BNE LD020                            ; $D00B
    CMP #$00                             ; $D00D
    BEQ LD013                            ; $D00F
    LDA #$04                             ; $D011
LD013:
    CLC                                  ; $D013
    ADC #$0C                             ; $D014
    STA L0001                            ; $D016
    ; @D018 The low two bits of $1A give the first-loop Giant a windup of 19, 20, 22 or 21 updates in that order.
    LDA L001A                            ; $D018
    AND #$03                             ; $D01A
    ORA L0001                            ; $D01C
    BNE LD022                            ; $D01E
LD020:
    ORA L007A_bossStep                   ; $D020
LD022:
    TAY                                  ; $D022
    LDA L005F_floor                      ; $D023
    BEQ LD02C                            ; $D025
    LDA a:LCE6E_BossAttackTime,y         ; $D027
    BNE LD02F                            ; $D02A
LD02C:
    LDA a:LCDFA_Boss1AttackTime,y        ; $D02C
LD02F:
    STA L0030                            ; $D02F
    DEX                                  ; $D031
    BNE LD038_BossFightDone              ; $D032
    LDA #$02                             ; $D034
    STA L00FC_noiseSfxQueue              ; $D036
LD038_BossFightDone:
    ; @D038 Keep the current stage until $30 expires. Only entry into stage 1 queues noise effect 2.
    RTS                                  ; $D038
LD039_BossEndAttacks:
    ; @D039 After the last attack, use difficulty and the low two bits of $1A to time the retreat.
    JMP a:LD5A9_StartBossBackOff         ; $D039
LD03C_Boss2Handler:
    ; @D03C The first hit opens a 16-update window. A second hit can push the thrower 16 px right, up to $0690 on page 6.
    LDA a:L0495                          ; $D03C
    BEQ LD073                            ; $D03F
    LDA #$00                             ; $D041
    STA a:L0495                          ; $D043
    LDA L0032_bossHitWindow              ; $D046
    BEQ LD06A                            ; $D048
    LDA a:L039A_bossHitAgain             ; $D04A
    BEQ LD073                            ; $D04D
    LDA #$00                             ; $D04F
    STA a:L039A_bossHitAgain             ; $D051
    LDY #$10                             ; $D054
    JSR a:LB21F_AddObjWorldXY            ; $D056
    LDA L00E4                            ; $D059
    CMP #$06                             ; $D05B
    BNE LD073                            ; $D05D
    LDA #$90                             ; $D05F
    CMP L00D3                            ; $D061
    BCS LD073                            ; $D063
    STA L00D3                            ; $D065
    JMP a:LD073                          ; $D067
LD06A:
    LDA #$10                             ; $D06A
    STA L0032_bossHitWindow              ; $D06C
    LDA #$01                             ; $D06E
    STA a:L039A_bossHitAgain             ; $D070
LD073:
    LDA L007B_bossPhase                  ; $D073
    BEQ LD07E                            ; $D075
    CMP #$02                             ; $D077
    BCS LD084                            ; $D079
    JMP a:LD569_BossBackOff              ; $D07B
LD07E:
    JSR a:LD505_BossApproach             ; $D07E
    BCS LD0BC                            ; $D081
    RTS                                  ; $D083
LD084:
    LDA a:L03F8_boomerangState           ; $D084
    ORA a:L03F9                          ; $D087
    BNE LD0C9                            ; $D08A
    LDA L0044                            ; $D08C
    BNE LD0D4                            ; $D08E
    LDA a:L0420_bossAttackWait           ; $D090
    BNE LD0BC                            ; $D093
    LDX #$05                             ; $D095
    LDA a:L04E3_objDistanceHi,x          ; $D097
    BNE LD0DF                            ; $D09A
    LDA a:L04DC_objDistance,x            ; $D09C
    CMP a:LCDEC_BossAttackRange,y        ; $D09F
    BCS LD0DF                            ; $D0A2
    LDA L001A                            ; $D0A4
    AND #$03                             ; $D0A6
    TAY                                  ; $D0A8
    LDA a:LCE24_BoomerangDelay,y         ; $D0A9
    STA L0044                            ; $D0AC
    LDA #$02                             ; $D0AE
    STA L00BC                            ; $D0B0
    DEC L007C_bossAttacksLeft            ; $D0B2
    BEQ LD0D5                            ; $D0B4
    LDA #$01                             ; $D0B6
    STA a:L0420_bossAttackWait           ; $D0B8
    RTS                                  ; $D0BB
LD0BC:
    LDA #$02                             ; $D0BC
    STA L007B_bossPhase                  ; $D0BE
    LSR a                                ; $D0C0
    AND L0019                            ; $D0C1
    STA L007A_bossStep                   ; $D0C3
    LSR a                                ; $D0C5
    STA a:L0420_bossAttackWait           ; $D0C6
LD0C9:
    JSR a:LD616_SpawnBoomerang           ; $D0C9
    LDX #$01                             ; $D0CC
LD0CE:
    JSR a:LD67C_SetBoomerangThrowPose    ; $D0CE
    DEX                                  ; $D0D1
    BPL LD0CE                            ; $D0D2
LD0D4:
    RTS                                  ; $D0D4
LD0D5:
    LDA #$00                             ; $D0D5
    STA L00BC                            ; $D0D7
    STA a:L0420_bossAttackWait           ; $D0D9
    JMP a:LD5A9_StartBossBackOff         ; $D0DC
LD0DF:
    LDA #$00                             ; $D0DF
    STA L007B_bossPhase                  ; $D0E1
    STA L00BC                            ; $D0E3
    RTS                                  ; $D0E5
LD0E6_Boss3Handler:
    ; @D0E6 A jump hit forces a counter. A grounded hit starts an attack only if the Giant is walking or retreating.
    LDA a:L0495                          ; $D0E6
    BEQ LD115_Boss3Fight                 ; $D0E9
    LDA #$00                             ; $D0EB
    STA a:L0495                          ; $D0ED
    LDA a:L0379_attackKind               ; $D0F0
    CMP #$04                             ; $D0F3
    BCS LD103_BossCounterAttack          ; $D0F5
    LDA L007B_bossPhase                  ; $D0F7
    CMP #$02                             ; $D0F9
    BCS LD115_Boss3Fight                 ; $D0FB
    JSR a:LD51A_SetBossAttackCount       ; $D0FD
    JMP a:LCFEF_BossStartAttack          ; $D100
LD103_BossCounterAttack:
    ; @D103 Reset the attack count and start at stage 3. The counter pose index is two entries beyond the chosen phase.
    JSR a:LD51A_SetBossAttackCount       ; $D103
    JSR a:LD5CE_ChooseBossAttack         ; $D106
    STY L007B_bossPhase                  ; $D109
    TYA                                  ; $D10B
    CLC                                  ; $D10C
    ADC #$02                             ; $D10D
    TAY                                  ; $D10F
    LDA #$03                             ; $D110
    JMP a:LCFF6_BossSetAttack            ; $D112
LD115_Boss3Fight:
    ; @D115 The Giant shares the staff fighter attack sequence, with a separate timing table selected by floor.
    JMP a:LCFCC_BossFight                ; $D115
LD118_Boss4Handler:
    ; @D118 Check the double first. An active trick takes priority over hit reactions and casting.
    JSR a:LD1C3_Boss4TryDouble           ; $D118
    LDA L007D_boss4Trick                 ; $D11B
    BEQ LD12E                            ; $D11D
    CMP #$07                             ; $D11F
    BCS LD12B                            ; $D121
    LDA #$00                             ; $D123
    STA a:L039D_boss4InRange             ; $D125
    JMP a:LD840_Boss4Trick               ; $D128
LD12B:
    JMP a:LD99C_Boss4DoublePhase         ; $D12B
LD12E:
    LDA a:L0495                          ; $D12E
    BEQ LD151                            ; $D131
    LDA #$00                             ; $D133
    STA a:L0495                          ; $D135
    LDA L0032_bossHitWindow              ; $D138
    BEQ LD146                            ; $D13A
    LDA a:L039A_bossHitAgain             ; $D13C
    BEQ LD151                            ; $D13F
    LDA #$03                             ; $D141
    ; @D143 A second hit while $32 and $039A are set selects trick 3, which sends slot 5 to the vanish routine.
    STA L007D_boss4Trick                 ; $D143
    RTS                                  ; $D145
LD146:
    LDA #$10                             ; $D146
    STA L0032_bossHitWindow              ; $D148
    LDA #$01                             ; $D14A
    STA a:L039A_bossHitAgain             ; $D14C
    BNE LD192                            ; $D14F
LD151:
    LDA L0025_boss4CastTimer             ; $D151
    BNE LD1AB                            ; $D153
    JSR a:LDA0E_Boss4CheckRange          ; $D155
    LDA L007B_bossPhase                  ; $D158
    BNE LD15F                            ; $D15A
    JMP a:LD505_BossApproach             ; $D15C
LD15F:
    LDA a:L0420_bossAttackWait           ; $D15F
    BNE LD172                            ; $D162
    LDA L007B_bossPhase                  ; $D164
    CMP #$01                             ; $D166
    BEQ LD1C0                            ; $D168
    JSR a:LD51A_SetBossAttackCount       ; $D16A
    LDA L003A                            ; $D16D
    BEQ LD192                            ; $D16F
    RTS                                  ; $D171
LD172:
    LDA L003A                            ; $D172
    BNE LD1AE                            ; $D174
    STA a:L0420_bossAttackWait           ; $D176
    DEC L007C_bossAttacksLeft            ; $D179
    BEQ LD1AF                            ; $D17B
    LDA L0019                            ; $D17D
    AND #$03                             ; $D17F
    STA L0000                            ; $D181
LD183:
    LDA L00BE_difficulty                 ; $D183
    ASL a                                ; $D185
    ASL a                                ; $D186
    CLC                                  ; $D187
    ADC L0000                            ; $D188
    TAY                                  ; $D18A
    LDA a:LCE9E_Boss4CastDelay,y         ; $D18B
    STA L003A                            ; $D18E
    BNE LD1AE                            ; $D190
LD192:
    JSR a:LACD4_FindFreeEnemySlot        ; $D192
    BMI LD183                            ; $D195
    LDA #$00                             ; $D197
    STA L003A                            ; $D199
    LDA #$20                             ; $D19B
    STA L0025_boss4CastTimer             ; $D19D
    JSR a:LD5CE_ChooseBossAttack         ; $D19F
    STA L007B_bossPhase                  ; $D1A2
    LDA #$03                             ; $D1A4
    STA L007A_bossStep                   ; $D1A6
    STA a:L0420_bossAttackWait           ; $D1A8
LD1AB:
    JSR a:LDA51_Boss4Cast                ; $D1AB
LD1AE:
    RTS                                  ; $D1AE
LD1AF:
    LDA L0019                            ; $D1AF
    AND #$01                             ; $D1B1
    TAY                                  ; $D1B3
    LDA a:LCEAE_Boss4BackOffTime,y       ; $D1B4
    STA L0044                            ; $D1B7
    LDA #$01                             ; $D1B9
    STA L007B_bossPhase                  ; $D1BB
    LSR a                                ; $D1BD
    STA L00BC                            ; $D1BE
LD1C0:
    JMP a:LD569_BossBackOff              ; $D1C0
LD1C3_Boss4TryDouble:
    ; @D1C3 Require $3C, $25 and $7D to be zero, the range flag set and the upper four bits of $69 clear.
    LDA L003C_bossWaitTimer              ; $D1C3
    ORA L0025_boss4CastTimer             ; $D1C5
    ORA L007D_boss4Trick                 ; $D1C7
    BNE LD23E_Boss4DoubleDone            ; $D1C9
    LDA a:L039D_boss4InRange             ; $D1CB
    BEQ LD23E_Boss4DoubleDone            ; $D1CE
    LDA L0069_playerAction               ; $D1D0
    AND #$F0                             ; $D1D2
    BNE LD23E_Boss4DoubleDone            ; $D1D4
    LDA a:L039B_boss4DoubleOn            ; $D1D6
    BNE LD229                            ; $D1D9
    JSR a:LACD4_FindFreeEnemySlot        ; $D1DB
    BCS LD23E_Boss4DoubleDone            ; $D1DE
    STX a:L039C_boss4DoubleSlot          ; $D1E0
    LDA #$01                             ; $D1E3
    STA L00C0_objFacing,x                ; $D1E5
    STA a:L039B_boss4DoubleOn            ; $D1E7
    ASL a                                ; $D1EA
    STA L00BC                            ; $D1EB
    STA L00B7_objPose,x                  ; $D1ED
    LDA #$08                             ; $D1EF
    STA L0087_objType,x                  ; $D1F1
    LDA #$09                             ; $D1F3
    STA L0080_objState,x                 ; $D1F5
    LDA L00B5                            ; $D1F7
    STA L00B0_objY,x                     ; $D1F9
    LDA L00E5                            ; $D1FB
    STA L00DF_objWorldXHi,x              ; $D1FD
    LDX #$05                             ; $D1FF
    LDA a:L04DC_objDistance,x            ; $D201
    STA L0000                            ; $D204
    STA a:L039F_boss4DoubleDist          ; $D206
    LDX a:L039C_boss4DoubleSlot          ; $D209
    JSR a:LD931_PlaceNearPlayer          ; $D20C
    LDA #$07                             ; $D20F
    STA L007D_boss4Trick                 ; $D211
    LDA #$20                             ; $D213
    STA L0038_sceneTimer                 ; $D215
LD217_StartBoss4Double:
    ; @D217 Give the new double 11 updates on its action timer and clear the walk flag for Thomas.
    LDA #$0B                             ; $D217
    STA L002B_objActTimer,x              ; $D219
    LDA #$00                             ; $D21B
    STA L0067_playerWalk                 ; $D21D
LD21F_SetBossTimers:
    ; @D21F Callers supply zero in A to cancel pending attacks, retreat, cast delay and the active cast timer together.
    STA a:L0420_bossAttackWait           ; $D21F
    STA L0044                            ; $D222
    STA L003A                            ; $D224
    STA L0025_boss4CastTimer             ; $D226
LD228:
    RTS                                  ; $D228
LD229:
    LDA L0038_sceneTimer                 ; $D229
    BNE LD23E_Boss4DoubleDone            ; $D22B
    LDA #$08                             ; $D22D
    STA L007D_boss4Trick                 ; $D22F
    LDX a:L039C_boss4DoubleSlot          ; $D231
    LDA #$02                             ; $D234
    STA L00BC                            ; $D236
    STA L00B7_objPose,x                  ; $D238
    LDA #$30                             ; $D23A
    STA L003C_bossWaitTimer              ; $D23C
LD23E_Boss4DoubleDone:
    ; @D23E Failed checks leave the trick alone. Once $38 expires, an existing double can switch the pair to trick 8.
    RTS                                  ; $D23E
LD23F_Boss4DoubleHandler:
    ; @D23F Outside active tricks, animate the double's cast and track Thomas using the offset at $039F when he walks.
    LDA L007D_boss4Trick                 ; $D23F
    BNE LD228                            ; $D241
    LDX a:L039C_boss4DoubleSlot          ; $D243
    LDA a:L039B_boss4DoubleOn            ; $D246
    BEQ LD228                            ; $D249
    LDA L002B_objActTimer,x              ; $D24B
    BNE LD273                            ; $D24D
    LDA L003F_objSlowTimer,x             ; $D24F
    BEQ LD26A                            ; $D251
    BNE LD293                            ; $D253
LD255:
    LDA L0019                            ; $D255
    AND #$03                             ; $D257
    STA L0000                            ; $D259
    LDA L00BE_difficulty                 ; $D25B
    ASL a                                ; $D25D
    ASL a                                ; $D25E
    CLC                                  ; $D25F
    ADC L0000                            ; $D260
    TAY                                  ; $D262
    LDA a:LCE9E_Boss4CastDelay,y         ; $D263
    STA L003F_objSlowTimer,x             ; $D266
    BNE LD28F                            ; $D268
LD26A:
    LDA #$20                             ; $D26A
    STA L002B_objActTimer,x              ; $D26C
    LDA #$03                             ; $D26E
    STA a:L039E_boss4DoubleCastStep      ; $D270
LD273:
    LDY a:L039E_boss4DoubleCastStep      ; $D273
    LDA L002B_objActTimer,x              ; $D276
    CMP a:LCE82_Boss4CastTime,y          ; $D278
    BCS LD282                            ; $D27B
    DEC a:L039E_boss4DoubleCastStep      ; $D27D
    BEQ LD255                            ; $D280
LD282:
    LDA a:L039E_boss4DoubleCastStep      ; $D282
    TAY                                  ; $D285
    LDA a:LCE86_Boss4CastPoses,y         ; $D286
    STA L00B7_objPose,x                  ; $D289
    LDA L0067_playerWalk                 ; $D28B
    BEQ LD228                            ; $D28D
LD28F:
    LDA #$00                             ; $D28F
    STA L00B7_objPose,x                  ; $D291
LD293:
    LDA L0067_playerWalk                 ; $D293
    BEQ LD2EF_ClampDone                  ; $D295
    LDA L0021_timersFast                 ; $D297
    CMP #$01                             ; $D299
    BNE LD2A3                            ; $D29B
    LDA L00B7_objPose,x                  ; $D29D
    EOR #$01                             ; $D29F
    STA L00B7_objPose,x                  ; $D2A1
LD2A3:
    LDA L00E5                            ; $D2A3
    STA L0000                            ; $D2A5
    LDA a:L039F_boss4DoubleDist          ; $D2A7
    STA L0001                            ; $D2AA
    LDA L00C0_objFacing,x                ; $D2AC
    BEQ LD2BE                            ; $D2AE
    LDA a:L039F_boss4DoubleDist          ; $D2B0
    EOR #$FF                             ; $D2B3
    CLC                                  ; $D2B5
    ADC #$01                             ; $D2B6
    STA L0001                            ; $D2B8
    BPL LD2BE                            ; $D2BA
    DEC L0000                            ; $D2BC
LD2BE:
    LDA L0001                            ; $D2BE
    CLC                                  ; $D2C0
    ADC L00D4                            ; $D2C1
    STA L0001                            ; $D2C3
    BCC LD2C9                            ; $D2C5
    INC L0000                            ; $D2C7
LD2C9:
    LDA L0000                            ; $D2C9
    STA L00DF_objWorldXHi,x              ; $D2CB
    LDA L0001                            ; $D2CD
    STA L00CE_objWorldX,x                ; $D2CF
    LDA L00DF_objWorldXHi,x              ; $D2D1
    CMP #$04                             ; $D2D3
    BCC LD2F0_ClampToPage4               ; $D2D5
    LDA L00DF_objWorldXHi,x              ; $D2D7
    CMP #$06                             ; $D2D9
    BNE LD2EF_ClampDone                  ; $D2DB
    LDA L00CE_objWorldX,x                ; $D2DD
    CMP #$90                             ; $D2DF
    BCC LD2EF_ClampDone                  ; $D2E1
LD2E3_ClampToFloorEnd:
    ; @D2E3 Both initial placement and tracking cap positions on page 6 at world X $0690.
    LDA #$06                             ; $D2E3
    STA L00DF_objWorldXHi,x              ; $D2E5
    LDA #$90                             ; $D2E7
LD2E9_StoreWorldXStand:
    ; @D2E9 Store the low byte supplied by either boundary and reset the walking pose to pose 0.
    STA L00CE_objWorldX,x                ; $D2E9
    LDA #$00                             ; $D2EB
    STA L00B7_objPose,x                  ; $D2ED
LD2EF_ClampDone:
    ; @D2EF Skip repositioning when Thomas is still, or keep the current pose when neither boundary applies.
    RTS                                  ; $D2EF
LD2F0_ClampToPage4:
    ; @D2F0 A tracked double below page 4 snaps to world X $0400 and resets to pose 0.
    LDA #$04                             ; $D2F0
    STA L00DF_objWorldXHi,x              ; $D2F2
    LDA #$00                             ; $D2F4
    BEQ LD2E9_StoreWorldXStand           ; $D2F6
LD2F8_Boss5Handler:
    ; @D2F8 A hit overrides the phase table and puts Mr. X in phase 7 for 7 updates with pose $15.
    LDX #$05                             ; $D2F8
    LDA a:L0495                          ; $D2FA
    BEQ LD311                            ; $D2FD
    LDA #$15                             ; $D2FF
    STA L00BC                            ; $D301
    LDA #$07                             ; $D303
    STA L007B_bossPhase                  ; $D305
    STA L0030                            ; $D307
    LDA #$00                             ; $D309
    STA L007A_bossStep                   ; $D30B
    STA a:L0495                          ; $D30D
    RTS                                  ; $D310
LD311:
    LDA a:L04DC_objDistance,x            ; $D311
    STA L0005                            ; $D314
    LDA L007B_bossPhase                  ; $D316
    ASL a                                ; $D318
    TAY                                  ; $D319
    LDA a:LCEC9_Boss5Phases,y            ; $D31A
    STA L0000                            ; $D31D
    INY                                  ; $D31F
    LDA a:LCEC9_Boss5Phases,y            ; $D320
    STA L0001                            ; $D323
    ; @D325 Adding B on frame 12,899 of the 3:30.287 run sends this jump to $D475 on frame 12,913.
    JMP (L0000)                          ; $D325
LD328_Boss5Walk:
    ; @D328 Mr. X clears the retreat phase and wait timer when the stored distance byte is at least 64.
    LDA L0005                            ; $D328
    CMP #$40                             ; $D32A
    BCS LD348                            ; $D32C
    LDA L00BC                            ; $D32E
    ORA #$02                             ; $D330
    STA L00BC                            ; $D332
    LDA L0005                            ; $D334
    CMP #$20                             ; $D336
    BCS LD363                            ; $D338
    ; @D33A When $05 is below 32, an alert skips the guard roll and goes straight to the jump or block decision.
    LDA a:L038C_boss5Alert               ; $D33A
    BEQ LD342                            ; $D33D
    JMP a:LD3C6_Boss5StartJump           ; $D33F
LD342:
    LDA #$07                             ; $D342
    LDX #$55                             ; $D344
    BNE LD35D                            ; $D346
LD348:
    LDA L00BC                            ; $D348
    AND #$FD                             ; $D34A
    STA L00BC                            ; $D34C
    LDA L007A_bossStep                   ; $D34E
    AND #$01                             ; $D350
    STA L007A_bossStep                   ; $D352
    LSR a                                ; $D354
    STA L007B_bossPhase                  ; $D355
    STA L003C_bossWaitTimer              ; $D357
    LDA #$09                             ; $D359
    LDX #$C0                             ; $D35B
LD35D:
    STA a:L038A_walkPoseTime             ; $D35D
    STX a:L038B_walkSpeedFrac            ; $D360
LD363:
    LDA L007B_bossPhase                  ; $D363
    BEQ LD36A                            ; $D365
    JMP a:LD569_BossBackOff              ; $D367
LD36A:
    JSR a:LD505_BossApproach             ; $D36A
    BCC LD3E6_Boss5WalkDone              ; $D36D
    LDA L003C_bossWaitTimer              ; $D36F
    BEQ LD376                            ; $D371
    JMP a:LD43B_Boss5StartBackOff        ; $D373
LD376:
    LDA L0005                            ; $D376
    CMP #$15                             ; $D378
    BCC LD383                            ; $D37A
    LDY #$07                             ; $D37C
    LDX #$05                             ; $D37E
    JSR a:LB21F_AddObjWorldXY            ; $D380
LD383:
    JMP a:LD40F_Boss5NextAttack          ; $D383

; $D386 data
LD386_Boss5GuardRows:
    .incbin "assets.bin", 6265, 4

; $D38A code
LD38A_Boss5Attack:
    ; @D38A An alert selects a guard threshold by player action, attack phase and difficulty. Game A subtracts $19.
    LDA a:L038C_boss5Alert               ; $D38A
    BEQ LD3F7_Boss5AttackStep            ; $D38D
    LDY #$00                             ; $D38F
    LDA L0069_playerAction               ; $D391
    AND #$20                             ; $D393
    BNE LD3A7                            ; $D395
    LDY #$03                             ; $D397
    LDA L0069_playerAction               ; $D399
    AND #$06                             ; $D39B
    BEQ LD3A7                            ; $D39D
    LDY #$09                             ; $D39F
    AND #$04                             ; $D3A1
    BNE LD3A7                            ; $D3A3
    LDY #$06                             ; $D3A5
LD3A7:
    STY L0000                            ; $D3A7
    LDA L007B_bossPhase                  ; $D3A9
    SEC                                  ; $D3AB
    SBC #$02                             ; $D3AC
    CLC                                  ; $D3AE
    ADC L0000                            ; $D3AF
    LDY L00BE_difficulty                 ; $D3B1
    CLC                                  ; $D3B3
    ADC a:LD386_Boss5GuardRows,y         ; $D3B4
    TAY                                  ; $D3B7
    LDA a:LCEEE_Boss5GuardChance,y       ; $D3B8
    LDX L0053_gameB                      ; $D3BB
    BNE LD3C2                            ; $D3BD
    SEC                                  ; $D3BF
    SBC #$19                             ; $D3C0
LD3C2:
    ; @D3C2 In the first Game A loop, an alerted Mr. X in phase 3 guards against a jump kick when $1C <= 78.
    CMP L001C                            ; $D3C2
    BCC LD3F7_Boss5AttackStep            ; $D3C4
LD3C6_Boss5StartJump:
    ; @D3C6 Cancel the attack timer and stage. Mr. X jumps only with bit 1 set and bit 5 clear in $69. Otherwise he blocks.
    LDA #$00                             ; $D3C6
    STA L0030                            ; $D3C8
    STA L007A_bossStep                   ; $D3CA
    LDA L0069_playerAction               ; $D3CC
    AND #$02                             ; $D3CE
    BEQ LD3E7_Boss5Block                 ; $D3D0
    LDA L0069_playerAction               ; $D3D2
    AND #$20                             ; $D3D4
    BNE LD3E7_Boss5Block                 ; $D3D6
    LDA #$05                             ; $D3D8
    STA L007F_boss5JumpStep              ; $D3DA
    STA L007B_bossPhase                  ; $D3DC
    LDA #$03                             ; $D3DE
    STA L007A_bossStep                   ; $D3E0
    LDA #$14                             ; $D3E2
    STA L00BC                            ; $D3E4
LD3E6_Boss5WalkDone:
    ; @D3E6 A walk with carry clear and a newly armed jump both skip attack selection for this update.
    RTS                                  ; $D3E6
LD3E7_Boss5Block:
    ; @D3E7 Load $30 with 13 updates and shift that value right to select phase 6, then queue noise effect 1.
    LDA #$0D                             ; $D3E7
    STA L0030                            ; $D3E9
    LSR a                                ; $D3EB
    STA L007B_bossPhase                  ; $D3EC
    LDA #$04                             ; $D3EE
    STA L00BC                            ; $D3F0
    LDA #$01                             ; $D3F2
    STA L00FC_noiseSfxQueue              ; $D3F4
LD3F6_Boss5BlockDone:
    ; @D3F6 A timed attack also exits here with its pose and stage unchanged while $30 is nonzero.
    RTS                                  ; $D3F6
LD3F7_Boss5AttackStep:
    ; @D3F7 When the stage counter underflows, chain another attack only with attacks left and $05 below 32.
    LDA L0030                            ; $D3F7
    BNE LD3F6_Boss5BlockDone             ; $D3F9
    DEC L00BC                            ; $D3FB
    DEC L007A_bossStep                   ; $D3FD
    BPL LD41E_Boss5SetStepTime           ; $D3FF
    STA L007A_bossStep                   ; $D401
    STA L00BC                            ; $D403
    DEC L007C_bossAttacksLeft            ; $D405
    BEQ LD426_Boss5EndAttacks            ; $D407
    LDA L0005                            ; $D409
    CMP #$20                             ; $D40B
    BCS LD426_Boss5EndAttacks            ; $D40D
LD40F_Boss5NextAttack:
    ; @D40F Take the attack phase from A and use it to select the opening pose for stage 3.
    JSR a:LD5CE_ChooseBossAttack         ; $D40F
    STA L007B_bossPhase                  ; $D412
    TAY                                  ; $D414
    LDA #$03                             ; $D415
    STA L007A_bossStep                   ; $D417
    LDA a:LCED9_Boss5AttackPoses,y       ; $D419
    STA L00BC                            ; $D41C
LD41E_Boss5SetStepTime:
    ; @D41E All three attack phases share a delay table indexed by stage. Only stage 2 can hit Thomas.
    LDX L007A_bossStep                   ; $D41E
    LDA a:LCEDE_Boss5StepTime,x          ; $D420
    STA L0030                            ; $D423
    RTS                                  ; $D425
LD426_Boss5EndAttacks:
    ; @D426 Load $3C with 4 slow ticks before retreating. A stored distance byte of 64 or more can end the wait early.
    LDA #$04                             ; $D426
    STA L003C_bossWaitTimer              ; $D428
LD42A_Boss5BackOff:
    ; @D42A Shift Mr. X left by 9 px unless his world X is already below $0070. The test precedes the move.
    LDA L00E4                            ; $D42A
    BNE LD434                            ; $D42C
    LDA L00D3                            ; $D42E
    CMP #$70                             ; $D430
    BCC LD43B_Boss5StartBackOff          ; $D432
LD434:
    LDX #$05                             ; $D434
    LDY #$F7                             ; $D436
    JSR a:LB21F_AddObjWorldXY            ; $D438
LD43B_Boss5StartBackOff:
    ; @D43B Clear the contact alert and enter phase 1 with one slow tick on the retreat timer.
    LDA #$00                             ; $D43B
    STA a:L038C_boss5Alert               ; $D43D
    LDA #$01                             ; $D440
    JMP a:LD5BA_SetBossBackOff           ; $D442
LD445_Boss5JumpPhase:
    ; @D445 Count jump steps down before reading height and delay. At step 3 only $1B >= $CD enables the stage 2 strike.
    LDA L0030                            ; $D445
    BNE LD474_Boss5JumpDone              ; $D447
    DEC L007F_boss5JumpStep              ; $D449
    BMI LD42A_Boss5BackOff               ; $D44B
    LDY L007F_boss5JumpStep              ; $D44D
    LDA a:LCEE2_Boss5JumpY,y             ; $D44F
    STA L00B5                            ; $D452
    LDA a:LCEE8_Boss5JumpTime,y          ; $D454
    STA L0030                            ; $D457
    CPY #$03                             ; $D459
    BNE LD46C                            ; $D45B
    LDA L001B                            ; $D45D
    CMP #$CD                             ; $D45F
    BCC LD474_Boss5JumpDone              ; $D461
    LDA #$13                             ; $D463
    STA L00BC                            ; $D465
    LDA #$02                             ; $D467
    STA L007A_bossStep                   ; $D469
    RTS                                  ; $D46B
LD46C:
    LDA #$12                             ; $D46C
    STA L00BC                            ; $D46E
    LDA #$01                             ; $D470
    STA L007A_bossStep                   ; $D472
LD474_Boss5JumpDone:
    ; @D474 A running timer or a failed step 3 strike roll leaves the current pose alone.
    RTS                                  ; $D474
LD475_Boss5BlockPhase:
    ; @D475 After 13 updates Mr. X keeps blocking while Thomas has both a nonzero pose and a nonzero action.
    LDA L0030                            ; $D475
    BNE LD474_Boss5JumpDone              ; $D477
    LDA L0068_playerPose                 ; $D479
    BEQ LD426_Boss5EndAttacks            ; $D47B
    LDA L0069_playerAction               ; $D47D
    BEQ LD426_Boss5EndAttacks            ; $D47F
    RTS                                  ; $D481
LD482_Boss5HitPhase:
    ; @D482 The hit reaction ends when $30 reaches zero, with the same wait and retreat as a completed attack.
    LDA L0030                            ; $D482
    BEQ LD426_Boss5EndAttacks            ; $D484
    RTS                                  ; $D486
LD487_DrawBoss5Part:
    ; @D487 Offset two sprites by pose, space them 8 px apart and check each X high byte separately before drawing.
    LDA L0085                            ; $D487
    BEQ LD4DD_ObjWalkClc                 ; $D489
    LDA a:L04A5_bossHealth               ; $D48B
    BMI LD4DD_ObjWalkClc                 ; $D48E
    LDY L00BC                            ; $D490
    LDA L00A4                            ; $D492
    STA L0001                            ; $D494
    LDA L0093                            ; $D496
    SEC                                  ; $D498
    SBC a:LCF34_Boss5PartDX,y            ; $D499
    STA L0000                            ; $D49C
    BCS LD4A2                            ; $D49E
    DEC L0001                            ; $D4A0
LD4A2:
    LDA L00B5                            ; $D4A2
    CLC                                  ; $D4A4
    ADC a:LCF1E_Boss5PartDY,y            ; $D4A5
    STA L0002                            ; $D4A8
    LDY #$01                             ; $D4AA
    LDX L004B_sprLenA                    ; $D4AC
LD4AE:
    LDA L0001                            ; $D4AE
    CMP #$01                             ; $D4B0
    BNE LD4CD                            ; $D4B2
    LDA L0002                            ; $D4B4
    STA a:L0600_sprListA,x               ; $D4B6
    LDA a:LCF4A_Boss5PartTiles,y         ; $D4B9
    STA a:L0601,x                        ; $D4BC
    LDA #$02                             ; $D4BF
    STA a:L0602,x                        ; $D4C1
    LDA L0000                            ; $D4C4
    STA a:L0603,x                        ; $D4C6
    INX                                  ; $D4C9
    INX                                  ; $D4CA
    INX                                  ; $D4CB
    INX                                  ; $D4CC
LD4CD:
    LDA L0000                            ; $D4CD
    CLC                                  ; $D4CF
    ADC #$08                             ; $D4D0
    STA L0000                            ; $D4D2
    BCC LD4D8                            ; $D4D4
    INC L0001                            ; $D4D6
LD4D8:
    DEY                                  ; $D4D8
    BPL LD4AE                            ; $D4D9
    STX L004B_sprLenA                    ; $D4DB
LD4DD_ObjWalkClc:
    ; @D4DD Clear carry even when drawing was skipped. A walk with no fractional overflow also exits here.
    CLC                                  ; $D4DD
    RTS                                  ; $D4DE
LD4DF_BossWalkLeft:
    ; @D4DF Load Y with -1 px so the next whole step reduces world X.
    LDY #$FF                             ; $D4DF
    BNE LD4E5_BossWalk                   ; $D4E1
LD4E3_BossWalkRight:
    ; @D4E3 Load Y with +1 px and let the walk accumulator decide whether to move.
    LDY #$01                             ; $D4E3
LD4E5_BossWalk:
    ; @D4E5 Select boss slot 5 while preserving the signed horizontal step in Y.
    LDX #$05                             ; $D4E5
LD4E7_ObjWalkStep:
    ; @D4E7 Toggle the pose when $30 expires and apply Y to world X only when the fraction at $049D overflows.
    LDA L0030                            ; $D4E7
    BNE LD4F6                            ; $D4E9
    LDA a:L038A_walkPoseTime             ; $D4EB
    STA L0030                            ; $D4EE
    LDA L00B7_objPose,x                  ; $D4F0
    EOR #$01                             ; $D4F2
    STA L00B7_objPose,x                  ; $D4F4
LD4F6:
    LDA a:L049D                          ; $D4F6
    CLC                                  ; $D4F9
    ADC a:L038B_walkSpeedFrac            ; $D4FA
    STA a:L049D                          ; $D4FD
    BCC LD4DD_ObjWalkClc                 ; $D500
    JMP a:LB21F_AddObjWorldXY            ; $D502
LD505_BossApproach:
    ; @D505 Set carry and choose an attack count only when the stored 16-bit distance is below the floor threshold.
    LDY L005F_floor                      ; $D505
    LDX #$05                             ; $D507
    LDA a:L04E3_objDistanceHi,x          ; $D509
    BNE LD548_BossWalkToPlayer           ; $D50C
    LDA a:L04DC_objDistance,x            ; $D50E
    CMP a:LCDEC_BossAttackRange,y        ; $D511
    BCS LD548_BossWalkToPlayer           ; $D514
    LDA #$00                             ; $D516
    STA L0030                            ; $D518
LD51A_SetBossAttackCount:
    ; @D51A Compute twice the difficulty in $00 but read the first two count thresholds for the floor regardless.
    LDA L00BE_difficulty                 ; $D51A
    ASL a                                ; $D51C
    STA L0000                            ; $D51D
    LDY L005F_floor                      ; $D51F
    LDA a:LCF76_BossCountLo,y            ; $D521
    STA L0001                            ; $D524
    LDA a:LCF7B_BossCountHi,y            ; $D526
    STA L0002                            ; $D529
    LDY #$00                             ; $D52B
    LDX #$01                             ; $D52D
    LDA L0018_rngState                   ; $D52F
    CMP (L0001),y                        ; $D531
    BCC LD53C                            ; $D533
    INY                                  ; $D535
    INX                                  ; $D536
    CMP (L0001),y                        ; $D537
    BCS LD53C                            ; $D539
    INX                                  ; $D53B
LD53C:
    ; @D53C Override the random count with 3 attacks for the boomerang thrower on floor index 1.
    LDA L005F_floor                      ; $D53C
    CMP #$01                             ; $D53E
    BNE LD544                            ; $D540
    LDX #$03                             ; $D542
LD544:
    STX L007C_bossAttacksLeft            ; $D544
    SEC                                  ; $D546
    RTS                                  ; $D547
LD548_BossWalkToPlayer:
    ; @D548 Wait from the floor's stop page through page 4 unless the Wizard faces right.
    LDA L00E4                            ; $D548
    CMP a:LCDF1_BossWaitPage,y           ; $D54A
    BCC LD55F                            ; $D54D
    LDA L008C                            ; $D54F
    CMP #$06                             ; $D551
    BNE LD559                            ; $D553
    LDA L00C5                            ; $D555
    BNE LD566_BossGoRight                ; $D557
LD559:
    LDA L00E4                            ; $D559
    CMP #$05                             ; $D55B
    BCC LD59E_BossWalkDone               ; $D55D
LD55F:
    LDA L00C5                            ; $D55F
    BNE LD566_BossGoRight                ; $D561
LD563_BossGoLeft:
    ; @D563 Walk left for a left-facing approach or a right-facing retreat.
    JMP a:LD4DF_BossWalkLeft             ; $D563
LD566_BossGoRight:
    ; @D566 Walk right for a right-facing approach or a left-facing retreat.
    JMP a:LD4E3_BossWalkRight            ; $D566
LD569_BossBackOff:
    ; @D569 Retreat opposite the facing direction until $44 expires or a world position limit stops the boss.
    LDA L0044                            ; $D569
    BEQ LD597                            ; $D56B
    LDA L00E4                            ; $D56D
    BEQ LD58B                            ; $D56F
    LDA L008C                            ; $D571
    CMP #$06                             ; $D573
    BNE LD57D                            ; $D575
    LDA L00E4                            ; $D577
    CMP #$04                             ; $D579
    BCC LD597                            ; $D57B
LD57D:
    LDA L00E4                            ; $D57D
    CMP #$06                             ; $D57F
    BNE LD591                            ; $D581
    LDA L00D3                            ; $D583
    CMP #$90                             ; $D585
    BCS LD597                            ; $D587
    BCC LD591                            ; $D589
LD58B:
    LDA L00D3                            ; $D58B
    CMP #$70                             ; $D58D
    BCC LD597                            ; $D58F
LD591:
    LDA L00C5                            ; $D591
    BEQ LD566_BossGoRight                ; $D593
    BNE LD563_BossGoLeft                 ; $D595
LD597:
    LDA #$00                             ; $D597
    STA L0044                            ; $D599
    LSR L007B_bossPhase                  ; $D59B
    SEC                                  ; $D59D
LD59E_BossWalkDone:
    ; @D59E Carry distinguishes a completed retreat from an approach stalled on the wait page.
    RTS                                  ; $D59E
    ; @D59F Provisional code after RTS selects a delay from $CDF6. The map traversal and ten original runs never entered here.
    LDA L001A                            ; $D59F
    AND #$03                             ; $D5A1
    TAY                                  ; $D5A3
    LDA a:LCDF6_BossBackOffTimeUnused,y  ; $D5A4
    BNE LD5BA_SetBossBackOff             ; $D5A7
LD5A9_StartBossBackOff:
    ; @D5A9 Combine difficulty with the low two bits of $1A to pick one of four retreat delays per level.
    LDA L001A                            ; $D5A9
    AND #$03                             ; $D5AB
    STA L0000                            ; $D5AD
    LDA L00BE_difficulty                 ; $D5AF
    ASL a                                ; $D5B1
    ASL a                                ; $D5B2
    CLC                                  ; $D5B3
    ADC L0000                            ; $D5B4
    TAY                                  ; $D5B6
    LDA a:LCE14_BossBackOffTime,y        ; $D5B7
LD5BA_SetBossBackOff:
    ; @D5BA Store the delay in $44, enter phase 1 and reset the step. Mr. X starts in pose 2.
    STA L0044                            ; $D5BA
    LDA #$01                             ; $D5BC
    STA L007B_bossPhase                  ; $D5BE
    LSR a                                ; $D5C0
    STA L007A_bossStep                   ; $D5C1
    LDY L005F_floor                      ; $D5C3
    CPY #$04                             ; $D5C5
    BNE LD5CB                            ; $D5C7
    LDA #$02                             ; $D5C9
LD5CB:
    STA L00BC                            ; $D5CB
    RTS                                  ; $D5CD
LD5CE_ChooseBossAttack:
    ; @D5CE Compare $19 with the floor's threshold pair for this difficulty. A roll of $FF skips attack 4.
    LDY L005F_floor                      ; $D5CE
    LDA a:LCF4C_BossChoiceLo,y           ; $D5D0
    STA L0000                            ; $D5D3
    LDA a:LCF51_BossChoiceHi,y           ; $D5D5
    STA L0001                            ; $D5D8
    LDA #$00                             ; $D5DA
    STA L0002                            ; $D5DC
    LDA L00BE_difficulty                 ; $D5DE
    ASL a                                ; $D5E0
    TAY                                  ; $D5E1
    INC L0002                            ; $D5E2
    INC L0002                            ; $D5E4
    LDA L0019                            ; $D5E6
    CMP (L0000),y                        ; $D5E8
    BCC LD5FA                            ; $D5EA
    INY                                  ; $D5EC
    INC L0002                            ; $D5ED
    CMP (L0000),y                        ; $D5EF
    BCC LD5FA                            ; $D5F1
    CMP #$FF                             ; $D5F3
    BEQ LD5FA                            ; $D5F5
    LDA #$04                             ; $D5F7
    RTS                                  ; $D5F9
LD5FA:
    LDY L0002                            ; $D5FA
    TYA                                  ; $D5FC
    RTS                                  ; $D5FD
LD5FE_WorldToScreenX:
    ; @D5FE Subtract scroll from all 17 world positions, biasing the visible screen page to 1.
    LDX #$10                             ; $D5FE
LD600:
    LDA L00DF_objWorldXHi,x              ; $D600
    SEC                                  ; $D602
    SBC L0065_scrollPage                 ; $D603
    STA L009F_objXHi,x                   ; $D605
    LDA L00CE_objWorldX,x                ; $D607
    SEC                                  ; $D609
    SBC L0012_scrollX                    ; $D60A
    STA L008E_objX,x                     ; $D60C
    BCC LD612                            ; $D60E
    INC L009F_objXHi,x                   ; $D610
LD612:
    DEX                                  ; $D612
    BPL LD600                            ; $D613
LD615_BoomerangDone:
    ; @D615 Exit after projecting the last slot or when the second boomerang cannot start.
    RTS                                  ; $D615
LD616_SpawnBoomerang:
    ; @D616 Arm the first throw if both slots are idle. A second needs $30 clear, a nonzero step and slot 0 in state 3.
    LDA a:L03F8_boomerangState           ; $D616
    ORA a:L03F9                          ; $D619
    BNE LD63A                            ; $D61C
    JSR a:LD658_RandomByDifficulty       ; $D61E
    STA a:L0406_boomerangKind            ; $D621
    LDA L0000                            ; $D624
    STA a:L040C_boomerangArcStep         ; $D626
    LDX #$00                             ; $D629
LD62B:
    LDA #$01                             ; $D62B
    STA a:L03F8_boomerangState,x         ; $D62D
    STA a:L040E_boomerangLive,x          ; $D630
    LDA #$06                             ; $D633
    STA L0030                            ; $D635
    JMP a:LD689_SetBoomerangPose         ; $D637
LD63A:
    LDA L0030                            ; $D63A
    BNE LD615_BoomerangDone              ; $D63C
    LDA L007A_bossStep                   ; $D63E
    BEQ LD615_BoomerangDone              ; $D640
    LDA a:L03F8_boomerangState           ; $D642
    CMP #$03                             ; $D645
    BNE LD615_BoomerangDone              ; $D647
    JSR a:LD658_RandomByDifficulty       ; $D649
    STA a:L0407                          ; $D64C
    LDA L0000                            ; $D64F
    STA a:L040D                          ; $D651
    LDX #$01                             ; $D654
    BNE LD62B                            ; $D656
LD658_RandomByDifficulty:
    ; @D658 Use three difficulty thresholds to choose a pair of results, the throw kind in A and arc index in $00.
    LDA L00BE_difficulty                 ; $D658
    ASL a                                ; $D65A
    ASL a                                ; $D65B
    TAY                                  ; $D65C
    LDX #$00                             ; $D65D
    LDA L0019                            ; $D65F
    CMP a:LCE4E_DifficultyThresholds,y   ; $D661
    BCC LD673                            ; $D664
    INX                                  ; $D666
    CMP a:LCE4F,y                        ; $D667
    BCC LD673                            ; $D66A
    INX                                  ; $D66C
    CMP a:LCE50,y                        ; $D66D
    BCC LD673                            ; $D670
    INX                                  ; $D672
LD673:
    LDA a:LCE62_RandomResultB,x          ; $D673
    STA L0000                            ; $D676
    LDA a:LCE5E_RandomResultA,x          ; $D678
    RTS                                  ; $D67B
LD67C_SetBoomerangThrowPose:
    ; @D67C Skip idle slots and hold the pose while $30 runs, except in catch state 5.
    LDA a:L03F8_boomerangState,x         ; $D67C
    BEQ LD696_SetBoomerangPoseDone       ; $D67F
    CMP #$05                             ; $D681
    BEQ LD689_SetBoomerangPose           ; $D683
    LDA L0030                            ; $D685
    BNE LD696_SetBoomerangPoseDone       ; $D687
LD689_SetBoomerangPose:
    ; @D689 Index the thrower's pose table with the sum of the boomerang state and kind.
    LDA a:L03F8_boomerangState,x         ; $D689
    CLC                                  ; $D68C
    ADC a:L0406_boomerangKind,x          ; $D68D
    TAY                                  ; $D690
    LDA a:LCE28_BoomerangThrowPoses,y    ; $D691
    STA L00BC                            ; $D694
LD696_SetBoomerangPoseDone:
    ; @D696 Leave X on the current slot so the caller can check both throws in descending order.
    RTS                                  ; $D696
LD697_UpdateBoomerangs:
    ; @D697 Update slot 1 before slot 0. Both throws share $30 for release and catch delays.
    LDX #$01                             ; $D697
LD699:
    LDA a:L03F8_boomerangState,x         ; $D699
    BEQ LD6E3                            ; $D69C
    CMP #$01                             ; $D69E
    BNE LD6D7                            ; $D6A0
    LDA L0030                            ; $D6A2
    BNE LD6E3                            ; $D6A4
    LDA #$02                             ; $D6A6
    STA a:L03F8_boomerangState,x         ; $D6A8
    ; @D6AB Subtract 22 px from the boss's low X byte and copy the high byte without propagating a borrow.
    LDA L0093                            ; $D6AB
    SEC                                  ; $D6AD
    SBC #$16                             ; $D6AE
    STA a:L0400_boomerangX,x             ; $D6B0
    LDA #$00                             ; $D6B3
    STA a:L0408_boomerangSpeed,x         ; $D6B5
    STA a:L040A_boomerangFrame,x         ; $D6B8
    LDA L00A4                            ; $D6BB
    STA a:L0402_boomerangXHi,x           ; $D6BD
    LDY #$A8                             ; $D6C0
    LDA a:L0406_boomerangKind,x          ; $D6C2
    BMI LD6CF                            ; $D6C5
    CMP #$09                             ; $D6C7
    BEQ LD6D1                            ; $D6C9
    CMP #$0E                             ; $D6CB
    BEQ LD6D1                            ; $D6CD
LD6CF:
    LDY #$92                             ; $D6CF
LD6D1:
    TYA                                  ; $D6D1
    STA a:L0404_boomerangY,x             ; $D6D2
    BNE LD6E3                            ; $D6D5
LD6D7:
    CMP #$02                             ; $D6D7
    BNE LD732                            ; $D6D9
    LDA a:L0408_boomerangSpeed,x         ; $D6DB
    BMI LD6E6                            ; $D6DE
    JSR a:LD787_MoveBoomerang            ; $D6E0
LD6E3:
    JMP a:LD781                          ; $D6E3
LD6E6:
    ; @D6E6 Turn after at least 128 px of outbound travel and apply the next vertical arc offset.
    LDA #$03                             ; $D6E6
    STA a:L03F8_boomerangState,x         ; $D6E8
    JSR a:LD787_MoveBoomerang            ; $D6EB
    LDA a:L040C_boomerangArcStep,x       ; $D6EE
    TAY                                  ; $D6F1
    LDA a:LCE3C_BoomerangArcDY,y         ; $D6F2
    STA L0000                            ; $D6F5
    LDA a:L0406_boomerangKind,x          ; $D6F7
    CMP #$FF                             ; $D6FA
    BEQ LD706                            ; $D6FC
    CMP #$09                             ; $D6FE
    BEQ LD706                            ; $D700
    CMP #$04                             ; $D702
    BEQ LD70E                            ; $D704
LD706:
    LDA L0000                            ; $D706
    EOR #$FF                             ; $D708
    TAY                                  ; $D70A
    INY                                  ; $D70B
    STY L0000                            ; $D70C
LD70E:
    LDA a:L0404_boomerangY,x             ; $D70E
    CLC                                  ; $D711
    ADC L0000                            ; $D712
    STA a:L0404_boomerangY,x             ; $D714
    DEC a:L040C_boomerangArcStep,x       ; $D717
    LDA a:L040C_boomerangArcStep,x       ; $D71A
    CMP #$09                             ; $D71D
    BEQ LD726                            ; $D71F
    LDA a:L040C_boomerangArcStep,x       ; $D721
    BPL LD781                            ; $D724
LD726:
    LDA #$04                             ; $D726
    STA a:L03F8_boomerangState,x         ; $D728
    LDA #$00                             ; $D72B
    STA a:L0408_boomerangSpeed,x         ; $D72D
    BEQ LD781                            ; $D730
LD732:
    CMP #$03                             ; $D732
    BEQ LD6E6                            ; $D734
    CMP #$04                             ; $D736
    BNE LD774                            ; $D738
    JSR a:LD787_MoveBoomerang            ; $D73A
    LDA L00A4                            ; $D73D
    LSR a                                ; $D73F
    BCS LD749                            ; $D740
    LDA a:L0402_boomerangXHi,x           ; $D742
    CMP #$02                             ; $D745
    BEQ LD75F                            ; $D747
LD749:
    LDA a:L0402_boomerangXHi,x           ; $D749
    LSR a                                ; $D74C
    BCC LD781                            ; $D74D
    LDA L00A4                            ; $D74F
    CMP #$01                             ; $D751
    BNE LD781                            ; $D753
    LDA L0093                            ; $D755
    SEC                                  ; $D757
    SBC #$16                             ; $D758
    CMP a:L0400_boomerangX,x             ; $D75A
    BCS LD781                            ; $D75D
LD75F:
    LDA L007E_bossActive                 ; $D75F
    BEQ LD781                            ; $D761
    LDA #$05                             ; $D763
    STA a:L03F8_boomerangState,x         ; $D765
    LDA #$00                             ; $D768
    STA a:L0400_boomerangX,x             ; $D76A
    STA a:L0402_boomerangXHi,x           ; $D76D
    LDA #$08                             ; $D770
    STA L0030                            ; $D772
LD774:
    LDA L0030                            ; $D774
    BNE LD781                            ; $D776
    STA a:L03F8_boomerangState,x         ; $D778
    STA a:L040E_boomerangLive,x          ; $D77B
    STA a:L0406_boomerangKind,x          ; $D77E
LD781:
    DEX                                  ; $D781
    BMI LD7F9_MoveBoomerangDone          ; $D782
    JMP a:LD699                          ; $D784
LD787_MoveBoomerang:
    ; @D787 Add 1 px plus the carry from a 160/256 px fraction to distance, then apply direction and scroll to X.
    LDA L007E_bossActive                 ; $D787
    BNE LD792                            ; $D789
    LDA a:L0402_boomerangXHi,x           ; $D78B
    CMP #$02                             ; $D78E
    BCS LD79E                            ; $D790
LD792:
    LDA L0034                            ; $D792
    BNE LD79E                            ; $D794
    LDA #$04                             ; $D796
    STA L00FC_noiseSfxQueue              ; $D798
    LDA #$10                             ; $D79A
    STA L0034                            ; $D79C
LD79E:
    LDA L0049_frameCounter               ; $D79E
    AND #$03                             ; $D7A0
    BNE LD7AF                            ; $D7A2
    INC a:L040A_boomerangFrame,x         ; $D7A4
    LDA a:L040A_boomerangFrame,x         ; $D7A7
    AND #$03                             ; $D7AA
    STA a:L040A_boomerangFrame,x         ; $D7AC
LD7AF:
    LDY #$01                             ; $D7AF
    LDA a:L03FA_boomerangFracX,x         ; $D7B1
    CLC                                  ; $D7B4
    ADC #$A0                             ; $D7B5
    STA a:L03FA_boomerangFracX,x         ; $D7B7
    BCC LD7BD                            ; $D7BA
    INY                                  ; $D7BC
LD7BD:
    TYA                                  ; $D7BD
    CLC                                  ; $D7BE
    ADC a:L0408_boomerangSpeed,x         ; $D7BF
    STA a:L0408_boomerangSpeed,x         ; $D7C2
    LDA a:L03F8_boomerangState,x         ; $D7C5
    CMP #$02                             ; $D7C8
    BEQ LD7DF                            ; $D7CA
    CMP #$03                             ; $D7CC
    BNE LD7E4                            ; $D7CE
    LDA a:L040C_boomerangArcStep,x       ; $D7D0
    CMP #$0E                             ; $D7D3
    BCS LD7DF                            ; $D7D5
    CMP #$09                             ; $D7D7
    BCS LD7E4                            ; $D7D9
    CMP #$05                             ; $D7DB
    BCC LD7E4                            ; $D7DD
LD7DF:
    TYA                                  ; $D7DF
    EOR #$FF                             ; $D7E0
    TAY                                  ; $D7E2
    INY                                  ; $D7E3
LD7E4:
    TYA                                  ; $D7E4
    CLC                                  ; $D7E5
    ADC L0066_scrollMoved                ; $D7E6
    BPL LD7ED                            ; $D7E8
    DEC a:L0402_boomerangXHi,x           ; $D7EA
LD7ED:
    CLC                                  ; $D7ED
    ADC a:L0400_boomerangX,x             ; $D7EE
    STA a:L0400_boomerangX,x             ; $D7F1
    BCC LD7F9_MoveBoomerangDone          ; $D7F4
    INC a:L0402_boomerangXHi,x           ; $D7F6
LD7F9_MoveBoomerangDone:
    ; @D7F9 Exit after the high byte adjustment or once both boomerang slots have been processed.
    RTS                                  ; $D7F9
LD7FA_DrawBoomerangs:
    ; @D7FA Append a four-byte sprite to list B for each boomerang in flight on screen page 1.
    LDX #$01                             ; $D7FA
LD7FC:
    LDA a:L0402_boomerangXHi,x           ; $D7FC
    CMP #$01                             ; $D7FF
    BNE LD83C                            ; $D801
    LDA a:L03F8_boomerangState,x         ; $D803
    BEQ LD83C                            ; $D806
    CMP #$01                             ; $D808
    BEQ LD83C                            ; $D80A
    CMP #$05                             ; $D80C
    BEQ LD83C                            ; $D80E
    LDA a:L040A_boomerangFrame,x         ; $D810
    TAY                                  ; $D813
    LDA a:LCE66_BoomerangTiles,y         ; $D814
    STA L0000                            ; $D817
    LDA a:LCE6A_BoomerangAttrs,y         ; $D819
    STA L0001                            ; $D81C
    LDY L004C_sprLenB                    ; $D81E
    LDA a:L0404_boomerangY,x             ; $D820
    STA a:L06D0_sprListB,y               ; $D823
    INY                                  ; $D826
    LDA L0000                            ; $D827
    STA a:L06D0_sprListB,y               ; $D829
    INY                                  ; $D82C
    LDA L0001                            ; $D82D
    STA a:L06D0_sprListB,y               ; $D82F
    INY                                  ; $D832
    LDA a:L0400_boomerangX,x             ; $D833
    STA a:L06D0_sprListB,y               ; $D836
    INY                                  ; $D839
    STY L004C_sprLenB                    ; $D83A
LD83C:
    DEX                                  ; $D83C
    BPL LD7FC                            ; $D83D
    RTS                                  ; $D83F
LD840_Boss4Trick:
    ; @D840 Dispatch the Wizard's trick by $7D. Phase 3 starts the vanish sequence and phase 4 brings him back.
    LDA L007D_boss4Trick                 ; $D840
    CMP #$01                             ; $D842
    BNE LD863                            ; $D844
    LDA #$00                             ; $D846
    STA L00BC                            ; $D848
    LDA L0093                            ; $D84A
    STA a:L0398_boss4PieceX              ; $D84C
    LDA L00B5                            ; $D84F
    CLC                                  ; $D851
    ADC #$10                             ; $D852
    STA a:L0399_boss4PieceY              ; $D854
    INC L007D_boss4Trick                 ; $D857
    LDA #$04                             ; $D859
    STA L0030                            ; $D85B
    LDA #$10                             ; $D85D
    STA a:L039A_bossHitAgain             ; $D85F
    RTS                                  ; $D862
LD863:
    CMP #$02                             ; $D863
    BNE LD86C                            ; $D865
    LDA L0030                            ; $D867
    BEQ LD89A                            ; $D869
    RTS                                  ; $D86B
LD86C:
    CMP #$03                             ; $D86C
    BNE LD875                            ; $D86E
    LDX #$05                             ; $D870
    JMP a:LD8F0_ObjVanish                ; $D872
LD875:
    CMP #$04                             ; $D875
    BNE LD87E                            ; $D877
    LDX #$05                             ; $D879
    JMP a:LD968_ObjAppear                ; $D87B
LD87E:
    CMP #$05                             ; $D87E
    BNE LD893                            ; $D880
    LDA L0030                            ; $D882
    BEQ LD893                            ; $D884
    CMP #$08                             ; $D886
    BCC LD88E                            ; $D888
    LDA #$06                             ; $D88A
    BNE LD890                            ; $D88C
LD88E:
    LDA #$02                             ; $D88E
LD890:
    STA L00BC                            ; $D890
    RTS                                  ; $D892
LD893:
    LDA #$00                             ; $D893
    STA L007D_boss4Trick                 ; $D895
    JMP a:LD21F_SetBossTimers            ; $D897
LD89A:
    LDA #$05                             ; $D89A
    STA L00BC                            ; $D89C
    LDY #$01                             ; $D89E
    LDA L0094                            ; $D8A0
    CMP a:L0398_boss4PieceX              ; $D8A2
    BCC LD8A9                            ; $D8A5
    LDY #$FF                             ; $D8A7
LD8A9:
    TYA                                  ; $D8A9
    CLC                                  ; $D8AA
    ADC a:L0398_boss4PieceX              ; $D8AB
    STA a:L0398_boss4PieceX              ; $D8AE
    LDY a:L039A_bossHitAgain             ; $D8B1
    LDA a:LCEB0_Boss4SparkDY,y           ; $D8B4
    CLC                                  ; $D8B7
    ADC a:L0399_boss4PieceY              ; $D8B8
    STA a:L0399_boss4PieceY              ; $D8BB
    CMP #$E8                             ; $D8BE
    BCS LD8ED                            ; $D8C0
    LDY L004C_sprLenB                    ; $D8C2
    LDA a:L0399_boss4PieceY              ; $D8C4
    STA a:L06D0_sprListB,y               ; $D8C7
    INY                                  ; $D8CA
    LDA #$AA                             ; $D8CB
    STA a:L06D0_sprListB,y               ; $D8CD
    INY                                  ; $D8D0
    LDA a:LCEC1_Boss4SparkAttr           ; $D8D1
    STA a:L06D0_sprListB,y               ; $D8D4
    INY                                  ; $D8D7
    LDA a:L0398_boss4PieceX              ; $D8D8
    STA a:L06D0_sprListB,y               ; $D8DB
    INY                                  ; $D8DE
    STY L004C_sprLenB                    ; $D8DF
    DEC a:L039A_bossHitAgain             ; $D8E1
    BPL LD8EF                            ; $D8E4
    LDA #$00                             ; $D8E6
    STA a:L039A_bossHitAgain             ; $D8E8
    BEQ LD8EF                            ; $D8EB
LD8ED:
    INC L007D_boss4Trick                 ; $D8ED
LD8EF:
    RTS                                  ; $D8EF
LD8F0_ObjVanish:
    ; @D8F0 Set state bit 3 at step 4. At step 7 skip relocation for trick 8 or world page 4.
    LDA L002B_objActTimer,x              ; $D8F0
    BNE LD90F                            ; $D8F2
    LDA #$02                             ; $D8F4
    STA a:L04B8_objMode,x                ; $D8F6
    INC L00C7_objStep,x                  ; $D8F9
    LDA L00C7_objStep,x                  ; $D8FB
    CMP #$07                             ; $D8FD
    BCS LD910                            ; $D8FF
    CMP #$04                             ; $D901
    BNE LD90B                            ; $D903
    LDA #$08                             ; $D905
    ORA L0080_objState,x                 ; $D907
    STA L0080_objState,x                 ; $D909
LD90B:
    LDA #$05                             ; $D90B
    STA L002B_objActTimer,x              ; $D90D
LD90F:
    RTS                                  ; $D90F
LD910:
    LDA L007D_boss4Trick                 ; $D910
    CMP #$08                             ; $D912
    BEQ LD923                            ; $D914
    LDA L00DF_objWorldXHi,x              ; $D916
    CMP #$04                             ; $D918
    BEQ LD923                            ; $D91A
    LDA #$1C                             ; $D91C
    STA L0000                            ; $D91E
    JSR a:LD931_PlaceNearPlayer          ; $D920
LD923:
    LDA #$00                             ; $D923
    STA L00C7_objStep,x                  ; $D925
    STA a:L04B8_objMode,x                ; $D927
    INC L007D_boss4Trick                 ; $D92A
    LDA #$0B                             ; $D92C
    STA L002B_objActTimer,x              ; $D92E
LD930_PlaceNearPlayerDone:
    ; @D930 Keep the computed position when the page differs from 6 or the low X byte is below $90.
    RTS                                  ; $D930
LD931_PlaceNearPlayer:
    ; @D931 Offset Thomas's world X by $00, subtracting for a right-facing object. Clamp at $0690 on page 6.
    LDA L00E5                            ; $D931
    STA L0002                            ; $D933
    LDA L00C0_objFacing,x                ; $D935
    BEQ LD946                            ; $D937
    LDA L0000                            ; $D939
    EOR #$FF                             ; $D93B
    CLC                                  ; $D93D
    ADC #$01                             ; $D93E
    STA L0000                            ; $D940
    BCS LD946                            ; $D942
    DEC L0002                            ; $D944
LD946:
    LDA L0000                            ; $D946
    CLC                                  ; $D948
    ADC L00D4                            ; $D949
    STA L0003                            ; $D94B
    BCC LD951                            ; $D94D
    INC L0002                            ; $D94F
LD951:
    LDA L0002                            ; $D951
    STA L00DF_objWorldXHi,x              ; $D953
    LDA L0003                            ; $D955
    STA L00CE_objWorldX,x                ; $D957
    LDA L00DF_objWorldXHi,x              ; $D959
    CMP #$06                             ; $D95B
    BNE LD930_PlaceNearPlayerDone        ; $D95D
    LDA L00CE_objWorldX,x                ; $D95F
    CMP #$90                             ; $D961
    BCC LD930_PlaceNearPlayerDone        ; $D963
    JMP a:LD2E3_ClampToFloorEnd          ; $D965
LD968_ObjAppear:
    ; @D968 Clear state bit 3 on step 5 and advance the trick on step 7.
    LDA L002B_objActTimer,x              ; $D968
    BNE LD987                            ; $D96A
    LDA #$02                             ; $D96C
    STA a:L04B8_objMode,x                ; $D96E
    INC L00C7_objStep,x                  ; $D971
    LDA L00C7_objStep,x                  ; $D973
    CMP #$07                             ; $D975
    BCS LD988                            ; $D977
    CMP #$05                             ; $D979
    BNE LD983                            ; $D97B
    LDA #$F7                             ; $D97D
    AND L0080_objState,x                 ; $D97F
    STA L0080_objState,x                 ; $D981
LD983:
    LDA #$05                             ; $D983
    STA L002B_objActTimer,x              ; $D985
LD987:
    RTS                                  ; $D987
LD988:
    LDA #$00                             ; $D988
    STA L00C7_objStep,x                  ; $D98A
    STA a:L04B8_objMode,x                ; $D98C
    LDA L007D_boss4Trick                 ; $D98F
    CMP #$05                             ; $D991
    BNE LD999                            ; $D993
    LDA #$0F                             ; $D995
    STA L002B_objActTimer,x              ; $D997
LD999:
    INC L007D_boss4Trick                 ; $D999
LD99B_ObjAppearDone:
    ; @D99B Skip the swap while the double is appearing or when the low bit of $19 is clear.
    RTS                                  ; $D99B
LD99C_Boss4DoublePhase:
    ; @D99C Run the double's appearance through phase 7, then clear the timers and let bit 0 of $19 decide the swap.
    LDA L007D_boss4Trick                 ; $D99C
    CMP #$07                             ; $D99E
    BNE LD9E7_Boss4DoubleEnd             ; $D9A0
    LDX a:L039C_boss4DoubleSlot          ; $D9A2
    JSR a:LD968_ObjAppear                ; $D9A5
    LDA L007D_boss4Trick                 ; $D9A8
    CMP #$08                             ; $D9AA
    BNE LD99B_ObjAppearDone              ; $D9AC
    LDX a:L039C_boss4DoubleSlot          ; $D9AE
    LDA #$00                             ; $D9B1
    STA L007D_boss4Trick                 ; $D9B3
    STA L002B_objActTimer,x              ; $D9B5
    JSR a:LD21F_SetBossTimers            ; $D9B7
    LDA L0019                            ; $D9BA
    LSR a                                ; $D9BC
    BCC LD99B_ObjAppearDone              ; $D9BD
LD9BF_SwapBossAndDouble:
    ; @D9BF Exchange facing and both world X bytes between the Wizard and his double. Their object types stay put.
    LDX a:L039C_boss4DoubleSlot          ; $D9BF
    LDA L00C0_objFacing,x                ; $D9C2
    STA L0002                            ; $D9C4
    LDA L00CE_objWorldX,x                ; $D9C6
    STA L0003                            ; $D9C8
    LDA L00DF_objWorldXHi,x              ; $D9CA
    STA L0004                            ; $D9CC
    LDA L00C5                            ; $D9CE
    STA L00C0_objFacing,x                ; $D9D0
    LDA L00D3                            ; $D9D2
    STA L00CE_objWorldX,x                ; $D9D4
    LDA L00E4                            ; $D9D6
    STA L00DF_objWorldXHi,x              ; $D9D8
    LDA L0002                            ; $D9DA
    STA L00C5                            ; $D9DC
    LDA L0003                            ; $D9DE
    STA L00D3                            ; $D9E0
    LDA L0004                            ; $D9E2
    STA L00E4                            ; $D9E4
LD9E6_SwapDone:
    ; @D9E6 After a swap or an incomplete vanish, keep the double's slot allocated.
    RTS                                  ; $D9E6
LD9E7_Boss4DoubleEnd:
    ; @D9E7 Swap positions if the double's low screen X is at least the Wizard's, then vanish and free the double at phase 9.
    LDX a:L039C_boss4DoubleSlot          ; $D9E7
    LDA L008E_objX,x                     ; $D9EA
    CMP L0093                            ; $D9EC
    BCC LD9F3                            ; $D9EE
    JSR a:LD9BF_SwapBossAndDouble        ; $D9F0
LD9F3:
    JSR a:LD8F0_ObjVanish                ; $D9F3
    LDA L007D_boss4Trick                 ; $D9F6
    CMP #$09                             ; $D9F8
    BNE LD9E6_SwapDone                   ; $D9FA
    LDX a:L039C_boss4DoubleSlot          ; $D9FC
    JSR a:LB243_FreeObject               ; $D9FF
    LDA #$00                             ; $DA02
    STA L007D_boss4Trick                 ; $DA04
    STA a:L039B_boss4DoubleOn            ; $DA06
    STA L002B_objActTimer,x              ; $DA09
    JMP a:LD21F_SetBossTimers            ; $DA0B
LDA0E_Boss4CheckRange:
    ; @DA0E Mark the Wizard in range only on screen page 1 with a stored distance byte below 64.
    LDX #$05                             ; $DA0E
    LDA L009F_objXHi,x                   ; $DA10
    CMP #$01                             ; $DA12
    BNE LDA2F                            ; $DA14
    LDA a:L04DC_objDistance,x            ; $DA16
    CMP #$40                             ; $DA19
    BCS LDA33                            ; $DA1B
    LDA #$01                             ; $DA1D
    STA a:L039D_boss4InRange             ; $DA1F
    LDA L0044                            ; $DA22
    BNE LDA42                            ; $DA24
LDA26:
    LDA #$02                             ; $DA26
    STA L007B_bossPhase                  ; $DA28
    LDA #$00                             ; $DA2A
    STA L0025_boss4CastTimer             ; $DA2C
    RTS                                  ; $DA2E
LDA2F:
    LDA #$00                             ; $DA2F
    STA L0044                            ; $DA31
LDA33:
    LDA L0044                            ; $DA33
    BNE LDA3D                            ; $DA35
    STA L007B_bossPhase                  ; $DA37
    STA a:L039D_boss4InRange             ; $DA39
    RTS                                  ; $DA3C
LDA3D:
    LDA #$00                             ; $DA3D
    STA a:L039D_boss4InRange             ; $DA3F
LDA42:
    LDA L00E4                            ; $DA42
    CMP #$04                             ; $DA44
    BNE LDA4C                            ; $DA46
    LDA L00C5                            ; $DA48
    BNE LDA26                            ; $DA4A
LDA4C:
    LDA #$01                             ; $DA4C
    STA L007B_bossPhase                  ; $DA4E
    RTS                                  ; $DA50
LDA51_Boss4Cast:
    ; @DA51 When the cast step drops to 2, try to allocate a missile. A full slot list also skips the pose update.
    LDX L007A_bossStep                   ; $DA51
    LDA L0025_boss4CastTimer             ; $DA53
    CMP a:LCE82_Boss4CastTime,x          ; $DA55
    BCS LDAA7                            ; $DA58
    DEC L007A_bossStep                   ; $DA5A
    LDA L007A_bossStep                   ; $DA5C
    CMP #$02                             ; $DA5E
    BNE LDAA7                            ; $DA60
    JSR a:LACD4_FindFreeEnemySlot        ; $DA62
    BCS LDAB7                            ; $DA65
    LDA L00D3                            ; $DA67
    STA L00CE_objWorldX,x                ; $DA69
    LDA L00E4                            ; $DA6B
    STA L00DF_objWorldXHi,x              ; $DA6D
    LDA #$01                             ; $DA6F
    STA L0080_objState,x                 ; $DA71
    LDA #$11                             ; $DA73
    STA L0087_objType,x                  ; $DA75
    LDA L00C5                            ; $DA77
    STA L00C0_objFacing,x                ; $DA79
    JSR a:LDAB8_SetMissileTarget         ; $DA7B
    LDY L007B_bossPhase                  ; $DA7E
    DEY                                  ; $DA80
    DEY                                  ; $DA81
    TYA                                  ; $DA82
    STA a:L0478_objSubStep,x             ; $DA83
    LDA a:LCE9B_Boss4MissileY,y          ; $DA86
    STA L00B0_objY,x                     ; $DA89
    LDA L00C0_objFacing,x                ; $DA8B
    BNE LDA9C                            ; $DA8D
    LDA L00CE_objWorldX,x                ; $DA8F
    SEC                                  ; $DA91
    SBC #$10                             ; $DA92
    STA L00CE_objWorldX,x                ; $DA94
    BCS LDAA7                            ; $DA96
    DEC L00DF_objWorldXHi,x              ; $DA98
    BNE LDAA7                            ; $DA9A
LDA9C:
    LDA L00CE_objWorldX,x                ; $DA9C
    CLC                                  ; $DA9E
    ADC #$10                             ; $DA9F
    STA L00CE_objWorldX,x                ; $DAA1
    BCC LDAA7                            ; $DAA3
    INC L00DF_objWorldXHi,x              ; $DAA5
LDAA7:
    LDY L007B_bossPhase                  ; $DAA7
    DEY                                  ; $DAA9
    DEY                                  ; $DAAA
    TYA                                  ; $DAAB
    ASL a                                ; $DAAC
    ASL a                                ; $DAAD
    CLC                                  ; $DAAE
    ADC L007A_bossStep                   ; $DAAF
    TAY                                  ; $DAB1
    LDA a:LCE86_Boss4CastPoses,y         ; $DAB2
    STA L00BC                            ; $DAB5
LDAB7:
    RTS                                  ; $DAB7
LDAB8_SetMissileTarget:
    ; @DAB8 Aim 128 px along the facing direction from the current world X, before the Wizard offsets the missile.
    LDA #$80                             ; $DAB8
    STA L0000                            ; $DABA
    LDA L00CE_objWorldX,x                ; $DABC
    STA a:L04F6_missileTargetX,x         ; $DABE
    LDA L00DF_objWorldXHi,x              ; $DAC1
    STA a:L04FB_missileTargetXHi,x       ; $DAC3
    LDA L00C0_objFacing,x                ; $DAC6
    BNE LDAD8                            ; $DAC8
    LDA L0000                            ; $DACA
    EOR #$FF                             ; $DACC
    CLC                                  ; $DACE
    ADC #$01                             ; $DACF
    STA L0000                            ; $DAD1
    BCS LDAD8                            ; $DAD3
    DEC a:L04FB_missileTargetXHi,x       ; $DAD5
LDAD8:
    LDA L0000                            ; $DAD8
    CLC                                  ; $DADA
    ADC a:L04F6_missileTargetX,x         ; $DADB
    STA a:L04F6_missileTargetX,x         ; $DADE
    BCC LDAE6                            ; $DAE1
    INC a:L04FB_missileTargetXHi,x       ; $DAE3
LDAE6:
    RTS                                  ; $DAE6

; $DAE7 padding
LDAE7:
    .res 3, $FF                          ; $DAE7

; $DAEA code
LDAEA_WritePpuRecord:
    ; @DAEA Bit 7 selects a 32-byte stride, bit 6 repeats one byte and a zero six-bit count requests 64 writes.
    PHA                                  ; $DAEA
    STA a:L2006                          ; $DAEB
    INY                                  ; $DAEE
    LDA (L0000),y                        ; $DAEF
    STA a:L2006                          ; $DAF1
    INY                                  ; $DAF4
    LDA (L0000),y                        ; $DAF5
    ASL a                                ; $DAF7
    PHA                                  ; $DAF8
    LDA L0010_ppuCtrlShadow              ; $DAF9
    ORA #$04                             ; $DAFB
    BCS LDB01                            ; $DAFD
    AND #$FB                             ; $DAFF
LDB01:
    STA a:L2000                          ; $DB01
    STA L0010_ppuCtrlShadow              ; $DB04
    PLA                                  ; $DB06
    ASL a                                ; $DB07
    PHP                                  ; $DB08
    BCC LDB0E                            ; $DB09
    ORA #$02                             ; $DB0B
    INY                                  ; $DB0D
LDB0E:
    PLP                                  ; $DB0E
    CLC                                  ; $DB0F
    BNE LDB13                            ; $DB10
    SEC                                  ; $DB12
LDB13:
    ROR a                                ; $DB13
    LSR a                                ; $DB14
    TAX                                  ; $DB15
LDB16:
    BCS LDB19                            ; $DB16
    INY                                  ; $DB18
LDB19:
    LDA (L0000),y                        ; $DB19
    STA a:L2007                          ; $DB1B
    DEX                                  ; $DB1E
    BNE LDB16                            ; $DB1F
    ; @DB21 After a destination high byte of $3F, point the PPU at $3F00 and then $0000.
    PLA                                  ; $DB21
    CMP #$3F                             ; $DB22
    BNE LDB32                            ; $DB24
    STA a:L2006                          ; $DB26
    STX a:L2006                          ; $DB29
    STX a:L2006                          ; $DB2C
    STX a:L2006                          ; $DB2F
LDB32:
    SEC                                  ; $DB32
    TYA                                  ; $DB33
    ADC L0000                            ; $DB34
    STA L0000                            ; $DB36
    LDA #$00                             ; $DB38
    ADC L0001                            ; $DB3A
    STA L0001                            ; $DB3C
LDB3E_WritePpuStrings:
    ; @DB3E Read PPU status to reset the address latch for each record. A zero destination high byte ends the list.
    LDX a:L2002                          ; $DB3E
    LDY #$00                             ; $DB41
    LDA (L0000),y                        ; $DB43
    BNE LDAEA_WritePpuRecord             ; $DB45
    RTS                                  ; $DB47

; $DB48 data
LDB48_Palettes:
LDB5C_JobBossPal2 = * + 20
LDB64_JobBossPal4 = * + 28
LDB6C_JobSprPal23 = * + 36
LDB78_JobBossPal5 = * + 48
LDB80_JobSprPal3 = * + 56
LDB88_JobSprPal0 = * + 64
LDB90_JobPalette = * + 72
LDBB0_JobSprPal2 = * + 104
LDBB8_JobPaletteAll = * + 112
LDBDC_PaletteTemplate = * + 148
    .incbin "assets.bin", 6269, 184

; $DC00 audio
LDC00:
    .incbin "assets.bin", 6453, 7217

; $F831 code
LF831_UpdateSound:
    ; @F831 Run the four effect handlers before the sequencer, then clear all five request bytes at $FB through $FF.
    LDA #$FF                             ; $F831
    STA a:L4017                          ; $F833
    JSR a:LF8F0_UpdateSq1Sfx             ; $F836
    JSR a:LF967_UpdateSq2Sfx             ; $F839
    JSR a:LF9D9_UpdateNoiseSfx           ; $F83C
    JSR a:LFA8A_UpdateDmcSfx             ; $F83F
    JSR a:LFB3C_UpdateMusic              ; $F842
    LDA #$00                             ; $F845
    STA L00FF_sq1SfxQueue                ; $F847
    STA L00FE_sq2SfxQueue                ; $F849
    STA L00FD_dmcSfxQueue                ; $F84B
    STA L00FC_noiseSfxQueue              ; $F84D
    STA L00FB_musicQueue                 ; $F84F
    RTS                                  ; $F851
LF852_Sq1SetRegs:
    ; @F852 Write Y to the first pulse sweep register before X sets control, keeping A for the timer lookup.
    STY a:L4001                          ; $F852
    STX a:L4000                          ; $F855
LF858_SetSq1Freq:
    ; @F858 Set X to zero so the shared timer writes target $4002 and $4003.
    LDX #$00                             ; $F858
LF85A_SetChannelFreq:
    ; @F85A If the low byte is zero, skip both writes and leave Z set. Otherwise set bit 3 in the high byte.
    TAY                                  ; $F85A
    LDA a:LFF01,y                        ; $F85B
    BEQ LF86B                            ; $F85E
    STA a:L4002,x                        ; $F860
    LDA a:LFF00,y                        ; $F863
    ORA #$08                             ; $F866
    STA a:L4003,x                        ; $F868
LF86B:
    RTS                                  ; $F86B
LF86C_Sq2SetRegs:
    ; @F86C Write X and Y to the second pulse control and sweep registers without touching its timer.
    STX a:L4004                          ; $F86C
    STY a:L4005                          ; $F86F
    RTS                                  ; $F872
LF873_Sq2SetRegsFreq:
    ; @F873 Write control from X before the sweep and timer setup overwrites X.
    STX a:L4004                          ; $F873
LF876_Sq2SetSweepFreq:
LF878 = * + 2
    ; @F876 Write Y to $4005 and continue with the timer lookup, leaving $4004 alone at this entry.
    STY a:L4005                          ; $F876
LF879_SetSq2Freq:
    ; @F879 Loading X with a 4-byte offset selects the second pulse and guarantees the branch.
    LDX #$04                             ; $F879
    BNE LF85A_SetChannelFreq             ; $F87B
LF87D_SetTriFreq:
    ; @F87D Use an 8-byte offset to redirect the shared timer writes to $400A and $400B.
    LDX #$08                             ; $F87D
    BNE LF85A_SetChannelFreq             ; $F87F

; $F881 audio
LF881:
LF883_Sq1PotNoisePeriod = * + 2
    .incbin "assets.bin", 13670, 6

; $F887 code
LF887_Sq1PuffStart:
    ; @F887 Start a 21-tick countdown and set up the triangle before the first pulse update.
    LDA #$15                             ; $F887
    STA L00F6_sq1SfxTimer                ; $F889
    LDA #$1C                             ; $F88B
    STA a:L4008                          ; $F88D
    LDA #$0A                             ; $F890
    JSR a:LF87D_SetTriFreq               ; $F892
LF895_Sq1Puff:
    ; @F895 Use the remaining tick count to overwrite the control byte that the shared setup just wrote.
    LDY #$7F                             ; $F895
    LDA #$48                             ; $F897
    JSR a:LF852_Sq1SetRegs               ; $F899
    LDY L00F6_sq1SfxTimer                ; $F89C
    LDA a:LFFCD,y                        ; $F89E
    STA a:L4000                          ; $F8A1
    BNE LF8DC_Sq1SfxTick                 ; $F8A4
LF8A6_Sq1PotStart:
    ; @F8A6 Start a 14-tick countdown and run the noise check before the first decrement.
    LDA #$0E                             ; $F8A6
    STA L00F6_sq1SfxTimer                ; $F8A8
    LDY #$96                             ; $F8AA
    LDX #$78                             ; $F8AC
    LDA #$30                             ; $F8AE
    JSR a:LF852_Sq1SetRegs               ; $F8B0
LF8B3_Sq1Pot:
    ; @F8B3 Above 10 ticks, skip noise writes if another effect owns noise. At 10 ticks, change the pulse sweep.
    LDY L00F6_sq1SfxTimer                ; $F8B3
    CPY #$0A                             ; $F8B5
    BEQ LF8D2                            ; $F8B7
    BCC LF8D7                            ; $F8B9
    LDA a:L07D8_noiseSfxPlaying          ; $F8BB
    BNE LF8DC_Sq1SfxTick                 ; $F8BE
    LDA #$96                             ; $F8C0
    STA a:L400C                          ; $F8C2
    LDA a:LF878,y                        ; $F8C5
    STA a:L400E                          ; $F8C8
    LDA #$18                             ; $F8CB
    STA a:L400F                          ; $F8CD
    BNE LF8DC_Sq1SfxTick                 ; $F8D0
LF8D2:
    LDA #$9A                             ; $F8D2
    STA a:L4001                          ; $F8D4
LF8D7:
    LDA #$90                             ; $F8D7
    STA a:L400C                          ; $F8D9
LF8DC_Sq1SfxTick:
    ; @F8DC When the countdown expires, clear the active flag and triangle control before silencing pulse and noise.
    DEC L00F6_sq1SfxTimer                ; $F8DC
    BNE LF8EF_Sq1SfxRts                  ; $F8DE
    LDA #$00                             ; $F8E0
    STA L00F1_sq1SfxPlaying              ; $F8E2
    STA a:L4008                          ; $F8E4
LF8E7_SilenceSq1Noise:
    ; @F8E7 Write $90 to both control registers and leave it in A for the caller at $FBCC.
    LDA #$90                             ; $F8E7
    STA a:L4000                          ; $F8E9
    STA a:L400C                          ; $F8EC
LF8EF_Sq1SfxRts:
    ; @F8EF Both the running and expired paths leave Z clear, so the caller cannot test expiry with BEQ.
    RTS                                  ; $F8EF
LF8F0_UpdateSq1Sfx:
    ; @F8F0 Save the full request before shifting it. The lowest set bit among bits 0 through 2 wins.
    LDY L00FF_sq1SfxQueue                ; $F8F0
    BEQ LF902                            ; $F8F2
    STY L00F1_sq1SfxPlaying              ; $F8F4
    LSR L00FF_sq1SfxQueue                ; $F8F6
    BCS LF887_Sq1PuffStart               ; $F8F8
    LSR L00FF_sq1SfxQueue                ; $F8FA
    BCS LF8A6_Sq1PotStart                ; $F8FC
    LSR L00FF_sq1SfxQueue                ; $F8FE
    BCS LF910                            ; $F900
LF902:
    LDA L00F1_sq1SfxPlaying              ; $F902
    BEQ LF90F                            ; $F904
    LSR a                                ; $F906
    BCS LF895_Sq1Puff                    ; $F907
    LSR a                                ; $F909
    BCS LF8B3_Sq1Pot                     ; $F90A
    LSR a                                ; $F90C
    BCS LF91D                            ; $F90D
LF90F:
    RTS                                  ; $F90F
LF910:
    LDA #$05                             ; $F910
    STA L00F6_sq1SfxTimer                ; $F912
    LDY #$9D                             ; $F914
    LDX #$9B                             ; $F916
    LDA #$00                             ; $F918
    JSR a:LF852_Sq1SetRegs               ; $F91A
LF91D:
    LDA L00F6_sq1SfxTimer                ; $F91D
    CMP #$03                             ; $F91F
    BNE LF928                            ; $F921
    LDA #$93                             ; $F923
    STA a:L4001                          ; $F925
LF928:
    BNE LF8DC_Sq1SfxTick                 ; $F928
LF92A_Sq2Sfx1Start:
    ; @F92A Save the request from Y and count this update as the first of 54 ticks.
    STY L00F2_sq2SfxPlaying              ; $F92A
    LDA #$36                             ; $F92C
    STA a:L07E3_sq2SfxTimer              ; $F92E
    LDX #$46                             ; $F931
    LDY #$7F                             ; $F933
    LDA #$28                             ; $F935
    JSR a:LF873_Sq2SetRegsFreq           ; $F937
LF93A_Sq2Sfx1:
    ; @F93A Only change the pulse timer when the countdown reaches 24 ticks, before the decrement.
    LDA a:L07E3_sq2SfxTimer              ; $F93A
    CMP #$18                             ; $F93D
    BNE LF946                            ; $F93F
    LDA #$20                             ; $F941
    JSR a:LF879_SetSq2Freq               ; $F943
LF946:
    BNE LF958_Sq2SfxTick                 ; $F946
LF948_Sq2TallyStart:
    ; @F948 Each accepted tally request resets the countdown to 8 ticks, even if a tally is already running.
    STY L00F2_sq2SfxPlaying              ; $F948
    LDA #$08                             ; $F94A
    STA a:L07E3_sq2SfxTimer              ; $F94C
    LDX #$41                             ; $F94F
    LDY #$7F                             ; $F951
    LDA #$1C                             ; $F953
    JSR a:LF873_Sq2SetRegsFreq           ; $F955
LF958_Sq2SfxTick:
    ; @F958 At expiry, clear the second pulse effect flag and write $90 to its control register.
    DEC a:L07E3_sq2SfxTimer              ; $F958
    BNE LF966                            ; $F95B
    LDA #$00                             ; $F95D
    STA L00F2_sq2SfxPlaying              ; $F95F
    LDA #$90                             ; $F961
    STA a:L4004                          ; $F963
LF966:
    RTS                                  ; $F966
LF967_UpdateSq2Sfx:
    ; @F967 Request $04 takes priority over an active bit 0 effect, which in turn blocks both start requests.
    LDY L00FE_sq2SfxQueue                ; $F967
    CPY #$04                             ; $F969
    BEQ LF97E_Sq2StopMusic               ; $F96B
    LDA L00F2_sq2SfxPlaying              ; $F96D
    LSR a                                ; $F96F
    BCS LF93A_Sq2Sfx1                    ; $F970
    LSR L00FE_sq2SfxQueue                ; $F972
    BCS LF92A_Sq2Sfx1Start               ; $F974
    LSR L00FE_sq2SfxQueue                ; $F976
    BCS LF948_Sq2TallyStart              ; $F978
    LSR a                                ; $F97A
    BCS LF958_Sq2SfxTick                 ; $F97B
    RTS                                  ; $F97D
LF97E_Sq2StopMusic:
LF980 = * + 2
    ; @F97E Jump to the stop routine so its RTS resumes the driver at the noise update.
    JMP a:LFBC2_StopMusic                ; $F97E

; $F981 audio
LF981_NoiseHitVol:
LF98D_NoiseHitPeriod = * + 12
LF99A_NoiseSwingVol = * + 25
LF9A4_NoiseSwingPeriod = * + 35
LF9AE_NoiseThrowVol = * + 45
LF9B3_NoiseThrowPeriod = * + 50
    .incbin "assets.bin", 13676, 56

; $F9B9 code
LF9B9_NoiseHitStart:
    ; @F9B9 Load 12 ticks and use that full count as the first lookup index.
    LDA #$0C                             ; $F9B9
    STA a:L07E9_noiseSfxTimer            ; $F9BB
LF9BE_NoiseHit:
    ; @F9BE Use the current countdown for both lookups. A zero control byte falls through to swing setup.
    LDY a:L07E9_noiseSfxTimer            ; $F9BE
    LDX a:LF98D_NoiseHitPeriod,y         ; $F9C1
    LDA a:LF980,y                        ; $F9C4
    BNE LF9D7_NoiseSetRegsJmp1           ; $F9C7
LF9C9_NoiseSwingStart:
    ; @F9C9 Replace the noise countdown with 10 ticks and apply the first settings immediately.
    LDA #$0A                             ; $F9C9
    STA a:L07E9_noiseSfxTimer            ; $F9CB
LF9CE_NoiseSwing:
    ; @F9CE Use the same countdown index for both lookups. The second load sets Z for the branch.
    LDY a:L07E9_noiseSfxTimer            ; $F9CE
    LDX a:LF9A4_NoiseSwingPeriod,y       ; $F9D1
    LDA a:LF99A_NoiseSwingVol,y          ; $F9D4
LF9D7_NoiseSetRegsJmp1:
    ; @F9D7 Forward nonzero control values to $FA10 without changing X or A. Zero falls into dispatch.
    BNE LFA10_NoiseSetRegsJmp2           ; $F9D7
LF9D9_UpdateNoiseSfx:
    ; @F9D9 Save the request mask before shifting it. An empty queue resumes the saved effect by lowest bit.
    LDY L00FC_noiseSfxQueue              ; $F9D9
    BEQ LF9F0                            ; $F9DB
    STY a:L07D8_noiseSfxPlaying          ; $F9DD
    LSR L00FC_noiseSfxQueue              ; $F9E0
    BCS LF9B9_NoiseHitStart              ; $F9E2
    LSR L00FC_noiseSfxQueue              ; $F9E4
    BCS LF9C9_NoiseSwingStart            ; $F9E6
    LSR L00FC_noiseSfxQueue              ; $F9E8
    BCS LFA02                            ; $F9EA
    LSR L00FC_noiseSfxQueue              ; $F9EC
    BCS LFA12_NoiseStepStart             ; $F9EE
LF9F0:
    LDA a:L07D8_noiseSfxPlaying          ; $F9F0
    BEQ LFA01                            ; $F9F3
    LSR a                                ; $F9F5
    BCS LF9BE_NoiseHit                   ; $F9F6
    LSR a                                ; $F9F8
    BCS LF9CE_NoiseSwing                 ; $F9F9
    LSR a                                ; $F9FB
    BCS LFA07                            ; $F9FC
    LSR a                                ; $F9FE
    BCS LFA26_NoiseSfxTick               ; $F9FF
LFA01:
    RTS                                  ; $FA01
LFA02:
    LDA #$05                             ; $FA02
    STA a:L07E9_noiseSfxTimer            ; $FA04
LFA07:
    LDY a:L07E9_noiseSfxTimer            ; $FA07
    LDX a:LF9B3_NoiseThrowPeriod,y       ; $FA0A
    LDA a:LF9AE_NoiseThrowVol,y          ; $FA0D
LFA10_NoiseSetRegsJmp2:
    ; @FA10 Branch around step setup when A is nonzero, keeping the selected period in X.
    BNE LFA1B_NoiseSetRegs               ; $FA10
LFA12_NoiseStepStart:
    ; @FA12 Set up 3 ticks of noise. The remaining ticks only advance the countdown.
    LDA #$03                             ; $FA12
    STA a:L07E9_noiseSfxTimer            ; $FA14
    LDX #$0C                             ; $FA17
    LDA #$3F                             ; $FA19
LFA1B_NoiseSetRegs:
    ; @FA1B Write control and period before reloading the length register, then count this tick.
    STA a:L400C                          ; $FA1B
    STX a:L400E                          ; $FA1E
    LDA #$18                             ; $FA21
    STA a:L400F                          ; $FA23
LFA26_NoiseSfxTick:
    ; @FA26 When the timer reaches zero, write $F0 to $400C and clear the active noise mask.
    DEC a:L07E9_noiseSfxTimer            ; $FA26
    BNE LFA35_NoiseSfxRts                ; $FA29
    LDA #$F0                             ; $FA2B
    STA a:L400C                          ; $FA2D
    LDA #$00                             ; $FA30
    STA a:L07D8_noiseSfxPlaying          ; $FA32
LFA35_NoiseSfxRts:
    ; @FA35 Z is set on expiry by the final zero load and clear while the countdown is still running.
    RTS                                  ; $FA35

; $FA36 audio
LFA36_DmcSeqSampleA:
LFA3C_DmcSeqRateA = * + 6
LFA43_DmcSeqTimeA = * + 13
LFA4A_DmcSeqSampleB = * + 20
LFA51_DmcSeqRateB = * + 27
LFA58_DmcSeqTimeB = * + 34
LFA5F_DmcSeqSampleC = * + 41
LFA66_DmcSeqRateC = * + 48
LFA6D_DmcSeqTimeC = * + 55
LFA74_DmcSeqSampleD = * + 62
LFA7B_DmcSeqRateD = * + 69
LFA82_DmcSeqTimeD = * + 76
    .incbin "assets.bin", 13732, 84

; $FA8A code
LFA8A_UpdateDmcSfx:
    ; @FA8A An active DMC effect bypasses the request queue, so the driver discards any new request this tick.
    LDA a:L07D9_dmcSfxPlaying            ; $FA8A
    BEQ LFAF6                            ; $FA8D
    CMP #$08                             ; $FA8F
    BEQ LFAEB                            ; $FA91
    DEC a:L07DA_dmcSfxTimer              ; $FA93
    BNE LFAF5                            ; $FA96
LFA98:
    DEC a:L07EB_dmcSfxStep               ; $FA98
    BEQ LFAF0                            ; $FA9B
    LDY a:L07EB_dmcSfxStep               ; $FA9D
    LDA a:L07D9_dmcSfxPlaying            ; $FAA0
    CMP #$80                             ; $FAA3
    BEQ LFADC                            ; $FAA5
    CMP #$40                             ; $FAA7
    BEQ LFACD                            ; $FAA9
    CMP #$20                             ; $FAAB
    BEQ LFABE                            ; $FAAD
    LDA a:LFA43_DmcSeqTimeA,y            ; $FAAF
    STA a:L07DA_dmcSfxTimer              ; $FAB2
    LDX a:LFA3C_DmcSeqRateA,y            ; $FAB5
    LDA a:LFA35_NoiseSfxRts,y            ; $FAB8
    TAY                                  ; $FABB
    BNE LFB22                            ; $FABC
LFABE:
    LDA a:LFA58_DmcSeqTimeB,y            ; $FABE
    STA a:L07DA_dmcSfxTimer              ; $FAC1
    LDX a:LFA51_DmcSeqRateB,y            ; $FAC4
    LDA a:LFA4A_DmcSeqSampleB,y          ; $FAC7
    TAY                                  ; $FACA
    BNE LFB22                            ; $FACB
LFACD:
    LDA a:LFA6D_DmcSeqTimeC,y            ; $FACD
    STA a:L07DA_dmcSfxTimer              ; $FAD0
    LDX a:LFA66_DmcSeqRateC,y            ; $FAD3
    LDA a:LFA5F_DmcSeqSampleC,y          ; $FAD6
    TAY                                  ; $FAD9
    BNE LFB22                            ; $FADA
LFADC:
    LDA a:LFA82_DmcSeqTimeD,y            ; $FADC
    STA a:L07DA_dmcSfxTimer              ; $FADF
    LDX a:LFA7B_DmcSeqRateD,y            ; $FAE2
    LDA a:LFA74_DmcSeqSampleD,y          ; $FAE5
    TAY                                  ; $FAE8
    BNE LFB22                            ; $FAE9
LFAEB:
    DEC a:L07DA_dmcSfxTimer              ; $FAEB
    BNE LFAF5                            ; $FAEE
LFAF0:
    LDA #$00                             ; $FAF0
    STA a:L07D9_dmcSfxPlaying            ; $FAF2
LFAF5:
    RTS                                  ; $FAF5
LFAF6:
    LDA L00FD_dmcSfxQueue                ; $FAF6
    BEQ LFB3B                            ; $FAF8
    CMP #$20                             ; $FAFA
    BNE LFB02                            ; $FAFC
    LDY #$0A                             ; $FAFE
    BNE LFB20                            ; $FB00
LFB02:
    CMP #$08                             ; $FB02
    BEQ LFB12                            ; $FB04
    BCC LFB1A                            ; $FB06
    STA a:L07D9_dmcSfxPlaying            ; $FB08
    LDX #$08                             ; $FB0B
    STX a:L07EB_dmcSfxStep               ; $FB0D
    BNE LFA98                            ; $FB10
LFB12:
    STA a:L07D9_dmcSfxPlaying            ; $FB12
    LDX #$3A                             ; $FB15
    STX a:L07DA_dmcSfxTimer              ; $FB17
LFB1A:
    LDY #$00                             ; $FB1A
LFB1C:
    INY                                  ; $FB1C
    LSR a                                ; $FB1D
    BCC LFB1C                            ; $FB1E
LFB20:
    LDX #$0F                             ; $FB20
LFB22:
    STX a:L4010                          ; $FB22
    LDA a:LFFE2,y                        ; $FB25
    STA a:L4012                          ; $FB28
    LDA a:LFFEC,y                        ; $FB2B
    STA a:L4013                          ; $FB2E
    LDA #$0F                             ; $FB31
    STA a:L4015                          ; $FB33
    LDA #$1F                             ; $FB36
    STA a:L4015                          ; $FB38
LFB3B:
    RTS                                  ; $FB3B
LFB3C_UpdateMusic:
    ; @FB3C A pending request takes priority over the active sequence. If both are zero, leave all timers alone.
    LDA L00FB_musicQueue                 ; $FB3C
    BNE LFB45                            ; $FB3E
    LDA L00F5_musicPlaying               ; $FB40
    BNE LFBA5                            ; $FB42
    RTS                                  ; $FB44
LFB45:
    CMP #$40                             ; $FB45
    BNE LFB4D                            ; $FB47
    LDY L00F5_musicPlaying               ; $FB49
    STY L00F3_pausedSong                 ; $FB4B
LFB4D:
    CMP #$01                             ; $FB4D
    BNE LFB56                            ; $FB4F
LFB51:
    LDY #$08                             ; $FB51
    STY a:L07E8_bgmPart                  ; $FB53
LFB56:
    STA L00F5_musicPlaying               ; $FB56
    CMP #$01                             ; $FB58
    BNE LFB68                            ; $FB5A
    INC a:L07E8_bgmPart                  ; $FB5C
    LDY a:L07E8_bgmPart                  ; $FB5F
    CPY #$13                             ; $FB62
    BNE LFB70                            ; $FB64
    BEQ LFB51                            ; $FB66
LFB68:
    LDY #$00                             ; $FB68
    STY L00F0_musicSq2Pos                ; $FB6A
LFB6C:
    INY                                  ; $FB6C
    LSR a                                ; $FB6D
    BCC LFB6C                            ; $FB6E
LFB70:
    LDA a:LFCE8_GetNoteLenRts,y          ; $FB70
    TAY                                  ; $FB73
    LDA a:LFCE9,y                        ; $FB74
    STA L00F7_noteLenOffset              ; $FB77
    LDA a:LFCEA,y                        ; $FB79
    STA L00F9_musicData                  ; $FB7C
    LDA a:LFCEB,y                        ; $FB7E
    STA L00FA                            ; $FB81
    LDA a:LFCEC,y                        ; $FB83
    STA L00F8_musicTriPos                ; $FB86
    LDA a:LFCED,y                        ; $FB88
    STA L00F4_musicSq1Pos                ; $FB8B
    LDA a:LFCEE,y                        ; $FB8D
    STA a:L07DC_musicNoisePos            ; $FB90
    LDA #$01                             ; $FB93
    STA a:L07C2_sq2NoteTimer             ; $FB95
    STA a:L07C6_sq1NoteTimer             ; $FB98
    STA a:L07CA_triNoteTimer             ; $FB9B
    STA a:L07DD_noiseNoteTimer           ; $FB9E
    LDA #$00                             ; $FBA1
    STA L00F0_musicSq2Pos                ; $FBA3
LFBA5:
    DEC a:L07C2_sq2NoteTimer             ; $FBA5
    BNE LFC09_MusicSq2Envelope           ; $FBA8
    LDY L00F0_musicSq2Pos                ; $FBAA
    INC L00F0_musicSq2Pos                ; $FBAC
    LDA (L00F9_musicData),y              ; $FBAE
    BEQ LFBB6                            ; $FBB0
    BPL LFBDC_MusicSq2Note               ; $FBB2
    BNE LFBD0_MusicSq2NoteLen            ; $FBB4
LFBB6:
    LDA L00F5_musicPlaying               ; $FBB6
    CMP #$80                             ; $FBB8
    BNE LFBBE                            ; $FBBA
    LDA L00F3_pausedSong                 ; $FBBC
LFBBE:
    AND #$03                             ; $FBBE
    BNE LFB56                            ; $FBC0
LFBC2_StopMusic:
    ; @FBC2 Clear the active sequence and triangle control, then reuse the value left in A by the shared mute routine.
    LDA #$00                             ; $FBC2
    STA L00F5_musicPlaying               ; $FBC4
    STA a:L4008                          ; $FBC6
    JSR a:LF8E7_SilenceSq1Noise          ; $FBC9
    STA a:L4004                          ; $FBCC
    RTS                                  ; $FBCF
LFBD0_MusicSq2NoteLen:
    ; @FBD0 Save the new countdown length and advance the second pulse cursor once more before checking ownership.
    JSR a:LFCDF_GetNoteLen               ; $FBD0
    STA a:L07C0_sq2NoteLen               ; $FBD3
    LDY L00F0_musicSq2Pos                ; $FBD6
    INC L00F0_musicSq2Pos                ; $FBD8
    LDA (L00F9_musicData),y              ; $FBDA
LFBDC_MusicSq2Note:
    ; @FBDC An active effect blocks the second pulse register writes but still lets the software timer reload.
    LDX L00F2_sq2SfxPlaying              ; $FBDC
    BNE LFC03                            ; $FBDE
    JSR a:LF879_SetSq2Freq               ; $FBE0
    TAY                                  ; $FBE3
    BEQ LFBE8                            ; $FBE4
    LDY #$0F                             ; $FBE6
LFBE8:
    STY a:L07DF_sq2EnvStep               ; $FBE8
    LDX #$86                             ; $FBEB
    LDA a:L07C2_sq2NoteTimer             ; $FBED
    CMP #$10                             ; $FBF0
    BCS LFBF6                            ; $FBF2
    LDX #$84                             ; $FBF4
LFBF6:
    LDA L00F5_musicPlaying               ; $FBF6
    CMP #$20                             ; $FBF8
    BNE LFBFE                            ; $FBFA
    LDX #$87                             ; $FBFC
LFBFE:
    LDY #$7F                             ; $FBFE
    JSR a:LF86C_Sq2SetRegs               ; $FC00
LFC03:
    LDA a:L07C0_sq2NoteLen               ; $FC03
    STA a:L07C2_sq2NoteTimer             ; $FC06
LFC09_MusicSq2Envelope:
    ; @FC09 Skip the second pulse envelope while an effect owns the channel. Otherwise test bits 0 and 1 of $F5.
    LDA L00F2_sq2SfxPlaying              ; $FC09
    BNE LFC21                            ; $FC0B
    LDA L00F5_musicPlaying               ; $FC0D
    AND #$03                             ; $FC0F
    BEQ LFC21                            ; $FC11
    LDY a:L07DF_sq2EnvStep               ; $FC13
    BEQ LFC1B                            ; $FC16
    DEC a:L07DF_sq2EnvStep               ; $FC18
LFC1B:
    LDA a:LFF7E,y                        ; $FC1B
    STA a:L4004                          ; $FC1E
LFC21:
    LDY L00F4_musicSq1Pos                ; $FC21
    BEQ LFC68                            ; $FC23
    DEC a:L07C6_sq1NoteTimer             ; $FC25
    BNE LFC54                            ; $FC28
    LDY L00F4_musicSq1Pos                ; $FC2A
    INC L00F4_musicSq1Pos                ; $FC2C
    LDA (L00F9_musicData),y              ; $FC2E
    BNE LFC36                            ; $FC30
    LDX #$10                             ; $FC32
    BNE LFC4C                            ; $FC34
LFC36:
    JSR a:LFCD9_GetNoteLenPacked         ; $FC36
    STA a:L07C6_sq1NoteTimer             ; $FC39
    TXA                                  ; $FC3C
    AND #$3E                             ; $FC3D
    JSR a:LF858_SetSq1Freq               ; $FC3F
    TAY                                  ; $FC42
    BEQ LFC47                            ; $FC43
    LDY #$3F                             ; $FC45
LFC47:
    STY a:L07C3_sq1EnvStep               ; $FC47
    LDX #$06                             ; $FC4A
LFC4C:
    LDY #$7F                             ; $FC4C
    STY a:L4001                          ; $FC4E
    STX a:L4000                          ; $FC51
LFC54:
    LDA L00F5_musicPlaying               ; $FC54
    AND #$20                             ; $FC56
    BEQ LFC68                            ; $FC58
    LDY a:L07C3_sq1EnvStep               ; $FC5A
    BEQ LFC62                            ; $FC5D
    DEC a:L07C3_sq1EnvStep               ; $FC5F
LFC62:
    LDA a:LFF8E,y                        ; $FC62
    STA a:L4000                          ; $FC65
LFC68:
    LDA L00F8_musicTriPos                ; $FC68
    BEQ LFCA8                            ; $FC6A
    DEC a:L07CA_triNoteTimer             ; $FC6C
    BNE LFCAB                            ; $FC6F
    LDY L00F8_musicTriPos                ; $FC71
    INC L00F8_musicTriPos                ; $FC73
    LDA (L00F9_musicData),y              ; $FC75
    BEQ LFCA8                            ; $FC77
    BPL LFC97                            ; $FC79
    JSR a:LFCDF_GetNoteLen               ; $FC7B
    STA a:L07C8_triNoteLen               ; $FC7E
    CLC                                  ; $FC81
    ADC #$FE                             ; $FC82
    ASL a                                ; $FC84
    ASL a                                ; $FC85
    CMP #$38                             ; $FC86
    BCC LFC8C                            ; $FC88
    LDA #$7F                             ; $FC8A
LFC8C:
    STA a:L4008                          ; $FC8C
    LDY L00F8_musicTriPos                ; $FC8F
    INC L00F8_musicTriPos                ; $FC91
    LDA (L00F9_musicData),y              ; $FC93
    BEQ LFCA8                            ; $FC95
LFC97:
    JSR a:LF87D_SetTriFreq               ; $FC97
    LDA a:L07C8_triNoteLen               ; $FC9A
    STA a:L07CA_triNoteTimer             ; $FC9D
    LDA L00F5_musicPlaying               ; $FCA0
    CMP #$20                             ; $FCA2
    BNE LFCAB                            ; $FCA4
    LDA #$FF                             ; $FCA6
LFCA8:
    STA a:L4008                          ; $FCA8
LFCAB:
    LDA L00F5_musicPlaying               ; $FCAB
    AND #$01                             ; $FCAD
    BEQ LFCD8                            ; $FCAF
    DEC a:L07DD_noiseNoteTimer           ; $FCB1
    BNE LFCD8                            ; $FCB4
    LDY a:L07DC_musicNoisePos            ; $FCB6
    INC a:L07DC_musicNoisePos            ; $FCB9
    LDA (L00F9_musicData),y              ; $FCBC
    JSR a:LFCD9_GetNoteLenPacked         ; $FCBE
    STA a:L07DD_noiseNoteTimer           ; $FCC1
    TXA                                  ; $FCC4
    AND #$3E                             ; $FCC5
    BEQ LFCD8                            ; $FCC7
    LDA #$14                             ; $FCC9
    LDX #$03                             ; $FCCB
    LDY #$18                             ; $FCCD
    STA a:L400C                          ; $FCCF
    STX a:L400E                          ; $FCD2
    STY a:L400F                          ; $FCD5
LFCD8:
    RTS                                  ; $FCD8
LFCD9_GetNoteLenPacked:
    ; @FCD9 Keep the original byte in X and rotate bits 0, 7 and 6 into the low three bits of A, highest first.
    TAX                                  ; $FCD9
    ROR a                                ; $FCDA
    TXA                                  ; $FCDB
    ROL a                                ; $FCDC
    ROL a                                ; $FCDD
    ROL a                                ; $FCDE
LFCDF_GetNoteLen:
    ; @FCDF Discard incoming carry before adding the low three bits to the base index in $F7.
    AND #$07                             ; $FCDF
    CLC                                  ; $FCE1
    ADC L00F7_noteLenOffset              ; $FCE2
    TAY                                  ; $FCE4
    LDA a:LFF58,y                        ; $FCE5
LFCE8_GetNoteLenRts:
    ; @FCE8 Leave the selected tick count in A and the table index in Y for either lookup path.
    RTS                                  ; $FCE8

; $FCE9 audio
LFCE9:
LFCEA = * + 1
LFCEB = * + 2
LFCEC = * + 3
LFCED = * + 4
LFCEE = * + 5
LFF00 = * + 535
LFF01 = * + 536
LFF58 = * + 623
LFF7E = * + 661
LFF8E = * + 677
LFFCD = * + 740
LFFE2 = * + 761
LFFEC = * + 771
LFFF0 = * + 775
    .incbin "assets.bin", 13816, 785

; $FFFA pointers
LFFFA:
    .word L82D6_Nmi                      ; $FFFA
    .word L8258_Reset                    ; $FFFC
    .word LFFF0                          ; $FFFE

.segment "CHR"
    .incbin "assets.bin", 14601, 8192
