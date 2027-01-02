/* Execute generated blocks on a flat, initially zero bus. A row of input is
 * the initial CPU and sparse RAM. Output is the ordered access stream and
 * final CPU. Only the Rust driver knows the expected values. */
#include "kungfu.c"
#include <stdio.h>
#include <string.h>

static Byte memory[65536], initial[65536];
static bool nrom;
static Word physical(Word at) {
    return nrom && at < 0x2000 ? at & 0x7ff : at;
}
static Byte get(void *unused, Word at) {
    (void)unused;
    printf("%u %u 0 ", (unsigned)at, (unsigned)memory[physical(at)]);
    return memory[physical(at)];
}
static void put(void *unused, Word at, Byte d) {
    (void)unused;
    printf("%u %u 1 ", (unsigned)at, (unsigned)d);
    memory[physical(at)] = d;
}

#ifdef TEST_RDY
/* The synthetic bus stretches each eligible read by exactly one cycle. */
static Byte repeat(void *bus, Word first, Word corrected) {
    get(bus, first);
    return get(bus, corrected);
}
#endif

int main(void) {
    Cpu m = {.read = get, .write = put};
#ifdef TEST_RDY
    m.read_held = repeat;
#endif
    unsigned count, address, value;
    if (scanf("%u", &count) != 1 || count > 32768) return 1;
    nrom = count != 0;
    for (unsigned i = 0; i < count; ++i) {
        if (scanf("%hhu", &initial[32768 + i]) != 1) return 1;
    }
    while (scanf("%u", &count) == 1) {
        memcpy(memory, initial, sizeof memory);
        if (scanf("%hu %hhu %hhu %hhu %hhu %hhu", &m.pc, &m.sp,
                  &m.a, &m.x, &m.y, &m.p) != 6) return 1;
        while (count--) {
            if (scanf("%u %u", &address, &value) != 2 || address > 65535 || value > 255) return 2;
            memory[address] = value;
        }
        if (kungfu_block(&m) == Unmapped) return 3;
        printf("%u %u %u %u %u %u\n", (unsigned)m.pc, (unsigned)m.sp,
               (unsigned)m.a, (unsigned)m.x, (unsigned)m.y, (unsigned)m.p);
    }
    return !feof(stdin);
}
