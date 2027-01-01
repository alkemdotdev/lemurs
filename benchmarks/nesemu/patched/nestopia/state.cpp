// One NROM benchmark per process. Both outputs stay disconnected.
#include "worker.h"
#include <sstream>
#include "core/api/NstApiEmulator.hpp"
#include "core/api/NstApiInput.hpp"
#include "core/api/NstApiMachine.hpp"
#include "core/api/NstApiVideo.hpp"
#include "core/NstMachine.hpp"

namespace {
Nes::Api::Emulator nes;
Nes::Api::Input::Controllers input;
}

extern "C" bool bench_boot(const uint8_t *image, size_t size, enum output mode) {
    using namespace Nes::Api;
    if (mode != STATE) return false;
    std::istringstream rom(std::string(reinterpret_cast<const char*>(image), size),
                           std::ios::in | std::ios::binary);
    Machine machine(nes);
    return machine.Load(rom, Machine::FAVORED_NES_NTSC) == Nes::RESULT_OK &&
           !NES_FAILED(machine.SetMode(Machine::NTSC)) &&
           !NES_FAILED(machine.SetRamPowerState(0)) &&
           !NES_FAILED(Input(nes).ConnectController(0, Input::PAD1)) &&
           !NES_FAILED(Video(nes).EnableUnlimSprites(false)) &&
           !NES_FAILED(machine.Power(true)) && machine.GetMode() == Machine::NTSC;
}

extern "C" bool bench_step(uint8_t pad, uint8_t ram[6], struct picture *video) {
    input.pad[0].buttons = pad;
    // The null sound target selects SyncOff. The PPU patch suppresses
    // framebuffer stores even on forced-blank lines.
    if (NES_FAILED(nes.Execute(NULL, NULL, &input))) return false;
    Nes::Core::Machine& machine = nes;
    for (size_t i = 0; i < 6; i++) ram[i] = machine.cpu.GetRam()[i];
    *video = {};
    return true;
}
