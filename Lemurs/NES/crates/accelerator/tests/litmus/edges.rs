//! Addresses where a fetch, dummy read or operand leaves plain memory.
use crate::asm::Asm;
use crate::cart::{Cart, Scenario};
use crate::interrupts::{park, prologue};
use crate::resets::scene;
use crate::run;
use std::collections::BTreeSet;

/// Copy a program to RAM and enter it with an absolute jump or a stacked return.
fn relocated(name: &str, at: u16, code: &[u8], entry: u16) -> Scenario {
    let mut cart = Cart::new();
    // Recognizable bytes at the end of ROM and a landing routine at $E100.
    cart.write(
        0xe100,
        &[
            0x8d, 0, 3, 0x8e, 1, 3, 0x8c, 2, 3, 0x08, 0x68, 0x8d, 3, 3, 0xba, 0x8e, 4, 3, 0x4c,
            0x12, 0xe1,
        ],
    );
    let mut a = Asm::boot(0x8000);
    prologue(&mut a, true);
    a.until(29_800);
    scene(&mut a);
    for (i, byte) in code.iter().enumerate() {
        a.poke(at.wrapping_add(i as u16), *byte);
    }
    a.i(&[0xa2, 0x11]).i(&[0xa0, 0x22]).i(&[0xa9, 0x33]);
    let [lo, hi] = entry.to_le_bytes();
    a.i(&[0x4c, lo, hi]);
    cart.place(a);
    Scenario::new(name, &cart, 6)
}

fn code_at_edges() -> Vec<Scenario> {
    let land = [0x4c, 0, 0xe1];
    let with = |code: &[u8]| [code, &land[..]].concat();
    let mut all = vec![
        // $1FFF holds the opcode and the operands come from PPU ports.
        relocated("lda-over-1fff", 0x1fff, &[0xa5], 0x1fff),
        relocated("nop-at-1fff", 0x1fff, &[0xea], 0x1fff),
        relocated("branch-at-1ffe", 0x1ffe, &[0xd0, 0x10], 0x1ffe),
        // The stack page doubles as code. JSR overwrites its own operand.
        relocated("jsr-in-stack", 0x01fd, &[0x20, 0x00, 0xe1], 0x01fd),
        relocated("ram-mirror-wrap", 0x07fe, &with(&[0xa9, 0x44]), 0x07fe),
        relocated(
            "self-modify-operand",
            0x0600,
            &with(&[0xa9, 0x77, 0x8d, 6, 6, 0xa9, 0x00]),
            0x0600,
        ),
        relocated(
            "self-modify-opcode",
            0x0600,
            &with(&[0xa9, 0xe8, 0x8d, 5, 6, 0xea, 0xea]),
            0x0600,
        ),
        relocated(
            "rmw-next-opcode",
            0x0600,
            &with(&[0xee, 3, 6, 0xe7, 0xea]),
            0x0600,
        ),
    ];
    // RTS reads the stacked address once before it adds one.
    for target in [
        0x2001u16, 0x2002, 0x2006, 0x2007, 0x4014, 0x4015, 0x4016, 0x1fff, 0x5fff,
    ] {
        let [lo, hi] = target.to_le_bytes();
        let code = [0xa9, hi, 0x48, 0xa9, lo, 0x48, 0x60];
        all.push(relocated(
            &format!("rts-to-{target:04x}"),
            0x0640,
            &code,
            0x0640,
        ));
    }
    // Execute straight from registers and open bus.
    for entry in [
        0x2000u16, 0x2004, 0x3ffe, 0x4010, 0x4015, 0x4016, 0x4018, 0x5ffe, 0x5fff, 0x7ffe,
    ] {
        all.push(relocated(
            &format!("run-{entry:04x}"),
            0x0700,
            &[0xea],
            entry,
        ));
    }
    all
}

