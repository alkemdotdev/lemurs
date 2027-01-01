// Host for the pinned Nestopia core. One fresh core per process.
#include "worker.h"
#include <sstream>
#include <string>
#include "core/api/NstApiEmulator.hpp"
#include "core/api/NstApiMachine.hpp"
#include "core/api/NstApiVideo.hpp"
#include "core/api/NstApiInput.hpp"
#include "core/NstMachine.hpp"
#include "../libretro/palettes.hpp"

namespace {
Nes::Api::Emulator nes;
Nes::Api::Input::Controllers input;
uint8_t codes[256 * 240];
uint32_t rgb[256 * 240];
Nes::Api::Video::Output dst(rgb, 256 * sizeof(uint32_t));
bool convert;
}

extern "C" bool bench_boot(const uint8_t *image, size_t size, enum output mode) {
    using namespace Nes::Api;
    if (mode != RAW && mode != RGB)
        return false; // An absent video target still draws PPU pixels.
    convert = mode == RGB;
    std::istringstream rom(std::string(reinterpret_cast<const char*>(image), size),
                           std::ios::in | std::ios::binary);
    Machine machine(nes);
    if (machine.Load(rom, Machine::FAVORED_NES_NTSC) != Nes::RESULT_OK ||
        NES_FAILED(machine.SetMode(Machine::NTSC)) ||
        NES_FAILED(machine.SetRamPowerState(0)) ||
        NES_FAILED(Input(nes).ConnectController(0, Input::PAD1)))
        return false;
    // Match the default palette of this release's libretro frontend.
    Video video(nes);
    if (NES_FAILED(video.GetPalette().SetMode(Video::Palette::MODE_CUSTOM)) ||
        NES_FAILED(video.GetPalette().SetCustom(royaltea_palette)))
        return false;
    Video::RenderState state;
    state.width = 256;
    state.height = 240;
    state.filter = Video::RenderState::FILTER_NONE;
    state.bits.count = 32;
    state.bits.mask.r = 0xff0000;
    state.bits.mask.g = 0x00ff00;
    state.bits.mask.b = 0x0000ff;
    return !NES_FAILED(video.SetRenderState(state)) &&
           !NES_FAILED(video.EnableUnlimSprites(false)) &&
           !NES_FAILED(machine.Power(true)) && machine.GetMode() == Machine::NTSC;
}

extern "C" bool bench_step(uint8_t pad, uint8_t ram[6], struct picture *video) {
    input.pad[0].buttons = pad;
    // Null audio selects Apu::SyncOff. Null video skips renderer.Blit().
    if (NES_FAILED(nes.Execute(convert ? &dst : NULL, NULL, &input)))
        return false;
    Nes::Core::Machine& machine = nes;
    for (size_t i = 0; i < 6; i++)
        ram[i] = machine.cpu.GetRam()[i];
    if (convert) {
        video->data = reinterpret_cast<const uint8_t*>(rgb);
        video->bytes = sizeof(rgb);
    } else {
        const Nes::Core::Video::Screen::Pixel* pixels = machine.ppu.GetOutputPixels();
        // The seven synthetic cartridges leave all color-emphasis bits off.
        for (size_t i = 0; i < sizeof(codes); i++)
            codes[i] = static_cast<uint8_t>(pixels[i] & 63);
        video->data = codes;
        video->bytes = sizeof(codes);
    }
    return true;
}
