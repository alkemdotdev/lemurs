use super::{Apu, PERIODS};

#[test]
fn quiet_intervals_match_individual_ticks() {
    let mut seed = 0x7106_3ffe_u32;
    let mut next = || {
        seed ^= seed << 13;
        seed ^= seed >> 17;
        seed ^= seed << 5;
        seed
    };
    for case in 0..512 {
        let mut scalar = Apu::new(next() & 1 == 0);
        scalar.inhibit = true;
        scalar.five_step = next() & 1 == 0;
        let period = if scalar.five_step { 37282 } else { 29830 };
        scalar.phase = (next() % period) as u16;
        scalar.dmc.timer = (next() % 428 + 1) as u16;
        scalar.dmc.bits = (next() % 8 + 1) as u8;
        scalar.dmc.period = PERIODS[case % PERIODS.len()];

        let ticks = 1 + next() % 27_360;
        let mut event_driven = scalar.clone();
        assert!(event_driven.quiet(ticks));
        for _ in 0..ticks {
            scalar.tick();
        }
        assert_eq!(scalar, event_driven, "case {case}, {ticks} CPU cycles");
    }
}

#[test]
fn sample_reload_can_coincide_with_an_inhibited_status_pulse() {
    // The status bit is readable at phases 29828 and 29829 even with IRQs masked.
    // Cross the divider reload at 33 cycles and the sequencer wrap at 35.
    for ticks in 32..=35 {
        let mut scalar = Apu::new(true);
        scalar.phase = 29795;
        scalar.inhibit = true;
        scalar.dmc.timer = 33;
        scalar.dmc.bits = 1;
        let mut event_driven = scalar.clone();
        assert!(event_driven.quiet(ticks));
        for _ in 0..ticks {
            scalar.tick();
        }
        assert_eq!(scalar, event_driven, "{ticks} CPU cycles");
        let status = event_driven.read_status(0);
        assert_eq!(status, scalar.read_status(0));
        assert_eq!(status & 0x40 != 0, matches!(ticks, 33 | 34));
        assert!(!event_driven.irq());
    }
}

#[test]
fn active_audio_refuses_to_skip_without_mutating_state() {
    let mut quiet = Apu::new(true);
    quiet.inhibit = true;
    let guards: [fn(&mut Apu); 8] = [
        |a| a.inhibit = false,
        |a| a.frame_hold = true,
        |a| a.reset_delay = 1,
        |a| a.channel_write = Some((0x4000, 0)),
        |a| a.lengths[0] = 1,
        |a| a.dmc.remaining = 1,
        |a| a.dmc.pending = true,
        |a| a.dmc.abort_delay = 1,
    ];
    for activate in guards {
        let mut active = quiet.clone();
        activate(&mut active);
        let before = active.clone();
        assert!(!active.quiet(300));
        assert_eq!(active, before);
    }
}
