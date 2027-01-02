//! Waits that an engine may skip, and programs that only look like waits.
use crate::asm::Asm;
use crate::cart::{Board, Cart, Scenario};
use crate::interrupts::{park, prologue, vblank};
use crate::run;
use std::collections::BTreeSet;

enum At {
    Rom,
    Ram(u16),
    Work,
}

/// A loop body. `@` stands for its own address, low byte first.
fn bodies() -> Vec<(&'static str, At, Vec<u8>, Vec<u8>)> {
    let jmp_self = vec![0x4c, b'@', b'@'];
    let back = |body: &[u8]| {
        let mut v = body.to_vec();
        v.extend([0x4c, b'@', b'@']);
        v
    };
    vec![
        ("jmp-self", At::Rom, vec![], jmp_self.clone()),
        ("bcc-self", At::Rom, vec![0x18], vec![0x90, 0xfe]),
        ("ram-jmp", At::Ram(0x0600), vec![], jmp_self.clone()),
        ("ram-mirror", At::Ram(0x1e00), vec![], jmp_self),
        ("work-ram", At::Work, vec![], back(&[0xea])),
        (
            "poll-ram",
            At::Rom,
            vec![],
            vec![0xa5, 0, 0xc5, 0, 0xf0, 0xfa],
        ),
        (
            "poll-ram-from-ram",
            At::Ram(0x0610),
            vec![],
            back(&[0xa5, 0]),
        ),
        // These change memory or a register every lap.
        ("count-zp", At::Rom, vec![], back(&[0xe6, 0x50])),
        ("count-x", At::Rom, vec![], back(&[0xe8])),
        (
            "self-modify",
            At::Ram(0x0620),
            vec![],
            back(&[0xee, 0x24, 0x06, 0xa9, 0x00]),
        ),
        ("push-pull", At::Rom, vec![], back(&[0x48, 0x68])),
        ("push-only", At::Rom, vec![], back(&[0x08])),
        ("call", At::Rom, vec![], back(&[0x20, 0x00, 0xe0])),
        ("toggle-flag", At::Rom, vec![], back(&[0x2a, 0x6a])),
        ("same-write", At::Rom, vec![], back(&[0x85, 0x51])),
        // These read something that can change without a write.
        ("poll-status", At::Rom, vec![], back(&[0x2c, 2, 0x20])),
        (
            "poll-status-mirror",
            At::Rom,
            vec![],
            back(&[0xad, 0xf2, 0x3f, 0x85, 0x52]),
        ),
        (
            "poll-open-port",
            At::Rom,
            vec![],
            back(&[0xad, 0, 0x20, 0x85, 0x53]),
        ),
        (
            "poll-apu",
            At::Rom,
            vec![],
            back(&[0xad, 0x15, 0x40, 0x85, 0x54]),
        ),
        (
            "poll-pad",
            At::Rom,
            vec![],
            back(&[0xad, 0x16, 0x40, 0x85, 0x55]),
        ),
        ("poll-open-bus", At::Rom, vec![], back(&[0xad, 0, 0x50])),
        ("poll-data", At::Rom, vec![], back(&[0xad, 7, 0x20])),
        (
            "poll-oam",
            At::Rom,
            vec![],
            back(&[0xad, 4, 0x20, 0x85, 0x56]),
        ),
        (
            "hidden-status",
            At::Rom,
            vec![0xa2, 0x10],
            back(&[0xbd, 0xf2, 0x1f]),
        ),
        (
            "hidden-dummy",
            At::Rom,
            vec![0xa2, 0x10],
            back(&[0xbd, 0xf2, 0x20]),
        ),
        // An interrupt may return into a lap that began before it.
        (
            "two-exits",
            At::Rom,
            vec![],
            back(&[0xa5, 0, 0x4a, 0x90, 2, 0xea, 0xea]),
        ),
        ("long", At::Rom, vec![], back(&[0xea; 300])),
    ]
}

