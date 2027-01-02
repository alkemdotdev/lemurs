use super::USAGE;
use lemurs_nes_kungfu_search::legal_mask;

#[derive(Clone, Copy, PartialEq)]
pub enum Study {
    Knife,
    Staff,
    General,
    Approach { at: usize, deadline: usize },
}

#[derive(Clone, Copy, Default, Debug, PartialEq)]
pub struct Edit {
    pub reverse: usize,
    pub start: usize,
    pub duration: usize,
    pub mask: u8,
}

pub struct Plan {
    pub study: Study,
    pub first: usize,
    pub through: usize,
    pub edits: Vec<Edit>,
}

fn legal_masks() -> impl Iterator<Item = u8> {
    (0..=255).filter(|&mask| legal_mask(mask))
}

impl Plan {
    pub fn new(args: &[String], pads: &[u8]) -> Result<Self, String> {
        let mut edits = vec![Edit::default()]; // Trial 0 always keeps the original movie.
        let positive = |s: &str| {
            s.parse::<usize>()
                .ok()
                .filter(|v| *v > 0)
                .ok_or("expected a positive integer")
        };
        let (study, first, through) = match args {
            [op] if op == "knife" => {
                if !pads
                    .get(7384..7551)
                    .is_some_and(|p| p.iter().all(|&m| m == 64))
                {
                    return Err("expected Left on every row from 7385 through 7551".into());
                }
                for start in 7385..=7551 {
                    for duration in 1..=24 {
                        edits.push(Edit {
                            start,
                            duration,
                            mask: 0,
                            reverse: 0,
                        });
                    }
                }
                (Study::Knife, 7385, 8600)
            }
            [op] if op == "staff" => {
                for reverse in 0..=2 {
                    for start in (1840..=1966).step_by(2) {
                        for duration in [1, 2, 4, 8, 16] {
                            // Omit the prototype's impossible Up + Down (48).
                            for mask in [0, 16, 32, 65, 66, 80, 81, 82, 96, 97, 98, 128, 144] {
                                edits.push(Edit {
                                    reverse,
                                    start,
                                    duration,
                                    mask,
                                });
                            }
                        }
                    }
                }
                (Study::Staff, 1799, 1990)
            }
            [op, frame, window @ .., end] if op == "buttons" || op == "approach" => {
                let start = positive(frame)?;
                let through = positive(end)?;
                let study = match (op.as_str(), window) {
                    ("buttons", []) => Study::General,
                    ("approach", [at, deadline]) => {
                        let (at, deadline) = (positive(at)?, positive(deadline)?);
                        if !(start <= at && at <= deadline && deadline <= through) {
                            return Err("expected FRAME <= AT <= DEADLINE <= THROUGH".into());
                        }
                        Study::Approach { at, deadline }
                    }
                    _ => return Err(USAGE.into()),
                };
                let current = *pads.get(start - 1).ok_or("button edit outside recording")?;
                if !legal_mask(current) {
                    return Err("cannot edit a setup action".into());
                }
                for mask in legal_masks().filter(|&mask| mask != current) {
                    edits.push(Edit {
                        reverse: 0,
                        start,
                        duration: 1,
                        mask,
                    });
                }
                (study, start, through)
            }
            [op, a, b, end, count, seed] if op == "pulse" => {
                let (first, last, through, count) =
                    (positive(a)?, positive(b)?, positive(end)?, positive(count)?);
                if !(first..=through).contains(&last) || last > pads.len() || count > 100_000 {
                    return Err("expected FIRST <= LAST within the recording, LAST <= THROUGH and at most 100000 trials".into());
                }
                let masks: Vec<_> = legal_masks().collect();
                // xorshift64. Keep repeated schedules and draws that reproduce the seed.
                let mut state = positive(seed)? as u64;
                let mut draw = |n: usize| {
                    state ^= state << 13;
                    state ^= state >> 7;
                    state ^= state << 17;
                    (state % n as u64) as usize
                };
                for _ in 0..count {
                    let start = first + draw(last - first + 1);
                    let duration = 1 + draw(16.min(last - start + 1));
                    let mask = masks[draw(masks.len())];
                    edits.push(Edit {
                        reverse: 0,
                        start,
                        duration,
                        mask,
                    });
                }
                (Study::General, first, through)
            }
            _ => return Err(USAGE.into()),
        };
        let limit = match study {
            Study::General | Study::Approach { .. } => lemurs_nes_movie::MAX_FRAMES,
            Study::Knife | Study::Staff => pads.len(),
        };
        if first < 2 || !(first..=limit).contains(&through) {
            return Err(format!("expected 2 <= first <= through <= {limit} frames"));
        }
        Ok(Self {
            study,
            first,
            through,
            edits,
        })
    }

