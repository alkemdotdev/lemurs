/* One call runs one basic block on the pinned, immutable PRG. Supply the
 * original cartridge on the bus. Callbacks observe every read and write in
 * order and must not mutate CPU state. PC is valid at block boundaries.
 * The bus handles RDY, DMA and devices. Interrupt sampling is external.
 * Only mapped entries dispatch. An unknown entry returns without bus I/O. */
#include <stdint.h>
#include <stdbool.h>

typedef uint8_t Byte;
typedef uint16_t Word;
typedef struct {
    Word pc;
    Byte sp, a, x, y, p;
    void *bus;
    Byte (*read)(void *, Word);
    void (*write)(void *, Word, Byte);
    /* Optional. The bus reads the provisional address and uses the corrected
     * address for repeats only if RDY stalls this cycle. Data is discarded. */
    Byte (*read_held)(void *, Word provisional, Word corrected);
} Cpu;

enum Flag { Carry = 1, Zero = 2, IrqMask = 4, Decimal = 8, Overflow = 64, Negative = 128 };
enum Exit { Fallthrough, Taken, Jump, Call, Indirect, SubReturn, IrqReturn, Break, Unmapped };

static inline Byte read8(Cpu *m, Word address) {
    return m->read(m->bus, address);
}
static inline void dummy_read(Cpu *m, Word provisional, Word corrected) {
    if (m->read_held) m->read_held(m->bus, provisional, corrected);
    else read8(m, provisional);
}
static inline void write8(Cpu *m, Word address, Byte d) {
    m->write(m->bus, address, d);
}
static inline void fetch(Cpu *m, Word pc, int count) {
    while (count--) read8(m, pc++);
}
static inline Word same_page(Word base, Word address) {
    return (base & 0xff00) | (address & 0xff);
}
/* Both zero-page pointers and JMP indirect wrap inside the original page. */
static inline Word pointer(Cpu *m, Word address) {
    Byte lo = read8(m, address);
    return lo | (read8(m, same_page(address, address + 1)) << 8);
}
static inline Word indexed(Cpu *m, Word base, Byte index, bool writes) {
    Word address = base + index;
    Word tentative = same_page(base, address);
    if (writes || address != tentative) dummy_read(m, tentative, address);
    return address;
}
static inline Byte zp_index(Cpu *m, Byte base, Byte index) {
    read8(m, base);
    return base + index;
}
static inline void push(Cpu *m, Byte value) {
    write8(m, 0x100 + m->sp--, value);
}
static inline Byte pull(Cpu *m) {
    return read8(m, 0x100 + ++m->sp);
}
static inline void push_pc(Cpu *m, Word address) {
    push(m, address >> 8);
    push(m, address & 255);
}
static inline Word pull_pc(Cpu *m) {
    Byte lo = pull(m);
    return lo | (pull(m) << 8);
}
static inline void pull_flags(Cpu *m) {
    m->p = (pull(m) & 0xcf) | 0x20;
}
static inline void flag(Cpu *m, Byte mask, bool value) {
    m->p = value ? m->p | mask : m->p & ~mask;
}
static inline Byte nz(Cpu *m, Byte d) {
    m->p = (m->p & ~(Negative | Zero)) | (d & Negative) | (d == 0 ? Zero : 0);
    return d;
}
static inline void compare(Cpu *m, Byte lhs, Byte rhs) {
    flag(m, Carry, lhs >= rhs);
    nz(m, lhs - rhs);
}
static inline void bit_test(Cpu *m, Byte d) {
    m->p = (m->p & 0x3f) | (d & 0xc0);
    flag(m, Zero, (m->a & d) == 0);
}
/* The NES 2A03 always performs binary arithmetic, even with Decimal set. */
static inline Byte add_carry(Cpu *m, Byte rhs) {
    Word sum = m->a + rhs + (m->p & Carry);
    flag(m, Carry, sum > 255);
    flag(m, Overflow, (m->a ^ sum) & (rhs ^ sum) & Negative);
    return nz(m, sum);
}
static inline Byte shift_left(Cpu *m, Byte d, bool rotate) {
    Byte in = rotate && (m->p & Carry);
    flag(m, Carry, d & Negative);
    return nz(m, (d << 1) | in);
}
static inline Byte shift_right(Cpu *m, Byte d, bool rotate) {
    Byte in = rotate && (m->p & Carry);
    flag(m, Carry, d & 1);
    return nz(m, (d >> 1) | (in << 7));
}
static inline Byte modify(Cpu *m, Word address) {
    Byte old = read8(m, address);
    write8(m, address, old);
    return old;
}
static inline enum Exit leave(Cpu *m, Word target, enum Exit kind) {
    m->pc = target;
    return kind;
}
static inline enum Exit branch(Cpu *m, Word next, Word target) {
    read8(m, next);
    Word tentative = same_page(next, target);
    if (tentative != target) {
        /* A backward branch borrows from the high byte at the next fetch.
         * Recover the displacement sign even when the 16-bit PC wraps. */
        bool backwards = (Byte)(target - next) & 0x80;
        dummy_read(m, tentative, backwards ? tentative : target);
    }
    return leave(m, target, Taken);
}
