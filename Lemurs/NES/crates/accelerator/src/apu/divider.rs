//! The next clocks of a down counter that reloads itself.

/// When a counter next clocks its unit, in ticks of that counter.
#[derive(Clone, Copy)]
pub(crate) struct Divider {
    /// Ticks up to and including the next clock. At least one.
    pub(crate) first: u32,
    /// Ticks between later clocks.
    pub(crate) every: u32,
}

impl Divider {
    /// The clocks within the next `ticks`, and the ticks left until another one.
    pub(crate) fn run(self, ticks: u32) -> (u32, u32) {
        match ticks.checked_sub(self.first) {
            None => (0, self.first - ticks),
            Some(rest) => (1 + rest / self.every, self.every - rest % self.every),
        }
    }
}
