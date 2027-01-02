//! Run a fixed set of input schedules from one checkpoint.
//!
//! Every request keeps its own output slot, including duplicates and paths
//! ending at a fork. Keep all legality, timing and scoring history in the
//! state. Both callbacks must be deterministic and free of external effects.
//! A callback error fails the batch. Results and error selection are stable
//! across worker counts for the same traversal.

use rayon::{ThreadPool, ThreadPoolBuilder, prelude::*};
use std::collections::{BTreeMap, HashMap};
use std::hash::Hash;
use std::num::NonZeroUsize;

#[derive(Clone, Copy, Default, Debug, PartialEq, Eq)]
pub struct Stats {
    /// Number of calls to the step function.
    pub steps: usize,
    /// State clones needed to give distinct actions independent machines.
    pub forks: usize,
    /// Largest number of branches in one round, not a memory measurement.
    pub peak_frontier: usize,
    /// Equal states discarded at matching depths.
    pub merges: usize,
}

#[derive(Debug)]
pub struct Run<O> {
    /// One terminal observation per request, in input order.
    pub outputs: Vec<O>,
    pub stats: Stats,
}

struct Branch<S> {
    state: S,
    depth: usize,
    requests: Vec<usize>,
}

impl<S> Branch<S> {
    /// We already grouped these requests by their current action. Keep the
    /// state on this worker until the next split, terminal or rendezvous.
    fn span<A: Eq>(&self, paths: &[Vec<A>], budget: usize) -> usize {
        let first = &paths[self.requests[0]];
        let mut len = budget.min(first.len() - self.depth);
        for &other in &self.requests[1..] {
            if len == 1 {
                break;
            }
            let start = self.depth + 1;
            len = 1 + first[start..self.depth + len]
                .iter()
                .zip(&paths[other][start..])
                .take_while(|(a, b)| a == b)
                .count();
        }
        len
    }

    fn split<A: Ord, O: Clone, E>(
        self,
        paths: &[Vec<A>],
        observe: &impl Fn(&S) -> Result<O, E>,
        slots: &mut [Option<O>],
        work: &mut Vec<Self>,
        stats: &mut Stats,
    ) -> Result<(), E>
    where
        S: Clone,
    {
        if self.requests.len() == 1 && self.depth < paths[self.requests[0]].len() {
            work.push(self);
            return Ok(());
        }
        let Self {
            state,
            depth,
            requests,
        } = self;
        let mut groups = BTreeMap::<&A, Vec<usize>>::new();
        let mut terminal: Option<usize> = None;
        for id in requests {
            if let Some(action) = paths[id].get(depth) {
                groups.entry(action).or_default().push(id);
            } else if let Some(prev) = terminal {
                slots[id] = slots[prev].clone();
            } else {
                slots[id] = Some(observe(&state)?);
                terminal = Some(id);
            }
        }
        let mut children = groups.into_values();
        if let Some(last) = children.next_back() {
            stats.forks += children.len();
            work.extend(children.map(|requests| Self {
                state: state.clone(),
                depth,
                requests,
            }));
            work.push(Self {
                state,
                depth,
                requests: last,
            });
        }
        Ok(())
    }
}

/// Reuse one worker pool across batches. One worker runs on the calling thread.
pub struct Engine {
    pool: Option<ThreadPool>,
    max_interval: NonZeroUsize,
}

impl Engine {
    pub fn new(workers: usize) -> Result<Self, String> {
        if workers == 0 {
            return Err("worker count must be positive".into());
        }
        let pool = if workers == 1 {
            None
        } else {
            Some(
                ThreadPoolBuilder::new()
                    .num_threads(workers)
                    .build()
                    .map_err(|error| error.to_string())?,
            )
        };
        Ok(Self {
            pool,
            max_interval: NonZeroUsize::MIN,
        })
    }

    /// After a round without any joins, double the number of steps
    /// between comparisons, up to this limit. Any join or new fork
    /// restores the one-step interval. A longer interval can miss a
    /// chance to share work but never weakens the equality test.
    pub fn with_join_backoff(mut self, limit: NonZeroUsize) -> Self {
        self.max_interval = limit;
        self
    }

    /// Share exactly matching prefixes, without comparing machine states.
    /// Cloning a state must isolate all future changes.
    pub fn tree<S, A, O, E>(
        &self,
        initial: S,
        paths: &[Vec<A>],
        step: impl Fn(&mut S, &A) -> Result<(), E> + Sync,
        observe: impl Fn(&S) -> Result<O, E>,
    ) -> Result<Run<O>, E>
    where
        S: Clone + Send,
        A: Ord + Sync,
        O: Clone,
        E: Send,
    {
        self.run(initial, paths, step, observe, None)
    }

