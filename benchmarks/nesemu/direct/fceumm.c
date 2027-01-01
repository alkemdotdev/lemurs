// Link the same unmodified FCEUmm objects as the libretro core. Its
// frontend always calls retro_run_blit, even when told not to draw.
#include "worker.h"
#include <string.h>
#include "fceu.h"
#include "palette.h"
#include "video.h"

static uint32_t pads;
static enum output output;
static uint32_t colors[512], rgb[256 * 240];
static uint8_t raw[256 * 240];

static bool environment(unsigned command, void *data) {
    return command == RETRO_ENVIRONMENT_SET_PIXEL_FORMAT &&
           *(const enum retro_pixel_format *)data == RETRO_PIXEL_FORMAT_XRGB8888;
}

bool bench_boot(const uint8_t *image, size_t size, enum output mode) {
    if (mode != RAW && mode != RGB) return false;
    struct retro_game_info game = {"benchmark.nes", image, size, NULL};
    retro_set_environment(environment);
    retro_init();
    if (!retro_load_game(&game) || retro_get_region() != RETRO_REGION_NTSC) return false;

    FCEUI_SetInput(0, SI_GAMEPAD, &pads, 0);
    FCEUI_SetInput(1, SI_GAMEPAD, &pads, 0);
    FCEUI_Sound(0); // Disables sample generation. The frame sequencer still runs.
    if (FSettings.SndRate || !palo) return false;
    if (mode == RGB) {
        for (unsigned i = 0; i < 512; ++i)
            colors[i] = (uint32_t)palo[i].r << 16 | (uint32_t)palo[i].g << 8 | palo[i].b;
    }
    output = mode;
    return true;
}

bool bench_step(uint8_t pad, uint8_t ram[6], struct picture *video) {
    uint8_t *pixels;
    int32_t *samples, count;
    pads = pad;
    FCEUI_Emulate(&pixels, &samples, &count, 0);
    if (!pixels || count || FSettings.SndRate) return false;
    memcpy(ram, RAM, 6);
    // FCEUmm stores the six-bit NES code in the low bits of XBuf, with
    // a palette bank flag above it and one emphasis value per scanline.
    if (output == RAW) {
        for (size_t i = 0; i < sizeof raw; ++i)
            raw[i] = pixels[i] & 63u;
        *video = (struct picture){raw, sizeof raw};
    } else {
        for (size_t row = 0; row < 256 * 240; row += 256) {
            const uint32_t *palette = colors + 64 * (XDBuf[row] & 7u);
            for (unsigned x = 0; x < 256; ++x)
                rgb[row+x] = palette[pixels[row+x] & 63u];
        }
        *video = (struct picture){(const uint8_t *)rgb, sizeof rgb};
    }
    return true;
}
