use super::*;
use serde::de::DeserializeOwned;
use sha2::{Digest, Sha256};

// Bump for changes to the format, enumeration order, ranking or budget semantics.
// Version 1 could silently collapse distinct inputs during serialization.
const VERSION: u32 = 2;

#[derive(Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
struct Snapshot<P, S> {
    version: u32,
    identity: String,
    plan: P,
    progress: S,
}

impl<M: Model> Campaign<M> {
    /// Reject any input that changes when decoded from JSON.
    /// Return a checksummed JSON snapshot. Store it privately alongside the
    /// model revision. The checksum detects corruption, not hostile edits.
    pub fn checkpoint(&self) -> Result<Vec<u8>, Error<M::Error>>
    where
        M::Input: Serialize + DeserializeOwned,
    {
        self.check_identity()?;
        let payload = serde_json::to_vec(&Snapshot {
            version: VERSION,
            identity: self.identity.clone(),
            plan: &self.plan,
            progress: &self.progress,
        })?;
        // JSON null represents both None and Some(None). Compare typed values
        // throughout the plan and the live search, including both beam layers.
        let decoded: Snapshot<Plan<M::Input>, Progress<M::Input>> =
            serde_json::from_slice(&payload)?;
        if decoded.plan != self.plan || decoded.progress != self.progress {
            return Err(Error::Checkpoint("JSON changed a saved input"));
        }
        let mut bytes = Sha256::digest(&payload).to_vec();
        bytes.extend(payload);
        Ok(bytes)
    }

    /// Resume trusted local work. Require the original plan and model and
    /// replay retained candidates before accepting their scores.
    pub fn resume(model: M, plan: Plan<M::Input>, bytes: &[u8]) -> Result<Self, Error<M::Error>>
    where
        M::Input: DeserializeOwned,
    {
        let (digest, payload) = bytes
            .split_at_checked(32)
            .ok_or(Error::Checkpoint("truncated checksum"))?;
        if digest != &Sha256::digest(payload)[..] {
            return Err(Error::Checkpoint("checksum mismatch"));
        }
        let saved: Snapshot<Plan<M::Input>, Progress<M::Input>> = serde_json::from_slice(payload)?;
        if saved.version != VERSION {
            return Err(Error::Checkpoint("unsupported search version"));
        }
        if saved.identity != model.identity() || saved.plan != plan {
            return Err(Error::Checkpoint("model identity or plan changed"));
        }
        let mut campaign = Self::new(model, plan)?;
        let seed = campaign.progress.best.take();
        campaign.progress = saved.progress;
        campaign.validate(seed.as_ref())?;
        campaign.check_identity()?;
        Ok(campaign)
    }

    fn validate(&self, seed: Option<&Candidate<M::Input>>) -> Result<(), Error<M::Error>> {
        let plan = &self.plan;
        let length = plan.seed.len();
        let allowed = |c: &Candidate<M::Input>, len: usize| {
            c.inputs.len() == len && c.inputs.iter().all(|i| plan.actions.contains(i))
        };
        let counts = self.progress.counts;
        if counts
            .illegal
            .checked_add(counts.missed)
            .is_none_or(|n| n > counts.proposals)
        {
            return Err(Error::Checkpoint("invalid counts"));
        }
        if self
            .progress
            .best
            .as_ref()
            .is_some_and(|c| !allowed(c, length))
        {
            return Err(Error::Checkpoint("invalid winner inputs"));
        }
        let best = self.verify()?;
        if seed.is_some_and(|s| best.is_none_or(|b| b != s && !plan.goal.better(b.score, s.score)))
        {
            return Err(Error::Checkpoint("lost seed or replaced it on a tie"));
        }
        match (&self.progress.cursor, plan.strategy) {
            (Cursor::Done, _) => Ok(()),
            (Cursor::Hill { index, choice }, Strategy::HillClimb)
                if *index < length && *choice < plan.actions.len() - 1 =>
            {
                Ok(())
            }
            (
                Cursor::Beam {
                    parents,
                    children,
                    parent,
                    choice,
                },
                Strategy::Beam { width },
            ) if *parent < parents.len() && *choice < plan.actions.len() => {
                let depth = parents[*parent].inputs.len();
                for (rows, len) in [(parents, depth), (children, depth + 1)] {
                    if rows.len() > width
                        || rows
                            .windows(2)
                            .any(|pair| plan.goal.better(pair[1].score, pair[0].score))
                    {
                        return Err(Error::Checkpoint("invalid beam width or order"));
                    }
                    for row in rows {
                        if len >= length || !allowed(row, len) {
                            return Err(Error::Checkpoint("invalid prefix inputs"));
                        }
                        let actual = if len == 0 {
                            0
                        } else {
                            self.model.rank(&cold(&self.model, &row.inputs)?)
                        };
                        if actual != row.score {
                            return Err(Error::Replay {
                                expected: row.score,
                                actual: Some(actual),
                            });
                        }
                    }
                }
                Ok(())
            }
            _ => Err(Error::Checkpoint("invalid search cursor")),
        }
    }
}
