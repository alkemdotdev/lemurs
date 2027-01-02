//! When a request raised on a given cycle of an instruction gets serviced.
use crate::asm::Asm;
use crate::cart::{Cart, IRQ_COUNT, NMI_COUNT, Scenario};
use crate::run;
use std::collections::BTreeMap;

/// The CPU cycle whose third dot has the vblank flag set for the first time in
/// picture `k`, counted from power-on with rendering off.
pub fn vblank(k: u64) -> u64 {
    (89_342 * k + 241 * 341) / 3
}

/// The first CPU cycle that samples the frame interrupt, if $4017 is never written.
pub const FRAME_IRQ: u64 = 29_827;

/// Put a known stack, cleared counters and no frame interrupt in place.
pub fn prologue(a: &mut Asm, mask_irq: bool) {
    a.i(&[0x78]).i(&[0xd8]).i(&[0xa2, 0xff]).i(&[0x9a]);
    a.i(&[0xa9, 0]);
    for zp in 0..8 {
        a.i(&[0x85, zp]);
    }
    if mask_irq {
        a.poke(0x4017, 0x40);
    }
}

/// Idle forever. Event-driven engines may skip this loop.
pub fn park(a: &mut Asm) {
    a.label("park");
    a.abs(0x4c, "park");
}

/// An instruction or a short sequence to repeat, and the cycles that one lap takes.
fn units() -> Vec<(&'static str, Vec<u8>, u64)> {
    vec![
        ("nop", vec![0xea], 2),
        ("bit-zp", vec![0x24, 0x20], 3),
        ("lda-abs", vec![0xad, 0x20, 0x03], 4),
        ("lda-abx-cross", vec![0xbd, 0xf8, 0x02], 5),
        ("inc-zp", vec![0xe6, 0x20], 5),
        ("sta-aby", vec![0x99, 0x20, 0x06], 5),
        ("inc-abs", vec![0xee, 0x20, 0x06], 6),
        ("inc-abx", vec![0xfe, 0x20, 0x06], 7),
        ("slo-izy", vec![0x13, 0x30], 8),
        ("beq-not-taken", vec![0xf0, 0x00], 2),
        ("bne-taken", vec![0xd0, 0x00], 3),
        ("pha-pla", vec![0x48, 0x68], 7),
        ("php-plp", vec![0x08, 0x28], 7),
        ("cli-sei", vec![0x58, 0x78], 4),
        ("cli-nop-sei", vec![0x58, 0xea, 0x78], 6),
        ("sei-php-cli-plp", vec![0x78, 0x08, 0x58, 0x28], 11),
        ("brk", vec![0x00, 0xea], 13),
        ("jmp-abs", vec![], 3),
        ("jsr-rts", vec![], 12),
        ("branch-cross", vec![], 8),
    ]
}

/// Emit `cycles` worth of one unit. The ping-pong branches cross a page each time.
fn repeat(a: &mut Asm, name: &str, code: &[u8], unit: u64, cycles: u64) {
    match name {
        "jmp-abs" => {
            for _ in 0..cycles / unit {
                let [lo, hi] = (a.pc() + 3).to_le_bytes();
                a.i(&[0x4c, lo, hi]);
            }
        }
        "jsr-rts" => {
            for _ in 0..cycles / unit {
                a.abs(0x20, "return");
                a.cycle += 6;
            }
        }
        "branch-cross" => {
            a.abs(0x4c, "ping0");
            let page = (a.pc() | 0xff) + 1;
            let (low, high) = (page - 0x20, page);
            assert!(a.pc() <= low);
            a.skip_to(low);
            for i in 0..14 {
                a.label(&format!("ping{i}"));
                a.rel(0xd0, &format!("pong{i}"));
            }
            a.skip_to(high);
            for i in 0..14 {
                a.label(&format!("pong{i}"));
                a.rel(0xd0, &format!("ping{}", i + 1));
            }
            // The last pong lands here after 112 cycles of crossing branches.
            a.skip_to(high + 0x40);
            a.label("landing");
        }
        _ => {
            for _ in 0..cycles / unit {
                a.raw(code);
                a.cycle += unit;
            }
        }
    }
}

fn nmi_sweep() -> Vec<Scenario> {
    let mut all = vec![];
    for (name, code, unit) in units() {
        for slide in 0..unit + 1 {
            let mut cart = Cart::new();
            if name == "brk" {
                cart.quiet_irq();
            }
            let mut a = Asm::boot(0x8000);
            prologue(&mut a, true);
            a.until(29_900);
            a.poke(0x2000, 0x80);
            a.i(&[0xa9, 0xf0])
                .i(&[0x85, 0x30])
                .i(&[0xa9, 0x06])
                .i(&[0x85, 0x31]);
            a.until(vblank(1) - 30 - slide);
            // X = Y = $10 clears Z, so BNE is taken and BEQ falls through.
            a.i(&[0xa0, 0x10]).i(&[0xa2, 0x10]);
            if name == "branch-cross" {
                // ping14 is the landing pad after the last crossing.
                a.abs(0x4c, "start");
                a.skip_to((a.pc() | 0xff) + 1);
                a.label("start");
            }
            repeat(&mut a, name, &code, unit, 64);
            if name == "branch-cross" {
                let at = a.address("landing");
                a.label("ping14");
                assert_eq!(a.pc(), at);
            }
            a.i(&[0x86, 0x21]);
            park(&mut a);
            a.label("return").raw(&[0x60]);
            cart.place(a);
            all.push(Scenario::new(format!("nmi-{name}-{slide:02}"), &cart, 3));
        }
    }
    all
}

