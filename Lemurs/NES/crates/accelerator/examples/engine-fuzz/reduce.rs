//! Shrink a failing case while it still fails.
use super::{
    case::{
        Case,
        asm::{Arg, Line},
        board::Loader,
    },
    engines::Mismatch,
};
use lemurs_nes_accelerator::Output;
use std::time::{Duration, Instant};

const LIMIT: Duration = Duration::from_secs(40);

struct Reducer<F> {
    /// One checker per thread.
    checks: Vec<F>,
    best: Case,
    mismatch: Mismatch,
    start: Instant,
}

/// Remove pictures, resets, inputs, instructions and table bytes until no
/// single step helps. Any mismatch counts, even in a different field. Where
/// only the timing matters, a wait takes the place of an instruction.
pub fn reduce<F>(case: &Case, mismatch: Mismatch, checks: Vec<F>) -> (Case, Mismatch)
where
    F: FnMut(&Case) -> Option<Mismatch> + Send,
{
    let mut r = Reducer {
        checks,
        best: case.clone(),
        mismatch,
        start: Instant::now(),
    };
    r.best.steps.truncate(r.mismatch.picture + 1);
    loop {
        let before = r.size();
        r.script();
        r.lines();
        r.waits();
        r.operands();
        r.memory(|case| &mut case.program);
        r.memory(|case| &mut case.patterns);
        r.memory(|case| &mut case.trainer);
        if r.size() == before || r.start.elapsed() > LIMIT {
            return (r.best, r.mismatch);
        }
    }
}

impl<F: FnMut(&Case) -> Option<Mismatch> + Send> Reducer<F> {
    fn size(&self) -> [usize; 4] {
        let Case {
            program,
            patterns,
            trainer,
            ..
        } = &self.best;
        let bytes = program.iter().chain(patterns).chain(trainer);
        let bytes = bytes.filter(|&&byte| byte != 0).count();
        let [instructions, waits] = self.best.instructions();
        [instructions, waits, self.best.steps.len(), bytes]
    }

    fn keep(&mut self, mut case: Case, mismatch: Mismatch) {
        case.steps.truncate(mismatch.picture + 1);
        self.best = case;
        self.mismatch = mismatch;
    }

    /// Keep a smaller case if it still fails.
    fn attempt(&mut self, change: impl Fn(&mut Case)) {
        let mut case = self.best.clone();
        change(&mut case);
        if let Some(mismatch) = self.checks[0](&case) {
            self.keep(case, mismatch);
        }
    }

    /// Try a change at every position, several at a time. A change returns
    /// false where nothing is left to do. After a success the same position
    /// may hold something new, so continue there.
    fn sweep(&mut self, positions: usize, change: impl Fn(&mut Case, usize) -> bool + Sync) {
        let mut first = 0;
        while first < positions && self.start.elapsed() < LIMIT {
            let (best, change) = (&self.best, &change);
            let results: Vec<_> = std::thread::scope(|scope| {
                let workers: Vec<_> = (first..positions)
                    .zip(&mut self.checks)
                    .map(|(at, check)| {
                        scope.spawn(move || {
                            let mut case = best.clone();
                            if !change(&mut case, at) {
                                return None;
                            }
                            check(&case).map(|mismatch| (at, case, mismatch))
                        })
                    })
                    .collect();
                workers.into_iter().map(|w| w.join().unwrap()).collect()
            });
            first += results.len();
            if let Some((at, case, mismatch)) = results.into_iter().flatten().next() {
                self.keep(case, mismatch);
                first = at;
            }
        }
    }

    fn script(&mut self) {
        self.attempt(|case| case.loader = Loader::Plain);
        self.attempt(|case| case.board.vertical = false);
        self.attempt(|case| {
            for step in &mut case.steps {
                step.reset = false;
                step.pads = [0; 2];
            }
        });
        for output in [Output::Full, Output::State] {
            self.attempt(|case| {
                for step in &mut case.steps {
                    step.output = output;
                }
            });
        }
        let pictures = self.best.steps.len();
        self.sweep(pictures, |case, i| {
            i < case.steps.len() && case.steps.len() > 1 && {
                case.steps.remove(i);
                true
            }
        });
        self.sweep(pictures, |case, i| {
            let step = case.steps.get_mut(i);
            step.is_some_and(|step| std::mem::take(&mut step.reset))
        });
        self.sweep(pictures, |case, i| {
            let step = case.steps.get_mut(i);
            step.is_some_and(|step| std::mem::take(&mut step.pads) != [0; 2])
        });
    }

    /// Delete runs of instructions, longest first. Labels always stay.
    fn lines(&mut self) {
        let count: usize = self.best.instructions().iter().sum();
        let mut run = count.next_power_of_two();
        while run > 0 {
            self.sweep(count.div_ceil(run), |case, i| {
                let mut index = 0;
                let mut cut = false;
                for section in &mut case.sections {
                    section.lines.retain(|line| {
                        if matches!(line, Line::Label(_)) {
                            return true;
                        }
                        let hit = index / run == i;
                        index += 1;
                        cut |= hit;
                        !hit
                    });
                }
                cut
            });
            run /= 2;
        }
    }

    /// Change one line at a time into others.
    fn replace(&mut self, choices: usize, change: impl Fn(Line, usize) -> Vec<Line> + Sync) {
        // Waits can add lines. The next round reaches those at the end.
        let count: usize = self.best.sections.iter().map(|s| s.lines.len()).sum();
        self.sweep(count * choices, |case, i| {
            let mut index = i / choices;
            for section in &mut case.sections {
                if let Some(&line) = section.lines.get(index) {
                    let new = change(line, i % choices);
                    let changed = !new.is_empty();
                    if changed {
                        section.lines.splice(index..=index, new);
                    }
                    return changed;
                }
                index -= section.lines.len();
            }
            false
        });
    }

    fn waits(&mut self) {
        self.replace(1, |line, _| {
            if line.is_wait() {
                vec![]
            } else {
                line.as_wait()
            }
        });
    }

    /// Prefer zero, one or half of each immediate. Loops get shorter.
    fn operands(&mut self) {
        self.replace(3, |line, choice| match line {
            Line::Code(op, Arg::Imm(value)) => {
                let smaller = [0, 1, value / 2][choice];
                let new = Line::Code(op, Arg::Imm(smaller));
                if smaller < value { vec![new] } else { vec![] }
            }
            _ => vec![],
        });
    }

    /// Clear graphics and filler in blocks, down to 16 bytes.
    fn memory(&mut self, chip: fn(&mut Case) -> &mut Vec<u8>) {
        let size = chip(&mut self.best).len();
        let mut block = size;
        while block >= 16 {
            self.sweep(size / block, |case, i| {
                let bytes = &mut chip(case)[i * block..][..block];
                let used = bytes.iter().any(|&byte| byte != 0);
                bytes.fill(0);
                used
            });
            block /= 2;
        }
    }
}
