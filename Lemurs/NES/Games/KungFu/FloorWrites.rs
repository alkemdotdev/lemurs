//! Execute the US floor routines on the scalar CPU. check_floor.py pins the PRG.
//! Each call starts from synthetic RAM. Stop before RTS, with no NMI or DMA.
#![forbid(unsafe_code)]

#[path = "../../crates/accelerator/src/cpu.rs"]
#[allow(dead_code)]
mod cpu;

use cpu::Cpu;
use std::io::Read;

struct Bus {
    prg: [u8; 32768],
    ram: [u8; 2048],
    writes: Vec<(u16, u8)>,
}

impl cpu::Bus for Bus {
    fn read(&mut self, address: u16) -> u8 {
        match address {
            0..=0x1fff => self.ram[usize::from(address & 0x7ff)],
            0x8000.. => self.prg[usize::from(address - 0x8000)],
            _ => panic!("unexpected read at ${address:04X}"),
        }
    }

    fn write(&mut self, address: u16, value: u8) {
        assert!(address < 0x2000, "unexpected write at ${address:04X}");
        let offset = address & 0x7ff;
        self.ram[usize::from(offset)] = value;
        if matches!(offset, 0x55 | 0x58 | 0x59 | 0x5f) {
            self.writes.push((address, value));
        }
    }

    fn pending_nmi(&self) -> bool {
        false
    }
}

impl Bus {
    fn run(&mut self, start: u16, stop: u16) {
        let mut cpu = Cpu {
            pc: start,
            a: 0,
            x: 0,
            y: 0,
            p: 0x24,
            sp: 0xfd,
        };
        self.writes.clear();
        for _ in 0..10000 {
            if cpu.pc == stop {
                return;
            }
            cpu.step(self).expect("scalar instruction");
        }
        panic!(
            "from ${start:04X}, expected ${stop:04X}, reached ${:04X}",
            cpu.pc
        );
    }

    fn clears(&mut self) {
        for warm in [false, true] {
            self.ram.fill(0xa5);
            self.ram[0x51f] = if warm { 0x5a } else { 0 };
            self.run(0x826e, 0x82af);
            assert_eq!(self.writes, [(0x5f, 0), (0x59, 0), (0x58, 0), (0x55, 0)]);
            assert_eq!(self.ram[0x510], if warm { 0xa5 } else { 0 });
        }
        self.ram.fill(0xa5);
        self.run(0x84f0, 0x8513);
        assert!(self.writes.is_empty(), "room setup wrote {:?}", self.writes);
    }

    fn load(&mut self, player: u8, floor: u8, lap: u8) {
        self.ram.fill(0xa5);
        self.ram[0x55] = player;
        self.ram[0x58 + usize::from(player)] = floor;
        self.ram[0x56 + usize::from(player)] = lap;
        self.run(0x8522, 0x8534);
        assert_eq!(
            self.writes,
            [(0x5f, floor)],
            "load player {player}, lap {lap}, floor {floor}"
        );
        assert_eq!(self.ram[0x5e], lap);
        assert_eq!(self.ram[0xbe], lap.min(3));
    }

    // An injected player number outside the two normal choices. Without a bound
    // the very same INC instruction can change the loaded floor directly.
    fn bad_selector(&mut self) {
        self.ram.fill(0);
        self.ram[0x55] = 7;
        self.ram[0x5f] = 2;
        self.run(0x8c3c, 0x88cd);
        assert_eq!(self.writes, [(0x5f, 2), (0x5f, 3)]);
        assert_eq!(self.ram[0x58..=0x59], [0, 0]);
    }

    fn advance(&mut self, player: u8, floor: u8, timers: u16) {
        self.ram.fill(0xa5);
        self.ram[0x55] = player;
        let saved = 0x58 + u16::from(player);
        self.ram[usize::from(saved)] = floor;
        self.ram[0x5f] = floor;
        [self.ram[0x38], self.ram[0x39]] = timers.to_le_bytes();
        if timers != 0 {
            self.run(0x8c3c, 0x8c1b);
            assert!(
                self.writes.is_empty(),
                "player {player}, floor {floor}, timers {timers:04X}: {:?}",
                self.writes
            );
            return;
        }
        self.run(0x8c3c, 0x88cd);
        // The NMOS increment writes both the original value and the result.
        let mut expected = vec![(saved, floor), (saved, floor + 1)];
        if floor == 4 {
            expected.push((saved, 0));
        }
        assert_eq!(self.writes, expected, "player {player}, floor {floor}");
        assert_eq!(self.ram[0x51], [1, 5, 1, 5, 6][usize::from(floor)]);
        assert_eq!(self.ram[0x5f], floor);
    }
}

fn main() {
    let mut bus = Bus {
        prg: [0; 32768],
        ram: [0; 2048],
        writes: Vec::new(),
    };
    std::io::stdin()
        .read_exact(&mut bus.prg)
        .expect("32 KiB US PRG");
    bus.clears();
    bus.bad_selector();
    for player in 0..2 {
        for floor in 0..5 {
            for lap in 0..=u8::MAX {
                bus.load(player, floor, lap);
            }
            for timers in 0..=u16::MAX {
                bus.advance(player, floor, timers);
            }
        }
    }
    println!(
        "2 reset paths, 1 room clear, 1 invalid selector, 2,560 loads and 655,360 tally calls matched."
    );
}