    /// Also join equal states. Their remaining requests travel together
    /// until the next split. A hash only locates candidates. Equality must
    /// imply identical legality, transitions and observations on every suffix.
    /// Use [Self::tree] when this cannot be established.
    pub fn dag<S, A, O, E>(
        &self,
        initial: S,
        paths: &[Vec<A>],
        step: impl Fn(&mut S, &A) -> Result<(), E> + Sync,
        observe: impl Fn(&S) -> Result<O, E>,
    ) -> Result<Run<O>, E>
    where
        S: Clone + Send + Eq + Hash,
        A: Ord + Sync,
        O: Clone,
        E: Send,
    {
        self.run(initial, paths, step, observe, Some(join::<S>))
    }

    fn run<S, A, O, E>(
        &self,
        initial: S,
        paths: &[Vec<A>],
        step: impl Fn(&mut S, &A) -> Result<(), E> + Sync,
        observe: impl Fn(&S) -> Result<O, E>,
        join: Option<Join<S>>,
    ) -> Result<Run<O>, E>
    where
        S: Clone + Send,
        A: Ord + Sync,
        O: Clone,
        E: Send,
    {
        let mut slots = vec![None; paths.len()];
        let mut stats = Stats::default();
        let mut front = Vec::new();
        if !paths.is_empty() {
            front.push(Branch {
                state: initial,
                depth: 0,
                requests: (0..paths.len()).collect(),
            });
        }
        let mut interval: usize = 1;
        while !front.is_empty() {
            let previous_forks = stats.forks;
            let mut work = Vec::with_capacity(front.len());
            stats.peak_frontier = stats.peak_frontier.max(front.len());
            for branch in front {
                branch.split(paths, &observe, &mut slots, &mut work, &mut stats)?;
            }
            if work.is_empty() {
                break;
            }
            stats.peak_frontier = stats.peak_frontier.max(work.len());
            // Advance a lone branch straight through even in DAG mode. Only
            // parallel branches need to meet at the same depth for a join.
            let synchronized = join.is_some() && work.len() > 1;
            if stats.forks != previous_forks {
                interval = 1;
            }
            let mut budget = interval;
            if synchronized && budget > 1 {
                for branch in &work {
                    budget = branch.span(paths, budget);
                    if budget == 1 {
                        break;
                    }
                }
            }
            let advance = |mut branch: Branch<S>| {
                let len = if synchronized {
                    budget
                } else {
                    branch.span(paths, usize::MAX)
                };
                let path = &paths[branch.requests[0]];
                for action in &path[branch.depth..branch.depth + len] {
                    step(&mut branch.state, action)?;
                }
                branch.depth += len;
                Ok((len, branch))
            };
            // Keep the action order even when a later worker fails first.
            let jobs: Vec<Result<_, E>> = match &self.pool {
                Some(pool) if work.len() > 1 => {
                    pool.install(|| work.into_par_iter().map(advance).collect())
                }
                _ => work.into_iter().map(advance).collect(),
            };
            front = Vec::with_capacity(jobs.len());
            for job in jobs {
                let (steps, node) = job?;
                stats.steps += steps;
                front.push(node);
            }
            if let Some(join) = join {
                let old = front.len();
                front = join(front);
                stats.merges += old - front.len();
                interval = if old == front.len() {
                    interval.saturating_mul(2).min(self.max_interval.get())
                } else {
                    1
                };
            }
        }
        Ok(Run {
            outputs: slots
                .into_iter()
                .map(|s| s.expect("one terminal per request"))
                .collect(),
            stats,
        })
    }
}

type Join<S> = fn(Vec<Branch<S>>) -> Vec<Branch<S>>;

fn join<S: Eq + Hash>(front: Vec<Branch<S>>) -> Vec<Branch<S>> {
    if front.len() < 2 {
        return front;
    }
    let mut table = HashMap::<(usize, S), Vec<usize>>::with_capacity(front.len());
    for node in front {
        table
            .entry((node.depth, node.state))
            .or_default()
            .extend(node.requests);
    }
    let mut next: Vec<_> = table
        .into_iter()
        .map(|((depth, state), requests)| Branch {
            depth,
            state,
            requests,
        })
        .collect();
    next.sort_unstable_by_key(|node| node.requests[0]);
    next
}
