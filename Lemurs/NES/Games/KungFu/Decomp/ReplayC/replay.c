// The generated block code is compiled unchanged. Only the reference
// machine touches devices. Neither process saves the instruction stream.
#include "kungfu.c"
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

enum { PROVISIONAL = 16, STALLED = 32, FRAME = 64, INTERRUPT = 128 };
static Byte prg[32768], ram[2048], record[9], events[24], held[3];
static unsigned long long instructions, blocks, interrupts, reads, writes, io_reads, io_writes,
    dma, provisional, stalls, corrected;
static unsigned picture = 1, index_in_step, distinct;
static bool visited[65536];

static void fail(const char *reason) {
    fprintf(stderr, "picture %u, %llu instructions, PC $%02X%02X, access %u: %s\n", picture,
            instructions, record[3], record[2], index_in_step + 1, reason);
    exit(1);
}

static size_t begin, end;
static void take(Byte *dst, size_t size) {
    // Read large chunks so a full replay does not lock stdio twice per instruction.
    static Byte buffer[1 << 18];
    if (end - begin < size) {
        memmove(buffer, buffer + begin, end - begin);
        end -= begin;
        begin = 0;
        end += fread(buffer + end, 1, sizeof buffer - end, stdin);
        if (end < size)
            fail("incomplete scalar trace");
    }
    memcpy(dst, buffer + begin, size);
    begin += size;
}

static Word word(const Byte *src) { return src[0] | (src[1] << 8); }

static void next_record(void) {
    index_in_step = 0;
    take(record, 9);
    unsigned n = record[0] & 15;
    if (n > 8)
        fail("invalid instruction length");
    take(events, 3 * n);
    if (record[0] & PROVISIONAL) {
        take(held, 3);
        if (held[0] >= n || (record[1] >> held[0]) & 1)
            fail("invalid held read");
    }
}

static void compare_cpu(Cpu *m, Word pc) {
    const Byte actual[] = {pc & 255, pc >> 8, m->sp, m->a, m->x, m->y, m->p};
    for (unsigned i = 0; i < 7; i++) {
        if (actual[i] != record[2 + i]) {
            fprintf(stderr, "%s expected $%02X, saw $%02X\n",
                    (const char *[]){"PC low", "PC high", "SP", "A", "X", "Y", "P"}[i],
                    record[2 + i], actual[i]);
            fail("CPU mismatch");
        }
    }
}

static void boundary(Cpu *m, Word pc) {
    if (index_in_step != (record[0] & 15))
        fail("block ended before final access");
    next_record();
    compare_cpu(m, pc);
    if (record[0] == FRAME) {
        Byte expected[2048];
        take(expected, sizeof expected);
        if (memcmp(expected, ram, sizeof ram))
            fail("RAM mismatch");
        if (picture > 2 && fwrite(ram, 1, sizeof ram, stdout) != sizeof ram)
            fail("RAM output failed");
        ++picture;
        next_record();
        compare_cpu(m, pc);
    }
}

