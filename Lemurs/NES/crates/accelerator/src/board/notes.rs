//! What a tool can learn about a board from outside. See `watch.rs`.
use super::{
    Board,
    table::{self, Access, Map, Memory, Slot},
};
use crate::watch::Effect;

/// The part, its port and the value.
pub type Message = (u8, u32, u32);

impl Board {
    pub(crate) fn watch(&mut self) {
        self.notes = Some(Box::default());
        // Even a read of memory gets a note if nothing answers.
        self.hooks.plain_reads = false;
    }

    /// The byte behind a CPU address, or nothing for an open bus.
    pub(crate) fn mapped_byte(&self, addr: u16) -> Option<u8> {
        let slot = self.map.cpu[usize::from(addr.checked_sub(0x4000)?) >> 11];
        (slot.0 != 0).then(|| self.chip_read(slot, addr & 0x7ff))
    }

    #[cold]
    pub(super) fn note_write(&mut self, addr: u16, value: u8) {
        let taken = self.map.cpu[usize::from(addr - 0x4000) >> 11].writable();
        let rom = self.mapped_byte(addr).unwrap_or(!value);
        if let Some(notes) = self.notes.as_deref_mut().filter(|_| !taken) {
            notes.write(addr, value, rom);
        }
    }

    #[cold]
    pub(super) fn note_read(&mut self, addr: u16, mapped: u8, open: u8, cycle: u64) {
        let answered = self.hooks.reads && self.reply(addr, mapped, open, cycle).is_some();
        if answered || self.mapped_byte(addr).is_some() {
            return;
        }
        let region = usize::from(addr >= 0x6000) + usize::from(addr >= 0x8000);
        if let Some(notes) = &mut self.notes {
            notes.open_reads[region] = notes.open_reads[region].saturating_add(1);
        }
    }

    pub(crate) fn note_late_write(&mut self) {
        if let Some(notes) = &mut self.notes {
            notes.late_video_writes = notes.late_video_writes.saturating_add(1);
        }
    }

    #[cold]
    pub(super) fn note_pattern_write(&mut self, addr: u16) {
        let lost = !self.ppu_slot(addr).writable();
        if let Some(notes) = &mut self.notes {
            notes.pattern_writes = notes.pattern_writes.saturating_add(1);
            notes.pattern_writes_lost += u32::from(lost);
        }
    }

    /// Place the windows again in endless chips, which shows where a bank number
    /// points before it wraps.
    #[cold]
    pub(super) fn note_banks(&mut self, maps: u8) {
        let Some(mut notes) = self.notes.take() else {
            return;
        };
        let core = self.core.in_endless_chips();
        let mut map = Map::default();
        if maps & table::CPU != 0 {
            (self.wiring.cpu)(&core, &mut map);
            let size = self.core.size(Memory::Prg);
            let past = furthest(&map.cpu, &[Memory::Prg]) > size;
            notes.past_program = notes.past_program.saturating_add(u32::from(past));
        }
        if maps & table::PPU != 0 {
            (self.wiring.ppu)(&core, &mut map);
            let size = self
                .core
                .size(Memory::Chr)
                .max(self.core.size(Memory::ChrRam));
            let end = furthest(&map.ppu[..8], &[Memory::Chr, Memory::ChrRam]);
            notes.past_patterns = notes.past_patterns.saturating_add(u32::from(end > size));
            notes.patterns_end = notes.patterns_end.max(end as u32);
        }
        self.notes = Some(notes);
    }

    pub(crate) fn fill_name_tables(&mut self, value: u8) {
        self.chips.bytes[Memory::Names as usize].fill(value);
    }

    pub(crate) fn disturb_name_table(&mut self, page: usize) {
        let pages = self.chips.bytes[Memory::Names as usize].chunks_mut(1024);
        pages
            .skip(page)
            .take(1)
            .flatten()
            .for_each(|byte| *byte ^= 0xff);
    }

    /// What a write would change. The board stays as it is, except that memory
    /// which the mapper chip writes itself keeps the byte.
    pub(crate) fn effect(&mut self, addr: u16, value: u8) -> Effect {
        let Some(write) = self
            .wiring
            .write
            .filter(|_| addr >= self.wiring.writes_from)
        else {
            return Effect::default();
        };
        let (core, parts) = (self.core, self.parts.clone());
        let versions = self.chips.versions();
        self.parts.sent = None;
        let x = Access {
            cycle: 1 << 20,
            ..self.access(addr, value, 0)
        };
        write(&mut self.core, &mut self.chips, &mut self.parts, &x);
        let registers = (0u8..)
            .zip(core.r.iter().zip(&self.core.r))
            .filter(|(_, (old, new))| old != new)
            .map(|(i, (_, &new))| (i, new))
            .collect();
        let effect = Effect {
            registers,
            message: self.parts.sent.map(|(part, port, v)| (part as u8, port, v)),
            stored: self.chips.versions() != versions,
        };
        (self.core, self.parts) = (core, parts);
        effect
    }
}

