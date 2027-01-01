/* Direct host for the pinned QuickNES core. Each trial owns one process.
 * Use the same 8-sprite limit, full raster, NTSC region and hard-disable
 * audio buffer as the libretro build. The benchmark uses no emphasis. */
#include "worker.h"
#include "Nes_Emu.h"
#include <string.h>

static nes_emu_t core;
static uint8_t buffer[(256 + 16) * (240 + 2)];
static uint8_t colors[256 * 240];

bool bench_boot(const uint8_t *image, size_t size, enum output mode) {
    if (mode != RAW)
        return false;
    nes_emu_init(&core);
    nes_emu_set_sprite_mode(&core, nes_emu_sprites_visible);
    nes_emu_set_palette_range(&core, 0, 256);
    nes_emu_set_pixels(&core, buffer, 256 + 16);
    nes_emu_set_region(&core, -1, nes_region_ntsc);
    return !nes_emu_set_sample_rate(&core, 48000, &core.silent_buffer.base)
        && !nes_emu_load_ines(&core, image, size, 1);
}

bool bench_step(uint8_t pad, uint8_t ram[6], struct picture *video) {
    nes_emu_emulate_frame(&core, pad, 0);
    const nes_emu_frame_t *frame = &core.frame;
    if (!frame->pixels || frame->pitch != 272 || frame->sample_count ||
        core.sound_buf != &core.silent_buffer.base)
        return false;

    /* Frame bytes index a dynamic palette. Resolve this frame's entries
     * to NES color codes inside the timer without converting to RGB. */
    for (unsigned y = 0; y < 240; ++y) {
        const uint8_t *row = frame->pixels + y * frame->pitch;
        for (unsigned x = 0; x < 256; ++x) {
            int code = frame->palette[row[x]];
            if ((unsigned)code >= 64)
                return false;
            colors[y * 256 + x] = (uint8_t)code;
        }
    }
    video->data = colors;
    video->bytes = sizeof colors;
    memcpy(ram, nes_emu_low_mem(&core), 6);
    return true;
}