/// The same instructions around the frame interrupt, with I clear.
fn irq_sweep() -> Vec<Scenario> {
    let mut all = vec![];
    for (name, code, unit) in units() {
        if name == "brk" {
            continue; // BRK shares the vector and the log would not tell them apart.
        }
        for slide in 0..unit + 1 {
            let mut cart = Cart::new();
            let mut a = Asm::boot(0x8000);
            prologue(&mut a, false);
            a.i(&[0xa9, 0xf0])
                .i(&[0x85, 0x30])
                .i(&[0xa9, 0x06])
                .i(&[0x85, 0x31]);
            a.until(FRAME_IRQ - 30 - slide);
            a.i(&[0xa0, 0x10]).i(&[0xa2, 0x10]);
            // CLI leaves I clear. Pairs that set it again start from this state.
            a.i(&[0x58]);
            a.i(&[0xa2, 0x10]);
            if name == "branch-cross" {
                a.abs(0x4c, "start");
                a.skip_to((a.pc() | 0xff) + 1);
                a.label("start");
            }
            repeat(&mut a, name, &code, unit, 64);
            if name == "branch-cross" {
                a.label("ping14");
            }
            a.i(&[0x86, 0x21]);
            park(&mut a);
            a.label("return").raw(&[0x60]);
            cart.place(a);
            all.push(Scenario::new(format!("irq-{name}-{slide:02}"), &cart, 3));
        }
    }
    all
}

/// The line has been high for a long time when the program changes I.
fn mask_changes() -> Vec<Scenario> {
    // Each program starts with I set. $20 and $24 are stacked images of P.
    let push = |p: u8| vec![0xa9, p, 0x48];
    let mut programs: Vec<(&str, Vec<u8>)> = vec![
        ("cli-nop", vec![0x58, 0xea, 0xea, 0xea]),
        ("cli-sei", vec![0x58, 0x78, 0xea, 0xea]),
        ("cli-lda-abs", vec![0x58, 0xad, 0x20, 3, 0xea]),
        ("cli-inc-abs", vec![0x58, 0xee, 0x20, 3, 0xea]),
        ("cli-bne-taken", vec![0xa2, 1, 0x58, 0xd0, 0, 0xea, 0xea]),
        (
            "cli-beq-not-taken",
            vec![0xa2, 1, 0x58, 0xf0, 0, 0xea, 0xea],
        ),
        ("cli-bne-bne", vec![0xa2, 1, 0x58, 0xd0, 0, 0xd0, 0, 0xea]),
        ("cli-read-status", vec![0x58, 0xad, 0x15, 0x40, 0xea, 0xea]),
        (
            "cli-write-frame",
            vec![0xa9, 0x40, 0x58, 0x8d, 0x17, 0x40, 0xea, 0xea],
        ),
        ("cli-pha", vec![0x58, 0x48, 0xea, 0xea]),
        ("cli-brk", vec![0x58, 0x00, 0xea, 0xea, 0xea]),
    ];
    let mut plp_clear = push(0x20);
    plp_clear.extend([0x28, 0xea, 0xea, 0xea]);
    programs.push(("plp-clears", plp_clear));
    let mut plp_twice = push(0x24);
    plp_twice.extend(push(0x20));
    plp_twice.extend([0x28, 0x28, 0xea, 0xea]);
    programs.push(("plp-clears-plp-sets", plp_twice));
    let mut cases = vec![];
    for irq_line in [false, true] {
        for (name, code) in &programs {
            cases.push((
                format!("{name}-line-{}", u8::from(irq_line)),
                code.clone(),
                irq_line,
                None,
            ));
        }
        for p in [0x20, 0x24] {
            cases.push((
                format!("rti-p{p:02x}-line-{}", u8::from(irq_line)),
                vec![],
                irq_line,
                Some(p),
            ));
        }
    }
    let mut all = vec![];
    for (name, code, line, rti) in cases {
        let mut cart = Cart::new();
        let mut a = Asm::boot(0x8000);
        prologue(&mut a, !line);
        // Long after the line rose, and long before the next vblank.
        a.until(FRAME_IRQ + 5000);
        if let Some(p) = rti {
            a.high(0xa9, "after")
                .i(&[0x48])
                .low(0xa9, "after")
                .i(&[0x48]);
            a.i(&[0xa9, p]).i(&[0x48]).i(&[0x40]);
            a.label("after");
            a.raw(&[0xea; 6]);
        } else {
            a.raw(&code);
        }
        a.raw(&[0xea; 4]);
        park(&mut a);
        cart.place(a);
        all.push(Scenario::new(format!("mask-{name}"), &cart, 3));
    }
    all
}

