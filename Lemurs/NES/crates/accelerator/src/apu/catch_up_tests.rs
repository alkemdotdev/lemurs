use super::{Apu, TIMER_AFTER_RESET};
use crate::region::Region;

#[test]
fn long_waits_match_individual_ticks() {
    let mut seed = 0x7106_3ffe_u32;
    let mut next = || {
        seed ^= seed << 13;
        seed ^= seed >> 17;
        seed ^= seed << 5;
        seed
    };
    for case in 0..1024 {
        let region = if case < 512 {
            Region::Ntsc
        } else {
            Region::Pal
        };
        let mut scalar = Apu::for_region(region, next() & 1 == 0);
        scalar.inhibit = true;
        scalar.five_step = next() & 1 == 0;
        let steps = scalar.sound.sequence_steps[usize::from(scalar.five_step)];
        let period = u32::from(steps.last().unwrap() + 1);
        scalar.phase = (next() % period) as u16;
        scalar.dmc.timer = (next() % u32::from(TIMER_AFTER_RESET[0]) + 1) as u16;
        scalar.dmc.bits = (next() % 8 + 1) as u8;
        scalar.dmc.period = scalar.sound.dmc_periods[case % 16];

        let ticks = 1 + next() % 27_360;
        let mut event_driven = scalar.clone();
        event_driven.advance(ticks);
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
        event_driven.advance(ticks);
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
fn predictions_count_to_the_cycle_that_the_cpu_could_notice() {
    let mut idle = Apu::new(true);
    idle.inhibit = true;
    // Put each event right after a given number of cycles.
    let near: [fn(&mut Apu, u16); 4] = [
        |a, cycles| {
            a.inhibit = false;
            a.phase = a.sound.frame_irq_step + 1 - cycles;
        },
        |a, cycles| {
            a.dmc.remaining = 1;
            a.dmc.full = true;
            a.dmc.bits = 1;
            a.dmc.timer = cycles;
        },
        |a, cycles| {
            a.dmc.remaining = 1;
            a.dmc.load_delay = cycles.min(4) as u8;
        },
        |a, cycles| a.dmc.abort_delay = cycles.min(3) as u8 + 1,
    ];
    for (event, quiet) in near.into_iter().zip([300, 300, 4, 3]) {
        let mut apu = idle.clone();
        event(&mut apu, 300);
        let next = [apu.cycles_to_irq(), apu.cycles_to_halt()];
        assert_eq!(next.into_iter().flatten().min(), Some(quiet));
        let mut scalar = apu.clone();
        for _ in 0..quiet {
            assert!(!scalar.irq() && !scalar.abort_halt() && scalar.fetch().is_none());
            scalar.tick();
        }
        assert!(scalar.irq() || scalar.abort_halt() || scalar.fetch().is_some());
        apu.advance(quiet);
        assert_eq!(apu, scalar);
    }
}

#[test]
fn effects_in_flight_settle_during_a_wait() {
    let mut idle = Apu::new(true);
    idle.inhibit = true;
    idle.enabled = 15;
    let effects: [fn(&mut Apu); 6] = [
        |a| a.inhibit = false,
        |a| a.frame_hold = true,
        |a| a.reset_delay = 1,
        |a| a.channel_write = Some((0x4003, 0)),
        |a| a.lengths = [1; 4],
        |a| a.dmc.full = true,
    ];
    for effect in effects {
        for cycles in [1, 2, 3, 300, 15_000] {
            let mut event_driven = idle.clone();
            effect(&mut event_driven);
            let mut scalar = event_driven.clone();
            event_driven.advance(cycles);
            for _ in 0..cycles {
                scalar.tick();
            }
            assert_eq!(scalar, event_driven, "{cycles} CPU cycles");
        }
    }
}