enum Access { Read, Write, Provisional };
static Byte access_bus(Cpu *m, Word address, enum Access kind, Byte value, Word resume) {
    bool write = kind == Write;
    if (index_in_step == (record[0] & 15)) {
        // At a straight-line boundary the next fetch address is the PC.
        // The generated CPU stores PC in the struct only on block exit.
        if (write)
            fail("expected next opcode fetch");
        boundary(m, address);
        if (!record[0] || record[0] & INTERRUPT)
            fail("stop or interrupt inside a block");
    }
    if (index_in_step == 0 && !(record[0] & INTERRUPT)) {
        ++instructions;
        if (!visited[address]) {
            visited[address] = true;
            ++distinct;
        }
    }
    const Byte *e = events + 3 * index_in_step;
    bool expected_write = (record[1] >> index_in_step) & 1;
    if (word(e) != address || expected_write != write || (write && value != e[2])) {
        fprintf(stderr, "expected %s $%04X ($%02X), saw %s $%04X ($%02X)\n",
                expected_write ? "write" : "read", word(e), e[2], write ? "write" : "read",
                address, value);
        fail("bus mismatch");
    }
    // Compare both addresses even on reads that were never stalled.
    bool held_here = (record[0] & PROVISIONAL) && index_in_step == held[0];
    if ((kind == Provisional) != held_here)
        fail("provisional read mismatch");
    if (held_here) {
        ++provisional;
        if (resume != word(held + 1)) {
            fprintf(stderr, "expected resume $%04X, saw $%04X\n", word(held + 1), resume);
            fail("resume address mismatch");
        }
        if (record[0] & STALLED) {
            ++stalls;
            if (address != resume) {
                if (!corrected)
                    fprintf(stderr,
                            "picture %u instruction %llu PC $%04X: first held read adjusted "
                            "from $%04X to $%04X\n",
                            picture, instructions, word(record + 2), address, resume);
                ++corrected;
            }
            address = resume;
        }
    }
    ++index_in_step;
    bool io = address >= 0x2000 && address <= 0x4017;
    if (write) {
        ++writes;
        io_writes += io;
        dma += address == 0x4014;
        if (address < 0x2000)
            ram[address & 2047] = value;
        if (address >= 0x8000)
            fail("unexpected ROM write");
    } else {
        ++reads;
        io_reads += io;
        if (address < 0x2000 && ram[address & 2047] != e[2])
            fail("RAM read mismatch");
        if (address >= 0x8000 && prg[address - 0x8000] != e[2])
            fail("PRG read mismatch");
    }
    // Ordinary memory is owned by this replay. Only external data comes from the trace.
    if (address < 0x2000)
        return ram[address & 2047];
    if (address >= 0x8000)
        return prg[address - 0x8000];
    return e[2];
}

static Byte get(void *ptr, Word address) { return access_bus(ptr, address, Read, 0, 0); }
static Byte get_held(void *ptr, Word address, Word resume) {
    return access_bus(ptr, address, Provisional, 0, resume);
}
static void put(void *ptr, Word address, Byte value) {
    access_bus(ptr, address, Write, value, 0);
}

// This adapter is outside the generated code. Check the expected NMI
// entry sequence and use the original vector. Reject any other interrupt.
static void nmi(Cpu *m) {
    ++interrupts;
    read8(m, m->pc);
    read8(m, m->pc);
    push_pc(m, m->pc);
    push(m, (m->p & ~0x10) | 0x20);
    m->p |= IrqMask;
    m->pc = pointer(m, 0xfffa);
}

int main(void) {
    take(prg, sizeof prg);
    take(ram, sizeof ram);
    next_record();
    Cpu m = {.pc = word(record + 2),
             .sp = record[4],
             .a = record[5],
             .x = record[6],
             .y = record[7],
             .p = record[8],
             .bus = &m,
             .read = get,
             .write = put,
             .read_held = get_held};
    while (record[0]) {
        if (record[0] & INTERRUPT)
            nmi(&m);
        else {
            ++blocks;
            if (kungfu_block(&m) == Unmapped)
                fail("unmapped block");
        }
        boundary(&m, m.pc);
    }
    if (begin != end || getchar() != EOF || ferror(stdin))
        fail("unexpected trailing data");
    if (fflush(stdout))
        fail("RAM flush failed");
    fprintf(stderr,
            "%u pictures, %llu blocks, %llu instructions, %u distinct, %llu NMI "
            "entries, %llu reads, %llu writes, %llu I/O reads, %llu I/O writes, "
            "%llu OAM DMA requests\n",
            picture - 1, blocks, instructions, distinct, interrupts, reads, writes, io_reads,
            io_writes, dma);
    fprintf(stderr, "%llu provisional reads, %llu stalled, %llu changed address\n", provisional,
            stalls, corrected);
    return 0;
}
