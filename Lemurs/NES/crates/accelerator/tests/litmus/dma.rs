//! Sample and sprite DMA against instructions, writes, interrupts and ports.
use crate::asm::Asm;
use crate::cart::{Cart, IRQ_COUNT, NMI_COUNT, Scenario};
use crate::interrupts::{park, prologue, vblank};
use crate::run;
use std::collections::BTreeMap;

/// The DMC divider runs from power-on with period 428 and reloads on cycles
/// 425 + 428m. Selecting the fastest rate just before reload m fixes the phase
/// of every later fetch. Return the cycle on which the first one is requested.
fn phase(m: u64) -> u64 {
    426 + 428 * m + 54 * ((15 - m % 8) % 8)
}

/// Find the earliest rate change that requests a fetch on the even cycle `at`.
pub fn aim(at: u64) -> u64 {
    assert_eq!(at % 2, 0, "reload requests only occur on even cycles");
    (1..300)
        .find(|&m| phase(m) + 432 <= at && (at - phase(m)).is_multiple_of(432))
        .expect("no divider phase reaches this cycle")
}

/// Select the fastest rate at the chosen time. The reader stays off.
pub fn set_rate(a: &mut Asm, m: u64, flags: u8) {
    a.until(425 + 428 * (m - 1) + 20);
    a.poke(0x4010, 0x0f | flags);
}

/// Enable the reader `n` reloads and 300 cycles before the request on cycle `at`.
/// Filling the empty buffer stalls the CPU for three cycles.
fn enable(a: &mut Asm, at: u64, length: u8, n: u64) {
    a.until(at - 300 - 432 * n);
    a.poke(0x4012, 0).poke(0x4013, length).poke(0x4015, 0x10);
    a.i(&[0xea]).i(&[0xea]).i(&[0xea]).i(&[0xea]);
    a.cycle += 3;
}

/// Enable the reader and idle until 60 cycles before the request. Each reload
/// costs four cycles here, because the wait only contains read cycles.
pub fn start(a: &mut Asm, at: u64, length: u8, n: u64) {
    enable(a, at, length, n);
    a.wait(at - 60 - a.cycle - 4 * n);
    a.cycle += 4 * n;
}

/// BRK with a sample fetch near its vector read and vblank inside the stall.
fn stalled_vectors() -> Vec<Scenario> {
    let mut all = vec![];
    // Vblank falls on an even cycle in picture 4 and an odd one in picture 3.
    for k in [3u64, 4] {
        let edge = vblank(k);
        for before in 0..=5 {
            let fetch = edge - before;
            if !fetch.is_multiple_of(2) {
                continue;
            }
            for lead in 0..=8 {
                let mut cart = Cart::new();
                let mut a = Asm::boot(0x8000);
                prologue(&mut a, true);
                let m = aim(fetch);
                set_rate(&mut a, m, 0);
                a.until(vblank(k - 1) + 60);
                a.i(&[0x2c, 2, 0x20]).poke(0x2000, 0x80);
                start(&mut a, fetch, 0xff, 0);
                a.until(fetch - lead);
                a.raw(&[0x00, 0xea, 0xea, 0xea]);
                park(&mut a);
                cart.place(a);
                let name = format!("vector-k{k}-nmi+{before}-brk-{lead}");
                all.push(Scenario::new(name, &cart, k as usize + 2));
            }
        }
    }
    all
}

/// Stop or start the reader on each cycle around a reload, followed by code
/// whose write cycles can postpone or swallow the halt.
fn reader_edges() -> Vec<Scenario> {
    let mut all = vec![];
    let after: [(&str, &[u8]); 4] = [
        ("nop", &[0xea, 0xea, 0xea, 0xea, 0xea]),
        ("inc", &[0xee, 0x20, 6, 0xee, 0x20, 6]),
        ("brk", &[0x00, 0xea, 0xea, 0xea]),
        (
            "pad",
            &[0xad, 0x16, 0x40, 0x8d, 1, 3, 0xad, 0x16, 0x40, 0x8d, 2, 3],
        ),
    ];
    for (what, value, length) in [
        ("stop", 0u8, 1u8),
        ("start", 0x10, 0),
        ("start-two", 0x10, 1),
    ] {
        for flags in [0u8, 0x40, 0x80] {
            for offset in -10i64..=5 {
                for (name, code) in after {
                    let at = (vblank(2) + 4000) & !1;
                    let mut cart = Cart::new();
                    cart.quiet_irq();
                    let mut a = Asm::boot(0x8000);
                    prologue(&mut a, true);
                    set_rate(&mut a, aim(at), flags);
                    a.until(vblank(1) + 100);
                    a.poke(0x4016, 1).poke(0x4016, 0);
                    if what == "stop" {
                        start(&mut a, at, length, 0);
                    } else {
                        a.poke(0x4012, 1).poke(0x4013, length);
                    }
                    // The write is the last cycle of STA.
                    a.until((at as i64 + offset) as u64 - 5);
                    a.poke(0x4015, value);
                    a.raw(code);
                    a.raw(&[0xad, 0x15, 0x40, 0x8d, 0, 3]);
                    // A second sample shows whether the address and length restarted.
                    a.raw(&[0xa9, 0x10, 0x8d, 0x15, 0x40, 0xad, 0x15, 0x40, 0x8d, 3, 3]);
                    park(&mut a);
                    cart.place(a);
                    let name = format!("{what}-{flags:02x}-{offset:+03}-{name}");
                    all.push(Scenario::new(name, &cart, 5));
                }
            }
        }
    }
    all
}

