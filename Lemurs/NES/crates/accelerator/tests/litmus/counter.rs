//! The MMC3 scanline counter against a beam that begins to render.
use crate::asm::Asm;
use crate::cart::{Board, Cart, IRQ_COUNT, Scenario};
use crate::interrupts::{park, prologue, vblank};
use crate::regions::{cycle_of, on};
use crate::run;
use lemurs_nes_accelerator::Region::{self, Pal};
use std::collections::BTreeSet;

/// Where the handler leaves X, which counts cycles in pairs.
const LATE: u8 = 0x10;

/// An MMC3 whose handler notes X and then allows no second interrupt.
fn cartridge() -> Cart {
    let mut cart = Cart::new();
    cart.board = Board::Mmc3;
    let mut handler = Asm::boot(0xf200);
    // STX late, STA $E000, INC count, RTI.
    let code = [0x86, LATE, 0x8d, 0x00, 0xe0, 0xe6, IRQ_COUNT, 0x40];
    handler.label("irq").raw(&code);
    let labels = cart.place(handler);
    cart.write(0xfffe, &labels["irq"].to_le_bytes());
    cart
}

/// Hold A12 high through $2006. The first clock of the counter interrupts.
fn arm(a: &mut Asm) {
    a.poke(0x2006, 0x10).poke(0x2006, 0);
    a.poke(0xe000, 0)
        .poke(0xc000, 0)
        .poke(0xc001, 0)
        .poke(0xe001, 0);
    a.i(&[0x58]).i(&[0xa2, 0]); // CLI, LDX #0
}

/// Turn rendering on during the sprite fetches of a line with the cartridge
/// interrupt ready, while a sample plays. Rendering stopped earlier on lines with
/// eight tall sprites, so the unit under the beam still holds one of their tiles.
/// The sample fetch is what makes an engine ask for the next interrupt right then.
fn begin_to_render(line: u64, phase: u64, dots: i64) -> Scenario {
    let mut cart = cartridge();
    let mut a = Asm::boot(0x8000);
    prologue(&mut a, true);
    // Choose the cycle on which the sample fetches fall.
    a.poke(0x4010, 0x40).poke(0x4012, 0).poke(0x4013, 1);
    a.until(30_000 + 428 * phase);
    a.poke(0x4010, 0x4f);
    a.until(vblank(4) + 20);
    a.poke(0x2003, 0);
    for i in 0..64u8 {
        // The first tile comes from the high pattern table and the last from the low one.
        let y = if i < 8 { line as u8 - 4 } else { 0xf8 };
        for byte in [y, if i == 7 { 2 } else { 3 }, 0, i.wrapping_mul(8)] {
            a.poke(0x2004, byte);
        }
    }
    a.poke(0x2000, 0x20);
    a.i(&[0xad, 0x02, 0x20]); // LDA $2002
    a.poke(0x2005, 0).poke(0x2005, 0).poke(0x2001, 0x1e);
    // Picture five starts on dot 446,709. A store takes six cycles to land.
    let store = |line: u64, dot: i64| (446_709 + 341 * line as i64 + dot) as u64 / 3 - 6;
    a.until(store(line, 71));
    a.poke(0x2001, 0);
    a.i(&[0xad, 0x02, 0x20]);
    arm(&mut a);
    let on = (store(line + 12, 260) as i64 + dots) as u64;
    a.until(on - 480);
    a.poke(0x4015, 0x10);
    a.until(on);
    a.poke(0x2001, 0x1e);
    for _ in 0..200 {
        a.i(&[0xe8]); // INX
    }
    a.i(&[0x78]); // SEI
    a.poke(0x4015, 0);
    park(&mut a);
    cart.place(a);
    Scenario::new(format!("render-{line}-{phase}-{dots}"), &cart, 7)
}