/// Run each body without interrupts, with NMI, a frame interrupt and sample DMA,
/// and with an interrupt that stays masked. Start it on three adjacent cycles.
fn waits() -> Vec<Scenario> {
    let mut all = vec![];
    for (name, at, setup, body) in bodies() {
        for (source, nmi, irq, dmc) in [
            ("none", false, false, false),
            ("nmi", true, false, false),
            ("irq", false, true, false),
            ("dmc", true, false, true),
            ("all", true, true, true),
            ("masked", true, false, false),
        ] {
            for slide in 0..3u64 {
                let mut cart = Cart::new();
                cart.write(0xe000, &[0x60]);
                let mut a = Asm::boot(0x8000);
                prologue(&mut a, !irq);
                a.until(29_900);
                a.poke(0x2000, if nmi { 0x80 } else { 0 });
                a.poke(0x2001, if slide == 1 { 0x1e } else { 0 });
                if dmc {
                    a.poke(0x4010, 0x4d).poke(0x4013, 1).poke(0x4015, 0x10);
                }
                // Handlers and sample fetches delay all three slides equally.
                a.until(vblank(1) + 400 + slide);
                // Leave I set in the masked case while the line stays high.
                if source != "masked" {
                    a.i(&[0x58]);
                } else {
                    a.poke(0x4017, 0);
                }
                a.raw(&setup);
                let base = match at {
                    At::Rom => a.pc(),
                    At::Ram(addr) => addr,
                    At::Work => 0x6000,
                };
                let [lo, hi] = base.to_le_bytes();
                let mut code = body.clone();
                let n = code.len();
                if code.ends_with(b"@@") {
                    code[n - 2] = lo;
                    code[n - 1] = hi;
                }
                match at {
                    At::Rom => {
                        a.raw(&code);
                        park(&mut a); // a poll can end
                    }
                    At::Ram(_) | At::Work => {
                        // Copy the loop, then jump to it.
                        for (i, byte) in code.iter().enumerate() {
                            a.poke(base + i as u16, *byte);
                        }
                        a.i(&[0xa9, 0]);
                        a.i(&[0x4c, lo, hi]);
                    }
                }
                cart.place(a);
                all.push(Scenario::new(
                    format!("wait-{name}-{source}-{slide}"),
                    &cart,
                    6,
                ));
            }
        }
    }
    all
}

/// Without work RAM, $6000 repeats the last byte on the bus.
fn absent_ram() -> Vec<Scenario> {
    let mut cart = Cart::new();
    cart.board = Board::NoWorkRam;
    let mut a = Asm::boot(0x8000);
    prologue(&mut a, true);
    for (i, code) in [
        vec![0xadu8, 0x12, 0x60],
        vec![0xad, 0xff, 0x7f],
        vec![0x8d, 0, 0x60, 0xad, 0, 0x60],
        vec![0xa2, 0x20, 0xbd, 0xf0, 0x60],
        vec![
            0xa0, 0x20, 0xa9, 0xf0, 0x85, 0x30, 0xa9, 0x60, 0x85, 0x31, 0xb1, 0x30,
        ],
        vec![0xad, 0x15, 0x40, 0xad, 0x18, 0x40],
        vec![0xad, 0x16, 0x40, 0xad, 0x34, 0x50],
    ]
    .into_iter()
    .enumerate()
    {
        a.raw(&code).raw(&[0x8d, i as u8, 3]);
    }
    // The last operand byte is $60, so open bus decodes as RTS at $6000.
    a.raw(&[0x20, 0, 0x60, 0xe6, 0x44]);
    park(&mut a);
    cart.place(a);
    vec![Scenario::new("absent-ram", &cart, 3)]
}

#[test]
fn waits_end_on_the_same_cycle() {
    let mut ends = BTreeSet::new();
    for (s, pictures) in run("waits", waits()) {
        let last = pictures.last().unwrap();
        let last = last.as_ref().unwrap_or_else(|e| panic!("{}: {e}", s.name));
        ends.insert((last.cycles, last.pc));
    }
    assert!(ends.len() >= 50, "only {} distinct ends", ends.len());
}

#[test]
fn a_board_without_work_ram_reads_open_bus() {
    let (_, pictures) = run("absent-ram", absent_ram()).remove(0);
    let ram = &pictures.last().unwrap().as_ref().unwrap().ram;
    assert_eq!(ram[0x300..0x303], [0x60, 0x7f, 0x60]);
    assert_eq!(
        ram[0x44], 0,
        "$44 powers on as $FF. RTS from open bus increments it."
    );
}
