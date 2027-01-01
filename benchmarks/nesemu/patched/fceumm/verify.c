// Outside the timer, compare state after every frame with the stock skip path.
#define _DEFAULT_SOURCE
#include "worker.h"
#include "fceu.h"
#include "ppu.h"
#include "video.h"
#include "x6502.h"
#include <stdio.h>
#include <string.h>
#include <sys/mman.h>

extern uint8_t SPRAM[256], PALRAM[32], XOffset, PPUGenLatch, VRAMBuffer;
extern uint32_t TempAddr, RefreshAddr;

enum { BYTES = 256 * 264 };

int main(int argc, char **argv) {
    static uint8_t rom[40976];
    FILE *f = argc == 2 ? fopen(argv[1], "rb") : NULL;
    if (!f || fread(rom, 1, sizeof rom, f) != sizeof rom || getc(f) != EOF || ferror(f))
        return 1;
    fclose(f);
    if (!bench_boot(rom, sizeof rom, STATE)) return 2;

#ifdef STOCK_CONTROL
    // Values the stock output planes cannot retain once a picture is drawn.
    memset(XBuf, 0xff, BYTES);
    memset(XDBuf, 0xff, BYTES);
#else
    // The real PPU must not store a single pixel, even on a blank frame.
    XBuf = mmap(NULL, BYTES, PROT_READ, MAP_PRIVATE | MAP_ANON, -1, 0);
    XDBuf = mmap(NULL, BYTES, PROT_READ, MAP_PRIVATE | MAP_ANON, -1, 0);
    if (XBuf == MAP_FAILED || XDBuf == MAP_FAILED) return 3;
#endif

    for (unsigned i = 0; i < 629; ++i) {
        uint8_t ram[6];
        struct picture image;
        if (!bench_step(1, ram, &image)) return 4;
#ifdef STOCK_CONTROL
        if (i == 28 && (memchr(XBuf, 0xff, 256 * 240) || memchr(XDBuf, 0xff, 256 * 240)))
            return 5;
#endif
        // Separate processes on the same host. No trace is written to disk.
#define EMIT(x) if (fwrite(&(x), sizeof(x), 1, stdout) != 1) return 6
        EMIT(timestampbase);
        EMIT(X);
        EMIT(RAM);
        EMIT(PPU);
        EMIT(NTARAM);
        EMIT(SPRAM);
        EMIT(PALRAM);
        EMIT(TempAddr);
        EMIT(RefreshAddr);
        EMIT(XOffset);
        EMIT(PPUGenLatch);
        EMIT(VRAMBuffer);
    }
    return fflush(stdout) != 0;
}
