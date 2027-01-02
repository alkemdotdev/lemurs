//! An original cartridge that measures an emulator's colors and start. It
//! shows one flat color per vertical interrupt and logs the pad it reads.
//! No commercial data is involved.

/// Work RAM page that the program never touches.
pub const UNTOUCHED: std::ops::Range<usize> = 0x700..0x800;
/// The pad that each of the first 256 interrupts read, one byte each.
pub const LOG: std::ops::Range<usize> = 0x300..0x400;
/// Low and high byte of the number of interrupts so far.
pub const COUNT: [usize; 2] = [0, 1];

const RESET: &[u8] = &[
    0x78, 0xd8, // SEI, CLD
    0xa2, 0xff, 0x9a, // LDX #$ff, TXS
    0xa9, 0x00, 0x8d, 0x00, 0x20, // rendering and interrupts off
    0x8d, 0x01, 0x20, 0x8d, 0x10, 0x40, //
    0x85, 0x00, 0x85, 0x01, // count = 0
    0xa9, 0x40, 0x8d, 0x17, 0x40, // no frame IRQ
    0x2c, 0x02, 0x20, // wait for two vertical blanks, like most games
    0x2c, 0x02, 0x20, 0x10, 0xfb, //
    0x2c, 0x02, 0x20, 0x10, 0xfb, //
    0xa9, 0x80, 0x8d, 0x00, 0x20, // enable interrupts
    0x4c, 0x2b, 0x80, // $802b: JMP $802b
];

const NMI: &[u8] = &[
    0x2c, 0x02, 0x20, // BIT $2002
    0xa9, 0x3f, 0x8d, 0x06, 0x20, 0xa9, 0x00, 0x8d, 0x06, 0x20, // $3f00
    0xa5, 0x00, 0x29, 0x3f, 0x8d, 0x07, 0x20, // backdrop = count & 63
    0xa9, 0x00, 0x8d, 0x06, 0x20, 0x8d, 0x06, 0x20, // address 0
    0xa5, 0x01, 0x4a, 0xa5, 0x00, 0x6a, // count >> 1, bit 8 first
    0x29, 0xe0, 0x09, 0x08, 0x8d, 0x01, 0x20, // emphasis = count >> 6 & 7
    0xa9, 0x01, 0x8d, 0x16, 0x40, 0xa9, 0x00, 0x8d, 0x16, 0x40, // strobe
    0xa2, 0x08, // eight buttons
    0xad, 0x16, 0x40, 0x4a, 0x26, 0x02, 0xca, 0xd0, 0xf7, // into $02
    0xa5, 0x01, 0xd0, 0x07, // log 256 entries only
    0xa6, 0x00, 0xa5, 0x02, 0x9d, 0x00, 0x03, //
    0xe6, 0x00, 0xd0, 0x02, 0xe6, 0x01, 0x40, // count += 1, RTI
];

/// NROM-256 with empty patterns, so every pixel shows the backdrop.
pub fn markers() -> Vec<u8> {
    let mut image = vec![0; 16 + 32768 + 8192];
    image[..6].copy_from_slice(b"NES\x1a\x02\x01");
    let prg = &mut image[16..16 + 32768];
    prg[..RESET.len()].copy_from_slice(RESET);
    prg[0x100..0x100 + NMI.len()].copy_from_slice(NMI);
    prg[0x200] = 0x40; // RTI
    prg[0x7ffa..].copy_from_slice(&[0x00, 0x81, 0x00, 0x80, 0x00, 0x82]);
    image
}

/// How many interrupts the cartridge has served.
pub fn count(ram: &[u8]) -> u32 {
    COUNT
        .iter()
        .rev()
        .fold(0, |n, &at| n << 8 | u32::from(ram[at]))
}

/// The pad that an interrupt read. The program shifts button A in first.
pub fn logged(ram: &[u8], interrupt: usize) -> u8 {
    ram[LOG][interrupt].reverse_bits()
}

#[cfg(test)]
mod tests {
    use super::*;
    use lemurs_nes_accelerator::Machine;

    #[test]
    fn each_interrupt_shows_the_next_color_and_logs_its_pad() {
        let mut machine = Machine::load(&markers()).unwrap();
        let start = *machine.ram();
        for frame in 0..600u32 {
            let shown = machine.run_frame([frame as u8 & 15, 0]).unwrap();
            let count = count(shown.ram);
            if count == 0 {
                continue;
            }
            let last = count - 1;
            assert!(shown.colors.iter().all(|&c| u32::from(c) == last & 63));
            assert!(
                shown
                    .emphasis
                    .iter()
                    .all(|&e| u32::from(e) == last >> 6 & 7)
            );
            if last < 256 {
                assert_eq!(logged(shown.ram, last as usize), frame as u8 & 15);
            }
            assert_eq!(shown.ram[UNTOUCHED], start[UNTOUCHED]);
        }
        assert!(count(machine.ram()) > 590);
    }
}
