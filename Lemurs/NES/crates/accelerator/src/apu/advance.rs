//! Advance the APU by many CPU cycles at once, and predict when it next
//! disturbs the CPU. Between two sequencer steps every part only counts, so
//! its state after any number of cycles has a closed form. Single ticks cover
//! the steps themselves and the few cycles in which an access takes effect.
use super::{Apu, Dmc, FRAME_IRQ_STEP, SEQUENCE_STEPS, audio::LONGEST_STRETCH, divider::Divider};

impl Apu {
    /// Equal to this many calls of `tick`, including the PCM samples.
    pub(crate) fn advance(&mut self, mut cycles: u32) {
        while cycles != 0 {
            let plain = self.plain_cycles().min(cycles);
            if plain == 0 {
                self.tick();
                cycles -= 1;
            } else {
                self.count(plain);
                cycles -= plain;
            }
        }
    }

    /// Cycles before the next one that does more than count.
    fn plain_cycles(&self) -> u32 {
        if self.channel_write.is_some() || self.reset_delay != 0 || self.dmc.just_filled {
            return 0;
        }
        let steps = SEQUENCE_STEPS[usize::from(self.five_step)];
        let step = steps.iter().find(|&&step| step >= self.phase);
        let before_step = step.map_or(0, |step| u32::from(step - self.phase));
        if self.audio.is_some() {
            before_step.min(LONGEST_STRETCH)
        } else {
            before_step
        }
    }

    fn count(&mut self, cycles: u32) {
        if let Some(audio) = &mut self.audio {
            audio.advance(cycles, self.even, self.lengths, &self.dmc);
        }
        self.phase += cycles as u16;
        // The acknowledged status bit lasts until the next get.
        self.frame_hold &= self.even && cycles == 1;
        self.even ^= !cycles.is_multiple_of(2);
        self.dmc.advance(cycles);
    }

    /// Cycles that still sample a low interrupt line, if the CPU leaves the
    /// registers alone. None if the line stays as it is now. A high line never
    /// falls by itself, so ask `irq` first. Only a completed fetch can raise it
    /// earlier, and `cycles_to_halt` ends the wait before that.
    pub(crate) fn cycles_to_irq(&self) -> Option<u32> {
        if self.irq() || self.inhibit {
            return None;
        }
        let raised = |phase: u16| u32::from(FRAME_IRQ_STEP.saturating_sub(phase)) + 1;
        let reset = u32::from(self.reset_delay);
        let running = (!self.five_step).then(|| raised(self.phase));
        if reset == 0 {
            return running;
        }
        // The old sequence still runs during the cycle that restarts it.
        running
            .filter(|&cycles| cycles <= reset)
            .or((!self.next_five_step).then(|| reset + raised(0)))
    }

    /// Cycles until a read halts for a sample fetch, or for the single cycle that
    /// an aborted reload leaves behind. Zero if it would halt now.
    pub(crate) fn cycles_to_halt(&self) -> Option<u32> {
        let d = &self.dmc;
        let abort = u32::from(d.abort_delay).checked_sub(1);
        let fetch = (d.remaining != 0 || d.finishing)
            .then(|| d.cycles_to_empty().max(u32::from(d.load_delay)));
        // The bus asks often. An iterator would pass both through memory.
        match (abort, fetch) {
            (Some(abort), Some(fetch)) => Some(abort.min(fetch)),
            (abort, fetch) => abort.or(fetch),
        }
    }

    /// Advance through a wait in which the CPU only repeats a read-only loop.
    /// Refuse, and change nothing, if an interrupt or a halt would show in it.
    pub(crate) fn quiet(&mut self, cycles: u32) -> bool {
        let next = [self.cycles_to_irq(), self.cycles_to_halt()];
        if self.irq() || next.into_iter().flatten().any(|event| event < cycles) {
            return false;
        }
        self.advance(cycles);
        true
    }
}

impl Dmc {
    /// The divider that clocks the output unit on the tick that finds it at one.
    pub(super) fn divider(&self) -> Divider {
        Divider {
            first: u32::from(self.timer.max(1)),
            every: u32::from(self.period),
        }
    }

    /// Cycles until the output unit takes the buffered byte. Zero without one.
    fn cycles_to_empty(&self) -> u32 {
        if !self.full {
            return 0;
        }
        let Divider { first, every } = self.divider();
        let cycles = first + (u32::from(self.bits) - 1) * every;
        // A byte that arrives on the reload itself waits for the next one.
        if self.just_filled && cycles == 1 {
            1 + 8 * every
        } else {
            cycles
        }
    }

    fn advance(&mut self, cycles: u32) {
        let (clocks, left) = self.divider().run(cycles);
        self.timer = left as u16;
        self.full &= clocks < u32::from(self.bits);
        self.bits = 8 - ((8 - u32::from(self.bits) + clocks) % 8) as u8;
        let delay = cycles.min(u32::from(u8::MAX)) as u8;
        self.load_delay = self.load_delay.saturating_sub(delay);
        self.abort_delay = self.abort_delay.saturating_sub(delay);
    }
}