#[test]
fn rendering_that_begins_inside_a_sprite_fetch_keeps_the_mapper_interrupt() {
    let scenarios = [(100, 120), (101, 51), (103, 62), (104, 209)]
        .into_iter()
        .flat_map(|(line, phase)| (-20..=4).map(move |cycles| begin_to_render(line, phase, cycles)))
        .collect();
    let runs = run("mapper-interrupts", scenarios);
    // Each cartridge gets one interrupt. The write decides whether it comes on
    // the same line or on the next one, 113 cycles later.
    let late: BTreeSet<_> = runs
        .iter()
        .map(|(_, run)| {
            let ram = &run[6].as_ref().unwrap().ram;
            assert_eq!(ram[usize::from(IRQ_COUNT)], 1);
            ram[usize::from(LATE)]
        })
        .collect();
    assert!(late.contains(&1) && late.contains(&57), "{late:?}");
}

/// Count cycles in X until the interrupt, on an MC-ACC. It counts the falls of A12.
fn on_mc_acc(region: Region, name: String, mut cart: Cart, mut a: Asm) -> Scenario {
    for _ in 0..200 {
        a.i(&[0xe8]); // INX
    }
    park(&mut a);
    cart.place(a);
    let mut s = on(region, Scenario::new(name, &cart, 5));
    s.rom[8] = 3 << 4; // the submapper
    s
}

/// Turn rendering on inside a line while A12 is high. It falls on the next address.
/// Only on PAL can the CPU go on before that.
fn begin_with_a12_high(line: u64, cycle: u64) -> Scenario {
    let mut a = Asm::boot(0x8000);
    prologue(&mut a, true);
    let store = cycle_of(Pal, 2, line, 40) + cycle;
    a.until(store - 100);
    arm(&mut a);
    a.until(store);
    a.poke(0x2001, 0x1e);
    on_mc_acc(Pal, format!("begin-{line}-{cycle}"), cartridge(), a)
}

/// Move the background to the low pattern table inside a line. Between the two pattern
/// addresses of a tile, A12 falls on the second one and not on the tile that follows.
/// The ninth fall since $C001 interrupts, which mostly is the first one after the move.
fn lower_the_background(region: Region, line: u64, cycle: u64) -> Scenario {
    let mut a = Asm::boot(0x8000);
    prologue(&mut a, true);
    a.until(cycle_of(region, 2, 250, 0));
    a.poke(0x2000, 0x10).poke(0x2005, 0).poke(0x2005, 0);
    a.poke(0x2001, 0x1e);
    let store = cycle_of(region, 3, line, 40) + cycle;
    a.until(store - 60);
    a.poke(0xe000, 0).poke(0xc000, 1).poke(0xe001, 0);
    a.i(&[0x58]).i(&[0xa2, 0]).i(&[0xa9, 0]); // CLI, LDX #0, LDA #0
    // Eight tiles take 64 dots.
    a.until(store - if region == Pal { 20 } else { 21 });
    a.i(&[0x8d, 0x01, 0xc0]); // STA $C001
    a.until(store);
    a.i(&[0x8d, 0x00, 0x20]); // STA $2000
    on_mc_acc(region, format!("lower-{line}-{cycle}"), cartridge(), a)
}

#[test]
fn an_mc_acc_interrupts_when_a12_falls_inside_a_tile() {
    // Five PAL cycles take 16 dots. On 16 lines they meet a tile in every way.
    let positions = (100..116).flat_map(|line| (0..5).map(move |cycle| (line, cycle)));
    let mut scenarios = vec![];
    for (line, cycle) in positions {
        scenarios.push(begin_with_a12_high(line, cycle));
        scenarios.extend(Region::ALL.map(|region| lower_the_background(region, line, cycle)));
    }
    let mut interrupts = 0;
    for (s, run) in run("mc-acc-falls", scenarios) {
        let ram = &run[4].as_ref().unwrap().ram;
        let [count, late] = [IRQ_COUNT, LATE].map(|cell| ram[usize::from(cell)]);
        assert!(late < 4, "{}: {late} INX", s.name);
        interrupts += u32::from(count);
    }
    assert!(interrupts > 200, "only {interrupts}");
}
