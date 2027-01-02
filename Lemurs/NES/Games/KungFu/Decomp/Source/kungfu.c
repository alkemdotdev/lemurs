/* MIT notice for adapted map labels only
MIT License

Copyright (c) 2026 GhostDog

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
*/
/* One call runs one basic block on the pinned, immutable PRG. Supply the
 * original cartridge on the bus. Callbacks observe every read and write in
 * order and must not mutate CPU state. PC is valid at block boundaries.
 * The bus handles RDY, DMA and devices. Interrupt sampling is external.
 * Only mapped entries dispatch. An unknown entry returns without bus I/O. */
#include <stdint.h>
#include <stdbool.h>

typedef uint8_t Byte;
typedef uint16_t Word;
typedef struct {
    Word pc;
    Byte sp, a, x, y, p;
    void *bus;
    Byte (*read)(void *, Word);
    void (*write)(void *, Word, Byte);
    /* Optional. The bus reads the provisional address and uses the corrected
     * address for repeats only if RDY stalls this cycle. Data is discarded. */
    Byte (*read_held)(void *, Word provisional, Word corrected);
} Cpu;

enum Flag { Carry = 1, Zero = 2, IrqMask = 4, Decimal = 8, Overflow = 64, Negative = 128 };
enum Exit { Fallthrough, Taken, Jump, Call, Indirect, SubReturn, IrqReturn, Break, Unmapped };

static inline Byte read8(Cpu *m, Word address) {
    return m->read(m->bus, address);
}
static inline void dummy_read(Cpu *m, Word provisional, Word corrected) {
    if (m->read_held) m->read_held(m->bus, provisional, corrected);
    else read8(m, provisional);
}
static inline void write8(Cpu *m, Word address, Byte d) {
    m->write(m->bus, address, d);
}
static inline void fetch(Cpu *m, Word pc, int count) {
    while (count--) read8(m, pc++);
}
static inline Word same_page(Word base, Word address) {
    return (base & 0xff00) | (address & 0xff);
}
/* Both zero-page pointers and JMP indirect wrap inside the original page. */
static inline Word pointer(Cpu *m, Word address) {
    Byte lo = read8(m, address);
    return lo | (read8(m, same_page(address, address + 1)) << 8);
}
static inline Word indexed(Cpu *m, Word base, Byte index, bool writes) {
    Word address = base + index;
    Word tentative = same_page(base, address);
    if (writes || address != tentative) dummy_read(m, tentative, address);
    return address;
}
static inline Byte zp_index(Cpu *m, Byte base, Byte index) {
    read8(m, base);
    return base + index;
}
static inline void push(Cpu *m, Byte value) {
    write8(m, 0x100 + m->sp--, value);
}
static inline Byte pull(Cpu *m) {
    return read8(m, 0x100 + ++m->sp);
}
static inline void push_pc(Cpu *m, Word address) {
    push(m, address >> 8);
    push(m, address & 255);
}
static inline Word pull_pc(Cpu *m) {
    Byte lo = pull(m);
    return lo | (pull(m) << 8);
}
static inline void pull_flags(Cpu *m) {
    m->p = (pull(m) & 0xcf) | 0x20;
}
static inline void flag(Cpu *m, Byte mask, bool value) {
    m->p = value ? m->p | mask : m->p & ~mask;
}
static inline Byte nz(Cpu *m, Byte d) {
    m->p = (m->p & ~(Negative | Zero)) | (d & Negative) | (d == 0 ? Zero : 0);
    return d;
}
static inline void compare(Cpu *m, Byte lhs, Byte rhs) {
    flag(m, Carry, lhs >= rhs);
    nz(m, lhs - rhs);
}
static inline void bit_test(Cpu *m, Byte d) {
    m->p = (m->p & 0x3f) | (d & 0xc0);
    flag(m, Zero, (m->a & d) == 0);
}
/* The NES 2A03 always performs binary arithmetic, even with Decimal set. */
static inline Byte add_carry(Cpu *m, Byte rhs) {
    Word sum = m->a + rhs + (m->p & Carry);
    flag(m, Carry, sum > 255);
    flag(m, Overflow, (m->a ^ sum) & (rhs ^ sum) & Negative);
    return nz(m, sum);
}
static inline Byte shift_left(Cpu *m, Byte d, bool rotate) {
    Byte in = rotate && (m->p & Carry);
    flag(m, Carry, d & Negative);
    return nz(m, (d << 1) | in);
}
static inline Byte shift_right(Cpu *m, Byte d, bool rotate) {
    Byte in = rotate && (m->p & Carry);
    flag(m, Carry, d & 1);
    return nz(m, (d >> 1) | (in << 7));
}
static inline Byte modify(Cpu *m, Word address) {
    Byte old = read8(m, address);
    write8(m, address, old);
    return old;
}
static inline enum Exit leave(Cpu *m, Word target, enum Exit kind) {
    m->pc = target;
    return kind;
}
static inline enum Exit branch(Cpu *m, Word next, Word target) {
    read8(m, next);
    Word tentative = same_page(next, target);
    if (tentative != target) {
        /* A backward branch borrows from the high byte at the next fetch.
         * Recover the displacement sign even when the 16-bit PC wraps. */
        bool backwards = (Byte)(target - next) & 0x80;
        dummy_read(m, tentative, backwards ? tentative : target);
    }
    return leave(m, target, Taken);
}
enum { kf_ppuCtrlShadow_0010 = 0x0010 };
enum { kf_ppuMaskShadow_0011 = 0x0011 };
enum { kf_scrollX_0012 = 0x0012 };
enum { kf_scrollY_0013 = 0x0013 };
enum { kf_joypads_0014 = 0x0014 };
enum { kf_rngState_0018 = 0x0018 };
enum { kf_timerTick_0020 = 0x0020 };
enum { kf_timersFast_0021 = 0x0021 };
enum { kf_actionLockTimer_0023 = 0x0023 };
enum { kf_walkCarryTimer_0024 = 0x0024 };
enum { kf_boss4CastTimer_0025 = 0x0025 };
enum { kf_scrollTimer_002A = 0x002A };
enum { kf_objActTimer_002B = 0x002B };
enum { kf_bossHitWindow_0032 = 0x0032 };
enum { kf_spawnGapTimer_0033 = 0x0033 };
enum { kf_timersSlow_0035 = 0x0035 };
enum { kf_modeWaitTimer_0036 = 0x0036 };
enum { kf_floorStartTimer_0037 = 0x0037 };
enum { kf_sceneTimer_0038 = 0x0038 };
enum { kf_scrollActiveTimer_003B = 0x003B };
enum { kf_bossWaitTimer_003C = 0x003C };
enum { kf_floor2DropTimer_003D = 0x003D };
enum { kf_bossHealTimer_003E = 0x003E };
enum { kf_objSlowTimer_003F = 0x003F };
enum { kf_floorMarkerTimer_0047 = 0x0047 };
enum { kf_frameCounter_0049 = 0x0049 };
enum { kf_groupWait_004A = 0x004A };
enum { kf_sprLenA_004B = 0x004B };
enum { kf_sprLenB_004C = 0x004C };
enum { kf_sprLenC_004D = 0x004D };
enum { kf_oamIndex_004E = 0x004E };
enum { kf_modeStep_004F = 0x004F };
enum { kf_displayOn_0050 = 0x0050 };
enum { kf_gameMode_0051 = 0x0051 };
enum { kf_ppuJob_0052 = 0x0052 };
enum { kf_gameB_0053 = 0x0053 };
enum { kf_gameSelect_0054 = 0x0054 };
enum { kf_currentPlayer_0055 = 0x0055 };
enum { kf_defeatCount_0056 = 0x0056 };
enum { kf_playerFloor_0058 = 0x0058 };
enum { kf_floorEvent_005A = 0x005A };
enum { kf_lives_005C = 0x005C };
enum { kf_curDefeatCount_005E = 0x005E };
enum { kf_floor_005F = 0x005F };
enum { kf_floorClearStep_0060 = 0x0060 };
enum { kf_scrollNametable_0061 = 0x0061 };
enum { kf_playerEdgeXHi_0062 = 0x0062 };
enum { kf_ppuCtrlExtra_0063 = 0x0063 };
enum { kf_playerEdgeX_0064 = 0x0064 };
enum { kf_scrollPage_0065 = 0x0065 };
enum { kf_scrollMoved_0066 = 0x0066 };
enum { kf_playerWalk_0067 = 0x0067 };
enum { kf_playerPose_0068 = 0x0068 };
enum { kf_playerAction_0069 = 0x0069 };
enum { kf_playerInput_006A = 0x006A };
enum { kf_hardRules_006B = 0x006B };
enum { kf_timerMode_006C = 0x006C };
enum { kf_titleClearUnused_006D = 0x006D };
enum { kf_lastStep_006E = 0x006E };
enum { kf_scriptInitDone_006F = 0x006F };
enum { kf_hudToggle_0070 = 0x0070 };
enum { kf_floorBanner_0071 = 0x0071 };
enum { kf_lastWalk_0072 = 0x0072 };
enum { kf_spawnStepFine_0073 = 0x0073 };
enum { kf_spawnStep_0074 = 0x0074 };
enum { kf_spawnLeft_0075 = 0x0075 };
enum { kf_spawnDelaySet_0076 = 0x0076 };
enum { kf_spawnSides_0077 = 0x0077 };
enum { kf_floor2ObjCount_0078 = 0x0078 };
enum { kf_floorMarkerBlink_0079 = 0x0079 };
enum { kf_bossStep_007A = 0x007A };
enum { kf_bossPhase_007B = 0x007B };
enum { kf_bossAttacksLeft_007C = 0x007C };
enum { kf_boss4Trick_007D = 0x007D };
enum { kf_bossActive_007E = 0x007E };
enum { kf_boss5JumpStep_007F = 0x007F };
enum { kf_objState_0080 = 0x0080 };
enum { kf_objType_0087 = 0x0087 };
enum { kf_objX_008E = 0x008E };
enum { kf_objXHi_009F = 0x009F };
enum { kf_objY_00B0 = 0x00B0 };
enum { kf_objPose_00B7 = 0x00B7 };
enum { kf_difficulty_00BE = 0x00BE };
enum { kf_objFacing_00C0 = 0x00C0 };
enum { kf_objStep_00C7 = 0x00C7 };
enum { kf_objWorldX_00CE = 0x00CE };
enum { kf_objWorldXHi_00DF = 0x00DF };
enum { kf_musicSq2Pos_00F0 = 0x00F0 };
enum { kf_sq1SfxPlaying_00F1 = 0x00F1 };
enum { kf_sq2SfxPlaying_00F2 = 0x00F2 };
enum { kf_pausedSong_00F3 = 0x00F3 };
enum { kf_musicSq1Pos_00F4 = 0x00F4 };
enum { kf_musicPlaying_00F5 = 0x00F5 };
enum { kf_sq1SfxTimer_00F6 = 0x00F6 };
enum { kf_noteLenOffset_00F7 = 0x00F7 };
enum { kf_musicTriPos_00F8 = 0x00F8 };
enum { kf_musicData_00F9 = 0x00F9 };
enum { kf_musicQueue_00FB = 0x00FB };
enum { kf_noiseSfxQueue_00FC = 0x00FC };
enum { kf_dmcSfxQueue_00FD = 0x00FD };
enum { kf_sq2SfxQueue_00FE = 0x00FE };
enum { kf_sq1SfxQueue_00FF = 0x00FF };
enum { kf_oamBuffer_0200 = 0x0200 };
enum { kf_ppuBufLen_0300 = 0x0300 };
enum { kf_ppuBuffer_0301 = 0x0301 };
enum { kf_metaColumnX_035F = 0x035F };
enum { kf_paused_0366 = 0x0366 };
enum { kf_pauseDelay_0367 = 0x0367 };
enum { kf_timeOver_0368 = 0x0368 };
enum { kf_startHeld_0369 = 0x0369 };
enum { kf_lastUpButton_036A = 0x036A };
enum { kf_attackLatch_036B = 0x036B };
enum { kf_curSlot_036D = 0x036D };
enum { kf_lastPlayerPose_036E = 0x036E };
enum { kf_lastPlayerAction_036F = 0x036F };
enum { kf_floorGoesRight_0372 = 0x0372 };
enum { kf_grabbers_0373 = 0x0373 };
enum { kf_grabberSlots_0375 = 0x0375 };
enum { kf_grabTimer_0377 = 0x0377 };
enum { kf_shakeOffCount_0378 = 0x0378 };
enum { kf_attackKind_0379 = 0x0379 };
enum { kf_hitDamage_037A = 0x037A };
enum { kf_floorGoesRightCopy_037B = 0x037B };
enum { kf_liveEnemies_037C = 0x037C };
enum { kf_drawIndex_037D = 0x037D };
enum { kf_throwerTimer_037E = 0x037E };
enum { kf_throwerSides_0380 = 0x0380 };
enum { kf_throwsPerTurn_0381 = 0x0381 };
enum { kf_throwerTurnDelay_0382 = 0x0382 };
enum { kf_lowThrowChance_0383 = 0x0383 };
enum { kf_plaqueColumn_0384 = 0x0384 };
enum { kf_plaqueDrawn_0385 = 0x0385 };
enum { kf_multiHitCount_0386 = 0x0386 };
enum { kf_spawnSlot_0387 = 0x0387 };
enum { kf_playerLost_0388 = 0x0388 };
enum { kf_walkPoseTime_038A = 0x038A };
enum { kf_walkSpeedFrac_038B = 0x038B };
enum { kf_boss5Alert_038C = 0x038C };
enum { kf_playerKnockedOut_038D = 0x038D };
enum { kf_playerFrameChanged_038F = 0x038F };
enum { kf_floorTime_0390 = 0x0390 };
enum { kf_hopUnused_0394 = 0x0394 };
enum { kf_boss4PieceX_0398 = 0x0398 };
enum { kf_boss4PieceY_0399 = 0x0399 };
enum { kf_bossHitAgain_039A = 0x039A };
enum { kf_boss4DoubleOn_039B = 0x039B };
enum { kf_boss4DoubleSlot_039C = 0x039C };
enum { kf_boss4InRange_039D = 0x039D };
enum { kf_boss4DoubleCastStep_039E = 0x039E };
enum { kf_boss4DoubleDist_039F = 0x039F };
enum { kf_endingStep_03A0 = 0x03A0 };
enum { kf_endingAnim_03A1 = 0x03A1 };
enum { kf_popupTimer_03A2 = 0x03A2 };
enum { kf_throwerDelay_03AA = 0x03AA };
enum { kf_timerFrac_03AB = 0x03AB };
enum { kf_shakeLastInput_03AC = 0x03AC };
enum { kf_knifeFracX_03AD = 0x03AD };
enum { kf_killCount_03B1 = 0x03B1 };
enum { kf_bigHealthBonus_03B2 = 0x03B2 };
enum { kf_drawOrder_03C2 = 0x03C2 };
enum { kf_sparkAttr_03C9 = 0x03C9 };
enum { kf_demoInputIndex_03CD = 0x03CD };
enum { kf_floor4EventsOn_03CF = 0x03CF };
enum { kf_knifeY_03D0 = 0x03D0 };
enum { kf_knifeX_03D4 = 0x03D4 };
enum { kf_sparkState_03D8 = 0x03D8 };
enum { kf_sparkY_03DC = 0x03DC };
enum { kf_sparkX_03E0 = 0x03E0 };
enum { kf_throwerHold_03E4 = 0x03E4 };
enum { kf_knifeThrowStep_03E8 = 0x03E8 };
enum { kf_knifeState_03EC = 0x03EC };
enum { kf_knifeThrowCount_03F0 = 0x03F0 };
enum { kf_throwerTurnedBack_03F4 = 0x03F4 };
enum { kf_boomerangState_03F8 = 0x03F8 };
enum { kf_boomerangFracX_03FA = 0x03FA };
enum { kf_burstWobble_03FC = 0x03FC };
enum { kf_boomerangX_0400 = 0x0400 };
enum { kf_boomerangXHi_0402 = 0x0402 };
enum { kf_boomerangY_0404 = 0x0404 };
enum { kf_boomerangKind_0406 = 0x0406 };
enum { kf_boomerangSpeed_0408 = 0x0408 };
enum { kf_boomerangFrame_040A = 0x040A };
enum { kf_boomerangArcStep_040C = 0x040C };
enum { kf_boomerangLive_040E = 0x040E };
enum { kf_hopState_0410 = 0x0410 };
enum { kf_hopStep_0414 = 0x0414 };
enum { kf_hopStartY_0418 = 0x0418 };
enum { kf_hopRise_041C = 0x041C };
enum { kf_bossAttackWait_0420 = 0x0420 };
enum { kf_fragmentY_0421 = 0x0421 };
enum { kf_fragmentSpeedX_0424 = 0x0424 };
enum { kf_fragmentSpeedY_0427 = 0x0427 };
enum { kf_fragmentFracX_042A = 0x042A };
enum { kf_fragmentFracY_042D = 0x042D };
enum { kf_fragmentActive_0430 = 0x0430 };
enum { kf_knifeAttr_0433 = 0x0433 };
enum { kf_effectTile_0437 = 0x0437 };
enum { kf_effectTimer_043A = 0x043A };
enum { kf_effectY_043D = 0x043D };
enum { kf_flyerPointWait_0440 = 0x0440 };
enum { kf_flyerMode_0444 = 0x0444 };
enum { kf_flyerWaveDir_044A = 0x044A };
enum { kf_flyerPointY_0450 = 0x0450 };
enum { kf_flyerPattern_0454 = 0x0454 };
enum { kf_flyerDiveStep_045A = 0x045A };
enum { kf_flyerDiveDir_0460 = 0x0460 };
enum { kf_flyerWavePhase_0466 = 0x0466 };
enum { kf_flyerWaveFrac_046C = 0x046C };
enum { kf_flyerState_0472 = 0x0472 };
enum { kf_objSubStep_0478 = 0x0478 };
enum { kf_objSubY_0480 = 0x0480 };
enum { kf_objFallStep_0486 = 0x0486 };
enum { kf_hurryOn_048E = 0x048E };
enum { kf_bossDmcSfx_048F = 0x048F };
enum { kf_objWasHit_0490 = 0x0490 };
enum { kf_playerHit_0496 = 0x0496 };
enum { kf_objSubX_0498 = 0x0498 };
enum { kf_objHealth_04A0 = 0x04A0 };
enum { kf_bossHealth_04A5 = 0x04A5 };
enum { kf_playerHealth_04A6 = 0x04A6 };
enum { kf_objHitFacing_04A8 = 0x04A8 };
enum { kf_objHitPlayer_04B0 = 0x04B0 };
enum { kf_hitThisFrame_04B5 = 0x04B5 };
enum { kf_attackLanded_04B6 = 0x04B6 };
enum { kf_objMode_04B8 = 0x04B8 };
enum { kf_popupPoints_04C0 = 0x04C0 };
enum { kf_popupX_04C7 = 0x04C7 };
enum { kf_popupY_04CE = 0x04CE };
enum { kf_objPointsStep_04D5 = 0x04D5 };
enum { kf_objDistance_04DC = 0x04DC };
enum { kf_objDistanceHi_04E3 = 0x04E3 };
enum { kf_objLeftOfPlayer_04EA = 0x04EA };
enum { kf_missileTargetX_04F6 = 0x04F6 };
enum { kf_missileTargetXHi_04FB = 0x04FB };
enum { kf_scoreP1_0500 = 0x0500 };
enum { kf_scoreP2_0507 = 0x0507 };
enum { kf_topScores_0510 = 0x0510 };
enum { kf_warmBootSig_051E = 0x051E };
enum { kf_scoreAdd_0520 = 0x0520 };
enum { kf_scoreCarryDummy_0527 = 0x0527 };
enum { kf_scorePpuHi_0528 = 0x0528 };
enum { kf_scorePpuLo_0529 = 0x0529 };
enum { kf_topScorePpuHi_052A = 0x052A };
enum { kf_topScorePpuLo_052B = 0x052B };
enum { kf_extraLifeGiven_052D = 0x052D };
enum { kf_oamFillByte_052F = 0x052F };
enum { kf_score_0530 = 0x0530 };
enum { kf_demoMode_0537 = 0x0537 };
enum { kf_gameStartedUnused_0538 = 0x0538 };
enum { kf_demoInputTime_0539 = 0x0539 };
enum { kf_modeFlag_053B = 0x053B };
enum { kf_startMusicPlayed_053C = 0x053C };
enum { kf_sprListA_0600 = 0x0600 };
enum { kf_sprListB_06D0 = 0x06D0 };
enum { kf_sprListC_0730 = 0x0730 };
enum { kf_sq2NoteLen_07C0 = 0x07C0 };
enum { kf_sq2NoteTimer_07C2 = 0x07C2 };
enum { kf_sq1EnvStep_07C3 = 0x07C3 };
enum { kf_sq1NoteTimer_07C6 = 0x07C6 };
enum { kf_triNoteLen_07C8 = 0x07C8 };
enum { kf_triNoteTimer_07CA = 0x07CA };
enum { kf_noiseSfxPlaying_07D8 = 0x07D8 };
enum { kf_dmcSfxPlaying_07D9 = 0x07D9 };
enum { kf_dmcSfxTimer_07DA = 0x07DA };
enum { kf_musicNoisePos_07DC = 0x07DC };
enum { kf_noiseNoteTimer_07DD = 0x07DD };
enum { kf_sq2EnvStep_07DF = 0x07DF };
enum { kf_sq2SfxTimer_07E3 = 0x07E3 };
enum { kf_bgmPart_07E8 = 0x07E8 };
enum { kf_noiseSfxTimer_07E9 = 0x07E9 };
enum { kf_dmcSfxStep_07EB = 0x07EB };
enum { kf_GameModeHandlers_8000 = 0x8000 };
enum { kf_ModeScripts_800E = 0x800E };
enum { kf_TitleScript_801C = 0x801C };
enum { kf_FloorStartScript_8024 = 0x8024 };
enum { kf_SylviaScript_8044 = 0x8044 };
enum { kf_EndingScript_804E = 0x804E };
enum { kf_PpuJobLo_8056 = 0x8056 };
enum { kf_PpuJobHi_80A5 = 0x80A5 };
enum { kf_TitleCursorY_80F4 = 0x80F4 };
enum { kf_FloorEventHandlers_80F8 = 0x80F8 };
enum { kf_Floor4FlyerX_8102 = 0x8102 };
enum { kf_Floor4FlyerXHi_8106 = 0x8106 };
enum { kf_Floor4FlyerY_810A = 0x810A };
enum { kf_Sprite0Init_810E = 0x810E };
enum { kf_FloorSpawnStep_8112 = 0x8112 };
enum { kf_FloorStartPage_8114 = 0x8114 };
enum { kf_BossStartXHi_8117 = 0x8117 };
enum { kf_BossStartX_8119 = 0x8119 };
enum { kf_PlaqueColumn_811B = 0x811B };
enum { kf_PlayerStartX_811D = 0x811D };
enum { kf_WalkInInput_811F = 0x811F };
enum { kf_BannerPlayerFloor_8121 = 0x8121 };
enum { kf_ThrowerSpawnDelay_812A = 0x812A };
enum { kf_FloorClearSteps_813E = 0x813E };
enum { kf_SylviaSprite0_8152 = 0x8152 };
enum { kf_BannerTemplate_8156 = 0x8156 };
enum { kf_GameOverText_8163 = 0x8163 };
enum { kf_DemoInputs_8184 = 0x8184 };
enum { kf_DemoInputTimes_81EE = 0x81EE };
enum { kf_Reset_8258 = 0x8258 };
enum { kf_Nmi_82D6 = 0x82D6 };
enum { kf_RunGameMode_8392 = 0x8392 };
enum { kf_InitPpu_83E3 = 0x83E3 };
enum { kf_ScriptPalette_83EC = 0x83EC };
enum { kf_ScriptPaletteRts_841A = 0x841A };
enum { kf_TitleSprites_841B = 0x841B };
enum { kf_TitleInit_8427 = 0x8427 };
enum { kf_PutTitleCursor_844E = 0x844E };
enum { kf_TitleHandler_8466 = 0x8466 };
enum { kf_InitRun_84CF = 0x84CF };
enum { kf_ClearGameRam_84F0 = 0x84F0 };
enum { kf_LoadPlayerState_8522 = 0x8522 };
enum { kf_ScriptNop_8552 = 0x8552 };
enum { kf_ScriptFloorAttrs_8553 = 0x8553 };
enum { kf_SetupFloor_8563 = 0x8563 };
enum { kf_SetNormalFloorEvents_860E = 0x860E };
enum { kf_SetFloorEvent_8610 = 0x8610 };
enum { kf_PutHud_861C = 0x861C };
enum { kf_LoadScoreP1_866F = 0x866F };
enum { kf_LoadScoresP1First_867E = 0x867E };
enum { kf_LoadScoreP2_8681 = 0x8681 };
enum { kf_PutScoreAt_868E = 0x868E };
enum { kf_ScriptFloorText_8699 = 0x8699 };
enum { kf_ScriptFloorRows_86A3 = 0x86A3 };
enum { kf_SetPpuJob_86A5 = 0x86A5 };
enum { kf_ScriptFloorBanner_86A8 = 0x86A8 };
enum { kf_ScriptEnd_8718 = 0x8718 };
enum { kf_FloorStartHandler_8723 = 0x8723 };
enum { kf_PlayHandler_8786 = 0x8786 };
enum { kf_GoFloorStart_88B7 = 0x88B7 };
enum { kf_SetGameMode_88B9 = 0x88B9 };
enum { kf_RestartModeScript_88BF = 0x88BF };
enum { kf_RestartModeScriptRts_88CD = 0x88CD };
enum { kf_CheckPause_88CE = 0x88CE };
enum { kf_CheckPauseRts_8913 = 0x8913 };
enum { kf_GameOverHandler_8914 = 0x8914 };
enum { kf_BackToTitle_894F = 0x894F };
enum { kf_ScriptPaletteAll_8957 = 0x8957 };
enum { kf_SylviaSceneInit_895C = 0x895C };
enum { kf_SylviaHandler_897A = 0x897A };
enum { kf_PutSylviaSprites_89B4 = 0x89B4 };
enum { kf_PutSylviaSpritesRts_89C5 = 0x89C5 };
enum { kf_SylviaSceneAnimate_89C6 = 0x89C6 };
enum { kf_BuildOam_8A03 = 0x8A03 };
enum { kf_CopySprListA_8A2E = 0x8A2E };
enum { kf_CopySprListB_8A4D = 0x8A4D };
enum { kf_CopySprListC_8A6C = 0x8A6C };
enum { kf_FloorClearHandler_8AA7 = 0x8AA7 };
enum { kf_RunFloorClearStep_8AD6 = 0x8AD6 };
enum { kf_FloorClearWait_8AE8 = 0x8AE8 };
enum { kf_FloorClearStairs_8B43 = 0x8B43 };
enum { kf_FloorClearScroll_8B4D = 0x8B4D };
enum { kf_NextFloorClearStep_8B80 = 0x8B80 };
enum { kf_FloorClearStepRts_8B87 = 0x8B87 };
enum { kf_FloorClearClimb_8B88 = 0x8B88 };
enum { kf_StartFloorClearMusic_8BD4 = 0x8BD4 };
enum { kf_ClimbStairsStep_8BE6 = 0x8BE6 };
enum { kf_FloorClearTally_8BF5 = 0x8BF5 };
enum { kf_FloorClearTallyRts_8C1B = 0x8C1B };
enum { kf_FloorClearTimeBonus_8C1C = 0x8C1C };
enum { kf_FloorClearNext_8C3C = 0x8C3C };
enum { kf_FloorClearFloor5_8C6B = 0x8C6B };
enum { kf_EndingSprites_8C8A = 0x8C8A };
enum { kf_EndingSpritesA_8C8E = 0x8C8E };
enum { kf_EndingBlinkOffset_8CA2 = 0x8CA2 };
enum { kf_EndingSpriteY_8CA7 = 0x8CA7 };
enum { kf_EndingSpriteX_8CB4 = 0x8CB4 };
enum { kf_EndingHandler_8CC1 = 0x8CC1 };
enum { kf_PutEndingSpritePair_8D8C = 0x8D8C };
enum { kf_PutEndingSprite_8D8F = 0x8D8F };
enum { kf_EndingInit_8D94 = 0x8D94 };
enum { kf_ScriptCongratulations_8DCF = 0x8DCF };
enum { kf_SetPpuJob2_8DD9 = 0x8DD9 };
enum { kf_ScriptFloorMarker_8DDC = 0x8DDC };
enum { kf_ReadDemoInput_8DE5 = 0x8DE5 };
enum { kf_ResetScroll_8E0D = 0x8E0D };
enum { kf_WritePpuCtrlAndShadow_8E1C = 0x8E1C };
enum { kf_WaitSprite0Hit_8E22 = 0x8E22 };
enum { kf_SetGameScroll_8E85 = 0x8E85 };
enum { kf_SetEdgeScroll_8E9B = 0x8E9B };
enum { kf_SetPpuCtrlNametable_8EAF = 0x8EAF };
enum { kf_DelayLoop_8EBD = 0x8EBD };
enum { kf_DrawMetasprite_8EC6 = 0x8EC6 };
enum { kf_ClearNametables_8F54 = 0x8F54 };
enum { kf_ClearNametable_8F63 = 0x8F63 };
enum { kf_DisplayOff_8FA0 = 0x8FA0 };
enum { kf_HideAllSprites_8FA6 = 0x8FA6 };
enum { kf_InitPpuCtrlScroll_8FB1 = 0x8FB1 };
enum { kf_ReadJoypads_8FC5 = 0x8FC5 };
enum { kf_ReadJoypad_8FD9 = 0x8FD9 };
enum { kf_PpuStrings_9032 = 0x9032 };
enum { kf_PlayerFrame01_9053 = 0x9053 };
enum { kf_PlayerFrame02_9074 = 0x9074 };
enum { kf_PlayerFrame03_9090 = 0x9090 };
enum { kf_PlayerFrame04_90AC = 0x90AC };
enum { kf_PlayerFrame05_90D1 = 0x90D1 };
enum { kf_PlayerFrame06_90F6 = 0x90F6 };
enum { kf_PlayerFrame07_9117 = 0x9117 };
enum { kf_PlayerFrame08_9138 = 0x9138 };
enum { kf_PlayerFrame09_9158 = 0x9158 };
enum { kf_PlayerFrame0A_9178 = 0x9178 };
enum { kf_PlayerFrame0B_9194 = 0x9194 };
enum { kf_PlayerFrame0C_91B0 = 0x91B0 };
enum { kf_PlayerFrame0D_91D2 = 0x91D2 };
enum { kf_PlayerFrame0E_91F4 = 0x91F4 };
enum { kf_PlayerFrame0F_920F = 0x920F };
enum { kf_PlayerFrame10_922A = 0x922A };
enum { kf_PlayerFrame11_9245 = 0x9245 };
enum { kf_PlayerFrame12_9260 = 0x9260 };
enum { kf_PlayerFrame13_9279 = 0x9279 };
enum { kf_PlayerFrame14_9292 = 0x9292 };
enum { kf_PlayerFrame15_92B7 = 0x92B7 };
enum { kf_PlayerFrame16_92DC = 0x92DC };
enum { kf_PlayerFrame17_92FD = 0x92FD };
enum { kf_PlayerFrame18_931E = 0x931E };
enum { kf_PlayerFrame19_9343 = 0x9343 };
enum { kf_PlayerFrame1A_9368 = 0x9368 };
enum { kf_PlayerFrame1B_9389 = 0x9389 };
enum { kf_PlayerFrame1C_93AA = 0x93AA };
enum { kf_PlayerFrame1D_93CF = 0x93CF };
enum { kf_PlayerFrame1E_93F4 = 0x93F4 };
enum { kf_PlayerFrame1F_9416 = 0x9416 };
enum { kf_PlayerFrame20_9438 = 0x9438 };
enum { kf_PlayerFrame21_9456 = 0x9456 };
enum { kf_PlayerFrame22_9474 = 0x9474 };
enum { kf_PlayerFrame23_9494 = 0x9494 };
enum { kf_PlayerFrame24_94B4 = 0x94B4 };
enum { kf_PlayerFrame25_94D3 = 0x94D3 };
enum { kf_PlayerFrame26_94F2 = 0x94F2 };
enum { kf_PlayerFrame27_9519 = 0x9519 };
enum { kf_PlayerFrame28_9540 = 0x9540 };
enum { kf_PlayerFrame29_955F = 0x955F };
enum { kf_JobErasePlayer_957E = 0x957E };
enum { kf_JobTitleAttrs_95A3 = 0x95A3 };
enum { kf_JobFloorAttrs_9703 = 0x9703 };
enum { kf_JobFloorScenery_97C1 = 0x97C1 };
enum { kf_JobFloorScenery1_9839 = 0x9839 };
enum { kf_JobFloorScenery2_98A2 = 0x98A2 };
enum { kf_JobStairs_990B = 0x990B };
enum { kf_JobStairs1_9940 = 0x9940 };
enum { kf_JobFloorRows_9975 = 0x9975 };
enum { kf_JobSylviaAttrs_99F4 = 0x99F4 };
enum { kf_JobHelpMe_9A28 = 0x9A28 };
enum { kf_JobSylvia_9A3C = 0x9A3C };
enum { kf_JobHelpMeClear_9A46 = 0x9A46 };
enum { kf_JobCongratulations_9A4F = 0x9A4F };
enum { kf_JobEndingText_9A93 = 0x9A93 };
enum { kf_JobTimeOver_9AC4 = 0x9AC4 };
enum { kf_JobPlayerFloor_9ADB = 0x9ADB };
enum { kf_JobReady_9AF1 = 0x9AF1 };
enum { kf_JobClearText_9AFC = 0x9AFC };
enum { kf_PlayerFrameSets_9B09 = 0x9B09 };
enum { kf_PlayerFramesNormal_9B0F = 0x9B0F };
enum { kf_PlayerFramesKick_9B19 = 0x9B19 };
enum { kf_PlayerFramesPunch_9B1F = 0x9B1F };
enum { kf_PlayerFramesStand_9B25 = 0x9B25 };
enum { kf_PlayerFramesStandPunch_9B29 = 0x9B29 };
enum { kf_PlayerFramesStandKick_9B2F = 0x9B2F };
enum { kf_PlayerFramesCrouchKick_9B35 = 0x9B35 };
enum { kf_PlayerFramesCrouch_9B3B = 0x9B3B };
enum { kf_PlayerFramesJump_9B41 = 0x9B41 };
enum { kf_PlayerFramesJumpKick_9B4D = 0x9B4D };
enum { kf_PlayerFramesJumpPunch_9B4F = 0x9B4F };
enum { kf_PlayerFramesHit_9B59 = 0x9B59 };
enum { kf_BitMasks_9B5D = 0x9B5D };
enum { kf_BitMask02_9B5E = 0x9B5E };
enum { kf_BitMask04_9B5F = 0x9B5F };
enum { kf_PlayerActionHandlers_9B61 = 0x9B61 };
enum { kf_PlayerRestPose_9B6B = 0x9B6B };
enum { kf_ScrollStopPageL_9B6E = 0x9B6E };
enum { kf_ScrollStopXL_9B71 = 0x9B71 };
enum { kf_ScrollStopPageR_9B74 = 0x9B74 };
enum { kf_ScrollStopXR_9B77 = 0x9B77 };
enum { kf_PlayerEdgeLimit_9B7A = 0x9B7A };
enum { kf_ScrollStep_9B7D = 0x9B7D };
enum { kf_JumpStepTime_9B82 = 0x9B82 };
enum { kf_AttackPoseTime_9B8E = 0x9B8E };
enum { kf_GrabDrainTime_9B93 = 0x9B93 };
enum { kf_JumpY_9B9C = 0x9B9C };
enum { kf_EnemyStopDist_9BA7 = 0x9BA7 };
enum { kf_ObjectHandlers_9BAE = 0x9BAE };
enum { kf_ObjectAnimSets_9BD2 = 0x9BD2 };
enum { kf_AnimSetGripper_9BF8 = 0x9BF8 };
enum { kf_AnimSetSmallEnemy_9C0C = 0x9C0C };
enum { kf_AnimSetKnifeThrower_9C26 = 0x9C26 };
enum { kf_AnimSetBoss1_9C36 = 0x9C36 };
enum { kf_AnimSetBoss2_9C4C = 0x9C4C };
enum { kf_AnimSetBoss3_9C5A = 0x9C5A };
enum { kf_AnimSetBoss4_9C70 = 0x9C70 };
enum { kf_AnimSetBoss5_9C80 = 0x9C80 };
enum { kf_AnimSetBoss4Double_9CAE = 0x9CAE };
enum { kf_AnimSetPlayer_9CB8 = 0x9CB8 };
enum { kf_AnimSetFlyer_9CC4 = 0x9CC4 };
enum { kf_AnimSetDragonBall_9CC6 = 0x9CC6 };
enum { kf_AnimSetDragon_9CC8 = 0x9CC8 };
enum { kf_AnimSetPot_9CCA = 0x9CCA };
enum { kf_AnimSetSnake_9CCC = 0x9CCC };
enum { kf_AnimSetBoss4Missile_9CD0 = 0x9CD0 };
enum { kf_AnimSetSylvia_9CD4 = 0x9CD4 };
enum { kf_MetaBoss1_0_9CD8 = 0x9CD8 };
enum { kf_MetaBoss1_1_9CE9 = 0x9CE9 };
enum { kf_MetaBoss1_2_9CFA = 0x9CFA };
enum { kf_MetaBoss1_3_9D0F = 0x9D0F };
enum { kf_MetaBoss1_6_9D26 = 0x9D26 };
enum { kf_MetaBoss1_7_9D3D = 0x9D3D };
enum { kf_MetaBoss2_0_9D55 = 0x9D55 };
enum { kf_MetaBoss2_1_9D67 = 0x9D67 };
enum { kf_MetaBoss2_4_9D79 = 0x9D79 };
enum { kf_MetaBoss3_0_9D8D = 0x9D8D };
enum { kf_MetaBoss3_1_9D9F = 0x9D9F };
enum { kf_MetaBoss3_2_9DB1 = 0x9DB1 };
enum { kf_MetaBoss3_3_9DC3 = 0x9DC3 };
enum { kf_MetaBoss3_6_9DDB = 0x9DDB };
enum { kf_MetaBoss3_7_9DEC = 0x9DEC };
enum { kf_MetaBoss3_10_9E04 = 0x9E04 };
enum { kf_MetaBoss4_0_9E19 = 0x9E19 };
enum { kf_MetaBoss4_1_9E29 = 0x9E29 };
enum { kf_MetaBoss4_2_9E3A = 0x9E3A };
enum { kf_MetaBoss4_3_9E4B = 0x9E4B };
enum { kf_MetaBoss4_4_9E5D = 0x9E5D };
enum { kf_MetaBoss4_5_9E70 = 0x9E70 };
enum { kf_MetaBoss4_6_9E7D = 0x9E7D };
enum { kf_MetaBoss5_0_9E8A = 0x9E8A };
enum { kf_MetaBoss5_1_9E9B = 0x9E9B };
enum { kf_MetaBoss5_2_9EAC = 0x9EAC };
enum { kf_MetaBoss5_3_9EC0 = 0x9EC0 };
enum { kf_MetaBoss5_4_9ED4 = 0x9ED4 };
enum { kf_MetaBoss5_6_9EE5 = 0x9EE5 };
enum { kf_MetaBoss5_7_9EF5 = 0x9EF5 };
enum { kf_MetaBoss5_5_9F0A = 0x9F0A };
enum { kf_MetaBoss5_11_9F1B = 0x9F1B };
enum { kf_MetaBoss5_13_9F2F = 0x9F2F };
enum { kf_MetaBoss5_15_9F3E = 0x9F3E };
enum { kf_MetaBoss5_14_9F54 = 0x9F54 };
enum { kf_MetaBoss5_17_9F63 = 0x9F63 };
enum { kf_MetaBoss5_19_9F74 = 0x9F74 };
enum { kf_MetaBoss5_21_9F87 = 0x9F87 };
enum { kf_MetaPlayer_2_9F97 = 0x9F97 };
enum { kf_MetaPlayer_5_9FA7 = 0x9FA7 };
enum { kf_MetaSylvia_0_9FB7 = 0x9FB7 };
enum { kf_MetaSylvia_1_9FC6 = 0x9FC6 };
enum { kf_GripperPoseTiles_9FD0 = 0x9FD0 };
enum { kf_GripperTiles_9FD9 = 0x9FD9 };
enum { kf_MetaSmallEnemy_0_A03D = 0xA03D };
enum { kf_MetaSmallEnemy_1_A049 = 0xA049 };
enum { kf_MetaSmallEnemy_4_A051 = 0xA051 };
enum { kf_MetaSmallEnemy_9_A05C = 0xA05C };
enum { kf_MetaSmallEnemy_10_A067 = 0xA067 };
enum { kf_MetaSmallEnemy_11_A072 = 0xA072 };
enum { kf_MetaSmallEnemy_12_A07D = 0xA07D };
enum { kf_MetaKnifeThrower_0_A089 = 0xA089 };
enum { kf_MetaKnifeThrower_1_A09A = 0xA09A };
enum { kf_MetaKnifeThrower_3_A0AB = 0xA0AB };
enum { kf_MetaKnifeThrower_4_A0BD = 0xA0BD };
enum { kf_MetaKnifeThrower_5_A0D0 = 0xA0D0 };
enum { kf_MetaKnifeThrower_6_A0E4 = 0xA0E4 };
enum { kf_MetaKnifeThrower_7_A0F7 = 0xA0F7 };
enum { kf_MetaBoss5_22_A108 = 0xA108 };
enum { kf_MetaBoss4_7_A119 = 0xA119 };
enum { kf_ObjDownPose_A126 = 0xA126 };
enum { kf_ObjSprAttr_A130 = 0xA130 };
enum { kf_GrabOffsetX_A143 = 0xA143 };
enum { kf_GripperGrabDX_A14B = 0xA14B };
enum { kf_GripperGrabDX2_A14D = 0xA14D };
enum { kf_ObjSprOffsetX_A14F = 0xA14F };
enum { kf_FlyerStateHandlers_A162 = 0xA162 };
enum { kf_EnemyAltChance_A170 = 0xA170 };
enum { kf_Floor2ObjDelay_A180 = 0xA180 };
enum { kf_Floor2ObjTypes_A184 = 0xA184 };
enum { kf_Floor2DropXRight_A199 = 0xA199 };
enum { kf_Floor2DropXLeft_A1A1 = 0xA1A1 };
enum { kf_Floor2DropXWalk_A1A9 = 0xA1A9 };
enum { kf_FlyerDiveLimit_A1B9 = 0xA1B9 };
enum { kf_FlyerSpeed_A1BC = 0xA1BC };
enum { kf_FlyerWaveA_A1C3 = 0xA1C3 };
enum { kf_FlyerWaveB_A1CA = 0xA1CA };
enum { kf_DragonStepCount_A1D1 = 0xA1D1 };
enum { kf_MetaFlyerDragonBallAndDragon_A1D8 = 0xA1D8 };
enum { kf_MetaPotAndSnake_A1EA = 0xA1EA };
enum { kf_MetaSnake_1_A1F4 = 0xA1F4 };
enum { kf_MetaMissile_0_A1FE = 0xA1FE };
enum { kf_MetaMissile_1_A204 = 0xA204 };
enum { kf_DragonBreathTiles_A20A = 0xA20A };
enum { kf_DragonBreathDXLeft_A212 = 0xA212 };
enum { kf_DragonBreathDXRight_A217 = 0xA217 };
enum { kf_DragonBreathTileL_A21C = 0xA21C };
enum { kf_DragonBreathTileR_A221 = 0xA221 };
enum { kf_DragonStepTime_A226 = 0xA226 };
enum { kf_SmokeColumns_A22D = 0xA22D };
enum { kf_SmokeTiles_A22E = 0xA22E };
enum { kf_SmokeRec2_A24F = 0xA24F };
enum { kf_SmokeY2_A256 = 0xA256 };
enum { kf_SmokeRec5_A25D = 0xA25D };
enum { kf_SmokeRec6_A264 = 0xA264 };
enum { kf_SmokeY5_A26A = 0xA26A };
enum { kf_SmokeY6_A271 = 0xA271 };
enum { kf_FragmentStepFrac_A277 = 0xA277 };
enum { kf_FragmentStep_A27E = 0xA27E };
enum { kf_MissileFallDY_A288 = 0xA288 };
enum { kf_FragmentVelA_A28B = 0xA28B };
enum { kf_FragmentVelB_A28E = 0xA28E };
enum { kf_SpawnOffsetX_A296 = 0xA296 };
enum { kf_SpawnRightEndPage_A298 = 0xA298 };
enum { kf_SpawnRightEndX_A29A = 0xA29A };
enum { kf_SpawnLeftStartPage_A29C = 0xA29C };
enum { kf_SpawnLeftStartX_A29E = 0xA29E };
enum { kf_GroupDelays_A2A0 = 0xA2A0 };
enum { kf_SpawnDelays_A2B4 = 0xA2B4 };
enum { kf_SpawnSides_A2D4 = 0xA2D4 };
enum { kf_SpawnTablesLo_A2EC = 0xA2EC };
enum { kf_SpawnTablesHi_A2F1 = 0xA2F1 };
enum { kf_SpawnFloor1_A2F6 = 0xA2F6 };
enum { kf_SpawnFloor2_A340 = 0xA340 };
enum { kf_SpawnFloor3_A38A = 0xA38A };
enum { kf_SpawnFloor4_A3D4 = 0xA3D4 };
enum { kf_SpawnFloor5_A41E = 0xA41E };
enum { kf_PlaqueNumeralTop_A468 = 0xA468 };
enum { kf_PlaqueNumeralBottom_A469 = 0xA469 };
enum { kf_PlaqueSidesTop_A476 = 0xA476 };
enum { kf_PlaqueSidesBottom_A47C = 0xA47C };
enum { kf_UpdatePlayer_A482 = 0xA482 };
enum { kf_CheckPlayerJump_A4E6 = 0xA4E6 };
enum { kf_SetPlayerPoseSec_A515 = 0xA515 };
enum { kf_CheckJumpAction_A519 = 0xA519 };
enum { kf_ReturnClc_A542 = 0xA542 };
enum { kf_PlayerFaceInput_A544 = 0xA544 };
enum { kf_CheckPlayerAttack_A568 = 0xA568 };
enum { kf_CheckAttackButtons_A56A = 0xA56A };
enum { kf_ShakeOffGrabbers_A5C0 = 0xA5C0 };
enum { kf_SetPlayerFacing_A655 = 0xA655 };
enum { kf_UpdateFloorScroll_A696 = 0xA696 };
enum { kf_CheckFloorEnd_A797 = 0xA797 };
enum { kf_ScrollFloor_A7BE = 0xA7BE };
enum { kf_ScrollCheckBossArea_A7D9 = 0xA7D9 };
enum { kf_MovePlayerEdge_A7F5 = 0xA7F5 };
enum { kf_AddScrollStep_A805 = 0xA805 };
enum { kf_MovePlayerEdgeDone_A825 = 0xA825 };
enum { kf_UpdatePlayerAction_A826 = 0xA826 };
enum { kf_PlayerStand_A86D = 0xA86D };
enum { kf_EndPlayerAttack_A884 = 0xA884 };
enum { kf_ClearPlayerActionBits_A886 = 0xA886 };
enum { kf_SetActionTimer_A891 = 0xA891 };
enum { kf_PlayerStandWalk_A894 = 0xA894 };
enum { kf_EndPlayerAttackDone_A8A8 = 0xA8A8 };
enum { kf_PlayerJump_A8A9 = 0xA8A9 };
enum { kf_StopPlayerWalk_A8D7 = 0xA8D7 };
enum { kf_PlayerJumpDone_A8DB = 0xA8DB };
enum { kf_PlayerHitRecover_A8DC = 0xA8DC };
enum { kf_PlayerHitRecoverDone_A8EA = 0xA8EA };
enum { kf_SetPlayerFrameJob_A8EB = 0xA8EB };
enum { kf_SetPlayerFrameJobDone_A935 = 0xA935 };
enum { kf_RunFloorEvents_A936 = 0xA936 };
enum { kf_UpdateBossAndSpawns_A93E = 0xA93E };
enum { kf_BossSpawnsDone_AB1F = 0xAB1F };
enum { kf_MarkSpawnBit_AB20 = 0xAB20 };
enum { kf_Floor2Events_AB3F = 0xAB3F };
enum { kf_PlayerObjHandler_AC29 = 0xAC29 };
enum { kf_Floor4Events_AC2A = 0xAC2A };
enum { kf_FindFreeEnemySlot_ACD4 = 0xACD4 };
enum { kf_FindFreeSlotDown_ACD6 = 0xACD6 };
enum { kf_FindFreeSlotDone_ACDE = 0xACDE };
enum { kf_UpdateObjects_ACDF = 0xACDF };
enum { kf_CallObjectHandler_ADDA = 0xADDA };
enum { kf_SmallEnemyHandler_ADEA = 0xADEA };
enum { kf_GripperHandler_ADFE = 0xADFE };
enum { kf_GripperOnScreen_AE01 = 0xAE01 };
enum { kf_GripperNoGrab_AE1D = 0xAE1D };
enum { kf_GripperGrab_AE1F = 0xAE1F };
enum { kf_GripperGrabbedSec_AE7B = 0xAE7B };
enum { kf_FlyerHandler_AE7D = 0xAE7D };
enum { kf_FlyerStateWait_AEA1 = 0xAEA1 };
enum { kf_FlyerPickMove_AEAB = 0xAEAB };
enum { kf_FlyerPickMode2_AEB1 = 0xAEB1 };
enum { kf_FlyerSetMode_AEB3 = 0xAEB3 };
enum { kf_FlyerHandlerDone_AED1 = 0xAED1 };
enum { kf_FlyerStateMove_AED2 = 0xAED2 };
enum { kf_MoveFlyer_AEDB = 0xAEDB };
enum { kf_FlyerStateInc_AFB3 = 0xAFB3 };
enum { kf_FlyerStateDec_AFC0 = 0xAFC0 };
enum { kf_FlyerCheckMode5_AFCB = 0xAFCB };
enum { kf_FlyerWalk_AFE1 = 0xAFE1 };
enum { kf_AddFlyerWave_AFEA = 0xAFEA };
enum { kf_FlyerStateHover_AFFE = 0xAFFE };
enum { kf_MissileBackHandler_B01A = 0xB01A };
enum { kf_AnimateFlip2_B049 = 0xB049 };
enum { kf_AnimateFlip2Done_B055 = 0xB055 };
enum { kf_BurstObjHandler_B056 = 0xB056 };
enum { kf_DragonHandler_B103 = 0xB103 };
enum { kf_DragonDone_B175 = 0xB175 };
enum { kf_DragonBallHandler_B176 = 0xB176 };
enum { kf_DragonBallOpen_B17D = 0xB17D };
enum { kf_PotHandler_B194 = 0xB194 };
enum { kf_ShowObject_B1A1 = 0xB1A1 };
enum { kf_FacePlayer_B1A7 = 0xB1A7 };
enum { kf_PotFall_B1AD = 0xB1AD };
enum { kf_HideObjectAtY_B1C7 = 0xB1C7 };
enum { kf_HideObject_B1C9 = 0xB1C9 };
enum { kf_HideObjectDone_B1CF = 0xB1CF };
enum { kf_BecomeSnake_B1D0 = 0xB1D0 };
enum { kf_SnakeHandler_B1D6 = 0xB1D6 };
enum { kf_AnimateWalker_B1E3 = 0xB1E3 };
enum { kf_WalkStepNormal_B204 = 0xB204 };
enum { kf_WalkStepFrac_B206 = 0xB206 };
enum { kf_WalkStep_B208 = 0xB208 };
enum { kf_AddObjWorldXY_B21F = 0xB21F };
enum { kf_AddObjWorldX_B220 = 0xB220 };
enum { kf_SinkObject_B231 = 0xB231 };
enum { kf_AddObjYFromY_B23F = 0xB23F };
enum { kf_FreeObject_B243 = 0xB243 };
enum { kf_DrawPlayerOnly_B2BA = 0xB2BA };
enum { kf_DrawObjects_B2C8 = 0xB2C8 };
enum { kf_DrawObjectLoop_B2CA = 0xB2CA };
enum { kf_DrawObjectAttr_B2F8 = 0xB2F8 };
enum { kf_DrawObjectExtra_B33D = 0xB33D };
enum { kf_DrawObjectNext_B34B = 0xB34B };
enum { kf_DrawSmallObject_B355 = 0xB355 };
enum { kf_DrawObjectSprites_B467 = 0xB467 };
enum { kf_DrawObjectState_B4BE = 0xB4BE };
enum { kf_DrawGripper_B62A = 0xB62A };
enum { kf_GripperDownEnd_B6CD = 0xB6CD };
enum { kf_GripperDownEndL_B6D0 = 0xB6D0 };
enum { kf_GripperDownSprites_B6D4 = 0xB6D4 };
enum { kf_DrawGripperDown_B714 = 0xB714 };
enum { kf_UpdateFragments_B789 = 0xB789 };
enum { kf_Boss4MissileHandler_B7FA = 0xB7FA };
enum { kf_FindDragon_B889 = 0xB889 };
enum { kf_UpdateEffects_B899 = 0xB899 };
enum { kf_SpawnEffect_B8CD = 0xB8CD };
enum { kf_DrawEffects_B8FD = 0xB8FD };
enum { kf_DrawFragments_B976 = 0xB976 };
enum { kf_SortSlotsByDistance_B9A4 = 0xB9A4 };
enum { kf_CalcPlayerDistances_B9D8 = 0xB9D8 };
enum { kf_CalcSideOfPlayer_BA0D = 0xBA0D };
enum { kf_DrawFloor4Sprites_BA3A = 0xBA3A };
enum { kf_DrawPagePlaque_BAA5 = 0xBAA5 };
enum { kf_SpawnSylvia_BB48 = 0xBB48 };
enum { kf_KnifeY_BB75 = 0xBB75 };
enum { kf_KnifeThrowDelay_BB77 = 0xBB77 };
enum { kf_KnifeLowChance_BB7B = 0xBB7B };
enum { kf_KnifeTurnDelay_BB80 = 0xBB80 };
enum { kf_KnifeSpeed_BB84 = 0xBB84 };
enum { kf_KnifeSpeedFrac_BB88 = 0xBB88 };
enum { kf_KnifeThrowsPerTurn_BB8C = 0xBB8C };
enum { kf_KnifeThrowPoses_BB90 = 0xBB90 };
enum { kf_PlayerBoxTopAct_BB94 = 0xBB94 };
enum { kf_PlayerBoxBottomAct_BB99 = 0xBB99 };
enum { kf_PlayerBoxTopJump_BB9E = 0xBB9E };
enum { kf_PlayerBoxBottomJump_BBA8 = 0xBBA8 };
enum { kf_PlayerBoxRight_BBB2 = 0xBBB2 };
enum { kf_SmallBoxTop_BBB4 = 0xBBB4 };
enum { kf_SmallBoxBottom_BBBC = 0xBBBC };
enum { kf_EnemyBoxTop_BBC4 = 0xBBC4 };
enum { kf_EnemyBoxBottom_BBD6 = 0xBBD6 };
enum { kf_EnemyBoxLeft_BBE8 = 0xBBE8 };
enum { kf_EnemyBoxRight_BBFA = 0xBBFA };
enum { kf_AttackBoxTop_BC0C = 0xBC0C };
enum { kf_AttackBoxBottom_BC12 = 0xBC12 };
enum { kf_AttackBoxReach_BC18 = 0xBC18 };
enum { kf_AttackBoxWidth_BC1E = 0xBC1E };
enum { kf_HitSparkY_BC24 = 0xBC24 };
enum { kf_EnemyDamage_BC34 = 0xBC34 };
enum { kf_HitDamageRow_BC58 = 0xBC58 };
enum { kf_HitDamage_BC6A = 0xBC6A };
enum { kf_PopupDX_BCA0 = 0xBCA0 };
enum { kf_BossBoxTop_BCA2 = 0xBCA2 };
enum { kf_BossBoxBottom_BCA4 = 0xBCA4 };
enum { kf_BossBoxLeft_BCA6 = 0xBCA6 };
enum { kf_BossBoxRight_BCA8 = 0xBCA8 };
enum { kf_FallSteps_BCAA = 0xBCAA };
enum { kf_PointsRowLo_BCCB = 0xBCCB };
enum { kf_PointsRowHi_BCDD = 0xBCDD };
enum { kf_PointsRows_BCEF = 0xBCEF };
enum { kf_ScoreIndex_BD2B = 0xBD2B };
enum { kf_ScoreEntries_BD45 = 0xBD45 };
enum { kf_EnemyAttackLeft_BD76 = 0xBD76 };
enum { kf_EnemyAttackRight_BD78 = 0xBD78 };
enum { kf_EnemyAttackBottom_BD7A = 0xBD7A };
enum { kf_EnemyAttackTop_BD7C = 0xBD7C };
enum { kf_HudSprites_BD7E = 0xBD7E };
enum { kf_FloorMarkerLo_BD8A = 0xBD8A };
enum { kf_FloorMarkerHi_BD8F = 0xBD8F };
enum { kf_FloorMarkerAddr_BD94 = 0xBD94 };
enum { kf_FloorMarkerTiles_BD9E = 0xBD9E };
enum { kf_Boss5BoxTop_BDA0 = 0xBDA0 };
enum { kf_Boss5BoxBottom_BDA4 = 0xBDA4 };
enum { kf_Boss5BoxLeft_BDA8 = 0xBDA8 };
enum { kf_Boss5BoxRight_BDAC = 0xBDAC };
enum { kf_BossHitDmc_BDB0 = 0xBDB0 };
enum { kf_HitPoseMap_BDB5 = 0xBDB5 };
enum { kf_KnifeThrowerMinX_BDC0 = 0xBDC0 };
enum { kf_KnifeThrowerMaxX_BDC2 = 0xBDC2 };
enum { kf_SetKnifeThrowParams_BDC4 = 0xBDC4 };
enum { kf_KnifeThrowerHandler_BDEB = 0xBDEB };
enum { kf_KnifeThrowerKeepRange_BF15 = 0xBF15 };
enum { kf_UpdateKnives_BFB2 = 0xBFB2 };
enum { kf_SpawnHitSpark_C01F = 0xC01F };
enum { kf_DrawKnives_C034 = 0xC034 };
enum { kf_MoveKnife_C05E = 0xC05E };
enum { kf_PointHitBox_C094 = 0xC094 };
enum { kf_PlayerBodyBox_C0B6 = 0xC0B6 };
enum { kf_CheckHitBox_C0F3 = 0xC0F3 };
enum { kf_SmallObjectHitBox_C125 = 0xC125 };
enum { kf_EnemyHitBox_C169 = 0xC169 };
enum { kf_DrawHitSparks_C1B9 = 0xC1B9 };
enum { kf_FindFreeSpark_C1F7 = 0xC1F7 };
enum { kf_CheckPlayerHits_C208 = 0xC208 };
enum { kf_PlayHitSound_C2F8 = 0xC2F8 };
enum { kf_PlayHitSoundDone_C306 = 0xC306 };
enum { kf_PlayObjHitSound_C307 = 0xC307 };
enum { kf_GetHitDamage_C322 = 0xC322 };
enum { kf_CheckSmallObjectHits_C336 = 0xC336 };
enum { kf_EnemyAttackBox_C433 = 0xC433 };
enum { kf_DamageObject_C462 = 0xC462 };
enum { kf_PlayDefeatSound_C4F8 = 0xC4F8 };
enum { kf_ClearHitDamage_C541 = 0xC541 };
enum { kf_AwardPoints_C547 = 0xC547 };
enum { kf_DrawScorePopups_C5FD = 0xC5FD };
enum { kf_PlayerAttackBox_C65B = 0xC65B };
enum { kf_PlayerAttackBoxDone_C6FD = 0xC6FD };
enum { kf_TickFloorTimer_C6FE = 0xC6FE };
enum { kf_DecFloorTime_C715 = 0xC715 };
enum { kf_PutFloorTime_C772 = 0xC772 };
enum { kf_ApplyObjectFall_C79E = 0xC79E };
enum { kf_AddObjY_C7A5 = 0xC7A5 };
enum { kf_AddObjYDone_C7AA = 0xC7AA };
enum { kf_UpdateHud_C7AB = 0xC7AB };
enum { kf_PutBarEndSprite_C85E = 0xC85E };
enum { kf_CheckBossHitsDone_C88B = 0xC88B };
enum { kf_CheckBossHits_C88C = 0xC88C };
enum { kf_CheckBoomerangHits_C93D = 0xC93D };
enum { kf_SmallEnemyContact_C9BB = 0xC9BB };
enum { kf_HopYRise_CB15 = 0xCB15 };
enum { kf_HopYFall_CB22 = 0xCB22 };
enum { kf_HopYStart_CB2F = 0xCB2F };
enum { kf_HopYLand_CB3E = 0xCB3E };
enum { kf_CheckFragmentHits_CB50 = 0xCB50 };
enum { kf_AddScore_CBA4 = 0xCBA4 };
enum { kf_PutScore_CBCF = 0xCBCF };
enum { kf_UpdateTopScore_CBFF = 0xCBFF };
enum { kf_PutTopScore_CC31 = 0xCC31 };
enum { kf_PutLives_CC6B = 0xCC6B };
enum { kf_SetHudSprites_CC91 = 0xCC91 };
enum { kf_HealthBonus_CC9D = 0xCC9D };
enum { kf_BonusDoneSec_CCC5 = 0xCCC5 };
enum { kf_TimeBonus_CCC7 = 0xCCC7 };
enum { kf_CheckExtraLife_CCE8 = 0xCCE8 };
enum { kf_BlinkFloorMarker_CD05 = 0xCD05 };
enum { kf_CheckBoss5Hits_CD5A = 0xCD5A };
enum { kf_BossAttackRange_CDEC = 0xCDEC };
enum { kf_BossWaitPage_CDF1 = 0xCDF1 };
enum { kf_BossBackOffTimeUnused_CDF6 = 0xCDF6 };
enum { kf_Boss1AttackTime_CDFA = 0xCDFA };
enum { kf_BossAttackPoses_CE0E = 0xCE0E };
enum { kf_BossBackOffTime_CE14 = 0xCE14 };
enum { kf_BoomerangDelay_CE24 = 0xCE24 };
enum { kf_BoomerangThrowPoses_CE28 = 0xCE28 };
enum { kf_BoomerangArcDY_CE3C = 0xCE3C };
enum { kf_DifficultyThresholds_CE4E = 0xCE4E };
enum { kf_RandomResultA_CE5E = 0xCE5E };
enum { kf_RandomResultB_CE62 = 0xCE62 };
enum { kf_BoomerangTiles_CE66 = 0xCE66 };
enum { kf_BoomerangAttrs_CE6A = 0xCE6A };
enum { kf_BossAttackTime_CE6E = 0xCE6E };
enum { kf_Boss4CastTime_CE82 = 0xCE82 };
enum { kf_Boss4CastPoses_CE86 = 0xCE86 };
enum { kf_Boss4MissileY_CE9B = 0xCE9B };
enum { kf_Boss4CastDelay_CE9E = 0xCE9E };
enum { kf_Boss4BackOffTime_CEAE = 0xCEAE };
enum { kf_Boss4SparkDY_CEB0 = 0xCEB0 };
enum { kf_Boss4SparkAttr_CEC1 = 0xCEC1 };
enum { kf_Boss5Phases_CEC9 = 0xCEC9 };
enum { kf_Boss5AttackPoses_CED9 = 0xCED9 };
enum { kf_Boss5StepTime_CEDE = 0xCEDE };
enum { kf_Boss5JumpY_CEE2 = 0xCEE2 };
enum { kf_Boss5JumpTime_CEE8 = 0xCEE8 };
enum { kf_Boss5GuardChance_CEEE = 0xCEEE };
enum { kf_Boss5PartDY_CF1E = 0xCF1E };
enum { kf_Boss5PartDX_CF34 = 0xCF34 };
enum { kf_Boss5PartTiles_CF4A = 0xCF4A };
enum { kf_BossChoiceLo_CF4C = 0xCF4C };
enum { kf_BossChoiceHi_CF51 = 0xCF51 };
enum { kf_BossChoiceF1_CF56 = 0xCF56 };
enum { kf_BossChoiceF3_CF5E = 0xCF5E };
enum { kf_BossChoiceF4_CF66 = 0xCF66 };
enum { kf_BossChoiceF5_CF6E = 0xCF6E };
enum { kf_BossCountLo_CF76 = 0xCF76 };
enum { kf_BossCountHi_CF7B = 0xCF7B };
enum { kf_BossCountF1_CF80 = 0xCF80 };
enum { kf_BossCountF3_CF88 = 0xCF88 };
enum { kf_BossCountF4_CF90 = 0xCF90 };
enum { kf_BossCountF5_CF98 = 0xCF98 };
enum { kf_Boss1Handler_CFA0 = 0xCFA0 };
enum { kf_BossFight_CFCC = 0xCFCC };
enum { kf_BossStartAttack_CFEF = 0xCFEF };
enum { kf_BossSetAttack_CFF6 = 0xCFF6 };
enum { kf_BossAttackStepTime_CFFD = 0xCFFD };
enum { kf_BossFightDone_D038 = 0xD038 };
enum { kf_BossEndAttacks_D039 = 0xD039 };
enum { kf_Boss2Handler_D03C = 0xD03C };
enum { kf_Boss3Handler_D0E6 = 0xD0E6 };
enum { kf_BossCounterAttack_D103 = 0xD103 };
enum { kf_Boss3Fight_D115 = 0xD115 };
enum { kf_Boss4Handler_D118 = 0xD118 };
enum { kf_Boss4TryDouble_D1C3 = 0xD1C3 };
enum { kf_StartBoss4Double_D217 = 0xD217 };
enum { kf_SetBossTimers_D21F = 0xD21F };
enum { kf_Boss4DoubleDone_D23E = 0xD23E };
enum { kf_Boss4DoubleHandler_D23F = 0xD23F };
enum { kf_ClampToFloorEnd_D2E3 = 0xD2E3 };
enum { kf_StoreWorldXStand_D2E9 = 0xD2E9 };
enum { kf_ClampDone_D2EF = 0xD2EF };
enum { kf_ClampToPage4_D2F0 = 0xD2F0 };
enum { kf_Boss5Handler_D2F8 = 0xD2F8 };
enum { kf_Boss5Walk_D328 = 0xD328 };
enum { kf_Boss5GuardRows_D386 = 0xD386 };
enum { kf_Boss5Attack_D38A = 0xD38A };
enum { kf_Boss5StartJump_D3C6 = 0xD3C6 };
enum { kf_Boss5WalkDone_D3E6 = 0xD3E6 };
enum { kf_Boss5Block_D3E7 = 0xD3E7 };
enum { kf_Boss5BlockDone_D3F6 = 0xD3F6 };
enum { kf_Boss5AttackStep_D3F7 = 0xD3F7 };
enum { kf_Boss5NextAttack_D40F = 0xD40F };
enum { kf_Boss5SetStepTime_D41E = 0xD41E };
enum { kf_Boss5EndAttacks_D426 = 0xD426 };
enum { kf_Boss5BackOff_D42A = 0xD42A };
enum { kf_Boss5StartBackOff_D43B = 0xD43B };
enum { kf_Boss5JumpPhase_D445 = 0xD445 };
enum { kf_Boss5JumpDone_D474 = 0xD474 };
enum { kf_Boss5BlockPhase_D475 = 0xD475 };
enum { kf_Boss5HitPhase_D482 = 0xD482 };
enum { kf_DrawBoss5Part_D487 = 0xD487 };
enum { kf_ObjWalkClc_D4DD = 0xD4DD };
enum { kf_BossWalkLeft_D4DF = 0xD4DF };
enum { kf_BossWalkRight_D4E3 = 0xD4E3 };
enum { kf_BossWalk_D4E5 = 0xD4E5 };
enum { kf_ObjWalkStep_D4E7 = 0xD4E7 };
enum { kf_BossApproach_D505 = 0xD505 };
enum { kf_SetBossAttackCount_D51A = 0xD51A };
enum { kf_BossWalkToPlayer_D548 = 0xD548 };
enum { kf_BossGoLeft_D563 = 0xD563 };
enum { kf_BossGoRight_D566 = 0xD566 };
enum { kf_BossBackOff_D569 = 0xD569 };
enum { kf_BossWalkDone_D59E = 0xD59E };
enum { kf_StartBossBackOff_D5A9 = 0xD5A9 };
enum { kf_SetBossBackOff_D5BA = 0xD5BA };
enum { kf_ChooseBossAttack_D5CE = 0xD5CE };
enum { kf_WorldToScreenX_D5FE = 0xD5FE };
enum { kf_BoomerangDone_D615 = 0xD615 };
enum { kf_SpawnBoomerang_D616 = 0xD616 };
enum { kf_RandomByDifficulty_D658 = 0xD658 };
enum { kf_SetBoomerangThrowPose_D67C = 0xD67C };
enum { kf_SetBoomerangPose_D689 = 0xD689 };
enum { kf_SetBoomerangPoseDone_D696 = 0xD696 };
enum { kf_UpdateBoomerangs_D697 = 0xD697 };
enum { kf_MoveBoomerang_D787 = 0xD787 };
enum { kf_MoveBoomerangDone_D7F9 = 0xD7F9 };
enum { kf_DrawBoomerangs_D7FA = 0xD7FA };
enum { kf_Boss4Trick_D840 = 0xD840 };
enum { kf_ObjVanish_D8F0 = 0xD8F0 };
enum { kf_PlaceNearPlayerDone_D930 = 0xD930 };
enum { kf_PlaceNearPlayer_D931 = 0xD931 };
enum { kf_ObjAppear_D968 = 0xD968 };
enum { kf_ObjAppearDone_D99B = 0xD99B };
enum { kf_Boss4DoublePhase_D99C = 0xD99C };
enum { kf_SwapBossAndDouble_D9BF = 0xD9BF };
enum { kf_SwapDone_D9E6 = 0xD9E6 };
enum { kf_Boss4DoubleEnd_D9E7 = 0xD9E7 };
enum { kf_Boss4CheckRange_DA0E = 0xDA0E };
enum { kf_Boss4Cast_DA51 = 0xDA51 };
enum { kf_SetMissileTarget_DAB8 = 0xDAB8 };
enum { kf_WritePpuRecord_DAEA = 0xDAEA };
enum { kf_WritePpuStrings_DB3E = 0xDB3E };
enum { kf_Palettes_DB48 = 0xDB48 };
enum { kf_JobBossPal2_DB5C = 0xDB5C };
enum { kf_JobBossPal4_DB64 = 0xDB64 };
enum { kf_JobSprPal23_DB6C = 0xDB6C };
enum { kf_JobBossPal5_DB78 = 0xDB78 };
enum { kf_JobSprPal3_DB80 = 0xDB80 };
enum { kf_JobSprPal0_DB88 = 0xDB88 };
enum { kf_JobPalette_DB90 = 0xDB90 };
enum { kf_JobSprPal2_DBB0 = 0xDBB0 };
enum { kf_JobPaletteAll_DBB8 = 0xDBB8 };
enum { kf_PaletteTemplate_DBDC = 0xDBDC };
enum { kf_UpdateSound_F831 = 0xF831 };
enum { kf_Sq1SetRegs_F852 = 0xF852 };
enum { kf_SetSq1Freq_F858 = 0xF858 };
enum { kf_SetChannelFreq_F85A = 0xF85A };
enum { kf_Sq2SetRegs_F86C = 0xF86C };
enum { kf_Sq2SetRegsFreq_F873 = 0xF873 };
enum { kf_Sq2SetSweepFreq_F876 = 0xF876 };
enum { kf_SetSq2Freq_F879 = 0xF879 };
enum { kf_SetTriFreq_F87D = 0xF87D };
enum { kf_Sq1PotNoisePeriod_F883 = 0xF883 };
enum { kf_Sq1PuffStart_F887 = 0xF887 };
enum { kf_Sq1Puff_F895 = 0xF895 };
enum { kf_Sq1PotStart_F8A6 = 0xF8A6 };
enum { kf_Sq1Pot_F8B3 = 0xF8B3 };
enum { kf_Sq1SfxTick_F8DC = 0xF8DC };
enum { kf_SilenceSq1Noise_F8E7 = 0xF8E7 };
enum { kf_Sq1SfxRts_F8EF = 0xF8EF };
enum { kf_UpdateSq1Sfx_F8F0 = 0xF8F0 };
enum { kf_Sq2Sfx1Start_F92A = 0xF92A };
enum { kf_Sq2Sfx1_F93A = 0xF93A };
enum { kf_Sq2TallyStart_F948 = 0xF948 };
enum { kf_Sq2SfxTick_F958 = 0xF958 };
enum { kf_UpdateSq2Sfx_F967 = 0xF967 };
enum { kf_Sq2StopMusic_F97E = 0xF97E };
enum { kf_NoiseHitVol_F981 = 0xF981 };
enum { kf_NoiseHitPeriod_F98D = 0xF98D };
enum { kf_NoiseSwingVol_F99A = 0xF99A };
enum { kf_NoiseSwingPeriod_F9A4 = 0xF9A4 };
enum { kf_NoiseThrowVol_F9AE = 0xF9AE };
enum { kf_NoiseThrowPeriod_F9B3 = 0xF9B3 };
enum { kf_NoiseHitStart_F9B9 = 0xF9B9 };
enum { kf_NoiseHit_F9BE = 0xF9BE };
enum { kf_NoiseSwingStart_F9C9 = 0xF9C9 };
enum { kf_NoiseSwing_F9CE = 0xF9CE };
enum { kf_NoiseSetRegsJmp1_F9D7 = 0xF9D7 };
enum { kf_UpdateNoiseSfx_F9D9 = 0xF9D9 };
enum { kf_NoiseSetRegsJmp2_FA10 = 0xFA10 };
enum { kf_NoiseStepStart_FA12 = 0xFA12 };
enum { kf_NoiseSetRegs_FA1B = 0xFA1B };
enum { kf_NoiseSfxTick_FA26 = 0xFA26 };
enum { kf_NoiseSfxRts_FA35 = 0xFA35 };
enum { kf_DmcSeqSampleA_FA36 = 0xFA36 };
enum { kf_DmcSeqRateA_FA3C = 0xFA3C };
enum { kf_DmcSeqTimeA_FA43 = 0xFA43 };
enum { kf_DmcSeqSampleB_FA4A = 0xFA4A };
enum { kf_DmcSeqRateB_FA51 = 0xFA51 };
enum { kf_DmcSeqTimeB_FA58 = 0xFA58 };
enum { kf_DmcSeqSampleC_FA5F = 0xFA5F };
enum { kf_DmcSeqRateC_FA66 = 0xFA66 };
enum { kf_DmcSeqTimeC_FA6D = 0xFA6D };
enum { kf_DmcSeqSampleD_FA74 = 0xFA74 };
enum { kf_DmcSeqRateD_FA7B = 0xFA7B };
enum { kf_DmcSeqTimeD_FA82 = 0xFA82 };
enum { kf_UpdateDmcSfx_FA8A = 0xFA8A };
enum { kf_UpdateMusic_FB3C = 0xFB3C };
enum { kf_StopMusic_FBC2 = 0xFBC2 };
enum { kf_MusicSq2NoteLen_FBD0 = 0xFBD0 };
enum { kf_MusicSq2Note_FBDC = 0xFBDC };
enum { kf_MusicSq2Envelope_FC09 = 0xFC09 };
enum { kf_GetNoteLenPacked_FCD9 = 0xFCD9 };
enum { kf_GetNoteLen_FCDF = 0xFCDF };
enum { kf_GetNoteLenRts_FCE8 = 0xFCE8 };

enum Exit kungfu_block(Cpu *m) {
    switch (m->pc) {

    case kf_Reset_8258: {
        // @8258 Wait for two vertical blanks before initializing RAM, then enable NMI to drive the game.
        fetch(m, 0x8258, 2);  m->p |= IrqMask;
        fetch(m, 0x8259, 2);  m->p &= ~Decimal;
        fetch(m, 0x825A, 2);  m->a = nz(m, 0x00);
        fetch(m, 0x825C, 3);  write8(m, 0x2000, m->a);
        fetch(m, 0x825F, 2);  m->x = nz(m, 0xFF);
        fetch(m, 0x8261, 2);  m->sp = m->x;
        return leave(m, 0x8262, Fallthrough);
    }

    case 0x8262: {
        fetch(m, 0x8262, 3);  m->a = nz(m, read8(m, 0x2002));
        fetch(m, 0x8265, 2);  m->a = shift_left(m, m->a, false);
        fetch(m, 0x8266, 2);  if (!(m->p & Carry)) return branch(m, 0x8268, 0x8262);
        return leave(m, 0x8268, Fallthrough);
    }

    case 0x8268: {
        fetch(m, 0x8268, 3);  m->a = nz(m, read8(m, 0x2002));
        fetch(m, 0x826B, 2);  m->a = shift_left(m, m->a, false);
        fetch(m, 0x826C, 2);  if (!(m->p & Carry)) return branch(m, 0x826E, 0x8268);
        return leave(m, 0x826E, Fallthrough);
    }

    case 0x826E: {
        fetch(m, 0x826E, 2);  m->a = nz(m, 0x04);
        fetch(m, 0x8270, 2);  write8(m, 0x0001, m->a);
        fetch(m, 0x8272, 2);  m->a = nz(m, 0x00);
        fetch(m, 0x8274, 2);  write8(m, 0x0000, m->a);
        fetch(m, 0x8276, 2);  m->y = nz(m, m->a);
        return leave(m, 0x8277, Fallthrough);
    }

    case 0x8277: {
        fetch(m, 0x8277, 2);  write8(m, indexed(m, pointer(m, 0x0000), m->y, true), m->a);
        fetch(m, 0x8279, 2);  m->y = nz(m, m->y - 1);
        fetch(m, 0x827A, 2);  if (!(m->p & Zero)) return branch(m, 0x827C, 0x8277);
        return leave(m, 0x827C, Fallthrough);
    }

    case 0x827C: {
        fetch(m, 0x827C, 2);  { Word at = 0x0001; Byte old = modify(m, at); write8(m, at, nz(m, old - 1)); }
        fetch(m, 0x827E, 2);  if (!(m->p & Negative)) return branch(m, 0x8280, 0x8277);
        return leave(m, 0x8280, Fallthrough);
    }

    case 0x8280: {
        fetch(m, 0x8280, 2);  m->a = nz(m, 0x06);
        fetch(m, 0x8282, 2);  write8(m, 0x0001, m->a);
        fetch(m, 0x8284, 2);  m->a = nz(m, 0x00);
        fetch(m, 0x8286, 2);  m->y = nz(m, m->a);
        return leave(m, 0x8287, Fallthrough);
    }

    case 0x8287: {
        // @8287 After clearing page $06, the loop reloads A from the page number and fills page $07 with $07.
        fetch(m, 0x8287, 2);  write8(m, indexed(m, pointer(m, 0x0000), m->y, true), m->a);
        fetch(m, 0x8289, 2);  m->y = nz(m, m->y - 1);
        fetch(m, 0x828A, 2);  if (!(m->p & Zero)) return branch(m, 0x828C, 0x8287);
        return leave(m, 0x828C, Fallthrough);
    }

    case 0x828C: {
        fetch(m, 0x828C, 2);  { Word at = 0x0001; Byte old = modify(m, at); write8(m, at, nz(m, old + 1)); }
        fetch(m, 0x828E, 2);  m->a = nz(m, read8(m, 0x0001));
        fetch(m, 0x8290, 2);  Byte rhs = 0x08; compare(m, m->a, rhs);
        fetch(m, 0x8292, 2);  if (m->a < rhs) return branch(m, 0x8294, 0x8287);
        return leave(m, 0x8294, Fallthrough);
    }

    case 0x8294: {
        fetch(m, 0x8294, 2);  m->a = nz(m, 0x05);
        fetch(m, 0x8296, 2);  write8(m, 0x0001, m->a);
        // @8298 A valid warm boot signature leaves the top scores at $0510 intact by starting the clear at offset $0F.
        fetch(m, 0x8298, 3);  m->a = nz(m, read8(m, kf_warmBootSig_051E));
        fetch(m, 0x829B, 2);  Byte rhs = 0xA5; compare(m, m->a, rhs);
        fetch(m, 0x829D, 2);  if (m->a != rhs) return branch(m, 0x829F, 0x82A8);
        return leave(m, 0x829F, Fallthrough);
    }

    case 0x829F: {
        fetch(m, 0x829F, 3);  m->a = nz(m, read8(m, 0x051F));
        fetch(m, 0x82A2, 2);  Byte rhs = 0x5A; compare(m, m->a, rhs);
        fetch(m, 0x82A4, 2);  if (m->a != rhs) return branch(m, 0x82A6, 0x82A8);
        return leave(m, 0x82A6, Fallthrough);
    }

    case 0x82A6: {
        fetch(m, 0x82A6, 2);  m->y = nz(m, 0x0F);
        return leave(m, 0x82A8, Fallthrough);
    }

    case 0x82A8: {
        fetch(m, 0x82A8, 2);  m->a = nz(m, 0x00);
        return leave(m, 0x82AA, Fallthrough);
    }

    case 0x82AA: {
        fetch(m, 0x82AA, 2);  write8(m, indexed(m, pointer(m, 0x0000), m->y, true), m->a);
        fetch(m, 0x82AC, 2);  m->y = nz(m, m->y - 1);
        fetch(m, 0x82AD, 2);  if (!(m->p & Zero)) return branch(m, 0x82AF, 0x82AA);
        return leave(m, 0x82AF, Fallthrough);
    }

    case 0x82AF: {
        fetch(m, 0x82AF, 3);  write8(m, kf_demoMode_0537, m->a);
        fetch(m, 0x82B2, 2);  m->a = nz(m, 0xA5);
        fetch(m, 0x82B4, 3);  write8(m, kf_warmBootSig_051E, m->a);
        fetch(m, 0x82B7, 2);  m->a = nz(m, 0x5A);
        fetch(m, 0x82B9, 3);  write8(m, 0x051F, m->a);
        fetch(m, 0x82BC, 2);  m->a = nz(m, 0x00);
        fetch(m, 0x82BE, 3);  write8(m, 0x4011, m->a);
        fetch(m, 0x82C1, 2);  m->a = nz(m, 0x06);
        fetch(m, 0x82C3, 3);  write8(m, 0x2001, m->a);
        fetch(m, 0x82C6, 2);  m->a = nz(m, 0x0F);
        fetch(m, 0x82C8, 3);  write8(m, 0x4015, m->a);
        fetch(m, 0x82CB, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0x82CD); read8(m, 0x82CD);
        return leave(m, kf_InitPpu_83E3, Call); /* resumes at 0x82CE unless redirected */
    }

    case 0x82CE: {
        fetch(m, 0x82CE, 2);  m->a = nz(m, 0x90);
        fetch(m, 0x82D0, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0x82D2); read8(m, 0x82D2);
        return leave(m, kf_WritePpuCtrlAndShadow_8E1C, Call); /* resumes at 0x82D3 unless redirected */
    }

    case 0x82D3: {
        // @82D3 The main thread spins here while NMI drives each game update.
        fetch(m, 0x82D3, 3);  return leave(m, 0x82D3, Jump);
    }

    case kf_Nmi_82D6: {
        // @82D6 Copy the previous sprite buffer to OAM and send one PPU job before polling the pads and running the mode.
        fetch(m, 0x82D6, 2);  m->a = nz(m, read8(m, kf_ppuCtrlShadow_0010));
        fetch(m, 0x82D8, 2);  m->a = nz(m, m->a & 0x7F);
        fetch(m, 0x82DA, 3);  write8(m, 0x2000, m->a);
        fetch(m, 0x82DD, 2);  write8(m, kf_ppuCtrlShadow_0010, m->a);
        fetch(m, 0x82DF, 2);  m->a = nz(m, 0x00);
        fetch(m, 0x82E1, 3);  write8(m, 0x2001, m->a);
        fetch(m, 0x82E4, 2);  m->a = nz(m, 0x00);
        fetch(m, 0x82E6, 3);  write8(m, 0x2003, m->a);
        fetch(m, 0x82E9, 2);  m->a = nz(m, 0x02);
        fetch(m, 0x82EB, 3);  write8(m, 0x4014, m->a);
        fetch(m, 0x82EE, 2);  m->x = nz(m, read8(m, kf_ppuJob_0052));
        fetch(m, 0x82F0, 3);  m->a = nz(m, read8(m, indexed(m, kf_PpuJobLo_8056, m->x, false)));
        fetch(m, 0x82F3, 2);  write8(m, 0x0000, m->a);
        fetch(m, 0x82F5, 3);  m->a = nz(m, read8(m, indexed(m, kf_PpuJobHi_80A5, m->x, false)));
        fetch(m, 0x82F8, 2);  write8(m, 0x0001, m->a);
        fetch(m, 0x82FA, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0x82FC); read8(m, 0x82FC);
        return leave(m, kf_WritePpuStrings_DB3E, Call); /* resumes at 0x82FD unless redirected */
    }

    case 0x82FD: {
        fetch(m, 0x82FD, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0x82FF); read8(m, 0x82FF);
        return leave(m, kf_ResetScroll_8E0D, Call); /* resumes at 0x8300 unless redirected */
    }

    case 0x8300: {
        fetch(m, 0x8300, 2);  m->a = nz(m, read8(m, kf_displayOn_0050));
        fetch(m, 0x8302, 2);  if (m->p & Zero) return branch(m, 0x8304, 0x830D);
        return leave(m, 0x8304, Fallthrough);
    }

    case 0x8304: {
        fetch(m, 0x8304, 2);  m->a = nz(m, read8(m, kf_ppuMaskShadow_0011));
        fetch(m, 0x8306, 2);  m->a = nz(m, m->a | 0x1A);
        fetch(m, 0x8308, 3);  write8(m, 0x2001, m->a);
        fetch(m, 0x830B, 2);  write8(m, kf_ppuMaskShadow_0011, m->a);
        return leave(m, 0x830D, Fallthrough);
    }

    case 0x830D: {
        fetch(m, 0x830D, 2);  m->a = nz(m, 0x00);
        fetch(m, 0x830F, 3);  write8(m, kf_ppuBufLen_0300, m->a);
        fetch(m, 0x8312, 3);  write8(m, kf_ppuBuffer_0301, m->a);
        fetch(m, 0x8315, 2);  write8(m, kf_ppuJob_0052, m->a);
        fetch(m, 0x8317, 2);  write8(m, kf_scrollMoved_0066, m->a);
        // @8319 Unless pause or its lock freezes the clocks, the slow timers tick once every 11 frames.
        fetch(m, 0x8319, 3);  m->a = nz(m, read8(m, kf_paused_0366));
        fetch(m, 0x831C, 3);  m->a = nz(m, m->a | read8(m, kf_pauseDelay_0367));
        fetch(m, 0x831F, 2);  if (!(m->p & Zero)) return branch(m, 0x8321, 0x8338);
        return leave(m, 0x8321, Fallthrough);
    }

    case 0x8321: {
        fetch(m, 0x8321, 2);  m->x = nz(m, 0x13);
        fetch(m, 0x8323, 2);  { Word at = kf_timerTick_0020; Byte old = modify(m, at); write8(m, at, nz(m, old - 1)); }
        fetch(m, 0x8325, 2);  if (!(m->p & Negative)) return branch(m, 0x8327, 0x832D);
        return leave(m, 0x8327, Fallthrough);
    }

    case 0x8327: {
        fetch(m, 0x8327, 2);  m->a = nz(m, 0x0A);
        fetch(m, 0x8329, 2);  write8(m, kf_timerTick_0020, m->a);
        fetch(m, 0x832B, 2);  m->x = nz(m, 0x27);
        return leave(m, 0x832D, Fallthrough);
    }

    case 0x832D: {
        fetch(m, 0x832D, 2);  m->a = nz(m, read8(m, zp_index(m, kf_timersFast_0021, m->x)));
        fetch(m, 0x832F, 2);  if (m->p & Zero) return branch(m, 0x8331, 0x8333);
        return leave(m, 0x8331, Fallthrough);
    }

    case 0x8331: {
        fetch(m, 0x8331, 2);  { Word at = zp_index(m, kf_timersFast_0021, m->x); Byte old = modify(m, at); write8(m, at, nz(m, old - 1)); }
        return leave(m, 0x8333, Fallthrough);
    }

    case 0x8333: {
        fetch(m, 0x8333, 2);  m->x = nz(m, m->x - 1);
        fetch(m, 0x8334, 2);  if (!(m->p & Negative)) return branch(m, 0x8336, 0x832D);
        return leave(m, 0x8336, Fallthrough);
    }

    case 0x8336: {
        fetch(m, 0x8336, 2);  { Word at = kf_frameCounter_0049; Byte old = modify(m, at); write8(m, at, nz(m, old + 1)); }
        return leave(m, 0x8338, Fallthrough);
    }

    case 0x8338: {
        // @8338 The pads and the 8-byte random state still update while the game timers are frozen.
        fetch(m, 0x8338, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0x833A); read8(m, 0x833A);
        return leave(m, kf_ReadJoypads_8FC5, Call); /* resumes at 0x833B unless redirected */
    }

    case 0x833B: {
        fetch(m, 0x833B, 2);  m->a = nz(m, read8(m, kf_rngState_0018));
        fetch(m, 0x833D, 2);  m->a = nz(m, m->a & 0x02);
        fetch(m, 0x833F, 2);  write8(m, 0x0000, m->a);
        fetch(m, 0x8341, 2);  m->a = nz(m, read8(m, 0x0019));
        fetch(m, 0x8343, 2);  m->a = nz(m, m->a & 0x02);
        fetch(m, 0x8345, 2);  m->a = nz(m, m->a ^ read8(m, 0x0000));
        fetch(m, 0x8347, 2);  m->p &= ~Carry;
        fetch(m, 0x8348, 2);  if (m->p & Zero) return branch(m, 0x834A, 0x834B);
        return leave(m, 0x834A, Fallthrough);
    }

    case 0x834A: {
        fetch(m, 0x834A, 2);  m->p |= Carry;
        return leave(m, 0x834B, Fallthrough);
    }

    case 0x834B: {
        fetch(m, 0x834B, 2);  { Word at = kf_rngState_0018; Byte old = modify(m, at); write8(m, at, shift_right(m, old, true)); }
        fetch(m, 0x834D, 2);  { Word at = 0x0019; Byte old = modify(m, at); write8(m, at, shift_right(m, old, true)); }
        fetch(m, 0x834F, 2);  { Word at = 0x001A; Byte old = modify(m, at); write8(m, at, shift_right(m, old, true)); }
        fetch(m, 0x8351, 2);  { Word at = 0x001B; Byte old = modify(m, at); write8(m, at, shift_right(m, old, true)); }
        fetch(m, 0x8353, 2);  { Word at = 0x001C; Byte old = modify(m, at); write8(m, at, shift_right(m, old, true)); }
        fetch(m, 0x8355, 2);  { Word at = 0x001D; Byte old = modify(m, at); write8(m, at, shift_right(m, old, true)); }
        fetch(m, 0x8357, 2);  { Word at = 0x001E; Byte old = modify(m, at); write8(m, at, shift_right(m, old, true)); }
        fetch(m, 0x8359, 2);  { Word at = 0x001F; Byte old = modify(m, at); write8(m, at, shift_right(m, old, true)); }
        fetch(m, 0x835B, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0x835D); read8(m, 0x835D);
        return leave(m, kf_RunGameMode_8392, Call); /* resumes at 0x835E unless redirected */
    }

    case 0x835E: {
        fetch(m, 0x835E, 3);  m->a = nz(m, read8(m, kf_demoMode_0537));
        fetch(m, 0x8361, 2);  if (m->p & Zero) return branch(m, 0x8363, 0x8384);
        return leave(m, 0x8363, Fallthrough);
    }

    case 0x8363: {
        fetch(m, 0x8363, 2);  m->a = nz(m, 0x00);
        fetch(m, 0x8365, 2);  m->x = nz(m, 0xF0);
        return leave(m, 0x8367, Fallthrough);
    }

    case 0x8367: {
        fetch(m, 0x8367, 2);  write8(m, zp_index(m, 0x0000, m->x), m->a);
        fetch(m, 0x8369, 2);  m->x = nz(m, m->x + 1);
        fetch(m, 0x836A, 2);  if (!(m->p & Zero)) return branch(m, 0x836C, 0x8367);
        return leave(m, 0x836C, Fallthrough);
    }

    case 0x836C: {
        // @836C A fresh Start or Select during the demo requests the title after the current mode has run.
        fetch(m, 0x836C, 2);  m->a = nz(m, read8(m, kf_joypads_0014));
        fetch(m, 0x836E, 2);  m->a = nz(m, m->a & 0x30);
        fetch(m, 0x8370, 2);  if (m->p & Zero) return branch(m, 0x8372, 0x8381);
        return leave(m, 0x8372, Fallthrough);
    }

    case 0x8372: {
        fetch(m, 0x8372, 3);  m->a = nz(m, read8(m, kf_startHeld_0369));
        fetch(m, 0x8375, 2);  if (!(m->p & Zero)) return branch(m, 0x8377, 0x8381);
        return leave(m, 0x8377, Fallthrough);
    }

    case 0x8377: {
        fetch(m, 0x8377, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0x8379); read8(m, 0x8379);
        return leave(m, kf_BackToTitle_894F, Call); /* resumes at 0x837A unless redirected */
    }

    case 0x837A: {
        fetch(m, 0x837A, 2);  m->a = nz(m, 0x01);
        fetch(m, 0x837C, 2);  write8(m, kf_timersSlow_0035, m->a);
        fetch(m, 0x837E, 2);  m->a = shift_left(m, m->a, false);
        fetch(m, 0x837F, 2);  write8(m, kf_timerTick_0020, m->a);
        return leave(m, 0x8381, Fallthrough);
    }

    case 0x8381: {
        fetch(m, 0x8381, 3);  write8(m, kf_startHeld_0369, m->a);
        return leave(m, 0x8384, Fallthrough);
    }

    case 0x8384: {
        fetch(m, 0x8384, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0x8386); read8(m, 0x8386);
        return leave(m, kf_UpdateSound_F831, Call); /* resumes at 0x8387 unless redirected */
    }

    case 0x8387: {
        fetch(m, 0x8387, 3);  m->a = nz(m, read8(m, 0x2002));
        fetch(m, 0x838A, 2);  m->a = nz(m, read8(m, kf_ppuCtrlShadow_0010));
        fetch(m, 0x838C, 2);  m->a = nz(m, m->a | 0x80);
        fetch(m, 0x838E, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0x8390); read8(m, 0x8390);
        return leave(m, kf_WritePpuCtrlAndShadow_8E1C, Call); /* resumes at 0x8391 unless redirected */
    }

    case 0x8391: {
        fetch(m, 0x8391, 2);  read8(m, 0x100 + m->sp); pull_flags(m);
        return leave(m, pull_pc(m), IrqReturn);
    }

    case kf_RunGameMode_8392: {
        // @8392 Dispatch active modes through $8000 or, with rendering off, wait for $35 to expire and step the script from $800E.
        fetch(m, 0x8392, 2);  m->a = nz(m, read8(m, kf_displayOn_0050));
        fetch(m, 0x8394, 2);  if (m->p & Zero) return branch(m, 0x8396, 0x83B1);
        return leave(m, 0x8396, Fallthrough);
    }

    case 0x8396: {
        fetch(m, 0x8396, 2);  m->a = nz(m, read8(m, kf_gameMode_0051));
        fetch(m, 0x8398, 2);  if (m->p & Zero) return branch(m, 0x839A, 0x83A1);
        return leave(m, 0x839A, Fallthrough);
    }

    case 0x839A: {
        fetch(m, 0x839A, 2);  Byte rhs = 0x01; compare(m, m->a, rhs);
        fetch(m, 0x839C, 2);  if (m->a == rhs) return branch(m, 0x839E, 0x83A1);
        return leave(m, 0x839E, Fallthrough);
    }

    case 0x839E: {
        fetch(m, 0x839E, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0x83A0); read8(m, 0x83A0);
        return leave(m, kf_CheckPause_88CE, Call); /* resumes at 0x83A1 unless redirected */
    }

    case 0x83A1: {
        fetch(m, 0x83A1, 2);  m->a = nz(m, read8(m, kf_gameMode_0051));
        fetch(m, 0x83A3, 2);  m->a = shift_left(m, m->a, false);
        fetch(m, 0x83A4, 2);  m->y = nz(m, m->a);
        fetch(m, 0x83A5, 3);  m->a = nz(m, read8(m, indexed(m, kf_GameModeHandlers_8000, m->y, false)));
        fetch(m, 0x83A8, 2);  write8(m, 0x0000, m->a);
        fetch(m, 0x83AA, 2);  m->y = nz(m, m->y + 1);
        fetch(m, 0x83AB, 3);  m->a = nz(m, read8(m, indexed(m, kf_GameModeHandlers_8000, m->y, false)));
        fetch(m, 0x83AE, 3);  return leave(m, 0x83D4, Jump);
    }

    case 0x83B1: {
        fetch(m, 0x83B1, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0x83B3); read8(m, 0x83B3);
        return leave(m, kf_DisplayOff_8FA0, Call); /* resumes at 0x83B4 unless redirected */
    }

    case 0x83B4: {
        fetch(m, 0x83B4, 2);  m->a = nz(m, read8(m, kf_timersSlow_0035));
        fetch(m, 0x83B6, 2);  if (!(m->p & Zero)) return branch(m, 0x83B8, 0x83D9);
        return leave(m, 0x83B8, Fallthrough);
    }

    case 0x83B8: {
        fetch(m, 0x83B8, 2);  m->a = nz(m, read8(m, kf_gameMode_0051));
        fetch(m, 0x83BA, 2);  m->a = shift_left(m, m->a, false);
        fetch(m, 0x83BB, 2);  m->x = nz(m, m->a);
        fetch(m, 0x83BC, 3);  m->a = nz(m, read8(m, indexed(m, kf_ModeScripts_800E, m->x, false)));
        fetch(m, 0x83BF, 2);  write8(m, 0x0002, m->a);
        fetch(m, 0x83C1, 2);  m->x = nz(m, m->x + 1);
        fetch(m, 0x83C2, 3);  m->a = nz(m, read8(m, indexed(m, kf_ModeScripts_800E, m->x, false)));
        fetch(m, 0x83C5, 2);  write8(m, 0x0003, m->a);
        // @83C7 Advance $4F before dispatch but index the script with its old value.
        fetch(m, 0x83C7, 2);  m->a = nz(m, read8(m, kf_modeStep_004F));
        fetch(m, 0x83C9, 2);  { Word at = kf_modeStep_004F; Byte old = modify(m, at); write8(m, at, nz(m, old + 1)); }
        fetch(m, 0x83CB, 2);  m->a = shift_left(m, m->a, false);
        fetch(m, 0x83CC, 2);  m->y = nz(m, m->a);
        fetch(m, 0x83CD, 2);  m->a = nz(m, read8(m, indexed(m, pointer(m, 0x0002), m->y, false)));
        fetch(m, 0x83CF, 2);  write8(m, 0x0000, m->a);
        fetch(m, 0x83D1, 2);  m->y = nz(m, m->y + 1);
        fetch(m, 0x83D2, 2);  m->a = nz(m, read8(m, indexed(m, pointer(m, 0x0002), m->y, false)));
        return leave(m, 0x83D4, Fallthrough);
    }

    case 0x83D4: {
        fetch(m, 0x83D4, 2);  write8(m, 0x0001, m->a);
        fetch(m, 0x83D6, 3);  return leave(m, pointer(m, 0x0000), Indirect);
    }

    case 0x83D9: {
        fetch(m, 0x83D9, 2);  m->a = nz(m, read8(m, kf_scriptInitDone_006F));
        fetch(m, 0x83DB, 2);  if (!(m->p & Zero)) return branch(m, 0x83DD, kf_ScriptPaletteRts_841A);
        return leave(m, 0x83DD, Fallthrough);
    }

    case 0x83DD: {
        fetch(m, 0x83DD, 2);  write8(m, kf_ppuCtrlExtra_0063, m->a);
        fetch(m, 0x83DF, 2);  m->a = nz(m, 0x01);
        fetch(m, 0x83E1, 2);  write8(m, kf_scriptInitDone_006F, m->a);
        return leave(m, kf_InitPpu_83E3, Fallthrough);
    }

    case kf_InitPpu_83E3: {
        // @83E3 Clear both nametables, hide all buffered sprites and reset both scroll axes.
        fetch(m, 0x83E3, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0x83E5); read8(m, 0x83E5);
        return leave(m, kf_ClearNametables_8F54, Call); /* resumes at 0x83E6 unless redirected */
    }

    case 0x83E6: {
        fetch(m, 0x83E6, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0x83E8); read8(m, 0x83E8);
        return leave(m, kf_HideAllSprites_8FA6, Call); /* resumes at 0x83E9 unless redirected */
    }

    case 0x83E9: {
        fetch(m, 0x83E9, 3);  return leave(m, kf_InitPpuCtrlScroll_8FB1, Jump);
    }

    case kf_ScriptPalette_83EC: {
        // @83EC Queue palette job $0C and draw the title pair from actor slots 0 and 6 at the same height.
        fetch(m, 0x83EC, 2);  m->a = nz(m, 0x0C);
        fetch(m, 0x83EE, 2);  write8(m, kf_ppuJob_0052, m->a);
        fetch(m, 0x83F0, 2);  m->a = nz(m, 0x01);
        fetch(m, 0x83F2, 2);  write8(m, kf_objState_0080, m->a);
        fetch(m, 0x83F4, 2);  write8(m, 0x0086, m->a);
        fetch(m, 0x83F6, 2);  write8(m, kf_objXHi_009F, m->a);
        fetch(m, 0x83F8, 2);  write8(m, 0x00A5, m->a);
        fetch(m, 0x83FA, 2);  write8(m, kf_objFacing_00C0, m->a);
        fetch(m, 0x83FC, 2);  m->a = nz(m, 0x0E);
        fetch(m, 0x83FE, 2);  write8(m, kf_objType_0087, m->a);
        fetch(m, 0x8400, 2);  write8(m, 0x008D, m->a);
        fetch(m, 0x8402, 2);  m->a = nz(m, 0x70);
        fetch(m, 0x8404, 2);  write8(m, kf_objY_00B0, m->a);
        fetch(m, 0x8406, 2);  write8(m, 0x00B6, m->a);
        fetch(m, 0x8408, 2);  m->a = nz(m, 0x28);
        fetch(m, 0x840A, 2);  write8(m, kf_objX_008E, m->a);
        fetch(m, 0x840C, 2);  m->a = nz(m, 0xD8);
        fetch(m, 0x840E, 2);  write8(m, 0x0094, m->a);
        fetch(m, 0x8410, 2);  m->a = nz(m, 0x10);
        fetch(m, 0x8412, 2);  write8(m, kf_sprLenA_004B, m->a);
        fetch(m, 0x8414, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0x8416); read8(m, 0x8416);
        return leave(m, kf_DrawPlayerOnly_B2BA, Call); /* resumes at 0x8417 unless redirected */
    }

    case 0x8417: {
        fetch(m, 0x8417, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0x8419); read8(m, 0x8419);
        return leave(m, kf_BuildOam_8A03, Call); /* resumes at kf_ScriptPaletteRts_841A unless redirected */
    }

    case kf_ScriptPaletteRts_841A: {
        // @841A The setup delay also exits here once $6F shows that the screen has already been cleared.
        fetch(m, 0x841A, 2);  read8(m, 0x100 + m->sp); m->pc = pull_pc(m);
        read8(m, m->pc++); return SubReturn;
    }

    case kf_TitleInit_8427: {
        // @8427 Reset lives, floors and laps for both players and lock the menu until Start and Select are both released.
        fetch(m, 0x8427, 2);  m->a = nz(m, 0x18);
        fetch(m, 0x8429, 2);  write8(m, kf_ppuJob_0052, m->a);
        fetch(m, 0x842B, 3);  write8(m, kf_modeFlag_053B, m->a);
        fetch(m, 0x842E, 2);  m->a = nz(m, 0x00);
        fetch(m, 0x8430, 2);  write8(m, kf_titleClearUnused_006D, m->a);
        fetch(m, 0x8432, 2);  write8(m, kf_defeatCount_0056, m->a);
        fetch(m, 0x8434, 2);  write8(m, 0x0057, m->a);
        fetch(m, 0x8436, 2);  write8(m, kf_playerFloor_0058, m->a);
        fetch(m, 0x8438, 2);  write8(m, 0x0059, m->a);
        fetch(m, 0x843A, 3);  write8(m, kf_extraLifeGiven_052D, m->a);
        fetch(m, 0x843D, 3);  write8(m, 0x052E, m->a);
        fetch(m, 0x8440, 2);  write8(m, kf_currentPlayer_0055, m->a);
        fetch(m, 0x8442, 3);  write8(m, kf_startMusicPlayed_053C, m->a);
        fetch(m, 0x8445, 2);  write8(m, kf_lives_005C, m->a);
        fetch(m, 0x8447, 2);  write8(m, 0x005D, m->a);
        fetch(m, 0x8449, 2);  m->a = nz(m, 0x0F);
        fetch(m, 0x844B, 3);  write8(m, 0x4015, m->a);
        return leave(m, kf_PutTitleCursor_844E, Fallthrough);
    }

    case kf_PutTitleCursor_844E: {
        // @844E Copy three title sprites, set the cursor Y from the menu choice and restart the 56-tick demo wait.
        fetch(m, 0x844E, 2);  m->x = nz(m, 0x0B);
        return leave(m, 0x8450, Fallthrough);
    }

    case 0x8450: {
        fetch(m, 0x8450, 3);  m->a = nz(m, read8(m, indexed(m, kf_TitleSprites_841B, m->x, false)));
        fetch(m, 0x8453, 3);  write8(m, indexed(m, kf_oamBuffer_0200, m->x, true), m->a);
        fetch(m, 0x8456, 2);  m->x = nz(m, m->x - 1);
        fetch(m, 0x8457, 2);  if (!(m->p & Negative)) return branch(m, 0x8459, 0x8450);
        return leave(m, 0x8459, Fallthrough);
    }

    case 0x8459: {
        fetch(m, 0x8459, 2);  m->x = nz(m, read8(m, kf_gameSelect_0054));
        fetch(m, 0x845B, 3);  m->a = nz(m, read8(m, indexed(m, kf_TitleCursorY_80F4, m->x, false)));
        fetch(m, 0x845E, 3);  write8(m, kf_oamBuffer_0200, m->a);
        fetch(m, 0x8461, 2);  m->a = nz(m, 0x38);
        fetch(m, 0x8463, 2);  write8(m, kf_modeWaitTimer_0036, m->a);
        fetch(m, 0x8465, 2);  read8(m, 0x100 + m->sp); m->pc = pull_pc(m);
        read8(m, m->pc++); return SubReturn;
    }

    case kf_TitleHandler_8466: {
        // @8466 Timeout starts the demo before either button is tested, and a fresh Select wins over Start.
        fetch(m, 0x8466, 2);  m->a = nz(m, read8(m, kf_modeWaitTimer_0036));
        fetch(m, 0x8468, 2);  if (!(m->p & Zero)) return branch(m, 0x846A, 0x8471);
        return leave(m, 0x846A, Fallthrough);
    }

    case 0x846A: {
        fetch(m, 0x846A, 2);  m->a = nz(m, 0x0F);
        fetch(m, 0x846C, 3);  write8(m, kf_demoMode_0537, m->a);
        fetch(m, 0x846F, 2);  if (!(m->p & Zero)) return branch(m, 0x8471, 0x84AA);
        return leave(m, 0x8471, Fallthrough);
    }

    case 0x8471: {
        fetch(m, 0x8471, 2);  m->a = nz(m, read8(m, kf_joypads_0014));
        fetch(m, 0x8473, 2);  m->a = nz(m, m->a & 0x30);
        fetch(m, 0x8475, 2);  if (!(m->p & Zero)) return branch(m, 0x8477, 0x847B);
        return leave(m, 0x8477, Fallthrough);
    }

    case 0x8477: {
        fetch(m, 0x8477, 3);  write8(m, kf_modeFlag_053B, m->a);
        return leave(m, 0x847A, Fallthrough);
    }

    case 0x847A: {
        fetch(m, 0x847A, 2);  read8(m, 0x100 + m->sp); m->pc = pull_pc(m);
        read8(m, m->pc++); return SubReturn;
    }

    case 0x847B: {
        fetch(m, 0x847B, 3);  m->x = nz(m, read8(m, kf_modeFlag_053B));
        fetch(m, 0x847E, 2);  if (!(m->p & Zero)) return branch(m, 0x8480, 0x847A);
        return leave(m, 0x8480, Fallthrough);
    }

    case 0x8480: {
        fetch(m, 0x8480, 2);  m->a = nz(m, m->a & 0x20);
        fetch(m, 0x8482, 2);  if (m->p & Zero) return branch(m, 0x8484, 0x8492);
        return leave(m, 0x8484, Fallthrough);
    }

    case 0x8484: {
        fetch(m, 0x8484, 3);  write8(m, kf_modeFlag_053B, m->a);
        fetch(m, 0x8487, 2);  { Word at = kf_gameSelect_0054; Byte old = modify(m, at); write8(m, at, nz(m, old + 1)); }
        fetch(m, 0x8489, 2);  m->a = nz(m, read8(m, kf_gameSelect_0054));
        fetch(m, 0x848B, 2);  m->a = nz(m, m->a & 0x03);
        fetch(m, 0x848D, 2);  write8(m, kf_gameSelect_0054, m->a);
        fetch(m, 0x848F, 3);  return leave(m, kf_PutTitleCursor_844E, Jump);
    }

    case 0x8492: {
        fetch(m, 0x8492, 2);  m->a = nz(m, read8(m, kf_gameSelect_0054));
        fetch(m, 0x8494, 2);  m->a = nz(m, m->a & 0x01);
        fetch(m, 0x8496, 2);  write8(m, kf_gameB_0053, m->a);
        fetch(m, 0x8498, 2);  m->x = nz(m, 0x06);
        fetch(m, 0x849A, 2);  m->a = nz(m, 0x00);
        return leave(m, 0x849C, Fallthrough);
    }

    case 0x849C: {
        fetch(m, 0x849C, 3);  write8(m, indexed(m, kf_scoreP1_0500, m->x, true), m->a);
        fetch(m, 0x849F, 3);  write8(m, indexed(m, kf_scoreP2_0507, m->x, true), m->a);
        fetch(m, 0x84A2, 2);  m->x = nz(m, m->x - 1);
        fetch(m, 0x84A3, 2);  if (!(m->p & Negative)) return branch(m, 0x84A5, 0x849C);
        return leave(m, 0x84A5, Fallthrough);
    }

    case 0x84A5: {
        fetch(m, 0x84A5, 2);  m->a = nz(m, 0x01);
        fetch(m, 0x84A7, 3);  write8(m, kf_gameStartedUnused_0538, m->a);
        return leave(m, 0x84AA, Fallthrough);
    }

    case 0x84AA: {
        // @84AA Give player 1 three lives and do the same for player 2 if bit 1 of the menu choice is set.
        fetch(m, 0x84AA, 2);  m->x = nz(m, 0x03);
        fetch(m, 0x84AC, 2);  write8(m, kf_lives_005C, m->x);
        fetch(m, 0x84AE, 2);  m->a = nz(m, read8(m, kf_gameSelect_0054));
        fetch(m, 0x84B0, 2);  m->a = nz(m, m->a & 0x02);
        fetch(m, 0x84B2, 2);  if (m->p & Zero) return branch(m, 0x84B4, 0x84B6);
        return leave(m, 0x84B4, Fallthrough);
    }

    case 0x84B4: {
        fetch(m, 0x84B4, 2);  write8(m, 0x005D, m->x);
        return leave(m, 0x84B6, Fallthrough);
    }

    case 0x84B6: {
        fetch(m, 0x84B6, 2);  m->a = nz(m, 0x02);
        fetch(m, 0x84B8, 2);  write8(m, kf_timersSlow_0035, m->a);
        fetch(m, 0x84BA, 3);  write8(m, kf_startHeld_0369, m->a);
        fetch(m, 0x84BD, 2);  { Word at = kf_gameMode_0051; Byte old = modify(m, at); write8(m, at, nz(m, old + 1)); }
        fetch(m, 0x84BF, 3);  m->a = nz(m, read8(m, kf_demoMode_0537));
        fetch(m, 0x84C2, 2);  m->a = nz(m, m->a ^ 0x0F);
        fetch(m, 0x84C4, 3);  write8(m, 0x4015, m->a);
        fetch(m, 0x84C7, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0x84C9); read8(m, 0x84C9);
        return leave(m, kf_RestartModeScript_88BF, Call); /* resumes at 0x84CA unless redirected */
    }

    case 0x84CA: {
        fetch(m, 0x84CA, 3);  m->a = nz(m, read8(m, kf_demoMode_0537));
        fetch(m, 0x84CD, 2);  if (m->p & Zero) return branch(m, kf_InitRun_84CF, 0x847A);
        return leave(m, kf_InitRun_84CF, Fallthrough);
    }

    case kf_InitRun_84CF: {
        // @84CF Reset both frame counters and seed all 8 random bytes with $06 in play or $0F in the demo.
        fetch(m, 0x84CF, 2);  m->a = nz(m, 0x00);
        fetch(m, 0x84D1, 3);  write8(m, kf_demoInputIndex_03CD, m->a);
        fetch(m, 0x84D4, 2);  write8(m, kf_timerTick_0020, m->a);
        fetch(m, 0x84D6, 2);  write8(m, kf_frameCounter_0049, m->a);
        fetch(m, 0x84D8, 2);  write8(m, kf_groupWait_004A, m->a);
        fetch(m, 0x84DA, 2);  m->y = nz(m, m->a);
        fetch(m, 0x84DB, 3);  m->a = nz(m, read8(m, indexed(m, kf_DemoInputTimes_81EE, m->y, false)));
        fetch(m, 0x84DE, 3);  write8(m, kf_demoInputTime_0539, m->a);
        fetch(m, 0x84E1, 2);  m->x = nz(m, 0x07);
        fetch(m, 0x84E3, 3);  m->a = nz(m, read8(m, kf_demoMode_0537));
        fetch(m, 0x84E6, 2);  if (!(m->p & Zero)) return branch(m, 0x84E8, 0x84EA);
        return leave(m, 0x84E8, Fallthrough);
    }

    case 0x84E8: {
        fetch(m, 0x84E8, 2);  m->a = nz(m, 0x06);
        return leave(m, 0x84EA, Fallthrough);
    }

    case 0x84EA: {
        fetch(m, 0x84EA, 2);  write8(m, zp_index(m, kf_rngState_0018, m->x), m->a);
        fetch(m, 0x84EC, 2);  m->x = nz(m, m->x - 1);
        fetch(m, 0x84ED, 2);  if (!(m->p & Negative)) return branch(m, 0x84EF, 0x84EA);
        return leave(m, 0x84EF, Fallthrough);
    }

    case 0x84EF: {
        fetch(m, 0x84EF, 2);  read8(m, 0x100 + m->sp); m->pc = pull_pc(m);
        read8(m, m->pc++); return SubReturn;
    }

    case kf_ClearGameRam_84F0: {
        // @84F0 Clear $60 through $FF and RAM pages $03, $04, $06 and $07, preserving the player records and scores.
        fetch(m, 0x84F0, 2);  m->y = nz(m, 0x60);
        fetch(m, 0x84F2, 2);  m->a = nz(m, 0x00);
        return leave(m, 0x84F4, Fallthrough);
    }

    case 0x84F4: {
        fetch(m, 0x84F4, 3);  write8(m, indexed(m, 0x0000, m->y, true), m->a);
        fetch(m, 0x84F7, 2);  m->y = nz(m, m->y + 1);
        fetch(m, 0x84F8, 2);  if (!(m->p & Zero)) return branch(m, 0x84FA, 0x84F4);
        return leave(m, 0x84FA, Fallthrough);
    }

    case 0x84FA: {
        fetch(m, 0x84FA, 2);  m->x = nz(m, 0x03);
        fetch(m, 0x84FC, 2);  write8(m, 0x0001, m->x);
        fetch(m, 0x84FE, 2);  write8(m, 0x0000, m->a);
        return leave(m, 0x8500, Fallthrough);
    }

    case 0x8500: {
        fetch(m, 0x8500, 2);  write8(m, indexed(m, pointer(m, 0x0000), m->y, true), m->a);
        fetch(m, 0x8502, 2);  m->y = nz(m, m->y + 1);
        fetch(m, 0x8503, 2);  if (!(m->p & Zero)) return branch(m, 0x8505, 0x8500);
        return leave(m, 0x8505, Fallthrough);
    }

    case 0x8505: {
        fetch(m, 0x8505, 2);  { Word at = 0x0001; Byte old = modify(m, at); write8(m, at, nz(m, old + 1)); }
        fetch(m, 0x8507, 2);  m->x = nz(m, read8(m, 0x0001));
        fetch(m, 0x8509, 2);  Byte rhs = 0x05; compare(m, m->x, rhs);
        fetch(m, 0x850B, 2);  if (m->x != rhs) return branch(m, 0x850D, 0x850F);
        return leave(m, 0x850D, Fallthrough);
    }

    case 0x850D: {
        fetch(m, 0x850D, 2);  { Word at = 0x0001; Byte old = modify(m, at); write8(m, at, nz(m, old + 1)); }
        return leave(m, 0x850F, Fallthrough);
    }

    case 0x850F: {
        fetch(m, 0x850F, 2);  Byte rhs = 0x08; compare(m, m->x, rhs);
        fetch(m, 0x8511, 2);  if (m->x < rhs) return branch(m, 0x8513, 0x8500);
        return leave(m, 0x8513, Fallthrough);
    }

    case 0x8513: {
        fetch(m, 0x8513, 2);  m->x = nz(m, 0x06);
        return leave(m, 0x8515, Fallthrough);
    }

    case 0x8515: {
        fetch(m, 0x8515, 2);  m->a = nz(m, m->x);
        fetch(m, 0x8516, 3);  write8(m, indexed(m, kf_drawOrder_03C2, m->x, true), m->a);
        fetch(m, 0x8519, 2);  m->x = nz(m, m->x - 1);
        fetch(m, 0x851A, 2);  if (!(m->p & Negative)) return branch(m, 0x851C, 0x8515);
        return leave(m, 0x851C, Fallthrough);
    }

    case 0x851C: {
        fetch(m, 0x851C, 2);  m->a = nz(m, 0xF8);
        fetch(m, 0x851E, 3);  write8(m, kf_oamFillByte_052F, m->a);
        fetch(m, 0x8521, 2);  read8(m, 0x100 + m->sp); m->pc = pull_pc(m);
        read8(m, m->pc++); return SubReturn;
    }

    case kf_LoadPlayerState_8522: {
        // @8522 Load the active lap and floor, cap the difficulty index at 3 and patch four palette bytes for this floor.
        fetch(m, 0x8522, 2);  m->x = nz(m, read8(m, kf_currentPlayer_0055));
        fetch(m, 0x8524, 2);  m->a = nz(m, read8(m, zp_index(m, kf_defeatCount_0056, m->x)));
        fetch(m, 0x8526, 2);  write8(m, kf_curDefeatCount_005E, m->a);
        fetch(m, 0x8528, 2);  Byte rhs = 0x03; compare(m, m->a, rhs);
        fetch(m, 0x852A, 2);  if (m->a < rhs) return branch(m, 0x852C, 0x852E);
        return leave(m, 0x852C, Fallthrough);
    }

    case 0x852C: {
        fetch(m, 0x852C, 2);  m->a = nz(m, 0x03);
        return leave(m, 0x852E, Fallthrough);
    }

    case 0x852E: {
        fetch(m, 0x852E, 2);  write8(m, kf_difficulty_00BE, m->a);
        fetch(m, 0x8530, 2);  m->a = nz(m, read8(m, zp_index(m, kf_playerFloor_0058, m->x)));
        fetch(m, 0x8532, 2);  write8(m, kf_floor_005F, m->a);
        fetch(m, 0x8534, 2);  m->y = nz(m, 0x24);
        return leave(m, 0x8536, Fallthrough);
    }

    case 0x8536: {
        fetch(m, 0x8536, 3);  m->a = nz(m, read8(m, indexed(m, kf_PaletteTemplate_DBDC, m->y, false)));
        fetch(m, 0x8539, 3);  write8(m, indexed(m, kf_ppuBuffer_0301, m->y, true), m->a);
        fetch(m, 0x853C, 2);  m->y = nz(m, m->y - 1);
        fetch(m, 0x853D, 2);  if (!(m->p & Negative)) return branch(m, 0x853F, 0x8536);
        return leave(m, 0x853F, Fallthrough);
    }

    case 0x853F: {
        fetch(m, 0x853F, 2);  m->a = nz(m, read8(m, kf_floor_005F));
        fetch(m, 0x8541, 2);  m->a = shift_left(m, m->a, false);
        fetch(m, 0x8542, 2);  m->a = shift_left(m, m->a, false);
        fetch(m, 0x8543, 2);  m->y = nz(m, m->a);
        fetch(m, 0x8544, 2);  m->x = nz(m, 0x00);
        return leave(m, 0x8546, Fallthrough);
    }

    case 0x8546: {
        fetch(m, 0x8546, 3);  m->a = nz(m, read8(m, indexed(m, kf_Palettes_DB48, m->y, false)));
        fetch(m, 0x8549, 3);  write8(m, indexed(m, 0x0320, m->x, true), m->a);
        fetch(m, 0x854C, 2);  m->y = nz(m, m->y + 1);
        fetch(m, 0x854D, 2);  m->x = nz(m, m->x + 1);
        fetch(m, 0x854E, 2);  Byte rhs = 0x04; compare(m, m->x, rhs);
        fetch(m, 0x8550, 2);  if (m->x < rhs) return branch(m, kf_ScriptNop_8552, 0x8546);
        return leave(m, kf_ScriptNop_8552, Fallthrough);
    }

    case kf_ScriptNop_8552: {
        // @8552 This exit from the palette copy also serves as an empty step at five positions in the entrance script.
        fetch(m, 0x8552, 2);  read8(m, 0x100 + m->sp); m->pc = pull_pc(m);
        read8(m, m->pc++); return SubReturn;
    }

    case kf_ScriptFloorAttrs_8553: {
        // @8553 Queue the floor attributes. Demos force $6B to 1 without changing the game choice at $53.
        fetch(m, 0x8553, 2);  m->a = nz(m, 0x06);
        fetch(m, 0x8555, 2);  write8(m, kf_ppuJob_0052, m->a);
        fetch(m, 0x8557, 2);  m->a = nz(m, read8(m, kf_gameB_0053));
        fetch(m, 0x8559, 3);  m->x = nz(m, read8(m, kf_demoMode_0537));
        fetch(m, 0x855C, 2);  if (m->p & Zero) return branch(m, 0x855E, 0x8560);
        return leave(m, 0x855E, Fallthrough);
    }

    case 0x855E: {
        fetch(m, 0x855E, 2);  m->a = nz(m, 0x01);
        return leave(m, 0x8560, Fallthrough);
    }

    case 0x8560: {
        fetch(m, 0x8560, 2);  write8(m, kf_hardRules_006B, m->a);
        fetch(m, 0x8562, 2);  read8(m, 0x100 + m->sp); m->pc = pull_pc(m);
        read8(m, m->pc++); return SubReturn;
    }

    case kf_SetupFloor_8563: {
        // @8563 Set direction from floor index parity, choose the boss by floor and give both fighters 48 health points.
        fetch(m, 0x8563, 2);  m->x = nz(m, 0x08);
        fetch(m, 0x8565, 2);  m->a = nz(m, 0xFF);
        return leave(m, 0x8567, Fallthrough);
    }

    case 0x8567: {
        fetch(m, 0x8567, 3);  write8(m, indexed(m, kf_popupPoints_04C0, m->x, true), m->a);
        fetch(m, 0x856A, 2);  m->x = nz(m, m->x - 1);
        fetch(m, 0x856B, 2);  if (!(m->p & Negative)) return branch(m, 0x856D, 0x8567);
        return leave(m, 0x856D, Fallthrough);
    }

    case 0x856D: {
        fetch(m, 0x856D, 2);  m->x = nz(m, 0x07);
        fetch(m, 0x856F, 2);  m->a = nz(m, read8(m, kf_floor_005F));
        fetch(m, 0x8571, 2);  if (m->p & Zero) return branch(m, 0x8573, 0x8578);
        return leave(m, 0x8573, Fallthrough);
    }

    case 0x8573: {
        fetch(m, 0x8573, 2);  m->x = nz(m, m->x + 1);
        fetch(m, 0x8574, 2);  m->a = shift_right(m, m->a, false);
        fetch(m, 0x8575, 2);  if (!(m->p & Carry)) return branch(m, 0x8577, 0x8578);
        return leave(m, 0x8577, Fallthrough);
    }

    case 0x8577: {
        fetch(m, 0x8577, 2);  m->x = nz(m, m->x + 1);
        return leave(m, 0x8578, Fallthrough);
    }

    case 0x8578: {
        fetch(m, 0x8578, 2);  write8(m, kf_ppuJob_0052, m->x);
        fetch(m, 0x857A, 2);  m->x = nz(m, 0x03);
        return leave(m, 0x857C, Fallthrough);
    }

    case 0x857C: {
        fetch(m, 0x857C, 3);  m->a = nz(m, read8(m, indexed(m, kf_Sprite0Init_810E, m->x, false)));
        fetch(m, 0x857F, 3);  write8(m, indexed(m, kf_oamBuffer_0200, m->x, true), m->a);
        fetch(m, 0x8582, 2);  m->x = nz(m, m->x - 1);
        fetch(m, 0x8583, 2);  if (!(m->p & Negative)) return branch(m, 0x8585, 0x857C);
        return leave(m, 0x8585, Fallthrough);
    }

    case 0x8585: {
        fetch(m, 0x8585, 2);  m->a = nz(m, 0x87);
        fetch(m, 0x8587, 2);  write8(m, 0x00B5, m->a);
        fetch(m, 0x8589, 2);  write8(m, 0x00B6, m->a);
        fetch(m, 0x858B, 2);  m->x = nz(m, read8(m, kf_floor_005F));
        fetch(m, 0x858D, 2);  m->a = nz(m, m->x);
        fetch(m, 0x858E, 2);  m->p &= ~Carry;
        fetch(m, 0x858F, 2);  m->a = add_carry(m, 0x03);
        fetch(m, 0x8591, 2);  write8(m, 0x008C, m->a);
        fetch(m, 0x8593, 2);  m->a = nz(m, 0x09);
        fetch(m, 0x8595, 2);  write8(m, 0x008D, m->a);
        fetch(m, 0x8597, 3);  write8(m, kf_walkPoseTime_038A, m->a);
        fetch(m, 0x859A, 2);  m->a = nz(m, 0xC0);
        fetch(m, 0x859C, 3);  write8(m, kf_walkSpeedFrac_038B, m->a);
        fetch(m, 0x859F, 3);  m->a = nz(m, read8(m, indexed(m, kf_FloorStartPage_8114, m->x, false)));
        fetch(m, 0x85A2, 2);  write8(m, kf_scrollPage_0065, m->a);
        fetch(m, 0x85A4, 2);  m->a = nz(m, m->x);
        fetch(m, 0x85A5, 2);  m->a = shift_left(m, m->a, false);
        fetch(m, 0x85A6, 2);  m->y = nz(m, m->a);
        fetch(m, 0x85A7, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0x85A9); read8(m, 0x85A9);
        return leave(m, kf_SetFloorEvent_8610, Call); /* resumes at 0x85AA unless redirected */
    }

    case 0x85AA: {
        fetch(m, 0x85AA, 2);  m->a = nz(m, m->x);
        fetch(m, 0x85AB, 2);  m->a = nz(m, m->a & 0x01);
        fetch(m, 0x85AD, 3);  write8(m, kf_floorGoesRight_0372, m->a);
        fetch(m, 0x85B0, 3);  write8(m, kf_floorGoesRightCopy_037B, m->a);
        fetch(m, 0x85B3, 2);  write8(m, kf_playerAction_0069, m->a);
        fetch(m, 0x85B5, 2);  m->y = nz(m, m->a);
        fetch(m, 0x85B6, 2);  m->a = nz(m, m->a ^ 0x01);
        fetch(m, 0x85B8, 2);  write8(m, 0x00C5, m->a);
        fetch(m, 0x85BA, 2);  write8(m, kf_playerEdgeXHi_0062, m->a);
        fetch(m, 0x85BC, 2);  m->a = nz(m, 0x01);
        fetch(m, 0x85BE, 2);  write8(m, 0x0085, m->a);
        fetch(m, 0x85C0, 2);  m->a = shift_left(m, m->a, false);
        fetch(m, 0x85C1, 2);  write8(m, kf_bossActive_007E, m->a);
        fetch(m, 0x85C3, 3);  write8(m, kf_floorTime_0390, m->a);
        fetch(m, 0x85C6, 3);  m->a = nz(m, read8(m, indexed(m, kf_BossStartXHi_8117, m->y, false)));
        fetch(m, 0x85C9, 2);  write8(m, 0x00E4, m->a);
        fetch(m, 0x85CB, 3);  m->a = nz(m, read8(m, indexed(m, kf_BossStartX_8119, m->y, false)));
        fetch(m, 0x85CE, 2);  write8(m, 0x00D3, m->a);
        fetch(m, 0x85D0, 3);  m->a = nz(m, read8(m, indexed(m, kf_PlayerStartX_811D, m->y, false)));
        fetch(m, 0x85D3, 2);  write8(m, kf_playerEdgeX_0064, m->a);
        fetch(m, 0x85D5, 3);  m->a = nz(m, read8(m, indexed(m, kf_FloorSpawnStep_8112, m->y, false)));
        fetch(m, 0x85D8, 2);  write8(m, kf_spawnStep_0074, m->a);
        fetch(m, 0x85DA, 3);  m->a = nz(m, read8(m, indexed(m, kf_FloorStartPage_8114, m->y, false)));
        fetch(m, 0x85DD, 2);  write8(m, 0x00E5, m->a);
        fetch(m, 0x85DF, 3);  m->a = nz(m, read8(m, indexed(m, kf_PlayerStartX_811D, m->y, false)));
        fetch(m, 0x85E2, 2);  write8(m, 0x00D4, m->a);
        fetch(m, 0x85E4, 3);  m->a = nz(m, read8(m, indexed(m, kf_PlaqueColumn_811B, m->y, false)));
        fetch(m, 0x85E7, 3);  write8(m, kf_plaqueColumn_0384, m->a);
        fetch(m, 0x85EA, 2);  m->a = nz(m, 0x30);
        fetch(m, 0x85EC, 3);  write8(m, kf_bossHealth_04A5, m->a);
        fetch(m, 0x85EF, 3);  write8(m, kf_playerHealth_04A6, m->a);
        fetch(m, 0x85F2, 2);  m->a = nz(m, read8(m, kf_floor_005F));
        fetch(m, 0x85F4, 2);  Byte rhs = 0x03; compare(m, m->a, rhs);
        fetch(m, 0x85F6, 2);  if (m->a != rhs) return branch(m, 0x85F8, 0x860D);
        return leave(m, 0x85F8, Fallthrough);
    }

    case 0x85F8: {
        fetch(m, 0x85F8, 2);  m->x = nz(m, 0x03);
        return leave(m, 0x85FA, Fallthrough);
    }

    case 0x85FA: {
        fetch(m, 0x85FA, 3);  m->a = nz(m, read8(m, indexed(m, kf_Floor4FlyerX_8102, m->x, false)));
        fetch(m, 0x85FD, 2);  write8(m, zp_index(m, 0x00D5, m->x), m->a);
        fetch(m, 0x85FF, 3);  m->a = nz(m, read8(m, indexed(m, kf_Floor4FlyerXHi_8106, m->x, false)));
        fetch(m, 0x8602, 2);  write8(m, zp_index(m, 0x00E6, m->x), m->a);
        fetch(m, 0x8604, 3);  m->a = nz(m, read8(m, indexed(m, kf_Floor4FlyerY_810A, m->x, false)));
        fetch(m, 0x8607, 3);  write8(m, indexed(m, kf_flyerPointY_0450, m->x, true), m->a);
        fetch(m, 0x860A, 2);  m->x = nz(m, m->x - 1);
        fetch(m, 0x860B, 2);  if (!(m->p & Negative)) return branch(m, 0x860D, 0x85FA);
        return leave(m, 0x860D, Fallthrough);
    }

    case 0x860D: {
        fetch(m, 0x860D, 2);  read8(m, 0x100 + m->sp); m->pc = pull_pc(m);
        read8(m, m->pc++); return SubReturn;
    }

    case kf_SetNormalFloorEvents_860E: {
        // @860E Floors 2 and 4 switch future event calls back to the ordinary boss and spawn handler at $A93E.
        fetch(m, 0x860E, 2);  m->y = nz(m, 0x00);
        return leave(m, kf_SetFloorEvent_8610, Fallthrough);
    }

    case kf_SetFloorEvent_8610: {
        // @8610 Use the byte offset in Y to copy a pointer from $80F8 for the indirect jump through $5A.
        fetch(m, 0x8610, 3);  m->a = nz(m, read8(m, indexed(m, kf_FloorEventHandlers_80F8, m->y, false)));
        fetch(m, 0x8613, 2);  write8(m, kf_floorEvent_005A, m->a);
        fetch(m, 0x8615, 2);  m->y = nz(m, m->y + 1);
        fetch(m, 0x8616, 3);  m->a = nz(m, read8(m, indexed(m, kf_FloorEventHandlers_80F8, m->y, false)));
        fetch(m, 0x8619, 2);  write8(m, 0x005B, m->a);
        fetch(m, 0x861B, 2);  read8(m, 0x100 + m->sp); m->pc = pull_pc(m);
        read8(m, m->pc++); return SubReturn;
    }

    case kf_PutHud_861C: {
        // @861C Queue lives, lap, game and scores, loading the active score last to keep it in the working buffer.
        fetch(m, 0x861C, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0x861E); read8(m, 0x861E);
        return leave(m, kf_PutLives_CC6B, Call); /* resumes at 0x861F unless redirected */
    }

    case 0x861F: {
        fetch(m, 0x861F, 3);  m->y = nz(m, read8(m, kf_ppuBufLen_0300));
        fetch(m, 0x8622, 2);  m->a = nz(m, 0x20);
        fetch(m, 0x8624, 3);  write8(m, indexed(m, kf_ppuBuffer_0301, m->y, true), m->a);
        fetch(m, 0x8627, 3);  write8(m, indexed(m, 0x0305, m->y, true), m->a);
        fetch(m, 0x862A, 2);  m->a = nz(m, 0xF7);
        fetch(m, 0x862C, 3);  write8(m, indexed(m, 0x0302, m->y, true), m->a);
        fetch(m, 0x862F, 2);  m->a = nz(m, 0x01);
        fetch(m, 0x8631, 3);  write8(m, indexed(m, 0x0303, m->y, true), m->a);
        fetch(m, 0x8634, 3);  write8(m, indexed(m, 0x0307, m->y, true), m->a);
        fetch(m, 0x8637, 2);  m->a = nz(m, read8(m, kf_curDefeatCount_005E));
        fetch(m, 0x8639, 3);  write8(m, indexed(m, 0x0304, m->y, true), m->a);
        fetch(m, 0x863C, 2);  m->a = nz(m, 0xFC);
        fetch(m, 0x863E, 3);  write8(m, indexed(m, 0x0306, m->y, true), m->a);
        fetch(m, 0x8641, 2);  m->a = nz(m, 0x0A);
        fetch(m, 0x8643, 2);  m->x = nz(m, read8(m, kf_gameB_0053));
        fetch(m, 0x8645, 2);  if (m->p & Zero) return branch(m, 0x8647, 0x8649);
        return leave(m, 0x8647, Fallthrough);
    }

    case 0x8647: {
        fetch(m, 0x8647, 2);  m->a = nz(m, 0xFA);
        return leave(m, 0x8649, Fallthrough);
    }

    case 0x8649: {
        fetch(m, 0x8649, 3);  write8(m, indexed(m, 0x0308, m->y, true), m->a);
        fetch(m, 0x864C, 2);  m->a = nz(m, 0x00);
        fetch(m, 0x864E, 3);  write8(m, indexed(m, 0x0309, m->y, true), m->a);
        fetch(m, 0x8651, 2);  m->a = nz(m, m->y);
        fetch(m, 0x8652, 2);  m->p &= ~Carry;
        fetch(m, 0x8653, 2);  m->a = add_carry(m, 0x08);
        fetch(m, 0x8655, 3);  write8(m, kf_ppuBufLen_0300, m->a);
        fetch(m, 0x8658, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0x865A); read8(m, 0x865A);
        return leave(m, kf_SetHudSprites_CC91, Call); /* resumes at 0x865B unless redirected */
    }

    case 0x865B: {
        fetch(m, 0x865B, 2);  m->a = nz(m, 0x20);
        fetch(m, 0x865D, 3);  write8(m, kf_topScorePpuHi_052A, m->a);
        fetch(m, 0x8660, 2);  m->a = nz(m, 0x6F);
        fetch(m, 0x8662, 3);  write8(m, kf_topScorePpuLo_052B, m->a);
        fetch(m, 0x8665, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0x8667); read8(m, 0x8667);
        return leave(m, kf_PutTopScore_CC31, Call); /* resumes at 0x8668 unless redirected */
    }

    case 0x8668: {
        fetch(m, 0x8668, 2);  m->a = nz(m, read8(m, kf_currentPlayer_0055));
        fetch(m, 0x866A, 2);  if (!(m->p & Zero)) return branch(m, 0x866C, kf_LoadScoresP1First_867E);
        return leave(m, 0x866C, Fallthrough);
    }

    case 0x866C: {
        fetch(m, 0x866C, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0x866E); read8(m, 0x866E);
        return leave(m, kf_LoadScoreP2_8681, Call); /* resumes at kf_LoadScoreP1_866F unless redirected */
    }

    case kf_LoadScoreP1_866F: {
        // @866F Copy all 7 bytes of the player 1 score into working RAM and select PPU address $2064.
        fetch(m, 0x866F, 2);  m->x = nz(m, 0x06);
        return leave(m, 0x8671, Fallthrough);
    }

    case 0x8671: {
        fetch(m, 0x8671, 3);  m->a = nz(m, read8(m, indexed(m, kf_scoreP1_0500, m->x, false)));
        fetch(m, 0x8674, 3);  write8(m, indexed(m, kf_score_0530, m->x, true), m->a);
        fetch(m, 0x8677, 2);  m->x = nz(m, m->x - 1);
        fetch(m, 0x8678, 2);  if (!(m->p & Negative)) return branch(m, 0x867A, 0x8671);
        return leave(m, 0x867A, Fallthrough);
    }

    case 0x867A: {
        fetch(m, 0x867A, 2);  m->a = nz(m, 0x64);
        fetch(m, 0x867C, 2);  if (!(m->p & Zero)) return branch(m, kf_LoadScoresP1First_867E, kf_PutScoreAt_868E);
        return leave(m, kf_LoadScoresP1First_867E, Fallthrough);
    }

    case kf_LoadScoresP1First_867E: {
        // @867E When player 2 is active, queue the score for player 1 first so the next copy restores the active score.
        fetch(m, 0x867E, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0x8680); read8(m, 0x8680);
        return leave(m, kf_LoadScoreP1_866F, Call); /* resumes at kf_LoadScoreP2_8681 unless redirected */
    }

    case kf_LoadScoreP2_8681: {
        // @8681 Copy all 7 bytes of the player 2 score into working RAM and select PPU address $2078.
        fetch(m, 0x8681, 2);  m->x = nz(m, 0x06);
        return leave(m, 0x8683, Fallthrough);
    }

    case 0x8683: {
        fetch(m, 0x8683, 3);  m->a = nz(m, read8(m, indexed(m, kf_scoreP2_0507, m->x, false)));
        fetch(m, 0x8686, 3);  write8(m, indexed(m, kf_score_0530, m->x, true), m->a);
        fetch(m, 0x8689, 2);  m->x = nz(m, m->x - 1);
        fetch(m, 0x868A, 2);  if (!(m->p & Negative)) return branch(m, 0x868C, 0x8683);
        return leave(m, 0x868C, Fallthrough);
    }

    case 0x868C: {
        fetch(m, 0x868C, 2);  m->a = nz(m, 0x78);
        return leave(m, kf_PutScoreAt_868E, Fallthrough);
    }

    case kf_PutScoreAt_868E: {
        // @868E Use A as the low address byte on PPU page $20 and append six score digits to the display list.
        fetch(m, 0x868E, 3);  write8(m, kf_scorePpuLo_0529, m->a);
        fetch(m, 0x8691, 2);  m->a = nz(m, 0x20);
        fetch(m, 0x8693, 3);  write8(m, kf_scorePpuHi_0528, m->a);
        fetch(m, 0x8696, 3);  return leave(m, kf_PutScore_CBCF, Jump);
    }

    case kf_ScriptFloorText_8699: {
        // @8699 Set the banner flag even in demos, but queue the player and floor text only for a real game.
        fetch(m, 0x8699, 2);  m->a = nz(m, 0x0E);
        fetch(m, 0x869B, 2);  write8(m, kf_floorBanner_0071, m->a);
        fetch(m, 0x869D, 3);  m->x = nz(m, read8(m, kf_demoMode_0537));
        fetch(m, 0x86A0, 2);  if (m->p & Zero) return branch(m, 0x86A2, kf_SetPpuJob_86A5);
        return leave(m, 0x86A2, Fallthrough);
    }

    case 0x86A2: {
        fetch(m, 0x86A2, 2);  read8(m, 0x100 + m->sp); m->pc = pull_pc(m);
        read8(m, m->pc++); return SubReturn;
    }

    case kf_ScriptFloorRows_86A3: {
        // @86A3 Both the floor entrance and the Sylvia intermission use job $23 to lay out the floor rows.
        fetch(m, 0x86A3, 2);  m->a = nz(m, 0x23);
        return leave(m, kf_SetPpuJob_86A5, Fallthrough);
    }

    case kf_SetPpuJob_86A5: {
        // @86A5 Store A as the job selector for the next NMI, replacing any earlier choice.
        fetch(m, 0x86A5, 2);  write8(m, kf_ppuJob_0052, m->a);
        fetch(m, 0x86A7, 2);  read8(m, 0x100 + m->sp); m->pc = pull_pc(m);
        read8(m, m->pc++); return SubReturn;
    }

    case kf_ScriptFloorBanner_86A8: {
        // @86A8 Mark the floor and, on the first non-demo banner only, start a 28-tick introduction.
        fetch(m, 0x86A8, 2);  m->y = nz(m, 0x0D);
        return leave(m, 0x86AA, Fallthrough);
    }

    case 0x86AA: {
        fetch(m, 0x86AA, 3);  m->a = nz(m, read8(m, indexed(m, kf_BannerTemplate_8156, m->y, false)));
        fetch(m, 0x86AD, 3);  write8(m, indexed(m, kf_ppuBuffer_0301, m->y, true), m->a);
        fetch(m, 0x86B0, 2);  m->y = nz(m, m->y - 1);
        fetch(m, 0x86B1, 2);  if (!(m->p & Negative)) return branch(m, 0x86B3, 0x86AA);
        return leave(m, 0x86B3, Fallthrough);
    }

    case 0x86B3: {
        fetch(m, 0x86B3, 2);  m->y = nz(m, read8(m, kf_floor_005F));
        fetch(m, 0x86B5, 2);  m->x = nz(m, 0x00);
        fetch(m, 0x86B7, 3);  write8(m, kf_modeFlag_053B, m->x);
        fetch(m, 0x86BA, 2);  m->a = nz(m, 0xFD);
        return leave(m, 0x86BC, Fallthrough);
    }

    case 0x86BC: {
        fetch(m, 0x86BC, 3);  write8(m, indexed(m, 0x0304, m->x, true), m->a);
        fetch(m, 0x86BF, 2);  m->x = nz(m, m->x + 1);
        fetch(m, 0x86C0, 2);  m->x = nz(m, m->x + 1);
        fetch(m, 0x86C1, 2);  m->y = nz(m, m->y - 1);
        fetch(m, 0x86C2, 2);  if (!(m->p & Negative)) return branch(m, 0x86C4, 0x86BC);
        return leave(m, 0x86C4, Fallthrough);
    }

    case 0x86C4: {
        fetch(m, 0x86C4, 3);  m->a = nz(m, read8(m, kf_demoMode_0537));
        fetch(m, 0x86C7, 2);  if (!(m->p & Zero)) return branch(m, 0x86C9, 0x86F7);
        return leave(m, 0x86C9, Fallthrough);
    }

    case 0x86C9: {
        fetch(m, 0x86C9, 2);  m->x = nz(m, 0x0C);
        fetch(m, 0x86CB, 2);  m->y = nz(m, 0x08);
        return leave(m, 0x86CD, Fallthrough);
    }

    case 0x86CD: {
        fetch(m, 0x86CD, 3);  m->a = nz(m, read8(m, indexed(m, kf_BannerPlayerFloor_8121, m->y, false)));
        fetch(m, 0x86D0, 3);  write8(m, indexed(m, kf_ppuBuffer_0301, m->x, true), m->a);
        fetch(m, 0x86D3, 2);  m->x = nz(m, m->x + 1);
        fetch(m, 0x86D4, 2);  m->y = nz(m, m->y - 1);
        fetch(m, 0x86D5, 2);  if (!(m->p & Negative)) return branch(m, 0x86D7, 0x86CD);
        return leave(m, 0x86D7, Fallthrough);
    }

    case 0x86D7: {
        fetch(m, 0x86D7, 2);  m->x = nz(m, 0x0C);
        fetch(m, 0x86D9, 2);  m->y = nz(m, read8(m, kf_currentPlayer_0055));
        fetch(m, 0x86DB, 2);  m->y = nz(m, m->y + 1);
        fetch(m, 0x86DC, 2);  m->a = nz(m, m->y);
        fetch(m, 0x86DD, 3);  write8(m, indexed(m, 0x0304, m->x, true), m->a);
        fetch(m, 0x86E0, 2);  m->y = nz(m, read8(m, kf_floor_005F));
        fetch(m, 0x86E2, 2);  m->y = nz(m, m->y + 1);
        fetch(m, 0x86E3, 2);  m->a = nz(m, m->y);
        fetch(m, 0x86E4, 3);  write8(m, indexed(m, 0x0308, m->x, true), m->a);
        fetch(m, 0x86E7, 3);  m->a = nz(m, read8(m, kf_startMusicPlayed_053C));
        fetch(m, 0x86EA, 2);  if (!(m->p & Zero)) return branch(m, 0x86EC, 0x86F7);
        return leave(m, 0x86EC, Fallthrough);
    }

    case 0x86EC: {
        fetch(m, 0x86EC, 2);  m->a = nz(m, 0x1C);
        fetch(m, 0x86EE, 2);  write8(m, 0x003A, m->a);
        fetch(m, 0x86F0, 3);  write8(m, kf_startMusicPlayed_053C, m->a);
        fetch(m, 0x86F3, 2);  m->a = nz(m, 0x08);
        fetch(m, 0x86F5, 2);  write8(m, kf_musicQueue_00FB, m->a);
        return leave(m, 0x86F7, Fallthrough);
    }

    case 0x86F7: {
        // @86F7 After floor 1, a clear $6B adds two eligible arrivals to each knife thrower counter.
        fetch(m, 0x86F7, 2);  m->a = nz(m, read8(m, kf_floor_005F));
        fetch(m, 0x86F9, 2);  m->a = shift_left(m, m->a, false);
        fetch(m, 0x86FA, 2);  m->a = shift_left(m, m->a, false);
        fetch(m, 0x86FB, 2);  write8(m, 0x0000, m->a);
        fetch(m, 0x86FD, 2);  m->a = nz(m, read8(m, kf_difficulty_00BE));
        fetch(m, 0x86FF, 2);  m->a = nz(m, m->a | read8(m, 0x0000));
        fetch(m, 0x8701, 2);  m->x = nz(m, m->a);
        fetch(m, 0x8702, 2);  m->a = nz(m, read8(m, kf_floor_005F));
        fetch(m, 0x8704, 2);  if (m->p & Zero) return branch(m, 0x8706, 0x870A);
        return leave(m, 0x8706, Fallthrough);
    }

    case 0x8706: {
        fetch(m, 0x8706, 2);  m->a = nz(m, read8(m, kf_hardRules_006B));
        fetch(m, 0x8708, 2);  m->a = nz(m, m->a ^ 0x01);
        return leave(m, 0x870A, Fallthrough);
    }

    case 0x870A: {
        fetch(m, 0x870A, 2);  m->a = shift_left(m, m->a, false);
        fetch(m, 0x870B, 3);  m->a = add_carry(m, read8(m, indexed(m, kf_ThrowerSpawnDelay_812A, m->x, false)));
        fetch(m, 0x870E, 3);  write8(m, kf_throwerDelay_03AA, m->a);
        fetch(m, 0x8711, 3);  write8(m, kf_throwerTimer_037E, m->a);
        fetch(m, 0x8714, 3);  write8(m, 0x037F, m->a);
        fetch(m, 0x8717, 2);  read8(m, 0x100 + m->sp); m->pc = pull_pc(m);
        read8(m, m->pc++); return SubReturn;
    }

    case kf_ScriptEnd_8718: {
        // @8718 Reseed the random state, enable display and reset $4F so the next update runs the active handler.
        fetch(m, 0x8718, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0x871A); read8(m, 0x871A);
        return leave(m, kf_InitRun_84CF, Call); /* resumes at 0x871B unless redirected */
    }

    case 0x871B: {
        fetch(m, 0x871B, 2);  m->a = nz(m, 0x01);
        fetch(m, 0x871D, 2);  write8(m, kf_displayOn_0050, m->a);
        fetch(m, 0x871F, 2);  m->a = shift_right(m, m->a, false);
        fetch(m, 0x8720, 2);  write8(m, kf_modeStep_004F, m->a);
        fetch(m, 0x8722, 2);  read8(m, 0x100 + m->sp); m->pc = pull_pc(m);
        read8(m, m->pc++); return SubReturn;
    }

    case kf_FloorStartHandler_8723: {
        // @8723 After the intro, keep reloading the 8-tick READY timer while the low scroll byte is zero and Thomas walks in.
        fetch(m, 0x8723, 3);  m->x = nz(m, read8(m, kf_floorGoesRight_0372));
        fetch(m, 0x8726, 2);  m->a = nz(m, 0x00);
        fetch(m, 0x8728, 2);  write8(m, kf_playerInput_006A, m->a);
        fetch(m, 0x872A, 2);  m->a = nz(m, read8(m, 0x003A));
        fetch(m, 0x872C, 3);  m->a = nz(m, m->a | read8(m, kf_paused_0366));
        fetch(m, 0x872F, 3);  m->a = nz(m, m->a | read8(m, kf_pauseDelay_0367));
        fetch(m, 0x8732, 2);  if (!(m->p & Zero)) return branch(m, 0x8734, 0x8777);
        return leave(m, 0x8734, Fallthrough);
    }

    case 0x8734: {
        fetch(m, 0x8734, 2);  m->a = nz(m, read8(m, kf_scrollX_0012));
        fetch(m, 0x8736, 2);  if (m->p & Zero) return branch(m, 0x8738, 0x8763);
        return leave(m, 0x8738, Fallthrough);
    }

    case 0x8738: {
        fetch(m, 0x8738, 3);  m->a = nz(m, read8(m, kf_modeFlag_053B));
        fetch(m, 0x873B, 2);  if (!(m->p & Zero)) return branch(m, 0x873D, 0x874B);
        return leave(m, 0x873D, Fallthrough);
    }

    case 0x873D: {
        fetch(m, 0x873D, 2);  m->a = nz(m, 0x0F);
        fetch(m, 0x873F, 3);  write8(m, kf_modeFlag_053B, m->a);
        fetch(m, 0x8742, 3);  m->x = nz(m, read8(m, kf_demoMode_0537));
        fetch(m, 0x8745, 2);  if (!(m->p & Zero)) return branch(m, 0x8747, 0x8777);
        return leave(m, 0x8747, Fallthrough);
    }

    case 0x8747: {
        fetch(m, 0x8747, 2);  write8(m, kf_ppuJob_0052, m->a);
        fetch(m, 0x8749, 2);  if (!(m->p & Zero)) return branch(m, 0x874B, 0x8777);
        return leave(m, 0x874B, Fallthrough);
    }

    case 0x874B: {
        fetch(m, 0x874B, 2);  m->a = nz(m, read8(m, kf_floorStartTimer_0037));
        fetch(m, 0x874D, 2);  if (!(m->p & Zero)) return branch(m, 0x874F, 0x8777);
        return leave(m, 0x874F, Fallthrough);
    }

    case 0x874F: {
        fetch(m, 0x874F, 2);  m->a = nz(m, 0x10);
        fetch(m, 0x8751, 2);  write8(m, kf_ppuJob_0052, m->a);
        // @8753 Enter play one NMI before the display receives the job that removes READY.
        fetch(m, 0x8753, 2);  { Word at = kf_gameMode_0051; Byte old = modify(m, at); write8(m, at, nz(m, old + 1)); }
        fetch(m, 0x8755, 2);  m->a = nz(m, 0x01);
        fetch(m, 0x8757, 2);  write8(m, kf_timerMode_006C, m->a);
        fetch(m, 0x8759, 3);  write8(m, kf_startHeld_0369, m->a);
        fetch(m, 0x875C, 2);  write8(m, kf_musicQueue_00FB, m->a);
        fetch(m, 0x875E, 2);  m->a = shift_right(m, m->a, false);
        fetch(m, 0x875F, 2);  write8(m, kf_floorBanner_0071, m->a);
        fetch(m, 0x8761, 2);  if (m->p & Zero) return branch(m, 0x8763, 0x8777);
        return leave(m, 0x8763, Fallthrough);
    }

    case 0x8763: {
        fetch(m, 0x8763, 2);  m->a = nz(m, read8(m, kf_timersFast_0021));
        fetch(m, 0x8765, 2);  if (!(m->p & Zero)) return branch(m, 0x8767, 0x876B);
        return leave(m, 0x8767, Fallthrough);
    }

    case 0x8767: {
        fetch(m, 0x8767, 2);  m->a = nz(m, 0x08);
        fetch(m, 0x8769, 2);  write8(m, kf_noiseSfxQueue_00FC, m->a);
        return leave(m, 0x876B, Fallthrough);
    }

    case 0x876B: {
        fetch(m, 0x876B, 2);  m->a = nz(m, 0x08);
        fetch(m, 0x876D, 2);  write8(m, kf_floorStartTimer_0037, m->a);
        fetch(m, 0x876F, 3);  write8(m, kf_playerFrameChanged_038F, m->a);
        fetch(m, 0x8772, 3);  m->a = nz(m, read8(m, indexed(m, kf_WalkInInput_811F, m->x, false)));
        fetch(m, 0x8775, 2);  write8(m, kf_playerInput_006A, m->a);
        return leave(m, 0x8777, Fallthrough);
    }

    case 0x8777: {
        fetch(m, 0x8777, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0x8779); read8(m, 0x8779);
        return leave(m, kf_UpdatePlayer_A482, Call); /* resumes at 0x877A unless redirected */
    }

    case 0x877A: {
        fetch(m, 0x877A, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0x877C); read8(m, 0x877C);
        return leave(m, kf_UpdatePlayerAction_A826, Call); /* resumes at 0x877D unless redirected */
    }

    case 0x877D: {
        fetch(m, 0x877D, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0x877F); read8(m, 0x877F);
        return leave(m, kf_UpdateFloorScroll_A696, Call); /* resumes at 0x8780 unless redirected */
    }

    case 0x8780: {
        fetch(m, 0x8780, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0x8782); read8(m, 0x8782);
        return leave(m, kf_WaitSprite0Hit_8E22, Call); /* resumes at 0x8783 unless redirected */
    }

    case 0x8783: {
        fetch(m, 0x8783, 3);  return leave(m, kf_SetPlayerFrameJob_A8EB, Jump);
    }

    case kf_PlayHandler_8786: {
        // @8786 Read input and update scrolling and actors. A pose redraw can skip the input handler while animation continues.
        fetch(m, 0x8786, 3);  m->a = nz(m, read8(m, kf_demoMode_0537));
        fetch(m, 0x8789, 2);  if (m->p & Zero) return branch(m, 0x878B, 0x8791);
        return leave(m, 0x878B, Fallthrough);
    }

    case 0x878B: {
        fetch(m, 0x878B, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0x878D); read8(m, 0x878D);
        return leave(m, kf_ReadDemoInput_8DE5, Call); /* resumes at 0x878E unless redirected */
    }

    case 0x878E: {
        fetch(m, 0x878E, 3);  return leave(m, 0x87B5, Jump);
    }

    case 0x8791: {
        fetch(m, 0x8791, 2);  m->a = nz(m, read8(m, kf_floor_005F));
        fetch(m, 0x8793, 2);  Byte rhs = 0x03; compare(m, m->a, rhs);
        fetch(m, 0x8795, 2);  if (m->a != rhs) return branch(m, 0x8797, 0x879A);
        return leave(m, 0x8797, Fallthrough);
    }

    case 0x8797: {
        fetch(m, 0x8797, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0x8799); read8(m, 0x8799);
        return leave(m, kf_DrawFloor4Sprites_BA3A, Call); /* resumes at 0x879A unless redirected */
    }

    case 0x879A: {
        fetch(m, 0x879A, 3);  m->a = nz(m, read8(m, kf_demoMode_0537));
        fetch(m, 0x879D, 2);  if (m->p & Zero) return branch(m, 0x879F, 0x87A5);
        return leave(m, 0x879F, Fallthrough);
    }

    case 0x879F: {
        fetch(m, 0x879F, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0x87A1); read8(m, 0x87A1);
        return leave(m, kf_ReadDemoInput_8DE5, Call); /* resumes at 0x87A2 unless redirected */
    }

    case 0x87A2: {
        fetch(m, 0x87A2, 3);  return leave(m, 0x87B5, Jump);
    }

    case 0x87A5: {
        fetch(m, 0x87A5, 3);  m->a = nz(m, read8(m, kf_paused_0366));
        fetch(m, 0x87A8, 3);  m->a = nz(m, m->a | read8(m, kf_pauseDelay_0367));
        fetch(m, 0x87AB, 2);  if (!(m->p & Zero)) return branch(m, 0x87AD, 0x87E0);
        return leave(m, 0x87AD, Fallthrough);
    }

    case 0x87AD: {
        fetch(m, 0x87AD, 2);  m->a = nz(m, read8(m, kf_currentPlayer_0055));
        fetch(m, 0x87AF, 2);  m->a = shift_left(m, m->a, false);
        fetch(m, 0x87B0, 2);  m->x = nz(m, m->a);
        fetch(m, 0x87B1, 2);  m->a = nz(m, read8(m, zp_index(m, kf_joypads_0014, m->x)));
        fetch(m, 0x87B3, 2);  write8(m, kf_playerInput_006A, m->a);
        return leave(m, 0x87B5, Fallthrough);
    }

    case 0x87B5: {
        fetch(m, 0x87B5, 3);  m->x = nz(m, read8(m, kf_lastPlayerAction_036F));
        fetch(m, 0x87B8, 3);  m->y = nz(m, read8(m, kf_lastPlayerPose_036E));
        fetch(m, 0x87BB, 2);  m->a = nz(m, read8(m, kf_playerAction_0069));
        fetch(m, 0x87BD, 3);  write8(m, kf_lastPlayerAction_036F, m->a);
        fetch(m, 0x87C0, 2);  m->a = nz(m, read8(m, kf_playerPose_0068));
        fetch(m, 0x87C2, 3);  write8(m, kf_lastPlayerPose_036E, m->a);
        fetch(m, 0x87C5, 2);  Byte rhs = read8(m, kf_playerAction_0069); compare(m, m->x, rhs);
        fetch(m, 0x87C7, 2);  if (m->x != rhs) return branch(m, 0x87C9, 0x87CD);
        return leave(m, 0x87C9, Fallthrough);
    }

    case 0x87C9: {
        fetch(m, 0x87C9, 2);  Byte rhs = read8(m, kf_playerPose_0068); compare(m, m->y, rhs);
        fetch(m, 0x87CB, 2);  if (m->y == rhs) return branch(m, 0x87CD, 0x87D2);
        return leave(m, 0x87CD, Fallthrough);
    }

    case 0x87CD: {
        fetch(m, 0x87CD, 2);  m->a = nz(m, 0x01);
        fetch(m, 0x87CF, 3);  write8(m, kf_playerFrameChanged_038F, m->a);
        return leave(m, 0x87D2, Fallthrough);
    }

    case 0x87D2: {
        fetch(m, 0x87D2, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0x87D4); read8(m, 0x87D4);
        return leave(m, kf_UpdateFloorScroll_A696, Call); /* resumes at 0x87D5 unless redirected */
    }

    case 0x87D5: {
        fetch(m, 0x87D5, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0x87D7); read8(m, 0x87D7);
        return leave(m, kf_UpdateObjects_ACDF, Call); /* resumes at 0x87D8 unless redirected */
    }

    case 0x87D8: {
        fetch(m, 0x87D8, 3);  m->a = nz(m, read8(m, kf_playerFrameChanged_038F));
        fetch(m, 0x87DB, 2);  if (!(m->p & Zero)) return branch(m, 0x87DD, 0x87E0);
        return leave(m, 0x87DD, Fallthrough);
    }

    case 0x87DD: {
        fetch(m, 0x87DD, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0x87DF); read8(m, 0x87DF);
        return leave(m, kf_UpdatePlayer_A482, Call); /* resumes at 0x87E0 unless redirected */
    }

    case 0x87E0: {
        fetch(m, 0x87E0, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0x87E2); read8(m, 0x87E2);
        return leave(m, kf_DrawKnives_C034, Call); /* resumes at 0x87E3 unless redirected */
    }

    case 0x87E3: {
        fetch(m, 0x87E3, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0x87E5); read8(m, 0x87E5);
        return leave(m, kf_DrawBoomerangs_D7FA, Call); /* resumes at 0x87E6 unless redirected */
    }

    case 0x87E6: {
        fetch(m, 0x87E6, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0x87E8); read8(m, 0x87E8);
        return leave(m, kf_DrawHitSparks_C1B9, Call); /* resumes at 0x87E9 unless redirected */
    }

    case 0x87E9: {
        fetch(m, 0x87E9, 2);  m->a = nz(m, read8(m, kf_floor_005F));
        fetch(m, 0x87EB, 2);  Byte rhs = 0x04; compare(m, m->a, rhs);
        fetch(m, 0x87ED, 2);  if (m->a != rhs) return branch(m, 0x87EF, 0x87F2);
        return leave(m, 0x87EF, Fallthrough);
    }

    case 0x87EF: {
        fetch(m, 0x87EF, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0x87F1); read8(m, 0x87F1);
        return leave(m, kf_DrawBoss5Part_D487, Call); /* resumes at 0x87F2 unless redirected */
    }

    case 0x87F2: {
        fetch(m, 0x87F2, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0x87F4); read8(m, 0x87F4);
        return leave(m, kf_DrawObjects_B2C8, Call); /* resumes at 0x87F5 unless redirected */
    }

    case 0x87F5: {
        fetch(m, 0x87F5, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0x87F7); read8(m, 0x87F7);
        return leave(m, kf_DrawFragments_B976, Call); /* resumes at 0x87F8 unless redirected */
    }

    case 0x87F8: {
        fetch(m, 0x87F8, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0x87FA); read8(m, 0x87FA);
        return leave(m, kf_RunFloorEvents_A936, Call); /* resumes at 0x87FB unless redirected */
    }

    case 0x87FB: {
        fetch(m, 0x87FB, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0x87FD); read8(m, 0x87FD);
        return leave(m, kf_WaitSprite0Hit_8E22, Call); /* resumes at 0x87FE unless redirected */
    }

    case 0x87FE: {
        fetch(m, 0x87FE, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0x8800); read8(m, 0x8800);
        return leave(m, kf_CheckExtraLife_CCE8, Call); /* resumes at 0x8801 unless redirected */
    }

    case 0x8801: {
        fetch(m, 0x8801, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0x8803); read8(m, 0x8803);
        return leave(m, kf_DrawEffects_B8FD, Call); /* resumes at 0x8804 unless redirected */
    }

    case 0x8804: {
        fetch(m, 0x8804, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0x8806); read8(m, 0x8806);
        return leave(m, kf_DrawScorePopups_C5FD, Call); /* resumes at 0x8807 unless redirected */
    }

    case 0x8807: {
        fetch(m, 0x8807, 3);  m->a = nz(m, read8(m, kf_paused_0366));
        fetch(m, 0x880A, 3);  m->a = nz(m, m->a | read8(m, kf_pauseDelay_0367));
        fetch(m, 0x880D, 2);  if (!(m->p & Zero)) return branch(m, 0x880F, 0x883D);
        return leave(m, 0x880F, Fallthrough);
    }

    case 0x880F: {
        fetch(m, 0x880F, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0x8811); read8(m, 0x8811);
        return leave(m, kf_UpdateEffects_B899, Call); /* resumes at 0x8812 unless redirected */
    }

    case 0x8812: {
        fetch(m, 0x8812, 3);  m->a = nz(m, read8(m, kf_playerHealth_04A6));
        fetch(m, 0x8815, 2);  if (m->p & Negative) return branch(m, 0x8817, 0x884F);
        return leave(m, 0x8817, Fallthrough);
    }

    case 0x8817: {
        fetch(m, 0x8817, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0x8819); read8(m, 0x8819);
        return leave(m, kf_SortSlotsByDistance_B9A4, Call); /* resumes at 0x881A unless redirected */
    }

    case 0x881A: {
        fetch(m, 0x881A, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0x881C); read8(m, 0x881C);
        return leave(m, kf_CheckBoomerangHits_C93D, Call); /* resumes at 0x881D unless redirected */
    }

    case 0x881D: {
        // @881D The frame counter selects boss hit checks on odd updates and player hit checks on even updates.
        fetch(m, 0x881D, 2);  m->a = nz(m, read8(m, kf_frameCounter_0049));
        fetch(m, 0x881F, 2);  m->a = shift_right(m, m->a, false);
        fetch(m, 0x8820, 2);  if (!(m->p & Carry)) return branch(m, 0x8822, 0x882B);
        return leave(m, 0x8822, Fallthrough);
    }

    case 0x8822: {
        fetch(m, 0x8822, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0x8824); read8(m, 0x8824);
        return leave(m, kf_CheckBossHits_C88C, Call); /* resumes at 0x8825 unless redirected */
    }

    case 0x8825: {
        fetch(m, 0x8825, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0x8827); read8(m, 0x8827);
        return leave(m, kf_CheckBoss5Hits_CD5A, Call); /* resumes at 0x8828 unless redirected */
    }

    case 0x8828: {
        fetch(m, 0x8828, 3);  return leave(m, 0x882E, Jump);
    }

    case 0x882B: {
        fetch(m, 0x882B, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0x882D); read8(m, 0x882D);
        return leave(m, kf_CheckPlayerHits_C208, Call); /* resumes at 0x882E unless redirected */
    }

    case 0x882E: {
        fetch(m, 0x882E, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0x8830); read8(m, 0x8830);
        return leave(m, kf_UpdatePlayerAction_A826, Call); /* resumes at 0x8831 unless redirected */
    }

    case 0x8831: {
        fetch(m, 0x8831, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0x8833); read8(m, 0x8833);
        return leave(m, kf_TickFloorTimer_C6FE, Call); /* resumes at 0x8834 unless redirected */
    }

    case 0x8834: {
        fetch(m, 0x8834, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0x8836); read8(m, 0x8836);
        return leave(m, kf_UpdateKnives_BFB2, Call); /* resumes at 0x8837 unless redirected */
    }

    case 0x8837: {
        fetch(m, 0x8837, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0x8839); read8(m, 0x8839);
        return leave(m, kf_UpdateBoomerangs_D697, Call); /* resumes at 0x883A unless redirected */
    }

    case 0x883A: {
        fetch(m, 0x883A, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0x883C); read8(m, 0x883C);
        return leave(m, kf_UpdateFragments_B789, Call); /* resumes at 0x883D unless redirected */
    }

    case 0x883D: {
        fetch(m, 0x883D, 3);  m->a = nz(m, read8(m, kf_playerFrameChanged_038F));
        fetch(m, 0x8840, 2);  if (m->p & Zero) return branch(m, 0x8842, 0x8848);
        return leave(m, 0x8842, Fallthrough);
    }

    case 0x8842: {
        fetch(m, 0x8842, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0x8844); read8(m, 0x8844);
        return leave(m, kf_SetPlayerFrameJob_A8EB, Call); /* resumes at 0x8845 unless redirected */
    }

    case 0x8845: {
        fetch(m, 0x8845, 3);  return leave(m, 0x8852, Jump);
    }

    case 0x8848: {
        fetch(m, 0x8848, 2);  m->a = nz(m, read8(m, kf_hudToggle_0070));
        fetch(m, 0x884A, 2);  if (!(m->p & Zero)) return branch(m, 0x884C, 0x8852);
        return leave(m, 0x884C, Fallthrough);
    }

    case 0x884C: {
        fetch(m, 0x884C, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0x884E); read8(m, 0x884E);
        return leave(m, kf_DrawPagePlaque_BAA5, Call); /* resumes at 0x884F unless redirected */
    }

    case 0x884F: {
        fetch(m, 0x884F, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0x8851); read8(m, 0x8851);
        return leave(m, kf_UpdateHud_C7AB, Call); /* resumes at 0x8852 unless redirected */
    }

    case 0x8852: {
        // @8852 A pending loss waits for both player slot 6 and the mode timer to clear before saving the score.
        fetch(m, 0x8852, 3);  m->a = nz(m, read8(m, kf_playerLost_0388));
        fetch(m, 0x8855, 2);  if (m->p & Zero) return branch(m, 0x8857, kf_RestartModeScriptRts_88CD);
        return leave(m, 0x8857, Fallthrough);
    }

    case 0x8857: {
        fetch(m, 0x8857, 2);  m->a = nz(m, read8(m, 0x0086));
        fetch(m, 0x8859, 2);  m->a = nz(m, m->a | read8(m, kf_modeWaitTimer_0036));
        fetch(m, 0x885B, 2);  if (m->p & Zero) return branch(m, 0x885D, 0x886C);
        return leave(m, 0x885D, Fallthrough);
    }

    case 0x885D: {
        fetch(m, 0x885D, 2);  Byte rhs = 0x0A; compare(m, m->a, rhs);
        fetch(m, 0x885F, 2);  if (m->a != rhs) return branch(m, 0x8861, kf_RestartModeScriptRts_88CD);
        return leave(m, 0x8861, Fallthrough);
    }

    case 0x8861: {
        fetch(m, 0x8861, 3);  m->a = nz(m, read8(m, kf_bossDmcSfx_048F));
        fetch(m, 0x8864, 2);  write8(m, kf_dmcSfxQueue_00FD, m->a);
        fetch(m, 0x8866, 2);  m->a = nz(m, 0x00);
        fetch(m, 0x8868, 3);  write8(m, kf_bossDmcSfx_048F, m->a);
        fetch(m, 0x886B, 2);  read8(m, 0x100 + m->sp); m->pc = pull_pc(m);
        read8(m, m->pc++); return SubReturn;
    }

    case 0x886C: {
        fetch(m, 0x886C, 2);  m->x = nz(m, read8(m, kf_currentPlayer_0055));
        fetch(m, 0x886E, 2);  if (m->p & Zero) return branch(m, 0x8870, 0x8872);
        return leave(m, 0x8870, Fallthrough);
    }

    case 0x8870: {
        fetch(m, 0x8870, 2);  m->x = nz(m, 0x07);
        return leave(m, 0x8872, Fallthrough);
    }

    case 0x8872: {
        fetch(m, 0x8872, 2);  m->y = nz(m, 0x00);
        return leave(m, 0x8874, Fallthrough);
    }

    case 0x8874: {
        fetch(m, 0x8874, 3);  m->a = nz(m, read8(m, indexed(m, kf_score_0530, m->y, false)));
        fetch(m, 0x8877, 3);  write8(m, indexed(m, kf_scoreP1_0500, m->x, true), m->a);
        fetch(m, 0x887A, 2);  m->y = nz(m, m->y + 1);
        fetch(m, 0x887B, 2);  m->x = nz(m, m->x + 1);
        fetch(m, 0x887C, 2);  Byte rhs = 0x07; compare(m, m->y, rhs);
        fetch(m, 0x887E, 2);  if (m->y < rhs) return branch(m, 0x8880, 0x8874);
        return leave(m, 0x8880, Fallthrough);
    }

    case 0x8880: {
        fetch(m, 0x8880, 2);  m->x = nz(m, read8(m, kf_currentPlayer_0055));
        // @8882 Spending the last life starts a 36-tick game over wait even if the other player still has lives.
        fetch(m, 0x8882, 2);  { Word at = zp_index(m, kf_lives_005C, m->x); Byte old = modify(m, at); write8(m, at, nz(m, old - 1)); }
        fetch(m, 0x8884, 2);  if (!(m->p & Zero)) return branch(m, 0x8886, 0x88A7);
        return leave(m, 0x8886, Fallthrough);
    }

    case 0x8886: {
        fetch(m, 0x8886, 2);  m->x = nz(m, 0x20);
        return leave(m, 0x8888, Fallthrough);
    }

    case 0x8888: {
        fetch(m, 0x8888, 3);  m->a = nz(m, read8(m, indexed(m, kf_GameOverText_8163, m->x, false)));
        fetch(m, 0x888B, 3);  write8(m, indexed(m, kf_ppuBufLen_0300, m->x, true), m->a);
        fetch(m, 0x888E, 2);  m->x = nz(m, m->x - 1);
        fetch(m, 0x888F, 2);  if (!(m->p & Negative)) return branch(m, 0x8891, 0x8888);
        return leave(m, 0x8891, Fallthrough);
    }

    case 0x8891: {
        fetch(m, 0x8891, 2);  m->x = nz(m, read8(m, kf_currentPlayer_0055));
        fetch(m, 0x8893, 2);  m->x = nz(m, m->x + 1);
        fetch(m, 0x8894, 3);  write8(m, 0x0305, m->x);
        fetch(m, 0x8897, 2);  m->a = nz(m, 0x10);
        fetch(m, 0x8899, 2);  write8(m, kf_musicQueue_00FB, m->a);
        fetch(m, 0x889B, 3);  write8(m, kf_modeFlag_053B, m->a);
        fetch(m, 0x889E, 2);  m->a = nz(m, 0x04);
        fetch(m, 0x88A0, 2);  write8(m, kf_gameMode_0051, m->a);
        fetch(m, 0x88A2, 2);  m->a = nz(m, 0x24);
        fetch(m, 0x88A4, 2);  write8(m, kf_modeWaitTimer_0036, m->a);
        fetch(m, 0x88A6, 2);  read8(m, 0x100 + m->sp); m->pc = pull_pc(m);
        read8(m, m->pc++); return SubReturn;
    }

    case 0x88A7: {
        fetch(m, 0x88A7, 2);  m->a = nz(m, read8(m, kf_gameSelect_0054));
        fetch(m, 0x88A9, 2);  m->a = nz(m, m->a & 0x02);
        fetch(m, 0x88AB, 2);  if (m->p & Zero) return branch(m, 0x88AD, kf_GoFloorStart_88B7);
        return leave(m, 0x88AD, Fallthrough);
    }

    case 0x88AD: {
        fetch(m, 0x88AD, 2);  m->a = nz(m, m->x);
        fetch(m, 0x88AE, 2);  m->a = nz(m, m->a ^ 0x01);
        fetch(m, 0x88B0, 2);  m->x = nz(m, m->a);
        fetch(m, 0x88B1, 2);  m->a = nz(m, read8(m, zp_index(m, kf_lives_005C, m->x)));
        fetch(m, 0x88B3, 2);  if (m->p & Zero) return branch(m, 0x88B5, kf_GoFloorStart_88B7);
        return leave(m, 0x88B5, Fallthrough);
    }

    case 0x88B5: {
        fetch(m, 0x88B5, 2);  write8(m, kf_currentPlayer_0055, m->x);
        return leave(m, kf_GoFloorStart_88B7, Fallthrough);
    }

    case kf_GoFloorStart_88B7: {
        // @88B7 Select mode 1 to load the current player record through the floor entrance script.
        fetch(m, 0x88B7, 2);  m->a = nz(m, 0x01);
        return leave(m, kf_SetGameMode_88B9, Fallthrough);
    }

    case kf_SetGameMode_88B9: {
        // @88B9 Select the mode in A and wait two slow ticks before running its setup script.
        fetch(m, 0x88B9, 2);  write8(m, kf_gameMode_0051, m->a);
        fetch(m, 0x88BB, 2);  m->a = nz(m, 0x02);
        fetch(m, 0x88BD, 2);  write8(m, kf_timersSlow_0035, m->a);
        return leave(m, kf_RestartModeScript_88BF, Fallthrough);
    }

    case kf_RestartModeScript_88BF: {
        // @88BF Blank the display, reset the script and pause flags, and keep the delay supplied by the caller.
        fetch(m, 0x88BF, 2);  m->a = nz(m, 0x00);
        fetch(m, 0x88C1, 2);  write8(m, kf_displayOn_0050, m->a);
        fetch(m, 0x88C3, 2);  write8(m, kf_modeStep_004F, m->a);
        fetch(m, 0x88C5, 3);  write8(m, kf_paused_0366, m->a);
        fetch(m, 0x88C8, 3);  write8(m, kf_pauseDelay_0367, m->a);
        fetch(m, 0x88CB, 2);  write8(m, kf_scriptInitDone_006F, m->a);
        return leave(m, kf_RestartModeScriptRts_88CD, Fallthrough);
    }

    case kf_RestartModeScriptRts_88CD: {
        // @88CD Play also exits here without spending a life when no loss is pending or the fall is still in progress.
        fetch(m, 0x88CD, 2);  read8(m, 0x100 + m->sp); m->pc = pull_pc(m);
        read8(m, m->pc++); return SubReturn;
    }

    case kf_CheckPause_88CE: {
        // @88CE Outside demos and final game over, Start toggles pause and locks the button latch for 40 frames.
        fetch(m, 0x88CE, 3);  m->a = nz(m, read8(m, kf_demoMode_0537));
        fetch(m, 0x88D1, 2);  if (!(m->p & Zero)) return branch(m, 0x88D3, 0x8905);
        return leave(m, 0x88D3, Fallthrough);
    }

    case 0x88D3: {
        fetch(m, 0x88D3, 2);  m->a = nz(m, read8(m, kf_gameMode_0051));
        fetch(m, 0x88D5, 2);  Byte rhs = 0x04; compare(m, m->a, rhs);
        fetch(m, 0x88D7, 2);  if (m->a != rhs) return branch(m, 0x88D9, 0x88DF);
        return leave(m, 0x88D9, Fallthrough);
    }

    case 0x88D9: {
        fetch(m, 0x88D9, 2);  m->a = nz(m, read8(m, kf_lives_005C));
        fetch(m, 0x88DB, 2);  m->a = nz(m, m->a | read8(m, 0x005D));
        fetch(m, 0x88DD, 2);  if (m->p & Zero) return branch(m, 0x88DF, 0x8905);
        return leave(m, 0x88DF, Fallthrough);
    }

    case 0x88DF: {
        fetch(m, 0x88DF, 3);  m->a = nz(m, read8(m, kf_pauseDelay_0367));
        fetch(m, 0x88E2, 2);  if (!(m->p & Zero)) return branch(m, 0x88E4, 0x8902);
        return leave(m, 0x88E4, Fallthrough);
    }

    case 0x88E4: {
        fetch(m, 0x88E4, 2);  m->a = nz(m, read8(m, 0x0015));
        fetch(m, 0x88E6, 2);  m->a = nz(m, m->a & 0x10);
        fetch(m, 0x88E8, 2);  if (m->p & Zero) return branch(m, 0x88EA, 0x8906);
        return leave(m, 0x88EA, Fallthrough);
    }

    case 0x88EA: {
        fetch(m, 0x88EA, 3);  m->a = nz(m, read8(m, kf_startHeld_0369));
        fetch(m, 0x88ED, 2);  if (!(m->p & Zero)) return branch(m, 0x88EF, 0x8906);
        return leave(m, 0x88EF, Fallthrough);
    }

    case 0x88EF: {
        fetch(m, 0x88EF, 2);  m->a = nz(m, 0x80);
        fetch(m, 0x88F1, 3);  write8(m, kf_startHeld_0369, m->a);
        fetch(m, 0x88F4, 3);  m->a = nz(m, read8(m, kf_paused_0366));
        fetch(m, 0x88F7, 2);  m->a = nz(m, m->a ^ 0x01);
        fetch(m, 0x88F9, 3);  write8(m, kf_paused_0366, m->a);
        fetch(m, 0x88FC, 2);  if (!(m->p & Zero)) return branch(m, 0x88FE, 0x890A);
        return leave(m, 0x88FE, Fallthrough);
    }

    case 0x88FE: {
        fetch(m, 0x88FE, 2);  m->a = nz(m, 0x80);
        fetch(m, 0x8900, 2);  if (!(m->p & Zero)) return branch(m, 0x8902, 0x890C);
        return leave(m, 0x8902, Fallthrough);
    }

    case 0x8902: {
        fetch(m, 0x8902, 3);  { Word at = kf_pauseDelay_0367; Byte old = modify(m, at); write8(m, at, nz(m, old - 1)); }
        return leave(m, 0x8905, Fallthrough);
    }

    case 0x8905: {
        fetch(m, 0x8905, 2);  read8(m, 0x100 + m->sp); m->pc = pull_pc(m);
        read8(m, m->pc++); return SubReturn;
    }

    case 0x8906: {
        fetch(m, 0x8906, 3);  write8(m, kf_startHeld_0369, m->a);
        fetch(m, 0x8909, 2);  read8(m, 0x100 + m->sp); m->pc = pull_pc(m);
        read8(m, m->pc++); return SubReturn;
    }

    case 0x890A: {
        fetch(m, 0x890A, 2);  m->a = nz(m, 0x40);
        return leave(m, 0x890C, Fallthrough);
    }

    case 0x890C: {
        fetch(m, 0x890C, 2);  write8(m, kf_musicQueue_00FB, m->a);
        fetch(m, 0x890E, 2);  m->a = nz(m, 0x28);
        fetch(m, 0x8910, 3);  write8(m, kf_pauseDelay_0367, m->a);
        return leave(m, kf_CheckPauseRts_8913, Fallthrough);
    }

    case kf_CheckPauseRts_8913: {
        // @8913 Game over shares this exit while its countdown is still running, leaving the current player unchanged.
        fetch(m, 0x8913, 2);  read8(m, 0x100 + m->sp); m->pc = pull_pc(m);
        read8(m, m->pc++); return SubReturn;
    }

    case kf_GameOverHandler_8914: {
        // @8914 A fresh Start dismisses game over early only when both players are out of lives.
        fetch(m, 0x8914, 3);  m->a = nz(m, read8(m, 0x2002));
        fetch(m, 0x8917, 2);  m->a = nz(m, m->a & 0x40);
        fetch(m, 0x8919, 2);  if (!(m->p & Zero)) return branch(m, 0x891B, kf_GameOverHandler_8914);
        return leave(m, 0x891B, Fallthrough);
    }

    case 0x891B: {
        fetch(m, 0x891B, 2);  m->a = nz(m, read8(m, kf_floor_005F));
        fetch(m, 0x891D, 2);  Byte rhs = 0x03; compare(m, m->a, rhs);
        fetch(m, 0x891F, 2);  if (m->a != rhs) return branch(m, 0x8921, 0x8924);
        return leave(m, 0x8921, Fallthrough);
    }

    case 0x8921: {
        fetch(m, 0x8921, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0x8923); read8(m, 0x8923);
        return leave(m, kf_DrawFloor4Sprites_BA3A, Call); /* resumes at 0x8924 unless redirected */
    }

    case 0x8924: {
        fetch(m, 0x8924, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0x8926); read8(m, 0x8926);
        return leave(m, kf_WaitSprite0Hit_8E22, Call); /* resumes at 0x8927 unless redirected */
    }

    case 0x8927: {
        fetch(m, 0x8927, 2);  m->a = nz(m, read8(m, kf_lives_005C));
        fetch(m, 0x8929, 2);  m->a = nz(m, m->a | read8(m, 0x005D));
        fetch(m, 0x892B, 2);  if (!(m->p & Zero)) return branch(m, 0x892D, 0x893B);
        return leave(m, 0x892D, Fallthrough);
    }

    case 0x892D: {
        fetch(m, 0x892D, 2);  m->a = nz(m, read8(m, kf_joypads_0014));
        fetch(m, 0x892F, 2);  m->a = nz(m, m->a & 0x10);
        fetch(m, 0x8931, 2);  if (m->p & Zero) return branch(m, 0x8933, 0x8938);
        return leave(m, 0x8933, Fallthrough);
    }

    case 0x8933: {
        fetch(m, 0x8933, 3);  m->a = nz(m, read8(m, kf_modeFlag_053B));
        fetch(m, 0x8936, 2);  if (m->p & Zero) return branch(m, 0x8938, kf_BackToTitle_894F);
        return leave(m, 0x8938, Fallthrough);
    }

    case 0x8938: {
        fetch(m, 0x8938, 3);  write8(m, kf_modeFlag_053B, m->a);
        return leave(m, 0x893B, Fallthrough);
    }

    case 0x893B: {
        fetch(m, 0x893B, 2);  m->a = nz(m, read8(m, kf_modeWaitTimer_0036));
        fetch(m, 0x893D, 2);  if (!(m->p & Zero)) return branch(m, 0x893F, kf_CheckPauseRts_8913);
        return leave(m, 0x893F, Fallthrough);
    }

    case 0x893F: {
        fetch(m, 0x893F, 2);  m->a = nz(m, read8(m, kf_lives_005C));
        fetch(m, 0x8941, 2);  m->a = nz(m, m->a | read8(m, 0x005D));
        fetch(m, 0x8943, 2);  if (m->p & Zero) return branch(m, 0x8945, kf_BackToTitle_894F);
        return leave(m, 0x8945, Fallthrough);
    }

    case 0x8945: {
        fetch(m, 0x8945, 2);  m->a = nz(m, read8(m, kf_currentPlayer_0055));
        fetch(m, 0x8947, 2);  m->a = nz(m, m->a ^ 0x01);
        fetch(m, 0x8949, 2);  write8(m, kf_currentPlayer_0055, m->a);
        fetch(m, 0x894B, 2);  m->x = nz(m, m->a);
        fetch(m, 0x894C, 3);  return leave(m, kf_GoFloorStart_88B7, Jump);
    }

    case kf_BackToTitle_894F: {
        // @894F Clear the demo flag and start title setup with a delay that the demo button path shortens.
        fetch(m, 0x894F, 2);  m->a = nz(m, 0x00);
        fetch(m, 0x8951, 3);  write8(m, kf_demoMode_0537, m->a);
        fetch(m, 0x8954, 3);  return leave(m, kf_SetGameMode_88B9, Jump);
    }

    case kf_ScriptPaletteAll_8957: {
        // @8957 Select the full palette at $DBB8 for the intermission before the floor rows are queued.
        fetch(m, 0x8957, 2);  m->a = nz(m, 0x19);
        fetch(m, 0x8959, 2);  write8(m, kf_ppuJob_0052, m->a);
        fetch(m, 0x895B, 2);  read8(m, 0x100 + m->sp); m->pc = pull_pc(m);
        read8(m, m->pc++); return SubReturn;
    }

    case kf_SylviaSceneInit_895C: {
        // @895C Set scroll to $C0 on nametable 1, install sprite 0 and spawn Sylvia with 44 slow ticks on the scene clock.
        fetch(m, 0x895C, 2);  m->a = nz(m, 0x11);
        fetch(m, 0x895E, 2);  write8(m, kf_ppuJob_0052, m->a);
        fetch(m, 0x8960, 2);  m->a = nz(m, 0x01);
        fetch(m, 0x8962, 2);  write8(m, kf_scrollNametable_0061, m->a);
        fetch(m, 0x8964, 2);  m->a = nz(m, 0xC0);
        fetch(m, 0x8966, 2);  write8(m, kf_scrollX_0012, m->a);
        fetch(m, 0x8968, 2);  m->x = nz(m, 0x03);
        return leave(m, 0x896A, Fallthrough);
    }

    case 0x896A: {
        fetch(m, 0x896A, 3);  m->a = nz(m, read8(m, indexed(m, kf_SylviaSprite0_8152, m->x, false)));
        fetch(m, 0x896D, 3);  write8(m, indexed(m, kf_oamBuffer_0200, m->x, true), m->a);
        fetch(m, 0x8970, 2);  m->x = nz(m, m->x - 1);
        fetch(m, 0x8971, 2);  if (!(m->p & Negative)) return branch(m, 0x8973, 0x896A);
        return leave(m, 0x8973, Fallthrough);
    }

    case 0x8973: {
        fetch(m, 0x8973, 2);  m->a = nz(m, 0x2C);
        fetch(m, 0x8975, 2);  write8(m, 0x0039, m->a);
        fetch(m, 0x8977, 3);  return leave(m, kf_SpawnSylvia_BB48, Jump);
    }

    case kf_SylviaHandler_897A: {
        // @897A After the sprite 0 hit, change scroll and check for the job $13 cue at $39 = $10 and $20 = $01.
        fetch(m, 0x897A, 2);  m->a = nz(m, 0x10);
        fetch(m, 0x897C, 2);  write8(m, kf_sprLenA_004B, m->a);
        fetch(m, 0x897E, 2);  m->a = nz(m, 0x00);
        fetch(m, 0x8980, 2);  write8(m, kf_sprLenB_004C, m->a);
        fetch(m, 0x8982, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0x8984); read8(m, 0x8984);
        return leave(m, kf_DrawObjects_B2C8, Call); /* resumes at 0x8985 unless redirected */
    }

    case 0x8985: {
        fetch(m, 0x8985, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0x8987); read8(m, 0x8987);
        return leave(m, kf_BuildOam_8A03, Call); /* resumes at 0x8988 unless redirected */
    }

    case 0x8988: {
        fetch(m, 0x8988, 3);  m->a = nz(m, read8(m, 0x2002));
        fetch(m, 0x898B, 2);  m->a = nz(m, m->a & 0x40);
        fetch(m, 0x898D, 2);  if (m->p & Zero) return branch(m, 0x898F, 0x8988);
        return leave(m, 0x898F, Fallthrough);
    }

    case 0x898F: {
        fetch(m, 0x898F, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0x8991); read8(m, 0x8991);
        return leave(m, kf_SetGameScroll_8E85, Call); /* resumes at 0x8992 unless redirected */
    }

    case 0x8992: {
        fetch(m, 0x8992, 2);  m->a = nz(m, read8(m, kf_sceneTimer_0038));
        fetch(m, 0x8994, 2);  if (!(m->p & Zero)) return branch(m, 0x8996, 0x899E);
        return leave(m, 0x8996, Fallthrough);
    }

    case 0x8996: {
        fetch(m, 0x8996, 2);  m->a = nz(m, 0x05);
        fetch(m, 0x8998, 2);  write8(m, kf_sceneTimer_0038, m->a);
        fetch(m, 0x899A, 2);  m->a = nz(m, 0x10);
        fetch(m, 0x899C, 2);  write8(m, kf_dmcSfxQueue_00FD, m->a);
        return leave(m, 0x899E, Fallthrough);
    }

    case 0x899E: {
        fetch(m, 0x899E, 2);  m->a = nz(m, read8(m, 0x0039));
        fetch(m, 0x89A0, 2);  Byte rhs = 0x10; compare(m, m->a, rhs);
        fetch(m, 0x89A2, 2);  if (m->a != rhs) return branch(m, 0x89A4, kf_SylviaSceneAnimate_89C6);
        return leave(m, 0x89A4, Fallthrough);
    }

    case 0x89A4: {
        fetch(m, 0x89A4, 2);  m->a = nz(m, read8(m, kf_timerTick_0020));
        fetch(m, 0x89A6, 2);  Byte rhs = 0x01; compare(m, m->a, rhs);
        fetch(m, 0x89A8, 2);  if (m->a != rhs) return branch(m, 0x89AA, kf_SylviaSceneAnimate_89C6);
        return leave(m, 0x89AA, Fallthrough);
    }

    case 0x89AA: {
        fetch(m, 0x89AA, 2);  m->a = nz(m, 0x13);
        fetch(m, 0x89AC, 2);  write8(m, kf_ppuJob_0052, m->a);
        fetch(m, 0x89AE, 2);  m->y = nz(m, 0x6F);
        fetch(m, 0x89B0, 2);  m->a = nz(m, 0xC8);
        fetch(m, 0x89B2, 2);  m->x = nz(m, 0x04);
        return leave(m, kf_PutSylviaSprites_89B4, Fallthrough);
    }

    case kf_PutSylviaSprites_89B4: {
        // @89B4 Write tile $F5 to one OAM entry at $0208 plus X, taking the horizontal coordinate from A and vertical byte from Y.
        fetch(m, 0x89B4, 3);  write8(m, indexed(m, 0x020B, m->x, true), m->a);
        fetch(m, 0x89B7, 2);  m->a = nz(m, m->y);
        fetch(m, 0x89B8, 3);  write8(m, indexed(m, 0x0208, m->x, true), m->a);
        fetch(m, 0x89BB, 2);  m->a = nz(m, 0xF5);
        fetch(m, 0x89BD, 3);  write8(m, indexed(m, 0x0209, m->x, true), m->a);
        fetch(m, 0x89C0, 2);  m->a = nz(m, 0x02);
        fetch(m, 0x89C2, 3);  write8(m, indexed(m, 0x020A, m->x, true), m->a);
        return leave(m, kf_PutSylviaSpritesRts_89C5, Fallthrough);
    }

    case kf_PutSylviaSpritesRts_89C5: {
        // @89C5 The animation also branches here while $39 is nonzero, postponing the next floor entrance.
        fetch(m, 0x89C5, 2);  read8(m, 0x100 + m->sp); m->pc = pull_pc(m);
        read8(m, m->pc++); return SubReturn;
    }

    case kf_SylviaSceneAnimate_89C6: {
        // @89C6 When $21 expires, toggle the pose, restart its 6-frame timer and skip the scene timeout check this update.
        fetch(m, 0x89C6, 2);  m->a = nz(m, read8(m, kf_timersFast_0021));
        fetch(m, 0x89C8, 2);  if (!(m->p & Zero)) return branch(m, 0x89CA, 0x89D7);
        return leave(m, 0x89CA, Fallthrough);
    }

    case 0x89CA: {
        fetch(m, 0x89CA, 2);  m->a = nz(m, 0x06);
        fetch(m, 0x89CC, 2);  write8(m, kf_timersFast_0021, m->a);
        fetch(m, 0x89CE, 2);  m->a = nz(m, read8(m, kf_playerPose_0068));
        fetch(m, 0x89D0, 2);  m->a = nz(m, m->a ^ 0x01);
        fetch(m, 0x89D2, 2);  write8(m, kf_playerPose_0068, m->a);
        fetch(m, 0x89D4, 3);  return leave(m, kf_SetPlayerFrameJob_A8EB, Jump);
    }

    case 0x89D7: {
        fetch(m, 0x89D7, 2);  m->a = nz(m, read8(m, 0x0026));
        fetch(m, 0x89D9, 2);  if (!(m->p & Zero)) return branch(m, 0x89DB, 0x89FC);
        return leave(m, 0x89DB, Fallthrough);
    }

    case 0x89DB: {
        fetch(m, 0x89DB, 2);  m->a = nz(m, 0x0C);
        fetch(m, 0x89DD, 2);  write8(m, 0x0026, m->a);
        fetch(m, 0x89DF, 3);  m->a = nz(m, read8(m, kf_modeFlag_053B));
        fetch(m, 0x89E2, 2);  m->a = nz(m, m->a ^ 0x01);
        fetch(m, 0x89E4, 3);  write8(m, kf_modeFlag_053B, m->a);
        fetch(m, 0x89E7, 2);  if (!(m->p & Zero)) return branch(m, 0x89E9, 0x89EF);
        return leave(m, 0x89E9, Fallthrough);
    }

    case 0x89E9: {
        fetch(m, 0x89E9, 2);  m->a = nz(m, 0x12);
        fetch(m, 0x89EB, 2);  m->y = nz(m, 0x6F);
        fetch(m, 0x89ED, 2);  if (!(m->p & Zero)) return branch(m, 0x89EF, 0x89F3);
        return leave(m, 0x89EF, Fallthrough);
    }

    case 0x89EF: {
        fetch(m, 0x89EF, 2);  m->a = nz(m, 0x14);
        fetch(m, 0x89F1, 2);  m->y = nz(m, 0xF8);
        return leave(m, 0x89F3, Fallthrough);
    }

    case 0x89F3: {
        fetch(m, 0x89F3, 2);  write8(m, kf_ppuJob_0052, m->a);
        fetch(m, 0x89F5, 2);  m->a = nz(m, 0x58);
        fetch(m, 0x89F7, 2);  m->x = nz(m, 0x00);
        fetch(m, 0x89F9, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0x89FB); read8(m, 0x89FB);
        return leave(m, kf_PutSylviaSprites_89B4, Call); /* resumes at 0x89FC unless redirected */
    }

    case 0x89FC: {
        fetch(m, 0x89FC, 2);  m->a = nz(m, read8(m, 0x0039));
        fetch(m, 0x89FE, 2);  if (!(m->p & Zero)) return branch(m, 0x8A00, kf_PutSylviaSpritesRts_89C5);
        return leave(m, 0x8A00, Fallthrough);
    }

    case 0x8A00: {
        fetch(m, 0x8A00, 3);  return leave(m, kf_GoFloorStart_88B7, Jump);
    }

    case kf_BuildOam_8A03: {
        // @8A03 Reserve the first 6 sprites, swap lists A and B on alternate frame counts, then append C and clear the lengths.
        fetch(m, 0x8A03, 2);  m->a = nz(m, 0x18);
        fetch(m, 0x8A05, 2);  write8(m, kf_oamIndex_004E, m->a);
        fetch(m, 0x8A07, 2);  m->a = nz(m, read8(m, kf_frameCounter_0049));
        fetch(m, 0x8A09, 2);  m->a = shift_right(m, m->a, false);
        fetch(m, 0x8A0A, 2);  if (!(m->p & Carry)) return branch(m, 0x8A0C, 0x8A18);
        return leave(m, 0x8A0C, Fallthrough);
    }

    case 0x8A0C: {
        fetch(m, 0x8A0C, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0x8A0E); read8(m, 0x8A0E);
        return leave(m, kf_CopySprListA_8A2E, Call); /* resumes at 0x8A0F unless redirected */
    }

    case 0x8A0F: {
        fetch(m, 0x8A0F, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0x8A11); read8(m, 0x8A11);
        return leave(m, kf_CopySprListB_8A4D, Call); /* resumes at 0x8A12 unless redirected */
    }

    case 0x8A12: {
        fetch(m, 0x8A12, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0x8A14); read8(m, 0x8A14);
        return leave(m, kf_CopySprListC_8A6C, Call); /* resumes at 0x8A15 unless redirected */
    }

    case 0x8A15: {
        fetch(m, 0x8A15, 3);  return leave(m, 0x8A25, Jump);
    }

    case 0x8A18: {
        fetch(m, 0x8A18, 2);
        fetch(m, 0x8A19, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0x8A1B); read8(m, 0x8A1B);
        return leave(m, kf_CopySprListB_8A4D, Call); /* resumes at 0x8A1C unless redirected */
    }

    case 0x8A1C: {
        fetch(m, 0x8A1C, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0x8A1E); read8(m, 0x8A1E);
        return leave(m, kf_CopySprListA_8A2E, Call); /* resumes at 0x8A1F unless redirected */
    }

    case 0x8A1F: {
        fetch(m, 0x8A1F, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0x8A21); read8(m, 0x8A21);
        return leave(m, kf_CopySprListC_8A6C, Call); /* resumes at 0x8A22 unless redirected */
    }

    case 0x8A22: {
        fetch(m, 0x8A22, 3);  return leave(m, 0x8A25, Jump);
    }

    case 0x8A25: {
        fetch(m, 0x8A25, 2);  m->a = nz(m, 0x00);
        fetch(m, 0x8A27, 2);  write8(m, kf_sprLenA_004B, m->a);
        fetch(m, 0x8A29, 2);  write8(m, kf_sprLenB_004C, m->a);
        fetch(m, 0x8A2B, 2);  write8(m, kf_sprLenC_004D, m->a);
        fetch(m, 0x8A2D, 2);  read8(m, 0x100 + m->sp); m->pc = pull_pc(m);
        read8(m, m->pc++); return SubReturn;
    }

    case kf_CopySprListA_8A2E: {
        // @8A2E Append list A from $0600 using the length at $4B. Check the $FC limit after each write to the OAM buffer.
        fetch(m, 0x8A2E, 2);  m->x = nz(m, read8(m, kf_oamIndex_004E));
        fetch(m, 0x8A30, 2);  m->y = nz(m, 0x00);
        fetch(m, 0x8A32, 2);  m->a = nz(m, read8(m, kf_sprLenA_004B));
        fetch(m, 0x8A34, 2);  if (m->p & Zero) return branch(m, 0x8A36, 0x8A4A);
        return leave(m, 0x8A36, Fallthrough);
    }

    case 0x8A36: {
        fetch(m, 0x8A36, 3);  m->a = nz(m, read8(m, indexed(m, kf_sprListA_0600, m->y, false)));
        fetch(m, 0x8A39, 3);  write8(m, indexed(m, kf_oamBuffer_0200, m->x, true), m->a);
        fetch(m, 0x8A3C, 2);  m->x = nz(m, m->x + 1);
        fetch(m, 0x8A3D, 2);  Byte rhs = 0xFC; compare(m, m->x, rhs);
        fetch(m, 0x8A3F, 2);  if (m->x >= rhs) return branch(m, 0x8A41, 0x8A4A);
        return leave(m, 0x8A41, Fallthrough);
    }

    case 0x8A41: {
        fetch(m, 0x8A41, 2);  m->a = nz(m, m->y);
        fetch(m, 0x8A42, 2);  m->p &= ~Carry;
        fetch(m, 0x8A43, 2);  m->a = add_carry(m, 0x01);
        fetch(m, 0x8A45, 2);  m->y = nz(m, m->a);
        fetch(m, 0x8A46, 2);  Byte rhs = read8(m, kf_sprLenA_004B); compare(m, m->y, rhs);
        fetch(m, 0x8A48, 2);  if (m->y != rhs) return branch(m, 0x8A4A, 0x8A36);
        return leave(m, 0x8A4A, Fallthrough);
    }

    case 0x8A4A: {
        fetch(m, 0x8A4A, 2);  write8(m, kf_oamIndex_004E, m->x);
        fetch(m, 0x8A4C, 2);  read8(m, 0x100 + m->sp); m->pc = pull_pc(m);
        read8(m, m->pc++); return SubReturn;
    }

    case kf_CopySprListB_8A4D: {
        // @8A4D Use the length at $4C to append list B from $06D0. Even at offset $FC a nonempty list writes its first byte.
        fetch(m, 0x8A4D, 2);  m->x = nz(m, read8(m, kf_oamIndex_004E));
        fetch(m, 0x8A4F, 2);  m->y = nz(m, 0x00);
        fetch(m, 0x8A51, 2);  m->a = nz(m, read8(m, kf_sprLenB_004C));
        fetch(m, 0x8A53, 2);  if (m->p & Zero) return branch(m, 0x8A55, 0x8A69);
        return leave(m, 0x8A55, Fallthrough);
    }

    case 0x8A55: {
        fetch(m, 0x8A55, 3);  m->a = nz(m, read8(m, indexed(m, kf_sprListB_06D0, m->y, false)));
        fetch(m, 0x8A58, 3);  write8(m, indexed(m, kf_oamBuffer_0200, m->x, true), m->a);
        fetch(m, 0x8A5B, 2);  m->x = nz(m, m->x + 1);
        fetch(m, 0x8A5C, 2);  Byte rhs = 0xFC; compare(m, m->x, rhs);
        fetch(m, 0x8A5E, 2);  if (m->x >= rhs) return branch(m, 0x8A60, 0x8A69);
        return leave(m, 0x8A60, Fallthrough);
    }

    case 0x8A60: {
        fetch(m, 0x8A60, 2);  m->a = nz(m, m->y);
        fetch(m, 0x8A61, 2);  m->p &= ~Carry;
        fetch(m, 0x8A62, 2);  m->a = add_carry(m, 0x01);
        fetch(m, 0x8A64, 2);  m->y = nz(m, m->a);
        fetch(m, 0x8A65, 2);  Byte rhs = read8(m, kf_sprLenB_004C); compare(m, m->y, rhs);
        fetch(m, 0x8A67, 2);  if (m->y != rhs) return branch(m, 0x8A69, 0x8A55);
        return leave(m, 0x8A69, Fallthrough);
    }

    case 0x8A69: {
        fetch(m, 0x8A69, 2);  write8(m, kf_oamIndex_004E, m->x);
        fetch(m, 0x8A6B, 2);  read8(m, 0x100 + m->sp); m->pc = pull_pc(m);
        read8(m, m->pc++); return SubReturn;
    }

    case kf_CopySprListC_8A6C: {
        // @8A6C After list C, fill the rest of the OAM page with the byte at $052F, even when the list was empty.
        fetch(m, 0x8A6C, 2);  m->x = nz(m, read8(m, kf_oamIndex_004E));
        fetch(m, 0x8A6E, 2);  m->y = nz(m, 0x00);
        fetch(m, 0x8A70, 2);  m->a = nz(m, read8(m, kf_sprLenC_004D));
        fetch(m, 0x8A72, 2);  if (m->p & Zero) return branch(m, 0x8A74, 0x8A8A);
        return leave(m, 0x8A74, Fallthrough);
    }

    case 0x8A74: {
        fetch(m, 0x8A74, 3);  m->a = nz(m, read8(m, indexed(m, kf_sprListC_0730, m->y, false)));
        fetch(m, 0x8A77, 3);  write8(m, indexed(m, kf_oamBuffer_0200, m->x, true), m->a);
        fetch(m, 0x8A7A, 2);  m->x = nz(m, m->x + 1);
        fetch(m, 0x8A7B, 2);  Byte rhs = 0xFC; compare(m, m->x, rhs);
        fetch(m, 0x8A7D, 2);  if (m->x >= rhs) return branch(m, 0x8A7F, 0x8A88);
        return leave(m, 0x8A7F, Fallthrough);
    }

    case 0x8A7F: {
        fetch(m, 0x8A7F, 2);  m->a = nz(m, m->y);
        fetch(m, 0x8A80, 2);  m->p &= ~Carry;
        fetch(m, 0x8A81, 2);  m->a = add_carry(m, 0x01);
        fetch(m, 0x8A83, 2);  m->y = nz(m, m->a);
        fetch(m, 0x8A84, 2);  Byte rhs = read8(m, kf_sprLenC_004D); compare(m, m->y, rhs);
        fetch(m, 0x8A86, 2);  if (m->y != rhs) return branch(m, 0x8A88, 0x8A74);
        return leave(m, 0x8A88, Fallthrough);
    }

    case 0x8A88: {
        fetch(m, 0x8A88, 2);  write8(m, kf_oamIndex_004E, m->x);
        return leave(m, 0x8A8A, Fallthrough);
    }

    case 0x8A8A: {
        fetch(m, 0x8A8A, 2);  m->x = nz(m, read8(m, kf_oamIndex_004E));
        fetch(m, 0x8A8C, 2);  m->y = nz(m, 0x00);
        fetch(m, 0x8A8E, 2);  m->a = nz(m, read8(m, 0x0000));
        fetch(m, 0x8A90, 2);  if (!(m->p & Zero)) return branch(m, 0x8A92, 0x8A92);
        return leave(m, 0x8A92, Fallthrough);
    }

    case 0x8A92: {
        fetch(m, 0x8A92, 3);  m->a = nz(m, read8(m, indexed(m, kf_oamFillByte_052F, m->y, false)));
        fetch(m, 0x8A95, 3);  write8(m, indexed(m, kf_oamBuffer_0200, m->x, true), m->a);
        fetch(m, 0x8A98, 2);  m->a = nz(m, m->x);
        fetch(m, 0x8A99, 2);  m->p &= ~Carry;
        fetch(m, 0x8A9A, 2);  m->a = add_carry(m, 0x01);
        fetch(m, 0x8A9C, 2);  m->x = nz(m, m->a);
        fetch(m, 0x8A9D, 2);  m->a = nz(m, m->y);
        fetch(m, 0x8A9E, 2);  m->p &= ~Carry;
        fetch(m, 0x8A9F, 2);  m->a = add_carry(m, 0x00);
        fetch(m, 0x8AA1, 2);  m->y = nz(m, m->a);
        fetch(m, 0x8AA2, 2);  Byte rhs = 0x00; compare(m, m->x, rhs);
        fetch(m, 0x8AA4, 2);  if (m->x != rhs) return branch(m, 0x8AA6, 0x8A92);
        return leave(m, 0x8AA6, Fallthrough);
    }

    case 0x8AA6: {
        fetch(m, 0x8AA6, 2);  read8(m, 0x100 + m->sp); m->pc = pull_pc(m);
        read8(m, m->pc++); return SubReturn;
    }

    case kf_FloorClearHandler_8AA7: {
        // @8AA7 Pause and its 40-frame lock freeze the stair step while the extra life check and drawing still run.
        fetch(m, 0x8AA7, 3);  m->a = nz(m, read8(m, kf_paused_0366));
        fetch(m, 0x8AAA, 3);  m->a = nz(m, m->a | read8(m, kf_pauseDelay_0367));
        fetch(m, 0x8AAD, 2);  if (!(m->p & Zero)) return branch(m, 0x8AAF, 0x8AB2);
        return leave(m, 0x8AAF, Fallthrough);
    }

    case 0x8AAF: {
        fetch(m, 0x8AAF, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0x8AB1); read8(m, 0x8AB1);
        return leave(m, kf_RunFloorClearStep_8AD6, Call); /* resumes at 0x8AB2 unless redirected */
    }

    case 0x8AB2: {
        // @8AB2 Place list A sprites with a stored Y below 108 px behind opaque background pixels before building OAM.
        fetch(m, 0x8AB2, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0x8AB4); read8(m, 0x8AB4);
        return leave(m, kf_CheckExtraLife_CCE8, Call); /* resumes at 0x8AB5 unless redirected */
    }

    case 0x8AB5: {
        fetch(m, 0x8AB5, 2);  m->x = nz(m, 0x00);
        return leave(m, 0x8AB7, Fallthrough);
    }

    case 0x8AB7: {
        fetch(m, 0x8AB7, 2);  Byte rhs = read8(m, kf_sprLenA_004B); compare(m, m->x, rhs);
        fetch(m, 0x8AB9, 2);  if (m->x >= rhs) return branch(m, 0x8ABB, 0x8AD0);
        return leave(m, 0x8ABB, Fallthrough);
    }

    case 0x8ABB: {
        fetch(m, 0x8ABB, 3);  m->a = nz(m, read8(m, indexed(m, kf_sprListA_0600, m->x, false)));
        fetch(m, 0x8ABE, 2);  Byte rhs = 0x6C; compare(m, m->a, rhs);
        fetch(m, 0x8AC0, 2);  if (m->a >= rhs) return branch(m, 0x8AC2, 0x8ACA);
        return leave(m, 0x8AC2, Fallthrough);
    }

    case 0x8AC2: {
        fetch(m, 0x8AC2, 3);  m->a = nz(m, read8(m, indexed(m, 0x0602, m->x, false)));
        fetch(m, 0x8AC5, 2);  m->a = nz(m, m->a | 0x20);
        fetch(m, 0x8AC7, 3);  write8(m, indexed(m, 0x0602, m->x, true), m->a);
        return leave(m, 0x8ACA, Fallthrough);
    }

    case 0x8ACA: {
        fetch(m, 0x8ACA, 2);  m->x = nz(m, m->x + 1);
        fetch(m, 0x8ACB, 2);  m->x = nz(m, m->x + 1);
        fetch(m, 0x8ACC, 2);  m->x = nz(m, m->x + 1);
        fetch(m, 0x8ACD, 2);  m->x = nz(m, m->x + 1);
        fetch(m, 0x8ACE, 2);  if (!(m->p & Zero)) return branch(m, 0x8AD0, 0x8AB7);
        return leave(m, 0x8AD0, Fallthrough);
    }

    case 0x8AD0: {
        fetch(m, 0x8AD0, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0x8AD2); read8(m, 0x8AD2);
        return leave(m, kf_WaitSprite0Hit_8E22, Call); /* resumes at 0x8AD3 unless redirected */
    }

    case 0x8AD3: {
        fetch(m, 0x8AD3, 3);  return leave(m, kf_DrawPlayerOnly_B2BA, Jump);
    }

    case kf_RunFloorClearStep_8AD6: {
        // @8AD6 Double step $60 to index the pointer table at $813E. Both routes share the scroll, tally and save handlers.
        fetch(m, 0x8AD6, 2);  m->a = nz(m, read8(m, kf_floorClearStep_0060));
        fetch(m, 0x8AD8, 2);  m->a = shift_left(m, m->a, false);
        fetch(m, 0x8AD9, 2);  m->y = nz(m, m->a);
        fetch(m, 0x8ADA, 3);  m->a = nz(m, read8(m, indexed(m, kf_FloorClearSteps_813E, m->y, false)));
        fetch(m, 0x8ADD, 2);  write8(m, 0x0000, m->a);
        fetch(m, 0x8ADF, 2);  m->y = nz(m, m->y + 1);
        fetch(m, 0x8AE0, 3);  m->a = nz(m, read8(m, indexed(m, kf_FloorClearSteps_813E, m->y, false)));
        fetch(m, 0x8AE3, 2);  write8(m, 0x0001, m->a);
        fetch(m, 0x8AE5, 3);  return leave(m, pointer(m, 0x0000), Indirect);
    }

    case kf_FloorClearWait_8AE8: {
        // @8AE8 While $38 runs, stop walking, update the action and request a redraw when the step changes.
        fetch(m, 0x8AE8, 2);  m->a = nz(m, read8(m, kf_sceneTimer_0038));
        fetch(m, 0x8AEA, 2);  if (m->p & Zero) return branch(m, 0x8AEC, 0x8B1F);
        return leave(m, 0x8AEC, Fallthrough);
    }

    case 0x8AEC: {
        fetch(m, 0x8AEC, 2);  m->a = nz(m, 0x00);
        fetch(m, 0x8AEE, 2);  write8(m, kf_playerWalk_0067, m->a);
        fetch(m, 0x8AF0, 2);  write8(m, kf_ppuCtrlExtra_0063, m->a);
        fetch(m, 0x8AF2, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0x8AF4); read8(m, 0x8AF4);
        return leave(m, kf_UpdatePlayerAction_A826, Call); /* resumes at 0x8AF5 unless redirected */
    }

    case 0x8AF5: {
        fetch(m, 0x8AF5, 2);  m->a = nz(m, read8(m, kf_playerAction_0069));
        fetch(m, 0x8AF7, 2);  m->a = shift_right(m, m->a, false);
        fetch(m, 0x8AF8, 2);  if (!(m->p & Zero)) return branch(m, 0x8AFA, 0x8B06);
        return leave(m, 0x8AFA, Fallthrough);
    }

    case 0x8AFA: {
        fetch(m, 0x8AFA, 2);  m->a = nz(m, read8(m, kf_playerPose_0068));
        fetch(m, 0x8AFC, 2);  if (m->p & Zero) return branch(m, 0x8AFE, 0x8B06);
        return leave(m, 0x8AFE, Fallthrough);
    }

    case 0x8AFE: {
        fetch(m, 0x8AFE, 2);  m->a = nz(m, 0x01);
        fetch(m, 0x8B00, 3);  write8(m, kf_lastPlayerPose_036E, m->a);
        fetch(m, 0x8B03, 2);  m->a = shift_right(m, m->a, false);
        fetch(m, 0x8B04, 2);  write8(m, kf_playerPose_0068, m->a);
        return leave(m, 0x8B06, Fallthrough);
    }

    case 0x8B06: {
        fetch(m, 0x8B06, 3);  m->a = nz(m, read8(m, kf_lastPlayerPose_036E));
        fetch(m, 0x8B09, 2);  m->x = nz(m, read8(m, kf_playerPose_0068));
        fetch(m, 0x8B0B, 3);  write8(m, kf_lastPlayerPose_036E, m->x);
        fetch(m, 0x8B0E, 2);  Byte rhs = read8(m, kf_playerPose_0068); compare(m, m->a, rhs);
        fetch(m, 0x8B10, 2);  if (m->a != rhs) return branch(m, 0x8B12, 0x8B16);
        return leave(m, 0x8B12, Fallthrough);
    }

    case 0x8B12: {
        fetch(m, 0x8B12, 2);  m->a = nz(m, 0x00);
        fetch(m, 0x8B14, 2);  if (m->p & Zero) return branch(m, 0x8B16, 0x8B1B);
        return leave(m, 0x8B16, Fallthrough);
    }

    case 0x8B16: {
        fetch(m, 0x8B16, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0x8B18); read8(m, 0x8B18);
        return leave(m, kf_SetPlayerFrameJob_A8EB, Call); /* resumes at 0x8B19 unless redirected */
    }

    case 0x8B19: {
        fetch(m, 0x8B19, 2);  m->a = nz(m, 0x01);
        return leave(m, 0x8B1B, Fallthrough);
    }

    case 0x8B1B: {
        fetch(m, 0x8B1B, 3);  write8(m, kf_playerFrameChanged_038F, m->a);
        fetch(m, 0x8B1E, 2);  read8(m, 0x100 + m->sp); m->pc = pull_pc(m);
        read8(m, m->pc++); return SubReturn;
    }

    case 0x8B1F: {
        // @8B1F Set the walk speed to half a pixel per update without clearing $049D. Floor 5 jumps to step 6 with Sylvia.
        fetch(m, 0x8B1F, 3);  m->a = nz(m, read8(m, kf_floorGoesRight_0372));
        fetch(m, 0x8B22, 2);  write8(m, 0x00C6, m->a);
        fetch(m, 0x8B24, 2);  m->a = nz(m, 0x09);
        fetch(m, 0x8B26, 3);  write8(m, kf_walkPoseTime_038A, m->a);
        fetch(m, 0x8B29, 2);  m->a = nz(m, 0x80);
        fetch(m, 0x8B2B, 3);  write8(m, kf_walkSpeedFrac_038B, m->a);
        fetch(m, 0x8B2E, 2);  m->a = nz(m, 0x15);
        fetch(m, 0x8B30, 2);  write8(m, kf_ppuJob_0052, m->a);
        fetch(m, 0x8B32, 2);  m->a = nz(m, read8(m, kf_floor_005F));
        fetch(m, 0x8B34, 2);  Byte rhs = 0x04; compare(m, m->a, rhs);
        fetch(m, 0x8B36, 2);  if (m->a != rhs) return branch(m, 0x8B38, kf_NextFloorClearStep_8B80);
        return leave(m, 0x8B38, Fallthrough);
    }

    case 0x8B38: {
        fetch(m, 0x8B38, 2);  m->a = nz(m, 0x06);
        fetch(m, 0x8B3A, 2);  write8(m, kf_floorClearStep_0060, m->a);
        fetch(m, 0x8B3C, 2);  m->a = nz(m, 0x16);
        fetch(m, 0x8B3E, 2);  write8(m, kf_ppuJob_0052, m->a);
        fetch(m, 0x8B40, 3);  return leave(m, kf_SpawnSylvia_BB48, Jump);
    }

    case kf_FloorClearStairs_8B43: {
        // @8B43 Queue background job $0A for a leftward floor or $0B for a rightward floor, then advance to scrolling.
        fetch(m, 0x8B43, 2);  m->a = nz(m, 0x0A);
        fetch(m, 0x8B45, 2);  m->p &= ~Carry;
        fetch(m, 0x8B46, 3);  m->a = add_carry(m, read8(m, kf_floorGoesRight_0372));
        fetch(m, 0x8B49, 2);  write8(m, kf_ppuJob_0052, m->a);
        fetch(m, 0x8B4B, 2);  if (!(m->p & Zero)) return branch(m, kf_FloorClearScroll_8B4D, kf_NextFloorClearStep_8B80);
        return leave(m, kf_FloorClearScroll_8B4D, Fallthrough);
    }

    case kf_FloorClearScroll_8B4D: {
        // @8B4D Move the edge offset 2 px toward zero per update. Reaching zero starts a 4-tick wait on $38.
        fetch(m, 0x8B4D, 2);  m->a = nz(m, 0x04);
        fetch(m, 0x8B4F, 2);  m->p |= Carry;
        fetch(m, 0x8B50, 3);  m->a = add_carry(m, (Byte)~read8(m, kf_floorGoesRight_0372));
        fetch(m, 0x8B53, 2);  m->y = nz(m, m->a);
        fetch(m, 0x8B54, 2);  m->x = nz(m, m->a);
        fetch(m, 0x8B55, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0x8B57); read8(m, 0x8B57);
        return leave(m, kf_ScrollFloor_A7BE, Call); /* resumes at 0x8B58 unless redirected */
    }

    case 0x8B58: {
        fetch(m, 0x8B58, 2);  m->a = nz(m, read8(m, kf_scrollPage_0065));
        fetch(m, 0x8B5A, 2);  m->a = nz(m, m->a & 0x01);
        fetch(m, 0x8B5C, 2);  write8(m, kf_scrollNametable_0061, m->a);
        fetch(m, 0x8B5E, 2);  m->a = nz(m, m->y);
        fetch(m, 0x8B5F, 2);  m->a = nz(m, m->a ^ 0x07);
        fetch(m, 0x8B61, 2);  m->y = nz(m, m->a);
        fetch(m, 0x8B62, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0x8B64); read8(m, 0x8B64);
        return leave(m, kf_MovePlayerEdge_A7F5, Call); /* resumes at 0x8B65 unless redirected */
    }

    case 0x8B65: {
        fetch(m, 0x8B65, 2);  m->a = nz(m, read8(m, kf_playerEdgeX_0064));
        fetch(m, 0x8B67, 2);  if (!(m->p & Zero)) return branch(m, 0x8B69, kf_FloorClearStepRts_8B87);
        return leave(m, 0x8B69, Fallthrough);
    }

    case 0x8B69: {
        fetch(m, 0x8B69, 2);  { Word at = kf_objWorldX_00CE; Byte old = modify(m, at); write8(m, at, nz(m, old - 1)); }
        fetch(m, 0x8B6B, 2);  m->a = nz(m, 0x04);
        fetch(m, 0x8B6D, 2);  write8(m, kf_sq2SfxQueue_00FE, m->a);
        fetch(m, 0x8B6F, 2);  write8(m, kf_sceneTimer_0038, m->a);
        fetch(m, 0x8B71, 2);  Byte rhs = read8(m, kf_floor_005F); compare(m, m->a, rhs);
        fetch(m, 0x8B73, 2);  if (m->a == rhs) return branch(m, 0x8B75, kf_NextFloorClearStep_8B80);
        return leave(m, 0x8B75, Fallthrough);
    }

    case 0x8B75: {
        fetch(m, 0x8B75, 2);  m->a = shift_left(m, m->a, false);
        fetch(m, 0x8B76, 2);  write8(m, kf_ppuCtrlExtra_0063, m->a);
        fetch(m, 0x8B78, 2);  m->a = nz(m, 0x1B);
        fetch(m, 0x8B7A, 2);  write8(m, kf_ppuJob_0052, m->a);
        fetch(m, 0x8B7C, 2);  m->a = nz(m, 0x01);
        fetch(m, 0x8B7E, 2);  write8(m, 0x0086, m->a);
        return leave(m, kf_NextFloorClearStep_8B80, Fallthrough);
    }

    case kf_NextFloorClearStep_8B80: {
        // @8B80 Advance the stair step and clear $053B so the next handler starts in its first phase.
        fetch(m, 0x8B80, 2);  { Word at = kf_floorClearStep_0060; Byte old = modify(m, at); write8(m, at, nz(m, old + 1)); }
        fetch(m, 0x8B82, 2);  m->a = nz(m, 0x00);
        fetch(m, 0x8B84, 3);  write8(m, kf_modeFlag_053B, m->a);
        return leave(m, kf_FloorClearStepRts_8B87, Fallthrough);
    }

    case kf_FloorClearStepRts_8B87: {
        // @8B87 The scroll and climb branches can stop here for this update without changing the stair step.
        fetch(m, 0x8B87, 2);  read8(m, 0x100 + m->sp); m->pc = pull_pc(m);
        read8(m, m->pc++); return SubReturn;
    }

    case kf_FloorClearClimb_8B88: {
        // @8B88 Walk before testing the previous screen X at $94. Start climbing below 92 px or at 164 px and above.
        fetch(m, 0x8B88, 2);  m->x = nz(m, 0x06);
        fetch(m, 0x8B8A, 3);  m->a = nz(m, read8(m, kf_modeFlag_053B));
        fetch(m, 0x8B8D, 2);  if (!(m->p & Zero)) return branch(m, 0x8B8F, 0x8BB5);
        return leave(m, 0x8B8F, Fallthrough);
    }

    case 0x8B8F: {
        fetch(m, 0x8B8F, 2);  m->y = nz(m, read8(m, 0x00C6));
        fetch(m, 0x8B91, 2);  if (!(m->p & Zero)) return branch(m, 0x8B93, 0x8B94);
        return leave(m, 0x8B93, Fallthrough);
    }

    case 0x8B93: {
        fetch(m, 0x8B93, 2);  m->y = nz(m, m->y - 1);
        return leave(m, 0x8B94, Fallthrough);
    }

    case 0x8B94: {
        fetch(m, 0x8B94, 2);  m->a = nz(m, read8(m, 0x0030));
        fetch(m, 0x8B96, 2);  if (!(m->p & Zero)) return branch(m, 0x8B98, 0x8B9C);
        return leave(m, 0x8B98, Fallthrough);
    }

    case 0x8B98: {
        fetch(m, 0x8B98, 2);  m->a = nz(m, 0x08);
        fetch(m, 0x8B9A, 2);  write8(m, kf_noiseSfxQueue_00FC, m->a);
        return leave(m, 0x8B9C, Fallthrough);
    }

    case 0x8B9C: {
        fetch(m, 0x8B9C, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0x8B9E); read8(m, 0x8B9E);
        return leave(m, kf_ObjWalkStep_D4E7, Call); /* resumes at 0x8B9F unless redirected */
    }

    case 0x8B9F: {
        fetch(m, 0x8B9F, 2);  m->a = nz(m, read8(m, 0x0094));
        fetch(m, 0x8BA1, 2);  Byte rhs = 0x5C; compare(m, m->a, rhs);
        fetch(m, 0x8BA3, 2);  if (m->a < rhs) return branch(m, 0x8BA5, 0x8BA9);
        return leave(m, 0x8BA5, Fallthrough);
    }

    case 0x8BA5: {
        fetch(m, 0x8BA5, 2);  Byte rhs = 0xA4; compare(m, m->a, rhs);
        fetch(m, 0x8BA7, 2);  if (m->a < rhs) return branch(m, 0x8BA9, kf_FloorClearStepRts_8B87);
        return leave(m, 0x8BA9, Fallthrough);
    }

    case 0x8BA9: {
        fetch(m, 0x8BA9, 2);  m->a = nz(m, 0x01);
        fetch(m, 0x8BAB, 3);  write8(m, kf_modeFlag_053B, m->a);
        fetch(m, 0x8BAE, 2);  m->a = shift_left(m, m->a, false);
        fetch(m, 0x8BAF, 2);  write8(m, 0x00BD, m->a);
        fetch(m, 0x8BB1, 2);  m->a = shift_left(m, m->a, false);
        fetch(m, 0x8BB2, 2);  write8(m, kf_timersFast_0021, m->a);
        fetch(m, 0x8BB4, 2);  read8(m, 0x100 + m->sp); m->pc = pull_pc(m);
        read8(m, m->pc++); return SubReturn;
    }

    case 0x8BB5: {
        // @8BB5 After the first 4-frame wait, alternate poses every 12 frames. Only pose 1 checks the height.
        fetch(m, 0x8BB5, 2);  m->a = nz(m, read8(m, kf_timersFast_0021));
        fetch(m, 0x8BB7, 2);  if (!(m->p & Zero)) return branch(m, 0x8BB9, kf_FloorClearStepRts_8B87);
        return leave(m, 0x8BB9, Fallthrough);
    }

    case 0x8BB9: {
        fetch(m, 0x8BB9, 2);  m->a = nz(m, 0x08);
        fetch(m, 0x8BBB, 2);  write8(m, kf_noiseSfxQueue_00FC, m->a);
        fetch(m, 0x8BBD, 2);  m->a = nz(m, 0x0C);
        fetch(m, 0x8BBF, 2);  write8(m, kf_timersFast_0021, m->a);
        fetch(m, 0x8BC1, 2);  m->a = nz(m, read8(m, 0x00BD));
        fetch(m, 0x8BC3, 2);  m->a = nz(m, m->a ^ 0x03);
        fetch(m, 0x8BC5, 2);  write8(m, 0x00BD, m->a);
        fetch(m, 0x8BC7, 2);  m->a = shift_right(m, m->a, false);
        fetch(m, 0x8BC8, 2);  if (!(m->p & Zero)) return branch(m, 0x8BCA, kf_FloorClearStepRts_8B87);
        return leave(m, 0x8BCA, Fallthrough);
    }

    case 0x8BCA: {
        fetch(m, 0x8BCA, 2);  m->a = nz(m, read8(m, 0x00B6));
        fetch(m, 0x8BCC, 2);  Byte rhs = 0x40; compare(m, m->a, rhs);
        fetch(m, 0x8BCE, 2);  if (m->a >= rhs) return branch(m, 0x8BD0, kf_ClimbStairsStep_8BE6);
        return leave(m, 0x8BD0, Fallthrough);
    }

    case 0x8BD0: {
        fetch(m, 0x8BD0, 2);  m->a = nz(m, 0x00);
        fetch(m, 0x8BD2, 2);  write8(m, 0x0086, m->a);
        return leave(m, kf_StartFloorClearMusic_8BD4, Fallthrough);
    }

    case kf_StartFloorClearMusic_8BD4: {
        // @8BD4 Raise exactly zero health to 1 point, leave $FF alone and wait 24 slow ticks before the tally.
        fetch(m, 0x8BD4, 3);  m->a = nz(m, read8(m, kf_playerHealth_04A6));
        fetch(m, 0x8BD7, 2);  if (!(m->p & Zero)) return branch(m, 0x8BD9, 0x8BDC);
        return leave(m, 0x8BD9, Fallthrough);
    }

    case 0x8BD9: {
        fetch(m, 0x8BD9, 3);  { Word at = kf_playerHealth_04A6; Byte old = modify(m, at); write8(m, at, nz(m, old + 1)); }
        return leave(m, 0x8BDC, Fallthrough);
    }

    case 0x8BDC: {
        fetch(m, 0x8BDC, 2);  m->a = nz(m, 0x18);
        fetch(m, 0x8BDE, 2);  write8(m, kf_sceneTimer_0038, m->a);
        fetch(m, 0x8BE0, 2);  m->a = nz(m, 0x04);
        fetch(m, 0x8BE2, 2);  write8(m, kf_musicQueue_00FB, m->a);
        fetch(m, 0x8BE4, 2);  if (!(m->p & Zero)) return branch(m, kf_ClimbStairsStep_8BE6, kf_NextFloorClearStep_8B80);
        return leave(m, kf_ClimbStairsStep_8BE6, Fallthrough);
    }

    case kf_ClimbStairsStep_8BE6: {
        // @8BE6 With carry set by the 64 px height check, move Thomas up 8 px and advance 8 px along the floor.
        fetch(m, 0x8BE6, 2);  m->a = add_carry(m, (Byte)~0x08);
        fetch(m, 0x8BE8, 2);  write8(m, 0x00B6, m->a);
        fetch(m, 0x8BEA, 2);  m->y = nz(m, 0x08);
        fetch(m, 0x8BEC, 2);  m->a = nz(m, read8(m, 0x00C6));
        fetch(m, 0x8BEE, 2);  if (!(m->p & Zero)) return branch(m, 0x8BF0, 0x8BF2);
        return leave(m, 0x8BF0, Fallthrough);
    }

    case 0x8BF0: {
        fetch(m, 0x8BF0, 2);  m->y = nz(m, 0xF8);
        return leave(m, 0x8BF2, Fallthrough);
    }

    case 0x8BF2: {
        fetch(m, 0x8BF2, 3);  return leave(m, kf_AddObjWorldXY_B21F, Jump);
    }

    case kf_FloorClearTally_8BF5: {
        // @8BF5 After $38 expires, spend 1 health point every 2 frames until a negative result selects the time bonus.
        fetch(m, 0x8BF5, 2);  m->a = nz(m, read8(m, kf_sceneTimer_0038));
        fetch(m, 0x8BF7, 2);  if (!(m->p & Zero)) return branch(m, 0x8BF9, kf_FloorClearTallyRts_8C1B);
        return leave(m, 0x8BF9, Fallthrough);
    }

    case 0x8BF9: {
        fetch(m, 0x8BF9, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0x8BFB); read8(m, 0x8BFB);
        return leave(m, kf_UpdateHud_C7AB, Call); /* resumes at 0x8BFC unless redirected */
    }

    case 0x8BFC: {
        fetch(m, 0x8BFC, 2);  m->a = nz(m, read8(m, kf_frameCounter_0049));
        fetch(m, 0x8BFE, 2);  m->a = nz(m, m->a & 0x03);
        fetch(m, 0x8C00, 2);  if (!(m->p & Zero)) return branch(m, 0x8C02, 0x8C06);
        return leave(m, 0x8C02, Fallthrough);
    }

    case 0x8C02: {
        fetch(m, 0x8C02, 2);  m->a = nz(m, 0x02);
        fetch(m, 0x8C04, 2);  write8(m, kf_sq2SfxQueue_00FE, m->a);
        return leave(m, 0x8C06, Fallthrough);
    }

    case 0x8C06: {
        fetch(m, 0x8C06, 3);  m->a = nz(m, read8(m, kf_modeFlag_053B));
        fetch(m, 0x8C09, 2);  if (!(m->p & Zero)) return branch(m, 0x8C0B, kf_FloorClearTimeBonus_8C1C);
        return leave(m, 0x8C0B, Fallthrough);
    }

    case 0x8C0B: {
        fetch(m, 0x8C0B, 2);  m->a = nz(m, read8(m, 0x0034));
        fetch(m, 0x8C0D, 2);  if (!(m->p & Zero)) return branch(m, 0x8C0F, kf_FloorClearTallyRts_8C1B);
        return leave(m, 0x8C0F, Fallthrough);
    }

    case 0x8C0F: {
        fetch(m, 0x8C0F, 2);  m->a = nz(m, 0x02);
        fetch(m, 0x8C11, 2);  write8(m, 0x0034, m->a);
        fetch(m, 0x8C13, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0x8C15); read8(m, 0x8C15);
        return leave(m, kf_HealthBonus_CC9D, Call); /* resumes at 0x8C16 unless redirected */
    }

    case 0x8C16: {
        fetch(m, 0x8C16, 2);  if (!(m->p & Carry)) return branch(m, 0x8C18, kf_FloorClearTallyRts_8C1B);
        return leave(m, 0x8C18, Fallthrough);
    }

    case 0x8C18: {
        fetch(m, 0x8C18, 3);  { Word at = kf_modeFlag_053B; Byte old = modify(m, at); write8(m, at, nz(m, old + 1)); }
        return leave(m, kf_FloorClearTallyRts_8C1B, Fallthrough);
    }

    case kf_FloorClearTallyRts_8C1B: {
        // @8C1B Wait here between payout updates. Even when health runs out, the time bonus starts on a later update.
        fetch(m, 0x8C1B, 2);  read8(m, 0x100 + m->sp); m->pc = pull_pc(m);
        read8(m, m->pc++); return SubReturn;
    }

    case kf_FloorClearTimeBonus_8C1C: {
        // @8C1C Try up to 8 timer decrements per update. Underflow saves all 7 score bytes and starts a 5-tick wait.
        fetch(m, 0x8C1C, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0x8C1E); read8(m, 0x8C1E);
        return leave(m, kf_TimeBonus_CCC7, Call); /* resumes at 0x8C1F unless redirected */
    }

    case 0x8C1F: {
        fetch(m, 0x8C1F, 2);  if (!(m->p & Carry)) return branch(m, 0x8C21, kf_FloorClearTallyRts_8C1B);
        return leave(m, 0x8C21, Fallthrough);
    }

    case 0x8C21: {
        fetch(m, 0x8C21, 2);  m->a = nz(m, 0x05);
        fetch(m, 0x8C23, 2);  write8(m, kf_sceneTimer_0038, m->a);
        fetch(m, 0x8C25, 2);  m->x = nz(m, read8(m, kf_currentPlayer_0055));
        fetch(m, 0x8C27, 2);  if (m->p & Zero) return branch(m, 0x8C29, 0x8C2B);
        return leave(m, 0x8C29, Fallthrough);
    }

    case 0x8C29: {
        fetch(m, 0x8C29, 2);  m->x = nz(m, 0x07);
        return leave(m, 0x8C2B, Fallthrough);
    }

    case 0x8C2B: {
        fetch(m, 0x8C2B, 2);  m->y = nz(m, 0x00);
        return leave(m, 0x8C2D, Fallthrough);
    }

    case 0x8C2D: {
        fetch(m, 0x8C2D, 3);  m->a = nz(m, read8(m, indexed(m, kf_score_0530, m->y, false)));
        fetch(m, 0x8C30, 3);  write8(m, indexed(m, kf_scoreP1_0500, m->x, true), m->a);
        fetch(m, 0x8C33, 2);  m->y = nz(m, m->y + 1);
        fetch(m, 0x8C34, 2);  m->x = nz(m, m->x + 1);
        fetch(m, 0x8C35, 2);  Byte rhs = 0x07; compare(m, m->y, rhs);
        fetch(m, 0x8C37, 2);  if (m->y < rhs) return branch(m, 0x8C39, 0x8C2D);
        return leave(m, 0x8C39, Fallthrough);
    }

    case 0x8C39: {
        fetch(m, 0x8C39, 3);  return leave(m, kf_NextFloorClearStep_8B80, Jump);
    }

    case kf_FloorClearNext_8C3C: {
        // @8C3C Wait for both timers, then advance the saved floor while $5F still names the loaded floor.
        fetch(m, 0x8C3C, 2);  m->a = nz(m, read8(m, kf_sceneTimer_0038));
        fetch(m, 0x8C3E, 2);  m->a = nz(m, m->a | read8(m, 0x0039));
        fetch(m, 0x8C40, 2);  if (!(m->p & Zero)) return branch(m, 0x8C42, kf_FloorClearTallyRts_8C1B);
        return leave(m, 0x8C42, Fallthrough);
    }

    case 0x8C42: {
        fetch(m, 0x8C42, 2);  m->x = nz(m, read8(m, kf_currentPlayer_0055));
        fetch(m, 0x8C44, 2);  { Word at = zp_index(m, kf_playerFloor_0058, m->x); Byte old = modify(m, at); write8(m, at, nz(m, old + 1)); }
        fetch(m, 0x8C46, 2);  m->a = nz(m, read8(m, zp_index(m, kf_playerFloor_0058, m->x)));
        fetch(m, 0x8C48, 2);  Byte rhs = 0x05; compare(m, m->a, rhs);
        fetch(m, 0x8C4A, 2);  if (m->a < rhs) return branch(m, 0x8C4C, 0x8C5B);
        return leave(m, 0x8C4C, Fallthrough);
    }

    case 0x8C4C: {
        fetch(m, 0x8C4C, 2);  m->a = nz(m, 0x00);
        fetch(m, 0x8C4E, 2);  write8(m, zp_index(m, kf_playerFloor_0058, m->x), m->a);
        fetch(m, 0x8C50, 2);  write8(m, kf_timersSlow_0035, m->a);
        fetch(m, 0x8C52, 2);  { Word at = zp_index(m, kf_defeatCount_0056, m->x); Byte old = modify(m, at); write8(m, at, nz(m, old + 1)); }
        fetch(m, 0x8C54, 2);  m->a = nz(m, 0x06);
        fetch(m, 0x8C56, 2);  write8(m, kf_gameMode_0051, m->a);
        fetch(m, 0x8C58, 3);  return leave(m, kf_RestartModeScript_88BF, Jump);
    }

    case 0x8C5B: {
        fetch(m, 0x8C5B, 2);  Byte rhs = 0x02; compare(m, m->a, rhs);
        fetch(m, 0x8C5D, 2);  if (m->a == rhs) return branch(m, 0x8C5F, 0x8C66);
        return leave(m, 0x8C5F, Fallthrough);
    }

    case 0x8C5F: {
        fetch(m, 0x8C5F, 2);  Byte rhs = 0x04; compare(m, m->a, rhs);
        fetch(m, 0x8C61, 2);  if (m->a == rhs) return branch(m, 0x8C63, 0x8C66);
        return leave(m, 0x8C63, Fallthrough);
    }

    case 0x8C63: {
        fetch(m, 0x8C63, 3);  return leave(m, kf_GoFloorStart_88B7, Jump);
    }

    case 0x8C66: {
        fetch(m, 0x8C66, 2);  m->a = nz(m, 0x05);
        fetch(m, 0x8C68, 3);  return leave(m, kf_SetGameMode_88B9, Jump);
    }

    case kf_FloorClearFloor5_8C6B: {
        // @8C6B When $38 expires on floor 5, set both rescue poses and enter the shared bonus sequence without climbing.
        fetch(m, 0x8C6B, 2);  m->a = nz(m, read8(m, kf_sceneTimer_0038));
        fetch(m, 0x8C6D, 2);  if (!(m->p & Zero)) return branch(m, 0x8C6F, kf_FloorClearTallyRts_8C1B);
        return leave(m, 0x8C6F, Fallthrough);
    }

    case 0x8C6F: {
        fetch(m, 0x8C6F, 2);  write8(m, kf_playerAction_0069, m->a);
        fetch(m, 0x8C71, 2);  m->a = nz(m, 0x01);
        fetch(m, 0x8C73, 2);  write8(m, kf_playerPose_0068, m->a);
        fetch(m, 0x8C75, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0x8C77); read8(m, 0x8C77);
        return leave(m, kf_SetPlayerFrameJob_A8EB, Call); /* resumes at 0x8C78 unless redirected */
    }

    case 0x8C78: {
        fetch(m, 0x8C78, 2);  m->a = nz(m, 0x01);
        fetch(m, 0x8C7A, 2);  write8(m, kf_objPose_00B7, m->a);
        fetch(m, 0x8C7C, 2);  m->a = shift_right(m, m->a, false);
        fetch(m, 0x8C7D, 2);  write8(m, kf_objWorldXHi_00DF, m->a);
        fetch(m, 0x8C7F, 2);  m->a = nz(m, 0x50);
        fetch(m, 0x8C81, 2);  write8(m, kf_objWorldX_00CE, m->a);
        fetch(m, 0x8C83, 2);  m->a = nz(m, 0x8F);
        fetch(m, 0x8C85, 2);  write8(m, kf_objY_00B0, m->a);
        fetch(m, 0x8C87, 3);  return leave(m, kf_StartFloorClearMusic_8BD4, Jump);
    }

    case kf_EndingHandler_8CC1: {
        // @8CC1 Advance the rescue stage when $39 expires. After stage 2, wait 3 slow ticks before floor setup.
        fetch(m, 0x8CC1, 2);  m->a = nz(m, read8(m, 0x0039));
        fetch(m, 0x8CC3, 2);  if (!(m->p & Zero)) return branch(m, 0x8CC5, 0x8CE7);
        return leave(m, 0x8CC5, Fallthrough);
    }

    case 0x8CC5: {
        fetch(m, 0x8CC5, 3);  { Word at = kf_endingStep_03A0; Byte old = modify(m, at); write8(m, at, nz(m, old + 1)); }
        fetch(m, 0x8CC8, 3);  m->x = nz(m, read8(m, kf_endingStep_03A0));
        fetch(m, 0x8CCB, 2);  Byte rhs = 0x03; compare(m, m->x, rhs);
        fetch(m, 0x8CCD, 2);  if (m->x != rhs) return branch(m, 0x8CCF, 0x8CDF);
        return leave(m, 0x8CCF, Fallthrough);
    }

    case 0x8CCF: {
        fetch(m, 0x8CCF, 2);  write8(m, kf_timersSlow_0035, m->x);
        fetch(m, 0x8CD1, 2);  m->x = nz(m, 0x00);
        fetch(m, 0x8CD3, 3);  write8(m, kf_endingStep_03A0, m->x);
        fetch(m, 0x8CD6, 3);  write8(m, kf_endingAnim_03A1, m->x);
        fetch(m, 0x8CD9, 2);  m->x = nz(m, m->x + 1);
        fetch(m, 0x8CDA, 2);  write8(m, kf_gameMode_0051, m->x);
        fetch(m, 0x8CDC, 3);  return leave(m, kf_RestartModeScript_88BF, Jump);
    }

    case 0x8CDF: {
        fetch(m, 0x8CDF, 2);  m->a = nz(m, 0x22);
        fetch(m, 0x8CE1, 2);  write8(m, kf_ppuJob_0052, m->a);
        fetch(m, 0x8CE3, 2);  m->a = nz(m, 0x18);
        fetch(m, 0x8CE5, 2);  write8(m, 0x0039, m->a);
        return leave(m, 0x8CE7, Fallthrough);
    }

    case 0x8CE7: {
        fetch(m, 0x8CE7, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0x8CE9); read8(m, 0x8CE9);
        return leave(m, kf_DrawPlayerOnly_B2BA, Call); /* resumes at 0x8CEA unless redirected */
    }

    case 0x8CEA: {
        fetch(m, 0x8CEA, 2);  m->x = nz(m, read8(m, kf_sprLenA_004B));
        fetch(m, 0x8CEC, 3);  m->y = nz(m, read8(m, kf_endingStep_03A0));
        fetch(m, 0x8CEF, 2);  if (!(m->p & Zero)) return branch(m, 0x8CF1, 0x8CFF);
        return leave(m, 0x8CF1, Fallthrough);
    }

    case 0x8CF1: {
        fetch(m, 0x8CF1, 3);  m->a = nz(m, read8(m, indexed(m, kf_EndingSprites_8C8A, m->y, false)));
        fetch(m, 0x8CF4, 3);  write8(m, indexed(m, kf_sprListA_0600, m->x, true), m->a);
        fetch(m, 0x8CF7, 2);  m->x = nz(m, m->x + 1);
        fetch(m, 0x8CF8, 2);  m->y = nz(m, m->y + 1);
        fetch(m, 0x8CF9, 2);  Byte rhs = 0x04; compare(m, m->y, rhs);
        fetch(m, 0x8CFB, 2);  if (m->y != rhs) return branch(m, 0x8CFD, 0x8CF1);
        return leave(m, 0x8CFD, Fallthrough);
    }

    case 0x8CFD: {
        fetch(m, 0x8CFD, 2);  write8(m, kf_sprLenA_004B, m->x);
        return leave(m, 0x8CFF, Fallthrough);
    }

    case 0x8CFF: {
        fetch(m, 0x8CFF, 2);  m->y = nz(m, 0x00);
        fetch(m, 0x8D01, 2);  m->a = nz(m, read8(m, kf_curDefeatCount_005E));
        fetch(m, 0x8D03, 2);  if (!(m->p & Zero)) return branch(m, 0x8D05, 0x8D3C);
        return leave(m, 0x8D05, Fallthrough);
    }

    case 0x8D05: {
        fetch(m, 0x8D05, 3);  m->a = nz(m, read8(m, indexed(m, kf_EndingSpritesA_8C8E, m->y, false)));
        fetch(m, 0x8D08, 3);  write8(m, indexed(m, kf_sprListA_0600, m->x, true), m->a);
        fetch(m, 0x8D0B, 2);  m->x = nz(m, m->x + 1);
        fetch(m, 0x8D0C, 2);  m->y = nz(m, m->y + 1);
        fetch(m, 0x8D0D, 2);  Byte rhs = 0x14; compare(m, m->y, rhs);
        fetch(m, 0x8D0F, 2);  if (m->y != rhs) return branch(m, 0x8D11, 0x8D05);
        return leave(m, 0x8D11, Fallthrough);
    }

    case 0x8D11: {
        fetch(m, 0x8D11, 2);  m->a = nz(m, read8(m, kf_spawnGapTimer_0033));
        fetch(m, 0x8D13, 2);  if (!(m->p & Zero)) return branch(m, 0x8D15, 0x8D28);
        return leave(m, 0x8D15, Fallthrough);
    }

    case 0x8D15: {
        fetch(m, 0x8D15, 2);  m->a = nz(m, 0x10);
        fetch(m, 0x8D17, 2);  write8(m, kf_spawnGapTimer_0033, m->a);
        fetch(m, 0x8D19, 3);  { Word at = kf_endingAnim_03A1; Byte old = modify(m, at); write8(m, at, nz(m, old + 1)); }
        fetch(m, 0x8D1C, 3);  m->a = nz(m, read8(m, kf_endingAnim_03A1));
        fetch(m, 0x8D1F, 2);  Byte rhs = 0x05; compare(m, m->a, rhs);
        fetch(m, 0x8D21, 2);  if (m->a < rhs) return branch(m, 0x8D23, 0x8D28);
        return leave(m, 0x8D23, Fallthrough);
    }

    case 0x8D23: {
        fetch(m, 0x8D23, 2);  m->a = nz(m, 0x00);
        fetch(m, 0x8D25, 3);  write8(m, kf_endingAnim_03A1, m->a);
        return leave(m, 0x8D28, Fallthrough);
    }

    case 0x8D28: {
        fetch(m, 0x8D28, 3);  m->y = nz(m, read8(m, kf_endingAnim_03A1));
        fetch(m, 0x8D2B, 3);  m->a = nz(m, read8(m, indexed(m, kf_EndingBlinkOffset_8CA2, m->y, false)));
        fetch(m, 0x8D2E, 2);  m->p &= ~Carry;
        fetch(m, 0x8D2F, 2);  m->a = add_carry(m, read8(m, kf_sprLenA_004B));
        fetch(m, 0x8D31, 2);  m->y = nz(m, m->a);
        return leave(m, 0x8D32, Fallthrough);
    }

    case 0x8D32: {
        fetch(m, 0x8D32, 2);  write8(m, kf_sprLenA_004B, m->x);
        fetch(m, 0x8D34, 2);  m->a = nz(m, 0xF8);
        fetch(m, 0x8D36, 3);  write8(m, indexed(m, kf_sprListA_0600, m->y, true), m->a);
        fetch(m, 0x8D39, 3);  return leave(m, kf_BuildOam_8A03, Jump);
    }

    case 0x8D3C: {
        fetch(m, 0x8D3C, 3);  m->a = nz(m, read8(m, indexed(m, kf_EndingSpriteY_8CA7, m->y, false)));
        fetch(m, 0x8D3F, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0x8D41); read8(m, 0x8D41);
        return leave(m, kf_PutEndingSpritePair_8D8C, Call); /* resumes at 0x8D42 unless redirected */
    }

    case 0x8D42: {
        fetch(m, 0x8D42, 2);  m->a = nz(m, 0x09);
        fetch(m, 0x8D44, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0x8D46); read8(m, 0x8D46);
        return leave(m, kf_PutEndingSpritePair_8D8C, Call); /* resumes at 0x8D47 unless redirected */
    }

    case 0x8D47: {
        fetch(m, 0x8D47, 2);  m->a = nz(m, 0x01);
        fetch(m, 0x8D49, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0x8D4B); read8(m, 0x8D4B);
        return leave(m, kf_PutEndingSpritePair_8D8C, Call); /* resumes at 0x8D4C unless redirected */
    }

    case 0x8D4C: {
        fetch(m, 0x8D4C, 3);  m->a = nz(m, read8(m, indexed(m, kf_EndingSpriteX_8CB4, m->y, false)));
        fetch(m, 0x8D4F, 3);  write8(m, indexed(m, kf_sprListA_0600, m->x, true), m->a);
        fetch(m, 0x8D52, 2);  m->p |= Carry;
        fetch(m, 0x8D53, 2);  m->a = add_carry(m, (Byte)~0x7C);
        fetch(m, 0x8D55, 2);  write8(m, 0x0000, m->a);
        fetch(m, 0x8D57, 2);  m->a = nz(m, 0x7C);
        fetch(m, 0x8D59, 2);  m->p |= Carry;
        fetch(m, 0x8D5A, 2);  m->a = add_carry(m, (Byte)~read8(m, 0x0000));
        fetch(m, 0x8D5C, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0x8D5E); read8(m, 0x8D5E);
        return leave(m, kf_PutEndingSprite_8D8F, Call); /* resumes at 0x8D5F unless redirected */
    }

    case 0x8D5F: {
        fetch(m, 0x8D5F, 2);  m->y = nz(m, m->y + 1);
        fetch(m, 0x8D60, 2);  Byte rhs = 0x0D; compare(m, m->y, rhs);
        fetch(m, 0x8D62, 2);  if (m->y != rhs) return branch(m, 0x8D64, 0x8D3C);
        return leave(m, 0x8D64, Fallthrough);
    }

    case 0x8D64: {
        fetch(m, 0x8D64, 2);  m->a = nz(m, m->x);
        fetch(m, 0x8D65, 2);  m->p &= ~Carry;
        fetch(m, 0x8D66, 2);  m->a = add_carry(m, 0x34);
        fetch(m, 0x8D68, 2);  m->x = nz(m, m->a);
        fetch(m, 0x8D69, 3);  m->a = nz(m, read8(m, kf_endingAnim_03A1));
        fetch(m, 0x8D6C, 2);  m->y = nz(m, read8(m, kf_spawnGapTimer_0033));
        fetch(m, 0x8D6E, 2);  if (!(m->p & Zero)) return branch(m, 0x8D70, 0x8D7D);
        return leave(m, 0x8D70, Fallthrough);
    }

    case 0x8D70: {
        fetch(m, 0x8D70, 2);  m->y = nz(m, 0x03);
        fetch(m, 0x8D72, 2);  write8(m, kf_spawnGapTimer_0033, m->y);
        fetch(m, 0x8D74, 2);  m->p &= ~Carry;
        fetch(m, 0x8D75, 2);  m->a = add_carry(m, 0x04);
        fetch(m, 0x8D77, 2);  Byte rhs = 0x34; compare(m, m->a, rhs);
        fetch(m, 0x8D79, 2);  if (m->a < rhs) return branch(m, 0x8D7B, 0x8D7D);
        return leave(m, 0x8D7B, Fallthrough);
    }

    case 0x8D7B: {
        fetch(m, 0x8D7B, 2);  m->a = nz(m, 0x00);
        return leave(m, 0x8D7D, Fallthrough);
    }

    case 0x8D7D: {
        fetch(m, 0x8D7D, 3);  write8(m, kf_endingAnim_03A1, m->a);
        fetch(m, 0x8D80, 2);  m->p &= ~Carry;
        fetch(m, 0x8D81, 2);  m->a = add_carry(m, read8(m, kf_sprLenA_004B));
        fetch(m, 0x8D83, 2);  m->y = nz(m, m->a);
        fetch(m, 0x8D84, 2);  m->a = nz(m, 0xF8);
        fetch(m, 0x8D86, 3);  write8(m, indexed(m, 0x0634, m->y, true), m->a);
        fetch(m, 0x8D89, 3);  return leave(m, 0x8D32, Jump);
    }

    case kf_PutEndingSpritePair_8D8C: {
        // @8D8C Copy the Y, tile or attribute byte to matching offsets in two groups of 13 sprites.
        fetch(m, 0x8D8C, 3);  write8(m, indexed(m, kf_sprListA_0600, m->x, true), m->a);
        return leave(m, kf_PutEndingSprite_8D8F, Fallthrough);
    }

    case kf_PutEndingSprite_8D8F: {
        // @8D8F Store the second copy and advance X by 1 byte. A direct call supplies the X coordinate mirrored about 124 px.
        fetch(m, 0x8D8F, 3);  write8(m, indexed(m, 0x0634, m->x, true), m->a);
        fetch(m, 0x8D92, 2);  m->x = nz(m, m->x + 1);
        fetch(m, 0x8D93, 2);  read8(m, 0x100 + m->sp); m->pc = pull_pc(m);
        read8(m, m->pc++); return SubReturn;
    }

    case kf_EndingInit_8D94: {
        // @8D94 Fill PPU addresses $2120 through $23BF with tile $FC and hide sprite zero in the OAM buffer.
        fetch(m, 0x8D94, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0x8D96); read8(m, 0x8D96);
        return leave(m, kf_InitPpuCtrlScroll_8FB1, Call); /* resumes at 0x8D97 unless redirected */
    }

    case 0x8D97: {
        fetch(m, 0x8D97, 3);  m->a = nz(m, read8(m, 0x2002));
        fetch(m, 0x8D9A, 2);  m->a = nz(m, read8(m, kf_ppuCtrlShadow_0010));
        fetch(m, 0x8D9C, 2);  m->a = nz(m, m->a & 0xFB);
        fetch(m, 0x8D9E, 3);  write8(m, 0x2000, m->a);
        fetch(m, 0x8DA1, 2);  m->a = nz(m, 0x21);
        fetch(m, 0x8DA3, 3);  write8(m, 0x2006, m->a);
        fetch(m, 0x8DA6, 2);  m->a = nz(m, 0x20);
        fetch(m, 0x8DA8, 3);  write8(m, 0x2006, m->a);
        fetch(m, 0x8DAB, 2);  m->x = nz(m, 0x02);
        fetch(m, 0x8DAD, 2);  m->y = nz(m, 0x20);
        fetch(m, 0x8DAF, 2);  m->a = nz(m, 0xFC);
        return leave(m, 0x8DB1, Fallthrough);
    }

    case 0x8DB1: {
        fetch(m, 0x8DB1, 3);  write8(m, 0x2007, m->a);
        fetch(m, 0x8DB4, 2);  m->y = nz(m, m->y + 1);
        fetch(m, 0x8DB5, 2);  if (!(m->p & Zero)) return branch(m, 0x8DB7, 0x8DB1);
        return leave(m, 0x8DB7, Fallthrough);
    }

    case 0x8DB7: {
        fetch(m, 0x8DB7, 2);  m->x = nz(m, m->x - 1);
        fetch(m, 0x8DB8, 2);  if (!(m->p & Zero)) return branch(m, 0x8DBA, 0x8DB1);
        return leave(m, 0x8DBA, Fallthrough);
    }

    case 0x8DBA: {
        fetch(m, 0x8DBA, 3);  write8(m, 0x2007, m->a);
        fetch(m, 0x8DBD, 2);  m->y = nz(m, m->y + 1);
        fetch(m, 0x8DBE, 2);  Byte rhs = 0xC0; compare(m, m->y, rhs);
        fetch(m, 0x8DC0, 2);  if (m->y < rhs) return branch(m, 0x8DC2, 0x8DBA);
        return leave(m, 0x8DC2, Fallthrough);
    }

    case 0x8DC2: {
        fetch(m, 0x8DC2, 2);  m->a = nz(m, 0x20);
        fetch(m, 0x8DC4, 2);  write8(m, kf_musicQueue_00FB, m->a);
        fetch(m, 0x8DC6, 2);  m->a = nz(m, 0xF8);
        fetch(m, 0x8DC8, 3);  write8(m, kf_oamBuffer_0200, m->a);
        fetch(m, 0x8DCB, 2);  m->a = nz(m, 0x1A);
        fetch(m, 0x8DCD, 2);  if (!(m->p & Zero)) return branch(m, kf_ScriptCongratulations_8DCF, kf_SetPpuJob2_8DD9);
        return leave(m, kf_ScriptCongratulations_8DCF, Fallthrough);
    }

    case kf_ScriptCongratulations_8DCF: {
        // @8DCF Reset the animation timer, give the first rescue stage 27 slow ticks and select job $21.
        fetch(m, 0x8DCF, 2);  m->a = nz(m, 0x00);
        fetch(m, 0x8DD1, 2);  write8(m, kf_spawnGapTimer_0033, m->a);
        fetch(m, 0x8DD3, 2);  m->a = nz(m, 0x1B);
        fetch(m, 0x8DD5, 2);  write8(m, 0x0039, m->a);
        fetch(m, 0x8DD7, 2);  m->a = nz(m, 0x21);
        return leave(m, kf_SetPpuJob2_8DD9, Fallthrough);
    }

    case kf_SetPpuJob2_8DD9: {
        // @8DD9 Store the job number in $52 for the next NMI to look up in the split pointer tables.
        fetch(m, 0x8DD9, 2);  write8(m, kf_ppuJob_0052, m->a);
        fetch(m, 0x8DDB, 2);  read8(m, 0x100 + m->sp); m->pc = pull_pc(m);
        read8(m, m->pc++); return SubReturn;
    }

    case kf_ScriptFloorMarker_8DDC: {
        // @8DDC Clear both blink bytes so the marker toggles immediately and starts a fresh 2-tick interval.
        fetch(m, 0x8DDC, 2);  m->a = nz(m, 0x00);
        fetch(m, 0x8DDE, 2);  write8(m, kf_floorMarkerTimer_0047, m->a);
        fetch(m, 0x8DE0, 2);  write8(m, kf_floorMarkerBlink_0079, m->a);
        fetch(m, 0x8DE2, 3);  return leave(m, kf_BlinkFloorMarker_CD05, Jump);
    }

    case kf_ReadDemoInput_8DE5: {
        // @8DE5 Repeat the demo action for its stored duration. A zero length on the next entry sends the game to the title.
        fetch(m, 0x8DE5, 3);  m->y = nz(m, read8(m, kf_demoInputIndex_03CD));
        fetch(m, 0x8DE8, 3);  m->a = nz(m, read8(m, kf_demoInputTime_0539));
        fetch(m, 0x8DEB, 2);  if (!(m->p & Zero)) return branch(m, 0x8DED, 0x8DF9);
        return leave(m, 0x8DED, Fallthrough);
    }

    case 0x8DED: {
        fetch(m, 0x8DED, 2);  m->y = nz(m, m->y + 1);
        fetch(m, 0x8DEE, 3);  { Word at = kf_demoInputIndex_03CD; Byte old = modify(m, at); write8(m, at, nz(m, old + 1)); }
        fetch(m, 0x8DF1, 3);  m->a = nz(m, read8(m, indexed(m, kf_DemoInputTimes_81EE, m->y, false)));
        fetch(m, 0x8DF4, 3);  write8(m, kf_demoInputTime_0539, m->a);
        fetch(m, 0x8DF7, 2);  if (m->p & Zero) return branch(m, 0x8DF9, 0x8E0A);
        return leave(m, 0x8DF9, Fallthrough);
    }

    case 0x8DF9: {
        fetch(m, 0x8DF9, 3);  m->a = nz(m, read8(m, indexed(m, kf_DemoInputs_8184, m->y, false)));
        fetch(m, 0x8DFC, 2);  write8(m, kf_playerInput_006A, m->a);
        fetch(m, 0x8DFE, 2);  m->a = nz(m, m->a & 0xC0);
        fetch(m, 0x8E00, 3);  m->a = nz(m, m->a & read8(m, kf_attackLatch_036B));
        fetch(m, 0x8E03, 3);  write8(m, kf_attackLatch_036B, m->a);
        fetch(m, 0x8E06, 3);  { Word at = kf_demoInputTime_0539; Byte old = modify(m, at); write8(m, at, nz(m, old - 1)); }
        fetch(m, 0x8E09, 2);  read8(m, 0x100 + m->sp); m->pc = pull_pc(m);
        read8(m, m->pc++); return SubReturn;
    }

    case 0x8E0A: {
        fetch(m, 0x8E0A, 3);  return leave(m, kf_BackToTitle_894F, Jump);
    }

    case kf_ResetScroll_8E0D: {
        // @8E0D Reset the PPU write latch and both scroll axes, then clear the low 4 bits of PPUCTRL and its shadow.
        fetch(m, 0x8E0D, 3);  m->a = nz(m, read8(m, 0x2002));
        fetch(m, 0x8E10, 2);  m->a = nz(m, 0x00);
        fetch(m, 0x8E12, 3);  write8(m, 0x2005, m->a);
        fetch(m, 0x8E15, 3);  write8(m, 0x2005, m->a);
        fetch(m, 0x8E18, 2);  m->a = nz(m, read8(m, kf_ppuCtrlShadow_0010));
        fetch(m, 0x8E1A, 2);  m->a = nz(m, m->a & 0xF0);
        return leave(m, kf_WritePpuCtrlAndShadow_8E1C, Fallthrough);
    }

    case kf_WritePpuCtrlAndShadow_8E1C: {
        // @8E1C Write A to PPUCTRL and $10 together so later scroll changes preserve the selected NMI state.
        fetch(m, 0x8E1C, 3);  write8(m, 0x2000, m->a);
        fetch(m, 0x8E1F, 2);  write8(m, kf_ppuCtrlShadow_0010, m->a);
        fetch(m, 0x8E21, 2);  read8(m, 0x100 + m->sp); m->pc = pull_pc(m);
        read8(m, m->pc++); return SubReturn;
    }

    case kf_WaitSprite0Hit_8E22: {
        // @8E22 Poll bit 6 of PPUSTATUS for sprite zero overlap before switching from the scoreboard to the hall scroll.
        fetch(m, 0x8E22, 3);  m->a = nz(m, read8(m, 0x2002));
        fetch(m, 0x8E25, 2);  m->a = nz(m, m->a & 0x40);
        fetch(m, 0x8E27, 2);  if (m->p & Zero) return branch(m, 0x8E29, kf_WaitSprite0Hit_8E22);
        return leave(m, 0x8E29, Fallthrough);
    }

    case 0x8E29: {
        fetch(m, 0x8E29, 2);
        fetch(m, 0x8E2A, 2);
        fetch(m, 0x8E2B, 2);
        fetch(m, 0x8E2C, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0x8E2E); read8(m, 0x8E2E);
        return leave(m, kf_SetGameScroll_8E85, Call); /* resumes at 0x8E2F unless redirected */
    }

    case 0x8E2F: {
        fetch(m, 0x8E2F, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0x8E31); read8(m, 0x8E31);
        return leave(m, kf_WorldToScreenX_D5FE, Call); /* resumes at 0x8E32 unless redirected */
    }

    case 0x8E32: {
        fetch(m, 0x8E32, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0x8E34); read8(m, 0x8E34);
        return leave(m, kf_CalcPlayerDistances_B9D8, Call); /* resumes at 0x8E35 unless redirected */
    }

    case 0x8E35: {
        fetch(m, 0x8E35, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0x8E37); read8(m, 0x8E37);
        return leave(m, kf_CalcSideOfPlayer_BA0D, Call); /* resumes at 0x8E38 unless redirected */
    }

    case 0x8E38: {
        fetch(m, 0x8E38, 2);  m->x = nz(m, 0x22);
        fetch(m, 0x8E3A, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0x8E3C); read8(m, 0x8E3C);
        return leave(m, kf_DelayLoop_8EBD, Call); /* resumes at 0x8E3D unless redirected */
    }

    case 0x8E3D: {
        fetch(m, 0x8E3D, 2);  m->a = nz(m, read8(m, kf_floorBanner_0071));
        fetch(m, 0x8E3F, 2);  if (m->p & Zero) return branch(m, 0x8E41, 0x8E50);
        return leave(m, 0x8E41, Fallthrough);
    }

    case 0x8E41: {
        fetch(m, 0x8E41, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0x8E43); read8(m, 0x8E43);
        return leave(m, kf_ResetScroll_8E0D, Call); /* resumes at 0x8E44 unless redirected */
    }

    case 0x8E44: {
        fetch(m, 0x8E44, 2);  m->x = nz(m, 0x30);
        fetch(m, 0x8E46, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0x8E48); read8(m, 0x8E48);
        return leave(m, kf_DelayLoop_8EBD, Call); /* resumes at 0x8E49 unless redirected */
    }

    case 0x8E49: {
        fetch(m, 0x8E49, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0x8E4B); read8(m, 0x8E4B);
        return leave(m, kf_SetEdgeScroll_8E9B, Call); /* resumes at 0x8E4C unless redirected */
    }

    case 0x8E4C: {
        fetch(m, 0x8E4C, 2);  m->x = nz(m, 0x42);
        fetch(m, 0x8E4E, 2);  if (!(m->p & Zero)) return branch(m, 0x8E50, 0x8E82);
        return leave(m, 0x8E50, Fallthrough);
    }

    case 0x8E50: {
        // @8E50 Build OAM and update the score. A pose change skips both alternating HUD jobs during this split.
        fetch(m, 0x8E50, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0x8E52); read8(m, 0x8E52);
        return leave(m, kf_SetEdgeScroll_8E9B, Call); /* resumes at 0x8E53 unless redirected */
    }

    case 0x8E53: {
        fetch(m, 0x8E53, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0x8E55); read8(m, 0x8E55);
        return leave(m, kf_BuildOam_8A03, Call); /* resumes at 0x8E56 unless redirected */
    }

    case 0x8E56: {
        fetch(m, 0x8E56, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0x8E58); read8(m, 0x8E58);
        return leave(m, kf_AddScore_CBA4, Call); /* resumes at 0x8E59 unless redirected */
    }

    case 0x8E59: {
        fetch(m, 0x8E59, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0x8E5B); read8(m, 0x8E5B);
        return leave(m, kf_PutFloorTime_C772, Call); /* resumes at 0x8E5C unless redirected */
    }

    case 0x8E5C: {
        fetch(m, 0x8E5C, 3);  m->a = nz(m, read8(m, kf_playerFrameChanged_038F));
        fetch(m, 0x8E5F, 2);  if (!(m->p & Zero)) return branch(m, 0x8E61, 0x8E80);
        return leave(m, 0x8E61, Fallthrough);
    }

    case 0x8E61: {
        fetch(m, 0x8E61, 2);  m->a = nz(m, read8(m, kf_hudToggle_0070));
        fetch(m, 0x8E63, 2);  m->a = nz(m, m->a ^ 0x01);
        fetch(m, 0x8E65, 2);  write8(m, kf_hudToggle_0070, m->a);
        fetch(m, 0x8E67, 2);  if (m->p & Zero) return branch(m, 0x8E69, 0x8E76);
        return leave(m, 0x8E69, Fallthrough);
    }

    case 0x8E69: {
        fetch(m, 0x8E69, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0x8E6B); read8(m, 0x8E6B);
        return leave(m, kf_UpdateTopScore_CBFF, Call); /* resumes at 0x8E6C unless redirected */
    }

    case 0x8E6C: {
        fetch(m, 0x8E6C, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0x8E6E); read8(m, 0x8E6E);
        return leave(m, kf_PutTopScore_CC31, Call); /* resumes at 0x8E6F unless redirected */
    }

    case 0x8E6F: {
        fetch(m, 0x8E6F, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0x8E71); read8(m, 0x8E71);
        return leave(m, kf_PutScore_CBCF, Call); /* resumes at 0x8E72 unless redirected */
    }

    case 0x8E72: {
        fetch(m, 0x8E72, 2);  m->x = nz(m, 0x0E);
        fetch(m, 0x8E74, 2);  if (!(m->p & Zero)) return branch(m, 0x8E76, 0x8E82);
        return leave(m, 0x8E76, Fallthrough);
    }

    case 0x8E76: {
        fetch(m, 0x8E76, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0x8E78); read8(m, 0x8E78);
        return leave(m, kf_PutLives_CC6B, Call); /* resumes at 0x8E79 unless redirected */
    }

    case 0x8E79: {
        fetch(m, 0x8E79, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0x8E7B); read8(m, 0x8E7B);
        return leave(m, kf_BlinkFloorMarker_CD05, Call); /* resumes at 0x8E7C unless redirected */
    }

    case 0x8E7C: {
        fetch(m, 0x8E7C, 2);  m->x = nz(m, 0x10);
        fetch(m, 0x8E7E, 2);  if (!(m->p & Zero)) return branch(m, 0x8E80, 0x8E82);
        return leave(m, 0x8E80, Fallthrough);
    }

    case 0x8E80: {
        fetch(m, 0x8E80, 2);  m->x = nz(m, 0x12);
        return leave(m, 0x8E82, Fallthrough);
    }

    case 0x8E82: {
        fetch(m, 0x8E82, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0x8E84); read8(m, 0x8E84);
        return leave(m, kf_DelayLoop_8EBD, Call); /* resumes at kf_SetGameScroll_8E85 unless redirected */
    }

    case kf_SetGameScroll_8E85: {
        // @8E85 Set horizontal scroll from $12, use page bit 0 of $61 and include the extra control bits from $63.
        fetch(m, 0x8E85, 3);  m->a = nz(m, read8(m, 0x2002));
        fetch(m, 0x8E88, 2);  m->a = nz(m, read8(m, kf_scrollX_0012));
        fetch(m, 0x8E8A, 3);  write8(m, 0x2005, m->a);
        fetch(m, 0x8E8D, 2);  m->a = nz(m, 0x00);
        fetch(m, 0x8E8F, 3);  write8(m, 0x2005, m->a);
        fetch(m, 0x8E92, 2);  m->a = nz(m, read8(m, kf_scrollNametable_0061));
        fetch(m, 0x8E94, 2);  m->a = nz(m, m->a & 0x01);
        fetch(m, 0x8E96, 2);  m->a = nz(m, m->a | read8(m, kf_ppuCtrlExtra_0063));
        fetch(m, 0x8E98, 3);  return leave(m, kf_SetPpuCtrlNametable_8EAF, Jump);
    }

    case kf_SetEdgeScroll_8E9B: {
        // @8E9B Give the player strip its own horizontal scroll from $64 and page bit from $62, with zero vertical scroll.
        fetch(m, 0x8E9B, 3);  m->a = nz(m, read8(m, 0x2002));
        fetch(m, 0x8E9E, 2);  m->a = nz(m, read8(m, kf_playerEdgeX_0064));
        fetch(m, 0x8EA0, 3);  write8(m, 0x2005, m->a);
        fetch(m, 0x8EA3, 2);  m->a = nz(m, 0x00);
        fetch(m, 0x8EA5, 3);  write8(m, 0x2005, m->a);
        fetch(m, 0x8EA8, 2);  m->a = nz(m, read8(m, kf_playerEdgeXHi_0062));
        fetch(m, 0x8EAA, 2);  m->a = nz(m, m->a & 0x01);
        fetch(m, 0x8EAC, 3);  return leave(m, kf_SetPpuCtrlNametable_8EAF, Jump);
    }

    case kf_SetPpuCtrlNametable_8EAF: {
        // @8EAF Clear the low 3 bits of the PPUCTRL shadow, merge the requested bits and write both copies.
        fetch(m, 0x8EAF, 2);  write8(m, 0x0000, m->a);
        fetch(m, 0x8EB1, 2);  m->a = nz(m, read8(m, kf_ppuCtrlShadow_0010));
        fetch(m, 0x8EB3, 2);  m->a = nz(m, m->a & 0xF8);
        fetch(m, 0x8EB5, 2);  m->a = nz(m, m->a | read8(m, 0x0000));
        fetch(m, 0x8EB7, 3);  write8(m, 0x2000, m->a);
        fetch(m, 0x8EBA, 2);  write8(m, kf_ppuCtrlShadow_0010, m->a);
        fetch(m, 0x8EBC, 2);  read8(m, 0x100 + m->sp); m->pc = pull_pc(m);
        read8(m, m->pc++); return SubReturn;
    }

    case kf_DelayLoop_8EBD: {
        // @8EBD For nonzero X, the loop takes 86 CPU cycles per count minus 1 cycle for the final branch, excluding RTS.
        fetch(m, 0x8EBD, 2);  m->y = nz(m, 0x10);
        return leave(m, 0x8EBF, Fallthrough);
    }

    case 0x8EBF: {
        fetch(m, 0x8EBF, 2);  m->y = nz(m, m->y - 1);
        fetch(m, 0x8EC0, 2);  if (!(m->p & Zero)) return branch(m, 0x8EC2, 0x8EBF);
        return leave(m, 0x8EC2, Fallthrough);
    }

    case 0x8EC2: {
        fetch(m, 0x8EC2, 2);  m->x = nz(m, m->x - 1);
        fetch(m, 0x8EC3, 2);  if (!(m->p & Zero)) return branch(m, 0x8EC5, kf_DelayLoop_8EBD);
        return leave(m, 0x8EC5, Fallthrough);
    }

    case 0x8EC5: {
        fetch(m, 0x8EC5, 2);  read8(m, 0x100 + m->sp); m->pc = pull_pc(m);
        read8(m, m->pc++); return SubReturn;
    }

    case kf_DrawMetasprite_8EC6: {
        // @8EC6 Reverse the column positions when bit 6 is set and skip columns marked $FF before writing list A.
        fetch(m, 0x8EC6, 2);  m->y = nz(m, 0x06);
        fetch(m, 0x8EC8, 2);  m->a = nz(m, 0xFF);
        return leave(m, 0x8ECA, Fallthrough);
    }

    case 0x8ECA: {
        fetch(m, 0x8ECA, 3);  write8(m, indexed(m, kf_metaColumnX_035F, m->y, true), m->a);
        fetch(m, 0x8ECD, 2);  m->y = nz(m, m->y - 1);
        fetch(m, 0x8ECE, 2);  if (!(m->p & Zero)) return branch(m, 0x8ED0, 0x8ECA);
        return leave(m, 0x8ED0, Fallthrough);
    }

    case 0x8ED0: {
        fetch(m, 0x8ED0, 2);  m->a = nz(m, read8(m, indexed(m, pointer(m, 0x0003), m->y, false)));
        fetch(m, 0x8ED2, 2);  write8(m, 0x0007, m->a);
        fetch(m, 0x8ED4, 2);  m->x = nz(m, read8(m, 0x0001));
        fetch(m, 0x8ED6, 2);  m->a = nz(m, read8(m, 0x0005));
        fetch(m, 0x8ED8, 2);  m->a = nz(m, m->a & 0x40);
        fetch(m, 0x8EDA, 2);  if (!(m->p & Zero)) return branch(m, 0x8EDC, 0x8EF2);
        return leave(m, 0x8EDC, Fallthrough);
    }

    case 0x8EDC: {
        fetch(m, 0x8EDC, 2);  m->a = nz(m, read8(m, 0x0000));
        return leave(m, 0x8EDE, Fallthrough);
    }

    case 0x8EDE: {
        fetch(m, 0x8EDE, 2);  Byte rhs = 0x01; compare(m, m->x, rhs);
        fetch(m, 0x8EE0, 2);  if (m->x != rhs) return branch(m, 0x8EE2, 0x8EE5);
        return leave(m, 0x8EE2, Fallthrough);
    }

    case 0x8EE2: {
        fetch(m, 0x8EE2, 3);  write8(m, indexed(m, 0x0360, m->y, true), m->a);
        return leave(m, 0x8EE5, Fallthrough);
    }

    case 0x8EE5: {
        fetch(m, 0x8EE5, 2);  m->p &= ~Carry;
        fetch(m, 0x8EE6, 2);  m->a = add_carry(m, 0x08);
        fetch(m, 0x8EE8, 2);  if (!(m->p & Carry)) return branch(m, 0x8EEA, 0x8EEB);
        return leave(m, 0x8EEA, Fallthrough);
    }

    case 0x8EEA: {
        fetch(m, 0x8EEA, 2);  m->x = nz(m, m->x + 1);
        return leave(m, 0x8EEB, Fallthrough);
    }

    case 0x8EEB: {
        fetch(m, 0x8EEB, 2);  m->y = nz(m, m->y + 1);
        fetch(m, 0x8EEC, 2);  Byte rhs = read8(m, 0x0007); compare(m, m->y, rhs);
        fetch(m, 0x8EEE, 2);  if (m->y != rhs) return branch(m, 0x8EF0, 0x8EDE);
        return leave(m, 0x8EF0, Fallthrough);
    }

    case 0x8EF0: {
        fetch(m, 0x8EF0, 2);  if (m->p & Zero) return branch(m, 0x8EF2, 0x8F06);
        return leave(m, 0x8EF2, Fallthrough);
    }

    case 0x8EF2: {
        fetch(m, 0x8EF2, 2);  m->y = nz(m, read8(m, 0x0007));
        fetch(m, 0x8EF4, 2);  m->a = nz(m, read8(m, 0x0000));
        return leave(m, 0x8EF6, Fallthrough);
    }

    case 0x8EF6: {
        fetch(m, 0x8EF6, 2);  Byte rhs = 0x01; compare(m, m->x, rhs);
        fetch(m, 0x8EF8, 2);  if (m->x != rhs) return branch(m, 0x8EFA, 0x8EFD);
        return leave(m, 0x8EFA, Fallthrough);
    }

    case 0x8EFA: {
        fetch(m, 0x8EFA, 3);  write8(m, indexed(m, kf_metaColumnX_035F, m->y, true), m->a);
        return leave(m, 0x8EFD, Fallthrough);
    }

    case 0x8EFD: {
        fetch(m, 0x8EFD, 2);  m->p &= ~Carry;
        fetch(m, 0x8EFE, 2);  m->a = add_carry(m, 0x08);
        fetch(m, 0x8F00, 2);  if (!(m->p & Carry)) return branch(m, 0x8F02, 0x8F03);
        return leave(m, 0x8F02, Fallthrough);
    }

    case 0x8F02: {
        fetch(m, 0x8F02, 2);  m->x = nz(m, m->x + 1);
        return leave(m, 0x8F03, Fallthrough);
    }

    case 0x8F03: {
        fetch(m, 0x8F03, 2);  m->y = nz(m, m->y - 1);
        fetch(m, 0x8F04, 2);  if (!(m->p & Zero)) return branch(m, 0x8F06, 0x8EF6);
        return leave(m, 0x8F06, Fallthrough);
    }

    case 0x8F06: {
        fetch(m, 0x8F06, 2);  m->y = nz(m, 0x01);
        fetch(m, 0x8F08, 2);  m->a = nz(m, read8(m, indexed(m, pointer(m, 0x0003), m->y, false)));
        fetch(m, 0x8F0A, 2);  write8(m, 0x0007, m->a);
        fetch(m, 0x8F0C, 2);  m->y = nz(m, m->y + 1);
        fetch(m, 0x8F0D, 2);  m->a = nz(m, read8(m, indexed(m, pointer(m, 0x0003), m->y, false)));
        fetch(m, 0x8F0F, 2);  write8(m, 0x0008, m->a);
        return leave(m, 0x8F11, Fallthrough);
    }

    case 0x8F11: {
        fetch(m, 0x8F11, 2);  m->x = nz(m, read8(m, 0x0008));
        fetch(m, 0x8F13, 3);  m->a = nz(m, read8(m, indexed(m, 0x0360, m->x, false)));
        fetch(m, 0x8F16, 2);  Byte rhs = 0xFF; compare(m, m->a, rhs);
        fetch(m, 0x8F18, 2);  if (m->a == rhs) return branch(m, 0x8F1A, 0x8F4D);
        return leave(m, 0x8F1A, Fallthrough);
    }

    case 0x8F1A: {
        fetch(m, 0x8F1A, 2);  write8(m, 0x0000, m->a);
        fetch(m, 0x8F1C, 2);  m->y = nz(m, m->y + 1);
        fetch(m, 0x8F1D, 2);  m->a = nz(m, read8(m, indexed(m, pointer(m, 0x0003), m->y, false)));
        fetch(m, 0x8F1F, 2);  write8(m, 0x000A, m->a);
        fetch(m, 0x8F21, 2);  m->y = nz(m, m->y + 1);
        fetch(m, 0x8F22, 2);  m->a = nz(m, read8(m, indexed(m, pointer(m, 0x0003), m->y, false)));
        fetch(m, 0x8F24, 2);  m->p &= ~Carry;
        fetch(m, 0x8F25, 2);  m->a = add_carry(m, read8(m, 0x0002));
        fetch(m, 0x8F27, 2);  m->x = nz(m, read8(m, 0x0006));
        return leave(m, 0x8F29, Fallthrough);
    }

    case 0x8F29: {
        fetch(m, 0x8F29, 2);  write8(m, 0x0001, m->a);
        fetch(m, 0x8F2B, 3);  write8(m, indexed(m, kf_sprListA_0600, m->x, true), m->a);
        fetch(m, 0x8F2E, 2);  m->y = nz(m, m->y + 1);
        fetch(m, 0x8F2F, 2);  m->a = nz(m, read8(m, indexed(m, pointer(m, 0x0003), m->y, false)));
        fetch(m, 0x8F31, 3);  write8(m, indexed(m, 0x0601, m->x, true), m->a);
        fetch(m, 0x8F34, 2);  m->a = nz(m, read8(m, 0x0000));
        fetch(m, 0x8F36, 3);  write8(m, indexed(m, 0x0603, m->x, true), m->a);
        fetch(m, 0x8F39, 2);  m->a = nz(m, read8(m, 0x0005));
        fetch(m, 0x8F3B, 3);  write8(m, indexed(m, 0x0602, m->x, true), m->a);
        fetch(m, 0x8F3E, 2);  m->x = nz(m, m->x + 1);
        fetch(m, 0x8F3F, 2);  m->x = nz(m, m->x + 1);
        fetch(m, 0x8F40, 2);  m->x = nz(m, m->x + 1);
        fetch(m, 0x8F41, 2);  m->x = nz(m, m->x + 1);
        fetch(m, 0x8F42, 2);  m->a = nz(m, 0x08);
        fetch(m, 0x8F44, 2);  m->p &= ~Carry;
        fetch(m, 0x8F45, 2);  m->a = add_carry(m, read8(m, 0x0001));
        fetch(m, 0x8F47, 2);  { Word at = 0x000A; Byte old = modify(m, at); write8(m, at, nz(m, old - 1)); }
        fetch(m, 0x8F49, 2);  if (!(m->p & Zero)) return branch(m, 0x8F4B, 0x8F29);
        return leave(m, 0x8F4B, Fallthrough);
    }

    case 0x8F4B: {
        fetch(m, 0x8F4B, 2);  write8(m, 0x0006, m->x);
        return leave(m, 0x8F4D, Fallthrough);
    }

    case 0x8F4D: {
        fetch(m, 0x8F4D, 2);  { Word at = 0x0008; Byte old = modify(m, at); write8(m, at, nz(m, old + 1)); }
        fetch(m, 0x8F4F, 2);  { Word at = 0x0007; Byte old = modify(m, at); write8(m, at, nz(m, old - 1)); }
        fetch(m, 0x8F51, 2);  if (!(m->p & Zero)) return branch(m, 0x8F53, 0x8F11);
        return leave(m, 0x8F53, Fallthrough);
    }

    case 0x8F53: {
        fetch(m, 0x8F53, 2);  read8(m, 0x100 + m->sp); m->pc = pull_pc(m);
        read8(m, m->pc++); return SubReturn;
    }

    case kf_ClearNametables_8F54: {
        // @8F54 Discard the pending RAM command list and clear the nametables at $2000 and $2400 in order.
        fetch(m, 0x8F54, 2);  m->a = nz(m, 0x00);
        fetch(m, 0x8F56, 3);  write8(m, kf_ppuBufLen_0300, m->a);
        fetch(m, 0x8F59, 3);  write8(m, kf_ppuBuffer_0301, m->a);
        fetch(m, 0x8F5C, 2);  m->a = nz(m, 0x20);
        fetch(m, 0x8F5E, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0x8F60); read8(m, 0x8F60);
        return leave(m, kf_ClearNametable_8F63, Call); /* resumes at 0x8F61 unless redirected */
    }

    case 0x8F61: {
        fetch(m, 0x8F61, 2);  m->a = nz(m, 0x24);
        return leave(m, kf_ClearNametable_8F63, Fallthrough);
    }

    case kf_ClearNametable_8F63: {
        // @8F63 Fill 1,024 bytes with tile $FC, then overwrite the last 64 bytes with zeroes for the attributes.
        fetch(m, 0x8F63, 2);  write8(m, 0x0000, m->a);
        fetch(m, 0x8F65, 3);  m->a = nz(m, read8(m, 0x2002));
        fetch(m, 0x8F68, 2);  m->a = nz(m, read8(m, kf_ppuCtrlShadow_0010));
        fetch(m, 0x8F6A, 2);  m->a = nz(m, m->a & 0xFB);
        fetch(m, 0x8F6C, 3);  write8(m, 0x2000, m->a);
        fetch(m, 0x8F6F, 2);  m->a = nz(m, read8(m, 0x0000));
        fetch(m, 0x8F71, 3);  write8(m, 0x2006, m->a);
        fetch(m, 0x8F74, 2);  m->a = nz(m, 0x00);
        fetch(m, 0x8F76, 3);  write8(m, 0x2006, m->a);
        fetch(m, 0x8F79, 2);  m->x = nz(m, 0x04);
        fetch(m, 0x8F7B, 2);  m->y = nz(m, 0x00);
        fetch(m, 0x8F7D, 2);  m->a = nz(m, 0xFC);
        return leave(m, 0x8F7F, Fallthrough);
    }

    case 0x8F7F: {
        fetch(m, 0x8F7F, 3);  write8(m, 0x2007, m->a);
        fetch(m, 0x8F82, 2);  m->y = nz(m, m->y - 1);
        fetch(m, 0x8F83, 2);  if (!(m->p & Zero)) return branch(m, 0x8F85, 0x8F7F);
        return leave(m, 0x8F85, Fallthrough);
    }

    case 0x8F85: {
        fetch(m, 0x8F85, 2);  m->x = nz(m, m->x - 1);
        fetch(m, 0x8F86, 2);  if (!(m->p & Zero)) return branch(m, 0x8F88, 0x8F7F);
        return leave(m, 0x8F88, Fallthrough);
    }

    case 0x8F88: {
        fetch(m, 0x8F88, 2);  m->a = nz(m, read8(m, 0x0000));
        fetch(m, 0x8F8A, 2);  m->p &= ~Carry;
        fetch(m, 0x8F8B, 2);  m->a = add_carry(m, 0x03);
        fetch(m, 0x8F8D, 3);  write8(m, 0x2006, m->a);
        fetch(m, 0x8F90, 2);  m->a = nz(m, 0xC0);
        fetch(m, 0x8F92, 3);  write8(m, 0x2006, m->a);
        fetch(m, 0x8F95, 2);  m->y = nz(m, 0x40);
        fetch(m, 0x8F97, 2);  m->a = nz(m, 0x00);
        return leave(m, 0x8F99, Fallthrough);
    }

    case 0x8F99: {
        fetch(m, 0x8F99, 3);  write8(m, 0x2007, m->a);
        fetch(m, 0x8F9C, 2);  m->y = nz(m, m->y - 1);
        fetch(m, 0x8F9D, 2);  if (!(m->p & Zero)) return branch(m, 0x8F9F, 0x8F99);
        return leave(m, 0x8F9F, Fallthrough);
    }

    case 0x8F9F: {
        fetch(m, 0x8F9F, 2);  read8(m, 0x100 + m->sp); m->pc = pull_pc(m);
        read8(m, m->pc++); return SubReturn;
    }

    case kf_DisplayOff_8FA0: {
        // @8FA0 Blank rendering through PPUMASK without changing the saved mask at $11.
        fetch(m, 0x8FA0, 2);  m->a = nz(m, 0x00);
        fetch(m, 0x8FA2, 3);  write8(m, 0x2001, m->a);
        fetch(m, 0x8FA5, 2);  read8(m, 0x100 + m->sp); m->pc = pull_pc(m);
        read8(m, m->pc++); return SubReturn;
    }

    case kf_HideAllSprites_8FA6: {
        // @8FA6 Fill all 256 bytes of the OAM buffer with $F8 so the next DMA puts every sprite offscreen.
        fetch(m, 0x8FA6, 2);  m->a = nz(m, 0xF8);
        fetch(m, 0x8FA8, 2);  m->y = nz(m, 0x00);
        return leave(m, 0x8FAA, Fallthrough);
    }

    case 0x8FAA: {
        fetch(m, 0x8FAA, 3);  write8(m, indexed(m, kf_oamBuffer_0200, m->y, true), m->a);
        fetch(m, 0x8FAD, 2);  m->y = nz(m, m->y - 1);
        fetch(m, 0x8FAE, 2);  if (!(m->p & Zero)) return branch(m, 0x8FB0, 0x8FAA);
        return leave(m, 0x8FB0, Fallthrough);
    }

    case 0x8FB0: {
        fetch(m, 0x8FB0, 2);  read8(m, 0x100 + m->sp); m->pc = pull_pc(m);
        read8(m, m->pc++); return SubReturn;
    }

    case kf_InitPpuCtrlScroll_8FB1: {
        // @8FB1 Select the upper background pattern table with NMI disabled and zero both saved and hardware scroll values.
        fetch(m, 0x8FB1, 2);  m->a = nz(m, 0x10);
        fetch(m, 0x8FB3, 3);  write8(m, 0x2000, m->a);
        fetch(m, 0x8FB6, 2);  write8(m, kf_ppuCtrlShadow_0010, m->a);
        fetch(m, 0x8FB8, 2);  m->a = nz(m, 0x00);
        fetch(m, 0x8FBA, 2);  write8(m, kf_scrollX_0012, m->a);
        fetch(m, 0x8FBC, 3);  write8(m, 0x2005, m->a);
        fetch(m, 0x8FBF, 2);  write8(m, kf_scrollY_0013, m->a);
        fetch(m, 0x8FC1, 3);  write8(m, 0x2005, m->a);
        fetch(m, 0x8FC4, 2);  read8(m, 0x100 + m->sp); m->pc = pull_pc(m);
        read8(m, m->pc++); return SubReturn;
    }

    case kf_ReadJoypads_8FC5: {
        // @8FC5 Clear the two match counters, call the reader for port 1 and fall through for port 2, even on paused frames.
        fetch(m, 0x8FC5, 2);  m->a = nz(m, 0x01);
        fetch(m, 0x8FC7, 3);  write8(m, 0x4016, m->a);
        fetch(m, 0x8FCA, 2);  m->x = nz(m, 0x00);
        fetch(m, 0x8FCC, 2);  m->a = nz(m, 0x00);
        fetch(m, 0x8FCE, 3);  write8(m, 0x4016, m->a);
        fetch(m, 0x8FD1, 2);  write8(m, 0x0003, m->a);
        fetch(m, 0x8FD3, 2);  write8(m, 0x0004, m->a);
        fetch(m, 0x8FD5, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0x8FD7); read8(m, 0x8FD7);
        return leave(m, kf_ReadJoypad_8FD9, Call); /* resumes at 0x8FD8 unless redirected */
    }

    case 0x8FD8: {
        fetch(m, 0x8FD8, 2);  m->x = nz(m, m->x + 1);
        return leave(m, kf_ReadJoypad_8FD9, Fallthrough);
    }

    case kf_ReadJoypad_8FD9: {
        // @8FD9 Compare each sample with the previous accumulator value. Two matches suffice even with a mismatch between them.
        fetch(m, 0x8FD9, 2);  m->y = nz(m, 0x08);
        fetch(m, 0x8FDB, 2);  write8(m, 0x0002, m->a);
        fetch(m, 0x8FDD, 2);  m->a = nz(m, 0x01);
        fetch(m, 0x8FDF, 3);  write8(m, 0x4016, m->a);
        fetch(m, 0x8FE2, 2);  m->a = nz(m, 0x00);
        fetch(m, 0x8FE4, 3);  write8(m, 0x4016, m->a);
        return leave(m, 0x8FE7, Fallthrough);
    }

    case 0x8FE7: {
        // @8FE7 OR the low 2 port bits for each button and rotate 8 reads into one byte with button A in bit 7.
        fetch(m, 0x8FE7, 2);  push(m, m->a);
        fetch(m, 0x8FE8, 3);  m->a = nz(m, read8(m, indexed(m, 0x4016, m->x, false)));
        fetch(m, 0x8FEB, 2);  write8(m, 0x0000, m->a);
        fetch(m, 0x8FED, 2);  m->a = shift_right(m, m->a, false);
        fetch(m, 0x8FEE, 2);  m->a = nz(m, m->a | read8(m, 0x0000));
        fetch(m, 0x8FF0, 2);  m->a = shift_right(m, m->a, false);
        fetch(m, 0x8FF1, 2);  read8(m, 0x100 + m->sp); m->a = nz(m, pull(m));
        fetch(m, 0x8FF2, 2);  m->a = shift_left(m, m->a, true);
        fetch(m, 0x8FF3, 2);  m->y = nz(m, m->y - 1);
        fetch(m, 0x8FF4, 2);  if (!(m->p & Zero)) return branch(m, 0x8FF6, 0x8FE7);
        return leave(m, 0x8FF6, Fallthrough);
    }

    case 0x8FF6: {
        fetch(m, 0x8FF6, 2);  Byte rhs = read8(m, 0x0002); compare(m, m->a, rhs);
        fetch(m, 0x8FF8, 2);  if (m->a != rhs) return branch(m, 0x8FFA, kf_ReadJoypad_8FD9);
        return leave(m, 0x8FFA, Fallthrough);
    }

    case 0x8FFA: {
        fetch(m, 0x8FFA, 2);  { Word at = zp_index(m, 0x0003, m->x); Byte old = modify(m, at); write8(m, at, nz(m, old + 1)); }
        fetch(m, 0x8FFC, 2);  m->y = nz(m, read8(m, zp_index(m, 0x0003, m->x)));
        fetch(m, 0x8FFE, 2);  Byte rhs = 0x02; compare(m, m->y, rhs);
        fetch(m, 0x9000, 2);  if (m->y < rhs) return branch(m, 0x9002, kf_ReadJoypad_8FD9);
        return leave(m, 0x9002, Fallthrough);
    }

    case 0x9002: {
        fetch(m, 0x9002, 2);  write8(m, 0x0000, m->x);
        fetch(m, 0x9004, 2);  { Word at = 0x0000; Byte old = modify(m, at); write8(m, at, shift_left(m, old, false)); }
        fetch(m, 0x9006, 2);  m->x = nz(m, read8(m, 0x0000));
        fetch(m, 0x9008, 2);  m->y = nz(m, read8(m, zp_index(m, kf_joypads_0014, m->x)));
        fetch(m, 0x900A, 2);  write8(m, 0x0001, m->y);
        fetch(m, 0x900C, 2);  { Word at = 0x0000; Byte old = modify(m, at); write8(m, at, shift_right(m, old, false)); }
        fetch(m, 0x900E, 2);  m->y = nz(m, read8(m, 0x0000));
        fetch(m, 0x9010, 2);  write8(m, zp_index(m, kf_joypads_0014, m->x), m->a);
        fetch(m, 0x9012, 2);  write8(m, zp_index(m, 0x0015, m->x), m->a);
        fetch(m, 0x9014, 3);  m->a = nz(m, read8(m, kf_demoMode_0537));
        fetch(m, 0x9017, 2);  if (!(m->p & Zero)) return branch(m, 0x9019, 0x9031);
        return leave(m, 0x9019, Fallthrough);
    }

    case 0x9019: {
        // @9019 Outside demos, clear released attack latches and suppress a held A only in the second copy of the pad byte.
        fetch(m, 0x9019, 2);  m->a = nz(m, read8(m, zp_index(m, 0x0015, m->x)));
        fetch(m, 0x901B, 2);  m->a = nz(m, m->a & 0xC0);
        fetch(m, 0x901D, 3);  m->a = nz(m, m->a & read8(m, indexed(m, kf_attackLatch_036B, m->y, false)));
        fetch(m, 0x9020, 3);  write8(m, indexed(m, kf_attackLatch_036B, m->y, true), m->a);
        fetch(m, 0x9023, 2);  m->a = nz(m, read8(m, zp_index(m, kf_joypads_0014, m->x)));
        fetch(m, 0x9025, 2);  m->a = nz(m, m->a & 0xFF);
        fetch(m, 0x9027, 2);  if (!(m->p & Negative)) return branch(m, 0x9029, 0x9031);
        return leave(m, 0x9029, Fallthrough);
    }

    case 0x9029: {
        fetch(m, 0x9029, 2);  bit_test(m, read8(m, 0x0001));
        fetch(m, 0x902B, 2);  if (!(m->p & Negative)) return branch(m, 0x902D, 0x9031);
        return leave(m, 0x902D, Fallthrough);
    }

    case 0x902D: {
        fetch(m, 0x902D, 2);  m->a = nz(m, m->a & 0x7F);
        fetch(m, 0x902F, 2);  write8(m, zp_index(m, 0x0015, m->x), m->a);
        return leave(m, 0x9031, Fallthrough);
    }

    case 0x9031: {
        fetch(m, 0x9031, 2);  read8(m, 0x100 + m->sp); m->pc = pull_pc(m);
        read8(m, m->pc++); return SubReturn;
    }

    case kf_UpdatePlayer_A482: {
        // @A482 Skip input during recovery, a pending hit or an action lock, and when the health byte is negative.
        fetch(m, 0xA482, 2);  m->a = nz(m, read8(m, kf_playerAction_0069));
        fetch(m, 0xA484, 2);  m->a = nz(m, m->a & 0x08);
        fetch(m, 0xA486, 2);  m->a = nz(m, m->a | read8(m, kf_actionLockTimer_0023));
        fetch(m, 0xA488, 3);  m->a = nz(m, m->a | read8(m, kf_playerHit_0496));
        fetch(m, 0xA48B, 2);  if (!(m->p & Zero)) return branch(m, 0xA48D, 0xA4CC);
        return leave(m, 0xA48D, Fallthrough);
    }

    case 0xA48D: {
        fetch(m, 0xA48D, 3);  m->a = nz(m, read8(m, kf_playerHealth_04A6));
        fetch(m, 0xA490, 2);  if (m->p & Negative) return branch(m, 0xA492, 0xA4CC);
        return leave(m, 0xA492, Fallthrough);
    }

    case 0xA492: {
        fetch(m, 0xA492, 2);  m->a = nz(m, read8(m, kf_playerAction_0069));
        fetch(m, 0xA494, 2);  Byte rhs = 0x0F; compare(m, m->a, rhs);
        fetch(m, 0xA496, 2);  if (m->a < rhs) return branch(m, 0xA498, 0xA49B);
        return leave(m, 0xA498, Fallthrough);
    }

    case 0xA498: {
        fetch(m, 0xA498, 3);  return leave(m, kf_PlayerFaceInput_A544, Jump);
    }

    case 0xA49B: {
        fetch(m, 0xA49B, 2);  m->a = nz(m, m->a & 0x04);
        fetch(m, 0xA49D, 2);  if (!(m->p & Zero)) return branch(m, 0xA49F, 0xA4CD);
        return leave(m, 0xA49F, Fallthrough);
    }

    case 0xA49F: {
        fetch(m, 0xA49F, 2);  m->a = nz(m, read8(m, kf_boss4Trick_007D));
        fetch(m, 0xA4A1, 2);  if (!(m->p & Zero)) return branch(m, 0xA4A3, 0xA4A6);
        return leave(m, 0xA4A3, Fallthrough);
    }

    case 0xA4A3: {
        fetch(m, 0xA4A3, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0xA4A5); read8(m, 0xA4A5);
        return leave(m, kf_ShakeOffGrabbers_A5C0, Call); /* resumes at 0xA4A6 unless redirected */
    }

    case 0xA4A6: {
        fetch(m, 0xA4A6, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0xA4A8); read8(m, 0xA4A8);
        return leave(m, kf_CheckPlayerJump_A4E6, Call); /* resumes at 0xA4A9 unless redirected */
    }

    case 0xA4A9: {
        fetch(m, 0xA4A9, 2);  if (!(m->p & Zero)) return branch(m, 0xA4AB, 0xA4CC);
        return leave(m, 0xA4AB, Fallthrough);
    }

    case 0xA4AB: {
        fetch(m, 0xA4AB, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0xA4AD); read8(m, 0xA4AD);
        return leave(m, kf_CheckPlayerAttack_A568, Call); /* resumes at 0xA4AE unless redirected */
    }

    case 0xA4AE: {
        fetch(m, 0xA4AE, 2);  if (!(m->p & Carry)) return branch(m, 0xA4B0, 0xA4B3);
        return leave(m, 0xA4B0, Fallthrough);
    }

    case 0xA4B0: {
        fetch(m, 0xA4B0, 3);  return leave(m, kf_StopPlayerWalk_A8D7, Jump);
    }

    case 0xA4B3: {
        fetch(m, 0xA4B3, 2);  m->a = nz(m, read8(m, kf_playerAction_0069));
        fetch(m, 0xA4B5, 2);  m->a = shift_right(m, m->a, false);
        fetch(m, 0xA4B6, 3);  m->a = nz(m, m->a | read8(m, kf_grabbers_0373));
        fetch(m, 0xA4B9, 3);  m->a = nz(m, m->a | read8(m, 0x0374));
        fetch(m, 0xA4BC, 2);  m->a = nz(m, m->a | read8(m, kf_boss4Trick_007D));
        fetch(m, 0xA4BE, 2);  if (!(m->p & Zero)) return branch(m, 0xA4C0, 0xA4CC);
        return leave(m, 0xA4C0, Fallthrough);
    }

    case 0xA4C0: {
        // @A4C0 Save the horizontal input for the next walk check. If both directions are held, Right wins.
        fetch(m, 0xA4C0, 2);  m->a = nz(m, read8(m, kf_playerInput_006A));
        fetch(m, 0xA4C2, 2);  m->a = nz(m, m->a & 0x03);
        fetch(m, 0xA4C4, 2);  Byte rhs = 0x03; compare(m, m->a, rhs);
        fetch(m, 0xA4C6, 2);  if (m->a != rhs) return branch(m, 0xA4C8, 0xA4CA);
        return leave(m, 0xA4C8, Fallthrough);
    }

    case 0xA4C8: {
        fetch(m, 0xA4C8, 2);  m->a = nz(m, 0x01);
        return leave(m, 0xA4CA, Fallthrough);
    }

    case 0xA4CA: {
        fetch(m, 0xA4CA, 2);  write8(m, kf_playerWalk_0067, m->a);
        return leave(m, 0xA4CC, Fallthrough);
    }

    case 0xA4CC: {
        fetch(m, 0xA4CC, 2);  read8(m, 0x100 + m->sp); m->pc = pull_pc(m);
        read8(m, m->pc++); return SubReturn;
    }

    case 0xA4CD: {
        // @A4CD Only jump steps 4 and 5 test for an air strike. Other steps copy the held buttons into the latch.
        fetch(m, 0xA4CD, 2);  m->a = nz(m, read8(m, kf_playerPose_0068));
        fetch(m, 0xA4CF, 2);  Byte rhs = 0x04; compare(m, m->a, rhs);
        fetch(m, 0xA4D1, 2);  if (m->a < rhs) return branch(m, 0xA4D3, 0xA4DC);
        return leave(m, 0xA4D3, Fallthrough);
    }

    case 0xA4D3: {
        fetch(m, 0xA4D3, 2);  Byte rhs = 0x06; compare(m, m->a, rhs);
        fetch(m, 0xA4D5, 2);  if (m->a >= rhs) return branch(m, 0xA4D7, 0xA4DC);
        return leave(m, 0xA4D7, Fallthrough);
    }

    case 0xA4D7: {
        fetch(m, 0xA4D7, 2);  m->a = nz(m, 0x05);
        fetch(m, 0xA4D9, 3);  return leave(m, kf_CheckAttackButtons_A56A, Jump);
    }

    case 0xA4DC: {
        fetch(m, 0xA4DC, 2);  m->x = nz(m, read8(m, kf_currentPlayer_0055));
        fetch(m, 0xA4DE, 2);  m->a = nz(m, read8(m, kf_playerInput_006A));
        fetch(m, 0xA4E0, 2);  m->a = nz(m, m->a & 0xC0);
        fetch(m, 0xA4E2, 3);  write8(m, indexed(m, kf_attackLatch_036B, m->x, true), m->a);
        fetch(m, 0xA4E5, 2);  read8(m, 0x100 + m->sp); m->pc = pull_pc(m);
        read8(m, m->pc++); return SubReturn;
    }

    case kf_CheckPlayerJump_A4E6: {
        // @A4E6 A fresh Up press can launch a jump unless a grab or the Wizard trick blocks it.
        fetch(m, 0xA4E6, 3);  m->y = nz(m, read8(m, kf_lastUpButton_036A));
        fetch(m, 0xA4E9, 2);  m->a = nz(m, read8(m, kf_playerInput_006A));
        fetch(m, 0xA4EB, 2);  m->a = nz(m, m->a & 0x08);
        fetch(m, 0xA4ED, 3);  write8(m, kf_lastUpButton_036A, m->a);
        fetch(m, 0xA4F0, 2);  if (m->p & Zero) return branch(m, 0xA4F2, kf_CheckJumpAction_A519);
        return leave(m, 0xA4F2, Fallthrough);
    }

    case 0xA4F2: {
        fetch(m, 0xA4F2, 2);  m->a = nz(m, m->y);
        fetch(m, 0xA4F3, 3);  m->a = nz(m, m->a | read8(m, kf_grabbers_0373));
        fetch(m, 0xA4F6, 3);  m->a = nz(m, m->a | read8(m, 0x0374));
        fetch(m, 0xA4F9, 2);  m->a = nz(m, m->a | read8(m, kf_boss4Trick_007D));
        fetch(m, 0xA4FB, 2);  if (!(m->p & Zero)) return branch(m, 0xA4FD, kf_CheckJumpAction_A519);
        return leave(m, 0xA4FD, Fallthrough);
    }

    case 0xA4FD: {
        fetch(m, 0xA4FD, 2);  write8(m, kf_timersFast_0021, m->a);
        // @A4FF If the walk request is idle, a jump can reuse the last direction while the carry timer is live.
        fetch(m, 0xA4FF, 2);  m->a = nz(m, read8(m, kf_playerWalk_0067));
        fetch(m, 0xA501, 2);  if (!(m->p & Zero)) return branch(m, 0xA503, 0xA50B);
        return leave(m, 0xA503, Fallthrough);
    }

    case 0xA503: {
        fetch(m, 0xA503, 2);  m->a = nz(m, read8(m, kf_walkCarryTimer_0024));
        fetch(m, 0xA505, 2);  if (m->p & Zero) return branch(m, 0xA507, 0xA50B);
        return leave(m, 0xA507, Fallthrough);
    }

    case 0xA507: {
        fetch(m, 0xA507, 2);  m->a = nz(m, read8(m, kf_lastWalk_0072));
        fetch(m, 0xA509, 2);  write8(m, kf_playerWalk_0067, m->a);
        return leave(m, 0xA50B, Fallthrough);
    }

    case 0xA50B: {
        fetch(m, 0xA50B, 2);  m->a = nz(m, read8(m, kf_playerAction_0069));
        fetch(m, 0xA50D, 2);  m->a = nz(m, m->a & 0x01);
        fetch(m, 0xA50F, 2);  m->a = nz(m, m->a | 0x04);
        fetch(m, 0xA511, 2);  write8(m, kf_playerAction_0069, m->a);
        fetch(m, 0xA513, 2);  m->a = nz(m, 0x0A);
        return leave(m, kf_SetPlayerPoseSec_A515, Fallthrough);
    }

    case kf_SetPlayerPoseSec_A515: {
        // @A515 Store the starting animation step and set carry to signal an accepted jump or strike.
        fetch(m, 0xA515, 2);  write8(m, kf_playerPose_0068, m->a);
        fetch(m, 0xA517, 2);  m->p |= Carry;
        fetch(m, 0xA518, 2);  read8(m, 0x100 + m->sp); m->pc = pull_pc(m);
        read8(m, m->pc++); return SubReturn;
    }

    case kf_CheckJumpAction_A519: {
        // @A519 Outside a crouching attack, update the crouch bit from Down and report changed bits in A.
        fetch(m, 0xA519, 2);  m->a = nz(m, read8(m, kf_playerAction_0069));
        fetch(m, 0xA51B, 2);  Byte rhs = 0x0F; compare(m, m->a, rhs);
        fetch(m, 0xA51D, 2);  if (m->a < rhs) return branch(m, 0xA51F, 0xA527);
        return leave(m, 0xA51F, Fallthrough);
    }

    case 0xA51F: {
        fetch(m, 0xA51F, 3);  bit_test(m, read8(m, kf_BitMask02_9B5E));
        fetch(m, 0xA522, 2);  if (m->p & Zero) return branch(m, 0xA524, 0xA527);
        return leave(m, 0xA524, Fallthrough);
    }

    case 0xA524: {
        fetch(m, 0xA524, 2);  m->a = nz(m, 0x00);
        fetch(m, 0xA526, 2);  read8(m, 0x100 + m->sp); m->pc = pull_pc(m);
        read8(m, m->pc++); return SubReturn;
    }

    case 0xA527: {
        fetch(m, 0xA527, 2);  m->y = nz(m, m->a);
        fetch(m, 0xA528, 2);  m->a = nz(m, m->a & 0xFD);
        fetch(m, 0xA52A, 2);  write8(m, kf_playerAction_0069, m->a);
        fetch(m, 0xA52C, 2);  m->a = nz(m, read8(m, kf_playerInput_006A));
        fetch(m, 0xA52E, 2);  m->a = nz(m, m->a & 0x04);
        fetch(m, 0xA530, 2);  if (m->p & Zero) return branch(m, 0xA532, 0xA53B);
        return leave(m, 0xA532, Fallthrough);
    }

    case 0xA532: {
        fetch(m, 0xA532, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0xA534); read8(m, 0xA534);
        return leave(m, kf_StopPlayerWalk_A8D7, Call); /* resumes at 0xA535 unless redirected */
    }

    case 0xA535: {
        fetch(m, 0xA535, 2);  write8(m, kf_timersFast_0021, m->a);
        fetch(m, 0xA537, 2);  write8(m, kf_playerPose_0068, m->a);
        fetch(m, 0xA539, 2);  m->a = nz(m, 0x02);
        return leave(m, 0xA53B, Fallthrough);
    }

    case 0xA53B: {
        fetch(m, 0xA53B, 2);  m->a = nz(m, m->a | read8(m, kf_playerAction_0069));
        fetch(m, 0xA53D, 2);  write8(m, kf_playerAction_0069, m->a);
        fetch(m, 0xA53F, 2);  m->a = nz(m, m->y);
        fetch(m, 0xA540, 2);  m->a = nz(m, m->a ^ read8(m, kf_playerAction_0069));
        return leave(m, kf_ReturnClc_A542, Fallthrough);
    }

    case kf_ReturnClc_A542: {
        // @A542 Clear carry without changing the zero flag used by the caller to detect a change of stance.
        fetch(m, 0xA542, 2);  m->p &= ~Carry;
        fetch(m, 0xA543, 2);  read8(m, 0x100 + m->sp); m->pc = pull_pc(m);
        read8(m, m->pc++); return SubReturn;
    }

    case kf_PlayerFaceInput_A544: {
        // @A544 A ground attack can repeat at step 0 only if the held buttons match the current attack.
        fetch(m, 0xA544, 2);  m->a = nz(m, m->a & 0x04);
        fetch(m, 0xA546, 2);  if (!(m->p & Zero)) return branch(m, 0xA548, kf_ReturnClc_A542);
        return leave(m, 0xA548, Fallthrough);
    }

    case 0xA548: {
        fetch(m, 0xA548, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0xA54A); read8(m, 0xA54A);
        return leave(m, kf_SetPlayerFacing_A655, Call); /* resumes at 0xA54B unless redirected */
    }

    case 0xA54B: {
        fetch(m, 0xA54B, 2);  m->a = nz(m, read8(m, kf_playerPose_0068));
        fetch(m, 0xA54D, 2);  if (!(m->p & Zero)) return branch(m, 0xA54F, kf_ReturnClc_A542);
        return leave(m, 0xA54F, Fallthrough);
    }

    case 0xA54F: {
        fetch(m, 0xA54F, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0xA551); read8(m, 0xA551);
        return leave(m, kf_CheckPlayerJump_A4E6, Call); /* resumes at 0xA552 unless redirected */
    }

    case 0xA552: {
        fetch(m, 0xA552, 2);  if (!(m->p & Zero)) return branch(m, 0xA554, kf_ReturnClc_A542);
        return leave(m, 0xA554, Fallthrough);
    }

    case 0xA554: {
        fetch(m, 0xA554, 2);  m->a = nz(m, read8(m, kf_playerInput_006A));
        fetch(m, 0xA556, 2);  m->a = nz(m, m->a & 0xC0);
        fetch(m, 0xA558, 2);  m->a = shift_right(m, m->a, false);
        fetch(m, 0xA559, 2);  m->a = shift_right(m, m->a, false);
        fetch(m, 0xA55A, 2);  write8(m, 0x0000, m->a);
        fetch(m, 0xA55C, 2);  m->a = nz(m, read8(m, kf_playerAction_0069));
        fetch(m, 0xA55E, 2);  m->a = nz(m, m->a & 0x30);
        fetch(m, 0xA560, 2);  m->a = nz(m, m->a ^ read8(m, 0x0000));
        fetch(m, 0xA562, 2);  if (!(m->p & Zero)) return branch(m, 0xA564, kf_ReturnClc_A542);
        return leave(m, 0xA564, Fallthrough);
    }

    case 0xA564: {
        fetch(m, 0xA564, 2);  m->a = nz(m, 0x02);
        fetch(m, 0xA566, 2);  if (!(m->p & Zero)) return branch(m, kf_CheckPlayerAttack_A568, kf_CheckAttackButtons_A56A);
        return leave(m, kf_CheckPlayerAttack_A568, Fallthrough);
    }

    case kf_CheckPlayerAttack_A568: {
        // @A568 Start a new ground strike at step 3. The repeat path enters below with step 2.
        fetch(m, 0xA568, 2);  m->a = nz(m, 0x03);
        return leave(m, kf_CheckAttackButtons_A56A, Fallthrough);
    }

    case kf_CheckAttackButtons_A56A: {
        // @A56A Save the proposed step. A grab or Wizard trick latches the held attack buttons without striking.
        fetch(m, 0xA56A, 2);  write8(m, 0x0001, m->a);
        fetch(m, 0xA56C, 2);  m->x = nz(m, read8(m, kf_currentPlayer_0055));
        fetch(m, 0xA56E, 2);  m->a = nz(m, read8(m, kf_playerInput_006A));
        fetch(m, 0xA570, 2);  m->a = nz(m, m->a & 0xC0);
        fetch(m, 0xA572, 2);  write8(m, 0x0002, m->a);
        fetch(m, 0xA574, 2);  if (m->p & Zero) return branch(m, 0xA576, kf_ReturnClc_A542);
        return leave(m, 0xA576, Fallthrough);
    }

    case 0xA576: {
        fetch(m, 0xA576, 3);  m->a = nz(m, read8(m, kf_grabbers_0373));
        fetch(m, 0xA579, 3);  m->a = nz(m, m->a | read8(m, 0x0374));
        fetch(m, 0xA57C, 2);  m->a = nz(m, m->a | read8(m, kf_boss4Trick_007D));
        fetch(m, 0xA57E, 2);  if (m->p & Zero) return branch(m, 0xA580, 0xA587);
        return leave(m, 0xA580, Fallthrough);
    }

    case 0xA580: {
        fetch(m, 0xA580, 2);  m->a = nz(m, read8(m, 0x0002));
        fetch(m, 0xA582, 3);  write8(m, indexed(m, kf_attackLatch_036B, m->x, true), m->a);
        fetch(m, 0xA585, 2);  if (!(m->p & Zero)) return branch(m, 0xA587, kf_ReturnClc_A542);
        return leave(m, 0xA587, Fallthrough);
    }

    case 0xA587: {
        // @A587 Keep pressed bits absent from the port latch. A release can clear a bit even when the handler is skipped.
        fetch(m, 0xA587, 2);  m->a = nz(m, read8(m, 0x0002));
        fetch(m, 0xA589, 3);  m->a = nz(m, m->a ^ read8(m, indexed(m, kf_attackLatch_036B, m->x, false)));
        fetch(m, 0xA58C, 2);  m->a = nz(m, m->a & read8(m, 0x0002));
        fetch(m, 0xA58E, 2);  if (m->p & Zero) return branch(m, 0xA590, kf_ReturnClc_A542);
        return leave(m, 0xA590, Fallthrough);
    }

    case 0xA590: {
        fetch(m, 0xA590, 2);  push(m, m->a);
        fetch(m, 0xA591, 3);  m->a = nz(m, m->a | read8(m, indexed(m, kf_attackLatch_036B, m->x, false)));
        fetch(m, 0xA594, 3);  write8(m, indexed(m, kf_attackLatch_036B, m->x, true), m->a);
        fetch(m, 0xA597, 2);  read8(m, 0x100 + m->sp); m->a = nz(m, pull(m));
        fetch(m, 0xA598, 2);  m->a = shift_right(m, m->a, false);
        fetch(m, 0xA599, 2);  m->a = shift_right(m, m->a, false);
        // @A59A When both attack buttons are fresh, latch both but select the B kick.
        fetch(m, 0xA59A, 2);  Byte rhs = 0x30; compare(m, m->a, rhs);
        fetch(m, 0xA59C, 2);  if (m->a != rhs) return branch(m, 0xA59E, 0xA5A0);
        return leave(m, 0xA59E, Fallthrough);
    }

    case 0xA59E: {
        fetch(m, 0xA59E, 2);  m->a = nz(m, 0x10);
        return leave(m, 0xA5A0, Fallthrough);
    }

    case 0xA5A0: {
        fetch(m, 0xA5A0, 2);  m->a = nz(m, m->a | read8(m, kf_playerAction_0069));
        fetch(m, 0xA5A2, 2);  write8(m, kf_playerAction_0069, m->a);
        fetch(m, 0xA5A4, 2);  m->a = nz(m, m->a & 0x10);
        fetch(m, 0xA5A6, 2);  if (m->p & Zero) return branch(m, 0xA5A8, 0xA5B3);
        return leave(m, 0xA5A8, Fallthrough);
    }

    case 0xA5A8: {
        fetch(m, 0xA5A8, 2);  m->y = nz(m, 0x02);
        fetch(m, 0xA5AA, 2);  m->a = nz(m, read8(m, kf_playerAction_0069));
        fetch(m, 0xA5AC, 2);  m->a = nz(m, m->a & 0x04);
        fetch(m, 0xA5AE, 2);  if (m->p & Zero) return branch(m, 0xA5B0, 0xA5B5);
        return leave(m, 0xA5B0, Fallthrough);
    }

    case 0xA5B0: {
        fetch(m, 0xA5B0, 2);  m->y = nz(m, m->y - 1);
        fetch(m, 0xA5B1, 2);  if (!(m->p & Zero)) return branch(m, 0xA5B3, 0xA5B5);
        return leave(m, 0xA5B3, Fallthrough);
    }

    case 0xA5B3: {
        fetch(m, 0xA5B3, 2);  m->y = nz(m, 0x20);
        return leave(m, 0xA5B5, Fallthrough);
    }

    case 0xA5B5: {
        fetch(m, 0xA5B5, 2);  write8(m, kf_dmcSfxQueue_00FD, m->y);
        fetch(m, 0xA5B7, 2);  m->a = nz(m, 0x00);
        fetch(m, 0xA5B9, 2);  write8(m, kf_timersFast_0021, m->a);
        fetch(m, 0xA5BB, 2);  m->a = nz(m, read8(m, 0x0001));
        fetch(m, 0xA5BD, 3);  return leave(m, kf_SetPlayerPoseSec_A515, Jump);
    }

    case kf_ShakeOffGrabbers_A5C0: {
        // @A5C0 While grabbed, count changes to nonzero input. Ignore Select and Start. Check for escape at count 4.
        fetch(m, 0xA5C0, 3);  m->a = nz(m, read8(m, kf_grabbers_0373));
        fetch(m, 0xA5C3, 3);  m->a = nz(m, m->a | read8(m, 0x0374));
        fetch(m, 0xA5C6, 2);  if (!(m->p & Zero)) return branch(m, 0xA5C8, 0xA5CB);
        return leave(m, 0xA5C8, Fallthrough);
    }

    case 0xA5C8: {
        fetch(m, 0xA5C8, 3);  return leave(m, 0xA64D, Jump);
    }

    case 0xA5CB: {
        fetch(m, 0xA5CB, 3);  { Word at = kf_grabTimer_0377; Byte old = modify(m, at); write8(m, at, nz(m, old + 1)); }
        fetch(m, 0xA5CE, 2);  if (m->p & Negative) return branch(m, 0xA5D0, 0xA64D);
        return leave(m, 0xA5D0, Fallthrough);
    }

    case 0xA5D0: {
        fetch(m, 0xA5D0, 3);  m->a = nz(m, read8(m, kf_shakeLastInput_03AC));
        fetch(m, 0xA5D3, 2);  write8(m, 0x0006, m->a);
        fetch(m, 0xA5D5, 2);  m->a = nz(m, read8(m, kf_playerInput_006A));
        fetch(m, 0xA5D7, 2);  m->a = nz(m, m->a & 0xCF);
        fetch(m, 0xA5D9, 3);  write8(m, kf_shakeLastInput_03AC, m->a);
        fetch(m, 0xA5DC, 2);  if (m->p & Zero) return branch(m, 0xA5DE, kf_SetPlayerFacing_A655);
        return leave(m, 0xA5DE, Fallthrough);
    }

    case 0xA5DE: {
        fetch(m, 0xA5DE, 2);  Byte rhs = read8(m, 0x0006); compare(m, m->a, rhs);
        fetch(m, 0xA5E0, 2);  if (m->a == rhs) return branch(m, 0xA5E2, kf_SetPlayerFacing_A655);
        return leave(m, 0xA5E2, Fallthrough);
    }

    case 0xA5E2: {
        fetch(m, 0xA5E2, 3);  { Word at = kf_shakeOffCount_0378; Byte old = modify(m, at); write8(m, at, nz(m, old + 1)); }
        fetch(m, 0xA5E5, 3);  m->a = nz(m, read8(m, kf_shakeOffCount_0378));
        fetch(m, 0xA5E8, 2);  Byte rhs = 0x04; compare(m, m->a, rhs);
        fetch(m, 0xA5EA, 2);  if (m->a < rhs) return branch(m, 0xA5EC, kf_SetPlayerFacing_A655);
        return leave(m, 0xA5EC, Fallthrough);
    }

    case 0xA5EC: {
        fetch(m, 0xA5EC, 2);  m->x = nz(m, 0x01);
        fetch(m, 0xA5EE, 3);  m->a = nz(m, read8(m, kf_grabTimer_0377));
        fetch(m, 0xA5F1, 2);  Byte rhs = 0x48; compare(m, m->a, rhs);
        fetch(m, 0xA5F3, 2);  if (m->a >= rhs) return branch(m, 0xA5F5, 0xA64D);
        return leave(m, 0xA5F5, Fallthrough);
    }

    case 0xA5F5: {
        fetch(m, 0xA5F5, 2);  m->x = nz(m, m->x + 1);
        fetch(m, 0xA5F6, 2);  Byte rhs = 0x30; compare(m, m->a, rhs);
        fetch(m, 0xA5F8, 2);  if (m->a >= rhs) return branch(m, 0xA5FA, 0xA600);
        return leave(m, 0xA5FA, Fallthrough);
    }

    case 0xA5FA: {
        fetch(m, 0xA5FA, 2);  m->x = nz(m, m->x + 1);
        fetch(m, 0xA5FB, 2);  Byte rhs = 0x20; compare(m, m->a, rhs);
        fetch(m, 0xA5FD, 2);  if (m->a >= rhs) return branch(m, 0xA5FF, 0xA600);
        return leave(m, 0xA5FF, Fallthrough);
    }

    case 0xA5FF: {
        fetch(m, 0xA5FF, 2);  m->x = nz(m, m->x + 1);
        return leave(m, 0xA600, Fallthrough);
    }

    case 0xA600: {
        fetch(m, 0xA600, 2);  write8(m, 0x0001, m->x);
        fetch(m, 0xA602, 2);  m->x = nz(m, 0x01);
        return leave(m, 0xA604, Fallthrough);
    }

    case 0xA604: {
        fetch(m, 0xA604, 2);  write8(m, 0x0000, m->x);
        fetch(m, 0xA606, 2);  m->y = nz(m, read8(m, 0x0001));
        return leave(m, 0xA608, Fallthrough);
    }

    case 0xA608: {
        fetch(m, 0xA608, 2);  write8(m, 0x0002, m->y);
        fetch(m, 0xA60A, 3);  m->a = nz(m, read8(m, indexed(m, kf_grabbers_0373, m->x, false)));
        fetch(m, 0xA60D, 2);  if (m->p & Zero) return branch(m, 0xA60F, 0xA644);
        return leave(m, 0xA60F, Fallthrough);
    }

    case 0xA60F: {
        fetch(m, 0xA60F, 3);  { Word at = indexed(m, kf_grabbers_0373, m->x, true); Byte old = modify(m, at); write8(m, at, nz(m, old - 1)); }
        fetch(m, 0xA612, 3);  m->a = nz(m, read8(m, indexed(m, kf_grabberSlots_0375, m->x, false)));
        fetch(m, 0xA615, 2);  m->a = nz(m, m->a & 0x03);
        fetch(m, 0xA617, 3);  { Word at = indexed(m, kf_grabberSlots_0375, m->x, true); Byte old = modify(m, at); write8(m, at, shift_right(m, old, false)); }
        fetch(m, 0xA61A, 3);  { Word at = indexed(m, kf_grabberSlots_0375, m->x, true); Byte old = modify(m, at); write8(m, at, shift_right(m, old, false)); }
        fetch(m, 0xA61D, 2);  m->x = nz(m, m->a);
        fetch(m, 0xA61E, 3);  { Word at = indexed(m, kf_objHealth_04A0, m->x, true); Byte old = modify(m, at); write8(m, at, nz(m, old - 1)); }
        fetch(m, 0xA621, 2);  m->a = nz(m, 0x04);
        fetch(m, 0xA623, 2);  write8(m, zp_index(m, kf_objPose_00B7, m->x), m->a);
        fetch(m, 0xA625, 2);  m->a = nz(m, read8(m, zp_index(m, kf_objX_008E, m->x)));
        fetch(m, 0xA627, 2);  Byte rhs = read8(m, 0x0094); compare(m, m->a, rhs);
        fetch(m, 0xA629, 2);  if (m->a >= rhs) return branch(m, 0xA62B, 0xA630);
        return leave(m, 0xA62B, Fallthrough);
    }

    case 0xA62B: {
        fetch(m, 0xA62B, 2);  m->a = nz(m, 0x01);
        fetch(m, 0xA62D, 3);  write8(m, indexed(m, kf_objHitFacing_04A8, m->x, true), m->a);
        return leave(m, 0xA630, Fallthrough);
    }

    case 0xA630: {
        fetch(m, 0xA630, 2);  m->x = nz(m, read8(m, 0x0000));
        fetch(m, 0xA632, 2);  m->y = nz(m, read8(m, 0x0002));
        fetch(m, 0xA634, 2);  m->y = nz(m, m->y - 1);
        fetch(m, 0xA635, 2);  if (!(m->p & Negative)) return branch(m, 0xA637, 0xA608);
        return leave(m, 0xA637, Fallthrough);
    }

    case 0xA637: {
        fetch(m, 0xA637, 3);  m->a = nz(m, read8(m, indexed(m, kf_grabbers_0373, m->x, false)));
        fetch(m, 0xA63A, 2);  if (m->p & Zero) return branch(m, 0xA63C, 0xA644);
        return leave(m, 0xA63C, Fallthrough);
    }

    case 0xA63C: {
        fetch(m, 0xA63C, 3);  m->a = nz(m, read8(m, indexed(m, kf_grabberSlots_0375, m->x, false)));
        fetch(m, 0xA63F, 2);  m->a = nz(m, m->a & 0x03);
        fetch(m, 0xA641, 2);  m->x = nz(m, m->a);
        fetch(m, 0xA642, 2);  { Word at = zp_index(m, kf_objPose_00B7, m->x); Byte old = modify(m, at); write8(m, at, nz(m, old - 1)); }
        return leave(m, 0xA644, Fallthrough);
    }

    case 0xA644: {
        fetch(m, 0xA644, 2);  m->x = nz(m, read8(m, 0x0000));
        fetch(m, 0xA646, 2);  m->x = nz(m, m->x - 1);
        fetch(m, 0xA647, 2);  if (!(m->p & Negative)) return branch(m, 0xA649, 0xA604);
        return leave(m, 0xA649, Fallthrough);
    }

    case 0xA649: {
        fetch(m, 0xA649, 2);  m->a = nz(m, 0x02);
        fetch(m, 0xA64B, 2);  if (!(m->p & Zero)) return branch(m, 0xA64D, 0xA652);
        return leave(m, 0xA64D, Fallthrough);
    }

    case 0xA64D: {
        fetch(m, 0xA64D, 2);  m->a = nz(m, 0x00);
        fetch(m, 0xA64F, 3);  write8(m, kf_grabTimer_0377, m->a);
        return leave(m, 0xA652, Fallthrough);
    }

    case 0xA652: {
        fetch(m, 0xA652, 3);  write8(m, kf_shakeOffCount_0378, m->a);
        return leave(m, kf_SetPlayerFacing_A655, Fallthrough);
    }

    case kf_SetPlayerFacing_A655: {
        // @A655 Right takes priority over Left. Near a boss the game can refuse a turn away from the stairs.
        fetch(m, 0xA655, 2);  m->y = nz(m, 0x01);
        fetch(m, 0xA657, 2);  m->a = nz(m, read8(m, kf_playerInput_006A));
        fetch(m, 0xA659, 2);  m->a = shift_right(m, m->a, false);
        fetch(m, 0xA65A, 2);  if (m->p & Carry) return branch(m, 0xA65C, 0xA660);
        return leave(m, 0xA65C, Fallthrough);
    }

    case 0xA65C: {
        fetch(m, 0xA65C, 2);  m->y = nz(m, m->y - 1);
        fetch(m, 0xA65D, 2);  m->a = shift_right(m, m->a, false);
        fetch(m, 0xA65E, 2);  if (!(m->p & Carry)) return branch(m, 0xA660, 0xA695);
        return leave(m, 0xA660, Fallthrough);
    }

    case 0xA660: {
        fetch(m, 0xA660, 2);  write8(m, 0x0000, m->y);
        fetch(m, 0xA662, 3);  Byte rhs = read8(m, kf_floorGoesRight_0372); compare(m, m->y, rhs);
        fetch(m, 0xA665, 2);  if (m->y == rhs) return branch(m, 0xA667, 0xA68D);
        return leave(m, 0xA667, Fallthrough);
    }

    case 0xA667: {
        fetch(m, 0xA667, 2);  m->a = nz(m, read8(m, kf_bossActive_007E));
        fetch(m, 0xA669, 2);  if (m->p & Zero) return branch(m, 0xA66B, 0xA68D);
        return leave(m, 0xA66B, Fallthrough);
    }

    case 0xA66B: {
        fetch(m, 0xA66B, 2);  m->x = nz(m, read8(m, 0x00A4));
        fetch(m, 0xA66D, 2);  m->x = nz(m, m->x - 1);
        fetch(m, 0xA66E, 2);  if (!(m->p & Zero)) return branch(m, 0xA670, 0xA68D);
        return leave(m, 0xA670, Fallthrough);
    }

    case 0xA670: {
        fetch(m, 0xA670, 2);  m->a = nz(m, read8(m, 0x0093));
        fetch(m, 0xA672, 2);  m->p |= Carry;
        fetch(m, 0xA673, 2);  m->a = add_carry(m, (Byte)~read8(m, 0x0094));
        fetch(m, 0xA675, 2);  if (m->p & Carry) return branch(m, 0xA677, 0xA67B);
        return leave(m, 0xA677, Fallthrough);
    }

    case 0xA677: {
        fetch(m, 0xA677, 2);  m->a = nz(m, m->a ^ 0xFF);
        fetch(m, 0xA679, 2);  m->a = add_carry(m, 0x01);
        return leave(m, 0xA67B, Fallthrough);
    }

    case 0xA67B: {
        fetch(m, 0xA67B, 2);  Byte rhs = 0x30; compare(m, m->a, rhs);
        fetch(m, 0xA67D, 2);  if (m->a >= rhs) return branch(m, 0xA67F, 0xA68D);
        return leave(m, 0xA67F, Fallthrough);
    }

    case 0xA67F: {
        fetch(m, 0xA67F, 2);  m->a = nz(m, read8(m, kf_floor_005F));
        fetch(m, 0xA681, 2);  Byte rhs = 0x04; compare(m, m->a, rhs);
        fetch(m, 0xA683, 2);  if (m->a == rhs) return branch(m, 0xA685, 0xA695);
        return leave(m, 0xA685, Fallthrough);
    }

    case 0xA685: {
        fetch(m, 0xA685, 3);  m->a = nz(m, read8(m, kf_liveEnemies_037C));
        fetch(m, 0xA688, 3);  m->a = nz(m, m->a | read8(m, kf_boss4DoubleOn_039B));
        fetch(m, 0xA68B, 2);  if (m->p & Zero) return branch(m, 0xA68D, 0xA695);
        return leave(m, 0xA68D, Fallthrough);
    }

    case 0xA68D: {
        fetch(m, 0xA68D, 2);  m->a = nz(m, read8(m, kf_playerAction_0069));
        fetch(m, 0xA68F, 2);  m->a = nz(m, m->a & 0xFE);
        fetch(m, 0xA691, 2);  m->a = nz(m, m->a | read8(m, 0x0000));
        fetch(m, 0xA693, 2);  write8(m, kf_playerAction_0069, m->a);
        return leave(m, 0xA695, Fallthrough);
    }

    case 0xA695: {
        fetch(m, 0xA695, 2);  read8(m, 0x100 + m->sp); m->pc = pull_pc(m);
        read8(m, m->pc++); return SubReturn;
    }

    case kf_UpdateFloorScroll_A696: {
        // @A696 Use the saved walk direction. If moving, check enemy kinds 2 through 8 from slot 5 down to slot 0.
        fetch(m, 0xA696, 2);  m->y = nz(m, read8(m, kf_playerWalk_0067));
        fetch(m, 0xA698, 2);  if (!(m->p & Zero)) return branch(m, 0xA69A, 0xA69D);
        return leave(m, 0xA69A, Fallthrough);
    }

    case 0xA69A: {
        fetch(m, 0xA69A, 3);  return leave(m, 0xA734, Jump);
    }

    case 0xA69D: {
        fetch(m, 0xA69D, 2);  m->x = nz(m, 0x05);
        return leave(m, 0xA69F, Fallthrough);
    }

    case 0xA69F: {
        fetch(m, 0xA69F, 2);  m->a = nz(m, read8(m, zp_index(m, kf_objType_0087, m->x)));
        fetch(m, 0xA6A1, 2);  Byte rhs = 0x02; compare(m, m->a, rhs);
        fetch(m, 0xA6A3, 2);  if (m->a < rhs) return branch(m, 0xA6A5, 0xA6CE);
        return leave(m, 0xA6A5, Fallthrough);
    }

    case 0xA6A5: {
        fetch(m, 0xA6A5, 2);  Byte rhs = 0x09; compare(m, m->a, rhs);
        fetch(m, 0xA6A7, 2);  if (m->a >= rhs) return branch(m, 0xA6A9, 0xA6CE);
        return leave(m, 0xA6A9, Fallthrough);
    }

    case 0xA6A9: {
        fetch(m, 0xA6A9, 2);  m->y = nz(m, m->a);
        fetch(m, 0xA6AA, 2);  m->y = nz(m, m->y - 1);
        fetch(m, 0xA6AB, 2);  m->y = nz(m, m->y - 1);
        fetch(m, 0xA6AC, 3);  m->a = nz(m, read8(m, indexed(m, kf_objLeftOfPlayer_04EA, m->x, false)));
        fetch(m, 0xA6AF, 2);  m->a = shift_right(m, m->a, false);
        fetch(m, 0xA6B0, 2);  m->a = nz(m, read8(m, kf_playerWalk_0067));
        fetch(m, 0xA6B2, 2);  if (m->p & Carry) return branch(m, 0xA6B4, 0xA6BA);
        return leave(m, 0xA6B4, Fallthrough);
    }

    case 0xA6B4: {
        fetch(m, 0xA6B4, 2);  Byte rhs = 0x02; compare(m, m->a, rhs);
        fetch(m, 0xA6B6, 2);  if (m->a == rhs) return branch(m, 0xA6B8, 0xA6CE);
        return leave(m, 0xA6B8, Fallthrough);
    }

    case 0xA6B8: {
        fetch(m, 0xA6B8, 2);  if (!(m->p & Zero)) return branch(m, 0xA6BA, 0xA6BE);
        return leave(m, 0xA6BA, Fallthrough);
    }

    case 0xA6BA: {
        fetch(m, 0xA6BA, 2);  Byte rhs = 0x01; compare(m, m->a, rhs);
        fetch(m, 0xA6BC, 2);  if (m->a == rhs) return branch(m, 0xA6BE, 0xA6CE);
        return leave(m, 0xA6BE, Fallthrough);
    }

    case 0xA6BE: {
        fetch(m, 0xA6BE, 3);  m->a = nz(m, read8(m, indexed(m, kf_objDistanceHi_04E3, m->x, false)));
        fetch(m, 0xA6C1, 2);  if (!(m->p & Zero)) return branch(m, 0xA6C3, 0xA6CE);
        return leave(m, 0xA6C3, Fallthrough);
    }

    case 0xA6C3: {
        fetch(m, 0xA6C3, 3);  m->a = nz(m, read8(m, indexed(m, kf_objDistance_04DC, m->x, false)));
        // @A6C6 At a gap of 18 px ahead, Mr. X blocks the step. The Giant lets the scan continue.
        fetch(m, 0xA6C6, 3);  Byte rhs = read8(m, indexed(m, kf_EnemyStopDist_9BA7, m->y, false)); compare(m, m->a, rhs);
        fetch(m, 0xA6C9, 2);  if (m->a >= rhs) return branch(m, 0xA6CB, 0xA6CE);
        return leave(m, 0xA6CB, Fallthrough);
    }

    case 0xA6CB: {
        fetch(m, 0xA6CB, 3);  return leave(m, 0xA76B, Jump);
    }

    case 0xA6CE: {
        fetch(m, 0xA6CE, 2);  m->x = nz(m, m->x - 1);
        fetch(m, 0xA6CF, 2);  if (!(m->p & Negative)) return branch(m, 0xA6D1, 0xA69F);
        return leave(m, 0xA6D1, Fallthrough);
    }

    case 0xA6D1: {
        // @A6D1 Request 1 px plus 1 px on carry from adding $20 to the fraction. A blocked walk skips the addition.
        fetch(m, 0xA6D1, 2);  m->x = nz(m, 0x01);
        fetch(m, 0xA6D3, 3);  m->a = nz(m, read8(m, 0x049E));
        fetch(m, 0xA6D6, 2);  m->p &= ~Carry;
        fetch(m, 0xA6D7, 2);  m->a = add_carry(m, 0x20);
        fetch(m, 0xA6D9, 3);  write8(m, 0x049E, m->a);
        fetch(m, 0xA6DC, 2);  if (!(m->p & Carry)) return branch(m, 0xA6DE, 0xA6DF);
        return leave(m, 0xA6DE, Fallthrough);
    }

    case 0xA6DE: {
        fetch(m, 0xA6DE, 2);  m->x = nz(m, m->x + 1);
        return leave(m, 0xA6DF, Fallthrough);
    }

    case 0xA6DF: {
        fetch(m, 0xA6DF, 2);  write8(m, 0x0000, m->x);
        fetch(m, 0xA6E1, 2);  write8(m, 0x0002, m->x);
        fetch(m, 0xA6E3, 2);  m->y = nz(m, read8(m, kf_playerWalk_0067));
        fetch(m, 0xA6E5, 2);  m->a = nz(m, m->y);
        fetch(m, 0xA6E6, 2);  m->a = nz(m, m->a ^ 0x03);
        fetch(m, 0xA6E8, 2);  m->x = nz(m, m->a);
        fetch(m, 0xA6E9, 2);  m->a = nz(m, 0x00);
        fetch(m, 0xA6EB, 2);  write8(m, 0x0005, m->a);
        fetch(m, 0xA6ED, 2);  write8(m, 0x0006, m->a);
        return leave(m, 0xA6EF, Fallthrough);
    }

    case 0xA6EF: {
        // @A6EF Check each requested pixel separately. From x = 81 px, a 2 px walk left can reach the stairs and enter.
        fetch(m, 0xA6EF, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0xA6F1); read8(m, 0xA6F1);
        return leave(m, kf_CheckFloorEnd_A797, Call); /* resumes at 0xA6F2 unless redirected */
    }

    case 0xA6F2: {
        fetch(m, 0xA6F2, 2);  { Word at = 0x0000; Byte old = modify(m, at); write8(m, at, nz(m, old - 1)); }
        fetch(m, 0xA6F4, 2);  if (!(m->p & Zero)) return branch(m, 0xA6F6, 0xA6EF);
        return leave(m, 0xA6F6, Fallthrough);
    }

    case 0xA6F6: {
        // @A6F6 Only a nonzero edge signal pointing toward the stairs advances the mode. This test reads no boss flag.
        fetch(m, 0xA6F6, 2);  m->a = nz(m, read8(m, 0x0005));
        fetch(m, 0xA6F8, 2);  if (m->p & Zero) return branch(m, 0xA6FA, 0xA716);
        return leave(m, 0xA6FA, Fallthrough);
    }

    case 0xA6FA: {
        fetch(m, 0xA6FA, 2);  m->a = shift_right(m, m->a, false);
        fetch(m, 0xA6FB, 3);  Byte rhs = read8(m, kf_floorGoesRight_0372); compare(m, m->a, rhs);
        fetch(m, 0xA6FE, 2);  if (m->a != rhs) return branch(m, 0xA700, 0xA716);
        return leave(m, 0xA700, Fallthrough);
    }

    case 0xA700: {
        fetch(m, 0xA700, 2);  m->a = nz(m, 0x00);
        fetch(m, 0xA702, 2);  write8(m, kf_playerWalk_0067, m->a);
        fetch(m, 0xA704, 2);  write8(m, kf_objState_0080, m->a);
        fetch(m, 0xA706, 2);  { Word at = kf_gameMode_0051; Byte old = modify(m, at); write8(m, at, nz(m, old + 1)); }
        fetch(m, 0xA708, 2);  m->a = nz(m, 0x05);
        fetch(m, 0xA70A, 2);  write8(m, kf_sceneTimer_0038, m->a);
        fetch(m, 0xA70C, 3);  m->a = nz(m, read8(m, kf_hurryOn_048E));
        fetch(m, 0xA70F, 2);  if (m->p & Zero) return branch(m, 0xA711, 0xA715);
        return leave(m, 0xA711, Fallthrough);
    }

    case 0xA711: {
        fetch(m, 0xA711, 2);  m->a = nz(m, 0x04);
        fetch(m, 0xA713, 2);  write8(m, kf_sq2SfxQueue_00FE, m->a);
        return leave(m, 0xA715, Fallthrough);
    }

    case 0xA715: {
        fetch(m, 0xA715, 2);  read8(m, 0x100 + m->sp); m->pc = pull_pc(m);
        read8(m, m->pc++); return SubReturn;
    }

    case 0xA716: {
        fetch(m, 0xA716, 2);  m->a = nz(m, read8(m, 0x0006));
        fetch(m, 0xA718, 2);  m->p &= ~Carry;
        fetch(m, 0xA719, 2);  m->a = add_carry(m, read8(m, kf_spawnStepFine_0073));
        fetch(m, 0xA71B, 2);  if (!(m->p & Negative)) return branch(m, 0xA71D, 0xA724);
        return leave(m, 0xA71D, Fallthrough);
    }

    case 0xA71D: {
        fetch(m, 0xA71D, 2);  m->a = nz(m, 0x17);
        fetch(m, 0xA71F, 2);  { Word at = kf_spawnStep_0074; Byte old = modify(m, at); write8(m, at, nz(m, old - 1)); }
        fetch(m, 0xA721, 3);  return leave(m, 0xA72C, Jump);
    }

    case 0xA724: {
        fetch(m, 0xA724, 2);  Byte rhs = 0x18; compare(m, m->a, rhs);
        fetch(m, 0xA726, 2);  if (m->a < rhs) return branch(m, 0xA728, 0xA732);
        return leave(m, 0xA728, Fallthrough);
    }

    case 0xA728: {
        fetch(m, 0xA728, 2);  m->a = add_carry(m, (Byte)~0x18);
        fetch(m, 0xA72A, 2);  { Word at = kf_spawnStep_0074; Byte old = modify(m, at); write8(m, at, nz(m, old + 1)); }
        return leave(m, 0xA72C, Fallthrough);
    }

    case 0xA72C: {
        fetch(m, 0xA72C, 2);  push(m, m->a);
        fetch(m, 0xA72D, 2);  m->a = nz(m, 0x1A);
        fetch(m, 0xA72F, 2);  write8(m, kf_scrollActiveTimer_003B, m->a);
        fetch(m, 0xA731, 2);  read8(m, 0x100 + m->sp); m->a = nz(m, pull(m));
        return leave(m, 0xA732, Fallthrough);
    }

    case 0xA732: {
        fetch(m, 0xA732, 2);  write8(m, kf_spawnStepFine_0073, m->a);
        return leave(m, 0xA734, Fallthrough);
    }

    case 0xA734: {
        fetch(m, 0xA734, 2);  m->a = nz(m, read8(m, kf_scrollPage_0065));
        fetch(m, 0xA736, 2);  m->a = nz(m, m->a & 0x01);
        fetch(m, 0xA738, 2);  write8(m, kf_scrollNametable_0061, m->a);
        fetch(m, 0xA73A, 2);  m->a = nz(m, read8(m, kf_floor_005F));
        fetch(m, 0xA73C, 2);  Byte rhs = 0x04; compare(m, m->a, rhs);
        fetch(m, 0xA73E, 2);  if (m->a != rhs) return branch(m, 0xA740, 0xA76B);
        return leave(m, 0xA740, Fallthrough);
    }

    case 0xA740: {
        fetch(m, 0xA740, 3);  m->a = nz(m, read8(m, kf_bossHealth_04A5));
        fetch(m, 0xA743, 2);  if (m->p & Negative) return branch(m, 0xA745, 0xA75F);
        return leave(m, 0xA745, Fallthrough);
    }

    case 0xA745: {
        fetch(m, 0xA745, 2);  m->a = nz(m, read8(m, kf_scrollPage_0065));
        fetch(m, 0xA747, 2);  if (m->p & Zero) return branch(m, 0xA749, 0xA753);
        return leave(m, 0xA749, Fallthrough);
    }

    case 0xA749: {
        fetch(m, 0xA749, 2);  Byte rhs = 0x02; compare(m, m->a, rhs);
        fetch(m, 0xA74B, 2);  if (m->a >= rhs) return branch(m, 0xA74D, 0xA75F);
        return leave(m, 0xA74D, Fallthrough);
    }

    case 0xA74D: {
        fetch(m, 0xA74D, 2);  m->a = nz(m, read8(m, kf_scrollX_0012));
        fetch(m, 0xA74F, 2);  Byte rhs = 0x10; compare(m, m->a, rhs);
        fetch(m, 0xA751, 2);  if (m->a >= rhs) return branch(m, 0xA753, 0xA75F);
        return leave(m, 0xA753, Fallthrough);
    }

    case 0xA753: {
        fetch(m, 0xA753, 2);  m->a = nz(m, read8(m, kf_ppuCtrlExtra_0063));
        fetch(m, 0xA755, 2);  if (!(m->p & Zero)) return branch(m, 0xA757, 0xA75B);
        return leave(m, 0xA757, Fallthrough);
    }

    case 0xA757: {
        fetch(m, 0xA757, 2);  m->a = nz(m, 0x20);
        fetch(m, 0xA759, 2);  write8(m, kf_ppuJob_0052, m->a);
        return leave(m, 0xA75B, Fallthrough);
    }

    case 0xA75B: {
        fetch(m, 0xA75B, 2);  m->a = nz(m, 0x08);
        fetch(m, 0xA75D, 2);  if (!(m->p & Zero)) return branch(m, 0xA75F, 0xA769);
        return leave(m, 0xA75F, Fallthrough);
    }

    case 0xA75F: {
        fetch(m, 0xA75F, 2);  m->a = nz(m, read8(m, kf_ppuCtrlExtra_0063));
        fetch(m, 0xA761, 2);  if (m->p & Zero) return branch(m, 0xA763, 0xA76B);
        return leave(m, 0xA763, Fallthrough);
    }

    case 0xA763: {
        fetch(m, 0xA763, 2);  m->a = nz(m, 0x05);
        fetch(m, 0xA765, 2);  write8(m, kf_ppuJob_0052, m->a);
        fetch(m, 0xA767, 2);  m->a = nz(m, 0x00);
        return leave(m, 0xA769, Fallthrough);
    }

    case 0xA769: {
        fetch(m, 0xA769, 2);  write8(m, kf_ppuCtrlExtra_0063, m->a);
        return leave(m, 0xA76B, Fallthrough);
    }

    case 0xA76B: {
        fetch(m, 0xA76B, 2);  m->a = nz(m, read8(m, kf_scrollTimer_002A));
        fetch(m, 0xA76D, 2);  if (!(m->p & Zero)) return branch(m, 0xA76F, 0xA796);
        return leave(m, 0xA76F, Fallthrough);
    }

    case 0xA76F: {
        fetch(m, 0xA76F, 3);  m->a = nz(m, read8(m, kf_grabbers_0373));
        fetch(m, 0xA772, 2);  m->p &= ~Carry;
        fetch(m, 0xA773, 3);  m->a = add_carry(m, read8(m, 0x0374));
        fetch(m, 0xA776, 2);  write8(m, 0x0000, m->a);
        fetch(m, 0xA778, 2);  if (m->p & Zero) return branch(m, 0xA77A, 0xA796);
        return leave(m, 0xA77A, Fallthrough);
    }

    case 0xA77A: {
        fetch(m, 0xA77A, 2);  m->a = nz(m, read8(m, kf_hardRules_006B));
        fetch(m, 0xA77C, 2);  if (!(m->p & Zero)) return branch(m, 0xA77E, 0xA785);
        return leave(m, 0xA77E, Fallthrough);
    }

    case 0xA77E: {
        fetch(m, 0xA77E, 2);  m->a = nz(m, read8(m, 0x0000));
        fetch(m, 0xA780, 2);  m->p &= ~Carry;
        fetch(m, 0xA781, 2);  m->a = add_carry(m, 0x04);
        fetch(m, 0xA783, 2);  write8(m, 0x0000, m->a);
        return leave(m, 0xA785, Fallthrough);
    }

    case 0xA785: {
        fetch(m, 0xA785, 2);  m->y = nz(m, read8(m, 0x0000));
        fetch(m, 0xA787, 3);  m->a = nz(m, read8(m, indexed(m, kf_GrabDrainTime_9B93, m->y, false)));
        fetch(m, 0xA78A, 2);  write8(m, kf_scrollTimer_002A, m->a);
        fetch(m, 0xA78C, 2);  m->a = nz(m, 0x01);
        fetch(m, 0xA78E, 3);  write8(m, kf_hitDamage_037A, m->a);
        fetch(m, 0xA791, 2);  m->x = nz(m, 0x06);
        fetch(m, 0xA793, 3);  return leave(m, kf_DamageObject_C462, Jump);
    }

    case 0xA796: {
        fetch(m, 0xA796, 2);  read8(m, 0x100 + m->sp); m->pc = pull_pc(m);
        read8(m, m->pc++); return SubReturn;
    }

    case kf_CheckFloorEnd_A797: {
        // @A797 Scroll while centered unless the camera has reached the limit for this floor and walk direction.
        fetch(m, 0xA797, 2);  m->a = nz(m, read8(m, kf_playerEdgeX_0064));
        fetch(m, 0xA799, 2);  if (!(m->p & Zero)) return branch(m, 0xA79B, kf_ScrollCheckBossArea_A7D9);
        return leave(m, 0xA79B, Fallthrough);
    }

    case 0xA79B: {
        fetch(m, 0xA79B, 3);  m->a = nz(m, read8(m, kf_floorGoesRight_0372));
        fetch(m, 0xA79E, 2);  if (!(m->p & Zero)) return branch(m, 0xA7A0, 0xA7B0);
        return leave(m, 0xA7A0, Fallthrough);
    }

    case 0xA7A0: {
        fetch(m, 0xA7A0, 3);  m->a = nz(m, read8(m, indexed(m, kf_ScrollStopPageL_9B6E, m->y, false)));
        fetch(m, 0xA7A3, 2);  Byte rhs = read8(m, kf_scrollPage_0065); compare(m, m->a, rhs);
        fetch(m, 0xA7A5, 2);  if (m->a != rhs) return branch(m, 0xA7A7, kf_ScrollFloor_A7BE);
        return leave(m, 0xA7A7, Fallthrough);
    }

    case 0xA7A7: {
        fetch(m, 0xA7A7, 2);  m->a = nz(m, read8(m, kf_scrollX_0012));
        fetch(m, 0xA7A9, 3);  Byte rhs = read8(m, indexed(m, kf_ScrollStopXL_9B71, m->y, false)); compare(m, m->a, rhs);
        fetch(m, 0xA7AC, 2);  if (m->a != rhs) return branch(m, 0xA7AE, kf_ScrollFloor_A7BE);
        return leave(m, 0xA7AE, Fallthrough);
    }

    case 0xA7AE: {
        fetch(m, 0xA7AE, 2);  if (m->p & Zero) return branch(m, 0xA7B0, kf_ScrollCheckBossArea_A7D9);
        return leave(m, 0xA7B0, Fallthrough);
    }

    case 0xA7B0: {
        fetch(m, 0xA7B0, 3);  m->a = nz(m, read8(m, indexed(m, kf_ScrollStopPageR_9B74, m->y, false)));
        fetch(m, 0xA7B3, 2);  Byte rhs = read8(m, kf_scrollPage_0065); compare(m, m->a, rhs);
        fetch(m, 0xA7B5, 2);  if (m->a != rhs) return branch(m, 0xA7B7, kf_ScrollFloor_A7BE);
        return leave(m, 0xA7B7, Fallthrough);
    }

    case 0xA7B7: {
        fetch(m, 0xA7B7, 2);  m->a = nz(m, read8(m, kf_scrollX_0012));
        fetch(m, 0xA7B9, 3);  Byte rhs = read8(m, indexed(m, kf_ScrollStopXR_9B77, m->y, false)); compare(m, m->a, rhs);
        fetch(m, 0xA7BC, 2);  if (m->a == rhs) return branch(m, kf_ScrollFloor_A7BE, kf_ScrollCheckBossArea_A7D9);
        return leave(m, kf_ScrollFloor_A7BE, Fallthrough);
    }

    case kf_ScrollFloor_A7BE: {
        // @A7BE During play, scroll by 1 px and accumulate the opposite displacement for objects on screen.
        fetch(m, 0xA7BE, 3);  m->a = nz(m, read8(m, indexed(m, kf_ScrollStep_9B7D, m->x, false)));
        fetch(m, 0xA7C1, 2);  m->p &= ~Carry;
        fetch(m, 0xA7C2, 2);  m->a = add_carry(m, read8(m, kf_scrollMoved_0066));
        fetch(m, 0xA7C4, 2);  write8(m, kf_scrollMoved_0066, m->a);
        fetch(m, 0xA7C6, 3);  m->a = nz(m, read8(m, indexed(m, kf_ScrollStep_9B7D, m->y, false)));
        fetch(m, 0xA7C9, 2);  if (!(m->p & Negative)) return branch(m, 0xA7CB, 0xA7CD);
        return leave(m, 0xA7CB, Fallthrough);
    }

    case 0xA7CB: {
        fetch(m, 0xA7CB, 2);  { Word at = kf_scrollPage_0065; Byte old = modify(m, at); write8(m, at, nz(m, old - 1)); }
        return leave(m, 0xA7CD, Fallthrough);
    }

    case 0xA7CD: {
        fetch(m, 0xA7CD, 2);  m->p &= ~Carry;
        fetch(m, 0xA7CE, 2);  m->a = add_carry(m, read8(m, kf_scrollX_0012));
        fetch(m, 0xA7D0, 2);  write8(m, kf_scrollX_0012, m->a);
        fetch(m, 0xA7D2, 2);  if (!(m->p & Carry)) return branch(m, 0xA7D4, 0xA7D6);
        return leave(m, 0xA7D4, Fallthrough);
    }

    case 0xA7D4: {
        fetch(m, 0xA7D4, 2);  { Word at = kf_scrollPage_0065; Byte old = modify(m, at); write8(m, at, nz(m, old + 1)); }
        return leave(m, 0xA7D6, Fallthrough);
    }

    case 0xA7D6: {
        fetch(m, 0xA7D6, 3);  return leave(m, kf_AddScrollStep_A805, Jump);
    }

    case kf_ScrollCheckBossArea_A7D9: {
        // @A7D9 With no active boss, compare the scroll page group with the floor direction before testing the edge.
        fetch(m, 0xA7D9, 2);  m->a = nz(m, read8(m, kf_bossActive_007E));
        fetch(m, 0xA7DB, 2);  if (!(m->p & Zero)) return branch(m, 0xA7DD, 0xA7E9);
        return leave(m, 0xA7DD, Fallthrough);
    }

    case 0xA7DD: {
        fetch(m, 0xA7DD, 2);  m->a = nz(m, read8(m, kf_scrollPage_0065));
        fetch(m, 0xA7DF, 2);  m->a = shift_right(m, m->a, false);
        fetch(m, 0xA7E0, 2);  m->a = shift_right(m, m->a, false);
        fetch(m, 0xA7E1, 3);  m->a = nz(m, m->a ^ read8(m, kf_floorGoesRight_0372));
        fetch(m, 0xA7E4, 2);  if (m->p & Zero) return branch(m, 0xA7E6, 0xA7E9);
        return leave(m, 0xA7E6, Fallthrough);
    }

    case 0xA7E6: {
        fetch(m, 0xA7E6, 3);  write8(m, kf_bigHealthBonus_03B2, m->a);
        return leave(m, 0xA7E9, Fallthrough);
    }

    case 0xA7E9: {
        // @A7E9 Only an attempt past the 112 px offset limit writes the direction to $05. Reaching the limit is not enough.
        fetch(m, 0xA7E9, 3);  m->a = nz(m, read8(m, indexed(m, kf_PlayerEdgeLimit_9B7A, m->x, false)));
        fetch(m, 0xA7EC, 2);  Byte rhs = read8(m, kf_playerEdgeX_0064); compare(m, m->a, rhs);
        fetch(m, 0xA7EE, 2);  if (m->a != rhs) return branch(m, 0xA7F0, kf_MovePlayerEdge_A7F5);
        return leave(m, 0xA7F0, Fallthrough);
    }

    case 0xA7F0: {
        fetch(m, 0xA7F0, 2);  write8(m, 0x0005, m->x);
        fetch(m, 0xA7F2, 3);  return leave(m, kf_MovePlayerEdgeDone_A825, Jump);
    }

    case kf_MovePlayerEdge_A7F5: {
        // @A7F5 During play, moving Thomas right by 1 px decreases the signed offset by 1 px. Moving left increases it.
        fetch(m, 0xA7F5, 3);  m->a = nz(m, read8(m, indexed(m, kf_ScrollStep_9B7D, m->x, false)));
        fetch(m, 0xA7F8, 2);  if (!(m->p & Negative)) return branch(m, 0xA7FA, 0xA7FC);
        return leave(m, 0xA7FA, Fallthrough);
    }

    case 0xA7FA: {
        fetch(m, 0xA7FA, 2);  { Word at = kf_playerEdgeXHi_0062; Byte old = modify(m, at); write8(m, at, nz(m, old - 1)); }
        return leave(m, 0xA7FC, Fallthrough);
    }

    case 0xA7FC: {
        fetch(m, 0xA7FC, 2);  m->p &= ~Carry;
        fetch(m, 0xA7FD, 2);  m->a = add_carry(m, read8(m, kf_playerEdgeX_0064));
        fetch(m, 0xA7FF, 2);  write8(m, kf_playerEdgeX_0064, m->a);
        fetch(m, 0xA801, 2);  if (!(m->p & Carry)) return branch(m, 0xA803, kf_AddScrollStep_A805);
        return leave(m, 0xA803, Fallthrough);
    }

    case 0xA803: {
        fetch(m, 0xA803, 2);  { Word at = kf_playerEdgeXHi_0062; Byte old = modify(m, at); write8(m, at, nz(m, old + 1)); }
        return leave(m, kf_AddScrollStep_A805, Fallthrough);
    }

    case kf_AddScrollStep_A805: {
        // @A805 Accumulate actual travel, remember the walk direction for 6 ticks and update world X.
        fetch(m, 0xA805, 3);  m->a = nz(m, read8(m, indexed(m, kf_ScrollStep_9B7D, m->y, false)));
        fetch(m, 0xA808, 2);  m->p &= ~Carry;
        fetch(m, 0xA809, 2);  m->a = add_carry(m, read8(m, 0x0006));
        fetch(m, 0xA80B, 2);  write8(m, 0x0006, m->a);
        fetch(m, 0xA80D, 2);  m->a = nz(m, 0x06);
        fetch(m, 0xA80F, 2);  write8(m, kf_walkCarryTimer_0024, m->a);
        fetch(m, 0xA811, 2);  m->a = nz(m, read8(m, kf_playerWalk_0067));
        fetch(m, 0xA813, 2);  write8(m, kf_lastWalk_0072, m->a);
        fetch(m, 0xA815, 3);  m->a = nz(m, read8(m, indexed(m, kf_ScrollStep_9B7D, m->y, false)));
        fetch(m, 0xA818, 2);  if (!(m->p & Negative)) return branch(m, 0xA81A, 0xA81C);
        return leave(m, 0xA81A, Fallthrough);
    }

    case 0xA81A: {
        fetch(m, 0xA81A, 2);  { Word at = 0x00E5; Byte old = modify(m, at); write8(m, at, nz(m, old - 1)); }
        return leave(m, 0xA81C, Fallthrough);
    }

    case 0xA81C: {
        fetch(m, 0xA81C, 2);  m->p &= ~Carry;
        fetch(m, 0xA81D, 2);  m->a = add_carry(m, read8(m, 0x00D4));
        fetch(m, 0xA81F, 2);  write8(m, 0x00D4, m->a);
        fetch(m, 0xA821, 2);  if (!(m->p & Carry)) return branch(m, 0xA823, kf_MovePlayerEdgeDone_A825);
        return leave(m, 0xA823, Fallthrough);
    }

    case 0xA823: {
        fetch(m, 0xA823, 2);  { Word at = 0x00E5; Byte old = modify(m, at); write8(m, at, nz(m, old + 1)); }
        return leave(m, kf_MovePlayerEdgeDone_A825, Fallthrough);
    }

    case kf_MovePlayerEdgeDone_A825: {
        // @A825 The edge signal path also returns here, leaving world X and the walk timer unchanged.
        fetch(m, 0xA825, 2);  read8(m, 0x100 + m->sp); m->pc = pull_pc(m);
        read8(m, m->pc++); return SubReturn;
    }

    case kf_UpdatePlayerAction_A826: {
        // @A826 After the health and lock checks, handle a pending hit or dispatch on action bits 1 through 3.
        fetch(m, 0xA826, 3);  m->a = nz(m, read8(m, kf_playerHealth_04A6));
        fetch(m, 0xA829, 2);  if (m->p & Negative) return branch(m, 0xA82B, kf_MovePlayerEdgeDone_A825);
        return leave(m, 0xA82B, Fallthrough);
    }

    case 0xA82B: {
        fetch(m, 0xA82B, 2);  m->a = nz(m, read8(m, kf_actionLockTimer_0023));
        fetch(m, 0xA82D, 2);  if (!(m->p & Zero)) return branch(m, 0xA82F, 0xA86C);
        return leave(m, 0xA82F, Fallthrough);
    }

    case 0xA82F: {
        fetch(m, 0xA82F, 3);  m->a = nz(m, read8(m, kf_playerHit_0496));
        fetch(m, 0xA832, 2);  if (!(m->p & Zero)) return branch(m, 0xA834, 0xA847);
        return leave(m, 0xA834, Fallthrough);
    }

    case 0xA834: {
        fetch(m, 0xA834, 2);  m->a = nz(m, read8(m, kf_playerAction_0069));
        fetch(m, 0xA836, 2);  m->a = nz(m, m->a & 0x0E);
        fetch(m, 0xA838, 2);  m->y = nz(m, m->a);
        fetch(m, 0xA839, 3);  m->a = nz(m, read8(m, indexed(m, kf_PlayerActionHandlers_9B61, m->y, false)));
        fetch(m, 0xA83C, 2);  write8(m, 0x0000, m->a);
        fetch(m, 0xA83E, 2);  m->y = nz(m, m->y + 1);
        fetch(m, 0xA83F, 3);  m->a = nz(m, read8(m, indexed(m, kf_PlayerActionHandlers_9B61, m->y, false)));
        fetch(m, 0xA842, 2);  write8(m, 0x0001, m->a);
        fetch(m, 0xA844, 3);  return leave(m, pointer(m, 0x0000), Indirect);
    }

    case 0xA847: {
        fetch(m, 0xA847, 2);  m->a = nz(m, 0x04);
        fetch(m, 0xA849, 2);  write8(m, kf_dmcSfxQueue_00FD, m->a);
        fetch(m, 0xA84B, 2);  m->a = nz(m, 0x00);
        fetch(m, 0xA84D, 3);  write8(m, kf_playerHit_0496, m->a);
        fetch(m, 0xA850, 2);  write8(m, kf_playerWalk_0067, m->a);
        fetch(m, 0xA852, 2);  m->a = nz(m, read8(m, kf_playerAction_0069));
        fetch(m, 0xA854, 3);  bit_test(m, read8(m, kf_BitMask04_9B5F));
        fetch(m, 0xA857, 2);  if (!(m->p & Zero)) return branch(m, 0xA859, 0xA834);
        return leave(m, 0xA859, Fallthrough);
    }

    case 0xA859: {
        fetch(m, 0xA859, 2);  m->a = nz(m, m->a & 0x03);
        fetch(m, 0xA85B, 3);  bit_test(m, read8(m, kf_BitMask02_9B5E));
        fetch(m, 0xA85E, 2);  if (!(m->p & Zero)) return branch(m, 0xA860, 0xA862);
        return leave(m, 0xA860, Fallthrough);
    }

    case 0xA860: {
        fetch(m, 0xA860, 2);  m->a = nz(m, m->a | 0x08);
        return leave(m, 0xA862, Fallthrough);
    }

    case 0xA862: {
        fetch(m, 0xA862, 2);  write8(m, kf_playerAction_0069, m->a);
        fetch(m, 0xA864, 2);  m->a = nz(m, 0x0A);
        fetch(m, 0xA866, 2);  write8(m, kf_actionLockTimer_0023, m->a);
        fetch(m, 0xA868, 2);  m->a = nz(m, 0x00);
        fetch(m, 0xA86A, 2);  write8(m, kf_playerPose_0068, m->a);
        return leave(m, 0xA86C, Fallthrough);
    }

    case 0xA86C: {
        fetch(m, 0xA86C, 2);  read8(m, 0x100 + m->sp); m->pc = pull_pc(m);
        read8(m, m->pc++); return SubReturn;
    }

    case kf_PlayerStand_A86D: {
        // @A86D Advance a ground attack only when its timer expires. A step below zero ends the attack.
        fetch(m, 0xA86D, 2);  m->a = nz(m, read8(m, kf_actionLockTimer_0023));
        fetch(m, 0xA86F, 2);  if (!(m->p & Zero)) return branch(m, 0xA871, kf_EndPlayerAttackDone_A8A8);
        return leave(m, 0xA871, Fallthrough);
    }

    case 0xA871: {
        fetch(m, 0xA871, 2);  m->a = nz(m, read8(m, kf_playerAction_0069));
        fetch(m, 0xA873, 2);  m->a = nz(m, m->a & 0xF0);
        fetch(m, 0xA875, 2);  if (m->p & Zero) return branch(m, 0xA877, kf_PlayerStandWalk_A894);
        return leave(m, 0xA877, Fallthrough);
    }

    case 0xA877: {
        fetch(m, 0xA877, 2);  m->a = nz(m, read8(m, kf_timersFast_0021));
        fetch(m, 0xA879, 2);  if (!(m->p & Zero)) return branch(m, 0xA87B, kf_EndPlayerAttackDone_A8A8);
        return leave(m, 0xA87B, Fallthrough);
    }

    case 0xA87B: {
        fetch(m, 0xA87B, 2);  m->y = nz(m, read8(m, kf_playerPose_0068));
        fetch(m, 0xA87D, 3);  m->a = nz(m, read8(m, indexed(m, kf_AttackPoseTime_9B8E, m->y, false)));
        fetch(m, 0xA880, 2);  { Word at = kf_playerPose_0068; Byte old = modify(m, at); write8(m, at, nz(m, old - 1)); }
        fetch(m, 0xA882, 2);  if (!(m->p & Negative)) return branch(m, kf_EndPlayerAttack_A884, kf_SetActionTimer_A891);
        return leave(m, kf_EndPlayerAttack_A884, Fallthrough);
    }

    case kf_EndPlayerAttack_A884: {
        // @A884 Keep only facing and crouch when a ground attack ends or Thomas lands.
        fetch(m, 0xA884, 2);  m->a = nz(m, 0x03);
        return leave(m, kf_ClearPlayerActionBits_A886, Fallthrough);
    }

    case kf_ClearPlayerActionBits_A886: {
        // @A886 Mask the action and select a rest step. Clearing an air strike preserves the jump bit.
        fetch(m, 0xA886, 2);  m->a = nz(m, m->a & read8(m, kf_playerAction_0069));
        fetch(m, 0xA888, 2);  write8(m, kf_playerAction_0069, m->a);
        fetch(m, 0xA88A, 2);  m->a = shift_right(m, m->a, false);
        fetch(m, 0xA88B, 2);  m->y = nz(m, m->a);
        fetch(m, 0xA88C, 3);  m->a = nz(m, read8(m, indexed(m, kf_PlayerRestPose_9B6B, m->y, false)));
        fetch(m, 0xA88F, 2);  write8(m, kf_playerPose_0068, m->a);
        return leave(m, kf_SetActionTimer_A891, Fallthrough);
    }

    case kf_SetActionTimer_A891: {
        // @A891 Load the animation delay from A, which holds the rest step after an action reset.
        fetch(m, 0xA891, 2);  write8(m, kf_timersFast_0021, m->a);
        fetch(m, 0xA893, 2);  read8(m, 0x100 + m->sp); m->pc = pull_pc(m);
        read8(m, m->pc++); return SubReturn;
    }

    case kf_PlayerStandWalk_A894: {
        // @A894 While walking, advance the pose every 6 ticks and wrap from step 0 to step 1.
        fetch(m, 0xA894, 2);  m->a = nz(m, read8(m, kf_playerWalk_0067));
        fetch(m, 0xA896, 2);  if (m->p & Zero) return branch(m, 0xA898, kf_EndPlayerAttackDone_A8A8);
        return leave(m, 0xA898, Fallthrough);
    }

    case 0xA898: {
        fetch(m, 0xA898, 2);  m->a = nz(m, read8(m, kf_timersFast_0021));
        fetch(m, 0xA89A, 2);  if (!(m->p & Zero)) return branch(m, 0xA89C, kf_EndPlayerAttackDone_A8A8);
        return leave(m, 0xA89C, Fallthrough);
    }

    case 0xA89C: {
        fetch(m, 0xA89C, 2);  m->a = nz(m, 0x06);
        fetch(m, 0xA89E, 2);  write8(m, kf_timersFast_0021, m->a);
        fetch(m, 0xA8A0, 2);  { Word at = kf_playerPose_0068; Byte old = modify(m, at); write8(m, at, nz(m, old - 1)); }
        fetch(m, 0xA8A2, 2);  if (!(m->p & Negative)) return branch(m, 0xA8A4, kf_EndPlayerAttackDone_A8A8);
        return leave(m, 0xA8A4, Fallthrough);
    }

    case 0xA8A4: {
        fetch(m, 0xA8A4, 2);  m->a = nz(m, 0x01);
        fetch(m, 0xA8A6, 2);  write8(m, kf_playerPose_0068, m->a);
        return leave(m, kf_EndPlayerAttackDone_A8A8, Fallthrough);
    }

    case kf_EndPlayerAttackDone_A8A8: {
        // @A8A8 Waiting and walking paths leave the current action bits intact.
        fetch(m, 0xA8A8, 2);  read8(m, 0x100 + m->sp); m->pc = pull_pc(m);
        read8(m, m->pc++); return SubReturn;
    }

    case kf_PlayerJump_A8A9: {
        // @A8A9 Wait for the timer to expire before advancing the jump or the airborne strike.
        fetch(m, 0xA8A9, 2);  m->a = nz(m, read8(m, kf_timersFast_0021));
        fetch(m, 0xA8AB, 2);  if (!(m->p & Zero)) return branch(m, 0xA8AD, kf_PlayerJumpDone_A8DB);
        return leave(m, 0xA8AD, Fallthrough);
    }

    case 0xA8AD: {
        fetch(m, 0xA8AD, 2);  m->a = nz(m, read8(m, kf_playerAction_0069));
        fetch(m, 0xA8AF, 2);  m->a = nz(m, m->a & 0xF0);
        fetch(m, 0xA8B1, 2);  if (m->p & Zero) return branch(m, 0xA8B3, 0xA8C4);
        return leave(m, 0xA8B3, Fallthrough);
    }

    case 0xA8B3: {
        // @A8B3 An uninterrupted strike holds height for 7 ticks here and 3 more ticks after the attack clears.
        fetch(m, 0xA8B3, 2);  m->a = nz(m, 0x07);
        fetch(m, 0xA8B5, 2);  write8(m, kf_timersFast_0021, m->a);
        fetch(m, 0xA8B7, 2);  { Word at = kf_playerPose_0068; Byte old = modify(m, at); write8(m, at, nz(m, old - 1)); }
        fetch(m, 0xA8B9, 2);  m->a = nz(m, read8(m, kf_playerPose_0068));
        fetch(m, 0xA8BB, 2);  Byte rhs = 0x04; compare(m, m->a, rhs);
        fetch(m, 0xA8BD, 2);  if (m->a >= rhs) return branch(m, 0xA8BF, kf_PlayerJumpDone_A8DB);
        return leave(m, 0xA8BF, Fallthrough);
    }

    case 0xA8BF: {
        fetch(m, 0xA8BF, 2);  m->a = nz(m, 0x0F);
        fetch(m, 0xA8C1, 3);  return leave(m, kf_ClearPlayerActionBits_A886, Jump);
    }

    case 0xA8C4: {
        // @A8C4 Use the old step for both duration and Y. Step 0 restores ground Y at 135 px before landing.
        fetch(m, 0xA8C4, 2);  m->y = nz(m, read8(m, kf_playerPose_0068));
        fetch(m, 0xA8C6, 3);  m->a = nz(m, read8(m, indexed(m, kf_JumpStepTime_9B82, m->y, false)));
        fetch(m, 0xA8C9, 2);  write8(m, kf_timersFast_0021, m->a);
        fetch(m, 0xA8CB, 3);  m->a = nz(m, read8(m, indexed(m, kf_JumpY_9B9C, m->y, false)));
        fetch(m, 0xA8CE, 2);  write8(m, 0x00B6, m->a);
        fetch(m, 0xA8D0, 2);  { Word at = kf_playerPose_0068; Byte old = modify(m, at); write8(m, at, nz(m, old - 1)); }
        fetch(m, 0xA8D2, 2);  if (!(m->p & Negative)) return branch(m, 0xA8D4, kf_PlayerJumpDone_A8DB);
        return leave(m, 0xA8D4, Fallthrough);
    }

    case 0xA8D4: {
        fetch(m, 0xA8D4, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0xA8D6); read8(m, 0xA8D6);
        return leave(m, kf_EndPlayerAttack_A884, Call); /* resumes at kf_StopPlayerWalk_A8D7 unless redirected */
    }

    case kf_StopPlayerWalk_A8D7: {
        // @A8D7 Clear the walk request on landing, crouching or starting a ground attack. Keep the last direction.
        fetch(m, 0xA8D7, 2);  m->a = nz(m, 0x00);
        fetch(m, 0xA8D9, 2);  write8(m, kf_playerWalk_0067, m->a);
        return leave(m, kf_PlayerJumpDone_A8DB, Fallthrough);
    }

    case kf_PlayerJumpDone_A8DB: {
        // @A8DB An airborne timer wait leaves the walk request intact, so horizontal travel can continue.
        fetch(m, 0xA8DB, 2);  read8(m, 0x100 + m->sp); m->pc = pull_pc(m);
        read8(m, m->pc++); return SubReturn;
    }

    case kf_PlayerHitRecover_A8DC: {
        // @A8DC Discard the hit and attack bits. Restore step 1 only if Thomas is standing.
        fetch(m, 0xA8DC, 2);  m->a = nz(m, read8(m, kf_playerAction_0069));
        fetch(m, 0xA8DE, 2);  m->a = nz(m, m->a & 0x03);
        fetch(m, 0xA8E0, 2);  write8(m, kf_playerAction_0069, m->a);
        fetch(m, 0xA8E2, 2);  m->a = nz(m, m->a & 0x02);
        fetch(m, 0xA8E4, 2);  if (!(m->p & Zero)) return branch(m, 0xA8E6, kf_PlayerHitRecoverDone_A8EA);
        return leave(m, 0xA8E6, Fallthrough);
    }

    case 0xA8E6: {
        fetch(m, 0xA8E6, 2);  m->a = nz(m, 0x01);
        fetch(m, 0xA8E8, 2);  write8(m, kf_playerPose_0068, m->a);
        return leave(m, kf_PlayerHitRecoverDone_A8EA, Fallthrough);
    }

    case kf_PlayerHitRecoverDone_A8EA: {
        // @A8EA The crouching path skips the pose write. The frame selector also exits here on knockout.
        fetch(m, 0xA8EA, 2);  read8(m, 0x100 + m->sp); m->pc = pull_pc(m);
        read8(m, m->pc++); return SubReturn;
    }

    case kf_SetPlayerFrameJob_A8EB: {
        // @A8EB Respect a queued display job. Otherwise select the player job by attack, stance, step and facing.
        fetch(m, 0xA8EB, 2);  m->a = nz(m, read8(m, kf_ppuJob_0052));
        fetch(m, 0xA8ED, 2);  if (m->p & Zero) return branch(m, 0xA8EF, 0xA900);
        return leave(m, 0xA8EF, Fallthrough);
    }

    case 0xA8EF: {
        fetch(m, 0xA8EF, 2);  Byte rhs = 0x1B; compare(m, m->a, rhs);
        fetch(m, 0xA8F1, 2);  if (m->a != rhs) return branch(m, 0xA8F3, 0xA8F9);
        return leave(m, 0xA8F3, Fallthrough);
    }

    case 0xA8F3: {
        fetch(m, 0xA8F3, 2);  m->a = nz(m, 0x00);
        fetch(m, 0xA8F5, 2);  write8(m, kf_playerEdgeX_0064, m->a);
        fetch(m, 0xA8F7, 2);  write8(m, kf_playerEdgeXHi_0062, m->a);
        return leave(m, 0xA8F9, Fallthrough);
    }

    case 0xA8F9: {
        fetch(m, 0xA8F9, 3);  write8(m, kf_lastPlayerPose_036E, m->a);
        fetch(m, 0xA8FC, 3);  write8(m, kf_lastPlayerAction_036F, m->a);
        fetch(m, 0xA8FF, 2);  read8(m, 0x100 + m->sp); m->pc = pull_pc(m);
        read8(m, m->pc++); return SubReturn;
    }

    case 0xA900: {
        fetch(m, 0xA900, 3);  m->a = nz(m, read8(m, kf_playerKnockedOut_038D));
        fetch(m, 0xA903, 2);  if (!(m->p & Zero)) return branch(m, 0xA905, kf_PlayerHitRecoverDone_A8EA);
        return leave(m, 0xA905, Fallthrough);
    }

    case 0xA905: {
        fetch(m, 0xA905, 2);  m->a = nz(m, read8(m, kf_playerAction_0069));
        fetch(m, 0xA907, 2);  m->a = nz(m, m->a & 0xF0);
        fetch(m, 0xA909, 2);  m->a = shift_right(m, m->a, false);
        fetch(m, 0xA90A, 2);  m->a = shift_right(m, m->a, false);
        fetch(m, 0xA90B, 2);  m->a = shift_right(m, m->a, false);
        fetch(m, 0xA90C, 2);  m->y = nz(m, m->a);
        fetch(m, 0xA90D, 3);  m->a = nz(m, read8(m, indexed(m, kf_PlayerFrameSets_9B09, m->y, false)));
        fetch(m, 0xA910, 2);  write8(m, 0x0000, m->a);
        fetch(m, 0xA912, 3);  m->a = nz(m, read8(m, indexed(m, 0x9B0A, m->y, false)));
        fetch(m, 0xA915, 2);  write8(m, 0x0001, m->a);
        fetch(m, 0xA917, 2);  m->a = nz(m, read8(m, kf_playerAction_0069));
        fetch(m, 0xA919, 2);  m->a = nz(m, m->a & 0x0E);
        fetch(m, 0xA91B, 2);  m->y = nz(m, m->a);
        fetch(m, 0xA91C, 2);  m->a = nz(m, read8(m, indexed(m, pointer(m, 0x0000), m->y, false)));
        fetch(m, 0xA91E, 2);  write8(m, 0x0002, m->a);
        fetch(m, 0xA920, 2);  m->y = nz(m, m->y + 1);
        fetch(m, 0xA921, 2);  m->a = nz(m, read8(m, indexed(m, pointer(m, 0x0000), m->y, false)));
        fetch(m, 0xA923, 2);  write8(m, 0x0003, m->a);
        fetch(m, 0xA925, 2);  m->a = nz(m, read8(m, kf_playerAction_0069));
        fetch(m, 0xA927, 2);  m->a = shift_right(m, m->a, false);
        fetch(m, 0xA928, 2);  m->a = nz(m, read8(m, kf_playerPose_0068));
        fetch(m, 0xA92A, 2);  m->a = shift_left(m, m->a, true);
        fetch(m, 0xA92B, 2);  m->y = nz(m, m->a);
        fetch(m, 0xA92C, 2);  m->a = nz(m, read8(m, indexed(m, pointer(m, 0x0002), m->y, false)));
        fetch(m, 0xA92E, 2);  write8(m, kf_ppuJob_0052, m->a);
        fetch(m, 0xA930, 2);  m->a = nz(m, 0x00);
        fetch(m, 0xA932, 3);  write8(m, kf_playerFrameChanged_038F, m->a);
        return leave(m, kf_SetPlayerFrameJobDone_A935, Fallthrough);
    }

    case kf_SetPlayerFrameJobDone_A935: {
        // @A935 The player job is queued and $038F is clear. The floor dispatcher also exits here on negative health.
        fetch(m, 0xA935, 2);  read8(m, 0x100 + m->sp); m->pc = pull_pc(m);
        read8(m, m->pc++); return SubReturn;
    }

    case kf_RunFloorEvents_A936: {
        // @A936 Dispatch through the current floor event pointer unless the health byte is negative.
        fetch(m, 0xA936, 3);  m->a = nz(m, read8(m, kf_playerHealth_04A6));
        fetch(m, 0xA939, 2);  if (m->p & Negative) return branch(m, 0xA93B, kf_SetPlayerFrameJobDone_A935);
        return leave(m, 0xA93B, Fallthrough);
    }

    case 0xA93B: {
        fetch(m, 0xA93B, 3);  return leave(m, pointer(m, kf_floorEvent_005A), Indirect);
    }

    case kf_UpdateBossAndSpawns_A93E: {
        // @A93E A nearby boss can hold up the ordinary spawn queue and pause the group rest timer.
        fetch(m, 0xA93E, 2);  m->a = nz(m, read8(m, kf_bossActive_007E));
        fetch(m, 0xA940, 2);  if (m->p & Zero) return branch(m, 0xA942, 0xA9AA);
        return leave(m, 0xA942, Fallthrough);
    }

    case 0xA942: {
        fetch(m, 0xA942, 2);  m->a = nz(m, read8(m, 0x00A4));
        fetch(m, 0xA944, 2);  if (m->p & Zero) return branch(m, 0xA946, 0xA955);
        return leave(m, 0xA946, Fallthrough);
    }

    case 0xA946: {
        fetch(m, 0xA946, 2);  Byte rhs = 0x03; compare(m, m->a, rhs);
        fetch(m, 0xA948, 2);  if (m->a >= rhs) return branch(m, 0xA94A, 0xA9AA);
        return leave(m, 0xA94A, Fallthrough);
    }

    case 0xA94A: {
        fetch(m, 0xA94A, 2);  m->a = shift_right(m, m->a, false);
        fetch(m, 0xA94B, 2);  if (m->p & Carry) return branch(m, 0xA94D, 0xA95B);
        return leave(m, 0xA94D, Fallthrough);
    }

    case 0xA94D: {
        fetch(m, 0xA94D, 2);  m->a = nz(m, read8(m, 0x0093));
        fetch(m, 0xA94F, 2);  Byte rhs = 0x30; compare(m, m->a, rhs);
        fetch(m, 0xA951, 2);  if (m->a < rhs) return branch(m, 0xA953, 0xA95B);
        return leave(m, 0xA953, Fallthrough);
    }

    case 0xA953: {
        fetch(m, 0xA953, 2);  if (m->p & Carry) return branch(m, 0xA955, 0xA9AA);
        return leave(m, 0xA955, Fallthrough);
    }

    case 0xA955: {
        fetch(m, 0xA955, 2);  m->a = nz(m, read8(m, 0x0093));
        fetch(m, 0xA957, 2);  Byte rhs = 0xD0; compare(m, m->a, rhs);
        fetch(m, 0xA959, 2);  if (m->a < rhs) return branch(m, 0xA95B, 0xA9AA);
        return leave(m, 0xA95B, Fallthrough);
    }

    case 0xA95B: {
        fetch(m, 0xA95B, 2);  m->x = nz(m, read8(m, kf_bossActive_007E));
        fetch(m, 0xA95D, 2);  m->x = nz(m, m->x - 1);
        fetch(m, 0xA95E, 2);  if (m->p & Zero) return branch(m, 0xA960, 0xA974);
        return leave(m, 0xA960, Fallthrough);
    }

    case 0xA960: {
        fetch(m, 0xA960, 3);  m->a = nz(m, read8(m, kf_playerFrameChanged_038F));
        fetch(m, 0xA963, 2);  if (!(m->p & Zero)) return branch(m, 0xA965, 0xA974);
        return leave(m, 0xA965, Fallthrough);
    }

    case 0xA965: {
        fetch(m, 0xA965, 2);  m->a = nz(m, 0x01);
        fetch(m, 0xA967, 2);  write8(m, kf_bossActive_007E, m->a);
        fetch(m, 0xA969, 2);  m->a = nz(m, 0x9C);
        fetch(m, 0xA96B, 2);  write8(m, kf_bossWaitTimer_003C, m->a);
        fetch(m, 0xA96D, 2);  m->a = nz(m, read8(m, kf_floor_005F));
        fetch(m, 0xA96F, 2);  m->p &= ~Carry;
        fetch(m, 0xA970, 2);  m->a = add_carry(m, 0x1C);
        fetch(m, 0xA972, 2);  write8(m, kf_ppuJob_0052, m->a);
        return leave(m, 0xA974, Fallthrough);
    }

    case 0xA974: {
        fetch(m, 0xA974, 2);  m->x = nz(m, 0xFF);
        fetch(m, 0xA976, 3);  m->y = nz(m, read8(m, kf_liveEnemies_037C));
        fetch(m, 0xA979, 2);  m->a = nz(m, read8(m, kf_curDefeatCount_005E));
        fetch(m, 0xA97B, 2);  if (m->p & Zero) return branch(m, 0xA97D, 0xA987);
        return leave(m, 0xA97D, Fallthrough);
    }

    case 0xA97D: {
        fetch(m, 0xA97D, 2);  m->a = nz(m, read8(m, kf_floor_005F));
        fetch(m, 0xA97F, 2);  Byte rhs = 0x04; compare(m, m->a, rhs);
        fetch(m, 0xA981, 2);  if (m->a == rhs) return branch(m, 0xA983, 0xA98B);
        return leave(m, 0xA983, Fallthrough);
    }

    case 0xA983: {
        fetch(m, 0xA983, 2);  Byte rhs = 0x02; compare(m, m->y, rhs);
        fetch(m, 0xA985, 2);  if (m->y < rhs) return branch(m, 0xA987, 0xA9AA);
        return leave(m, 0xA987, Fallthrough);
    }

    case 0xA987: {
        fetch(m, 0xA987, 2);  Byte rhs = 0x03; compare(m, m->y, rhs);
        fetch(m, 0xA989, 2);  if (m->y < rhs) return branch(m, 0xA98B, 0xA9FD);
        return leave(m, 0xA98B, Fallthrough);
    }

    case 0xA98B: {
        fetch(m, 0xA98B, 2);  m->x = nz(m, m->x + 1);
        fetch(m, 0xA98C, 2);  Byte rhs = 0x04; compare(m, m->x, rhs);
        fetch(m, 0xA98E, 2);  if (m->x >= rhs) return branch(m, 0xA990, 0xA9FD);
        return leave(m, 0xA990, Fallthrough);
    }

    case 0xA990: {
        fetch(m, 0xA990, 2);  m->a = nz(m, read8(m, zp_index(m, kf_objType_0087, m->x)));
        fetch(m, 0xA992, 2);  Byte rhs = 0x02; compare(m, m->a, rhs);
        fetch(m, 0xA994, 2);  if (m->a >= rhs) return branch(m, 0xA996, 0xA98B);
        return leave(m, 0xA996, Fallthrough);
    }

    case 0xA996: {
        fetch(m, 0xA996, 2);  m->a = nz(m, read8(m, zp_index(m, kf_objState_0080, m->x)));
        fetch(m, 0xA998, 2);  if (m->p & Zero) return branch(m, 0xA99A, 0xA98B);
        return leave(m, 0xA99A, Fallthrough);
    }

    case 0xA99A: {
        fetch(m, 0xA99A, 3);  bit_test(m, read8(m, kf_BitMask04_9B5F));
        fetch(m, 0xA99D, 2);  if (!(m->p & Zero)) return branch(m, 0xA99F, 0xA98B);
        return leave(m, 0xA99F, Fallthrough);
    }

    case 0xA99F: {
        fetch(m, 0xA99F, 2);  m->a = nz(m, m->a & 0x02);
        fetch(m, 0xA9A1, 2);  m->a = shift_right(m, m->a, false);
        fetch(m, 0xA9A2, 2);  m->a = nz(m, m->a ^ 0x01);
        fetch(m, 0xA9A4, 2);  write8(m, zp_index(m, kf_objFacing_00C0, m->x), m->a);
        fetch(m, 0xA9A6, 2);  m->y = nz(m, m->y - 1);
        fetch(m, 0xA9A7, 3);  return leave(m, 0xA987, Jump);
    }

    case 0xA9AA: {
        fetch(m, 0xA9AA, 3);  m->a = nz(m, read8(m, kf_boss4DoubleOn_039B));
        fetch(m, 0xA9AD, 2);  if (!(m->p & Zero)) return branch(m, 0xA9AF, 0xA9FD);
        return leave(m, 0xA9AF, Fallthrough);
    }

    case 0xA9AF: {
        fetch(m, 0xA9AF, 2);  write8(m, 0x0001, m->a);
        fetch(m, 0xA9B1, 2);  m->y = nz(m, read8(m, kf_floor_005F));
        fetch(m, 0xA9B3, 3);  m->a = nz(m, read8(m, indexed(m, kf_SpawnTablesLo_A2EC, m->y, false)));
        fetch(m, 0xA9B6, 2);  write8(m, 0x0005, m->a);
        fetch(m, 0xA9B8, 3);  m->a = nz(m, read8(m, indexed(m, kf_SpawnTablesHi_A2F1, m->y, false)));
        fetch(m, 0xA9BB, 2);  write8(m, 0x0006, m->a);
        fetch(m, 0xA9BD, 2);  m->y = nz(m, read8(m, kf_spawnStep_0074));
        fetch(m, 0xA9BF, 2);  m->a = nz(m, read8(m, kf_spawnGapTimer_0033));
        fetch(m, 0xA9C1, 2);  if (!(m->p & Zero)) return branch(m, 0xA9C3, 0xA9FD);
        return leave(m, 0xA9C3, Fallthrough);
    }

    case 0xA9C3: {
        fetch(m, 0xA9C3, 2);  m->a = nz(m, read8(m, kf_groupWait_004A));
        fetch(m, 0xA9C5, 2);  if (m->p & Zero) return branch(m, 0xA9C7, 0xA9CA);
        return leave(m, 0xA9C7, Fallthrough);
    }

    case 0xA9C7: {
        fetch(m, 0xA9C7, 2);  { Word at = kf_groupWait_004A; Byte old = modify(m, at); write8(m, at, nz(m, old - 1)); }
        fetch(m, 0xA9C9, 2);  read8(m, 0x100 + m->sp); m->pc = pull_pc(m);
        read8(m, m->pc++); return SubReturn;
    }

    case 0xA9CA: {
        // @A9CA An empty queue can schedule a group here. Its first fighter must wait for another call.
        fetch(m, 0xA9CA, 2);  m->a = nz(m, read8(m, kf_spawnLeft_0075));
        fetch(m, 0xA9CC, 2);  if (!(m->p & Zero)) return branch(m, 0xA9CE, 0xA9FE);
        return leave(m, 0xA9CE, Fallthrough);
    }

    case 0xA9CE: {
        fetch(m, 0xA9CE, 2);  m->a = nz(m, read8(m, indexed(m, pointer(m, 0x0005), m->y, false)));
        fetch(m, 0xA9D0, 3);  bit_test(m, read8(m, kf_BitMask04_9B5F));
        fetch(m, 0xA9D3, 2);  if (!(m->p & Zero)) return branch(m, 0xA9D5, 0xA9FD);
        return leave(m, 0xA9D5, Fallthrough);
    }

    case 0xA9D5: {
        fetch(m, 0xA9D5, 2);  push(m, m->a);
        fetch(m, 0xA9D6, 2);  m->a = nz(m, m->a & 0x03);
        fetch(m, 0xA9D8, 2);  if (m->p & Zero) return branch(m, 0xA9DA, 0xA9DC);
        return leave(m, 0xA9DA, Fallthrough);
    }

    case 0xA9DA: {
        fetch(m, 0xA9DA, 2);  m->a = nz(m, 0x10);
        return leave(m, 0xA9DC, Fallthrough);
    }

    case 0xA9DC: {
        fetch(m, 0xA9DC, 2);  write8(m, 0x0002, m->a);
        fetch(m, 0xA9DE, 2);  m->a = nz(m, read8(m, 0x001B));
        fetch(m, 0xA9E0, 2);  m->a = nz(m, m->a & 0x0C);
        fetch(m, 0xA9E2, 2);  m->a = nz(m, m->a | read8(m, 0x0002));
        fetch(m, 0xA9E4, 2);  write8(m, kf_spawnDelaySet_0076, m->a);
        fetch(m, 0xA9E6, 2);  read8(m, 0x100 + m->sp); m->a = nz(m, pull(m));
        fetch(m, 0xA9E7, 2);  m->a = shift_right(m, m->a, false);
        fetch(m, 0xA9E8, 2);  m->a = shift_right(m, m->a, false);
        fetch(m, 0xA9E9, 2);  m->a = shift_right(m, m->a, false);
        fetch(m, 0xA9EA, 2);  m->a = nz(m, m->a & 0x07);
        fetch(m, 0xA9EC, 2);  write8(m, kf_spawnSides_0077, m->a);
        fetch(m, 0xA9EE, 2);  m->x = nz(m, 0x04);
        fetch(m, 0xA9F0, 2);  m->a = nz(m, read8(m, kf_curDefeatCount_005E));
        fetch(m, 0xA9F2, 2);  if (!(m->p & Zero)) return branch(m, 0xA9F4, 0xA9FB);
        return leave(m, 0xA9F4, Fallthrough);
    }

    case 0xA9F4: {
        fetch(m, 0xA9F4, 2);  m->a = nz(m, read8(m, kf_floor_005F));
        fetch(m, 0xA9F6, 2);  Byte rhs = 0x02; compare(m, m->a, rhs);
        fetch(m, 0xA9F8, 2);  if (m->a >= rhs) return branch(m, 0xA9FA, 0xA9FB);
        return leave(m, 0xA9FA, Fallthrough);
    }

    case 0xA9FA: {
        fetch(m, 0xA9FA, 2);  m->x = nz(m, m->x - 1);
        return leave(m, 0xA9FB, Fallthrough);
    }

    case 0xA9FB: {
        fetch(m, 0xA9FB, 2);  write8(m, kf_spawnLeft_0075, m->x);
        return leave(m, 0xA9FD, Fallthrough);
    }

    case 0xA9FD: {
        fetch(m, 0xA9FD, 2);  read8(m, 0x100 + m->sp); m->pc = pull_pc(m);
        read8(m, m->pc++); return SubReturn;
    }

    case 0xA9FE: {
        // @A9FE Try the preferred edge first, then the opposite edge if the first fails the placement checks.
        fetch(m, 0xA9FE, 2);  m->x = nz(m, read8(m, kf_spawnLeft_0075));
        fetch(m, 0xAA00, 2);  m->x = nz(m, m->x - 1);
        fetch(m, 0xAA01, 2);  write8(m, 0x0004, m->x);
        fetch(m, 0xAA03, 2);  m->a = nz(m, read8(m, kf_spawnSides_0077));
        fetch(m, 0xAA05, 2);  m->y = nz(m, read8(m, kf_scrollActiveTimer_003B));
        fetch(m, 0xAA07, 2);  if (!(m->p & Zero)) return branch(m, 0xAA09, 0xAA0B);
        return leave(m, 0xAA09, Fallthrough);
    }

    case 0xAA09: {
        fetch(m, 0xAA09, 2);  m->a = nz(m, 0x02);
        return leave(m, 0xAA0B, Fallthrough);
    }

    case 0xAA0B: {
        fetch(m, 0xAA0B, 2);  m->a = shift_left(m, m->a, false);
        fetch(m, 0xAA0C, 2);  m->a = shift_left(m, m->a, false);
        fetch(m, 0xAA0D, 2);  m->a = nz(m, m->a | read8(m, 0x0004));
        fetch(m, 0xAA0F, 2);  m->y = nz(m, m->a);
        fetch(m, 0xAA10, 3);  m->a = nz(m, read8(m, indexed(m, kf_SpawnSides_A2D4, m->y, false)));
        fetch(m, 0xAA13, 2);  m->a = nz(m, m->a ^ read8(m, kf_playerAction_0069));
        fetch(m, 0xAA15, 2);  m->a = nz(m, m->a & 0x01);
        fetch(m, 0xAA17, 2);  m->y = nz(m, m->a);
        return leave(m, 0xAA18, Fallthrough);
    }

    case 0xAA18: {
        fetch(m, 0xAA18, 2);  write8(m, 0x0000, m->y);
        fetch(m, 0xAA1A, 2);  m->a = nz(m, m->y);
        fetch(m, 0xAA1B, 2);  m->a = nz(m, m->a ^ 0x01);
        fetch(m, 0xAA1D, 2);  m->y = nz(m, m->a);
        fetch(m, 0xAA1E, 2);  write8(m, 0x0007, m->y);
        fetch(m, 0xAA20, 3);  m->a = nz(m, read8(m, indexed(m, kf_BitMasks_9B5D, m->y, false)));
        fetch(m, 0xAA23, 3);  bit_test(m, read8(m, kf_throwerSides_0380));
        fetch(m, 0xAA26, 2);  if (!(m->p & Zero)) return branch(m, 0xAA28, 0xAA5E);
        return leave(m, 0xAA28, Fallthrough);
    }

    case 0xAA28: {
        fetch(m, 0xAA28, 3);  m->x = nz(m, read8(m, kf_spawnSlot_0387));
        fetch(m, 0xAA2B, 2);  m->a = nz(m, read8(m, zp_index(m, kf_objState_0080, m->x)));
        fetch(m, 0xAA2D, 2);  if (m->p & Zero) return branch(m, 0xAA2F, 0xAA35);
        return leave(m, 0xAA2F, Fallthrough);
    }

    case 0xAA2F: {
        fetch(m, 0xAA2F, 2);  m->a = nz(m, read8(m, zp_index(m, kf_objXHi_009F, m->x)));
        fetch(m, 0xAA31, 2);  Byte rhs = 0x01; compare(m, m->a, rhs);
        fetch(m, 0xAA33, 2);  if (m->a != rhs) return branch(m, 0xAA35, 0xAA5E);
        return leave(m, 0xAA35, Fallthrough);
    }

    case 0xAA35: {
        fetch(m, 0xAA35, 3);  m->y = nz(m, read8(m, kf_floorGoesRight_0372));
        fetch(m, 0xAA38, 2);  m->a = nz(m, read8(m, 0x0000));
        fetch(m, 0xAA3A, 2);  if (m->p & Zero) return branch(m, 0xAA3C, 0xAA4E);
        return leave(m, 0xAA3C, Fallthrough);
    }

    case 0xAA3C: {
        fetch(m, 0xAA3C, 2);  m->a = nz(m, read8(m, kf_scrollPage_0065));
        fetch(m, 0xAA3E, 3);  Byte rhs = read8(m, indexed(m, kf_SpawnRightEndPage_A298, m->y, false)); compare(m, m->a, rhs);
        fetch(m, 0xAA41, 2);  if (m->a < rhs) return branch(m, 0xAA43, 0xAA6D);
        return leave(m, 0xAA43, Fallthrough);
    }

    case 0xAA43: {
        fetch(m, 0xAA43, 2);  if (!(m->p & Zero)) return branch(m, 0xAA45, 0xAA5E);
        return leave(m, 0xAA45, Fallthrough);
    }

    case 0xAA45: {
        fetch(m, 0xAA45, 2);  m->a = nz(m, read8(m, kf_scrollX_0012));
        fetch(m, 0xAA47, 3);  Byte rhs = read8(m, indexed(m, kf_SpawnRightEndX_A29A, m->y, false)); compare(m, m->a, rhs);
        fetch(m, 0xAA4A, 2);  if (m->a < rhs) return branch(m, 0xAA4C, 0xAA6D);
        return leave(m, 0xAA4C, Fallthrough);
    }

    case 0xAA4C: {
        fetch(m, 0xAA4C, 2);  if (m->p & Carry) return branch(m, 0xAA4E, 0xAA5E);
        return leave(m, 0xAA4E, Fallthrough);
    }

    case 0xAA4E: {
        fetch(m, 0xAA4E, 2);  m->a = nz(m, read8(m, kf_scrollPage_0065));
        fetch(m, 0xAA50, 3);  Byte rhs = read8(m, indexed(m, kf_SpawnLeftStartPage_A29C, m->y, false)); compare(m, m->a, rhs);
        fetch(m, 0xAA53, 2);  if (m->a < rhs) return branch(m, 0xAA55, 0xAA5E);
        return leave(m, 0xAA55, Fallthrough);
    }

    case 0xAA55: {
        fetch(m, 0xAA55, 2);  if (!(m->p & Zero)) return branch(m, 0xAA57, 0xAA6D);
        return leave(m, 0xAA57, Fallthrough);
    }

    case 0xAA57: {
        fetch(m, 0xAA57, 2);  m->a = nz(m, read8(m, kf_scrollX_0012));
        fetch(m, 0xAA59, 3);  Byte rhs = read8(m, indexed(m, kf_SpawnLeftStartX_A29E, m->y, false)); compare(m, m->a, rhs);
        fetch(m, 0xAA5C, 2);  if (m->a >= rhs) return branch(m, 0xAA5E, 0xAA6D);
        return leave(m, 0xAA5E, Fallthrough);
    }

    case 0xAA5E: {
        fetch(m, 0xAA5E, 2);  m->a = nz(m, read8(m, 0x0001));
        fetch(m, 0xAA60, 2);  if (!(m->p & Zero)) return branch(m, 0xAA62, 0xAA72);
        return leave(m, 0xAA62, Fallthrough);
    }

    case 0xAA62: {
        fetch(m, 0xAA62, 2);  m->y = nz(m, read8(m, 0x0007));
        fetch(m, 0xAA64, 2);  write8(m, 0x0000, m->y);
        fetch(m, 0xAA66, 2);  m->a = nz(m, 0xFF);
        fetch(m, 0xAA68, 2);  write8(m, 0x0001, m->a);
        fetch(m, 0xAA6A, 3);  return leave(m, 0xAA18, Jump);
    }

    case 0xAA6D: {
        fetch(m, 0xAA6D, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0xAA6F); read8(m, 0xAA6F);
        return leave(m, kf_FindFreeEnemySlot_ACD4, Call); /* resumes at 0xAA70 unless redirected */
    }

    case 0xAA70: {
        fetch(m, 0xAA70, 2);  if (!(m->p & Carry)) return branch(m, 0xAA72, 0xAA73);
        return leave(m, 0xAA72, Fallthrough);
    }

    case 0xAA72: {
        fetch(m, 0xAA72, 2);  read8(m, 0x100 + m->sp); m->pc = pull_pc(m);
        read8(m, m->pc++); return SubReturn;
    }

    case 0xAA73: {
        fetch(m, 0xAA73, 3);  write8(m, kf_spawnSlot_0387, m->x);
        fetch(m, 0xAA76, 3);  { Word at = kf_liveEnemies_037C; Byte old = modify(m, at); write8(m, at, nz(m, old + 1)); }
        fetch(m, 0xAA79, 2);  m->a = nz(m, read8(m, kf_spawnStep_0074));
        fetch(m, 0xAA7B, 2);  m->p &= ~Carry;
        fetch(m, 0xAA7C, 2);  m->a = add_carry(m, read8(m, 0x0000));
        fetch(m, 0xAA7E, 2);  Byte rhs = 0x4A; compare(m, m->a, rhs);
        fetch(m, 0xAA80, 2);  if (m->a < rhs) return branch(m, 0xAA82, 0xAA84);
        return leave(m, 0xAA82, Fallthrough);
    }

    case 0xAA82: {
        fetch(m, 0xAA82, 2);  m->a = nz(m, 0x4A);
        return leave(m, 0xAA84, Fallthrough);
    }

    case 0xAA84: {
        fetch(m, 0xAA84, 2);  m->y = nz(m, m->a);
        fetch(m, 0xAA85, 2);  m->a = nz(m, read8(m, indexed(m, pointer(m, 0x0005), m->y, false)));
        fetch(m, 0xAA87, 2);  m->a = nz(m, m->a & 0xC0);
        fetch(m, 0xAA89, 2);  if (m->p & Zero) return branch(m, 0xAA8B, 0xAA97);
        return leave(m, 0xAA8B, Fallthrough);
    }

    case 0xAA8B: {
        fetch(m, 0xAA8B, 2);  m->y = nz(m, 0x01);
        fetch(m, 0xAA8D, 2);  m->a = nz(m, m->a & 0x80);
        fetch(m, 0xAA8F, 2);  if (m->p & Zero) return branch(m, 0xAA91, 0xAA96);
        return leave(m, 0xAA91, Fallthrough);
    }

    case 0xAA91: {
        fetch(m, 0xAA91, 2);  m->a = nz(m, read8(m, zp_index(m, kf_rngState_0018, m->x)));
        fetch(m, 0xAA93, 2);  m->a = nz(m, m->a & 0x01);
        fetch(m, 0xAA95, 2);  m->y = nz(m, m->a);
        return leave(m, 0xAA96, Fallthrough);
    }

    case 0xAA96: {
        fetch(m, 0xAA96, 2);  m->a = nz(m, m->y);
        return leave(m, 0xAA97, Fallthrough);
    }

    case 0xAA97: {
        fetch(m, 0xAA97, 2);  write8(m, zp_index(m, kf_objType_0087, m->x), m->a);
        fetch(m, 0xAA99, 2);  m->a = nz(m, read8(m, 0x0007));
        fetch(m, 0xAA9B, 2);  write8(m, zp_index(m, kf_objFacing_00C0, m->x), m->a);
        fetch(m, 0xAA9D, 2);  m->y = nz(m, m->a);
        fetch(m, 0xAA9E, 2);  m->a = shift_left(m, m->a, false);
        fetch(m, 0xAA9F, 2);  m->a = nz(m, m->a | 0x01);
        fetch(m, 0xAAA1, 2);  write8(m, zp_index(m, kf_objState_0080, m->x), m->a);
        fetch(m, 0xAAA3, 2);  m->a = nz(m, 0x87);
        fetch(m, 0xAAA5, 2);  write8(m, zp_index(m, kf_objY_00B0, m->x), m->a);
        fetch(m, 0xAAA7, 2);  m->a = nz(m, read8(m, kf_scrollPage_0065));
        fetch(m, 0xAAA9, 2);  Byte rhs = 0x01; compare(m, m->y, rhs);
        fetch(m, 0xAAAB, 2);  if (m->y == rhs) return branch(m, 0xAAAD, 0xAAB0);
        return leave(m, 0xAAAD, Fallthrough);
    }

    case 0xAAAD: {
        fetch(m, 0xAAAD, 2);  m->p &= ~Carry;
        fetch(m, 0xAAAE, 2);  m->a = add_carry(m, 0x02);
        return leave(m, 0xAAB0, Fallthrough);
    }

    case 0xAAB0: {
        fetch(m, 0xAAB0, 2);  write8(m, zp_index(m, kf_objWorldXHi_00DF, m->x), m->a);
        fetch(m, 0xAAB2, 2);  m->a = nz(m, read8(m, kf_scrollX_0012));
        fetch(m, 0xAAB4, 2);  m->p |= Carry;
        fetch(m, 0xAAB5, 3);  m->a = add_carry(m, (Byte)~read8(m, indexed(m, kf_SpawnOffsetX_A296, m->y, false)));
        fetch(m, 0xAAB8, 2);  write8(m, zp_index(m, kf_objWorldX_00CE, m->x), m->a);
        fetch(m, 0xAABA, 2);  if (m->p & Carry) return branch(m, 0xAABC, 0xAABE);
        return leave(m, 0xAABC, Fallthrough);
    }

    case 0xAABC: {
        fetch(m, 0xAABC, 2);  { Word at = zp_index(m, kf_objWorldXHi_00DF, m->x); Byte old = modify(m, at); write8(m, at, nz(m, old - 1)); }
        return leave(m, 0xAABE, Fallthrough);
    }

    case 0xAABE: {
        fetch(m, 0xAABE, 2);  m->a = nz(m, 0x38);
        fetch(m, 0xAAC0, 2);  m->y = nz(m, read8(m, kf_scrollActiveTimer_003B));
        fetch(m, 0xAAC2, 2);  if (m->p & Zero) return branch(m, 0xAAC4, 0xAACC);
        return leave(m, 0xAAC4, Fallthrough);
    }

    case 0xAAC4: {
        fetch(m, 0xAAC4, 2);  m->a = nz(m, read8(m, kf_spawnDelaySet_0076));
        fetch(m, 0xAAC6, 2);  m->a = nz(m, m->a | read8(m, 0x0004));
        fetch(m, 0xAAC8, 2);  m->y = nz(m, m->a);
        fetch(m, 0xAAC9, 3);  m->a = nz(m, read8(m, indexed(m, kf_SpawnDelays_A2B4, m->y, false)));
        return leave(m, 0xAACC, Fallthrough);
    }

    case 0xAACC: {
        fetch(m, 0xAACC, 2);  write8(m, kf_spawnGapTimer_0033, m->a);
        fetch(m, 0xAACE, 2);  { Word at = kf_spawnLeft_0075; Byte old = modify(m, at); write8(m, at, nz(m, old - 1)); }
        fetch(m, 0xAAD0, 2);  if (!(m->p & Zero)) return branch(m, 0xAAD2, 0xAAE9);
        return leave(m, 0xAAD2, Fallthrough);
    }

    case 0xAAD2: {
        fetch(m, 0xAAD2, 2);  m->a = nz(m, read8(m, kf_floor_005F));
        fetch(m, 0xAAD4, 2);  m->a = shift_left(m, m->a, false);
        fetch(m, 0xAAD5, 2);  m->a = shift_left(m, m->a, false);
        fetch(m, 0xAAD6, 2);  write8(m, 0x0003, m->a);
        fetch(m, 0xAAD8, 2);  m->a = nz(m, read8(m, kf_difficulty_00BE));
        fetch(m, 0xAADA, 2);  m->a = nz(m, m->a | read8(m, 0x0003));
        fetch(m, 0xAADC, 2);  m->y = nz(m, m->a);
        fetch(m, 0xAADD, 3);  m->a = nz(m, read8(m, indexed(m, kf_GroupDelays_A2A0, m->y, false)));
        fetch(m, 0xAAE0, 2);  m->x = nz(m, read8(m, kf_hardRules_006B));
        fetch(m, 0xAAE2, 2);  if (!(m->p & Zero)) return branch(m, 0xAAE4, 0xAAE7);
        return leave(m, 0xAAE4, Fallthrough);
    }

    case 0xAAE4: {
        fetch(m, 0xAAE4, 2);  m->p &= ~Carry;
        fetch(m, 0xAAE5, 2);  m->a = add_carry(m, 0x30);
        return leave(m, 0xAAE7, Fallthrough);
    }

    case 0xAAE7: {
        fetch(m, 0xAAE7, 2);  write8(m, kf_groupWait_004A, m->a);
        return leave(m, 0xAAE9, Fallthrough);
    }

    case 0xAAE9: {
        fetch(m, 0xAAE9, 2);  m->x = nz(m, read8(m, 0x0007));
        fetch(m, 0xAAEB, 2);  m->a = nz(m, read8(m, kf_floor_005F));
        fetch(m, 0xAAED, 2);  Byte rhs = 0x04; compare(m, m->a, rhs);
        fetch(m, 0xAAEF, 2);  if (m->a != rhs) return branch(m, 0xAAF1, 0xAAF7);
        return leave(m, 0xAAF1, Fallthrough);
    }

    case 0xAAF1: {
        fetch(m, 0xAAF1, 2);  m->a = nz(m, read8(m, kf_scrollPage_0065));
        fetch(m, 0xAAF3, 2);  Byte rhs = 0x02; compare(m, m->a, rhs);
        fetch(m, 0xAAF5, 2);  if (m->a < rhs) return branch(m, 0xAAF7, kf_BossSpawnsDone_AB1F);
        return leave(m, 0xAAF7, Fallthrough);
    }

    case 0xAAF7: {
        fetch(m, 0xAAF7, 2);  m->a = nz(m, 0x02);
        fetch(m, 0xAAF9, 3);  { Word at = indexed(m, kf_throwerTimer_037E, m->x, true); Byte old = modify(m, at); write8(m, at, nz(m, old - 1)); }
        fetch(m, 0xAAFC, 2);  if (m->p & Zero) return branch(m, 0xAAFE, kf_MarkSpawnBit_AB20);
        return leave(m, 0xAAFE, Fallthrough);
    }

    case 0xAAFE: {
        fetch(m, 0xAAFE, 3);  m->x = nz(m, read8(m, kf_spawnSlot_0387));
        fetch(m, 0xAB01, 2);  m->a = nz(m, read8(m, zp_index(m, kf_objType_0087, m->x)));
        fetch(m, 0xAB03, 2);  if (m->p & Zero) return branch(m, 0xAB05, kf_BossSpawnsDone_AB1F);
        return leave(m, 0xAB05, Fallthrough);
    }

    case 0xAB05: {
        fetch(m, 0xAB05, 2);  m->a = nz(m, read8(m, kf_difficulty_00BE));
        fetch(m, 0xAB07, 2);  m->a = shift_left(m, m->a, false);
        fetch(m, 0xAB08, 2);  m->a = shift_left(m, m->a, false);
        fetch(m, 0xAB09, 2);  write8(m, 0x0000, m->a);
        fetch(m, 0xAB0B, 2);  m->y = nz(m, read8(m, kf_floor_005F));
        fetch(m, 0xAB0D, 2);  m->y = nz(m, m->y - 1);
        fetch(m, 0xAB0E, 2);  m->a = nz(m, m->y);
        fetch(m, 0xAB0F, 2);  m->a = nz(m, m->a | read8(m, 0x0000));
        fetch(m, 0xAB11, 2);  if (m->p & Zero) return branch(m, 0xAB13, kf_BossSpawnsDone_AB1F);
        return leave(m, 0xAB13, Fallthrough);
    }

    case 0xAB13: {
        fetch(m, 0xAB13, 2);  m->y = nz(m, m->a);
        fetch(m, 0xAB14, 2);  m->a = nz(m, read8(m, zp_index(m, kf_rngState_0018, m->x)));
        fetch(m, 0xAB16, 3);  Byte rhs = read8(m, indexed(m, kf_EnemyAltChance_A170, m->y, false)); compare(m, m->a, rhs);
        fetch(m, 0xAB19, 2);  if (m->a < rhs) return branch(m, 0xAB1B, kf_BossSpawnsDone_AB1F);
        return leave(m, 0xAB1B, Fallthrough);
    }

    case 0xAB1B: {
        fetch(m, 0xAB1B, 2);  m->a = nz(m, 0x11);
        fetch(m, 0xAB1D, 2);  write8(m, zp_index(m, kf_objState_0080, m->x), m->a);
        return leave(m, kf_BossSpawnsDone_AB1F, Fallthrough);
    }

    case kf_BossSpawnsDone_AB1F: {
        // @AB1F Floor 2 also exits here when its drop timer is running or all four ordinary slots are busy.
        fetch(m, 0xAB1F, 2);  read8(m, 0x100 + m->sp); m->pc = pull_pc(m);
        read8(m, m->pc++); return SubReturn;
    }

    case kf_MarkSpawnBit_AB20: {
        // @AB20 Reserve this side for a knife thrower, reload its arrival counter and change the new fighter to kind 2.
        fetch(m, 0xAB20, 2);  m->y = nz(m, read8(m, 0x0007));
        fetch(m, 0xAB22, 3);  m->a = nz(m, read8(m, indexed(m, kf_BitMasks_9B5D, m->y, false)));
        fetch(m, 0xAB25, 3);  m->a = nz(m, m->a | read8(m, kf_throwerSides_0380));
        fetch(m, 0xAB28, 3);  write8(m, kf_throwerSides_0380, m->a);
        fetch(m, 0xAB2B, 3);  m->a = nz(m, read8(m, kf_throwerDelay_03AA));
        fetch(m, 0xAB2E, 3);  write8(m, indexed(m, kf_throwerTimer_037E, m->y, true), m->a);
        fetch(m, 0xAB31, 3);  m->x = nz(m, read8(m, kf_spawnSlot_0387));
        fetch(m, 0xAB34, 2);  m->a = nz(m, 0x02);
        fetch(m, 0xAB36, 2);  write8(m, zp_index(m, kf_objType_0087, m->x), m->a);
        fetch(m, 0xAB38, 2);  m->a = shift_right(m, m->a, false);
        fetch(m, 0xAB39, 3);  write8(m, indexed(m, kf_objHealth_04A0, m->x, true), m->a);
        fetch(m, 0xAB3C, 3);  return leave(m, kf_SetKnifeThrowParams_BDC4, Jump);
    }

    case kf_Floor2Events_AB3F: {
        // @AB3F At scroll page 3 or later, switch future calls to normal events but still check for a drop this time.
        fetch(m, 0xAB3F, 2);  m->a = nz(m, read8(m, kf_scrollPage_0065));
        fetch(m, 0xAB41, 2);  Byte rhs = 0x03; compare(m, m->a, rhs);
        fetch(m, 0xAB43, 2);  if (m->a < rhs) return branch(m, 0xAB45, 0xAB48);
        return leave(m, 0xAB45, Fallthrough);
    }

    case 0xAB45: {
        fetch(m, 0xAB45, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0xAB47); read8(m, 0xAB47);
        return leave(m, kf_SetNormalFloorEvents_860E, Call); /* resumes at 0xAB48 unless redirected */
    }

    case 0xAB48: {
        fetch(m, 0xAB48, 2);  m->a = nz(m, read8(m, kf_floor2DropTimer_003D));
        fetch(m, 0xAB4A, 2);  if (!(m->p & Zero)) return branch(m, 0xAB4C, kf_BossSpawnsDone_AB1F);
        return leave(m, 0xAB4C, Fallthrough);
    }

    case 0xAB4C: {
        fetch(m, 0xAB4C, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0xAB4E); read8(m, 0xAB4E);
        return leave(m, kf_FindFreeEnemySlot_ACD4, Call); /* resumes at 0xAB4F unless redirected */
    }

    case 0xAB4F: {
        fetch(m, 0xAB4F, 2);  if (m->p & Carry) return branch(m, 0xAB51, kf_BossSpawnsDone_AB1F);
        return leave(m, 0xAB51, Fallthrough);
    }

    case 0xAB51: {
        fetch(m, 0xAB51, 2);  m->y = nz(m, read8(m, kf_floor2ObjCount_0078));
        fetch(m, 0xAB53, 2);  Byte rhs = 0x05; compare(m, m->y, rhs);
        fetch(m, 0xAB55, 2);  if (m->y >= rhs) return branch(m, 0xAB57, 0xAB5D);
        return leave(m, 0xAB57, Fallthrough);
    }

    case 0xAB57: {
        fetch(m, 0xAB57, 2);  m->a = nz(m, read8(m, kf_frameCounter_0049));
        fetch(m, 0xAB59, 2);  Byte rhs = 0xF8; compare(m, m->a, rhs);
        fetch(m, 0xAB5B, 2);  if (m->a < rhs) return branch(m, 0xAB5D, 0xAB65);
        return leave(m, 0xAB5D, Fallthrough);
    }

    case 0xAB5D: {
        fetch(m, 0xAB5D, 2);  m->a = nz(m, read8(m, zp_index(m, kf_rngState_0018, m->x)));
        fetch(m, 0xAB5F, 2);  m->a = nz(m, m->a & 0x0F);
        fetch(m, 0xAB61, 2);  m->p &= ~Carry;
        fetch(m, 0xAB62, 2);  m->a = add_carry(m, 0x05);
        fetch(m, 0xAB64, 2);  m->y = nz(m, m->a);
        return leave(m, 0xAB65, Fallthrough);
    }

    case 0xAB65: {
        fetch(m, 0xAB65, 2);  { Word at = kf_floor2ObjCount_0078; Byte old = modify(m, at); write8(m, at, nz(m, old + 1)); }
        fetch(m, 0xAB67, 3);  m->a = nz(m, read8(m, indexed(m, kf_Floor2ObjTypes_A184, m->y, false)));
        fetch(m, 0xAB6A, 2);  Byte rhs = 0x0D; compare(m, m->a, rhs);
        fetch(m, 0xAB6C, 2);  if (m->a != rhs) return branch(m, 0xAB6E, 0xAB90);
        return leave(m, 0xAB6E, Fallthrough);
    }

    case 0xAB6E: {
        fetch(m, 0xAB6E, 2);  write8(m, 0x0000, m->a);
        fetch(m, 0xAB70, 2);  m->a = nz(m, m->x);
        fetch(m, 0xAB71, 2);  push(m, m->a);
        fetch(m, 0xAB72, 2);  m->x = nz(m, 0x03);
        fetch(m, 0xAB74, 2);  m->y = nz(m, 0x00);
        return leave(m, 0xAB76, Fallthrough);
    }

    case 0xAB76: {
        fetch(m, 0xAB76, 2);  m->a = nz(m, read8(m, zp_index(m, kf_objType_0087, m->x)));
        fetch(m, 0xAB78, 2);  Byte rhs = 0x0D; compare(m, m->a, rhs);
        fetch(m, 0xAB7A, 2);  if (m->a == rhs) return branch(m, 0xAB7C, 0xAB80);
        return leave(m, 0xAB7C, Fallthrough);
    }

    case 0xAB7C: {
        fetch(m, 0xAB7C, 2);  Byte rhs = 0x0E; compare(m, m->a, rhs);
        fetch(m, 0xAB7E, 2);  if (m->a != rhs) return branch(m, 0xAB80, 0xAB81);
        return leave(m, 0xAB80, Fallthrough);
    }

    case 0xAB80: {
        fetch(m, 0xAB80, 2);  m->y = nz(m, m->y + 1);
        return leave(m, 0xAB81, Fallthrough);
    }

    case 0xAB81: {
        fetch(m, 0xAB81, 2);  m->x = nz(m, m->x - 1);
        fetch(m, 0xAB82, 2);  if (!(m->p & Negative)) return branch(m, 0xAB84, 0xAB76);
        return leave(m, 0xAB84, Fallthrough);
    }

    case 0xAB84: {
        fetch(m, 0xAB84, 2);  Byte rhs = 0x02; compare(m, m->y, rhs);
        fetch(m, 0xAB86, 2);  if (m->y < rhs) return branch(m, 0xAB88, 0xAB8C);
        return leave(m, 0xAB88, Fallthrough);
    }

    case 0xAB88: {
        fetch(m, 0xAB88, 2);  m->a = nz(m, 0x0F);
        fetch(m, 0xAB8A, 2);  write8(m, 0x0000, m->a);
        return leave(m, 0xAB8C, Fallthrough);
    }

    case 0xAB8C: {
        fetch(m, 0xAB8C, 2);  read8(m, 0x100 + m->sp); m->a = nz(m, pull(m));
        fetch(m, 0xAB8D, 2);  m->x = nz(m, m->a);
        fetch(m, 0xAB8E, 2);  m->a = nz(m, read8(m, 0x0000));
        return leave(m, 0xAB90, Fallthrough);
    }

    case 0xAB90: {
        fetch(m, 0xAB90, 2);  write8(m, zp_index(m, kf_objType_0087, m->x), m->a);
        fetch(m, 0xAB92, 2);  m->a = nz(m, read8(m, zp_index(m, 0x0019, m->x)));
        fetch(m, 0xAB94, 2);  m->a = nz(m, m->a & 0x0F);
        fetch(m, 0xAB96, 2);  m->y = nz(m, m->a);
        fetch(m, 0xAB97, 2);  m->a = nz(m, read8(m, 0x00E5));
        fetch(m, 0xAB99, 2);  write8(m, zp_index(m, kf_objWorldXHi_00DF, m->x), m->a);
        fetch(m, 0xAB9B, 2);  m->a = nz(m, read8(m, kf_playerWalk_0067));
        fetch(m, 0xAB9D, 2);  if (m->p & Zero) return branch(m, 0xAB9F, 0xABB6);
        return leave(m, 0xAB9F, Fallthrough);
    }

    case 0xAB9F: {
        fetch(m, 0xAB9F, 3);  m->a = nz(m, read8(m, indexed(m, kf_Floor2DropXWalk_A1A9, m->y, false)));
        fetch(m, 0xABA2, 2);  write8(m, 0x0000, m->a);
        fetch(m, 0xABA4, 2);  m->a = nz(m, read8(m, kf_playerAction_0069));
        fetch(m, 0xABA6, 2);  m->a = nz(m, m->a & 0x01);
        fetch(m, 0xABA8, 2);  if (!(m->p & Zero)) return branch(m, 0xABAA, 0xABCE);
        return leave(m, 0xABAA, Fallthrough);
    }

    case 0xABAA: {
        fetch(m, 0xABAA, 2);  m->a = nz(m, read8(m, 0x00D4));
        fetch(m, 0xABAC, 2);  m->p |= Carry;
        fetch(m, 0xABAD, 2);  m->a = add_carry(m, (Byte)~read8(m, 0x0000));
        fetch(m, 0xABAF, 2);  if (m->p & Carry) return branch(m, 0xABB1, 0xABD7);
        return leave(m, 0xABB1, Fallthrough);
    }

    case 0xABB1: {
        fetch(m, 0xABB1, 2);  { Word at = zp_index(m, kf_objWorldXHi_00DF, m->x); Byte old = modify(m, at); write8(m, at, nz(m, old - 1)); }
        fetch(m, 0xABB3, 3);  return leave(m, 0xABD7, Jump);
    }

    case 0xABB6: {
        fetch(m, 0xABB6, 2);  m->a = nz(m, m->y);
        fetch(m, 0xABB7, 2);  m->a = nz(m, m->a & 0x07);
        fetch(m, 0xABB9, 2);  m->y = nz(m, m->a);
        fetch(m, 0xABBA, 3);  m->a = nz(m, read8(m, indexed(m, kf_Floor2DropXRight_A199, m->y, false)));
        fetch(m, 0xABBD, 2);  write8(m, 0x0000, m->a);
        fetch(m, 0xABBF, 2);  m->a = nz(m, read8(m, kf_playerAction_0069));
        fetch(m, 0xABC1, 2);  m->a = nz(m, m->a & 0x01);
        fetch(m, 0xABC3, 2);  if (!(m->p & Zero)) return branch(m, 0xABC5, 0xABCA);
        return leave(m, 0xABC5, Fallthrough);
    }

    case 0xABC5: {
        fetch(m, 0xABC5, 3);  m->a = nz(m, read8(m, indexed(m, kf_Floor2DropXLeft_A1A1, m->y, false)));
        fetch(m, 0xABC8, 2);  write8(m, 0x0000, m->a);
        return leave(m, 0xABCA, Fallthrough);
    }

    case 0xABCA: {
        fetch(m, 0xABCA, 2);  Byte rhs = 0x04; compare(m, m->y, rhs);
        fetch(m, 0xABCC, 2);  if (m->y >= rhs) return branch(m, 0xABCE, 0xABAA);
        return leave(m, 0xABCE, Fallthrough);
    }

    case 0xABCE: {
        fetch(m, 0xABCE, 2);  m->a = nz(m, read8(m, 0x00D4));
        fetch(m, 0xABD0, 2);  m->p &= ~Carry;
        fetch(m, 0xABD1, 2);  m->a = add_carry(m, read8(m, 0x0000));
        fetch(m, 0xABD3, 2);  if (!(m->p & Carry)) return branch(m, 0xABD5, 0xABD7);
        return leave(m, 0xABD5, Fallthrough);
    }

    case 0xABD5: {
        fetch(m, 0xABD5, 2);  { Word at = zp_index(m, kf_objWorldXHi_00DF, m->x); Byte old = modify(m, at); write8(m, at, nz(m, old + 1)); }
        return leave(m, 0xABD7, Fallthrough);
    }

    case 0xABD7: {
        fetch(m, 0xABD7, 2);  m->a = nz(m, m->a & 0xF8);
        fetch(m, 0xABD9, 2);  m->a = nz(m, m->a | 0x08);
        fetch(m, 0xABDB, 2);  write8(m, zp_index(m, kf_objWorldX_00CE, m->x), m->a);
        fetch(m, 0xABDD, 2);  m->a = nz(m, m->a & 0xF0);
        fetch(m, 0xABDF, 2);  write8(m, 0x0001, m->a);
        fetch(m, 0xABE1, 2);  m->a = nz(m, read8(m, zp_index(m, kf_objWorldXHi_00DF, m->x)));
        fetch(m, 0xABE3, 2);  if (m->p & Negative) return branch(m, 0xABE5, 0xABFD);
        return leave(m, 0xABE5, Fallthrough);
    }

    case 0xABE5: {
        fetch(m, 0xABE5, 2);  write8(m, 0x0000, m->x);
        fetch(m, 0xABE7, 2);  m->y = nz(m, 0x03);
        return leave(m, 0xABE9, Fallthrough);
    }

    case 0xABE9: {
        fetch(m, 0xABE9, 2);  Byte rhs = read8(m, 0x0000); compare(m, m->y, rhs);
        fetch(m, 0xABEB, 2);  if (m->y == rhs) return branch(m, 0xABED, 0xAC02);
        return leave(m, 0xABED, Fallthrough);
    }

    case 0xABED: {
        fetch(m, 0xABED, 3);  m->a = nz(m, read8(m, indexed(m, kf_objWorldXHi_00DF, m->y, false)));
        fetch(m, 0xABF0, 2);  Byte rhs = read8(m, zp_index(m, kf_objWorldXHi_00DF, m->x)); compare(m, m->a, rhs);
        fetch(m, 0xABF2, 2);  if (m->a != rhs) return branch(m, 0xABF4, 0xAC02);
        return leave(m, 0xABF4, Fallthrough);
    }

    case 0xABF4: {
        fetch(m, 0xABF4, 3);  m->a = nz(m, read8(m, indexed(m, kf_objWorldX_00CE, m->y, false)));
        fetch(m, 0xABF7, 2);  m->a = nz(m, m->a & 0xF0);
        fetch(m, 0xABF9, 2);  Byte rhs = read8(m, 0x0001); compare(m, m->a, rhs);
        fetch(m, 0xABFB, 2);  if (m->a != rhs) return branch(m, 0xABFD, 0xAC02);
        return leave(m, 0xABFD, Fallthrough);
    }

    case 0xABFD: {
        fetch(m, 0xABFD, 2);  m->a = nz(m, 0xFF);
        fetch(m, 0xABFF, 2);  write8(m, zp_index(m, kf_objWorldXHi_00DF, m->x), m->a);
        fetch(m, 0xAC01, 2);  read8(m, 0x100 + m->sp); m->pc = pull_pc(m);
        read8(m, m->pc++); return SubReturn;
    }

    case 0xAC02: {
        fetch(m, 0xAC02, 2);  m->y = nz(m, m->y - 1);
        fetch(m, 0xAC03, 2);  if (!(m->p & Negative)) return branch(m, 0xAC05, 0xABE9);
        return leave(m, 0xAC05, Fallthrough);
    }

    case 0xAC05: {
        fetch(m, 0xAC05, 2);  m->a = nz(m, 0x01);
        fetch(m, 0xAC07, 2);  write8(m, zp_index(m, kf_objState_0080, m->x), m->a);
        fetch(m, 0xAC09, 2);  m->a = shift_right(m, m->a, false);
        fetch(m, 0xAC0A, 3);  write8(m, indexed(m, kf_objSubStep_0478, m->x, true), m->a);
        fetch(m, 0xAC0D, 2);  m->a = nz(m, 0x38);
        fetch(m, 0xAC0F, 2);  write8(m, zp_index(m, kf_objY_00B0, m->x), m->a);
        fetch(m, 0xAC11, 2);  m->a = nz(m, read8(m, kf_difficulty_00BE));
        fetch(m, 0xAC13, 2);  write8(m, 0x0000, m->a);
        fetch(m, 0xAC15, 2);  m->a = nz(m, read8(m, zp_index(m, 0x0019, m->x)));
        fetch(m, 0xAC17, 2);  m->a = nz(m, m->a & 0x03);
        fetch(m, 0xAC19, 2);  m->y = nz(m, m->a);
        fetch(m, 0xAC1A, 3);  m->a = nz(m, read8(m, indexed(m, kf_Floor2ObjDelay_A180, m->y, false)));
        fetch(m, 0xAC1D, 2);  m->p |= Carry;
        fetch(m, 0xAC1E, 2);  m->a = add_carry(m, (Byte)~read8(m, 0x0000));
        fetch(m, 0xAC20, 2);  m->x = nz(m, read8(m, kf_gameB_0053));
        fetch(m, 0xAC22, 2);  if (!(m->p & Zero)) return branch(m, 0xAC24, 0xAC27);
        return leave(m, 0xAC24, Fallthrough);
    }

    case 0xAC24: {
        fetch(m, 0xAC24, 2);  m->p &= ~Carry;
        fetch(m, 0xAC25, 2);  m->a = add_carry(m, 0x03);
        return leave(m, 0xAC27, Fallthrough);
    }

    case 0xAC27: {
        fetch(m, 0xAC27, 2);  write8(m, kf_floor2DropTimer_003D, m->a);
        return leave(m, kf_PlayerObjHandler_AC29, Fallthrough);
    }

    case kf_PlayerObjHandler_AC29: {
        // @AC29 The kind 9 vector points to this bare return. Floor 2 drops and paused floor 4 events also exit here.
        fetch(m, 0xAC29, 2);  read8(m, 0x100 + m->sp); m->pc = pull_pc(m);
        read8(m, m->pc++); return SubReturn;
    }

    case kf_Floor4Events_AC2A: {
        // @AC2A Check four flyer sources with separate delays. At world X of 1,024 px or more, restore normal events.
        fetch(m, 0xAC2A, 2);  m->a = nz(m, read8(m, 0x00E5));
        fetch(m, 0xAC2C, 2);  Byte rhs = 0x04; compare(m, m->a, rhs);
        fetch(m, 0xAC2E, 2);  if (m->a < rhs) return branch(m, 0xAC30, 0xAC38);
        return leave(m, 0xAC30, Fallthrough);
    }

    case 0xAC30: {
        fetch(m, 0xAC30, 2);  m->a = nz(m, 0x00);
        fetch(m, 0xAC32, 3);  write8(m, kf_floor4EventsOn_03CF, m->a);
        fetch(m, 0xAC35, 3);  return leave(m, kf_SetNormalFloorEvents_860E, Jump);
    }

    case 0xAC38: {
        fetch(m, 0xAC38, 2);  m->x = nz(m, 0x03);
        fetch(m, 0xAC3A, 3);  write8(m, kf_floor4EventsOn_03CF, m->x);
        return leave(m, 0xAC3D, Fallthrough);
    }

    case 0xAC3D: {
        fetch(m, 0xAC3D, 2);  write8(m, 0x0005, m->x);
        fetch(m, 0xAC3F, 3);  m->a = nz(m, read8(m, kf_paused_0366));
        fetch(m, 0xAC42, 3);  m->a = nz(m, m->a | read8(m, kf_pauseDelay_0367));
        fetch(m, 0xAC45, 2);  if (!(m->p & Zero)) return branch(m, 0xAC47, kf_PlayerObjHandler_AC29);
        return leave(m, 0xAC47, Fallthrough);
    }

    case 0xAC47: {
        fetch(m, 0xAC47, 3);  m->a = nz(m, read8(m, indexed(m, kf_flyerPointWait_0440, m->x, false)));
        fetch(m, 0xAC4A, 2);  if (m->p & Zero) return branch(m, 0xAC4C, 0xAC52);
        return leave(m, 0xAC4C, Fallthrough);
    }

    case 0xAC4C: {
        fetch(m, 0xAC4C, 3);  { Word at = indexed(m, kf_flyerPointWait_0440, m->x, true); Byte old = modify(m, at); write8(m, at, nz(m, old - 1)); }
        fetch(m, 0xAC4F, 3);  return leave(m, 0xACB0, Jump);
    }

    case 0xAC52: {
        fetch(m, 0xAC52, 2);  m->y = nz(m, read8(m, zp_index(m, 0x00A6, m->x)));
        fetch(m, 0xAC54, 2);  m->y = nz(m, m->y - 1);
        fetch(m, 0xAC55, 2);  if (!(m->p & Zero)) return branch(m, 0xAC57, 0xACB0);
        return leave(m, 0xAC57, Fallthrough);
    }

    case 0xAC57: {
        fetch(m, 0xAC57, 2);  m->a = nz(m, read8(m, zp_index(m, 0x0095, m->x)));
        fetch(m, 0xAC59, 2);  Byte rhs = 0x08; compare(m, m->a, rhs);
        fetch(m, 0xAC5B, 2);  if (m->a < rhs) return branch(m, 0xAC5D, 0xACB0);
        return leave(m, 0xAC5D, Fallthrough);
    }

    case 0xAC5D: {
        fetch(m, 0xAC5D, 2);  Byte rhs = 0xF8; compare(m, m->a, rhs);
        fetch(m, 0xAC5F, 2);  if (m->a >= rhs) return branch(m, 0xAC61, 0xACB0);
        return leave(m, 0xAC61, Fallthrough);
    }

    case 0xAC61: {
        fetch(m, 0xAC61, 2);  m->x = nz(m, 0x04);
        fetch(m, 0xAC63, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0xAC65); read8(m, 0xAC65);
        return leave(m, kf_FindFreeSlotDown_ACD6, Call); /* resumes at 0xAC66 unless redirected */
    }

    case 0xAC66: {
        fetch(m, 0xAC66, 2);  if (m->p & Carry) return branch(m, 0xAC68, 0xACB8);
        return leave(m, 0xAC68, Fallthrough);
    }

    case 0xAC68: {
        fetch(m, 0xAC68, 2);  m->a = nz(m, 0x50);
        fetch(m, 0xAC6A, 2);  m->y = nz(m, read8(m, kf_gameB_0053));
        fetch(m, 0xAC6C, 2);  if (!(m->p & Zero)) return branch(m, 0xAC6E, 0xAC70);
        return leave(m, 0xAC6E, Fallthrough);
    }

    case 0xAC6E: {
        fetch(m, 0xAC6E, 2);  m->a = nz(m, 0x68);
        return leave(m, 0xAC70, Fallthrough);
    }

    case 0xAC70: {
        fetch(m, 0xAC70, 2);  m->y = nz(m, read8(m, 0x0005));
        fetch(m, 0xAC72, 3);  write8(m, indexed(m, kf_flyerPointWait_0440, m->y, true), m->a);
        fetch(m, 0xAC75, 3);  m->a = nz(m, read8(m, indexed(m, kf_flyerPointY_0450, m->y, false)));
        fetch(m, 0xAC78, 2);  m->p &= ~Carry;
        fetch(m, 0xAC79, 2);  m->a = add_carry(m, 0x04);
        fetch(m, 0xAC7B, 2);  write8(m, zp_index(m, kf_objY_00B0, m->x), m->a);
        fetch(m, 0xAC7D, 3);  m->a = nz(m, read8(m, indexed(m, 0x00D5, m->y, false)));
        fetch(m, 0xAC80, 2);  write8(m, zp_index(m, kf_objWorldX_00CE, m->x), m->a);
        fetch(m, 0xAC82, 3);  m->a = nz(m, read8(m, indexed(m, 0x00E6, m->y, false)));
        fetch(m, 0xAC85, 2);  write8(m, zp_index(m, kf_objWorldXHi_00DF, m->x), m->a);
        fetch(m, 0xAC87, 2);  m->a = nz(m, read8(m, zp_index(m, kf_rngState_0018, m->x)));
        fetch(m, 0xAC89, 2);  m->a = nz(m, m->a & 0x01);
        fetch(m, 0xAC8B, 2);  m->p &= ~Carry;
        fetch(m, 0xAC8C, 2);  m->a = add_carry(m, read8(m, kf_curDefeatCount_005E));
        fetch(m, 0xAC8E, 2);  Byte rhs = 0x06; compare(m, m->a, rhs);
        fetch(m, 0xAC90, 2);  if (m->a < rhs) return branch(m, 0xAC92, 0xAC94);
        return leave(m, 0xAC92, Fallthrough);
    }

    case 0xAC92: {
        fetch(m, 0xAC92, 2);  m->a = nz(m, 0x06);
        return leave(m, 0xAC94, Fallthrough);
    }

    case 0xAC94: {
        fetch(m, 0xAC94, 3);  write8(m, indexed(m, kf_flyerPattern_0454, m->x, true), m->a);
        fetch(m, 0xAC97, 2);  m->a = nz(m, 0x03);
        fetch(m, 0xAC99, 2);  write8(m, zp_index(m, kf_objState_0080, m->x), m->a);
        fetch(m, 0xAC9B, 2);  m->a = nz(m, 0x0A);
        fetch(m, 0xAC9D, 2);  write8(m, zp_index(m, kf_objType_0087, m->x), m->a);
        fetch(m, 0xAC9F, 2);  m->a = nz(m, 0x00);
        fetch(m, 0xACA1, 3);  write8(m, indexed(m, kf_flyerMode_0444, m->x, true), m->a);
        fetch(m, 0xACA4, 3);  write8(m, indexed(m, kf_objSubStep_0478, m->x, true), m->a);
        fetch(m, 0xACA7, 2);  m->a = nz(m, 0x0E);
        fetch(m, 0xACA9, 2);  write8(m, zp_index(m, kf_objActTimer_002B, m->x), m->a);
        fetch(m, 0xACAB, 3);  m->a = nz(m, read8(m, indexed(m, 0x04F1, m->y, false)));
        fetch(m, 0xACAE, 2);  write8(m, zp_index(m, kf_objFacing_00C0, m->x), m->a);
        return leave(m, 0xACB0, Fallthrough);
    }

    case 0xACB0: {
        fetch(m, 0xACB0, 2);  m->x = nz(m, read8(m, 0x0005));
        fetch(m, 0xACB2, 2);  m->x = nz(m, m->x - 1);
        fetch(m, 0xACB3, 2);  if (m->p & Negative) return branch(m, 0xACB5, kf_FindFreeSlotDone_ACDE);
        return leave(m, 0xACB5, Fallthrough);
    }

    case 0xACB5: {
        fetch(m, 0xACB5, 3);  return leave(m, 0xAC3D, Jump);
    }

    case 0xACB8: {
        fetch(m, 0xACB8, 2);  m->x = nz(m, 0x04);
        return leave(m, 0xACBA, Fallthrough);
    }

    case 0xACBA: {
        fetch(m, 0xACBA, 2);  m->y = nz(m, read8(m, zp_index(m, kf_objXHi_009F, m->x)));
        fetch(m, 0xACBC, 2);  Byte rhs = 0x03; compare(m, m->y, rhs);
        fetch(m, 0xACBE, 2);  if (m->y >= rhs) return branch(m, 0xACC0, 0xACCD);
        return leave(m, 0xACC0, Fallthrough);
    }

    case 0xACC0: {
        fetch(m, 0xACC0, 2);  m->y = nz(m, m->y - 1);
        fetch(m, 0xACC1, 2);  if (m->p & Zero) return branch(m, 0xACC3, 0xACD0);
        return leave(m, 0xACC3, Fallthrough);
    }

    case 0xACC3: {
        fetch(m, 0xACC3, 2);  m->a = nz(m, read8(m, zp_index(m, kf_objX_008E, m->x)));
        fetch(m, 0xACC5, 2);  Byte rhs = 0x28; compare(m, m->a, rhs);
        fetch(m, 0xACC7, 2);  if (m->a < rhs) return branch(m, 0xACC9, 0xACD0);
        return leave(m, 0xACC9, Fallthrough);
    }

    case 0xACC9: {
        fetch(m, 0xACC9, 2);  Byte rhs = 0xD8; compare(m, m->a, rhs);
        fetch(m, 0xACCB, 2);  if (m->a >= rhs) return branch(m, 0xACCD, 0xACD0);
        return leave(m, 0xACCD, Fallthrough);
    }

    case 0xACCD: {
        fetch(m, 0xACCD, 3);  return leave(m, kf_FreeObject_B243, Jump);
    }

    case 0xACD0: {
        fetch(m, 0xACD0, 2);  m->x = nz(m, m->x - 1);
        fetch(m, 0xACD1, 2);  if (!(m->p & Negative)) return branch(m, 0xACD3, 0xACBA);
        return leave(m, 0xACD3, Fallthrough);
    }

    case 0xACD3: {
        fetch(m, 0xACD3, 2);  read8(m, 0x100 + m->sp); m->pc = pull_pc(m);
        read8(m, m->pc++); return SubReturn;
    }

    case kf_FindFreeEnemySlot_ACD4: {
        // @ACD4 Start at slot 3 so ordinary spawns take the highest free slot among the first four.
        fetch(m, 0xACD4, 2);  m->x = nz(m, 0x03);
        return leave(m, kf_FindFreeSlotDown_ACD6, Fallthrough);
    }

    case kf_FindFreeSlotDown_ACD6: {
        // @ACD6 Scan down from X until state bit 0 is clear. The flyer path includes slot 4.
        fetch(m, 0xACD6, 2);  m->a = nz(m, read8(m, zp_index(m, kf_objState_0080, m->x)));
        fetch(m, 0xACD8, 2);  m->a = shift_right(m, m->a, false);
        fetch(m, 0xACD9, 2);  if (!(m->p & Carry)) return branch(m, 0xACDB, kf_FindFreeSlotDone_ACDE);
        return leave(m, 0xACDB, Fallthrough);
    }

    case 0xACDB: {
        fetch(m, 0xACDB, 2);  m->x = nz(m, m->x - 1);
        fetch(m, 0xACDC, 2);  if (!(m->p & Negative)) return branch(m, kf_FindFreeSlotDone_ACDE, kf_FindFreeSlotDown_ACD6);
        return leave(m, kf_FindFreeSlotDone_ACDE, Fallthrough);
    }

    case kf_FindFreeSlotDone_ACDE: {
        // @ACDE For a slot search, carry clear means X is free. Carry set means the scan ran out of slots.
        fetch(m, 0xACDE, 2);  read8(m, 0x100 + m->sp); m->pc = pull_pc(m);
        read8(m, m->pc++); return SubReturn;
    }

    case kf_UpdateObjects_ACDF: {
        // @ACDF Scan slots 0 through 6 in order, starting at player slot 6 if Thomas has negative health.
        fetch(m, 0xACDF, 2);  m->x = nz(m, 0x06);
        fetch(m, 0xACE1, 3);  m->a = nz(m, read8(m, kf_playerHealth_04A6));
        fetch(m, 0xACE4, 2);  if (m->p & Negative) return branch(m, 0xACE6, 0xACE8);
        return leave(m, 0xACE6, Fallthrough);
    }

    case 0xACE6: {
        fetch(m, 0xACE6, 2);  m->x = nz(m, 0x00);
        return leave(m, 0xACE8, Fallthrough);
    }

    case 0xACE8: {
        fetch(m, 0xACE8, 2);  Byte rhs = 0x05; compare(m, m->x, rhs);
        fetch(m, 0xACEA, 2);  if (m->x != rhs) return branch(m, 0xACEC, 0xACF1);
        return leave(m, 0xACEC, Fallthrough);
    }

    case 0xACEC: {
        fetch(m, 0xACEC, 2);  m->a = nz(m, read8(m, kf_bossActive_007E));
        fetch(m, 0xACEE, 2);  m->a = shift_right(m, m->a, false);
        fetch(m, 0xACEF, 2);  if (!(m->p & Carry)) return branch(m, 0xACF1, 0xAD66);
        return leave(m, 0xACF1, Fallthrough);
    }

    case 0xACF1: {
        fetch(m, 0xACF1, 2);  m->a = nz(m, read8(m, zp_index(m, kf_objState_0080, m->x)));
        fetch(m, 0xACF3, 2);  if (m->p & Zero) return branch(m, 0xACF5, 0xAD66);
        return leave(m, 0xACF5, Fallthrough);
    }

    case 0xACF5: {
        fetch(m, 0xACF5, 2);  m->a = nz(m, read8(m, zp_index(m, kf_objType_0087, m->x)));
        fetch(m, 0xACF7, 2);  m->a = shift_left(m, m->a, false);
        fetch(m, 0xACF8, 2);  m->y = nz(m, m->a);
        fetch(m, 0xACF9, 2);  Byte rhs = 0x1C; compare(m, m->a, rhs);
        fetch(m, 0xACFB, 2);  if (m->a == rhs) return branch(m, 0xACFD, 0xAD02);
        return leave(m, 0xACFD, Fallthrough);
    }

    case 0xACFD: {
        // @ACFD Type $0E bypasses this check. The dragon tests its own health at $B133.
        fetch(m, 0xACFD, 3);  m->a = nz(m, read8(m, indexed(m, kf_objHealth_04A0, m->x, false)));
        fetch(m, 0xAD00, 2);  if (m->p & Negative) return branch(m, 0xAD02, 0xAD6F);
        return leave(m, 0xAD02, Fallthrough);
    }

    case 0xAD02: {
        fetch(m, 0xAD02, 2);  m->a = nz(m, read8(m, zp_index(m, kf_objState_0080, m->x)));
        fetch(m, 0xAD04, 2);  m->a = nz(m, m->a & 0x04);
        fetch(m, 0xAD06, 2);  if (!(m->p & Zero)) return branch(m, 0xAD08, 0xAD66);
        return leave(m, 0xAD08, Fallthrough);
    }

    case 0xAD08: {
        fetch(m, 0xAD08, 3);  write8(m, kf_curSlot_036D, m->x);
        fetch(m, 0xAD0B, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0xAD0D); read8(m, 0xAD0D);
        return leave(m, kf_CallObjectHandler_ADDA, Call); /* resumes at 0xAD0E unless redirected */
    }

    case 0xAD0E: {
        // @AD0E Restore the slot after dispatch and skip hit checks if the handler cleared its state.
        fetch(m, 0xAD0E, 3);  m->x = nz(m, read8(m, kf_curSlot_036D));
        fetch(m, 0xAD11, 2);  m->a = nz(m, read8(m, zp_index(m, kf_objState_0080, m->x)));
        fetch(m, 0xAD13, 2);  if (m->p & Zero) return branch(m, 0xAD15, 0xAD66);
        return leave(m, 0xAD15, Fallthrough);
    }

    case 0xAD15: {
        fetch(m, 0xAD15, 2);  m->a = nz(m, read8(m, zp_index(m, kf_objType_0087, m->x)));
        fetch(m, 0xAD17, 2);  Byte rhs = 0x02; compare(m, m->a, rhs);
        fetch(m, 0xAD19, 2);  if (m->a < rhs) return branch(m, 0xAD1B, 0xAD2E);
        return leave(m, 0xAD1B, Fallthrough);
    }

    case 0xAD1B: {
        fetch(m, 0xAD1B, 2);  Byte rhs = 0x0A; compare(m, m->a, rhs);
        fetch(m, 0xAD1D, 2);  if (m->a != rhs) return branch(m, 0xAD1F, 0xAD26);
        return leave(m, 0xAD1F, Fallthrough);
    }

    case 0xAD1F: {
        fetch(m, 0xAD1F, 3);  m->a = nz(m, read8(m, kf_floor4EventsOn_03CF));
        fetch(m, 0xAD22, 2);  if (m->p & Zero) return branch(m, 0xAD24, 0xAD4D);
        return leave(m, 0xAD24, Fallthrough);
    }

    case 0xAD24: {
        fetch(m, 0xAD24, 2);  if (!(m->p & Zero)) return branch(m, 0xAD26, 0xAD63);
        return leave(m, 0xAD26, Fallthrough);
    }

    case 0xAD26: {
        fetch(m, 0xAD26, 2);  Byte rhs = 0x0D; compare(m, m->a, rhs);
        fetch(m, 0xAD28, 2);  if (m->a < rhs) return branch(m, 0xAD2A, 0xAD63);
        return leave(m, 0xAD2A, Fallthrough);
    }

    case 0xAD2A: {
        fetch(m, 0xAD2A, 2);  Byte rhs = 0x11; compare(m, m->a, rhs);
        fetch(m, 0xAD2C, 2);  if (m->a == rhs) return branch(m, 0xAD2E, 0xAD63);
        return leave(m, 0xAD2E, Fallthrough);
    }

    case 0xAD2E: {
        fetch(m, 0xAD2E, 2);  m->a = nz(m, read8(m, kf_floor_005F));
        fetch(m, 0xAD30, 2);  Byte rhs = 0x04; compare(m, m->a, rhs);
        fetch(m, 0xAD32, 2);  if (m->a != rhs) return branch(m, 0xAD34, 0xAD4D);
        return leave(m, 0xAD34, Fallthrough);
    }

    case 0xAD34: {
        fetch(m, 0xAD34, 2);  m->a = nz(m, read8(m, kf_bossActive_007E));
        fetch(m, 0xAD36, 2);  if (m->p & Zero) return branch(m, 0xAD38, 0xAD4D);
        return leave(m, 0xAD38, Fallthrough);
    }

    case 0xAD38: {
        fetch(m, 0xAD38, 2);  m->a = nz(m, read8(m, zp_index(m, kf_objWorldXHi_00DF, m->x)));
        fetch(m, 0xAD3A, 2);  Byte rhs = 0x02; compare(m, m->a, rhs);
        fetch(m, 0xAD3C, 2);  if (m->a != rhs) return branch(m, 0xAD3E, 0xAD4D);
        return leave(m, 0xAD3E, Fallthrough);
    }

    case 0xAD3E: {
        fetch(m, 0xAD3E, 2);  m->a = nz(m, read8(m, zp_index(m, kf_objWorldX_00CE, m->x)));
        fetch(m, 0xAD40, 2);  Byte rhs = 0x18; compare(m, m->a, rhs);
        fetch(m, 0xAD42, 2);  if (m->a >= rhs) return branch(m, 0xAD44, 0xAD4D);
        return leave(m, 0xAD44, Fallthrough);
    }

    case 0xAD44: {
        fetch(m, 0xAD44, 2);  m->a = nz(m, read8(m, zp_index(m, kf_objState_0080, m->x)));
        fetch(m, 0xAD46, 2);  m->a = shift_right(m, m->a, false);
        fetch(m, 0xAD47, 2);  m->a = nz(m, m->a ^ 0x01);
        fetch(m, 0xAD49, 2);  m->a = nz(m, m->a & 0x01);
        fetch(m, 0xAD4B, 2);  write8(m, zp_index(m, kf_objFacing_00C0, m->x), m->a);
        return leave(m, 0xAD4D, Fallthrough);
    }

    case 0xAD4D: {
        // @AD4D Outside screen page 1, keep a 40 px margin at each end of the low byte before freeing the slot.
        fetch(m, 0xAD4D, 2);  m->a = nz(m, read8(m, zp_index(m, kf_objXHi_009F, m->x)));
        fetch(m, 0xAD4F, 2);  Byte rhs = 0x01; compare(m, m->a, rhs);
        fetch(m, 0xAD51, 2);  if (m->a == rhs) return branch(m, 0xAD53, 0xAD63);
        return leave(m, 0xAD53, Fallthrough);
    }

    case 0xAD53: {
        fetch(m, 0xAD53, 2);  m->a = nz(m, read8(m, zp_index(m, kf_objX_008E, m->x)));
        fetch(m, 0xAD55, 2);  Byte rhs = 0x28; compare(m, m->a, rhs);
        fetch(m, 0xAD57, 2);  if (m->a < rhs) return branch(m, 0xAD59, 0xAD63);
        return leave(m, 0xAD59, Fallthrough);
    }

    case 0xAD59: {
        fetch(m, 0xAD59, 2);  Byte rhs = 0xD8; compare(m, m->a, rhs);
        fetch(m, 0xAD5B, 2);  if (m->a >= rhs) return branch(m, 0xAD5D, 0xAD63);
        return leave(m, 0xAD5D, Fallthrough);
    }

    case 0xAD5D: {
        fetch(m, 0xAD5D, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0xAD5F); read8(m, 0xAD5F);
        return leave(m, kf_FreeObject_B243, Call); /* resumes at 0xAD60 unless redirected */
    }

    case 0xAD60: {
        fetch(m, 0xAD60, 3);  return leave(m, 0xAD66, Jump);
    }

    case 0xAD63: {
        fetch(m, 0xAD63, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0xAD65); read8(m, 0xAD65);
        return leave(m, kf_CheckSmallObjectHits_C336, Call); /* resumes at 0xAD66 unless redirected */
    }

    case 0xAD66: {
        fetch(m, 0xAD66, 2);  m->x = nz(m, m->x + 1);
        fetch(m, 0xAD67, 2);  Byte rhs = 0x07; compare(m, m->x, rhs);
        fetch(m, 0xAD69, 2);  if (m->x >= rhs) return branch(m, 0xAD6B, 0xAD6E);
        return leave(m, 0xAD6B, Fallthrough);
    }

    case 0xAD6B: {
        fetch(m, 0xAD6B, 3);  return leave(m, 0xACE8, Jump);
    }

    case 0xAD6E: {
        fetch(m, 0xAD6E, 2);  read8(m, 0x100 + m->sp); m->pc = pull_pc(m);
        read8(m, m->pc++); return SubReturn;
    }

    case 0xAD6F: {
        // @AD6F With negative health, types below $0A fall while higher types reaching here spawn an effect and exit.
        fetch(m, 0xAD6F, 2);  m->a = nz(m, read8(m, zp_index(m, kf_objType_0087, m->x)));
        fetch(m, 0xAD71, 2);  Byte rhs = 0x0A; compare(m, m->a, rhs);
        fetch(m, 0xAD73, 2);  if (m->a >= rhs) return branch(m, 0xAD75, 0xADD4);
        return leave(m, 0xAD75, Fallthrough);
    }

    case 0xAD75: {
        fetch(m, 0xAD75, 3);  m->a = nz(m, read8(m, indexed(m, kf_objHitFacing_04A8, m->x, false)));
        fetch(m, 0xAD78, 2);  write8(m, zp_index(m, kf_objFacing_00C0, m->x), m->a);
        fetch(m, 0xAD7A, 2);  m->y = nz(m, read8(m, zp_index(m, kf_objType_0087, m->x)));
        fetch(m, 0xAD7C, 2);  Byte rhs = 0x06; compare(m, m->x, rhs);
        fetch(m, 0xAD7E, 2);  if (m->x == rhs) return branch(m, 0xAD80, 0xAD85);
        return leave(m, 0xAD80, Fallthrough);
    }

    case 0xAD80: {
        fetch(m, 0xAD80, 3);  m->a = nz(m, read8(m, indexed(m, kf_ObjDownPose_A126, m->y, false)));
        fetch(m, 0xAD83, 2);  write8(m, zp_index(m, kf_objPose_00B7, m->x), m->a);
        return leave(m, 0xAD85, Fallthrough);
    }

    case 0xAD85: {
        fetch(m, 0xAD85, 3);  { Word at = indexed(m, kf_objFallStep_0486, m->x, true); Byte old = modify(m, at); write8(m, at, nz(m, old + 1)); }
        fetch(m, 0xAD88, 3);  m->a = nz(m, read8(m, indexed(m, kf_objFallStep_0486, m->x, false)));
        fetch(m, 0xAD8B, 2);  Byte rhs = 0x17; compare(m, m->a, rhs);
        fetch(m, 0xAD8D, 2);  if (m->a < rhs) return branch(m, 0xAD8F, 0xAD94);
        return leave(m, 0xAD8F, Fallthrough);
    }

    case 0xAD8F: {
        fetch(m, 0xAD8F, 2);  m->a = nz(m, 0x17);
        fetch(m, 0xAD91, 3);  write8(m, indexed(m, kf_objFallStep_0486, m->x, true), m->a);
        return leave(m, 0xAD94, Fallthrough);
    }

    case 0xAD94: {
        // @AD94 Apply the fall step capped at index 23, then average 1.5 px of drift per update except in player slot 6.
        fetch(m, 0xAD94, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0xAD96); read8(m, 0xAD96);
        return leave(m, kf_ApplyObjectFall_C79E, Call); /* resumes at 0xAD97 unless redirected */
    }

    case 0xAD97: {
        fetch(m, 0xAD97, 2);  m->y = nz(m, 0x01);
        fetch(m, 0xAD99, 2);  m->a = nz(m, 0x80);
        fetch(m, 0xAD9B, 2);  Byte rhs = 0x06; compare(m, m->x, rhs);
        fetch(m, 0xAD9D, 2);  if (m->x != rhs) return branch(m, 0xAD9F, 0xADA3);
        return leave(m, 0xAD9F, Fallthrough);
    }

    case 0xAD9F: {
        fetch(m, 0xAD9F, 2);  m->y = nz(m, 0x00);
        fetch(m, 0xADA1, 2);  m->a = nz(m, 0x00);
        return leave(m, 0xADA3, Fallthrough);
    }

    case 0xADA3: {
        fetch(m, 0xADA3, 2);  m->p &= ~Carry;
        fetch(m, 0xADA4, 3);  m->a = add_carry(m, read8(m, indexed(m, kf_objSubX_0498, m->x, false)));
        fetch(m, 0xADA7, 3);  write8(m, indexed(m, kf_objSubX_0498, m->x, true), m->a);
        fetch(m, 0xADAA, 2);  if (!(m->p & Carry)) return branch(m, 0xADAC, 0xADAD);
        return leave(m, 0xADAC, Fallthrough);
    }

    case 0xADAC: {
        fetch(m, 0xADAC, 2);  m->y = nz(m, m->y + 1);
        return leave(m, 0xADAD, Fallthrough);
    }

    case 0xADAD: {
        fetch(m, 0xADAD, 3);  m->a = nz(m, read8(m, indexed(m, kf_objHitFacing_04A8, m->x, false)));
        fetch(m, 0xADB0, 2);  if (m->p & Zero) return branch(m, 0xADB2, 0xADB7);
        return leave(m, 0xADB2, Fallthrough);
    }

    case 0xADB2: {
        fetch(m, 0xADB2, 2);  m->a = nz(m, m->y);
        fetch(m, 0xADB3, 2);  m->a = nz(m, m->a ^ 0xFF);
        fetch(m, 0xADB5, 2);  m->y = nz(m, m->a);
        fetch(m, 0xADB6, 2);  m->y = nz(m, m->y + 1);
        return leave(m, 0xADB7, Fallthrough);
    }

    case 0xADB7: {
        fetch(m, 0xADB7, 2);  m->a = nz(m, m->y);
        fetch(m, 0xADB8, 2);  compare(m, m->a, 0x00);
        fetch(m, 0xADBA, 2);  if (!(m->p & Negative)) return branch(m, 0xADBC, 0xADBE);
        return leave(m, 0xADBC, Fallthrough);
    }

    case 0xADBC: {
        fetch(m, 0xADBC, 2);  { Word at = zp_index(m, kf_objWorldXHi_00DF, m->x); Byte old = modify(m, at); write8(m, at, nz(m, old - 1)); }
        return leave(m, 0xADBE, Fallthrough);
    }

    case 0xADBE: {
        fetch(m, 0xADBE, 2);  m->p &= ~Carry;
        fetch(m, 0xADBF, 2);  m->a = add_carry(m, read8(m, zp_index(m, kf_objWorldX_00CE, m->x)));
        fetch(m, 0xADC1, 2);  write8(m, zp_index(m, kf_objWorldX_00CE, m->x), m->a);
        fetch(m, 0xADC3, 2);  if (!(m->p & Carry)) return branch(m, 0xADC5, 0xADC7);
        return leave(m, 0xADC5, Fallthrough);
    }

    case 0xADC5: {
        fetch(m, 0xADC5, 2);  { Word at = zp_index(m, kf_objWorldXHi_00DF, m->x); Byte old = modify(m, at); write8(m, at, nz(m, old + 1)); }
        return leave(m, 0xADC7, Fallthrough);
    }

    case 0xADC7: {
        // @ADC7 Test Y after the fall so a fighter crossing 216 px frees a slot for a spawn on this update.
        fetch(m, 0xADC7, 2);  m->a = nz(m, read8(m, zp_index(m, kf_objY_00B0, m->x)));
        fetch(m, 0xADC9, 2);  Byte rhs = 0xD8; compare(m, m->a, rhs);
        fetch(m, 0xADCB, 2);  if (m->a < rhs) return branch(m, 0xADCD, 0xAD63);
        return leave(m, 0xADCD, Fallthrough);
    }

    case 0xADCD: {
        fetch(m, 0xADCD, 2);  m->a = nz(m, 0x00);
        fetch(m, 0xADCF, 3);  write8(m, indexed(m, kf_objFallStep_0486, m->x, true), m->a);
        fetch(m, 0xADD2, 2);  if (m->p & Zero) return branch(m, 0xADD4, 0xAD5D);
        return leave(m, 0xADD4, Fallthrough);
    }

    case 0xADD4: {
        fetch(m, 0xADD4, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0xADD6); read8(m, 0xADD6);
        return leave(m, kf_SpawnEffect_B8CD, Call); /* resumes at 0xADD7 unless redirected */
    }

    case 0xADD7: {
        fetch(m, 0xADD7, 3);  return leave(m, 0xAD5D, Jump);
    }

    case kf_CallObjectHandler_ADDA: {
        // @ADDA Use twice the type as a byte offset into the handler table, then pass the floor in Y and the slot in X.
        fetch(m, 0xADDA, 3);  m->a = nz(m, read8(m, indexed(m, kf_ObjectHandlers_9BAE, m->y, false)));
        fetch(m, 0xADDD, 2);  write8(m, 0x0000, m->a);
        fetch(m, 0xADDF, 2);  m->y = nz(m, m->y + 1);
        fetch(m, 0xADE0, 3);  m->a = nz(m, read8(m, indexed(m, kf_ObjectHandlers_9BAE, m->y, false)));
        fetch(m, 0xADE3, 2);  write8(m, 0x0001, m->a);
        fetch(m, 0xADE5, 2);  m->y = nz(m, read8(m, kf_floor_005F));
        fetch(m, 0xADE7, 3);  return leave(m, pointer(m, 0x0000), Indirect);
    }

    case kf_SmallEnemyHandler_ADEA: {
        // @ADEA Step and update the hop first. Only try a grab with no hop active and Thomas at Y >= 112 px.
        fetch(m, 0xADEA, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0xADEC); read8(m, 0xADEC);
        return leave(m, kf_AnimateWalker_B1E3, Call); /* resumes at 0xADED unless redirected */
    }

    case 0xADED: {
        fetch(m, 0xADED, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0xADEF); read8(m, 0xADEF);
        return leave(m, kf_SmallEnemyContact_C9BB, Call); /* resumes at 0xADF0 unless redirected */
    }

    case 0xADF0: {
        fetch(m, 0xADF0, 3);  m->a = nz(m, read8(m, indexed(m, kf_hopState_0410, m->x, false)));
        fetch(m, 0xADF3, 2);  if (!(m->p & Zero)) return branch(m, 0xADF5, kf_GripperNoGrab_AE1D);
        return leave(m, 0xADF5, Fallthrough);
    }

    case 0xADF5: {
        fetch(m, 0xADF5, 2);  m->a = nz(m, read8(m, 0x00B6));
        fetch(m, 0xADF7, 2);  Byte rhs = 0x70; compare(m, m->a, rhs);
        fetch(m, 0xADF9, 2);  if (m->a < rhs) return branch(m, 0xADFB, kf_GripperNoGrab_AE1D);
        return leave(m, 0xADFB, Fallthrough);
    }

    case 0xADFB: {
        fetch(m, 0xADFB, 3);  return leave(m, kf_GripperOnScreen_AE01, Jump);
    }

    case kf_GripperHandler_ADFE: {
        // @ADFE Advance the walk before testing a grab. The test reads screen X even though the step changed world X.
        fetch(m, 0xADFE, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0xAE00); read8(m, 0xAE00);
        return leave(m, kf_AnimateWalker_B1E3, Call); /* resumes at kf_GripperOnScreen_AE01 unless redirected */
    }

    case kf_GripperOnScreen_AE01: {
        // @AE01 On screen page 1, require X strictly above the first facing-dependent bound and at or below the second.
        fetch(m, 0xAE01, 2);  m->a = nz(m, read8(m, zp_index(m, kf_objXHi_009F, m->x)));
        fetch(m, 0xAE03, 2);  Byte rhs = 0x01; compare(m, m->a, rhs);
        fetch(m, 0xAE05, 2);  if (m->a != rhs) return branch(m, 0xAE07, kf_GripperNoGrab_AE1D);
        return leave(m, 0xAE07, Fallthrough);
    }

    case 0xAE07: {
        fetch(m, 0xAE07, 2);  m->y = nz(m, read8(m, zp_index(m, kf_objFacing_00C0, m->x)));
        fetch(m, 0xAE09, 2);  m->a = nz(m, read8(m, 0x0094));
        fetch(m, 0xAE0B, 2);  m->p &= ~Carry;
        fetch(m, 0xAE0C, 3);  m->a = add_carry(m, read8(m, indexed(m, kf_GripperGrabDX_A14B, m->y, false)));
        fetch(m, 0xAE0F, 2);  Byte rhs = read8(m, zp_index(m, kf_objX_008E, m->x)); compare(m, m->a, rhs);
        fetch(m, 0xAE11, 2);  if (m->a >= rhs) return branch(m, 0xAE13, kf_GripperNoGrab_AE1D);
        return leave(m, 0xAE13, Fallthrough);
    }

    case 0xAE13: {
        fetch(m, 0xAE13, 2);  m->a = nz(m, read8(m, 0x0094));
        fetch(m, 0xAE15, 2);  m->p &= ~Carry;
        fetch(m, 0xAE16, 3);  m->a = add_carry(m, read8(m, indexed(m, kf_GripperGrabDX2_A14D, m->y, false)));
        fetch(m, 0xAE19, 2);  Byte rhs = read8(m, zp_index(m, kf_objX_008E, m->x)); compare(m, m->a, rhs);
        fetch(m, 0xAE1B, 2);  if (m->a >= rhs) return branch(m, kf_GripperNoGrab_AE1D, kf_GripperGrab_AE1F);
        return leave(m, kf_GripperNoGrab_AE1D, Fallthrough);
    }

    case kf_GripperNoGrab_AE1D: {
        // @AE1D Clear carry on a missed grab without adding this slot to either side.
        fetch(m, 0xAE1D, 2);  m->p &= ~Carry;
        fetch(m, 0xAE1E, 2);  read8(m, 0x100 + m->sp); m->pc = pull_pc(m);
        read8(m, m->pc++); return SubReturn;
    }

    case kf_GripperGrab_AE1F: {
        // @AE1F Stop Thomas, append this slot to its side in 2 bits and use the previous count to place the grabber.
        fetch(m, 0xAE1F, 2);  m->a = nz(m, 0x00);
        fetch(m, 0xAE21, 2);  write8(m, kf_playerWalk_0067, m->a);
        fetch(m, 0xAE23, 2);  m->a = nz(m, read8(m, 0x00E5));
        fetch(m, 0xAE25, 2);  write8(m, zp_index(m, kf_objWorldXHi_00DF, m->x), m->a);
        fetch(m, 0xAE27, 2);  m->y = nz(m, read8(m, zp_index(m, kf_objFacing_00C0, m->x)));
        fetch(m, 0xAE29, 2);  if (m->p & Zero) return branch(m, 0xAE2B, 0xAE2D);
        return leave(m, 0xAE2B, Fallthrough);
    }

    case 0xAE2B: {
        fetch(m, 0xAE2B, 2);  { Word at = zp_index(m, kf_objWorldXHi_00DF, m->x); Byte old = modify(m, at); write8(m, at, nz(m, old - 1)); }
        return leave(m, 0xAE2D, Fallthrough);
    }

    case 0xAE2D: {
        fetch(m, 0xAE2D, 3);  m->a = nz(m, read8(m, indexed(m, kf_grabbers_0373, m->y, false)));
        fetch(m, 0xAE30, 2);  write8(m, 0x0001, m->a);
        fetch(m, 0xAE32, 2);  m->p &= ~Carry;
        fetch(m, 0xAE33, 2);  m->a = add_carry(m, 0x01);
        fetch(m, 0xAE35, 3);  write8(m, indexed(m, kf_grabbers_0373, m->y, true), m->a);
        fetch(m, 0xAE38, 3);  m->a = nz(m, read8(m, indexed(m, kf_grabberSlots_0375, m->y, false)));
        fetch(m, 0xAE3B, 2);  write8(m, 0x0000, m->a);
        fetch(m, 0xAE3D, 2);  m->a = shift_left(m, m->a, false);
        fetch(m, 0xAE3E, 2);  m->a = shift_left(m, m->a, false);
        fetch(m, 0xAE3F, 3);  m->a = nz(m, m->a | read8(m, kf_curSlot_036D));
        fetch(m, 0xAE42, 3);  write8(m, indexed(m, kf_grabberSlots_0375, m->y, true), m->a);
        fetch(m, 0xAE45, 2);  m->a = nz(m, 0x05);
        fetch(m, 0xAE47, 2);  write8(m, zp_index(m, kf_objPose_00B7, m->x), m->a);
        fetch(m, 0xAE49, 2);  m->a = nz(m, 0x04);
        fetch(m, 0xAE4B, 2);  m->a = nz(m, m->a | read8(m, zp_index(m, kf_objState_0080, m->x)));
        fetch(m, 0xAE4D, 2);  write8(m, zp_index(m, kf_objState_0080, m->x), m->a);
        fetch(m, 0xAE4F, 2);  m->a = nz(m, read8(m, 0x0001));
        fetch(m, 0xAE51, 2);  m->a = shift_left(m, m->a, false);
        fetch(m, 0xAE52, 2);  m->a = nz(m, m->a | read8(m, zp_index(m, kf_objFacing_00C0, m->x)));
        fetch(m, 0xAE54, 2);  m->y = nz(m, m->a);
        fetch(m, 0xAE55, 2);  m->a = nz(m, read8(m, 0x00D4));
        fetch(m, 0xAE57, 2);  m->p &= ~Carry;
        fetch(m, 0xAE58, 3);  m->a = add_carry(m, read8(m, indexed(m, kf_GrabOffsetX_A143, m->y, false)));
        fetch(m, 0xAE5B, 2);  write8(m, zp_index(m, kf_objWorldX_00CE, m->x), m->a);
        fetch(m, 0xAE5D, 2);  if (!(m->p & Carry)) return branch(m, 0xAE5F, 0xAE61);
        return leave(m, 0xAE5F, Fallthrough);
    }

    case 0xAE5F: {
        fetch(m, 0xAE5F, 2);  { Word at = zp_index(m, kf_objWorldXHi_00DF, m->x); Byte old = modify(m, at); write8(m, at, nz(m, old + 1)); }
        return leave(m, 0xAE61, Fallthrough);
    }

    case 0xAE61: {
        // @AE61 When two type 0 grabbers join the same side in succession, set pose 7 and advance the previous pose.
        fetch(m, 0xAE61, 2);  m->a = nz(m, read8(m, zp_index(m, kf_objType_0087, m->x)));
        fetch(m, 0xAE63, 2);  if (!(m->p & Zero)) return branch(m, 0xAE65, kf_GripperGrabbedSec_AE7B);
        return leave(m, 0xAE65, Fallthrough);
    }

    case 0xAE65: {
        fetch(m, 0xAE65, 2);  m->a = nz(m, read8(m, 0x0001));
        fetch(m, 0xAE67, 2);  if (m->p & Zero) return branch(m, 0xAE69, kf_GripperGrabbedSec_AE7B);
        return leave(m, 0xAE69, Fallthrough);
    }

    case 0xAE69: {
        fetch(m, 0xAE69, 2);  m->a = nz(m, read8(m, 0x0000));
        fetch(m, 0xAE6B, 2);  m->a = nz(m, m->a & 0x03);
        fetch(m, 0xAE6D, 2);  m->y = nz(m, m->a);
        fetch(m, 0xAE6E, 3);  m->a = nz(m, read8(m, indexed(m, kf_objType_0087, m->y, false)));
        fetch(m, 0xAE71, 2);  if (!(m->p & Zero)) return branch(m, 0xAE73, kf_GripperGrabbedSec_AE7B);
        return leave(m, 0xAE73, Fallthrough);
    }

    case 0xAE73: {
        fetch(m, 0xAE73, 2);  m->a = nz(m, 0x07);
        fetch(m, 0xAE75, 2);  write8(m, zp_index(m, kf_objPose_00B7, m->x), m->a);
        fetch(m, 0xAE77, 2);  m->a = nz(m, m->y);
        fetch(m, 0xAE78, 2);  m->x = nz(m, m->a);
        fetch(m, 0xAE79, 2);  { Word at = zp_index(m, kf_objPose_00B7, m->x); Byte old = modify(m, at); write8(m, at, nz(m, old + 1)); }
        return leave(m, kf_GripperGrabbedSec_AE7B, Fallthrough);
    }

    case kf_GripperGrabbedSec_AE7B: {
        // @AE7B Set carry after a grab. Flyers also use this exit when they skip their movement update.
        fetch(m, 0xAE7B, 2);  m->p |= Carry;
        fetch(m, 0xAE7C, 2);  read8(m, 0x100 + m->sp); m->pc = pull_pc(m);
        read8(m, m->pc++); return SubReturn;
    }

    case kf_FlyerHandler_AE7D: {
        // @AE7D Set the pose from frame bit 2, then skip dispatch if the low 2 frame bits equal the slot index.
        fetch(m, 0xAE7D, 2);  m->a = nz(m, read8(m, kf_frameCounter_0049));
        fetch(m, 0xAE7F, 2);  m->a = nz(m, m->a & 0x04);
        fetch(m, 0xAE81, 2);  m->a = shift_right(m, m->a, false);
        fetch(m, 0xAE82, 2);  write8(m, zp_index(m, kf_objPose_00B7, m->x), m->a);
        fetch(m, 0xAE84, 2);  write8(m, 0x0000, m->x);
        fetch(m, 0xAE86, 2);  m->a = nz(m, read8(m, kf_frameCounter_0049));
        fetch(m, 0xAE88, 2);  m->a = nz(m, m->a & 0x03);
        fetch(m, 0xAE8A, 2);  Byte rhs = read8(m, 0x0000); compare(m, m->a, rhs);
        fetch(m, 0xAE8C, 2);  if (m->a == rhs) return branch(m, 0xAE8E, kf_GripperGrabbedSec_AE7B);
        return leave(m, 0xAE8E, Fallthrough);
    }

    case 0xAE8E: {
        fetch(m, 0xAE8E, 3);  m->a = nz(m, read8(m, indexed(m, kf_flyerMode_0444, m->x, false)));
        fetch(m, 0xAE91, 2);  m->a = shift_left(m, m->a, false);
        fetch(m, 0xAE92, 2);  m->y = nz(m, m->a);
        fetch(m, 0xAE93, 3);  m->a = nz(m, read8(m, indexed(m, kf_FlyerStateHandlers_A162, m->y, false)));
        fetch(m, 0xAE96, 2);  write8(m, 0x0000, m->a);
        fetch(m, 0xAE98, 2);  m->y = nz(m, m->y + 1);
        fetch(m, 0xAE99, 3);  m->a = nz(m, read8(m, indexed(m, kf_FlyerStateHandlers_A162, m->y, false)));
        fetch(m, 0xAE9C, 2);  write8(m, 0x0001, m->a);
        fetch(m, 0xAE9E, 3);  return leave(m, pointer(m, 0x0000), Indirect);
    }

    case kf_FlyerStateWait_AEA1: {
        // @AEA1 Wait for the action timer to expire, then set state 1 and start flight in mode 2.
        fetch(m, 0xAEA1, 2);  m->a = nz(m, read8(m, zp_index(m, kf_objActTimer_002B, m->x)));
        fetch(m, 0xAEA3, 2);  if (!(m->p & Zero)) return branch(m, 0xAEA5, kf_FlyerHandlerDone_AED1);
        return leave(m, 0xAEA5, Fallthrough);
    }

    case 0xAEA5: {
        fetch(m, 0xAEA5, 2);  m->a = nz(m, 0x01);
        fetch(m, 0xAEA7, 2);  write8(m, zp_index(m, kf_objState_0080, m->x), m->a);
        fetch(m, 0xAEA9, 2);  if (!(m->p & Zero)) return branch(m, kf_FlyerPickMove_AEAB, kf_FlyerPickMode2_AEB1);
        return leave(m, kf_FlyerPickMove_AEAB, Fallthrough);
    }

    case kf_FlyerPickMove_AEAB: {
        // @AEAB Read the low 2 random bits for this slot. Both $00 and $02 select mode 2.
        fetch(m, 0xAEAB, 2);  m->a = nz(m, read8(m, zp_index(m, kf_rngState_0018, m->x)));
        fetch(m, 0xAEAD, 2);  m->a = nz(m, m->a & 0x03);
        fetch(m, 0xAEAF, 2);  if (!(m->p & Zero)) return branch(m, kf_FlyerPickMode2_AEB1, kf_FlyerSetMode_AEB3);
        return leave(m, kf_FlyerPickMode2_AEB1, Fallthrough);
    }

    case kf_FlyerPickMode2_AEB1: {
        // @AEB1 Use mode 2 for both the first flight and a zero draw when choosing another move.
        fetch(m, 0xAEB1, 2);  m->a = nz(m, 0x02);
        return leave(m, kf_FlyerSetMode_AEB3, Fallthrough);
    }

    case kf_FlyerSetMode_AEB3: {
        // @AEB3 Set the timer to 8 slow ticks, 16 slow ticks or 24 slow ticks, reset dive progress and aim upward at Y >= 152 px.
        fetch(m, 0xAEB3, 3);  write8(m, indexed(m, kf_flyerMode_0444, m->x, true), m->a);
        fetch(m, 0xAEB6, 2);  m->a = nz(m, read8(m, zp_index(m, kf_rngState_0018, m->x)));
        fetch(m, 0xAEB8, 2);  m->a = nz(m, m->a & 0x18);
        fetch(m, 0xAEBA, 2);  if (!(m->p & Zero)) return branch(m, 0xAEBC, 0xAEBE);
        return leave(m, 0xAEBC, Fallthrough);
    }

    case 0xAEBC: {
        fetch(m, 0xAEBC, 2);  m->a = nz(m, 0x18);
        return leave(m, 0xAEBE, Fallthrough);
    }

    case 0xAEBE: {
        fetch(m, 0xAEBE, 2);  write8(m, zp_index(m, kf_objSlowTimer_003F, m->x), m->a);
        fetch(m, 0xAEC0, 2);  m->a = nz(m, 0x00);
        fetch(m, 0xAEC2, 3);  write8(m, indexed(m, kf_flyerDiveStep_045A, m->x, true), m->a);
        fetch(m, 0xAEC5, 3);  write8(m, indexed(m, kf_flyerDiveDir_0460, m->x, true), m->a);
        fetch(m, 0xAEC8, 2);  m->a = nz(m, read8(m, zp_index(m, kf_objY_00B0, m->x)));
        fetch(m, 0xAECA, 2);  Byte rhs = 0x98; compare(m, m->a, rhs);
        fetch(m, 0xAECC, 2);  if (m->a < rhs) return branch(m, 0xAECE, kf_FlyerHandlerDone_AED1);
        return leave(m, 0xAECE, Fallthrough);
    }

    case 0xAECE: {
        fetch(m, 0xAECE, 3);  { Word at = indexed(m, kf_flyerDiveDir_0460, m->x, true); Byte old = modify(m, at); write8(m, at, nz(m, old + 1)); }
        return leave(m, kf_FlyerHandlerDone_AED1, Fallthrough);
    }

    case kf_FlyerHandlerDone_AED1: {
        // @AED1 Leave the position unchanged while waiting or setting up the next move.
        fetch(m, 0xAED1, 2);  read8(m, 0x100 + m->sp); m->pc = pull_pc(m);
        read8(m, m->pc++); return SubReturn;
    }

    case kf_FlyerStateMove_AED2: {
        // @AED2 Modes 1 through 3 advance world X by 1 px plus the fractional speed for this pattern.
        fetch(m, 0xAED2, 3);  m->y = nz(m, read8(m, indexed(m, kf_flyerPattern_0454, m->x, false)));
        fetch(m, 0xAED5, 3);  m->a = nz(m, read8(m, indexed(m, kf_FlyerSpeed_A1BC, m->y, false)));
        fetch(m, 0xAED8, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0xAEDA); read8(m, 0xAEDA);
        return leave(m, kf_WalkStepFrac_B206, Call); /* resumes at kf_MoveFlyer_AEDB unless redirected */
    }

    case kf_MoveFlyer_AEDB: {
        // @AEDB Advance wave phase by the step in $0A. At 24 px or more, store the flipped direction as the new phase.
        fetch(m, 0xAEDB, 3);  m->a = nz(m, read8(m, indexed(m, kf_flyerWavePhase_0466, m->x, false)));
        fetch(m, 0xAEDE, 2);  m->p &= ~Carry;
        fetch(m, 0xAEDF, 2);  m->a = add_carry(m, read8(m, 0x000A));
        fetch(m, 0xAEE1, 2);  Byte rhs = 0x18; compare(m, m->a, rhs);
        fetch(m, 0xAEE3, 2);  if (m->a < rhs) return branch(m, 0xAEE5, 0xAEED);
        return leave(m, 0xAEE5, Fallthrough);
    }

    case 0xAEE5: {
        fetch(m, 0xAEE5, 3);  m->a = nz(m, read8(m, indexed(m, kf_flyerWaveDir_044A, m->x, false)));
        fetch(m, 0xAEE8, 2);  m->a = nz(m, m->a ^ 0x01);
        fetch(m, 0xAEEA, 3);  write8(m, indexed(m, kf_flyerWaveDir_044A, m->x, true), m->a);
        return leave(m, 0xAEED, Fallthrough);
    }

    case 0xAEED: {
        fetch(m, 0xAEED, 3);  write8(m, indexed(m, kf_flyerWavePhase_0466, m->x, true), m->a);
        fetch(m, 0xAEF0, 3);  m->y = nz(m, read8(m, indexed(m, kf_flyerPattern_0454, m->x, false)));
        fetch(m, 0xAEF3, 3);  m->a = nz(m, read8(m, indexed(m, kf_FlyerWaveA_A1C3, m->y, false)));
        fetch(m, 0xAEF6, 2);  write8(m, 0x0000, m->a);
        fetch(m, 0xAEF8, 2);  write8(m, 0x0001, m->a);
        fetch(m, 0xAEFA, 3);  m->a = nz(m, read8(m, indexed(m, kf_flyerMode_0444, m->x, false)));
        fetch(m, 0xAEFD, 2);  Byte rhs = 0x02; compare(m, m->a, rhs);
        fetch(m, 0xAEFF, 2);  if (m->a == rhs) return branch(m, 0xAF01, 0xAF06);
        return leave(m, 0xAF01, Fallthrough);
    }

    case 0xAF01: {
        fetch(m, 0xAF01, 3);  m->a = nz(m, read8(m, indexed(m, kf_FlyerWaveB_A1CA, m->y, false)));
        fetch(m, 0xAF04, 2);  write8(m, 0x0000, m->a);
        return leave(m, 0xAF06, Fallthrough);
    }

    case 0xAF06: {
        fetch(m, 0xAF06, 3);  m->y = nz(m, read8(m, indexed(m, kf_flyerMode_0444, m->x, false)));
        fetch(m, 0xAF09, 2);  m->y = nz(m, m->y - 1);
        fetch(m, 0xAF0A, 2);  if (m->p & Zero) return branch(m, 0xAF0C, 0xAF42);
        return leave(m, 0xAF0C, Fallthrough);
    }

    case 0xAF0C: {
        fetch(m, 0xAF0C, 3);  m->a = nz(m, read8(m, indexed(m, kf_flyerDiveStep_045A, m->x, false)));
        fetch(m, 0xAF0F, 2);  m->p &= ~Carry;
        fetch(m, 0xAF10, 2);  m->a = add_carry(m, read8(m, 0x000A));
        fetch(m, 0xAF12, 3);  Byte rhs = read8(m, indexed(m, kf_FlyerDiveLimit_A1B9, m->y, false)); compare(m, m->a, rhs);
        fetch(m, 0xAF15, 2);  if (m->a < rhs) return branch(m, 0xAF17, 0xAF2A);
        return leave(m, 0xAF17, Fallthrough);
    }

    case 0xAF17: {
        fetch(m, 0xAF17, 3);  m->a = nz(m, read8(m, indexed(m, kf_objSubStep_0478, m->x, false)));
        fetch(m, 0xAF1A, 2);  if (!(m->p & Zero)) return branch(m, 0xAF1C, 0xAF22);
        return leave(m, 0xAF1C, Fallthrough);
    }

    case 0xAF1C: {
        fetch(m, 0xAF1C, 3);  { Word at = indexed(m, kf_objSubStep_0478, m->x, true); Byte old = modify(m, at); write8(m, at, nz(m, old + 1)); }
        fetch(m, 0xAF1F, 3);  return leave(m, kf_FlyerPickMove_AEAB, Jump);
    }

    case 0xAF22: {
        fetch(m, 0xAF22, 3);  m->a = nz(m, read8(m, indexed(m, kf_flyerDiveDir_0460, m->x, false)));
        fetch(m, 0xAF25, 2);  m->a = nz(m, m->a ^ 0x01);
        fetch(m, 0xAF27, 3);  write8(m, indexed(m, kf_flyerDiveDir_0460, m->x, true), m->a);
        return leave(m, 0xAF2A, Fallthrough);
    }

    case 0xAF2A: {
        fetch(m, 0xAF2A, 3);  write8(m, indexed(m, kf_flyerDiveStep_045A, m->x, true), m->a);
        fetch(m, 0xAF2D, 2);  m->y = nz(m, 0x00);
        fetch(m, 0xAF2F, 2);  m->a = nz(m, read8(m, 0x0000));
        fetch(m, 0xAF31, 2);  m->p &= ~Carry;
        fetch(m, 0xAF32, 3);  m->a = add_carry(m, read8(m, indexed(m, kf_objSubY_0480, m->x, false)));
        fetch(m, 0xAF35, 3);  write8(m, indexed(m, kf_objSubY_0480, m->x, true), m->a);
        fetch(m, 0xAF38, 2);  if (!(m->p & Carry)) return branch(m, 0xAF3A, 0xAF42);
        return leave(m, 0xAF3A, Fallthrough);
    }

    case 0xAF3A: {
        fetch(m, 0xAF3A, 2);  m->y = nz(m, m->y + 1);
        fetch(m, 0xAF3B, 3);  m->a = nz(m, read8(m, indexed(m, kf_flyerDiveDir_0460, m->x, false)));
        fetch(m, 0xAF3E, 2);  if (m->p & Zero) return branch(m, 0xAF40, 0xAF42);
        return leave(m, 0xAF40, Fallthrough);
    }

    case 0xAF40: {
        fetch(m, 0xAF40, 2);  m->y = nz(m, m->y - 1);
        fetch(m, 0xAF41, 2);  m->y = nz(m, m->y - 1);
        return leave(m, 0xAF42, Fallthrough);
    }

    case 0xAF42: {
        fetch(m, 0xAF42, 2);  m->a = nz(m, read8(m, 0x0001));
        fetch(m, 0xAF44, 2);  m->a = shift_right(m, m->a, false);
        fetch(m, 0xAF45, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0xAF47); read8(m, 0xAF47);
        return leave(m, kf_AddFlyerWave_AFEA, Call); /* resumes at 0xAF48 unless redirected */
    }

    case 0xAF48: {
        // @AF48 After vertical motion, steer both wave and dive down at Y < 108 px and up at Y >= 180 px.
        fetch(m, 0xAF48, 2);  m->y = nz(m, 0x00);
        fetch(m, 0xAF4A, 2);  m->a = nz(m, read8(m, zp_index(m, kf_objY_00B0, m->x)));
        fetch(m, 0xAF4C, 2);  Byte rhs = 0x6C; compare(m, m->a, rhs);
        fetch(m, 0xAF4E, 2);  if (m->a < rhs) return branch(m, 0xAF50, 0xAF55);
        return leave(m, 0xAF50, Fallthrough);
    }

    case 0xAF50: {
        fetch(m, 0xAF50, 2);  m->y = nz(m, m->y + 1);
        fetch(m, 0xAF51, 2);  Byte rhs = 0xB4; compare(m, m->a, rhs);
        fetch(m, 0xAF53, 2);  if (m->a < rhs) return branch(m, 0xAF55, 0xAF5F);
        return leave(m, 0xAF55, Fallthrough);
    }

    case 0xAF55: {
        fetch(m, 0xAF55, 2);  m->a = nz(m, m->y);
        fetch(m, 0xAF56, 3);  write8(m, indexed(m, kf_flyerDiveStep_045A, m->x, true), m->a);
        fetch(m, 0xAF59, 3);  write8(m, indexed(m, kf_flyerDiveDir_0460, m->x, true), m->a);
        fetch(m, 0xAF5C, 3);  write8(m, indexed(m, kf_flyerWaveDir_044A, m->x, true), m->a);
        return leave(m, 0xAF5F, Fallthrough);
    }

    case 0xAF5F: {
        fetch(m, 0xAF5F, 3);  m->a = nz(m, read8(m, indexed(m, kf_flyerMode_0444, m->x, false)));
        fetch(m, 0xAF62, 2);  Byte rhs = 0x04; compare(m, m->a, rhs);
        fetch(m, 0xAF64, 2);  if (m->a >= rhs) return branch(m, 0xAF66, 0xAF7C);
        return leave(m, 0xAF66, Fallthrough);
    }

    case 0xAF66: {
        fetch(m, 0xAF66, 2);  m->a = nz(m, read8(m, zp_index(m, kf_objSlowTimer_003F, m->x)));
        fetch(m, 0xAF68, 2);  if (!(m->p & Zero)) return branch(m, 0xAF6A, 0xAF7D);
        return leave(m, 0xAF6A, Fallthrough);
    }

    case 0xAF6A: {
        fetch(m, 0xAF6A, 2);  m->a = nz(m, read8(m, zp_index(m, kf_rngState_0018, m->x)));
        fetch(m, 0xAF6C, 2);  Byte rhs = 0xE0; compare(m, m->a, rhs);
        fetch(m, 0xAF6E, 2);  if (m->a < rhs) return branch(m, 0xAF70, 0xAF7D);
        return leave(m, 0xAF70, Fallthrough);
    }

    case 0xAF70: {
        fetch(m, 0xAF70, 2);  Byte rhs = 0xF0; compare(m, m->a, rhs);
        fetch(m, 0xAF72, 2);  if (m->a >= rhs) return branch(m, 0xAF74, 0xAF9B);
        return leave(m, 0xAF74, Fallthrough);
    }

    case 0xAF74: {
        fetch(m, 0xAF74, 2);  m->a = nz(m, 0x06);
        fetch(m, 0xAF76, 3);  write8(m, indexed(m, kf_flyerMode_0444, m->x, true), m->a);
        fetch(m, 0xAF79, 2);  m->a = shift_left(m, m->a, false);
        fetch(m, 0xAF7A, 2);  write8(m, zp_index(m, kf_objSlowTimer_003F, m->x), m->a);
        return leave(m, 0xAF7C, Fallthrough);
    }

    case 0xAF7C: {
        fetch(m, 0xAF7C, 2);  read8(m, 0x100 + m->sp); m->pc = pull_pc(m);
        read8(m, m->pc++); return SubReturn;
    }

    case 0xAF7D: {
        fetch(m, 0xAF7D, 2);  m->a = nz(m, read8(m, zp_index(m, kf_objWorldXHi_00DF, m->x)));
        fetch(m, 0xAF7F, 2);  if (m->p & Zero) return branch(m, 0xAF81, 0xAF91);
        return leave(m, 0xAF81, Fallthrough);
    }

    case 0xAF81: {
        fetch(m, 0xAF81, 2);  Byte rhs = 0x03; compare(m, m->a, rhs);
        fetch(m, 0xAF83, 2);  if (m->a != rhs) return branch(m, 0xAF85, 0xAFB2);
        return leave(m, 0xAF85, Fallthrough);
    }

    case 0xAF85: {
        fetch(m, 0xAF85, 2);  m->a = nz(m, read8(m, zp_index(m, kf_objFacing_00C0, m->x)));
        fetch(m, 0xAF87, 2);  if (m->p & Zero) return branch(m, 0xAF89, 0xAFB2);
        return leave(m, 0xAF89, Fallthrough);
    }

    case 0xAF89: {
        fetch(m, 0xAF89, 2);  m->a = nz(m, read8(m, zp_index(m, kf_objWorldX_00CE, m->x)));
        fetch(m, 0xAF8B, 2);  Byte rhs = 0xE0; compare(m, m->a, rhs);
        fetch(m, 0xAF8D, 2);  if (m->a >= rhs) return branch(m, 0xAF8F, 0xAF9B);
        return leave(m, 0xAF8F, Fallthrough);
    }

    case 0xAF8F: {
        fetch(m, 0xAF8F, 2);  if (!(m->p & Carry)) return branch(m, 0xAF91, 0xAFB2);
        return leave(m, 0xAF91, Fallthrough);
    }

    case 0xAF91: {
        fetch(m, 0xAF91, 2);  m->a = nz(m, read8(m, zp_index(m, kf_objFacing_00C0, m->x)));
        fetch(m, 0xAF93, 2);  if (!(m->p & Zero)) return branch(m, 0xAF95, 0xAFB2);
        return leave(m, 0xAF95, Fallthrough);
    }

    case 0xAF95: {
        fetch(m, 0xAF95, 2);  m->a = nz(m, read8(m, zp_index(m, kf_objWorldX_00CE, m->x)));
        fetch(m, 0xAF97, 2);  Byte rhs = 0x40; compare(m, m->a, rhs);
        fetch(m, 0xAF99, 2);  if (m->a >= rhs) return branch(m, 0xAF9B, 0xAFB2);
        return leave(m, 0xAF9B, Fallthrough);
    }

    case 0xAF9B: {
        // @AF9B Start mode 4 with the speed byte at $FF and choose the wave direction using Y = 144 px as the cutoff.
        fetch(m, 0xAF9B, 2);  m->y = nz(m, 0x00);
        fetch(m, 0xAF9D, 2);  m->a = nz(m, read8(m, zp_index(m, kf_objY_00B0, m->x)));
        fetch(m, 0xAF9F, 2);  Byte rhs = 0x90; compare(m, m->a, rhs);
        fetch(m, 0xAFA1, 2);  if (m->a < rhs) return branch(m, 0xAFA3, 0xAFA4);
        return leave(m, 0xAFA3, Fallthrough);
    }

    case 0xAFA3: {
        fetch(m, 0xAFA3, 2);  m->y = nz(m, m->y + 1);
        return leave(m, 0xAFA4, Fallthrough);
    }

    case 0xAFA4: {
        fetch(m, 0xAFA4, 2);  m->a = nz(m, m->y);
        fetch(m, 0xAFA5, 3);  write8(m, indexed(m, kf_flyerWaveDir_044A, m->x, true), m->a);
        fetch(m, 0xAFA8, 2);  m->a = nz(m, 0x04);
        fetch(m, 0xAFAA, 3);  write8(m, indexed(m, kf_flyerMode_0444, m->x, true), m->a);
        fetch(m, 0xAFAD, 2);  m->a = nz(m, 0xFF);
        fetch(m, 0xAFAF, 3);  write8(m, indexed(m, kf_flyerState_0472, m->x, true), m->a);
        return leave(m, 0xAFB2, Fallthrough);
    }

    case 0xAFB2: {
        fetch(m, 0xAFB2, 2);  read8(m, 0x100 + m->sp); m->pc = pull_pc(m);
        read8(m, m->pc++); return SubReturn;
    }

    case kf_FlyerStateInc_AFB3: {
        // @AFB3 Mode 5 adds 10 units to the fractional speed byte and picks a new move on overflow.
        fetch(m, 0xAFB3, 2);  m->a = nz(m, 0x0A);
        fetch(m, 0xAFB5, 2);  m->p &= ~Carry;
        fetch(m, 0xAFB6, 3);  m->a = add_carry(m, read8(m, indexed(m, kf_flyerState_0472, m->x, false)));
        fetch(m, 0xAFB9, 3);  write8(m, indexed(m, kf_flyerState_0472, m->x, true), m->a);
        fetch(m, 0xAFBC, 2);  if (m->p & Carry) return branch(m, 0xAFBE, kf_FlyerCheckMode5_AFCB);
        return leave(m, 0xAFBE, Fallthrough);
    }

    case 0xAFBE: {
        fetch(m, 0xAFBE, 2);  if (!(m->p & Carry)) return branch(m, kf_FlyerStateDec_AFC0, kf_FlyerWalk_AFE1);
        return leave(m, kf_FlyerStateDec_AFC0, Fallthrough);
    }

    case kf_FlyerStateDec_AFC0: {
        // @AFC0 Mode 4 subtracts 10 units from the fractional speed byte until a borrow triggers the turn.
        fetch(m, 0xAFC0, 3);  m->a = nz(m, read8(m, indexed(m, kf_flyerState_0472, m->x, false)));
        fetch(m, 0xAFC3, 2);  m->p |= Carry;
        fetch(m, 0xAFC4, 2);  m->a = add_carry(m, (Byte)~0x0A);
        fetch(m, 0xAFC6, 3);  write8(m, indexed(m, kf_flyerState_0472, m->x, true), m->a);
        fetch(m, 0xAFC9, 2);  if (m->p & Carry) return branch(m, kf_FlyerCheckMode5_AFCB, kf_FlyerWalk_AFE1);
        return leave(m, kf_FlyerCheckMode5_AFCB, Fallthrough);
    }

    case kf_FlyerCheckMode5_AFCB: {
        // @AFCB On leaving mode 4, reverse facing and copy the new facing bit into the speed byte for mode 5.
        fetch(m, 0xAFCB, 2);  m->a = nz(m, 0x05);
        fetch(m, 0xAFCD, 3);  Byte rhs = read8(m, indexed(m, kf_flyerMode_0444, m->x, false)); compare(m, m->a, rhs);
        fetch(m, 0xAFD0, 2);  if (m->a != rhs) return branch(m, 0xAFD2, 0xAFD5);
        return leave(m, 0xAFD2, Fallthrough);
    }

    case 0xAFD2: {
        fetch(m, 0xAFD2, 3);  return leave(m, kf_FlyerPickMove_AEAB, Jump);
    }

    case 0xAFD5: {
        fetch(m, 0xAFD5, 3);  write8(m, indexed(m, kf_flyerMode_0444, m->x, true), m->a);
        fetch(m, 0xAFD8, 2);  m->a = nz(m, read8(m, zp_index(m, kf_objFacing_00C0, m->x)));
        fetch(m, 0xAFDA, 2);  m->a = nz(m, m->a ^ 0x01);
        fetch(m, 0xAFDC, 2);  write8(m, zp_index(m, kf_objFacing_00C0, m->x), m->a);
        fetch(m, 0xAFDE, 3);  write8(m, indexed(m, kf_flyerState_0472, m->x, true), m->a);
        return leave(m, kf_FlyerWalk_AFE1, Fallthrough);
    }

    case kf_FlyerWalk_AFE1: {
        // @AFE1 Use A as the entire fractional X speed with no whole pixel, then add a 3/4 px vertical wave step.
        fetch(m, 0xAFE1, 2);  m->y = nz(m, 0x00);
        fetch(m, 0xAFE3, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0xAFE5); read8(m, 0xAFE5);
        return leave(m, kf_WalkStep_B208, Call); /* resumes at 0xAFE6 unless redirected */
    }

    case 0xAFE6: {
        fetch(m, 0xAFE6, 2);  m->y = nz(m, 0x00);
        fetch(m, 0xAFE8, 2);  m->a = nz(m, 0xC0);
        return leave(m, kf_AddFlyerWave_AFEA, Fallthrough);
    }

    case kf_AddFlyerWave_AFEA: {
        // @AFEA On fractional carry, add or subtract 1 px from the signed Y step already supplied by the caller.
        fetch(m, 0xAFEA, 2);  m->p &= ~Carry;
        fetch(m, 0xAFEB, 3);  m->a = add_carry(m, read8(m, indexed(m, kf_flyerWaveFrac_046C, m->x, false)));
        fetch(m, 0xAFEE, 3);  write8(m, indexed(m, kf_flyerWaveFrac_046C, m->x, true), m->a);
        fetch(m, 0xAFF1, 2);  if (!(m->p & Carry)) return branch(m, 0xAFF3, 0xAFFB);
        return leave(m, 0xAFF3, Fallthrough);
    }

    case 0xAFF3: {
        fetch(m, 0xAFF3, 2);  m->y = nz(m, m->y + 1);
        fetch(m, 0xAFF4, 3);  m->a = nz(m, read8(m, indexed(m, kf_flyerWaveDir_044A, m->x, false)));
        fetch(m, 0xAFF7, 2);  if (m->p & Zero) return branch(m, 0xAFF9, 0xAFFB);
        return leave(m, 0xAFF9, Fallthrough);
    }

    case 0xAFF9: {
        fetch(m, 0xAFF9, 2);  m->y = nz(m, m->y - 1);
        fetch(m, 0xAFFA, 2);  m->y = nz(m, m->y - 1);
        return leave(m, 0xAFFB, Fallthrough);
    }

    case 0xAFFB: {
        fetch(m, 0xAFFB, 3);  return leave(m, kf_AddObjYFromY_B23F, Jump);
    }

    case kf_FlyerStateHover_AFFE: {
        // @AFFE Hold world X fixed and feed 0 px or 2 px into the wave. Change moves on timeout or a dive reversal.
        fetch(m, 0xAFFE, 2);  m->a = nz(m, read8(m, zp_index(m, kf_objSlowTimer_003F, m->x)));
        fetch(m, 0xB000, 2);  if (m->p & Zero) return branch(m, 0xB002, 0xB017);
        return leave(m, 0xB002, Fallthrough);
    }

    case 0xB002: {
        fetch(m, 0xB002, 3);  m->a = nz(m, read8(m, indexed(m, kf_flyerDiveDir_0460, m->x, false)));
        fetch(m, 0xB005, 2);  write8(m, 0x0003, m->a);
        fetch(m, 0xB007, 2);  m->a = nz(m, read8(m, kf_frameCounter_0049));
        fetch(m, 0xB009, 2);  m->a = nz(m, m->a & 0x02);
        fetch(m, 0xB00B, 2);  write8(m, 0x000A, m->a);
        fetch(m, 0xB00D, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0xB00F); read8(m, 0xB00F);
        return leave(m, kf_MoveFlyer_AEDB, Call); /* resumes at 0xB010 unless redirected */
    }

    case 0xB010: {
        fetch(m, 0xB010, 3);  m->a = nz(m, read8(m, indexed(m, kf_flyerDiveDir_0460, m->x, false)));
        fetch(m, 0xB013, 2);  Byte rhs = read8(m, 0x0003); compare(m, m->a, rhs);
        fetch(m, 0xB015, 2);  if (m->a == rhs) return branch(m, 0xB017, kf_AnimateFlip2Done_B055);
        return leave(m, 0xB017, Fallthrough);
    }

    case 0xB017: {
        fetch(m, 0xB017, 3);  return leave(m, kf_FlyerPickMove_AEAB, Jump);
    }

    case kf_MissileBackHandler_B01A: {
        // @B01A Step first. On the target page, burst at X > target going right or X <= target going left.
        fetch(m, 0xB01A, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0xB01C); read8(m, 0xB01C);
        return leave(m, kf_WalkStepNormal_B204, Call); /* resumes at 0xB01D unless redirected */
    }

    case 0xB01D: {
        fetch(m, 0xB01D, 2);  m->a = nz(m, read8(m, zp_index(m, kf_objFacing_00C0, m->x)));
        fetch(m, 0xB01F, 2);  if (m->p & Zero) return branch(m, 0xB021, 0xB031);
        return leave(m, 0xB021, Fallthrough);
    }

    case 0xB021: {
        fetch(m, 0xB021, 3);  m->a = nz(m, read8(m, indexed(m, kf_missileTargetXHi_04FB, m->x, false)));
        fetch(m, 0xB024, 2);  Byte rhs = read8(m, zp_index(m, kf_objWorldXHi_00DF, m->x)); compare(m, m->a, rhs);
        fetch(m, 0xB026, 2);  if (m->a != rhs) return branch(m, 0xB028, kf_AnimateFlip2_B049);
        return leave(m, 0xB028, Fallthrough);
    }

    case 0xB028: {
        fetch(m, 0xB028, 3);  m->a = nz(m, read8(m, indexed(m, kf_missileTargetX_04F6, m->x, false)));
        fetch(m, 0xB02B, 2);  Byte rhs = read8(m, zp_index(m, kf_objWorldX_00CE, m->x)); compare(m, m->a, rhs);
        fetch(m, 0xB02D, 2);  if (m->a < rhs) return branch(m, 0xB02F, 0xB03F);
        return leave(m, 0xB02F, Fallthrough);
    }

    case 0xB02F: {
        fetch(m, 0xB02F, 2);  if (m->p & Carry) return branch(m, 0xB031, kf_AnimateFlip2_B049);
        return leave(m, 0xB031, Fallthrough);
    }

    case 0xB031: {
        fetch(m, 0xB031, 3);  m->a = nz(m, read8(m, indexed(m, kf_missileTargetXHi_04FB, m->x, false)));
        fetch(m, 0xB034, 2);  Byte rhs = read8(m, zp_index(m, kf_objWorldXHi_00DF, m->x)); compare(m, m->a, rhs);
        fetch(m, 0xB036, 2);  if (m->a != rhs) return branch(m, 0xB038, kf_AnimateFlip2_B049);
        return leave(m, 0xB038, Fallthrough);
    }

    case 0xB038: {
        fetch(m, 0xB038, 3);  m->a = nz(m, read8(m, indexed(m, kf_missileTargetX_04F6, m->x, false)));
        fetch(m, 0xB03B, 2);  Byte rhs = read8(m, zp_index(m, kf_objWorldX_00CE, m->x)); compare(m, m->a, rhs);
        fetch(m, 0xB03D, 2);  if (m->a >= rhs) return branch(m, 0xB03F, kf_AnimateFlip2_B049);
        return leave(m, 0xB03F, Fallthrough);
    }

    case 0xB03F: {
        fetch(m, 0xB03F, 2);  m->a = nz(m, 0x01);
        fetch(m, 0xB041, 2);  write8(m, kf_sq1SfxQueue_00FF, m->a);
        fetch(m, 0xB043, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0xB045); read8(m, 0xB045);
        return leave(m, kf_SpawnEffect_B8CD, Call); /* resumes at 0xB046 unless redirected */
    }

    case 0xB046: {
        fetch(m, 0xB046, 3);  return leave(m, kf_FreeObject_B243, Jump);
    }

    case kf_AnimateFlip2_B049: {
        // @B049 Toggle pose bit 1 only when both low frame bits are clear.
        fetch(m, 0xB049, 2);  m->a = nz(m, read8(m, kf_frameCounter_0049));
        fetch(m, 0xB04B, 2);  m->a = nz(m, m->a & 0x03);
        fetch(m, 0xB04D, 2);  if (!(m->p & Zero)) return branch(m, 0xB04F, kf_AnimateFlip2Done_B055);
        return leave(m, 0xB04F, Fallthrough);
    }

    case 0xB04F: {
        fetch(m, 0xB04F, 2);  m->a = nz(m, read8(m, zp_index(m, kf_objPose_00B7, m->x)));
        fetch(m, 0xB051, 2);  m->a = nz(m, m->a ^ 0x02);
        fetch(m, 0xB053, 2);  write8(m, zp_index(m, kf_objPose_00B7, m->x), m->a);
        return leave(m, kf_AnimateFlip2Done_B055, Fallthrough);
    }

    case kf_AnimateFlip2Done_B055: {
        // @B055 Share this exit with a hovering flyer that kept its dive direction and a burst object still falling.
        fetch(m, 0xB055, 2);  read8(m, 0x100 + m->sp); m->pc = pull_pc(m);
        read8(m, m->pc++); return SubReturn;
    }

    case kf_BurstObjHandler_B056: {
        // @B056 At Y >= 120 px, wobble for 16 slow ticks before launching 3 fragments from 4 px left of the object.
        fetch(m, 0xB056, 3);  m->a = nz(m, read8(m, indexed(m, kf_objSubStep_0478, m->x, false)));
        fetch(m, 0xB059, 2);  if (!(m->p & Zero)) return branch(m, 0xB05B, 0xB069);
        return leave(m, 0xB05B, Fallthrough);
    }

    case 0xB05B: {
        fetch(m, 0xB05B, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0xB05D); read8(m, 0xB05D);
        return leave(m, kf_SinkObject_B231, Call); /* resumes at 0xB05E unless redirected */
    }

    case 0xB05E: {
        fetch(m, 0xB05E, 2);  Byte rhs = 0x78; compare(m, m->a, rhs);
        fetch(m, 0xB060, 2);  if (m->a < rhs) return branch(m, 0xB062, kf_AnimateFlip2Done_B055);
        return leave(m, 0xB062, Fallthrough);
    }

    case 0xB062: {
        fetch(m, 0xB062, 2);  m->a = nz(m, 0x10);
        fetch(m, 0xB064, 2);  write8(m, zp_index(m, kf_objSlowTimer_003F, m->x), m->a);
        fetch(m, 0xB066, 3);  { Word at = indexed(m, kf_objSubStep_0478, m->x, true); Byte old = modify(m, at); write8(m, at, nz(m, old + 1)); }
        return leave(m, 0xB069, Fallthrough);
    }

    case 0xB069: {
        fetch(m, 0xB069, 2);  m->a = nz(m, read8(m, zp_index(m, kf_objSlowTimer_003F, m->x)));
        fetch(m, 0xB06B, 2);  if (!(m->p & Zero)) return branch(m, 0xB06D, 0xB0A7);
        return leave(m, 0xB06D, Fallthrough);
    }

    case 0xB06D: {
        fetch(m, 0xB06D, 2);  m->a = nz(m, 0x01);
        fetch(m, 0xB06F, 2);  write8(m, kf_sq1SfxQueue_00FF, m->a);
        fetch(m, 0xB071, 2);  m->y = nz(m, 0x02);
        return leave(m, 0xB073, Fallthrough);
    }

    case 0xB073: {
        fetch(m, 0xB073, 2);  m->a = nz(m, read8(m, zp_index(m, kf_objWorldXHi_00DF, m->x)));
        fetch(m, 0xB075, 2);  write8(m, 0x0000, m->a);
        fetch(m, 0xB077, 2);  m->a = nz(m, read8(m, zp_index(m, kf_objWorldX_00CE, m->x)));
        fetch(m, 0xB079, 2);  m->p |= Carry;
        fetch(m, 0xB07A, 2);  m->a = add_carry(m, (Byte)~0x04);
        fetch(m, 0xB07C, 3);  write8(m, indexed(m, 0x00D9, m->y, true), m->a);
        fetch(m, 0xB07F, 2);  if (m->p & Carry) return branch(m, 0xB081, 0xB083);
        return leave(m, 0xB081, Fallthrough);
    }

    case 0xB081: {
        fetch(m, 0xB081, 2);  { Word at = 0x0000; Byte old = modify(m, at); write8(m, at, nz(m, old - 1)); }
        return leave(m, 0xB083, Fallthrough);
    }

    case 0xB083: {
        fetch(m, 0xB083, 2);  m->a = nz(m, read8(m, 0x0000));
        fetch(m, 0xB085, 3);  write8(m, indexed(m, 0x00EA, m->y, true), m->a);
        fetch(m, 0xB088, 2);  m->a = nz(m, read8(m, zp_index(m, kf_objY_00B0, m->x)));
        fetch(m, 0xB08A, 3);  write8(m, indexed(m, kf_fragmentY_0421, m->y, true), m->a);
        fetch(m, 0xB08D, 2);  m->a = nz(m, 0x01);
        fetch(m, 0xB08F, 3);  write8(m, indexed(m, kf_fragmentActive_0430, m->y, true), m->a);
        fetch(m, 0xB092, 3);  m->a = nz(m, read8(m, indexed(m, kf_FragmentVelA_A28B, m->y, false)));
        fetch(m, 0xB095, 3);  write8(m, indexed(m, kf_fragmentSpeedX_0424, m->y, true), m->a);
        fetch(m, 0xB098, 3);  m->a = nz(m, read8(m, indexed(m, kf_FragmentVelB_A28E, m->y, false)));
        fetch(m, 0xB09B, 3);  write8(m, indexed(m, kf_fragmentSpeedY_0427, m->y, true), m->a);
        fetch(m, 0xB09E, 2);  m->y = nz(m, m->y - 1);
        fetch(m, 0xB09F, 2);  if (!(m->p & Negative)) return branch(m, 0xB0A1, 0xB073);
        return leave(m, 0xB0A1, Fallthrough);
    }

    case 0xB0A1: {
        fetch(m, 0xB0A1, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0xB0A3); read8(m, 0xB0A3);
        return leave(m, kf_SpawnEffect_B8CD, Call); /* resumes at 0xB0A4 unless redirected */
    }

    case 0xB0A4: {
        fetch(m, 0xB0A4, 3);  return leave(m, kf_FreeObject_B243, Jump);
    }

    case 0xB0A7: {
        fetch(m, 0xB0A7, 3);  m->a = nz(m, read8(m, indexed(m, kf_burstWobble_03FC, m->x, false)));
        fetch(m, 0xB0AA, 2);  if (!(m->p & Zero)) return branch(m, 0xB0AC, 0xB0C8);
        return leave(m, 0xB0AC, Fallthrough);
    }

    case 0xB0AC: {
        fetch(m, 0xB0AC, 2);  m->a = nz(m, 0x03);
        fetch(m, 0xB0AE, 3);  write8(m, indexed(m, kf_burstWobble_03FC, m->x, true), m->a);
        fetch(m, 0xB0B1, 2);  m->a = nz(m, read8(m, zp_index(m, 0x0019, m->x)));
        fetch(m, 0xB0B3, 2);  m->a = nz(m, m->a & 0x10);
        fetch(m, 0xB0B5, 2);  write8(m, 0x0000, m->a);
        fetch(m, 0xB0B7, 2);  m->a = nz(m, read8(m, zp_index(m, kf_objFacing_00C0, m->x)));
        fetch(m, 0xB0B9, 2);  m->a = nz(m, m->a & 0x10);
        fetch(m, 0xB0BB, 2);  if (!(m->p & Zero)) return branch(m, 0xB0BD, 0xB0C3);
        return leave(m, 0xB0BD, Fallthrough);
    }

    case 0xB0BD: {
        fetch(m, 0xB0BD, 2);  m->a = nz(m, read8(m, 0x0000));
        fetch(m, 0xB0BF, 2);  m->a = nz(m, m->a | 0x20);
        fetch(m, 0xB0C1, 2);  write8(m, 0x0000, m->a);
        return leave(m, 0xB0C3, Fallthrough);
    }

    case 0xB0C3: {
        fetch(m, 0xB0C3, 2);  m->a = nz(m, read8(m, 0x0000));
        fetch(m, 0xB0C5, 3);  return leave(m, 0xB0CE, Jump);
    }

    case 0xB0C8: {
        fetch(m, 0xB0C8, 2);  Byte rhs = 0x01; compare(m, m->a, rhs);
        fetch(m, 0xB0CA, 2);  if (m->a != rhs) return branch(m, 0xB0CC, 0xB0D2);
        return leave(m, 0xB0CC, Fallthrough);
    }

    case 0xB0CC: {
        fetch(m, 0xB0CC, 2);  m->a = nz(m, 0x01);
        return leave(m, 0xB0CE, Fallthrough);
    }

    case 0xB0CE: {
        fetch(m, 0xB0CE, 2);  m->a = nz(m, m->a ^ read8(m, zp_index(m, kf_objFacing_00C0, m->x)));
        fetch(m, 0xB0D0, 2);  write8(m, zp_index(m, kf_objFacing_00C0, m->x), m->a);
        return leave(m, 0xB0D2, Fallthrough);
    }

    case 0xB0D2: {
        fetch(m, 0xB0D2, 2);  m->y = nz(m, 0x01);
        fetch(m, 0xB0D4, 2);  m->a = nz(m, read8(m, zp_index(m, kf_objFacing_00C0, m->x)));
        fetch(m, 0xB0D6, 2);  m->a = nz(m, m->a & 0x10);
        fetch(m, 0xB0D8, 2);  if (!(m->p & Zero)) return branch(m, 0xB0DA, 0xB0E6);
        return leave(m, 0xB0DA, Fallthrough);
    }

    case 0xB0DA: {
        fetch(m, 0xB0DA, 2);  m->a = nz(m, read8(m, zp_index(m, kf_objFacing_00C0, m->x)));
        fetch(m, 0xB0DC, 2);  m->a = nz(m, m->a & 0x20);
        fetch(m, 0xB0DE, 2);  if (!(m->p & Zero)) return branch(m, 0xB0E0, 0xB0E2);
        return leave(m, 0xB0E0, Fallthrough);
    }

    case 0xB0E0: {
        fetch(m, 0xB0E0, 2);  m->y = nz(m, 0xFF);
        return leave(m, 0xB0E2, Fallthrough);
    }

    case 0xB0E2: {
        fetch(m, 0xB0E2, 2);  m->a = nz(m, m->y);
        fetch(m, 0xB0E3, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0xB0E5); read8(m, 0xB0E5);
        return leave(m, kf_AddObjY_C7A5, Call); /* resumes at 0xB0E6 unless redirected */
    }

    case 0xB0E6: {
        fetch(m, 0xB0E6, 2);  m->y = nz(m, 0x01);
        fetch(m, 0xB0E8, 3);  m->a = nz(m, read8(m, indexed(m, kf_burstWobble_03FC, m->x, false)));
        fetch(m, 0xB0EB, 2);  m->a = shift_right(m, m->a, false);
        fetch(m, 0xB0EC, 2);  m->a = nz(m, m->a ^ read8(m, zp_index(m, kf_objFacing_00C0, m->x)));
        fetch(m, 0xB0EE, 2);  m->a = nz(m, m->a & 0x01);
        fetch(m, 0xB0F0, 2);  if (m->p & Zero) return branch(m, 0xB0F2, 0xB0F4);
        return leave(m, 0xB0F2, Fallthrough);
    }

    case 0xB0F2: {
        fetch(m, 0xB0F2, 2);  m->y = nz(m, 0xFF);
        return leave(m, 0xB0F4, Fallthrough);
    }

    case 0xB0F4: {
        fetch(m, 0xB0F4, 2);  m->a = nz(m, m->y);
        fetch(m, 0xB0F5, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0xB0F7); read8(m, 0xB0F7);
        return leave(m, kf_AddObjWorldX_B220, Call); /* resumes at 0xB0F8 unless redirected */
    }

    case 0xB0F8: {
        fetch(m, 0xB0F8, 2);  m->a = nz(m, 0x00);
        fetch(m, 0xB0FA, 3);  { Word at = indexed(m, kf_burstWobble_03FC, m->x, true); Byte old = modify(m, at); write8(m, at, nz(m, old - 1)); }
        fetch(m, 0xB0FD, 2);  if (!(m->p & Negative)) return branch(m, 0xB0FF, 0xB102);
        return leave(m, 0xB0FF, Fallthrough);
    }

    case 0xB0FF: {
        fetch(m, 0xB0FF, 3);  write8(m, indexed(m, kf_burstWobble_03FC, m->x, true), m->a);
        return leave(m, 0xB102, Fallthrough);
    }

    case 0xB102: {
        fetch(m, 0xB102, 2);  read8(m, 0x100 + m->sp); m->pc = pull_pc(m);
        read8(m, m->pc++); return SubReturn;
    }

    case kf_DragonHandler_B103: {
        // @B103 Wait for both timers to clear unless negative health in mode 3 starts the retreat early.
        fetch(m, 0xB103, 3);  m->y = nz(m, read8(m, indexed(m, kf_objMode_04B8, m->x, false)));
        fetch(m, 0xB106, 2);  m->a = nz(m, read8(m, zp_index(m, kf_objSlowTimer_003F, m->x)));
        fetch(m, 0xB108, 2);  m->a = nz(m, m->a | read8(m, zp_index(m, kf_objActTimer_002B, m->x)));
        fetch(m, 0xB10A, 2);  if (!(m->p & Zero)) return branch(m, 0xB10C, 0xB12F);
        return leave(m, 0xB10C, Fallthrough);
    }

    case 0xB10C: {
        fetch(m, 0xB10C, 2);  m->a = nz(m, read8(m, zp_index(m, kf_objStep_00C7, m->x)));
        fetch(m, 0xB10E, 2);  if (m->p & Zero) return branch(m, 0xB110, 0xB142);
        return leave(m, 0xB110, Fallthrough);
    }

    case 0xB110: {
        fetch(m, 0xB110, 2);  m->a = nz(m, 0x05);
        fetch(m, 0xB112, 2);  write8(m, zp_index(m, kf_objActTimer_002B, m->x), m->a);
        fetch(m, 0xB114, 2);  Byte rhs = 0x06; compare(m, m->y, rhs);
        fetch(m, 0xB116, 2);  if (m->y == rhs) return branch(m, 0xB118, 0xB11F);
        return leave(m, 0xB118, Fallthrough);
    }

    case 0xB118: {
        fetch(m, 0xB118, 2);  Byte rhs = 0x05; compare(m, m->y, rhs);
        fetch(m, 0xB11A, 2);  if (m->y == rhs) return branch(m, 0xB11C, 0xB148);
        return leave(m, 0xB11C, Fallthrough);
    }

    case 0xB11C: {
        fetch(m, 0xB11C, 3);  return leave(m, 0xB15D, Jump);
    }

    case 0xB11F: {
        fetch(m, 0xB11F, 2);  { Word at = zp_index(m, kf_objStep_00C7, m->x); Byte old = modify(m, at); write8(m, at, nz(m, old - 1)); }
        fetch(m, 0xB121, 2);  m->a = nz(m, read8(m, zp_index(m, kf_objStep_00C7, m->x)));
        fetch(m, 0xB123, 2);  if (m->p & Zero) return branch(m, 0xB125, 0xB12C);
        return leave(m, 0xB125, Fallthrough);
    }

    case 0xB125: {
        fetch(m, 0xB125, 2);  Byte rhs = 0x04; compare(m, m->a, rhs);
        fetch(m, 0xB127, 2);  if (m->a != rhs) return branch(m, 0xB129, 0xB15C);
        return leave(m, 0xB129, Fallthrough);
    }

    case 0xB129: {
        fetch(m, 0xB129, 3);  return leave(m, kf_HideObject_B1C9, Jump);
    }

    case 0xB12C: {
        fetch(m, 0xB12C, 3);  return leave(m, kf_FreeObject_B243, Jump);
    }

    case 0xB12F: {
        fetch(m, 0xB12F, 2);  Byte rhs = 0x06; compare(m, m->y, rhs);
        fetch(m, 0xB131, 2);  if (m->y == rhs) return branch(m, 0xB133, 0xB15C);
        return leave(m, 0xB133, Fallthrough);
    }

    case 0xB133: {
        fetch(m, 0xB133, 3);  m->a = nz(m, read8(m, indexed(m, kf_objHealth_04A0, m->x, false)));
        fetch(m, 0xB136, 2);  if (!(m->p & Negative)) return branch(m, 0xB138, 0xB15C);
        return leave(m, 0xB138, Fallthrough);
    }

    case 0xB138: {
        fetch(m, 0xB138, 2);  Byte rhs = 0x03; compare(m, m->y, rhs);
        fetch(m, 0xB13A, 2);  if (m->y != rhs) return branch(m, 0xB13C, 0xB15C);
        return leave(m, 0xB13C, Fallthrough);
    }

    case 0xB13C: {
        fetch(m, 0xB13C, 2);  m->a = nz(m, 0x00);
        fetch(m, 0xB13E, 2);  write8(m, zp_index(m, kf_objSlowTimer_003F, m->x), m->a);
        fetch(m, 0xB140, 2);  if (m->p & Zero) return branch(m, 0xB142, 0xB16C);
        return leave(m, 0xB142, Fallthrough);
    }

    case 0xB142: {
        fetch(m, 0xB142, 3);  m->a = nz(m, read8(m, indexed(m, kf_DragonStepCount_A1D1, m->y, false)));
        fetch(m, 0xB145, 2);  write8(m, zp_index(m, kf_objStep_00C7, m->x), m->a);
        fetch(m, 0xB147, 2);  read8(m, 0x100 + m->sp); m->pc = pull_pc(m);
        read8(m, m->pc++); return SubReturn;
    }

    case 0xB148: {
        fetch(m, 0xB148, 2);  { Word at = zp_index(m, kf_objStep_00C7, m->x); Byte old = modify(m, at); write8(m, at, nz(m, old - 1)); }
        fetch(m, 0xB14A, 2);  m->a = nz(m, read8(m, zp_index(m, kf_objStep_00C7, m->x)));
        fetch(m, 0xB14C, 2);  if (m->p & Zero) return branch(m, 0xB14E, 0xB153);
        return leave(m, 0xB14E, Fallthrough);
    }

    case 0xB14E: {
        fetch(m, 0xB14E, 2);  Byte rhs = 0x03; compare(m, m->a, rhs);
        fetch(m, 0xB150, 2);  if (m->a == rhs) return branch(m, 0xB152, kf_ShowObject_B1A1);
        return leave(m, 0xB152, Fallthrough);
    }

    case 0xB152: {
        fetch(m, 0xB152, 2);  read8(m, 0x100 + m->sp); m->pc = pull_pc(m);
        read8(m, m->pc++); return SubReturn;
    }

    case 0xB153: {
        fetch(m, 0xB153, 2);  m->a = nz(m, 0x03);
        fetch(m, 0xB155, 3);  write8(m, indexed(m, kf_objMode_04B8, m->x, true), m->a);
        fetch(m, 0xB158, 2);  m->a = nz(m, 0x02);
        fetch(m, 0xB15A, 2);  write8(m, zp_index(m, kf_objSlowTimer_003F, m->x), m->a);
        return leave(m, 0xB15C, Fallthrough);
    }

    case 0xB15C: {
        fetch(m, 0xB15C, 2);  read8(m, 0x100 + m->sp); m->pc = pull_pc(m);
        read8(m, m->pc++); return SubReturn;
    }

    case 0xB15D: {
        fetch(m, 0xB15D, 2);  m->y = nz(m, read8(m, zp_index(m, kf_objStep_00C7, m->x)));
        fetch(m, 0xB15F, 3);  m->a = nz(m, read8(m, indexed(m, kf_DragonStepTime_A226, m->y, false)));
        fetch(m, 0xB162, 2);  write8(m, zp_index(m, kf_objActTimer_002B, m->x), m->a);
        fetch(m, 0xB164, 2);  { Word at = zp_index(m, kf_objStep_00C7, m->x); Byte old = modify(m, at); write8(m, at, nz(m, old - 1)); }
        fetch(m, 0xB166, 2);  if (!(m->p & Zero)) return branch(m, 0xB168, kf_DragonDone_B175);
        return leave(m, 0xB168, Fallthrough);
    }

    case 0xB168: {
        fetch(m, 0xB168, 2);  m->a = nz(m, 0x03);
        fetch(m, 0xB16A, 2);  write8(m, zp_index(m, kf_objSlowTimer_003F, m->x), m->a);
        return leave(m, 0xB16C, Fallthrough);
    }

    case 0xB16C: {
        fetch(m, 0xB16C, 2);  m->a = nz(m, 0x06);
        fetch(m, 0xB16E, 3);  write8(m, indexed(m, kf_objMode_04B8, m->x, true), m->a);
        fetch(m, 0xB171, 2);  m->a = nz(m, 0x00);
        fetch(m, 0xB173, 2);  write8(m, zp_index(m, kf_objStep_00C7, m->x), m->a);
        return leave(m, kf_DragonDone_B175, Fallthrough);
    }

    case kf_DragonDone_B175: {
        // @B175 End the dragon step here. A falling ball also takes this exit while its updated Y is below 170 px.
        fetch(m, 0xB175, 2);  read8(m, 0x100 + m->sp); m->pc = pull_pc(m);
        read8(m, m->pc++); return SubReturn;
    }

    case kf_DragonBallHandler_B176: {
        // @B176 Apply the fall before checking Y so landing at exactly 170 px opens the ball immediately.
        fetch(m, 0xB176, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0xB178); read8(m, 0xB178);
        return leave(m, kf_SinkObject_B231, Call); /* resumes at 0xB179 unless redirected */
    }

    case 0xB179: {
        fetch(m, 0xB179, 2);  Byte rhs = 0xAA; compare(m, m->a, rhs);
        fetch(m, 0xB17B, 2);  if (m->a < rhs) return branch(m, kf_DragonBallOpen_B17D, kf_DragonDone_B175);
        return leave(m, kf_DragonBallOpen_B17D, Fallthrough);
    }

    case kf_DragonBallOpen_B17D: {
        // @B17D Reuse the ball or Wizard missile slot for a hidden type $0E dragon at Y = 137 px with 7 steps in mode 5.
        fetch(m, 0xB17D, 2);  m->a = nz(m, 0x01);
        fetch(m, 0xB17F, 2);  write8(m, kf_sq1SfxQueue_00FF, m->a);
        fetch(m, 0xB181, 2);  m->a = shift_right(m, m->a, false);
        fetch(m, 0xB182, 2);  write8(m, zp_index(m, kf_objPose_00B7, m->x), m->a);
        fetch(m, 0xB184, 2);  m->a = nz(m, 0x0E);
        fetch(m, 0xB186, 2);  write8(m, zp_index(m, kf_objType_0087, m->x), m->a);
        fetch(m, 0xB188, 2);  m->a = shift_right(m, m->a, false);
        fetch(m, 0xB189, 2);  write8(m, zp_index(m, kf_objStep_00C7, m->x), m->a);
        fetch(m, 0xB18B, 2);  m->a = nz(m, 0x05);
        fetch(m, 0xB18D, 3);  write8(m, indexed(m, kf_objMode_04B8, m->x, true), m->a);
        fetch(m, 0xB190, 2);  m->a = nz(m, 0x89);
        fetch(m, 0xB192, 2);  if (!(m->p & Zero)) return branch(m, kf_PotHandler_B194, kf_HideObjectAtY_B1C7);
        return leave(m, kf_PotHandler_B194, Fallthrough);
    }

    case kf_PotHandler_B194: {
        // @B194 Once the landing timer expires, clear the step and advance from type $0F to snake type $10 in place.
        fetch(m, 0xB194, 3);  m->a = nz(m, read8(m, indexed(m, kf_objSubStep_0478, m->x, false)));
        fetch(m, 0xB197, 2);  if (m->p & Zero) return branch(m, 0xB199, kf_PotFall_B1AD);
        return leave(m, 0xB199, Fallthrough);
    }

    case 0xB199: {
        fetch(m, 0xB199, 2);  m->a = nz(m, read8(m, zp_index(m, kf_objActTimer_002B, m->x)));
        fetch(m, 0xB19B, 2);  if (!(m->p & Zero)) return branch(m, 0xB19D, kf_HideObjectDone_B1CF);
        return leave(m, 0xB19D, Fallthrough);
    }

    case 0xB19D: {
        fetch(m, 0xB19D, 2);  write8(m, zp_index(m, kf_objStep_00C7, m->x), m->a);
        fetch(m, 0xB19F, 2);  { Word at = zp_index(m, kf_objType_0087, m->x); Byte old = modify(m, at); write8(m, at, nz(m, old + 1)); }
        return leave(m, kf_ShowObject_B1A1, Fallthrough);
    }

    case kf_ShowObject_B1A1: {
        // @B1A1 Clear state bit 3 to restore the main sprite, then refresh facing from the saved side.
        fetch(m, 0xB1A1, 2);  m->a = nz(m, read8(m, zp_index(m, kf_objState_0080, m->x)));
        fetch(m, 0xB1A3, 2);  m->a = nz(m, m->a & 0xF7);
        fetch(m, 0xB1A5, 2);  write8(m, zp_index(m, kf_objState_0080, m->x), m->a);
        return leave(m, kf_FacePlayer_B1A7, Fallthrough);
    }

    case kf_FacePlayer_B1A7: {
        // @B1A7 Copy the saved side. A tie faces right because the side test at $BA25 includes equality.
        fetch(m, 0xB1A7, 3);  m->a = nz(m, read8(m, indexed(m, kf_objLeftOfPlayer_04EA, m->x, false)));
        fetch(m, 0xB1AA, 2);  write8(m, zp_index(m, kf_objFacing_00C0, m->x), m->a);
        fetch(m, 0xB1AC, 2);  read8(m, 0x100 + m->sp); m->pc = pull_pc(m);
        read8(m, m->pc++); return SubReturn;
    }

    case kf_PotFall_B1AD: {
        // @B1AD At Y >= 170 px, snap the pot to Y = 168 px and start a 14-tick wait with the main sprite hidden.
        fetch(m, 0xB1AD, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0xB1AF); read8(m, 0xB1AF);
        return leave(m, kf_SinkObject_B231, Call); /* resumes at 0xB1B0 unless redirected */
    }

    case 0xB1B0: {
        fetch(m, 0xB1B0, 2);  Byte rhs = 0xAA; compare(m, m->a, rhs);
        fetch(m, 0xB1B2, 2);  if (m->a < rhs) return branch(m, 0xB1B4, kf_HideObjectDone_B1CF);
        return leave(m, 0xB1B4, Fallthrough);
    }

    case 0xB1B4: {
        fetch(m, 0xB1B4, 2);  m->a = nz(m, 0x02);
        fetch(m, 0xB1B6, 2);  write8(m, kf_sq1SfxQueue_00FF, m->a);
        fetch(m, 0xB1B8, 2);  m->a = shift_right(m, m->a, false);
        fetch(m, 0xB1B9, 2);  write8(m, zp_index(m, kf_objStep_00C7, m->x), m->a);
        fetch(m, 0xB1BB, 3);  write8(m, indexed(m, kf_objMode_04B8, m->x, true), m->a);
        fetch(m, 0xB1BE, 3);  write8(m, indexed(m, kf_objSubStep_0478, m->x, true), m->a);
        fetch(m, 0xB1C1, 2);  m->a = nz(m, 0x0E);
        fetch(m, 0xB1C3, 2);  write8(m, zp_index(m, kf_objActTimer_002B, m->x), m->a);
        fetch(m, 0xB1C5, 2);  m->a = nz(m, 0xA8);
        return leave(m, kf_HideObjectAtY_B1C7, Fallthrough);
    }

    case kf_HideObjectAtY_B1C7: {
        // @B1C7 Use the Y coordinate in A for the transition before hiding the main sprite.
        fetch(m, 0xB1C7, 2);  write8(m, zp_index(m, kf_objY_00B0, m->x), m->a);
        return leave(m, kf_HideObject_B1C9, Fallthrough);
    }

    case kf_HideObject_B1C9: {
        // @B1C9 Set state bit 3 to skip the main sprite. The draw pass can still render a nonzero animation step.
        fetch(m, 0xB1C9, 2);  m->a = nz(m, read8(m, zp_index(m, kf_objState_0080, m->x)));
        fetch(m, 0xB1CB, 2);  m->a = nz(m, m->a | 0x08);
        fetch(m, 0xB1CD, 2);  write8(m, zp_index(m, kf_objState_0080, m->x), m->a);
        return leave(m, kf_HideObjectDone_B1CF, Fallthrough);
    }

    case kf_HideObjectDone_B1CF: {
        // @B1CF Keep the pot type while it falls or waits for its landing timer.
        fetch(m, 0xB1CF, 2);  read8(m, 0x100 + m->sp); m->pc = pull_pc(m);
        read8(m, m->pc++); return SubReturn;
    }

    case kf_BecomeSnake_B1D0: {
        // @B1D0 The Wizard missile can switch directly to snake type $10 and face Thomas without a pot delay.
        fetch(m, 0xB1D0, 2);  m->a = nz(m, 0x10);
        fetch(m, 0xB1D2, 2);  write8(m, zp_index(m, kf_objType_0087, m->x), m->a);
        fetch(m, 0xB1D4, 2);  if (!(m->p & Zero)) return branch(m, kf_SnakeHandler_B1D6, kf_FacePlayer_B1A7);
        return leave(m, kf_SnakeHandler_B1D6, Fallthrough);
    }

    case kf_SnakeHandler_B1D6: {
        // @B1D6 Select the pose with frame bit 3 and advance by 1 px plus 169/256 px per update.
        fetch(m, 0xB1D6, 2);  m->a = nz(m, read8(m, kf_frameCounter_0049));
        fetch(m, 0xB1D8, 2);  m->a = shift_right(m, m->a, false);
        fetch(m, 0xB1D9, 2);  m->a = shift_right(m, m->a, false);
        fetch(m, 0xB1DA, 2);  m->a = shift_right(m, m->a, false);
        fetch(m, 0xB1DB, 2);  m->a = nz(m, m->a & 0x01);
        fetch(m, 0xB1DD, 2);  write8(m, zp_index(m, kf_objPose_00B7, m->x), m->a);
        fetch(m, 0xB1DF, 2);  m->a = nz(m, 0xA9);
        fetch(m, 0xB1E1, 2);  if (!(m->p & Zero)) return branch(m, kf_AnimateWalker_B1E3, kf_WalkStepFrac_B206);
        return leave(m, kf_AnimateWalker_B1E3, Fallthrough);
    }

    case kf_AnimateWalker_B1E3: {
        // @B1E3 Set pose bit 1 on screen page 1 when the stored distance byte is below $40. Toggle bit 0 every 6 ticks.
        fetch(m, 0xB1E3, 2);  m->a = nz(m, read8(m, zp_index(m, kf_objXHi_009F, m->x)));
        fetch(m, 0xB1E5, 2);  Byte rhs = 0x01; compare(m, m->a, rhs);
        fetch(m, 0xB1E7, 2);  if (m->a != rhs) return branch(m, 0xB1E9, 0xB1F6);
        return leave(m, 0xB1E9, Fallthrough);
    }

    case 0xB1E9: {
        fetch(m, 0xB1E9, 3);  m->a = nz(m, read8(m, indexed(m, kf_objDistance_04DC, m->x, false)));
        fetch(m, 0xB1EC, 2);  Byte rhs = 0x40; compare(m, m->a, rhs);
        fetch(m, 0xB1EE, 2);  if (m->a >= rhs) return branch(m, 0xB1F0, 0xB1F6);
        return leave(m, 0xB1F0, Fallthrough);
    }

    case 0xB1F0: {
        fetch(m, 0xB1F0, 2);  m->a = nz(m, read8(m, zp_index(m, kf_objPose_00B7, m->x)));
        fetch(m, 0xB1F2, 2);  m->a = nz(m, m->a | 0x02);
        fetch(m, 0xB1F4, 2);  write8(m, zp_index(m, kf_objPose_00B7, m->x), m->a);
        return leave(m, 0xB1F6, Fallthrough);
    }

    case 0xB1F6: {
        fetch(m, 0xB1F6, 2);  m->a = nz(m, read8(m, zp_index(m, kf_objActTimer_002B, m->x)));
        fetch(m, 0xB1F8, 2);  if (!(m->p & Zero)) return branch(m, 0xB1FA, kf_WalkStepNormal_B204);
        return leave(m, 0xB1FA, Fallthrough);
    }

    case 0xB1FA: {
        fetch(m, 0xB1FA, 2);  m->a = nz(m, 0x06);
        fetch(m, 0xB1FC, 2);  write8(m, zp_index(m, kf_objActTimer_002B, m->x), m->a);
        fetch(m, 0xB1FE, 2);  m->a = nz(m, read8(m, zp_index(m, kf_objPose_00B7, m->x)));
        fetch(m, 0xB200, 2);  m->a = nz(m, m->a ^ 0x01);
        fetch(m, 0xB202, 2);  write8(m, zp_index(m, kf_objPose_00B7, m->x), m->a);
        return leave(m, kf_WalkStepNormal_B204, Fallthrough);
    }

    case kf_WalkStepNormal_B204: {
        // @B204 Walkers and type $0B missiles add 136/256 px to the 1 px base step on each call.
        fetch(m, 0xB204, 2);  m->a = nz(m, 0x88);
        return leave(m, kf_WalkStepFrac_B206, Fallthrough);
    }

    case kf_WalkStepFrac_B206: {
        // @B206 Keep the fraction in A and start Y at 1 px. A carry from the subpixel sum adds another pixel.
        fetch(m, 0xB206, 2);  m->y = nz(m, 0x01);
        return leave(m, kf_WalkStep_B208, Fallthrough);
    }

    case kf_WalkStep_B208: {
        // @B208 Add A to the X fraction and carry into Y. Save the whole step before applying the facing sign.
        fetch(m, 0xB208, 2);  m->p &= ~Carry;
        fetch(m, 0xB209, 3);  m->a = add_carry(m, read8(m, indexed(m, kf_objSubX_0498, m->x, false)));
        fetch(m, 0xB20C, 3);  write8(m, indexed(m, kf_objSubX_0498, m->x, true), m->a);
        fetch(m, 0xB20F, 2);  if (!(m->p & Carry)) return branch(m, 0xB211, 0xB212);
        return leave(m, 0xB211, Fallthrough);
    }

    case 0xB211: {
        fetch(m, 0xB211, 2);  m->y = nz(m, m->y + 1);
        return leave(m, 0xB212, Fallthrough);
    }

    case 0xB212: {
        fetch(m, 0xB212, 2);  write8(m, 0x000A, m->y);
        fetch(m, 0xB214, 2);  write8(m, kf_lastStep_006E, m->y);
        fetch(m, 0xB216, 2);  m->a = nz(m, read8(m, zp_index(m, kf_objFacing_00C0, m->x)));
        fetch(m, 0xB218, 2);  if (!(m->p & Zero)) return branch(m, 0xB21A, kf_AddObjWorldXY_B21F);
        return leave(m, 0xB21A, Fallthrough);
    }

    case 0xB21A: {
        fetch(m, 0xB21A, 2);  m->a = nz(m, m->y);
        fetch(m, 0xB21B, 2);  m->a = nz(m, m->a ^ 0xFF);
        fetch(m, 0xB21D, 2);  m->y = nz(m, m->a);
        fetch(m, 0xB21E, 2);  m->y = nz(m, m->y + 1);
        return leave(m, kf_AddObjWorldXY_B21F, Fallthrough);
    }

    case kf_AddObjWorldXY_B21F: {
        // @B21F Treat register Y as a signed horizontal step. The vertical coordinate stays unchanged.
        fetch(m, 0xB21F, 2);  m->a = nz(m, m->y);
        return leave(m, kf_AddObjWorldX_B220, Fallthrough);
    }

    case kf_AddObjWorldX_B220: {
        // @B220 Sign-extend A into the world X high byte, then add the low byte and propagate its carry.
        fetch(m, 0xB220, 2);  compare(m, m->a, 0x00);
        fetch(m, 0xB222, 2);  if (!(m->p & Negative)) return branch(m, 0xB224, 0xB226);
        return leave(m, 0xB224, Fallthrough);
    }

    case 0xB224: {
        fetch(m, 0xB224, 2);  { Word at = zp_index(m, kf_objWorldXHi_00DF, m->x); Byte old = modify(m, at); write8(m, at, nz(m, old - 1)); }
        return leave(m, 0xB226, Fallthrough);
    }

    case 0xB226: {
        fetch(m, 0xB226, 2);  m->p &= ~Carry;
        fetch(m, 0xB227, 2);  m->a = add_carry(m, read8(m, zp_index(m, kf_objWorldX_00CE, m->x)));
        fetch(m, 0xB229, 2);  write8(m, zp_index(m, kf_objWorldX_00CE, m->x), m->a);
        fetch(m, 0xB22B, 2);  if (!(m->p & Carry)) return branch(m, 0xB22D, 0xB22F);
        return leave(m, 0xB22D, Fallthrough);
    }

    case 0xB22D: {
        fetch(m, 0xB22D, 2);  { Word at = zp_index(m, kf_objWorldXHi_00DF, m->x); Byte old = modify(m, at); write8(m, at, nz(m, old + 1)); }
        return leave(m, 0xB22F, Fallthrough);
    }

    case 0xB22F: {
        fetch(m, 0xB22F, 2);  m->p &= ~Carry;
        fetch(m, 0xB230, 2);  read8(m, 0x100 + m->sp); m->pc = pull_pc(m);
        read8(m, m->pc++); return SubReturn;
    }

    case kf_SinkObject_B231: {
        // @B231 Add 255/256 px to the sinking fraction. Move down 1 px plus another 1 px on carry.
        fetch(m, 0xB231, 2);  m->y = nz(m, 0x01);
        fetch(m, 0xB233, 2);  m->a = nz(m, 0xFF);
        fetch(m, 0xB235, 2);  m->p &= ~Carry;
        fetch(m, 0xB236, 3);  m->a = add_carry(m, read8(m, indexed(m, kf_objSubY_0480, m->x, false)));
        fetch(m, 0xB239, 3);  write8(m, indexed(m, kf_objSubY_0480, m->x, true), m->a);
        fetch(m, 0xB23C, 2);  if (!(m->p & Carry)) return branch(m, 0xB23E, kf_AddObjYFromY_B23F);
        return leave(m, 0xB23E, Fallthrough);
    }

    case 0xB23E: {
        fetch(m, 0xB23E, 2);  m->y = nz(m, m->y + 1);
        return leave(m, kf_AddObjYFromY_B23F, Fallthrough);
    }

    case kf_AddObjYFromY_B23F: {
        // @B23F Pass the vertical step in register Y to the byte addition at $C7A5.
        fetch(m, 0xB23F, 2);  m->a = nz(m, m->y);
        fetch(m, 0xB240, 3);  return leave(m, kf_AddObjY_C7A5, Jump);
    }

    case kf_FreeObject_B243: {
        // @B243 Slot 5 clears the boss flag. Slot 6 starts the loss sequence or returns a demo to the title.
        fetch(m, 0xB243, 2);  Byte rhs = 0x05; compare(m, m->x, rhs);
        fetch(m, 0xB245, 2);  if (m->x < rhs) return branch(m, 0xB247, 0xB276);
        return leave(m, 0xB247, Fallthrough);
    }

    case 0xB247: {
        fetch(m, 0xB247, 2);  if (!(m->p & Zero)) return branch(m, 0xB249, 0xB253);
        return leave(m, 0xB249, Fallthrough);
    }

    case 0xB249: {
        fetch(m, 0xB249, 2);  m->a = nz(m, 0x00);
        fetch(m, 0xB24B, 2);  write8(m, 0x00D3, m->a);
        fetch(m, 0xB24D, 2);  write8(m, 0x00E4, m->a);
        fetch(m, 0xB24F, 2);  write8(m, kf_bossActive_007E, m->a);
        fetch(m, 0xB251, 2);  if (m->p & Zero) return branch(m, 0xB253, 0xB292);
        return leave(m, 0xB253, Fallthrough);
    }

    case 0xB253: {
        fetch(m, 0xB253, 3);  m->a = nz(m, read8(m, kf_demoMode_0537));
        fetch(m, 0xB256, 2);  if (m->p & Zero) return branch(m, 0xB258, 0xB25B);
        return leave(m, 0xB258, Fallthrough);
    }

    case 0xB258: {
        fetch(m, 0xB258, 3);  return leave(m, kf_BackToTitle_894F, Jump);
    }

    case 0xB25B: {
        fetch(m, 0xB25B, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0xB25D); read8(m, 0xB25D);
        return leave(m, kf_ScriptFloorMarker_8DDC, Call); /* resumes at 0xB25E unless redirected */
    }

    case 0xB25E: {
        fetch(m, 0xB25E, 2);  m->x = nz(m, 0x06);
        fetch(m, 0xB260, 2);  m->a = nz(m, 0x10);
        fetch(m, 0xB262, 2);  write8(m, kf_modeWaitTimer_0036, m->a);
        fetch(m, 0xB264, 3);  write8(m, kf_playerLost_0388, m->a);
        fetch(m, 0xB267, 2);  m->a = nz(m, 0x00);
        fetch(m, 0xB269, 2);  write8(m, kf_playerEdgeX_0064, m->a);
        fetch(m, 0xB26B, 2);  write8(m, kf_playerEdgeXHi_0062, m->a);
        fetch(m, 0xB26D, 3);  m->a = nz(m, read8(m, kf_timeOver_0368));
        fetch(m, 0xB270, 2);  if (m->p & Zero) return branch(m, 0xB272, 0xB276);
        return leave(m, 0xB272, Fallthrough);
    }

    case 0xB272: {
        fetch(m, 0xB272, 2);  m->a = nz(m, 0x0D);
        fetch(m, 0xB274, 2);  write8(m, kf_ppuJob_0052, m->a);
        return leave(m, 0xB276, Fallthrough);
    }

    case 0xB276: {
        // @B276 Removing a kind below 3 decrements the live count. Kind 2 also toggles its thrower side bit.
        fetch(m, 0xB276, 2);  m->a = nz(m, read8(m, zp_index(m, kf_objType_0087, m->x)));
        fetch(m, 0xB278, 2);  Byte rhs = 0x03; compare(m, m->a, rhs);
        fetch(m, 0xB27A, 2);  if (m->a >= rhs) return branch(m, 0xB27C, 0xB292);
        return leave(m, 0xB27C, Fallthrough);
    }

    case 0xB27C: {
        fetch(m, 0xB27C, 3);  { Word at = kf_liveEnemies_037C; Byte old = modify(m, at); write8(m, at, nz(m, old - 1)); }
        fetch(m, 0xB27F, 2);  Byte rhs = 0x02; compare(m, m->a, rhs);
        fetch(m, 0xB281, 2);  if (m->a != rhs) return branch(m, 0xB283, 0xB292);
        return leave(m, 0xB283, Fallthrough);
    }

    case 0xB283: {
        fetch(m, 0xB283, 2);  m->a = nz(m, read8(m, zp_index(m, kf_objState_0080, m->x)));
        fetch(m, 0xB285, 2);  m->a = shift_right(m, m->a, false);
        fetch(m, 0xB286, 2);  m->a = nz(m, m->a & 0x01);
        fetch(m, 0xB288, 2);  m->y = nz(m, m->a);
        fetch(m, 0xB289, 3);  m->a = nz(m, read8(m, kf_throwerSides_0380));
        fetch(m, 0xB28C, 3);  m->a = nz(m, m->a ^ read8(m, indexed(m, kf_BitMasks_9B5D, m->y, false)));
        fetch(m, 0xB28F, 3);  write8(m, kf_throwerSides_0380, m->a);
        return leave(m, 0xB292, Fallthrough);
    }

    case 0xB292: {
        fetch(m, 0xB292, 2);  m->a = nz(m, 0x7F);
        fetch(m, 0xB294, 2);  write8(m, zp_index(m, kf_objWorldXHi_00DF, m->x), m->a);
        fetch(m, 0xB296, 2);  m->a = nz(m, 0x00);
        fetch(m, 0xB298, 2);  write8(m, zp_index(m, kf_objXHi_009F, m->x), m->a);
        fetch(m, 0xB29A, 2);  write8(m, zp_index(m, kf_objState_0080, m->x), m->a);
        fetch(m, 0xB29C, 2);  write8(m, zp_index(m, kf_objType_0087, m->x), m->a);
        fetch(m, 0xB29E, 2);  write8(m, zp_index(m, kf_objPose_00B7, m->x), m->a);
        fetch(m, 0xB2A0, 2);  write8(m, zp_index(m, kf_objStep_00C7, m->x), m->a);
        fetch(m, 0xB2A2, 3);  write8(m, indexed(m, kf_objWasHit_0490, m->x, true), m->a);
        fetch(m, 0xB2A5, 2);  write8(m, zp_index(m, kf_objFacing_00C0, m->x), m->a);
        fetch(m, 0xB2A7, 3);  write8(m, indexed(m, kf_objHitFacing_04A8, m->x, true), m->a);
        fetch(m, 0xB2AA, 2);  write8(m, zp_index(m, kf_objSlowTimer_003F, m->x), m->a);
        fetch(m, 0xB2AC, 2);  Byte rhs = 0x05; compare(m, m->x, rhs);
        fetch(m, 0xB2AE, 2);  if (m->x >= rhs) return branch(m, 0xB2B0, 0xB2B9);
        return leave(m, 0xB2B0, Fallthrough);
    }

    case 0xB2B0: {
        fetch(m, 0xB2B0, 3);  write8(m, indexed(m, kf_objHealth_04A0, m->x, true), m->a);
        fetch(m, 0xB2B3, 3);  write8(m, indexed(m, kf_flyerDiveStep_045A, m->x, true), m->a);
        fetch(m, 0xB2B6, 3);  write8(m, indexed(m, kf_hopState_0410, m->x, true), m->a);
        return leave(m, 0xB2B9, Fallthrough);
    }

    case 0xB2B9: {
        fetch(m, 0xB2B9, 2);  read8(m, 0x100 + m->sp); m->pc = pull_pc(m);
        read8(m, m->pc++); return SubReturn;
    }

    case kf_DrawPlayerOnly_B2BA: {
        // @B2BA Set up a short pass that checks slot 0 first and player slot 6 second.
        fetch(m, 0xB2BA, 2);  m->a = nz(m, 0x06);
        fetch(m, 0xB2BC, 3);  write8(m, kf_drawOrder_03C2, m->a);
        fetch(m, 0xB2BF, 2);  m->a = nz(m, 0x00);
        fetch(m, 0xB2C1, 3);  write8(m, 0x03C3, m->a);
        fetch(m, 0xB2C4, 2);  m->x = nz(m, 0x01);
        fetch(m, 0xB2C6, 2);  if (!(m->p & Zero)) return branch(m, kf_DrawObjects_B2C8, kf_DrawObjectLoop_B2CA);
        return leave(m, kf_DrawObjects_B2C8, Fallthrough);
    }

    case kf_DrawObjects_B2C8: {
        // @B2C8 Start at draw index 6 and visit all seven entries in reverse order.
        fetch(m, 0xB2C8, 2);  m->x = nz(m, 0x06);
        return leave(m, kf_DrawObjectLoop_B2CA, Fallthrough);
    }

    case kf_DrawObjectLoop_B2CA: {
        // @B2CA Skip inactive slots. State bit 3 bypasses the body and goes straight to the extra sprite check.
        fetch(m, 0xB2CA, 3);  write8(m, kf_drawIndex_037D, m->x);
        fetch(m, 0xB2CD, 3);  m->a = nz(m, read8(m, indexed(m, kf_drawOrder_03C2, m->x, false)));
        fetch(m, 0xB2D0, 2);  m->x = nz(m, m->a);
        fetch(m, 0xB2D1, 2);  m->a = nz(m, read8(m, zp_index(m, kf_objState_0080, m->x)));
        fetch(m, 0xB2D3, 2);  if (m->p & Zero) return branch(m, 0xB2D5, kf_DrawObjectNext_B34B);
        return leave(m, 0xB2D5, Fallthrough);
    }

    case 0xB2D5: {
        fetch(m, 0xB2D5, 2);  m->a = nz(m, m->a & 0x08);
        fetch(m, 0xB2D7, 2);  if (!(m->p & Zero)) return branch(m, 0xB2D9, kf_DrawObjectExtra_B33D);
        return leave(m, 0xB2D9, Fallthrough);
    }

    case 0xB2D9: {
        fetch(m, 0xB2D9, 2);  m->y = nz(m, read8(m, zp_index(m, kf_objType_0087, m->x)));
        fetch(m, 0xB2DB, 2);  if (!(m->p & Zero)) return branch(m, 0xB2DD, 0xB2E9);
        return leave(m, 0xB2DD, Fallthrough);
    }

    case 0xB2DD: {
        fetch(m, 0xB2DD, 2);  m->a = nz(m, read8(m, zp_index(m, kf_objPose_00B7, m->x)));
        fetch(m, 0xB2DF, 2);  Byte rhs = 0x09; compare(m, m->a, rhs);
        fetch(m, 0xB2E1, 2);  if (m->a == rhs) return branch(m, 0xB2E3, 0xB2E6);
        return leave(m, 0xB2E3, Fallthrough);
    }

    case 0xB2E3: {
        fetch(m, 0xB2E3, 3);  return leave(m, kf_DrawGripper_B62A, Jump);
    }

    case 0xB2E6: {
        fetch(m, 0xB2E6, 3);  return leave(m, kf_DrawGripperDown_B714, Jump);
    }

    case 0xB2E9: {
        fetch(m, 0xB2E9, 2);  Byte rhs = 0x0C; compare(m, m->y, rhs);
        fetch(m, 0xB2EB, 2);  if (m->y >= rhs) return branch(m, 0xB2ED, kf_DrawSmallObject_B355);
        return leave(m, 0xB2ED, Fallthrough);
    }

    case 0xB2ED: {
        fetch(m, 0xB2ED, 2);  Byte rhs = 0x0A; compare(m, m->y, rhs);
        fetch(m, 0xB2EF, 2);  if (m->y == rhs) return branch(m, 0xB2F1, 0xB2F5);
        return leave(m, 0xB2F1, Fallthrough);
    }

    case 0xB2F1: {
        fetch(m, 0xB2F1, 2);  Byte rhs = 0x0B; compare(m, m->y, rhs);
        fetch(m, 0xB2F3, 2);  if (m->y != rhs) return branch(m, 0xB2F5, kf_DrawObjectAttr_B2F8);
        return leave(m, 0xB2F5, Fallthrough);
    }

    case 0xB2F5: {
        fetch(m, 0xB2F5, 3);  return leave(m, kf_DrawObjectSprites_B467, Jump);
    }

    case kf_DrawObjectAttr_B2F8: {
        // @B2F8 Use kind for the X offset and animation table, pose for the sprite pattern and facing for the flip.
        fetch(m, 0xB2F8, 2);  m->a = nz(m, read8(m, zp_index(m, kf_objFacing_00C0, m->x)));
        fetch(m, 0xB2FA, 2);  if (m->p & Zero) return branch(m, 0xB2FC, 0xB2FE);
        return leave(m, 0xB2FC, Fallthrough);
    }

    case 0xB2FC: {
        fetch(m, 0xB2FC, 2);  m->a = nz(m, 0x40);
        return leave(m, 0xB2FE, Fallthrough);
    }

    case 0xB2FE: {
        fetch(m, 0xB2FE, 3);  m->a = nz(m, m->a | read8(m, indexed(m, kf_ObjSprAttr_A130, m->y, false)));
        fetch(m, 0xB301, 2);  write8(m, 0x0005, m->a);
        fetch(m, 0xB303, 2);  m->a = nz(m, read8(m, zp_index(m, kf_objXHi_009F, m->x)));
        fetch(m, 0xB305, 2);  write8(m, 0x0001, m->a);
        fetch(m, 0xB307, 2);  m->a = nz(m, read8(m, zp_index(m, kf_objX_008E, m->x)));
        fetch(m, 0xB309, 2);  m->p |= Carry;
        fetch(m, 0xB30A, 3);  m->a = add_carry(m, (Byte)~read8(m, indexed(m, kf_ObjSprOffsetX_A14F, m->y, false)));
        fetch(m, 0xB30D, 2);  write8(m, 0x0000, m->a);
        fetch(m, 0xB30F, 2);  if (m->p & Carry) return branch(m, 0xB311, 0xB313);
        return leave(m, 0xB311, Fallthrough);
    }

    case 0xB311: {
        fetch(m, 0xB311, 2);  { Word at = 0x0001; Byte old = modify(m, at); write8(m, at, nz(m, old - 1)); }
        return leave(m, 0xB313, Fallthrough);
    }

    case 0xB313: {
        fetch(m, 0xB313, 2);  m->a = nz(m, read8(m, zp_index(m, kf_objY_00B0, m->x)));
        fetch(m, 0xB315, 2);  write8(m, 0x0002, m->a);
        fetch(m, 0xB317, 2);  m->a = nz(m, m->y);
        fetch(m, 0xB318, 2);  m->a = shift_left(m, m->a, false);
        fetch(m, 0xB319, 2);  m->y = nz(m, m->a);
        fetch(m, 0xB31A, 3);  m->a = nz(m, read8(m, indexed(m, kf_ObjectAnimSets_9BD2, m->y, false)));
        fetch(m, 0xB31D, 2);  write8(m, 0x0007, m->a);
        fetch(m, 0xB31F, 2);  m->y = nz(m, m->y + 1);
        fetch(m, 0xB320, 3);  m->a = nz(m, read8(m, indexed(m, kf_ObjectAnimSets_9BD2, m->y, false)));
        fetch(m, 0xB323, 2);  write8(m, 0x0008, m->a);
        fetch(m, 0xB325, 2);  m->a = nz(m, read8(m, zp_index(m, kf_objPose_00B7, m->x)));
        fetch(m, 0xB327, 2);  m->a = shift_left(m, m->a, false);
        fetch(m, 0xB328, 2);  m->y = nz(m, m->a);
        fetch(m, 0xB329, 2);  m->a = nz(m, read8(m, indexed(m, pointer(m, 0x0007), m->y, false)));
        fetch(m, 0xB32B, 2);  write8(m, 0x0003, m->a);
        fetch(m, 0xB32D, 2);  m->y = nz(m, m->y + 1);
        fetch(m, 0xB32E, 2);  m->a = nz(m, read8(m, indexed(m, pointer(m, 0x0007), m->y, false)));
        fetch(m, 0xB330, 2);  write8(m, 0x0004, m->a);
        fetch(m, 0xB332, 2);  m->a = nz(m, read8(m, kf_sprLenA_004B));
        fetch(m, 0xB334, 2);  write8(m, 0x0006, m->a);
        fetch(m, 0xB336, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0xB338); read8(m, 0xB338);
        return leave(m, kf_DrawMetasprite_8EC6, Call); /* resumes at 0xB339 unless redirected */
    }

    case 0xB339: {
        fetch(m, 0xB339, 2);  m->a = nz(m, read8(m, 0x0006));
        fetch(m, 0xB33B, 2);  write8(m, kf_sprLenA_004B, m->a);
        return leave(m, kf_DrawObjectExtra_B33D, Fallthrough);
    }

    case kf_DrawObjectExtra_B33D: {
        // @B33D Recover the slot from the saved draw index. A nonzero step requests extra sprites.
        fetch(m, 0xB33D, 3);  m->x = nz(m, read8(m, kf_drawIndex_037D));
        fetch(m, 0xB340, 3);  m->a = nz(m, read8(m, indexed(m, kf_drawOrder_03C2, m->x, false)));
        fetch(m, 0xB343, 2);  m->x = nz(m, m->a);
        fetch(m, 0xB344, 2);  m->y = nz(m, read8(m, zp_index(m, kf_objStep_00C7, m->x)));
        fetch(m, 0xB346, 2);  if (m->p & Zero) return branch(m, 0xB348, kf_DrawObjectNext_B34B);
        return leave(m, 0xB348, Fallthrough);
    }

    case 0xB348: {
        fetch(m, 0xB348, 3);  return leave(m, kf_DrawObjectState_B4BE, Jump);
    }

    case kf_DrawObjectNext_B34B: {
        // @B34B Decrement the saved draw index independently of the slot number. Stop when it wraps to $FF.
        fetch(m, 0xB34B, 3);  m->x = nz(m, read8(m, kf_drawIndex_037D));
        fetch(m, 0xB34E, 2);  m->x = nz(m, m->x - 1);
        fetch(m, 0xB34F, 2);  if (m->p & Negative) return branch(m, 0xB351, 0xB354);
        return leave(m, 0xB351, Fallthrough);
    }

    case 0xB351: {
        fetch(m, 0xB351, 3);  return leave(m, kf_DrawObjectLoop_B2CA, Jump);
    }

    case 0xB354: {
        fetch(m, 0xB354, 2);  read8(m, 0x100 + m->sp); m->pc = pull_pc(m);
        read8(m, m->pc++); return SubReturn;
    }

    case kf_DrawSmallObject_B355: {
        // @B355 Kinds $0C and $0F clip each column separately. Kind $0D tests the anchor once for all four sprites.
        fetch(m, 0xB355, 2);  if (m->p & Zero) return branch(m, 0xB357, 0xB362);
        return leave(m, 0xB357, Fallthrough);
    }

    case 0xB357: {
        fetch(m, 0xB357, 2);  Byte rhs = 0x0D; compare(m, m->y, rhs);
        fetch(m, 0xB359, 2);  if (m->y == rhs) return branch(m, 0xB35B, 0xB37D);
        return leave(m, 0xB35B, Fallthrough);
    }

    case 0xB35B: {
        fetch(m, 0xB35B, 2);  Byte rhs = 0x0F; compare(m, m->y, rhs);
        fetch(m, 0xB35D, 2);  if (m->y == rhs) return branch(m, 0xB35F, 0xB3D0);
        return leave(m, 0xB35F, Fallthrough);
    }

    case 0xB35F: {
        fetch(m, 0xB35F, 3);  return leave(m, kf_DrawObjectAttr_B2F8, Jump);
    }

    case 0xB362: {
        fetch(m, 0xB362, 2);  m->a = nz(m, 0xE3);
        fetch(m, 0xB364, 2);  write8(m, 0x0002, m->a);
        fetch(m, 0xB366, 2);  write8(m, 0x0003, m->a);
        fetch(m, 0xB368, 2);  m->a = nz(m, 0x23);
        fetch(m, 0xB36A, 2);  write8(m, 0x0004, m->a);
        fetch(m, 0xB36C, 2);  m->a = nz(m, m->a | 0x40);
        fetch(m, 0xB36E, 2);  write8(m, 0x0006, m->a);
        fetch(m, 0xB370, 2);  m->a = nz(m, m->a | 0x80);
        fetch(m, 0xB372, 2);  write8(m, 0x0007, m->a);
        fetch(m, 0xB374, 2);  m->a = nz(m, read8(m, 0x0004));
        fetch(m, 0xB376, 2);  m->a = nz(m, m->a | 0x80);
        fetch(m, 0xB378, 2);  write8(m, 0x0005, m->a);
        fetch(m, 0xB37A, 3);  return leave(m, 0xB3E7, Jump);
    }

    case 0xB37D: {
        fetch(m, 0xB37D, 2);  m->a = nz(m, read8(m, zp_index(m, kf_objXHi_009F, m->x)));
        fetch(m, 0xB37F, 2);  Byte rhs = 0x01; compare(m, m->a, rhs);
        fetch(m, 0xB381, 2);  if (m->a != rhs) return branch(m, 0xB383, 0xB3CD);
        return leave(m, 0xB383, Fallthrough);
    }

    case 0xB383: {
        fetch(m, 0xB383, 2);  m->y = nz(m, read8(m, kf_sprLenA_004B));
        fetch(m, 0xB385, 2);  m->a = nz(m, read8(m, zp_index(m, kf_objY_00B0, m->x)));
        fetch(m, 0xB387, 3);  write8(m, indexed(m, kf_sprListA_0600, m->y, true), m->a);
        fetch(m, 0xB38A, 3);  write8(m, indexed(m, 0x0604, m->y, true), m->a);
        fetch(m, 0xB38D, 2);  m->p &= ~Carry;
        fetch(m, 0xB38E, 2);  m->a = add_carry(m, 0x08);
        fetch(m, 0xB390, 3);  write8(m, indexed(m, 0x0608, m->y, true), m->a);
        fetch(m, 0xB393, 3);  write8(m, indexed(m, 0x060C, m->y, true), m->a);
        fetch(m, 0xB396, 2);  m->a = nz(m, 0xD9);
        fetch(m, 0xB398, 3);  write8(m, indexed(m, 0x0601, m->y, true), m->a);
        fetch(m, 0xB39B, 3);  write8(m, indexed(m, 0x060D, m->y, true), m->a);
        fetch(m, 0xB39E, 2);  m->a = nz(m, 0xDA);
        fetch(m, 0xB3A0, 3);  write8(m, indexed(m, 0x0605, m->y, true), m->a);
        fetch(m, 0xB3A3, 3);  write8(m, indexed(m, 0x0609, m->y, true), m->a);
        fetch(m, 0xB3A6, 2);  m->a = nz(m, 0x21);
        fetch(m, 0xB3A8, 3);  write8(m, indexed(m, 0x0602, m->y, true), m->a);
        fetch(m, 0xB3AB, 3);  write8(m, indexed(m, 0x060A, m->y, true), m->a);
        fetch(m, 0xB3AE, 2);  m->a = nz(m, m->a | 0xC0);
        fetch(m, 0xB3B0, 3);  write8(m, indexed(m, 0x0606, m->y, true), m->a);
        fetch(m, 0xB3B3, 3);  write8(m, indexed(m, 0x060E, m->y, true), m->a);
        fetch(m, 0xB3B6, 2);  m->a = nz(m, read8(m, zp_index(m, kf_objX_008E, m->x)));
        fetch(m, 0xB3B8, 3);  write8(m, indexed(m, 0x0607, m->y, true), m->a);
        fetch(m, 0xB3BB, 3);  write8(m, indexed(m, 0x060F, m->y, true), m->a);
        fetch(m, 0xB3BE, 2);  m->p |= Carry;
        fetch(m, 0xB3BF, 2);  m->a = add_carry(m, (Byte)~0x08);
        fetch(m, 0xB3C1, 3);  write8(m, indexed(m, 0x0603, m->y, true), m->a);
        fetch(m, 0xB3C4, 3);  write8(m, indexed(m, 0x060B, m->y, true), m->a);
        fetch(m, 0xB3C7, 2);  m->a = nz(m, m->y);
        fetch(m, 0xB3C8, 2);  m->p &= ~Carry;
        fetch(m, 0xB3C9, 2);  m->a = add_carry(m, 0x10);
        fetch(m, 0xB3CB, 2);  write8(m, kf_sprLenA_004B, m->a);
        return leave(m, 0xB3CD, Fallthrough);
    }

    case 0xB3CD: {
        fetch(m, 0xB3CD, 3);  return leave(m, kf_DrawObjectExtra_B33D, Jump);
    }

    case 0xB3D0: {
        fetch(m, 0xB3D0, 2);  m->a = nz(m, 0xE1);
        fetch(m, 0xB3D2, 2);  write8(m, 0x0002, m->a);
        fetch(m, 0xB3D4, 2);  m->a = nz(m, 0xE2);
        fetch(m, 0xB3D6, 2);  write8(m, 0x0003, m->a);
        fetch(m, 0xB3D8, 2);  m->a = nz(m, 0x23);
        fetch(m, 0xB3DA, 2);  write8(m, 0x0004, m->a);
        fetch(m, 0xB3DC, 2);  write8(m, 0x0005, m->a);
        fetch(m, 0xB3DE, 2);  m->a = nz(m, m->a | 0x40);
        fetch(m, 0xB3E0, 2);  write8(m, 0x0006, m->a);
        fetch(m, 0xB3E2, 2);  write8(m, 0x0007, m->a);
        fetch(m, 0xB3E4, 3);  return leave(m, 0xB3E7, Jump);
    }

    case 0xB3E7: {
        fetch(m, 0xB3E7, 2);  m->a = nz(m, read8(m, zp_index(m, kf_objY_00B0, m->x)));
        fetch(m, 0xB3E9, 2);  write8(m, 0x0001, m->a);
        fetch(m, 0xB3EB, 2);  m->a = nz(m, read8(m, zp_index(m, kf_objXHi_009F, m->x)));
        fetch(m, 0xB3ED, 2);  write8(m, 0x000F, m->a);
        fetch(m, 0xB3EF, 2);  m->a = nz(m, read8(m, zp_index(m, kf_objX_008E, m->x)));
        fetch(m, 0xB3F1, 2);  m->p |= Carry;
        fetch(m, 0xB3F2, 2);  m->a = add_carry(m, (Byte)~0x08);
        fetch(m, 0xB3F4, 2);  write8(m, 0x0000, m->a);
        fetch(m, 0xB3F6, 2);  if (m->p & Carry) return branch(m, 0xB3F8, 0xB3FA);
        return leave(m, 0xB3F8, Fallthrough);
    }

    case 0xB3F8: {
        fetch(m, 0xB3F8, 2);  { Word at = 0x000F; Byte old = modify(m, at); write8(m, at, nz(m, old - 1)); }
        return leave(m, 0xB3FA, Fallthrough);
    }

    case 0xB3FA: {
        fetch(m, 0xB3FA, 2);  m->a = nz(m, read8(m, 0x000F));
        fetch(m, 0xB3FC, 2);  Byte rhs = 0x01; compare(m, m->a, rhs);
        fetch(m, 0xB3FE, 2);  if (m->a != rhs) return branch(m, 0xB400, 0xB42F);
        return leave(m, 0xB400, Fallthrough);
    }

    case 0xB400: {
        fetch(m, 0xB400, 2);  m->y = nz(m, read8(m, kf_sprLenA_004B));
        fetch(m, 0xB402, 2);  m->a = nz(m, read8(m, 0x0001));
        fetch(m, 0xB404, 3);  write8(m, indexed(m, kf_sprListA_0600, m->y, true), m->a);
        fetch(m, 0xB407, 2);  m->p &= ~Carry;
        fetch(m, 0xB408, 2);  m->a = add_carry(m, 0x08);
        fetch(m, 0xB40A, 3);  write8(m, indexed(m, 0x0604, m->y, true), m->a);
        fetch(m, 0xB40D, 2);  m->a = nz(m, read8(m, 0x0002));
        fetch(m, 0xB40F, 3);  write8(m, indexed(m, 0x0601, m->y, true), m->a);
        fetch(m, 0xB412, 2);  m->a = nz(m, read8(m, 0x0003));
        fetch(m, 0xB414, 3);  write8(m, indexed(m, 0x0605, m->y, true), m->a);
        fetch(m, 0xB417, 2);  m->a = nz(m, read8(m, 0x0004));
        fetch(m, 0xB419, 3);  write8(m, indexed(m, 0x0602, m->y, true), m->a);
        fetch(m, 0xB41C, 2);  m->a = nz(m, read8(m, 0x0005));
        fetch(m, 0xB41E, 3);  write8(m, indexed(m, 0x0606, m->y, true), m->a);
        fetch(m, 0xB421, 2);  m->a = nz(m, read8(m, 0x0000));
        fetch(m, 0xB423, 3);  write8(m, indexed(m, 0x0603, m->y, true), m->a);
        fetch(m, 0xB426, 3);  write8(m, indexed(m, 0x0607, m->y, true), m->a);
        fetch(m, 0xB429, 2);  m->a = nz(m, m->y);
        fetch(m, 0xB42A, 2);  m->p &= ~Carry;
        fetch(m, 0xB42B, 2);  m->a = add_carry(m, 0x08);
        fetch(m, 0xB42D, 2);  write8(m, kf_sprLenA_004B, m->a);
        return leave(m, 0xB42F, Fallthrough);
    }

    case 0xB42F: {
        fetch(m, 0xB42F, 2);  m->a = nz(m, read8(m, zp_index(m, kf_objXHi_009F, m->x)));
        fetch(m, 0xB431, 2);  Byte rhs = 0x01; compare(m, m->a, rhs);
        fetch(m, 0xB433, 2);  if (m->a != rhs) return branch(m, 0xB435, 0xB464);
        return leave(m, 0xB435, Fallthrough);
    }

    case 0xB435: {
        fetch(m, 0xB435, 2);  m->y = nz(m, read8(m, kf_sprLenA_004B));
        fetch(m, 0xB437, 2);  m->a = nz(m, read8(m, 0x0001));
        fetch(m, 0xB439, 3);  write8(m, indexed(m, kf_sprListA_0600, m->y, true), m->a);
        fetch(m, 0xB43C, 2);  m->p &= ~Carry;
        fetch(m, 0xB43D, 2);  m->a = add_carry(m, 0x08);
        fetch(m, 0xB43F, 3);  write8(m, indexed(m, 0x0604, m->y, true), m->a);
        fetch(m, 0xB442, 2);  m->a = nz(m, read8(m, 0x0002));
        fetch(m, 0xB444, 3);  write8(m, indexed(m, 0x0601, m->y, true), m->a);
        fetch(m, 0xB447, 2);  m->a = nz(m, read8(m, 0x0003));
        fetch(m, 0xB449, 3);  write8(m, indexed(m, 0x0605, m->y, true), m->a);
        fetch(m, 0xB44C, 2);  m->a = nz(m, read8(m, 0x0006));
        fetch(m, 0xB44E, 3);  write8(m, indexed(m, 0x0602, m->y, true), m->a);
        fetch(m, 0xB451, 2);  m->a = nz(m, read8(m, 0x0007));
        fetch(m, 0xB453, 3);  write8(m, indexed(m, 0x0606, m->y, true), m->a);
        fetch(m, 0xB456, 2);  m->a = nz(m, read8(m, zp_index(m, kf_objX_008E, m->x)));
        fetch(m, 0xB458, 3);  write8(m, indexed(m, 0x0603, m->y, true), m->a);
        fetch(m, 0xB45B, 3);  write8(m, indexed(m, 0x0607, m->y, true), m->a);
        fetch(m, 0xB45E, 2);  m->a = nz(m, m->y);
        fetch(m, 0xB45F, 2);  m->p &= ~Carry;
        fetch(m, 0xB460, 2);  m->a = add_carry(m, 0x08);
        fetch(m, 0xB462, 2);  write8(m, kf_sprLenA_004B, m->a);
        return leave(m, 0xB464, Fallthrough);
    }

    case 0xB464: {
        fetch(m, 0xB464, 3);  return leave(m, kf_DrawObjectExtra_B33D, Jump);
    }

    case kf_DrawObjectSprites_B467: {
        // @B467 Draw kinds $0A and $0B as two adjacent tiles. Facing changes both tile order and horizontal flip.
        fetch(m, 0xB467, 2);  m->a = nz(m, 0x01);
        fetch(m, 0xB469, 2);  write8(m, 0x0004, m->a);
        fetch(m, 0xB46B, 2);  m->y = nz(m, read8(m, kf_sprLenA_004B));
        fetch(m, 0xB46D, 2);  m->a = nz(m, read8(m, zp_index(m, kf_objPose_00B7, m->x)));
        fetch(m, 0xB46F, 2);  m->p &= ~Carry;
        fetch(m, 0xB470, 2);  m->a = add_carry(m, 0xDE);
        fetch(m, 0xB472, 2);  write8(m, 0x0002, m->a);
        fetch(m, 0xB474, 2);  m->a = nz(m, read8(m, zp_index(m, kf_objFacing_00C0, m->x)));
        fetch(m, 0xB476, 2);  if (m->p & Zero) return branch(m, 0xB478, 0xB47C);
        return leave(m, 0xB478, Fallthrough);
    }

    case 0xB478: {
        fetch(m, 0xB478, 2);  { Word at = 0x0002; Byte old = modify(m, at); write8(m, at, nz(m, old - 1)); }
        fetch(m, 0xB47A, 2);  m->a = nz(m, 0x40);
        return leave(m, 0xB47C, Fallthrough);
    }

    case 0xB47C: {
        fetch(m, 0xB47C, 2);  m->a = nz(m, m->a | 0x03);
        fetch(m, 0xB47E, 2);  write8(m, 0x0003, m->a);
        fetch(m, 0xB480, 2);  m->a = nz(m, read8(m, zp_index(m, kf_objXHi_009F, m->x)));
        fetch(m, 0xB482, 2);  write8(m, 0x0001, m->a);
        fetch(m, 0xB484, 2);  m->a = nz(m, read8(m, zp_index(m, kf_objX_008E, m->x)));
        return leave(m, 0xB486, Fallthrough);
    }

    case 0xB486: {
        fetch(m, 0xB486, 3);  write8(m, indexed(m, 0x0603, m->y, true), m->a);
        fetch(m, 0xB489, 2);  m->a = nz(m, read8(m, 0x0001));
        fetch(m, 0xB48B, 2);  Byte rhs = 0x01; compare(m, m->a, rhs);
        fetch(m, 0xB48D, 2);  if (m->a != rhs) return branch(m, 0xB48F, 0xB4A2);
        return leave(m, 0xB48F, Fallthrough);
    }

    case 0xB48F: {
        fetch(m, 0xB48F, 2);  m->a = nz(m, read8(m, zp_index(m, kf_objY_00B0, m->x)));
        fetch(m, 0xB491, 3);  write8(m, indexed(m, kf_sprListA_0600, m->y, true), m->a);
        fetch(m, 0xB494, 2);  m->a = nz(m, read8(m, 0x0002));
        fetch(m, 0xB496, 3);  write8(m, indexed(m, 0x0601, m->y, true), m->a);
        fetch(m, 0xB499, 2);  m->a = nz(m, read8(m, 0x0003));
        fetch(m, 0xB49B, 3);  write8(m, indexed(m, 0x0602, m->y, true), m->a);
        fetch(m, 0xB49E, 2);  m->y = nz(m, m->y + 1);
        fetch(m, 0xB49F, 2);  m->y = nz(m, m->y + 1);
        fetch(m, 0xB4A0, 2);  m->y = nz(m, m->y + 1);
        fetch(m, 0xB4A1, 2);  m->y = nz(m, m->y + 1);
        return leave(m, 0xB4A2, Fallthrough);
    }

    case 0xB4A2: {
        fetch(m, 0xB4A2, 2);  { Word at = 0x0002; Byte old = modify(m, at); write8(m, at, nz(m, old - 1)); }
        fetch(m, 0xB4A4, 2);  m->a = nz(m, read8(m, zp_index(m, kf_objFacing_00C0, m->x)));
        fetch(m, 0xB4A6, 2);  if (m->p & Zero) return branch(m, 0xB4A8, 0xB4AC);
        return leave(m, 0xB4A8, Fallthrough);
    }

    case 0xB4A8: {
        fetch(m, 0xB4A8, 2);  { Word at = 0x0002; Byte old = modify(m, at); write8(m, at, nz(m, old + 1)); }
        fetch(m, 0xB4AA, 2);  { Word at = 0x0002; Byte old = modify(m, at); write8(m, at, nz(m, old + 1)); }
        return leave(m, 0xB4AC, Fallthrough);
    }

    case 0xB4AC: {
        fetch(m, 0xB4AC, 2);  m->a = nz(m, read8(m, zp_index(m, kf_objX_008E, m->x)));
        fetch(m, 0xB4AE, 2);  m->p |= Carry;
        fetch(m, 0xB4AF, 2);  m->a = add_carry(m, (Byte)~0x08);
        fetch(m, 0xB4B1, 2);  if (m->p & Carry) return branch(m, 0xB4B3, 0xB4B5);
        return leave(m, 0xB4B3, Fallthrough);
    }

    case 0xB4B3: {
        fetch(m, 0xB4B3, 2);  { Word at = 0x0001; Byte old = modify(m, at); write8(m, at, nz(m, old - 1)); }
        return leave(m, 0xB4B5, Fallthrough);
    }

    case 0xB4B5: {
        fetch(m, 0xB4B5, 2);  { Word at = 0x0004; Byte old = modify(m, at); write8(m, at, nz(m, old - 1)); }
        fetch(m, 0xB4B7, 2);  if (!(m->p & Negative)) return branch(m, 0xB4B9, 0xB486);
        return leave(m, 0xB4B9, Fallthrough);
    }

    case 0xB4B9: {
        fetch(m, 0xB4B9, 2);  write8(m, kf_sprLenA_004B, m->y);
        fetch(m, 0xB4BB, 3);  return leave(m, kf_DrawObjectNext_B34B, Jump);
    }

    case kf_DrawObjectState_B4BE: {
        // @B4BE Append extras to list B. Mode 3 draws dragon breath in up to four vertically mirrored pairs.
        fetch(m, 0xB4BE, 3);  m->a = nz(m, read8(m, indexed(m, kf_objMode_04B8, m->x, false)));
        fetch(m, 0xB4C1, 2);  Byte rhs = 0x01; compare(m, m->a, rhs);
        fetch(m, 0xB4C3, 2);  if (m->a != rhs) return branch(m, 0xB4C5, 0xB4C8);
        return leave(m, 0xB4C5, Fallthrough);
    }

    case 0xB4C5: {
        fetch(m, 0xB4C5, 3);  return leave(m, 0xB5E7, Jump);
    }

    case 0xB4C8: {
        fetch(m, 0xB4C8, 2);  Byte rhs = 0x03; compare(m, m->a, rhs);
        fetch(m, 0xB4CA, 2);  if (m->a == rhs) return branch(m, 0xB4CC, 0xB4CF);
        return leave(m, 0xB4CC, Fallthrough);
    }

    case 0xB4CC: {
        fetch(m, 0xB4CC, 3);  return leave(m, 0xB560, Jump);
    }

    case 0xB4CF: {
        fetch(m, 0xB4CF, 2);  m->y = nz(m, read8(m, zp_index(m, kf_objType_0087, m->x)));
        fetch(m, 0xB4D1, 3);  m->a = nz(m, read8(m, indexed(m, kf_ObjSprAttr_A130, m->y, false)));
        fetch(m, 0xB4D4, 2);  m->y = nz(m, read8(m, zp_index(m, kf_objFacing_00C0, m->x)));
        fetch(m, 0xB4D6, 2);  if (m->p & Zero) return branch(m, 0xB4D8, 0xB4DA);
        return leave(m, 0xB4D8, Fallthrough);
    }

    case 0xB4D8: {
        fetch(m, 0xB4D8, 2);  m->a = nz(m, m->a | 0x40);
        return leave(m, 0xB4DA, Fallthrough);
    }

    case 0xB4DA: {
        fetch(m, 0xB4DA, 2);  write8(m, 0x0002, m->a);
        fetch(m, 0xB4DC, 2);  m->a = nz(m, m->a | 0x80);
        fetch(m, 0xB4DE, 2);  write8(m, 0x0006, m->a);
        fetch(m, 0xB4E0, 2);  m->y = nz(m, read8(m, zp_index(m, kf_objStep_00C7, m->x)));
        fetch(m, 0xB4E2, 2);  m->y = nz(m, m->y - 1);
        fetch(m, 0xB4E3, 2);  m->a = nz(m, 0x03);
        fetch(m, 0xB4E5, 2);  write8(m, 0x0004, m->a);
        fetch(m, 0xB4E7, 2);  m->a = nz(m, read8(m, zp_index(m, kf_objXHi_009F, m->x)));
        fetch(m, 0xB4E9, 2);  write8(m, 0x0001, m->a);
        fetch(m, 0xB4EB, 2);  m->a = nz(m, read8(m, zp_index(m, kf_objFacing_00C0, m->x)));
        fetch(m, 0xB4ED, 2);  if (!(m->p & Zero)) return branch(m, 0xB4EF, 0xB4FB);
        return leave(m, 0xB4EF, Fallthrough);
    }

    case 0xB4EF: {
        fetch(m, 0xB4EF, 3);  m->a = nz(m, read8(m, indexed(m, kf_DragonBreathTileL_A21C, m->y, false)));
        fetch(m, 0xB4F2, 2);  write8(m, 0x0005, m->a);
        fetch(m, 0xB4F4, 3);  m->a = nz(m, read8(m, indexed(m, kf_DragonBreathDXLeft_A212, m->y, false)));
        fetch(m, 0xB4F7, 2);  write8(m, 0x0000, m->a);
        fetch(m, 0xB4F9, 2);  if (!(m->p & Zero)) return branch(m, 0xB4FB, 0xB507);
        return leave(m, 0xB4FB, Fallthrough);
    }

    case 0xB4FB: {
        fetch(m, 0xB4FB, 3);  m->a = nz(m, read8(m, indexed(m, kf_DragonBreathTileR_A221, m->y, false)));
        fetch(m, 0xB4FE, 2);  write8(m, 0x0005, m->a);
        fetch(m, 0xB500, 3);  m->a = nz(m, read8(m, indexed(m, kf_DragonBreathDXRight_A217, m->y, false)));
        fetch(m, 0xB503, 2);  write8(m, 0x0000, m->a);
        fetch(m, 0xB505, 2);  { Word at = 0x0001; Byte old = modify(m, at); write8(m, at, nz(m, old + 1)); }
        return leave(m, 0xB507, Fallthrough);
    }

    case 0xB507: {
        fetch(m, 0xB507, 2);  m->a = nz(m, read8(m, zp_index(m, kf_objX_008E, m->x)));
        fetch(m, 0xB509, 2);  m->p |= Carry;
        fetch(m, 0xB50A, 2);  m->a = add_carry(m, (Byte)~read8(m, 0x0000));
        fetch(m, 0xB50C, 2);  write8(m, 0x0000, m->a);
        fetch(m, 0xB50E, 2);  if (m->p & Carry) return branch(m, 0xB510, 0xB512);
        return leave(m, 0xB510, Fallthrough);
    }

    case 0xB510: {
        fetch(m, 0xB510, 2);  { Word at = 0x0001; Byte old = modify(m, at); write8(m, at, nz(m, old - 1)); }
        return leave(m, 0xB512, Fallthrough);
    }

    case 0xB512: {
        fetch(m, 0xB512, 2);  m->a = nz(m, 0x8E);
        fetch(m, 0xB514, 2);  write8(m, 0x0003, m->a);
        fetch(m, 0xB516, 2);  m->a = nz(m, read8(m, 0x0001));
        fetch(m, 0xB518, 2);  Byte rhs = 0x01; compare(m, m->a, rhs);
        fetch(m, 0xB51A, 2);  if (m->a != rhs) return branch(m, 0xB51C, 0xB54C);
        return leave(m, 0xB51C, Fallthrough);
    }

    case 0xB51C: {
        fetch(m, 0xB51C, 2);  m->x = nz(m, read8(m, kf_sprLenB_004C));
        fetch(m, 0xB51E, 2);  m->a = nz(m, read8(m, 0x0003));
        fetch(m, 0xB520, 3);  write8(m, indexed(m, kf_sprListB_06D0, m->x, true), m->a);
        fetch(m, 0xB523, 2);  m->p &= ~Carry;
        fetch(m, 0xB524, 2);  m->a = add_carry(m, 0x08);
        fetch(m, 0xB526, 3);  write8(m, indexed(m, 0x06D4, m->x, true), m->a);
        fetch(m, 0xB529, 2);  m->y = nz(m, read8(m, 0x0005));
        fetch(m, 0xB52B, 3);  m->a = nz(m, read8(m, indexed(m, kf_DragonBreathTiles_A20A, m->y, false)));
        fetch(m, 0xB52E, 3);  write8(m, indexed(m, 0x06D1, m->x, true), m->a);
        fetch(m, 0xB531, 3);  write8(m, indexed(m, 0x06D5, m->x, true), m->a);
        fetch(m, 0xB534, 2);  m->a = nz(m, read8(m, 0x0002));
        fetch(m, 0xB536, 3);  write8(m, indexed(m, 0x06D2, m->x, true), m->a);
        fetch(m, 0xB539, 2);  m->a = nz(m, read8(m, 0x0006));
        fetch(m, 0xB53B, 3);  write8(m, indexed(m, 0x06D6, m->x, true), m->a);
        fetch(m, 0xB53E, 2);  m->a = nz(m, read8(m, 0x0000));
        fetch(m, 0xB540, 3);  write8(m, indexed(m, 0x06D3, m->x, true), m->a);
        fetch(m, 0xB543, 3);  write8(m, indexed(m, 0x06D7, m->x, true), m->a);
        fetch(m, 0xB546, 2);  m->a = nz(m, m->x);
        fetch(m, 0xB547, 2);  m->p &= ~Carry;
        fetch(m, 0xB548, 2);  m->a = add_carry(m, 0x08);
        fetch(m, 0xB54A, 2);  write8(m, kf_sprLenB_004C, m->a);
        return leave(m, 0xB54C, Fallthrough);
    }

    case 0xB54C: {
        fetch(m, 0xB54C, 2);  m->a = nz(m, read8(m, 0x0000));
        fetch(m, 0xB54E, 2);  m->p &= ~Carry;
        fetch(m, 0xB54F, 2);  m->a = add_carry(m, 0x08);
        fetch(m, 0xB551, 2);  write8(m, 0x0000, m->a);
        fetch(m, 0xB553, 2);  if (!(m->p & Carry)) return branch(m, 0xB555, 0xB557);
        return leave(m, 0xB555, Fallthrough);
    }

    case 0xB555: {
        fetch(m, 0xB555, 2);  { Word at = 0x0001; Byte old = modify(m, at); write8(m, at, nz(m, old + 1)); }
        return leave(m, 0xB557, Fallthrough);
    }

    case 0xB557: {
        fetch(m, 0xB557, 2);  { Word at = 0x0005; Byte old = modify(m, at); write8(m, at, nz(m, old + 1)); }
        fetch(m, 0xB559, 2);  { Word at = 0x0004; Byte old = modify(m, at); write8(m, at, nz(m, old - 1)); }
        fetch(m, 0xB55B, 2);  if (!(m->p & Negative)) return branch(m, 0xB55D, 0xB512);
        return leave(m, 0xB55D, Fallthrough);
    }

    case 0xB55D: {
        fetch(m, 0xB55D, 3);  return leave(m, kf_DrawObjectNext_B34B, Jump);
    }

    case 0xB560: {
        fetch(m, 0xB560, 2);  m->y = nz(m, m->y - 1);
        fetch(m, 0xB561, 2);  Byte rhs = 0x05; compare(m, m->a, rhs);
        fetch(m, 0xB563, 2);  if (m->a == rhs) return branch(m, 0xB565, 0xB57F);
        return leave(m, 0xB565, Fallthrough);
    }

    case 0xB565: {
        fetch(m, 0xB565, 2);  Byte rhs = 0x06; compare(m, m->a, rhs);
        fetch(m, 0xB567, 2);  if (m->a == rhs) return branch(m, 0xB569, 0xB574);
        return leave(m, 0xB569, Fallthrough);
    }

    case 0xB569: {
        fetch(m, 0xB569, 3);  m->a = nz(m, read8(m, indexed(m, kf_SmokeRec2_A24F, m->y, false)));
        fetch(m, 0xB56C, 2);  write8(m, 0x0006, m->a);
        fetch(m, 0xB56E, 3);  m->a = nz(m, read8(m, indexed(m, kf_SmokeY2_A256, m->y, false)));
        fetch(m, 0xB571, 3);  return leave(m, 0xB587, Jump);
    }

    case 0xB574: {
        fetch(m, 0xB574, 3);  m->a = nz(m, read8(m, indexed(m, kf_SmokeRec6_A264, m->y, false)));
        fetch(m, 0xB577, 2);  write8(m, 0x0006, m->a);
        fetch(m, 0xB579, 3);  m->a = nz(m, read8(m, indexed(m, kf_SmokeY6_A271, m->y, false)));
        fetch(m, 0xB57C, 3);  return leave(m, 0xB587, Jump);
    }

    case 0xB57F: {
        fetch(m, 0xB57F, 3);  m->a = nz(m, read8(m, indexed(m, kf_SmokeRec5_A25D, m->y, false)));
        fetch(m, 0xB582, 2);  write8(m, 0x0006, m->a);
        fetch(m, 0xB584, 3);  m->a = nz(m, read8(m, indexed(m, kf_SmokeY5_A26A, m->y, false)));
        return leave(m, 0xB587, Fallthrough);
    }

    case 0xB587: {
        fetch(m, 0xB587, 2);  m->p &= ~Carry;
        fetch(m, 0xB588, 2);  m->a = add_carry(m, read8(m, zp_index(m, kf_objY_00B0, m->x)));
        fetch(m, 0xB58A, 2);  write8(m, 0x0002, m->a);
        fetch(m, 0xB58C, 2);  m->a = nz(m, 0x01);
        fetch(m, 0xB58E, 2);  write8(m, 0x0004, m->a);
        fetch(m, 0xB590, 2);  m->a = nz(m, 0x00);
        fetch(m, 0xB592, 2);  write8(m, 0x0007, m->a);
        fetch(m, 0xB594, 2);  m->a = nz(m, read8(m, zp_index(m, kf_objXHi_009F, m->x)));
        fetch(m, 0xB596, 2);  write8(m, 0x0001, m->a);
        fetch(m, 0xB598, 2);  m->a = nz(m, read8(m, zp_index(m, kf_objX_008E, m->x)));
        return leave(m, 0xB59A, Fallthrough);
    }

    case 0xB59A: {
        fetch(m, 0xB59A, 2);  write8(m, 0x0000, m->a);
        fetch(m, 0xB59C, 2);  m->a = nz(m, read8(m, 0x0007));
        fetch(m, 0xB59E, 2);  m->a = nz(m, m->a ^ 0x40);
        fetch(m, 0xB5A0, 2);  write8(m, 0x0007, m->a);
        fetch(m, 0xB5A2, 2);  m->x = nz(m, read8(m, 0x0006));
        fetch(m, 0xB5A4, 2);  m->y = nz(m, read8(m, 0x0001));
        fetch(m, 0xB5A6, 2);  m->y = nz(m, m->y - 1);
        fetch(m, 0xB5A7, 2);  if (!(m->p & Zero)) return branch(m, 0xB5A9, 0xB5D9);
        return leave(m, 0xB5A9, Fallthrough);
    }

    case 0xB5A9: {
        fetch(m, 0xB5A9, 2);  m->a = nz(m, read8(m, 0x0002));
        fetch(m, 0xB5AB, 2);  write8(m, 0x0003, m->a);
        fetch(m, 0xB5AD, 2);  m->y = nz(m, read8(m, kf_sprLenB_004C));
        fetch(m, 0xB5AF, 3);  m->a = nz(m, read8(m, indexed(m, kf_SmokeColumns_A22D, m->x, false)));
        fetch(m, 0xB5B2, 2);  write8(m, 0x0005, m->a);
        return leave(m, 0xB5B4, Fallthrough);
    }

    case 0xB5B4: {
        fetch(m, 0xB5B4, 2);  m->a = nz(m, read8(m, 0x0003));
        fetch(m, 0xB5B6, 3);  write8(m, indexed(m, kf_sprListB_06D0, m->y, true), m->a);
        fetch(m, 0xB5B9, 2);  m->p &= ~Carry;
        fetch(m, 0xB5BA, 2);  m->a = add_carry(m, 0x08);
        fetch(m, 0xB5BC, 2);  write8(m, 0x0003, m->a);
        fetch(m, 0xB5BE, 2);  m->y = nz(m, m->y + 1);
        fetch(m, 0xB5BF, 3);  m->a = nz(m, read8(m, indexed(m, kf_SmokeTiles_A22E, m->x, false)));
        fetch(m, 0xB5C2, 3);  write8(m, indexed(m, kf_sprListB_06D0, m->y, true), m->a);
        fetch(m, 0xB5C5, 2);  m->y = nz(m, m->y + 1);
        fetch(m, 0xB5C6, 2);  m->x = nz(m, m->x + 1);
        fetch(m, 0xB5C7, 2);  m->a = nz(m, read8(m, 0x0007));
        fetch(m, 0xB5C9, 3);  write8(m, indexed(m, kf_sprListB_06D0, m->y, true), m->a);
        fetch(m, 0xB5CC, 2);  m->y = nz(m, m->y + 1);
        fetch(m, 0xB5CD, 2);  m->a = nz(m, read8(m, 0x0000));
        fetch(m, 0xB5CF, 3);  write8(m, indexed(m, kf_sprListB_06D0, m->y, true), m->a);
        fetch(m, 0xB5D2, 2);  m->y = nz(m, m->y + 1);
        fetch(m, 0xB5D3, 2);  { Word at = 0x0005; Byte old = modify(m, at); write8(m, at, nz(m, old - 1)); }
        fetch(m, 0xB5D5, 2);  if (!(m->p & Zero)) return branch(m, 0xB5D7, 0xB5B4);
        return leave(m, 0xB5D7, Fallthrough);
    }

    case 0xB5D7: {
        fetch(m, 0xB5D7, 2);  write8(m, kf_sprLenB_004C, m->y);
        return leave(m, 0xB5D9, Fallthrough);
    }

    case 0xB5D9: {
        fetch(m, 0xB5D9, 2);  m->p |= Carry;
        fetch(m, 0xB5DA, 2);  m->a = add_carry(m, (Byte)~0x08);
        fetch(m, 0xB5DC, 2);  if (m->p & Carry) return branch(m, 0xB5DE, 0xB5E0);
        return leave(m, 0xB5DE, Fallthrough);
    }

    case 0xB5DE: {
        fetch(m, 0xB5DE, 2);  { Word at = 0x0001; Byte old = modify(m, at); write8(m, at, nz(m, old - 1)); }
        return leave(m, 0xB5E0, Fallthrough);
    }

    case 0xB5E0: {
        fetch(m, 0xB5E0, 2);  { Word at = 0x0004; Byte old = modify(m, at); write8(m, at, nz(m, old - 1)); }
        fetch(m, 0xB5E2, 2);  if (!(m->p & Negative)) return branch(m, 0xB5E4, 0xB59A);
        return leave(m, 0xB5E4, Fallthrough);
    }

    case 0xB5E4: {
        fetch(m, 0xB5E4, 3);  return leave(m, kf_DrawObjectNext_B34B, Jump);
    }

    case 0xB5E7: {
        fetch(m, 0xB5E7, 2);  m->y = nz(m, read8(m, kf_sprLenB_004C));
        fetch(m, 0xB5E9, 2);  m->a = nz(m, 0x41);
        fetch(m, 0xB5EB, 2);  write8(m, 0x0003, m->a);
        fetch(m, 0xB5ED, 2);  m->a = nz(m, read8(m, zp_index(m, kf_objXHi_009F, m->x)));
        fetch(m, 0xB5EF, 2);  write8(m, 0x0001, m->a);
        fetch(m, 0xB5F1, 2);  m->a = nz(m, read8(m, zp_index(m, kf_objX_008E, m->x)));
        fetch(m, 0xB5F3, 2);  m->x = nz(m, 0x01);
        return leave(m, 0xB5F5, Fallthrough);
    }

    case 0xB5F5: {
        fetch(m, 0xB5F5, 2);  write8(m, 0x0000, m->a);
        fetch(m, 0xB5F7, 3);  write8(m, indexed(m, 0x06D3, m->y, true), m->a);
        fetch(m, 0xB5FA, 2);  m->a = nz(m, read8(m, 0x0001));
        fetch(m, 0xB5FC, 2);  Byte rhs = 0x01; compare(m, m->a, rhs);
        fetch(m, 0xB5FE, 2);  if (m->a != rhs) return branch(m, 0xB600, 0xB613);
        return leave(m, 0xB600, Fallthrough);
    }

    case 0xB600: {
        fetch(m, 0xB600, 2);  m->a = nz(m, 0xAF);
        fetch(m, 0xB602, 3);  write8(m, indexed(m, kf_sprListB_06D0, m->y, true), m->a);
        fetch(m, 0xB605, 2);  m->a = nz(m, 0xE7);
        fetch(m, 0xB607, 3);  write8(m, indexed(m, 0x06D1, m->y, true), m->a);
        fetch(m, 0xB60A, 2);  m->a = nz(m, read8(m, 0x0003));
        fetch(m, 0xB60C, 3);  write8(m, indexed(m, 0x06D2, m->y, true), m->a);
        fetch(m, 0xB60F, 2);  m->y = nz(m, m->y + 1);
        fetch(m, 0xB610, 2);  m->y = nz(m, m->y + 1);
        fetch(m, 0xB611, 2);  m->y = nz(m, m->y + 1);
        fetch(m, 0xB612, 2);  m->y = nz(m, m->y + 1);
        return leave(m, 0xB613, Fallthrough);
    }

    case 0xB613: {
        fetch(m, 0xB613, 2);  m->a = nz(m, read8(m, 0x0003));
        fetch(m, 0xB615, 2);  m->a = nz(m, m->a ^ 0x40);
        fetch(m, 0xB617, 2);  write8(m, 0x0003, m->a);
        fetch(m, 0xB619, 2);  m->a = nz(m, read8(m, 0x0000));
        fetch(m, 0xB61B, 2);  m->p |= Carry;
        fetch(m, 0xB61C, 2);  m->a = add_carry(m, (Byte)~0x08);
        fetch(m, 0xB61E, 2);  if (m->p & Carry) return branch(m, 0xB620, 0xB622);
        return leave(m, 0xB620, Fallthrough);
    }

    case 0xB620: {
        fetch(m, 0xB620, 2);  { Word at = 0x0001; Byte old = modify(m, at); write8(m, at, nz(m, old - 1)); }
        return leave(m, 0xB622, Fallthrough);
    }

    case 0xB622: {
        fetch(m, 0xB622, 2);  m->x = nz(m, m->x - 1);
        fetch(m, 0xB623, 2);  if (!(m->p & Negative)) return branch(m, 0xB625, 0xB5F5);
        return leave(m, 0xB625, Fallthrough);
    }

    case 0xB625: {
        fetch(m, 0xB625, 2);  write8(m, kf_sprLenB_004C, m->y);
        fetch(m, 0xB627, 3);  return leave(m, kf_DrawObjectNext_B34B, Jump);
    }

    case kf_DrawGripper_B62A: {
        // @B62A Build the gripper from one or two columns of five tiles. Facing and edge clipping select the columns.
        fetch(m, 0xB62A, 2);  m->y = nz(m, read8(m, zp_index(m, kf_objXHi_009F, m->x)));
        fetch(m, 0xB62C, 2);  m->y = nz(m, m->y - 1);
        fetch(m, 0xB62D, 2);  if (m->p & Zero) return branch(m, 0xB62F, 0xB632);
        return leave(m, 0xB62F, Fallthrough);
    }

    case 0xB62F: {
        fetch(m, 0xB62F, 3);  return leave(m, kf_DrawObjectNext_B34B, Jump);
    }

    case 0xB632: {
        fetch(m, 0xB632, 2);  m->a = nz(m, read8(m, zp_index(m, kf_objY_00B0, m->x)));
        fetch(m, 0xB634, 2);  m->p &= ~Carry;
        fetch(m, 0xB635, 2);  m->a = add_carry(m, 0x08);
        fetch(m, 0xB637, 2);  write8(m, 0x000A, m->a);
        fetch(m, 0xB639, 2);  m->a = nz(m, read8(m, zp_index(m, kf_objPose_00B7, m->x)));
        fetch(m, 0xB63B, 2);  m->y = nz(m, m->a);
        fetch(m, 0xB63C, 3);  m->a = nz(m, read8(m, indexed(m, kf_GripperPoseTiles_9FD0, m->y, false)));
        fetch(m, 0xB63F, 2);  m->y = nz(m, read8(m, zp_index(m, kf_objFacing_00C0, m->x)));
        fetch(m, 0xB641, 2);  if (m->p & Zero) return branch(m, 0xB643, 0xB64F);
        return leave(m, 0xB643, Fallthrough);
    }

    case 0xB643: {
        fetch(m, 0xB643, 2);  Byte rhs = 0x4B; compare(m, m->a, rhs);
        fetch(m, 0xB645, 2);  if (m->a == rhs) return branch(m, 0xB647, 0xB64D);
        return leave(m, 0xB647, Fallthrough);
    }

    case 0xB647: {
        fetch(m, 0xB647, 2);  Byte rhs = 0x5F; compare(m, m->a, rhs);
        fetch(m, 0xB649, 2);  if (m->a == rhs) return branch(m, 0xB64B, 0xB64D);
        return leave(m, 0xB64B, Fallthrough);
    }

    case 0xB64B: {
        fetch(m, 0xB64B, 2);  m->a = add_carry(m, 0x05);
        return leave(m, 0xB64D, Fallthrough);
    }

    case 0xB64D: {
        fetch(m, 0xB64D, 2);  m->y = nz(m, 0x40);
        return leave(m, 0xB64F, Fallthrough);
    }

    case 0xB64F: {
        fetch(m, 0xB64F, 2);  write8(m, 0x0000, m->y);
        fetch(m, 0xB651, 2);  m->y = nz(m, m->a);
        fetch(m, 0xB652, 2);  m->a = nz(m, read8(m, zp_index(m, kf_objFacing_00C0, m->x)));
        fetch(m, 0xB654, 2);  if (!(m->p & Zero)) return branch(m, 0xB656, 0xB65C);
        return leave(m, 0xB656, Fallthrough);
    }

    case 0xB656: {
        fetch(m, 0xB656, 2);  m->a = nz(m, read8(m, zp_index(m, kf_objX_008E, m->x)));
        fetch(m, 0xB658, 2);  Byte rhs = 0x08; compare(m, m->a, rhs);
        fetch(m, 0xB65A, 2);  if (m->a < rhs) return branch(m, 0xB65C, 0xB62F);
        return leave(m, 0xB65C, Fallthrough);
    }

    case 0xB65C: {
        fetch(m, 0xB65C, 2);  m->a = nz(m, read8(m, zp_index(m, kf_objX_008E, m->x)));
        fetch(m, 0xB65E, 2);  m->p |= Carry;
        fetch(m, 0xB65F, 2);  m->a = add_carry(m, (Byte)~0x08);
        fetch(m, 0xB661, 2);  write8(m, 0x0001, m->a);
        fetch(m, 0xB663, 2);  m->x = nz(m, 0x05);
        fetch(m, 0xB665, 2);  Byte rhs = 0x4B; compare(m, m->y, rhs);
        fetch(m, 0xB667, 2);  if (m->y == rhs) return branch(m, 0xB669, 0xB67E);
        return leave(m, 0xB669, Fallthrough);
    }

    case 0xB669: {
        fetch(m, 0xB669, 2);  Byte rhs = 0x5F; compare(m, m->y, rhs);
        fetch(m, 0xB66B, 2);  if (m->y == rhs) return branch(m, 0xB66D, 0xB67E);
        return leave(m, 0xB66D, Fallthrough);
    }

    case 0xB66D: {
        fetch(m, 0xB66D, 2);  m->x = nz(m, 0x0A);
        fetch(m, 0xB66F, 2);  Byte rhs = 0xF0; compare(m, m->a, rhs);
        fetch(m, 0xB671, 2);  if (m->a < rhs) return branch(m, 0xB673, 0xB67E);
        return leave(m, 0xB673, Fallthrough);
    }

    case 0xB673: {
        fetch(m, 0xB673, 2);  m->x = nz(m, 0x05);
        fetch(m, 0xB675, 2);  Byte rhs = 0xF8; compare(m, m->a, rhs);
        fetch(m, 0xB677, 2);  if (m->a < rhs) return branch(m, 0xB679, 0xB67E);
        return leave(m, 0xB679, Fallthrough);
    }

    case 0xB679: {
        fetch(m, 0xB679, 2);  m->a = nz(m, m->y);
        fetch(m, 0xB67A, 2);  m->p &= ~Carry;
        fetch(m, 0xB67B, 2);  m->a = add_carry(m, 0x05);
        fetch(m, 0xB67D, 2);  m->y = nz(m, m->a);
        return leave(m, 0xB67E, Fallthrough);
    }

    case 0xB67E: {
        fetch(m, 0xB67E, 2);  write8(m, 0x0002, m->x);
        fetch(m, 0xB680, 2);  Byte rhs = 0x05; compare(m, m->x, rhs);
        fetch(m, 0xB682, 2);  if (m->x != rhs) return branch(m, 0xB684, 0xB68F);
        return leave(m, 0xB684, Fallthrough);
    }

    case 0xB684: {
        fetch(m, 0xB684, 2);  m->a = nz(m, read8(m, 0x0000));
        fetch(m, 0xB686, 2);  if (m->p & Zero) return branch(m, 0xB688, 0xB68F);
        return leave(m, 0xB688, Fallthrough);
    }

    case 0xB688: {
        fetch(m, 0xB688, 2);  m->a = nz(m, read8(m, 0x0001));
        fetch(m, 0xB68A, 2);  m->p &= ~Carry;
        fetch(m, 0xB68B, 2);  m->a = add_carry(m, 0x08);
        fetch(m, 0xB68D, 2);  write8(m, 0x0001, m->a);
        return leave(m, 0xB68F, Fallthrough);
    }

    case 0xB68F: {
        fetch(m, 0xB68F, 2);  m->x = nz(m, read8(m, kf_sprLenA_004B));
        fetch(m, 0xB691, 2);  m->a = nz(m, read8(m, 0x000A));
        return leave(m, 0xB693, Fallthrough);
    }

    case 0xB693: {
        fetch(m, 0xB693, 3);  write8(m, indexed(m, kf_sprListA_0600, m->x, true), m->a);
        fetch(m, 0xB696, 2);  m->p &= ~Carry;
        fetch(m, 0xB697, 2);  m->a = add_carry(m, 0x08);
        fetch(m, 0xB699, 2);  write8(m, 0x000B, m->a);
        fetch(m, 0xB69B, 2);  m->x = nz(m, m->x + 1);
        fetch(m, 0xB69C, 3);  m->a = nz(m, read8(m, indexed(m, kf_GripperTiles_9FD9, m->y, false)));
        fetch(m, 0xB69F, 3);  write8(m, indexed(m, kf_sprListA_0600, m->x, true), m->a);
        fetch(m, 0xB6A2, 2);  m->x = nz(m, m->x + 1);
        fetch(m, 0xB6A3, 2);  m->a = nz(m, read8(m, 0x0000));
        fetch(m, 0xB6A5, 2);  m->a = nz(m, m->a | 0x02);
        fetch(m, 0xB6A7, 3);  write8(m, indexed(m, kf_sprListA_0600, m->x, true), m->a);
        fetch(m, 0xB6AA, 2);  m->x = nz(m, m->x + 1);
        fetch(m, 0xB6AB, 2);  m->a = nz(m, read8(m, 0x0001));
        fetch(m, 0xB6AD, 3);  write8(m, indexed(m, kf_sprListA_0600, m->x, true), m->a);
        fetch(m, 0xB6B0, 2);  m->x = nz(m, m->x + 1);
        fetch(m, 0xB6B1, 2);  m->y = nz(m, m->y + 1);
        fetch(m, 0xB6B2, 2);  m->a = nz(m, read8(m, 0x0002));
        fetch(m, 0xB6B4, 2);  Byte rhs = 0x06; compare(m, m->a, rhs);
        fetch(m, 0xB6B6, 2);  if (m->a != rhs) return branch(m, 0xB6B8, 0xB6C2);
        return leave(m, 0xB6B8, Fallthrough);
    }

    case 0xB6B8: {
        fetch(m, 0xB6B8, 2);  m->a = nz(m, read8(m, 0x0001));
        fetch(m, 0xB6BA, 2);  m->a = add_carry(m, 0x07);
        fetch(m, 0xB6BC, 2);  write8(m, 0x0001, m->a);
        fetch(m, 0xB6BE, 2);  m->a = nz(m, read8(m, 0x000A));
        fetch(m, 0xB6C0, 2);  write8(m, 0x000B, m->a);
        return leave(m, 0xB6C2, Fallthrough);
    }

    case 0xB6C2: {
        fetch(m, 0xB6C2, 2);  m->a = nz(m, read8(m, 0x000B));
        fetch(m, 0xB6C4, 2);  { Word at = 0x0002; Byte old = modify(m, at); write8(m, at, nz(m, old - 1)); }
        fetch(m, 0xB6C6, 2);  if (!(m->p & Zero)) return branch(m, 0xB6C8, 0xB693);
        return leave(m, 0xB6C8, Fallthrough);
    }

    case 0xB6C8: {
        fetch(m, 0xB6C8, 2);  write8(m, kf_sprLenA_004B, m->x);
        fetch(m, 0xB6CA, 3);  return leave(m, kf_DrawObjectNext_B34B, Jump);
    }

    case kf_DrawGripperDown_B714: {
        // @B714 For pose 9, use facing and distance to the edge to trim the sprite list, then read it backwards.
        fetch(m, 0xB714, 2);  m->y = nz(m, read8(m, zp_index(m, kf_objXHi_009F, m->x)));
        fetch(m, 0xB716, 2);  m->y = nz(m, m->y - 1);
        fetch(m, 0xB717, 2);  if (!(m->p & Zero)) return branch(m, 0xB719, 0xB786);
        return leave(m, 0xB719, Fallthrough);
    }

    case 0xB719: {
        fetch(m, 0xB719, 2);  m->a = nz(m, read8(m, zp_index(m, kf_objY_00B0, m->x)));
        fetch(m, 0xB71B, 2);  write8(m, 0x0001, m->a);
        fetch(m, 0xB71D, 2);  m->a = nz(m, read8(m, zp_index(m, kf_objFacing_00C0, m->x)));
        fetch(m, 0xB71F, 2);  if (!(m->p & Zero)) return branch(m, 0xB721, 0xB73C);
        return leave(m, 0xB721, Fallthrough);
    }

    case 0xB721: {
        fetch(m, 0xB721, 3);  m->a = nz(m, read8(m, kf_GripperDownEnd_B6CD));
        fetch(m, 0xB724, 2);  write8(m, 0x000E, m->a);
        fetch(m, 0xB726, 2);  m->a = nz(m, 0x02);
        fetch(m, 0xB728, 2);  write8(m, 0x000F, m->a);
        fetch(m, 0xB72A, 2);  m->y = nz(m, 0x03);
        fetch(m, 0xB72C, 2);  m->a = nz(m, read8(m, zp_index(m, kf_objX_008E, m->x)));
        fetch(m, 0xB72E, 2);  write8(m, 0x0000, m->a);
        fetch(m, 0xB730, 2);  Byte rhs = 0x10; compare(m, m->a, rhs);
        fetch(m, 0xB732, 2);  if (m->a >= rhs) return branch(m, 0xB734, 0xB755);
        return leave(m, 0xB734, Fallthrough);
    }

    case 0xB734: {
        fetch(m, 0xB734, 2);  m->y = nz(m, m->y - 1);
        fetch(m, 0xB735, 2);  Byte rhs = 0x08; compare(m, m->a, rhs);
        fetch(m, 0xB737, 2);  if (m->a >= rhs) return branch(m, 0xB739, 0xB755);
        return leave(m, 0xB739, Fallthrough);
    }

    case 0xB739: {
        fetch(m, 0xB739, 2);  m->y = nz(m, m->y - 1);
        fetch(m, 0xB73A, 2);  if (!(m->p & Carry)) return branch(m, 0xB73C, 0xB755);
        return leave(m, 0xB73C, Fallthrough);
    }

    case 0xB73C: {
        fetch(m, 0xB73C, 3);  m->a = nz(m, read8(m, kf_GripperDownEndL_B6D0));
        fetch(m, 0xB73F, 2);  write8(m, 0x000E, m->a);
        fetch(m, 0xB741, 2);  m->a = nz(m, 0x42);
        fetch(m, 0xB743, 2);  write8(m, 0x000F, m->a);
        fetch(m, 0xB745, 2);  m->y = nz(m, 0x06);
        fetch(m, 0xB747, 2);  m->a = nz(m, read8(m, zp_index(m, kf_objX_008E, m->x)));
        fetch(m, 0xB749, 2);  write8(m, 0x0000, m->a);
        fetch(m, 0xB74B, 2);  Byte rhs = 0xE9; compare(m, m->a, rhs);
        fetch(m, 0xB74D, 2);  if (m->a < rhs) return branch(m, 0xB74F, 0xB755);
        return leave(m, 0xB74F, Fallthrough);
    }

    case 0xB74F: {
        fetch(m, 0xB74F, 2);  m->y = nz(m, m->y - 1);
        fetch(m, 0xB750, 2);  Byte rhs = 0xF1; compare(m, m->a, rhs);
        fetch(m, 0xB752, 2);  if (m->a < rhs) return branch(m, 0xB754, 0xB755);
        return leave(m, 0xB754, Fallthrough);
    }

    case 0xB754: {
        fetch(m, 0xB754, 2);  m->y = nz(m, m->y - 1);
        return leave(m, 0xB755, Fallthrough);
    }

    case 0xB755: {
        fetch(m, 0xB755, 3);  m->a = nz(m, read8(m, indexed(m, kf_GripperDownEnd_B6CD, m->y, false)));
        fetch(m, 0xB758, 2);  m->y = nz(m, m->a);
        fetch(m, 0xB759, 2);  m->x = nz(m, read8(m, kf_sprLenA_004B));
        return leave(m, 0xB75B, Fallthrough);
    }

    case 0xB75B: {
        fetch(m, 0xB75B, 2);  m->a = nz(m, read8(m, 0x0000));
        fetch(m, 0xB75D, 2);  m->p &= ~Carry;
        fetch(m, 0xB75E, 3);  m->a = add_carry(m, read8(m, indexed(m, kf_GripperDownSprites_B6D4, m->y, false)));
        fetch(m, 0xB761, 3);  write8(m, indexed(m, 0x0603, m->x, true), m->a);
        fetch(m, 0xB764, 2);  m->y = nz(m, m->y - 1);
        fetch(m, 0xB765, 2);  m->a = nz(m, read8(m, 0x000F));
        fetch(m, 0xB767, 3);  write8(m, indexed(m, 0x0602, m->x, true), m->a);
        fetch(m, 0xB76A, 2);  m->y = nz(m, m->y - 1);
        fetch(m, 0xB76B, 3);  m->a = nz(m, read8(m, indexed(m, kf_GripperDownSprites_B6D4, m->y, false)));
        fetch(m, 0xB76E, 3);  write8(m, indexed(m, 0x0601, m->x, true), m->a);
        fetch(m, 0xB771, 2);  m->y = nz(m, m->y - 1);
        fetch(m, 0xB772, 2);  m->a = nz(m, read8(m, 0x0001));
        fetch(m, 0xB774, 2);  m->p &= ~Carry;
        fetch(m, 0xB775, 3);  m->a = add_carry(m, read8(m, indexed(m, kf_GripperDownSprites_B6D4, m->y, false)));
        fetch(m, 0xB778, 3);  write8(m, indexed(m, kf_sprListA_0600, m->x, true), m->a);
        fetch(m, 0xB77B, 2);  m->x = nz(m, m->x + 1);
        fetch(m, 0xB77C, 2);  m->x = nz(m, m->x + 1);
        fetch(m, 0xB77D, 2);  m->x = nz(m, m->x + 1);
        fetch(m, 0xB77E, 2);  m->x = nz(m, m->x + 1);
        fetch(m, 0xB77F, 2);  m->y = nz(m, m->y - 1);
        fetch(m, 0xB780, 2);  Byte rhs = read8(m, 0x000E); compare(m, m->y, rhs);
        fetch(m, 0xB782, 2);  if (m->y != rhs) return branch(m, 0xB784, 0xB75B);
        return leave(m, 0xB784, Fallthrough);
    }

    case 0xB784: {
        fetch(m, 0xB784, 2);  write8(m, kf_sprLenA_004B, m->x);
        return leave(m, 0xB786, Fallthrough);
    }

    case 0xB786: {
        fetch(m, 0xB786, 3);  return leave(m, kf_DrawObjectNext_B34B, Jump);
    }

    case kf_UpdateFragments_B789: {
        // @B789 Test each of three fragments before moving it. A hit or a new Y of at least 176 px clears the slot.
        fetch(m, 0xB789, 2);  m->x = nz(m, 0x02);
        return leave(m, 0xB78B, Fallthrough);
    }

    case 0xB78B: {
        fetch(m, 0xB78B, 3);  m->y = nz(m, read8(m, indexed(m, kf_fragmentActive_0430, m->x, false)));
        fetch(m, 0xB78E, 2);  if (m->p & Zero) return branch(m, 0xB790, 0xB7F6);
        return leave(m, 0xB790, Fallthrough);
    }

    case 0xB790: {
        fetch(m, 0xB790, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0xB792); read8(m, 0xB792);
        return leave(m, kf_CheckFragmentHits_CB50, Call); /* resumes at 0xB793 unless redirected */
    }

    case 0xB793: {
        fetch(m, 0xB793, 2);  if (m->p & Carry) return branch(m, 0xB795, 0xB7ED);
        return leave(m, 0xB795, Fallthrough);
    }

    case 0xB795: {
        fetch(m, 0xB795, 3);  m->a = nz(m, read8(m, indexed(m, kf_fragmentSpeedX_0424, m->x, false)));
        fetch(m, 0xB798, 2);  m->a = shift_right(m, m->a, false);
        fetch(m, 0xB799, 2);  m->a = shift_right(m, m->a, false);
        fetch(m, 0xB79A, 2);  m->a = shift_right(m, m->a, false);
        fetch(m, 0xB79B, 2);  m->a = shift_right(m, m->a, false);
        fetch(m, 0xB79C, 2);  m->y = nz(m, m->a);
        fetch(m, 0xB79D, 3);  m->a = nz(m, read8(m, indexed(m, kf_FragmentStepFrac_A277, m->y, false)));
        fetch(m, 0xB7A0, 2);  push(m, m->a);
        fetch(m, 0xB7A1, 3);  m->a = nz(m, read8(m, indexed(m, kf_fragmentSpeedX_0424, m->x, false)));
        fetch(m, 0xB7A4, 2);  m->a = nz(m, m->a & 0x0F);
        fetch(m, 0xB7A6, 2);  m->y = nz(m, m->a);
        fetch(m, 0xB7A7, 2);  read8(m, 0x100 + m->sp); m->a = nz(m, pull(m));
        fetch(m, 0xB7A8, 2);  m->p &= ~Carry;
        fetch(m, 0xB7A9, 3);  m->a = add_carry(m, read8(m, indexed(m, kf_fragmentFracX_042A, m->x, false)));
        fetch(m, 0xB7AC, 3);  write8(m, indexed(m, kf_fragmentFracX_042A, m->x, true), m->a);
        fetch(m, 0xB7AF, 2);  if (!(m->p & Carry)) return branch(m, 0xB7B1, 0xB7B2);
        return leave(m, 0xB7B1, Fallthrough);
    }

    case 0xB7B1: {
        fetch(m, 0xB7B1, 2);  m->y = nz(m, m->y + 1);
        return leave(m, 0xB7B2, Fallthrough);
    }

    case 0xB7B2: {
        fetch(m, 0xB7B2, 3);  m->a = nz(m, read8(m, indexed(m, kf_FragmentStep_A27E, m->y, false)));
        fetch(m, 0xB7B5, 2);  if (!(m->p & Negative)) return branch(m, 0xB7B7, 0xB7B9);
        return leave(m, 0xB7B7, Fallthrough);
    }

    case 0xB7B7: {
        fetch(m, 0xB7B7, 2);  { Word at = zp_index(m, 0x00EA, m->x); Byte old = modify(m, at); write8(m, at, nz(m, old - 1)); }
        return leave(m, 0xB7B9, Fallthrough);
    }

    case 0xB7B9: {
        fetch(m, 0xB7B9, 2);  m->p &= ~Carry;
        fetch(m, 0xB7BA, 2);  m->a = add_carry(m, read8(m, zp_index(m, 0x00D9, m->x)));
        fetch(m, 0xB7BC, 2);  write8(m, zp_index(m, 0x00D9, m->x), m->a);
        fetch(m, 0xB7BE, 2);  if (!(m->p & Carry)) return branch(m, 0xB7C0, 0xB7C2);
        return leave(m, 0xB7C0, Fallthrough);
    }

    case 0xB7C0: {
        fetch(m, 0xB7C0, 2);  { Word at = zp_index(m, 0x00EA, m->x); Byte old = modify(m, at); write8(m, at, nz(m, old + 1)); }
        return leave(m, 0xB7C2, Fallthrough);
    }

    case 0xB7C2: {
        fetch(m, 0xB7C2, 3);  m->a = nz(m, read8(m, indexed(m, kf_fragmentSpeedY_0427, m->x, false)));
        fetch(m, 0xB7C5, 2);  m->a = shift_right(m, m->a, false);
        fetch(m, 0xB7C6, 2);  m->a = shift_right(m, m->a, false);
        fetch(m, 0xB7C7, 2);  m->a = shift_right(m, m->a, false);
        fetch(m, 0xB7C8, 2);  m->a = shift_right(m, m->a, false);
        fetch(m, 0xB7C9, 2);  m->y = nz(m, m->a);
        fetch(m, 0xB7CA, 3);  m->a = nz(m, read8(m, indexed(m, kf_FragmentStepFrac_A277, m->y, false)));
        fetch(m, 0xB7CD, 2);  push(m, m->a);
        fetch(m, 0xB7CE, 3);  m->a = nz(m, read8(m, indexed(m, kf_fragmentSpeedY_0427, m->x, false)));
        fetch(m, 0xB7D1, 2);  m->a = nz(m, m->a & 0x0F);
        fetch(m, 0xB7D3, 2);  m->y = nz(m, m->a);
        fetch(m, 0xB7D4, 2);  read8(m, 0x100 + m->sp); m->a = nz(m, pull(m));
        fetch(m, 0xB7D5, 2);  m->p &= ~Carry;
        fetch(m, 0xB7D6, 3);  m->a = add_carry(m, read8(m, indexed(m, kf_fragmentFracY_042D, m->x, false)));
        fetch(m, 0xB7D9, 3);  write8(m, indexed(m, kf_fragmentFracY_042D, m->x, true), m->a);
        fetch(m, 0xB7DC, 2);  if (!(m->p & Carry)) return branch(m, 0xB7DE, 0xB7DF);
        return leave(m, 0xB7DE, Fallthrough);
    }

    case 0xB7DE: {
        fetch(m, 0xB7DE, 2);  m->y = nz(m, m->y + 1);
        return leave(m, 0xB7DF, Fallthrough);
    }

    case 0xB7DF: {
        fetch(m, 0xB7DF, 3);  m->a = nz(m, read8(m, indexed(m, kf_FragmentStep_A27E, m->y, false)));
        fetch(m, 0xB7E2, 2);  m->p &= ~Carry;
        fetch(m, 0xB7E3, 3);  m->a = add_carry(m, read8(m, indexed(m, kf_fragmentY_0421, m->x, false)));
        fetch(m, 0xB7E6, 3);  write8(m, indexed(m, kf_fragmentY_0421, m->x, true), m->a);
        fetch(m, 0xB7E9, 2);  Byte rhs = 0xB0; compare(m, m->a, rhs);
        fetch(m, 0xB7EB, 2);  if (m->a < rhs) return branch(m, 0xB7ED, 0xB7F6);
        return leave(m, 0xB7ED, Fallthrough);
    }

    case 0xB7ED: {
        fetch(m, 0xB7ED, 2);  m->a = nz(m, 0x00);
        fetch(m, 0xB7EF, 3);  write8(m, indexed(m, kf_fragmentActive_0430, m->x, true), m->a);
        fetch(m, 0xB7F2, 2);  write8(m, zp_index(m, 0x00D9, m->x), m->a);
        fetch(m, 0xB7F4, 2);  write8(m, zp_index(m, 0x00EA, m->x), m->a);
        return leave(m, 0xB7F6, Fallthrough);
    }

    case 0xB7F6: {
        fetch(m, 0xB7F6, 2);  m->x = nz(m, m->x - 1);
        fetch(m, 0xB7F7, 2);  if (!(m->p & Negative)) return branch(m, 0xB7F9, 0xB78B);
        return leave(m, 0xB7F9, Fallthrough);
    }

    case 0xB7F9: {
        fetch(m, 0xB7F9, 2);  read8(m, 0x100 + m->sp); m->pc = pull_pc(m);
        read8(m, m->pc++); return SubReturn;
    }

    case kf_Boss4MissileHandler_B7FA: {
        // @B7FA Move 2 px horizontally and apply the fall step. Check the ground before the horizontal target.
        fetch(m, 0xB7FA, 2);  m->a = nz(m, 0x00);
        fetch(m, 0xB7FC, 2);  m->y = nz(m, 0x02);
        fetch(m, 0xB7FE, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0xB800); read8(m, 0xB800);
        return leave(m, kf_WalkStep_B208, Call); /* resumes at 0xB801 unless redirected */
    }

    case 0xB801: {
        fetch(m, 0xB801, 3);  m->y = nz(m, read8(m, indexed(m, kf_objSubStep_0478, m->x, false)));
        fetch(m, 0xB804, 3);  m->a = nz(m, read8(m, indexed(m, kf_MissileFallDY_A288, m->y, false)));
        fetch(m, 0xB807, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0xB809); read8(m, 0xB809);
        return leave(m, kf_AddObjY_C7A5, Call); /* resumes at 0xB80A unless redirected */
    }

    case 0xB80A: {
        fetch(m, 0xB80A, 2);  m->a = nz(m, read8(m, zp_index(m, kf_objY_00B0, m->x)));
        fetch(m, 0xB80C, 2);  Byte rhs = 0xB0; compare(m, m->a, rhs);
        fetch(m, 0xB80E, 2);  if (m->a < rhs) return branch(m, 0xB810, 0xB85A);
        return leave(m, 0xB810, Fallthrough);
    }

    case 0xB810: {
        fetch(m, 0xB810, 2);  m->a = nz(m, read8(m, kf_rngState_0018));
        fetch(m, 0xB812, 2);  m->a = shift_right(m, m->a, false);
        fetch(m, 0xB813, 2);  if (!(m->p & Carry)) return branch(m, 0xB815, 0xB82D);
        return leave(m, 0xB815, Fallthrough);
    }

    case 0xB815: {
        fetch(m, 0xB815, 2);  m->a = nz(m, 0xA8);
        fetch(m, 0xB817, 2);  write8(m, zp_index(m, kf_objY_00B0, m->x), m->a);
        fetch(m, 0xB819, 2);  m->a = nz(m, read8(m, 0x0019));
        fetch(m, 0xB81B, 2);  m->a = shift_right(m, m->a, false);
        fetch(m, 0xB81C, 2);  if (!(m->p & Carry)) return branch(m, 0xB81E, 0xB826);
        return leave(m, 0xB81E, Fallthrough);
    }

    case 0xB81E: {
        fetch(m, 0xB81E, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0xB820); read8(m, 0xB820);
        return leave(m, kf_FindDragon_B889, Call); /* resumes at 0xB821 unless redirected */
    }

    case 0xB821: {
        fetch(m, 0xB821, 2);  if (m->p & Carry) return branch(m, 0xB823, 0xB826);
        return leave(m, 0xB823, Fallthrough);
    }

    case 0xB823: {
        fetch(m, 0xB823, 3);  return leave(m, kf_DragonBallOpen_B17D, Jump);
    }

    case 0xB826: {
        fetch(m, 0xB826, 2);  m->a = nz(m, 0x01);
        fetch(m, 0xB828, 2);  write8(m, kf_sq1SfxQueue_00FF, m->a);
        fetch(m, 0xB82A, 3);  return leave(m, kf_BecomeSnake_B1D0, Jump);
    }

    case 0xB82D: {
        fetch(m, 0xB82D, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0xB82F); read8(m, 0xB82F);
        return leave(m, kf_SpawnEffect_B8CD, Call); /* resumes at 0xB830 unless redirected */
    }

    case 0xB830: {
        fetch(m, 0xB830, 2);  m->a = nz(m, 0x01);
        fetch(m, 0xB832, 2);  write8(m, kf_sq1SfxQueue_00FF, m->a);
        fetch(m, 0xB834, 3);  return leave(m, kf_FreeObject_B243, Jump);
    }

    case 0xB837: {
        fetch(m, 0xB837, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0xB839); read8(m, 0xB839);
        return leave(m, kf_SpawnEffect_B8CD, Call); /* resumes at 0xB83A unless redirected */
    }

    case 0xB83A: {
        fetch(m, 0xB83A, 2);  m->a = nz(m, 0x01);
        fetch(m, 0xB83C, 2);  write8(m, kf_sq1SfxQueue_00FF, m->a);
        fetch(m, 0xB83E, 2);  m->a = nz(m, read8(m, kf_rngState_0018));
        fetch(m, 0xB840, 2);  m->a = shift_right(m, m->a, false);
        fetch(m, 0xB841, 2);  if (!(m->p & Carry)) return branch(m, 0xB843, 0xB857);
        return leave(m, 0xB843, Fallthrough);
    }

    case 0xB843: {
        fetch(m, 0xB843, 2);  m->a = nz(m, read8(m, zp_index(m, kf_objFacing_00C0, m->x)));
        fetch(m, 0xB845, 2);  m->a = nz(m, m->a ^ 0x01);
        fetch(m, 0xB847, 2);  write8(m, zp_index(m, kf_objFacing_00C0, m->x), m->a);
        fetch(m, 0xB849, 2);  m->a = nz(m, 0x01);
        fetch(m, 0xB84B, 2);  write8(m, zp_index(m, kf_objState_0080, m->x), m->a);
        fetch(m, 0xB84D, 2);  m->a = shift_right(m, m->a, false);
        fetch(m, 0xB84E, 2);  write8(m, zp_index(m, kf_objPose_00B7, m->x), m->a);
        fetch(m, 0xB850, 2);  m->a = nz(m, 0x0B);
        fetch(m, 0xB852, 2);  write8(m, zp_index(m, kf_objType_0087, m->x), m->a);
        fetch(m, 0xB854, 3);  return leave(m, kf_SetMissileTarget_DAB8, Jump);
    }

    case 0xB857: {
        fetch(m, 0xB857, 3);  return leave(m, kf_FreeObject_B243, Jump);
    }

    case 0xB85A: {
        // @B85A On the target page, moving left triggers at equality while moving right must pass the target.
        fetch(m, 0xB85A, 2);  m->a = nz(m, read8(m, zp_index(m, kf_objFacing_00C0, m->x)));
        fetch(m, 0xB85C, 2);  if (m->p & Zero) return branch(m, 0xB85E, 0xB86E);
        return leave(m, 0xB85E, Fallthrough);
    }

    case 0xB85E: {
        fetch(m, 0xB85E, 3);  m->a = nz(m, read8(m, indexed(m, kf_missileTargetXHi_04FB, m->x, false)));
        fetch(m, 0xB861, 2);  Byte rhs = read8(m, zp_index(m, kf_objWorldXHi_00DF, m->x)); compare(m, m->a, rhs);
        fetch(m, 0xB863, 2);  if (m->a != rhs) return branch(m, 0xB865, 0xB87C);
        return leave(m, 0xB865, Fallthrough);
    }

    case 0xB865: {
        fetch(m, 0xB865, 3);  m->a = nz(m, read8(m, indexed(m, kf_missileTargetX_04F6, m->x, false)));
        fetch(m, 0xB868, 2);  Byte rhs = read8(m, zp_index(m, kf_objWorldX_00CE, m->x)); compare(m, m->a, rhs);
        fetch(m, 0xB86A, 2);  if (m->a < rhs) return branch(m, 0xB86C, 0xB837);
        return leave(m, 0xB86C, Fallthrough);
    }

    case 0xB86C: {
        fetch(m, 0xB86C, 2);  if (m->p & Carry) return branch(m, 0xB86E, 0xB87C);
        return leave(m, 0xB86E, Fallthrough);
    }

    case 0xB86E: {
        fetch(m, 0xB86E, 3);  m->a = nz(m, read8(m, indexed(m, kf_missileTargetXHi_04FB, m->x, false)));
        fetch(m, 0xB871, 2);  Byte rhs = read8(m, zp_index(m, kf_objWorldXHi_00DF, m->x)); compare(m, m->a, rhs);
        fetch(m, 0xB873, 2);  if (m->a != rhs) return branch(m, 0xB875, 0xB87C);
        return leave(m, 0xB875, Fallthrough);
    }

    case 0xB875: {
        fetch(m, 0xB875, 3);  m->a = nz(m, read8(m, indexed(m, kf_missileTargetX_04F6, m->x, false)));
        fetch(m, 0xB878, 2);  Byte rhs = read8(m, zp_index(m, kf_objWorldX_00CE, m->x)); compare(m, m->a, rhs);
        fetch(m, 0xB87A, 2);  if (m->a >= rhs) return branch(m, 0xB87C, 0xB837);
        return leave(m, 0xB87C, Fallthrough);
    }

    case 0xB87C: {
        fetch(m, 0xB87C, 2);  m->a = nz(m, read8(m, kf_frameCounter_0049));
        fetch(m, 0xB87E, 2);  m->a = nz(m, m->a & 0x03);
        fetch(m, 0xB880, 2);  if (!(m->p & Zero)) return branch(m, 0xB882, 0xB888);
        return leave(m, 0xB882, Fallthrough);
    }

    case 0xB882: {
        fetch(m, 0xB882, 2);  m->a = nz(m, read8(m, zp_index(m, kf_objPose_00B7, m->x)));
        fetch(m, 0xB884, 2);  m->a = nz(m, m->a ^ 0x01);
        fetch(m, 0xB886, 2);  write8(m, zp_index(m, kf_objPose_00B7, m->x), m->a);
        return leave(m, 0xB888, Fallthrough);
    }

    case 0xB888: {
        fetch(m, 0xB888, 2);  read8(m, 0x100 + m->sp); m->pc = pull_pc(m);
        read8(m, m->pc++); return SubReturn;
    }

    case kf_FindDragon_B889: {
        // @B889 Set carry if any of slots 5 through 0 holds kind $0E. The caller then chooses a snake.
        fetch(m, 0xB889, 2);  m->y = nz(m, 0x05);
        return leave(m, 0xB88B, Fallthrough);
    }

    case 0xB88B: {
        fetch(m, 0xB88B, 3);  m->a = nz(m, read8(m, indexed(m, kf_objType_0087, m->y, false)));
        fetch(m, 0xB88E, 2);  Byte rhs = 0x0E; compare(m, m->a, rhs);
        fetch(m, 0xB890, 2);  if (m->a == rhs) return branch(m, 0xB892, 0xB897);
        return leave(m, 0xB892, Fallthrough);
    }

    case 0xB892: {
        fetch(m, 0xB892, 2);  m->y = nz(m, m->y - 1);
        fetch(m, 0xB893, 2);  if (!(m->p & Negative)) return branch(m, 0xB895, 0xB88B);
        return leave(m, 0xB895, Fallthrough);
    }

    case 0xB895: {
        fetch(m, 0xB895, 2);  m->p &= ~Carry;
        fetch(m, 0xB896, 2);  read8(m, 0x100 + m->sp); m->pc = pull_pc(m);
        read8(m, m->pc++); return SubReturn;
    }

    case 0xB897: {
        fetch(m, 0xB897, 2);  m->p |= Carry;
        fetch(m, 0xB898, 2);  read8(m, 0x100 + m->sp); m->pc = pull_pc(m);
        read8(m, m->pc++); return SubReturn;
    }

    case kf_UpdateEffects_B899: {
        // @B899 Use tile $DC below 12 ticks before decrement. Tile $F0 takes over below 6 ticks after decrement.
        fetch(m, 0xB899, 2);  m->x = nz(m, 0x02);
        return leave(m, 0xB89B, Fallthrough);
    }

    case 0xB89B: {
        fetch(m, 0xB89B, 3);  m->a = nz(m, read8(m, indexed(m, kf_effectTile_0437, m->x, false)));
        fetch(m, 0xB89E, 2);  if (m->p & Zero) return branch(m, 0xB8A0, 0xB8BF);
        return leave(m, 0xB8A0, Fallthrough);
    }

    case 0xB8A0: {
        fetch(m, 0xB8A0, 3);  m->a = nz(m, read8(m, indexed(m, kf_effectTimer_043A, m->x, false)));
        fetch(m, 0xB8A3, 2);  if (m->p & Zero) return branch(m, 0xB8A5, 0xB8BF);
        return leave(m, 0xB8A5, Fallthrough);
    }

    case 0xB8A5: {
        fetch(m, 0xB8A5, 3);  { Word at = indexed(m, kf_effectTimer_043A, m->x, true); Byte old = modify(m, at); write8(m, at, nz(m, old - 1)); }
        fetch(m, 0xB8A8, 2);  Byte rhs = 0x0C; compare(m, m->a, rhs);
        fetch(m, 0xB8AA, 2);  if (m->a >= rhs) return branch(m, 0xB8AC, 0xB8C9);
        return leave(m, 0xB8AC, Fallthrough);
    }

    case 0xB8AC: {
        fetch(m, 0xB8AC, 2);  m->a = nz(m, 0xDC);
        fetch(m, 0xB8AE, 3);  write8(m, indexed(m, kf_effectTile_0437, m->x, true), m->a);
        fetch(m, 0xB8B1, 3);  m->a = nz(m, read8(m, indexed(m, kf_effectTimer_043A, m->x, false)));
        fetch(m, 0xB8B4, 2);  Byte rhs = 0x06; compare(m, m->a, rhs);
        fetch(m, 0xB8B6, 2);  if (m->a >= rhs) return branch(m, 0xB8B8, 0xB8C9);
        return leave(m, 0xB8B8, Fallthrough);
    }

    case 0xB8B8: {
        fetch(m, 0xB8B8, 2);  m->a = nz(m, 0xF0);
        fetch(m, 0xB8BA, 3);  write8(m, indexed(m, kf_effectTile_0437, m->x, true), m->a);
        fetch(m, 0xB8BD, 2);  if (!(m->p & Zero)) return branch(m, 0xB8BF, 0xB8C9);
        return leave(m, 0xB8BF, Fallthrough);
    }

    case 0xB8BF: {
        fetch(m, 0xB8BF, 2);  m->a = nz(m, 0x80);
        fetch(m, 0xB8C1, 2);  write8(m, zp_index(m, 0x00DC, m->x), m->a);
        fetch(m, 0xB8C3, 2);  write8(m, zp_index(m, 0x00ED, m->x), m->a);
        fetch(m, 0xB8C5, 2);  m->a = shift_left(m, m->a, false);
        fetch(m, 0xB8C6, 3);  write8(m, indexed(m, kf_effectTile_0437, m->x, true), m->a);
        return leave(m, 0xB8C9, Fallthrough);
    }

    case 0xB8C9: {
        fetch(m, 0xB8C9, 2);  m->x = nz(m, m->x - 1);
        fetch(m, 0xB8CA, 2);  if (!(m->p & Negative)) return branch(m, 0xB8CC, 0xB89B);
        return leave(m, 0xB8CC, Fallthrough);
    }

    case 0xB8CC: {
        fetch(m, 0xB8CC, 2);  read8(m, 0x100 + m->sp); m->pc = pull_pc(m);
        read8(m, m->pc++); return SubReturn;
    }

    case kf_SpawnEffect_B8CD: {
        // @B8CD Place an effect 8 px left of the source for 18 ticks. Drop it if all three slots are busy.
        fetch(m, 0xB8CD, 2);  m->y = nz(m, 0x02);
        return leave(m, 0xB8CF, Fallthrough);
    }

    case 0xB8CF: {
        fetch(m, 0xB8CF, 3);  m->a = nz(m, read8(m, indexed(m, kf_effectTile_0437, m->y, false)));
        fetch(m, 0xB8D2, 2);  if (m->p & Zero) return branch(m, 0xB8D4, 0xB8D8);
        return leave(m, 0xB8D4, Fallthrough);
    }

    case 0xB8D4: {
        fetch(m, 0xB8D4, 2);  m->y = nz(m, m->y - 1);
        fetch(m, 0xB8D5, 2);  if (!(m->p & Negative)) return branch(m, 0xB8D7, 0xB8CF);
        return leave(m, 0xB8D7, Fallthrough);
    }

    case 0xB8D7: {
        fetch(m, 0xB8D7, 2);  read8(m, 0x100 + m->sp); m->pc = pull_pc(m);
        read8(m, m->pc++); return SubReturn;
    }

    case 0xB8D8: {
        fetch(m, 0xB8D8, 2);  m->a = nz(m, 0xDB);
        fetch(m, 0xB8DA, 3);  write8(m, indexed(m, kf_effectTile_0437, m->y, true), m->a);
        fetch(m, 0xB8DD, 2);  m->a = nz(m, 0x12);
        fetch(m, 0xB8DF, 3);  write8(m, indexed(m, kf_effectTimer_043A, m->y, true), m->a);
        fetch(m, 0xB8E2, 2);  m->a = nz(m, read8(m, zp_index(m, kf_objWorldXHi_00DF, m->x)));
        fetch(m, 0xB8E4, 2);  write8(m, 0x0008, m->a);
        fetch(m, 0xB8E6, 2);  m->a = nz(m, read8(m, zp_index(m, kf_objWorldX_00CE, m->x)));
        fetch(m, 0xB8E8, 2);  m->p |= Carry;
        fetch(m, 0xB8E9, 2);  m->a = add_carry(m, (Byte)~0x08);
        fetch(m, 0xB8EB, 3);  write8(m, indexed(m, 0x00DC, m->y, true), m->a);
        fetch(m, 0xB8EE, 2);  if (m->p & Carry) return branch(m, 0xB8F0, 0xB8F2);
        return leave(m, 0xB8F0, Fallthrough);
    }

    case 0xB8F0: {
        fetch(m, 0xB8F0, 2);  { Word at = 0x0008; Byte old = modify(m, at); write8(m, at, nz(m, old - 1)); }
        return leave(m, 0xB8F2, Fallthrough);
    }

    case 0xB8F2: {
        fetch(m, 0xB8F2, 2);  m->a = nz(m, read8(m, 0x0008));
        fetch(m, 0xB8F4, 3);  write8(m, indexed(m, 0x00ED, m->y, true), m->a);
        fetch(m, 0xB8F7, 2);  m->a = nz(m, read8(m, zp_index(m, kf_objY_00B0, m->x)));
        fetch(m, 0xB8F9, 3);  write8(m, indexed(m, kf_effectY_043D, m->y, true), m->a);
        fetch(m, 0xB8FC, 2);  read8(m, 0x100 + m->sp); m->pc = pull_pc(m);
        read8(m, m->pc++); return SubReturn;
    }

    case kf_DrawEffects_B8FD: {
        // @B8FD Build a 16 px by 16 px effect from one tile and its horizontal, vertical and combined flips.
        fetch(m, 0xB8FD, 2);  m->x = nz(m, 0x02);
        return leave(m, 0xB8FF, Fallthrough);
    }

    case 0xB8FF: {
        fetch(m, 0xB8FF, 2);  m->a = nz(m, read8(m, zp_index(m, 0x00AD, m->x)));
        fetch(m, 0xB901, 2);  Byte rhs = 0x01; compare(m, m->a, rhs);
        fetch(m, 0xB903, 2);  if (m->a != rhs) return branch(m, 0xB905, 0xB972);
        return leave(m, 0xB905, Fallthrough);
    }

    case 0xB905: {
        fetch(m, 0xB905, 3);  m->a = nz(m, read8(m, indexed(m, kf_effectTile_0437, m->x, false)));
        fetch(m, 0xB908, 2);  if (m->p & Zero) return branch(m, 0xB90A, 0xB972);
        return leave(m, 0xB90A, Fallthrough);
    }

    case 0xB90A: {
        fetch(m, 0xB90A, 2);  m->a = nz(m, 0x00);
        fetch(m, 0xB90C, 2);  write8(m, 0x0004, m->a);
        fetch(m, 0xB90E, 2);  m->a = nz(m, m->a | 0x40);
        fetch(m, 0xB910, 2);  write8(m, 0x0005, m->a);
        fetch(m, 0xB912, 2);  m->a = nz(m, m->a | 0x80);
        fetch(m, 0xB914, 2);  write8(m, 0x0007, m->a);
        fetch(m, 0xB916, 2);  m->a = nz(m, read8(m, 0x0004));
        fetch(m, 0xB918, 2);  m->a = nz(m, m->a | 0x80);
        fetch(m, 0xB91A, 2);  write8(m, 0x0006, m->a);
        fetch(m, 0xB91C, 2);  m->a = nz(m, read8(m, zp_index(m, 0x009C, m->x)));
        fetch(m, 0xB91E, 2);  write8(m, 0x0000, m->a);
        fetch(m, 0xB920, 3);  m->a = nz(m, read8(m, indexed(m, kf_effectY_043D, m->x, false)));
        fetch(m, 0xB923, 2);  write8(m, 0x0001, m->a);
        fetch(m, 0xB925, 2);  m->y = nz(m, read8(m, kf_sprLenB_004C));
        fetch(m, 0xB927, 2);  m->a = nz(m, read8(m, 0x0001));
        fetch(m, 0xB929, 3);  write8(m, indexed(m, kf_sprListB_06D0, m->y, true), m->a);
        fetch(m, 0xB92C, 3);  write8(m, indexed(m, 0x06D4, m->y, true), m->a);
        fetch(m, 0xB92F, 2);  m->p &= ~Carry;
        fetch(m, 0xB930, 2);  m->a = add_carry(m, 0x08);
        fetch(m, 0xB932, 3);  write8(m, indexed(m, 0x06D8, m->y, true), m->a);
        fetch(m, 0xB935, 3);  write8(m, indexed(m, 0x06DC, m->y, true), m->a);
        fetch(m, 0xB938, 3);  m->a = nz(m, read8(m, indexed(m, kf_effectTile_0437, m->x, false)));
        fetch(m, 0xB93B, 3);  write8(m, indexed(m, 0x06D1, m->y, true), m->a);
        fetch(m, 0xB93E, 3);  write8(m, indexed(m, 0x06D5, m->y, true), m->a);
        fetch(m, 0xB941, 3);  write8(m, indexed(m, 0x06D9, m->y, true), m->a);
        fetch(m, 0xB944, 3);  write8(m, indexed(m, 0x06DD, m->y, true), m->a);
        fetch(m, 0xB947, 2);  m->a = nz(m, read8(m, 0x0004));
        fetch(m, 0xB949, 3);  write8(m, indexed(m, 0x06D2, m->y, true), m->a);
        fetch(m, 0xB94C, 2);  m->a = nz(m, read8(m, 0x0005));
        fetch(m, 0xB94E, 3);  write8(m, indexed(m, 0x06D6, m->y, true), m->a);
        fetch(m, 0xB951, 2);  m->a = nz(m, read8(m, 0x0006));
        fetch(m, 0xB953, 3);  write8(m, indexed(m, 0x06DA, m->y, true), m->a);
        fetch(m, 0xB956, 2);  m->a = nz(m, read8(m, 0x0007));
        fetch(m, 0xB958, 3);  write8(m, indexed(m, 0x06DE, m->y, true), m->a);
        fetch(m, 0xB95B, 2);  m->a = nz(m, read8(m, 0x0000));
        fetch(m, 0xB95D, 3);  write8(m, indexed(m, 0x06D3, m->y, true), m->a);
        fetch(m, 0xB960, 3);  write8(m, indexed(m, 0x06DB, m->y, true), m->a);
        fetch(m, 0xB963, 2);  m->p &= ~Carry;
        fetch(m, 0xB964, 2);  m->a = add_carry(m, 0x08);
        fetch(m, 0xB966, 3);  write8(m, indexed(m, 0x06D7, m->y, true), m->a);
        fetch(m, 0xB969, 3);  write8(m, indexed(m, 0x06DF, m->y, true), m->a);
        fetch(m, 0xB96C, 2);  m->a = nz(m, m->y);
        fetch(m, 0xB96D, 2);  m->p &= ~Carry;
        fetch(m, 0xB96E, 2);  m->a = add_carry(m, 0x10);
        fetch(m, 0xB970, 2);  write8(m, kf_sprLenB_004C, m->a);
        return leave(m, 0xB972, Fallthrough);
    }

    case 0xB972: {
        fetch(m, 0xB972, 2);  m->x = nz(m, m->x - 1);
        fetch(m, 0xB973, 2);  if (!(m->p & Negative)) return branch(m, 0xB975, 0xB8FF);
        return leave(m, 0xB975, Fallthrough);
    }

    case 0xB975: {
        fetch(m, 0xB975, 2);  read8(m, 0x100 + m->sp); m->pc = pull_pc(m);
        read8(m, m->pc++); return SubReturn;
    }

    case kf_DrawFragments_B976: {
        // @B976 Append one tile $E4 to list B for each active fragment with screen X high byte $01.
        fetch(m, 0xB976, 2);  m->x = nz(m, 0x02);
        return leave(m, 0xB978, Fallthrough);
    }

    case 0xB978: {
        fetch(m, 0xB978, 2);  m->a = nz(m, read8(m, zp_index(m, 0x00AA, m->x)));
        fetch(m, 0xB97A, 2);  Byte rhs = 0x01; compare(m, m->a, rhs);
        fetch(m, 0xB97C, 2);  if (m->a != rhs) return branch(m, 0xB97E, 0xB9A0);
        return leave(m, 0xB97E, Fallthrough);
    }

    case 0xB97E: {
        fetch(m, 0xB97E, 3);  m->y = nz(m, read8(m, indexed(m, kf_fragmentActive_0430, m->x, false)));
        fetch(m, 0xB981, 2);  if (m->p & Zero) return branch(m, 0xB983, 0xB9A0);
        return leave(m, 0xB983, Fallthrough);
    }

    case 0xB983: {
        fetch(m, 0xB983, 2);  m->y = nz(m, read8(m, kf_sprLenB_004C));
        fetch(m, 0xB985, 3);  m->a = nz(m, read8(m, indexed(m, kf_fragmentY_0421, m->x, false)));
        fetch(m, 0xB988, 3);  write8(m, indexed(m, kf_sprListB_06D0, m->y, true), m->a);
        fetch(m, 0xB98B, 2);  m->y = nz(m, m->y + 1);
        fetch(m, 0xB98C, 2);  m->a = nz(m, 0xE4);
        fetch(m, 0xB98E, 3);  write8(m, indexed(m, kf_sprListB_06D0, m->y, true), m->a);
        fetch(m, 0xB991, 2);  m->y = nz(m, m->y + 1);
        fetch(m, 0xB992, 2);  m->a = nz(m, 0x03);
        fetch(m, 0xB994, 3);  write8(m, indexed(m, kf_sprListB_06D0, m->y, true), m->a);
        fetch(m, 0xB997, 2);  m->y = nz(m, m->y + 1);
        fetch(m, 0xB998, 2);  m->a = nz(m, read8(m, zp_index(m, 0x0099, m->x)));
        fetch(m, 0xB99A, 3);  write8(m, indexed(m, kf_sprListB_06D0, m->y, true), m->a);
        fetch(m, 0xB99D, 2);  m->y = nz(m, m->y + 1);
        fetch(m, 0xB99E, 2);  write8(m, kf_sprLenB_004C, m->y);
        return leave(m, 0xB9A0, Fallthrough);
    }

    case 0xB9A0: {
        fetch(m, 0xB9A0, 2);  m->x = nz(m, m->x - 1);
        fetch(m, 0xB9A1, 2);  if (!(m->p & Negative)) return branch(m, 0xB9A3, 0xB978);
        return leave(m, 0xB9A3, Fallthrough);
    }

    case 0xB9A3: {
        fetch(m, 0xB9A3, 2);  read8(m, 0x100 + m->sp); m->pc = pull_pc(m);
        read8(m, m->pc++); return SubReturn;
    }

    case kf_SortSlotsByDistance_B9A4: {
        // @B9A4 Sort slots 0 through 3 by ascending distance low byte. Equal neighbors swap too.
        fetch(m, 0xB9A4, 2);  m->x = nz(m, 0x03);
        return leave(m, 0xB9A6, Fallthrough);
    }

    case 0xB9A6: {
        fetch(m, 0xB9A6, 2);  m->a = nz(m, m->x);
        fetch(m, 0xB9A7, 3);  write8(m, indexed(m, kf_drawOrder_03C2, m->x, true), m->a);
        fetch(m, 0xB9AA, 3);  m->a = nz(m, read8(m, indexed(m, kf_objDistance_04DC, m->x, false)));
        fetch(m, 0xB9AD, 2);  write8(m, zp_index(m, 0x0000, m->x), m->a);
        fetch(m, 0xB9AF, 2);  m->x = nz(m, m->x - 1);
        fetch(m, 0xB9B0, 2);  if (!(m->p & Negative)) return branch(m, 0xB9B2, 0xB9A6);
        return leave(m, 0xB9B2, Fallthrough);
    }

    case 0xB9B2: {
        fetch(m, 0xB9B2, 2);  m->x = nz(m, 0x03);
        fetch(m, 0xB9B4, 2);  write8(m, 0x0005, m->x);
        return leave(m, 0xB9B6, Fallthrough);
    }

    case 0xB9B6: {
        fetch(m, 0xB9B6, 2);  m->y = nz(m, 0x00);
        return leave(m, 0xB9B8, Fallthrough);
    }

    case 0xB9B8: {
        fetch(m, 0xB9B8, 3);  m->x = nz(m, read8(m, indexed(m, kf_drawOrder_03C2, m->y, false)));
        fetch(m, 0xB9BB, 2);  m->a = nz(m, read8(m, zp_index(m, 0x0000, m->x)));
        fetch(m, 0xB9BD, 3);  m->x = nz(m, read8(m, indexed(m, 0x03C3, m->y, false)));
        fetch(m, 0xB9C0, 2);  Byte rhs = read8(m, zp_index(m, 0x0000, m->x)); compare(m, m->a, rhs);
        fetch(m, 0xB9C2, 2);  if (m->a < rhs) return branch(m, 0xB9C4, 0xB9CE);
        return leave(m, 0xB9C4, Fallthrough);
    }

    case 0xB9C4: {
        fetch(m, 0xB9C4, 3);  m->a = nz(m, read8(m, indexed(m, kf_drawOrder_03C2, m->y, false)));
        fetch(m, 0xB9C7, 3);  write8(m, indexed(m, 0x03C3, m->y, true), m->a);
        fetch(m, 0xB9CA, 2);  m->a = nz(m, m->x);
        fetch(m, 0xB9CB, 3);  write8(m, indexed(m, kf_drawOrder_03C2, m->y, true), m->a);
        return leave(m, 0xB9CE, Fallthrough);
    }

    case 0xB9CE: {
        fetch(m, 0xB9CE, 2);  m->y = nz(m, m->y + 1);
        fetch(m, 0xB9CF, 2);  Byte rhs = read8(m, 0x0005); compare(m, m->y, rhs);
        fetch(m, 0xB9D1, 2);  if (m->y != rhs) return branch(m, 0xB9D3, 0xB9B8);
        return leave(m, 0xB9D3, Fallthrough);
    }

    case 0xB9D3: {
        fetch(m, 0xB9D3, 2);  { Word at = 0x0005; Byte old = modify(m, at); write8(m, at, nz(m, old - 1)); }
        fetch(m, 0xB9D5, 2);  if (!(m->p & Zero)) return branch(m, 0xB9D7, 0xB9B6);
        return leave(m, 0xB9D7, Fallthrough);
    }

    case 0xB9D7: {
        fetch(m, 0xB9D7, 2);  read8(m, 0x100 + m->sp); m->pc = pull_pc(m);
        read8(m, m->pc++); return SubReturn;
    }

    case kf_CalcPlayerDistances_B9D8: {
        // @B9D8 Complement negative differences. Otherwise decrement only the low byte, so a tie stores $00FF.
        fetch(m, 0xB9D8, 2);  m->x = nz(m, 0x05);
        return leave(m, 0xB9DA, Fallthrough);
    }

    case 0xB9DA: {
        fetch(m, 0xB9DA, 2);  m->a = nz(m, 0x00);
        fetch(m, 0xB9DC, 2);  write8(m, 0x0000, m->a);
        fetch(m, 0xB9DE, 2);  write8(m, 0x0001, m->a);
        fetch(m, 0xB9E0, 2);  m->a = nz(m, read8(m, zp_index(m, kf_objWorldX_00CE, m->x)));
        fetch(m, 0xB9E2, 2);  m->p |= Carry;
        fetch(m, 0xB9E3, 2);  m->a = add_carry(m, (Byte)~read8(m, 0x00D4));
        fetch(m, 0xB9E5, 3);  write8(m, indexed(m, kf_objDistance_04DC, m->x, true), m->a);
        fetch(m, 0xB9E8, 2);  m->a = nz(m, read8(m, zp_index(m, kf_objWorldXHi_00DF, m->x)));
        fetch(m, 0xB9EA, 2);  m->a = add_carry(m, (Byte)~read8(m, 0x00E5));
        fetch(m, 0xB9EC, 2);  if (!(m->p & Negative)) return branch(m, 0xB9EE, 0xB9F4);
        return leave(m, 0xB9EE, Fallthrough);
    }

    case 0xB9EE: {
        fetch(m, 0xB9EE, 2);
        fetch(m, 0xB9EF, 2);  { Word at = 0x0000; Byte old = modify(m, at); write8(m, at, nz(m, old - 1)); }
        fetch(m, 0xB9F1, 3);  return leave(m, 0xB9F9, Jump);
    }

    case 0xB9F4: {
        fetch(m, 0xB9F4, 2);  { Word at = 0x0001; Byte old = modify(m, at); write8(m, at, nz(m, old - 1)); }
        fetch(m, 0xB9F6, 3);  return leave(m, 0xB9F9, Jump);
    }

    case 0xB9F9: {
        fetch(m, 0xB9F9, 2);  m->a = nz(m, m->a ^ read8(m, 0x0000));
        fetch(m, 0xB9FB, 3);  write8(m, indexed(m, kf_objDistanceHi_04E3, m->x, true), m->a);
        fetch(m, 0xB9FE, 3);  m->a = nz(m, read8(m, indexed(m, kf_objDistance_04DC, m->x, false)));
        fetch(m, 0xBA01, 2);  m->a = nz(m, m->a ^ read8(m, 0x0000));
        fetch(m, 0xBA03, 2);  m->p &= ~Carry;
        fetch(m, 0xBA04, 2);  m->a = add_carry(m, read8(m, 0x0001));
        fetch(m, 0xBA06, 3);  write8(m, indexed(m, kf_objDistance_04DC, m->x, true), m->a);
        fetch(m, 0xBA09, 2);  m->x = nz(m, m->x - 1);
        fetch(m, 0xBA0A, 2);  if (!(m->p & Negative)) return branch(m, 0xBA0C, 0xB9DA);
        return leave(m, 0xBA0C, Fallthrough);
    }

    case 0xBA0C: {
        fetch(m, 0xBA0C, 2);  read8(m, 0x100 + m->sp); m->pc = pull_pc(m);
        read8(m, m->pc++); return SubReturn;
    }

    case kf_CalcSideOfPlayer_BA0D: {
        // @BA0D Compare world X high bytes first and low bytes on a tie. Equal positions count as left of Thomas.
        fetch(m, 0xBA0D, 2);  m->x = nz(m, 0x0A);
        return leave(m, 0xBA0F, Fallthrough);
    }

    case 0xBA0F: {
        fetch(m, 0xBA0F, 2);  m->a = nz(m, read8(m, 0x00E5));
        fetch(m, 0xBA11, 2);  Byte rhs = read8(m, zp_index(m, kf_objWorldXHi_00DF, m->x)); compare(m, m->a, rhs);
        fetch(m, 0xBA13, 2);  if (m->a == rhs) return branch(m, 0xBA15, 0xBA25);
        return leave(m, 0xBA15, Fallthrough);
    }

    case 0xBA15: {
        fetch(m, 0xBA15, 2);
        fetch(m, 0xBA16, 2);  m->a = nz(m, read8(m, 0x00E5));
        fetch(m, 0xBA18, 2);  m->p |= Carry;
        fetch(m, 0xBA19, 2);  m->a = add_carry(m, (Byte)~read8(m, zp_index(m, kf_objWorldXHi_00DF, m->x)));
        fetch(m, 0xBA1B, 2);  m->a = nz(m, 0x00);
        fetch(m, 0xBA1D, 2);  m->a = add_carry(m, 0x00);
        fetch(m, 0xBA1F, 3);  write8(m, indexed(m, kf_objLeftOfPlayer_04EA, m->x, true), m->a);
        fetch(m, 0xBA22, 3);  return leave(m, 0xBA36, Jump);
    }

    case 0xBA25: {
        fetch(m, 0xBA25, 2);  m->a = nz(m, read8(m, 0x00D4));
        fetch(m, 0xBA27, 2);  m->p |= Carry;
        fetch(m, 0xBA28, 2);  m->a = add_carry(m, (Byte)~read8(m, zp_index(m, kf_objWorldX_00CE, m->x)));
        fetch(m, 0xBA2A, 2);  m->a = nz(m, 0x00);
        fetch(m, 0xBA2C, 2);  m->a = add_carry(m, 0x00);
        fetch(m, 0xBA2E, 3);  write8(m, indexed(m, kf_objLeftOfPlayer_04EA, m->x, true), m->a);
        fetch(m, 0xBA31, 3);  return leave(m, 0xBA36, Jump);
    }

    case 0xBA34: {
        fetch(m, 0xBA34, 2);
        fetch(m, 0xBA35, 2);
        return leave(m, 0xBA36, Fallthrough);
    }

    case 0xBA36: {
        fetch(m, 0xBA36, 2);  m->x = nz(m, m->x - 1);
        fetch(m, 0xBA37, 2);  if (!(m->p & Negative)) return branch(m, 0xBA39, 0xBA0F);
        return leave(m, 0xBA39, Fallthrough);
    }

    case 0xBA39: {
        fetch(m, 0xBA39, 2);  read8(m, 0x100 + m->sp); m->pc = pull_pc(m);
        read8(m, m->pc++); return SubReturn;
    }

    case kf_DrawFloor4Sprites_BA3A: {
        // @BA3A Only event $AC2A adds the mirrored tile pairs to list C, with the lower sprite 5 px below the upper.
        fetch(m, 0xBA3A, 2);  m->a = nz(m, read8(m, kf_floorEvent_005A));
        fetch(m, 0xBA3C, 2);  Byte rhs = 0x2A; compare(m, m->a, rhs);
        fetch(m, 0xBA3E, 2);  if (m->a != rhs) return branch(m, 0xBA40, 0xBAA4);
        return leave(m, 0xBA40, Fallthrough);
    }

    case 0xBA40: {
        fetch(m, 0xBA40, 2);  m->a = nz(m, read8(m, 0x005B));
        fetch(m, 0xBA42, 2);  Byte rhs = 0xAC; compare(m, m->a, rhs);
        fetch(m, 0xBA44, 2);  if (m->a != rhs) return branch(m, 0xBA46, 0xBAA4);
        return leave(m, 0xBA46, Fallthrough);
    }

    case 0xBA46: {
        fetch(m, 0xBA46, 2);  m->x = nz(m, 0x03);
        return leave(m, 0xBA48, Fallthrough);
    }

    case 0xBA48: {
        fetch(m, 0xBA48, 2);  m->a = nz(m, 0x02);
        fetch(m, 0xBA4A, 2);  write8(m, 0x0000, m->a);
        fetch(m, 0xBA4C, 2);  m->a = nz(m, 0x20);
        fetch(m, 0xBA4E, 2);  write8(m, 0x0005, m->a);
        fetch(m, 0xBA50, 2);  m->a = nz(m, 0x02);
        fetch(m, 0xBA52, 2);  if (!(m->p & Zero)) return branch(m, 0xBA54, 0xBA88);
        return leave(m, 0xBA54, Fallthrough);
    }

    case 0xBA54: {
        fetch(m, 0xBA54, 2);  m->y = nz(m, read8(m, kf_sprLenC_004D));
        fetch(m, 0xBA56, 3);  write8(m, indexed(m, 0x0733, m->y, true), m->a);
        fetch(m, 0xBA59, 3);  write8(m, indexed(m, 0x0737, m->y, true), m->a);
        fetch(m, 0xBA5C, 2);  m->a = nz(m, read8(m, 0x0001));
        fetch(m, 0xBA5E, 2);  Byte rhs = 0x01; compare(m, m->a, rhs);
        fetch(m, 0xBA60, 2);  if (m->a != rhs) return branch(m, 0xBA62, 0xBA86);
        return leave(m, 0xBA62, Fallthrough);
    }

    case 0xBA62: {
        fetch(m, 0xBA62, 3);  m->a = nz(m, read8(m, indexed(m, kf_flyerPointY_0450, m->x, false)));
        fetch(m, 0xBA65, 3);  write8(m, indexed(m, kf_sprListC_0730, m->y, true), m->a);
        fetch(m, 0xBA68, 2);  m->p &= ~Carry;
        fetch(m, 0xBA69, 2);  m->a = add_carry(m, 0x05);
        fetch(m, 0xBA6B, 3);  write8(m, indexed(m, 0x0734, m->y, true), m->a);
        fetch(m, 0xBA6E, 2);  m->a = nz(m, 0xF1);
        fetch(m, 0xBA70, 3);  write8(m, indexed(m, 0x0731, m->y, true), m->a);
        fetch(m, 0xBA73, 3);  write8(m, indexed(m, 0x0735, m->y, true), m->a);
        fetch(m, 0xBA76, 2);  m->a = nz(m, read8(m, 0x0005));
        fetch(m, 0xBA78, 3);  write8(m, indexed(m, 0x0732, m->y, true), m->a);
        fetch(m, 0xBA7B, 2);  m->a = nz(m, m->a ^ 0x80);
        fetch(m, 0xBA7D, 3);  write8(m, indexed(m, 0x0736, m->y, true), m->a);
        fetch(m, 0xBA80, 2);  m->a = nz(m, m->y);
        fetch(m, 0xBA81, 2);  m->p &= ~Carry;
        fetch(m, 0xBA82, 2);  m->a = add_carry(m, 0x08);
        fetch(m, 0xBA84, 2);  write8(m, kf_sprLenC_004D, m->a);
        return leave(m, 0xBA86, Fallthrough);
    }

    case 0xBA86: {
        fetch(m, 0xBA86, 2);  m->a = nz(m, 0x06);
        return leave(m, 0xBA88, Fallthrough);
    }

    case 0xBA88: {
        fetch(m, 0xBA88, 2);  write8(m, 0x0003, m->a);
        fetch(m, 0xBA8A, 2);  m->a = nz(m, read8(m, 0x0005));
        fetch(m, 0xBA8C, 2);  m->a = nz(m, m->a ^ 0x40);
        fetch(m, 0xBA8E, 2);  write8(m, 0x0005, m->a);
        fetch(m, 0xBA90, 2);  m->a = nz(m, read8(m, zp_index(m, 0x00A6, m->x)));
        fetch(m, 0xBA92, 2);  write8(m, 0x0001, m->a);
        fetch(m, 0xBA94, 2);  m->a = nz(m, read8(m, zp_index(m, 0x0095, m->x)));
        fetch(m, 0xBA96, 2);  m->p |= Carry;
        fetch(m, 0xBA97, 2);  m->a = add_carry(m, (Byte)~read8(m, 0x0003));
        fetch(m, 0xBA99, 2);  if (m->p & Carry) return branch(m, 0xBA9B, 0xBA9D);
        return leave(m, 0xBA9B, Fallthrough);
    }

    case 0xBA9B: {
        fetch(m, 0xBA9B, 2);  { Word at = 0x0001; Byte old = modify(m, at); write8(m, at, nz(m, old - 1)); }
        return leave(m, 0xBA9D, Fallthrough);
    }

    case 0xBA9D: {
        fetch(m, 0xBA9D, 2);  { Word at = 0x0000; Byte old = modify(m, at); write8(m, at, nz(m, old - 1)); }
        fetch(m, 0xBA9F, 2);  if (!(m->p & Negative)) return branch(m, 0xBAA1, 0xBA54);
        return leave(m, 0xBAA1, Fallthrough);
    }

    case 0xBAA1: {
        fetch(m, 0xBAA1, 2);  m->x = nz(m, m->x - 1);
        fetch(m, 0xBAA2, 2);  if (!(m->p & Negative)) return branch(m, 0xBAA4, 0xBA48);
        return leave(m, 0xBAA4, Fallthrough);
    }

    case 0xBAA4: {
        fetch(m, 0xBAA4, 2);  read8(m, 0x100 + m->sp); m->pc = pull_pc(m);
        read8(m, m->pc++); return SubReturn;
    }

    case kf_DrawPagePlaque_BAA5: {
        // @BAA5 Queue two rows of three tiles once per scroll window. Reset the latch when bits 4 and 5 of scroll X are clear.
        fetch(m, 0xBAA5, 2);  m->a = nz(m, read8(m, kf_scrollX_0012));
        fetch(m, 0xBAA7, 2);  m->a = nz(m, m->a & 0x70);
        fetch(m, 0xBAA9, 2);  if (m->p & Zero) return branch(m, 0xBAAB, 0xBAAF);
        return leave(m, 0xBAAB, Fallthrough);
    }

    case 0xBAAB: {
        fetch(m, 0xBAAB, 2);  m->a = nz(m, m->a & 0x30);
        fetch(m, 0xBAAD, 2);  if (m->p & Zero) return branch(m, 0xBAAF, 0xBAB5);
        return leave(m, 0xBAAF, Fallthrough);
    }

    case 0xBAAF: {
        fetch(m, 0xBAAF, 2);  m->a = nz(m, 0x00);
        fetch(m, 0xBAB1, 3);  write8(m, kf_plaqueDrawn_0385, m->a);
        return leave(m, 0xBAB4, Fallthrough);
    }

    case 0xBAB4: {
        fetch(m, 0xBAB4, 2);  read8(m, 0x100 + m->sp); m->pc = pull_pc(m);
        read8(m, m->pc++); return SubReturn;
    }

    case 0xBAB5: {
        fetch(m, 0xBAB5, 3);  m->a = nz(m, read8(m, kf_plaqueDrawn_0385));
        fetch(m, 0xBAB8, 2);  if (!(m->p & Zero)) return branch(m, 0xBABA, 0xBAB4);
        return leave(m, 0xBABA, Fallthrough);
    }

    case 0xBABA: {
        fetch(m, 0xBABA, 3);  m->a = nz(m, read8(m, kf_floorGoesRight_0372));
        fetch(m, 0xBABD, 2);  if (!(m->p & Zero)) return branch(m, 0xBABF, 0xBAD0);
        return leave(m, 0xBABF, Fallthrough);
    }

    case 0xBABF: {
        fetch(m, 0xBABF, 2);  m->a = nz(m, read8(m, kf_scrollPage_0065));
        fetch(m, 0xBAC1, 2);  m->a = nz(m, m->a ^ 0x07);
        fetch(m, 0xBAC3, 2);  m->x = nz(m, m->a);
        fetch(m, 0xBAC4, 2);  m->a = nz(m, read8(m, kf_scrollX_0012));
        fetch(m, 0xBAC6, 2);  if (!(m->p & Negative)) return branch(m, 0xBAC8, 0xBACA);
        return leave(m, 0xBAC8, Fallthrough);
    }

    case 0xBAC8: {
        fetch(m, 0xBAC8, 2);  m->x = nz(m, m->x - 1);
        fetch(m, 0xBAC9, 2);  m->x = nz(m, m->x - 1);
        return leave(m, 0xBACA, Fallthrough);
    }

    case 0xBACA: {
        fetch(m, 0xBACA, 2);  m->x = nz(m, m->x - 1);
        fetch(m, 0xBACB, 2);  m->a = nz(m, read8(m, kf_scrollNametable_0061));
        fetch(m, 0xBACD, 3);  return leave(m, 0xBADD, Jump);
    }

    case 0xBAD0: {
        fetch(m, 0xBAD0, 2);  m->x = nz(m, read8(m, kf_scrollPage_0065));
        fetch(m, 0xBAD2, 2);  m->a = nz(m, read8(m, kf_scrollX_0012));
        fetch(m, 0xBAD4, 2);  if (m->p & Negative) return branch(m, 0xBAD6, 0xBAD8);
        return leave(m, 0xBAD6, Fallthrough);
    }

    case 0xBAD6: {
        fetch(m, 0xBAD6, 2);  m->x = nz(m, m->x - 1);
        fetch(m, 0xBAD7, 2);  m->x = nz(m, m->x - 1);
        return leave(m, 0xBAD8, Fallthrough);
    }

    case 0xBAD8: {
        fetch(m, 0xBAD8, 2);  m->x = nz(m, m->x + 1);
        fetch(m, 0xBAD9, 2);  m->a = nz(m, read8(m, kf_scrollNametable_0061));
        fetch(m, 0xBADB, 2);  m->a = nz(m, m->a ^ 0x01);
        return leave(m, 0xBADD, Fallthrough);
    }

    case 0xBADD: {
        fetch(m, 0xBADD, 2);  write8(m, 0x0000, m->a);
        fetch(m, 0xBADF, 2);  Byte rhs = 0x07; compare(m, m->x, rhs);
        fetch(m, 0xBAE1, 2);  if (m->x >= rhs) return branch(m, 0xBAE3, 0xBB47);
        return leave(m, 0xBAE3, Fallthrough);
    }

    case 0xBAE3: {
        fetch(m, 0xBAE3, 2);  write8(m, 0x0001, m->x);
        fetch(m, 0xBAE5, 2);  m->a = nz(m, 0x03);
        fetch(m, 0xBAE7, 2);  write8(m, 0x0002, m->a);
        fetch(m, 0xBAE9, 2);  Byte rhs = 0x06; compare(m, m->x, rhs);
        fetch(m, 0xBAEB, 2);  if (m->x == rhs) return branch(m, 0xBAED, 0xBAEF);
        return leave(m, 0xBAED, Fallthrough);
    }

    case 0xBAED: {
        fetch(m, 0xBAED, 2);  m->a = nz(m, 0x00);
        return leave(m, 0xBAEF, Fallthrough);
    }

    case 0xBAEF: {
        fetch(m, 0xBAEF, 2);  m->x = nz(m, m->a);
        fetch(m, 0xBAF0, 3);  m->y = nz(m, read8(m, kf_ppuBufLen_0300));
        return leave(m, 0xBAF3, Fallthrough);
    }

    case 0xBAF3: {
        fetch(m, 0xBAF3, 3);  m->a = nz(m, read8(m, indexed(m, kf_PlaqueSidesTop_A476, m->x, false)));
        fetch(m, 0xBAF6, 3);  write8(m, indexed(m, 0x0304, m->y, true), m->a);
        fetch(m, 0xBAF9, 3);  m->a = nz(m, read8(m, indexed(m, kf_PlaqueSidesBottom_A47C, m->x, false)));
        fetch(m, 0xBAFC, 3);  write8(m, indexed(m, 0x030A, m->y, true), m->a);
        fetch(m, 0xBAFF, 2);  m->x = nz(m, m->x + 1);
        fetch(m, 0xBB00, 2);  m->y = nz(m, m->y + 1);
        fetch(m, 0xBB01, 2);  { Word at = 0x0002; Byte old = modify(m, at); write8(m, at, nz(m, old - 1)); }
        fetch(m, 0xBB03, 2);  if (!(m->p & Zero)) return branch(m, 0xBB05, 0xBAF3);
        return leave(m, 0xBB05, Fallthrough);
    }

    case 0xBB05: {
        fetch(m, 0xBB05, 2);  m->a = nz(m, read8(m, 0x0001));
        fetch(m, 0xBB07, 2);  m->a = shift_left(m, m->a, false);
        fetch(m, 0xBB08, 2);  m->x = nz(m, m->a);
        fetch(m, 0xBB09, 3);  m->y = nz(m, read8(m, kf_ppuBufLen_0300));
        fetch(m, 0xBB0C, 2);  m->a = nz(m, read8(m, 0x0000));
        fetch(m, 0xBB0E, 2);  m->a = shift_left(m, m->a, false);
        fetch(m, 0xBB0F, 2);  m->a = shift_left(m, m->a, false);
        fetch(m, 0xBB10, 2);  m->a = nz(m, m->a | 0x21);
        fetch(m, 0xBB12, 3);  write8(m, indexed(m, kf_ppuBuffer_0301, m->y, true), m->a);
        fetch(m, 0xBB15, 3);  write8(m, indexed(m, 0x0307, m->y, true), m->a);
        fetch(m, 0xBB18, 3);  m->a = nz(m, read8(m, kf_plaqueColumn_0384));
        fetch(m, 0xBB1B, 3);  write8(m, indexed(m, 0x0302, m->y, true), m->a);
        fetch(m, 0xBB1E, 2);  m->p &= ~Carry;
        fetch(m, 0xBB1F, 2);  m->a = add_carry(m, 0x20);
        fetch(m, 0xBB21, 3);  write8(m, indexed(m, 0x0308, m->y, true), m->a);
        fetch(m, 0xBB24, 2);  m->a = nz(m, 0x03);
        fetch(m, 0xBB26, 3);  write8(m, indexed(m, 0x0303, m->y, true), m->a);
        fetch(m, 0xBB29, 3);  write8(m, indexed(m, 0x0309, m->y, true), m->a);
        fetch(m, 0xBB2C, 3);  m->a = nz(m, read8(m, indexed(m, kf_PlaqueNumeralTop_A468, m->x, false)));
        fetch(m, 0xBB2F, 3);  write8(m, indexed(m, 0x0305, m->y, true), m->a);
        fetch(m, 0xBB32, 3);  m->a = nz(m, read8(m, indexed(m, kf_PlaqueNumeralBottom_A469, m->x, false)));
        fetch(m, 0xBB35, 3);  write8(m, indexed(m, 0x030B, m->y, true), m->a);
        fetch(m, 0xBB38, 2);  m->a = nz(m, 0x00);
        fetch(m, 0xBB3A, 3);  write8(m, indexed(m, 0x030D, m->y, true), m->a);
        fetch(m, 0xBB3D, 2);  m->a = nz(m, m->y);
        fetch(m, 0xBB3E, 2);  m->p &= ~Carry;
        fetch(m, 0xBB3F, 2);  m->a = add_carry(m, 0x12);
        fetch(m, 0xBB41, 3);  write8(m, kf_ppuBufLen_0300, m->a);
        fetch(m, 0xBB44, 3);  write8(m, kf_plaqueDrawn_0385, m->a);
        return leave(m, 0xBB47, Fallthrough);
    }

    case 0xBB47: {
        fetch(m, 0xBB47, 2);  read8(m, 0x100 + m->sp); m->pc = pull_pc(m);
        read8(m, m->pc++); return SubReturn;
    }

    case kf_SpawnSylvia_BB48: {
        // @BB48 Activate Sylvia in slot 0 at world X 64 px and Y 151 px. Mode 5 also sets her screen X directly.
        fetch(m, 0xBB48, 2);  m->a = nz(m, 0x12);
        fetch(m, 0xBB4A, 2);  write8(m, kf_objType_0087, m->a);
        fetch(m, 0xBB4C, 2);  m->a = nz(m, 0x01);
        fetch(m, 0xBB4E, 2);  write8(m, kf_objState_0080, m->a);
        fetch(m, 0xBB50, 2);  m->a = nz(m, 0x97);
        fetch(m, 0xBB52, 2);  write8(m, kf_objY_00B0, m->a);
        fetch(m, 0xBB54, 2);  m->a = nz(m, 0x00);
        fetch(m, 0xBB56, 2);  write8(m, kf_objWorldXHi_00DF, m->a);
        fetch(m, 0xBB58, 2);  m->a = nz(m, 0x40);
        fetch(m, 0xBB5A, 2);  write8(m, kf_objWorldX_00CE, m->a);
        fetch(m, 0xBB5C, 2);  m->a = nz(m, 0x00);
        fetch(m, 0xBB5E, 2);  write8(m, kf_objPose_00B7, m->a);
        fetch(m, 0xBB60, 2);  m->a = nz(m, read8(m, kf_gameMode_0051));
        fetch(m, 0xBB62, 2);  Byte rhs = 0x05; compare(m, m->a, rhs);
        fetch(m, 0xBB64, 2);  if (m->a != rhs) return branch(m, 0xBB66, 0xBB6E);
        return leave(m, 0xBB66, Fallthrough);
    }

    case 0xBB66: {
        fetch(m, 0xBB66, 2);  m->a = nz(m, 0x01);
        fetch(m, 0xBB68, 2);  write8(m, kf_objXHi_009F, m->a);
        fetch(m, 0xBB6A, 2);  m->a = nz(m, 0x40);
        fetch(m, 0xBB6C, 2);  write8(m, kf_objX_008E, m->a);
        return leave(m, 0xBB6E, Fallthrough);
    }

    case 0xBB6E: {
        fetch(m, 0xBB6E, 2);  read8(m, 0x100 + m->sp); m->pc = pull_pc(m);
        read8(m, m->pc++); return SubReturn;
    }

    case kf_SetKnifeThrowParams_BDC4: {
        // @BDC4 Difficulty sets the turn delay and throw quota. Tiers 2 and 3 use fixed low-throw thresholds $66 and $80.
        fetch(m, 0xBDC4, 2);  m->x = nz(m, read8(m, kf_difficulty_00BE));
        fetch(m, 0xBDC6, 3);  m->a = nz(m, read8(m, indexed(m, kf_KnifeTurnDelay_BB80, m->x, false)));
        fetch(m, 0xBDC9, 3);  write8(m, kf_throwerTurnDelay_0382, m->a);
        fetch(m, 0xBDCC, 3);  m->a = nz(m, read8(m, indexed(m, kf_KnifeThrowsPerTurn_BB8C, m->x, false)));
        fetch(m, 0xBDCF, 3);  write8(m, kf_throwsPerTurn_0381, m->a);
        fetch(m, 0xBDD2, 2);  m->y = nz(m, read8(m, kf_floor_005F));
        fetch(m, 0xBDD4, 2);  Byte rhs = 0x02; compare(m, m->x, rhs);
        fetch(m, 0xBDD6, 2);  if (m->x >= rhs) return branch(m, 0xBDD8, 0xBDDD);
        return leave(m, 0xBDD8, Fallthrough);
    }

    case 0xBDD8: {
        fetch(m, 0xBDD8, 3);  m->a = nz(m, read8(m, indexed(m, kf_KnifeLowChance_BB7B, m->y, false)));
        fetch(m, 0xBDDB, 2);  if (!(m->p & Zero)) return branch(m, 0xBDDD, 0xBDE7);
        return leave(m, 0xBDDD, Fallthrough);
    }

    case 0xBDDD: {
        fetch(m, 0xBDDD, 2);  Byte rhs = 0x02; compare(m, m->x, rhs);
        fetch(m, 0xBDDF, 2);  if (m->x != rhs) return branch(m, 0xBDE1, 0xBDE5);
        return leave(m, 0xBDE1, Fallthrough);
    }

    case 0xBDE1: {
        fetch(m, 0xBDE1, 2);  m->a = nz(m, 0x66);
        fetch(m, 0xBDE3, 2);  if (!(m->p & Zero)) return branch(m, 0xBDE5, 0xBDE7);
        return leave(m, 0xBDE5, Fallthrough);
    }

    case 0xBDE5: {
        fetch(m, 0xBDE5, 2);  m->a = nz(m, 0x80);
        return leave(m, 0xBDE7, Fallthrough);
    }

    case 0xBDE7: {
        fetch(m, 0xBDE7, 3);  write8(m, kf_lowThrowChance_0383, m->a);
        fetch(m, 0xBDEA, 2);  read8(m, 0x100 + m->sp); m->pc = pull_pc(m);
        read8(m, m->pc++); return SubReturn;
    }

    case kf_KnifeThrowerHandler_BDEB: {
        // @BDEB Offscreen throwers take the walking path. Only screen X high byte $01 allows the throw sequence.
        fetch(m, 0xBDEB, 2);  m->a = nz(m, 0x01);
        fetch(m, 0xBDED, 2);  Byte rhs = read8(m, zp_index(m, kf_objXHi_009F, m->x)); compare(m, m->a, rhs);
        fetch(m, 0xBDEF, 2);  if (m->a == rhs) return branch(m, 0xBDF1, 0xBE4F);
        return leave(m, 0xBDF1, Fallthrough);
    }

    case 0xBDF1: {
        fetch(m, 0xBDF1, 2);  m->a = nz(m, read8(m, zp_index(m, kf_objActTimer_002B, m->x)));
        fetch(m, 0xBDF3, 2);  if (!(m->p & Zero)) return branch(m, 0xBDF5, 0xBDFF);
        return leave(m, 0xBDF5, Fallthrough);
    }

    case 0xBDF5: {
        fetch(m, 0xBDF5, 2);  m->a = nz(m, read8(m, zp_index(m, kf_objPose_00B7, m->x)));
        fetch(m, 0xBDF7, 2);  m->a = nz(m, m->a ^ 0x01);
        fetch(m, 0xBDF9, 2);  write8(m, zp_index(m, kf_objPose_00B7, m->x), m->a);
        fetch(m, 0xBDFB, 2);  m->a = nz(m, 0x07);
        fetch(m, 0xBDFD, 2);  write8(m, zp_index(m, kf_objActTimer_002B, m->x), m->a);
        return leave(m, 0xBDFF, Fallthrough);
    }

    case 0xBDFF: {
        fetch(m, 0xBDFF, 2);  m->a = nz(m, 0x00);
        fetch(m, 0xBE01, 3);  write8(m, indexed(m, kf_throwerHold_03E4, m->x, true), m->a);
        fetch(m, 0xBE04, 2);  m->a = nz(m, read8(m, kf_floor_005F));
        fetch(m, 0xBE06, 2);  Byte rhs = 0x04; compare(m, m->a, rhs);
        fetch(m, 0xBE08, 2);  if (m->a != rhs) return branch(m, 0xBE0A, 0xBE1C);
        return leave(m, 0xBE0A, Fallthrough);
    }

    case 0xBE0A: {
        fetch(m, 0xBE0A, 2);  m->a = nz(m, read8(m, 0x0085));
        fetch(m, 0xBE0C, 2);  if (m->p & Zero) return branch(m, 0xBE0E, 0xBE1C);
        return leave(m, 0xBE0E, Fallthrough);
    }

    case 0xBE0E: {
        fetch(m, 0xBE0E, 2);  m->a = nz(m, read8(m, zp_index(m, kf_objFacing_00C0, m->x)));
        fetch(m, 0xBE10, 2);  if (!(m->p & Zero)) return branch(m, 0xBE12, 0xBE1C);
        return leave(m, 0xBE12, Fallthrough);
    }

    case 0xBE12: {
        fetch(m, 0xBE12, 2);  m->a = nz(m, read8(m, zp_index(m, kf_objWorldXHi_00DF, m->x)));
        fetch(m, 0xBE14, 2);  Byte rhs = 0x03; compare(m, m->a, rhs);
        fetch(m, 0xBE16, 2);  if (m->a >= rhs) return branch(m, 0xBE18, 0xBE43);
        return leave(m, 0xBE18, Fallthrough);
    }

    case 0xBE18: {
        fetch(m, 0xBE18, 2);  m->a = nz(m, 0x03);
        fetch(m, 0xBE1A, 2);  if (!(m->p & Zero)) return branch(m, 0xBE1C, 0xBE30);
        return leave(m, 0xBE1C, Fallthrough);
    }

    case 0xBE1C: {
        fetch(m, 0xBE1C, 3);  m->y = nz(m, read8(m, kf_floorGoesRight_0372));
        fetch(m, 0xBE1F, 2);  m->a = nz(m, read8(m, zp_index(m, kf_objFacing_00C0, m->x)));
        fetch(m, 0xBE21, 2);  if (m->p & Zero) return branch(m, 0xBE23, 0xBE38);
        return leave(m, 0xBE23, Fallthrough);
    }

    case 0xBE23: {
        fetch(m, 0xBE23, 2);  m->a = nz(m, read8(m, zp_index(m, kf_objWorldXHi_00DF, m->x)));
        fetch(m, 0xBE25, 2);  Byte rhs = 0x06; compare(m, m->a, rhs);
        fetch(m, 0xBE27, 2);  if (m->a != rhs) return branch(m, 0xBE29, 0xBE43);
        return leave(m, 0xBE29, Fallthrough);
    }

    case 0xBE29: {
        fetch(m, 0xBE29, 2);  m->a = nz(m, read8(m, zp_index(m, kf_objWorldX_00CE, m->x)));
        fetch(m, 0xBE2B, 3);  Byte rhs = read8(m, indexed(m, kf_KnifeThrowerMinX_BDC0, m->y, false)); compare(m, m->a, rhs);
        fetch(m, 0xBE2E, 2);  if (m->a < rhs) return branch(m, 0xBE30, 0xBE43);
        return leave(m, 0xBE30, Fallthrough);
    }

    case 0xBE30: {
        fetch(m, 0xBE30, 3);  write8(m, indexed(m, kf_throwerHold_03E4, m->x, true), m->a);
        fetch(m, 0xBE33, 2);  m->a = nz(m, 0x00);
        fetch(m, 0xBE35, 2);  write8(m, zp_index(m, kf_objPose_00B7, m->x), m->a);
        fetch(m, 0xBE37, 2);  read8(m, 0x100 + m->sp); m->pc = pull_pc(m);
        read8(m, m->pc++); return SubReturn;
    }

    case 0xBE38: {
        fetch(m, 0xBE38, 2);  m->a = nz(m, read8(m, zp_index(m, kf_objWorldXHi_00DF, m->x)));
        fetch(m, 0xBE3A, 2);  if (!(m->p & Zero)) return branch(m, 0xBE3C, 0xBE43);
        return leave(m, 0xBE3C, Fallthrough);
    }

    case 0xBE3C: {
        fetch(m, 0xBE3C, 2);  m->a = nz(m, read8(m, zp_index(m, kf_objWorldX_00CE, m->x)));
        fetch(m, 0xBE3E, 3);  Byte rhs = read8(m, indexed(m, kf_KnifeThrowerMaxX_BDC2, m->y, false)); compare(m, m->a, rhs);
        fetch(m, 0xBE41, 2);  if (m->a < rhs) return branch(m, 0xBE43, 0xBE46);
        return leave(m, 0xBE43, Fallthrough);
    }

    case 0xBE43: {
        fetch(m, 0xBE43, 3);  return leave(m, kf_WalkStepNormal_B204, Jump);
    }

    case 0xBE46: {
        fetch(m, 0xBE46, 2);  m->a = nz(m, 0x01);
        fetch(m, 0xBE48, 3);  write8(m, indexed(m, kf_throwerHold_03E4, m->x, true), m->a);
        fetch(m, 0xBE4B, 2);  m->a = shift_right(m, m->a, false);
        fetch(m, 0xBE4C, 2);  write8(m, zp_index(m, kf_objPose_00B7, m->x), m->a);
        fetch(m, 0xBE4E, 2);  read8(m, 0x100 + m->sp); m->pc = pull_pc(m);
        read8(m, m->pc++); return SubReturn;
    }

    case 0xBE4F: {
        // @BE4F A strike bypasses the range and cooldown checks, but a knife still in flight blocks a fresh wind-up.
        fetch(m, 0xBE4F, 3);  m->a = nz(m, read8(m, indexed(m, kf_objWasHit_0490, m->x, false)));
        fetch(m, 0xBE52, 2);  if (!(m->p & Zero)) return branch(m, 0xBE54, 0xBE64);
        return leave(m, 0xBE54, Fallthrough);
    }

    case 0xBE54: {
        fetch(m, 0xBE54, 2);  m->a = nz(m, read8(m, zp_index(m, kf_objPose_00B7, m->x)));
        fetch(m, 0xBE56, 2);  Byte rhs = 0x03; compare(m, m->a, rhs);
        fetch(m, 0xBE58, 2);  if (m->a >= rhs) return branch(m, 0xBE5A, 0xBE8A);
        return leave(m, 0xBE5A, Fallthrough);
    }

    case 0xBE5A: {
        fetch(m, 0xBE5A, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0xBE5C); read8(m, 0xBE5C);
        return leave(m, kf_KnifeThrowerKeepRange_BF15, Call); /* resumes at 0xBE5D unless redirected */
    }

    case 0xBE5D: {
        fetch(m, 0xBE5D, 2);  if (m->p & Zero) return branch(m, 0xBE5F, 0xBDF1);
        return leave(m, 0xBE5F, Fallthrough);
    }

    case 0xBE5F: {
        fetch(m, 0xBE5F, 2);  Byte rhs = 0x02; compare(m, m->a, rhs);
        fetch(m, 0xBE61, 2);  if (m->a != rhs) return branch(m, 0xBE63, 0xBE64);
        return leave(m, 0xBE63, Fallthrough);
    }

    case 0xBE63: {
        fetch(m, 0xBE63, 2);  read8(m, 0x100 + m->sp); m->pc = pull_pc(m);
        read8(m, m->pc++); return SubReturn;
    }

    case 0xBE64: {
        fetch(m, 0xBE64, 3);  m->a = nz(m, read8(m, indexed(m, kf_knifeState_03EC, m->x, false)));
        fetch(m, 0xBE67, 2);  if (m->p & Zero) return branch(m, 0xBE69, 0xBE6C);
        return leave(m, 0xBE69, Fallthrough);
    }

    case 0xBE69: {
        fetch(m, 0xBE69, 3);  return leave(m, 0xBF0B, Jump);
    }

    case 0xBE6C: {
        fetch(m, 0xBE6C, 2);  write8(m, zp_index(m, kf_objActTimer_002B, m->x), m->a);
        fetch(m, 0xBE6E, 3);  write8(m, indexed(m, kf_objWasHit_0490, m->x, true), m->a);
        fetch(m, 0xBE71, 2);  write8(m, zp_index(m, kf_objFacing_00C0, m->x), m->a);
        fetch(m, 0xBE73, 2);  m->a = nz(m, read8(m, zp_index(m, kf_objState_0080, m->x)));
        fetch(m, 0xBE75, 2);  m->a = nz(m, m->a & 0x02);
        fetch(m, 0xBE77, 2);  if (m->p & Zero) return branch(m, 0xBE79, 0xBE7B);
        return leave(m, 0xBE79, Fallthrough);
    }

    case 0xBE79: {
        fetch(m, 0xBE79, 2);  { Word at = zp_index(m, kf_objFacing_00C0, m->x); Byte old = modify(m, at); write8(m, at, nz(m, old + 1)); }
        return leave(m, 0xBE7B, Fallthrough);
    }

    case 0xBE7B: {
        // @BE7B Choose low only when the random byte is below the value at $0383. Equality selects high.
        fetch(m, 0xBE7B, 2);  m->y = nz(m, 0x00);
        fetch(m, 0xBE7D, 2);  m->a = nz(m, read8(m, kf_rngState_0018));
        fetch(m, 0xBE7F, 3);  Byte rhs = read8(m, kf_lowThrowChance_0383); compare(m, m->a, rhs);
        fetch(m, 0xBE82, 2);  if (m->a >= rhs) return branch(m, 0xBE84, 0xBE86);
        return leave(m, 0xBE84, Fallthrough);
    }

    case 0xBE84: {
        fetch(m, 0xBE84, 2);  m->y = nz(m, m->y + 1);
        fetch(m, 0xBE85, 2);  m->y = nz(m, m->y + 1);
        return leave(m, 0xBE86, Fallthrough);
    }

    case 0xBE86: {
        fetch(m, 0xBE86, 2);  m->a = nz(m, m->y);
        fetch(m, 0xBE87, 3);  write8(m, indexed(m, kf_knifeThrowStep_03E8, m->x, true), m->a);
        return leave(m, 0xBE8A, Fallthrough);
    }

    case 0xBE8A: {
        fetch(m, 0xBE8A, 2);  m->a = nz(m, read8(m, zp_index(m, kf_objActTimer_002B, m->x)));
        fetch(m, 0xBE8C, 2);  if (!(m->p & Zero)) return branch(m, 0xBE8E, 0xBE63);
        return leave(m, 0xBE8E, Fallthrough);
    }

    case 0xBE8E: {
        fetch(m, 0xBE8E, 2);  m->a = nz(m, read8(m, zp_index(m, kf_objPose_00B7, m->x)));
        fetch(m, 0xBE90, 2);  Byte rhs = 0x04; compare(m, m->a, rhs);
        fetch(m, 0xBE92, 2);  if (m->a == rhs) return branch(m, 0xBE94, 0xBEE0);
        return leave(m, 0xBE94, Fallthrough);
    }

    case 0xBE94: {
        fetch(m, 0xBE94, 2);  Byte rhs = 0x06; compare(m, m->a, rhs);
        fetch(m, 0xBE96, 2);  if (m->a == rhs) return branch(m, 0xBE98, 0xBEE0);
        return leave(m, 0xBE98, Fallthrough);
    }

    case 0xBE98: {
        fetch(m, 0xBE98, 3);  m->a = nz(m, read8(m, indexed(m, kf_knifeThrowStep_03E8, m->x, false)));
        fetch(m, 0xBE9B, 2);  m->y = nz(m, m->a);
        fetch(m, 0xBE9C, 3);  { Word at = indexed(m, kf_knifeThrowStep_03E8, m->x, true); Byte old = modify(m, at); write8(m, at, nz(m, old + 1)); }
        fetch(m, 0xBE9F, 3);  m->a = nz(m, read8(m, indexed(m, kf_KnifeThrowPoses_BB90, m->y, false)));
        fetch(m, 0xBEA2, 2);  write8(m, zp_index(m, kf_objPose_00B7, m->x), m->a);
        fetch(m, 0xBEA4, 2);  Byte rhs = 0x04; compare(m, m->a, rhs);
        fetch(m, 0xBEA6, 2);  if (m->a == rhs) return branch(m, 0xBEA8, 0xBEAC);
        return leave(m, 0xBEA8, Fallthrough);
    }

    case 0xBEA8: {
        fetch(m, 0xBEA8, 2);  Byte rhs = 0x06; compare(m, m->a, rhs);
        fetch(m, 0xBEAA, 2);  if (m->a != rhs) return branch(m, 0xBEAC, 0xBEDB);
        return leave(m, 0xBEAC, Fallthrough);
    }

    case 0xBEAC: {
        // @BEAC Poses 4 and 6 release the knife 8 px ahead of the thrower using the stored screen X.
        fetch(m, 0xBEAC, 2);  m->a = nz(m, read8(m, zp_index(m, kf_objFacing_00C0, m->x)));
        fetch(m, 0xBEAE, 2);  if (!(m->p & Zero)) return branch(m, 0xBEB0, 0xBEB9);
        return leave(m, 0xBEB0, Fallthrough);
    }

    case 0xBEB0: {
        fetch(m, 0xBEB0, 2);  m->a = nz(m, 0x01);
        fetch(m, 0xBEB2, 3);  write8(m, indexed(m, kf_knifeState_03EC, m->x, true), m->a);
        fetch(m, 0xBEB5, 2);  m->a = nz(m, 0xF8);
        fetch(m, 0xBEB7, 2);  if (!(m->p & Zero)) return branch(m, 0xBEB9, 0xBEC0);
        return leave(m, 0xBEB9, Fallthrough);
    }

    case 0xBEB9: {
        fetch(m, 0xBEB9, 2);  m->a = nz(m, 0x11);
        fetch(m, 0xBEBB, 3);  write8(m, indexed(m, kf_knifeState_03EC, m->x, true), m->a);
        fetch(m, 0xBEBE, 2);  m->a = nz(m, 0x08);
        return leave(m, 0xBEC0, Fallthrough);
    }

    case 0xBEC0: {
        fetch(m, 0xBEC0, 2);  m->p &= ~Carry;
        fetch(m, 0xBEC1, 2);  m->a = add_carry(m, read8(m, zp_index(m, kf_objX_008E, m->x)));
        fetch(m, 0xBEC3, 3);  write8(m, indexed(m, kf_knifeX_03D4, m->x, true), m->a);
        fetch(m, 0xBEC6, 3);  m->a = nz(m, read8(m, indexed(m, kf_knifeThrowStep_03E8, m->x, false)));
        fetch(m, 0xBEC9, 2);  m->a = shift_right(m, m->a, false);
        fetch(m, 0xBECA, 2);  m->a = shift_right(m, m->a, false);
        fetch(m, 0xBECB, 2);  m->y = nz(m, m->a);
        fetch(m, 0xBECC, 3);  m->a = nz(m, read8(m, indexed(m, kf_KnifeY_BB75, m->y, false)));
        fetch(m, 0xBECF, 3);  write8(m, indexed(m, kf_knifeY_03D0, m->x, true), m->a);
        fetch(m, 0xBED2, 2);  m->a = nz(m, 0xF0);
        fetch(m, 0xBED4, 3);  write8(m, indexed(m, kf_knifeThrowStep_03E8, m->x, true), m->a);
        fetch(m, 0xBED7, 2);  m->a = nz(m, 0x04);
        fetch(m, 0xBED9, 2);  write8(m, kf_noiseSfxQueue_00FC, m->a);
        return leave(m, 0xBEDB, Fallthrough);
    }

    case 0xBEDB: {
        // @BEDB Load 14 ticks for both wind-up and release poses. An uninterrupted wind-up releases after 14 updates.
        fetch(m, 0xBEDB, 2);  m->a = nz(m, 0x0E);
        fetch(m, 0xBEDD, 2);  write8(m, zp_index(m, kf_objActTimer_002B, m->x), m->a);
        fetch(m, 0xBEDF, 2);  read8(m, 0x100 + m->sp); m->pc = pull_pc(m);
        read8(m, m->pc++); return SubReturn;
    }

    case 0xBEE0: {
        // @BEE0 Count the throw when the release pose expires. Reaching the quota reverses facing and sets the turn delay.
        fetch(m, 0xBEE0, 2);  m->a = nz(m, read8(m, 0x0019));
        fetch(m, 0xBEE2, 2);  m->a = nz(m, m->a & 0x03);
        fetch(m, 0xBEE4, 2);  m->y = nz(m, m->a);
        fetch(m, 0xBEE5, 3);  m->a = nz(m, read8(m, indexed(m, kf_KnifeThrowDelay_BB77, m->y, false)));
        fetch(m, 0xBEE8, 2);  write8(m, zp_index(m, kf_objSlowTimer_003F, m->x), m->a);
        fetch(m, 0xBEEA, 3);  { Word at = indexed(m, kf_knifeThrowCount_03F0, m->x, true); Byte old = modify(m, at); write8(m, at, nz(m, old + 1)); }
        fetch(m, 0xBEED, 3);  m->a = nz(m, read8(m, indexed(m, kf_knifeThrowCount_03F0, m->x, false)));
        fetch(m, 0xBEF0, 3);  Byte rhs = read8(m, kf_throwsPerTurn_0381); compare(m, m->a, rhs);
        fetch(m, 0xBEF3, 2);  if (m->a != rhs) return branch(m, 0xBEF5, 0xBF0B);
        return leave(m, 0xBEF5, Fallthrough);
    }

    case 0xBEF5: {
        fetch(m, 0xBEF5, 3);  m->a = nz(m, read8(m, kf_throwerTurnDelay_0382));
        fetch(m, 0xBEF8, 2);  write8(m, zp_index(m, kf_objSlowTimer_003F, m->x), m->a);
        fetch(m, 0xBEFA, 2);  m->a = nz(m, read8(m, zp_index(m, kf_objFacing_00C0, m->x)));
        fetch(m, 0xBEFC, 2);  m->a = nz(m, m->a ^ 0x01);
        fetch(m, 0xBEFE, 2);  write8(m, zp_index(m, kf_objFacing_00C0, m->x), m->a);
        fetch(m, 0xBF00, 2);  m->a = nz(m, 0x00);
        fetch(m, 0xBF02, 3);  write8(m, indexed(m, kf_knifeThrowCount_03F0, m->x, true), m->a);
        fetch(m, 0xBF05, 3);  write8(m, indexed(m, kf_knifeThrowStep_03E8, m->x, true), m->a);
        fetch(m, 0xBF08, 2);  write8(m, zp_index(m, kf_objPose_00B7, m->x), m->a);
        fetch(m, 0xBF0A, 2);  read8(m, 0x100 + m->sp); m->pc = pull_pc(m);
        read8(m, m->pc++); return SubReturn;
    }

    case 0xBF0B: {
        fetch(m, 0xBF0B, 2);  m->a = nz(m, 0x00);
        fetch(m, 0xBF0D, 3);  write8(m, indexed(m, kf_knifeThrowStep_03E8, m->x, true), m->a);
        fetch(m, 0xBF10, 2);  m->a = nz(m, 0x02);
        fetch(m, 0xBF12, 2);  write8(m, zp_index(m, kf_objPose_00B7, m->x), m->a);
        fetch(m, 0xBF14, 2);  read8(m, 0x100 + m->sp); m->pc = pull_pc(m);
        read8(m, m->pc++); return SubReturn;
    }

    case kf_KnifeThrowerKeepRange_BF15: {
        // @BF15 Return 0 to walk, 1 to try a throw or 2 to wait. Test only the low byte of the stored distance.
        fetch(m, 0xBF15, 2);  m->a = nz(m, read8(m, zp_index(m, kf_objState_0080, m->x)));
        fetch(m, 0xBF17, 2);  m->a = nz(m, m->a & 0x02);
        fetch(m, 0xBF19, 2);  m->a = shift_right(m, m->a, false);
        fetch(m, 0xBF1A, 2);  write8(m, 0x0000, m->a);
        fetch(m, 0xBF1C, 3);  m->a = nz(m, read8(m, indexed(m, kf_throwerHold_03E4, m->x, false)));
        fetch(m, 0xBF1F, 2);  if (!(m->p & Zero)) return branch(m, 0xBF21, 0xBF96);
        return leave(m, 0xBF21, Fallthrough);
    }

    case 0xBF21: {
        fetch(m, 0xBF21, 3);  m->a = nz(m, read8(m, indexed(m, kf_objDistance_04DC, m->x, false)));
        fetch(m, 0xBF24, 2);  if (m->p & Negative) return branch(m, 0xBF26, 0xBF42);
        return leave(m, 0xBF26, Fallthrough);
    }

    case 0xBF26: {
        fetch(m, 0xBF26, 2);  Byte rhs = 0x50; compare(m, m->a, rhs);
        fetch(m, 0xBF28, 2);  if (m->a < rhs) return branch(m, 0xBF2A, 0xBF4F);
        return leave(m, 0xBF2A, Fallthrough);
    }

    case 0xBF2A: {
        fetch(m, 0xBF2A, 3);  m->a = nz(m, read8(m, indexed(m, kf_knifeThrowCount_03F0, m->x, false)));
        fetch(m, 0xBF2D, 2);  Byte rhs = 0x01; compare(m, m->a, rhs);
        fetch(m, 0xBF2F, 2);  if (m->a != rhs) return branch(m, 0xBF31, 0xBF36);
        return leave(m, 0xBF31, Fallthrough);
    }

    case 0xBF31: {
        fetch(m, 0xBF31, 2);  m->a = nz(m, 0x01);
        fetch(m, 0xBF33, 3);  write8(m, indexed(m, kf_throwerTurnedBack_03F4, m->x, true), m->a);
        return leave(m, 0xBF36, Fallthrough);
    }

    case 0xBF36: {
        fetch(m, 0xBF36, 2);  m->a = nz(m, read8(m, 0x0000));
        fetch(m, 0xBF38, 2);  Byte rhs = read8(m, zp_index(m, kf_objFacing_00C0, m->x)); compare(m, m->a, rhs);
        fetch(m, 0xBF3A, 2);  if (m->a == rhs) return branch(m, 0xBF3C, 0xBF42);
        return leave(m, 0xBF3C, Fallthrough);
    }

    case 0xBF3C: {
        fetch(m, 0xBF3C, 2);  m->a = nz(m, read8(m, zp_index(m, kf_objFacing_00C0, m->x)));
        return leave(m, 0xBF3E, Fallthrough);
    }

    case 0xBF3E: {
        fetch(m, 0xBF3E, 2);  m->a = nz(m, m->a ^ 0x01);
        fetch(m, 0xBF40, 2);  write8(m, zp_index(m, kf_objFacing_00C0, m->x), m->a);
        return leave(m, 0xBF42, Fallthrough);
    }

    case 0xBF42: {
        fetch(m, 0xBF42, 2);  m->a = nz(m, read8(m, zp_index(m, kf_objPose_00B7, m->x)));
        fetch(m, 0xBF44, 2);  Byte rhs = 0x02; compare(m, m->a, rhs);
        fetch(m, 0xBF46, 2);  if (m->a < rhs) return branch(m, 0xBF48, 0xBF4C);
        return leave(m, 0xBF48, Fallthrough);
    }

    case 0xBF48: {
        fetch(m, 0xBF48, 2);  m->a = nz(m, 0x00);
        fetch(m, 0xBF4A, 2);  write8(m, zp_index(m, kf_objPose_00B7, m->x), m->a);
        return leave(m, 0xBF4C, Fallthrough);
    }

    case 0xBF4C: {
        fetch(m, 0xBF4C, 2);  m->a = nz(m, 0x00);
        fetch(m, 0xBF4E, 2);  read8(m, 0x100 + m->sp); m->pc = pull_pc(m);
        read8(m, m->pc++); return SubReturn;
    }

    case 0xBF4F: {
        // @BF4F Away from walls, gaps of 12 px through 80 px can start a throw when the cooldown is clear.
        fetch(m, 0xBF4F, 2);  Byte rhs = 0x4A; compare(m, m->a, rhs);
        fetch(m, 0xBF51, 2);  if (m->a >= rhs) return branch(m, 0xBF53, 0xBF7E);
        return leave(m, 0xBF53, Fallthrough);
    }

    case 0xBF53: {
        fetch(m, 0xBF53, 2);  Byte rhs = 0x0B; compare(m, m->a, rhs);
        fetch(m, 0xBF55, 2);  if (m->a >= rhs) return branch(m, 0xBF57, 0xBF61);
        return leave(m, 0xBF57, Fallthrough);
    }

    case 0xBF57: {
        fetch(m, 0xBF57, 3);  m->a = nz(m, read8(m, kf_throwerTurnDelay_0382));
        fetch(m, 0xBF5A, 2);  write8(m, zp_index(m, kf_objSlowTimer_003F, m->x), m->a);
        return leave(m, 0xBF5C, Fallthrough);
    }

    case 0xBF5C: {
        fetch(m, 0xBF5C, 2);  m->a = nz(m, read8(m, 0x0000));
        fetch(m, 0xBF5E, 3);  return leave(m, 0xBF3E, Jump);
    }

    case 0xBF61: {
        fetch(m, 0xBF61, 2);  m->a = nz(m, read8(m, zp_index(m, kf_objSlowTimer_003F, m->x)));
        fetch(m, 0xBF63, 2);  if (!(m->p & Zero)) return branch(m, 0xBF65, 0xBF68);
        return leave(m, 0xBF65, Fallthrough);
    }

    case 0xBF65: {
        fetch(m, 0xBF65, 2);  m->a = nz(m, 0x01);
        fetch(m, 0xBF67, 2);  read8(m, 0x100 + m->sp); m->pc = pull_pc(m);
        read8(m, m->pc++); return SubReturn;
    }

    case 0xBF68: {
        fetch(m, 0xBF68, 3);  m->a = nz(m, read8(m, indexed(m, kf_knifeThrowCount_03F0, m->x, false)));
        fetch(m, 0xBF6B, 2);  if (m->p & Zero) return branch(m, 0xBF6D, 0xBF76);
        return leave(m, 0xBF6D, Fallthrough);
    }

    case 0xBF6D: {
        fetch(m, 0xBF6D, 2);  Byte rhs = 0x01; compare(m, m->a, rhs);
        fetch(m, 0xBF6F, 2);  if (m->a != rhs) return branch(m, 0xBF71, 0xBF7E);
        return leave(m, 0xBF71, Fallthrough);
    }

    case 0xBF71: {
        fetch(m, 0xBF71, 3);  m->a = nz(m, read8(m, indexed(m, kf_throwerTurnedBack_03F4, m->x, false)));
        fetch(m, 0xBF74, 2);  if (m->p & Zero) return branch(m, 0xBF76, 0xBF7E);
        return leave(m, 0xBF76, Fallthrough);
    }

    case 0xBF76: {
        fetch(m, 0xBF76, 2);  m->a = nz(m, read8(m, 0x0000));
        fetch(m, 0xBF78, 2);  Byte rhs = read8(m, zp_index(m, kf_objFacing_00C0, m->x)); compare(m, m->a, rhs);
        fetch(m, 0xBF7A, 2);  if (m->a == rhs) return branch(m, 0xBF7C, 0xBF5C);
        return leave(m, 0xBF7C, Fallthrough);
    }

    case 0xBF7C: {
        fetch(m, 0xBF7C, 2);  if (!(m->p & Zero)) return branch(m, 0xBF7E, 0xBF42);
        return leave(m, 0xBF7E, Fallthrough);
    }

    case 0xBF7E: {
        fetch(m, 0xBF7E, 3);  m->a = nz(m, read8(m, indexed(m, kf_knifeThrowCount_03F0, m->x, false)));
        fetch(m, 0xBF81, 2);  Byte rhs = 0x01; compare(m, m->a, rhs);
        fetch(m, 0xBF83, 2);  if (m->a == rhs) return branch(m, 0xBF85, 0xBF8A);
        return leave(m, 0xBF85, Fallthrough);
    }

    case 0xBF85: {
        fetch(m, 0xBF85, 2);  m->a = nz(m, 0x00);
        fetch(m, 0xBF87, 3);  write8(m, indexed(m, kf_throwerTurnedBack_03F4, m->x, true), m->a);
        return leave(m, 0xBF8A, Fallthrough);
    }

    case 0xBF8A: {
        fetch(m, 0xBF8A, 2);  m->a = nz(m, read8(m, zp_index(m, kf_objSlowTimer_003F, m->x)));
        fetch(m, 0xBF8C, 2);  if (m->p & Zero) return branch(m, 0xBF8E, 0xBF65);
        return leave(m, 0xBF8E, Fallthrough);
    }

    case 0xBF8E: {
        fetch(m, 0xBF8E, 2);  m->a = nz(m, read8(m, 0x0000));
        fetch(m, 0xBF90, 2);  Byte rhs = read8(m, zp_index(m, kf_objFacing_00C0, m->x)); compare(m, m->a, rhs);
        fetch(m, 0xBF92, 2);  if (m->a != rhs) return branch(m, 0xBF94, 0xBF42);
        return leave(m, 0xBF94, Fallthrough);
    }

    case 0xBF94: {
        fetch(m, 0xBF94, 2);  if (m->p & Zero) return branch(m, 0xBF96, 0xBFAB);
        return leave(m, 0xBF96, Fallthrough);
    }

    case 0xBF96: {
        fetch(m, 0xBF96, 2);  m->a = nz(m, read8(m, kf_floor_005F));
        fetch(m, 0xBF98, 2);  Byte rhs = 0x04; compare(m, m->a, rhs);
        fetch(m, 0xBF9A, 2);  if (m->a != rhs) return branch(m, 0xBF9C, 0xBFA3);
        return leave(m, 0xBF9C, Fallthrough);
    }

    case 0xBF9C: {
        fetch(m, 0xBF9C, 3);  m->a = nz(m, read8(m, indexed(m, kf_objDistance_04DC, m->x, false)));
        fetch(m, 0xBF9F, 2);  Byte rhs = 0x50; compare(m, m->a, rhs);
        fetch(m, 0xBFA1, 2);  if (m->a >= rhs) return branch(m, 0xBFA3, 0xBFA7);
        return leave(m, 0xBFA3, Fallthrough);
    }

    case 0xBFA3: {
        fetch(m, 0xBFA3, 2);  m->a = nz(m, read8(m, zp_index(m, kf_objSlowTimer_003F, m->x)));
        fetch(m, 0xBFA5, 2);  if (m->p & Zero) return branch(m, 0xBFA7, 0xBF65);
        return leave(m, 0xBFA7, Fallthrough);
    }

    case 0xBFA7: {
        fetch(m, 0xBFA7, 2);  m->a = nz(m, read8(m, 0x0000));
        fetch(m, 0xBFA9, 2);  write8(m, zp_index(m, kf_objFacing_00C0, m->x), m->a);
        return leave(m, 0xBFAB, Fallthrough);
    }

    case 0xBFAB: {
        fetch(m, 0xBFAB, 2);  m->a = nz(m, 0x00);
        fetch(m, 0xBFAD, 2);  write8(m, zp_index(m, kf_objPose_00B7, m->x), m->a);
        fetch(m, 0xBFAF, 2);  m->a = nz(m, 0x02);
        fetch(m, 0xBFB1, 2);  read8(m, 0x100 + m->sp); m->pc = pull_pc(m);
        read8(m, m->pc++); return SubReturn;
    }

    case kf_UpdateKnives_BFB2: {
        // @BFB2 Test four slots in descending order before moving each knife. Even a newly released knife can hit.
        fetch(m, 0xBFB2, 2);  m->x = nz(m, 0x03);
        return leave(m, 0xBFB4, Fallthrough);
    }

    case 0xBFB4: {
        fetch(m, 0xBFB4, 3);  m->a = nz(m, read8(m, indexed(m, kf_knifeState_03EC, m->x, false)));
        fetch(m, 0xBFB7, 2);  if (m->p & Zero) return branch(m, 0xBFB9, 0xC018);
        return leave(m, 0xBFB9, Fallthrough);
    }

    case 0xBFB9: {
        fetch(m, 0xBFB9, 2);  m->a = nz(m, m->a & 0x10);
        fetch(m, 0xBFBB, 2);  if (m->p & Zero) return branch(m, 0xBFBD, 0xBFBF);
        return leave(m, 0xBFBD, Fallthrough);
    }

    case 0xBFBD: {
        fetch(m, 0xBFBD, 2);  m->a = nz(m, 0x40);
        return leave(m, 0xBFBF, Fallthrough);
    }

    case 0xBFBF: {
        fetch(m, 0xBFBF, 2);  write8(m, 0x0004, m->a);
        fetch(m, 0xBFC1, 2);  { Word at = 0x0004; Byte old = modify(m, at); write8(m, at, nz(m, old + 1)); }
        fetch(m, 0xBFC3, 3);  write8(m, indexed(m, kf_knifeAttr_0433, m->x, true), m->a);
        fetch(m, 0xBFC6, 3);  m->a = nz(m, read8(m, indexed(m, kf_knifeX_03D4, m->x, false)));
        fetch(m, 0xBFC9, 2);  write8(m, 0x000A, m->a);
        fetch(m, 0xBFCB, 3);  m->a = nz(m, read8(m, indexed(m, kf_knifeY_03D0, m->x, false)));
        fetch(m, 0xBFCE, 2);  write8(m, 0x000B, m->a);
        fetch(m, 0xBFD0, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0xBFD2); read8(m, 0xBFD2);
        return leave(m, kf_PointHitBox_C094, Call); /* resumes at 0xBFD3 unless redirected */
    }

    case 0xBFD3: {
        fetch(m, 0xBFD3, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0xBFD5); read8(m, 0xBFD5);
        return leave(m, kf_CheckHitBox_C0F3, Call); /* resumes at 0xBFD6 unless redirected */
    }

    case 0xBFD6: {
        fetch(m, 0xBFD6, 2);  if (!(m->p & Zero)) return branch(m, 0xBFD8, 0xBFE4);
        return leave(m, 0xBFD8, Fallthrough);
    }

    case 0xBFD8: {
        fetch(m, 0xBFD8, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0xBFDA); read8(m, 0xBFDA);
        return leave(m, kf_MoveKnife_C05E, Call); /* resumes at 0xBFDB unless redirected */
    }

    case 0xBFDB: {
        fetch(m, 0xBFDB, 3);  m->a = nz(m, read8(m, indexed(m, kf_knifeX_03D4, m->x, false)));
        fetch(m, 0xBFDE, 2);  Byte rhs = 0xF8; compare(m, m->a, rhs);
        fetch(m, 0xBFE0, 2);  if (m->a < rhs) return branch(m, 0xBFE2, 0xC018);
        return leave(m, 0xBFE2, Fallthrough);
    }

    case 0xBFE2: {
        fetch(m, 0xBFE2, 2);  if (m->p & Carry) return branch(m, 0xBFE4, 0xC010);
        return leave(m, 0xBFE4, Fallthrough);
    }

    case 0xBFE4: {
        // @BFE4 A knife hit requests 12 damage points in Game A or 18 damage points in Game B.
        fetch(m, 0xBFE4, 2);  m->a = nz(m, read8(m, kf_gameB_0053));
        fetch(m, 0xBFE6, 2);  if (m->p & Zero) return branch(m, 0xBFE8, 0xBFEC);
        return leave(m, 0xBFE8, Fallthrough);
    }

    case 0xBFE8: {
        fetch(m, 0xBFE8, 2);  m->a = nz(m, 0x12);
        fetch(m, 0xBFEA, 2);  if (!(m->p & Zero)) return branch(m, 0xBFEC, 0xBFEE);
        return leave(m, 0xBFEC, Fallthrough);
    }

    case 0xBFEC: {
        fetch(m, 0xBFEC, 2);  m->a = nz(m, 0x0C);
        return leave(m, 0xBFEE, Fallthrough);
    }

    case 0xBFEE: {
        fetch(m, 0xBFEE, 3);  write8(m, kf_hitDamage_037A, m->a);
        fetch(m, 0xBFF1, 2);  write8(m, 0x0000, m->x);
        fetch(m, 0xBFF3, 2);  m->x = nz(m, 0x06);
        fetch(m, 0xBFF5, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0xBFF7); read8(m, 0xBFF7);
        return leave(m, kf_DamageObject_C462, Call); /* resumes at 0xBFF8 unless redirected */
    }

    case 0xBFF8: {
        fetch(m, 0xBFF8, 2);  m->x = nz(m, read8(m, 0x0000));
        fetch(m, 0xBFFA, 3);  m->a = nz(m, read8(m, indexed(m, kf_knifeY_03D0, m->x, false)));
        fetch(m, 0xBFFD, 2);  write8(m, 0x0000, m->a);
        fetch(m, 0xBFFF, 3);  m->a = nz(m, read8(m, indexed(m, kf_knifeX_03D4, m->x, false)));
        fetch(m, 0xC002, 2);  write8(m, 0x0001, m->a);
        fetch(m, 0xC004, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0xC006); read8(m, 0xC006);
        return leave(m, kf_SpawnHitSpark_C01F, Call); /* resumes at 0xC007 unless redirected */
    }

    case 0xC007: {
        fetch(m, 0xC007, 3);  write8(m, kf_playerHit_0496, m->a);
        fetch(m, 0xC00A, 3);  write8(m, indexed(m, kf_sparkAttr_03C9, m->y, true), m->a);
        fetch(m, 0xC00D, 2);  m->a = shift_right(m, m->a, false);
        fetch(m, 0xC00E, 2);  write8(m, kf_playerWalk_0067, m->a);
        return leave(m, 0xC010, Fallthrough);
    }

    case 0xC010: {
        // @C010 Clear both activity and the fractional step after a hit or a moved X of at least 248 px.
        fetch(m, 0xC010, 2);  m->a = nz(m, 0x00);
        fetch(m, 0xC012, 3);  write8(m, indexed(m, kf_knifeState_03EC, m->x, true), m->a);
        fetch(m, 0xC015, 3);  write8(m, indexed(m, kf_knifeFracX_03AD, m->x, true), m->a);
        return leave(m, 0xC018, Fallthrough);
    }

    case 0xC018: {
        fetch(m, 0xC018, 2);  m->x = nz(m, m->x - 1);
        fetch(m, 0xC019, 2);  if (m->p & Negative) return branch(m, 0xC01B, 0xC01E);
        return leave(m, 0xC01B, Fallthrough);
    }

    case 0xC01B: {
        fetch(m, 0xC01B, 3);  return leave(m, 0xBFB4, Jump);
    }

    case 0xC01E: {
        fetch(m, 0xC01E, 2);  read8(m, 0x100 + m->sp); m->pc = pull_pc(m);
        read8(m, m->pc++); return SubReturn;
    }

    case kf_SpawnHitSpark_C01F: {
        // @C01F Copy Y from $00 and X from $01 to the spark slot. If all slots are full, the unchecked index is $FF.
        fetch(m, 0xC01F, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0xC021); read8(m, 0xC021);
        return leave(m, kf_FindFreeSpark_C1F7, Call); /* resumes at 0xC022 unless redirected */
    }

    case 0xC022: {
        fetch(m, 0xC022, 2);  m->y = nz(m, read8(m, 0x000F));
        fetch(m, 0xC024, 2);  m->a = nz(m, read8(m, 0x0000));
        fetch(m, 0xC026, 3);  write8(m, indexed(m, kf_sparkY_03DC, m->y, true), m->a);
        fetch(m, 0xC029, 2);  m->a = nz(m, read8(m, 0x0001));
        fetch(m, 0xC02B, 3);  write8(m, indexed(m, kf_sparkX_03E0, m->y, true), m->a);
        fetch(m, 0xC02E, 2);  m->a = nz(m, 0x01);
        fetch(m, 0xC030, 3);  write8(m, indexed(m, kf_sparkState_03D8, m->y, true), m->a);
        fetch(m, 0xC033, 2);  read8(m, 0x100 + m->sp); m->pc = pull_pc(m);
        read8(m, m->pc++); return SubReturn;
    }

    case kf_DrawKnives_C034: {
        // @C034 Queue tile $0A at the current position before the collision and movement pass at $8834.
        fetch(m, 0xC034, 2);  m->x = nz(m, 0x03);
        return leave(m, 0xC036, Fallthrough);
    }

    case 0xC036: {
        fetch(m, 0xC036, 3);  m->a = nz(m, read8(m, indexed(m, kf_knifeState_03EC, m->x, false)));
        fetch(m, 0xC039, 2);  if (m->p & Zero) return branch(m, 0xC03B, 0xC05A);
        return leave(m, 0xC03B, Fallthrough);
    }

    case 0xC03B: {
        fetch(m, 0xC03B, 2);  m->y = nz(m, read8(m, kf_sprLenB_004C));
        fetch(m, 0xC03D, 3);  m->a = nz(m, read8(m, indexed(m, kf_knifeY_03D0, m->x, false)));
        fetch(m, 0xC040, 3);  write8(m, indexed(m, kf_sprListB_06D0, m->y, true), m->a);
        fetch(m, 0xC043, 2);  m->y = nz(m, m->y + 1);
        fetch(m, 0xC044, 2);  m->a = nz(m, 0x0A);
        fetch(m, 0xC046, 3);  write8(m, indexed(m, kf_sprListB_06D0, m->y, true), m->a);
        fetch(m, 0xC049, 2);  m->y = nz(m, m->y + 1);
        fetch(m, 0xC04A, 3);  m->a = nz(m, read8(m, indexed(m, kf_knifeAttr_0433, m->x, false)));
        fetch(m, 0xC04D, 3);  write8(m, indexed(m, kf_sprListB_06D0, m->y, true), m->a);
        fetch(m, 0xC050, 2);  m->y = nz(m, m->y + 1);
        fetch(m, 0xC051, 3);  m->a = nz(m, read8(m, indexed(m, kf_knifeX_03D4, m->x, false)));
        fetch(m, 0xC054, 3);  write8(m, indexed(m, kf_sprListB_06D0, m->y, true), m->a);
        fetch(m, 0xC057, 2);  m->y = nz(m, m->y + 1);
        fetch(m, 0xC058, 2);  write8(m, kf_sprLenB_004C, m->y);
        return leave(m, 0xC05A, Fallthrough);
    }

    case 0xC05A: {
        fetch(m, 0xC05A, 2);  m->x = nz(m, m->x - 1);
        fetch(m, 0xC05B, 2);  if (!(m->p & Negative)) return branch(m, 0xC05D, 0xC036);
        return leave(m, 0xC05D, Fallthrough);
    }

    case 0xC05D: {
        fetch(m, 0xC05D, 2);  read8(m, 0x100 + m->sp); m->pc = pull_pc(m);
        read8(m, m->pc++); return SubReturn;
    }

    case kf_MoveKnife_C05E: {
        // @C05E Skip motion if health has bit 7 set. Otherwise add fractional carry before applying the direction.
        fetch(m, 0xC05E, 3);  m->a = nz(m, read8(m, kf_playerHealth_04A6));
        fetch(m, 0xC061, 2);  if (m->p & Negative) return branch(m, 0xC063, 0xC093);
        return leave(m, 0xC063, Fallthrough);
    }

    case 0xC063: {
        fetch(m, 0xC063, 2);  m->y = nz(m, read8(m, kf_difficulty_00BE));
        fetch(m, 0xC065, 3);  m->a = nz(m, read8(m, indexed(m, kf_KnifeSpeed_BB84, m->y, false)));
        fetch(m, 0xC068, 2);  write8(m, 0x0003, m->a);
        fetch(m, 0xC06A, 3);  m->a = nz(m, read8(m, indexed(m, kf_knifeFracX_03AD, m->x, false)));
        fetch(m, 0xC06D, 2);  m->p &= ~Carry;
        fetch(m, 0xC06E, 3);  m->a = add_carry(m, read8(m, indexed(m, kf_KnifeSpeedFrac_BB88, m->y, false)));
        fetch(m, 0xC071, 3);  write8(m, indexed(m, kf_knifeFracX_03AD, m->x, true), m->a);
        fetch(m, 0xC074, 2);  if (!(m->p & Carry)) return branch(m, 0xC076, 0xC078);
        return leave(m, 0xC076, Fallthrough);
    }

    case 0xC076: {
        fetch(m, 0xC076, 2);  { Word at = 0x0003; Byte old = modify(m, at); write8(m, at, nz(m, old + 1)); }
        return leave(m, 0xC078, Fallthrough);
    }

    case 0xC078: {
        fetch(m, 0xC078, 3);  m->a = nz(m, read8(m, indexed(m, kf_knifeState_03EC, m->x, false)));
        fetch(m, 0xC07B, 2);  m->a = nz(m, m->a & 0x10);
        fetch(m, 0xC07D, 2);  if (!(m->p & Zero)) return branch(m, 0xC07F, 0xC087);
        return leave(m, 0xC07F, Fallthrough);
    }

    case 0xC07F: {
        fetch(m, 0xC07F, 2);  m->a = nz(m, read8(m, 0x0003));
        fetch(m, 0xC081, 2);  m->a = nz(m, m->a ^ 0xFF);
        fetch(m, 0xC083, 2);  write8(m, 0x0003, m->a);
        fetch(m, 0xC085, 2);  { Word at = 0x0003; Byte old = modify(m, at); write8(m, at, nz(m, old + 1)); }
        return leave(m, 0xC087, Fallthrough);
    }

    case 0xC087: {
        // @C087 Add signed travel and camera correction to screen X with byte wrap before checking the edge.
        fetch(m, 0xC087, 2);  m->a = nz(m, read8(m, 0x0003));
        fetch(m, 0xC089, 2);  m->p &= ~Carry;
        fetch(m, 0xC08A, 3);  m->a = add_carry(m, read8(m, indexed(m, kf_knifeX_03D4, m->x, false)));
        fetch(m, 0xC08D, 2);  m->p &= ~Carry;
        fetch(m, 0xC08E, 2);  m->a = add_carry(m, read8(m, kf_scrollMoved_0066));
        fetch(m, 0xC090, 3);  write8(m, indexed(m, kf_knifeX_03D4, m->x, true), m->a);
        return leave(m, 0xC093, Fallthrough);
    }

    case 0xC093: {
        fetch(m, 0xC093, 2);  read8(m, 0x100 + m->sp); m->pc = pull_pc(m);
        read8(m, m->pc++); return SubReturn;
    }

    case kf_PointHitBox_C094: {
        // @C094 Store X probes at +3 px and +5 px, but Y probes at +7 px and +4 px in that order.
        fetch(m, 0xC094, 2);  m->a = nz(m, m->x);
        fetch(m, 0xC095, 2);  push(m, m->a);
        fetch(m, 0xC096, 2);  m->a = nz(m, read8(m, 0x000A));
        fetch(m, 0xC098, 2);  m->p &= ~Carry;
        fetch(m, 0xC099, 2);  m->a = add_carry(m, 0x03);
        fetch(m, 0xC09B, 2);  write8(m, 0x0000, m->a);
        fetch(m, 0xC09D, 2);  m->p &= ~Carry;
        fetch(m, 0xC09E, 2);  m->a = add_carry(m, 0x02);
        fetch(m, 0xC0A0, 2);  write8(m, 0x0002, m->a);
        fetch(m, 0xC0A2, 2);  m->a = nz(m, read8(m, 0x000B));
        fetch(m, 0xC0A4, 2);  m->p &= ~Carry;
        fetch(m, 0xC0A5, 2);  m->a = add_carry(m, 0x04);
        fetch(m, 0xC0A7, 2);  write8(m, 0x0003, m->a);
        fetch(m, 0xC0A9, 2);  m->p &= ~Carry;
        fetch(m, 0xC0AA, 2);  m->a = add_carry(m, 0x03);
        fetch(m, 0xC0AC, 2);  write8(m, 0x0001, m->a);
        fetch(m, 0xC0AE, 2);  m->x = nz(m, 0x04);
        fetch(m, 0xC0B0, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0xC0B2); read8(m, 0xC0B2);
        return leave(m, kf_PlayerBodyBox_C0B6, Call); /* resumes at 0xC0B3 unless redirected */
    }

    case 0xC0B3: {
        fetch(m, 0xC0B3, 2);  read8(m, 0x100 + m->sp); m->a = nz(m, pull(m));
        fetch(m, 0xC0B4, 2);  m->x = nz(m, m->a);
        fetch(m, 0xC0B5, 2);  read8(m, 0x100 + m->sp); m->pc = pull_pc(m);
        read8(m, m->pc++); return SubReturn;
    }

    case kf_PlayerBodyBox_C0B6: {
        // @C0B6 Start with horizontal bounds 5 px on either side of Thomas. Jumping replaces both endpoints.
        fetch(m, 0xC0B6, 2);  m->a = nz(m, read8(m, 0x0094));
        fetch(m, 0xC0B8, 2);  m->p |= Carry;
        fetch(m, 0xC0B9, 2);  m->a = add_carry(m, (Byte)~0x05);
        fetch(m, 0xC0BB, 2);  write8(m, zp_index(m, 0x0000, m->x), m->a);
        fetch(m, 0xC0BD, 2);  m->p &= ~Carry;
        fetch(m, 0xC0BE, 2);  m->a = add_carry(m, 0x0A);
        fetch(m, 0xC0C0, 2);  write8(m, zp_index(m, 0x0002, m->x), m->a);
        fetch(m, 0xC0C2, 2);  m->a = nz(m, read8(m, kf_playerAction_0069));
        fetch(m, 0xC0C4, 2);  m->a = nz(m, m->a & 0x0F);
        fetch(m, 0xC0C6, 2);  m->a = shift_right(m, m->a, false);
        fetch(m, 0xC0C7, 2);  Byte rhs = 0x02; compare(m, m->a, rhs);
        fetch(m, 0xC0C9, 2);  if (m->a == rhs) return branch(m, 0xC0CB, 0xC0D7);
        return leave(m, 0xC0CB, Fallthrough);
    }

    case 0xC0CB: {
        fetch(m, 0xC0CB, 2);  m->y = nz(m, m->a);
        fetch(m, 0xC0CC, 3);  m->a = nz(m, read8(m, indexed(m, kf_PlayerBoxTopAct_BB94, m->y, false)));
        fetch(m, 0xC0CF, 2);  write8(m, zp_index(m, 0x0001, m->x), m->a);
        fetch(m, 0xC0D1, 3);  m->a = nz(m, read8(m, indexed(m, kf_PlayerBoxBottomAct_BB99, m->y, false)));
        fetch(m, 0xC0D4, 2);  write8(m, zp_index(m, 0x0003, m->x), m->a);
        fetch(m, 0xC0D6, 2);  read8(m, 0x100 + m->sp); m->pc = pull_pc(m);
        read8(m, m->pc++); return SubReturn;
    }

    case 0xC0D7: {
        // @C0D7 Use jump step for vertical bounds. The second X endpoint lies 4 px left or right of the first.
        fetch(m, 0xC0D7, 2);  m->y = nz(m, read8(m, kf_playerPose_0068));
        fetch(m, 0xC0D9, 3);  m->a = nz(m, read8(m, indexed(m, kf_PlayerBoxTopJump_BB9E, m->y, false)));
        fetch(m, 0xC0DC, 2);  write8(m, zp_index(m, 0x0001, m->x), m->a);
        fetch(m, 0xC0DE, 3);  m->a = nz(m, read8(m, indexed(m, kf_PlayerBoxBottomJump_BBA8, m->y, false)));
        fetch(m, 0xC0E1, 2);  write8(m, zp_index(m, 0x0003, m->x), m->a);
        fetch(m, 0xC0E3, 2);  m->a = nz(m, read8(m, kf_playerAction_0069));
        fetch(m, 0xC0E5, 2);  m->a = nz(m, m->a & 0x01);
        fetch(m, 0xC0E7, 2);  m->y = nz(m, m->a);
        fetch(m, 0xC0E8, 2);  m->a = nz(m, read8(m, 0x0094));
        fetch(m, 0xC0EA, 2);  write8(m, zp_index(m, 0x0000, m->x), m->a);
        fetch(m, 0xC0EC, 2);  m->p &= ~Carry;
        fetch(m, 0xC0ED, 3);  m->a = add_carry(m, read8(m, indexed(m, kf_PlayerBoxRight_BBB2, m->y, false)));
        fetch(m, 0xC0F0, 2);  write8(m, zp_index(m, 0x0002, m->x), m->a);
        fetch(m, 0xC0F2, 2);  read8(m, 0x100 + m->sp); m->pc = pull_pc(m);
        read8(m, m->pc++); return SubReturn;
    }

    case kf_CheckHitBox_C0F3: {
        // @C0F3 Test each axis in the supplied order. Equality at the first bound counts even if the bounds run backwards.
        fetch(m, 0xC0F3, 2);  m->a = nz(m, read8(m, 0x0000));
        fetch(m, 0xC0F5, 2);  Byte rhs = read8(m, 0x0004); compare(m, m->a, rhs);
        fetch(m, 0xC0F7, 2);  if (m->a < rhs) return branch(m, 0xC0F9, 0xC103);
        return leave(m, 0xC0F9, Fallthrough);
    }

    case 0xC0F9: {
        fetch(m, 0xC0F9, 2);  if (m->p & Zero) return branch(m, 0xC0FB, 0xC109);
        return leave(m, 0xC0FB, Fallthrough);
    }

    case 0xC0FB: {
        fetch(m, 0xC0FB, 2);  Byte rhs = read8(m, 0x0006); compare(m, m->a, rhs);
        fetch(m, 0xC0FD, 2);  if (m->a < rhs) return branch(m, 0xC0FF, 0xC109);
        return leave(m, 0xC0FF, Fallthrough);
    }

    case 0xC0FF: {
        fetch(m, 0xC0FF, 2);  if (m->p & Zero) return branch(m, 0xC101, 0xC109);
        return leave(m, 0xC101, Fallthrough);
    }

    case 0xC101: {
        fetch(m, 0xC101, 2);  if (m->p & Carry) return branch(m, 0xC103, 0xC122);
        return leave(m, 0xC103, Fallthrough);
    }

    case 0xC103: {
        fetch(m, 0xC103, 2);  m->a = nz(m, read8(m, 0x0002));
        fetch(m, 0xC105, 2);  Byte rhs = read8(m, 0x0004); compare(m, m->a, rhs);
        fetch(m, 0xC107, 2);  if (m->a < rhs) return branch(m, 0xC109, 0xC122);
        return leave(m, 0xC109, Fallthrough);
    }

    case 0xC109: {
        fetch(m, 0xC109, 2);  m->a = nz(m, read8(m, 0x0001));
        fetch(m, 0xC10B, 2);  Byte rhs = read8(m, 0x0005); compare(m, m->a, rhs);
        fetch(m, 0xC10D, 2);  if (m->a < rhs) return branch(m, 0xC10F, 0xC119);
        return leave(m, 0xC10F, Fallthrough);
    }

    case 0xC10F: {
        fetch(m, 0xC10F, 2);  if (m->p & Zero) return branch(m, 0xC111, 0xC11F);
        return leave(m, 0xC111, Fallthrough);
    }

    case 0xC111: {
        fetch(m, 0xC111, 2);  Byte rhs = read8(m, 0x0007); compare(m, m->a, rhs);
        fetch(m, 0xC113, 2);  if (m->a < rhs) return branch(m, 0xC115, 0xC11F);
        return leave(m, 0xC115, Fallthrough);
    }

    case 0xC115: {
        fetch(m, 0xC115, 2);  if (m->p & Zero) return branch(m, 0xC117, 0xC11F);
        return leave(m, 0xC117, Fallthrough);
    }

    case 0xC117: {
        fetch(m, 0xC117, 2);  if (m->p & Carry) return branch(m, 0xC119, 0xC122);
        return leave(m, 0xC119, Fallthrough);
    }

    case 0xC119: {
        // @C119 Only a first probe above the target reaches this test. For a knife the second probe is 3 px higher still.
        fetch(m, 0xC119, 2);  m->a = nz(m, read8(m, 0x0003));
        fetch(m, 0xC11B, 2);  Byte rhs = read8(m, 0x0005); compare(m, m->a, rhs);
        fetch(m, 0xC11D, 2);  if (m->a < rhs) return branch(m, 0xC11F, 0xC122);
        return leave(m, 0xC11F, Fallthrough);
    }

    case 0xC11F: {
        fetch(m, 0xC11F, 2);  m->a = nz(m, 0x01);
        fetch(m, 0xC121, 2);  read8(m, 0x100 + m->sp); m->pc = pull_pc(m);
        read8(m, m->pc++); return SubReturn;
    }

    case 0xC122: {
        fetch(m, 0xC122, 2);  m->a = nz(m, 0x00);
        fetch(m, 0xC124, 2);  read8(m, 0x100 + m->sp); m->pc = pull_pc(m);
        read8(m, m->pc++); return SubReturn;
    }

    case kf_SmallObjectHitBox_C125: {
        // @C125 Use X plus or minus 4 px for small objects. Floor 1 boss phase 3 lowers only the top edge by 16 px.
        fetch(m, 0xC125, 2);  m->y = nz(m, read8(m, 0x000F));
        fetch(m, 0xC127, 2);  m->a = nz(m, read8(m, zp_index(m, kf_objX_008E, m->x)));
        fetch(m, 0xC129, 2);  m->p |= Carry;
        fetch(m, 0xC12A, 2);  m->a = add_carry(m, (Byte)~0x04);
        fetch(m, 0xC12C, 3);  write8(m, indexed(m, 0x0000, m->y, true), m->a);
        fetch(m, 0xC12F, 2);  m->p &= ~Carry;
        fetch(m, 0xC130, 2);  m->a = add_carry(m, 0x08);
        fetch(m, 0xC132, 3);  write8(m, indexed(m, 0x0002, m->y, true), m->a);
        fetch(m, 0xC135, 2);  m->a = nz(m, read8(m, zp_index(m, kf_objType_0087, m->x)));
        fetch(m, 0xC137, 2);  m->p |= Carry;
        fetch(m, 0xC138, 2);  m->a = add_carry(m, (Byte)~0x0A);
        fetch(m, 0xC13A, 2);  m->y = nz(m, m->a);
        fetch(m, 0xC13B, 3);  m->a = nz(m, read8(m, indexed(m, kf_SmallBoxTop_BBB4, m->y, false)));
        fetch(m, 0xC13E, 2);  m->p &= ~Carry;
        fetch(m, 0xC13F, 2);  m->a = add_carry(m, read8(m, zp_index(m, kf_objY_00B0, m->x)));
        fetch(m, 0xC141, 2);  write8(m, 0x000D, m->a);
        fetch(m, 0xC143, 2);  m->a = nz(m, read8(m, kf_floor_005F));
        fetch(m, 0xC145, 2);  if (!(m->p & Zero)) return branch(m, 0xC147, 0xC154);
        return leave(m, 0xC147, Fallthrough);
    }

    case 0xC147: {
        fetch(m, 0xC147, 2);  m->a = nz(m, read8(m, kf_bossPhase_007B));
        fetch(m, 0xC149, 2);  Byte rhs = 0x03; compare(m, m->a, rhs);
        fetch(m, 0xC14B, 2);  if (m->a != rhs) return branch(m, 0xC14D, 0xC154);
        return leave(m, 0xC14D, Fallthrough);
    }

    case 0xC14D: {
        fetch(m, 0xC14D, 2);  m->a = nz(m, read8(m, 0x000D));
        fetch(m, 0xC14F, 2);  m->p &= ~Carry;
        fetch(m, 0xC150, 2);  m->a = add_carry(m, 0x10);
        fetch(m, 0xC152, 2);  write8(m, 0x000D, m->a);
        return leave(m, 0xC154, Fallthrough);
    }

    case 0xC154: {
        fetch(m, 0xC154, 2);  m->a = nz(m, read8(m, zp_index(m, kf_objY_00B0, m->x)));
        fetch(m, 0xC156, 2);  m->p &= ~Carry;
        fetch(m, 0xC157, 3);  m->a = add_carry(m, read8(m, indexed(m, kf_SmallBoxBottom_BBBC, m->y, false)));
        fetch(m, 0xC15A, 2);  write8(m, 0x000E, m->a);
        fetch(m, 0xC15C, 2);  m->y = nz(m, read8(m, 0x000F));
        fetch(m, 0xC15E, 2);  m->a = nz(m, read8(m, 0x000D));
        fetch(m, 0xC160, 3);  write8(m, indexed(m, 0x0001, m->y, true), m->a);
        fetch(m, 0xC163, 2);  m->a = nz(m, read8(m, 0x000E));
        fetch(m, 0xC165, 3);  write8(m, indexed(m, 0x0003, m->y, true), m->a);
        fetch(m, 0xC168, 2);  read8(m, 0x100 + m->sp); m->pc = pull_pc(m);
        read8(m, m->pc++); return SubReturn;
    }

    case kf_EnemyHitBox_C169: {
        // @C169 Index horizontal offsets by slot and vertical offsets by kind when building the target for a player strike.
        fetch(m, 0xC169, 2);  m->y = nz(m, read8(m, 0x000F));
        fetch(m, 0xC16B, 2);  m->a = nz(m, read8(m, zp_index(m, kf_objX_008E, m->x)));
        fetch(m, 0xC16D, 2);  m->p |= Carry;
        fetch(m, 0xC16E, 3);  m->a = add_carry(m, (Byte)~read8(m, indexed(m, kf_EnemyBoxLeft_BBE8, m->x, false)));
        fetch(m, 0xC171, 3);  write8(m, indexed(m, 0x0000, m->y, true), m->a);
        fetch(m, 0xC174, 2);  m->a = nz(m, read8(m, zp_index(m, kf_objX_008E, m->x)));
        fetch(m, 0xC176, 2);  m->p &= ~Carry;
        fetch(m, 0xC177, 3);  m->a = add_carry(m, read8(m, indexed(m, kf_EnemyBoxRight_BBFA, m->x, false)));
        fetch(m, 0xC17A, 3);  write8(m, indexed(m, 0x0002, m->y, true), m->a);
        fetch(m, 0xC17D, 2);  m->y = nz(m, read8(m, zp_index(m, kf_objType_0087, m->x)));
        fetch(m, 0xC17F, 3);  m->a = nz(m, read8(m, indexed(m, kf_EnemyBoxTop_BBC4, m->y, false)));
        fetch(m, 0xC182, 2);  m->p &= ~Carry;
        fetch(m, 0xC183, 2);  m->a = add_carry(m, read8(m, zp_index(m, kf_objY_00B0, m->x)));
        fetch(m, 0xC185, 2);  write8(m, 0x000D, m->a);
        fetch(m, 0xC187, 2);  m->a = nz(m, read8(m, kf_floor_005F));
        fetch(m, 0xC189, 2);  if (m->p & Zero) return branch(m, 0xC18B, 0xC197);
        return leave(m, 0xC18B, Fallthrough);
    }

    case 0xC18B: {
        fetch(m, 0xC18B, 2);  Byte rhs = 0x04; compare(m, m->a, rhs);
        fetch(m, 0xC18D, 2);  if (m->a != rhs) return branch(m, 0xC18F, 0xC1A4);
        return leave(m, 0xC18F, Fallthrough);
    }

    case 0xC18F: {
        fetch(m, 0xC18F, 2);  m->a = nz(m, read8(m, kf_bossPhase_007B));
        fetch(m, 0xC191, 2);  Byte rhs = 0x04; compare(m, m->a, rhs);
        fetch(m, 0xC193, 2);  if (m->a != rhs) return branch(m, 0xC195, 0xC1A4);
        return leave(m, 0xC195, Fallthrough);
    }

    case 0xC195: {
        fetch(m, 0xC195, 2);  if (m->p & Zero) return branch(m, 0xC197, 0xC19D);
        return leave(m, 0xC197, Fallthrough);
    }

    case 0xC197: {
        fetch(m, 0xC197, 2);  m->a = nz(m, read8(m, kf_bossPhase_007B));
        fetch(m, 0xC199, 2);  Byte rhs = 0x03; compare(m, m->a, rhs);
        fetch(m, 0xC19B, 2);  if (m->a != rhs) return branch(m, 0xC19D, 0xC1A4);
        return leave(m, 0xC19D, Fallthrough);
    }

    case 0xC19D: {
        fetch(m, 0xC19D, 2);  m->a = nz(m, read8(m, 0x000D));
        fetch(m, 0xC19F, 2);  m->p &= ~Carry;
        fetch(m, 0xC1A0, 2);  m->a = add_carry(m, 0x10);
        fetch(m, 0xC1A2, 2);  write8(m, 0x000D, m->a);
        return leave(m, 0xC1A4, Fallthrough);
    }

    case 0xC1A4: {
        fetch(m, 0xC1A4, 2);  m->a = nz(m, read8(m, zp_index(m, kf_objY_00B0, m->x)));
        fetch(m, 0xC1A6, 2);  m->p &= ~Carry;
        fetch(m, 0xC1A7, 3);  m->a = add_carry(m, read8(m, indexed(m, kf_EnemyBoxBottom_BBD6, m->y, false)));
        fetch(m, 0xC1AA, 2);  write8(m, 0x000E, m->a);
        fetch(m, 0xC1AC, 2);  m->y = nz(m, read8(m, 0x000F));
        fetch(m, 0xC1AE, 2);  m->a = nz(m, read8(m, 0x000D));
        fetch(m, 0xC1B0, 3);  write8(m, indexed(m, 0x0001, m->y, true), m->a);
        fetch(m, 0xC1B3, 2);  m->a = nz(m, read8(m, 0x000E));
        fetch(m, 0xC1B5, 3);  write8(m, indexed(m, 0x0003, m->y, true), m->a);
        fetch(m, 0xC1B8, 2);  read8(m, 0x100 + m->sp); m->pc = pull_pc(m);
        read8(m, m->pc++); return SubReturn;
    }

    case kf_DrawHitSparks_C1B9: {
        // @C1B9 Start each new spark with 6 timer ticks and free its slot when the timer reaches zero.
        fetch(m, 0xC1B9, 2);  m->x = nz(m, 0x02);
        return leave(m, 0xC1BB, Fallthrough);
    }

    case 0xC1BB: {
        fetch(m, 0xC1BB, 3);  m->a = nz(m, read8(m, indexed(m, kf_sparkState_03D8, m->x, false)));
        fetch(m, 0xC1BE, 2);  if (m->p & Zero) return branch(m, 0xC1C0, 0xC1F3);
        return leave(m, 0xC1C0, Fallthrough);
    }

    case 0xC1C0: {
        fetch(m, 0xC1C0, 2);  Byte rhs = 0x01; compare(m, m->a, rhs);
        fetch(m, 0xC1C2, 2);  if (m->a != rhs) return branch(m, 0xC1C4, 0xC1CB);
        return leave(m, 0xC1C4, Fallthrough);
    }

    case 0xC1C4: {
        fetch(m, 0xC1C4, 2);  m->a = nz(m, 0x06);
        fetch(m, 0xC1C6, 2);  write8(m, zp_index(m, 0x0026, m->x), m->a);
        fetch(m, 0xC1C8, 3);  { Word at = indexed(m, kf_sparkState_03D8, m->x, true); Byte old = modify(m, at); write8(m, at, nz(m, old + 1)); }
        return leave(m, 0xC1CB, Fallthrough);
    }

    case 0xC1CB: {
        fetch(m, 0xC1CB, 2);  m->a = nz(m, read8(m, zp_index(m, 0x0026, m->x)));
        fetch(m, 0xC1CD, 2);  if (!(m->p & Zero)) return branch(m, 0xC1CF, 0xC1D4);
        return leave(m, 0xC1CF, Fallthrough);
    }

    case 0xC1CF: {
        fetch(m, 0xC1CF, 3);  write8(m, indexed(m, kf_sparkState_03D8, m->x, true), m->a);
        fetch(m, 0xC1D2, 2);  if (m->p & Zero) return branch(m, 0xC1D4, 0xC1F3);
        return leave(m, 0xC1D4, Fallthrough);
    }

    case 0xC1D4: {
        fetch(m, 0xC1D4, 2);  m->y = nz(m, read8(m, kf_sprLenB_004C));
        fetch(m, 0xC1D6, 3);  m->a = nz(m, read8(m, indexed(m, kf_sparkY_03DC, m->x, false)));
        fetch(m, 0xC1D9, 3);  write8(m, indexed(m, kf_sprListB_06D0, m->y, true), m->a);
        fetch(m, 0xC1DC, 2);  m->y = nz(m, m->y + 1);
        fetch(m, 0xC1DD, 2);  m->a = nz(m, 0x0B);
        fetch(m, 0xC1DF, 3);  write8(m, indexed(m, kf_sprListB_06D0, m->y, true), m->a);
        fetch(m, 0xC1E2, 2);  m->y = nz(m, m->y + 1);
        fetch(m, 0xC1E3, 3);  m->a = nz(m, read8(m, indexed(m, kf_sparkAttr_03C9, m->x, false)));
        fetch(m, 0xC1E6, 3);  write8(m, indexed(m, kf_sprListB_06D0, m->y, true), m->a);
        fetch(m, 0xC1E9, 2);  m->y = nz(m, m->y + 1);
        fetch(m, 0xC1EA, 3);  m->a = nz(m, read8(m, indexed(m, kf_sparkX_03E0, m->x, false)));
        fetch(m, 0xC1ED, 3);  write8(m, indexed(m, kf_sprListB_06D0, m->y, true), m->a);
        fetch(m, 0xC1F0, 2);  m->y = nz(m, m->y + 1);
        fetch(m, 0xC1F1, 2);  write8(m, kf_sprLenB_004C, m->y);
        return leave(m, 0xC1F3, Fallthrough);
    }

    case 0xC1F3: {
        fetch(m, 0xC1F3, 2);  m->x = nz(m, m->x - 1);
        fetch(m, 0xC1F4, 2);  if (!(m->p & Negative)) return branch(m, 0xC1F6, 0xC1BB);
        return leave(m, 0xC1F6, Fallthrough);
    }

    case 0xC1F6: {
        fetch(m, 0xC1F6, 2);  read8(m, 0x100 + m->sp); m->pc = pull_pc(m);
        read8(m, m->pc++); return SubReturn;
    }

    case kf_FindFreeSpark_C1F7: {
        // @C1F7 Scan the three spark slots backwards and leave the free index or $FF in $0F while preserving X.
        fetch(m, 0xC1F7, 2);  m->a = nz(m, m->x);
        fetch(m, 0xC1F8, 2);  push(m, m->a);
        fetch(m, 0xC1F9, 2);  m->x = nz(m, 0x02);
        return leave(m, 0xC1FB, Fallthrough);
    }

    case 0xC1FB: {
        fetch(m, 0xC1FB, 3);  m->a = nz(m, read8(m, indexed(m, kf_sparkState_03D8, m->x, false)));
        fetch(m, 0xC1FE, 2);  if (m->p & Zero) return branch(m, 0xC200, 0xC203);
        return leave(m, 0xC200, Fallthrough);
    }

    case 0xC200: {
        fetch(m, 0xC200, 2);  m->x = nz(m, m->x - 1);
        fetch(m, 0xC201, 2);  if (!(m->p & Negative)) return branch(m, 0xC203, 0xC1FB);
        return leave(m, 0xC203, Fallthrough);
    }

    case 0xC203: {
        fetch(m, 0xC203, 2);  write8(m, 0x000F, m->x);
        fetch(m, 0xC205, 2);  read8(m, 0x100 + m->sp); m->a = nz(m, pull(m));
        fetch(m, 0xC206, 2);  m->x = nz(m, m->a);
        fetch(m, 0xC207, 2);  read8(m, 0x100 + m->sp); m->pc = pull_pc(m);
        read8(m, m->pc++); return SubReturn;
    }

    case kf_CheckPlayerHits_C208: {
        // @C208 Scan slots 5 through 0 for a strike. Ground attacks need pose 1, but jumping attacks skip that test.
        fetch(m, 0xC208, 2);  m->a = nz(m, read8(m, kf_playerAction_0069));
        fetch(m, 0xC20A, 2);  Byte rhs = 0x0F; compare(m, m->a, rhs);
        fetch(m, 0xC20C, 2);  if (m->a < rhs) return branch(m, 0xC20E, 0xC218);
        return leave(m, 0xC20E, Fallthrough);
    }

    case 0xC20E: {
        fetch(m, 0xC20E, 2);  m->a = nz(m, m->a & 0x04);
        fetch(m, 0xC210, 2);  if (!(m->p & Zero)) return branch(m, 0xC212, 0xC224);
        return leave(m, 0xC212, Fallthrough);
    }

    case 0xC212: {
        fetch(m, 0xC212, 2);  m->a = nz(m, read8(m, kf_playerPose_0068));
        fetch(m, 0xC214, 2);  Byte rhs = 0x01; compare(m, m->a, rhs);
        fetch(m, 0xC216, 2);  if (m->a == rhs) return branch(m, 0xC218, 0xC224);
        return leave(m, 0xC218, Fallthrough);
    }

    case 0xC218: {
        // @C218 Leaving the active pose clears the hit flag and chain count but preserves pending damage at $037A.
        fetch(m, 0xC218, 2);  m->a = nz(m, 0x00);
        fetch(m, 0xC21A, 3);  write8(m, kf_attackLanded_04B6, m->a);
        fetch(m, 0xC21D, 3);  write8(m, kf_multiHitCount_0386, m->a);
        fetch(m, 0xC220, 2);  read8(m, 0x100 + m->sp); m->pc = pull_pc(m);
        read8(m, m->pc++); return SubReturn;
    }

    case 0xC221: {
        fetch(m, 0xC221, 3);  return leave(m, 0xC2F2, Jump);
    }

    case 0xC224: {
        fetch(m, 0xC224, 2);  m->x = nz(m, 0x05);
        return leave(m, 0xC226, Fallthrough);
    }

    case 0xC226: {
        fetch(m, 0xC226, 2);  m->a = nz(m, read8(m, zp_index(m, kf_objXHi_009F, m->x)));
        fetch(m, 0xC228, 2);  Byte rhs = 0x01; compare(m, m->a, rhs);
        fetch(m, 0xC22A, 2);  if (m->a != rhs) return branch(m, 0xC22C, 0xC221);
        return leave(m, 0xC22C, Fallthrough);
    }

    case 0xC22C: {
        fetch(m, 0xC22C, 3);  m->a = nz(m, read8(m, indexed(m, kf_objHealth_04A0, m->x, false)));
        fetch(m, 0xC22F, 2);  if (m->p & Negative) return branch(m, 0xC231, 0xC221);
        return leave(m, 0xC231, Fallthrough);
    }

    case 0xC231: {
        fetch(m, 0xC231, 2);  m->a = nz(m, read8(m, zp_index(m, kf_objState_0080, m->x)));
        fetch(m, 0xC233, 2);  if (m->p & Zero) return branch(m, 0xC235, 0xC221);
        return leave(m, 0xC235, Fallthrough);
    }

    case 0xC235: {
        fetch(m, 0xC235, 2);  m->a = nz(m, read8(m, zp_index(m, kf_objType_0087, m->x)));
        fetch(m, 0xC237, 2);  Byte rhs = 0x0F; compare(m, m->a, rhs);
        fetch(m, 0xC239, 2);  if (m->a == rhs) return branch(m, 0xC23B, 0xC241);
        return leave(m, 0xC23B, Fallthrough);
    }

    case 0xC23B: {
        fetch(m, 0xC23B, 2);  m->a = nz(m, read8(m, zp_index(m, kf_objState_0080, m->x)));
        fetch(m, 0xC23D, 2);  m->a = nz(m, m->a & 0x08);
        fetch(m, 0xC23F, 2);  if (!(m->p & Zero)) return branch(m, 0xC241, 0xC221);
        return leave(m, 0xC241, Fallthrough);
    }

    case 0xC241: {
        fetch(m, 0xC241, 2);  m->a = nz(m, read8(m, zp_index(m, kf_objState_0080, m->x)));
        fetch(m, 0xC243, 2);  m->a = nz(m, m->a & 0x04);
        fetch(m, 0xC245, 2);  if (!(m->p & Zero)) return branch(m, 0xC247, 0xC221);
        return leave(m, 0xC247, Fallthrough);
    }

    case 0xC247: {
        fetch(m, 0xC247, 2);  write8(m, 0x000A, m->a);
        fetch(m, 0xC249, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0xC24B); read8(m, 0xC24B);
        return leave(m, kf_PlayerAttackBox_C65B, Call); /* resumes at 0xC24C unless redirected */
    }

    case 0xC24C: {
        fetch(m, 0xC24C, 2);  m->a = nz(m, 0x04);
        fetch(m, 0xC24E, 2);  write8(m, 0x000F, m->a);
        fetch(m, 0xC250, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0xC252); read8(m, 0xC252);
        return leave(m, kf_EnemyHitBox_C169, Call); /* resumes at 0xC253 unless redirected */
    }

    case 0xC253: {
        fetch(m, 0xC253, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0xC255); read8(m, 0xC255);
        return leave(m, kf_CheckHitBox_C0F3, Call); /* resumes at 0xC256 unless redirected */
    }

    case 0xC256: {
        fetch(m, 0xC256, 2);  if (m->p & Zero) return branch(m, 0xC258, 0xC221);
        return leave(m, 0xC258, Fallthrough);
    }

    case 0xC258: {
        fetch(m, 0xC258, 2);  m->a = nz(m, read8(m, zp_index(m, kf_objType_0087, m->x)));
        fetch(m, 0xC25A, 2);  Byte rhs = 0x07; compare(m, m->a, rhs);
        fetch(m, 0xC25C, 2);  if (m->a != rhs) return branch(m, 0xC25E, 0xC270);
        return leave(m, 0xC25E, Fallthrough);
    }

    case 0xC25E: {
        fetch(m, 0xC25E, 3);  m->a = nz(m, read8(m, kf_boss5Alert_038C));
        fetch(m, 0xC261, 2);  if (m->p & Zero) return branch(m, 0xC263, 0xC26A);
        return leave(m, 0xC263, Fallthrough);
    }

    case 0xC263: {
        fetch(m, 0xC263, 2);  m->a = nz(m, read8(m, kf_bossPhase_007B));
        fetch(m, 0xC265, 2);  Byte rhs = 0x05; compare(m, m->a, rhs);
        fetch(m, 0xC267, 2);  if (m->a < rhs) return branch(m, 0xC269, 0xC270);
        return leave(m, 0xC269, Fallthrough);
    }

    case 0xC269: {
        fetch(m, 0xC269, 2);  read8(m, 0x100 + m->sp); m->pc = pull_pc(m);
        read8(m, m->pc++); return SubReturn;
    }

    case 0xC26A: {
        // @C26A The first overlap alerts Mr. X and ends the scan. A later overlap can hurt him below phase 5.
        fetch(m, 0xC26A, 2);  m->a = nz(m, 0x01);
        fetch(m, 0xC26C, 3);  write8(m, kf_boss5Alert_038C, m->a);
        fetch(m, 0xC26F, 2);  read8(m, 0x100 + m->sp); m->pc = pull_pc(m);
        read8(m, m->pc++); return SubReturn;
    }

    case 0xC270: {
        fetch(m, 0xC270, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0xC272); read8(m, 0xC272);
        return leave(m, kf_PlayHitSound_C2F8, Call); /* resumes at 0xC273 unless redirected */
    }

    case 0xC273: {
        fetch(m, 0xC273, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0xC275); read8(m, 0xC275);
        return leave(m, kf_GetHitDamage_C322, Call); /* resumes at 0xC276 unless redirected */
    }

    case 0xC276: {
        fetch(m, 0xC276, 2);  m->a = nz(m, read8(m, zp_index(m, kf_objType_0087, m->x)));
        fetch(m, 0xC278, 2);  Byte rhs = 0x02; compare(m, m->a, rhs);
        fetch(m, 0xC27A, 2);  if (m->a < rhs) return branch(m, 0xC27C, 0xC2AA);
        return leave(m, 0xC27C, Fallthrough);
    }

    case 0xC27C: {
        fetch(m, 0xC27C, 2);  Byte rhs = 0x06; compare(m, m->a, rhs);
        fetch(m, 0xC27E, 2);  if (m->a != rhs) return branch(m, 0xC280, 0xC291);
        return leave(m, 0xC280, Fallthrough);
    }

    case 0xC280: {
        fetch(m, 0xC280, 3);  m->a = nz(m, read8(m, kf_attackKind_0379));
        fetch(m, 0xC283, 2);  Byte rhs = 0x02; compare(m, m->a, rhs);
        fetch(m, 0xC285, 2);  if (m->a == rhs) return branch(m, 0xC287, 0xC291);
        return leave(m, 0xC287, Fallthrough);
    }

    case 0xC287: {
        fetch(m, 0xC287, 2);  m->a = nz(m, 0x00);
        fetch(m, 0xC289, 2);  write8(m, kf_playerWalk_0067, m->a);
        fetch(m, 0xC28B, 2);  m->a = nz(m, 0x01);
        fetch(m, 0xC28D, 2);  write8(m, kf_boss4Trick_007D, m->a);
        fetch(m, 0xC28F, 2);  if (!(m->p & Zero)) return branch(m, 0xC291, 0xC2F2);
        return leave(m, 0xC291, Fallthrough);
    }

    case 0xC291: {
        fetch(m, 0xC291, 2);  Byte rhs = 0x08; compare(m, m->a, rhs);
        fetch(m, 0xC293, 2);  if (m->a == rhs) return branch(m, 0xC295, 0xC2F2);
        return leave(m, 0xC295, Fallthrough);
    }

    case 0xC295: {
        // @C295 A spent strike skips both subtraction and cleanup, leaving the new damage available to the boss.
        fetch(m, 0xC295, 3);  m->a = nz(m, read8(m, kf_attackLanded_04B6));
        fetch(m, 0xC298, 2);  if (!(m->p & Zero)) return branch(m, 0xC29A, 0xC2F2);
        return leave(m, 0xC29A, Fallthrough);
    }

    case 0xC29A: {
        fetch(m, 0xC29A, 2);  m->a = nz(m, read8(m, zp_index(m, kf_objType_0087, m->x)));
        fetch(m, 0xC29C, 2);  Byte rhs = 0x0A; compare(m, m->a, rhs);
        fetch(m, 0xC29E, 2);  if (m->a >= rhs) return branch(m, 0xC2A0, 0xC2AA);
        return leave(m, 0xC2A0, Fallthrough);
    }

    case 0xC2A0: {
        fetch(m, 0xC2A0, 2);  Byte rhs = 0x02; compare(m, m->a, rhs);
        fetch(m, 0xC2A2, 2);  if (m->a == rhs) return branch(m, 0xC2A4, 0xC2AA);
        return leave(m, 0xC2A4, Fallthrough);
    }

    case 0xC2A4: {
        fetch(m, 0xC2A4, 2);  m->a = nz(m, read8(m, kf_dmcSfxQueue_00FD));
        fetch(m, 0xC2A6, 2);  m->a = nz(m, m->a | 0x04);
        fetch(m, 0xC2A8, 2);  write8(m, kf_dmcSfxQueue_00FD, m->a);
        return leave(m, 0xC2AA, Fallthrough);
    }

    case 0xC2AA: {
        fetch(m, 0xC2AA, 3);  m->a = nz(m, read8(m, kf_attackLanded_04B6));
        fetch(m, 0xC2AD, 2);  if (m->p & Zero) return branch(m, 0xC2AF, 0xC2B2);
        return leave(m, 0xC2AF, Fallthrough);
    }

    case 0xC2AF: {
        fetch(m, 0xC2AF, 3);  { Word at = kf_multiHitCount_0386; Byte old = modify(m, at); write8(m, at, nz(m, old + 1)); }
        return leave(m, 0xC2B2, Fallthrough);
    }

    case 0xC2B2: {
        fetch(m, 0xC2B2, 3);  m->a = nz(m, read8(m, kf_multiHitCount_0386));
        fetch(m, 0xC2B5, 3);  write8(m, indexed(m, kf_objPointsStep_04D5, m->x, true), m->a);
        fetch(m, 0xC2B8, 2);  m->a = nz(m, read8(m, zp_index(m, kf_objType_0087, m->x)));
        fetch(m, 0xC2BA, 2);  Byte rhs = 0x0A; compare(m, m->a, rhs);
        fetch(m, 0xC2BC, 2);  if (m->a >= rhs) return branch(m, 0xC2BE, 0xC2EF);
        return leave(m, 0xC2BE, Fallthrough);
    }

    case 0xC2BE: {
        fetch(m, 0xC2BE, 2);  m->a = nz(m, read8(m, zp_index(m, kf_objFacing_00C0, m->x)));
        fetch(m, 0xC2C0, 2);  m->a = nz(m, m->a & 0x01);
        fetch(m, 0xC2C2, 2);  if (!(m->p & Zero)) return branch(m, 0xC2C4, 0xC2C6);
        return leave(m, 0xC2C4, Fallthrough);
    }

    case 0xC2C4: {
        fetch(m, 0xC2C4, 2);  m->a = nz(m, 0xF8);
        return leave(m, 0xC2C6, Fallthrough);
    }

    case 0xC2C6: {
        fetch(m, 0xC2C6, 2);  m->p &= ~Carry;
        fetch(m, 0xC2C7, 2);  m->a = add_carry(m, read8(m, zp_index(m, kf_objX_008E, m->x)));
        fetch(m, 0xC2C9, 2);  write8(m, 0x0001, m->a);
        fetch(m, 0xC2CB, 3);  m->y = nz(m, read8(m, kf_attackKind_0379));
        fetch(m, 0xC2CE, 3);  m->a = nz(m, read8(m, indexed(m, kf_HitSparkY_BC24, m->y, false)));
        fetch(m, 0xC2D1, 2);  write8(m, 0x0000, m->a);
        fetch(m, 0xC2D3, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0xC2D5); read8(m, 0xC2D5);
        return leave(m, kf_SpawnHitSpark_C01F, Call); /* resumes at 0xC2D6 unless redirected */
    }

    case 0xC2D6: {
        fetch(m, 0xC2D6, 3);  write8(m, indexed(m, kf_objWasHit_0490, m->x, true), m->a);
        fetch(m, 0xC2D9, 3);  write8(m, kf_attackLanded_04B6, m->a);
        fetch(m, 0xC2DC, 2);  m->a = nz(m, 0x00);
        fetch(m, 0xC2DE, 3);  write8(m, indexed(m, kf_sparkAttr_03C9, m->y, true), m->a);
        fetch(m, 0xC2E1, 2);  m->a = nz(m, 0x01);
        fetch(m, 0xC2E3, 3);  write8(m, indexed(m, kf_objHitFacing_04A8, m->x, true), m->a);
        fetch(m, 0xC2E6, 2);  m->a = nz(m, read8(m, zp_index(m, kf_objX_008E, m->x)));
        fetch(m, 0xC2E8, 2);  Byte rhs = read8(m, 0x0094); compare(m, m->a, rhs);
        fetch(m, 0xC2EA, 2);  if (m->a < rhs) return branch(m, 0xC2EC, 0xC2EF);
        return leave(m, 0xC2EC, Fallthrough);
    }

    case 0xC2EC: {
        fetch(m, 0xC2EC, 3);  { Word at = indexed(m, kf_objHitFacing_04A8, m->x, true); Byte old = modify(m, at); write8(m, at, nz(m, old - 1)); }
        return leave(m, 0xC2EF, Fallthrough);
    }

    case 0xC2EF: {
        fetch(m, 0xC2EF, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0xC2F1); read8(m, 0xC2F1);
        return leave(m, kf_DamageObject_C462, Call); /* resumes at 0xC2F2 unless redirected */
    }

    case 0xC2F2: {
        fetch(m, 0xC2F2, 2);  m->x = nz(m, m->x - 1);
        fetch(m, 0xC2F3, 2);  if (m->p & Negative) return branch(m, 0xC2F5, kf_PlayHitSoundDone_C306);
        return leave(m, 0xC2F5, Fallthrough);
    }

    case 0xC2F5: {
        fetch(m, 0xC2F5, 3);  return leave(m, 0xC226, Jump);
    }

    case kf_PlayHitSound_C2F8: {
        // @C2F8 Queue noise for types below 10 except type 8, the Wizard double.
        fetch(m, 0xC2F8, 2);  m->a = nz(m, read8(m, zp_index(m, kf_objType_0087, m->x)));
        fetch(m, 0xC2FA, 2);  Byte rhs = 0x0A; compare(m, m->a, rhs);
        fetch(m, 0xC2FC, 2);  if (m->a >= rhs) return branch(m, 0xC2FE, kf_PlayObjHitSound_C307);
        return leave(m, 0xC2FE, Fallthrough);
    }

    case 0xC2FE: {
        fetch(m, 0xC2FE, 2);  Byte rhs = 0x08; compare(m, m->a, rhs);
        fetch(m, 0xC300, 2);  if (m->a == rhs) return branch(m, 0xC302, kf_PlayHitSoundDone_C306);
        return leave(m, 0xC302, Fallthrough);
    }

    case 0xC302: {
        fetch(m, 0xC302, 2);  m->a = nz(m, 0x01);
        fetch(m, 0xC304, 2);  write8(m, kf_noiseSfxQueue_00FC, m->a);
        return leave(m, kf_PlayHitSoundDone_C306, Fallthrough);
    }

    case kf_PlayHitSoundDone_C306: {
        // @C306 The slot scan ends here when X goes negative. Type 8 also exits here without queuing noise.
        fetch(m, 0xC306, 2);  read8(m, 0x100 + m->sp); m->pc = pull_pc(m);
        read8(m, m->pc++); return SubReturn;
    }

    case kf_PlayObjHitSound_C307: {
        // @C307 Types 10 through 13 and type 17 cue pulse effect 1. Type 15 cues effect 2.
        fetch(m, 0xC307, 2);  Byte rhs = 0x0E; compare(m, m->a, rhs);
        fetch(m, 0xC309, 2);  if (m->a >= rhs) return branch(m, 0xC30B, 0xC310);
        return leave(m, 0xC30B, Fallthrough);
    }

    case 0xC30B: {
        fetch(m, 0xC30B, 2);  m->a = nz(m, 0x01);
        fetch(m, 0xC30D, 2);  write8(m, kf_sq1SfxQueue_00FF, m->a);
        fetch(m, 0xC30F, 2);  read8(m, 0x100 + m->sp); m->pc = pull_pc(m);
        read8(m, m->pc++); return SubReturn;
    }

    case 0xC310: {
        fetch(m, 0xC310, 2);  Byte rhs = 0x0F; compare(m, m->a, rhs);
        fetch(m, 0xC312, 2);  if (m->a != rhs) return branch(m, 0xC314, 0xC319);
        return leave(m, 0xC314, Fallthrough);
    }

    case 0xC314: {
        fetch(m, 0xC314, 2);  m->a = nz(m, 0x02);
        fetch(m, 0xC316, 2);  write8(m, kf_sq1SfxQueue_00FF, m->a);
        fetch(m, 0xC318, 2);  read8(m, 0x100 + m->sp); m->pc = pull_pc(m);
        read8(m, m->pc++); return SubReturn;
    }

    case 0xC319: {
        fetch(m, 0xC319, 2);  Byte rhs = 0x11; compare(m, m->a, rhs);
        fetch(m, 0xC31B, 2);  if (m->a != rhs) return branch(m, 0xC31D, 0xC321);
        return leave(m, 0xC31D, Fallthrough);
    }

    case 0xC31D: {
        fetch(m, 0xC31D, 2);  m->a = nz(m, 0x01);
        fetch(m, 0xC31F, 2);  write8(m, kf_sq1SfxQueue_00FF, m->a);
        return leave(m, 0xC321, Fallthrough);
    }

    case 0xC321: {
        fetch(m, 0xC321, 2);  read8(m, 0x100 + m->sp); m->pc = pull_pc(m);
        read8(m, m->pc++); return SubReturn;
    }

    case kf_GetHitDamage_C322: {
        // @C322 The attack and target select damage before the repeat check. A punch against the Giant writes 9 HP to $037A.
        fetch(m, 0xC322, 2);  m->a = nz(m, read8(m, zp_index(m, kf_objType_0087, m->x)));
        fetch(m, 0xC324, 2);  m->y = nz(m, m->a);
        fetch(m, 0xC325, 3);  m->a = nz(m, read8(m, indexed(m, kf_HitDamageRow_BC58, m->y, false)));
        fetch(m, 0xC328, 2);  write8(m, 0x0000, m->a);
        fetch(m, 0xC32A, 2);  m->p &= ~Carry;
        fetch(m, 0xC32B, 3);  m->a = add_carry(m, read8(m, kf_attackKind_0379));
        fetch(m, 0xC32E, 2);  m->y = nz(m, m->a);
        fetch(m, 0xC32F, 3);  m->a = nz(m, read8(m, indexed(m, kf_HitDamage_BC6A, m->y, false)));
        fetch(m, 0xC332, 3);  write8(m, kf_hitDamage_037A, m->a);
        fetch(m, 0xC335, 2);  read8(m, 0x100 + m->sp); m->pc = pull_pc(m);
        read8(m, m->pc++); return SubReturn;
    }

    case kf_CheckSmallObjectHits_C336: {
        // @C336 Test active small objects against Thomas and clear the contact flag on separation so they can hit again.
        fetch(m, 0xC336, 2);  m->a = nz(m, read8(m, zp_index(m, kf_objType_0087, m->x)));
        fetch(m, 0xC338, 2);  Byte rhs = 0x0A; compare(m, m->a, rhs);
        fetch(m, 0xC33A, 2);  if (m->a >= rhs) return branch(m, 0xC33C, 0xC33D);
        return leave(m, 0xC33C, Fallthrough);
    }

    case 0xC33C: {
        fetch(m, 0xC33C, 2);  read8(m, 0x100 + m->sp); m->pc = pull_pc(m);
        read8(m, m->pc++); return SubReturn;
    }

    case 0xC33D: {
        fetch(m, 0xC33D, 2);  m->a = nz(m, 0x00);
        fetch(m, 0xC33F, 3);  write8(m, kf_hitThisFrame_04B5, m->a);
        fetch(m, 0xC342, 2);  write8(m, 0x000A, m->x);
        fetch(m, 0xC344, 2);  m->x = nz(m, 0x00);
        fetch(m, 0xC346, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0xC348); read8(m, 0xC348);
        return leave(m, kf_PlayerBodyBox_C0B6, Call); /* resumes at 0xC349 unless redirected */
    }

    case 0xC349: {
        fetch(m, 0xC349, 2);  m->x = nz(m, read8(m, 0x000A));
        fetch(m, 0xC34B, 2);  m->a = nz(m, read8(m, zp_index(m, kf_objXHi_009F, m->x)));
        fetch(m, 0xC34D, 2);  Byte rhs = 0x01; compare(m, m->a, rhs);
        fetch(m, 0xC34F, 2);  if (m->a != rhs) return branch(m, 0xC351, 0xC355);
        return leave(m, 0xC351, Fallthrough);
    }

    case 0xC351: {
        fetch(m, 0xC351, 2);  m->a = nz(m, read8(m, zp_index(m, kf_objState_0080, m->x)));
        fetch(m, 0xC353, 2);  if (!(m->p & Zero)) return branch(m, 0xC355, 0xC358);
        return leave(m, 0xC355, Fallthrough);
    }

    case 0xC355: {
        fetch(m, 0xC355, 3);  return leave(m, 0xC429, Jump);
    }

    case 0xC358: {
        fetch(m, 0xC358, 2);  m->a = nz(m, read8(m, zp_index(m, kf_objType_0087, m->x)));
        fetch(m, 0xC35A, 2);  Byte rhs = 0x0E; compare(m, m->a, rhs);
        fetch(m, 0xC35C, 2);  if (m->a != rhs) return branch(m, 0xC35E, 0xC364);
        return leave(m, 0xC35E, Fallthrough);
    }

    case 0xC35E: {
        fetch(m, 0xC35E, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0xC360); read8(m, 0xC360);
        return leave(m, kf_EnemyAttackBox_C433, Call); /* resumes at 0xC361 unless redirected */
    }

    case 0xC361: {
        fetch(m, 0xC361, 3);  return leave(m, 0xC36B, Jump);
    }

    case 0xC364: {
        fetch(m, 0xC364, 2);  m->a = nz(m, 0x04);
        fetch(m, 0xC366, 2);  write8(m, 0x000F, m->a);
        fetch(m, 0xC368, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0xC36A); read8(m, 0xC36A);
        return leave(m, kf_SmallObjectHitBox_C125, Call); /* resumes at 0xC36B unless redirected */
    }

    case 0xC36B: {
        fetch(m, 0xC36B, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0xC36D); read8(m, 0xC36D);
        return leave(m, kf_CheckHitBox_C0F3, Call); /* resumes at 0xC36E unless redirected */
    }

    case 0xC36E: {
        fetch(m, 0xC36E, 2);  if (m->p & Zero) return branch(m, 0xC370, 0xC355);
        return leave(m, 0xC370, Fallthrough);
    }

    case 0xC370: {
        fetch(m, 0xC370, 2);  m->a = nz(m, read8(m, zp_index(m, kf_objType_0087, m->x)));
        fetch(m, 0xC372, 2);  Byte rhs = 0x10; compare(m, m->a, rhs);
        fetch(m, 0xC374, 2);  if (m->a != rhs) return branch(m, 0xC376, 0xC37C);
        return leave(m, 0xC376, Fallthrough);
    }

    case 0xC376: {
        fetch(m, 0xC376, 2);  m->a = nz(m, read8(m, kf_playerAction_0069));
        fetch(m, 0xC378, 2);  m->a = nz(m, m->a & 0x04);
        fetch(m, 0xC37A, 2);  if (!(m->p & Zero)) return branch(m, 0xC37C, 0xC38E);
        return leave(m, 0xC37C, Fallthrough);
    }

    case 0xC37C: {
        fetch(m, 0xC37C, 2);  Byte rhs = 0x0A; compare(m, m->a, rhs);
        fetch(m, 0xC37E, 2);  if (m->a != rhs) return branch(m, 0xC380, 0xC389);
        return leave(m, 0xC380, Fallthrough);
    }

    case 0xC380: {
        fetch(m, 0xC380, 2);  m->a = nz(m, read8(m, zp_index(m, kf_objState_0080, m->x)));
        fetch(m, 0xC382, 2);  m->a = nz(m, m->a & 0x02);
        fetch(m, 0xC384, 2);  if (m->p & Zero) return branch(m, 0xC386, 0xC389);
        return leave(m, 0xC386, Fallthrough);
    }

    case 0xC386: {
        fetch(m, 0xC386, 3);  return leave(m, 0xC432, Jump);
    }

    case 0xC389: {
        fetch(m, 0xC389, 3);  m->a = nz(m, read8(m, indexed(m, kf_objHitPlayer_04B0, m->x, false)));
        fetch(m, 0xC38C, 2);  if (m->p & Zero) return branch(m, 0xC38E, 0xC391);
        return leave(m, 0xC38E, Fallthrough);
    }

    case 0xC38E: {
        fetch(m, 0xC38E, 3);  return leave(m, 0xC432, Jump);
    }

    case 0xC391: {
        fetch(m, 0xC391, 2);  m->a = nz(m, read8(m, zp_index(m, kf_objType_0087, m->x)));
        fetch(m, 0xC393, 2);  m->y = nz(m, m->a);
        fetch(m, 0xC394, 2);  Byte rhs = 0x10; compare(m, m->a, rhs);
        fetch(m, 0xC396, 2);  if (m->a == rhs) return branch(m, 0xC398, 0xC39C);
        return leave(m, 0xC398, Fallthrough);
    }

    case 0xC398: {
        fetch(m, 0xC398, 2);  Byte rhs = 0x0A; compare(m, m->a, rhs);
        fetch(m, 0xC39A, 2);  if (m->a != rhs) return branch(m, 0xC39C, 0xC3A2);
        return leave(m, 0xC39C, Fallthrough);
    }

    case 0xC39C: {
        fetch(m, 0xC39C, 2);  m->a = nz(m, 0x04);
        fetch(m, 0xC39E, 2);  write8(m, kf_sq1SfxQueue_00FF, m->a);
        fetch(m, 0xC3A0, 2);  if (!(m->p & Zero)) return branch(m, 0xC3A2, 0xC3C2);
        return leave(m, 0xC3A2, Fallthrough);
    }

    case 0xC3A2: {
        fetch(m, 0xC3A2, 2);  Byte rhs = 0x0C; compare(m, m->a, rhs);
        fetch(m, 0xC3A4, 2);  if (m->a == rhs) return branch(m, 0xC3A6, 0xC3AA);
        return leave(m, 0xC3A6, Fallthrough);
    }

    case 0xC3A6: {
        fetch(m, 0xC3A6, 2);  Byte rhs = 0x0D; compare(m, m->a, rhs);
        fetch(m, 0xC3A8, 2);  if (m->a != rhs) return branch(m, 0xC3AA, 0xC3B0);
        return leave(m, 0xC3AA, Fallthrough);
    }

    case 0xC3AA: {
        fetch(m, 0xC3AA, 2);  m->a = nz(m, 0x01);
        fetch(m, 0xC3AC, 2);  write8(m, kf_noiseSfxQueue_00FC, m->a);
        fetch(m, 0xC3AE, 2);  if (!(m->p & Zero)) return branch(m, 0xC3B0, 0xC3C2);
        return leave(m, 0xC3B0, Fallthrough);
    }

    case 0xC3B0: {
        fetch(m, 0xC3B0, 2);  Byte rhs = 0x0F; compare(m, m->a, rhs);
        fetch(m, 0xC3B2, 2);  if (m->a != rhs) return branch(m, 0xC3B4, 0xC3BA);
        return leave(m, 0xC3B4, Fallthrough);
    }

    case 0xC3B4: {
        fetch(m, 0xC3B4, 2);  m->a = nz(m, 0x02);
        fetch(m, 0xC3B6, 2);  write8(m, kf_sq1SfxQueue_00FF, m->a);
        fetch(m, 0xC3B8, 2);  if (!(m->p & Zero)) return branch(m, 0xC3BA, 0xC3C2);
        return leave(m, 0xC3BA, Fallthrough);
    }

    case 0xC3BA: {
        fetch(m, 0xC3BA, 2);  Byte rhs = 0x11; compare(m, m->a, rhs);
        fetch(m, 0xC3BC, 2);  if (m->a != rhs) return branch(m, 0xC3BE, 0xC3C2);
        return leave(m, 0xC3BE, Fallthrough);
    }

    case 0xC3BE: {
        fetch(m, 0xC3BE, 2);  m->a = nz(m, 0x01);
        fetch(m, 0xC3C0, 2);  write8(m, kf_noiseSfxQueue_00FC, m->a);
        return leave(m, 0xC3C2, Fallthrough);
    }

    case 0xC3C2: {
        fetch(m, 0xC3C2, 2);  m->a = nz(m, read8(m, kf_gameB_0053));
        fetch(m, 0xC3C4, 2);  if (!(m->p & Zero)) return branch(m, 0xC3C6, 0xC3CB);
        return leave(m, 0xC3C6, Fallthrough);
    }

    case 0xC3C6: {
        fetch(m, 0xC3C6, 2);  m->a = nz(m, m->y);
        fetch(m, 0xC3C7, 2);  m->p &= ~Carry;
        fetch(m, 0xC3C8, 2);  m->a = add_carry(m, 0x12);
        fetch(m, 0xC3CA, 2);  m->y = nz(m, m->a);
        return leave(m, 0xC3CB, Fallthrough);
    }

    case 0xC3CB: {
        fetch(m, 0xC3CB, 3);  m->a = nz(m, read8(m, indexed(m, kf_EnemyDamage_BC34, m->y, false)));
        fetch(m, 0xC3CE, 3);  write8(m, kf_hitDamage_037A, m->a);
        fetch(m, 0xC3D1, 2);  m->a = nz(m, read8(m, zp_index(m, kf_objY_00B0, m->x)));
        fetch(m, 0xC3D3, 2);  m->p &= ~Carry;
        fetch(m, 0xC3D4, 2);  m->a = add_carry(m, 0x04);
        fetch(m, 0xC3D6, 2);  write8(m, 0x0000, m->a);
        fetch(m, 0xC3D8, 2);  m->a = nz(m, read8(m, 0x0094));
        fetch(m, 0xC3DA, 2);  write8(m, 0x0001, m->a);
        fetch(m, 0xC3DC, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0xC3DE); read8(m, 0xC3DE);
        return leave(m, kf_SpawnHitSpark_C01F, Call); /* resumes at 0xC3DF unless redirected */
    }

    case 0xC3DF: {
        fetch(m, 0xC3DF, 3);  write8(m, kf_playerHit_0496, m->a);
        fetch(m, 0xC3E2, 3);  write8(m, indexed(m, kf_objHitPlayer_04B0, m->x, true), m->a);
        fetch(m, 0xC3E5, 2);  m->a = shift_right(m, m->a, false);
        fetch(m, 0xC3E6, 2);  write8(m, kf_playerWalk_0067, m->a);
        fetch(m, 0xC3E8, 2);  m->a = nz(m, 0x01);
        fetch(m, 0xC3EA, 3);  write8(m, indexed(m, kf_sparkAttr_03C9, m->y, true), m->a);
        fetch(m, 0xC3ED, 2);  write8(m, 0x000A, m->x);
        fetch(m, 0xC3EF, 2);  m->a = nz(m, read8(m, kf_floor_005F));
        fetch(m, 0xC3F1, 2);  Byte rhs = 0x03; compare(m, m->a, rhs);
        fetch(m, 0xC3F3, 2);  if (m->a != rhs) return branch(m, 0xC3F5, 0xC408);
        return leave(m, 0xC3F5, Fallthrough);
    }

    case 0xC3F5: {
        fetch(m, 0xC3F5, 2);  m->a = nz(m, read8(m, zp_index(m, kf_objType_0087, m->x)));
        fetch(m, 0xC3F7, 2);  Byte rhs = 0x0B; compare(m, m->a, rhs);
        fetch(m, 0xC3F9, 2);  if (m->a == rhs) return branch(m, 0xC3FB, 0xC403);
        return leave(m, 0xC3FB, Fallthrough);
    }

    case 0xC3FB: {
        fetch(m, 0xC3FB, 2);  Byte rhs = 0x0E; compare(m, m->a, rhs);
        fetch(m, 0xC3FD, 2);  if (m->a == rhs) return branch(m, 0xC3FF, 0xC403);
        return leave(m, 0xC3FF, Fallthrough);
    }

    case 0xC3FF: {
        fetch(m, 0xC3FF, 2);  Byte rhs = 0x10; compare(m, m->a, rhs);
        fetch(m, 0xC401, 2);  if (m->a < rhs) return branch(m, 0xC403, 0xC408);
        return leave(m, 0xC403, Fallthrough);
    }

    case 0xC403: {
        fetch(m, 0xC403, 2);  m->a = nz(m, 0x01);
        fetch(m, 0xC405, 3);  write8(m, kf_hitThisFrame_04B5, m->a);
        return leave(m, 0xC408, Fallthrough);
    }

    case 0xC408: {
        fetch(m, 0xC408, 2);  m->x = nz(m, 0x06);
        fetch(m, 0xC40A, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0xC40C); read8(m, 0xC40C);
        return leave(m, kf_DamageObject_C462, Call); /* resumes at 0xC40D unless redirected */
    }

    case 0xC40D: {
        fetch(m, 0xC40D, 2);  m->x = nz(m, read8(m, 0x000A));
        fetch(m, 0xC40F, 2);  m->a = nz(m, read8(m, zp_index(m, kf_objType_0087, m->x)));
        fetch(m, 0xC411, 2);  Byte rhs = 0x0E; compare(m, m->a, rhs);
        fetch(m, 0xC413, 2);  if (m->a >= rhs) return branch(m, 0xC415, 0xC41E);
        return leave(m, 0xC415, Fallthrough);
    }

    case 0xC415: {
        fetch(m, 0xC415, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0xC417); read8(m, 0xC417);
        return leave(m, kf_SpawnEffect_B8CD, Call); /* resumes at 0xC418 unless redirected */
    }

    case 0xC418: {
        fetch(m, 0xC418, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0xC41A); read8(m, 0xC41A);
        return leave(m, kf_FreeObject_B243, Call); /* resumes at 0xC41B unless redirected */
    }

    case 0xC41B: {
        fetch(m, 0xC41B, 3);  return leave(m, 0xC429, Jump);
    }

    case 0xC41E: {
        fetch(m, 0xC41E, 2);  Byte rhs = 0x0F; compare(m, m->a, rhs);
        fetch(m, 0xC420, 2);  if (m->a == rhs) return branch(m, 0xC422, 0xC415);
        return leave(m, 0xC422, Fallthrough);
    }

    case 0xC422: {
        fetch(m, 0xC422, 2);  Byte rhs = 0x11; compare(m, m->a, rhs);
        fetch(m, 0xC424, 2);  if (m->a == rhs) return branch(m, 0xC426, 0xC415);
        return leave(m, 0xC426, Fallthrough);
    }

    case 0xC426: {
        fetch(m, 0xC426, 3);  return leave(m, 0xC430, Jump);
    }

    case 0xC429: {
        fetch(m, 0xC429, 2);  write8(m, 0x000A, m->x);
        fetch(m, 0xC42B, 2);  m->a = nz(m, 0x00);
        fetch(m, 0xC42D, 3);  write8(m, indexed(m, kf_objHitPlayer_04B0, m->x, true), m->a);
        return leave(m, 0xC430, Fallthrough);
    }

    case 0xC430: {
        fetch(m, 0xC430, 2);  m->x = nz(m, read8(m, 0x000A));
        return leave(m, 0xC432, Fallthrough);
    }

    case 0xC432: {
        fetch(m, 0xC432, 2);  read8(m, 0x100 + m->sp); m->pc = pull_pc(m);
        read8(m, m->pc++); return SubReturn;
    }

    case kf_EnemyAttackBox_C433: {
        // @C433 Only mode 3 with a nonzero step uses the facing offsets. Otherwise both horizontal bounds become zero.
        fetch(m, 0xC433, 3);  m->a = nz(m, read8(m, indexed(m, kf_objMode_04B8, m->x, false)));
        fetch(m, 0xC436, 2);  Byte rhs = 0x03; compare(m, m->a, rhs);
        fetch(m, 0xC438, 2);  if (m->a != rhs) return branch(m, 0xC43A, 0xC45B);
        return leave(m, 0xC43A, Fallthrough);
    }

    case 0xC43A: {
        fetch(m, 0xC43A, 2);  m->a = nz(m, read8(m, zp_index(m, kf_objStep_00C7, m->x)));
        fetch(m, 0xC43C, 2);  if (m->p & Zero) return branch(m, 0xC43E, 0xC45B);
        return leave(m, 0xC43E, Fallthrough);
    }

    case 0xC43E: {
        fetch(m, 0xC43E, 2);  m->y = nz(m, read8(m, zp_index(m, kf_objFacing_00C0, m->x)));
        fetch(m, 0xC440, 3);  m->a = nz(m, read8(m, indexed(m, kf_EnemyAttackLeft_BD76, m->y, false)));
        fetch(m, 0xC443, 2);  m->p &= ~Carry;
        fetch(m, 0xC444, 2);  m->a = add_carry(m, read8(m, zp_index(m, kf_objX_008E, m->x)));
        fetch(m, 0xC446, 2);  write8(m, 0x0004, m->a);
        fetch(m, 0xC448, 3);  m->a = nz(m, read8(m, indexed(m, kf_EnemyAttackRight_BD78, m->y, false)));
        fetch(m, 0xC44B, 2);  m->p &= ~Carry;
        fetch(m, 0xC44C, 2);  m->a = add_carry(m, read8(m, zp_index(m, kf_objX_008E, m->x)));
        fetch(m, 0xC44E, 2);  write8(m, 0x0006, m->a);
        fetch(m, 0xC450, 3);  m->a = nz(m, read8(m, indexed(m, kf_EnemyAttackTop_BD7C, m->y, false)));
        fetch(m, 0xC453, 2);  write8(m, 0x0005, m->a);
        fetch(m, 0xC455, 3);  m->a = nz(m, read8(m, indexed(m, kf_EnemyAttackBottom_BD7A, m->y, false)));
        fetch(m, 0xC458, 2);  write8(m, 0x0007, m->a);
        fetch(m, 0xC45A, 2);  read8(m, 0x100 + m->sp); m->pc = pull_pc(m);
        read8(m, m->pc++); return SubReturn;
    }

    case 0xC45B: {
        fetch(m, 0xC45B, 2);  m->a = nz(m, 0x00);
        fetch(m, 0xC45D, 2);  write8(m, 0x0004, m->a);
        fetch(m, 0xC45F, 2);  write8(m, 0x0006, m->a);
        fetch(m, 0xC461, 2);  read8(m, 0x100 + m->sp); m->pc = pull_pc(m);
        read8(m, m->pc++); return SubReturn;
    }

    case kf_DamageObject_C462: {
        // @C462 Subtract pending damage once. Exactly 0 HP survives and only a negative result starts defeat.
        fetch(m, 0xC462, 3);  m->a = nz(m, read8(m, indexed(m, kf_objHealth_04A0, m->x, false)));
        fetch(m, 0xC465, 2);  if (!(m->p & Negative)) return branch(m, 0xC467, 0xC46A);
        return leave(m, 0xC467, Fallthrough);
    }

    case 0xC467: {
        fetch(m, 0xC467, 3);  return leave(m, kf_ClearHitDamage_C541, Jump);
    }

    case 0xC46A: {
        fetch(m, 0xC46A, 2);  m->a = nz(m, 0xFF);
        fetch(m, 0xC46C, 3);  write8(m, indexed(m, kf_popupPoints_04C0, m->x, true), m->a);
        fetch(m, 0xC46F, 3);  m->a = nz(m, read8(m, indexed(m, kf_objHealth_04A0, m->x, false)));
        fetch(m, 0xC472, 2);  m->p |= Carry;
        fetch(m, 0xC473, 3);  m->a = add_carry(m, (Byte)~read8(m, kf_hitDamage_037A));
        fetch(m, 0xC476, 3);  write8(m, indexed(m, kf_objHealth_04A0, m->x, true), m->a);
        fetch(m, 0xC479, 2);  if (m->p & Negative) return branch(m, 0xC47B, 0xC497);
        return leave(m, 0xC47B, Fallthrough);
    }

    case 0xC47B: {
        fetch(m, 0xC47B, 2);  Byte rhs = 0x06; compare(m, m->x, rhs);
        fetch(m, 0xC47D, 2);  if (m->x != rhs) return branch(m, 0xC47F, 0xC467);
        return leave(m, 0xC47F, Fallthrough);
    }

    case 0xC47F: {
        fetch(m, 0xC47F, 2);  m->a = nz(m, read8(m, kf_playerAction_0069));
        fetch(m, 0xC481, 2);  m->a = nz(m, m->a & 0x04);
        fetch(m, 0xC483, 2);  if (m->p & Zero) return branch(m, 0xC485, 0xC467);
        return leave(m, 0xC485, Fallthrough);
    }

    case 0xC485: {
        fetch(m, 0xC485, 2);  m->y = nz(m, read8(m, kf_playerPose_0068));
        fetch(m, 0xC487, 2);  Byte rhs = 0x04; compare(m, m->y, rhs);
        fetch(m, 0xC489, 2);  if (m->y < rhs) return branch(m, 0xC48B, 0xC467);
        return leave(m, 0xC48B, Fallthrough);
    }

    case 0xC48B: {
        fetch(m, 0xC48B, 3);  m->a = nz(m, read8(m, indexed(m, kf_HitPoseMap_BDB5, m->y, false)));
        fetch(m, 0xC48E, 2);  write8(m, kf_playerPose_0068, m->a);
        fetch(m, 0xC490, 2);  m->a = nz(m, 0x00);
        fetch(m, 0xC492, 2);  write8(m, kf_timersFast_0021, m->a);
        fetch(m, 0xC494, 3);  return leave(m, kf_ClearHitDamage_C541, Jump);
    }

    case 0xC497: {
        fetch(m, 0xC497, 2);  m->a = nz(m, read8(m, zp_index(m, kf_objType_0087, m->x)));
        fetch(m, 0xC499, 2);  Byte rhs = 0x0E; compare(m, m->a, rhs);
        fetch(m, 0xC49B, 2);  if (m->a != rhs) return branch(m, 0xC49D, 0xC4A3);
        return leave(m, 0xC49D, Fallthrough);
    }

    case 0xC49D: {
        fetch(m, 0xC49D, 2);  m->a = nz(m, 0x01);
        fetch(m, 0xC49F, 2);  write8(m, kf_sq1SfxQueue_00FF, m->a);
        fetch(m, 0xC4A1, 2);  if (!(m->p & Zero)) return branch(m, 0xC4A3, 0xC4AB);
        return leave(m, 0xC4A3, Fallthrough);
    }

    case 0xC4A3: {
        fetch(m, 0xC4A3, 2);  Byte rhs = 0x0F; compare(m, m->a, rhs);
        fetch(m, 0xC4A5, 2);  if (m->a != rhs) return branch(m, 0xC4A7, 0xC4AB);
        return leave(m, 0xC4A7, Fallthrough);
    }

    case 0xC4A7: {
        fetch(m, 0xC4A7, 2);  m->a = nz(m, 0x02);
        fetch(m, 0xC4A9, 2);  write8(m, kf_sq1SfxQueue_00FF, m->a);
        return leave(m, 0xC4AB, Fallthrough);
    }

    case 0xC4AB: {
        fetch(m, 0xC4AB, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0xC4AD); read8(m, 0xC4AD);
        return leave(m, kf_AwardPoints_C547, Call); /* resumes at 0xC4AE unless redirected */
    }

    case 0xC4AE: {
        fetch(m, 0xC4AE, 2);  Byte rhs = 0x05; compare(m, m->x, rhs);
        fetch(m, 0xC4B0, 2);  if (m->x < rhs) return branch(m, 0xC4B2, 0xC467);
        return leave(m, 0xC4B2, Fallthrough);
    }

    case 0xC4B2: {
        fetch(m, 0xC4B2, 2);  if (!(m->p & Zero)) return branch(m, 0xC4B4, 0xC4E5);
        return leave(m, 0xC4B4, Fallthrough);
    }

    case 0xC4B4: {
        fetch(m, 0xC4B4, 2);  m->a = nz(m, 0x00);
        fetch(m, 0xC4B6, 2);  write8(m, kf_bossStep_007A, m->a);
        fetch(m, 0xC4B8, 2);  write8(m, kf_bossPhase_007B, m->a);
        fetch(m, 0xC4BA, 2);  m->a = nz(m, 0x08);
        fetch(m, 0xC4BC, 2);  write8(m, kf_dmcSfxQueue_00FD, m->a);
        fetch(m, 0xC4BE, 2);  m->a = nz(m, read8(m, zp_index(m, kf_objType_0087, m->x)));
        fetch(m, 0xC4C0, 2);  Byte rhs = 0x06; compare(m, m->a, rhs);
        fetch(m, 0xC4C2, 2);  if (m->a == rhs) return branch(m, 0xC4C4, 0xC4CE);
        return leave(m, 0xC4C4, Fallthrough);
    }

    case 0xC4C4: {
        fetch(m, 0xC4C4, 2);  Byte rhs = 0x07; compare(m, m->a, rhs);
        fetch(m, 0xC4C6, 2);  if (m->a != rhs) return branch(m, 0xC4C8, 0xC4E2);
        return leave(m, 0xC4C8, Fallthrough);
    }

    case 0xC4C8: {
        fetch(m, 0xC4C8, 2);  m->a = nz(m, 0x05);
        fetch(m, 0xC4CA, 2);  write8(m, kf_ppuJob_0052, m->a);
        fetch(m, 0xC4CC, 2);  if (!(m->p & Zero)) return branch(m, 0xC4CE, 0xC4E2);
        return leave(m, 0xC4CE, Fallthrough);
    }

    case 0xC4CE: {
        fetch(m, 0xC4CE, 3);  m->a = nz(m, read8(m, kf_boss4DoubleOn_039B));
        fetch(m, 0xC4D1, 2);  if (m->p & Zero) return branch(m, 0xC4D3, kf_ClearHitDamage_C541);
        return leave(m, 0xC4D3, Fallthrough);
    }

    case 0xC4D3: {
        fetch(m, 0xC4D3, 2);  write8(m, 0x000F, m->x);
        fetch(m, 0xC4D5, 2);  m->a = nz(m, 0x00);
        fetch(m, 0xC4D7, 3);  write8(m, kf_boss4DoubleOn_039B, m->a);
        fetch(m, 0xC4DA, 3);  m->x = nz(m, read8(m, kf_boss4DoubleSlot_039C));
        fetch(m, 0xC4DD, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0xC4DF); read8(m, 0xC4DF);
        return leave(m, kf_FreeObject_B243, Call); /* resumes at 0xC4E0 unless redirected */
    }

    case 0xC4E0: {
        fetch(m, 0xC4E0, 2);  m->x = nz(m, read8(m, 0x000F));
        return leave(m, 0xC4E2, Fallthrough);
    }

    case 0xC4E2: {
        fetch(m, 0xC4E2, 3);  return leave(m, kf_ClearHitDamage_C541, Jump);
    }

    case 0xC4E5: {
        fetch(m, 0xC4E5, 2);  m->a = nz(m, read8(m, kf_timerMode_006C));
        fetch(m, 0xC4E7, 2);  Byte rhs = 0x02; compare(m, m->a, rhs);
        fetch(m, 0xC4E9, 2);  if (m->a == rhs) return branch(m, 0xC4EB, kf_ClearHitDamage_C541);
        return leave(m, 0xC4EB, Fallthrough);
    }

    case 0xC4EB: {
        fetch(m, 0xC4EB, 2);  m->y = nz(m, read8(m, kf_floor_005F));
        fetch(m, 0xC4ED, 3);  m->a = nz(m, read8(m, kf_hitThisFrame_04B5));
        fetch(m, 0xC4F0, 2);  if (m->p & Zero) return branch(m, 0xC4F2, kf_PlayDefeatSound_C4F8);
        return leave(m, 0xC4F2, Fallthrough);
    }

    case 0xC4F2: {
        fetch(m, 0xC4F2, 3);  m->a = nz(m, read8(m, indexed(m, kf_BossHitDmc_BDB0, m->y, false)));
        fetch(m, 0xC4F5, 3);  write8(m, kf_bossDmcSfx_048F, m->a);
        return leave(m, kf_PlayDefeatSound_C4F8, Fallthrough);
    }

    case kf_PlayDefeatSound_C4F8: {
        // @C4F8 Timeout and lethal damage both stop the clock, set the knockout flag and move Thomas down 8 px.
        fetch(m, 0xC4F8, 2);  m->a = nz(m, 0x08);
        fetch(m, 0xC4FA, 2);  write8(m, kf_dmcSfxQueue_00FD, m->a);
        fetch(m, 0xC4FC, 2);  m->a = shift_right(m, m->a, false);
        fetch(m, 0xC4FD, 2);  write8(m, kf_sq2SfxQueue_00FE, m->a);
        fetch(m, 0xC4FF, 2);  write8(m, 0x00BD, m->a);
        fetch(m, 0xC501, 2);  m->y = nz(m, 0x04);
        fetch(m, 0xC503, 2);  m->a = nz(m, 0x01);
        fetch(m, 0xC505, 2);  write8(m, 0x0086, m->a);
        fetch(m, 0xC507, 2);  m->a = nz(m, read8(m, kf_playerAction_0069));
        fetch(m, 0xC509, 2);  m->a = nz(m, m->a & 0x01);
        fetch(m, 0xC50B, 3);  write8(m, 0x04AE, m->a);
        fetch(m, 0xC50E, 2);  if (m->p & Zero) return branch(m, 0xC510, 0xC517);
        return leave(m, 0xC510, Fallthrough);
    }

    case 0xC510: {
        fetch(m, 0xC510, 2);  m->a = nz(m, m->y);
        fetch(m, 0xC511, 2);  m->a = nz(m, m->a ^ 0xFF);
        fetch(m, 0xC513, 2);  m->y = nz(m, m->a);
        fetch(m, 0xC514, 2);  m->y = nz(m, m->y + 1);
        fetch(m, 0xC515, 2);  { Word at = 0x00E5; Byte old = modify(m, at); write8(m, at, nz(m, old - 1)); }
        return leave(m, 0xC517, Fallthrough);
    }

    case 0xC517: {
        fetch(m, 0xC517, 2);  m->a = nz(m, m->y);
        fetch(m, 0xC518, 2);  m->p &= ~Carry;
        fetch(m, 0xC519, 2);  m->a = add_carry(m, read8(m, 0x00D4));
        fetch(m, 0xC51B, 2);  write8(m, 0x00D4, m->a);
        fetch(m, 0xC51D, 2);  if (!(m->p & Carry)) return branch(m, 0xC51F, 0xC521);
        return leave(m, 0xC51F, Fallthrough);
    }

    case 0xC51F: {
        fetch(m, 0xC51F, 2);  { Word at = 0x00E5; Byte old = modify(m, at); write8(m, at, nz(m, old + 1)); }
        return leave(m, 0xC521, Fallthrough);
    }

    case 0xC521: {
        fetch(m, 0xC521, 2);  m->a = nz(m, read8(m, 0x00B6));
        fetch(m, 0xC523, 2);  m->p &= ~Carry;
        fetch(m, 0xC524, 2);  m->a = add_carry(m, 0x08);
        fetch(m, 0xC526, 2);  write8(m, 0x00B6, m->a);
        fetch(m, 0xC528, 2);  m->a = nz(m, 0x00);
        fetch(m, 0xC52A, 2);  write8(m, kf_timerMode_006C, m->a);
        fetch(m, 0xC52C, 2);  m->a = nz(m, 0xFF);
        fetch(m, 0xC52E, 3);  write8(m, kf_playerHealth_04A6, m->a);
        fetch(m, 0xC531, 3);  write8(m, kf_playerFrameChanged_038F, m->a);
        fetch(m, 0xC534, 3);  write8(m, kf_playerKnockedOut_038D, m->a);
        fetch(m, 0xC537, 2);  m->a = nz(m, 0x1B);
        fetch(m, 0xC539, 2);  write8(m, kf_ppuJob_0052, m->a);
        fetch(m, 0xC53B, 2);  m->a = nz(m, read8(m, kf_ppuCtrlExtra_0063));
        fetch(m, 0xC53D, 2);  if (m->p & Zero) return branch(m, 0xC53F, kf_ClearHitDamage_C541);
        return leave(m, 0xC53F, Fallthrough);
    }

    case 0xC53F: {
        fetch(m, 0xC53F, 2);  { Word at = 0x00BD; Byte old = modify(m, at); write8(m, at, nz(m, old + 1)); }
        return leave(m, kf_ClearHitDamage_C541, Fallthrough);
    }

    case kf_ClearHitDamage_C541: {
        // @C541 Clear the shared damage byte even if the target already had negative health.
        fetch(m, 0xC541, 2);  m->a = nz(m, 0x00);
        fetch(m, 0xC543, 3);  write8(m, kf_hitDamage_037A, m->a);
        fetch(m, 0xC546, 2);  read8(m, 0x100 + m->sp); m->pc = pull_pc(m);
        read8(m, m->pc++); return SubReturn;
    }

    case kf_AwardPoints_C547: {
        // @C547 Skip player slot 6. For enemy defeats, add the chain offset to the attack tier before looking up points.
        fetch(m, 0xC547, 2);  m->a = nz(m, m->x);
        fetch(m, 0xC548, 2);  push(m, m->a);
        fetch(m, 0xC549, 2);  Byte rhs = 0x06; compare(m, m->x, rhs);
        fetch(m, 0xC54B, 2);  if (m->x == rhs) return branch(m, 0xC54D, 0xC5BC);
        return leave(m, 0xC54D, Fallthrough);
    }

    case 0xC54D: {
        fetch(m, 0xC54D, 3);  { Word at = kf_killCount_03B1; Byte old = modify(m, at); write8(m, at, nz(m, old + 1)); }
        fetch(m, 0xC550, 2);  m->a = nz(m, read8(m, zp_index(m, kf_objType_0087, m->x)));
        fetch(m, 0xC552, 2);  m->y = nz(m, m->a);
        fetch(m, 0xC553, 3);  m->a = nz(m, read8(m, indexed(m, kf_PointsRowLo_BCCB, m->y, false)));
        fetch(m, 0xC556, 2);  write8(m, 0x0000, m->a);
        fetch(m, 0xC558, 3);  m->a = nz(m, read8(m, indexed(m, kf_PointsRowHi_BCDD, m->y, false)));
        fetch(m, 0xC55B, 2);  write8(m, 0x0001, m->a);
        fetch(m, 0xC55D, 3);  m->a = nz(m, read8(m, kf_attackKind_0379));
        fetch(m, 0xC560, 2);  m->y = nz(m, m->a);
        fetch(m, 0xC561, 2);  m->a = nz(m, read8(m, indexed(m, pointer(m, 0x0000), m->y, false)));
        fetch(m, 0xC563, 2);  write8(m, 0x0004, m->a);
        fetch(m, 0xC565, 2);  m->p &= ~Carry;
        fetch(m, 0xC566, 3);  m->a = add_carry(m, read8(m, indexed(m, kf_objPointsStep_04D5, m->x, false)));
        fetch(m, 0xC569, 2);  m->y = nz(m, m->a);
        fetch(m, 0xC56A, 2);  m->a = nz(m, read8(m, zp_index(m, kf_objType_0087, m->x)));
        fetch(m, 0xC56C, 2);  if (!(m->p & Zero)) return branch(m, 0xC56E, 0xC585);
        return leave(m, 0xC56E, Fallthrough);
    }

    case 0xC56E: {
        // @C56E Only type 0 at count 12 resets $03B1. A jump kick then overrides the award with 5,000 points.
        fetch(m, 0xC56E, 3);  m->a = nz(m, read8(m, kf_killCount_03B1));
        fetch(m, 0xC571, 2);  Byte rhs = 0x0C; compare(m, m->a, rhs);
        fetch(m, 0xC573, 2);  if (m->a != rhs) return branch(m, 0xC575, 0xC585);
        return leave(m, 0xC575, Fallthrough);
    }

    case 0xC575: {
        fetch(m, 0xC575, 2);  m->a = nz(m, 0x00);
        fetch(m, 0xC577, 3);  write8(m, kf_killCount_03B1, m->a);
        fetch(m, 0xC57A, 3);  m->a = nz(m, read8(m, kf_attackKind_0379));
        fetch(m, 0xC57D, 2);  Byte rhs = 0x05; compare(m, m->a, rhs);
        fetch(m, 0xC57F, 2);  if (m->a != rhs) return branch(m, 0xC581, 0xC585);
        return leave(m, 0xC581, Fallthrough);
    }

    case 0xC581: {
        fetch(m, 0xC581, 2);  m->y = nz(m, 0x19);
        fetch(m, 0xC583, 2);  if (!(m->p & Zero)) return branch(m, 0xC585, 0xC59A);
        return leave(m, 0xC585, Fallthrough);
    }

    case 0xC585: {
        fetch(m, 0xC585, 2);  m->a = nz(m, read8(m, zp_index(m, kf_objType_0087, m->x)));
        fetch(m, 0xC587, 2);  Byte rhs = 0x0D; compare(m, m->a, rhs);
        fetch(m, 0xC589, 2);  if (m->a == rhs) return branch(m, 0xC58B, 0xC58F);
        return leave(m, 0xC58B, Fallthrough);
    }

    case 0xC58B: {
        fetch(m, 0xC58B, 2);  Byte rhs = 0x0F; compare(m, m->a, rhs);
        fetch(m, 0xC58D, 2);  if (m->a != rhs) return branch(m, 0xC58F, 0xC59A);
        return leave(m, 0xC58F, Fallthrough);
    }

    case 0xC58F: {
        fetch(m, 0xC58F, 2);  m->a = nz(m, read8(m, 0x001A));
        fetch(m, 0xC591, 2);  m->a = nz(m, m->a & 0x03);
        fetch(m, 0xC593, 2);  write8(m, 0x000F, m->a);
        fetch(m, 0xC595, 2);  m->a = nz(m, m->y);
        fetch(m, 0xC596, 2);  m->p &= ~Carry;
        fetch(m, 0xC597, 2);  m->a = add_carry(m, read8(m, 0x000F));
        fetch(m, 0xC599, 2);  m->y = nz(m, m->a);
        return leave(m, 0xC59A, Fallthrough);
    }

    case 0xC59A: {
        fetch(m, 0xC59A, 3);  m->a = nz(m, read8(m, indexed(m, kf_ScoreIndex_BD2B, m->y, false)));
        fetch(m, 0xC59D, 2);  write8(m, 0x0006, m->a);
        fetch(m, 0xC59F, 2);  m->y = nz(m, m->a);
        fetch(m, 0xC5A0, 3);  m->a = nz(m, read8(m, indexed(m, kf_ScoreEntries_BD45, m->y, false)));
        fetch(m, 0xC5A3, 2);  write8(m, 0x0005, m->a);
        fetch(m, 0xC5A5, 2);  m->a = nz(m, m->a & 0xF0);
        fetch(m, 0xC5A7, 2);  m->a = shift_right(m, m->a, false);
        fetch(m, 0xC5A8, 2);  m->a = shift_right(m, m->a, false);
        fetch(m, 0xC5A9, 2);  m->a = shift_right(m, m->a, false);
        fetch(m, 0xC5AA, 2);  m->a = shift_right(m, m->a, false);
        fetch(m, 0xC5AB, 2);  m->x = nz(m, m->a);
        // @C5AC Demo mode skips the score deposit but still sets the popup position and lifetime.
        fetch(m, 0xC5AC, 3);  m->a = nz(m, read8(m, kf_demoMode_0537));
        fetch(m, 0xC5AF, 2);  if (!(m->p & Zero)) return branch(m, 0xC5B1, 0xC5BC);
        return leave(m, 0xC5B1, Fallthrough);
    }

    case 0xC5B1: {
        fetch(m, 0xC5B1, 2);  m->a = nz(m, read8(m, 0x0005));
        fetch(m, 0xC5B3, 2);  m->a = nz(m, m->a & 0x0F);
        fetch(m, 0xC5B5, 2);  m->p &= ~Carry;
        fetch(m, 0xC5B6, 3);  m->a = add_carry(m, read8(m, indexed(m, 0x0521, m->x, false)));
        fetch(m, 0xC5B9, 3);  write8(m, indexed(m, 0x0521, m->x, true), m->a);
        return leave(m, 0xC5BC, Fallthrough);
    }

    case 0xC5BC: {
        fetch(m, 0xC5BC, 2);  read8(m, 0x100 + m->sp); m->a = nz(m, pull(m));
        fetch(m, 0xC5BD, 2);  m->x = nz(m, m->a);
        fetch(m, 0xC5BE, 2);  Byte rhs = 0x06; compare(m, m->x, rhs);
        fetch(m, 0xC5C0, 2);  if (m->x == rhs) return branch(m, 0xC5C2, 0xC5FC);
        return leave(m, 0xC5C2, Fallthrough);
    }

    case 0xC5C2: {
        fetch(m, 0xC5C2, 2);  m->a = nz(m, read8(m, zp_index(m, kf_objFacing_00C0, m->x)));
        fetch(m, 0xC5C4, 2);  m->a = nz(m, m->a & 0x01);
        fetch(m, 0xC5C6, 2);  m->y = nz(m, m->a);
        fetch(m, 0xC5C7, 2);  m->a = nz(m, read8(m, zp_index(m, kf_objX_008E, m->x)));
        fetch(m, 0xC5C9, 2);  m->p &= ~Carry;
        fetch(m, 0xC5CA, 3);  m->a = add_carry(m, read8(m, indexed(m, kf_PopupDX_BCA0, m->y, false)));
        fetch(m, 0xC5CD, 3);  write8(m, indexed(m, kf_popupX_04C7, m->x, true), m->a);
        fetch(m, 0xC5D0, 2);  m->a = nz(m, 0x04);
        fetch(m, 0xC5D2, 2);  write8(m, 0x0000, m->a);
        fetch(m, 0xC5D4, 2);  m->a = nz(m, read8(m, zp_index(m, kf_objType_0087, m->x)));
        fetch(m, 0xC5D6, 2);  Byte rhs = 0x01; compare(m, m->a, rhs);
        fetch(m, 0xC5D8, 2);  if (m->a != rhs) return branch(m, 0xC5DA, 0xC5E4);
        return leave(m, 0xC5DA, Fallthrough);
    }

    case 0xC5DA: {
        fetch(m, 0xC5DA, 2);  m->a = nz(m, read8(m, zp_index(m, kf_objY_00B0, m->x)));
        fetch(m, 0xC5DC, 2);  Byte rhs = 0x84; compare(m, m->a, rhs);
        fetch(m, 0xC5DE, 2);  if (m->a >= rhs) return branch(m, 0xC5E0, 0xC5E4);
        return leave(m, 0xC5E0, Fallthrough);
    }

    case 0xC5E0: {
        fetch(m, 0xC5E0, 2);  m->a = nz(m, 0x88);
        fetch(m, 0xC5E2, 2);  if (!(m->p & Zero)) return branch(m, 0xC5E4, 0xC5E9);
        return leave(m, 0xC5E4, Fallthrough);
    }

    case 0xC5E4: {
        fetch(m, 0xC5E4, 2);  m->a = nz(m, read8(m, zp_index(m, kf_objY_00B0, m->x)));
        fetch(m, 0xC5E6, 2);  m->p |= Carry;
        fetch(m, 0xC5E7, 2);  m->a = add_carry(m, (Byte)~read8(m, 0x0000));
        return leave(m, 0xC5E9, Fallthrough);
    }

    case 0xC5E9: {
        fetch(m, 0xC5E9, 3);  write8(m, indexed(m, kf_popupY_04CE, m->x, true), m->a);
        fetch(m, 0xC5EC, 2);  m->a = nz(m, read8(m, 0x0006));
        fetch(m, 0xC5EE, 3);  write8(m, indexed(m, kf_popupPoints_04C0, m->x, true), m->a);
        fetch(m, 0xC5F1, 2);  m->a = nz(m, 0x0B);
        fetch(m, 0xC5F3, 2);  Byte rhs = 0x05; compare(m, m->x, rhs);
        fetch(m, 0xC5F5, 2);  if (m->x != rhs) return branch(m, 0xC5F7, 0xC5F9);
        return leave(m, 0xC5F7, Fallthrough);
    }

    case 0xC5F7: {
        fetch(m, 0xC5F7, 2);  m->a = nz(m, 0x50);
        return leave(m, 0xC5F9, Fallthrough);
    }

    case 0xC5F9: {
        fetch(m, 0xC5F9, 3);  write8(m, indexed(m, kf_popupTimer_03A2, m->x, true), m->a);
        return leave(m, 0xC5FC, Fallthrough);
    }

    case 0xC5FC: {
        fetch(m, 0xC5FC, 2);  read8(m, 0x100 + m->sp); m->pc = pull_pc(m);
        read8(m, m->pc++); return SubReturn;
    }

    case kf_DrawScorePopups_C5FD: {
        // @C5FD Count down each active popup and draw its tiles 8 px apart, including the final tick.
        fetch(m, 0xC5FD, 2);  m->a = nz(m, 0x05);
        fetch(m, 0xC5FF, 2);  write8(m, 0x0000, m->a);
        return leave(m, 0xC601, Fallthrough);
    }

    case 0xC601: {
        fetch(m, 0xC601, 2);  m->x = nz(m, read8(m, 0x0000));
        fetch(m, 0xC603, 3);  m->a = nz(m, read8(m, indexed(m, kf_popupTimer_03A2, m->x, false)));
        fetch(m, 0xC606, 2);  if (m->p & Zero) return branch(m, 0xC608, 0xC651);
        return leave(m, 0xC608, Fallthrough);
    }

    case 0xC608: {
        fetch(m, 0xC608, 3);  { Word at = indexed(m, kf_popupTimer_03A2, m->x, true); Byte old = modify(m, at); write8(m, at, nz(m, old - 1)); }
        fetch(m, 0xC60B, 3);  m->a = nz(m, read8(m, indexed(m, kf_popupPoints_04C0, m->x, false)));
        fetch(m, 0xC60E, 2);  if (m->p & Negative) return branch(m, 0xC610, 0xC656);
        return leave(m, 0xC610, Fallthrough);
    }

    case 0xC610: {
        fetch(m, 0xC610, 2);  m->y = nz(m, m->a);
        fetch(m, 0xC611, 2);  m->y = nz(m, m->y + 1);
        fetch(m, 0xC612, 3);  m->a = nz(m, read8(m, indexed(m, kf_ScoreEntries_BD45, m->y, false)));
        fetch(m, 0xC615, 2);  write8(m, 0x0001, m->a);
        fetch(m, 0xC617, 2);  m->y = nz(m, m->y + 1);
        fetch(m, 0xC618, 2);  write8(m, 0x0002, m->y);
        fetch(m, 0xC61A, 3);  m->a = nz(m, read8(m, indexed(m, kf_popupX_04C7, m->x, false)));
        fetch(m, 0xC61D, 2);  write8(m, 0x0003, m->a);
        fetch(m, 0xC61F, 3);  m->a = nz(m, read8(m, indexed(m, kf_popupY_04CE, m->x, false)));
        fetch(m, 0xC622, 2);  write8(m, 0x0004, m->a);
        return leave(m, 0xC624, Fallthrough);
    }

    case 0xC624: {
        fetch(m, 0xC624, 2);  m->y = nz(m, read8(m, kf_sprLenB_004C));
        fetch(m, 0xC626, 2);  m->a = nz(m, read8(m, 0x0004));
        fetch(m, 0xC628, 3);  write8(m, indexed(m, kf_sprListB_06D0, m->y, true), m->a);
        fetch(m, 0xC62B, 2);  m->y = nz(m, m->y + 1);
        fetch(m, 0xC62C, 2);  m->x = nz(m, read8(m, 0x0002));
        fetch(m, 0xC62E, 3);  m->a = nz(m, read8(m, indexed(m, kf_ScoreEntries_BD45, m->x, false)));
        fetch(m, 0xC631, 3);  write8(m, indexed(m, kf_sprListB_06D0, m->y, true), m->a);
        fetch(m, 0xC634, 2);  m->y = nz(m, m->y + 1);
        fetch(m, 0xC635, 2);  m->x = nz(m, m->x + 1);
        fetch(m, 0xC636, 2);  write8(m, 0x0002, m->x);
        fetch(m, 0xC638, 2);  m->a = nz(m, 0x00);
        fetch(m, 0xC63A, 3);  write8(m, indexed(m, kf_sprListB_06D0, m->y, true), m->a);
        fetch(m, 0xC63D, 2);  m->y = nz(m, m->y + 1);
        fetch(m, 0xC63E, 2);  m->a = nz(m, read8(m, 0x0003));
        fetch(m, 0xC640, 3);  write8(m, indexed(m, kf_sprListB_06D0, m->y, true), m->a);
        fetch(m, 0xC643, 2);  m->p &= ~Carry;
        fetch(m, 0xC644, 2);  m->a = add_carry(m, 0x08);
        fetch(m, 0xC646, 2);  write8(m, 0x0003, m->a);
        fetch(m, 0xC648, 2);  m->y = nz(m, m->y + 1);
        fetch(m, 0xC649, 2);  write8(m, kf_sprLenB_004C, m->y);
        fetch(m, 0xC64B, 2);  { Word at = 0x0001; Byte old = modify(m, at); write8(m, at, nz(m, old - 1)); }
        fetch(m, 0xC64D, 2);  if (!(m->p & Zero)) return branch(m, 0xC64F, 0xC624);
        return leave(m, 0xC64F, Fallthrough);
    }

    case 0xC64F: {
        fetch(m, 0xC64F, 2);  if (m->p & Zero) return branch(m, 0xC651, 0xC656);
        return leave(m, 0xC651, Fallthrough);
    }

    case 0xC651: {
        fetch(m, 0xC651, 2);  m->a = nz(m, 0xFF);
        fetch(m, 0xC653, 3);  write8(m, indexed(m, kf_popupPoints_04C0, m->x, true), m->a);
        return leave(m, 0xC656, Fallthrough);
    }

    case 0xC656: {
        fetch(m, 0xC656, 2);  { Word at = 0x0000; Byte old = modify(m, at); write8(m, at, nz(m, old - 1)); }
        fetch(m, 0xC658, 2);  if (!(m->p & Negative)) return branch(m, 0xC65A, 0xC601);
        return leave(m, 0xC65A, Fallthrough);
    }

    case 0xC65A: {
        fetch(m, 0xC65A, 2);  read8(m, 0x100 + m->sp); m->pc = pull_pc(m);
        read8(m, m->pc++); return SubReturn;
    }

    case kf_PlayerAttackBox_C65B: {
        // @C65B Jumping takes priority over crouching when choosing the strike box. Facing mirrors its horizontal reach.
        fetch(m, 0xC65B, 2);  write8(m, 0x000B, m->x);
        fetch(m, 0xC65D, 2);  m->x = nz(m, read8(m, 0x000A));
        fetch(m, 0xC65F, 2);  m->y = nz(m, 0x00);
        fetch(m, 0xC661, 2);  m->a = nz(m, read8(m, kf_playerAction_0069));
        fetch(m, 0xC663, 2);  m->a = nz(m, m->a & 0x02);
        fetch(m, 0xC665, 2);  if (m->p & Zero) return branch(m, 0xC667, 0xC669);
        return leave(m, 0xC667, Fallthrough);
    }

    case 0xC667: {
        fetch(m, 0xC667, 2);  m->y = nz(m, 0x02);
        return leave(m, 0xC669, Fallthrough);
    }

    case 0xC669: {
        fetch(m, 0xC669, 2);  m->a = nz(m, read8(m, kf_playerAction_0069));
        fetch(m, 0xC66B, 2);  m->a = nz(m, m->a & 0x04);
        fetch(m, 0xC66D, 2);  if (m->p & Zero) return branch(m, 0xC66F, 0xC671);
        return leave(m, 0xC66F, Fallthrough);
    }

    case 0xC66F: {
        fetch(m, 0xC66F, 2);  m->y = nz(m, 0x04);
        return leave(m, 0xC671, Fallthrough);
    }

    case 0xC671: {
        fetch(m, 0xC671, 2);  m->a = nz(m, read8(m, kf_playerAction_0069));
        fetch(m, 0xC673, 2);  m->a = nz(m, m->a & 0x10);
        fetch(m, 0xC675, 2);  if (m->p & Zero) return branch(m, 0xC677, 0xC678);
        return leave(m, 0xC677, Fallthrough);
    }

    case 0xC677: {
        fetch(m, 0xC677, 2);  m->y = nz(m, m->y + 1);
        return leave(m, 0xC678, Fallthrough);
    }

    case 0xC678: {
        fetch(m, 0xC678, 3);  write8(m, kf_attackKind_0379, m->y);
        fetch(m, 0xC67B, 3);  m->a = nz(m, read8(m, indexed(m, kf_AttackBoxTop_BC0C, m->y, false)));
        fetch(m, 0xC67E, 2);  write8(m, zp_index(m, 0x0001, m->x), m->a);
        fetch(m, 0xC680, 3);  m->a = nz(m, read8(m, indexed(m, kf_AttackBoxBottom_BC12, m->y, false)));
        fetch(m, 0xC683, 2);  write8(m, zp_index(m, 0x0003, m->x), m->a);
        fetch(m, 0xC685, 3);  m->a = nz(m, read8(m, indexed(m, kf_AttackBoxReach_BC18, m->y, false)));
        fetch(m, 0xC688, 2);  write8(m, 0x000A, m->a);
        fetch(m, 0xC68A, 2);  m->a = nz(m, read8(m, kf_playerAction_0069));
        fetch(m, 0xC68C, 2);  m->a = shift_right(m, m->a, false);
        fetch(m, 0xC68D, 2);  if (m->p & Carry) return branch(m, 0xC68F, 0xC6A0);
        return leave(m, 0xC68F, Fallthrough);
    }

    case 0xC68F: {
        fetch(m, 0xC68F, 2);  m->a = nz(m, read8(m, 0x000A));
        fetch(m, 0xC691, 2);  m->a = nz(m, m->a ^ 0xFF);
        fetch(m, 0xC693, 2);  write8(m, 0x000A, m->a);
        fetch(m, 0xC695, 2);  { Word at = 0x000A; Byte old = modify(m, at); write8(m, at, nz(m, old + 1)); }
        fetch(m, 0xC697, 2);  m->a = nz(m, read8(m, 0x0094));
        fetch(m, 0xC699, 2);  m->p &= ~Carry;
        fetch(m, 0xC69A, 2);  m->a = add_carry(m, read8(m, 0x000A));
        fetch(m, 0xC69C, 2);  write8(m, zp_index(m, 0x0002, m->x), m->a);
        fetch(m, 0xC69E, 2);  if (!(m->p & Zero)) return branch(m, 0xC6A0, 0xC6A7);
        return leave(m, 0xC6A0, Fallthrough);
    }

    case 0xC6A0: {
        fetch(m, 0xC6A0, 2);  m->a = nz(m, read8(m, 0x0094));
        fetch(m, 0xC6A2, 2);  m->p &= ~Carry;
        fetch(m, 0xC6A3, 2);  m->a = add_carry(m, read8(m, 0x000A));
        fetch(m, 0xC6A5, 2);  write8(m, zp_index(m, 0x0000, m->x), m->a);
        return leave(m, 0xC6A7, Fallthrough);
    }

    case 0xC6A7: {
        fetch(m, 0xC6A7, 2);  m->a = nz(m, read8(m, kf_playerAction_0069));
        fetch(m, 0xC6A9, 2);  m->a = shift_right(m, m->a, false);
        fetch(m, 0xC6AA, 2);  if (m->p & Carry) return branch(m, 0xC6AC, 0xC6BA);
        return leave(m, 0xC6AC, Fallthrough);
    }

    case 0xC6AC: {
        fetch(m, 0xC6AC, 2);  m->a = nz(m, read8(m, 0x0094));
        fetch(m, 0xC6AE, 2);  Byte rhs = 0x1A; compare(m, m->a, rhs);
        fetch(m, 0xC6B0, 2);  if (m->a >= rhs) return branch(m, 0xC6B2, 0xC6C0);
        return leave(m, 0xC6B2, Fallthrough);
    }

    case 0xC6B2: {
        fetch(m, 0xC6B2, 2);  m->a = nz(m, 0x00);
        fetch(m, 0xC6B4, 2);  write8(m, zp_index(m, 0x0001, m->x), m->a);
        fetch(m, 0xC6B6, 2);  write8(m, zp_index(m, 0x0003, m->x), m->a);
        fetch(m, 0xC6B8, 2);  if (m->p & Zero) return branch(m, 0xC6BA, 0xC6FB);
        return leave(m, 0xC6BA, Fallthrough);
    }

    case 0xC6BA: {
        fetch(m, 0xC6BA, 2);  m->a = nz(m, read8(m, 0x0094));
        fetch(m, 0xC6BC, 2);  Byte rhs = 0xE6; compare(m, m->a, rhs);
        fetch(m, 0xC6BE, 2);  if (m->a >= rhs) return branch(m, 0xC6C0, 0xC6B2);
        return leave(m, 0xC6C0, Fallthrough);
    }

    case 0xC6C0: {
        fetch(m, 0xC6C0, 3);  m->a = nz(m, read8(m, indexed(m, kf_AttackBoxWidth_BC1E, m->y, false)));
        fetch(m, 0xC6C3, 2);  write8(m, 0x000A, m->a);
        fetch(m, 0xC6C5, 2);  m->a = nz(m, read8(m, kf_playerAction_0069));
        fetch(m, 0xC6C7, 2);  m->a = shift_right(m, m->a, false);
        fetch(m, 0xC6C8, 2);  if (m->p & Carry) return branch(m, 0xC6CA, 0xC6DB);
        return leave(m, 0xC6CA, Fallthrough);
    }

    case 0xC6CA: {
        fetch(m, 0xC6CA, 2);  m->a = nz(m, read8(m, 0x000A));
        fetch(m, 0xC6CC, 2);  m->a = nz(m, m->a ^ 0xFF);
        fetch(m, 0xC6CE, 2);  write8(m, 0x000A, m->a);
        fetch(m, 0xC6D0, 2);  { Word at = 0x000A; Byte old = modify(m, at); write8(m, at, nz(m, old + 1)); }
        fetch(m, 0xC6D2, 2);  m->a = nz(m, read8(m, zp_index(m, 0x0002, m->x)));
        fetch(m, 0xC6D4, 2);  m->p &= ~Carry;
        fetch(m, 0xC6D5, 2);  m->a = add_carry(m, read8(m, 0x000A));
        fetch(m, 0xC6D7, 2);  write8(m, zp_index(m, 0x0000, m->x), m->a);
        fetch(m, 0xC6D9, 2);  if (!(m->p & Zero)) return branch(m, 0xC6DB, 0xC6E2);
        return leave(m, 0xC6DB, Fallthrough);
    }

    case 0xC6DB: {
        fetch(m, 0xC6DB, 2);  m->a = nz(m, read8(m, zp_index(m, 0x0000, m->x)));
        fetch(m, 0xC6DD, 2);  m->p &= ~Carry;
        fetch(m, 0xC6DE, 2);  m->a = add_carry(m, read8(m, 0x000A));
        fetch(m, 0xC6E0, 2);  write8(m, zp_index(m, 0x0002, m->x), m->a);
        return leave(m, 0xC6E2, Fallthrough);
    }

    case 0xC6E2: {
        fetch(m, 0xC6E2, 2);  m->a = nz(m, read8(m, kf_playerAction_0069));
        fetch(m, 0xC6E4, 2);  m->a = shift_right(m, m->a, false);
        fetch(m, 0xC6E5, 2);  if (m->p & Carry) return branch(m, 0xC6E7, 0xC6F5);
        return leave(m, 0xC6E7, Fallthrough);
    }

    case 0xC6E7: {
        fetch(m, 0xC6E7, 2);  m->a = nz(m, read8(m, 0x0094));
        fetch(m, 0xC6E9, 2);  Byte rhs = 0x1A; compare(m, m->a, rhs);
        fetch(m, 0xC6EB, 2);  if (m->a >= rhs) return branch(m, 0xC6ED, 0xC6FB);
        return leave(m, 0xC6ED, Fallthrough);
    }

    case 0xC6ED: {
        fetch(m, 0xC6ED, 2);  m->a = nz(m, 0x00);
        fetch(m, 0xC6EF, 2);  write8(m, zp_index(m, 0x0001, m->x), m->a);
        fetch(m, 0xC6F1, 2);  write8(m, zp_index(m, 0x0003, m->x), m->a);
        fetch(m, 0xC6F3, 2);  if (m->p & Zero) return branch(m, 0xC6F5, 0xC6FB);
        return leave(m, 0xC6F5, Fallthrough);
    }

    case 0xC6F5: {
        fetch(m, 0xC6F5, 2);  m->a = nz(m, read8(m, 0x0094));
        fetch(m, 0xC6F7, 2);  Byte rhs = 0xE6; compare(m, m->a, rhs);
        fetch(m, 0xC6F9, 2);  if (m->a >= rhs) return branch(m, 0xC6FB, 0xC6ED);
        return leave(m, 0xC6FB, Fallthrough);
    }

    case 0xC6FB: {
        fetch(m, 0xC6FB, 2);  m->x = nz(m, read8(m, 0x000B));
        return leave(m, kf_PlayerAttackBoxDone_C6FD, Fallthrough);
    }

    case kf_PlayerAttackBoxDone_C6FD: {
        // @C6FD The strike box restores X before this exit. The clock also exits here when no tick is due.
        fetch(m, 0xC6FD, 2);  read8(m, 0x100 + m->sp); m->pc = pull_pc(m);
        read8(m, m->pc++); return SubReturn;
    }

    case kf_TickFloorTimer_C6FE: {
        // @C6FE While the clock runs, add 16 fractional units per update and spend 52 units per timer tick.
        fetch(m, 0xC6FE, 2);  m->a = nz(m, read8(m, kf_timerMode_006C));
        fetch(m, 0xC700, 2);  if (m->p & Zero) return branch(m, 0xC702, kf_PlayerAttackBoxDone_C6FD);
        return leave(m, 0xC702, Fallthrough);
    }

    case 0xC702: {
        fetch(m, 0xC702, 3);  m->a = nz(m, read8(m, kf_timerFrac_03AB));
        fetch(m, 0xC705, 2);  m->p &= ~Carry;
        fetch(m, 0xC706, 2);  m->a = add_carry(m, 0x10);
        fetch(m, 0xC708, 3);  write8(m, kf_timerFrac_03AB, m->a);
        fetch(m, 0xC70B, 2);  Byte rhs = 0x34; compare(m, m->a, rhs);
        fetch(m, 0xC70D, 2);  if (m->a < rhs) return branch(m, 0xC70F, kf_PlayerAttackBoxDone_C6FD);
        return leave(m, 0xC70F, Fallthrough);
    }

    case 0xC70F: {
        fetch(m, 0xC70F, 2);  m->p |= Carry;
        fetch(m, 0xC710, 2);  m->a = add_carry(m, (Byte)~0x34);
        fetch(m, 0xC712, 3);  write8(m, kf_timerFrac_03AB, m->a);
        return leave(m, kf_DecFloorTime_C715, Fallthrough);
    }

    case kf_DecFloorTime_C715: {
        // @C715 Borrow through four decimal digits. A tick below zero ends the bonus or knocks Thomas out during play.
        fetch(m, 0xC715, 3);  { Word at = 0x0393; Byte old = modify(m, at); write8(m, at, nz(m, old - 1)); }
        fetch(m, 0xC718, 2);  if (!(m->p & Negative)) return branch(m, 0xC71A, kf_PlayerAttackBoxDone_C6FD);
        return leave(m, 0xC71A, Fallthrough);
    }

    case 0xC71A: {
        fetch(m, 0xC71A, 3);  { Word at = 0x0392; Byte old = modify(m, at); write8(m, at, nz(m, old - 1)); }
        fetch(m, 0xC71D, 2);  if (m->p & Negative) return branch(m, 0xC71F, 0xC725);
        return leave(m, 0xC71F, Fallthrough);
    }

    case 0xC71F: {
        fetch(m, 0xC71F, 2);  m->a = nz(m, 0x09);
        fetch(m, 0xC721, 3);  write8(m, 0x0393, m->a);
        fetch(m, 0xC724, 2);  read8(m, 0x100 + m->sp); m->pc = pull_pc(m);
        read8(m, m->pc++); return SubReturn;
    }

    case 0xC725: {
        fetch(m, 0xC725, 3);  { Word at = 0x0391; Byte old = modify(m, at); write8(m, at, nz(m, old - 1)); }
        fetch(m, 0xC728, 2);  if (m->p & Negative) return branch(m, 0xC72A, 0xC74A);
        return leave(m, 0xC72A, Fallthrough);
    }

    case 0xC72A: {
        fetch(m, 0xC72A, 3);  m->a = nz(m, read8(m, kf_floorTime_0390));
        fetch(m, 0xC72D, 2);  if (!(m->p & Zero)) return branch(m, 0xC72F, 0xC743);
        return leave(m, 0xC72F, Fallthrough);
    }

    case 0xC72F: {
        fetch(m, 0xC72F, 2);  m->a = nz(m, read8(m, kf_timerMode_006C));
        fetch(m, 0xC731, 2);  Byte rhs = 0x02; compare(m, m->a, rhs);
        fetch(m, 0xC733, 2);  if (m->a == rhs) return branch(m, 0xC735, 0xC743);
        return leave(m, 0xC735, Fallthrough);
    }

    case 0xC735: {
        fetch(m, 0xC735, 3);  m->a = nz(m, read8(m, 0x0391));
        fetch(m, 0xC738, 2);  Byte rhs = 0x03; compare(m, m->a, rhs);
        fetch(m, 0xC73A, 2);  if (m->a != rhs) return branch(m, 0xC73C, 0xC743);
        return leave(m, 0xC73C, Fallthrough);
    }

    case 0xC73C: {
        fetch(m, 0xC73C, 2);  m->a = nz(m, 0x02);
        fetch(m, 0xC73E, 2);  write8(m, kf_musicQueue_00FB, m->a);
        fetch(m, 0xC740, 3);  write8(m, kf_hurryOn_048E, m->a);
        return leave(m, 0xC743, Fallthrough);
    }

    case 0xC743: {
        fetch(m, 0xC743, 2);  m->a = nz(m, 0x0A);
        fetch(m, 0xC745, 3);  write8(m, 0x0392, m->a);
        fetch(m, 0xC748, 2);  if (!(m->p & Zero)) return branch(m, 0xC74A, 0xC71A);
        return leave(m, 0xC74A, Fallthrough);
    }

    case 0xC74A: {
        fetch(m, 0xC74A, 3);  { Word at = kf_floorTime_0390; Byte old = modify(m, at); write8(m, at, nz(m, old - 1)); }
        fetch(m, 0xC74D, 2);  if (m->p & Negative) return branch(m, 0xC74F, 0xC756);
        return leave(m, 0xC74F, Fallthrough);
    }

    case 0xC74F: {
        fetch(m, 0xC74F, 2);  m->a = nz(m, 0x0A);
        fetch(m, 0xC751, 3);  write8(m, 0x0391, m->a);
        fetch(m, 0xC754, 2);  if (!(m->p & Zero)) return branch(m, 0xC756, 0xC725);
        return leave(m, 0xC756, Fallthrough);
    }

    case 0xC756: {
        fetch(m, 0xC756, 2);  m->a = nz(m, 0x02);
        fetch(m, 0xC758, 3);  write8(m, kf_timeOver_0368, m->a);
        fetch(m, 0xC75B, 2);  m->x = nz(m, 0x03);
        fetch(m, 0xC75D, 2);  m->a = nz(m, 0x00);
        return leave(m, 0xC75F, Fallthrough);
    }

    case 0xC75F: {
        fetch(m, 0xC75F, 3);  write8(m, indexed(m, kf_floorTime_0390, m->x, true), m->a);
        fetch(m, 0xC762, 2);  m->x = nz(m, m->x - 1);
        fetch(m, 0xC763, 2);  if (!(m->p & Negative)) return branch(m, 0xC765, 0xC75F);
        return leave(m, 0xC765, Fallthrough);
    }

    case 0xC765: {
        fetch(m, 0xC765, 2);  m->a = nz(m, read8(m, kf_timerMode_006C));
        fetch(m, 0xC767, 2);  Byte rhs = 0x02; compare(m, m->a, rhs);
        fetch(m, 0xC769, 2);  if (m->a == rhs) return branch(m, 0xC76B, kf_PlayerAttackBoxDone_C6FD);
        return leave(m, 0xC76B, Fallthrough);
    }

    case 0xC76B: {
        fetch(m, 0xC76B, 2);  m->a = nz(m, 0x00);
        fetch(m, 0xC76D, 2);  write8(m, kf_playerWalk_0067, m->a);
        fetch(m, 0xC76F, 3);  return leave(m, kf_PlayDefeatSound_C4F8, Jump);
    }

    case kf_PutFloorTime_C772: {
        // @C772 Queue all four timer digits at $20DA, including leading zeros.
        fetch(m, 0xC772, 3);  m->y = nz(m, read8(m, kf_ppuBufLen_0300));
        fetch(m, 0xC775, 2);  m->a = nz(m, 0x20);
        fetch(m, 0xC777, 3);  write8(m, indexed(m, kf_ppuBuffer_0301, m->y, true), m->a);
        fetch(m, 0xC77A, 2);  m->y = nz(m, m->y + 1);
        fetch(m, 0xC77B, 2);  m->a = nz(m, 0xDA);
        fetch(m, 0xC77D, 3);  write8(m, indexed(m, kf_ppuBuffer_0301, m->y, true), m->a);
        fetch(m, 0xC780, 2);  m->y = nz(m, m->y + 1);
        fetch(m, 0xC781, 2);  m->a = nz(m, 0x04);
        fetch(m, 0xC783, 3);  write8(m, indexed(m, kf_ppuBuffer_0301, m->y, true), m->a);
        fetch(m, 0xC786, 2);  m->y = nz(m, m->y + 1);
        fetch(m, 0xC787, 2);  m->x = nz(m, 0x00);
        return leave(m, 0xC789, Fallthrough);
    }

    case 0xC789: {
        fetch(m, 0xC789, 3);  m->a = nz(m, read8(m, indexed(m, kf_floorTime_0390, m->x, false)));
        fetch(m, 0xC78C, 3);  write8(m, indexed(m, kf_ppuBuffer_0301, m->y, true), m->a);
        fetch(m, 0xC78F, 2);  m->y = nz(m, m->y + 1);
        fetch(m, 0xC790, 2);  m->x = nz(m, m->x + 1);
        fetch(m, 0xC791, 2);  Byte rhs = 0x04; compare(m, m->x, rhs);
        fetch(m, 0xC793, 2);  if (m->x < rhs) return branch(m, 0xC795, 0xC789);
        return leave(m, 0xC795, Fallthrough);
    }

    case 0xC795: {
        fetch(m, 0xC795, 2);  m->a = nz(m, 0x00);
        fetch(m, 0xC797, 3);  write8(m, indexed(m, kf_ppuBuffer_0301, m->y, true), m->a);
        fetch(m, 0xC79A, 3);  write8(m, kf_ppuBufLen_0300, m->y);
        fetch(m, 0xC79D, 2);  read8(m, 0x100 + m->sp); m->pc = pull_pc(m);
        read8(m, m->pc++); return SubReturn;
    }

    case kf_ApplyObjectFall_C79E: {
        // @C79E Use the current fall step to select a vertical offset without advancing the step here.
        fetch(m, 0xC79E, 3);  m->a = nz(m, read8(m, indexed(m, kf_objFallStep_0486, m->x, false)));
        fetch(m, 0xC7A1, 2);  m->y = nz(m, m->a);
        fetch(m, 0xC7A2, 3);  m->a = nz(m, read8(m, indexed(m, kf_FallSteps_BCAA, m->y, false)));
        return leave(m, kf_AddObjY_C7A5, Fallthrough);
    }

    case kf_AddObjY_C7A5: {
        // @C7A5 Add the offset in A to the slot Y coordinate with byte wrap and no incoming carry.
        fetch(m, 0xC7A5, 2);  m->p &= ~Carry;
        fetch(m, 0xC7A6, 2);  m->a = add_carry(m, read8(m, zp_index(m, kf_objY_00B0, m->x)));
        fetch(m, 0xC7A8, 2);  write8(m, zp_index(m, kf_objY_00B0, m->x), m->a);
        return leave(m, kf_AddObjYDone_C7AA, Fallthrough);
    }

    case kf_AddObjYDone_C7AA: {
        // @C7AA The vertical move leaves the new Y in A. An expired clock also exits here before the bars update.
        fetch(m, 0xC7AA, 2);  read8(m, 0x100 + m->sp); m->pc = pull_pc(m);
        read8(m, m->pc++); return SubReturn;
    }

    case kf_UpdateHud_C7AB: {
        // @C7AB When the heal timer expires during play, a boss with 0 HP to 47 HP gains 1 HP and waits 13 slow ticks.
        fetch(m, 0xC7AB, 3);  m->a = nz(m, read8(m, kf_timeOver_0368));
        fetch(m, 0xC7AE, 2);  if (!(m->p & Zero)) return branch(m, 0xC7B0, kf_AddObjYDone_C7AA);
        return leave(m, 0xC7B0, Fallthrough);
    }

    case 0xC7B0: {
        fetch(m, 0xC7B0, 3);  m->a = nz(m, read8(m, kf_paused_0366));
        fetch(m, 0xC7B3, 3);  m->a = nz(m, m->a | read8(m, kf_pauseDelay_0367));
        fetch(m, 0xC7B6, 2);  if (!(m->p & Zero)) return branch(m, 0xC7B8, 0xC7CC);
        return leave(m, 0xC7B8, Fallthrough);
    }

    case 0xC7B8: {
        fetch(m, 0xC7B8, 3);  m->a = nz(m, read8(m, kf_bossHealth_04A5));
        fetch(m, 0xC7BB, 2);  if (m->p & Negative) return branch(m, 0xC7BD, 0xC7CC);
        return leave(m, 0xC7BD, Fallthrough);
    }

    case 0xC7BD: {
        fetch(m, 0xC7BD, 2);  Byte rhs = 0x30; compare(m, m->a, rhs);
        fetch(m, 0xC7BF, 2);  if (m->a >= rhs) return branch(m, 0xC7C1, 0xC7CC);
        return leave(m, 0xC7C1, Fallthrough);
    }

    case 0xC7C1: {
        fetch(m, 0xC7C1, 2);  m->a = nz(m, read8(m, kf_bossHealTimer_003E));
        fetch(m, 0xC7C3, 2);  if (!(m->p & Zero)) return branch(m, 0xC7C5, 0xC7CC);
        return leave(m, 0xC7C5, Fallthrough);
    }

    case 0xC7C5: {
        fetch(m, 0xC7C5, 2);  m->a = nz(m, 0x0D);
        fetch(m, 0xC7C7, 2);  write8(m, kf_bossHealTimer_003E, m->a);
        fetch(m, 0xC7C9, 3);  { Word at = kf_bossHealth_04A5; Byte old = modify(m, at); write8(m, at, nz(m, old + 1)); }
        return leave(m, 0xC7CC, Fallthrough);
    }

    case 0xC7CC: {
        fetch(m, 0xC7CC, 3);  m->y = nz(m, read8(m, kf_ppuBufLen_0300));
        fetch(m, 0xC7CF, 2);  m->x = nz(m, 0x05);
        return leave(m, 0xC7D1, Fallthrough);
    }

    case 0xC7D1: {
        fetch(m, 0xC7D1, 2);  m->a = nz(m, 0xFC);
        fetch(m, 0xC7D3, 3);  write8(m, indexed(m, 0x0304, m->y, true), m->a);
        fetch(m, 0xC7D6, 3);  write8(m, indexed(m, 0x030D, m->y, true), m->a);
        fetch(m, 0xC7D9, 2);  m->y = nz(m, m->y + 1);
        fetch(m, 0xC7DA, 2);  m->x = nz(m, m->x - 1);
        fetch(m, 0xC7DB, 2);  if (!(m->p & Negative)) return branch(m, 0xC7DD, 0xC7D1);
        return leave(m, 0xC7DD, Fallthrough);
    }

    case 0xC7DD: {
        fetch(m, 0xC7DD, 3);  m->y = nz(m, read8(m, kf_ppuBufLen_0300));
        fetch(m, 0xC7E0, 2);  m->a = nz(m, 0x20);
        fetch(m, 0xC7E2, 3);  write8(m, indexed(m, kf_ppuBuffer_0301, m->y, true), m->a);
        fetch(m, 0xC7E5, 3);  write8(m, indexed(m, 0x030A, m->y, true), m->a);
        fetch(m, 0xC7E8, 2);  m->a = nz(m, 0xA8);
        fetch(m, 0xC7EA, 3);  write8(m, indexed(m, 0x0302, m->y, true), m->a);
        fetch(m, 0xC7ED, 2);  m->a = nz(m, 0xE8);
        fetch(m, 0xC7EF, 3);  write8(m, indexed(m, 0x030B, m->y, true), m->a);
        fetch(m, 0xC7F2, 2);  m->a = nz(m, 0x06);
        fetch(m, 0xC7F4, 3);  write8(m, indexed(m, 0x0303, m->y, true), m->a);
        fetch(m, 0xC7F7, 3);  write8(m, indexed(m, 0x030C, m->y, true), m->a);
        fetch(m, 0xC7FA, 2);  m->a = nz(m, 0x17);
        fetch(m, 0xC7FC, 2);  write8(m, 0x0003, m->a);
        fetch(m, 0xC7FE, 2);  m->a = nz(m, 0x04);
        fetch(m, 0xC800, 2);  write8(m, 0x0004, m->a);
        fetch(m, 0xC802, 2);  m->x = nz(m, 0x01);
        return leave(m, 0xC804, Fallthrough);
    }

    case 0xC804: {
        fetch(m, 0xC804, 2);  m->a = nz(m, 0x38);
        fetch(m, 0xC806, 2);  write8(m, 0x0002, m->a);
        fetch(m, 0xC808, 2);  m->a = nz(m, 0x00);
        fetch(m, 0xC80A, 2);  write8(m, 0x0001, m->a);
        fetch(m, 0xC80C, 3);  m->a = nz(m, read8(m, indexed(m, kf_bossHealth_04A5, m->x, false)));
        fetch(m, 0xC80F, 2);  if (m->p & Zero) return branch(m, 0xC811, 0xC834);
        return leave(m, 0xC811, Fallthrough);
    }

    case 0xC811: {
        fetch(m, 0xC811, 2);  if (m->p & Negative) return branch(m, 0xC813, 0xC841);
        return leave(m, 0xC813, Fallthrough);
    }

    case 0xC813: {
        fetch(m, 0xC813, 2);  m->a = shift_right(m, m->a, false);
        fetch(m, 0xC814, 2);  m->a = shift_right(m, m->a, false);
        fetch(m, 0xC815, 2);  m->a = shift_right(m, m->a, false);
        fetch(m, 0xC816, 2);  write8(m, 0x0000, m->a);
        fetch(m, 0xC818, 3);  m->a = nz(m, read8(m, indexed(m, kf_bossHealth_04A5, m->x, false)));
        fetch(m, 0xC81B, 2);  m->a = nz(m, m->a & 0x07);
        fetch(m, 0xC81D, 2);  write8(m, 0x0001, m->a);
        return leave(m, 0xC81F, Fallthrough);
    }

    case 0xC81F: {
        fetch(m, 0xC81F, 2);  m->a = nz(m, read8(m, 0x0000));
        fetch(m, 0xC821, 2);  if (m->p & Zero) return branch(m, 0xC823, 0xC841);
        return leave(m, 0xC823, Fallthrough);
    }

    case 0xC823: {
        fetch(m, 0xC823, 2);  m->a = nz(m, 0xFD);
        fetch(m, 0xC825, 3);  write8(m, indexed(m, 0x0304, m->y, true), m->a);
        fetch(m, 0xC828, 2);  m->y = nz(m, m->y + 1);
        fetch(m, 0xC829, 2);  m->a = nz(m, 0x08);
        fetch(m, 0xC82B, 2);  m->p &= ~Carry;
        fetch(m, 0xC82C, 2);  m->a = add_carry(m, read8(m, 0x0002));
        fetch(m, 0xC82E, 2);  write8(m, 0x0002, m->a);
        fetch(m, 0xC830, 2);  { Word at = 0x0000; Byte old = modify(m, at); write8(m, at, nz(m, old - 1)); }
        fetch(m, 0xC832, 2);  if (!(m->p & Zero)) return branch(m, 0xC834, 0xC81F);
        return leave(m, 0xC834, Fallthrough);
    }

    case 0xC834: {
        fetch(m, 0xC834, 3);  m->a = nz(m, read8(m, kf_playerLost_0388));
        fetch(m, 0xC837, 2);  if (!(m->p & Zero)) return branch(m, 0xC839, 0xC841);
        return leave(m, 0xC839, Fallthrough);
    }

    case 0xC839: {
        fetch(m, 0xC839, 2);  m->a = nz(m, read8(m, kf_timerMode_006C));
        fetch(m, 0xC83B, 2);  Byte rhs = 0x02; compare(m, m->a, rhs);
        fetch(m, 0xC83D, 2);  if (m->a == rhs) return branch(m, 0xC83F, 0xC841);
        return leave(m, 0xC83F, Fallthrough);
    }

    case 0xC83F: {
        fetch(m, 0xC83F, 2);  { Word at = 0x0002; Byte old = modify(m, at); write8(m, at, nz(m, old + 1)); }
        return leave(m, 0xC841, Fallthrough);
    }

    case 0xC841: {
        fetch(m, 0xC841, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0xC843); read8(m, 0xC843);
        return leave(m, kf_PutBarEndSprite_C85E, Call); /* resumes at 0xC844 unless redirected */
    }

    case 0xC844: {
        fetch(m, 0xC844, 3);  m->a = nz(m, read8(m, kf_ppuBufLen_0300));
        fetch(m, 0xC847, 2);  m->p &= ~Carry;
        fetch(m, 0xC848, 2);  m->a = add_carry(m, 0x09);
        fetch(m, 0xC84A, 2);  m->y = nz(m, m->a);
        fetch(m, 0xC84B, 2);  m->x = nz(m, m->x - 1);
        fetch(m, 0xC84C, 2);  if (!(m->p & Negative)) return branch(m, 0xC84E, 0xC804);
        return leave(m, 0xC84E, Fallthrough);
    }

    case 0xC84E: {
        fetch(m, 0xC84E, 3);  m->a = nz(m, read8(m, kf_ppuBufLen_0300));
        fetch(m, 0xC851, 2);  m->p &= ~Carry;
        fetch(m, 0xC852, 2);  m->a = add_carry(m, 0x12);
        fetch(m, 0xC854, 3);  write8(m, kf_ppuBufLen_0300, m->a);
        fetch(m, 0xC857, 2);  m->y = nz(m, m->a);
        fetch(m, 0xC858, 2);  m->a = nz(m, 0x00);
        fetch(m, 0xC85A, 3);  write8(m, indexed(m, kf_ppuBuffer_0301, m->y, true), m->a);
        fetch(m, 0xC85D, 2);  read8(m, 0x100 + m->sp); m->pc = pull_pc(m);
        read8(m, m->pc++); return SubReturn;
    }

    case kf_PutBarEndSprite_C85E: {
        // @C85E Add the health remainder to the adjusted bar base. At 24 HP, the cap sprite exposes one extra pixel.
        fetch(m, 0xC85E, 2);  m->y = nz(m, read8(m, 0x0004));
        fetch(m, 0xC860, 2);  m->a = nz(m, 0x10);
        fetch(m, 0xC862, 2);  m->p &= ~Carry;
        fetch(m, 0xC863, 2);  m->a = add_carry(m, read8(m, 0x0003));
        fetch(m, 0xC865, 2);  write8(m, 0x0003, m->a);
        fetch(m, 0xC867, 3);  write8(m, indexed(m, 0x0204, m->y, true), m->a);
        fetch(m, 0xC86A, 2);  m->a = nz(m, 0x21);
        fetch(m, 0xC86C, 3);  write8(m, indexed(m, 0x0206, m->y, true), m->a);
        fetch(m, 0xC86F, 2);  m->a = nz(m, 0xFE);
        fetch(m, 0xC871, 2);  Byte rhs = 0x01; compare(m, m->x, rhs);
        fetch(m, 0xC873, 2);  if (m->x == rhs) return branch(m, 0xC875, 0xC87C);
        return leave(m, 0xC875, Fallthrough);
    }

    case 0xC875: {
        fetch(m, 0xC875, 2);  m->a = nz(m, 0x20);
        fetch(m, 0xC877, 3);  write8(m, indexed(m, 0x0206, m->y, true), m->a);
        fetch(m, 0xC87A, 2);  m->a = nz(m, 0xFD);
        return leave(m, 0xC87C, Fallthrough);
    }

    case 0xC87C: {
        fetch(m, 0xC87C, 3);  write8(m, indexed(m, 0x0205, m->y, true), m->a);
        fetch(m, 0xC87F, 2);  m->a = nz(m, read8(m, 0x0002));
        fetch(m, 0xC881, 2);  m->p &= ~Carry;
        fetch(m, 0xC882, 2);  m->a = add_carry(m, read8(m, 0x0001));
        fetch(m, 0xC884, 3);  write8(m, indexed(m, 0x0207, m->y, true), m->a);
        fetch(m, 0xC887, 2);  m->a = nz(m, 0x00);
        fetch(m, 0xC889, 2);  write8(m, 0x0004, m->a);
        return leave(m, kf_CheckBossHitsDone_C88B, Fallthrough);
    }

    case kf_CheckBossHitsDone_C88B: {
        // @C88B The bar tip writer shares this exit with skipped boss checks, including the Giant at exactly 0 HP.
        fetch(m, 0xC88B, 2);  read8(m, 0x100 + m->sp); m->pc = pull_pc(m);
        read8(m, m->pc++); return SubReturn;
    }

    case kf_CheckBossHits_C88C: {
        // @C88C The staff fighter and Giant can hit on step 1 from phase 2 onward. A miss clears the hit flag.
        fetch(m, 0xC88C, 2);  m->a = nz(m, read8(m, 0x0085));
        fetch(m, 0xC88E, 2);  if (m->p & Zero) return branch(m, 0xC890, kf_CheckBossHitsDone_C88B);
        return leave(m, 0xC890, Fallthrough);
    }

    case 0xC890: {
        fetch(m, 0xC890, 2);  m->a = nz(m, read8(m, 0x008C));
        fetch(m, 0xC892, 2);  Byte rhs = 0x03; compare(m, m->a, rhs);
        fetch(m, 0xC894, 2);  if (m->a == rhs) return branch(m, 0xC896, 0xC8A1);
        return leave(m, 0xC896, Fallthrough);
    }

    case 0xC896: {
        fetch(m, 0xC896, 2);  Byte rhs = 0x05; compare(m, m->a, rhs);
        fetch(m, 0xC898, 2);  if (m->a != rhs) return branch(m, 0xC89A, kf_CheckBossHitsDone_C88B);
        return leave(m, 0xC89A, Fallthrough);
    }

    case 0xC89A: {
        fetch(m, 0xC89A, 3);  m->a = nz(m, read8(m, kf_bossHealth_04A5));
        fetch(m, 0xC89D, 2);  if (m->p & Zero) return branch(m, 0xC89F, kf_CheckBossHitsDone_C88B);
        return leave(m, 0xC89F, Fallthrough);
    }

    case 0xC89F: {
        fetch(m, 0xC89F, 2);  if (m->p & Negative) return branch(m, 0xC8A1, kf_CheckBossHitsDone_C88B);
        return leave(m, 0xC8A1, Fallthrough);
    }

    case 0xC8A1: {
        fetch(m, 0xC8A1, 2);  m->a = nz(m, read8(m, 0x00A4));
        fetch(m, 0xC8A3, 2);  m->a = shift_right(m, m->a, false);
        fetch(m, 0xC8A4, 2);  if (m->p & Carry) return branch(m, 0xC8A6, 0xC8AC);
        return leave(m, 0xC8A6, Fallthrough);
    }

    case 0xC8A6: {
        fetch(m, 0xC8A6, 2);  m->a = nz(m, 0x00);
        fetch(m, 0xC8A8, 3);  write8(m, kf_hitThisFrame_04B5, m->a);
        fetch(m, 0xC8AB, 2);  read8(m, 0x100 + m->sp); m->pc = pull_pc(m);
        read8(m, m->pc++); return SubReturn;
    }

    case 0xC8AC: {
        fetch(m, 0xC8AC, 2);  m->a = nz(m, read8(m, kf_bossPhase_007B));
        fetch(m, 0xC8AE, 2);  Byte rhs = 0x02; compare(m, m->a, rhs);
        fetch(m, 0xC8B0, 2);  if (m->a < rhs) return branch(m, 0xC8B2, 0xC8A6);
        return leave(m, 0xC8B2, Fallthrough);
    }

    case 0xC8B2: {
        fetch(m, 0xC8B2, 2);  m->a = nz(m, read8(m, kf_bossStep_007A));
        fetch(m, 0xC8B4, 2);  Byte rhs = 0x01; compare(m, m->a, rhs);
        fetch(m, 0xC8B6, 2);  if (m->a != rhs) return branch(m, 0xC8B8, 0xC8A6);
        return leave(m, 0xC8B8, Fallthrough);
    }

    case 0xC8B8: {
        fetch(m, 0xC8B8, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0xC8BA); read8(m, 0xC8BA);
        return leave(m, kf_FindFreeSpark_C1F7, Call); /* resumes at 0xC8BB unless redirected */
    }

    case 0xC8BB: {
        fetch(m, 0xC8BB, 2);  m->y = nz(m, read8(m, 0x000F));
        fetch(m, 0xC8BD, 2);  m->x = nz(m, 0x00);
        fetch(m, 0xC8BF, 2);  m->a = nz(m, read8(m, kf_bossPhase_007B));
        fetch(m, 0xC8C1, 2);  Byte rhs = 0x03; compare(m, m->a, rhs);
        fetch(m, 0xC8C3, 2);  if (m->a != rhs) return branch(m, 0xC8C5, 0xC8C6);
        return leave(m, 0xC8C5, Fallthrough);
    }

    case 0xC8C5: {
        fetch(m, 0xC8C5, 2);  m->x = nz(m, m->x + 1);
        return leave(m, 0xC8C6, Fallthrough);
    }

    case 0xC8C6: {
        fetch(m, 0xC8C6, 3);  m->a = nz(m, read8(m, indexed(m, kf_BossBoxLeft_BCA6, m->x, false)));
        fetch(m, 0xC8C9, 2);  write8(m, 0x000F, m->a);
        fetch(m, 0xC8CB, 3);  m->a = nz(m, read8(m, indexed(m, kf_BossBoxTop_BCA2, m->x, false)));
        fetch(m, 0xC8CE, 2);  write8(m, 0x0001, m->a);
        fetch(m, 0xC8D0, 2);  m->p &= ~Carry;
        fetch(m, 0xC8D1, 2);  m->a = add_carry(m, 0x08);
        fetch(m, 0xC8D3, 3);  write8(m, indexed(m, kf_sparkY_03DC, m->y, true), m->a);
        fetch(m, 0xC8D6, 3);  m->a = nz(m, read8(m, indexed(m, kf_BossBoxBottom_BCA4, m->x, false)));
        fetch(m, 0xC8D9, 2);  write8(m, 0x0003, m->a);
        fetch(m, 0xC8DB, 2);  m->a = nz(m, read8(m, 0x008C));
        fetch(m, 0xC8DD, 2);  Byte rhs = 0x05; compare(m, m->a, rhs);
        fetch(m, 0xC8DF, 2);  if (m->a != rhs) return branch(m, 0xC8E1, 0xC8E5);
        return leave(m, 0xC8E1, Fallthrough);
    }

    case 0xC8E1: {
        fetch(m, 0xC8E1, 2);  m->a = nz(m, 0x08);
        fetch(m, 0xC8E3, 2);  write8(m, 0x000F, m->a);
        return leave(m, 0xC8E5, Fallthrough);
    }

    case 0xC8E5: {
        fetch(m, 0xC8E5, 2);  m->a = nz(m, read8(m, 0x0093));
        fetch(m, 0xC8E7, 2);  m->p &= ~Carry;
        fetch(m, 0xC8E8, 2);  m->a = add_carry(m, read8(m, 0x000F));
        fetch(m, 0xC8EA, 2);  write8(m, 0x0000, m->a);
        fetch(m, 0xC8EC, 2);  m->a = nz(m, read8(m, 0x0093));
        fetch(m, 0xC8EE, 2);  m->p &= ~Carry;
        fetch(m, 0xC8EF, 3);  m->a = add_carry(m, read8(m, indexed(m, kf_BossBoxRight_BCA8, m->x, false)));
        fetch(m, 0xC8F2, 2);  write8(m, 0x0002, m->a);
        fetch(m, 0xC8F4, 2);  m->a = nz(m, read8(m, 0x0094));
        fetch(m, 0xC8F6, 2);  m->p |= Carry;
        fetch(m, 0xC8F7, 2);  m->a = add_carry(m, (Byte)~0x04);
        fetch(m, 0xC8F9, 3);  write8(m, indexed(m, kf_sparkX_03E0, m->y, true), m->a);
        fetch(m, 0xC8FC, 2);  m->a = nz(m, 0x01);
        fetch(m, 0xC8FE, 3);  write8(m, indexed(m, kf_sparkAttr_03C9, m->y, true), m->a);
        fetch(m, 0xC901, 2);  write8(m, 0x000A, m->y);
        fetch(m, 0xC903, 2);  m->x = nz(m, 0x04);
        fetch(m, 0xC905, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0xC907); read8(m, 0xC907);
        return leave(m, kf_PlayerBodyBox_C0B6, Call); /* resumes at 0xC908 unless redirected */
    }

    case 0xC908: {
        fetch(m, 0xC908, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0xC90A); read8(m, 0xC90A);
        return leave(m, kf_CheckHitBox_C0F3, Call); /* resumes at 0xC90B unless redirected */
    }

    case 0xC90B: {
        fetch(m, 0xC90B, 2);  if (m->p & Zero) return branch(m, 0xC90D, 0xC8A6);
        return leave(m, 0xC90D, Fallthrough);
    }

    case 0xC90D: {
        fetch(m, 0xC90D, 3);  m->a = nz(m, read8(m, kf_hitThisFrame_04B5));
        fetch(m, 0xC910, 2);  if (!(m->p & Zero)) return branch(m, 0xC912, 0xC93C);
        return leave(m, 0xC912, Fallthrough);
    }

    case 0xC912: {
        fetch(m, 0xC912, 2);  m->y = nz(m, read8(m, 0x000A));
        fetch(m, 0xC914, 2);  m->a = nz(m, 0x01);
        fetch(m, 0xC916, 3);  write8(m, indexed(m, kf_sparkState_03D8, m->y, true), m->a);
        fetch(m, 0xC919, 3);  write8(m, kf_playerHit_0496, m->a);
        fetch(m, 0xC91C, 3);  write8(m, kf_hitThisFrame_04B5, m->a);
        fetch(m, 0xC91F, 2);  m->a = shift_right(m, m->a, false);
        fetch(m, 0xC920, 2);  write8(m, kf_playerWalk_0067, m->a);
        fetch(m, 0xC922, 2);  m->x = nz(m, read8(m, 0x008C));
        fetch(m, 0xC924, 2);  m->a = nz(m, read8(m, kf_gameB_0053));
        fetch(m, 0xC926, 2);  if (!(m->p & Zero)) return branch(m, 0xC928, 0xC92D);
        return leave(m, 0xC928, Fallthrough);
    }

    case 0xC928: {
        fetch(m, 0xC928, 2);  m->a = nz(m, m->x);
        fetch(m, 0xC929, 2);  m->p &= ~Carry;
        fetch(m, 0xC92A, 2);  m->a = add_carry(m, 0x12);
        fetch(m, 0xC92C, 2);  m->x = nz(m, m->a);
        return leave(m, 0xC92D, Fallthrough);
    }

    case 0xC92D: {
        fetch(m, 0xC92D, 3);  m->a = nz(m, read8(m, indexed(m, kf_EnemyDamage_BC34, m->x, false)));
        fetch(m, 0xC930, 2);  m->p &= ~Carry;
        // @C931 Add pending damage to the boss attack. The Giant can deal 21 HP by adding 9 HP from a spent punch to a 12 HP kick.
        fetch(m, 0xC931, 3);  m->a = add_carry(m, read8(m, kf_hitDamage_037A));
        fetch(m, 0xC934, 3);  write8(m, kf_hitDamage_037A, m->a);
        fetch(m, 0xC937, 2);  m->x = nz(m, 0x06);
        fetch(m, 0xC939, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0xC93B); read8(m, 0xC93B);
        return leave(m, kf_DamageObject_C462, Call); /* resumes at 0xC93C unless redirected */
    }

    case 0xC93C: {
        fetch(m, 0xC93C, 2);  read8(m, 0x100 + m->sp); m->pc = pull_pc(m);
        read8(m, m->pc++); return SubReturn;
    }

    case kf_CheckBoomerangHits_C93D: {
        // @C93D Each boomerang checks its last damaging state. A new hit costs 12 HP in Game A or 18 HP in Game B.
        fetch(m, 0xC93D, 2);  m->x = nz(m, 0x01);
        return leave(m, 0xC93F, Fallthrough);
    }

    case 0xC93F: {
        fetch(m, 0xC93F, 3);  m->a = nz(m, read8(m, indexed(m, kf_boomerangState_03F8, m->x, false)));
        fetch(m, 0xC942, 2);  if (m->p & Zero) return branch(m, 0xC944, 0xC9B7);
        return leave(m, 0xC944, Fallthrough);
    }

    case 0xC944: {
        fetch(m, 0xC944, 3);  m->a = nz(m, read8(m, indexed(m, kf_boomerangState_03F8, m->x, false)));
        fetch(m, 0xC947, 2);  Byte rhs = 0x01; compare(m, m->a, rhs);
        fetch(m, 0xC949, 2);  if (m->a == rhs) return branch(m, 0xC94B, 0xC9B7);
        return leave(m, 0xC94B, Fallthrough);
    }

    case 0xC94B: {
        fetch(m, 0xC94B, 2);  Byte rhs = 0x05; compare(m, m->a, rhs);
        fetch(m, 0xC94D, 2);  if (m->a == rhs) return branch(m, 0xC94F, 0xC9B7);
        return leave(m, 0xC94F, Fallthrough);
    }

    case 0xC94F: {
        fetch(m, 0xC94F, 2);  m->a = nz(m, 0x00);
        fetch(m, 0xC951, 3);  write8(m, kf_hitThisFrame_04B5, m->a);
        fetch(m, 0xC954, 3);  m->a = nz(m, read8(m, indexed(m, kf_boomerangXHi_0402, m->x, false)));
        fetch(m, 0xC957, 2);  Byte rhs = 0x01; compare(m, m->a, rhs);
        fetch(m, 0xC959, 2);  if (m->a != rhs) return branch(m, 0xC95B, 0xC9B7);
        return leave(m, 0xC95B, Fallthrough);
    }

    case 0xC95B: {
        fetch(m, 0xC95B, 3);  m->a = nz(m, read8(m, indexed(m, kf_boomerangX_0400, m->x, false)));
        fetch(m, 0xC95E, 2);  write8(m, 0x000A, m->a);
        fetch(m, 0xC960, 3);  m->a = nz(m, read8(m, indexed(m, kf_boomerangY_0404, m->x, false)));
        fetch(m, 0xC963, 2);  write8(m, 0x000B, m->a);
        fetch(m, 0xC965, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0xC967); read8(m, 0xC967);
        return leave(m, kf_PointHitBox_C094, Call); /* resumes at 0xC968 unless redirected */
    }

    case 0xC968: {
        fetch(m, 0xC968, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0xC96A); read8(m, 0xC96A);
        return leave(m, kf_CheckHitBox_C0F3, Call); /* resumes at 0xC96B unless redirected */
    }

    case 0xC96B: {
        fetch(m, 0xC96B, 2);  if (m->p & Zero) return branch(m, 0xC96D, 0xC9B7);
        return leave(m, 0xC96D, Fallthrough);
    }

    case 0xC96D: {
        fetch(m, 0xC96D, 3);  m->a = nz(m, read8(m, indexed(m, kf_boomerangState_03F8, m->x, false)));
        fetch(m, 0xC970, 3);  Byte rhs = read8(m, indexed(m, kf_boomerangLive_040E, m->x, false)); compare(m, m->a, rhs);
        fetch(m, 0xC973, 2);  if (m->a == rhs) return branch(m, 0xC975, 0xC9B7);
        return leave(m, 0xC975, Fallthrough);
    }

    case 0xC975: {
        fetch(m, 0xC975, 2);  m->a = nz(m, read8(m, kf_gameB_0053));
        fetch(m, 0xC977, 2);  if (m->p & Zero) return branch(m, 0xC979, 0xC97D);
        return leave(m, 0xC979, Fallthrough);
    }

    case 0xC979: {
        fetch(m, 0xC979, 2);  m->a = nz(m, 0x12);
        fetch(m, 0xC97B, 2);  if (!(m->p & Zero)) return branch(m, 0xC97D, 0xC97F);
        return leave(m, 0xC97D, Fallthrough);
    }

    case 0xC97D: {
        fetch(m, 0xC97D, 2);  m->a = nz(m, 0x0C);
        return leave(m, 0xC97F, Fallthrough);
    }

    case 0xC97F: {
        fetch(m, 0xC97F, 3);  write8(m, kf_hitDamage_037A, m->a);
        fetch(m, 0xC982, 2);  m->a = nz(m, 0x01);
        fetch(m, 0xC984, 3);  write8(m, kf_hitThisFrame_04B5, m->a);
        fetch(m, 0xC987, 2);  write8(m, 0x0000, m->x);
        fetch(m, 0xC989, 2);  m->x = nz(m, 0x06);
        fetch(m, 0xC98B, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0xC98D); read8(m, 0xC98D);
        return leave(m, kf_DamageObject_C462, Call); /* resumes at 0xC98E unless redirected */
    }

    case 0xC98E: {
        fetch(m, 0xC98E, 2);  m->x = nz(m, read8(m, 0x0000));
        fetch(m, 0xC990, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0xC992); read8(m, 0xC992);
        return leave(m, kf_FindFreeSpark_C1F7, Call); /* resumes at 0xC993 unless redirected */
    }

    case 0xC993: {
        fetch(m, 0xC993, 2);  m->y = nz(m, read8(m, 0x000F));
        // @C995 Without a free spark slot the boomerang skips recording the hit even though Thomas already lost health.
        fetch(m, 0xC995, 2);  if (m->p & Negative) return branch(m, 0xC997, 0xC9B7);
        return leave(m, 0xC997, Fallthrough);
    }

    case 0xC997: {
        fetch(m, 0xC997, 3);  m->a = nz(m, read8(m, indexed(m, kf_boomerangY_0404, m->x, false)));
        fetch(m, 0xC99A, 3);  write8(m, indexed(m, kf_sparkY_03DC, m->y, true), m->a);
        fetch(m, 0xC99D, 3);  m->a = nz(m, read8(m, indexed(m, kf_boomerangX_0400, m->x, false)));
        fetch(m, 0xC9A0, 3);  write8(m, indexed(m, kf_sparkX_03E0, m->y, true), m->a);
        fetch(m, 0xC9A3, 2);  m->a = nz(m, 0x01);
        fetch(m, 0xC9A5, 3);  write8(m, indexed(m, kf_sparkState_03D8, m->y, true), m->a);
        fetch(m, 0xC9A8, 3);  write8(m, kf_playerHit_0496, m->a);
        fetch(m, 0xC9AB, 3);  write8(m, indexed(m, kf_sparkAttr_03C9, m->y, true), m->a);
        fetch(m, 0xC9AE, 2);  m->a = shift_right(m, m->a, false);
        fetch(m, 0xC9AF, 2);  write8(m, kf_playerWalk_0067, m->a);
        fetch(m, 0xC9B1, 3);  m->a = nz(m, read8(m, indexed(m, kf_boomerangState_03F8, m->x, false)));
        fetch(m, 0xC9B4, 3);  write8(m, indexed(m, kf_boomerangLive_040E, m->x, true), m->a);
        return leave(m, 0xC9B7, Fallthrough);
    }

    case 0xC9B7: {
        fetch(m, 0xC9B7, 2);  m->x = nz(m, m->x - 1);
        fetch(m, 0xC9B8, 2);  if (!(m->p & Negative)) return branch(m, 0xC9BA, 0xC93F);
        return leave(m, 0xC9BA, Fallthrough);
    }

    case 0xC9BA: {
        fetch(m, 0xC9BA, 2);  read8(m, 0x100 + m->sp); m->pc = pull_pc(m);
        read8(m, m->pc++); return SubReturn;
    }

    case kf_SmallEnemyContact_C9BB: {
        // @C9BB A prepared small fighter can hop when Thomas crouches and the stored distance byte is 46 through 49.
        fetch(m, 0xC9BB, 3);  m->a = nz(m, read8(m, indexed(m, kf_hopState_0410, m->x, false)));
        fetch(m, 0xC9BE, 2);  if (!(m->p & Zero)) return branch(m, 0xC9C0, 0xC9FE);
        return leave(m, 0xC9C0, Fallthrough);
    }

    case 0xC9C0: {
        fetch(m, 0xC9C0, 2);  m->a = nz(m, read8(m, kf_floor_005F));
        fetch(m, 0xC9C2, 2);  Byte rhs = 0x04; compare(m, m->a, rhs);
        fetch(m, 0xC9C4, 2);  if (m->a != rhs) return branch(m, 0xC9C6, 0xC9CC);
        return leave(m, 0xC9C6, Fallthrough);
    }

    case 0xC9C6: {
        fetch(m, 0xC9C6, 2);  m->a = nz(m, read8(m, zp_index(m, kf_objWorldXHi_00DF, m->x)));
        fetch(m, 0xC9C8, 2);  Byte rhs = 0x03; compare(m, m->a, rhs);
        fetch(m, 0xC9CA, 2);  if (m->a < rhs) return branch(m, 0xC9CC, 0xC9FD);
        return leave(m, 0xC9CC, Fallthrough);
    }

    case 0xC9CC: {
        fetch(m, 0xC9CC, 2);  m->a = nz(m, read8(m, zp_index(m, kf_objState_0080, m->x)));
        fetch(m, 0xC9CE, 2);  m->a = nz(m, m->a & 0x10);
        fetch(m, 0xC9D0, 2);  if (m->p & Zero) return branch(m, 0xC9D2, 0xC9F7);
        return leave(m, 0xC9D2, Fallthrough);
    }

    case 0xC9D2: {
        fetch(m, 0xC9D2, 3);  m->a = nz(m, read8(m, indexed(m, kf_objDistance_04DC, m->x, false)));
        fetch(m, 0xC9D5, 2);  Byte rhs = 0x32; compare(m, m->a, rhs);
        fetch(m, 0xC9D7, 2);  if (m->a >= rhs) return branch(m, 0xC9D9, 0xC9FD);
        return leave(m, 0xC9D9, Fallthrough);
    }

    case 0xC9D9: {
        fetch(m, 0xC9D9, 2);  Byte rhs = 0x2E; compare(m, m->a, rhs);
        fetch(m, 0xC9DB, 2);  if (m->a < rhs) return branch(m, 0xC9DD, 0xC9F7);
        return leave(m, 0xC9DD, Fallthrough);
    }

    case 0xC9DD: {
        fetch(m, 0xC9DD, 2);  m->a = nz(m, read8(m, kf_playerAction_0069));
        fetch(m, 0xC9DF, 2);  m->a = nz(m, m->a & 0x02);
        fetch(m, 0xC9E1, 2);  if (m->p & Zero) return branch(m, 0xC9E3, 0xC9F7);
        return leave(m, 0xC9E3, Fallthrough);
    }

    case 0xC9E3: {
        fetch(m, 0xC9E3, 2);  m->a = nz(m, 0x01);
        fetch(m, 0xC9E5, 3);  write8(m, indexed(m, kf_hopState_0410, m->x, true), m->a);
        fetch(m, 0xC9E8, 2);  m->a = shift_right(m, m->a, false);
        fetch(m, 0xC9E9, 3);  write8(m, indexed(m, kf_hopStep_0414, m->x, true), m->a);
        fetch(m, 0xC9EC, 3);  write8(m, indexed(m, kf_hopRise_041C, m->x, true), m->a);
        fetch(m, 0xC9EF, 3);  write8(m, indexed(m, kf_hopUnused_0394, m->x, true), m->a);
        fetch(m, 0xC9F2, 2);  m->a = nz(m, read8(m, zp_index(m, kf_objY_00B0, m->x)));
        fetch(m, 0xC9F4, 3);  write8(m, indexed(m, kf_hopStartY_0418, m->x, true), m->a);
        return leave(m, 0xC9F7, Fallthrough);
    }

    case 0xC9F7: {
        fetch(m, 0xC9F7, 2);  m->a = nz(m, read8(m, zp_index(m, kf_objState_0080, m->x)));
        fetch(m, 0xC9F9, 2);  m->a = nz(m, m->a & 0x0F);
        fetch(m, 0xC9FB, 2);  write8(m, zp_index(m, kf_objState_0080, m->x), m->a);
        return leave(m, 0xC9FD, Fallthrough);
    }

    case 0xC9FD: {
        fetch(m, 0xC9FD, 2);  read8(m, 0x100 + m->sp); m->pc = pull_pc(m);
        read8(m, m->pc++); return SubReturn;
    }

    case 0xC9FE: {
        fetch(m, 0xC9FE, 2);  m->a = nz(m, read8(m, kf_lastStep_006E));
        fetch(m, 0xCA00, 2);  m->p &= ~Carry;
        fetch(m, 0xCA01, 3);  m->a = add_carry(m, read8(m, indexed(m, kf_hopStep_0414, m->x, false)));
        fetch(m, 0xCA04, 3);  write8(m, indexed(m, kf_hopStep_0414, m->x, true), m->a);
        fetch(m, 0xCA07, 2);  Byte rhs = 0x0E; compare(m, m->a, rhs);
        fetch(m, 0xCA09, 2);  if (m->a >= rhs) return branch(m, 0xCA0B, 0xCA22);
        return leave(m, 0xCA0B, Fallthrough);
    }

    case 0xCA0B: {
        fetch(m, 0xCA0B, 2);  m->a = nz(m, 0x00);
        fetch(m, 0xCA0D, 2);  write8(m, zp_index(m, kf_objPose_00B7, m->x), m->a);
        fetch(m, 0xCA0F, 2);  Byte rhs = 0x08; compare(m, m->a, rhs);
        fetch(m, 0xCA11, 2);  if (m->a >= rhs) return branch(m, 0xCA13, 0xCA17);
        return leave(m, 0xCA13, Fallthrough);
    }

    case 0xCA13: {
        fetch(m, 0xCA13, 2);  m->a = nz(m, 0x0B);
        fetch(m, 0xCA15, 2);  write8(m, zp_index(m, kf_objPose_00B7, m->x), m->a);
        return leave(m, 0xCA17, Fallthrough);
    }

    case 0xCA17: {
        fetch(m, 0xCA17, 3);  m->a = nz(m, read8(m, indexed(m, kf_hopStep_0414, m->x, false)));
        fetch(m, 0xCA1A, 3);  write8(m, indexed(m, kf_hopRise_041C, m->x, true), m->a);
        fetch(m, 0xCA1D, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0xCA1F); read8(m, 0xCA1F);
        return leave(m, kf_HopYStart_CB2F, Call); /* resumes at 0xCA20 unless redirected */
    }

    case 0xCA20: {
        fetch(m, 0xCA20, 2);  if (!(m->p & Zero)) return branch(m, 0xCA22, 0xCA80);
        return leave(m, 0xCA22, Fallthrough);
    }

    case 0xCA22: {
        fetch(m, 0xCA22, 2);  Byte rhs = 0x18; compare(m, m->a, rhs);
        fetch(m, 0xCA24, 2);  if (m->a >= rhs) return branch(m, 0xCA26, 0xCA38);
        return leave(m, 0xCA26, Fallthrough);
    }

    case 0xCA26: {
        fetch(m, 0xCA26, 2);  m->a = nz(m, 0x09);
        fetch(m, 0xCA28, 2);  write8(m, zp_index(m, kf_objPose_00B7, m->x), m->a);
        fetch(m, 0xCA2A, 3);  m->a = nz(m, read8(m, indexed(m, kf_hopStep_0414, m->x, false)));
        fetch(m, 0xCA2D, 2);  m->p |= Carry;
        fetch(m, 0xCA2E, 2);  m->a = add_carry(m, (Byte)~0x0E);
        fetch(m, 0xCA30, 3);  write8(m, indexed(m, kf_hopRise_041C, m->x, true), m->a);
        fetch(m, 0xCA33, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0xCA35); read8(m, 0xCA35);
        return leave(m, kf_HopYRise_CB15, Call); /* resumes at 0xCA36 unless redirected */
    }

    case 0xCA36: {
        fetch(m, 0xCA36, 2);  if (!(m->p & Zero)) return branch(m, 0xCA38, 0xCA80);
        return leave(m, 0xCA38, Fallthrough);
    }

    case 0xCA38: {
        fetch(m, 0xCA38, 2);  Byte rhs = 0x20; compare(m, m->a, rhs);
        fetch(m, 0xCA3A, 2);  if (m->a >= rhs) return branch(m, 0xCA3C, 0xCA42);
        return leave(m, 0xCA3C, Fallthrough);
    }

    case 0xCA3C: {
        fetch(m, 0xCA3C, 2);  m->a = nz(m, 0x09);
        fetch(m, 0xCA3E, 2);  write8(m, zp_index(m, kf_objPose_00B7, m->x), m->a);
        fetch(m, 0xCA40, 2);  if (!(m->p & Zero)) return branch(m, 0xCA42, 0xCA80);
        return leave(m, 0xCA42, Fallthrough);
    }

    case 0xCA42: {
        fetch(m, 0xCA42, 2);  Byte rhs = 0x2A; compare(m, m->a, rhs);
        fetch(m, 0xCA44, 2);  if (m->a >= rhs) return branch(m, 0xCA46, 0xCA58);
        return leave(m, 0xCA46, Fallthrough);
    }

    case 0xCA46: {
        fetch(m, 0xCA46, 2);  m->a = nz(m, 0x0A);
        fetch(m, 0xCA48, 2);  write8(m, zp_index(m, kf_objPose_00B7, m->x), m->a);
        fetch(m, 0xCA4A, 3);  m->a = nz(m, read8(m, indexed(m, kf_hopStep_0414, m->x, false)));
        fetch(m, 0xCA4D, 2);  m->p |= Carry;
        fetch(m, 0xCA4E, 2);  m->a = add_carry(m, (Byte)~0x20);
        fetch(m, 0xCA50, 3);  write8(m, indexed(m, kf_hopRise_041C, m->x, true), m->a);
        fetch(m, 0xCA53, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0xCA55); read8(m, 0xCA55);
        return leave(m, kf_HopYFall_CB22, Call); /* resumes at 0xCA56 unless redirected */
    }

    case 0xCA56: {
        fetch(m, 0xCA56, 2);  if (!(m->p & Zero)) return branch(m, 0xCA58, 0xCA80);
        return leave(m, 0xCA58, Fallthrough);
    }

    case 0xCA58: {
        fetch(m, 0xCA58, 2);  Byte rhs = 0x38; compare(m, m->a, rhs);
        fetch(m, 0xCA5A, 2);  if (m->a >= rhs) return branch(m, 0xCA5C, 0xCA6E);
        return leave(m, 0xCA5C, Fallthrough);
    }

    case 0xCA5C: {
        fetch(m, 0xCA5C, 2);  m->a = nz(m, 0x0B);
        fetch(m, 0xCA5E, 2);  write8(m, zp_index(m, kf_objPose_00B7, m->x), m->a);
        fetch(m, 0xCA60, 3);  m->a = nz(m, read8(m, indexed(m, kf_hopStep_0414, m->x, false)));
        fetch(m, 0xCA63, 2);  m->p |= Carry;
        fetch(m, 0xCA64, 2);  m->a = add_carry(m, (Byte)~0x2A);
        fetch(m, 0xCA66, 3);  write8(m, indexed(m, kf_hopRise_041C, m->x, true), m->a);
        fetch(m, 0xCA69, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0xCA6B); read8(m, 0xCA6B);
        return leave(m, kf_HopYLand_CB3E, Call); /* resumes at 0xCA6C unless redirected */
    }

    case 0xCA6C: {
        fetch(m, 0xCA6C, 2);  if (!(m->p & Zero)) return branch(m, 0xCA6E, 0xCA80);
        return leave(m, 0xCA6E, Fallthrough);
    }

    case 0xCA6E: {
        fetch(m, 0xCA6E, 2);  m->a = nz(m, 0x87);
        fetch(m, 0xCA70, 2);  write8(m, zp_index(m, kf_objY_00B0, m->x), m->a);
        fetch(m, 0xCA72, 2);  m->a = nz(m, read8(m, zp_index(m, kf_objState_0080, m->x)));
        fetch(m, 0xCA74, 2);  m->a = nz(m, m->a & 0x0F);
        fetch(m, 0xCA76, 2);  write8(m, zp_index(m, kf_objState_0080, m->x), m->a);
        fetch(m, 0xCA78, 2);  m->a = nz(m, 0x00);
        fetch(m, 0xCA7A, 3);  write8(m, indexed(m, kf_hopState_0410, m->x, true), m->a);
        fetch(m, 0xCA7D, 2);  write8(m, zp_index(m, kf_objPose_00B7, m->x), m->a);
        fetch(m, 0xCA7F, 2);  read8(m, 0x100 + m->sp); m->pc = pull_pc(m);
        read8(m, m->pc++); return SubReturn;
    }

    case 0xCA80: {
        fetch(m, 0xCA80, 2);  m->a = nz(m, read8(m, zp_index(m, kf_objY_00B0, m->x)));
        fetch(m, 0xCA82, 2);  m->p &= ~Carry;
        fetch(m, 0xCA83, 2);  m->a = add_carry(m, 0x20);
        fetch(m, 0xCA85, 2);  write8(m, 0x0001, m->a);
        fetch(m, 0xCA87, 2);  m->p &= ~Carry;
        fetch(m, 0xCA88, 2);  m->a = add_carry(m, 0x08);
        fetch(m, 0xCA8A, 2);  write8(m, 0x0003, m->a);
        fetch(m, 0xCA8C, 2);  m->a = nz(m, read8(m, zp_index(m, kf_objX_008E, m->x)));
        fetch(m, 0xCA8E, 2);  m->p |= Carry;
        fetch(m, 0xCA8F, 2);  m->a = add_carry(m, (Byte)~0x04);
        fetch(m, 0xCA91, 2);  write8(m, 0x0000, m->a);
        fetch(m, 0xCA93, 2);  m->p &= ~Carry;
        fetch(m, 0xCA94, 2);  m->a = add_carry(m, 0x08);
        fetch(m, 0xCA96, 2);  write8(m, 0x0002, m->a);
        fetch(m, 0xCA98, 2);  write8(m, 0x000F, m->x);
        fetch(m, 0xCA9A, 2);  m->x = nz(m, 0x04);
        fetch(m, 0xCA9C, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0xCA9E); read8(m, 0xCA9E);
        return leave(m, kf_PlayerBodyBox_C0B6, Call); /* resumes at 0xCA9F unless redirected */
    }

    case 0xCA9F: {
        fetch(m, 0xCA9F, 2);  m->x = nz(m, read8(m, 0x000F));
        fetch(m, 0xCAA1, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0xCAA3); read8(m, 0xCAA3);
        return leave(m, kf_CheckHitBox_C0F3, Call); /* resumes at 0xCAA4 unless redirected */
    }

    case 0xCAA4: {
        fetch(m, 0xCAA4, 2);  if (m->p & Zero) return branch(m, 0xCAA6, 0xCACE);
        return leave(m, 0xCAA6, Fallthrough);
    }

    case 0xCAA6: {
        fetch(m, 0xCAA6, 2);  m->a = nz(m, 0x01);
        fetch(m, 0xCAA8, 2);  write8(m, kf_noiseSfxQueue_00FC, m->a);
        fetch(m, 0xCAAA, 2);  m->a = nz(m, read8(m, kf_playerAction_0069));
        fetch(m, 0xCAAC, 2);  m->a = nz(m, m->a & 0x02);
        fetch(m, 0xCAAE, 2);  if (!(m->p & Zero)) return branch(m, 0xCAB0, 0xCAD4);
        return leave(m, 0xCAB0, Fallthrough);
    }

    case 0xCAB0: {
        fetch(m, 0xCAB0, 3);  { Word at = indexed(m, kf_objHealth_04A0, m->x, true); Byte old = modify(m, at); write8(m, at, nz(m, old - 1)); }
        fetch(m, 0xCAB3, 2);  m->y = nz(m, 0x00);
        fetch(m, 0xCAB5, 2);  m->a = nz(m, read8(m, kf_playerAction_0069));
        fetch(m, 0xCAB7, 2);  m->a = nz(m, m->a & 0x04);
        fetch(m, 0xCAB9, 2);  if (m->p & Zero) return branch(m, 0xCABB, 0xCABD);
        return leave(m, 0xCABB, Fallthrough);
    }

    case 0xCABB: {
        fetch(m, 0xCABB, 2);  m->y = nz(m, 0x04);
        return leave(m, 0xCABD, Fallthrough);
    }

    case 0xCABD: {
        fetch(m, 0xCABD, 2);  m->a = nz(m, m->y);
        fetch(m, 0xCABE, 3);  write8(m, kf_attackKind_0379, m->a);
        fetch(m, 0xCAC1, 2);  m->a = nz(m, 0x00);
        fetch(m, 0xCAC3, 3);  write8(m, indexed(m, kf_objPointsStep_04D5, m->x, true), m->a);
        fetch(m, 0xCAC6, 2);  m->a = nz(m, read8(m, zp_index(m, kf_objFacing_00C0, m->x)));
        fetch(m, 0xCAC8, 3);  write8(m, indexed(m, kf_objHitFacing_04A8, m->x, true), m->a);
        fetch(m, 0xCACB, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0xCACD); read8(m, 0xCACD);
        return leave(m, kf_AwardPoints_C547, Call); /* resumes at 0xCACE unless redirected */
    }

    case 0xCACE: {
        fetch(m, 0xCACE, 2);  m->a = nz(m, 0x00);
        fetch(m, 0xCAD0, 3);  write8(m, indexed(m, kf_objHitPlayer_04B0, m->x, true), m->a);
        fetch(m, 0xCAD3, 2);  read8(m, 0x100 + m->sp); m->pc = pull_pc(m);
        read8(m, m->pc++); return SubReturn;
    }

    case 0xCAD4: {
        // @CAD4 A fresh crouching contact reverses hop progress and costs Thomas 5 HP in Game A or 10 HP in Game B.
        fetch(m, 0xCAD4, 3);  m->a = nz(m, read8(m, indexed(m, kf_objHitPlayer_04B0, m->x, false)));
        fetch(m, 0xCAD7, 2);  if (!(m->p & Zero)) return branch(m, 0xCAD9, 0xCB14);
        return leave(m, 0xCAD9, Fallthrough);
    }

    case 0xCAD9: {
        fetch(m, 0xCAD9, 2);  m->a = nz(m, read8(m, kf_gameB_0053));
        fetch(m, 0xCADB, 2);  if (m->p & Zero) return branch(m, 0xCADD, 0xCAE1);
        return leave(m, 0xCADD, Fallthrough);
    }

    case 0xCADD: {
        fetch(m, 0xCADD, 2);  m->a = nz(m, 0x0A);
        fetch(m, 0xCADF, 2);  if (!(m->p & Zero)) return branch(m, 0xCAE1, 0xCAE3);
        return leave(m, 0xCAE1, Fallthrough);
    }

    case 0xCAE1: {
        fetch(m, 0xCAE1, 2);  m->a = nz(m, 0x05);
        return leave(m, 0xCAE3, Fallthrough);
    }

    case 0xCAE3: {
        fetch(m, 0xCAE3, 3);  write8(m, kf_hitDamage_037A, m->a);
        fetch(m, 0xCAE6, 2);  m->a = nz(m, 0x38);
        fetch(m, 0xCAE8, 2);  m->p |= Carry;
        fetch(m, 0xCAE9, 3);  m->a = add_carry(m, (Byte)~read8(m, indexed(m, kf_hopStep_0414, m->x, false)));
        fetch(m, 0xCAEC, 3);  write8(m, indexed(m, kf_hopStep_0414, m->x, true), m->a);
        fetch(m, 0xCAEF, 2);  m->a = nz(m, 0x98);
        fetch(m, 0xCAF1, 2);  write8(m, 0x0000, m->a);
        fetch(m, 0xCAF3, 2);  m->a = nz(m, read8(m, 0x0094));
        fetch(m, 0xCAF5, 2);  m->p |= Carry;
        fetch(m, 0xCAF6, 2);  m->a = add_carry(m, (Byte)~0x04);
        fetch(m, 0xCAF8, 2);  write8(m, 0x0001, m->a);
        fetch(m, 0xCAFA, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0xCAFC); read8(m, 0xCAFC);
        return leave(m, kf_SpawnHitSpark_C01F, Call); /* resumes at 0xCAFD unless redirected */
    }

    case 0xCAFD: {
        fetch(m, 0xCAFD, 3);  write8(m, kf_playerHit_0496, m->a);
        fetch(m, 0xCB00, 3);  write8(m, indexed(m, kf_objHitPlayer_04B0, m->x, true), m->a);
        fetch(m, 0xCB03, 2);  m->a = shift_right(m, m->a, false);
        fetch(m, 0xCB04, 2);  write8(m, kf_playerWalk_0067, m->a);
        fetch(m, 0xCB06, 2);  m->a = nz(m, 0x01);
        fetch(m, 0xCB08, 3);  write8(m, indexed(m, kf_sparkAttr_03C9, m->y, true), m->a);
        fetch(m, 0xCB0B, 2);  write8(m, 0x000A, m->x);
        fetch(m, 0xCB0D, 2);  m->x = nz(m, 0x06);
        fetch(m, 0xCB0F, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0xCB11); read8(m, 0xCB11);
        return leave(m, kf_DamageObject_C462, Call); /* resumes at 0xCB12 unless redirected */
    }

    case 0xCB12: {
        fetch(m, 0xCB12, 2);  m->x = nz(m, read8(m, 0x000A));
        return leave(m, 0xCB14, Fallthrough);
    }

    case 0xCB14: {
        fetch(m, 0xCB14, 2);  read8(m, 0x100 + m->sp); m->pc = pull_pc(m);
        read8(m, m->pc++); return SubReturn;
    }

    case kf_HopYRise_CB15: {
        // @CB15 Start the second ascent 30 px above takeoff and subtract another 1 px per step.
        fetch(m, 0xCB15, 3);  m->a = nz(m, read8(m, indexed(m, kf_hopStartY_0418, m->x, false)));
        fetch(m, 0xCB18, 2);  m->p |= Carry;
        fetch(m, 0xCB19, 2);  m->a = add_carry(m, (Byte)~0x1E);
        fetch(m, 0xCB1B, 2);  m->p |= Carry;
        fetch(m, 0xCB1C, 3);  m->a = add_carry(m, (Byte)~read8(m, indexed(m, kf_hopRise_041C, m->x, false)));
        fetch(m, 0xCB1F, 2);  write8(m, zp_index(m, kf_objY_00B0, m->x), m->a);
        fetch(m, 0xCB21, 2);  read8(m, 0x100 + m->sp); m->pc = pull_pc(m);
        read8(m, m->pc++); return SubReturn;
    }

    case kf_HopYFall_CB22: {
        // @CB22 Measure descent from 40 px above takeoff, adding 1 px per step.
        fetch(m, 0xCB22, 3);  m->a = nz(m, read8(m, indexed(m, kf_hopStartY_0418, m->x, false)));
        fetch(m, 0xCB25, 2);  m->p |= Carry;
        fetch(m, 0xCB26, 2);  m->a = add_carry(m, (Byte)~0x28);
        fetch(m, 0xCB28, 2);  m->p &= ~Carry;
        fetch(m, 0xCB29, 3);  m->a = add_carry(m, read8(m, indexed(m, kf_hopRise_041C, m->x, false)));
        fetch(m, 0xCB2C, 2);  write8(m, zp_index(m, kf_objY_00B0, m->x), m->a);
        fetch(m, 0xCB2E, 2);  read8(m, 0x100 + m->sp); m->pc = pull_pc(m);
        read8(m, m->pc++); return SubReturn;
    }

    case kf_HopYStart_CB2F: {
        // @CB2F Recompute early ascent from the saved takeoff height at 2 px per step.
        fetch(m, 0xCB2F, 3);  m->a = nz(m, read8(m, indexed(m, kf_hopRise_041C, m->x, false)));
        fetch(m, 0xCB32, 2);  m->a = shift_left(m, m->a, false);
        fetch(m, 0xCB33, 2);  write8(m, 0x0000, m->a);
        fetch(m, 0xCB35, 3);  m->a = nz(m, read8(m, indexed(m, kf_hopStartY_0418, m->x, false)));
        fetch(m, 0xCB38, 2);  m->p |= Carry;
        fetch(m, 0xCB39, 2);  m->a = add_carry(m, (Byte)~read8(m, 0x0000));
        fetch(m, 0xCB3B, 2);  write8(m, zp_index(m, kf_objY_00B0, m->x), m->a);
        fetch(m, 0xCB3D, 2);  read8(m, 0x100 + m->sp); m->pc = pull_pc(m);
        read8(m, m->pc++); return SubReturn;
    }

    case kf_HopYLand_CB3E: {
        // @CB3E Resume descent at 2 px per step from 30 px above the saved takeoff position.
        fetch(m, 0xCB3E, 3);  m->a = nz(m, read8(m, indexed(m, kf_hopRise_041C, m->x, false)));
        fetch(m, 0xCB41, 2);  m->a = shift_left(m, m->a, false);
        fetch(m, 0xCB42, 2);  write8(m, 0x0000, m->a);
        fetch(m, 0xCB44, 3);  m->a = nz(m, read8(m, indexed(m, kf_hopStartY_0418, m->x, false)));
        fetch(m, 0xCB47, 2);  m->p |= Carry;
        fetch(m, 0xCB48, 2);  m->a = add_carry(m, (Byte)~0x1E);
        fetch(m, 0xCB4A, 2);  m->p &= ~Carry;
        fetch(m, 0xCB4B, 2);  m->a = add_carry(m, read8(m, 0x0000));
        fetch(m, 0xCB4D, 2);  write8(m, zp_index(m, kf_objY_00B0, m->x), m->a);
        fetch(m, 0xCB4F, 2);  read8(m, 0x100 + m->sp); m->pc = pull_pc(m);
        read8(m, m->pc++); return SubReturn;
    }

    case kf_CheckFragmentHits_CB50: {
        // @CB50 Set carry on fragment contact after charging Thomas 19 HP in Game A or 25 HP in Game B.
        fetch(m, 0xCB50, 2);  m->a = nz(m, read8(m, zp_index(m, 0x00AA, m->x)));
        fetch(m, 0xCB52, 2);  Byte rhs = 0x01; compare(m, m->a, rhs);
        fetch(m, 0xCB54, 2);  if (m->a != rhs) return branch(m, 0xCB56, 0xCBA2);
        return leave(m, 0xCB56, Fallthrough);
    }

    case 0xCB56: {
        fetch(m, 0xCB56, 3);  m->a = nz(m, read8(m, indexed(m, kf_fragmentActive_0430, m->x, false)));
        fetch(m, 0xCB59, 2);  if (m->p & Zero) return branch(m, 0xCB5B, 0xCBA2);
        return leave(m, 0xCB5B, Fallthrough);
    }

    case 0xCB5B: {
        fetch(m, 0xCB5B, 2);  m->a = nz(m, read8(m, zp_index(m, 0x0099, m->x)));
        fetch(m, 0xCB5D, 2);  write8(m, 0x000A, m->a);
        fetch(m, 0xCB5F, 3);  m->a = nz(m, read8(m, indexed(m, kf_fragmentY_0421, m->x, false)));
        fetch(m, 0xCB62, 2);  write8(m, 0x000B, m->a);
        fetch(m, 0xCB64, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0xCB66); read8(m, 0xCB66);
        return leave(m, kf_PointHitBox_C094, Call); /* resumes at 0xCB67 unless redirected */
    }

    case 0xCB67: {
        fetch(m, 0xCB67, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0xCB69); read8(m, 0xCB69);
        return leave(m, kf_CheckHitBox_C0F3, Call); /* resumes at 0xCB6A unless redirected */
    }

    case 0xCB6A: {
        fetch(m, 0xCB6A, 2);  if (m->p & Zero) return branch(m, 0xCB6C, 0xCBA2);
        return leave(m, 0xCB6C, Fallthrough);
    }

    case 0xCB6C: {
        fetch(m, 0xCB6C, 2);  m->a = nz(m, read8(m, kf_gameB_0053));
        fetch(m, 0xCB6E, 2);  if (m->p & Zero) return branch(m, 0xCB70, 0xCB74);
        return leave(m, 0xCB70, Fallthrough);
    }

    case 0xCB70: {
        fetch(m, 0xCB70, 2);  m->a = nz(m, 0x19);
        fetch(m, 0xCB72, 2);  if (!(m->p & Zero)) return branch(m, 0xCB74, 0xCB76);
        return leave(m, 0xCB74, Fallthrough);
    }

    case 0xCB74: {
        fetch(m, 0xCB74, 2);  m->a = nz(m, 0x13);
        return leave(m, 0xCB76, Fallthrough);
    }

    case 0xCB76: {
        fetch(m, 0xCB76, 3);  write8(m, kf_hitDamage_037A, m->a);
        fetch(m, 0xCB79, 2);  write8(m, 0x000A, m->x);
        fetch(m, 0xCB7B, 2);  m->x = nz(m, 0x06);
        fetch(m, 0xCB7D, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0xCB7F); read8(m, 0xCB7F);
        return leave(m, kf_DamageObject_C462, Call); /* resumes at 0xCB80 unless redirected */
    }

    case 0xCB80: {
        fetch(m, 0xCB80, 2);  m->x = nz(m, read8(m, 0x000A));
        fetch(m, 0xCB82, 3);  m->a = nz(m, read8(m, indexed(m, kf_fragmentY_0421, m->x, false)));
        fetch(m, 0xCB85, 2);  m->p &= ~Carry;
        fetch(m, 0xCB86, 2);  m->a = add_carry(m, 0x04);
        fetch(m, 0xCB88, 2);  write8(m, 0x0000, m->a);
        fetch(m, 0xCB8A, 2);  m->a = nz(m, read8(m, 0x0094));
        fetch(m, 0xCB8C, 2);  write8(m, 0x0001, m->a);
        fetch(m, 0xCB8E, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0xCB90); read8(m, 0xCB90);
        return leave(m, kf_SpawnHitSpark_C01F, Call); /* resumes at 0xCB91 unless redirected */
    }

    case 0xCB91: {
        fetch(m, 0xCB91, 3);  write8(m, kf_playerHit_0496, m->a);
        fetch(m, 0xCB94, 2);  m->a = shift_right(m, m->a, false);
        fetch(m, 0xCB95, 2);  write8(m, kf_playerWalk_0067, m->a);
        fetch(m, 0xCB97, 2);  m->a = nz(m, 0x01);
        fetch(m, 0xCB99, 3);  write8(m, indexed(m, kf_sparkAttr_03C9, m->y, true), m->a);
        fetch(m, 0xCB9C, 2);  m->a = nz(m, 0x01);
        fetch(m, 0xCB9E, 2);  write8(m, kf_noiseSfxQueue_00FC, m->a);
        fetch(m, 0xCBA0, 2);  m->p |= Carry;
        fetch(m, 0xCBA1, 2);  read8(m, 0x100 + m->sp); m->pc = pull_pc(m);
        read8(m, m->pc++); return SubReturn;
    }

    case 0xCBA2: {
        fetch(m, 0xCBA2, 2);  m->p &= ~Carry;
        fetch(m, 0xCBA3, 2);  read8(m, 0x100 + m->sp); m->pc = pull_pc(m);
        read8(m, m->pc++); return SubReturn;
    }

    case kf_AddScore_CBA4: {
        // @CBA4 Carry decimal digits right to left, keep the raw sum in the seventh byte and clear all pending digits.
        fetch(m, 0xCBA4, 2);  m->x = nz(m, 0x06);
        fetch(m, 0xCBA6, 2);  m->p &= ~Carry;
        return leave(m, 0xCBA7, Fallthrough);
    }

    case 0xCBA7: {
        fetch(m, 0xCBA7, 3);  m->a = nz(m, read8(m, indexed(m, kf_score_0530, m->x, false)));
        fetch(m, 0xCBAA, 3);  m->a = add_carry(m, read8(m, indexed(m, kf_scoreAdd_0520, m->x, false)));
        fetch(m, 0xCBAD, 3);  write8(m, indexed(m, kf_score_0530, m->x, true), m->a);
        fetch(m, 0xCBB0, 2);  m->x = nz(m, m->x - 1);
        fetch(m, 0xCBB1, 2);  if (m->p & Negative) return branch(m, 0xCBB3, 0xCBC4);
        return leave(m, 0xCBB3, Fallthrough);
    }

    case 0xCBB3: {
        fetch(m, 0xCBB3, 2);  m->p |= Carry;
        fetch(m, 0xCBB4, 2);  m->a = add_carry(m, (Byte)~0x0A);
        fetch(m, 0xCBB6, 2);  if (!(m->p & Carry)) return branch(m, 0xCBB8, 0xCBBE);
        return leave(m, 0xCBB8, Fallthrough);
    }

    case 0xCBB8: {
        fetch(m, 0xCBB8, 3);  write8(m, indexed(m, 0x0531, m->x, true), m->a);
        fetch(m, 0xCBBB, 2);  m->p |= Carry;
        fetch(m, 0xCBBC, 2);  if (m->p & Carry) return branch(m, 0xCBBE, 0xCBA7);
        return leave(m, 0xCBBE, Fallthrough);
    }

    case 0xCBBE: {
        fetch(m, 0xCBBE, 3);  write8(m, kf_scoreCarryDummy_0527, m->a);
        fetch(m, 0xCBC1, 2);  m->p &= ~Carry;
        fetch(m, 0xCBC2, 2);  if (!(m->p & Carry)) return branch(m, 0xCBC4, 0xCBA7);
        return leave(m, 0xCBC4, Fallthrough);
    }

    case 0xCBC4: {
        fetch(m, 0xCBC4, 2);  m->a = nz(m, 0x00);
        fetch(m, 0xCBC6, 2);  m->x = nz(m, 0x06);
        return leave(m, 0xCBC8, Fallthrough);
    }

    case 0xCBC8: {
        fetch(m, 0xCBC8, 3);  write8(m, indexed(m, kf_scoreAdd_0520, m->x, true), m->a);
        fetch(m, 0xCBCB, 2);  m->x = nz(m, m->x - 1);
        fetch(m, 0xCBCC, 2);  if (!(m->p & Negative)) return branch(m, 0xCBCE, 0xCBC8);
        return leave(m, 0xCBCE, Fallthrough);
    }

    case 0xCBCE: {
        fetch(m, 0xCBCE, 2);  read8(m, 0x100 + m->sp); m->pc = pull_pc(m);
        read8(m, m->pc++); return SubReturn;
    }

    case kf_PutScore_CBCF: {
        // @CBCF Send the six low digits to the player score display, omitting the high byte at $0530.
        fetch(m, 0xCBCF, 3);  m->y = nz(m, read8(m, kf_ppuBufLen_0300));
        fetch(m, 0xCBD2, 2);  m->y = nz(m, m->y + 1);
        fetch(m, 0xCBD3, 3);  m->a = nz(m, read8(m, kf_scorePpuHi_0528));
        fetch(m, 0xCBD6, 3);  write8(m, indexed(m, kf_ppuBufLen_0300, m->y, true), m->a);
        fetch(m, 0xCBD9, 2);  m->y = nz(m, m->y + 1);
        fetch(m, 0xCBDA, 3);  m->a = nz(m, read8(m, kf_scorePpuLo_0529));
        fetch(m, 0xCBDD, 3);  write8(m, indexed(m, kf_ppuBufLen_0300, m->y, true), m->a);
        fetch(m, 0xCBE0, 2);  m->y = nz(m, m->y + 1);
        fetch(m, 0xCBE1, 2);  m->a = nz(m, 0x06);
        fetch(m, 0xCBE3, 3);  write8(m, indexed(m, kf_ppuBufLen_0300, m->y, true), m->a);
        fetch(m, 0xCBE6, 2);  m->y = nz(m, m->y + 1);
        fetch(m, 0xCBE7, 2);  m->x = nz(m, 0x00);
        return leave(m, 0xCBE9, Fallthrough);
    }

    case 0xCBE9: {
        fetch(m, 0xCBE9, 3);  m->a = nz(m, read8(m, indexed(m, 0x0531, m->x, false)));
        fetch(m, 0xCBEC, 3);  write8(m, indexed(m, kf_ppuBufLen_0300, m->y, true), m->a);
        fetch(m, 0xCBEF, 2);  m->y = nz(m, m->y + 1);
        fetch(m, 0xCBF0, 2);  m->x = nz(m, m->x + 1);
        fetch(m, 0xCBF1, 2);  Byte rhs = 0x06; compare(m, m->x, rhs);
        fetch(m, 0xCBF3, 2);  if (m->x != rhs) return branch(m, 0xCBF5, 0xCBE9);
        return leave(m, 0xCBF5, Fallthrough);
    }

    case 0xCBF5: {
        fetch(m, 0xCBF5, 2);  m->a = nz(m, 0x00);
        fetch(m, 0xCBF7, 3);  write8(m, indexed(m, kf_ppuBufLen_0300, m->y, true), m->a);
        fetch(m, 0xCBFA, 2);  m->y = nz(m, m->y - 1);
        fetch(m, 0xCBFB, 3);  write8(m, kf_ppuBufLen_0300, m->y);
        fetch(m, 0xCBFE, 2);  read8(m, 0x100 + m->sp); m->pc = pull_pc(m);
        read8(m, m->pc++); return SubReturn;
    }

    case kf_UpdateTopScore_CBFF: {
        // @CBFF Compare all seven bytes from most significant to least and replace the Game A or B record only on a gain.
        fetch(m, 0xCBFF, 2);  m->x = nz(m, 0x00);
        fetch(m, 0xCC01, 2);  m->y = nz(m, 0x00);
        fetch(m, 0xCC03, 2);  m->a = nz(m, read8(m, kf_gameB_0053));
        fetch(m, 0xCC05, 2);  if (m->p & Zero) return branch(m, 0xCC07, 0xCC09);
        return leave(m, 0xCC07, Fallthrough);
    }

    case 0xCC07: {
        fetch(m, 0xCC07, 2);  m->y = nz(m, 0x07);
        return leave(m, 0xCC09, Fallthrough);
    }

    case 0xCC09: {
        fetch(m, 0xCC09, 3);  m->a = nz(m, read8(m, indexed(m, kf_score_0530, m->x, false)));
        fetch(m, 0xCC0C, 3);  Byte rhs = read8(m, indexed(m, kf_topScores_0510, m->y, false)); compare(m, m->a, rhs);
        fetch(m, 0xCC0F, 2);  if (m->a == rhs) return branch(m, 0xCC11, 0xCC15);
        return leave(m, 0xCC11, Fallthrough);
    }

    case 0xCC11: {
        fetch(m, 0xCC11, 2);  if (m->p & Carry) return branch(m, 0xCC13, 0xCC1C);
        return leave(m, 0xCC13, Fallthrough);
    }

    case 0xCC13: {
        fetch(m, 0xCC13, 2);  if (!(m->p & Carry)) return branch(m, 0xCC15, 0xCC30);
        return leave(m, 0xCC15, Fallthrough);
    }

    case 0xCC15: {
        fetch(m, 0xCC15, 2);  m->y = nz(m, m->y + 1);
        fetch(m, 0xCC16, 2);  m->x = nz(m, m->x + 1);
        fetch(m, 0xCC17, 2);  Byte rhs = 0x07; compare(m, m->x, rhs);
        fetch(m, 0xCC19, 2);  if (m->x != rhs) return branch(m, 0xCC1B, 0xCC09);
        return leave(m, 0xCC1B, Fallthrough);
    }

    case 0xCC1B: {
        fetch(m, 0xCC1B, 2);  read8(m, 0x100 + m->sp); m->pc = pull_pc(m);
        read8(m, m->pc++); return SubReturn;
    }

    case 0xCC1C: {
        fetch(m, 0xCC1C, 2);  m->x = nz(m, 0x06);
        fetch(m, 0xCC1E, 2);  m->y = nz(m, 0x06);
        fetch(m, 0xCC20, 2);  m->a = nz(m, read8(m, kf_gameB_0053));
        fetch(m, 0xCC22, 2);  if (m->p & Zero) return branch(m, 0xCC24, 0xCC26);
        return leave(m, 0xCC24, Fallthrough);
    }

    case 0xCC24: {
        fetch(m, 0xCC24, 2);  m->y = nz(m, 0x0D);
        return leave(m, 0xCC26, Fallthrough);
    }

    case 0xCC26: {
        fetch(m, 0xCC26, 3);  m->a = nz(m, read8(m, indexed(m, kf_score_0530, m->x, false)));
        fetch(m, 0xCC29, 3);  write8(m, indexed(m, kf_topScores_0510, m->y, true), m->a);
        fetch(m, 0xCC2C, 2);  m->y = nz(m, m->y - 1);
        fetch(m, 0xCC2D, 2);  m->x = nz(m, m->x - 1);
        fetch(m, 0xCC2E, 2);  if (!(m->p & Negative)) return branch(m, 0xCC30, 0xCC26);
        return leave(m, 0xCC30, Fallthrough);
    }

    case 0xCC30: {
        fetch(m, 0xCC30, 2);  read8(m, 0x100 + m->sp); m->pc = pull_pc(m);
        read8(m, m->pc++); return SubReturn;
    }

    case kf_PutTopScore_CC31: {
        // @CC31 Display only the low six digits of the high score for the selected game mode.
        fetch(m, 0xCC31, 2);  m->a = nz(m, 0x06);
        fetch(m, 0xCC33, 2);  write8(m, 0x0000, m->a);
        fetch(m, 0xCC35, 2);  m->x = nz(m, 0x00);
        fetch(m, 0xCC37, 2);  m->a = nz(m, read8(m, kf_gameB_0053));
        fetch(m, 0xCC39, 2);  if (m->p & Zero) return branch(m, 0xCC3B, 0xCC3D);
        return leave(m, 0xCC3B, Fallthrough);
    }

    case 0xCC3B: {
        fetch(m, 0xCC3B, 2);  m->x = nz(m, 0x07);
        return leave(m, 0xCC3D, Fallthrough);
    }

    case 0xCC3D: {
        fetch(m, 0xCC3D, 3);  m->y = nz(m, read8(m, kf_ppuBufLen_0300));
        fetch(m, 0xCC40, 2);  m->y = nz(m, m->y + 1);
        fetch(m, 0xCC41, 3);  m->a = nz(m, read8(m, kf_topScorePpuHi_052A));
        fetch(m, 0xCC44, 3);  write8(m, indexed(m, kf_ppuBufLen_0300, m->y, true), m->a);
        fetch(m, 0xCC47, 2);  m->y = nz(m, m->y + 1);
        fetch(m, 0xCC48, 3);  m->a = nz(m, read8(m, kf_topScorePpuLo_052B));
        fetch(m, 0xCC4B, 3);  write8(m, indexed(m, kf_ppuBufLen_0300, m->y, true), m->a);
        fetch(m, 0xCC4E, 2);  m->y = nz(m, m->y + 1);
        fetch(m, 0xCC4F, 2);  m->a = nz(m, 0x06);
        fetch(m, 0xCC51, 3);  write8(m, indexed(m, kf_ppuBufLen_0300, m->y, true), m->a);
        fetch(m, 0xCC54, 2);  m->y = nz(m, m->y + 1);
        return leave(m, 0xCC55, Fallthrough);
    }

    case 0xCC55: {
        fetch(m, 0xCC55, 3);  m->a = nz(m, read8(m, indexed(m, 0x0511, m->x, false)));
        fetch(m, 0xCC58, 3);  write8(m, indexed(m, kf_ppuBufLen_0300, m->y, true), m->a);
        fetch(m, 0xCC5B, 2);  m->y = nz(m, m->y + 1);
        fetch(m, 0xCC5C, 2);  m->x = nz(m, m->x + 1);
        fetch(m, 0xCC5D, 2);  { Word at = 0x0000; Byte old = modify(m, at); write8(m, at, nz(m, old - 1)); }
        fetch(m, 0xCC5F, 2);  if (!(m->p & Zero)) return branch(m, 0xCC61, 0xCC55);
        return leave(m, 0xCC61, Fallthrough);
    }

    case 0xCC61: {
        fetch(m, 0xCC61, 2);  m->a = nz(m, 0x00);
        fetch(m, 0xCC63, 3);  write8(m, indexed(m, kf_ppuBufLen_0300, m->y, true), m->a);
        fetch(m, 0xCC66, 2);  m->y = nz(m, m->y - 1);
        fetch(m, 0xCC67, 3);  write8(m, kf_ppuBufLen_0300, m->y);
        fetch(m, 0xCC6A, 2);  read8(m, 0x100 + m->sp); m->pc = pull_pc(m);
        read8(m, m->pc++); return SubReturn;
    }

    case kf_PutLives_CC6B: {
        // @CC6B Display reserve lives for the active player. Three lives show as two reserves and zero stays zero.
        fetch(m, 0xCC6B, 3);  m->y = nz(m, read8(m, kf_ppuBufLen_0300));
        fetch(m, 0xCC6E, 2);  m->a = nz(m, 0x20);
        fetch(m, 0xCC70, 3);  write8(m, indexed(m, kf_ppuBuffer_0301, m->y, true), m->a);
        fetch(m, 0xCC73, 2);  m->a = nz(m, 0xF1);
        fetch(m, 0xCC75, 3);  write8(m, indexed(m, 0x0302, m->y, true), m->a);
        fetch(m, 0xCC78, 2);  m->a = nz(m, 0x01);
        fetch(m, 0xCC7A, 3);  write8(m, indexed(m, 0x0303, m->y, true), m->a);
        fetch(m, 0xCC7D, 2);  m->x = nz(m, read8(m, kf_currentPlayer_0055));
        fetch(m, 0xCC7F, 2);  m->a = nz(m, read8(m, zp_index(m, kf_lives_005C, m->x)));
        fetch(m, 0xCC81, 2);  m->x = nz(m, m->a);
        fetch(m, 0xCC82, 2);  if (m->p & Zero) return branch(m, 0xCC84, 0xCC85);
        return leave(m, 0xCC84, Fallthrough);
    }

    case 0xCC84: {
        fetch(m, 0xCC84, 2);  m->x = nz(m, m->x - 1);
        return leave(m, 0xCC85, Fallthrough);
    }

    case 0xCC85: {
        fetch(m, 0xCC85, 2);  m->a = nz(m, m->x);
        fetch(m, 0xCC86, 3);  write8(m, indexed(m, 0x0304, m->y, true), m->a);
        fetch(m, 0xCC89, 2);  m->a = nz(m, m->y);
        fetch(m, 0xCC8A, 2);  m->p &= ~Carry;
        fetch(m, 0xCC8B, 2);  m->a = add_carry(m, 0x04);
        fetch(m, 0xCC8D, 3);  write8(m, kf_ppuBufLen_0300, m->a);
        fetch(m, 0xCC90, 2);  read8(m, 0x100 + m->sp); m->pc = pull_pc(m);
        read8(m, m->pc++); return SubReturn;
    }

    case kf_SetHudSprites_CC91: {
        // @CC91 Copy three fixed HUD sprite records into the sprite buffer starting at $020C.
        fetch(m, 0xCC91, 2);  m->x = nz(m, 0x0B);
        return leave(m, 0xCC93, Fallthrough);
    }

    case 0xCC93: {
        fetch(m, 0xCC93, 3);  m->a = nz(m, read8(m, indexed(m, kf_HudSprites_BD7E, m->x, false)));
        fetch(m, 0xCC96, 3);  write8(m, indexed(m, 0x020C, m->x, true), m->a);
        fetch(m, 0xCC99, 2);  m->x = nz(m, m->x - 1);
        fetch(m, 0xCC9A, 2);  if (!(m->p & Negative)) return branch(m, 0xCC9C, 0xCC93);
        return leave(m, 0xCC9C, Fallthrough);
    }

    case 0xCC9C: {
        fetch(m, 0xCC9C, 2);  read8(m, 0x100 + m->sp); m->pc = pull_pc(m);
        read8(m, m->pc++); return SubReturn;
    }

    case kf_HealthBonus_CC9D: {
        // @CC9D Spend 1 HP and queue 100 points or 1,000 points unless the subtraction went below zero.
        fetch(m, 0xCC9D, 2);  m->a = nz(m, 0x02);
        fetch(m, 0xCC9F, 2);  write8(m, kf_timerMode_006C, m->a);
        fetch(m, 0xCCA1, 2);  m->a = nz(m, 0x01);
        fetch(m, 0xCCA3, 3);  write8(m, kf_hitDamage_037A, m->a);
        fetch(m, 0xCCA6, 3);  m->a = nz(m, read8(m, kf_playerHealth_04A6));
        fetch(m, 0xCCA9, 2);  m->p |= Carry;
        fetch(m, 0xCCAA, 3);  m->a = add_carry(m, (Byte)~read8(m, kf_hitDamage_037A));
        fetch(m, 0xCCAD, 3);  write8(m, kf_playerHealth_04A6, m->a);
        fetch(m, 0xCCB0, 2);  if (m->p & Negative) return branch(m, 0xCCB2, kf_BonusDoneSec_CCC5);
        return leave(m, 0xCCB2, Fallthrough);
    }

    case 0xCCB2: {
        fetch(m, 0xCCB2, 3);  m->a = nz(m, read8(m, kf_bigHealthBonus_03B2));
        fetch(m, 0xCCB5, 2);  if (!(m->p & Zero)) return branch(m, 0xCCB7, 0xCCBE);
        return leave(m, 0xCCB7, Fallthrough);
    }

    case 0xCCB7: {
        fetch(m, 0xCCB7, 2);  m->a = nz(m, 0x01);
        fetch(m, 0xCCB9, 3);  write8(m, 0x0524, m->a);
        fetch(m, 0xCCBC, 2);  if (!(m->p & Zero)) return branch(m, 0xCCBE, 0xCCC3);
        return leave(m, 0xCCBE, Fallthrough);
    }

    case 0xCCBE: {
        fetch(m, 0xCCBE, 2);  m->a = nz(m, 0x01);
        fetch(m, 0xCCC0, 3);  write8(m, 0x0523, m->a);
        return leave(m, 0xCCC3, Fallthrough);
    }

    case 0xCCC3: {
        fetch(m, 0xCCC3, 2);  m->p &= ~Carry;
        fetch(m, 0xCCC4, 2);  read8(m, 0x100 + m->sp); m->pc = pull_pc(m);
        read8(m, m->pc++); return SubReturn;
    }

    case kf_BonusDoneSec_CCC5: {
        // @CCC5 Set carry on bonus underflow. Spending the last health point or timer tick still leaves carry clear.
        fetch(m, 0xCCC5, 2);  m->p |= Carry;
        fetch(m, 0xCCC6, 2);  read8(m, 0x100 + m->sp); m->pc = pull_pc(m);
        read8(m, m->pc++); return SubReturn;
    }

    case kf_TimeBonus_CCC7: {
        // @CCC7 Attempt up to eight clock ticks, adding 10 points and checking the high score after each paid tick.
        fetch(m, 0xCCC7, 2);  m->a = nz(m, 0x02);
        fetch(m, 0xCCC9, 2);  write8(m, kf_timerMode_006C, m->a);
        fetch(m, 0xCCCB, 2);  m->a = nz(m, 0x07);
        fetch(m, 0xCCCD, 2);  write8(m, 0x0000, m->a);
        return leave(m, 0xCCCF, Fallthrough);
    }

    case 0xCCCF: {
        fetch(m, 0xCCCF, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0xCCD1); read8(m, 0xCCD1);
        return leave(m, kf_DecFloorTime_C715, Call); /* resumes at 0xCCD2 unless redirected */
    }

    case 0xCCD2: {
        fetch(m, 0xCCD2, 3);  m->a = nz(m, read8(m, kf_timeOver_0368));
        fetch(m, 0xCCD5, 2);  if (!(m->p & Zero)) return branch(m, 0xCCD7, kf_BonusDoneSec_CCC5);
        return leave(m, 0xCCD7, Fallthrough);
    }

    case 0xCCD7: {
        fetch(m, 0xCCD7, 2);  m->a = nz(m, 0x01);
        fetch(m, 0xCCD9, 3);  write8(m, 0x0525, m->a);
        fetch(m, 0xCCDC, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0xCCDE); read8(m, 0xCCDE);
        return leave(m, kf_AddScore_CBA4, Call); /* resumes at 0xCCDF unless redirected */
    }

    case 0xCCDF: {
        fetch(m, 0xCCDF, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0xCCE1); read8(m, 0xCCE1);
        return leave(m, kf_UpdateTopScore_CBFF, Call); /* resumes at 0xCCE2 unless redirected */
    }

    case 0xCCE2: {
        fetch(m, 0xCCE2, 2);  { Word at = 0x0000; Byte old = modify(m, at); write8(m, at, nz(m, old - 1)); }
        fetch(m, 0xCCE4, 2);  if (!(m->p & Negative)) return branch(m, 0xCCE6, 0xCCCF);
        return leave(m, 0xCCE6, Fallthrough);
    }

    case 0xCCE6: {
        fetch(m, 0xCCE6, 2);  m->p &= ~Carry;
        fetch(m, 0xCCE7, 2);  read8(m, 0x100 + m->sp); m->pc = pull_pc(m);
        read8(m, m->pc++); return SubReturn;
    }

    case kf_CheckExtraLife_CCE8: {
        // @CCE8 Outside demos, grant one extra life per player when the ten-thousands digit is at least 5.
        fetch(m, 0xCCE8, 3);  m->a = nz(m, read8(m, kf_demoMode_0537));
        fetch(m, 0xCCEB, 2);  if (!(m->p & Zero)) return branch(m, 0xCCED, 0xCD04);
        return leave(m, 0xCCED, Fallthrough);
    }

    case 0xCCED: {
        fetch(m, 0xCCED, 2);  m->x = nz(m, read8(m, kf_currentPlayer_0055));
        fetch(m, 0xCCEF, 3);  m->a = nz(m, read8(m, indexed(m, kf_extraLifeGiven_052D, m->x, false)));
        fetch(m, 0xCCF2, 2);  if (!(m->p & Zero)) return branch(m, 0xCCF4, 0xCD04);
        return leave(m, 0xCCF4, Fallthrough);
    }

    case 0xCCF4: {
        fetch(m, 0xCCF4, 3);  m->a = nz(m, read8(m, 0x0532));
        fetch(m, 0xCCF7, 2);  Byte rhs = 0x05; compare(m, m->a, rhs);
        fetch(m, 0xCCF9, 2);  if (m->a < rhs) return branch(m, 0xCCFB, 0xCD04);
        return leave(m, 0xCCFB, Fallthrough);
    }

    case 0xCCFB: {
        fetch(m, 0xCCFB, 2);  m->a = nz(m, 0x01);
        fetch(m, 0xCCFD, 2);  write8(m, kf_sq2SfxQueue_00FE, m->a);
        fetch(m, 0xCCFF, 2);  { Word at = zp_index(m, kf_lives_005C, m->x); Byte old = modify(m, at); write8(m, at, nz(m, old + 1)); }
        fetch(m, 0xCD01, 3);  { Word at = indexed(m, kf_extraLifeGiven_052D, m->x, true); Byte old = modify(m, at); write8(m, at, nz(m, old + 1)); }
        return leave(m, 0xCD04, Fallthrough);
    }

    case 0xCD04: {
        fetch(m, 0xCD04, 2);  read8(m, 0x100 + m->sp); m->pc = pull_pc(m);
        read8(m, m->pc++); return SubReturn;
    }

    case kf_BlinkFloorMarker_CD05: {
        // @CD05 Flip the marker tile when the timer expires and queue a write to the current floor position every call.
        fetch(m, 0xCD05, 2);  m->y = nz(m, read8(m, kf_floor_005F));
        fetch(m, 0xCD07, 2);  m->a = nz(m, read8(m, kf_floorMarkerTimer_0047));
        fetch(m, 0xCD09, 2);  if (!(m->p & Zero)) return branch(m, 0xCD0B, 0xCD18);
        return leave(m, 0xCD0B, Fallthrough);
    }

    case 0xCD0B: {
        fetch(m, 0xCD0B, 2);  m->a = nz(m, read8(m, kf_floorMarkerBlink_0079));
        fetch(m, 0xCD0D, 2);  m->a = nz(m, m->a ^ 0x01);
        fetch(m, 0xCD0F, 2);  write8(m, kf_floorMarkerBlink_0079, m->a);
        fetch(m, 0xCD11, 2);  m->a = nz(m, 0x02);
        fetch(m, 0xCD13, 2);  write8(m, kf_floorMarkerTimer_0047, m->a);
        fetch(m, 0xCD15, 3);  return leave(m, 0xCD26, Jump);
    }

    case 0xCD18: {
        fetch(m, 0xCD18, 2);
        fetch(m, 0xCD19, 2);  m->a = nz(m, read8(m, kf_floorMarkerBlink_0079));
        fetch(m, 0xCD1B, 2);  m->a = nz(m, m->a | 0x00);
        fetch(m, 0xCD1D, 2);  write8(m, kf_floorMarkerBlink_0079, m->a);
        fetch(m, 0xCD1F, 2);  m->a = nz(m, 0x02);
        fetch(m, 0xCD21, 2);  write8(m, 0x0000, m->a);
        fetch(m, 0xCD23, 2);
        fetch(m, 0xCD24, 2);
        fetch(m, 0xCD25, 2);
        return leave(m, 0xCD26, Fallthrough);
    }

    case 0xCD26: {
        fetch(m, 0xCD26, 3);  m->a = nz(m, read8(m, indexed(m, kf_FloorMarkerLo_BD8A, m->y, false)));
        fetch(m, 0xCD29, 2);  write8(m, 0x0001, m->a);
        fetch(m, 0xCD2B, 3);  m->a = nz(m, read8(m, indexed(m, kf_FloorMarkerHi_BD8F, m->y, false)));
        fetch(m, 0xCD2E, 2);  write8(m, 0x0002, m->a);
        fetch(m, 0xCD30, 2);  m->y = nz(m, 0x00);
        fetch(m, 0xCD32, 3);  m->x = nz(m, read8(m, kf_ppuBufLen_0300));
        fetch(m, 0xCD35, 2);  m->a = nz(m, read8(m, indexed(m, pointer(m, 0x0001), m->y, false)));
        fetch(m, 0xCD37, 3);  write8(m, indexed(m, kf_ppuBuffer_0301, m->x, true), m->a);
        fetch(m, 0xCD3A, 2);  m->y = nz(m, m->y + 1);
        fetch(m, 0xCD3B, 2);  m->x = nz(m, m->x + 1);
        fetch(m, 0xCD3C, 2);  m->a = nz(m, read8(m, indexed(m, pointer(m, 0x0001), m->y, false)));
        fetch(m, 0xCD3E, 3);  write8(m, indexed(m, kf_ppuBuffer_0301, m->x, true), m->a);
        fetch(m, 0xCD41, 2);  m->x = nz(m, m->x + 1);
        fetch(m, 0xCD42, 2);  m->a = nz(m, 0x01);
        fetch(m, 0xCD44, 3);  write8(m, indexed(m, kf_ppuBuffer_0301, m->x, true), m->a);
        fetch(m, 0xCD47, 2);  m->x = nz(m, m->x + 1);
        fetch(m, 0xCD48, 2);  m->y = nz(m, read8(m, kf_floorMarkerBlink_0079));
        fetch(m, 0xCD4A, 3);  m->a = nz(m, read8(m, indexed(m, kf_FloorMarkerTiles_BD9E, m->y, false)));
        fetch(m, 0xCD4D, 3);  write8(m, indexed(m, kf_ppuBuffer_0301, m->x, true), m->a);
        fetch(m, 0xCD50, 2);  m->x = nz(m, m->x + 1);
        fetch(m, 0xCD51, 2);  m->a = nz(m, 0x00);
        fetch(m, 0xCD53, 3);  write8(m, indexed(m, kf_ppuBuffer_0301, m->x, true), m->a);
        fetch(m, 0xCD56, 3);  write8(m, kf_ppuBufLen_0300, m->x);
        fetch(m, 0xCD59, 2);  read8(m, 0x100 + m->sp); m->pc = pull_pc(m);
        read8(m, m->pc++); return SubReturn;
    }

    case kf_CheckBoss5Hits_CD5A: {
        // @CD5A Mr. X tests contact on step 2 of phases 2 through 5 and replaces pending damage with his own.
        fetch(m, 0xCD5A, 2);  m->a = nz(m, read8(m, 0x008C));
        fetch(m, 0xCD5C, 2);  Byte rhs = 0x07; compare(m, m->a, rhs);
        fetch(m, 0xCD5E, 2);  if (m->a == rhs) return branch(m, 0xCD60, 0xCD61);
        return leave(m, 0xCD60, Fallthrough);
    }

    case 0xCD60: {
        fetch(m, 0xCD60, 2);  read8(m, 0x100 + m->sp); m->pc = pull_pc(m);
        read8(m, m->pc++); return SubReturn;
    }

    case 0xCD61: {
        fetch(m, 0xCD61, 2);  m->a = nz(m, read8(m, kf_bossPhase_007B));
        fetch(m, 0xCD63, 2);  Byte rhs = 0x02; compare(m, m->a, rhs);
        fetch(m, 0xCD65, 2);  if (m->a < rhs) return branch(m, 0xCD67, 0xCDD7);
        return leave(m, 0xCD67, Fallthrough);
    }

    case 0xCD67: {
        fetch(m, 0xCD67, 2);  Byte rhs = 0x06; compare(m, m->a, rhs);
        fetch(m, 0xCD69, 2);  if (m->a >= rhs) return branch(m, 0xCD6B, 0xCDD7);
        return leave(m, 0xCD6B, Fallthrough);
    }

    case 0xCD6B: {
        fetch(m, 0xCD6B, 2);  m->a = nz(m, read8(m, kf_bossStep_007A));
        fetch(m, 0xCD6D, 2);  Byte rhs = 0x02; compare(m, m->a, rhs);
        fetch(m, 0xCD6F, 2);  if (m->a != rhs) return branch(m, 0xCD71, 0xCDD7);
        return leave(m, 0xCD71, Fallthrough);
    }

    case 0xCD71: {
        fetch(m, 0xCD71, 2);  m->y = nz(m, read8(m, kf_bossPhase_007B));
        fetch(m, 0xCD73, 2);  m->y = nz(m, m->y - 1);
        fetch(m, 0xCD74, 2);  m->y = nz(m, m->y - 1);
        fetch(m, 0xCD75, 2);  m->a = nz(m, read8(m, 0x0093));
        fetch(m, 0xCD77, 2);  m->p &= ~Carry;
        fetch(m, 0xCD78, 3);  m->a = add_carry(m, read8(m, indexed(m, kf_Boss5BoxLeft_BDA8, m->y, false)));
        fetch(m, 0xCD7B, 2);  write8(m, 0x0000, m->a);
        fetch(m, 0xCD7D, 3);  m->a = nz(m, read8(m, indexed(m, kf_Boss5BoxTop_BDA0, m->y, false)));
        fetch(m, 0xCD80, 2);  write8(m, 0x0001, m->a);
        fetch(m, 0xCD82, 2);  m->a = nz(m, read8(m, 0x0000));
        fetch(m, 0xCD84, 2);  m->p &= ~Carry;
        fetch(m, 0xCD85, 3);  m->a = add_carry(m, read8(m, indexed(m, kf_Boss5BoxRight_BDAC, m->y, false)));
        fetch(m, 0xCD88, 2);  write8(m, 0x0002, m->a);
        fetch(m, 0xCD8A, 3);  m->a = nz(m, read8(m, indexed(m, kf_Boss5BoxBottom_BDA4, m->y, false)));
        fetch(m, 0xCD8D, 2);  write8(m, 0x0003, m->a);
        fetch(m, 0xCD8F, 2);  write8(m, 0x000A, m->y);
        fetch(m, 0xCD91, 2);  m->x = nz(m, 0x04);
        fetch(m, 0xCD93, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0xCD95); read8(m, 0xCD95);
        return leave(m, kf_PlayerBodyBox_C0B6, Call); /* resumes at 0xCD96 unless redirected */
    }

    case 0xCD96: {
        fetch(m, 0xCD96, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0xCD98); read8(m, 0xCD98);
        return leave(m, kf_CheckHitBox_C0F3, Call); /* resumes at 0xCD99 unless redirected */
    }

    case 0xCD99: {
        fetch(m, 0xCD99, 2);  if (m->p & Zero) return branch(m, 0xCD9B, 0xCDD7);
        return leave(m, 0xCD9B, Fallthrough);
    }

    case 0xCD9B: {
        fetch(m, 0xCD9B, 3);  m->a = nz(m, read8(m, kf_hitThisFrame_04B5));
        fetch(m, 0xCD9E, 2);  if (!(m->p & Zero)) return branch(m, 0xCDA0, 0xCD60);
        return leave(m, 0xCDA0, Fallthrough);
    }

    case 0xCDA0: {
        fetch(m, 0xCDA0, 2);  m->y = nz(m, read8(m, 0x008C));
        fetch(m, 0xCDA2, 2);  m->a = nz(m, read8(m, kf_gameB_0053));
        fetch(m, 0xCDA4, 2);  if (!(m->p & Zero)) return branch(m, 0xCDA6, 0xCDAB);
        return leave(m, 0xCDA6, Fallthrough);
    }

    case 0xCDA6: {
        fetch(m, 0xCDA6, 2);  m->a = nz(m, m->y);
        fetch(m, 0xCDA7, 2);  m->p &= ~Carry;
        fetch(m, 0xCDA8, 2);  m->a = add_carry(m, 0x12);
        fetch(m, 0xCDAA, 2);  m->y = nz(m, m->a);
        return leave(m, 0xCDAB, Fallthrough);
    }

    case 0xCDAB: {
        fetch(m, 0xCDAB, 3);  m->a = nz(m, read8(m, indexed(m, kf_EnemyDamage_BC34, m->y, false)));
        fetch(m, 0xCDAE, 3);  write8(m, kf_hitDamage_037A, m->a);
        fetch(m, 0xCDB1, 2);  m->y = nz(m, read8(m, 0x000A));
        fetch(m, 0xCDB3, 3);  m->a = nz(m, read8(m, indexed(m, kf_Boss5BoxTop_BDA0, m->y, false)));
        fetch(m, 0xCDB6, 2);  write8(m, 0x0000, m->a);
        fetch(m, 0xCDB8, 2);  m->a = nz(m, read8(m, 0x0094));
        fetch(m, 0xCDBA, 2);  m->p |= Carry;
        fetch(m, 0xCDBB, 2);  m->a = add_carry(m, (Byte)~0x04);
        fetch(m, 0xCDBD, 2);  write8(m, 0x0001, m->a);
        fetch(m, 0xCDBF, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0xCDC1); read8(m, 0xCDC1);
        return leave(m, kf_SpawnHitSpark_C01F, Call); /* resumes at 0xCDC2 unless redirected */
    }

    case 0xCDC2: {
        fetch(m, 0xCDC2, 3);  write8(m, kf_playerHit_0496, m->a);
        fetch(m, 0xCDC5, 3);  write8(m, kf_hitThisFrame_04B5, m->a);
        fetch(m, 0xCDC8, 2);  m->a = shift_right(m, m->a, false);
        fetch(m, 0xCDC9, 2);  write8(m, kf_playerWalk_0067, m->a);
        fetch(m, 0xCDCB, 2);  m->a = nz(m, 0x01);
        fetch(m, 0xCDCD, 3);  write8(m, indexed(m, kf_sparkAttr_03C9, m->y, true), m->a);
        fetch(m, 0xCDD0, 2);  write8(m, kf_noiseSfxQueue_00FC, m->a);
        fetch(m, 0xCDD2, 2);  m->x = nz(m, 0x06);
        fetch(m, 0xCDD4, 3);  return leave(m, kf_DamageObject_C462, Jump);
    }

    case 0xCDD7: {
        fetch(m, 0xCDD7, 2);  m->a = nz(m, 0x00);
        fetch(m, 0xCDD9, 3);  write8(m, kf_hitThisFrame_04B5, m->a);
        fetch(m, 0xCDDC, 2);  read8(m, 0x100 + m->sp); m->pc = pull_pc(m);
        read8(m, m->pc++); return SubReturn;
    }

    case kf_Boss1Handler_CFA0: {
        // @CFA0 A hit on step 3 pushes the staff fighter back 14 px before the position clamp and counterattack.
        fetch(m, 0xCFA0, 3);  m->a = nz(m, read8(m, 0x0495));
        fetch(m, 0xCFA3, 2);  if (m->p & Zero) return branch(m, 0xCFA5, kf_BossFight_CFCC);
        return leave(m, 0xCFA5, Fallthrough);
    }

    case 0xCFA5: {
        fetch(m, 0xCFA5, 2);  m->a = nz(m, 0x00);
        fetch(m, 0xCFA7, 3);  write8(m, 0x0495, m->a);
        fetch(m, 0xCFAA, 2);  m->a = nz(m, read8(m, kf_bossStep_007A));
        fetch(m, 0xCFAC, 2);  Byte rhs = 0x03; compare(m, m->a, rhs);
        fetch(m, 0xCFAE, 2);  if (m->a != rhs) return branch(m, 0xCFB0, 0xCFC9);
        return leave(m, 0xCFB0, Fallthrough);
    }

    case 0xCFB0: {
        fetch(m, 0xCFB0, 2);  m->y = nz(m, 0xF2);
        fetch(m, 0xCFB2, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0xCFB4); read8(m, 0xCFB4);
        return leave(m, kf_AddObjWorldXY_B21F, Call); /* resumes at 0xCFB5 unless redirected */
    }

    case 0xCFB5: {
        fetch(m, 0xCFB5, 2);  m->a = nz(m, read8(m, 0x00E4));
        fetch(m, 0xCFB7, 2);  if (!(m->p & Zero)) return branch(m, 0xCFB9, 0xCFC1);
        return leave(m, 0xCFB9, Fallthrough);
    }

    case 0xCFB9: {
        fetch(m, 0xCFB9, 2);  m->a = nz(m, 0x70);
        fetch(m, 0xCFBB, 2);  Byte rhs = read8(m, 0x00D3); compare(m, m->a, rhs);
        fetch(m, 0xCFBD, 2);  if (m->a < rhs) return branch(m, 0xCFBF, 0xCFC1);
        return leave(m, 0xCFBF, Fallthrough);
    }

    case 0xCFBF: {
        fetch(m, 0xCFBF, 2);  write8(m, 0x00D3, m->a);
        return leave(m, 0xCFC1, Fallthrough);
    }

    case 0xCFC1: {
        fetch(m, 0xCFC1, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0xCFC3); read8(m, 0xCFC3);
        return leave(m, kf_BossCounterAttack_D103, Call); /* resumes at 0xCFC4 unless redirected */
    }

    case 0xCFC4: {
        fetch(m, 0xCFC4, 2);  m->a = nz(m, 0x1C);
        fetch(m, 0xCFC6, 2);  write8(m, 0x0030, m->a);
        fetch(m, 0xCFC8, 2);  read8(m, 0x100 + m->sp); m->pc = pull_pc(m);
        read8(m, m->pc++); return SubReturn;
    }

    case 0xCFC9: {
        fetch(m, 0xCFC9, 3);  return leave(m, kf_BossCounterAttack_D103, Jump);
    }

    case kf_BossFight_CFCC: {
        // @CFCC Phase 0 approaches and phase 1 retreats. Later phases count down attack steps as the delay expires.
        fetch(m, 0xCFCC, 2);  m->a = nz(m, read8(m, kf_bossPhase_007B));
        fetch(m, 0xCFCE, 2);  if (m->p & Zero) return branch(m, 0xCFD0, 0xCFD7);
        return leave(m, 0xCFD0, Fallthrough);
    }

    case 0xCFD0: {
        fetch(m, 0xCFD0, 2);  Byte rhs = 0x02; compare(m, m->a, rhs);
        fetch(m, 0xCFD2, 2);  if (m->a >= rhs) return branch(m, 0xCFD4, 0xCFDD);
        return leave(m, 0xCFD4, Fallthrough);
    }

    case 0xCFD4: {
        fetch(m, 0xCFD4, 3);  return leave(m, kf_BossBackOff_D569, Jump);
    }

    case 0xCFD7: {
        fetch(m, 0xCFD7, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0xCFD9); read8(m, 0xCFD9);
        return leave(m, kf_BossApproach_D505, Call); /* resumes at 0xCFDA unless redirected */
    }

    case 0xCFDA: {
        fetch(m, 0xCFDA, 2);  if (m->p & Carry) return branch(m, 0xCFDC, kf_BossStartAttack_CFEF);
        return leave(m, 0xCFDC, Fallthrough);
    }

    case 0xCFDC: {
        fetch(m, 0xCFDC, 2);  read8(m, 0x100 + m->sp); m->pc = pull_pc(m);
        read8(m, m->pc++); return SubReturn;
    }

    case 0xCFDD: {
        fetch(m, 0xCFDD, 2);  m->a = nz(m, read8(m, 0x0030));
        fetch(m, 0xCFDF, 2);  if (!(m->p & Zero)) return branch(m, 0xCFE1, kf_BossFightDone_D038);
        return leave(m, 0xCFE1, Fallthrough);
    }

    case 0xCFE1: {
        fetch(m, 0xCFE1, 2);  { Word at = 0x00BC; Byte old = modify(m, at); write8(m, at, nz(m, old - 1)); }
        fetch(m, 0xCFE3, 2);  { Word at = kf_bossStep_007A; Byte old = modify(m, at); write8(m, at, nz(m, old - 1)); }
        fetch(m, 0xCFE5, 2);  if (!(m->p & Negative)) return branch(m, 0xCFE7, kf_BossAttackStepTime_CFFD);
        return leave(m, 0xCFE7, Fallthrough);
    }

    case 0xCFE7: {
        fetch(m, 0xCFE7, 2);  write8(m, kf_bossStep_007A, m->a);
        fetch(m, 0xCFE9, 2);  write8(m, 0x00BC, m->a);
        fetch(m, 0xCFEB, 2);  { Word at = kf_bossAttacksLeft_007C; Byte old = modify(m, at); write8(m, at, nz(m, old - 1)); }
        fetch(m, 0xCFED, 2);  if (m->p & Zero) return branch(m, kf_BossStartAttack_CFEF, kf_BossEndAttacks_D039);
        return leave(m, kf_BossStartAttack_CFEF, Fallthrough);
    }

    case kf_BossStartAttack_CFEF: {
        // @CFEF The staff fighter and Giant take the phase from Y and start ordinary attacks at stage 2.
        fetch(m, 0xCFEF, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0xCFF1); read8(m, 0xCFF1);
        return leave(m, kf_ChooseBossAttack_D5CE, Call); /* resumes at 0xCFF2 unless redirected */
    }

    case 0xCFF2: {
        fetch(m, 0xCFF2, 2);  write8(m, kf_bossPhase_007B, m->y);
        fetch(m, 0xCFF4, 2);  m->a = nz(m, 0x02);
        return leave(m, kf_BossSetAttack_CFF6, Fallthrough);
    }

    case kf_BossSetAttack_CFF6: {
        // @CFF6 A sets the stage while Y selects the pose, so a counter can change the pose without changing the phase.
        fetch(m, 0xCFF6, 2);  write8(m, kf_bossStep_007A, m->a);
        fetch(m, 0xCFF8, 3);  m->a = nz(m, read8(m, indexed(m, kf_BossAttackPoses_CE0E, m->y, false)));
        fetch(m, 0xCFFB, 2);  write8(m, 0x00BC, m->a);
        return leave(m, kf_BossAttackStepTime_CFFD, Fallthrough);
    }

    case kf_BossAttackStepTime_CFFD: {
        // @CFFD Cap difficulty at index 2 for timing, then handle the stage 2 windup separately.
        fetch(m, 0xCFFD, 2);  m->a = nz(m, read8(m, kf_difficulty_00BE));
        fetch(m, 0xCFFF, 2);  Byte rhs = 0x02; compare(m, m->a, rhs);
        fetch(m, 0xD001, 2);  if (m->a < rhs) return branch(m, 0xD003, 0xD005);
        return leave(m, 0xD003, Fallthrough);
    }

    case 0xD003: {
        fetch(m, 0xD003, 2);  m->a = nz(m, 0x02);
        return leave(m, 0xD005, Fallthrough);
    }

    case 0xD005: {
        fetch(m, 0xD005, 2);  m->a = shift_left(m, m->a, false);
        fetch(m, 0xD006, 2);  m->a = shift_left(m, m->a, false);
        fetch(m, 0xD007, 2);  m->x = nz(m, read8(m, kf_bossStep_007A));
        fetch(m, 0xD009, 2);  Byte rhs = 0x02; compare(m, m->x, rhs);
        fetch(m, 0xD00B, 2);  if (m->x != rhs) return branch(m, 0xD00D, 0xD020);
        return leave(m, 0xD00D, Fallthrough);
    }

    case 0xD00D: {
        fetch(m, 0xD00D, 2);  Byte rhs = 0x00; compare(m, m->a, rhs);
        fetch(m, 0xD00F, 2);  if (m->a == rhs) return branch(m, 0xD011, 0xD013);
        return leave(m, 0xD011, Fallthrough);
    }

    case 0xD011: {
        fetch(m, 0xD011, 2);  m->a = nz(m, 0x04);
        return leave(m, 0xD013, Fallthrough);
    }

    case 0xD013: {
        fetch(m, 0xD013, 2);  m->p &= ~Carry;
        fetch(m, 0xD014, 2);  m->a = add_carry(m, 0x0C);
        fetch(m, 0xD016, 2);  write8(m, 0x0001, m->a);
        // @D018 The low two bits of $1A give the first-loop Giant a windup of 19, 20, 22 or 21 updates in that order.
        fetch(m, 0xD018, 2);  m->a = nz(m, read8(m, 0x001A));
        fetch(m, 0xD01A, 2);  m->a = nz(m, m->a & 0x03);
        fetch(m, 0xD01C, 2);  m->a = nz(m, m->a | read8(m, 0x0001));
        fetch(m, 0xD01E, 2);  if (!(m->p & Zero)) return branch(m, 0xD020, 0xD022);
        return leave(m, 0xD020, Fallthrough);
    }

    case 0xD020: {
        fetch(m, 0xD020, 2);  m->a = nz(m, m->a | read8(m, kf_bossStep_007A));
        return leave(m, 0xD022, Fallthrough);
    }

    case 0xD022: {
        fetch(m, 0xD022, 2);  m->y = nz(m, m->a);
        fetch(m, 0xD023, 2);  m->a = nz(m, read8(m, kf_floor_005F));
        fetch(m, 0xD025, 2);  if (m->p & Zero) return branch(m, 0xD027, 0xD02C);
        return leave(m, 0xD027, Fallthrough);
    }

    case 0xD027: {
        fetch(m, 0xD027, 3);  m->a = nz(m, read8(m, indexed(m, kf_BossAttackTime_CE6E, m->y, false)));
        fetch(m, 0xD02A, 2);  if (!(m->p & Zero)) return branch(m, 0xD02C, 0xD02F);
        return leave(m, 0xD02C, Fallthrough);
    }

    case 0xD02C: {
        fetch(m, 0xD02C, 3);  m->a = nz(m, read8(m, indexed(m, kf_Boss1AttackTime_CDFA, m->y, false)));
        return leave(m, 0xD02F, Fallthrough);
    }

    case 0xD02F: {
        fetch(m, 0xD02F, 2);  write8(m, 0x0030, m->a);
        fetch(m, 0xD031, 2);  m->x = nz(m, m->x - 1);
        fetch(m, 0xD032, 2);  if (!(m->p & Zero)) return branch(m, 0xD034, kf_BossFightDone_D038);
        return leave(m, 0xD034, Fallthrough);
    }

    case 0xD034: {
        fetch(m, 0xD034, 2);  m->a = nz(m, 0x02);
        fetch(m, 0xD036, 2);  write8(m, kf_noiseSfxQueue_00FC, m->a);
        return leave(m, kf_BossFightDone_D038, Fallthrough);
    }

    case kf_BossFightDone_D038: {
        // @D038 Keep the current stage until $30 expires. Only entry into stage 1 queues noise effect 2.
        fetch(m, 0xD038, 2);  read8(m, 0x100 + m->sp); m->pc = pull_pc(m);
        read8(m, m->pc++); return SubReturn;
    }

    case kf_BossEndAttacks_D039: {
        // @D039 After the last attack, use difficulty and the low two bits of $1A to time the retreat.
        fetch(m, 0xD039, 3);  return leave(m, kf_StartBossBackOff_D5A9, Jump);
    }

    case kf_Boss2Handler_D03C: {
        // @D03C The first hit opens a 16-update window. A second hit can push the thrower 16 px right, up to $0690 on page 6.
        fetch(m, 0xD03C, 3);  m->a = nz(m, read8(m, 0x0495));
        fetch(m, 0xD03F, 2);  if (m->p & Zero) return branch(m, 0xD041, 0xD073);
        return leave(m, 0xD041, Fallthrough);
    }

    case 0xD041: {
        fetch(m, 0xD041, 2);  m->a = nz(m, 0x00);
        fetch(m, 0xD043, 3);  write8(m, 0x0495, m->a);
        fetch(m, 0xD046, 2);  m->a = nz(m, read8(m, kf_bossHitWindow_0032));
        fetch(m, 0xD048, 2);  if (m->p & Zero) return branch(m, 0xD04A, 0xD06A);
        return leave(m, 0xD04A, Fallthrough);
    }

    case 0xD04A: {
        fetch(m, 0xD04A, 3);  m->a = nz(m, read8(m, kf_bossHitAgain_039A));
        fetch(m, 0xD04D, 2);  if (m->p & Zero) return branch(m, 0xD04F, 0xD073);
        return leave(m, 0xD04F, Fallthrough);
    }

    case 0xD04F: {
        fetch(m, 0xD04F, 2);  m->a = nz(m, 0x00);
        fetch(m, 0xD051, 3);  write8(m, kf_bossHitAgain_039A, m->a);
        fetch(m, 0xD054, 2);  m->y = nz(m, 0x10);
        fetch(m, 0xD056, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0xD058); read8(m, 0xD058);
        return leave(m, kf_AddObjWorldXY_B21F, Call); /* resumes at 0xD059 unless redirected */
    }

    case 0xD059: {
        fetch(m, 0xD059, 2);  m->a = nz(m, read8(m, 0x00E4));
        fetch(m, 0xD05B, 2);  Byte rhs = 0x06; compare(m, m->a, rhs);
        fetch(m, 0xD05D, 2);  if (m->a != rhs) return branch(m, 0xD05F, 0xD073);
        return leave(m, 0xD05F, Fallthrough);
    }

    case 0xD05F: {
        fetch(m, 0xD05F, 2);  m->a = nz(m, 0x90);
        fetch(m, 0xD061, 2);  Byte rhs = read8(m, 0x00D3); compare(m, m->a, rhs);
        fetch(m, 0xD063, 2);  if (m->a >= rhs) return branch(m, 0xD065, 0xD073);
        return leave(m, 0xD065, Fallthrough);
    }

    case 0xD065: {
        fetch(m, 0xD065, 2);  write8(m, 0x00D3, m->a);
        fetch(m, 0xD067, 3);  return leave(m, 0xD073, Jump);
    }

    case 0xD06A: {
        fetch(m, 0xD06A, 2);  m->a = nz(m, 0x10);
        fetch(m, 0xD06C, 2);  write8(m, kf_bossHitWindow_0032, m->a);
        fetch(m, 0xD06E, 2);  m->a = nz(m, 0x01);
        fetch(m, 0xD070, 3);  write8(m, kf_bossHitAgain_039A, m->a);
        return leave(m, 0xD073, Fallthrough);
    }

    case 0xD073: {
        fetch(m, 0xD073, 2);  m->a = nz(m, read8(m, kf_bossPhase_007B));
        fetch(m, 0xD075, 2);  if (m->p & Zero) return branch(m, 0xD077, 0xD07E);
        return leave(m, 0xD077, Fallthrough);
    }

    case 0xD077: {
        fetch(m, 0xD077, 2);  Byte rhs = 0x02; compare(m, m->a, rhs);
        fetch(m, 0xD079, 2);  if (m->a >= rhs) return branch(m, 0xD07B, 0xD084);
        return leave(m, 0xD07B, Fallthrough);
    }

    case 0xD07B: {
        fetch(m, 0xD07B, 3);  return leave(m, kf_BossBackOff_D569, Jump);
    }

    case 0xD07E: {
        fetch(m, 0xD07E, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0xD080); read8(m, 0xD080);
        return leave(m, kf_BossApproach_D505, Call); /* resumes at 0xD081 unless redirected */
    }

    case 0xD081: {
        fetch(m, 0xD081, 2);  if (m->p & Carry) return branch(m, 0xD083, 0xD0BC);
        return leave(m, 0xD083, Fallthrough);
    }

    case 0xD083: {
        fetch(m, 0xD083, 2);  read8(m, 0x100 + m->sp); m->pc = pull_pc(m);
        read8(m, m->pc++); return SubReturn;
    }

    case 0xD084: {
        fetch(m, 0xD084, 3);  m->a = nz(m, read8(m, kf_boomerangState_03F8));
        fetch(m, 0xD087, 3);  m->a = nz(m, m->a | read8(m, 0x03F9));
        fetch(m, 0xD08A, 2);  if (!(m->p & Zero)) return branch(m, 0xD08C, 0xD0C9);
        return leave(m, 0xD08C, Fallthrough);
    }

    case 0xD08C: {
        fetch(m, 0xD08C, 2);  m->a = nz(m, read8(m, 0x0044));
        fetch(m, 0xD08E, 2);  if (!(m->p & Zero)) return branch(m, 0xD090, 0xD0D4);
        return leave(m, 0xD090, Fallthrough);
    }

    case 0xD090: {
        fetch(m, 0xD090, 3);  m->a = nz(m, read8(m, kf_bossAttackWait_0420));
        fetch(m, 0xD093, 2);  if (!(m->p & Zero)) return branch(m, 0xD095, 0xD0BC);
        return leave(m, 0xD095, Fallthrough);
    }

    case 0xD095: {
        fetch(m, 0xD095, 2);  m->x = nz(m, 0x05);
        fetch(m, 0xD097, 3);  m->a = nz(m, read8(m, indexed(m, kf_objDistanceHi_04E3, m->x, false)));
        fetch(m, 0xD09A, 2);  if (!(m->p & Zero)) return branch(m, 0xD09C, 0xD0DF);
        return leave(m, 0xD09C, Fallthrough);
    }

    case 0xD09C: {
        fetch(m, 0xD09C, 3);  m->a = nz(m, read8(m, indexed(m, kf_objDistance_04DC, m->x, false)));
        fetch(m, 0xD09F, 3);  Byte rhs = read8(m, indexed(m, kf_BossAttackRange_CDEC, m->y, false)); compare(m, m->a, rhs);
        fetch(m, 0xD0A2, 2);  if (m->a >= rhs) return branch(m, 0xD0A4, 0xD0DF);
        return leave(m, 0xD0A4, Fallthrough);
    }

    case 0xD0A4: {
        fetch(m, 0xD0A4, 2);  m->a = nz(m, read8(m, 0x001A));
        fetch(m, 0xD0A6, 2);  m->a = nz(m, m->a & 0x03);
        fetch(m, 0xD0A8, 2);  m->y = nz(m, m->a);
        fetch(m, 0xD0A9, 3);  m->a = nz(m, read8(m, indexed(m, kf_BoomerangDelay_CE24, m->y, false)));
        fetch(m, 0xD0AC, 2);  write8(m, 0x0044, m->a);
        fetch(m, 0xD0AE, 2);  m->a = nz(m, 0x02);
        fetch(m, 0xD0B0, 2);  write8(m, 0x00BC, m->a);
        fetch(m, 0xD0B2, 2);  { Word at = kf_bossAttacksLeft_007C; Byte old = modify(m, at); write8(m, at, nz(m, old - 1)); }
        fetch(m, 0xD0B4, 2);  if (m->p & Zero) return branch(m, 0xD0B6, 0xD0D5);
        return leave(m, 0xD0B6, Fallthrough);
    }

    case 0xD0B6: {
        fetch(m, 0xD0B6, 2);  m->a = nz(m, 0x01);
        fetch(m, 0xD0B8, 3);  write8(m, kf_bossAttackWait_0420, m->a);
        fetch(m, 0xD0BB, 2);  read8(m, 0x100 + m->sp); m->pc = pull_pc(m);
        read8(m, m->pc++); return SubReturn;
    }

    case 0xD0BC: {
        fetch(m, 0xD0BC, 2);  m->a = nz(m, 0x02);
        fetch(m, 0xD0BE, 2);  write8(m, kf_bossPhase_007B, m->a);
        fetch(m, 0xD0C0, 2);  m->a = shift_right(m, m->a, false);
        fetch(m, 0xD0C1, 2);  m->a = nz(m, m->a & read8(m, 0x0019));
        fetch(m, 0xD0C3, 2);  write8(m, kf_bossStep_007A, m->a);
        fetch(m, 0xD0C5, 2);  m->a = shift_right(m, m->a, false);
        fetch(m, 0xD0C6, 3);  write8(m, kf_bossAttackWait_0420, m->a);
        return leave(m, 0xD0C9, Fallthrough);
    }

    case 0xD0C9: {
        fetch(m, 0xD0C9, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0xD0CB); read8(m, 0xD0CB);
        return leave(m, kf_SpawnBoomerang_D616, Call); /* resumes at 0xD0CC unless redirected */
    }

    case 0xD0CC: {
        fetch(m, 0xD0CC, 2);  m->x = nz(m, 0x01);
        return leave(m, 0xD0CE, Fallthrough);
    }

    case 0xD0CE: {
        fetch(m, 0xD0CE, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0xD0D0); read8(m, 0xD0D0);
        return leave(m, kf_SetBoomerangThrowPose_D67C, Call); /* resumes at 0xD0D1 unless redirected */
    }

    case 0xD0D1: {
        fetch(m, 0xD0D1, 2);  m->x = nz(m, m->x - 1);
        fetch(m, 0xD0D2, 2);  if (!(m->p & Negative)) return branch(m, 0xD0D4, 0xD0CE);
        return leave(m, 0xD0D4, Fallthrough);
    }

    case 0xD0D4: {
        fetch(m, 0xD0D4, 2);  read8(m, 0x100 + m->sp); m->pc = pull_pc(m);
        read8(m, m->pc++); return SubReturn;
    }

    case 0xD0D5: {
        fetch(m, 0xD0D5, 2);  m->a = nz(m, 0x00);
        fetch(m, 0xD0D7, 2);  write8(m, 0x00BC, m->a);
        fetch(m, 0xD0D9, 3);  write8(m, kf_bossAttackWait_0420, m->a);
        fetch(m, 0xD0DC, 3);  return leave(m, kf_StartBossBackOff_D5A9, Jump);
    }

    case 0xD0DF: {
        fetch(m, 0xD0DF, 2);  m->a = nz(m, 0x00);
        fetch(m, 0xD0E1, 2);  write8(m, kf_bossPhase_007B, m->a);
        fetch(m, 0xD0E3, 2);  write8(m, 0x00BC, m->a);
        fetch(m, 0xD0E5, 2);  read8(m, 0x100 + m->sp); m->pc = pull_pc(m);
        read8(m, m->pc++); return SubReturn;
    }

    case kf_Boss3Handler_D0E6: {
        // @D0E6 A jump hit forces a counter. A grounded hit starts an attack only if the Giant is walking or retreating.
        fetch(m, 0xD0E6, 3);  m->a = nz(m, read8(m, 0x0495));
        fetch(m, 0xD0E9, 2);  if (m->p & Zero) return branch(m, 0xD0EB, kf_Boss3Fight_D115);
        return leave(m, 0xD0EB, Fallthrough);
    }

    case 0xD0EB: {
        fetch(m, 0xD0EB, 2);  m->a = nz(m, 0x00);
        fetch(m, 0xD0ED, 3);  write8(m, 0x0495, m->a);
        fetch(m, 0xD0F0, 3);  m->a = nz(m, read8(m, kf_attackKind_0379));
        fetch(m, 0xD0F3, 2);  Byte rhs = 0x04; compare(m, m->a, rhs);
        fetch(m, 0xD0F5, 2);  if (m->a >= rhs) return branch(m, 0xD0F7, kf_BossCounterAttack_D103);
        return leave(m, 0xD0F7, Fallthrough);
    }

    case 0xD0F7: {
        fetch(m, 0xD0F7, 2);  m->a = nz(m, read8(m, kf_bossPhase_007B));
        fetch(m, 0xD0F9, 2);  Byte rhs = 0x02; compare(m, m->a, rhs);
        fetch(m, 0xD0FB, 2);  if (m->a >= rhs) return branch(m, 0xD0FD, kf_Boss3Fight_D115);
        return leave(m, 0xD0FD, Fallthrough);
    }

    case 0xD0FD: {
        fetch(m, 0xD0FD, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0xD0FF); read8(m, 0xD0FF);
        return leave(m, kf_SetBossAttackCount_D51A, Call); /* resumes at 0xD100 unless redirected */
    }

    case 0xD100: {
        fetch(m, 0xD100, 3);  return leave(m, kf_BossStartAttack_CFEF, Jump);
    }

    case kf_BossCounterAttack_D103: {
        // @D103 Reset the attack count and start at stage 3. The counter pose index is two entries beyond the chosen phase.
        fetch(m, 0xD103, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0xD105); read8(m, 0xD105);
        return leave(m, kf_SetBossAttackCount_D51A, Call); /* resumes at 0xD106 unless redirected */
    }

    case 0xD106: {
        fetch(m, 0xD106, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0xD108); read8(m, 0xD108);
        return leave(m, kf_ChooseBossAttack_D5CE, Call); /* resumes at 0xD109 unless redirected */
    }

    case 0xD109: {
        fetch(m, 0xD109, 2);  write8(m, kf_bossPhase_007B, m->y);
        fetch(m, 0xD10B, 2);  m->a = nz(m, m->y);
        fetch(m, 0xD10C, 2);  m->p &= ~Carry;
        fetch(m, 0xD10D, 2);  m->a = add_carry(m, 0x02);
        fetch(m, 0xD10F, 2);  m->y = nz(m, m->a);
        fetch(m, 0xD110, 2);  m->a = nz(m, 0x03);
        fetch(m, 0xD112, 3);  return leave(m, kf_BossSetAttack_CFF6, Jump);
    }

    case kf_Boss3Fight_D115: {
        // @D115 The Giant shares the staff fighter attack sequence, with a separate timing table selected by floor.
        fetch(m, 0xD115, 3);  return leave(m, kf_BossFight_CFCC, Jump);
    }

    case kf_Boss4Handler_D118: {
        // @D118 Check the double first. An active trick takes priority over hit reactions and casting.
        fetch(m, 0xD118, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0xD11A); read8(m, 0xD11A);
        return leave(m, kf_Boss4TryDouble_D1C3, Call); /* resumes at 0xD11B unless redirected */
    }

    case 0xD11B: {
        fetch(m, 0xD11B, 2);  m->a = nz(m, read8(m, kf_boss4Trick_007D));
        fetch(m, 0xD11D, 2);  if (m->p & Zero) return branch(m, 0xD11F, 0xD12E);
        return leave(m, 0xD11F, Fallthrough);
    }

    case 0xD11F: {
        fetch(m, 0xD11F, 2);  Byte rhs = 0x07; compare(m, m->a, rhs);
        fetch(m, 0xD121, 2);  if (m->a >= rhs) return branch(m, 0xD123, 0xD12B);
        return leave(m, 0xD123, Fallthrough);
    }

    case 0xD123: {
        fetch(m, 0xD123, 2);  m->a = nz(m, 0x00);
        fetch(m, 0xD125, 3);  write8(m, kf_boss4InRange_039D, m->a);
        fetch(m, 0xD128, 3);  return leave(m, kf_Boss4Trick_D840, Jump);
    }

    case 0xD12B: {
        fetch(m, 0xD12B, 3);  return leave(m, kf_Boss4DoublePhase_D99C, Jump);
    }

    case 0xD12E: {
        fetch(m, 0xD12E, 3);  m->a = nz(m, read8(m, 0x0495));
        fetch(m, 0xD131, 2);  if (m->p & Zero) return branch(m, 0xD133, 0xD151);
        return leave(m, 0xD133, Fallthrough);
    }

    case 0xD133: {
        fetch(m, 0xD133, 2);  m->a = nz(m, 0x00);
        fetch(m, 0xD135, 3);  write8(m, 0x0495, m->a);
        fetch(m, 0xD138, 2);  m->a = nz(m, read8(m, kf_bossHitWindow_0032));
        fetch(m, 0xD13A, 2);  if (m->p & Zero) return branch(m, 0xD13C, 0xD146);
        return leave(m, 0xD13C, Fallthrough);
    }

    case 0xD13C: {
        fetch(m, 0xD13C, 3);  m->a = nz(m, read8(m, kf_bossHitAgain_039A));
        fetch(m, 0xD13F, 2);  if (m->p & Zero) return branch(m, 0xD141, 0xD151);
        return leave(m, 0xD141, Fallthrough);
    }

    case 0xD141: {
        fetch(m, 0xD141, 2);  m->a = nz(m, 0x03);
        // @D143 A second hit while $32 and $039A are set selects trick 3, which sends slot 5 to the vanish routine.
        fetch(m, 0xD143, 2);  write8(m, kf_boss4Trick_007D, m->a);
        fetch(m, 0xD145, 2);  read8(m, 0x100 + m->sp); m->pc = pull_pc(m);
        read8(m, m->pc++); return SubReturn;
    }

    case 0xD146: {
        fetch(m, 0xD146, 2);  m->a = nz(m, 0x10);
        fetch(m, 0xD148, 2);  write8(m, kf_bossHitWindow_0032, m->a);
        fetch(m, 0xD14A, 2);  m->a = nz(m, 0x01);
        fetch(m, 0xD14C, 3);  write8(m, kf_bossHitAgain_039A, m->a);
        fetch(m, 0xD14F, 2);  if (!(m->p & Zero)) return branch(m, 0xD151, 0xD192);
        return leave(m, 0xD151, Fallthrough);
    }

    case 0xD151: {
        fetch(m, 0xD151, 2);  m->a = nz(m, read8(m, kf_boss4CastTimer_0025));
        fetch(m, 0xD153, 2);  if (!(m->p & Zero)) return branch(m, 0xD155, 0xD1AB);
        return leave(m, 0xD155, Fallthrough);
    }

    case 0xD155: {
        fetch(m, 0xD155, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0xD157); read8(m, 0xD157);
        return leave(m, kf_Boss4CheckRange_DA0E, Call); /* resumes at 0xD158 unless redirected */
    }

    case 0xD158: {
        fetch(m, 0xD158, 2);  m->a = nz(m, read8(m, kf_bossPhase_007B));
        fetch(m, 0xD15A, 2);  if (!(m->p & Zero)) return branch(m, 0xD15C, 0xD15F);
        return leave(m, 0xD15C, Fallthrough);
    }

    case 0xD15C: {
        fetch(m, 0xD15C, 3);  return leave(m, kf_BossApproach_D505, Jump);
    }

    case 0xD15F: {
        fetch(m, 0xD15F, 3);  m->a = nz(m, read8(m, kf_bossAttackWait_0420));
        fetch(m, 0xD162, 2);  if (!(m->p & Zero)) return branch(m, 0xD164, 0xD172);
        return leave(m, 0xD164, Fallthrough);
    }

    case 0xD164: {
        fetch(m, 0xD164, 2);  m->a = nz(m, read8(m, kf_bossPhase_007B));
        fetch(m, 0xD166, 2);  Byte rhs = 0x01; compare(m, m->a, rhs);
        fetch(m, 0xD168, 2);  if (m->a == rhs) return branch(m, 0xD16A, 0xD1C0);
        return leave(m, 0xD16A, Fallthrough);
    }

    case 0xD16A: {
        fetch(m, 0xD16A, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0xD16C); read8(m, 0xD16C);
        return leave(m, kf_SetBossAttackCount_D51A, Call); /* resumes at 0xD16D unless redirected */
    }

    case 0xD16D: {
        fetch(m, 0xD16D, 2);  m->a = nz(m, read8(m, 0x003A));
        fetch(m, 0xD16F, 2);  if (m->p & Zero) return branch(m, 0xD171, 0xD192);
        return leave(m, 0xD171, Fallthrough);
    }

    case 0xD171: {
        fetch(m, 0xD171, 2);  read8(m, 0x100 + m->sp); m->pc = pull_pc(m);
        read8(m, m->pc++); return SubReturn;
    }

    case 0xD172: {
        fetch(m, 0xD172, 2);  m->a = nz(m, read8(m, 0x003A));
        fetch(m, 0xD174, 2);  if (!(m->p & Zero)) return branch(m, 0xD176, 0xD1AE);
        return leave(m, 0xD176, Fallthrough);
    }

    case 0xD176: {
        fetch(m, 0xD176, 3);  write8(m, kf_bossAttackWait_0420, m->a);
        fetch(m, 0xD179, 2);  { Word at = kf_bossAttacksLeft_007C; Byte old = modify(m, at); write8(m, at, nz(m, old - 1)); }
        fetch(m, 0xD17B, 2);  if (m->p & Zero) return branch(m, 0xD17D, 0xD1AF);
        return leave(m, 0xD17D, Fallthrough);
    }

    case 0xD17D: {
        fetch(m, 0xD17D, 2);  m->a = nz(m, read8(m, 0x0019));
        fetch(m, 0xD17F, 2);  m->a = nz(m, m->a & 0x03);
        fetch(m, 0xD181, 2);  write8(m, 0x0000, m->a);
        return leave(m, 0xD183, Fallthrough);
    }

    case 0xD183: {
        fetch(m, 0xD183, 2);  m->a = nz(m, read8(m, kf_difficulty_00BE));
        fetch(m, 0xD185, 2);  m->a = shift_left(m, m->a, false);
        fetch(m, 0xD186, 2);  m->a = shift_left(m, m->a, false);
        fetch(m, 0xD187, 2);  m->p &= ~Carry;
        fetch(m, 0xD188, 2);  m->a = add_carry(m, read8(m, 0x0000));
        fetch(m, 0xD18A, 2);  m->y = nz(m, m->a);
        fetch(m, 0xD18B, 3);  m->a = nz(m, read8(m, indexed(m, kf_Boss4CastDelay_CE9E, m->y, false)));
        fetch(m, 0xD18E, 2);  write8(m, 0x003A, m->a);
        fetch(m, 0xD190, 2);  if (!(m->p & Zero)) return branch(m, 0xD192, 0xD1AE);
        return leave(m, 0xD192, Fallthrough);
    }

    case 0xD192: {
        fetch(m, 0xD192, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0xD194); read8(m, 0xD194);
        return leave(m, kf_FindFreeEnemySlot_ACD4, Call); /* resumes at 0xD195 unless redirected */
    }

    case 0xD195: {
        fetch(m, 0xD195, 2);  if (m->p & Negative) return branch(m, 0xD197, 0xD183);
        return leave(m, 0xD197, Fallthrough);
    }

    case 0xD197: {
        fetch(m, 0xD197, 2);  m->a = nz(m, 0x00);
        fetch(m, 0xD199, 2);  write8(m, 0x003A, m->a);
        fetch(m, 0xD19B, 2);  m->a = nz(m, 0x20);
        fetch(m, 0xD19D, 2);  write8(m, kf_boss4CastTimer_0025, m->a);
        fetch(m, 0xD19F, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0xD1A1); read8(m, 0xD1A1);
        return leave(m, kf_ChooseBossAttack_D5CE, Call); /* resumes at 0xD1A2 unless redirected */
    }

    case 0xD1A2: {
        fetch(m, 0xD1A2, 2);  write8(m, kf_bossPhase_007B, m->a);
        fetch(m, 0xD1A4, 2);  m->a = nz(m, 0x03);
        fetch(m, 0xD1A6, 2);  write8(m, kf_bossStep_007A, m->a);
        fetch(m, 0xD1A8, 3);  write8(m, kf_bossAttackWait_0420, m->a);
        return leave(m, 0xD1AB, Fallthrough);
    }

    case 0xD1AB: {
        fetch(m, 0xD1AB, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0xD1AD); read8(m, 0xD1AD);
        return leave(m, kf_Boss4Cast_DA51, Call); /* resumes at 0xD1AE unless redirected */
    }

    case 0xD1AE: {
        fetch(m, 0xD1AE, 2);  read8(m, 0x100 + m->sp); m->pc = pull_pc(m);
        read8(m, m->pc++); return SubReturn;
    }

    case 0xD1AF: {
        fetch(m, 0xD1AF, 2);  m->a = nz(m, read8(m, 0x0019));
        fetch(m, 0xD1B1, 2);  m->a = nz(m, m->a & 0x01);
        fetch(m, 0xD1B3, 2);  m->y = nz(m, m->a);
        fetch(m, 0xD1B4, 3);  m->a = nz(m, read8(m, indexed(m, kf_Boss4BackOffTime_CEAE, m->y, false)));
        fetch(m, 0xD1B7, 2);  write8(m, 0x0044, m->a);
        fetch(m, 0xD1B9, 2);  m->a = nz(m, 0x01);
        fetch(m, 0xD1BB, 2);  write8(m, kf_bossPhase_007B, m->a);
        fetch(m, 0xD1BD, 2);  m->a = shift_right(m, m->a, false);
        fetch(m, 0xD1BE, 2);  write8(m, 0x00BC, m->a);
        return leave(m, 0xD1C0, Fallthrough);
    }

    case 0xD1C0: {
        fetch(m, 0xD1C0, 3);  return leave(m, kf_BossBackOff_D569, Jump);
    }

    case kf_Boss4TryDouble_D1C3: {
        // @D1C3 Require $3C, $25 and $7D to be zero, the range flag set and the upper four bits of $69 clear.
        fetch(m, 0xD1C3, 2);  m->a = nz(m, read8(m, kf_bossWaitTimer_003C));
        fetch(m, 0xD1C5, 2);  m->a = nz(m, m->a | read8(m, kf_boss4CastTimer_0025));
        fetch(m, 0xD1C7, 2);  m->a = nz(m, m->a | read8(m, kf_boss4Trick_007D));
        fetch(m, 0xD1C9, 2);  if (!(m->p & Zero)) return branch(m, 0xD1CB, kf_Boss4DoubleDone_D23E);
        return leave(m, 0xD1CB, Fallthrough);
    }

    case 0xD1CB: {
        fetch(m, 0xD1CB, 3);  m->a = nz(m, read8(m, kf_boss4InRange_039D));
        fetch(m, 0xD1CE, 2);  if (m->p & Zero) return branch(m, 0xD1D0, kf_Boss4DoubleDone_D23E);
        return leave(m, 0xD1D0, Fallthrough);
    }

    case 0xD1D0: {
        fetch(m, 0xD1D0, 2);  m->a = nz(m, read8(m, kf_playerAction_0069));
        fetch(m, 0xD1D2, 2);  m->a = nz(m, m->a & 0xF0);
        fetch(m, 0xD1D4, 2);  if (!(m->p & Zero)) return branch(m, 0xD1D6, kf_Boss4DoubleDone_D23E);
        return leave(m, 0xD1D6, Fallthrough);
    }

    case 0xD1D6: {
        fetch(m, 0xD1D6, 3);  m->a = nz(m, read8(m, kf_boss4DoubleOn_039B));
        fetch(m, 0xD1D9, 2);  if (!(m->p & Zero)) return branch(m, 0xD1DB, 0xD229);
        return leave(m, 0xD1DB, Fallthrough);
    }

    case 0xD1DB: {
        fetch(m, 0xD1DB, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0xD1DD); read8(m, 0xD1DD);
        return leave(m, kf_FindFreeEnemySlot_ACD4, Call); /* resumes at 0xD1DE unless redirected */
    }

    case 0xD1DE: {
        fetch(m, 0xD1DE, 2);  if (m->p & Carry) return branch(m, 0xD1E0, kf_Boss4DoubleDone_D23E);
        return leave(m, 0xD1E0, Fallthrough);
    }

    case 0xD1E0: {
        fetch(m, 0xD1E0, 3);  write8(m, kf_boss4DoubleSlot_039C, m->x);
        fetch(m, 0xD1E3, 2);  m->a = nz(m, 0x01);
        fetch(m, 0xD1E5, 2);  write8(m, zp_index(m, kf_objFacing_00C0, m->x), m->a);
        fetch(m, 0xD1E7, 3);  write8(m, kf_boss4DoubleOn_039B, m->a);
        fetch(m, 0xD1EA, 2);  m->a = shift_left(m, m->a, false);
        fetch(m, 0xD1EB, 2);  write8(m, 0x00BC, m->a);
        fetch(m, 0xD1ED, 2);  write8(m, zp_index(m, kf_objPose_00B7, m->x), m->a);
        fetch(m, 0xD1EF, 2);  m->a = nz(m, 0x08);
        fetch(m, 0xD1F1, 2);  write8(m, zp_index(m, kf_objType_0087, m->x), m->a);
        fetch(m, 0xD1F3, 2);  m->a = nz(m, 0x09);
        fetch(m, 0xD1F5, 2);  write8(m, zp_index(m, kf_objState_0080, m->x), m->a);
        fetch(m, 0xD1F7, 2);  m->a = nz(m, read8(m, 0x00B5));
        fetch(m, 0xD1F9, 2);  write8(m, zp_index(m, kf_objY_00B0, m->x), m->a);
        fetch(m, 0xD1FB, 2);  m->a = nz(m, read8(m, 0x00E5));
        fetch(m, 0xD1FD, 2);  write8(m, zp_index(m, kf_objWorldXHi_00DF, m->x), m->a);
        fetch(m, 0xD1FF, 2);  m->x = nz(m, 0x05);
        fetch(m, 0xD201, 3);  m->a = nz(m, read8(m, indexed(m, kf_objDistance_04DC, m->x, false)));
        fetch(m, 0xD204, 2);  write8(m, 0x0000, m->a);
        fetch(m, 0xD206, 3);  write8(m, kf_boss4DoubleDist_039F, m->a);
        fetch(m, 0xD209, 3);  m->x = nz(m, read8(m, kf_boss4DoubleSlot_039C));
        fetch(m, 0xD20C, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0xD20E); read8(m, 0xD20E);
        return leave(m, kf_PlaceNearPlayer_D931, Call); /* resumes at 0xD20F unless redirected */
    }

    case 0xD20F: {
        fetch(m, 0xD20F, 2);  m->a = nz(m, 0x07);
        fetch(m, 0xD211, 2);  write8(m, kf_boss4Trick_007D, m->a);
        fetch(m, 0xD213, 2);  m->a = nz(m, 0x20);
        fetch(m, 0xD215, 2);  write8(m, kf_sceneTimer_0038, m->a);
        return leave(m, kf_StartBoss4Double_D217, Fallthrough);
    }

    case kf_StartBoss4Double_D217: {
        // @D217 Give the new double 11 updates on its action timer and clear the walk flag for Thomas.
        fetch(m, 0xD217, 2);  m->a = nz(m, 0x0B);
        fetch(m, 0xD219, 2);  write8(m, zp_index(m, kf_objActTimer_002B, m->x), m->a);
        fetch(m, 0xD21B, 2);  m->a = nz(m, 0x00);
        fetch(m, 0xD21D, 2);  write8(m, kf_playerWalk_0067, m->a);
        return leave(m, kf_SetBossTimers_D21F, Fallthrough);
    }

    case kf_SetBossTimers_D21F: {
        // @D21F Callers supply zero in A to cancel pending attacks, retreat, cast delay and the active cast timer together.
        fetch(m, 0xD21F, 3);  write8(m, kf_bossAttackWait_0420, m->a);
        fetch(m, 0xD222, 2);  write8(m, 0x0044, m->a);
        fetch(m, 0xD224, 2);  write8(m, 0x003A, m->a);
        fetch(m, 0xD226, 2);  write8(m, kf_boss4CastTimer_0025, m->a);
        return leave(m, 0xD228, Fallthrough);
    }

    case 0xD228: {
        fetch(m, 0xD228, 2);  read8(m, 0x100 + m->sp); m->pc = pull_pc(m);
        read8(m, m->pc++); return SubReturn;
    }

    case 0xD229: {
        fetch(m, 0xD229, 2);  m->a = nz(m, read8(m, kf_sceneTimer_0038));
        fetch(m, 0xD22B, 2);  if (!(m->p & Zero)) return branch(m, 0xD22D, kf_Boss4DoubleDone_D23E);
        return leave(m, 0xD22D, Fallthrough);
    }

    case 0xD22D: {
        fetch(m, 0xD22D, 2);  m->a = nz(m, 0x08);
        fetch(m, 0xD22F, 2);  write8(m, kf_boss4Trick_007D, m->a);
        fetch(m, 0xD231, 3);  m->x = nz(m, read8(m, kf_boss4DoubleSlot_039C));
        fetch(m, 0xD234, 2);  m->a = nz(m, 0x02);
        fetch(m, 0xD236, 2);  write8(m, 0x00BC, m->a);
        fetch(m, 0xD238, 2);  write8(m, zp_index(m, kf_objPose_00B7, m->x), m->a);
        fetch(m, 0xD23A, 2);  m->a = nz(m, 0x30);
        fetch(m, 0xD23C, 2);  write8(m, kf_bossWaitTimer_003C, m->a);
        return leave(m, kf_Boss4DoubleDone_D23E, Fallthrough);
    }

    case kf_Boss4DoubleDone_D23E: {
        // @D23E Failed checks leave the trick alone. Once $38 expires, an existing double can switch the pair to trick 8.
        fetch(m, 0xD23E, 2);  read8(m, 0x100 + m->sp); m->pc = pull_pc(m);
        read8(m, m->pc++); return SubReturn;
    }

    case kf_Boss4DoubleHandler_D23F: {
        // @D23F Outside active tricks, animate the double's cast and track Thomas using the offset at $039F when he walks.
        fetch(m, 0xD23F, 2);  m->a = nz(m, read8(m, kf_boss4Trick_007D));
        fetch(m, 0xD241, 2);  if (!(m->p & Zero)) return branch(m, 0xD243, 0xD228);
        return leave(m, 0xD243, Fallthrough);
    }

    case 0xD243: {
        fetch(m, 0xD243, 3);  m->x = nz(m, read8(m, kf_boss4DoubleSlot_039C));
        fetch(m, 0xD246, 3);  m->a = nz(m, read8(m, kf_boss4DoubleOn_039B));
        fetch(m, 0xD249, 2);  if (m->p & Zero) return branch(m, 0xD24B, 0xD228);
        return leave(m, 0xD24B, Fallthrough);
    }

    case 0xD24B: {
        fetch(m, 0xD24B, 2);  m->a = nz(m, read8(m, zp_index(m, kf_objActTimer_002B, m->x)));
        fetch(m, 0xD24D, 2);  if (!(m->p & Zero)) return branch(m, 0xD24F, 0xD273);
        return leave(m, 0xD24F, Fallthrough);
    }

    case 0xD24F: {
        fetch(m, 0xD24F, 2);  m->a = nz(m, read8(m, zp_index(m, kf_objSlowTimer_003F, m->x)));
        fetch(m, 0xD251, 2);  if (m->p & Zero) return branch(m, 0xD253, 0xD26A);
        return leave(m, 0xD253, Fallthrough);
    }

    case 0xD253: {
        fetch(m, 0xD253, 2);  if (!(m->p & Zero)) return branch(m, 0xD255, 0xD293);
        return leave(m, 0xD255, Fallthrough);
    }

    case 0xD255: {
        fetch(m, 0xD255, 2);  m->a = nz(m, read8(m, 0x0019));
        fetch(m, 0xD257, 2);  m->a = nz(m, m->a & 0x03);
        fetch(m, 0xD259, 2);  write8(m, 0x0000, m->a);
        fetch(m, 0xD25B, 2);  m->a = nz(m, read8(m, kf_difficulty_00BE));
        fetch(m, 0xD25D, 2);  m->a = shift_left(m, m->a, false);
        fetch(m, 0xD25E, 2);  m->a = shift_left(m, m->a, false);
        fetch(m, 0xD25F, 2);  m->p &= ~Carry;
        fetch(m, 0xD260, 2);  m->a = add_carry(m, read8(m, 0x0000));
        fetch(m, 0xD262, 2);  m->y = nz(m, m->a);
        fetch(m, 0xD263, 3);  m->a = nz(m, read8(m, indexed(m, kf_Boss4CastDelay_CE9E, m->y, false)));
        fetch(m, 0xD266, 2);  write8(m, zp_index(m, kf_objSlowTimer_003F, m->x), m->a);
        fetch(m, 0xD268, 2);  if (!(m->p & Zero)) return branch(m, 0xD26A, 0xD28F);
        return leave(m, 0xD26A, Fallthrough);
    }

    case 0xD26A: {
        fetch(m, 0xD26A, 2);  m->a = nz(m, 0x20);
        fetch(m, 0xD26C, 2);  write8(m, zp_index(m, kf_objActTimer_002B, m->x), m->a);
        fetch(m, 0xD26E, 2);  m->a = nz(m, 0x03);
        fetch(m, 0xD270, 3);  write8(m, kf_boss4DoubleCastStep_039E, m->a);
        return leave(m, 0xD273, Fallthrough);
    }

    case 0xD273: {
        fetch(m, 0xD273, 3);  m->y = nz(m, read8(m, kf_boss4DoubleCastStep_039E));
        fetch(m, 0xD276, 2);  m->a = nz(m, read8(m, zp_index(m, kf_objActTimer_002B, m->x)));
        fetch(m, 0xD278, 3);  Byte rhs = read8(m, indexed(m, kf_Boss4CastTime_CE82, m->y, false)); compare(m, m->a, rhs);
        fetch(m, 0xD27B, 2);  if (m->a >= rhs) return branch(m, 0xD27D, 0xD282);
        return leave(m, 0xD27D, Fallthrough);
    }

    case 0xD27D: {
        fetch(m, 0xD27D, 3);  { Word at = kf_boss4DoubleCastStep_039E; Byte old = modify(m, at); write8(m, at, nz(m, old - 1)); }
        fetch(m, 0xD280, 2);  if (m->p & Zero) return branch(m, 0xD282, 0xD255);
        return leave(m, 0xD282, Fallthrough);
    }

    case 0xD282: {
        fetch(m, 0xD282, 3);  m->a = nz(m, read8(m, kf_boss4DoubleCastStep_039E));
        fetch(m, 0xD285, 2);  m->y = nz(m, m->a);
        fetch(m, 0xD286, 3);  m->a = nz(m, read8(m, indexed(m, kf_Boss4CastPoses_CE86, m->y, false)));
        fetch(m, 0xD289, 2);  write8(m, zp_index(m, kf_objPose_00B7, m->x), m->a);
        fetch(m, 0xD28B, 2);  m->a = nz(m, read8(m, kf_playerWalk_0067));
        fetch(m, 0xD28D, 2);  if (m->p & Zero) return branch(m, 0xD28F, 0xD228);
        return leave(m, 0xD28F, Fallthrough);
    }

    case 0xD28F: {
        fetch(m, 0xD28F, 2);  m->a = nz(m, 0x00);
        fetch(m, 0xD291, 2);  write8(m, zp_index(m, kf_objPose_00B7, m->x), m->a);
        return leave(m, 0xD293, Fallthrough);
    }

    case 0xD293: {
        fetch(m, 0xD293, 2);  m->a = nz(m, read8(m, kf_playerWalk_0067));
        fetch(m, 0xD295, 2);  if (m->p & Zero) return branch(m, 0xD297, kf_ClampDone_D2EF);
        return leave(m, 0xD297, Fallthrough);
    }

    case 0xD297: {
        fetch(m, 0xD297, 2);  m->a = nz(m, read8(m, kf_timersFast_0021));
        fetch(m, 0xD299, 2);  Byte rhs = 0x01; compare(m, m->a, rhs);
        fetch(m, 0xD29B, 2);  if (m->a != rhs) return branch(m, 0xD29D, 0xD2A3);
        return leave(m, 0xD29D, Fallthrough);
    }

    case 0xD29D: {
        fetch(m, 0xD29D, 2);  m->a = nz(m, read8(m, zp_index(m, kf_objPose_00B7, m->x)));
        fetch(m, 0xD29F, 2);  m->a = nz(m, m->a ^ 0x01);
        fetch(m, 0xD2A1, 2);  write8(m, zp_index(m, kf_objPose_00B7, m->x), m->a);
        return leave(m, 0xD2A3, Fallthrough);
    }

    case 0xD2A3: {
        fetch(m, 0xD2A3, 2);  m->a = nz(m, read8(m, 0x00E5));
        fetch(m, 0xD2A5, 2);  write8(m, 0x0000, m->a);
        fetch(m, 0xD2A7, 3);  m->a = nz(m, read8(m, kf_boss4DoubleDist_039F));
        fetch(m, 0xD2AA, 2);  write8(m, 0x0001, m->a);
        fetch(m, 0xD2AC, 2);  m->a = nz(m, read8(m, zp_index(m, kf_objFacing_00C0, m->x)));
        fetch(m, 0xD2AE, 2);  if (m->p & Zero) return branch(m, 0xD2B0, 0xD2BE);
        return leave(m, 0xD2B0, Fallthrough);
    }

    case 0xD2B0: {
        fetch(m, 0xD2B0, 3);  m->a = nz(m, read8(m, kf_boss4DoubleDist_039F));
        fetch(m, 0xD2B3, 2);  m->a = nz(m, m->a ^ 0xFF);
        fetch(m, 0xD2B5, 2);  m->p &= ~Carry;
        fetch(m, 0xD2B6, 2);  m->a = add_carry(m, 0x01);
        fetch(m, 0xD2B8, 2);  write8(m, 0x0001, m->a);
        fetch(m, 0xD2BA, 2);  if (!(m->p & Negative)) return branch(m, 0xD2BC, 0xD2BE);
        return leave(m, 0xD2BC, Fallthrough);
    }

    case 0xD2BC: {
        fetch(m, 0xD2BC, 2);  { Word at = 0x0000; Byte old = modify(m, at); write8(m, at, nz(m, old - 1)); }
        return leave(m, 0xD2BE, Fallthrough);
    }

    case 0xD2BE: {
        fetch(m, 0xD2BE, 2);  m->a = nz(m, read8(m, 0x0001));
        fetch(m, 0xD2C0, 2);  m->p &= ~Carry;
        fetch(m, 0xD2C1, 2);  m->a = add_carry(m, read8(m, 0x00D4));
        fetch(m, 0xD2C3, 2);  write8(m, 0x0001, m->a);
        fetch(m, 0xD2C5, 2);  if (!(m->p & Carry)) return branch(m, 0xD2C7, 0xD2C9);
        return leave(m, 0xD2C7, Fallthrough);
    }

    case 0xD2C7: {
        fetch(m, 0xD2C7, 2);  { Word at = 0x0000; Byte old = modify(m, at); write8(m, at, nz(m, old + 1)); }
        return leave(m, 0xD2C9, Fallthrough);
    }

    case 0xD2C9: {
        fetch(m, 0xD2C9, 2);  m->a = nz(m, read8(m, 0x0000));
        fetch(m, 0xD2CB, 2);  write8(m, zp_index(m, kf_objWorldXHi_00DF, m->x), m->a);
        fetch(m, 0xD2CD, 2);  m->a = nz(m, read8(m, 0x0001));
        fetch(m, 0xD2CF, 2);  write8(m, zp_index(m, kf_objWorldX_00CE, m->x), m->a);
        fetch(m, 0xD2D1, 2);  m->a = nz(m, read8(m, zp_index(m, kf_objWorldXHi_00DF, m->x)));
        fetch(m, 0xD2D3, 2);  Byte rhs = 0x04; compare(m, m->a, rhs);
        fetch(m, 0xD2D5, 2);  if (m->a < rhs) return branch(m, 0xD2D7, kf_ClampToPage4_D2F0);
        return leave(m, 0xD2D7, Fallthrough);
    }

    case 0xD2D7: {
        fetch(m, 0xD2D7, 2);  m->a = nz(m, read8(m, zp_index(m, kf_objWorldXHi_00DF, m->x)));
        fetch(m, 0xD2D9, 2);  Byte rhs = 0x06; compare(m, m->a, rhs);
        fetch(m, 0xD2DB, 2);  if (m->a != rhs) return branch(m, 0xD2DD, kf_ClampDone_D2EF);
        return leave(m, 0xD2DD, Fallthrough);
    }

    case 0xD2DD: {
        fetch(m, 0xD2DD, 2);  m->a = nz(m, read8(m, zp_index(m, kf_objWorldX_00CE, m->x)));
        fetch(m, 0xD2DF, 2);  Byte rhs = 0x90; compare(m, m->a, rhs);
        fetch(m, 0xD2E1, 2);  if (m->a < rhs) return branch(m, kf_ClampToFloorEnd_D2E3, kf_ClampDone_D2EF);
        return leave(m, kf_ClampToFloorEnd_D2E3, Fallthrough);
    }

    case kf_ClampToFloorEnd_D2E3: {
        // @D2E3 Both initial placement and tracking cap positions on page 6 at world X $0690.
        fetch(m, 0xD2E3, 2);  m->a = nz(m, 0x06);
        fetch(m, 0xD2E5, 2);  write8(m, zp_index(m, kf_objWorldXHi_00DF, m->x), m->a);
        fetch(m, 0xD2E7, 2);  m->a = nz(m, 0x90);
        return leave(m, kf_StoreWorldXStand_D2E9, Fallthrough);
    }

    case kf_StoreWorldXStand_D2E9: {
        // @D2E9 Store the low byte supplied by either boundary and reset the walking pose to pose 0.
        fetch(m, 0xD2E9, 2);  write8(m, zp_index(m, kf_objWorldX_00CE, m->x), m->a);
        fetch(m, 0xD2EB, 2);  m->a = nz(m, 0x00);
        fetch(m, 0xD2ED, 2);  write8(m, zp_index(m, kf_objPose_00B7, m->x), m->a);
        return leave(m, kf_ClampDone_D2EF, Fallthrough);
    }

    case kf_ClampDone_D2EF: {
        // @D2EF Skip repositioning when Thomas is still, or keep the current pose when neither boundary applies.
        fetch(m, 0xD2EF, 2);  read8(m, 0x100 + m->sp); m->pc = pull_pc(m);
        read8(m, m->pc++); return SubReturn;
    }

    case kf_ClampToPage4_D2F0: {
        // @D2F0 A tracked double below page 4 snaps to world X $0400 and resets to pose 0.
        fetch(m, 0xD2F0, 2);  m->a = nz(m, 0x04);
        fetch(m, 0xD2F2, 2);  write8(m, zp_index(m, kf_objWorldXHi_00DF, m->x), m->a);
        fetch(m, 0xD2F4, 2);  m->a = nz(m, 0x00);
        fetch(m, 0xD2F6, 2);  if (m->p & Zero) return branch(m, kf_Boss5Handler_D2F8, kf_StoreWorldXStand_D2E9);
        return leave(m, kf_Boss5Handler_D2F8, Fallthrough);
    }

    case kf_Boss5Handler_D2F8: {
        // @D2F8 A hit overrides the phase table and puts Mr. X in phase 7 for 7 updates with pose $15.
        fetch(m, 0xD2F8, 2);  m->x = nz(m, 0x05);
        fetch(m, 0xD2FA, 3);  m->a = nz(m, read8(m, 0x0495));
        fetch(m, 0xD2FD, 2);  if (m->p & Zero) return branch(m, 0xD2FF, 0xD311);
        return leave(m, 0xD2FF, Fallthrough);
    }

    case 0xD2FF: {
        fetch(m, 0xD2FF, 2);  m->a = nz(m, 0x15);
        fetch(m, 0xD301, 2);  write8(m, 0x00BC, m->a);
        fetch(m, 0xD303, 2);  m->a = nz(m, 0x07);
        fetch(m, 0xD305, 2);  write8(m, kf_bossPhase_007B, m->a);
        fetch(m, 0xD307, 2);  write8(m, 0x0030, m->a);
        fetch(m, 0xD309, 2);  m->a = nz(m, 0x00);
        fetch(m, 0xD30B, 2);  write8(m, kf_bossStep_007A, m->a);
        fetch(m, 0xD30D, 3);  write8(m, 0x0495, m->a);
        fetch(m, 0xD310, 2);  read8(m, 0x100 + m->sp); m->pc = pull_pc(m);
        read8(m, m->pc++); return SubReturn;
    }

    case 0xD311: {
        fetch(m, 0xD311, 3);  m->a = nz(m, read8(m, indexed(m, kf_objDistance_04DC, m->x, false)));
        fetch(m, 0xD314, 2);  write8(m, 0x0005, m->a);
        fetch(m, 0xD316, 2);  m->a = nz(m, read8(m, kf_bossPhase_007B));
        fetch(m, 0xD318, 2);  m->a = shift_left(m, m->a, false);
        fetch(m, 0xD319, 2);  m->y = nz(m, m->a);
        fetch(m, 0xD31A, 3);  m->a = nz(m, read8(m, indexed(m, kf_Boss5Phases_CEC9, m->y, false)));
        fetch(m, 0xD31D, 2);  write8(m, 0x0000, m->a);
        fetch(m, 0xD31F, 2);  m->y = nz(m, m->y + 1);
        fetch(m, 0xD320, 3);  m->a = nz(m, read8(m, indexed(m, kf_Boss5Phases_CEC9, m->y, false)));
        fetch(m, 0xD323, 2);  write8(m, 0x0001, m->a);
        // @D325 Adding B on frame 12,899 of the 3:30.287 run sends this jump to $D475 on frame 12,913.
        fetch(m, 0xD325, 3);  return leave(m, pointer(m, 0x0000), Indirect);
    }

    case kf_Boss5Walk_D328: {
        // @D328 Mr. X clears the retreat phase and wait timer when the stored distance byte is at least 64.
        fetch(m, 0xD328, 2);  m->a = nz(m, read8(m, 0x0005));
        fetch(m, 0xD32A, 2);  Byte rhs = 0x40; compare(m, m->a, rhs);
        fetch(m, 0xD32C, 2);  if (m->a >= rhs) return branch(m, 0xD32E, 0xD348);
        return leave(m, 0xD32E, Fallthrough);
    }

    case 0xD32E: {
        fetch(m, 0xD32E, 2);  m->a = nz(m, read8(m, 0x00BC));
        fetch(m, 0xD330, 2);  m->a = nz(m, m->a | 0x02);
        fetch(m, 0xD332, 2);  write8(m, 0x00BC, m->a);
        fetch(m, 0xD334, 2);  m->a = nz(m, read8(m, 0x0005));
        fetch(m, 0xD336, 2);  Byte rhs = 0x20; compare(m, m->a, rhs);
        fetch(m, 0xD338, 2);  if (m->a >= rhs) return branch(m, 0xD33A, 0xD363);
        return leave(m, 0xD33A, Fallthrough);
    }

    case 0xD33A: {
        // @D33A When $05 is below 32, an alert skips the guard roll and goes straight to the jump or block decision.
        fetch(m, 0xD33A, 3);  m->a = nz(m, read8(m, kf_boss5Alert_038C));
        fetch(m, 0xD33D, 2);  if (m->p & Zero) return branch(m, 0xD33F, 0xD342);
        return leave(m, 0xD33F, Fallthrough);
    }

    case 0xD33F: {
        fetch(m, 0xD33F, 3);  return leave(m, kf_Boss5StartJump_D3C6, Jump);
    }

    case 0xD342: {
        fetch(m, 0xD342, 2);  m->a = nz(m, 0x07);
        fetch(m, 0xD344, 2);  m->x = nz(m, 0x55);
        fetch(m, 0xD346, 2);  if (!(m->p & Zero)) return branch(m, 0xD348, 0xD35D);
        return leave(m, 0xD348, Fallthrough);
    }

    case 0xD348: {
        fetch(m, 0xD348, 2);  m->a = nz(m, read8(m, 0x00BC));
        fetch(m, 0xD34A, 2);  m->a = nz(m, m->a & 0xFD);
        fetch(m, 0xD34C, 2);  write8(m, 0x00BC, m->a);
        fetch(m, 0xD34E, 2);  m->a = nz(m, read8(m, kf_bossStep_007A));
        fetch(m, 0xD350, 2);  m->a = nz(m, m->a & 0x01);
        fetch(m, 0xD352, 2);  write8(m, kf_bossStep_007A, m->a);
        fetch(m, 0xD354, 2);  m->a = shift_right(m, m->a, false);
        fetch(m, 0xD355, 2);  write8(m, kf_bossPhase_007B, m->a);
        fetch(m, 0xD357, 2);  write8(m, kf_bossWaitTimer_003C, m->a);
        fetch(m, 0xD359, 2);  m->a = nz(m, 0x09);
        fetch(m, 0xD35B, 2);  m->x = nz(m, 0xC0);
        return leave(m, 0xD35D, Fallthrough);
    }

    case 0xD35D: {
        fetch(m, 0xD35D, 3);  write8(m, kf_walkPoseTime_038A, m->a);
        fetch(m, 0xD360, 3);  write8(m, kf_walkSpeedFrac_038B, m->x);
        return leave(m, 0xD363, Fallthrough);
    }

    case 0xD363: {
        fetch(m, 0xD363, 2);  m->a = nz(m, read8(m, kf_bossPhase_007B));
        fetch(m, 0xD365, 2);  if (m->p & Zero) return branch(m, 0xD367, 0xD36A);
        return leave(m, 0xD367, Fallthrough);
    }

    case 0xD367: {
        fetch(m, 0xD367, 3);  return leave(m, kf_BossBackOff_D569, Jump);
    }

    case 0xD36A: {
        fetch(m, 0xD36A, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0xD36C); read8(m, 0xD36C);
        return leave(m, kf_BossApproach_D505, Call); /* resumes at 0xD36D unless redirected */
    }

    case 0xD36D: {
        fetch(m, 0xD36D, 2);  if (!(m->p & Carry)) return branch(m, 0xD36F, kf_Boss5WalkDone_D3E6);
        return leave(m, 0xD36F, Fallthrough);
    }

    case 0xD36F: {
        fetch(m, 0xD36F, 2);  m->a = nz(m, read8(m, kf_bossWaitTimer_003C));
        fetch(m, 0xD371, 2);  if (m->p & Zero) return branch(m, 0xD373, 0xD376);
        return leave(m, 0xD373, Fallthrough);
    }

    case 0xD373: {
        fetch(m, 0xD373, 3);  return leave(m, kf_Boss5StartBackOff_D43B, Jump);
    }

    case 0xD376: {
        fetch(m, 0xD376, 2);  m->a = nz(m, read8(m, 0x0005));
        fetch(m, 0xD378, 2);  Byte rhs = 0x15; compare(m, m->a, rhs);
        fetch(m, 0xD37A, 2);  if (m->a < rhs) return branch(m, 0xD37C, 0xD383);
        return leave(m, 0xD37C, Fallthrough);
    }

    case 0xD37C: {
        fetch(m, 0xD37C, 2);  m->y = nz(m, 0x07);
        fetch(m, 0xD37E, 2);  m->x = nz(m, 0x05);
        fetch(m, 0xD380, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0xD382); read8(m, 0xD382);
        return leave(m, kf_AddObjWorldXY_B21F, Call); /* resumes at 0xD383 unless redirected */
    }

    case 0xD383: {
        fetch(m, 0xD383, 3);  return leave(m, kf_Boss5NextAttack_D40F, Jump);
    }

    case kf_Boss5Attack_D38A: {
        // @D38A An alert selects a guard threshold by player action, attack phase and difficulty. Game A subtracts $19.
        fetch(m, 0xD38A, 3);  m->a = nz(m, read8(m, kf_boss5Alert_038C));
        fetch(m, 0xD38D, 2);  if (m->p & Zero) return branch(m, 0xD38F, kf_Boss5AttackStep_D3F7);
        return leave(m, 0xD38F, Fallthrough);
    }

    case 0xD38F: {
        fetch(m, 0xD38F, 2);  m->y = nz(m, 0x00);
        fetch(m, 0xD391, 2);  m->a = nz(m, read8(m, kf_playerAction_0069));
        fetch(m, 0xD393, 2);  m->a = nz(m, m->a & 0x20);
        fetch(m, 0xD395, 2);  if (!(m->p & Zero)) return branch(m, 0xD397, 0xD3A7);
        return leave(m, 0xD397, Fallthrough);
    }

    case 0xD397: {
        fetch(m, 0xD397, 2);  m->y = nz(m, 0x03);
        fetch(m, 0xD399, 2);  m->a = nz(m, read8(m, kf_playerAction_0069));
        fetch(m, 0xD39B, 2);  m->a = nz(m, m->a & 0x06);
        fetch(m, 0xD39D, 2);  if (m->p & Zero) return branch(m, 0xD39F, 0xD3A7);
        return leave(m, 0xD39F, Fallthrough);
    }

    case 0xD39F: {
        fetch(m, 0xD39F, 2);  m->y = nz(m, 0x09);
        fetch(m, 0xD3A1, 2);  m->a = nz(m, m->a & 0x04);
        fetch(m, 0xD3A3, 2);  if (!(m->p & Zero)) return branch(m, 0xD3A5, 0xD3A7);
        return leave(m, 0xD3A5, Fallthrough);
    }

    case 0xD3A5: {
        fetch(m, 0xD3A5, 2);  m->y = nz(m, 0x06);
        return leave(m, 0xD3A7, Fallthrough);
    }

    case 0xD3A7: {
        fetch(m, 0xD3A7, 2);  write8(m, 0x0000, m->y);
        fetch(m, 0xD3A9, 2);  m->a = nz(m, read8(m, kf_bossPhase_007B));
        fetch(m, 0xD3AB, 2);  m->p |= Carry;
        fetch(m, 0xD3AC, 2);  m->a = add_carry(m, (Byte)~0x02);
        fetch(m, 0xD3AE, 2);  m->p &= ~Carry;
        fetch(m, 0xD3AF, 2);  m->a = add_carry(m, read8(m, 0x0000));
        fetch(m, 0xD3B1, 2);  m->y = nz(m, read8(m, kf_difficulty_00BE));
        fetch(m, 0xD3B3, 2);  m->p &= ~Carry;
        fetch(m, 0xD3B4, 3);  m->a = add_carry(m, read8(m, indexed(m, kf_Boss5GuardRows_D386, m->y, false)));
        fetch(m, 0xD3B7, 2);  m->y = nz(m, m->a);
        fetch(m, 0xD3B8, 3);  m->a = nz(m, read8(m, indexed(m, kf_Boss5GuardChance_CEEE, m->y, false)));
        fetch(m, 0xD3BB, 2);  m->x = nz(m, read8(m, kf_gameB_0053));
        fetch(m, 0xD3BD, 2);  if (!(m->p & Zero)) return branch(m, 0xD3BF, 0xD3C2);
        return leave(m, 0xD3BF, Fallthrough);
    }

    case 0xD3BF: {
        fetch(m, 0xD3BF, 2);  m->p |= Carry;
        fetch(m, 0xD3C0, 2);  m->a = add_carry(m, (Byte)~0x19);
        return leave(m, 0xD3C2, Fallthrough);
    }

    case 0xD3C2: {
        // @D3C2 In the first Game A loop, an alerted Mr. X in phase 3 guards against a jump kick when $1C <= 78.
        fetch(m, 0xD3C2, 2);  Byte rhs = read8(m, 0x001C); compare(m, m->a, rhs);
        fetch(m, 0xD3C4, 2);  if (m->a < rhs) return branch(m, kf_Boss5StartJump_D3C6, kf_Boss5AttackStep_D3F7);
        return leave(m, kf_Boss5StartJump_D3C6, Fallthrough);
    }

    case kf_Boss5StartJump_D3C6: {
        // @D3C6 Cancel the attack timer and stage. Mr. X jumps only with bit 1 set and bit 5 clear in $69. Otherwise he blocks.
        fetch(m, 0xD3C6, 2);  m->a = nz(m, 0x00);
        fetch(m, 0xD3C8, 2);  write8(m, 0x0030, m->a);
        fetch(m, 0xD3CA, 2);  write8(m, kf_bossStep_007A, m->a);
        fetch(m, 0xD3CC, 2);  m->a = nz(m, read8(m, kf_playerAction_0069));
        fetch(m, 0xD3CE, 2);  m->a = nz(m, m->a & 0x02);
        fetch(m, 0xD3D0, 2);  if (m->p & Zero) return branch(m, 0xD3D2, kf_Boss5Block_D3E7);
        return leave(m, 0xD3D2, Fallthrough);
    }

    case 0xD3D2: {
        fetch(m, 0xD3D2, 2);  m->a = nz(m, read8(m, kf_playerAction_0069));
        fetch(m, 0xD3D4, 2);  m->a = nz(m, m->a & 0x20);
        fetch(m, 0xD3D6, 2);  if (!(m->p & Zero)) return branch(m, 0xD3D8, kf_Boss5Block_D3E7);
        return leave(m, 0xD3D8, Fallthrough);
    }

    case 0xD3D8: {
        fetch(m, 0xD3D8, 2);  m->a = nz(m, 0x05);
        fetch(m, 0xD3DA, 2);  write8(m, kf_boss5JumpStep_007F, m->a);
        fetch(m, 0xD3DC, 2);  write8(m, kf_bossPhase_007B, m->a);
        fetch(m, 0xD3DE, 2);  m->a = nz(m, 0x03);
        fetch(m, 0xD3E0, 2);  write8(m, kf_bossStep_007A, m->a);
        fetch(m, 0xD3E2, 2);  m->a = nz(m, 0x14);
        fetch(m, 0xD3E4, 2);  write8(m, 0x00BC, m->a);
        return leave(m, kf_Boss5WalkDone_D3E6, Fallthrough);
    }

    case kf_Boss5WalkDone_D3E6: {
        // @D3E6 A walk with carry clear and a newly armed jump both skip attack selection for this update.
        fetch(m, 0xD3E6, 2);  read8(m, 0x100 + m->sp); m->pc = pull_pc(m);
        read8(m, m->pc++); return SubReturn;
    }

    case kf_Boss5Block_D3E7: {
        // @D3E7 Load $30 with 13 updates and shift that value right to select phase 6, then queue noise effect 1.
        fetch(m, 0xD3E7, 2);  m->a = nz(m, 0x0D);
        fetch(m, 0xD3E9, 2);  write8(m, 0x0030, m->a);
        fetch(m, 0xD3EB, 2);  m->a = shift_right(m, m->a, false);
        fetch(m, 0xD3EC, 2);  write8(m, kf_bossPhase_007B, m->a);
        fetch(m, 0xD3EE, 2);  m->a = nz(m, 0x04);
        fetch(m, 0xD3F0, 2);  write8(m, 0x00BC, m->a);
        fetch(m, 0xD3F2, 2);  m->a = nz(m, 0x01);
        fetch(m, 0xD3F4, 2);  write8(m, kf_noiseSfxQueue_00FC, m->a);
        return leave(m, kf_Boss5BlockDone_D3F6, Fallthrough);
    }

    case kf_Boss5BlockDone_D3F6: {
        // @D3F6 A timed attack also exits here with its pose and stage unchanged while $30 is nonzero.
        fetch(m, 0xD3F6, 2);  read8(m, 0x100 + m->sp); m->pc = pull_pc(m);
        read8(m, m->pc++); return SubReturn;
    }

    case kf_Boss5AttackStep_D3F7: {
        // @D3F7 When the stage counter underflows, chain another attack only with attacks left and $05 below 32.
        fetch(m, 0xD3F7, 2);  m->a = nz(m, read8(m, 0x0030));
        fetch(m, 0xD3F9, 2);  if (!(m->p & Zero)) return branch(m, 0xD3FB, kf_Boss5BlockDone_D3F6);
        return leave(m, 0xD3FB, Fallthrough);
    }

    case 0xD3FB: {
        fetch(m, 0xD3FB, 2);  { Word at = 0x00BC; Byte old = modify(m, at); write8(m, at, nz(m, old - 1)); }
        fetch(m, 0xD3FD, 2);  { Word at = kf_bossStep_007A; Byte old = modify(m, at); write8(m, at, nz(m, old - 1)); }
        fetch(m, 0xD3FF, 2);  if (!(m->p & Negative)) return branch(m, 0xD401, kf_Boss5SetStepTime_D41E);
        return leave(m, 0xD401, Fallthrough);
    }

    case 0xD401: {
        fetch(m, 0xD401, 2);  write8(m, kf_bossStep_007A, m->a);
        fetch(m, 0xD403, 2);  write8(m, 0x00BC, m->a);
        fetch(m, 0xD405, 2);  { Word at = kf_bossAttacksLeft_007C; Byte old = modify(m, at); write8(m, at, nz(m, old - 1)); }
        fetch(m, 0xD407, 2);  if (m->p & Zero) return branch(m, 0xD409, kf_Boss5EndAttacks_D426);
        return leave(m, 0xD409, Fallthrough);
    }

    case 0xD409: {
        fetch(m, 0xD409, 2);  m->a = nz(m, read8(m, 0x0005));
        fetch(m, 0xD40B, 2);  Byte rhs = 0x20; compare(m, m->a, rhs);
        fetch(m, 0xD40D, 2);  if (m->a >= rhs) return branch(m, kf_Boss5NextAttack_D40F, kf_Boss5EndAttacks_D426);
        return leave(m, kf_Boss5NextAttack_D40F, Fallthrough);
    }

    case kf_Boss5NextAttack_D40F: {
        // @D40F Take the attack phase from A and use it to select the opening pose for stage 3.
        fetch(m, 0xD40F, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0xD411); read8(m, 0xD411);
        return leave(m, kf_ChooseBossAttack_D5CE, Call); /* resumes at 0xD412 unless redirected */
    }

    case 0xD412: {
        fetch(m, 0xD412, 2);  write8(m, kf_bossPhase_007B, m->a);
        fetch(m, 0xD414, 2);  m->y = nz(m, m->a);
        fetch(m, 0xD415, 2);  m->a = nz(m, 0x03);
        fetch(m, 0xD417, 2);  write8(m, kf_bossStep_007A, m->a);
        fetch(m, 0xD419, 3);  m->a = nz(m, read8(m, indexed(m, kf_Boss5AttackPoses_CED9, m->y, false)));
        fetch(m, 0xD41C, 2);  write8(m, 0x00BC, m->a);
        return leave(m, kf_Boss5SetStepTime_D41E, Fallthrough);
    }

    case kf_Boss5SetStepTime_D41E: {
        // @D41E All three attack phases share a delay table indexed by stage. Only stage 2 can hit Thomas.
        fetch(m, 0xD41E, 2);  m->x = nz(m, read8(m, kf_bossStep_007A));
        fetch(m, 0xD420, 3);  m->a = nz(m, read8(m, indexed(m, kf_Boss5StepTime_CEDE, m->x, false)));
        fetch(m, 0xD423, 2);  write8(m, 0x0030, m->a);
        fetch(m, 0xD425, 2);  read8(m, 0x100 + m->sp); m->pc = pull_pc(m);
        read8(m, m->pc++); return SubReturn;
    }

    case kf_Boss5EndAttacks_D426: {
        // @D426 Load $3C with 4 slow ticks before retreating. A stored distance byte of 64 or more can end the wait early.
        fetch(m, 0xD426, 2);  m->a = nz(m, 0x04);
        fetch(m, 0xD428, 2);  write8(m, kf_bossWaitTimer_003C, m->a);
        return leave(m, kf_Boss5BackOff_D42A, Fallthrough);
    }

    case kf_Boss5BackOff_D42A: {
        // @D42A Shift Mr. X left by 9 px unless his world X is already below $0070. The test precedes the move.
        fetch(m, 0xD42A, 2);  m->a = nz(m, read8(m, 0x00E4));
        fetch(m, 0xD42C, 2);  if (!(m->p & Zero)) return branch(m, 0xD42E, 0xD434);
        return leave(m, 0xD42E, Fallthrough);
    }

    case 0xD42E: {
        fetch(m, 0xD42E, 2);  m->a = nz(m, read8(m, 0x00D3));
        fetch(m, 0xD430, 2);  Byte rhs = 0x70; compare(m, m->a, rhs);
        fetch(m, 0xD432, 2);  if (m->a < rhs) return branch(m, 0xD434, kf_Boss5StartBackOff_D43B);
        return leave(m, 0xD434, Fallthrough);
    }

    case 0xD434: {
        fetch(m, 0xD434, 2);  m->x = nz(m, 0x05);
        fetch(m, 0xD436, 2);  m->y = nz(m, 0xF7);
        fetch(m, 0xD438, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0xD43A); read8(m, 0xD43A);
        return leave(m, kf_AddObjWorldXY_B21F, Call); /* resumes at kf_Boss5StartBackOff_D43B unless redirected */
    }

    case kf_Boss5StartBackOff_D43B: {
        // @D43B Clear the contact alert and enter phase 1 with one slow tick on the retreat timer.
        fetch(m, 0xD43B, 2);  m->a = nz(m, 0x00);
        fetch(m, 0xD43D, 3);  write8(m, kf_boss5Alert_038C, m->a);
        fetch(m, 0xD440, 2);  m->a = nz(m, 0x01);
        fetch(m, 0xD442, 3);  return leave(m, kf_SetBossBackOff_D5BA, Jump);
    }

    case kf_Boss5JumpPhase_D445: {
        // @D445 Count jump steps down before reading height and delay. At step 3 only $1B >= $CD enables the stage 2 strike.
        fetch(m, 0xD445, 2);  m->a = nz(m, read8(m, 0x0030));
        fetch(m, 0xD447, 2);  if (!(m->p & Zero)) return branch(m, 0xD449, kf_Boss5JumpDone_D474);
        return leave(m, 0xD449, Fallthrough);
    }

    case 0xD449: {
        fetch(m, 0xD449, 2);  { Word at = kf_boss5JumpStep_007F; Byte old = modify(m, at); write8(m, at, nz(m, old - 1)); }
        fetch(m, 0xD44B, 2);  if (m->p & Negative) return branch(m, 0xD44D, kf_Boss5BackOff_D42A);
        return leave(m, 0xD44D, Fallthrough);
    }

    case 0xD44D: {
        fetch(m, 0xD44D, 2);  m->y = nz(m, read8(m, kf_boss5JumpStep_007F));
        fetch(m, 0xD44F, 3);  m->a = nz(m, read8(m, indexed(m, kf_Boss5JumpY_CEE2, m->y, false)));
        fetch(m, 0xD452, 2);  write8(m, 0x00B5, m->a);
        fetch(m, 0xD454, 3);  m->a = nz(m, read8(m, indexed(m, kf_Boss5JumpTime_CEE8, m->y, false)));
        fetch(m, 0xD457, 2);  write8(m, 0x0030, m->a);
        fetch(m, 0xD459, 2);  Byte rhs = 0x03; compare(m, m->y, rhs);
        fetch(m, 0xD45B, 2);  if (m->y != rhs) return branch(m, 0xD45D, 0xD46C);
        return leave(m, 0xD45D, Fallthrough);
    }

    case 0xD45D: {
        fetch(m, 0xD45D, 2);  m->a = nz(m, read8(m, 0x001B));
        fetch(m, 0xD45F, 2);  Byte rhs = 0xCD; compare(m, m->a, rhs);
        fetch(m, 0xD461, 2);  if (m->a < rhs) return branch(m, 0xD463, kf_Boss5JumpDone_D474);
        return leave(m, 0xD463, Fallthrough);
    }

    case 0xD463: {
        fetch(m, 0xD463, 2);  m->a = nz(m, 0x13);
        fetch(m, 0xD465, 2);  write8(m, 0x00BC, m->a);
        fetch(m, 0xD467, 2);  m->a = nz(m, 0x02);
        fetch(m, 0xD469, 2);  write8(m, kf_bossStep_007A, m->a);
        fetch(m, 0xD46B, 2);  read8(m, 0x100 + m->sp); m->pc = pull_pc(m);
        read8(m, m->pc++); return SubReturn;
    }

    case 0xD46C: {
        fetch(m, 0xD46C, 2);  m->a = nz(m, 0x12);
        fetch(m, 0xD46E, 2);  write8(m, 0x00BC, m->a);
        fetch(m, 0xD470, 2);  m->a = nz(m, 0x01);
        fetch(m, 0xD472, 2);  write8(m, kf_bossStep_007A, m->a);
        return leave(m, kf_Boss5JumpDone_D474, Fallthrough);
    }

    case kf_Boss5JumpDone_D474: {
        // @D474 A running timer or a failed step 3 strike roll leaves the current pose alone.
        fetch(m, 0xD474, 2);  read8(m, 0x100 + m->sp); m->pc = pull_pc(m);
        read8(m, m->pc++); return SubReturn;
    }

    case kf_Boss5BlockPhase_D475: {
        // @D475 After 13 updates Mr. X keeps blocking while Thomas has both a nonzero pose and a nonzero action.
        fetch(m, 0xD475, 2);  m->a = nz(m, read8(m, 0x0030));
        fetch(m, 0xD477, 2);  if (!(m->p & Zero)) return branch(m, 0xD479, kf_Boss5JumpDone_D474);
        return leave(m, 0xD479, Fallthrough);
    }

    case 0xD479: {
        fetch(m, 0xD479, 2);  m->a = nz(m, read8(m, kf_playerPose_0068));
        fetch(m, 0xD47B, 2);  if (m->p & Zero) return branch(m, 0xD47D, kf_Boss5EndAttacks_D426);
        return leave(m, 0xD47D, Fallthrough);
    }

    case 0xD47D: {
        fetch(m, 0xD47D, 2);  m->a = nz(m, read8(m, kf_playerAction_0069));
        fetch(m, 0xD47F, 2);  if (m->p & Zero) return branch(m, 0xD481, kf_Boss5EndAttacks_D426);
        return leave(m, 0xD481, Fallthrough);
    }

    case 0xD481: {
        fetch(m, 0xD481, 2);  read8(m, 0x100 + m->sp); m->pc = pull_pc(m);
        read8(m, m->pc++); return SubReturn;
    }

    case kf_Boss5HitPhase_D482: {
        // @D482 The hit reaction ends when $30 reaches zero, with the same wait and retreat as a completed attack.
        fetch(m, 0xD482, 2);  m->a = nz(m, read8(m, 0x0030));
        fetch(m, 0xD484, 2);  if (m->p & Zero) return branch(m, 0xD486, kf_Boss5EndAttacks_D426);
        return leave(m, 0xD486, Fallthrough);
    }

    case 0xD486: {
        fetch(m, 0xD486, 2);  read8(m, 0x100 + m->sp); m->pc = pull_pc(m);
        read8(m, m->pc++); return SubReturn;
    }

    case kf_DrawBoss5Part_D487: {
        // @D487 Offset two sprites by pose, space them 8 px apart and check each X high byte separately before drawing.
        fetch(m, 0xD487, 2);  m->a = nz(m, read8(m, 0x0085));
        fetch(m, 0xD489, 2);  if (m->p & Zero) return branch(m, 0xD48B, kf_ObjWalkClc_D4DD);
        return leave(m, 0xD48B, Fallthrough);
    }

    case 0xD48B: {
        fetch(m, 0xD48B, 3);  m->a = nz(m, read8(m, kf_bossHealth_04A5));
        fetch(m, 0xD48E, 2);  if (m->p & Negative) return branch(m, 0xD490, kf_ObjWalkClc_D4DD);
        return leave(m, 0xD490, Fallthrough);
    }

    case 0xD490: {
        fetch(m, 0xD490, 2);  m->y = nz(m, read8(m, 0x00BC));
        fetch(m, 0xD492, 2);  m->a = nz(m, read8(m, 0x00A4));
        fetch(m, 0xD494, 2);  write8(m, 0x0001, m->a);
        fetch(m, 0xD496, 2);  m->a = nz(m, read8(m, 0x0093));
        fetch(m, 0xD498, 2);  m->p |= Carry;
        fetch(m, 0xD499, 3);  m->a = add_carry(m, (Byte)~read8(m, indexed(m, kf_Boss5PartDX_CF34, m->y, false)));
        fetch(m, 0xD49C, 2);  write8(m, 0x0000, m->a);
        fetch(m, 0xD49E, 2);  if (m->p & Carry) return branch(m, 0xD4A0, 0xD4A2);
        return leave(m, 0xD4A0, Fallthrough);
    }

    case 0xD4A0: {
        fetch(m, 0xD4A0, 2);  { Word at = 0x0001; Byte old = modify(m, at); write8(m, at, nz(m, old - 1)); }
        return leave(m, 0xD4A2, Fallthrough);
    }

    case 0xD4A2: {
        fetch(m, 0xD4A2, 2);  m->a = nz(m, read8(m, 0x00B5));
        fetch(m, 0xD4A4, 2);  m->p &= ~Carry;
        fetch(m, 0xD4A5, 3);  m->a = add_carry(m, read8(m, indexed(m, kf_Boss5PartDY_CF1E, m->y, false)));
        fetch(m, 0xD4A8, 2);  write8(m, 0x0002, m->a);
        fetch(m, 0xD4AA, 2);  m->y = nz(m, 0x01);
        fetch(m, 0xD4AC, 2);  m->x = nz(m, read8(m, kf_sprLenA_004B));
        return leave(m, 0xD4AE, Fallthrough);
    }

    case 0xD4AE: {
        fetch(m, 0xD4AE, 2);  m->a = nz(m, read8(m, 0x0001));
        fetch(m, 0xD4B0, 2);  Byte rhs = 0x01; compare(m, m->a, rhs);
        fetch(m, 0xD4B2, 2);  if (m->a != rhs) return branch(m, 0xD4B4, 0xD4CD);
        return leave(m, 0xD4B4, Fallthrough);
    }

    case 0xD4B4: {
        fetch(m, 0xD4B4, 2);  m->a = nz(m, read8(m, 0x0002));
        fetch(m, 0xD4B6, 3);  write8(m, indexed(m, kf_sprListA_0600, m->x, true), m->a);
        fetch(m, 0xD4B9, 3);  m->a = nz(m, read8(m, indexed(m, kf_Boss5PartTiles_CF4A, m->y, false)));
        fetch(m, 0xD4BC, 3);  write8(m, indexed(m, 0x0601, m->x, true), m->a);
        fetch(m, 0xD4BF, 2);  m->a = nz(m, 0x02);
        fetch(m, 0xD4C1, 3);  write8(m, indexed(m, 0x0602, m->x, true), m->a);
        fetch(m, 0xD4C4, 2);  m->a = nz(m, read8(m, 0x0000));
        fetch(m, 0xD4C6, 3);  write8(m, indexed(m, 0x0603, m->x, true), m->a);
        fetch(m, 0xD4C9, 2);  m->x = nz(m, m->x + 1);
        fetch(m, 0xD4CA, 2);  m->x = nz(m, m->x + 1);
        fetch(m, 0xD4CB, 2);  m->x = nz(m, m->x + 1);
        fetch(m, 0xD4CC, 2);  m->x = nz(m, m->x + 1);
        return leave(m, 0xD4CD, Fallthrough);
    }

    case 0xD4CD: {
        fetch(m, 0xD4CD, 2);  m->a = nz(m, read8(m, 0x0000));
        fetch(m, 0xD4CF, 2);  m->p &= ~Carry;
        fetch(m, 0xD4D0, 2);  m->a = add_carry(m, 0x08);
        fetch(m, 0xD4D2, 2);  write8(m, 0x0000, m->a);
        fetch(m, 0xD4D4, 2);  if (!(m->p & Carry)) return branch(m, 0xD4D6, 0xD4D8);
        return leave(m, 0xD4D6, Fallthrough);
    }

    case 0xD4D6: {
        fetch(m, 0xD4D6, 2);  { Word at = 0x0001; Byte old = modify(m, at); write8(m, at, nz(m, old + 1)); }
        return leave(m, 0xD4D8, Fallthrough);
    }

    case 0xD4D8: {
        fetch(m, 0xD4D8, 2);  m->y = nz(m, m->y - 1);
        fetch(m, 0xD4D9, 2);  if (!(m->p & Negative)) return branch(m, 0xD4DB, 0xD4AE);
        return leave(m, 0xD4DB, Fallthrough);
    }

    case 0xD4DB: {
        fetch(m, 0xD4DB, 2);  write8(m, kf_sprLenA_004B, m->x);
        return leave(m, kf_ObjWalkClc_D4DD, Fallthrough);
    }

    case kf_ObjWalkClc_D4DD: {
        // @D4DD Clear carry even when drawing was skipped. A walk with no fractional overflow also exits here.
        fetch(m, 0xD4DD, 2);  m->p &= ~Carry;
        fetch(m, 0xD4DE, 2);  read8(m, 0x100 + m->sp); m->pc = pull_pc(m);
        read8(m, m->pc++); return SubReturn;
    }

    case kf_BossWalkLeft_D4DF: {
        // @D4DF Load Y with -1 px so the next whole step reduces world X.
        fetch(m, 0xD4DF, 2);  m->y = nz(m, 0xFF);
        fetch(m, 0xD4E1, 2);  if (!(m->p & Zero)) return branch(m, kf_BossWalkRight_D4E3, kf_BossWalk_D4E5);
        return leave(m, kf_BossWalkRight_D4E3, Fallthrough);
    }

    case kf_BossWalkRight_D4E3: {
        // @D4E3 Load Y with +1 px and let the walk accumulator decide whether to move.
        fetch(m, 0xD4E3, 2);  m->y = nz(m, 0x01);
        return leave(m, kf_BossWalk_D4E5, Fallthrough);
    }

    case kf_BossWalk_D4E5: {
        // @D4E5 Select boss slot 5 while preserving the signed horizontal step in Y.
        fetch(m, 0xD4E5, 2);  m->x = nz(m, 0x05);
        return leave(m, kf_ObjWalkStep_D4E7, Fallthrough);
    }

    case kf_ObjWalkStep_D4E7: {
        // @D4E7 Toggle the pose when $30 expires and apply Y to world X only when the fraction at $049D overflows.
        fetch(m, 0xD4E7, 2);  m->a = nz(m, read8(m, 0x0030));
        fetch(m, 0xD4E9, 2);  if (!(m->p & Zero)) return branch(m, 0xD4EB, 0xD4F6);
        return leave(m, 0xD4EB, Fallthrough);
    }

    case 0xD4EB: {
        fetch(m, 0xD4EB, 3);  m->a = nz(m, read8(m, kf_walkPoseTime_038A));
        fetch(m, 0xD4EE, 2);  write8(m, 0x0030, m->a);
        fetch(m, 0xD4F0, 2);  m->a = nz(m, read8(m, zp_index(m, kf_objPose_00B7, m->x)));
        fetch(m, 0xD4F2, 2);  m->a = nz(m, m->a ^ 0x01);
        fetch(m, 0xD4F4, 2);  write8(m, zp_index(m, kf_objPose_00B7, m->x), m->a);
        return leave(m, 0xD4F6, Fallthrough);
    }

    case 0xD4F6: {
        fetch(m, 0xD4F6, 3);  m->a = nz(m, read8(m, 0x049D));
        fetch(m, 0xD4F9, 2);  m->p &= ~Carry;
        fetch(m, 0xD4FA, 3);  m->a = add_carry(m, read8(m, kf_walkSpeedFrac_038B));
        fetch(m, 0xD4FD, 3);  write8(m, 0x049D, m->a);
        fetch(m, 0xD500, 2);  if (!(m->p & Carry)) return branch(m, 0xD502, kf_ObjWalkClc_D4DD);
        return leave(m, 0xD502, Fallthrough);
    }

    case 0xD502: {
        fetch(m, 0xD502, 3);  return leave(m, kf_AddObjWorldXY_B21F, Jump);
    }

    case kf_BossApproach_D505: {
        // @D505 Set carry and choose an attack count only when the stored 16-bit distance is below the floor threshold.
        fetch(m, 0xD505, 2);  m->y = nz(m, read8(m, kf_floor_005F));
        fetch(m, 0xD507, 2);  m->x = nz(m, 0x05);
        fetch(m, 0xD509, 3);  m->a = nz(m, read8(m, indexed(m, kf_objDistanceHi_04E3, m->x, false)));
        fetch(m, 0xD50C, 2);  if (!(m->p & Zero)) return branch(m, 0xD50E, kf_BossWalkToPlayer_D548);
        return leave(m, 0xD50E, Fallthrough);
    }

    case 0xD50E: {
        fetch(m, 0xD50E, 3);  m->a = nz(m, read8(m, indexed(m, kf_objDistance_04DC, m->x, false)));
        fetch(m, 0xD511, 3);  Byte rhs = read8(m, indexed(m, kf_BossAttackRange_CDEC, m->y, false)); compare(m, m->a, rhs);
        fetch(m, 0xD514, 2);  if (m->a >= rhs) return branch(m, 0xD516, kf_BossWalkToPlayer_D548);
        return leave(m, 0xD516, Fallthrough);
    }

    case 0xD516: {
        fetch(m, 0xD516, 2);  m->a = nz(m, 0x00);
        fetch(m, 0xD518, 2);  write8(m, 0x0030, m->a);
        return leave(m, kf_SetBossAttackCount_D51A, Fallthrough);
    }

    case kf_SetBossAttackCount_D51A: {
        // @D51A Compute twice the difficulty in $00 but read the first two count thresholds for the floor regardless.
        fetch(m, 0xD51A, 2);  m->a = nz(m, read8(m, kf_difficulty_00BE));
        fetch(m, 0xD51C, 2);  m->a = shift_left(m, m->a, false);
        fetch(m, 0xD51D, 2);  write8(m, 0x0000, m->a);
        fetch(m, 0xD51F, 2);  m->y = nz(m, read8(m, kf_floor_005F));
        fetch(m, 0xD521, 3);  m->a = nz(m, read8(m, indexed(m, kf_BossCountLo_CF76, m->y, false)));
        fetch(m, 0xD524, 2);  write8(m, 0x0001, m->a);
        fetch(m, 0xD526, 3);  m->a = nz(m, read8(m, indexed(m, kf_BossCountHi_CF7B, m->y, false)));
        fetch(m, 0xD529, 2);  write8(m, 0x0002, m->a);
        fetch(m, 0xD52B, 2);  m->y = nz(m, 0x00);
        fetch(m, 0xD52D, 2);  m->x = nz(m, 0x01);
        fetch(m, 0xD52F, 2);  m->a = nz(m, read8(m, kf_rngState_0018));
        fetch(m, 0xD531, 2);  Byte rhs = read8(m, indexed(m, pointer(m, 0x0001), m->y, false)); compare(m, m->a, rhs);
        fetch(m, 0xD533, 2);  if (m->a < rhs) return branch(m, 0xD535, 0xD53C);
        return leave(m, 0xD535, Fallthrough);
    }

    case 0xD535: {
        fetch(m, 0xD535, 2);  m->y = nz(m, m->y + 1);
        fetch(m, 0xD536, 2);  m->x = nz(m, m->x + 1);
        fetch(m, 0xD537, 2);  Byte rhs = read8(m, indexed(m, pointer(m, 0x0001), m->y, false)); compare(m, m->a, rhs);
        fetch(m, 0xD539, 2);  if (m->a >= rhs) return branch(m, 0xD53B, 0xD53C);
        return leave(m, 0xD53B, Fallthrough);
    }

    case 0xD53B: {
        fetch(m, 0xD53B, 2);  m->x = nz(m, m->x + 1);
        return leave(m, 0xD53C, Fallthrough);
    }

    case 0xD53C: {
        // @D53C Override the random count with 3 attacks for the boomerang thrower on floor index 1.
        fetch(m, 0xD53C, 2);  m->a = nz(m, read8(m, kf_floor_005F));
        fetch(m, 0xD53E, 2);  Byte rhs = 0x01; compare(m, m->a, rhs);
        fetch(m, 0xD540, 2);  if (m->a != rhs) return branch(m, 0xD542, 0xD544);
        return leave(m, 0xD542, Fallthrough);
    }

    case 0xD542: {
        fetch(m, 0xD542, 2);  m->x = nz(m, 0x03);
        return leave(m, 0xD544, Fallthrough);
    }

    case 0xD544: {
        fetch(m, 0xD544, 2);  write8(m, kf_bossAttacksLeft_007C, m->x);
        fetch(m, 0xD546, 2);  m->p |= Carry;
        fetch(m, 0xD547, 2);  read8(m, 0x100 + m->sp); m->pc = pull_pc(m);
        read8(m, m->pc++); return SubReturn;
    }

    case kf_BossWalkToPlayer_D548: {
        // @D548 Wait from the floor's stop page through page 4 unless the Wizard faces right.
        fetch(m, 0xD548, 2);  m->a = nz(m, read8(m, 0x00E4));
        fetch(m, 0xD54A, 3);  Byte rhs = read8(m, indexed(m, kf_BossWaitPage_CDF1, m->y, false)); compare(m, m->a, rhs);
        fetch(m, 0xD54D, 2);  if (m->a < rhs) return branch(m, 0xD54F, 0xD55F);
        return leave(m, 0xD54F, Fallthrough);
    }

    case 0xD54F: {
        fetch(m, 0xD54F, 2);  m->a = nz(m, read8(m, 0x008C));
        fetch(m, 0xD551, 2);  Byte rhs = 0x06; compare(m, m->a, rhs);
        fetch(m, 0xD553, 2);  if (m->a != rhs) return branch(m, 0xD555, 0xD559);
        return leave(m, 0xD555, Fallthrough);
    }

    case 0xD555: {
        fetch(m, 0xD555, 2);  m->a = nz(m, read8(m, 0x00C5));
        fetch(m, 0xD557, 2);  if (!(m->p & Zero)) return branch(m, 0xD559, kf_BossGoRight_D566);
        return leave(m, 0xD559, Fallthrough);
    }

    case 0xD559: {
        fetch(m, 0xD559, 2);  m->a = nz(m, read8(m, 0x00E4));
        fetch(m, 0xD55B, 2);  Byte rhs = 0x05; compare(m, m->a, rhs);
        fetch(m, 0xD55D, 2);  if (m->a < rhs) return branch(m, 0xD55F, kf_BossWalkDone_D59E);
        return leave(m, 0xD55F, Fallthrough);
    }

    case 0xD55F: {
        fetch(m, 0xD55F, 2);  m->a = nz(m, read8(m, 0x00C5));
        fetch(m, 0xD561, 2);  if (!(m->p & Zero)) return branch(m, kf_BossGoLeft_D563, kf_BossGoRight_D566);
        return leave(m, kf_BossGoLeft_D563, Fallthrough);
    }

    case kf_BossGoLeft_D563: {
        // @D563 Walk left for a left-facing approach or a right-facing retreat.
        fetch(m, 0xD563, 3);  return leave(m, kf_BossWalkLeft_D4DF, Jump);
    }

    case kf_BossGoRight_D566: {
        // @D566 Walk right for a right-facing approach or a left-facing retreat.
        fetch(m, 0xD566, 3);  return leave(m, kf_BossWalkRight_D4E3, Jump);
    }

    case kf_BossBackOff_D569: {
        // @D569 Retreat opposite the facing direction until $44 expires or a world position limit stops the boss.
        fetch(m, 0xD569, 2);  m->a = nz(m, read8(m, 0x0044));
        fetch(m, 0xD56B, 2);  if (m->p & Zero) return branch(m, 0xD56D, 0xD597);
        return leave(m, 0xD56D, Fallthrough);
    }

    case 0xD56D: {
        fetch(m, 0xD56D, 2);  m->a = nz(m, read8(m, 0x00E4));
        fetch(m, 0xD56F, 2);  if (m->p & Zero) return branch(m, 0xD571, 0xD58B);
        return leave(m, 0xD571, Fallthrough);
    }

    case 0xD571: {
        fetch(m, 0xD571, 2);  m->a = nz(m, read8(m, 0x008C));
        fetch(m, 0xD573, 2);  Byte rhs = 0x06; compare(m, m->a, rhs);
        fetch(m, 0xD575, 2);  if (m->a != rhs) return branch(m, 0xD577, 0xD57D);
        return leave(m, 0xD577, Fallthrough);
    }

    case 0xD577: {
        fetch(m, 0xD577, 2);  m->a = nz(m, read8(m, 0x00E4));
        fetch(m, 0xD579, 2);  Byte rhs = 0x04; compare(m, m->a, rhs);
        fetch(m, 0xD57B, 2);  if (m->a < rhs) return branch(m, 0xD57D, 0xD597);
        return leave(m, 0xD57D, Fallthrough);
    }

    case 0xD57D: {
        fetch(m, 0xD57D, 2);  m->a = nz(m, read8(m, 0x00E4));
        fetch(m, 0xD57F, 2);  Byte rhs = 0x06; compare(m, m->a, rhs);
        fetch(m, 0xD581, 2);  if (m->a != rhs) return branch(m, 0xD583, 0xD591);
        return leave(m, 0xD583, Fallthrough);
    }

    case 0xD583: {
        fetch(m, 0xD583, 2);  m->a = nz(m, read8(m, 0x00D3));
        fetch(m, 0xD585, 2);  Byte rhs = 0x90; compare(m, m->a, rhs);
        fetch(m, 0xD587, 2);  if (m->a >= rhs) return branch(m, 0xD589, 0xD597);
        return leave(m, 0xD589, Fallthrough);
    }

    case 0xD589: {
        fetch(m, 0xD589, 2);  if (!(m->p & Carry)) return branch(m, 0xD58B, 0xD591);
        return leave(m, 0xD58B, Fallthrough);
    }

    case 0xD58B: {
        fetch(m, 0xD58B, 2);  m->a = nz(m, read8(m, 0x00D3));
        fetch(m, 0xD58D, 2);  Byte rhs = 0x70; compare(m, m->a, rhs);
        fetch(m, 0xD58F, 2);  if (m->a < rhs) return branch(m, 0xD591, 0xD597);
        return leave(m, 0xD591, Fallthrough);
    }

    case 0xD591: {
        fetch(m, 0xD591, 2);  m->a = nz(m, read8(m, 0x00C5));
        fetch(m, 0xD593, 2);  if (m->p & Zero) return branch(m, 0xD595, kf_BossGoRight_D566);
        return leave(m, 0xD595, Fallthrough);
    }

    case 0xD595: {
        fetch(m, 0xD595, 2);  if (!(m->p & Zero)) return branch(m, 0xD597, kf_BossGoLeft_D563);
        return leave(m, 0xD597, Fallthrough);
    }

    case 0xD597: {
        fetch(m, 0xD597, 2);  m->a = nz(m, 0x00);
        fetch(m, 0xD599, 2);  write8(m, 0x0044, m->a);
        fetch(m, 0xD59B, 2);  { Word at = kf_bossPhase_007B; Byte old = modify(m, at); write8(m, at, shift_right(m, old, false)); }
        fetch(m, 0xD59D, 2);  m->p |= Carry;
        return leave(m, kf_BossWalkDone_D59E, Fallthrough);
    }

    case kf_BossWalkDone_D59E: {
        // @D59E Carry distinguishes a completed retreat from an approach stalled on the wait page.
        fetch(m, 0xD59E, 2);  read8(m, 0x100 + m->sp); m->pc = pull_pc(m);
        read8(m, m->pc++); return SubReturn;
    }

    case 0xD59F: {
        // @D59F Provisional code after RTS selects a delay from $CDF6. The map traversal and ten original runs never entered here.
        fetch(m, 0xD59F, 2);  m->a = nz(m, read8(m, 0x001A));
        fetch(m, 0xD5A1, 2);  m->a = nz(m, m->a & 0x03);
        fetch(m, 0xD5A3, 2);  m->y = nz(m, m->a);
        fetch(m, 0xD5A4, 3);  m->a = nz(m, read8(m, indexed(m, kf_BossBackOffTimeUnused_CDF6, m->y, false)));
        fetch(m, 0xD5A7, 2);  if (!(m->p & Zero)) return branch(m, kf_StartBossBackOff_D5A9, kf_SetBossBackOff_D5BA);
        return leave(m, kf_StartBossBackOff_D5A9, Fallthrough);
    }

    case kf_StartBossBackOff_D5A9: {
        // @D5A9 Combine difficulty with the low two bits of $1A to pick one of four retreat delays per level.
        fetch(m, 0xD5A9, 2);  m->a = nz(m, read8(m, 0x001A));
        fetch(m, 0xD5AB, 2);  m->a = nz(m, m->a & 0x03);
        fetch(m, 0xD5AD, 2);  write8(m, 0x0000, m->a);
        fetch(m, 0xD5AF, 2);  m->a = nz(m, read8(m, kf_difficulty_00BE));
        fetch(m, 0xD5B1, 2);  m->a = shift_left(m, m->a, false);
        fetch(m, 0xD5B2, 2);  m->a = shift_left(m, m->a, false);
        fetch(m, 0xD5B3, 2);  m->p &= ~Carry;
        fetch(m, 0xD5B4, 2);  m->a = add_carry(m, read8(m, 0x0000));
        fetch(m, 0xD5B6, 2);  m->y = nz(m, m->a);
        fetch(m, 0xD5B7, 3);  m->a = nz(m, read8(m, indexed(m, kf_BossBackOffTime_CE14, m->y, false)));
        return leave(m, kf_SetBossBackOff_D5BA, Fallthrough);
    }

    case kf_SetBossBackOff_D5BA: {
        // @D5BA Store the delay in $44, enter phase 1 and reset the step. Mr. X starts in pose 2.
        fetch(m, 0xD5BA, 2);  write8(m, 0x0044, m->a);
        fetch(m, 0xD5BC, 2);  m->a = nz(m, 0x01);
        fetch(m, 0xD5BE, 2);  write8(m, kf_bossPhase_007B, m->a);
        fetch(m, 0xD5C0, 2);  m->a = shift_right(m, m->a, false);
        fetch(m, 0xD5C1, 2);  write8(m, kf_bossStep_007A, m->a);
        fetch(m, 0xD5C3, 2);  m->y = nz(m, read8(m, kf_floor_005F));
        fetch(m, 0xD5C5, 2);  Byte rhs = 0x04; compare(m, m->y, rhs);
        fetch(m, 0xD5C7, 2);  if (m->y != rhs) return branch(m, 0xD5C9, 0xD5CB);
        return leave(m, 0xD5C9, Fallthrough);
    }

    case 0xD5C9: {
        fetch(m, 0xD5C9, 2);  m->a = nz(m, 0x02);
        return leave(m, 0xD5CB, Fallthrough);
    }

    case 0xD5CB: {
        fetch(m, 0xD5CB, 2);  write8(m, 0x00BC, m->a);
        fetch(m, 0xD5CD, 2);  read8(m, 0x100 + m->sp); m->pc = pull_pc(m);
        read8(m, m->pc++); return SubReturn;
    }

    case kf_ChooseBossAttack_D5CE: {
        // @D5CE Compare $19 with the floor's threshold pair for this difficulty. A roll of $FF skips attack 4.
        fetch(m, 0xD5CE, 2);  m->y = nz(m, read8(m, kf_floor_005F));
        fetch(m, 0xD5D0, 3);  m->a = nz(m, read8(m, indexed(m, kf_BossChoiceLo_CF4C, m->y, false)));
        fetch(m, 0xD5D3, 2);  write8(m, 0x0000, m->a);
        fetch(m, 0xD5D5, 3);  m->a = nz(m, read8(m, indexed(m, kf_BossChoiceHi_CF51, m->y, false)));
        fetch(m, 0xD5D8, 2);  write8(m, 0x0001, m->a);
        fetch(m, 0xD5DA, 2);  m->a = nz(m, 0x00);
        fetch(m, 0xD5DC, 2);  write8(m, 0x0002, m->a);
        fetch(m, 0xD5DE, 2);  m->a = nz(m, read8(m, kf_difficulty_00BE));
        fetch(m, 0xD5E0, 2);  m->a = shift_left(m, m->a, false);
        fetch(m, 0xD5E1, 2);  m->y = nz(m, m->a);
        fetch(m, 0xD5E2, 2);  { Word at = 0x0002; Byte old = modify(m, at); write8(m, at, nz(m, old + 1)); }
        fetch(m, 0xD5E4, 2);  { Word at = 0x0002; Byte old = modify(m, at); write8(m, at, nz(m, old + 1)); }
        fetch(m, 0xD5E6, 2);  m->a = nz(m, read8(m, 0x0019));
        fetch(m, 0xD5E8, 2);  Byte rhs = read8(m, indexed(m, pointer(m, 0x0000), m->y, false)); compare(m, m->a, rhs);
        fetch(m, 0xD5EA, 2);  if (m->a < rhs) return branch(m, 0xD5EC, 0xD5FA);
        return leave(m, 0xD5EC, Fallthrough);
    }

    case 0xD5EC: {
        fetch(m, 0xD5EC, 2);  m->y = nz(m, m->y + 1);
        fetch(m, 0xD5ED, 2);  { Word at = 0x0002; Byte old = modify(m, at); write8(m, at, nz(m, old + 1)); }
        fetch(m, 0xD5EF, 2);  Byte rhs = read8(m, indexed(m, pointer(m, 0x0000), m->y, false)); compare(m, m->a, rhs);
        fetch(m, 0xD5F1, 2);  if (m->a < rhs) return branch(m, 0xD5F3, 0xD5FA);
        return leave(m, 0xD5F3, Fallthrough);
    }

    case 0xD5F3: {
        fetch(m, 0xD5F3, 2);  Byte rhs = 0xFF; compare(m, m->a, rhs);
        fetch(m, 0xD5F5, 2);  if (m->a == rhs) return branch(m, 0xD5F7, 0xD5FA);
        return leave(m, 0xD5F7, Fallthrough);
    }

    case 0xD5F7: {
        fetch(m, 0xD5F7, 2);  m->a = nz(m, 0x04);
        fetch(m, 0xD5F9, 2);  read8(m, 0x100 + m->sp); m->pc = pull_pc(m);
        read8(m, m->pc++); return SubReturn;
    }

    case 0xD5FA: {
        fetch(m, 0xD5FA, 2);  m->y = nz(m, read8(m, 0x0002));
        fetch(m, 0xD5FC, 2);  m->a = nz(m, m->y);
        fetch(m, 0xD5FD, 2);  read8(m, 0x100 + m->sp); m->pc = pull_pc(m);
        read8(m, m->pc++); return SubReturn;
    }

    case kf_WorldToScreenX_D5FE: {
        // @D5FE Subtract scroll from all 17 world positions, biasing the visible screen page to 1.
        fetch(m, 0xD5FE, 2);  m->x = nz(m, 0x10);
        return leave(m, 0xD600, Fallthrough);
    }

    case 0xD600: {
        fetch(m, 0xD600, 2);  m->a = nz(m, read8(m, zp_index(m, kf_objWorldXHi_00DF, m->x)));
        fetch(m, 0xD602, 2);  m->p |= Carry;
        fetch(m, 0xD603, 2);  m->a = add_carry(m, (Byte)~read8(m, kf_scrollPage_0065));
        fetch(m, 0xD605, 2);  write8(m, zp_index(m, kf_objXHi_009F, m->x), m->a);
        fetch(m, 0xD607, 2);  m->a = nz(m, read8(m, zp_index(m, kf_objWorldX_00CE, m->x)));
        fetch(m, 0xD609, 2);  m->p |= Carry;
        fetch(m, 0xD60A, 2);  m->a = add_carry(m, (Byte)~read8(m, kf_scrollX_0012));
        fetch(m, 0xD60C, 2);  write8(m, zp_index(m, kf_objX_008E, m->x), m->a);
        fetch(m, 0xD60E, 2);  if (!(m->p & Carry)) return branch(m, 0xD610, 0xD612);
        return leave(m, 0xD610, Fallthrough);
    }

    case 0xD610: {
        fetch(m, 0xD610, 2);  { Word at = zp_index(m, kf_objXHi_009F, m->x); Byte old = modify(m, at); write8(m, at, nz(m, old + 1)); }
        return leave(m, 0xD612, Fallthrough);
    }

    case 0xD612: {
        fetch(m, 0xD612, 2);  m->x = nz(m, m->x - 1);
        fetch(m, 0xD613, 2);  if (!(m->p & Negative)) return branch(m, kf_BoomerangDone_D615, 0xD600);
        return leave(m, kf_BoomerangDone_D615, Fallthrough);
    }

    case kf_BoomerangDone_D615: {
        // @D615 Exit after projecting the last slot or when the second boomerang cannot start.
        fetch(m, 0xD615, 2);  read8(m, 0x100 + m->sp); m->pc = pull_pc(m);
        read8(m, m->pc++); return SubReturn;
    }

    case kf_SpawnBoomerang_D616: {
        // @D616 Arm the first throw if both slots are idle. A second needs $30 clear, a nonzero step and slot 0 in state 3.
        fetch(m, 0xD616, 3);  m->a = nz(m, read8(m, kf_boomerangState_03F8));
        fetch(m, 0xD619, 3);  m->a = nz(m, m->a | read8(m, 0x03F9));
        fetch(m, 0xD61C, 2);  if (!(m->p & Zero)) return branch(m, 0xD61E, 0xD63A);
        return leave(m, 0xD61E, Fallthrough);
    }

    case 0xD61E: {
        fetch(m, 0xD61E, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0xD620); read8(m, 0xD620);
        return leave(m, kf_RandomByDifficulty_D658, Call); /* resumes at 0xD621 unless redirected */
    }

    case 0xD621: {
        fetch(m, 0xD621, 3);  write8(m, kf_boomerangKind_0406, m->a);
        fetch(m, 0xD624, 2);  m->a = nz(m, read8(m, 0x0000));
        fetch(m, 0xD626, 3);  write8(m, kf_boomerangArcStep_040C, m->a);
        fetch(m, 0xD629, 2);  m->x = nz(m, 0x00);
        return leave(m, 0xD62B, Fallthrough);
    }

    case 0xD62B: {
        fetch(m, 0xD62B, 2);  m->a = nz(m, 0x01);
        fetch(m, 0xD62D, 3);  write8(m, indexed(m, kf_boomerangState_03F8, m->x, true), m->a);
        fetch(m, 0xD630, 3);  write8(m, indexed(m, kf_boomerangLive_040E, m->x, true), m->a);
        fetch(m, 0xD633, 2);  m->a = nz(m, 0x06);
        fetch(m, 0xD635, 2);  write8(m, 0x0030, m->a);
        fetch(m, 0xD637, 3);  return leave(m, kf_SetBoomerangPose_D689, Jump);
    }

    case 0xD63A: {
        fetch(m, 0xD63A, 2);  m->a = nz(m, read8(m, 0x0030));
        fetch(m, 0xD63C, 2);  if (!(m->p & Zero)) return branch(m, 0xD63E, kf_BoomerangDone_D615);
        return leave(m, 0xD63E, Fallthrough);
    }

    case 0xD63E: {
        fetch(m, 0xD63E, 2);  m->a = nz(m, read8(m, kf_bossStep_007A));
        fetch(m, 0xD640, 2);  if (m->p & Zero) return branch(m, 0xD642, kf_BoomerangDone_D615);
        return leave(m, 0xD642, Fallthrough);
    }

    case 0xD642: {
        fetch(m, 0xD642, 3);  m->a = nz(m, read8(m, kf_boomerangState_03F8));
        fetch(m, 0xD645, 2);  Byte rhs = 0x03; compare(m, m->a, rhs);
        fetch(m, 0xD647, 2);  if (m->a != rhs) return branch(m, 0xD649, kf_BoomerangDone_D615);
        return leave(m, 0xD649, Fallthrough);
    }

    case 0xD649: {
        fetch(m, 0xD649, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0xD64B); read8(m, 0xD64B);
        return leave(m, kf_RandomByDifficulty_D658, Call); /* resumes at 0xD64C unless redirected */
    }

    case 0xD64C: {
        fetch(m, 0xD64C, 3);  write8(m, 0x0407, m->a);
        fetch(m, 0xD64F, 2);  m->a = nz(m, read8(m, 0x0000));
        fetch(m, 0xD651, 3);  write8(m, 0x040D, m->a);
        fetch(m, 0xD654, 2);  m->x = nz(m, 0x01);
        fetch(m, 0xD656, 2);  if (!(m->p & Zero)) return branch(m, kf_RandomByDifficulty_D658, 0xD62B);
        return leave(m, kf_RandomByDifficulty_D658, Fallthrough);
    }

    case kf_RandomByDifficulty_D658: {
        // @D658 Use three difficulty thresholds to choose a pair of results, the throw kind in A and arc index in $00.
        fetch(m, 0xD658, 2);  m->a = nz(m, read8(m, kf_difficulty_00BE));
        fetch(m, 0xD65A, 2);  m->a = shift_left(m, m->a, false);
        fetch(m, 0xD65B, 2);  m->a = shift_left(m, m->a, false);
        fetch(m, 0xD65C, 2);  m->y = nz(m, m->a);
        fetch(m, 0xD65D, 2);  m->x = nz(m, 0x00);
        fetch(m, 0xD65F, 2);  m->a = nz(m, read8(m, 0x0019));
        fetch(m, 0xD661, 3);  Byte rhs = read8(m, indexed(m, kf_DifficultyThresholds_CE4E, m->y, false)); compare(m, m->a, rhs);
        fetch(m, 0xD664, 2);  if (m->a < rhs) return branch(m, 0xD666, 0xD673);
        return leave(m, 0xD666, Fallthrough);
    }

    case 0xD666: {
        fetch(m, 0xD666, 2);  m->x = nz(m, m->x + 1);
        fetch(m, 0xD667, 3);  Byte rhs = read8(m, indexed(m, 0xCE4F, m->y, false)); compare(m, m->a, rhs);
        fetch(m, 0xD66A, 2);  if (m->a < rhs) return branch(m, 0xD66C, 0xD673);
        return leave(m, 0xD66C, Fallthrough);
    }

    case 0xD66C: {
        fetch(m, 0xD66C, 2);  m->x = nz(m, m->x + 1);
        fetch(m, 0xD66D, 3);  Byte rhs = read8(m, indexed(m, 0xCE50, m->y, false)); compare(m, m->a, rhs);
        fetch(m, 0xD670, 2);  if (m->a < rhs) return branch(m, 0xD672, 0xD673);
        return leave(m, 0xD672, Fallthrough);
    }

    case 0xD672: {
        fetch(m, 0xD672, 2);  m->x = nz(m, m->x + 1);
        return leave(m, 0xD673, Fallthrough);
    }

    case 0xD673: {
        fetch(m, 0xD673, 3);  m->a = nz(m, read8(m, indexed(m, kf_RandomResultB_CE62, m->x, false)));
        fetch(m, 0xD676, 2);  write8(m, 0x0000, m->a);
        fetch(m, 0xD678, 3);  m->a = nz(m, read8(m, indexed(m, kf_RandomResultA_CE5E, m->x, false)));
        fetch(m, 0xD67B, 2);  read8(m, 0x100 + m->sp); m->pc = pull_pc(m);
        read8(m, m->pc++); return SubReturn;
    }

    case kf_SetBoomerangThrowPose_D67C: {
        // @D67C Skip idle slots and hold the pose while $30 runs, except in catch state 5.
        fetch(m, 0xD67C, 3);  m->a = nz(m, read8(m, indexed(m, kf_boomerangState_03F8, m->x, false)));
        fetch(m, 0xD67F, 2);  if (m->p & Zero) return branch(m, 0xD681, kf_SetBoomerangPoseDone_D696);
        return leave(m, 0xD681, Fallthrough);
    }

    case 0xD681: {
        fetch(m, 0xD681, 2);  Byte rhs = 0x05; compare(m, m->a, rhs);
        fetch(m, 0xD683, 2);  if (m->a == rhs) return branch(m, 0xD685, kf_SetBoomerangPose_D689);
        return leave(m, 0xD685, Fallthrough);
    }

    case 0xD685: {
        fetch(m, 0xD685, 2);  m->a = nz(m, read8(m, 0x0030));
        fetch(m, 0xD687, 2);  if (!(m->p & Zero)) return branch(m, kf_SetBoomerangPose_D689, kf_SetBoomerangPoseDone_D696);
        return leave(m, kf_SetBoomerangPose_D689, Fallthrough);
    }

    case kf_SetBoomerangPose_D689: {
        // @D689 Index the thrower's pose table with the sum of the boomerang state and kind.
        fetch(m, 0xD689, 3);  m->a = nz(m, read8(m, indexed(m, kf_boomerangState_03F8, m->x, false)));
        fetch(m, 0xD68C, 2);  m->p &= ~Carry;
        fetch(m, 0xD68D, 3);  m->a = add_carry(m, read8(m, indexed(m, kf_boomerangKind_0406, m->x, false)));
        fetch(m, 0xD690, 2);  m->y = nz(m, m->a);
        fetch(m, 0xD691, 3);  m->a = nz(m, read8(m, indexed(m, kf_BoomerangThrowPoses_CE28, m->y, false)));
        fetch(m, 0xD694, 2);  write8(m, 0x00BC, m->a);
        return leave(m, kf_SetBoomerangPoseDone_D696, Fallthrough);
    }

    case kf_SetBoomerangPoseDone_D696: {
        // @D696 Leave X on the current slot so the caller can check both throws in descending order.
        fetch(m, 0xD696, 2);  read8(m, 0x100 + m->sp); m->pc = pull_pc(m);
        read8(m, m->pc++); return SubReturn;
    }

    case kf_UpdateBoomerangs_D697: {
        // @D697 Update slot 1 before slot 0. Both throws share $30 for release and catch delays.
        fetch(m, 0xD697, 2);  m->x = nz(m, 0x01);
        return leave(m, 0xD699, Fallthrough);
    }

    case 0xD699: {
        fetch(m, 0xD699, 3);  m->a = nz(m, read8(m, indexed(m, kf_boomerangState_03F8, m->x, false)));
        fetch(m, 0xD69C, 2);  if (m->p & Zero) return branch(m, 0xD69E, 0xD6E3);
        return leave(m, 0xD69E, Fallthrough);
    }

    case 0xD69E: {
        fetch(m, 0xD69E, 2);  Byte rhs = 0x01; compare(m, m->a, rhs);
        fetch(m, 0xD6A0, 2);  if (m->a != rhs) return branch(m, 0xD6A2, 0xD6D7);
        return leave(m, 0xD6A2, Fallthrough);
    }

    case 0xD6A2: {
        fetch(m, 0xD6A2, 2);  m->a = nz(m, read8(m, 0x0030));
        fetch(m, 0xD6A4, 2);  if (!(m->p & Zero)) return branch(m, 0xD6A6, 0xD6E3);
        return leave(m, 0xD6A6, Fallthrough);
    }

    case 0xD6A6: {
        fetch(m, 0xD6A6, 2);  m->a = nz(m, 0x02);
        fetch(m, 0xD6A8, 3);  write8(m, indexed(m, kf_boomerangState_03F8, m->x, true), m->a);
        // @D6AB Subtract 22 px from the boss's low X byte and copy the high byte without propagating a borrow.
        fetch(m, 0xD6AB, 2);  m->a = nz(m, read8(m, 0x0093));
        fetch(m, 0xD6AD, 2);  m->p |= Carry;
        fetch(m, 0xD6AE, 2);  m->a = add_carry(m, (Byte)~0x16);
        fetch(m, 0xD6B0, 3);  write8(m, indexed(m, kf_boomerangX_0400, m->x, true), m->a);
        fetch(m, 0xD6B3, 2);  m->a = nz(m, 0x00);
        fetch(m, 0xD6B5, 3);  write8(m, indexed(m, kf_boomerangSpeed_0408, m->x, true), m->a);
        fetch(m, 0xD6B8, 3);  write8(m, indexed(m, kf_boomerangFrame_040A, m->x, true), m->a);
        fetch(m, 0xD6BB, 2);  m->a = nz(m, read8(m, 0x00A4));
        fetch(m, 0xD6BD, 3);  write8(m, indexed(m, kf_boomerangXHi_0402, m->x, true), m->a);
        fetch(m, 0xD6C0, 2);  m->y = nz(m, 0xA8);
        fetch(m, 0xD6C2, 3);  m->a = nz(m, read8(m, indexed(m, kf_boomerangKind_0406, m->x, false)));
        fetch(m, 0xD6C5, 2);  if (m->p & Negative) return branch(m, 0xD6C7, 0xD6CF);
        return leave(m, 0xD6C7, Fallthrough);
    }

    case 0xD6C7: {
        fetch(m, 0xD6C7, 2);  Byte rhs = 0x09; compare(m, m->a, rhs);
        fetch(m, 0xD6C9, 2);  if (m->a == rhs) return branch(m, 0xD6CB, 0xD6D1);
        return leave(m, 0xD6CB, Fallthrough);
    }

    case 0xD6CB: {
        fetch(m, 0xD6CB, 2);  Byte rhs = 0x0E; compare(m, m->a, rhs);
        fetch(m, 0xD6CD, 2);  if (m->a == rhs) return branch(m, 0xD6CF, 0xD6D1);
        return leave(m, 0xD6CF, Fallthrough);
    }

    case 0xD6CF: {
        fetch(m, 0xD6CF, 2);  m->y = nz(m, 0x92);
        return leave(m, 0xD6D1, Fallthrough);
    }

    case 0xD6D1: {
        fetch(m, 0xD6D1, 2);  m->a = nz(m, m->y);
        fetch(m, 0xD6D2, 3);  write8(m, indexed(m, kf_boomerangY_0404, m->x, true), m->a);
        fetch(m, 0xD6D5, 2);  if (!(m->p & Zero)) return branch(m, 0xD6D7, 0xD6E3);
        return leave(m, 0xD6D7, Fallthrough);
    }

    case 0xD6D7: {
        fetch(m, 0xD6D7, 2);  Byte rhs = 0x02; compare(m, m->a, rhs);
        fetch(m, 0xD6D9, 2);  if (m->a != rhs) return branch(m, 0xD6DB, 0xD732);
        return leave(m, 0xD6DB, Fallthrough);
    }

    case 0xD6DB: {
        fetch(m, 0xD6DB, 3);  m->a = nz(m, read8(m, indexed(m, kf_boomerangSpeed_0408, m->x, false)));
        fetch(m, 0xD6DE, 2);  if (m->p & Negative) return branch(m, 0xD6E0, 0xD6E6);
        return leave(m, 0xD6E0, Fallthrough);
    }

    case 0xD6E0: {
        fetch(m, 0xD6E0, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0xD6E2); read8(m, 0xD6E2);
        return leave(m, kf_MoveBoomerang_D787, Call); /* resumes at 0xD6E3 unless redirected */
    }

    case 0xD6E3: {
        fetch(m, 0xD6E3, 3);  return leave(m, 0xD781, Jump);
    }

    case 0xD6E6: {
        // @D6E6 Turn after at least 128 px of outbound travel and apply the next vertical arc offset.
        fetch(m, 0xD6E6, 2);  m->a = nz(m, 0x03);
        fetch(m, 0xD6E8, 3);  write8(m, indexed(m, kf_boomerangState_03F8, m->x, true), m->a);
        fetch(m, 0xD6EB, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0xD6ED); read8(m, 0xD6ED);
        return leave(m, kf_MoveBoomerang_D787, Call); /* resumes at 0xD6EE unless redirected */
    }

    case 0xD6EE: {
        fetch(m, 0xD6EE, 3);  m->a = nz(m, read8(m, indexed(m, kf_boomerangArcStep_040C, m->x, false)));
        fetch(m, 0xD6F1, 2);  m->y = nz(m, m->a);
        fetch(m, 0xD6F2, 3);  m->a = nz(m, read8(m, indexed(m, kf_BoomerangArcDY_CE3C, m->y, false)));
        fetch(m, 0xD6F5, 2);  write8(m, 0x0000, m->a);
        fetch(m, 0xD6F7, 3);  m->a = nz(m, read8(m, indexed(m, kf_boomerangKind_0406, m->x, false)));
        fetch(m, 0xD6FA, 2);  Byte rhs = 0xFF; compare(m, m->a, rhs);
        fetch(m, 0xD6FC, 2);  if (m->a == rhs) return branch(m, 0xD6FE, 0xD706);
        return leave(m, 0xD6FE, Fallthrough);
    }

    case 0xD6FE: {
        fetch(m, 0xD6FE, 2);  Byte rhs = 0x09; compare(m, m->a, rhs);
        fetch(m, 0xD700, 2);  if (m->a == rhs) return branch(m, 0xD702, 0xD706);
        return leave(m, 0xD702, Fallthrough);
    }

    case 0xD702: {
        fetch(m, 0xD702, 2);  Byte rhs = 0x04; compare(m, m->a, rhs);
        fetch(m, 0xD704, 2);  if (m->a == rhs) return branch(m, 0xD706, 0xD70E);
        return leave(m, 0xD706, Fallthrough);
    }

    case 0xD706: {
        fetch(m, 0xD706, 2);  m->a = nz(m, read8(m, 0x0000));
        fetch(m, 0xD708, 2);  m->a = nz(m, m->a ^ 0xFF);
        fetch(m, 0xD70A, 2);  m->y = nz(m, m->a);
        fetch(m, 0xD70B, 2);  m->y = nz(m, m->y + 1);
        fetch(m, 0xD70C, 2);  write8(m, 0x0000, m->y);
        return leave(m, 0xD70E, Fallthrough);
    }

    case 0xD70E: {
        fetch(m, 0xD70E, 3);  m->a = nz(m, read8(m, indexed(m, kf_boomerangY_0404, m->x, false)));
        fetch(m, 0xD711, 2);  m->p &= ~Carry;
        fetch(m, 0xD712, 2);  m->a = add_carry(m, read8(m, 0x0000));
        fetch(m, 0xD714, 3);  write8(m, indexed(m, kf_boomerangY_0404, m->x, true), m->a);
        fetch(m, 0xD717, 3);  { Word at = indexed(m, kf_boomerangArcStep_040C, m->x, true); Byte old = modify(m, at); write8(m, at, nz(m, old - 1)); }
        fetch(m, 0xD71A, 3);  m->a = nz(m, read8(m, indexed(m, kf_boomerangArcStep_040C, m->x, false)));
        fetch(m, 0xD71D, 2);  Byte rhs = 0x09; compare(m, m->a, rhs);
        fetch(m, 0xD71F, 2);  if (m->a == rhs) return branch(m, 0xD721, 0xD726);
        return leave(m, 0xD721, Fallthrough);
    }

    case 0xD721: {
        fetch(m, 0xD721, 3);  m->a = nz(m, read8(m, indexed(m, kf_boomerangArcStep_040C, m->x, false)));
        fetch(m, 0xD724, 2);  if (!(m->p & Negative)) return branch(m, 0xD726, 0xD781);
        return leave(m, 0xD726, Fallthrough);
    }

    case 0xD726: {
        fetch(m, 0xD726, 2);  m->a = nz(m, 0x04);
        fetch(m, 0xD728, 3);  write8(m, indexed(m, kf_boomerangState_03F8, m->x, true), m->a);
        fetch(m, 0xD72B, 2);  m->a = nz(m, 0x00);
        fetch(m, 0xD72D, 3);  write8(m, indexed(m, kf_boomerangSpeed_0408, m->x, true), m->a);
        fetch(m, 0xD730, 2);  if (m->p & Zero) return branch(m, 0xD732, 0xD781);
        return leave(m, 0xD732, Fallthrough);
    }

    case 0xD732: {
        fetch(m, 0xD732, 2);  Byte rhs = 0x03; compare(m, m->a, rhs);
        fetch(m, 0xD734, 2);  if (m->a == rhs) return branch(m, 0xD736, 0xD6E6);
        return leave(m, 0xD736, Fallthrough);
    }

    case 0xD736: {
        fetch(m, 0xD736, 2);  Byte rhs = 0x04; compare(m, m->a, rhs);
        fetch(m, 0xD738, 2);  if (m->a != rhs) return branch(m, 0xD73A, 0xD774);
        return leave(m, 0xD73A, Fallthrough);
    }

    case 0xD73A: {
        fetch(m, 0xD73A, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0xD73C); read8(m, 0xD73C);
        return leave(m, kf_MoveBoomerang_D787, Call); /* resumes at 0xD73D unless redirected */
    }

    case 0xD73D: {
        fetch(m, 0xD73D, 2);  m->a = nz(m, read8(m, 0x00A4));
        fetch(m, 0xD73F, 2);  m->a = shift_right(m, m->a, false);
        fetch(m, 0xD740, 2);  if (m->p & Carry) return branch(m, 0xD742, 0xD749);
        return leave(m, 0xD742, Fallthrough);
    }

    case 0xD742: {
        fetch(m, 0xD742, 3);  m->a = nz(m, read8(m, indexed(m, kf_boomerangXHi_0402, m->x, false)));
        fetch(m, 0xD745, 2);  Byte rhs = 0x02; compare(m, m->a, rhs);
        fetch(m, 0xD747, 2);  if (m->a == rhs) return branch(m, 0xD749, 0xD75F);
        return leave(m, 0xD749, Fallthrough);
    }

    case 0xD749: {
        fetch(m, 0xD749, 3);  m->a = nz(m, read8(m, indexed(m, kf_boomerangXHi_0402, m->x, false)));
        fetch(m, 0xD74C, 2);  m->a = shift_right(m, m->a, false);
        fetch(m, 0xD74D, 2);  if (!(m->p & Carry)) return branch(m, 0xD74F, 0xD781);
        return leave(m, 0xD74F, Fallthrough);
    }

    case 0xD74F: {
        fetch(m, 0xD74F, 2);  m->a = nz(m, read8(m, 0x00A4));
        fetch(m, 0xD751, 2);  Byte rhs = 0x01; compare(m, m->a, rhs);
        fetch(m, 0xD753, 2);  if (m->a != rhs) return branch(m, 0xD755, 0xD781);
        return leave(m, 0xD755, Fallthrough);
    }

    case 0xD755: {
        fetch(m, 0xD755, 2);  m->a = nz(m, read8(m, 0x0093));
        fetch(m, 0xD757, 2);  m->p |= Carry;
        fetch(m, 0xD758, 2);  m->a = add_carry(m, (Byte)~0x16);
        fetch(m, 0xD75A, 3);  Byte rhs = read8(m, indexed(m, kf_boomerangX_0400, m->x, false)); compare(m, m->a, rhs);
        fetch(m, 0xD75D, 2);  if (m->a >= rhs) return branch(m, 0xD75F, 0xD781);
        return leave(m, 0xD75F, Fallthrough);
    }

    case 0xD75F: {
        fetch(m, 0xD75F, 2);  m->a = nz(m, read8(m, kf_bossActive_007E));
        fetch(m, 0xD761, 2);  if (m->p & Zero) return branch(m, 0xD763, 0xD781);
        return leave(m, 0xD763, Fallthrough);
    }

    case 0xD763: {
        fetch(m, 0xD763, 2);  m->a = nz(m, 0x05);
        fetch(m, 0xD765, 3);  write8(m, indexed(m, kf_boomerangState_03F8, m->x, true), m->a);
        fetch(m, 0xD768, 2);  m->a = nz(m, 0x00);
        fetch(m, 0xD76A, 3);  write8(m, indexed(m, kf_boomerangX_0400, m->x, true), m->a);
        fetch(m, 0xD76D, 3);  write8(m, indexed(m, kf_boomerangXHi_0402, m->x, true), m->a);
        fetch(m, 0xD770, 2);  m->a = nz(m, 0x08);
        fetch(m, 0xD772, 2);  write8(m, 0x0030, m->a);
        return leave(m, 0xD774, Fallthrough);
    }

    case 0xD774: {
        fetch(m, 0xD774, 2);  m->a = nz(m, read8(m, 0x0030));
        fetch(m, 0xD776, 2);  if (!(m->p & Zero)) return branch(m, 0xD778, 0xD781);
        return leave(m, 0xD778, Fallthrough);
    }

    case 0xD778: {
        fetch(m, 0xD778, 3);  write8(m, indexed(m, kf_boomerangState_03F8, m->x, true), m->a);
        fetch(m, 0xD77B, 3);  write8(m, indexed(m, kf_boomerangLive_040E, m->x, true), m->a);
        fetch(m, 0xD77E, 3);  write8(m, indexed(m, kf_boomerangKind_0406, m->x, true), m->a);
        return leave(m, 0xD781, Fallthrough);
    }

    case 0xD781: {
        fetch(m, 0xD781, 2);  m->x = nz(m, m->x - 1);
        fetch(m, 0xD782, 2);  if (m->p & Negative) return branch(m, 0xD784, kf_MoveBoomerangDone_D7F9);
        return leave(m, 0xD784, Fallthrough);
    }

    case 0xD784: {
        fetch(m, 0xD784, 3);  return leave(m, 0xD699, Jump);
    }

    case kf_MoveBoomerang_D787: {
        // @D787 Add 1 px plus the carry from a 160/256 px fraction to distance, then apply direction and scroll to X.
        fetch(m, 0xD787, 2);  m->a = nz(m, read8(m, kf_bossActive_007E));
        fetch(m, 0xD789, 2);  if (!(m->p & Zero)) return branch(m, 0xD78B, 0xD792);
        return leave(m, 0xD78B, Fallthrough);
    }

    case 0xD78B: {
        fetch(m, 0xD78B, 3);  m->a = nz(m, read8(m, indexed(m, kf_boomerangXHi_0402, m->x, false)));
        fetch(m, 0xD78E, 2);  Byte rhs = 0x02; compare(m, m->a, rhs);
        fetch(m, 0xD790, 2);  if (m->a >= rhs) return branch(m, 0xD792, 0xD79E);
        return leave(m, 0xD792, Fallthrough);
    }

    case 0xD792: {
        fetch(m, 0xD792, 2);  m->a = nz(m, read8(m, 0x0034));
        fetch(m, 0xD794, 2);  if (!(m->p & Zero)) return branch(m, 0xD796, 0xD79E);
        return leave(m, 0xD796, Fallthrough);
    }

    case 0xD796: {
        fetch(m, 0xD796, 2);  m->a = nz(m, 0x04);
        fetch(m, 0xD798, 2);  write8(m, kf_noiseSfxQueue_00FC, m->a);
        fetch(m, 0xD79A, 2);  m->a = nz(m, 0x10);
        fetch(m, 0xD79C, 2);  write8(m, 0x0034, m->a);
        return leave(m, 0xD79E, Fallthrough);
    }

    case 0xD79E: {
        fetch(m, 0xD79E, 2);  m->a = nz(m, read8(m, kf_frameCounter_0049));
        fetch(m, 0xD7A0, 2);  m->a = nz(m, m->a & 0x03);
        fetch(m, 0xD7A2, 2);  if (!(m->p & Zero)) return branch(m, 0xD7A4, 0xD7AF);
        return leave(m, 0xD7A4, Fallthrough);
    }

    case 0xD7A4: {
        fetch(m, 0xD7A4, 3);  { Word at = indexed(m, kf_boomerangFrame_040A, m->x, true); Byte old = modify(m, at); write8(m, at, nz(m, old + 1)); }
        fetch(m, 0xD7A7, 3);  m->a = nz(m, read8(m, indexed(m, kf_boomerangFrame_040A, m->x, false)));
        fetch(m, 0xD7AA, 2);  m->a = nz(m, m->a & 0x03);
        fetch(m, 0xD7AC, 3);  write8(m, indexed(m, kf_boomerangFrame_040A, m->x, true), m->a);
        return leave(m, 0xD7AF, Fallthrough);
    }

    case 0xD7AF: {
        fetch(m, 0xD7AF, 2);  m->y = nz(m, 0x01);
        fetch(m, 0xD7B1, 3);  m->a = nz(m, read8(m, indexed(m, kf_boomerangFracX_03FA, m->x, false)));
        fetch(m, 0xD7B4, 2);  m->p &= ~Carry;
        fetch(m, 0xD7B5, 2);  m->a = add_carry(m, 0xA0);
        fetch(m, 0xD7B7, 3);  write8(m, indexed(m, kf_boomerangFracX_03FA, m->x, true), m->a);
        fetch(m, 0xD7BA, 2);  if (!(m->p & Carry)) return branch(m, 0xD7BC, 0xD7BD);
        return leave(m, 0xD7BC, Fallthrough);
    }

    case 0xD7BC: {
        fetch(m, 0xD7BC, 2);  m->y = nz(m, m->y + 1);
        return leave(m, 0xD7BD, Fallthrough);
    }

    case 0xD7BD: {
        fetch(m, 0xD7BD, 2);  m->a = nz(m, m->y);
        fetch(m, 0xD7BE, 2);  m->p &= ~Carry;
        fetch(m, 0xD7BF, 3);  m->a = add_carry(m, read8(m, indexed(m, kf_boomerangSpeed_0408, m->x, false)));
        fetch(m, 0xD7C2, 3);  write8(m, indexed(m, kf_boomerangSpeed_0408, m->x, true), m->a);
        fetch(m, 0xD7C5, 3);  m->a = nz(m, read8(m, indexed(m, kf_boomerangState_03F8, m->x, false)));
        fetch(m, 0xD7C8, 2);  Byte rhs = 0x02; compare(m, m->a, rhs);
        fetch(m, 0xD7CA, 2);  if (m->a == rhs) return branch(m, 0xD7CC, 0xD7DF);
        return leave(m, 0xD7CC, Fallthrough);
    }

    case 0xD7CC: {
        fetch(m, 0xD7CC, 2);  Byte rhs = 0x03; compare(m, m->a, rhs);
        fetch(m, 0xD7CE, 2);  if (m->a != rhs) return branch(m, 0xD7D0, 0xD7E4);
        return leave(m, 0xD7D0, Fallthrough);
    }

    case 0xD7D0: {
        fetch(m, 0xD7D0, 3);  m->a = nz(m, read8(m, indexed(m, kf_boomerangArcStep_040C, m->x, false)));
        fetch(m, 0xD7D3, 2);  Byte rhs = 0x0E; compare(m, m->a, rhs);
        fetch(m, 0xD7D5, 2);  if (m->a >= rhs) return branch(m, 0xD7D7, 0xD7DF);
        return leave(m, 0xD7D7, Fallthrough);
    }

    case 0xD7D7: {
        fetch(m, 0xD7D7, 2);  Byte rhs = 0x09; compare(m, m->a, rhs);
        fetch(m, 0xD7D9, 2);  if (m->a >= rhs) return branch(m, 0xD7DB, 0xD7E4);
        return leave(m, 0xD7DB, Fallthrough);
    }

    case 0xD7DB: {
        fetch(m, 0xD7DB, 2);  Byte rhs = 0x05; compare(m, m->a, rhs);
        fetch(m, 0xD7DD, 2);  if (m->a < rhs) return branch(m, 0xD7DF, 0xD7E4);
        return leave(m, 0xD7DF, Fallthrough);
    }

    case 0xD7DF: {
        fetch(m, 0xD7DF, 2);  m->a = nz(m, m->y);
        fetch(m, 0xD7E0, 2);  m->a = nz(m, m->a ^ 0xFF);
        fetch(m, 0xD7E2, 2);  m->y = nz(m, m->a);
        fetch(m, 0xD7E3, 2);  m->y = nz(m, m->y + 1);
        return leave(m, 0xD7E4, Fallthrough);
    }

    case 0xD7E4: {
        fetch(m, 0xD7E4, 2);  m->a = nz(m, m->y);
        fetch(m, 0xD7E5, 2);  m->p &= ~Carry;
        fetch(m, 0xD7E6, 2);  m->a = add_carry(m, read8(m, kf_scrollMoved_0066));
        fetch(m, 0xD7E8, 2);  if (!(m->p & Negative)) return branch(m, 0xD7EA, 0xD7ED);
        return leave(m, 0xD7EA, Fallthrough);
    }

    case 0xD7EA: {
        fetch(m, 0xD7EA, 3);  { Word at = indexed(m, kf_boomerangXHi_0402, m->x, true); Byte old = modify(m, at); write8(m, at, nz(m, old - 1)); }
        return leave(m, 0xD7ED, Fallthrough);
    }

    case 0xD7ED: {
        fetch(m, 0xD7ED, 2);  m->p &= ~Carry;
        fetch(m, 0xD7EE, 3);  m->a = add_carry(m, read8(m, indexed(m, kf_boomerangX_0400, m->x, false)));
        fetch(m, 0xD7F1, 3);  write8(m, indexed(m, kf_boomerangX_0400, m->x, true), m->a);
        fetch(m, 0xD7F4, 2);  if (!(m->p & Carry)) return branch(m, 0xD7F6, kf_MoveBoomerangDone_D7F9);
        return leave(m, 0xD7F6, Fallthrough);
    }

    case 0xD7F6: {
        fetch(m, 0xD7F6, 3);  { Word at = indexed(m, kf_boomerangXHi_0402, m->x, true); Byte old = modify(m, at); write8(m, at, nz(m, old + 1)); }
        return leave(m, kf_MoveBoomerangDone_D7F9, Fallthrough);
    }

    case kf_MoveBoomerangDone_D7F9: {
        // @D7F9 Exit after the high byte adjustment or once both boomerang slots have been processed.
        fetch(m, 0xD7F9, 2);  read8(m, 0x100 + m->sp); m->pc = pull_pc(m);
        read8(m, m->pc++); return SubReturn;
    }

    case kf_DrawBoomerangs_D7FA: {
        // @D7FA Append a four-byte sprite to list B for each boomerang in flight on screen page 1.
        fetch(m, 0xD7FA, 2);  m->x = nz(m, 0x01);
        return leave(m, 0xD7FC, Fallthrough);
    }

    case 0xD7FC: {
        fetch(m, 0xD7FC, 3);  m->a = nz(m, read8(m, indexed(m, kf_boomerangXHi_0402, m->x, false)));
        fetch(m, 0xD7FF, 2);  Byte rhs = 0x01; compare(m, m->a, rhs);
        fetch(m, 0xD801, 2);  if (m->a != rhs) return branch(m, 0xD803, 0xD83C);
        return leave(m, 0xD803, Fallthrough);
    }

    case 0xD803: {
        fetch(m, 0xD803, 3);  m->a = nz(m, read8(m, indexed(m, kf_boomerangState_03F8, m->x, false)));
        fetch(m, 0xD806, 2);  if (m->p & Zero) return branch(m, 0xD808, 0xD83C);
        return leave(m, 0xD808, Fallthrough);
    }

    case 0xD808: {
        fetch(m, 0xD808, 2);  Byte rhs = 0x01; compare(m, m->a, rhs);
        fetch(m, 0xD80A, 2);  if (m->a == rhs) return branch(m, 0xD80C, 0xD83C);
        return leave(m, 0xD80C, Fallthrough);
    }

    case 0xD80C: {
        fetch(m, 0xD80C, 2);  Byte rhs = 0x05; compare(m, m->a, rhs);
        fetch(m, 0xD80E, 2);  if (m->a == rhs) return branch(m, 0xD810, 0xD83C);
        return leave(m, 0xD810, Fallthrough);
    }

    case 0xD810: {
        fetch(m, 0xD810, 3);  m->a = nz(m, read8(m, indexed(m, kf_boomerangFrame_040A, m->x, false)));
        fetch(m, 0xD813, 2);  m->y = nz(m, m->a);
        fetch(m, 0xD814, 3);  m->a = nz(m, read8(m, indexed(m, kf_BoomerangTiles_CE66, m->y, false)));
        fetch(m, 0xD817, 2);  write8(m, 0x0000, m->a);
        fetch(m, 0xD819, 3);  m->a = nz(m, read8(m, indexed(m, kf_BoomerangAttrs_CE6A, m->y, false)));
        fetch(m, 0xD81C, 2);  write8(m, 0x0001, m->a);
        fetch(m, 0xD81E, 2);  m->y = nz(m, read8(m, kf_sprLenB_004C));
        fetch(m, 0xD820, 3);  m->a = nz(m, read8(m, indexed(m, kf_boomerangY_0404, m->x, false)));
        fetch(m, 0xD823, 3);  write8(m, indexed(m, kf_sprListB_06D0, m->y, true), m->a);
        fetch(m, 0xD826, 2);  m->y = nz(m, m->y + 1);
        fetch(m, 0xD827, 2);  m->a = nz(m, read8(m, 0x0000));
        fetch(m, 0xD829, 3);  write8(m, indexed(m, kf_sprListB_06D0, m->y, true), m->a);
        fetch(m, 0xD82C, 2);  m->y = nz(m, m->y + 1);
        fetch(m, 0xD82D, 2);  m->a = nz(m, read8(m, 0x0001));
        fetch(m, 0xD82F, 3);  write8(m, indexed(m, kf_sprListB_06D0, m->y, true), m->a);
        fetch(m, 0xD832, 2);  m->y = nz(m, m->y + 1);
        fetch(m, 0xD833, 3);  m->a = nz(m, read8(m, indexed(m, kf_boomerangX_0400, m->x, false)));
        fetch(m, 0xD836, 3);  write8(m, indexed(m, kf_sprListB_06D0, m->y, true), m->a);
        fetch(m, 0xD839, 2);  m->y = nz(m, m->y + 1);
        fetch(m, 0xD83A, 2);  write8(m, kf_sprLenB_004C, m->y);
        return leave(m, 0xD83C, Fallthrough);
    }

    case 0xD83C: {
        fetch(m, 0xD83C, 2);  m->x = nz(m, m->x - 1);
        fetch(m, 0xD83D, 2);  if (!(m->p & Negative)) return branch(m, 0xD83F, 0xD7FC);
        return leave(m, 0xD83F, Fallthrough);
    }

    case 0xD83F: {
        fetch(m, 0xD83F, 2);  read8(m, 0x100 + m->sp); m->pc = pull_pc(m);
        read8(m, m->pc++); return SubReturn;
    }

    case kf_Boss4Trick_D840: {
        // @D840 Dispatch the Wizard's trick by $7D. Phase 3 starts the vanish sequence and phase 4 brings him back.
        fetch(m, 0xD840, 2);  m->a = nz(m, read8(m, kf_boss4Trick_007D));
        fetch(m, 0xD842, 2);  Byte rhs = 0x01; compare(m, m->a, rhs);
        fetch(m, 0xD844, 2);  if (m->a != rhs) return branch(m, 0xD846, 0xD863);
        return leave(m, 0xD846, Fallthrough);
    }

    case 0xD846: {
        fetch(m, 0xD846, 2);  m->a = nz(m, 0x00);
        fetch(m, 0xD848, 2);  write8(m, 0x00BC, m->a);
        fetch(m, 0xD84A, 2);  m->a = nz(m, read8(m, 0x0093));
        fetch(m, 0xD84C, 3);  write8(m, kf_boss4PieceX_0398, m->a);
        fetch(m, 0xD84F, 2);  m->a = nz(m, read8(m, 0x00B5));
        fetch(m, 0xD851, 2);  m->p &= ~Carry;
        fetch(m, 0xD852, 2);  m->a = add_carry(m, 0x10);
        fetch(m, 0xD854, 3);  write8(m, kf_boss4PieceY_0399, m->a);
        fetch(m, 0xD857, 2);  { Word at = kf_boss4Trick_007D; Byte old = modify(m, at); write8(m, at, nz(m, old + 1)); }
        fetch(m, 0xD859, 2);  m->a = nz(m, 0x04);
        fetch(m, 0xD85B, 2);  write8(m, 0x0030, m->a);
        fetch(m, 0xD85D, 2);  m->a = nz(m, 0x10);
        fetch(m, 0xD85F, 3);  write8(m, kf_bossHitAgain_039A, m->a);
        fetch(m, 0xD862, 2);  read8(m, 0x100 + m->sp); m->pc = pull_pc(m);
        read8(m, m->pc++); return SubReturn;
    }

    case 0xD863: {
        fetch(m, 0xD863, 2);  Byte rhs = 0x02; compare(m, m->a, rhs);
        fetch(m, 0xD865, 2);  if (m->a != rhs) return branch(m, 0xD867, 0xD86C);
        return leave(m, 0xD867, Fallthrough);
    }

    case 0xD867: {
        fetch(m, 0xD867, 2);  m->a = nz(m, read8(m, 0x0030));
        fetch(m, 0xD869, 2);  if (m->p & Zero) return branch(m, 0xD86B, 0xD89A);
        return leave(m, 0xD86B, Fallthrough);
    }

    case 0xD86B: {
        fetch(m, 0xD86B, 2);  read8(m, 0x100 + m->sp); m->pc = pull_pc(m);
        read8(m, m->pc++); return SubReturn;
    }

    case 0xD86C: {
        fetch(m, 0xD86C, 2);  Byte rhs = 0x03; compare(m, m->a, rhs);
        fetch(m, 0xD86E, 2);  if (m->a != rhs) return branch(m, 0xD870, 0xD875);
        return leave(m, 0xD870, Fallthrough);
    }

    case 0xD870: {
        fetch(m, 0xD870, 2);  m->x = nz(m, 0x05);
        fetch(m, 0xD872, 3);  return leave(m, kf_ObjVanish_D8F0, Jump);
    }

    case 0xD875: {
        fetch(m, 0xD875, 2);  Byte rhs = 0x04; compare(m, m->a, rhs);
        fetch(m, 0xD877, 2);  if (m->a != rhs) return branch(m, 0xD879, 0xD87E);
        return leave(m, 0xD879, Fallthrough);
    }

    case 0xD879: {
        fetch(m, 0xD879, 2);  m->x = nz(m, 0x05);
        fetch(m, 0xD87B, 3);  return leave(m, kf_ObjAppear_D968, Jump);
    }

    case 0xD87E: {
        fetch(m, 0xD87E, 2);  Byte rhs = 0x05; compare(m, m->a, rhs);
        fetch(m, 0xD880, 2);  if (m->a != rhs) return branch(m, 0xD882, 0xD893);
        return leave(m, 0xD882, Fallthrough);
    }

    case 0xD882: {
        fetch(m, 0xD882, 2);  m->a = nz(m, read8(m, 0x0030));
        fetch(m, 0xD884, 2);  if (m->p & Zero) return branch(m, 0xD886, 0xD893);
        return leave(m, 0xD886, Fallthrough);
    }

    case 0xD886: {
        fetch(m, 0xD886, 2);  Byte rhs = 0x08; compare(m, m->a, rhs);
        fetch(m, 0xD888, 2);  if (m->a < rhs) return branch(m, 0xD88A, 0xD88E);
        return leave(m, 0xD88A, Fallthrough);
    }

    case 0xD88A: {
        fetch(m, 0xD88A, 2);  m->a = nz(m, 0x06);
        fetch(m, 0xD88C, 2);  if (!(m->p & Zero)) return branch(m, 0xD88E, 0xD890);
        return leave(m, 0xD88E, Fallthrough);
    }

    case 0xD88E: {
        fetch(m, 0xD88E, 2);  m->a = nz(m, 0x02);
        return leave(m, 0xD890, Fallthrough);
    }

    case 0xD890: {
        fetch(m, 0xD890, 2);  write8(m, 0x00BC, m->a);
        fetch(m, 0xD892, 2);  read8(m, 0x100 + m->sp); m->pc = pull_pc(m);
        read8(m, m->pc++); return SubReturn;
    }

    case 0xD893: {
        fetch(m, 0xD893, 2);  m->a = nz(m, 0x00);
        fetch(m, 0xD895, 2);  write8(m, kf_boss4Trick_007D, m->a);
        fetch(m, 0xD897, 3);  return leave(m, kf_SetBossTimers_D21F, Jump);
    }

    case 0xD89A: {
        fetch(m, 0xD89A, 2);  m->a = nz(m, 0x05);
        fetch(m, 0xD89C, 2);  write8(m, 0x00BC, m->a);
        fetch(m, 0xD89E, 2);  m->y = nz(m, 0x01);
        fetch(m, 0xD8A0, 2);  m->a = nz(m, read8(m, 0x0094));
        fetch(m, 0xD8A2, 3);  Byte rhs = read8(m, kf_boss4PieceX_0398); compare(m, m->a, rhs);
        fetch(m, 0xD8A5, 2);  if (m->a < rhs) return branch(m, 0xD8A7, 0xD8A9);
        return leave(m, 0xD8A7, Fallthrough);
    }

    case 0xD8A7: {
        fetch(m, 0xD8A7, 2);  m->y = nz(m, 0xFF);
        return leave(m, 0xD8A9, Fallthrough);
    }

    case 0xD8A9: {
        fetch(m, 0xD8A9, 2);  m->a = nz(m, m->y);
        fetch(m, 0xD8AA, 2);  m->p &= ~Carry;
        fetch(m, 0xD8AB, 3);  m->a = add_carry(m, read8(m, kf_boss4PieceX_0398));
        fetch(m, 0xD8AE, 3);  write8(m, kf_boss4PieceX_0398, m->a);
        fetch(m, 0xD8B1, 3);  m->y = nz(m, read8(m, kf_bossHitAgain_039A));
        fetch(m, 0xD8B4, 3);  m->a = nz(m, read8(m, indexed(m, kf_Boss4SparkDY_CEB0, m->y, false)));
        fetch(m, 0xD8B7, 2);  m->p &= ~Carry;
        fetch(m, 0xD8B8, 3);  m->a = add_carry(m, read8(m, kf_boss4PieceY_0399));
        fetch(m, 0xD8BB, 3);  write8(m, kf_boss4PieceY_0399, m->a);
        fetch(m, 0xD8BE, 2);  Byte rhs = 0xE8; compare(m, m->a, rhs);
        fetch(m, 0xD8C0, 2);  if (m->a >= rhs) return branch(m, 0xD8C2, 0xD8ED);
        return leave(m, 0xD8C2, Fallthrough);
    }

    case 0xD8C2: {
        fetch(m, 0xD8C2, 2);  m->y = nz(m, read8(m, kf_sprLenB_004C));
        fetch(m, 0xD8C4, 3);  m->a = nz(m, read8(m, kf_boss4PieceY_0399));
        fetch(m, 0xD8C7, 3);  write8(m, indexed(m, kf_sprListB_06D0, m->y, true), m->a);
        fetch(m, 0xD8CA, 2);  m->y = nz(m, m->y + 1);
        fetch(m, 0xD8CB, 2);  m->a = nz(m, 0xAA);
        fetch(m, 0xD8CD, 3);  write8(m, indexed(m, kf_sprListB_06D0, m->y, true), m->a);
        fetch(m, 0xD8D0, 2);  m->y = nz(m, m->y + 1);
        fetch(m, 0xD8D1, 3);  m->a = nz(m, read8(m, kf_Boss4SparkAttr_CEC1));
        fetch(m, 0xD8D4, 3);  write8(m, indexed(m, kf_sprListB_06D0, m->y, true), m->a);
        fetch(m, 0xD8D7, 2);  m->y = nz(m, m->y + 1);
        fetch(m, 0xD8D8, 3);  m->a = nz(m, read8(m, kf_boss4PieceX_0398));
        fetch(m, 0xD8DB, 3);  write8(m, indexed(m, kf_sprListB_06D0, m->y, true), m->a);
        fetch(m, 0xD8DE, 2);  m->y = nz(m, m->y + 1);
        fetch(m, 0xD8DF, 2);  write8(m, kf_sprLenB_004C, m->y);
        fetch(m, 0xD8E1, 3);  { Word at = kf_bossHitAgain_039A; Byte old = modify(m, at); write8(m, at, nz(m, old - 1)); }
        fetch(m, 0xD8E4, 2);  if (!(m->p & Negative)) return branch(m, 0xD8E6, 0xD8EF);
        return leave(m, 0xD8E6, Fallthrough);
    }

    case 0xD8E6: {
        fetch(m, 0xD8E6, 2);  m->a = nz(m, 0x00);
        fetch(m, 0xD8E8, 3);  write8(m, kf_bossHitAgain_039A, m->a);
        fetch(m, 0xD8EB, 2);  if (m->p & Zero) return branch(m, 0xD8ED, 0xD8EF);
        return leave(m, 0xD8ED, Fallthrough);
    }

    case 0xD8ED: {
        fetch(m, 0xD8ED, 2);  { Word at = kf_boss4Trick_007D; Byte old = modify(m, at); write8(m, at, nz(m, old + 1)); }
        return leave(m, 0xD8EF, Fallthrough);
    }

    case 0xD8EF: {
        fetch(m, 0xD8EF, 2);  read8(m, 0x100 + m->sp); m->pc = pull_pc(m);
        read8(m, m->pc++); return SubReturn;
    }

    case kf_ObjVanish_D8F0: {
        // @D8F0 Set state bit 3 at step 4. At step 7 skip relocation for trick 8 or world page 4.
        fetch(m, 0xD8F0, 2);  m->a = nz(m, read8(m, zp_index(m, kf_objActTimer_002B, m->x)));
        fetch(m, 0xD8F2, 2);  if (!(m->p & Zero)) return branch(m, 0xD8F4, 0xD90F);
        return leave(m, 0xD8F4, Fallthrough);
    }

    case 0xD8F4: {
        fetch(m, 0xD8F4, 2);  m->a = nz(m, 0x02);
        fetch(m, 0xD8F6, 3);  write8(m, indexed(m, kf_objMode_04B8, m->x, true), m->a);
        fetch(m, 0xD8F9, 2);  { Word at = zp_index(m, kf_objStep_00C7, m->x); Byte old = modify(m, at); write8(m, at, nz(m, old + 1)); }
        fetch(m, 0xD8FB, 2);  m->a = nz(m, read8(m, zp_index(m, kf_objStep_00C7, m->x)));
        fetch(m, 0xD8FD, 2);  Byte rhs = 0x07; compare(m, m->a, rhs);
        fetch(m, 0xD8FF, 2);  if (m->a >= rhs) return branch(m, 0xD901, 0xD910);
        return leave(m, 0xD901, Fallthrough);
    }

    case 0xD901: {
        fetch(m, 0xD901, 2);  Byte rhs = 0x04; compare(m, m->a, rhs);
        fetch(m, 0xD903, 2);  if (m->a != rhs) return branch(m, 0xD905, 0xD90B);
        return leave(m, 0xD905, Fallthrough);
    }

    case 0xD905: {
        fetch(m, 0xD905, 2);  m->a = nz(m, 0x08);
        fetch(m, 0xD907, 2);  m->a = nz(m, m->a | read8(m, zp_index(m, kf_objState_0080, m->x)));
        fetch(m, 0xD909, 2);  write8(m, zp_index(m, kf_objState_0080, m->x), m->a);
        return leave(m, 0xD90B, Fallthrough);
    }

    case 0xD90B: {
        fetch(m, 0xD90B, 2);  m->a = nz(m, 0x05);
        fetch(m, 0xD90D, 2);  write8(m, zp_index(m, kf_objActTimer_002B, m->x), m->a);
        return leave(m, 0xD90F, Fallthrough);
    }

    case 0xD90F: {
        fetch(m, 0xD90F, 2);  read8(m, 0x100 + m->sp); m->pc = pull_pc(m);
        read8(m, m->pc++); return SubReturn;
    }

    case 0xD910: {
        fetch(m, 0xD910, 2);  m->a = nz(m, read8(m, kf_boss4Trick_007D));
        fetch(m, 0xD912, 2);  Byte rhs = 0x08; compare(m, m->a, rhs);
        fetch(m, 0xD914, 2);  if (m->a == rhs) return branch(m, 0xD916, 0xD923);
        return leave(m, 0xD916, Fallthrough);
    }

    case 0xD916: {
        fetch(m, 0xD916, 2);  m->a = nz(m, read8(m, zp_index(m, kf_objWorldXHi_00DF, m->x)));
        fetch(m, 0xD918, 2);  Byte rhs = 0x04; compare(m, m->a, rhs);
        fetch(m, 0xD91A, 2);  if (m->a == rhs) return branch(m, 0xD91C, 0xD923);
        return leave(m, 0xD91C, Fallthrough);
    }

    case 0xD91C: {
        fetch(m, 0xD91C, 2);  m->a = nz(m, 0x1C);
        fetch(m, 0xD91E, 2);  write8(m, 0x0000, m->a);
        fetch(m, 0xD920, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0xD922); read8(m, 0xD922);
        return leave(m, kf_PlaceNearPlayer_D931, Call); /* resumes at 0xD923 unless redirected */
    }

    case 0xD923: {
        fetch(m, 0xD923, 2);  m->a = nz(m, 0x00);
        fetch(m, 0xD925, 2);  write8(m, zp_index(m, kf_objStep_00C7, m->x), m->a);
        fetch(m, 0xD927, 3);  write8(m, indexed(m, kf_objMode_04B8, m->x, true), m->a);
        fetch(m, 0xD92A, 2);  { Word at = kf_boss4Trick_007D; Byte old = modify(m, at); write8(m, at, nz(m, old + 1)); }
        fetch(m, 0xD92C, 2);  m->a = nz(m, 0x0B);
        fetch(m, 0xD92E, 2);  write8(m, zp_index(m, kf_objActTimer_002B, m->x), m->a);
        return leave(m, kf_PlaceNearPlayerDone_D930, Fallthrough);
    }

    case kf_PlaceNearPlayerDone_D930: {
        // @D930 Keep the computed position when the page differs from 6 or the low X byte is below $90.
        fetch(m, 0xD930, 2);  read8(m, 0x100 + m->sp); m->pc = pull_pc(m);
        read8(m, m->pc++); return SubReturn;
    }

    case kf_PlaceNearPlayer_D931: {
        // @D931 Offset Thomas's world X by $00, subtracting for a right-facing object. Clamp at $0690 on page 6.
        fetch(m, 0xD931, 2);  m->a = nz(m, read8(m, 0x00E5));
        fetch(m, 0xD933, 2);  write8(m, 0x0002, m->a);
        fetch(m, 0xD935, 2);  m->a = nz(m, read8(m, zp_index(m, kf_objFacing_00C0, m->x)));
        fetch(m, 0xD937, 2);  if (m->p & Zero) return branch(m, 0xD939, 0xD946);
        return leave(m, 0xD939, Fallthrough);
    }

    case 0xD939: {
        fetch(m, 0xD939, 2);  m->a = nz(m, read8(m, 0x0000));
        fetch(m, 0xD93B, 2);  m->a = nz(m, m->a ^ 0xFF);
        fetch(m, 0xD93D, 2);  m->p &= ~Carry;
        fetch(m, 0xD93E, 2);  m->a = add_carry(m, 0x01);
        fetch(m, 0xD940, 2);  write8(m, 0x0000, m->a);
        fetch(m, 0xD942, 2);  if (m->p & Carry) return branch(m, 0xD944, 0xD946);
        return leave(m, 0xD944, Fallthrough);
    }

    case 0xD944: {
        fetch(m, 0xD944, 2);  { Word at = 0x0002; Byte old = modify(m, at); write8(m, at, nz(m, old - 1)); }
        return leave(m, 0xD946, Fallthrough);
    }

    case 0xD946: {
        fetch(m, 0xD946, 2);  m->a = nz(m, read8(m, 0x0000));
        fetch(m, 0xD948, 2);  m->p &= ~Carry;
        fetch(m, 0xD949, 2);  m->a = add_carry(m, read8(m, 0x00D4));
        fetch(m, 0xD94B, 2);  write8(m, 0x0003, m->a);
        fetch(m, 0xD94D, 2);  if (!(m->p & Carry)) return branch(m, 0xD94F, 0xD951);
        return leave(m, 0xD94F, Fallthrough);
    }

    case 0xD94F: {
        fetch(m, 0xD94F, 2);  { Word at = 0x0002; Byte old = modify(m, at); write8(m, at, nz(m, old + 1)); }
        return leave(m, 0xD951, Fallthrough);
    }

    case 0xD951: {
        fetch(m, 0xD951, 2);  m->a = nz(m, read8(m, 0x0002));
        fetch(m, 0xD953, 2);  write8(m, zp_index(m, kf_objWorldXHi_00DF, m->x), m->a);
        fetch(m, 0xD955, 2);  m->a = nz(m, read8(m, 0x0003));
        fetch(m, 0xD957, 2);  write8(m, zp_index(m, kf_objWorldX_00CE, m->x), m->a);
        fetch(m, 0xD959, 2);  m->a = nz(m, read8(m, zp_index(m, kf_objWorldXHi_00DF, m->x)));
        fetch(m, 0xD95B, 2);  Byte rhs = 0x06; compare(m, m->a, rhs);
        fetch(m, 0xD95D, 2);  if (m->a != rhs) return branch(m, 0xD95F, kf_PlaceNearPlayerDone_D930);
        return leave(m, 0xD95F, Fallthrough);
    }

    case 0xD95F: {
        fetch(m, 0xD95F, 2);  m->a = nz(m, read8(m, zp_index(m, kf_objWorldX_00CE, m->x)));
        fetch(m, 0xD961, 2);  Byte rhs = 0x90; compare(m, m->a, rhs);
        fetch(m, 0xD963, 2);  if (m->a < rhs) return branch(m, 0xD965, kf_PlaceNearPlayerDone_D930);
        return leave(m, 0xD965, Fallthrough);
    }

    case 0xD965: {
        fetch(m, 0xD965, 3);  return leave(m, kf_ClampToFloorEnd_D2E3, Jump);
    }

    case kf_ObjAppear_D968: {
        // @D968 Clear state bit 3 on step 5 and advance the trick on step 7.
        fetch(m, 0xD968, 2);  m->a = nz(m, read8(m, zp_index(m, kf_objActTimer_002B, m->x)));
        fetch(m, 0xD96A, 2);  if (!(m->p & Zero)) return branch(m, 0xD96C, 0xD987);
        return leave(m, 0xD96C, Fallthrough);
    }

    case 0xD96C: {
        fetch(m, 0xD96C, 2);  m->a = nz(m, 0x02);
        fetch(m, 0xD96E, 3);  write8(m, indexed(m, kf_objMode_04B8, m->x, true), m->a);
        fetch(m, 0xD971, 2);  { Word at = zp_index(m, kf_objStep_00C7, m->x); Byte old = modify(m, at); write8(m, at, nz(m, old + 1)); }
        fetch(m, 0xD973, 2);  m->a = nz(m, read8(m, zp_index(m, kf_objStep_00C7, m->x)));
        fetch(m, 0xD975, 2);  Byte rhs = 0x07; compare(m, m->a, rhs);
        fetch(m, 0xD977, 2);  if (m->a >= rhs) return branch(m, 0xD979, 0xD988);
        return leave(m, 0xD979, Fallthrough);
    }

    case 0xD979: {
        fetch(m, 0xD979, 2);  Byte rhs = 0x05; compare(m, m->a, rhs);
        fetch(m, 0xD97B, 2);  if (m->a != rhs) return branch(m, 0xD97D, 0xD983);
        return leave(m, 0xD97D, Fallthrough);
    }

    case 0xD97D: {
        fetch(m, 0xD97D, 2);  m->a = nz(m, 0xF7);
        fetch(m, 0xD97F, 2);  m->a = nz(m, m->a & read8(m, zp_index(m, kf_objState_0080, m->x)));
        fetch(m, 0xD981, 2);  write8(m, zp_index(m, kf_objState_0080, m->x), m->a);
        return leave(m, 0xD983, Fallthrough);
    }

    case 0xD983: {
        fetch(m, 0xD983, 2);  m->a = nz(m, 0x05);
        fetch(m, 0xD985, 2);  write8(m, zp_index(m, kf_objActTimer_002B, m->x), m->a);
        return leave(m, 0xD987, Fallthrough);
    }

    case 0xD987: {
        fetch(m, 0xD987, 2);  read8(m, 0x100 + m->sp); m->pc = pull_pc(m);
        read8(m, m->pc++); return SubReturn;
    }

    case 0xD988: {
        fetch(m, 0xD988, 2);  m->a = nz(m, 0x00);
        fetch(m, 0xD98A, 2);  write8(m, zp_index(m, kf_objStep_00C7, m->x), m->a);
        fetch(m, 0xD98C, 3);  write8(m, indexed(m, kf_objMode_04B8, m->x, true), m->a);
        fetch(m, 0xD98F, 2);  m->a = nz(m, read8(m, kf_boss4Trick_007D));
        fetch(m, 0xD991, 2);  Byte rhs = 0x05; compare(m, m->a, rhs);
        fetch(m, 0xD993, 2);  if (m->a != rhs) return branch(m, 0xD995, 0xD999);
        return leave(m, 0xD995, Fallthrough);
    }

    case 0xD995: {
        fetch(m, 0xD995, 2);  m->a = nz(m, 0x0F);
        fetch(m, 0xD997, 2);  write8(m, zp_index(m, kf_objActTimer_002B, m->x), m->a);
        return leave(m, 0xD999, Fallthrough);
    }

    case 0xD999: {
        fetch(m, 0xD999, 2);  { Word at = kf_boss4Trick_007D; Byte old = modify(m, at); write8(m, at, nz(m, old + 1)); }
        return leave(m, kf_ObjAppearDone_D99B, Fallthrough);
    }

    case kf_ObjAppearDone_D99B: {
        // @D99B Skip the swap while the double is appearing or when the low bit of $19 is clear.
        fetch(m, 0xD99B, 2);  read8(m, 0x100 + m->sp); m->pc = pull_pc(m);
        read8(m, m->pc++); return SubReturn;
    }

    case kf_Boss4DoublePhase_D99C: {
        // @D99C Run the double's appearance through phase 7, then clear the timers and let bit 0 of $19 decide the swap.
        fetch(m, 0xD99C, 2);  m->a = nz(m, read8(m, kf_boss4Trick_007D));
        fetch(m, 0xD99E, 2);  Byte rhs = 0x07; compare(m, m->a, rhs);
        fetch(m, 0xD9A0, 2);  if (m->a != rhs) return branch(m, 0xD9A2, kf_Boss4DoubleEnd_D9E7);
        return leave(m, 0xD9A2, Fallthrough);
    }

    case 0xD9A2: {
        fetch(m, 0xD9A2, 3);  m->x = nz(m, read8(m, kf_boss4DoubleSlot_039C));
        fetch(m, 0xD9A5, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0xD9A7); read8(m, 0xD9A7);
        return leave(m, kf_ObjAppear_D968, Call); /* resumes at 0xD9A8 unless redirected */
    }

    case 0xD9A8: {
        fetch(m, 0xD9A8, 2);  m->a = nz(m, read8(m, kf_boss4Trick_007D));
        fetch(m, 0xD9AA, 2);  Byte rhs = 0x08; compare(m, m->a, rhs);
        fetch(m, 0xD9AC, 2);  if (m->a != rhs) return branch(m, 0xD9AE, kf_ObjAppearDone_D99B);
        return leave(m, 0xD9AE, Fallthrough);
    }

    case 0xD9AE: {
        fetch(m, 0xD9AE, 3);  m->x = nz(m, read8(m, kf_boss4DoubleSlot_039C));
        fetch(m, 0xD9B1, 2);  m->a = nz(m, 0x00);
        fetch(m, 0xD9B3, 2);  write8(m, kf_boss4Trick_007D, m->a);
        fetch(m, 0xD9B5, 2);  write8(m, zp_index(m, kf_objActTimer_002B, m->x), m->a);
        fetch(m, 0xD9B7, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0xD9B9); read8(m, 0xD9B9);
        return leave(m, kf_SetBossTimers_D21F, Call); /* resumes at 0xD9BA unless redirected */
    }

    case 0xD9BA: {
        fetch(m, 0xD9BA, 2);  m->a = nz(m, read8(m, 0x0019));
        fetch(m, 0xD9BC, 2);  m->a = shift_right(m, m->a, false);
        fetch(m, 0xD9BD, 2);  if (!(m->p & Carry)) return branch(m, kf_SwapBossAndDouble_D9BF, kf_ObjAppearDone_D99B);
        return leave(m, kf_SwapBossAndDouble_D9BF, Fallthrough);
    }

    case kf_SwapBossAndDouble_D9BF: {
        // @D9BF Exchange facing and both world X bytes between the Wizard and his double. Their object types stay put.
        fetch(m, 0xD9BF, 3);  m->x = nz(m, read8(m, kf_boss4DoubleSlot_039C));
        fetch(m, 0xD9C2, 2);  m->a = nz(m, read8(m, zp_index(m, kf_objFacing_00C0, m->x)));
        fetch(m, 0xD9C4, 2);  write8(m, 0x0002, m->a);
        fetch(m, 0xD9C6, 2);  m->a = nz(m, read8(m, zp_index(m, kf_objWorldX_00CE, m->x)));
        fetch(m, 0xD9C8, 2);  write8(m, 0x0003, m->a);
        fetch(m, 0xD9CA, 2);  m->a = nz(m, read8(m, zp_index(m, kf_objWorldXHi_00DF, m->x)));
        fetch(m, 0xD9CC, 2);  write8(m, 0x0004, m->a);
        fetch(m, 0xD9CE, 2);  m->a = nz(m, read8(m, 0x00C5));
        fetch(m, 0xD9D0, 2);  write8(m, zp_index(m, kf_objFacing_00C0, m->x), m->a);
        fetch(m, 0xD9D2, 2);  m->a = nz(m, read8(m, 0x00D3));
        fetch(m, 0xD9D4, 2);  write8(m, zp_index(m, kf_objWorldX_00CE, m->x), m->a);
        fetch(m, 0xD9D6, 2);  m->a = nz(m, read8(m, 0x00E4));
        fetch(m, 0xD9D8, 2);  write8(m, zp_index(m, kf_objWorldXHi_00DF, m->x), m->a);
        fetch(m, 0xD9DA, 2);  m->a = nz(m, read8(m, 0x0002));
        fetch(m, 0xD9DC, 2);  write8(m, 0x00C5, m->a);
        fetch(m, 0xD9DE, 2);  m->a = nz(m, read8(m, 0x0003));
        fetch(m, 0xD9E0, 2);  write8(m, 0x00D3, m->a);
        fetch(m, 0xD9E2, 2);  m->a = nz(m, read8(m, 0x0004));
        fetch(m, 0xD9E4, 2);  write8(m, 0x00E4, m->a);
        return leave(m, kf_SwapDone_D9E6, Fallthrough);
    }

    case kf_SwapDone_D9E6: {
        // @D9E6 After a swap or an incomplete vanish, keep the double's slot allocated.
        fetch(m, 0xD9E6, 2);  read8(m, 0x100 + m->sp); m->pc = pull_pc(m);
        read8(m, m->pc++); return SubReturn;
    }

    case kf_Boss4DoubleEnd_D9E7: {
        // @D9E7 Swap positions if the double's low screen X is at least the Wizard's, then vanish and free the double at phase 9.
        fetch(m, 0xD9E7, 3);  m->x = nz(m, read8(m, kf_boss4DoubleSlot_039C));
        fetch(m, 0xD9EA, 2);  m->a = nz(m, read8(m, zp_index(m, kf_objX_008E, m->x)));
        fetch(m, 0xD9EC, 2);  Byte rhs = read8(m, 0x0093); compare(m, m->a, rhs);
        fetch(m, 0xD9EE, 2);  if (m->a < rhs) return branch(m, 0xD9F0, 0xD9F3);
        return leave(m, 0xD9F0, Fallthrough);
    }

    case 0xD9F0: {
        fetch(m, 0xD9F0, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0xD9F2); read8(m, 0xD9F2);
        return leave(m, kf_SwapBossAndDouble_D9BF, Call); /* resumes at 0xD9F3 unless redirected */
    }

    case 0xD9F3: {
        fetch(m, 0xD9F3, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0xD9F5); read8(m, 0xD9F5);
        return leave(m, kf_ObjVanish_D8F0, Call); /* resumes at 0xD9F6 unless redirected */
    }

    case 0xD9F6: {
        fetch(m, 0xD9F6, 2);  m->a = nz(m, read8(m, kf_boss4Trick_007D));
        fetch(m, 0xD9F8, 2);  Byte rhs = 0x09; compare(m, m->a, rhs);
        fetch(m, 0xD9FA, 2);  if (m->a != rhs) return branch(m, 0xD9FC, kf_SwapDone_D9E6);
        return leave(m, 0xD9FC, Fallthrough);
    }

    case 0xD9FC: {
        fetch(m, 0xD9FC, 3);  m->x = nz(m, read8(m, kf_boss4DoubleSlot_039C));
        fetch(m, 0xD9FF, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0xDA01); read8(m, 0xDA01);
        return leave(m, kf_FreeObject_B243, Call); /* resumes at 0xDA02 unless redirected */
    }

    case 0xDA02: {
        fetch(m, 0xDA02, 2);  m->a = nz(m, 0x00);
        fetch(m, 0xDA04, 2);  write8(m, kf_boss4Trick_007D, m->a);
        fetch(m, 0xDA06, 3);  write8(m, kf_boss4DoubleOn_039B, m->a);
        fetch(m, 0xDA09, 2);  write8(m, zp_index(m, kf_objActTimer_002B, m->x), m->a);
        fetch(m, 0xDA0B, 3);  return leave(m, kf_SetBossTimers_D21F, Jump);
    }

    case kf_Boss4CheckRange_DA0E: {
        // @DA0E Mark the Wizard in range only on screen page 1 with a stored distance byte below 64.
        fetch(m, 0xDA0E, 2);  m->x = nz(m, 0x05);
        fetch(m, 0xDA10, 2);  m->a = nz(m, read8(m, zp_index(m, kf_objXHi_009F, m->x)));
        fetch(m, 0xDA12, 2);  Byte rhs = 0x01; compare(m, m->a, rhs);
        fetch(m, 0xDA14, 2);  if (m->a != rhs) return branch(m, 0xDA16, 0xDA2F);
        return leave(m, 0xDA16, Fallthrough);
    }

    case 0xDA16: {
        fetch(m, 0xDA16, 3);  m->a = nz(m, read8(m, indexed(m, kf_objDistance_04DC, m->x, false)));
        fetch(m, 0xDA19, 2);  Byte rhs = 0x40; compare(m, m->a, rhs);
        fetch(m, 0xDA1B, 2);  if (m->a >= rhs) return branch(m, 0xDA1D, 0xDA33);
        return leave(m, 0xDA1D, Fallthrough);
    }

    case 0xDA1D: {
        fetch(m, 0xDA1D, 2);  m->a = nz(m, 0x01);
        fetch(m, 0xDA1F, 3);  write8(m, kf_boss4InRange_039D, m->a);
        fetch(m, 0xDA22, 2);  m->a = nz(m, read8(m, 0x0044));
        fetch(m, 0xDA24, 2);  if (!(m->p & Zero)) return branch(m, 0xDA26, 0xDA42);
        return leave(m, 0xDA26, Fallthrough);
    }

    case 0xDA26: {
        fetch(m, 0xDA26, 2);  m->a = nz(m, 0x02);
        fetch(m, 0xDA28, 2);  write8(m, kf_bossPhase_007B, m->a);
        fetch(m, 0xDA2A, 2);  m->a = nz(m, 0x00);
        fetch(m, 0xDA2C, 2);  write8(m, kf_boss4CastTimer_0025, m->a);
        fetch(m, 0xDA2E, 2);  read8(m, 0x100 + m->sp); m->pc = pull_pc(m);
        read8(m, m->pc++); return SubReturn;
    }

    case 0xDA2F: {
        fetch(m, 0xDA2F, 2);  m->a = nz(m, 0x00);
        fetch(m, 0xDA31, 2);  write8(m, 0x0044, m->a);
        return leave(m, 0xDA33, Fallthrough);
    }

    case 0xDA33: {
        fetch(m, 0xDA33, 2);  m->a = nz(m, read8(m, 0x0044));
        fetch(m, 0xDA35, 2);  if (!(m->p & Zero)) return branch(m, 0xDA37, 0xDA3D);
        return leave(m, 0xDA37, Fallthrough);
    }

    case 0xDA37: {
        fetch(m, 0xDA37, 2);  write8(m, kf_bossPhase_007B, m->a);
        fetch(m, 0xDA39, 3);  write8(m, kf_boss4InRange_039D, m->a);
        fetch(m, 0xDA3C, 2);  read8(m, 0x100 + m->sp); m->pc = pull_pc(m);
        read8(m, m->pc++); return SubReturn;
    }

    case 0xDA3D: {
        fetch(m, 0xDA3D, 2);  m->a = nz(m, 0x00);
        fetch(m, 0xDA3F, 3);  write8(m, kf_boss4InRange_039D, m->a);
        return leave(m, 0xDA42, Fallthrough);
    }

    case 0xDA42: {
        fetch(m, 0xDA42, 2);  m->a = nz(m, read8(m, 0x00E4));
        fetch(m, 0xDA44, 2);  Byte rhs = 0x04; compare(m, m->a, rhs);
        fetch(m, 0xDA46, 2);  if (m->a != rhs) return branch(m, 0xDA48, 0xDA4C);
        return leave(m, 0xDA48, Fallthrough);
    }

    case 0xDA48: {
        fetch(m, 0xDA48, 2);  m->a = nz(m, read8(m, 0x00C5));
        fetch(m, 0xDA4A, 2);  if (!(m->p & Zero)) return branch(m, 0xDA4C, 0xDA26);
        return leave(m, 0xDA4C, Fallthrough);
    }

    case 0xDA4C: {
        fetch(m, 0xDA4C, 2);  m->a = nz(m, 0x01);
        fetch(m, 0xDA4E, 2);  write8(m, kf_bossPhase_007B, m->a);
        fetch(m, 0xDA50, 2);  read8(m, 0x100 + m->sp); m->pc = pull_pc(m);
        read8(m, m->pc++); return SubReturn;
    }

    case kf_Boss4Cast_DA51: {
        // @DA51 When the cast step drops to 2, try to allocate a missile. A full slot list also skips the pose update.
        fetch(m, 0xDA51, 2);  m->x = nz(m, read8(m, kf_bossStep_007A));
        fetch(m, 0xDA53, 2);  m->a = nz(m, read8(m, kf_boss4CastTimer_0025));
        fetch(m, 0xDA55, 3);  Byte rhs = read8(m, indexed(m, kf_Boss4CastTime_CE82, m->x, false)); compare(m, m->a, rhs);
        fetch(m, 0xDA58, 2);  if (m->a >= rhs) return branch(m, 0xDA5A, 0xDAA7);
        return leave(m, 0xDA5A, Fallthrough);
    }

    case 0xDA5A: {
        fetch(m, 0xDA5A, 2);  { Word at = kf_bossStep_007A; Byte old = modify(m, at); write8(m, at, nz(m, old - 1)); }
        fetch(m, 0xDA5C, 2);  m->a = nz(m, read8(m, kf_bossStep_007A));
        fetch(m, 0xDA5E, 2);  Byte rhs = 0x02; compare(m, m->a, rhs);
        fetch(m, 0xDA60, 2);  if (m->a != rhs) return branch(m, 0xDA62, 0xDAA7);
        return leave(m, 0xDA62, Fallthrough);
    }

    case 0xDA62: {
        fetch(m, 0xDA62, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0xDA64); read8(m, 0xDA64);
        return leave(m, kf_FindFreeEnemySlot_ACD4, Call); /* resumes at 0xDA65 unless redirected */
    }

    case 0xDA65: {
        fetch(m, 0xDA65, 2);  if (m->p & Carry) return branch(m, 0xDA67, 0xDAB7);
        return leave(m, 0xDA67, Fallthrough);
    }

    case 0xDA67: {
        fetch(m, 0xDA67, 2);  m->a = nz(m, read8(m, 0x00D3));
        fetch(m, 0xDA69, 2);  write8(m, zp_index(m, kf_objWorldX_00CE, m->x), m->a);
        fetch(m, 0xDA6B, 2);  m->a = nz(m, read8(m, 0x00E4));
        fetch(m, 0xDA6D, 2);  write8(m, zp_index(m, kf_objWorldXHi_00DF, m->x), m->a);
        fetch(m, 0xDA6F, 2);  m->a = nz(m, 0x01);
        fetch(m, 0xDA71, 2);  write8(m, zp_index(m, kf_objState_0080, m->x), m->a);
        fetch(m, 0xDA73, 2);  m->a = nz(m, 0x11);
        fetch(m, 0xDA75, 2);  write8(m, zp_index(m, kf_objType_0087, m->x), m->a);
        fetch(m, 0xDA77, 2);  m->a = nz(m, read8(m, 0x00C5));
        fetch(m, 0xDA79, 2);  write8(m, zp_index(m, kf_objFacing_00C0, m->x), m->a);
        fetch(m, 0xDA7B, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0xDA7D); read8(m, 0xDA7D);
        return leave(m, kf_SetMissileTarget_DAB8, Call); /* resumes at 0xDA7E unless redirected */
    }

    case 0xDA7E: {
        fetch(m, 0xDA7E, 2);  m->y = nz(m, read8(m, kf_bossPhase_007B));
        fetch(m, 0xDA80, 2);  m->y = nz(m, m->y - 1);
        fetch(m, 0xDA81, 2);  m->y = nz(m, m->y - 1);
        fetch(m, 0xDA82, 2);  m->a = nz(m, m->y);
        fetch(m, 0xDA83, 3);  write8(m, indexed(m, kf_objSubStep_0478, m->x, true), m->a);
        fetch(m, 0xDA86, 3);  m->a = nz(m, read8(m, indexed(m, kf_Boss4MissileY_CE9B, m->y, false)));
        fetch(m, 0xDA89, 2);  write8(m, zp_index(m, kf_objY_00B0, m->x), m->a);
        fetch(m, 0xDA8B, 2);  m->a = nz(m, read8(m, zp_index(m, kf_objFacing_00C0, m->x)));
        fetch(m, 0xDA8D, 2);  if (!(m->p & Zero)) return branch(m, 0xDA8F, 0xDA9C);
        return leave(m, 0xDA8F, Fallthrough);
    }

    case 0xDA8F: {
        fetch(m, 0xDA8F, 2);  m->a = nz(m, read8(m, zp_index(m, kf_objWorldX_00CE, m->x)));
        fetch(m, 0xDA91, 2);  m->p |= Carry;
        fetch(m, 0xDA92, 2);  m->a = add_carry(m, (Byte)~0x10);
        fetch(m, 0xDA94, 2);  write8(m, zp_index(m, kf_objWorldX_00CE, m->x), m->a);
        fetch(m, 0xDA96, 2);  if (m->p & Carry) return branch(m, 0xDA98, 0xDAA7);
        return leave(m, 0xDA98, Fallthrough);
    }

    case 0xDA98: {
        fetch(m, 0xDA98, 2);  { Word at = zp_index(m, kf_objWorldXHi_00DF, m->x); Byte old = modify(m, at); write8(m, at, nz(m, old - 1)); }
        fetch(m, 0xDA9A, 2);  if (!(m->p & Zero)) return branch(m, 0xDA9C, 0xDAA7);
        return leave(m, 0xDA9C, Fallthrough);
    }

    case 0xDA9C: {
        fetch(m, 0xDA9C, 2);  m->a = nz(m, read8(m, zp_index(m, kf_objWorldX_00CE, m->x)));
        fetch(m, 0xDA9E, 2);  m->p &= ~Carry;
        fetch(m, 0xDA9F, 2);  m->a = add_carry(m, 0x10);
        fetch(m, 0xDAA1, 2);  write8(m, zp_index(m, kf_objWorldX_00CE, m->x), m->a);
        fetch(m, 0xDAA3, 2);  if (!(m->p & Carry)) return branch(m, 0xDAA5, 0xDAA7);
        return leave(m, 0xDAA5, Fallthrough);
    }

    case 0xDAA5: {
        fetch(m, 0xDAA5, 2);  { Word at = zp_index(m, kf_objWorldXHi_00DF, m->x); Byte old = modify(m, at); write8(m, at, nz(m, old + 1)); }
        return leave(m, 0xDAA7, Fallthrough);
    }

    case 0xDAA7: {
        fetch(m, 0xDAA7, 2);  m->y = nz(m, read8(m, kf_bossPhase_007B));
        fetch(m, 0xDAA9, 2);  m->y = nz(m, m->y - 1);
        fetch(m, 0xDAAA, 2);  m->y = nz(m, m->y - 1);
        fetch(m, 0xDAAB, 2);  m->a = nz(m, m->y);
        fetch(m, 0xDAAC, 2);  m->a = shift_left(m, m->a, false);
        fetch(m, 0xDAAD, 2);  m->a = shift_left(m, m->a, false);
        fetch(m, 0xDAAE, 2);  m->p &= ~Carry;
        fetch(m, 0xDAAF, 2);  m->a = add_carry(m, read8(m, kf_bossStep_007A));
        fetch(m, 0xDAB1, 2);  m->y = nz(m, m->a);
        fetch(m, 0xDAB2, 3);  m->a = nz(m, read8(m, indexed(m, kf_Boss4CastPoses_CE86, m->y, false)));
        fetch(m, 0xDAB5, 2);  write8(m, 0x00BC, m->a);
        return leave(m, 0xDAB7, Fallthrough);
    }

    case 0xDAB7: {
        fetch(m, 0xDAB7, 2);  read8(m, 0x100 + m->sp); m->pc = pull_pc(m);
        read8(m, m->pc++); return SubReturn;
    }

    case kf_SetMissileTarget_DAB8: {
        // @DAB8 Aim 128 px along the facing direction from the current world X, before the Wizard offsets the missile.
        fetch(m, 0xDAB8, 2);  m->a = nz(m, 0x80);
        fetch(m, 0xDABA, 2);  write8(m, 0x0000, m->a);
        fetch(m, 0xDABC, 2);  m->a = nz(m, read8(m, zp_index(m, kf_objWorldX_00CE, m->x)));
        fetch(m, 0xDABE, 3);  write8(m, indexed(m, kf_missileTargetX_04F6, m->x, true), m->a);
        fetch(m, 0xDAC1, 2);  m->a = nz(m, read8(m, zp_index(m, kf_objWorldXHi_00DF, m->x)));
        fetch(m, 0xDAC3, 3);  write8(m, indexed(m, kf_missileTargetXHi_04FB, m->x, true), m->a);
        fetch(m, 0xDAC6, 2);  m->a = nz(m, read8(m, zp_index(m, kf_objFacing_00C0, m->x)));
        fetch(m, 0xDAC8, 2);  if (!(m->p & Zero)) return branch(m, 0xDACA, 0xDAD8);
        return leave(m, 0xDACA, Fallthrough);
    }

    case 0xDACA: {
        fetch(m, 0xDACA, 2);  m->a = nz(m, read8(m, 0x0000));
        fetch(m, 0xDACC, 2);  m->a = nz(m, m->a ^ 0xFF);
        fetch(m, 0xDACE, 2);  m->p &= ~Carry;
        fetch(m, 0xDACF, 2);  m->a = add_carry(m, 0x01);
        fetch(m, 0xDAD1, 2);  write8(m, 0x0000, m->a);
        fetch(m, 0xDAD3, 2);  if (m->p & Carry) return branch(m, 0xDAD5, 0xDAD8);
        return leave(m, 0xDAD5, Fallthrough);
    }

    case 0xDAD5: {
        fetch(m, 0xDAD5, 3);  { Word at = indexed(m, kf_missileTargetXHi_04FB, m->x, true); Byte old = modify(m, at); write8(m, at, nz(m, old - 1)); }
        return leave(m, 0xDAD8, Fallthrough);
    }

    case 0xDAD8: {
        fetch(m, 0xDAD8, 2);  m->a = nz(m, read8(m, 0x0000));
        fetch(m, 0xDADA, 2);  m->p &= ~Carry;
        fetch(m, 0xDADB, 3);  m->a = add_carry(m, read8(m, indexed(m, kf_missileTargetX_04F6, m->x, false)));
        fetch(m, 0xDADE, 3);  write8(m, indexed(m, kf_missileTargetX_04F6, m->x, true), m->a);
        fetch(m, 0xDAE1, 2);  if (!(m->p & Carry)) return branch(m, 0xDAE3, 0xDAE6);
        return leave(m, 0xDAE3, Fallthrough);
    }

    case 0xDAE3: {
        fetch(m, 0xDAE3, 3);  { Word at = indexed(m, kf_missileTargetXHi_04FB, m->x, true); Byte old = modify(m, at); write8(m, at, nz(m, old + 1)); }
        return leave(m, 0xDAE6, Fallthrough);
    }

    case 0xDAE6: {
        fetch(m, 0xDAE6, 2);  read8(m, 0x100 + m->sp); m->pc = pull_pc(m);
        read8(m, m->pc++); return SubReturn;
    }

    case kf_WritePpuRecord_DAEA: {
        // @DAEA Bit 7 selects a 32-byte stride, bit 6 repeats one byte and a zero six-bit count requests 64 writes.
        fetch(m, 0xDAEA, 2);  push(m, m->a);
        fetch(m, 0xDAEB, 3);  write8(m, 0x2006, m->a);
        fetch(m, 0xDAEE, 2);  m->y = nz(m, m->y + 1);
        fetch(m, 0xDAEF, 2);  m->a = nz(m, read8(m, indexed(m, pointer(m, 0x0000), m->y, false)));
        fetch(m, 0xDAF1, 3);  write8(m, 0x2006, m->a);
        fetch(m, 0xDAF4, 2);  m->y = nz(m, m->y + 1);
        fetch(m, 0xDAF5, 2);  m->a = nz(m, read8(m, indexed(m, pointer(m, 0x0000), m->y, false)));
        fetch(m, 0xDAF7, 2);  m->a = shift_left(m, m->a, false);
        fetch(m, 0xDAF8, 2);  push(m, m->a);
        fetch(m, 0xDAF9, 2);  m->a = nz(m, read8(m, kf_ppuCtrlShadow_0010));
        fetch(m, 0xDAFB, 2);  m->a = nz(m, m->a | 0x04);
        fetch(m, 0xDAFD, 2);  if (m->p & Carry) return branch(m, 0xDAFF, 0xDB01);
        return leave(m, 0xDAFF, Fallthrough);
    }

    case 0xDAFF: {
        fetch(m, 0xDAFF, 2);  m->a = nz(m, m->a & 0xFB);
        return leave(m, 0xDB01, Fallthrough);
    }

    case 0xDB01: {
        fetch(m, 0xDB01, 3);  write8(m, 0x2000, m->a);
        fetch(m, 0xDB04, 2);  write8(m, kf_ppuCtrlShadow_0010, m->a);
        fetch(m, 0xDB06, 2);  read8(m, 0x100 + m->sp); m->a = nz(m, pull(m));
        fetch(m, 0xDB07, 2);  m->a = shift_left(m, m->a, false);
        fetch(m, 0xDB08, 2);  push(m, m->p | 0x30);
        fetch(m, 0xDB09, 2);  if (!(m->p & Carry)) return branch(m, 0xDB0B, 0xDB0E);
        return leave(m, 0xDB0B, Fallthrough);
    }

    case 0xDB0B: {
        fetch(m, 0xDB0B, 2);  m->a = nz(m, m->a | 0x02);
        fetch(m, 0xDB0D, 2);  m->y = nz(m, m->y + 1);
        return leave(m, 0xDB0E, Fallthrough);
    }

    case 0xDB0E: {
        fetch(m, 0xDB0E, 2);  read8(m, 0x100 + m->sp); pull_flags(m);
        fetch(m, 0xDB0F, 2);  m->p &= ~Carry;
        fetch(m, 0xDB10, 2);  if (!(m->p & Zero)) return branch(m, 0xDB12, 0xDB13);
        return leave(m, 0xDB12, Fallthrough);
    }

    case 0xDB12: {
        fetch(m, 0xDB12, 2);  m->p |= Carry;
        return leave(m, 0xDB13, Fallthrough);
    }

    case 0xDB13: {
        fetch(m, 0xDB13, 2);  m->a = shift_right(m, m->a, true);
        fetch(m, 0xDB14, 2);  m->a = shift_right(m, m->a, false);
        fetch(m, 0xDB15, 2);  m->x = nz(m, m->a);
        return leave(m, 0xDB16, Fallthrough);
    }

    case 0xDB16: {
        fetch(m, 0xDB16, 2);  if (m->p & Carry) return branch(m, 0xDB18, 0xDB19);
        return leave(m, 0xDB18, Fallthrough);
    }

    case 0xDB18: {
        fetch(m, 0xDB18, 2);  m->y = nz(m, m->y + 1);
        return leave(m, 0xDB19, Fallthrough);
    }

    case 0xDB19: {
        fetch(m, 0xDB19, 2);  m->a = nz(m, read8(m, indexed(m, pointer(m, 0x0000), m->y, false)));
        fetch(m, 0xDB1B, 3);  write8(m, 0x2007, m->a);
        fetch(m, 0xDB1E, 2);  m->x = nz(m, m->x - 1);
        fetch(m, 0xDB1F, 2);  if (!(m->p & Zero)) return branch(m, 0xDB21, 0xDB16);
        return leave(m, 0xDB21, Fallthrough);
    }

    case 0xDB21: {
        // @DB21 After a destination high byte of $3F, point the PPU at $3F00 and then $0000.
        fetch(m, 0xDB21, 2);  read8(m, 0x100 + m->sp); m->a = nz(m, pull(m));
        fetch(m, 0xDB22, 2);  Byte rhs = 0x3F; compare(m, m->a, rhs);
        fetch(m, 0xDB24, 2);  if (m->a != rhs) return branch(m, 0xDB26, 0xDB32);
        return leave(m, 0xDB26, Fallthrough);
    }

    case 0xDB26: {
        fetch(m, 0xDB26, 3);  write8(m, 0x2006, m->a);
        fetch(m, 0xDB29, 3);  write8(m, 0x2006, m->x);
        fetch(m, 0xDB2C, 3);  write8(m, 0x2006, m->x);
        fetch(m, 0xDB2F, 3);  write8(m, 0x2006, m->x);
        return leave(m, 0xDB32, Fallthrough);
    }

    case 0xDB32: {
        fetch(m, 0xDB32, 2);  m->p |= Carry;
        fetch(m, 0xDB33, 2);  m->a = nz(m, m->y);
        fetch(m, 0xDB34, 2);  m->a = add_carry(m, read8(m, 0x0000));
        fetch(m, 0xDB36, 2);  write8(m, 0x0000, m->a);
        fetch(m, 0xDB38, 2);  m->a = nz(m, 0x00);
        fetch(m, 0xDB3A, 2);  m->a = add_carry(m, read8(m, 0x0001));
        fetch(m, 0xDB3C, 2);  write8(m, 0x0001, m->a);
        return leave(m, kf_WritePpuStrings_DB3E, Fallthrough);
    }

    case kf_WritePpuStrings_DB3E: {
        // @DB3E Read PPU status to reset the address latch for each record. A zero destination high byte ends the list.
        fetch(m, 0xDB3E, 3);  m->x = nz(m, read8(m, 0x2002));
        fetch(m, 0xDB41, 2);  m->y = nz(m, 0x00);
        fetch(m, 0xDB43, 2);  m->a = nz(m, read8(m, indexed(m, pointer(m, 0x0000), m->y, false)));
        fetch(m, 0xDB45, 2);  if (!(m->p & Zero)) return branch(m, 0xDB47, kf_WritePpuRecord_DAEA);
        return leave(m, 0xDB47, Fallthrough);
    }

    case 0xDB47: {
        fetch(m, 0xDB47, 2);  read8(m, 0x100 + m->sp); m->pc = pull_pc(m);
        read8(m, m->pc++); return SubReturn;
    }

    case kf_UpdateSound_F831: {
        // @F831 Run the four effect handlers before the sequencer, then clear all five request bytes at $FB through $FF.
        fetch(m, 0xF831, 2);  m->a = nz(m, 0xFF);
        fetch(m, 0xF833, 3);  write8(m, 0x4017, m->a);
        fetch(m, 0xF836, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0xF838); read8(m, 0xF838);
        return leave(m, kf_UpdateSq1Sfx_F8F0, Call); /* resumes at 0xF839 unless redirected */
    }

    case 0xF839: {
        fetch(m, 0xF839, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0xF83B); read8(m, 0xF83B);
        return leave(m, kf_UpdateSq2Sfx_F967, Call); /* resumes at 0xF83C unless redirected */
    }

    case 0xF83C: {
        fetch(m, 0xF83C, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0xF83E); read8(m, 0xF83E);
        return leave(m, kf_UpdateNoiseSfx_F9D9, Call); /* resumes at 0xF83F unless redirected */
    }

    case 0xF83F: {
        fetch(m, 0xF83F, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0xF841); read8(m, 0xF841);
        return leave(m, kf_UpdateDmcSfx_FA8A, Call); /* resumes at 0xF842 unless redirected */
    }

    case 0xF842: {
        fetch(m, 0xF842, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0xF844); read8(m, 0xF844);
        return leave(m, kf_UpdateMusic_FB3C, Call); /* resumes at 0xF845 unless redirected */
    }

    case 0xF845: {
        fetch(m, 0xF845, 2);  m->a = nz(m, 0x00);
        fetch(m, 0xF847, 2);  write8(m, kf_sq1SfxQueue_00FF, m->a);
        fetch(m, 0xF849, 2);  write8(m, kf_sq2SfxQueue_00FE, m->a);
        fetch(m, 0xF84B, 2);  write8(m, kf_dmcSfxQueue_00FD, m->a);
        fetch(m, 0xF84D, 2);  write8(m, kf_noiseSfxQueue_00FC, m->a);
        fetch(m, 0xF84F, 2);  write8(m, kf_musicQueue_00FB, m->a);
        fetch(m, 0xF851, 2);  read8(m, 0x100 + m->sp); m->pc = pull_pc(m);
        read8(m, m->pc++); return SubReturn;
    }

    case kf_Sq1SetRegs_F852: {
        // @F852 Write Y to the first pulse sweep register before X sets control, keeping A for the timer lookup.
        fetch(m, 0xF852, 3);  write8(m, 0x4001, m->y);
        fetch(m, 0xF855, 3);  write8(m, 0x4000, m->x);
        return leave(m, kf_SetSq1Freq_F858, Fallthrough);
    }

    case kf_SetSq1Freq_F858: {
        // @F858 Set X to zero so the shared timer writes target $4002 and $4003.
        fetch(m, 0xF858, 2);  m->x = nz(m, 0x00);
        return leave(m, kf_SetChannelFreq_F85A, Fallthrough);
    }

    case kf_SetChannelFreq_F85A: {
        // @F85A If the low byte is zero, skip both writes and leave Z set. Otherwise set bit 3 in the high byte.
        fetch(m, 0xF85A, 2);  m->y = nz(m, m->a);
        fetch(m, 0xF85B, 3);  m->a = nz(m, read8(m, indexed(m, 0xFF01, m->y, false)));
        fetch(m, 0xF85E, 2);  if (m->p & Zero) return branch(m, 0xF860, 0xF86B);
        return leave(m, 0xF860, Fallthrough);
    }

    case 0xF860: {
        fetch(m, 0xF860, 3);  write8(m, indexed(m, 0x4002, m->x, true), m->a);
        fetch(m, 0xF863, 3);  m->a = nz(m, read8(m, indexed(m, 0xFF00, m->y, false)));
        fetch(m, 0xF866, 2);  m->a = nz(m, m->a | 0x08);
        fetch(m, 0xF868, 3);  write8(m, indexed(m, 0x4003, m->x, true), m->a);
        return leave(m, 0xF86B, Fallthrough);
    }

    case 0xF86B: {
        fetch(m, 0xF86B, 2);  read8(m, 0x100 + m->sp); m->pc = pull_pc(m);
        read8(m, m->pc++); return SubReturn;
    }

    case kf_Sq2SetRegs_F86C: {
        // @F86C Write X and Y to the second pulse control and sweep registers without touching its timer.
        fetch(m, 0xF86C, 3);  write8(m, 0x4004, m->x);
        fetch(m, 0xF86F, 3);  write8(m, 0x4005, m->y);
        fetch(m, 0xF872, 2);  read8(m, 0x100 + m->sp); m->pc = pull_pc(m);
        read8(m, m->pc++); return SubReturn;
    }

    case kf_Sq2SetRegsFreq_F873: {
        // @F873 Write control from X before the sweep and timer setup overwrites X.
        fetch(m, 0xF873, 3);  write8(m, 0x4004, m->x);
        return leave(m, kf_Sq2SetSweepFreq_F876, Fallthrough);
    }

    case kf_Sq2SetSweepFreq_F876: {
        // @F876 Write Y to $4005 and continue with the timer lookup, leaving $4004 alone at this entry.
        fetch(m, 0xF876, 3);  write8(m, 0x4005, m->y);
        return leave(m, kf_SetSq2Freq_F879, Fallthrough);
    }

    case kf_SetSq2Freq_F879: {
        // @F879 Loading X with a 4-byte offset selects the second pulse and guarantees the branch.
        fetch(m, 0xF879, 2);  m->x = nz(m, 0x04);
        fetch(m, 0xF87B, 2);  if (!(m->p & Zero)) return branch(m, kf_SetTriFreq_F87D, kf_SetChannelFreq_F85A);
        return leave(m, kf_SetTriFreq_F87D, Fallthrough);
    }

    case kf_SetTriFreq_F87D: {
        // @F87D Use an 8-byte offset to redirect the shared timer writes to $400A and $400B.
        fetch(m, 0xF87D, 2);  m->x = nz(m, 0x08);
        fetch(m, 0xF87F, 2);  if (!(m->p & Zero)) return branch(m, 0xF881, kf_SetChannelFreq_F85A);
        return leave(m, 0xF881, Fallthrough);
    }

    case kf_Sq1PuffStart_F887: {
        // @F887 Start a 21-tick countdown and set up the triangle before the first pulse update.
        fetch(m, 0xF887, 2);  m->a = nz(m, 0x15);
        fetch(m, 0xF889, 2);  write8(m, kf_sq1SfxTimer_00F6, m->a);
        fetch(m, 0xF88B, 2);  m->a = nz(m, 0x1C);
        fetch(m, 0xF88D, 3);  write8(m, 0x4008, m->a);
        fetch(m, 0xF890, 2);  m->a = nz(m, 0x0A);
        fetch(m, 0xF892, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0xF894); read8(m, 0xF894);
        return leave(m, kf_SetTriFreq_F87D, Call); /* resumes at kf_Sq1Puff_F895 unless redirected */
    }

    case kf_Sq1Puff_F895: {
        // @F895 Use the remaining tick count to overwrite the control byte that the shared setup just wrote.
        fetch(m, 0xF895, 2);  m->y = nz(m, 0x7F);
        fetch(m, 0xF897, 2);  m->a = nz(m, 0x48);
        fetch(m, 0xF899, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0xF89B); read8(m, 0xF89B);
        return leave(m, kf_Sq1SetRegs_F852, Call); /* resumes at 0xF89C unless redirected */
    }

    case 0xF89C: {
        fetch(m, 0xF89C, 2);  m->y = nz(m, read8(m, kf_sq1SfxTimer_00F6));
        fetch(m, 0xF89E, 3);  m->a = nz(m, read8(m, indexed(m, 0xFFCD, m->y, false)));
        fetch(m, 0xF8A1, 3);  write8(m, 0x4000, m->a);
        fetch(m, 0xF8A4, 2);  if (!(m->p & Zero)) return branch(m, kf_Sq1PotStart_F8A6, kf_Sq1SfxTick_F8DC);
        return leave(m, kf_Sq1PotStart_F8A6, Fallthrough);
    }

    case kf_Sq1PotStart_F8A6: {
        // @F8A6 Start a 14-tick countdown and run the noise check before the first decrement.
        fetch(m, 0xF8A6, 2);  m->a = nz(m, 0x0E);
        fetch(m, 0xF8A8, 2);  write8(m, kf_sq1SfxTimer_00F6, m->a);
        fetch(m, 0xF8AA, 2);  m->y = nz(m, 0x96);
        fetch(m, 0xF8AC, 2);  m->x = nz(m, 0x78);
        fetch(m, 0xF8AE, 2);  m->a = nz(m, 0x30);
        fetch(m, 0xF8B0, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0xF8B2); read8(m, 0xF8B2);
        return leave(m, kf_Sq1SetRegs_F852, Call); /* resumes at kf_Sq1Pot_F8B3 unless redirected */
    }

    case kf_Sq1Pot_F8B3: {
        // @F8B3 Above 10 ticks, skip noise writes if another effect owns noise. At 10 ticks, change the pulse sweep.
        fetch(m, 0xF8B3, 2);  m->y = nz(m, read8(m, kf_sq1SfxTimer_00F6));
        fetch(m, 0xF8B5, 2);  Byte rhs = 0x0A; compare(m, m->y, rhs);
        fetch(m, 0xF8B7, 2);  if (m->y == rhs) return branch(m, 0xF8B9, 0xF8D2);
        return leave(m, 0xF8B9, Fallthrough);
    }

    case 0xF8B9: {
        fetch(m, 0xF8B9, 2);  if (!(m->p & Carry)) return branch(m, 0xF8BB, 0xF8D7);
        return leave(m, 0xF8BB, Fallthrough);
    }

    case 0xF8BB: {
        fetch(m, 0xF8BB, 3);  m->a = nz(m, read8(m, kf_noiseSfxPlaying_07D8));
        fetch(m, 0xF8BE, 2);  if (!(m->p & Zero)) return branch(m, 0xF8C0, kf_Sq1SfxTick_F8DC);
        return leave(m, 0xF8C0, Fallthrough);
    }

    case 0xF8C0: {
        fetch(m, 0xF8C0, 2);  m->a = nz(m, 0x96);
        fetch(m, 0xF8C2, 3);  write8(m, 0x400C, m->a);
        fetch(m, 0xF8C5, 3);  m->a = nz(m, read8(m, indexed(m, 0xF878, m->y, false)));
        fetch(m, 0xF8C8, 3);  write8(m, 0x400E, m->a);
        fetch(m, 0xF8CB, 2);  m->a = nz(m, 0x18);
        fetch(m, 0xF8CD, 3);  write8(m, 0x400F, m->a);
        fetch(m, 0xF8D0, 2);  if (!(m->p & Zero)) return branch(m, 0xF8D2, kf_Sq1SfxTick_F8DC);
        return leave(m, 0xF8D2, Fallthrough);
    }

    case 0xF8D2: {
        fetch(m, 0xF8D2, 2);  m->a = nz(m, 0x9A);
        fetch(m, 0xF8D4, 3);  write8(m, 0x4001, m->a);
        return leave(m, 0xF8D7, Fallthrough);
    }

    case 0xF8D7: {
        fetch(m, 0xF8D7, 2);  m->a = nz(m, 0x90);
        fetch(m, 0xF8D9, 3);  write8(m, 0x400C, m->a);
        return leave(m, kf_Sq1SfxTick_F8DC, Fallthrough);
    }

    case kf_Sq1SfxTick_F8DC: {
        // @F8DC When the countdown expires, clear the active flag and triangle control before silencing pulse and noise.
        fetch(m, 0xF8DC, 2);  { Word at = kf_sq1SfxTimer_00F6; Byte old = modify(m, at); write8(m, at, nz(m, old - 1)); }
        fetch(m, 0xF8DE, 2);  if (!(m->p & Zero)) return branch(m, 0xF8E0, kf_Sq1SfxRts_F8EF);
        return leave(m, 0xF8E0, Fallthrough);
    }

    case 0xF8E0: {
        fetch(m, 0xF8E0, 2);  m->a = nz(m, 0x00);
        fetch(m, 0xF8E2, 2);  write8(m, kf_sq1SfxPlaying_00F1, m->a);
        fetch(m, 0xF8E4, 3);  write8(m, 0x4008, m->a);
        return leave(m, kf_SilenceSq1Noise_F8E7, Fallthrough);
    }

    case kf_SilenceSq1Noise_F8E7: {
        // @F8E7 Write $90 to both control registers and leave it in A for the caller at $FBCC.
        fetch(m, 0xF8E7, 2);  m->a = nz(m, 0x90);
        fetch(m, 0xF8E9, 3);  write8(m, 0x4000, m->a);
        fetch(m, 0xF8EC, 3);  write8(m, 0x400C, m->a);
        return leave(m, kf_Sq1SfxRts_F8EF, Fallthrough);
    }

    case kf_Sq1SfxRts_F8EF: {
        // @F8EF Both the running and expired paths leave Z clear, so the caller cannot test expiry with BEQ.
        fetch(m, 0xF8EF, 2);  read8(m, 0x100 + m->sp); m->pc = pull_pc(m);
        read8(m, m->pc++); return SubReturn;
    }

    case kf_UpdateSq1Sfx_F8F0: {
        // @F8F0 Save the full request before shifting it. The lowest set bit among bits 0 through 2 wins.
        fetch(m, 0xF8F0, 2);  m->y = nz(m, read8(m, kf_sq1SfxQueue_00FF));
        fetch(m, 0xF8F2, 2);  if (m->p & Zero) return branch(m, 0xF8F4, 0xF902);
        return leave(m, 0xF8F4, Fallthrough);
    }

    case 0xF8F4: {
        fetch(m, 0xF8F4, 2);  write8(m, kf_sq1SfxPlaying_00F1, m->y);
        fetch(m, 0xF8F6, 2);  { Word at = kf_sq1SfxQueue_00FF; Byte old = modify(m, at); write8(m, at, shift_right(m, old, false)); }
        fetch(m, 0xF8F8, 2);  if (m->p & Carry) return branch(m, 0xF8FA, kf_Sq1PuffStart_F887);
        return leave(m, 0xF8FA, Fallthrough);
    }

    case 0xF8FA: {
        fetch(m, 0xF8FA, 2);  { Word at = kf_sq1SfxQueue_00FF; Byte old = modify(m, at); write8(m, at, shift_right(m, old, false)); }
        fetch(m, 0xF8FC, 2);  if (m->p & Carry) return branch(m, 0xF8FE, kf_Sq1PotStart_F8A6);
        return leave(m, 0xF8FE, Fallthrough);
    }

    case 0xF8FE: {
        fetch(m, 0xF8FE, 2);  { Word at = kf_sq1SfxQueue_00FF; Byte old = modify(m, at); write8(m, at, shift_right(m, old, false)); }
        fetch(m, 0xF900, 2);  if (m->p & Carry) return branch(m, 0xF902, 0xF910);
        return leave(m, 0xF902, Fallthrough);
    }

    case 0xF902: {
        fetch(m, 0xF902, 2);  m->a = nz(m, read8(m, kf_sq1SfxPlaying_00F1));
        fetch(m, 0xF904, 2);  if (m->p & Zero) return branch(m, 0xF906, 0xF90F);
        return leave(m, 0xF906, Fallthrough);
    }

    case 0xF906: {
        fetch(m, 0xF906, 2);  m->a = shift_right(m, m->a, false);
        fetch(m, 0xF907, 2);  if (m->p & Carry) return branch(m, 0xF909, kf_Sq1Puff_F895);
        return leave(m, 0xF909, Fallthrough);
    }

    case 0xF909: {
        fetch(m, 0xF909, 2);  m->a = shift_right(m, m->a, false);
        fetch(m, 0xF90A, 2);  if (m->p & Carry) return branch(m, 0xF90C, kf_Sq1Pot_F8B3);
        return leave(m, 0xF90C, Fallthrough);
    }

    case 0xF90C: {
        fetch(m, 0xF90C, 2);  m->a = shift_right(m, m->a, false);
        fetch(m, 0xF90D, 2);  if (m->p & Carry) return branch(m, 0xF90F, 0xF91D);
        return leave(m, 0xF90F, Fallthrough);
    }

    case 0xF90F: {
        fetch(m, 0xF90F, 2);  read8(m, 0x100 + m->sp); m->pc = pull_pc(m);
        read8(m, m->pc++); return SubReturn;
    }

    case 0xF910: {
        fetch(m, 0xF910, 2);  m->a = nz(m, 0x05);
        fetch(m, 0xF912, 2);  write8(m, kf_sq1SfxTimer_00F6, m->a);
        fetch(m, 0xF914, 2);  m->y = nz(m, 0x9D);
        fetch(m, 0xF916, 2);  m->x = nz(m, 0x9B);
        fetch(m, 0xF918, 2);  m->a = nz(m, 0x00);
        fetch(m, 0xF91A, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0xF91C); read8(m, 0xF91C);
        return leave(m, kf_Sq1SetRegs_F852, Call); /* resumes at 0xF91D unless redirected */
    }

    case 0xF91D: {
        fetch(m, 0xF91D, 2);  m->a = nz(m, read8(m, kf_sq1SfxTimer_00F6));
        fetch(m, 0xF91F, 2);  Byte rhs = 0x03; compare(m, m->a, rhs);
        fetch(m, 0xF921, 2);  if (m->a != rhs) return branch(m, 0xF923, 0xF928);
        return leave(m, 0xF923, Fallthrough);
    }

    case 0xF923: {
        fetch(m, 0xF923, 2);  m->a = nz(m, 0x93);
        fetch(m, 0xF925, 3);  write8(m, 0x4001, m->a);
        return leave(m, 0xF928, Fallthrough);
    }

    case 0xF928: {
        fetch(m, 0xF928, 2);  if (!(m->p & Zero)) return branch(m, kf_Sq2Sfx1Start_F92A, kf_Sq1SfxTick_F8DC);
        return leave(m, kf_Sq2Sfx1Start_F92A, Fallthrough);
    }

    case kf_Sq2Sfx1Start_F92A: {
        // @F92A Save the request from Y and count this update as the first of 54 ticks.
        fetch(m, 0xF92A, 2);  write8(m, kf_sq2SfxPlaying_00F2, m->y);
        fetch(m, 0xF92C, 2);  m->a = nz(m, 0x36);
        fetch(m, 0xF92E, 3);  write8(m, kf_sq2SfxTimer_07E3, m->a);
        fetch(m, 0xF931, 2);  m->x = nz(m, 0x46);
        fetch(m, 0xF933, 2);  m->y = nz(m, 0x7F);
        fetch(m, 0xF935, 2);  m->a = nz(m, 0x28);
        fetch(m, 0xF937, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0xF939); read8(m, 0xF939);
        return leave(m, kf_Sq2SetRegsFreq_F873, Call); /* resumes at kf_Sq2Sfx1_F93A unless redirected */
    }

    case kf_Sq2Sfx1_F93A: {
        // @F93A Only change the pulse timer when the countdown reaches 24 ticks, before the decrement.
        fetch(m, 0xF93A, 3);  m->a = nz(m, read8(m, kf_sq2SfxTimer_07E3));
        fetch(m, 0xF93D, 2);  Byte rhs = 0x18; compare(m, m->a, rhs);
        fetch(m, 0xF93F, 2);  if (m->a != rhs) return branch(m, 0xF941, 0xF946);
        return leave(m, 0xF941, Fallthrough);
    }

    case 0xF941: {
        fetch(m, 0xF941, 2);  m->a = nz(m, 0x20);
        fetch(m, 0xF943, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0xF945); read8(m, 0xF945);
        return leave(m, kf_SetSq2Freq_F879, Call); /* resumes at 0xF946 unless redirected */
    }

    case 0xF946: {
        fetch(m, 0xF946, 2);  if (!(m->p & Zero)) return branch(m, kf_Sq2TallyStart_F948, kf_Sq2SfxTick_F958);
        return leave(m, kf_Sq2TallyStart_F948, Fallthrough);
    }

    case kf_Sq2TallyStart_F948: {
        // @F948 Each accepted tally request resets the countdown to 8 ticks, even if a tally is already running.
        fetch(m, 0xF948, 2);  write8(m, kf_sq2SfxPlaying_00F2, m->y);
        fetch(m, 0xF94A, 2);  m->a = nz(m, 0x08);
        fetch(m, 0xF94C, 3);  write8(m, kf_sq2SfxTimer_07E3, m->a);
        fetch(m, 0xF94F, 2);  m->x = nz(m, 0x41);
        fetch(m, 0xF951, 2);  m->y = nz(m, 0x7F);
        fetch(m, 0xF953, 2);  m->a = nz(m, 0x1C);
        fetch(m, 0xF955, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0xF957); read8(m, 0xF957);
        return leave(m, kf_Sq2SetRegsFreq_F873, Call); /* resumes at kf_Sq2SfxTick_F958 unless redirected */
    }

    case kf_Sq2SfxTick_F958: {
        // @F958 At expiry, clear the second pulse effect flag and write $90 to its control register.
        fetch(m, 0xF958, 3);  { Word at = kf_sq2SfxTimer_07E3; Byte old = modify(m, at); write8(m, at, nz(m, old - 1)); }
        fetch(m, 0xF95B, 2);  if (!(m->p & Zero)) return branch(m, 0xF95D, 0xF966);
        return leave(m, 0xF95D, Fallthrough);
    }

    case 0xF95D: {
        fetch(m, 0xF95D, 2);  m->a = nz(m, 0x00);
        fetch(m, 0xF95F, 2);  write8(m, kf_sq2SfxPlaying_00F2, m->a);
        fetch(m, 0xF961, 2);  m->a = nz(m, 0x90);
        fetch(m, 0xF963, 3);  write8(m, 0x4004, m->a);
        return leave(m, 0xF966, Fallthrough);
    }

    case 0xF966: {
        fetch(m, 0xF966, 2);  read8(m, 0x100 + m->sp); m->pc = pull_pc(m);
        read8(m, m->pc++); return SubReturn;
    }

    case kf_UpdateSq2Sfx_F967: {
        // @F967 Request $04 takes priority over an active bit 0 effect, which in turn blocks both start requests.
        fetch(m, 0xF967, 2);  m->y = nz(m, read8(m, kf_sq2SfxQueue_00FE));
        fetch(m, 0xF969, 2);  Byte rhs = 0x04; compare(m, m->y, rhs);
        fetch(m, 0xF96B, 2);  if (m->y == rhs) return branch(m, 0xF96D, kf_Sq2StopMusic_F97E);
        return leave(m, 0xF96D, Fallthrough);
    }

    case 0xF96D: {
        fetch(m, 0xF96D, 2);  m->a = nz(m, read8(m, kf_sq2SfxPlaying_00F2));
        fetch(m, 0xF96F, 2);  m->a = shift_right(m, m->a, false);
        fetch(m, 0xF970, 2);  if (m->p & Carry) return branch(m, 0xF972, kf_Sq2Sfx1_F93A);
        return leave(m, 0xF972, Fallthrough);
    }

    case 0xF972: {
        fetch(m, 0xF972, 2);  { Word at = kf_sq2SfxQueue_00FE; Byte old = modify(m, at); write8(m, at, shift_right(m, old, false)); }
        fetch(m, 0xF974, 2);  if (m->p & Carry) return branch(m, 0xF976, kf_Sq2Sfx1Start_F92A);
        return leave(m, 0xF976, Fallthrough);
    }

    case 0xF976: {
        fetch(m, 0xF976, 2);  { Word at = kf_sq2SfxQueue_00FE; Byte old = modify(m, at); write8(m, at, shift_right(m, old, false)); }
        fetch(m, 0xF978, 2);  if (m->p & Carry) return branch(m, 0xF97A, kf_Sq2TallyStart_F948);
        return leave(m, 0xF97A, Fallthrough);
    }

    case 0xF97A: {
        fetch(m, 0xF97A, 2);  m->a = shift_right(m, m->a, false);
        fetch(m, 0xF97B, 2);  if (m->p & Carry) return branch(m, 0xF97D, kf_Sq2SfxTick_F958);
        return leave(m, 0xF97D, Fallthrough);
    }

    case 0xF97D: {
        fetch(m, 0xF97D, 2);  read8(m, 0x100 + m->sp); m->pc = pull_pc(m);
        read8(m, m->pc++); return SubReturn;
    }

    case kf_Sq2StopMusic_F97E: {
        // @F97E Jump to the stop routine so its RTS resumes the driver at the noise update.
        fetch(m, 0xF97E, 3);  return leave(m, kf_StopMusic_FBC2, Jump);
    }

    case kf_NoiseHitStart_F9B9: {
        // @F9B9 Load 12 ticks and use that full count as the first lookup index.
        fetch(m, 0xF9B9, 2);  m->a = nz(m, 0x0C);
        fetch(m, 0xF9BB, 3);  write8(m, kf_noiseSfxTimer_07E9, m->a);
        return leave(m, kf_NoiseHit_F9BE, Fallthrough);
    }

    case kf_NoiseHit_F9BE: {
        // @F9BE Use the current countdown for both lookups. A zero control byte falls through to swing setup.
        fetch(m, 0xF9BE, 3);  m->y = nz(m, read8(m, kf_noiseSfxTimer_07E9));
        fetch(m, 0xF9C1, 3);  m->x = nz(m, read8(m, indexed(m, kf_NoiseHitPeriod_F98D, m->y, false)));
        fetch(m, 0xF9C4, 3);  m->a = nz(m, read8(m, indexed(m, 0xF980, m->y, false)));
        fetch(m, 0xF9C7, 2);  if (!(m->p & Zero)) return branch(m, kf_NoiseSwingStart_F9C9, kf_NoiseSetRegsJmp1_F9D7);
        return leave(m, kf_NoiseSwingStart_F9C9, Fallthrough);
    }

    case kf_NoiseSwingStart_F9C9: {
        // @F9C9 Replace the noise countdown with 10 ticks and apply the first settings immediately.
        fetch(m, 0xF9C9, 2);  m->a = nz(m, 0x0A);
        fetch(m, 0xF9CB, 3);  write8(m, kf_noiseSfxTimer_07E9, m->a);
        return leave(m, kf_NoiseSwing_F9CE, Fallthrough);
    }

    case kf_NoiseSwing_F9CE: {
        // @F9CE Use the same countdown index for both lookups. The second load sets Z for the branch.
        fetch(m, 0xF9CE, 3);  m->y = nz(m, read8(m, kf_noiseSfxTimer_07E9));
        fetch(m, 0xF9D1, 3);  m->x = nz(m, read8(m, indexed(m, kf_NoiseSwingPeriod_F9A4, m->y, false)));
        fetch(m, 0xF9D4, 3);  m->a = nz(m, read8(m, indexed(m, kf_NoiseSwingVol_F99A, m->y, false)));
        return leave(m, kf_NoiseSetRegsJmp1_F9D7, Fallthrough);
    }

    case kf_NoiseSetRegsJmp1_F9D7: {
        // @F9D7 Forward nonzero control values to $FA10 without changing X or A. Zero falls into dispatch.
        fetch(m, 0xF9D7, 2);  if (!(m->p & Zero)) return branch(m, kf_UpdateNoiseSfx_F9D9, kf_NoiseSetRegsJmp2_FA10);
        return leave(m, kf_UpdateNoiseSfx_F9D9, Fallthrough);
    }

    case kf_UpdateNoiseSfx_F9D9: {
        // @F9D9 Save the request mask before shifting it. An empty queue resumes the saved effect by lowest bit.
        fetch(m, 0xF9D9, 2);  m->y = nz(m, read8(m, kf_noiseSfxQueue_00FC));
        fetch(m, 0xF9DB, 2);  if (m->p & Zero) return branch(m, 0xF9DD, 0xF9F0);
        return leave(m, 0xF9DD, Fallthrough);
    }

    case 0xF9DD: {
        fetch(m, 0xF9DD, 3);  write8(m, kf_noiseSfxPlaying_07D8, m->y);
        fetch(m, 0xF9E0, 2);  { Word at = kf_noiseSfxQueue_00FC; Byte old = modify(m, at); write8(m, at, shift_right(m, old, false)); }
        fetch(m, 0xF9E2, 2);  if (m->p & Carry) return branch(m, 0xF9E4, kf_NoiseHitStart_F9B9);
        return leave(m, 0xF9E4, Fallthrough);
    }

    case 0xF9E4: {
        fetch(m, 0xF9E4, 2);  { Word at = kf_noiseSfxQueue_00FC; Byte old = modify(m, at); write8(m, at, shift_right(m, old, false)); }
        fetch(m, 0xF9E6, 2);  if (m->p & Carry) return branch(m, 0xF9E8, kf_NoiseSwingStart_F9C9);
        return leave(m, 0xF9E8, Fallthrough);
    }

    case 0xF9E8: {
        fetch(m, 0xF9E8, 2);  { Word at = kf_noiseSfxQueue_00FC; Byte old = modify(m, at); write8(m, at, shift_right(m, old, false)); }
        fetch(m, 0xF9EA, 2);  if (m->p & Carry) return branch(m, 0xF9EC, 0xFA02);
        return leave(m, 0xF9EC, Fallthrough);
    }

    case 0xF9EC: {
        fetch(m, 0xF9EC, 2);  { Word at = kf_noiseSfxQueue_00FC; Byte old = modify(m, at); write8(m, at, shift_right(m, old, false)); }
        fetch(m, 0xF9EE, 2);  if (m->p & Carry) return branch(m, 0xF9F0, kf_NoiseStepStart_FA12);
        return leave(m, 0xF9F0, Fallthrough);
    }

    case 0xF9F0: {
        fetch(m, 0xF9F0, 3);  m->a = nz(m, read8(m, kf_noiseSfxPlaying_07D8));
        fetch(m, 0xF9F3, 2);  if (m->p & Zero) return branch(m, 0xF9F5, 0xFA01);
        return leave(m, 0xF9F5, Fallthrough);
    }

    case 0xF9F5: {
        fetch(m, 0xF9F5, 2);  m->a = shift_right(m, m->a, false);
        fetch(m, 0xF9F6, 2);  if (m->p & Carry) return branch(m, 0xF9F8, kf_NoiseHit_F9BE);
        return leave(m, 0xF9F8, Fallthrough);
    }

    case 0xF9F8: {
        fetch(m, 0xF9F8, 2);  m->a = shift_right(m, m->a, false);
        fetch(m, 0xF9F9, 2);  if (m->p & Carry) return branch(m, 0xF9FB, kf_NoiseSwing_F9CE);
        return leave(m, 0xF9FB, Fallthrough);
    }

    case 0xF9FB: {
        fetch(m, 0xF9FB, 2);  m->a = shift_right(m, m->a, false);
        fetch(m, 0xF9FC, 2);  if (m->p & Carry) return branch(m, 0xF9FE, 0xFA07);
        return leave(m, 0xF9FE, Fallthrough);
    }

    case 0xF9FE: {
        fetch(m, 0xF9FE, 2);  m->a = shift_right(m, m->a, false);
        fetch(m, 0xF9FF, 2);  if (m->p & Carry) return branch(m, 0xFA01, kf_NoiseSfxTick_FA26);
        return leave(m, 0xFA01, Fallthrough);
    }

    case 0xFA01: {
        fetch(m, 0xFA01, 2);  read8(m, 0x100 + m->sp); m->pc = pull_pc(m);
        read8(m, m->pc++); return SubReturn;
    }

    case 0xFA02: {
        fetch(m, 0xFA02, 2);  m->a = nz(m, 0x05);
        fetch(m, 0xFA04, 3);  write8(m, kf_noiseSfxTimer_07E9, m->a);
        return leave(m, 0xFA07, Fallthrough);
    }

    case 0xFA07: {
        fetch(m, 0xFA07, 3);  m->y = nz(m, read8(m, kf_noiseSfxTimer_07E9));
        fetch(m, 0xFA0A, 3);  m->x = nz(m, read8(m, indexed(m, kf_NoiseThrowPeriod_F9B3, m->y, false)));
        fetch(m, 0xFA0D, 3);  m->a = nz(m, read8(m, indexed(m, kf_NoiseThrowVol_F9AE, m->y, false)));
        return leave(m, kf_NoiseSetRegsJmp2_FA10, Fallthrough);
    }

    case kf_NoiseSetRegsJmp2_FA10: {
        // @FA10 Branch around step setup when A is nonzero, keeping the selected period in X.
        fetch(m, 0xFA10, 2);  if (!(m->p & Zero)) return branch(m, kf_NoiseStepStart_FA12, kf_NoiseSetRegs_FA1B);
        return leave(m, kf_NoiseStepStart_FA12, Fallthrough);
    }

    case kf_NoiseStepStart_FA12: {
        // @FA12 Set up 3 ticks of noise. The remaining ticks only advance the countdown.
        fetch(m, 0xFA12, 2);  m->a = nz(m, 0x03);
        fetch(m, 0xFA14, 3);  write8(m, kf_noiseSfxTimer_07E9, m->a);
        fetch(m, 0xFA17, 2);  m->x = nz(m, 0x0C);
        fetch(m, 0xFA19, 2);  m->a = nz(m, 0x3F);
        return leave(m, kf_NoiseSetRegs_FA1B, Fallthrough);
    }

    case kf_NoiseSetRegs_FA1B: {
        // @FA1B Write control and period before reloading the length register, then count this tick.
        fetch(m, 0xFA1B, 3);  write8(m, 0x400C, m->a);
        fetch(m, 0xFA1E, 3);  write8(m, 0x400E, m->x);
        fetch(m, 0xFA21, 2);  m->a = nz(m, 0x18);
        fetch(m, 0xFA23, 3);  write8(m, 0x400F, m->a);
        return leave(m, kf_NoiseSfxTick_FA26, Fallthrough);
    }

    case kf_NoiseSfxTick_FA26: {
        // @FA26 When the timer reaches zero, write $F0 to $400C and clear the active noise mask.
        fetch(m, 0xFA26, 3);  { Word at = kf_noiseSfxTimer_07E9; Byte old = modify(m, at); write8(m, at, nz(m, old - 1)); }
        fetch(m, 0xFA29, 2);  if (!(m->p & Zero)) return branch(m, 0xFA2B, kf_NoiseSfxRts_FA35);
        return leave(m, 0xFA2B, Fallthrough);
    }

    case 0xFA2B: {
        fetch(m, 0xFA2B, 2);  m->a = nz(m, 0xF0);
        fetch(m, 0xFA2D, 3);  write8(m, 0x400C, m->a);
        fetch(m, 0xFA30, 2);  m->a = nz(m, 0x00);
        fetch(m, 0xFA32, 3);  write8(m, kf_noiseSfxPlaying_07D8, m->a);
        return leave(m, kf_NoiseSfxRts_FA35, Fallthrough);
    }

    case kf_NoiseSfxRts_FA35: {
        // @FA35 Z is set on expiry by the final zero load and clear while the countdown is still running.
        fetch(m, 0xFA35, 2);  read8(m, 0x100 + m->sp); m->pc = pull_pc(m);
        read8(m, m->pc++); return SubReturn;
    }

    case kf_UpdateDmcSfx_FA8A: {
        // @FA8A An active DMC effect bypasses the request queue, so the driver discards any new request this tick.
        fetch(m, 0xFA8A, 3);  m->a = nz(m, read8(m, kf_dmcSfxPlaying_07D9));
        fetch(m, 0xFA8D, 2);  if (m->p & Zero) return branch(m, 0xFA8F, 0xFAF6);
        return leave(m, 0xFA8F, Fallthrough);
    }

    case 0xFA8F: {
        fetch(m, 0xFA8F, 2);  Byte rhs = 0x08; compare(m, m->a, rhs);
        fetch(m, 0xFA91, 2);  if (m->a == rhs) return branch(m, 0xFA93, 0xFAEB);
        return leave(m, 0xFA93, Fallthrough);
    }

    case 0xFA93: {
        fetch(m, 0xFA93, 3);  { Word at = kf_dmcSfxTimer_07DA; Byte old = modify(m, at); write8(m, at, nz(m, old - 1)); }
        fetch(m, 0xFA96, 2);  if (!(m->p & Zero)) return branch(m, 0xFA98, 0xFAF5);
        return leave(m, 0xFA98, Fallthrough);
    }

    case 0xFA98: {
        fetch(m, 0xFA98, 3);  { Word at = kf_dmcSfxStep_07EB; Byte old = modify(m, at); write8(m, at, nz(m, old - 1)); }
        fetch(m, 0xFA9B, 2);  if (m->p & Zero) return branch(m, 0xFA9D, 0xFAF0);
        return leave(m, 0xFA9D, Fallthrough);
    }

    case 0xFA9D: {
        fetch(m, 0xFA9D, 3);  m->y = nz(m, read8(m, kf_dmcSfxStep_07EB));
        fetch(m, 0xFAA0, 3);  m->a = nz(m, read8(m, kf_dmcSfxPlaying_07D9));
        fetch(m, 0xFAA3, 2);  Byte rhs = 0x80; compare(m, m->a, rhs);
        fetch(m, 0xFAA5, 2);  if (m->a == rhs) return branch(m, 0xFAA7, 0xFADC);
        return leave(m, 0xFAA7, Fallthrough);
    }

    case 0xFAA7: {
        fetch(m, 0xFAA7, 2);  Byte rhs = 0x40; compare(m, m->a, rhs);
        fetch(m, 0xFAA9, 2);  if (m->a == rhs) return branch(m, 0xFAAB, 0xFACD);
        return leave(m, 0xFAAB, Fallthrough);
    }

    case 0xFAAB: {
        fetch(m, 0xFAAB, 2);  Byte rhs = 0x20; compare(m, m->a, rhs);
        fetch(m, 0xFAAD, 2);  if (m->a == rhs) return branch(m, 0xFAAF, 0xFABE);
        return leave(m, 0xFAAF, Fallthrough);
    }

    case 0xFAAF: {
        fetch(m, 0xFAAF, 3);  m->a = nz(m, read8(m, indexed(m, kf_DmcSeqTimeA_FA43, m->y, false)));
        fetch(m, 0xFAB2, 3);  write8(m, kf_dmcSfxTimer_07DA, m->a);
        fetch(m, 0xFAB5, 3);  m->x = nz(m, read8(m, indexed(m, kf_DmcSeqRateA_FA3C, m->y, false)));
        fetch(m, 0xFAB8, 3);  m->a = nz(m, read8(m, indexed(m, kf_NoiseSfxRts_FA35, m->y, false)));
        fetch(m, 0xFABB, 2);  m->y = nz(m, m->a);
        fetch(m, 0xFABC, 2);  if (!(m->p & Zero)) return branch(m, 0xFABE, 0xFB22);
        return leave(m, 0xFABE, Fallthrough);
    }

    case 0xFABE: {
        fetch(m, 0xFABE, 3);  m->a = nz(m, read8(m, indexed(m, kf_DmcSeqTimeB_FA58, m->y, false)));
        fetch(m, 0xFAC1, 3);  write8(m, kf_dmcSfxTimer_07DA, m->a);
        fetch(m, 0xFAC4, 3);  m->x = nz(m, read8(m, indexed(m, kf_DmcSeqRateB_FA51, m->y, false)));
        fetch(m, 0xFAC7, 3);  m->a = nz(m, read8(m, indexed(m, kf_DmcSeqSampleB_FA4A, m->y, false)));
        fetch(m, 0xFACA, 2);  m->y = nz(m, m->a);
        fetch(m, 0xFACB, 2);  if (!(m->p & Zero)) return branch(m, 0xFACD, 0xFB22);
        return leave(m, 0xFACD, Fallthrough);
    }

    case 0xFACD: {
        fetch(m, 0xFACD, 3);  m->a = nz(m, read8(m, indexed(m, kf_DmcSeqTimeC_FA6D, m->y, false)));
        fetch(m, 0xFAD0, 3);  write8(m, kf_dmcSfxTimer_07DA, m->a);
        fetch(m, 0xFAD3, 3);  m->x = nz(m, read8(m, indexed(m, kf_DmcSeqRateC_FA66, m->y, false)));
        fetch(m, 0xFAD6, 3);  m->a = nz(m, read8(m, indexed(m, kf_DmcSeqSampleC_FA5F, m->y, false)));
        fetch(m, 0xFAD9, 2);  m->y = nz(m, m->a);
        fetch(m, 0xFADA, 2);  if (!(m->p & Zero)) return branch(m, 0xFADC, 0xFB22);
        return leave(m, 0xFADC, Fallthrough);
    }

    case 0xFADC: {
        fetch(m, 0xFADC, 3);  m->a = nz(m, read8(m, indexed(m, kf_DmcSeqTimeD_FA82, m->y, false)));
        fetch(m, 0xFADF, 3);  write8(m, kf_dmcSfxTimer_07DA, m->a);
        fetch(m, 0xFAE2, 3);  m->x = nz(m, read8(m, indexed(m, kf_DmcSeqRateD_FA7B, m->y, false)));
        fetch(m, 0xFAE5, 3);  m->a = nz(m, read8(m, indexed(m, kf_DmcSeqSampleD_FA74, m->y, false)));
        fetch(m, 0xFAE8, 2);  m->y = nz(m, m->a);
        fetch(m, 0xFAE9, 2);  if (!(m->p & Zero)) return branch(m, 0xFAEB, 0xFB22);
        return leave(m, 0xFAEB, Fallthrough);
    }

    case 0xFAEB: {
        fetch(m, 0xFAEB, 3);  { Word at = kf_dmcSfxTimer_07DA; Byte old = modify(m, at); write8(m, at, nz(m, old - 1)); }
        fetch(m, 0xFAEE, 2);  if (!(m->p & Zero)) return branch(m, 0xFAF0, 0xFAF5);
        return leave(m, 0xFAF0, Fallthrough);
    }

    case 0xFAF0: {
        fetch(m, 0xFAF0, 2);  m->a = nz(m, 0x00);
        fetch(m, 0xFAF2, 3);  write8(m, kf_dmcSfxPlaying_07D9, m->a);
        return leave(m, 0xFAF5, Fallthrough);
    }

    case 0xFAF5: {
        fetch(m, 0xFAF5, 2);  read8(m, 0x100 + m->sp); m->pc = pull_pc(m);
        read8(m, m->pc++); return SubReturn;
    }

    case 0xFAF6: {
        fetch(m, 0xFAF6, 2);  m->a = nz(m, read8(m, kf_dmcSfxQueue_00FD));
        fetch(m, 0xFAF8, 2);  if (m->p & Zero) return branch(m, 0xFAFA, 0xFB3B);
        return leave(m, 0xFAFA, Fallthrough);
    }

    case 0xFAFA: {
        fetch(m, 0xFAFA, 2);  Byte rhs = 0x20; compare(m, m->a, rhs);
        fetch(m, 0xFAFC, 2);  if (m->a != rhs) return branch(m, 0xFAFE, 0xFB02);
        return leave(m, 0xFAFE, Fallthrough);
    }

    case 0xFAFE: {
        fetch(m, 0xFAFE, 2);  m->y = nz(m, 0x0A);
        fetch(m, 0xFB00, 2);  if (!(m->p & Zero)) return branch(m, 0xFB02, 0xFB20);
        return leave(m, 0xFB02, Fallthrough);
    }

    case 0xFB02: {
        fetch(m, 0xFB02, 2);  Byte rhs = 0x08; compare(m, m->a, rhs);
        fetch(m, 0xFB04, 2);  if (m->a == rhs) return branch(m, 0xFB06, 0xFB12);
        return leave(m, 0xFB06, Fallthrough);
    }

    case 0xFB06: {
        fetch(m, 0xFB06, 2);  if (!(m->p & Carry)) return branch(m, 0xFB08, 0xFB1A);
        return leave(m, 0xFB08, Fallthrough);
    }

    case 0xFB08: {
        fetch(m, 0xFB08, 3);  write8(m, kf_dmcSfxPlaying_07D9, m->a);
        fetch(m, 0xFB0B, 2);  m->x = nz(m, 0x08);
        fetch(m, 0xFB0D, 3);  write8(m, kf_dmcSfxStep_07EB, m->x);
        fetch(m, 0xFB10, 2);  if (!(m->p & Zero)) return branch(m, 0xFB12, 0xFA98);
        return leave(m, 0xFB12, Fallthrough);
    }

    case 0xFB12: {
        fetch(m, 0xFB12, 3);  write8(m, kf_dmcSfxPlaying_07D9, m->a);
        fetch(m, 0xFB15, 2);  m->x = nz(m, 0x3A);
        fetch(m, 0xFB17, 3);  write8(m, kf_dmcSfxTimer_07DA, m->x);
        return leave(m, 0xFB1A, Fallthrough);
    }

    case 0xFB1A: {
        fetch(m, 0xFB1A, 2);  m->y = nz(m, 0x00);
        return leave(m, 0xFB1C, Fallthrough);
    }

    case 0xFB1C: {
        fetch(m, 0xFB1C, 2);  m->y = nz(m, m->y + 1);
        fetch(m, 0xFB1D, 2);  m->a = shift_right(m, m->a, false);
        fetch(m, 0xFB1E, 2);  if (!(m->p & Carry)) return branch(m, 0xFB20, 0xFB1C);
        return leave(m, 0xFB20, Fallthrough);
    }

    case 0xFB20: {
        fetch(m, 0xFB20, 2);  m->x = nz(m, 0x0F);
        return leave(m, 0xFB22, Fallthrough);
    }

    case 0xFB22: {
        fetch(m, 0xFB22, 3);  write8(m, 0x4010, m->x);
        fetch(m, 0xFB25, 3);  m->a = nz(m, read8(m, indexed(m, 0xFFE2, m->y, false)));
        fetch(m, 0xFB28, 3);  write8(m, 0x4012, m->a);
        fetch(m, 0xFB2B, 3);  m->a = nz(m, read8(m, indexed(m, 0xFFEC, m->y, false)));
        fetch(m, 0xFB2E, 3);  write8(m, 0x4013, m->a);
        fetch(m, 0xFB31, 2);  m->a = nz(m, 0x0F);
        fetch(m, 0xFB33, 3);  write8(m, 0x4015, m->a);
        fetch(m, 0xFB36, 2);  m->a = nz(m, 0x1F);
        fetch(m, 0xFB38, 3);  write8(m, 0x4015, m->a);
        return leave(m, 0xFB3B, Fallthrough);
    }

    case 0xFB3B: {
        fetch(m, 0xFB3B, 2);  read8(m, 0x100 + m->sp); m->pc = pull_pc(m);
        read8(m, m->pc++); return SubReturn;
    }

    case kf_UpdateMusic_FB3C: {
        // @FB3C A pending request takes priority over the active sequence. If both are zero, leave all timers alone.
        fetch(m, 0xFB3C, 2);  m->a = nz(m, read8(m, kf_musicQueue_00FB));
        fetch(m, 0xFB3E, 2);  if (!(m->p & Zero)) return branch(m, 0xFB40, 0xFB45);
        return leave(m, 0xFB40, Fallthrough);
    }

    case 0xFB40: {
        fetch(m, 0xFB40, 2);  m->a = nz(m, read8(m, kf_musicPlaying_00F5));
        fetch(m, 0xFB42, 2);  if (!(m->p & Zero)) return branch(m, 0xFB44, 0xFBA5);
        return leave(m, 0xFB44, Fallthrough);
    }

    case 0xFB44: {
        fetch(m, 0xFB44, 2);  read8(m, 0x100 + m->sp); m->pc = pull_pc(m);
        read8(m, m->pc++); return SubReturn;
    }

    case 0xFB45: {
        fetch(m, 0xFB45, 2);  Byte rhs = 0x40; compare(m, m->a, rhs);
        fetch(m, 0xFB47, 2);  if (m->a != rhs) return branch(m, 0xFB49, 0xFB4D);
        return leave(m, 0xFB49, Fallthrough);
    }

    case 0xFB49: {
        fetch(m, 0xFB49, 2);  m->y = nz(m, read8(m, kf_musicPlaying_00F5));
        fetch(m, 0xFB4B, 2);  write8(m, kf_pausedSong_00F3, m->y);
        return leave(m, 0xFB4D, Fallthrough);
    }

    case 0xFB4D: {
        fetch(m, 0xFB4D, 2);  Byte rhs = 0x01; compare(m, m->a, rhs);
        fetch(m, 0xFB4F, 2);  if (m->a != rhs) return branch(m, 0xFB51, 0xFB56);
        return leave(m, 0xFB51, Fallthrough);
    }

    case 0xFB51: {
        fetch(m, 0xFB51, 2);  m->y = nz(m, 0x08);
        fetch(m, 0xFB53, 3);  write8(m, kf_bgmPart_07E8, m->y);
        return leave(m, 0xFB56, Fallthrough);
    }

    case 0xFB56: {
        fetch(m, 0xFB56, 2);  write8(m, kf_musicPlaying_00F5, m->a);
        fetch(m, 0xFB58, 2);  Byte rhs = 0x01; compare(m, m->a, rhs);
        fetch(m, 0xFB5A, 2);  if (m->a != rhs) return branch(m, 0xFB5C, 0xFB68);
        return leave(m, 0xFB5C, Fallthrough);
    }

    case 0xFB5C: {
        fetch(m, 0xFB5C, 3);  { Word at = kf_bgmPart_07E8; Byte old = modify(m, at); write8(m, at, nz(m, old + 1)); }
        fetch(m, 0xFB5F, 3);  m->y = nz(m, read8(m, kf_bgmPart_07E8));
        fetch(m, 0xFB62, 2);  Byte rhs = 0x13; compare(m, m->y, rhs);
        fetch(m, 0xFB64, 2);  if (m->y != rhs) return branch(m, 0xFB66, 0xFB70);
        return leave(m, 0xFB66, Fallthrough);
    }

    case 0xFB66: {
        fetch(m, 0xFB66, 2);  if (m->p & Zero) return branch(m, 0xFB68, 0xFB51);
        return leave(m, 0xFB68, Fallthrough);
    }

    case 0xFB68: {
        fetch(m, 0xFB68, 2);  m->y = nz(m, 0x00);
        fetch(m, 0xFB6A, 2);  write8(m, kf_musicSq2Pos_00F0, m->y);
        return leave(m, 0xFB6C, Fallthrough);
    }

    case 0xFB6C: {
        fetch(m, 0xFB6C, 2);  m->y = nz(m, m->y + 1);
        fetch(m, 0xFB6D, 2);  m->a = shift_right(m, m->a, false);
        fetch(m, 0xFB6E, 2);  if (!(m->p & Carry)) return branch(m, 0xFB70, 0xFB6C);
        return leave(m, 0xFB70, Fallthrough);
    }

    case 0xFB70: {
        fetch(m, 0xFB70, 3);  m->a = nz(m, read8(m, indexed(m, kf_GetNoteLenRts_FCE8, m->y, false)));
        fetch(m, 0xFB73, 2);  m->y = nz(m, m->a);
        fetch(m, 0xFB74, 3);  m->a = nz(m, read8(m, indexed(m, 0xFCE9, m->y, false)));
        fetch(m, 0xFB77, 2);  write8(m, kf_noteLenOffset_00F7, m->a);
        fetch(m, 0xFB79, 3);  m->a = nz(m, read8(m, indexed(m, 0xFCEA, m->y, false)));
        fetch(m, 0xFB7C, 2);  write8(m, kf_musicData_00F9, m->a);
        fetch(m, 0xFB7E, 3);  m->a = nz(m, read8(m, indexed(m, 0xFCEB, m->y, false)));
        fetch(m, 0xFB81, 2);  write8(m, 0x00FA, m->a);
        fetch(m, 0xFB83, 3);  m->a = nz(m, read8(m, indexed(m, 0xFCEC, m->y, false)));
        fetch(m, 0xFB86, 2);  write8(m, kf_musicTriPos_00F8, m->a);
        fetch(m, 0xFB88, 3);  m->a = nz(m, read8(m, indexed(m, 0xFCED, m->y, false)));
        fetch(m, 0xFB8B, 2);  write8(m, kf_musicSq1Pos_00F4, m->a);
        fetch(m, 0xFB8D, 3);  m->a = nz(m, read8(m, indexed(m, 0xFCEE, m->y, false)));
        fetch(m, 0xFB90, 3);  write8(m, kf_musicNoisePos_07DC, m->a);
        fetch(m, 0xFB93, 2);  m->a = nz(m, 0x01);
        fetch(m, 0xFB95, 3);  write8(m, kf_sq2NoteTimer_07C2, m->a);
        fetch(m, 0xFB98, 3);  write8(m, kf_sq1NoteTimer_07C6, m->a);
        fetch(m, 0xFB9B, 3);  write8(m, kf_triNoteTimer_07CA, m->a);
        fetch(m, 0xFB9E, 3);  write8(m, kf_noiseNoteTimer_07DD, m->a);
        fetch(m, 0xFBA1, 2);  m->a = nz(m, 0x00);
        fetch(m, 0xFBA3, 2);  write8(m, kf_musicSq2Pos_00F0, m->a);
        return leave(m, 0xFBA5, Fallthrough);
    }

    case 0xFBA5: {
        fetch(m, 0xFBA5, 3);  { Word at = kf_sq2NoteTimer_07C2; Byte old = modify(m, at); write8(m, at, nz(m, old - 1)); }
        fetch(m, 0xFBA8, 2);  if (!(m->p & Zero)) return branch(m, 0xFBAA, kf_MusicSq2Envelope_FC09);
        return leave(m, 0xFBAA, Fallthrough);
    }

    case 0xFBAA: {
        fetch(m, 0xFBAA, 2);  m->y = nz(m, read8(m, kf_musicSq2Pos_00F0));
        fetch(m, 0xFBAC, 2);  { Word at = kf_musicSq2Pos_00F0; Byte old = modify(m, at); write8(m, at, nz(m, old + 1)); }
        fetch(m, 0xFBAE, 2);  m->a = nz(m, read8(m, indexed(m, pointer(m, kf_musicData_00F9), m->y, false)));
        fetch(m, 0xFBB0, 2);  if (m->p & Zero) return branch(m, 0xFBB2, 0xFBB6);
        return leave(m, 0xFBB2, Fallthrough);
    }

    case 0xFBB2: {
        fetch(m, 0xFBB2, 2);  if (!(m->p & Negative)) return branch(m, 0xFBB4, kf_MusicSq2Note_FBDC);
        return leave(m, 0xFBB4, Fallthrough);
    }

    case 0xFBB4: {
        fetch(m, 0xFBB4, 2);  if (!(m->p & Zero)) return branch(m, 0xFBB6, kf_MusicSq2NoteLen_FBD0);
        return leave(m, 0xFBB6, Fallthrough);
    }

    case 0xFBB6: {
        fetch(m, 0xFBB6, 2);  m->a = nz(m, read8(m, kf_musicPlaying_00F5));
        fetch(m, 0xFBB8, 2);  Byte rhs = 0x80; compare(m, m->a, rhs);
        fetch(m, 0xFBBA, 2);  if (m->a != rhs) return branch(m, 0xFBBC, 0xFBBE);
        return leave(m, 0xFBBC, Fallthrough);
    }

    case 0xFBBC: {
        fetch(m, 0xFBBC, 2);  m->a = nz(m, read8(m, kf_pausedSong_00F3));
        return leave(m, 0xFBBE, Fallthrough);
    }

    case 0xFBBE: {
        fetch(m, 0xFBBE, 2);  m->a = nz(m, m->a & 0x03);
        fetch(m, 0xFBC0, 2);  if (!(m->p & Zero)) return branch(m, kf_StopMusic_FBC2, 0xFB56);
        return leave(m, kf_StopMusic_FBC2, Fallthrough);
    }

    case kf_StopMusic_FBC2: {
        // @FBC2 Clear the active sequence and triangle control, then reuse the value left in A by the shared mute routine.
        fetch(m, 0xFBC2, 2);  m->a = nz(m, 0x00);
        fetch(m, 0xFBC4, 2);  write8(m, kf_musicPlaying_00F5, m->a);
        fetch(m, 0xFBC6, 3);  write8(m, 0x4008, m->a);
        fetch(m, 0xFBC9, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0xFBCB); read8(m, 0xFBCB);
        return leave(m, kf_SilenceSq1Noise_F8E7, Call); /* resumes at 0xFBCC unless redirected */
    }

    case 0xFBCC: {
        fetch(m, 0xFBCC, 3);  write8(m, 0x4004, m->a);
        fetch(m, 0xFBCF, 2);  read8(m, 0x100 + m->sp); m->pc = pull_pc(m);
        read8(m, m->pc++); return SubReturn;
    }

    case kf_MusicSq2NoteLen_FBD0: {
        // @FBD0 Save the new countdown length and advance the second pulse cursor once more before checking ownership.
        fetch(m, 0xFBD0, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0xFBD2); read8(m, 0xFBD2);
        return leave(m, kf_GetNoteLen_FCDF, Call); /* resumes at 0xFBD3 unless redirected */
    }

    case 0xFBD3: {
        fetch(m, 0xFBD3, 3);  write8(m, kf_sq2NoteLen_07C0, m->a);
        fetch(m, 0xFBD6, 2);  m->y = nz(m, read8(m, kf_musicSq2Pos_00F0));
        fetch(m, 0xFBD8, 2);  { Word at = kf_musicSq2Pos_00F0; Byte old = modify(m, at); write8(m, at, nz(m, old + 1)); }
        fetch(m, 0xFBDA, 2);  m->a = nz(m, read8(m, indexed(m, pointer(m, kf_musicData_00F9), m->y, false)));
        return leave(m, kf_MusicSq2Note_FBDC, Fallthrough);
    }

    case kf_MusicSq2Note_FBDC: {
        // @FBDC An active effect blocks the second pulse register writes but still lets the software timer reload.
        fetch(m, 0xFBDC, 2);  m->x = nz(m, read8(m, kf_sq2SfxPlaying_00F2));
        fetch(m, 0xFBDE, 2);  if (!(m->p & Zero)) return branch(m, 0xFBE0, 0xFC03);
        return leave(m, 0xFBE0, Fallthrough);
    }

    case 0xFBE0: {
        fetch(m, 0xFBE0, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0xFBE2); read8(m, 0xFBE2);
        return leave(m, kf_SetSq2Freq_F879, Call); /* resumes at 0xFBE3 unless redirected */
    }

    case 0xFBE3: {
        fetch(m, 0xFBE3, 2);  m->y = nz(m, m->a);
        fetch(m, 0xFBE4, 2);  if (m->p & Zero) return branch(m, 0xFBE6, 0xFBE8);
        return leave(m, 0xFBE6, Fallthrough);
    }

    case 0xFBE6: {
        fetch(m, 0xFBE6, 2);  m->y = nz(m, 0x0F);
        return leave(m, 0xFBE8, Fallthrough);
    }

    case 0xFBE8: {
        fetch(m, 0xFBE8, 3);  write8(m, kf_sq2EnvStep_07DF, m->y);
        fetch(m, 0xFBEB, 2);  m->x = nz(m, 0x86);
        fetch(m, 0xFBED, 3);  m->a = nz(m, read8(m, kf_sq2NoteTimer_07C2));
        fetch(m, 0xFBF0, 2);  Byte rhs = 0x10; compare(m, m->a, rhs);
        fetch(m, 0xFBF2, 2);  if (m->a >= rhs) return branch(m, 0xFBF4, 0xFBF6);
        return leave(m, 0xFBF4, Fallthrough);
    }

    case 0xFBF4: {
        fetch(m, 0xFBF4, 2);  m->x = nz(m, 0x84);
        return leave(m, 0xFBF6, Fallthrough);
    }

    case 0xFBF6: {
        fetch(m, 0xFBF6, 2);  m->a = nz(m, read8(m, kf_musicPlaying_00F5));
        fetch(m, 0xFBF8, 2);  Byte rhs = 0x20; compare(m, m->a, rhs);
        fetch(m, 0xFBFA, 2);  if (m->a != rhs) return branch(m, 0xFBFC, 0xFBFE);
        return leave(m, 0xFBFC, Fallthrough);
    }

    case 0xFBFC: {
        fetch(m, 0xFBFC, 2);  m->x = nz(m, 0x87);
        return leave(m, 0xFBFE, Fallthrough);
    }

    case 0xFBFE: {
        fetch(m, 0xFBFE, 2);  m->y = nz(m, 0x7F);
        fetch(m, 0xFC00, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0xFC02); read8(m, 0xFC02);
        return leave(m, kf_Sq2SetRegs_F86C, Call); /* resumes at 0xFC03 unless redirected */
    }

    case 0xFC03: {
        fetch(m, 0xFC03, 3);  m->a = nz(m, read8(m, kf_sq2NoteLen_07C0));
        fetch(m, 0xFC06, 3);  write8(m, kf_sq2NoteTimer_07C2, m->a);
        return leave(m, kf_MusicSq2Envelope_FC09, Fallthrough);
    }

    case kf_MusicSq2Envelope_FC09: {
        // @FC09 Skip the second pulse envelope while an effect owns the channel. Otherwise test bits 0 and 1 of $F5.
        fetch(m, 0xFC09, 2);  m->a = nz(m, read8(m, kf_sq2SfxPlaying_00F2));
        fetch(m, 0xFC0B, 2);  if (!(m->p & Zero)) return branch(m, 0xFC0D, 0xFC21);
        return leave(m, 0xFC0D, Fallthrough);
    }

    case 0xFC0D: {
        fetch(m, 0xFC0D, 2);  m->a = nz(m, read8(m, kf_musicPlaying_00F5));
        fetch(m, 0xFC0F, 2);  m->a = nz(m, m->a & 0x03);
        fetch(m, 0xFC11, 2);  if (m->p & Zero) return branch(m, 0xFC13, 0xFC21);
        return leave(m, 0xFC13, Fallthrough);
    }

    case 0xFC13: {
        fetch(m, 0xFC13, 3);  m->y = nz(m, read8(m, kf_sq2EnvStep_07DF));
        fetch(m, 0xFC16, 2);  if (m->p & Zero) return branch(m, 0xFC18, 0xFC1B);
        return leave(m, 0xFC18, Fallthrough);
    }

    case 0xFC18: {
        fetch(m, 0xFC18, 3);  { Word at = kf_sq2EnvStep_07DF; Byte old = modify(m, at); write8(m, at, nz(m, old - 1)); }
        return leave(m, 0xFC1B, Fallthrough);
    }

    case 0xFC1B: {
        fetch(m, 0xFC1B, 3);  m->a = nz(m, read8(m, indexed(m, 0xFF7E, m->y, false)));
        fetch(m, 0xFC1E, 3);  write8(m, 0x4004, m->a);
        return leave(m, 0xFC21, Fallthrough);
    }

    case 0xFC21: {
        fetch(m, 0xFC21, 2);  m->y = nz(m, read8(m, kf_musicSq1Pos_00F4));
        fetch(m, 0xFC23, 2);  if (m->p & Zero) return branch(m, 0xFC25, 0xFC68);
        return leave(m, 0xFC25, Fallthrough);
    }

    case 0xFC25: {
        fetch(m, 0xFC25, 3);  { Word at = kf_sq1NoteTimer_07C6; Byte old = modify(m, at); write8(m, at, nz(m, old - 1)); }
        fetch(m, 0xFC28, 2);  if (!(m->p & Zero)) return branch(m, 0xFC2A, 0xFC54);
        return leave(m, 0xFC2A, Fallthrough);
    }

    case 0xFC2A: {
        fetch(m, 0xFC2A, 2);  m->y = nz(m, read8(m, kf_musicSq1Pos_00F4));
        fetch(m, 0xFC2C, 2);  { Word at = kf_musicSq1Pos_00F4; Byte old = modify(m, at); write8(m, at, nz(m, old + 1)); }
        fetch(m, 0xFC2E, 2);  m->a = nz(m, read8(m, indexed(m, pointer(m, kf_musicData_00F9), m->y, false)));
        fetch(m, 0xFC30, 2);  if (!(m->p & Zero)) return branch(m, 0xFC32, 0xFC36);
        return leave(m, 0xFC32, Fallthrough);
    }

    case 0xFC32: {
        fetch(m, 0xFC32, 2);  m->x = nz(m, 0x10);
        fetch(m, 0xFC34, 2);  if (!(m->p & Zero)) return branch(m, 0xFC36, 0xFC4C);
        return leave(m, 0xFC36, Fallthrough);
    }

    case 0xFC36: {
        fetch(m, 0xFC36, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0xFC38); read8(m, 0xFC38);
        return leave(m, kf_GetNoteLenPacked_FCD9, Call); /* resumes at 0xFC39 unless redirected */
    }

    case 0xFC39: {
        fetch(m, 0xFC39, 3);  write8(m, kf_sq1NoteTimer_07C6, m->a);
        fetch(m, 0xFC3C, 2);  m->a = nz(m, m->x);
        fetch(m, 0xFC3D, 2);  m->a = nz(m, m->a & 0x3E);
        fetch(m, 0xFC3F, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0xFC41); read8(m, 0xFC41);
        return leave(m, kf_SetSq1Freq_F858, Call); /* resumes at 0xFC42 unless redirected */
    }

    case 0xFC42: {
        fetch(m, 0xFC42, 2);  m->y = nz(m, m->a);
        fetch(m, 0xFC43, 2);  if (m->p & Zero) return branch(m, 0xFC45, 0xFC47);
        return leave(m, 0xFC45, Fallthrough);
    }

    case 0xFC45: {
        fetch(m, 0xFC45, 2);  m->y = nz(m, 0x3F);
        return leave(m, 0xFC47, Fallthrough);
    }

    case 0xFC47: {
        fetch(m, 0xFC47, 3);  write8(m, kf_sq1EnvStep_07C3, m->y);
        fetch(m, 0xFC4A, 2);  m->x = nz(m, 0x06);
        return leave(m, 0xFC4C, Fallthrough);
    }

    case 0xFC4C: {
        fetch(m, 0xFC4C, 2);  m->y = nz(m, 0x7F);
        fetch(m, 0xFC4E, 3);  write8(m, 0x4001, m->y);
        fetch(m, 0xFC51, 3);  write8(m, 0x4000, m->x);
        return leave(m, 0xFC54, Fallthrough);
    }

    case 0xFC54: {
        fetch(m, 0xFC54, 2);  m->a = nz(m, read8(m, kf_musicPlaying_00F5));
        fetch(m, 0xFC56, 2);  m->a = nz(m, m->a & 0x20);
        fetch(m, 0xFC58, 2);  if (m->p & Zero) return branch(m, 0xFC5A, 0xFC68);
        return leave(m, 0xFC5A, Fallthrough);
    }

    case 0xFC5A: {
        fetch(m, 0xFC5A, 3);  m->y = nz(m, read8(m, kf_sq1EnvStep_07C3));
        fetch(m, 0xFC5D, 2);  if (m->p & Zero) return branch(m, 0xFC5F, 0xFC62);
        return leave(m, 0xFC5F, Fallthrough);
    }

    case 0xFC5F: {
        fetch(m, 0xFC5F, 3);  { Word at = kf_sq1EnvStep_07C3; Byte old = modify(m, at); write8(m, at, nz(m, old - 1)); }
        return leave(m, 0xFC62, Fallthrough);
    }

    case 0xFC62: {
        fetch(m, 0xFC62, 3);  m->a = nz(m, read8(m, indexed(m, 0xFF8E, m->y, false)));
        fetch(m, 0xFC65, 3);  write8(m, 0x4000, m->a);
        return leave(m, 0xFC68, Fallthrough);
    }

    case 0xFC68: {
        fetch(m, 0xFC68, 2);  m->a = nz(m, read8(m, kf_musicTriPos_00F8));
        fetch(m, 0xFC6A, 2);  if (m->p & Zero) return branch(m, 0xFC6C, 0xFCA8);
        return leave(m, 0xFC6C, Fallthrough);
    }

    case 0xFC6C: {
        fetch(m, 0xFC6C, 3);  { Word at = kf_triNoteTimer_07CA; Byte old = modify(m, at); write8(m, at, nz(m, old - 1)); }
        fetch(m, 0xFC6F, 2);  if (!(m->p & Zero)) return branch(m, 0xFC71, 0xFCAB);
        return leave(m, 0xFC71, Fallthrough);
    }

    case 0xFC71: {
        fetch(m, 0xFC71, 2);  m->y = nz(m, read8(m, kf_musicTriPos_00F8));
        fetch(m, 0xFC73, 2);  { Word at = kf_musicTriPos_00F8; Byte old = modify(m, at); write8(m, at, nz(m, old + 1)); }
        fetch(m, 0xFC75, 2);  m->a = nz(m, read8(m, indexed(m, pointer(m, kf_musicData_00F9), m->y, false)));
        fetch(m, 0xFC77, 2);  if (m->p & Zero) return branch(m, 0xFC79, 0xFCA8);
        return leave(m, 0xFC79, Fallthrough);
    }

    case 0xFC79: {
        fetch(m, 0xFC79, 2);  if (!(m->p & Negative)) return branch(m, 0xFC7B, 0xFC97);
        return leave(m, 0xFC7B, Fallthrough);
    }

    case 0xFC7B: {
        fetch(m, 0xFC7B, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0xFC7D); read8(m, 0xFC7D);
        return leave(m, kf_GetNoteLen_FCDF, Call); /* resumes at 0xFC7E unless redirected */
    }

    case 0xFC7E: {
        fetch(m, 0xFC7E, 3);  write8(m, kf_triNoteLen_07C8, m->a);
        fetch(m, 0xFC81, 2);  m->p &= ~Carry;
        fetch(m, 0xFC82, 2);  m->a = add_carry(m, 0xFE);
        fetch(m, 0xFC84, 2);  m->a = shift_left(m, m->a, false);
        fetch(m, 0xFC85, 2);  m->a = shift_left(m, m->a, false);
        fetch(m, 0xFC86, 2);  Byte rhs = 0x38; compare(m, m->a, rhs);
        fetch(m, 0xFC88, 2);  if (m->a < rhs) return branch(m, 0xFC8A, 0xFC8C);
        return leave(m, 0xFC8A, Fallthrough);
    }

    case 0xFC8A: {
        fetch(m, 0xFC8A, 2);  m->a = nz(m, 0x7F);
        return leave(m, 0xFC8C, Fallthrough);
    }

    case 0xFC8C: {
        fetch(m, 0xFC8C, 3);  write8(m, 0x4008, m->a);
        fetch(m, 0xFC8F, 2);  m->y = nz(m, read8(m, kf_musicTriPos_00F8));
        fetch(m, 0xFC91, 2);  { Word at = kf_musicTriPos_00F8; Byte old = modify(m, at); write8(m, at, nz(m, old + 1)); }
        fetch(m, 0xFC93, 2);  m->a = nz(m, read8(m, indexed(m, pointer(m, kf_musicData_00F9), m->y, false)));
        fetch(m, 0xFC95, 2);  if (m->p & Zero) return branch(m, 0xFC97, 0xFCA8);
        return leave(m, 0xFC97, Fallthrough);
    }

    case 0xFC97: {
        fetch(m, 0xFC97, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0xFC99); read8(m, 0xFC99);
        return leave(m, kf_SetTriFreq_F87D, Call); /* resumes at 0xFC9A unless redirected */
    }

    case 0xFC9A: {
        fetch(m, 0xFC9A, 3);  m->a = nz(m, read8(m, kf_triNoteLen_07C8));
        fetch(m, 0xFC9D, 3);  write8(m, kf_triNoteTimer_07CA, m->a);
        fetch(m, 0xFCA0, 2);  m->a = nz(m, read8(m, kf_musicPlaying_00F5));
        fetch(m, 0xFCA2, 2);  Byte rhs = 0x20; compare(m, m->a, rhs);
        fetch(m, 0xFCA4, 2);  if (m->a != rhs) return branch(m, 0xFCA6, 0xFCAB);
        return leave(m, 0xFCA6, Fallthrough);
    }

    case 0xFCA6: {
        fetch(m, 0xFCA6, 2);  m->a = nz(m, 0xFF);
        return leave(m, 0xFCA8, Fallthrough);
    }

    case 0xFCA8: {
        fetch(m, 0xFCA8, 3);  write8(m, 0x4008, m->a);
        return leave(m, 0xFCAB, Fallthrough);
    }

    case 0xFCAB: {
        fetch(m, 0xFCAB, 2);  m->a = nz(m, read8(m, kf_musicPlaying_00F5));
        fetch(m, 0xFCAD, 2);  m->a = nz(m, m->a & 0x01);
        fetch(m, 0xFCAF, 2);  if (m->p & Zero) return branch(m, 0xFCB1, 0xFCD8);
        return leave(m, 0xFCB1, Fallthrough);
    }

    case 0xFCB1: {
        fetch(m, 0xFCB1, 3);  { Word at = kf_noiseNoteTimer_07DD; Byte old = modify(m, at); write8(m, at, nz(m, old - 1)); }
        fetch(m, 0xFCB4, 2);  if (!(m->p & Zero)) return branch(m, 0xFCB6, 0xFCD8);
        return leave(m, 0xFCB6, Fallthrough);
    }

    case 0xFCB6: {
        fetch(m, 0xFCB6, 3);  m->y = nz(m, read8(m, kf_musicNoisePos_07DC));
        fetch(m, 0xFCB9, 3);  { Word at = kf_musicNoisePos_07DC; Byte old = modify(m, at); write8(m, at, nz(m, old + 1)); }
        fetch(m, 0xFCBC, 2);  m->a = nz(m, read8(m, indexed(m, pointer(m, kf_musicData_00F9), m->y, false)));
        fetch(m, 0xFCBE, 2);  read8(m, 0x100 + m->sp); push_pc(m, 0xFCC0); read8(m, 0xFCC0);
        return leave(m, kf_GetNoteLenPacked_FCD9, Call); /* resumes at 0xFCC1 unless redirected */
    }

    case 0xFCC1: {
        fetch(m, 0xFCC1, 3);  write8(m, kf_noiseNoteTimer_07DD, m->a);
        fetch(m, 0xFCC4, 2);  m->a = nz(m, m->x);
        fetch(m, 0xFCC5, 2);  m->a = nz(m, m->a & 0x3E);
        fetch(m, 0xFCC7, 2);  if (m->p & Zero) return branch(m, 0xFCC9, 0xFCD8);
        return leave(m, 0xFCC9, Fallthrough);
    }

    case 0xFCC9: {
        fetch(m, 0xFCC9, 2);  m->a = nz(m, 0x14);
        fetch(m, 0xFCCB, 2);  m->x = nz(m, 0x03);
        fetch(m, 0xFCCD, 2);  m->y = nz(m, 0x18);
        fetch(m, 0xFCCF, 3);  write8(m, 0x400C, m->a);
        fetch(m, 0xFCD2, 3);  write8(m, 0x400E, m->x);
        fetch(m, 0xFCD5, 3);  write8(m, 0x400F, m->y);
        return leave(m, 0xFCD8, Fallthrough);
    }

    case 0xFCD8: {
        fetch(m, 0xFCD8, 2);  read8(m, 0x100 + m->sp); m->pc = pull_pc(m);
        read8(m, m->pc++); return SubReturn;
    }

    case kf_GetNoteLenPacked_FCD9: {
        // @FCD9 Keep the original byte in X and rotate bits 0, 7 and 6 into the low three bits of A, highest first.
        fetch(m, 0xFCD9, 2);  m->x = nz(m, m->a);
        fetch(m, 0xFCDA, 2);  m->a = shift_right(m, m->a, true);
        fetch(m, 0xFCDB, 2);  m->a = nz(m, m->x);
        fetch(m, 0xFCDC, 2);  m->a = shift_left(m, m->a, true);
        fetch(m, 0xFCDD, 2);  m->a = shift_left(m, m->a, true);
        fetch(m, 0xFCDE, 2);  m->a = shift_left(m, m->a, true);
        return leave(m, kf_GetNoteLen_FCDF, Fallthrough);
    }

    case kf_GetNoteLen_FCDF: {
        // @FCDF Discard incoming carry before adding the low three bits to the base index in $F7.
        fetch(m, 0xFCDF, 2);  m->a = nz(m, m->a & 0x07);
        fetch(m, 0xFCE1, 2);  m->p &= ~Carry;
        fetch(m, 0xFCE2, 2);  m->a = add_carry(m, read8(m, kf_noteLenOffset_00F7));
        fetch(m, 0xFCE4, 2);  m->y = nz(m, m->a);
        fetch(m, 0xFCE5, 3);  m->a = nz(m, read8(m, indexed(m, 0xFF58, m->y, false)));
        return leave(m, kf_GetNoteLenRts_FCE8, Fallthrough);
    }

    case kf_GetNoteLenRts_FCE8: {
        // @FCE8 Leave the selected tick count in A and the table index in Y for either lookup path.
        fetch(m, 0xFCE8, 2);  read8(m, 0x100 + m->sp); m->pc = pull_pc(m);
        read8(m, m->pc++); return SubReturn;
    }

    default: return Unmapped;
    }
}