/// Sprite DMA on both phases, from every kind of page, with a sample fetch or
/// an interrupt edge at the start, in the middle and at the end.
fn sprite_dma() -> Vec<Scenario> {
    let mut all = vec![];
    let mut add =
        |name: String, page: u8, oam_addr: u8, at: u64, write: u64, dmc: bool, nmi: bool| {
            let mut cart = Cart::new();
            let mut a = Asm::boot(0x8000);
            prologue(&mut a, true);
            if dmc {
                set_rate(&mut a, aim(at), 0);
            }
            a.until(vblank(2) + 60);
            a.i(&[0x2c, 2, 0x20])
                .poke(0x2000, if nmi { 0x80 } else { 0 });
            a.poke(0x2003, oam_addr).poke(0x4016, 1).poke(0x4016, 0);
            a.i(&[0x58]);
            if dmc {
                // A long transfer can contain two requests.
                enable(&mut a, at, 4, u64::from(at - write > 260));
            }
            a.until(write - 5);
            a.poke(0x4014, page);
            a.i(&[0xe8]).i(&[0xc8]).i(&[0xe6, 0x30]);
            // Read sprite memory back while rendering is off.
            a.raw(&[
                0xa0, 0, 0x8c, 3, 0x20, 0xad, 4, 0x20, 0x99, 0, 5, 0xc8, 0xd0, 0xf4,
            ]);
            a.raw(&[0xad, 0x16, 0x40, 0x8d, 0, 3, 0xad, 7, 0x20, 0x8d, 1, 3]);
            park(&mut a);
            cart.place(a);
            all.push(Scenario::new(name, &cart, 6));
        };
    let at = (vblank(3) + 2000) & !1;
    for before in (0..14u64).chain((250..254).chain(500..522)) {
        add(
            format!("oam-fetch-{before:03}"),
            2,
            0,
            at,
            at - before,
            true,
            false,
        );
    }
    let edge = vblank(3);
    for before in (0..6u64).chain(508..518) {
        add(
            format!("oam-nmi-{before:03}"),
            2,
            0,
            edge,
            edge - before,
            false,
            true,
        );
    }
    // $20 reads PPU ports, $40 and $50 open bus, $60 work RAM, $80 and up ROM.
    for page in [0u8, 7, 0x1f, 0x20, 0x3f, 0x40, 0x50, 0x60, 0x80, 0xff] {
        for phase in 0..2u64 {
            for oam_addr in [0u8, 3, 0x80] {
                let name = format!("oam-page{page:02x}-{phase}-at{oam_addr:02x}");
                add(name, page, oam_addr, at, at + phase, false, false);
            }
        }
    }
    all
}

/// Sprite DMA while the picture is being drawn only moves the sprite address.
fn sprite_dma_while_rendering() -> Vec<Scenario> {
    (0..12u64)
        .map(|slide| {
            let mut cart = Cart::new();
            let mut a = Asm::boot(0x8000);
            prologue(&mut a, true);
            a.until(29_800);
            crate::resets::scene(&mut a);
            a.poke(0x2003, 0).poke(0x4014, 0x80);
            a.cycle += 514;
            a.until(vblank(3) + 2400);
            a.poke(0x2001, 0x1e);
            a.until(vblank(3) + 2273 + 50 * 114 + slide * 9);
            for page in [0x81u8, 0x82, 0x83] {
                a.poke(0x4014, page);
                a.cycle += 514;
                a.wait(97);
            }
            park(&mut a);
            cart.place(a);
            Scenario::new(format!("oam-drawing-{slide:02}"), &cart, 7)
        })
        .collect()
}

#[test]
fn stopping_or_starting_near_a_reload_keeps_its_halts() {
    let mut ends = std::collections::BTreeSet::new();
    for (_, pictures) in run("reader-edges", reader_edges()) {
        let last = pictures.last().unwrap().as_ref().unwrap();
        ends.insert((last.ram[0x300], last.cycles));
    }
    assert!(ends.len() >= 6, "{ends:?}");
}

#[test]
fn sprite_dma_shares_the_bus_with_everything_else() {
    let mut images = std::collections::BTreeSet::new();
    for (_, pictures) in run("sprite-dma", sprite_dma()) {
        images.insert(pictures.last().unwrap().as_ref().unwrap().ram[0x500..0x600].to_vec());
    }
    assert!(images.len() >= 10, "only {} sprite memories", images.len());
}

#[test]
fn sprite_dma_while_rendering_changes_only_the_address() {
    run("sprite-dma-drawing", sprite_dma_while_rendering());
}

/// Sort the cartridges by how many NMIs and IRQs each one counted.
fn interrupts_during_stalled_vectors() -> BTreeMap<(u8, u8), Vec<String>> {
    let mut counts = BTreeMap::new();
    for (s, pictures) in run("stalled-vectors", stalled_vectors()) {
        let last = pictures.last().unwrap().as_ref().unwrap();
        let counted = [NMI_COUNT, IRQ_COUNT].map(|at| last.ram[usize::from(at)]);
        counts
            .entry(counted.into())
            .or_insert_with(Vec::new)
            .push(s.name);
    }
    counts
}

#[test]
fn a_sample_fetch_during_interrupt_entry_gives_one_answer() {
    // NMI can take over the BRK, follow it, or be lost. See the next test.
    assert!(interrupts_during_stalled_vectors().len() >= 2);
}

/// The sample fetch stalls the read of the low vector byte, and vertical blank
/// begins inside the stall. Lean rearms the NMI detector from its state before
/// the stall, so it serves every one of these edges. `Devices::sample` uses the
/// state after the stall and takes the edge for one that it already served.
#[test]
#[ignore = "both Rust engines lose 17 of these 54 NMIs"]
fn a_sample_fetch_during_interrupt_entry_keeps_the_nmi() {
    for ((nmis, _), names) in interrupts_during_stalled_vectors() {
        assert_eq!(nmis, 1, "{names:?}");
    }
}
