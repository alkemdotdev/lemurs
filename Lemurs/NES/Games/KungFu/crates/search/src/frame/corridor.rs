//! Fast projection toward the stairs with fixed actors. The input to this
//! model is a stream of permitted walk attempts, not raw controller rows.
//! Interruptions, actor motion and new spawns end its domain.

use super::walk::{Actor, Walker};

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum Stop {
    /// The next attempt is blocked by a stationary actor.
    Blocked,
    /// The final attempt crossed the edge and entered the stairs.
    Stairs,
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub struct Span {
    pub walk_updates: u16,
    pub position: Walker,
    pub stop: Stop,
}

/// Solve for the first encounter in one scan of the six slots. No rendering,
/// CPU, input sampling, allocation or per-frame loop. Use walk::step instead
/// when a slot, the saved direction or attack state can change before contact.
pub fn until_contact(start: Walker, actors: &[Actor; 6]) -> Option<Span> {
    let (left, right) = start.limits();
    if !(left..=right).contains(&start.x) {
        return None;
    }
    let edge = if start.right_stairs { right } else { left };
    // The step that lands ON the edge can still leave Thomas in play.
    let exit = start.x.abs_diff(edge) + 1;
    let mut distance = exit;
    for actor in actors {
        if actor.x >= 32768 {
            return None;
        }
        let ahead = if start.right_stairs {
            actor.x > start.x
        } else {
            actor.x < start.x
        };
        if ahead && actor.limit() != 0 {
            distance = distance.min(start.x.abs_diff(actor.x).saturating_sub(actor.limit()));
        }
    }
    // Physics.Walk.run_formula: n + floor((fraction + 32*n) / 256).
    // Solve the integral inequality directly. No float rounding at a carry.
    let fraction = u32::from(start.fraction);
    let ticks = (u32::from(distance) * 256)
        .saturating_sub(fraction)
        .div_ceil(288);
    let accumulated = fraction + 32 * ticks;
    let pixels = (ticks + accumulated / 256) as u16;
    // A step can land in the blocking band by up to one pixel. The narrowest
    // band is eight pixels, so reaching it cannot also skip over the actor.
    let position = Walker {
        x: if start.right_stairs {
            (start.x + pixels).min(right)
        } else {
            (start.x - pixels).max(left)
        },
        fraction: accumulated as u8,
        ..start
    };
    Some(Span {
        walk_updates: ticks as u16,
        position,
        stop: if pixels >= exit {
            Stop::Stairs
        } else {
            Stop::Blocked
        },
    })
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::frame::walk::step;

    fn repeated(mut walker: Walker, actors: &[Actor; 6]) -> Span {
        let right = walker.right_stairs;
        for updates in 0..=1800 {
            let (new, stairs) = step(walker, actors, if right { 1 } else { 2 }).unwrap();
            if stairs {
                return Span {
                    walk_updates: updates + 1,
                    position: new,
                    stop: Stop::Stairs,
                };
            }
            if walker == new {
                return Span {
                    walk_updates: updates,
                    position: walker,
                    stop: Stop::Blocked,
                };
            }
            walker = new;
        }
        panic!("missed encounter");
    }

    #[test]
    fn last_walk_after_mr_x() {
        let start = Walker {
            x: 242,
            fraction: 32,
            right_stairs: false,
        };
        let actors = [Actor::default(); 6];
        let span = until_contact(start, &actors).unwrap();
        assert_eq!(span, repeated(start, &actors));
        assert_eq!(span.walk_updates, 145);
        assert_eq!(span.position.x, 80);
        assert_eq!(span.position.fraction, 64);
        assert_eq!(span.stop, Stop::Stairs);
    }

    #[test]
    fn both_floor_directions_all_fractions_and_contact_thresholds() {
        for right_stairs in [false, true] {
            for fraction in 0..=255 {
                for kind in 0..=9 {
                    let mut actors = [Actor::default(); 6];
                    for gap in -1..=25i16 {
                        let x = if right_stairs { 1690 } else { 102 };
                        let start = Walker {
                            x,
                            fraction,
                            right_stairs,
                        };
                        actors[5] = Actor {
                            kind,
                            x: x.wrapping_add_signed(if right_stairs { gap } else { -gap }),
                        };
                        let predicted = until_contact(start, &actors).unwrap();
                        assert_eq!(predicted, repeated(start, &actors), "{start:?}, {actors:?}");
                    }
                }
            }
        }
    }

    #[test]
    fn the_closest_body_need_not_be_the_first_obstacle() {
        let start = Walker {
            x: 128,
            fraction: 224,
            right_stairs: false,
        };
        let mut actors = [Actor::default(); 6];
        actors[0] = Actor { kind: 5, x: 111 };
        actors[5] = Actor { kind: 7, x: 108 };
        let predicted = until_contact(start, &actors).unwrap();
        assert_eq!(predicted, repeated(start, &actors));
        assert_eq!(predicted.walk_updates, 1);
        assert_eq!(predicted.stop, Stop::Blocked);
        actors[5].x = u16::MAX;
        assert_eq!(until_contact(start, &actors), None);
    }
}
