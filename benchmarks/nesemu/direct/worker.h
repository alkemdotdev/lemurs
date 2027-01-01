// One process per trial. The cartridge remains valid until process exit.
#pragma once
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>
#ifdef __cplusplus
extern "C" {
#endif

enum output { RAW, RGB, STATE };
struct picture {
    const uint8_t *data; // 256 x 240 tightly packed bytes (RAW), XRGB8888 (RGB) or NULL (STATE)
    size_t bytes;        // 61440, 245760, or 0
};
bool bench_boot(const uint8_t *image, size_t size, enum output mode);
// Keep video alive until the next call. Supply RAM bytes $00-$05 after this frame.
// The A button uses bit 0 of pad. The second controller stays neutral.
bool bench_step(uint8_t pad, uint8_t ram[6], struct picture *video);

#ifdef __cplusplus
}
#endif
