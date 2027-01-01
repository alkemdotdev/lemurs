// One native core per process. Link the same objects as the pinned libretro build.
#define _POSIX_C_SOURCE 200809L
#include "worker.h"
#include <inttypes.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>

enum { AREA = 256 * 240, ROM_SIZE = 40976, WARM = 24 };

static int reject(const char *reason) {
    fprintf(stderr, "%s: %s\n", ENGINE, reason);
    return 1;
}

static bool supports(const char *mode) {
    const char *p = MODES;
    while (*p) {
        size_t len = strcspn(p, " ");
        if (strlen(mode) == len && !strncmp(p, mode, len)) return true;
        p += len + (p[len] != '\0');
    }
    return false;
}

static bool matches(const uint8_t *ram, unsigned n) {
    const uint32_t check = n * (n + 1u) / 2u + 17u * n;
    const uint8_t want[] = {(uint8_t)n, (uint8_t)(n >> 8), 'L', 'M', 1, (uint8_t)check};
    return memcmp(ram, want, sizeof want) == 0;
}

static uint64_t nanos(void) {
    struct timespec t;
    if (clock_gettime(CLOCK_MONOTONIC, &t)) exit(reject("no monotonic clock"));
    return (uint64_t)t.tv_sec * 1000000000u + (uint64_t)t.tv_nsec;
}

static bool active(struct picture p, size_t stride) {
    for (size_t i = stride; i < p.bytes; i += stride)
        if (memcmp(p.data, p.data+i, stride)) return true;
    return false;
}

int main(int argc, char **argv) {
    if (argc == 2 && !strcmp(argv[1], "--describe")) {
        printf("{\"name\":\"%s\",\"modes\":[", ENGINE);
        const char *names[] = {"raw", "rgb", "state"};
        const char *sep = "";
        for (int i=0; i<3; i++) {
            if (!supports(names[i])) continue;
            printf("%s\"%s\"", sep, names[i]);
            sep = ",";
        }
#ifdef LIBRARY_HASH
        puts("],\"libretro_sha256\":\"" LIBRARY_HASH "\"}");
#else
        puts("]}");
#endif
        return 0;
    }
    if (argc < 3 || argc > 4) return reject("expected ROM FRAMES [--rgb|--state|LEAN_PIXELS]");
    const char *arg = argc == 4 ? argv[3] : "";
    const bool compare = arg[0] && arg[0] != '-';
    const char *mode = compare || !arg[0] ? "raw" : !strncmp(arg, "--", 2) ? arg + 2 : "";
    if (!supports(mode)) return reject("unsupported output");
    enum output out = !strcmp(mode,"raw") ? RAW : !strcmp(mode,"rgb") ? RGB : STATE;
    const size_t stride = out == STATE ? 0 : out == RGB ? 4 : 1;
    const char *format = out == STATE ? "State" : out == RGB ? "XRGB8888" : "PPU";
    char *end = NULL;
    unsigned long frames = strtoul(argv[2], &end, 10);
    if (*end || frames < 1 || frames > 65511 || (compare && frames > 600))
        return reject("invalid frame count");
    static uint8_t rom[ROM_SIZE], expected[AREA];
    FILE *input = fopen(argv[1], "rb");
    if (!input || fread(rom, 1, ROM_SIZE, input) != ROM_SIZE || getc(input) != EOF ||
        ferror(input) || memcmp(rom, "NES\x1a\x02\x01\x01", 7))
        return reject("expected NTSC NROM-256 cartridge");
    fclose(input);
    FILE *ref = compare ? fopen(arg, "rb") : NULL;
    if (compare && !ref) return reject("missing comparison file");
    if (!bench_boot(rom, ROM_SIZE, out)) return reject("core initialization failed");

    uint8_t ram[6] = {0};
    struct picture video = {0};
    unsigned warm = 0;
    do {
        if (++warm > 64 || !bench_step(1, ram, &video))
            return reject("could not synchronize on interrupt 24");
    } while (!matches(ram, WARM));
    if (warm < WARM) return reject("early synchronization");
    uint64_t start = nanos();
    for (unsigned i = 1; i <= frames; ++i) {
        if (!bench_step(1, ram, &video) || !matches(ram, i + WARM)) {
            fprintf(stderr, "%s: invalid update at interrupt %u\n", ENGINE, i+WARM);
            return 1;
        }
        if (video.bytes != stride * AREA || (video.data == NULL) != (out == STATE))
            return reject("unexpected video output");
        if (ref) {
            if (fread(expected, 1, AREA, ref) != AREA) return reject("short comparison file");
            for (unsigned j=0; j<AREA; j++) {
                if (video.data[j] != expected[j]) {
                    fprintf(stderr, "%s: frame %u, pixel (%u,%u): Lean %u, core %u\n",
                        ENGINE, i, j%256, j/256, expected[j], video.data[j]);
                    return 1;
                }
            }
        }
    }
    uint64_t elapsed = nanos() - start;
    if (stride && !active(video, stride)) return reject("blank picture");
    if (ref) {
        if (getc(ref) != EOF || ferror(ref)) return reject("invalid comparison length");
        fclose(ref);
        printf("matched %lu frames\n",frames);
        return 0;
    }
    printf("{\"name\":\"%s\",\"elapsed_ns\":%" PRIu64 ",\"warmup\":%u,"
           "\"width\":%d,\"height\":%d,\"video_format\":\"%s\","
           "\"audio_frames\":0,\"audio_rate_hz\":0,\"audio_peak\":0}\n",
           ENGINE, elapsed, warm, stride?256:0, stride?240:0, format);
    return 0;
}
