#include "game.h"
#include <string.h>

typedef struct {
  const KfImage *image;
  uint8_t *ram;
  uint16_t pc;
} Data;

#ifdef KF_DIRECT
#include "compiled.inc"
#else
#include "../Decomp/Source/kungfu.c"
#endif

static Byte read_data(void *context, Word address) {
  const Data *d = context;
  if (address < 0x2000)
    return d->ram[address & 0x7ff];
  if (address >= 0x8000)
    return d->image->program[address - 0x8000];
  /* Only waits inspect PPU status. Complete the reset wait and the
     sprite waits immediately. $8914 waits for sprite zero to clear. */
  if (address == 0x2002) {
    switch (d->pc) {
    case 0x8262:
    case 0x8268:
      return 0x80;
    case 0x8988:
    case 0x8e22:
      return 0x40;
    }
  }
  return 0;
}

static void write_data(void *context, Word address, Byte value) {
  Data *d = context;
  if (address < 0x2000)
    d->ram[address & 0x7ff] = value;
}

static Byte reverse8(Byte v) {
  v = (v >> 1 & 0x55) | (v & 0x55) << 1;
  v = (v >> 2 & 0x33) | (v & 0x33) << 2;
  return (v >> 4) | (v << 4);
}

/* $8FC5..$9030. Both controller samples within a picture are identical.
   Preserve both latches and the stack residue exposed by the RAM check. */
static void poll(Cpu *m, Byte *ram, Byte p1) {
  for (int port = 0; port < 2; ++port) {
    int at = 0x14 + 2 * port;
    Byte keys = port == 0 ? reverse8(p1) : 0;
    Byte previous = ram[at];
    ram[at] = ram[at + 1] = keys;
    flag(m, Carry, false);
    if (ram[0x537]) {
      m->a = nz(m, ram[0x537]);
    } else {
      ram[0x36b + port] &= keys & 0xc0;
      m->a = nz(m, keys);
      if (keys & 0x80) {
        bit_test(m, previous);
        if (previous & 0x80)
          ram[at + 1] = m->a = nz(m, keys & 0x7f);
      }
    }
    ram[1] = previous;
  }
  ram[0x100 + (Byte)(m->sp - 2)] = ram[0x14] >> 1;
  ram[0x100 + (Byte)(m->sp - 1)] = 0xd7;
  ram[0x100 + m->sp] = 0;
  ram[0] = 1;
  ram[2] = 0;
  ram[3] = ram[4] = 2;
  m->x = 2;
  m->y = 1;
}

/* $830D..$835A. Pausing freezes both timer banks, but pad latches
   and the eight-byte shift register still advance. */
static void begin_update(Cpu *m, Byte *ram, Byte pad) {
  ram[0x300] = ram[0x301] = ram[0x52] = ram[0x66] = 0;
  if (!ram[0x366] && !ram[0x367]) {
    unsigned stop = 0x35;
    if (--ram[0x20] & 0x80) {
      ram[0x20] = 10;
      stop = 0x49;
    }
    for (unsigned i = 0x21; i < stop; ++i)
      if (ram[i])
        --ram[i];
    ++ram[0x49];
  }
  push_pc(m, 0x833a);
  poll(m, ram, pad);
  m->sp += 2;
  ram[0] = ram[0x18] & 2;
  m->a = nz(m, ram[0] ^ (ram[0x19] & 2));
  flag(m, Carry, m->a != 0);
  for (int i = 0x18; i < 0x20; ++i)
    ram[i] = shift_right(m, ram[i], true);
  push_pc(m, 0x835d);
  m->pc = 0x8392;
}

/* Retain end-of-loop registers and work RAM. The waits, nametable
   fills and tile payloads produce no pixels in either build. */
static int advance(Cpu *m, Data *data, Byte pad) {
  data->pc = m->pc;
  switch (m->pc) {
  case 0x830d:
    begin_update(m, data->ram, pad);
    break;
  case 0x8ebd:
    m->x = m->y = nz(m, 0);
    m->pc = 0x8ec5;
    break;
  case 0x8f7f:
    m->x = m->y = nz(m, 0);
    m->pc = 0x8f88;
    break;
  case 0x8f99:
    m->y = nz(m, 0);
    m->pc = 0x8f9f;
    break;
  case 0x8db1:
    m->x = 0;
    m->y = 0xc0;
    compare(m, 0xc0, 0xc0);
    m->pc = 0x8dc2;
    break;
  case 0x8faa:
    memset(data->ram + (m->y ? 0x201 : 0x200), m->a, m->y ? m->y : 256);
    m->y = nz(m, 0);
    m->pc = 0x8fb0;
    break;
  case 0xdb16:
    if (!(m->p & Carry))
      m->y += m->x;
    m->x = nz(m, 0);
    m->pc = 0xdb21;
    break;
  default:
    if (kungfu_block(m) == Unmapped)
      return 2;
  }
  return 0;
}

void kf_reset(KfState *state) {
  memset(state, 0, sizeof *state);
  for (unsigned i = 0; i < sizeof state->ram; ++i)
    state->ram[i] = i & 4 ? 255 : 0;
  state->pc = 0x8258;
  state->sp = 0xfd;
  state->p = 0x24;
}

int kf_step(const KfImage *image, KfState *state, uint8_t pad) {
  if (state->row == UINT32_MAX)
    return 1;
  if (++state->row == 1)
    return 0;
  Data data = {image, state->ram, 0};
  Cpu c = {state->pc, state->sp, state->a,  state->x,   state->y,
           state->p,  &data,     read_data, write_data, NULL};
  Cpu *m = &c;
  /* The reset spans the first three movie rows. Row 2 is inside a
     background fill whose only externally visible effect is video. */
  Word stop = state->row == 2 ? 0x8f7f : 0x82d3;
  if (state->row > 3) {
    push_pc(m, 0x82d3);
    push(m, m->p & ~0x10);
    m->p |= IrqMask;
    m->pc = 0x82d6;
  }
  for (unsigned fuel = 30000; m->pc != stop; --fuel) {
    if (!fuel)
      return 1;
    int error = advance(m, &data, pad);
    if (error)
      return error;
  }
  state->pc = m->pc;
  state->sp = m->sp;
  state->a = m->a;
  state->x = m->x;
  state->y = m->y;
  state->p = m->p;
  return 0;
}