/// The end of the furthest bank. Banks that count from the end of the chip stay
/// where they are, so they say nothing.
fn furthest(slots: &[Slot], chips: &[Memory]) -> usize {
    let named = |slot: &&Slot| chips.iter().any(|&chip| slot.chip() == chip as usize);
    let offsets = slots.iter().filter(named).map(|slot| slot.offset());
    offsets
        .filter(|&offset| offset < table::ENDLESS / 2)
        .max()
        .map_or(0, |offset| offset + 1024)
}

#[cfg(test)]
mod tests {
    use crate::{Machine, watch::Bench};

    /// A program at the start of the last 16 KiB that runs once and then waits.
    fn image(mapper: u8, prg: u8, chr: u8, code: &[u8]) -> Vec<u8> {
        let mut rom = b"NES\x1a".to_vec();
        rom.extend([prg, chr, mapper << 4, mapper & 0xf0, 0, 0, 0, 0, 0, 0, 0, 0]);
        let size = usize::from(prg) * 16384;
        let mut program = vec![0xea; size];
        let wait = [0x4c, code.len() as u8, 0xc0];
        program[size - 16384..][..code.len()].copy_from_slice(code);
        program[size - 16384 + code.len()..][..3].copy_from_slice(&wait);
        program[size - 6..].copy_from_slice(&[0, 0xc0, 0, 0xc0, 0, 0xc0]);
        rom.extend(program);
        rom.extend(vec![0; usize::from(chr) * 8192]);
        rom
    }

    #[test]
    fn notes_list_writes_by_address_and_banks_past_the_end() {
        // LDA #$EA, STA $8000, LDA #9, STA $8001, LDA $5000
        let code = [
            0xa9, 0xea, 0x8d, 0, 0x80, 0xa9, 9, 0x8d, 1, 0x80, 0xad, 0, 0x50,
        ];
        let mut machine = Machine::load_event_driven(&image(3, 2, 4, &code)).unwrap();
        machine.watch();
        machine.run_frame([0; 2]).unwrap();
        let notes = machine.notes().unwrap();
        let first = &notes.writes[&0x8000];
        assert_eq!((first.times, first.same_as_rom), (1, 1));
        assert_eq!(notes.writes[&0x8001].values().collect::<Vec<_>>(), [9]);
        assert_eq!(notes.writes.len(), 2);
        // The ROM has four banks. A bus conflict leaves 8 of the 9.
        assert_eq!((notes.past_patterns, notes.patterns_end), (2, 0xeb * 8192));
        assert_eq!((notes.open_reads, notes.wild_steps), ([1, 0, 0], 0));
    }

    #[test]
    fn notes_change_nothing_that_the_program_sees() {
        let code = [0xa9, 1, 0x8d, 0, 0x80, 0xee, 0, 2];
        let rom = image(3, 2, 4, &code);
        let mut plain = Machine::load_event_driven(&rom).unwrap();
        let mut watched = Machine::load_event_driven(&rom).unwrap();
        watched.watch();
        for _ in 0..8 {
            let a = plain.run_frame([0; 2]).unwrap();
            let b = watched.run_frame([0; 2]).unwrap();
            assert_eq!((a.cycles, a.pc, a.ram), (b.cycles, b.pc, b.ram));
            assert!(a.colors == b.colors);
        }
    }

    #[test]
    fn code_in_open_space_counts_as_wild() {
        let mut machine = Machine::load_event_driven(&image(0, 2, 1, &[0x4c, 0, 0x50])).unwrap();
        machine.watch();
        let _ = machine.run_frame([0; 2]);
        assert!(machine.notes().unwrap().wild_steps > 0);
    }

    #[test]
    fn equal_effects_mean_the_same_register() {
        let mut mmc3 = Bench::new(&image(4, 2, 1, &[])).unwrap();
        assert_eq!(mmc3.effect(0x8000, 5), mmc3.effect(0x9ffe, 5));
        assert_ne!(mmc3.effect(0x8000, 5), mmc3.effect(0x8001, 5));
        assert_ne!(mmc3.effect(0xe000, 5), mmc3.effect(0xe001, 5));
        assert!(mmc3.effect(0x5000, 5).is_nothing());
        let before = mmc3.effect(0x8000, 5);
        mmc3.write(0x8000, 5, 100);
        assert_ne!(before, mmc3.effect(0x8000, 5), "the write stayed");
        let mut nrom = Bench::new(&image(0, 2, 1, &[])).unwrap();
        assert!(nrom.effect(0x8000, 5).is_nothing());
    }
}