    pub fn apply(&self, id: usize, pads: &mut [u8]) {
        if id == 0 {
            return;
        }
        let edit = self.edits[id];
        match self.study {
            Study::Knife => pads[self.first - 1..self.through].fill(64),
            Study::Staff => {
                pads[1798..1800].fill(64);
                pads[1798..1798 + edit.reverse].fill(128);
            }
            Study::General | Study::Approach { .. } => {}
        }
        pads[edit.start - 1..edit.start - 1 + edit.duration].fill(edit.mask);
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn plan(args: &str, pads: &[u8]) -> Result<Plan, String> {
        Plan::new(
            &args
                .split_whitespace()
                .map(String::from)
                .collect::<Vec<_>>(),
            pads,
        )
    }

    #[test]
    fn every_control_once_with_the_original_first() {
        let seed = [8, 128, 64];
        let probe = plan("buttons 2 4", &seed).unwrap();
        let approach = plan("approach 2 2 4 4", &seed).unwrap();
        assert_eq!(probe.edits, approach.edits);
        let mut masks = vec![];
        for id in 0..probe.edits.len() {
            let mut trial = seed;
            probe.apply(id, &mut trial);
            let mut branch = seed;
            approach.apply(id, &mut branch);
            assert_eq!(trial, branch);
            assert_eq!([trial[0], trial[2]], [8, 64]);
            masks.push(trial[1]);
        }
        assert_eq!(masks[0], 128);
        masks.sort();
        assert_eq!(masks, legal_masks().collect::<Vec<_>>());
        assert_eq!(masks.len(), 36);
    }

    #[test]
    fn approach_requires_an_ordered_window_and_an_editable_frame() {
        let seed = [0, 8, 64];
        assert!(plan("approach 3 3 3 3", &seed).is_ok());
        for bad in [
            "approach 2 3 4 5",
            "approach 3 2 4 5",
            "approach 3 4 3 5",
            "approach 3 4 5 4",
            "approach 3 4 5 1000001",
            "approach 4 4 4 4",
            "approach 3 4",
            "buttons 3 3 4 4",
        ] {
            assert!(plan(bad, &seed).is_err(), "{bad}");
        }
    }

    #[test]
    fn no_opposites_in_the_staff_sweep() {
        let mut pads = [64; 1990];
        pads[1798..1800].fill(128);
        let staff = plan("staff", &pads).unwrap();
        assert_eq!(staff.edits.len(), 1 + 3 * 64 * 5 * 13);
        assert!(staff.edits.iter().all(|e| legal_mask(e.mask)));
        staff.apply(103, &mut pads);
        assert_eq!(&pads[1798..1800], &[64, 64]);
        assert_eq!(&pads[1840..1846], &[64, 128, 128, 128, 128, 64]);
    }

    #[test]
    fn knife_holds_left_after_last_wait() {
        let mut pads = [64; 8600];
        pads[7551..].fill(0);
        let knife = plan("knife", &pads).unwrap();
        assert_eq!(knife.edits.len(), 4009);
        knife.apply(4008, &mut pads);
        assert_eq!(pads[7549], 64);
        assert_eq!(pads[7550..7574], [0; 24]);
        assert_eq!(pads[7574], 64);
    }

    #[test]
    fn scattered_edits_are_reproducible_and_bounded() {
        let args = "pulse 2 3 4 8 42";
        let seed = [8, 128, 128, 64];
        let pulse = plan(args, &seed).unwrap();
        assert_eq!(pulse.edits, plan(args, &seed).unwrap().edits);
        assert_eq!(
            pulse.edits[1],
            Edit {
                reverse: 0,
                start: 2,
                duration: 2,
                mask: 146
            }
        );
        for edit in &pulse.edits[1..] {
            assert!(edit.start >= 2 && edit.start + edit.duration <= 4 && legal_mask(edit.mask));
        }
        for bad in [
            "pulse 2 3 2 1 42",
            "pulse 2 3 4 8 0",
            "pulse 3 2 4 8 1",
            "buttons 0 1",
            "buttons 2 1",
            "buttons 5 8",
            "buttons 2 1000001",
            "staff",
            "knife",
        ] {
            assert!(plan(bad, &seed).is_err(), "{bad}");
        }
    }
}
