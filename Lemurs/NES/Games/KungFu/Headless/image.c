#include "game.h"
#include <stdio.h>
#include <string.h>
#ifdef __APPLE__
#include <CommonCrypto/CommonDigest.h>
#else
#include <openssl/sha.h>
#endif

/* Match cartridge.json before any game data reaches a branch. */
int kf_load(KfImage *image, const char *rom_path) {
  static const char expected[] =
      "ba57badd19db565481c5d9d7f86bfa0a919725a9661144d69925f501c9a0f4a1";
  uint8_t file[40976], digest[32];
  char hex[65];
  FILE *f = fopen(rom_path, "rb");
  if (!f)
    return 1;
  int ok = fread(file, 1, sizeof file, f) == sizeof file && getc(f) == EOF &&
           !ferror(f);
  fclose(f);
  if (!ok)
    return 1;
#ifdef __APPLE__
  if (!CC_SHA256(file, sizeof file, digest))
    return 1;
#else
  if (!SHA256(file, sizeof file, digest))
    return 1;
#endif
  for (unsigned i = 0; i < 32; ++i) {
    snprintf(hex + 2 * i, 3, "%02x", digest[i]);
  }
  if (strcmp(hex, expected))
    return 1;
  memcpy(image->program, file + 16, sizeof image->program);
  return 0;
}
