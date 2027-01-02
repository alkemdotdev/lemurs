#ifndef KUNGFU_GAME_H
#define KUNGFU_GAME_H

#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

/* The only shared data between branches. Use the pinned NTSC US image. */
typedef struct {
  uint8_t program[32768];
} KfImage;

/* This state owns every mutable byte. Copy it to fork a movie at a row
   boundary. The first call consumes P1 row 1 after two neutral pictures. */
typedef struct {
  uint8_t ram[2048];
  uint32_t row;
  uint16_t pc;
  uint8_t sp, a, x, y, p;
} KfState;

/* Load and step return 0 on success. Discard a failed step. */
int kf_load(KfImage *image, const char *rom_path);
void kf_reset(KfState *state);
int kf_step(const KfImage *image, KfState *state, uint8_t pad);

#ifdef __cplusplus
}
#endif
#endif
