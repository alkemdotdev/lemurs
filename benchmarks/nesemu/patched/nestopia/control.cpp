// Untimed build check. Exercise the exact adapter and inspect its machine.
#include "state.cpp"
#include <algorithm>
#include <fstream>
#include <iostream>

int main(int argc, char **argv) {
    const bool stock = argc == 3 && std::string(argv[2]) == "stock";
    if (!stock && argc != 2) return 1;
    uint8_t image[40976], ram[6];
    std::ifstream rom(argv[1], std::ios::binary);
    if (!rom.read(reinterpret_cast<char*>(image), sizeof(image)) ||
        !bench_boot(image, sizeof(image), STATE)) return 1;
    Nes::Core::Machine& machine = nes;
    Nes::Api::Machine api(nes);
    const size_t area = 256 * 240;
    const Nes::Core::Video::Screen::Pixel marker = 0x7fff;
    unsigned warmup = 0;
    for (unsigned frame = 1; !warmup || frame <= warmup + 600; frame++) {
        if (!warmup && frame > 64) return 1;
        auto pixels = machine.ppu.GetOutputPixels();
        std::fill_n(pixels, area, marker);
        picture out = {};
        if (!bench_step(1, ram, &out) || out.bytes || out.data) return 1;
        if (!warmup && ram[0] == 24 && !ram[1]) warmup = frame;
        const size_t untouched = std::count(pixels, pixels + area, marker);
        if ((!stock && untouched != area) || (stock && warmup && untouched != 0)) {
            std::cerr << "Unexpected framebuffer writes at frame " << frame << '\n';
            return 1;
        }
        // Include the monotonic CPU clock as well as all serialized state.
        std::cout << frame << ' ' << machine.cpu.GetMonotonicCycles() << '\n';
        std::ostringstream saved;
        if (NES_FAILED(api.SaveState(saved, Nes::Api::Machine::NO_COMPRESSION)))
            return 1;
        std::cout << saved.str();
    }
    return std::cout.good() ? 0 : 1;
}