/// Aim the frame interrupt at the same few cycles as vblank. This covers every
/// order of the two edges, including an NMI that arrives inside an IRQ entry.
pub fn collisions() -> Vec<Scenario> {
    let mut all = vec![];
    for offset in -12i64..=9 {
        // The IRQ line only rises on odd cycles. So does vblank in picture 2.
        // In picture 4 it falls on an even one, which gives the odd distances.
        let k = if offset % 2 == 0 { 2 } else { 4 };
        for (name, code, unit) in [
            ("nop", vec![0xeau8], 2u64),
            ("bne", vec![0xd0, 0], 3),
            ("lda", vec![0xad, 0x20, 3], 4),
        ] {
            for slide in 0..unit {
                let mut cart = Cart::new();
                let mut a = Asm::boot(0x8000);
                prologue(&mut a, true);
                // A $4017 write on an even cycle restarts the sequence 3 cycles
                // later, and the line rises 29,828 cycles after that.
                let irq = (vblank(k) as i64 + offset) as u64;
                a.until(irq - 29_828 - 3 - 5);
                a.poke(0x4017, 0);
                // Clear the previous flag, then arm NMI for one picture only.
                a.until(vblank(k - 1) + 60);
                a.i(&[0x2c, 2, 0x20]);
                a.poke(0x2000, 0x80);
                a.until(vblank(k) - 40 - slide);
                a.i(&[0xa2, 1]).i(&[0x58]);
                for _ in 0..80 / unit {
                    a.raw(&code);
                    a.cycle += unit;
                }
                park(&mut a);
                cart.place(a);
                let name = format!("collide-{:+03}-{name}-{slide}", offset);
                all.push(Scenario::new(name, &cart, k as usize + 2));
            }
        }
    }
    all
}

/// The mark, P and the return address that the first handler logged.
fn first_record(ram: &[u8]) -> (u8, u8, u16) {
    let r = &ram[0x400..];
    (r[0], r[1], u16::from_le_bytes([r[2], r[3]]))
}

#[test]
fn nmi_reaches_every_cycle_of_every_instruction_type() {
    let runs = run("nmi-sweep", nmi_sweep());
    // Every cartridge saw vblank in its second and third picture. The first
    // record interrupts the sweep, so each type must show several boundaries.
    let mut returns: BTreeMap<String, BTreeMap<u16, u32>> = BTreeMap::new();
    for (s, pictures) in &runs {
        let last = pictures.last().unwrap().as_ref().unwrap();
        assert_eq!(last.ram[usize::from(NMI_COUNT)], 1, "{}", s.name);
        let kind = s.name.rsplit_once('-').unwrap().0.to_string();
        *returns
            .entry(kind)
            .or_default()
            .entry(first_record(&last.ram).2)
            .or_default() += 1;
    }
    assert_eq!(returns.len(), units().len());
    for (kind, at) in returns {
        assert!(at.len() >= 2, "{kind} always returned to {at:x?}");
    }
}

#[test]
fn irq_reaches_every_cycle_of_every_instruction_type() {
    for (s, pictures) in run("irq-sweep", irq_sweep()) {
        let last = pictures.last().unwrap().as_ref().unwrap();
        assert!(last.ram[usize::from(IRQ_COUNT)] >= 1, "{}", s.name);
    }
}

#[test]
fn interrupt_mask_changes_take_effect_at_their_own_time() {
    let mut first = BTreeMap::new();
    for (s, pictures) in run("mask-changes", mask_changes()) {
        let last = pictures.last().unwrap().as_ref().unwrap();
        let count = last.ram[usize::from(IRQ_COUNT)];
        first.insert(s.name, (count, first_record(&last.ram)));
    }
    assert!(
        first.iter().any(|(k, v)| k.ends_with("line-1") && v.0 > 0),
        "{first:x?}"
    );
    assert!(
        first.iter().any(|(k, v)| k.ends_with("line-0") && v.0 == 0),
        "{first:x?}"
    );
}

#[test]
fn simultaneous_interrupts_keep_their_order() {
    // An NMI that returns into the handler page arrived during or after the IRQ
    // entry. Otherwise the NMI came first or took over that entry.
    let mut orders = BTreeMap::new();
    for (s, pictures) in run("collisions", collisions()) {
        let last = pictures.last().unwrap().as_ref().unwrap();
        let (mut nmi, mut irqs, mut at) = (0, 0, 0x400);
        while matches!(last.ram[at], 0x49 | 0x4e) {
            if last.ram[at] == 0x4e {
                nmi = u16::from_le_bytes([last.ram[at + 2], last.ram[at + 3]]);
                at += 5;
            } else {
                irqs += 1;
                at += 6;
            }
        }
        assert_ne!(nmi, 0, "{}", s.name);
        let first = match nmi {
            0xf000.. => format!("inside IRQ at ${nmi:04x}"),
            _ => "before IRQ".into(),
        };
        *orders.entry((first, irqs)).or_insert(0) += 1;
    }
    assert!(orders.len() >= 3, "{orders:#?}");
}
