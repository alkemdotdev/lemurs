#![doc = include_str!("../README.md")]

pub mod batch;
mod checkpoint;

use serde::{Deserialize, Serialize};
use thiserror::Error;

/// A deterministic machine. Cloning its state must isolate every mutable field,
/// including history used for input rules, prefix ranks and final scores.
pub trait Model {
    type Input: Clone + Eq;
    type State: Clone;
    type Error;

    /// Bind the image, machine revision, starting conditions, rules and scoring.
    /// Keep this identifier and all behavior it describes fixed for the campaign.
    fn identity(&self) -> &str;
    fn start(&self) -> Result<Self::State, Self::Error>;
    /// Check legality before applying an input. A rejected branch is discarded.
    fn step(&self, state: &mut Self::State, input: &Self::Input) -> Result<Legality, Self::Error>;
    /// Guide beam pruning. A prefix can never win the campaign.
    fn rank(&self, state: &Self::State) -> i64;
    /// Score only at the full horizon. Return None for a missed finish.
    fn score(&self, state: &Self::State) -> Option<i64> {
        Some(self.rank(state))
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Legality {
    Legal,
    Illegal,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
pub enum Goal {
    Minimize,
    Maximize,
}

impl Goal {
    fn better(self, a: i64, b: i64) -> bool {
        match self {
            Self::Minimize => a < b,
            Self::Maximize => a > b,
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
pub enum Strategy {
    /// Try one substitution at a time. Restart after a strict improvement.
    HillClimb,
    /// Extend the best prefixes at each depth, in stable rank order.
    Beam { width: usize },
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct Plan<I> {
    /// The legal baseline. Its length fixes the horizon.
    pub seed: Vec<I>,
    /// Unique actions in proposal order, including all actions in the seed.
    pub actions: Vec<I>,
    pub goal: Goal,
    pub strategy: Strategy,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct Candidate<I> {
    pub inputs: Vec<I>,
    pub score: i64,
}

#[derive(Debug, Clone, Copy, Default, PartialEq, Eq, Serialize, Deserialize)]
pub struct Counts {
    /// One substitution or one prefix extension, even if rejected.
    pub proposals: u64,
    pub illegal: u64,
    /// Legal, full-length proposals without a qualifying finish.
    pub missed: u64,
}

#[derive(Debug, Error)]
pub enum Error<E> {
    #[error("invalid plan: {0}")]
    Plan(&'static str),
    #[error("machine initialization failed: {0}")]
    Start(#[source] E),
    #[error("machine failed at input index {index}: {source}")]
    Step {
        index: usize,
        #[source]
        source: E,
    },
    #[error("illegal input at index {index} in retained route")]
    Illegal { index: usize },
    #[error("cold replay expected score {expected}, got {actual:?}")]
    Replay { expected: i64, actual: Option<i64> },
    #[error("cannot read or write checkpoint: {0}")]
    Json(#[from] serde_json::Error),
    #[error("invalid checkpoint: {0}")]
    Checkpoint(&'static str),
    /// The original model contract no longer holds. Discard this campaign.
    #[error("model identity changed during the campaign")]
    ModelChanged,
    #[error("proposal count exceeds u64::MAX")]
    Overflow,
}

#[derive(PartialEq, Eq, Serialize, Deserialize)]
enum Cursor<I> {
    Hill {
        index: usize,
        choice: usize,
    },
    Beam {
        parents: Vec<Candidate<I>>,
        children: Vec<Candidate<I>>,
        parent: usize,
        choice: usize,
    },
    Done,
}

#[derive(PartialEq, Eq, Serialize, Deserialize)]
struct Progress<I> {
    best: Option<Candidate<I>>,
    counts: Counts,
    cursor: Cursor<I>,
}

/// A single cached fork point bounds memory even for a large opaque emulator.
struct Prefix<M: Model> {
    inputs: Vec<M::Input>,
    state: M::State,
}

/// Use Cold to check a model's cloning behavior against replay from scratch.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Replay {
    Cold,
    Shared,
}

/// A deterministic search. Machine state stays in memory and out of checkpoints.
pub struct Campaign<M: Model> {
    model: M,
    identity: String,
    plan: Plan<M::Input>,
    progress: Progress<M::Input>,
    prefix: Option<Prefix<M>>,
}

fn apply<M: Model>(
    model: &M,
    state: &mut M::State,
    inputs: &[M::Input],
    offset: usize,
) -> Result<Option<usize>, Error<M::Error>> {
    for (i, input) in inputs.iter().enumerate() {
        let index = offset + i;
        if model
            .step(state, input)
            .map_err(|source| Error::Step { index, source })?
            == Legality::Illegal
        {
            return Ok(Some(index));
        }
    }
    Ok(None)
}

fn cold<M: Model>(model: &M, inputs: &[M::Input]) -> Result<M::State, Error<M::Error>> {
    let mut state = model.start().map_err(Error::Start)?;
    if let Some(index) = apply(model, &mut state, inputs, 0)? {
        return Err(Error::Illegal { index });
    }
    Ok(state)
}

impl<M: Model> Campaign<M> {
    /// Replay the seed once, outside the proposal budget.
    pub fn new(model: M, plan: Plan<M::Input>) -> Result<Self, Error<M::Error>> {
        let identity = model.identity().to_owned();
        if identity.trim().is_empty() || plan.seed.is_empty() {
            return Err(Error::Plan("identity and seed must be nonempty"));
        }
        if plan.actions.len() < 2
            || plan
                .actions
                .iter()
                .enumerate()
                .any(|(i, a)| plan.actions[..i].contains(a))
        {
            return Err(Error::Plan(
                "supply at least two distinct actions without duplicates",
            ));
        }
        if plan.seed.iter().any(|a| !plan.actions.contains(a)) {
            return Err(Error::Plan("seed contains an unavailable action"));
        }
        let cursor = match plan.strategy {
            Strategy::HillClimb => Cursor::Hill {
                index: 0,
                choice: 0,
            },
            Strategy::Beam { width: 0 } => return Err(Error::Plan("beam width must be positive")),
            Strategy::Beam { .. } => Cursor::Beam {
                parents: vec![Candidate {
                    inputs: vec![],
                    score: 0,
                }],
                children: vec![],
                parent: 0,
                choice: 0,
            },
        };
        let state = cold(&model, &plan.seed)?;
        let best = model.score(&state).map(|score| Candidate {
            inputs: plan.seed.clone(),
            score,
        });
        let campaign = Self {
            model,
            identity,
            plan,
            progress: Progress {
                best,
                cursor,
                counts: Counts::default(),
            },
            prefix: None,
        };
        campaign.check_identity()?;
        Ok(campaign)
    }

    fn check_identity(&self) -> Result<(), Error<M::Error>> {
        if self.model.identity() != self.identity {
            return Err(Error::ModelChanged);
        }
        Ok(())
    }

    pub fn counts(&self) -> Counts {
        self.progress.counts
    }

    pub fn exhausted(&self) -> bool {
        matches!(self.progress.cursor, Cursor::Done)
    }

    /// Rebuild the winner without using any fork. An absent score means no
    /// complete candidate has qualified, even if the search is exhausted.
    pub fn verify(&self) -> Result<Option<&Candidate<M::Input>>, Error<M::Error>> {
        self.check_identity()?;
        let Some(best) = &self.progress.best else {
            return Ok(None);
        };
        let actual = self.model.score(&cold(&self.model, &best.inputs)?);
        self.check_identity()?;
        if actual != Some(best.score) {
            return Err(Error::Replay {
                expected: best.score,
                actual,
            });
        }
        Ok(Some(best))
    }

    /// Spend up to this many additional proposals. Machine errors leave the
    /// failing proposal pending so callers can save the last good checkpoint.
    pub fn advance(&mut self, budget: u64, replay: Replay) -> Result<(), Error<M::Error>> {
        self.check_identity()?;
        for _ in 0..budget {
            let Some((inputs, fork)) = self.proposal() else {
                break;
            };
            let proposals = self
                .progress
                .counts
                .proposals
                .checked_add(1)
                .ok_or(Error::Overflow)?;
            let state = self.evaluate(&inputs, fork, replay)?;
            self.progress.counts.proposals = proposals;
            let improved = self.consider(inputs, state);
            self.next(improved);
            self.check_identity()?;
        }
        Ok(())
    }

    // Pair the proposed route with the number of unchanged leading inputs.
    fn proposal(&self) -> Option<(Vec<M::Input>, usize)> {
        Some(match &self.progress.cursor {
            Cursor::Done => return None,
            Cursor::Hill { index, choice } => {
                let mut inputs = self
                    .progress
                    .best
                    .as_ref()
                    .map_or(&self.plan.seed, |c| &c.inputs)
                    .clone();
                let action = self
                    .plan
                    .actions
                    .iter()
                    .filter(|a| **a != inputs[*index])
                    .nth(*choice)
                    .unwrap();
                inputs[*index] = action.clone();
                (inputs, *index)
            }
            Cursor::Beam {
                parents,
                parent,
                choice,
                ..
            } => {
                let mut inputs = parents[*parent].inputs.clone();
                let fork = inputs.len();
                inputs.push(self.plan.actions[*choice].clone());
                (inputs, fork)
            }
        })
    }

    fn consider(&mut self, inputs: Vec<M::Input>, state: Option<M::State>) -> bool {
        let Some(state) = state else {
            self.progress.counts.illegal += 1;
            return false;
        };
        if inputs.len() < self.plan.seed.len() {
            self.keep_prefix(Candidate {
                inputs,
                score: self.model.rank(&state),
            });
            return false;
        }
        let Some(score) = self.model.score(&state) else {
            self.progress.counts.missed += 1;
            return false;
        };
        if let Some(best) = &self.progress.best
            && !self.plan.goal.better(score, best.score)
        {
            return false;
        }
        self.progress.best = Some(Candidate { inputs, score });
        true
    }

    fn evaluate(
        &mut self,
        inputs: &[M::Input],
        fork: usize,
        replay: Replay,
    ) -> Result<Option<M::State>, Error<M::Error>> {
        let (mut state, offset) = match replay {
            Replay::Cold => (self.model.start().map_err(Error::Start)?, 0),
            Replay::Shared => {
                let common = &inputs[..fork];
                let mut prefix = match self.prefix.take() {
                    Some(prefix) if common.starts_with(&prefix.inputs) => prefix,
                    _ => Prefix {
                        inputs: vec![],
                        state: self.model.start().map_err(Error::Start)?,
                    },
                };
                let offset = prefix.inputs.len();
                if let Some(index) =
                    apply(&self.model, &mut prefix.state, &common[offset..], offset)?
                {
                    return Err(Error::Illegal { index });
                }
                prefix.inputs.extend_from_slice(&common[offset..]);
                let state = prefix.state.clone();
                self.prefix = Some(prefix);
                (state, fork)
            }
        };
        let rejected = apply(&self.model, &mut state, &inputs[offset..], offset)?;
        Ok(rejected.is_none().then_some(state))
    }

    fn keep_prefix(&mut self, candidate: Candidate<M::Input>) {
        let Cursor::Beam { children, .. } = &mut self.progress.cursor else {
            unreachable!()
        };
        let Strategy::Beam { width } = self.plan.strategy else {
            unreachable!()
        };
        // Insert after equal ranks. Never merge different histories by score.
        let pos =
            children.partition_point(|other| !self.plan.goal.better(candidate.score, other.score));
        if pos < width {
            children.insert(pos, candidate);
            children.truncate(width);
        }
    }

    fn next(&mut self, improved: bool) {
        let actions = self.plan.actions.len();
        match &mut self.progress.cursor {
            Cursor::Hill { index, choice } => {
                if improved {
                    *index = 0;
                    *choice = 0;
                    return;
                }
                *choice += 1;
                if *choice == actions - 1 {
                    *choice = 0;
                    *index += 1;
                }
                if *index == self.plan.seed.len() {
                    self.progress.cursor = Cursor::Done;
                }
            }
            Cursor::Beam {
                parents,
                children,
                parent,
                choice,
            } => {
                *choice += 1;
                if *choice == actions {
                    *choice = 0;
                    *parent += 1;
                }
                if *parent == parents.len() {
                    if children.is_empty() {
                        self.progress.cursor = Cursor::Done;
                    } else {
                        *parents = std::mem::take(children);
                        *parent = 0;
                    }
                }
            }
            Cursor::Done => unreachable!(),
        }
    }
}
