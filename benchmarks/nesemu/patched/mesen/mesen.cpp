// Host one Mesen instance per process. The libretro wrapper owns the console.
#include "libretro.cpp"
#include "../Core/CPU.h"
#include "../Core/PPU.h"
#include "worker.h"

#ifndef LEMURS_STOCK
extern bool lemursDraw, lemursDecode, lemursMix;
extern uint64_t lemursMixCalls;
#endif

namespace {
retro_game_info_ext content = {};
output mode;
uint8_t buttons, codes[256 * 240];
const uint8_t *memory;
const uint8_t *rgb;
unsigned pictures;
size_t samples;

bool environment(unsigned cmd, void *data) {
    switch (cmd) {
    case RETRO_ENVIRONMENT_GET_SYSTEM_DIRECTORY:
    case RETRO_ENVIRONMENT_GET_SAVE_DIRECTORY:
        *static_cast<const char **>(data) = ".";
        return true;
    case RETRO_ENVIRONMENT_GET_GAME_INFO_EXT:
        *static_cast<const retro_game_info_ext **>(data) = &content;
        return true;
    case RETRO_ENVIRONMENT_SET_PIXEL_FORMAT:
        return *static_cast<retro_pixel_format *>(data) == RETRO_PIXEL_FORMAT_XRGB8888;
    case RETRO_ENVIRONMENT_GET_INPUT_BITMASKS:
        return true;
    case RETRO_ENVIRONMENT_GET_VARIABLE_UPDATE:
        *static_cast<bool *>(data) = false;
        return true;
    case RETRO_ENVIRONMENT_GET_VARIABLE: {
        auto *v = static_cast<retro_variable *>(data);
        if (strncmp(v->key, "mesen_overscan_", 15) != 0) return false;
        v->value = "0px";
        return true;
    }
    }
    return false;
}

int16_t controls(unsigned port, unsigned device, unsigned, unsigned id) {
    if (port || device != RETRO_DEVICE_JOYPAD || !(buttons & 1)) return 0;
    return id == RETRO_DEVICE_ID_JOYPAD_MASK ?
        (1 << RETRO_DEVICE_ID_JOYPAD_A) : id == RETRO_DEVICE_ID_JOYPAD_A;
}

void picture_ready(const void *data, unsigned w, unsigned h, size_t pitch) {
    ++pictures;
    if (w == 256 && h == 240 && pitch == 1024)
        rgb = static_cast<const uint8_t *>(data);
}
} // namespace

extern "C" bool bench_boot(const uint8_t *image, size_t size, output requested) {
    mode = requested;
#ifndef LEMURS_STOCK
    lemursMix = false;
    lemursDraw = mode != STATE;
    lemursDecode = mode == RGB;
#endif
    retro_set_environment(environment);
    retro_init();
    retro_set_input_poll([]() {});
    retro_set_input_state(controls);
    retro_set_video_refresh(picture_ready);
    retro_set_audio_sample_batch([](const int16_t *, size_t n) { samples += n; return n; });
    content.data = image;
    content.size = size;
    content.full_path = "scene.nes";
    retro_game_info game = {};
    game.path = content.full_path;
    if (!retro_load_game(&game) || retro_get_region() != RETRO_REGION_NTSC) return false;
    memory = static_cast<const uint8_t *>(retro_get_memory_data(RETRO_MEMORY_SYSTEM_RAM));
    return memory && retro_get_memory_size(RETRO_MEMORY_SYSTEM_RAM) == 2048;
}

extern "C" bool bench_step(uint8_t input, uint8_t ram[6], picture *video) {
    buttons = input;
    rgb = nullptr;
    pictures = 0;
    retro_run();
    memcpy(ram, memory, 6);
#ifndef LEMURS_STOCK
    if (lemursMixCalls || samples || pictures != (mode == RGB ? 1u : 0u)) return false;
#endif
    if (mode == RAW) {
        const uint16_t *pixels = _console->GetPpu()->GetScreenBuffer(false);
        for (size_t i = 0; i < sizeof(codes); i++) codes[i] = pixels[i] & 63;
        *video = {codes, sizeof(codes)};
    } else if (mode == RGB) {
        if (!rgb) return false;
        *video = {rgb, sizeof(codes) * 4};
    } else {
        *video = {nullptr, 0};
    }
    return true;
}
