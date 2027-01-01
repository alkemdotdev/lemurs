// State-only host for the seven Lemurs NROM-256 workloads.
#include "worker.h"
#include <string.h>
#include "fceu.h"

static uint32_t pads;

static bool environment(unsigned command, void *data) {
    return command == RETRO_ENVIRONMENT_SET_PIXEL_FORMAT &&
           *(const enum retro_pixel_format *)data == RETRO_PIXEL_FORMAT_XRGB8888;
}

bool bench_boot(const uint8_t *image, size_t size, enum output mode) {
    static const uint8_t header[16] = {'N', 'E', 'S', 0x1a, 2, 1, 1};
    if (mode != STATE || size != 40976 || memcmp(image, header, 16)) return false;
    struct retro_game_info game = {"benchmark.nes", image, size, NULL};
    retro_set_environment(environment);
    retro_init();
    if (!retro_load_game(&game) || retro_get_region() != RETRO_REGION_NTSC) return false;
    FCEUI_SetInput(0, SI_GAMEPAD, &pads, 0);
    FCEUI_SetInput(1, SI_GAMEPAD, &pads, 0);
    FCEUI_Sound(0);
    return FSettings.SndRate == 0;
}

bool bench_step(uint8_t pad, uint8_t ram[6], struct picture *video) {
    uint8_t *pixels;
    int32_t *samples, count;
    pads = pad;
    FCEUI_Emulate(&pixels, &samples, &count, 1);
#ifndef STOCK_CONTROL
    extern int LemursStateOnly;
    if (!LemursStateOnly) return false;
#endif
    if (pixels || count || FSettings.SndRate) return false;
    memcpy(ram, RAM, 6);
    *video = (struct picture){0};
    return true;
}