/// The dummy read and the final read fall on different sides of a boundary.
fn indexed_reads() -> Vec<Scenario> {
    let mut all = vec![];
    let bases = [
        0x1ff2u16, 0x1ff7, 0x20f2, 0x20f7, 0x3ff2, 0x3ff5, 0x3ff6, 0x4005, 0x40f5, 0x40f6, 0x5ff8,
        0x7ff8, 0xfff8,
    ];
    for base in bases {
        let [lo, hi] = base.to_le_bytes();
        for (form, code) in [
            ("lda", vec![0xbdu8, lo, hi]),
            ("sta", vec![0x9d, lo, hi]),
            ("inc", vec![0xfe, lo, hi]),
            ("nop", vec![0x1c, lo, hi]),
            ("lda-izy", vec![0xb1, 0x30]),
            ("sta-izy", vec![0x91, 0x30]),
            ("lax-aby", vec![0xbf, lo, hi]),
            ("las", vec![0xbb, lo, hi]),
            ("sha", vec![0x9f, lo, hi]),
        ] {
            let mut cart = Cart::new();
            let mut a = Asm::boot(0x8000);
            prologue(&mut a, true);
            a.until(29_800);
            scene(&mut a);
            a.poke(0x2006, 0x21).poke(0x2006, 3);
            a.poke(0x4016, 1).poke(0x4016, 0);
            a.i(&[0xa9, lo])
                .i(&[0x85, 0x30])
                .i(&[0xa9, hi])
                .i(&[0x85, 0x31]);
            a.i(&[0xa2, 0x10]).i(&[0xa0, 0x10]).i(&[0xa9, 0x5a]);
            a.raw(&code);
            a.raw(&[0x8d, 0, 3, 0x8e, 1, 3, 0xba, 0x8e, 2, 3]);
            for (slot, port) in [
                (3u8, 0x4016u16),
                (4, 0x4016),
                (5, 0x2007),
                (6, 0x2007),
                (7, 0x2002),
                (8, 0x4015),
                (9, 0x2000),
            ] {
                let [l, h] = port.to_le_bytes();
                a.i(&[0xad, l, h]).i(&[0x8d, slot, 3]);
            }
            park(&mut a);
            cart.place(a);
            all.push(Scenario::new(format!("index-{base:04x}-{form}"), &cart, 4));
        }
    }
    all
}

/// Instructions that straddle $FFFF take their operands from zero page.
fn wrap_at_ffff() -> Vec<Scenario> {
    let mut all = vec![];
    // The IRQ vector bytes double as code: $FFFE opcode, $FFFF operand.
    for (name, low, high) in [
        ("lda-imm", 0xa9u8, 0x42u8),
        ("lda-abs", 0xad, 0x04),
        ("jmp", 0x4c, 0x00),
        ("nop-ldx", 0xea, 0xa2),
    ] {
        let mut cart = Cart::new();
        cart.write(0xe200, &[0x8d, 0, 3, 0x8e, 1, 3, 0x4c, 6, 0xe2]);
        cart.write(0xfffe, &[low, high]);
        let mut a = Asm::boot(0x8000);
        prologue(&mut a, true);
        // $0000 and onward continue the instruction stream.
        for (zp, v) in [0x02u8, 0x4c, 0x00, 0xe2, 0x4c, 0, 0xe2]
            .into_iter()
            .enumerate()
        {
            a.i(&[0xa9, v]).i(&[0x85, zp as u8]);
        }
        if name == "jmp" {
            a.i(&[0xa9, 0xe2]).i(&[0x85, 0]);
        } else if name != "lda-abs" {
            a.i(&[0xa9, 0xea]).i(&[0x85, 0]);
        }
        a.i(&[0xa9, 0x99]).i(&[0xa2, 0x77]);
        a.i(&[0x4c, 0xfe, 0xff]);
        cart.place(a);
        all.push(Scenario::new(format!("wrap-{name}"), &cart, 3));
    }
    all
}

#[test]
fn code_can_cross_into_registers() {
    let ends: BTreeSet<Vec<u8>> = run("code-at-edges", code_at_edges())
        .into_iter()
        .filter_map(|(_, p)| {
            p.last()
                .unwrap()
                .as_ref()
                .ok()
                .map(|f| f.ram[0x300..0x305].to_vec())
        })
        .collect();
    assert!(ends.len() >= 3, "{ends:x?}");
}

#[test]
fn dummy_reads_have_side_effects() {
    let logs: BTreeSet<Vec<u8>> = run("indexed-reads", indexed_reads())
        .into_iter()
        .map(|(_, p)| p.last().unwrap().as_ref().unwrap().ram[0x300..0x30a].to_vec())
        .collect();
    assert!(logs.len() >= 20, "only {} distinct logs", logs.len());
}

#[test]
fn operands_wrap_from_ffff_to_zero_page() {
    for (s, pictures) in run("wrap", wrap_at_ffff()) {
        let last = pictures.last().unwrap().as_ref().unwrap();
        assert_ne!(last.ram[0x301], 0xff, "{} never reached $E200", s.name);
    }
}
