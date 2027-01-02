//! The sound chip in a UM6578.
use super::Apu;

impl Apu {
    /// One cycle. A write to $4003 or $4007 does not restart the sequencer and the
    /// envelope of its pulse, as it does on an NES.
    pub(crate) fn tick_without_restart(&mut self) {
        let Some((addr @ (0x4003 | 0x4007), _)) = self.channel_write else {
            return self.tick();
        };
        let mut without = self.clone();
        without.channel_write = None;
        without.tick();
        self.tick();
        if let (Some(audio), Some(old)) = (&mut self.audio, without.audio) {
            audio.keep_pulse(addr == 0x4007, *old, self.lengths);
        }
    }
}
