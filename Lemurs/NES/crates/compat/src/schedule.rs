//! One fixed input script for every image and engine. Frame 0 is the picture
//! that follows the first vertical interrupt of an ordinary start routine.
//! Each engine reaches it after its own number of steps, its lead.
//! Bits 0 to 7 of a pad hold A, B, Select, Start, Up, Down, Left and Right.

/// Pictures to play per image, 15 s at 60 frames/s.
pub const FRAMES: u32 = 900;

/// Frames at which to compare pictures. The first four precede any input.
pub const MOMENTS: [u32; 18] = [
    20, 50, 80, 115, 165, 215, 265, 315, 365, 420, 475, 530, 585, 640, 700, 760, 820, 880,
];

const A: u8 = 1;
const B: u8 = 2;
const START: u8 = 8;
const UP: u8 = 16;
const DOWN: u8 = 32;
const LEFT: u8 = 64;
const RIGHT: u8 = 128;

const FIRST_TAP: u32 = 120;
const TAP_EVERY: u32 = 48;
const TAP: u32 = 6;
const MIX: u32 = 360;
/// A later pair of Start taps skips a second menu, or pauses and resumes.
const LATE_TAPS: [u32; 2] = [496, 544];

/// The buttons to hold on controller 1 during a frame.
pub fn pad(frame: u32) -> u8 {
    if frame < FIRST_TAP {
        return 0;
    }
    if LATE_TAPS
        .iter()
        .any(|&tap| (tap..tap + TAP).contains(&frame))
    {
        return START;
    }
    if frame < MIX {
        let phase = (frame - FIRST_TAP) % TAP_EVERY;
        return if phase < TAP { START } else { 0 };
    }
    // Hold each choice for 8 frames. Opposite directions never meet.
    match (frame - MIX) / 8 % 16 {
        0 | 1 => RIGHT,
        2 => RIGHT | A,
        3 => RIGHT | B,
        4 => A,
        5 => DOWN,
        6 => DOWN | B,
        7 => 0,
        8 | 9 => LEFT,
        10 => LEFT | A,
        11 => B,
        12 => UP,
        13 => UP | A,
        14 => RIGHT | A | B,
        _ => 0,
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn the_script_waits_taps_start_and_then_mixes_every_other_button() {
        assert!((0..FIRST_TAP).all(|frame| pad(frame) == 0));
        let taps = (1..FRAMES).filter(|&f| pad(f) & START != 0 && pad(f - 1) & START == 0);
        assert_eq!(taps.count(), 7);
        let seen = (MIX..FRAMES).fold(0, |seen, frame| seen | pad(frame));
        assert_eq!(seen, A | B | START | UP | DOWN | LEFT | RIGHT);
        for frame in 0..FRAMES {
            let held = pad(frame);
            assert!(held & (UP | DOWN) != UP | DOWN && held & (LEFT | RIGHT) != LEFT | RIGHT);
        }
    }

    #[test]
    fn moments_rise_and_leave_room_for_a_late_reference() {
        assert!(MOMENTS.is_sorted_by(|a, b| a < b));
        assert!(MOMENTS.last().unwrap() + 16 < FRAMES);
        assert!(MOMENTS.iter().filter(|&&at| at < FIRST_TAP).count() == 4);
    }
}
