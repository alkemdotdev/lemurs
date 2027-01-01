//! Compare whole waits with single ticks from the states that random programs reach.
use super::*;
use std::collections::BTreeMap;

struct Random(u32);

impl Random {
    fn new(seed: u32) -> Self {
        Self(seed.wrapping_mul(0x9e37_79b9) | 1)
    }
    fn next(&mut self) -> u32 {
        self.0 ^= self.0 << 13;
        self.0 ^= self.0 >> 17;
        self.0 ^= self.0 << 5;
        self.0
    }
    fn below(&mut self, n: u32) -> u32 {
        ((u64::from(self.next()) * u64::from(n)) >> 32) as u32
    }
    fn one_in(&mut self, n: u32) -> bool {
        self.below(n) == 0
    }
    /// Mostly short waits, with some longer than a whole sequence. Often end one
    /// just before a sample byte runs out or a sequencer step, where an access
    /// collides with the hardware.
    fn wait(&mut self, apu: &Apu) -> u32 {
        let d = &apu.dmc;
        let byte_end = u32::from(d.timer) + u32::from(d.bits - 1) * u32::from(d.period);
        let steps = SEQUENCE_STEPS[usize::from(apu.five_step)];
        let step = steps.iter().find(|&&step| step >= apu.phase).unwrap() - apu.phase;
        let most = [1, 4, 40, 500, 3000, 9000, 45_000][self.below(7) as usize];
        let cycles = match self.below(6) {
            0 => byte_end.saturating_sub(self.below(5)),
            1 => (u32::from(step) + 2).saturating_sub(self.below(5)),
            _ => self.below(most) + 1,
        };
        cycles.max(1)
    }
    /// A register the APU knows, and a byte that often sets a short period.
    fn write(&mut self) -> (u16, u8) {
        let value = self.next() as u8 & if self.one_in(3) { 15 } else { 255 };
        let register = match self.below(8) {
            0 => 0x4015,
            1 => 0x4017,
            2 => 0x4010 + self.below(4),
            _ => 0x4000 + self.below(16),
        };
        (register as u16, value)
    }
}

fn halts(apu: &Apu) -> bool {
    apu.fetch().is_some() || apu.abort_halt()
}

/// Tick, and check both predictions on the way. The CPU samples the line and
/// asks for a halt before each tick.
fn tick_through(apu: &mut Apu, cycles: u32) {
    let (high, irq, halt) = (apu.irq(), apu.cycles_to_irq(), apu.cycles_to_halt());
    assert!(!high || irq.is_none());
    for cycle in 0..=cycles {
        let raised = irq.is_some_and(|at| cycle >= at);
        assert_eq!(apu.irq(), high || raised, "line at cycle {cycle}, {irq:?}");
        if halt.is_none_or(|at| cycle <= at) {
            let expected = halt == Some(cycle);
            assert_eq!(halts(apu), expected, "halt at cycle {cycle}, {halt:?}");
        }
        if cycle < cycles {
            apu.tick();
        }
    }
}

/// Name what the next wait has to get right.
fn classify(apu: &Apu, cycles: u32, seen: &mut BTreeMap<&str, u32>) {
    let mut note = |name, found| *seen.entry(name).or_insert(0) += u32::from(found);
    let d = &apu.dmc;
    let bytes_end = u32::from(d.timer) + u32::from(d.bits) * u32::from(d.period);
    note("register write in flight", apu.channel_write.is_some());
    note("sequencer restart in flight", apu.reset_delay != 0);
    note("acknowledged status bit", apu.frame_hold);
    note("byte just supplied", d.just_filled);
    note("stop just before a reload", d.abort_delay != 0);
    note("stop too late to cancel a fetch", d.finishing);
    note("odd start", !apu.even);
    note("even start", apu.even);
    note("four-step sequence", !apu.five_step && cycles > 29_830);
    note("five-step sequence", apu.five_step && cycles > 37_282);
    note(
        "interrupt",
        apu.cycles_to_irq().is_some_and(|at| at <= cycles),
    );
    note(
        "sample fetch",
        apu.cycles_to_halt().is_some_and(|at| at <= cycles),
    );
    note(
        "reload without a fetch",
        d.full && d.remaining == 0 && bytes_end < cycles,
    );
    note("silent wait", apu.audio.is_none());
    if let Some(audio) = &apu.audio {
        audio.classify(apu.lengths, cycles, note);
    }
}

#[test]
fn any_split_of_a_wait_equals_single_ticks() {
    let mut seen = BTreeMap::new();
    for seed in 1..=600 {
        let mut r = Random::new(seed);
        let mut scalar = Apu::new(seed % 2 == 0);
        if seed % 4 != 0 {
            scalar.enable_audio();
        }
        // Half of the programs never supply a byte, so their fetches stay open.
        let feeds = seed % 8 < 4;
        let mut fast = scalar.clone();
        for step in 0..60 {
            let both = [&mut scalar, &mut fast];
            let writes: Vec<_> = (0..r.below(4)).map(|_| r.write()).collect();
            let (byte, open) = (r.next() as u8, r.next() as u8);
            let (read, reset, picture) = (r.one_in(4), r.one_in(50), r.one_in(20));
            let statuses = both.map(|apu| {
                let status = read.then(|| apu.read_status(open));
                for &(register, value) in &writes {
                    apu.write(register, value);
                }
                if feeds && apu.fetch().is_some() {
                    apu.supply(byte);
                }
                if reset {
                    apu.soft_reset();
                }
                if picture {
                    apu.begin_frame();
                }
                status
            });
            assert_eq!(statuses[0], statuses[1]);

            let cycles = r.wait(&scalar);
            classify(&scalar, cycles, &mut seen);
            tick_through(&mut scalar, cycles);
            let mut left = cycles;
            while left != 0 {
                let part = if r.one_in(3) { left } else { r.below(left) + 1 };
                fast.advance(part);
                left -= part;
            }
            assert!(
                scalar == fast,
                "seed {seed}, step {step}, {cycles} cycles\n{scalar:?}\n{fast:?}"
            );
        }
    }
    println!("{seen:#?}");
    assert!(seen.values().all(|&count| count >= 50), "{seen:#?}");
}
