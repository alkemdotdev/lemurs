//! Observe blargg's CPU-visible $6000 protocol without advancing the emulated bus.
//! The TetaNES example, libretro and optional standalone workers share this
//! state machine. Keep it independent of any particular emulator.

/// A fresh console with neutral controllers. The only reads are $6000–$7FFF.
pub trait Console {
    fn step(&mut self) -> Result<(), String>;
    /// Return None when the cartridge's status memory is inaccessible.
    fn peek(&mut self, address: u16) -> Option<u8>;
    /// Request a soft reset. Return false if the adapter cannot issue one.
    fn reset(&mut self) -> bool;
}

// Seven additional complete NTSC frames exceed the requested 100ms.
const RESET_DELAY: u32 = 7;

#[derive(Debug, Default, PartialEq)]
enum Phase {
    #[default]
    Starting,
    Running,
    Waiting(u32),
    Restarting,
}

#[derive(Debug, PartialEq)]
enum Action {
    Continue,
    Reset,
    Finish(u8),
}

impl Phase {
    fn observe(&mut self, frame: u32, header: [u8; 4]) -> Result<Action, &'static str> {
        use Phase::*;
        let [code, 0xde, 0xb0, 0x61] = header else {
            return match self {
                Starting | Restarting => Ok(Action::Continue),
                _ => Err("lost signature"),
            };
        };
        match (&*self, code) {
            (Starting | Restarting, 0x80) => *self = Running,
            // A soft reset can leave the previous $81 visible for several frames.
            (Restarting, 0x81) | (Running, 0x80) => (),
            (Running, 0x81) => {
                *self = Waiting(
                    frame
                        .checked_add(RESET_DELAY)
                        .ok_or("reset frame overflow")?,
                )
            }
            (Waiting(due), 0x81) => {
                if frame >= *due {
                    *self = Restarting;
                    return Ok(Action::Reset);
                }
            }
            (Running, 0..=0x7f) => return Ok(Action::Finish(code)),
            _ => return Err("invalid status transition"),
        }
        Ok(Action::Continue)
    }
}

#[derive(Debug, PartialEq)]
pub enum Outcome {
    NoRam,
    NoReset,
    Timeout {
        progress: &'static str,
        resets: u32,
    },
    Terminal {
        frames: u32,
        resets: u32,
        code: u8,
        text: String,
    },
}

impl Outcome {
    /// Wire format shared with the BloodNES worker. A zero code alone
    /// cannot pass. The parent also verifies the final line and reset count.
    pub fn worker_output(&self) -> String {
        match self {
            Self::Timeout { .. } => "timeout\n".into(),
            Self::NoRam => "no-ram\n".into(),
            Self::NoReset => "no-reset\n".into(),
            Self::Terminal {
                frames,
                resets,
                code,
                text,
            } => format!("{frames} {resets} {code}\n{text}"),
        }
    }
}

fn message(nes: &mut impl Console) -> Result<String, &'static str> {
    let mut bytes = Vec::new();
    for address in 0x6004..0x8000 {
        let byte = nes.peek(address).ok_or("missing diagnostic memory")?;
        if byte == 0 {
            return std::str::from_utf8(&bytes)
                .map(|s| s.trim_ascii().to_owned())
                .map_err(|_| "invalid UTF-8 text");
        }
        bytes.push(byte);
    }
    Err("unterminated text")
}

pub fn run(nes: &mut impl Console, limit: u32) -> Result<Outcome, String> {
    let mut phase = Phase::Starting;
    let mut resets = 0;
    for frame in 1..=limit {
        nes.step().map_err(|e| format!("frame {frame}: {e}"))?;
        let [Some(a), Some(b), Some(c), Some(d)] =
            [0x6000, 0x6001, 0x6002, 0x6003].map(|address| nes.peek(address))
        else {
            return Ok(Outcome::NoRam);
        };
        let header = [a, b, c, d];
        match phase
            .observe(frame, header)
            .map_err(|e| format!("frame {frame}: {e} {header:02x?}"))?
        {
            Action::Continue => (),
            Action::Reset => {
                if !nes.reset() {
                    return Ok(Outcome::NoReset);
                }
                resets += 1;
            }
            Action::Finish(code) => {
                let summary = format!("{frame}f resets={resets} code=${code:02X}");
                let text = message(nes).map_err(|reason| format!("{summary} {reason}"))?;
                return Ok(Outcome::Terminal {
                    frames: frame,
                    resets,
                    code,
                    text,
                });
            }
        }
    }
    let progress = match phase {
        Phase::Starting => "no running signature",
        Phase::Running => "running",
        Phase::Waiting(_) => "waiting for reset",
        Phase::Restarting => "waiting for restart",
    };
    Ok(Outcome::Timeout { progress, resets })
}

#[cfg(test)]
mod tests {
    use super::*;
    const RUN: [u8; 4] = [0x80, 0xde, 0xb0, 0x61];
    const REQUEST: [u8; 4] = [0x81, 0xde, 0xb0, 0x61];
    const DONE: [u8; 4] = [0, 0xde, 0xb0, 0x61];

    #[test]
    fn no_pass_without_an_unbroken_handshake() {
        let mut phase = Phase::Starting;
        assert_eq!(phase.observe(1, [0; 4]), Ok(Action::Continue));
        assert!(phase.observe(2, DONE).is_err());
        phase.observe(3, RUN).unwrap();
        assert!(phase.observe(4, [0; 4]).is_err());
        assert!(phase.observe(5, [0x82, 0xde, 0xb0, 0x61]).is_err());
        phase.observe(6, REQUEST).unwrap();
        assert!(phase.observe(7, DONE).is_err());
    }

    #[test]
    fn delay_reset_and_ignore_stale_requests_until_a_fresh_start() {
        let mut phase = Phase::Running;
        for frame in 1..=7 {
            assert_eq!(phase.observe(frame, REQUEST), Ok(Action::Continue));
        }
        assert_eq!(phase.observe(8, REQUEST), Ok(Action::Reset));
        assert_eq!(phase.observe(20, REQUEST), Ok(Action::Continue));
        assert!(phase.observe(21, DONE).is_err());
        phase.observe(22, RUN).unwrap();
        assert_eq!(phase.observe(23, DONE), Ok(Action::Finish(0)));
    }

    #[test]
    fn disconnected_observers_do_not_emit_verdicts() {
        assert_eq!(Outcome::NoRam.worker_output(), "no-ram\n");
        assert_eq!(Outcome::NoReset.worker_output(), "no-reset\n");
        assert_eq!(
            Outcome::Timeout {
                progress: "running",
                resets: 0
            }
            .worker_output(),
            "timeout\n"
        );
        assert_eq!(
            Outcome::Terminal {
                frames: 63,
                resets: 2,
                code: 0,
                text: "Passed".into()
            }
            .worker_output(),
            "63 2 0\nPassed"
        );
    }
}
