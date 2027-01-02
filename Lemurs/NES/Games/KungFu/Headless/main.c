/* Stream raw controller rows into the game. The trace is private binary RAM. */
#include "game.h"
#include <stdio.h>
#include <string.h>
#include <unistd.h>

int main(int argc, char **argv) {
  int trace = argc == 4 && strcmp(argv[3], "--trace") == 0;
  if (argc != 3 && !trace) {
    fprintf(stderr, "usage: game IMAGE PADS [--trace]\n");
    return 2;
  }
  if (trace && isatty(STDOUT_FILENO)) {
    fprintf(stderr, "redirect private binary RAM to a pipe or file\n");
    return 2;
  }
  KfImage image;
  if (kf_load(&image, argv[1])) {
    fprintf(stderr, "expected the pinned NTSC US image\n");
    return 2;
  }
  FILE *input = fopen(argv[2], "rb");
  if (!input) {
    fprintf(stderr, "cannot open P1 rows\n");
    return 2;
  }
  KfState game;
  kf_reset(&game);
  if (!trace)
    puts("row,event,floor,mode,boss_hp_byte,player_hp_byte,x");
  int pad, rescue_reported = 0;
  while ((pad = getc(input)) != EOF) {
    uint8_t old_mode = game.ram[0x51], old_hp = game.ram[0x4a5];
    uint8_t old_floor = game.ram[0x5f], old_lives = game.ram[0x5c];
    int error = kf_step(&image, &game, (uint8_t)pad);
    if (error) {
      fprintf(stderr, "row %u: update failed (%d)\n", game.row, error);
      return 1;
    }
    /* Report observations, including live entries. The visible finish
       and ranking still belong to the game grader. */
    uint8_t *r = game.ram;
    if (!trace && game.row > 3) {
      const char *event = NULL;
      if (r[0x51] != old_mode)
        event = "mode";
      if (old_floor != r[0x5f])
        event = "floor-change";
      if (r[0x5c] < old_lives)
        event = "life-loss";
      if (old_mode == 2 && r[0x51] == 3)
        event = "stairs";
      if (r[0x51] == 2 && old_hp <= 48 && r[0x4a5] >= 240)
        event = "knockout";
      // The byte counter also reaches 2 on every later wrap.
      if (r[0x51] != 6)
        rescue_reported = 0;
      if (!rescue_reported && r[0x51] == 6 && r[0x50] && r[0x49] == 2) {
        rescue_reported = 1;
        event = "rescue-candidate";
      }
      if (event)
        printf("%u,%s,%u,%u,%u,%u,%u\n", game.row, event, r[0x5f] + 1, r[0x51],
               r[0x4a5], r[0x4a6], r[0xd4] + 256 * r[0xe5]);
    }
    if (trace &&
        fwrite(game.ram, 1, sizeof game.ram, stdout) != sizeof game.ram) {
      fprintf(stderr, "row %u: failed to write trace\n", game.row);
      return 1;
    }
  }
  if (ferror(input) || game.row == 0) {
    fprintf(stderr, "expected at least one complete P1 row\n");
    return 2;
  }
  fclose(input);
  return fflush(stdout) == EOF;
}
