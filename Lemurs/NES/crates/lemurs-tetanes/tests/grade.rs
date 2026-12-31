use lemurs_nes_tetanes::{Frame, Nes};
use lemurs_replay::{
    Decision, Outcome, ReplayError,
    grade::{Consecutive, EvidenceError, GradeError, Objective, Region, Rules, agree, read},
};
use sha2::{Digest, Sha256};

// Original NROM. During each vblank copy A to $00 and select the backdrop
// ($01 or $21) for the next visible frame. Keep rendering disabled.
fn cartridge(base_color: u8) -> Vec<u8> {
    let mut image = vec![0; 16 + 16_384 + 8_192];
    image[..6].copy_from_slice(b"NES\x1a\x01\x01");
    #[rustfmt::skip]
    let program = [
        0xa9, 1, 0x8d, 0x16, 0x40, // keep controller strobe high
        0x2c, 2, 0x20, 0x10, 0xfb, // wait for vblank
        0xa9, 0x3f, 0x8d, 6, 0x20, // set PPU address to $3F00
        0xa9, 0, 0x8d, 6, 0x20,
        0xad, 0x16, 0x40, 0x29, 1, 0x85, 0, // store A
        0x0a, 0x0a, 0x0a, 0x0a, 0x0a, 0x09, base_color, // select color
        0x8d, 7, 0x20,
        0xa9, 0, 0x8d, 6, 0x20, 0x8d, 6, 0x20, // exit palette space
        0x4c, 5, 0x80,
    ];
    image[16..16 + program.len()].copy_from_slice(&program);
    image[16 + 0x3ffc..16 + 0x3ffe].copy_from_slice(&0x8000_u16.to_le_bytes());
    image
}

const HOLD_A: Rules = Rules {
    game: "nes/backdrop",
    game_sha256: [
        114, 216, 90, 80, 98, 157, 40, 1, 230, 185, 124, 20, 111, 83, 200, 49, 117, 179, 63, 4,
        131, 220, 158, 250, 111, 236, 172, 103, 189, 99, 75, 25,
    ],
    category: "neutral start, hold A twice",
    version: 1,
    profile: "TetaNES 1.0.0 NTSC zero RAM, no SRAM, Pixellate, port 2 neutral",
    clock: "completed frames from cold boot",
    objective: Objective::Minimize,
    unit: "frames",
};

const TARGET: [u8; 4] = [92, 171, 255, 255];
const PATCH: Region = Region {
    x: 120,
    y: 112,
    width: 16,
    height: 16,
};

fn legal(&[pad]: &[u8; 1], frame: u64) -> Result<(), &'static str> {
    match (frame, pad) {
        (_, 0) | (2.., 1) => Ok(()),
        _ => Err("start neutral, then use only A or neutral"),
    }
}

fn judge() -> impl FnMut(&Nes, u64) -> Result<Decision<u64>, EvidenceError> {
    let mut held = Consecutive::new(2.try_into().unwrap());
    let mut video = Frame::default();
    move |nes, frame| {
        let [button] = read(nes.wram(), 0)?;
        let pressed = agree("$4016", button == 1, nes.peek(0x4016) & 1 != 0)?;
        nes.frame_buffer_into(&mut video);
        let rgba = video.rgba().as_chunks::<4>().0;
        let blue = PATCH.pixels(rgba, 256)?.all(|&pixel| pixel == TARGET);
        let hit = agree("blue patch", pressed, blue)?;
        Ok(if held.observe(hit) {
            Decision::Finish(frame)
        } else {
            Decision::Continue
        })
    }
}

#[test]
fn replay_the_best_and_the_interrupted_hold() {
    let image = cartridge(1);
    let run = |inputs: &[[u8; 1]]| {
        HOLD_A.grade(
            &image,
            inputs,
            Nes::new,
            legal,
            |nes, [pad]| nes.step(pad),
            judge(),
        )
    };
    let best = [[0], [1], [1], [0]];
    let baseline = run(&best).unwrap();
    assert_eq!(baseline.input_frames(), 4);
    assert_eq!(
        baseline.input_sha256(),
        <[u8; 32]>::from(Sha256::digest([0, 1, 1, 0]))
    );
    assert_eq!(
        baseline.outcome(),
        &Outcome::Finished {
            frames: 3,
            score: 3
        }
    );
    assert_eq!(run(&best).unwrap().require_tie_or_better(&baseline), Ok(0));
    let delayed = run(&[[0], [0], [1], [1]]).unwrap();
    assert_eq!(baseline.require_tie_or_better(&delayed), Ok(1));
    assert!(delayed.require_tie_or_better(&baseline).is_err());
    let truncated = run(&best[..2]).unwrap();
    assert_eq!(truncated.outcome(), &Outcome::Exhausted { frames: 2 });
    let miss = run(&[[0], [1], [0], [1]]).unwrap();
    assert_eq!(miss.outcome(), &Outcome::Exhausted { frames: 4 });
    assert!(miss.require_tie_or_better(&baseline).is_err());

    assert!(matches!(
        run(&[[1], [1]]),
        Err(GradeError::Input { frame: 1, .. })
    ));
    assert!(matches!(
        run(&[[0], [1], [1], [2]]),
        Err(GradeError::Input { frame: 4, .. })
    ));
}

#[test]
fn check_the_frame_after_the_finish_in_a_separate_replay() {
    let mut nes = Nes::new(&cartridge(1)).unwrap();
    for (pad, expected) in [(0, 0), (1, 0x21), (1, 0x21), (0, 1)] {
        nes.step(pad).unwrap();
        assert_eq!(nes.wram()[0], pad);
        assert_eq!(nes.peek(0x4016) & 1, pad);
        assert!(
            PATCH
                .pixels(nes.frame_buffer_raw(), 256)
                .unwrap()
                .all(|&p| p == expected)
        );
    }
}

#[test]
fn wrong_palette_rejects_the_first_disagreement_even_before_the_finish() {
    // Select $02 and $22 instead. RAM and $4016 still agree.
    let image = cartridge(2);
    let control = Rules {
        game_sha256: Sha256::digest(&image).into(),
        ..HOLD_A
    };
    let error = control
        .grade(
            &image,
            &[[0], [1], [1]],
            Nes::new,
            legal,
            |nes, [pad]| nes.step(pad),
            judge(),
        )
        .unwrap_err();
    assert!(matches!(
        error,
        GradeError::Replay(ReplayError::Validate {
            frame: 2,
            error: EvidenceError::Conflict {
                source_name: "blue patch",
                expected: true,
                observed: false
            }
        })
    ));
}
