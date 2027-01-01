// Run outside the timer. Emit matching observations from both fresh processes.
#include "mesen.cpp"
#include <cstdio>

namespace {
constexpr size_t area = 256 * 240;
constexpr uint16_t marker = 0xabcd;

bool check_frame(picture video) {
    State cpu = {};
    PPUDebugState ppu = {};
    _console->GetCpu()->GetState(cpu);
    _console->GetPpu()->GetState(ppu);
    const uint64_t observation[] = {
        cpu.CycleCount, cpu.PC, cpu.SP, cpu.A, cpu.X, cpu.Y, cpu.PS, cpu.IRQFlag,
        cpu.NMIFlag, ppu.FrameCount, ppu.Cycle, static_cast<uint64_t>(ppu.Scanline),
        ppu.BusAddress, ppu.MemoryReadBuffer, ppu.StatusFlags.Sprite0Hit,
        ppu.StatusFlags.SpriteOverflow, ppu.StatusFlags.VerticalBlank
    };
    if (fwrite(observation, sizeof(observation), 1, stdout) != 1 ||
        fwrite(memory, 2048, 1, stdout) != 1) return false;
    if (video.bytes && fwrite(video.data, video.bytes, 1, stdout) != 1) return false;
#ifdef LEMURS_STOCK
    // The unmodified core still renders and mixes with no video consumer.
    if (!samples || !rgb || pictures != 1) return false;
#else
    if (mode == STATE) {
        for (bool previous : {false, true}) {
            auto *plane = _console->GetPpu()->GetScreenBuffer(previous);
            if (!std::all_of(plane, plane + area, [](uint16_t p) { return p == marker; }))
                return false;
        }
    }
#endif
    return true;
}
} // namespace

int main(int argc, char **argv) {
    if (argc != 3) return 1;
    const auto requested = !strcmp(argv[2], "state") ? STATE :
                           !strcmp(argv[2], "rgb") ? RGB : RAW;
    uint8_t image[40976];
    FILE *file = fopen(argv[1], "rb");
    if (!file || fread(image, 1, sizeof(image), file) != sizeof(image) || getc(file) != EOF)
        return 2;
    fclose(file);
    if (!bench_boot(image, sizeof(image), requested)) return 3;
#ifndef LEMURS_STOCK
    if (mode == STATE)
        for (bool previous : {false, true})
            std::fill_n(_console->GetPpu()->GetScreenBuffer(previous), area, marker);
#endif
    uint8_t ram[6];
    picture video = {};
    unsigned warm = 0;
    do {
        if (++warm > 64 || !bench_step(1, ram, &video)) return 4;
    } while (ram[0] != 24 || ram[1] || ram[2] != 'L' || ram[3] != 'M');
    samples = 0;
    auto decoder = _console->GetVideoDecoder();
    const uint32_t start = decoder->GetFrameCount();
    for (unsigned i = 1; i <= 60; i++) {
        if (!bench_step(1, ram, &video) || !check_frame(video)) {
            fprintf(stderr, "%s: invalid output on frame %u\n", argv[2], i);
            return 5;
        }
    }
#ifdef LEMURS_STOCK
    if (samples < 47000 || samples > 49000) return 6;
    const bool decode = true;
#else
    const bool decode = mode == RGB;
#endif
    if (decoder->GetFrameCount() - start != (decode ? 60u : 0u)) return 7;
    return fflush(stdout);
}
