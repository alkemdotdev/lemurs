/* Compare each high-level replacement with the original translated blocks.
   No cartridge or external emulator required. */
#include "game.c"
#include <assert.h>
#include <stdio.h>
#include <stdlib.h>

typedef struct {
  Data data;
  Byte pad, bit;
} Ports;

static Byte input(void *ptr, Word a) {
  Ports *p = ptr;
  if (a == 0x4016 || a == 0x4017) {
    assert(p->bit < 8);
    Byte value = a == 0x4016 ? p->pad : 0;
    return 0x40 | ((value >> p->bit++) & 1);
  }
  return read_data(&p->data, a);
}

static void output(void *ptr, Word a, Byte v) {
  Ports *p = ptr;
  if (a == 0x4016)
    p->bit = 0;
  write_data(&p->data, a, v);
}

static void check(Word begin, Word end, unsigned trials) {
  static const KfImage blank = {0};
  Byte ram[2048], copy[2048];
  for (unsigned trial = 0; trial < trials; trial++) {
    for (unsigned i = 0; i < 2048; ++i)
      ram[i] = (Byte)(i + trial);
    ram[0x14] = trial >> 8;
    ram[0x537] = trial % 5 == 0;
    ram[0x366] = trial % 13 == 0;
    ram[0x367] = trial % 11 == 0;
    ram[0] = 0;
    ram[1] = 3;
    memcpy(copy, ram, 2048);
    Ports ports = {{&blank, ram, begin}, trial, 0};
    Data data = {&blank, copy, begin};
    Cpu old = {
        begin,  0xfc,  0xf8,   trial, trial >> 8, 0x24 | (trial >> 8 & 1),
        &ports, input, output, NULL};
    // Fills enter with a fixed outer counter. Exercise all 256 inner offsets.
    if (begin == 0x8f7f || begin == 0x8db1)
      old.x = begin == 0x8f7f ? 4 : 2;
    old.y = trial;
    Cpu now = old;
    now.bus = &data;
    now.read = read_data;
    now.write = write_data;
    unsigned budget = 30000;
    while (old.pc != end) {
      ports.data.pc = old.pc;
      if (!--budget || kungfu_block(&old) == Unmapped) {
        fprintf(stderr, "trial %u from $%04X stopped at $%04X\n", trial, begin,
                old.pc);
        exit(1);
      }
    }
    // The last tile in A is discarded by PLA at $DB21. Compare after
    // that overwrite, including the stack and restored palette flags.
    unsigned calls = begin == 0xdb16 ? 3 : 1;
    while (now.pc != end && calls--) {
      if (advance(&now, &data, ports.pad))
        break;
    }
    if (now.pc != end || now.sp != old.sp || now.a != old.a || now.x != old.x ||
        now.y != old.y || now.p != old.p || memcmp(ram, copy, 2048)) {
      fprintf(stderr,
              "replacement $%04X on trial %u: expected $%04X, got $%04X\n",
              begin, trial, end, now.pc);
      for (int i = 0; i < 2048; ++i)
        if (ram[i] != copy[i]) {
          fprintf(stderr, "RAM $%04X: expected $%02X, got $%02X\n", i, ram[i],
                  copy[i]);
          break;
        }
      exit(1);
    }
  }
  printf("Matched %u cases at $%04X.\n", trials, begin);
}

int main(void) {
  check(0x830d, 0x8392, 65536);
  check(0x8ebd, 0x8ec5, 256);
  check(0x8f7f, 0x8f88, 256);
  check(0x8f99, 0x8f9f, 256);
  check(0x8db1, 0x8dc2, 256);
  check(0x8faa, 0x8fb0, 256);
  check(0xdb16, 0xdb32, 512);
  return 0;
}
