//! Stable public engine IDs, short names and the adapter flags a replay target accepts.
use crate::{Error, registry::slug};
use serde::{Deserialize, Serialize};
use std::collections::{BTreeMap, BTreeSet};

#[derive(Debug, Deserialize, Serialize)]
#[serde(deny_unknown_fields)]
pub struct Engine {
    pub display_name: String,
    pub adapter: String,
    #[serde(default)]
    pub aliases: Vec<String>,
    /// Existing adapters can compare a candidate to the platform reference in lockstep.
    #[serde(skip_serializing_if = "Option::is_none")]
    pub compare: Option<String>,
    pub provides: Vec<String>,
}

#[derive(Debug, Deserialize, Serialize)]
#[serde(deny_unknown_fields)]
pub struct Replay {
    pub reference: String,
}

#[derive(Debug, Default, Serialize)]
pub struct Engines {
    #[serde(skip_serializing_if = "Option::is_none")]
    pub replay: Option<Replay>,
    pub engines: BTreeMap<String, Engine>,
}

#[derive(Clone, Copy, Debug)]
pub(crate) struct Selected<'a> {
    pub id: &'a str,
    pub adapter: &'a str,
    pub reference: Option<&'a str>,
}

impl Engines {
    pub(crate) fn validate(&self) -> Result<(), String> {
        let Some(ref replay) = self.replay else {
            return if self.engines.is_empty() {
                Ok(())
            } else {
                Err("missing replay.reference".into())
            };
        };
        let Some(reference) = self.engines.get(&replay.reference) else {
            return Err(format!("unknown reference engine '{}'", replay.reference));
        };
        if reference.compare.is_some() {
            return Err("the reference engine cannot compare with itself".into());
        }
        let mut names = BTreeSet::new();
        for (id, engine) in &self.engines {
            if engine.display_name.trim().is_empty() || engine.provides.iter().any(|s| !slug(s)) {
                return Err(format!("invalid engine '{id}'"));
            }
            for name in std::iter::once(id)
                .chain([&engine.adapter])
                .chain(&engine.aliases)
                .chain(&engine.compare)
            {
                if !slug(name) || !names.insert(name) {
                    return Err(format!("invalid or ambiguous engine name '{name}'"));
                }
            }
        }
        Ok(())
    }

    fn lookup(&self, name: &str) -> Result<(&str, &Engine), Error> {
        self.engines
            .iter()
            .find(|(id, e)| *id == name || e.adapter == name || e.aliases.iter().any(|a| a == name))
            .map(|(id, e)| (id.as_str(), e))
            .ok_or_else(|| Error::Message(format!("unknown engine '{name}' (see lemurs engines)")))
    }

    pub(crate) fn select(
        &self,
        requested: Option<&str>,
        compare_with: Option<&str>,
        requires: &[String],
    ) -> Result<Selected<'_>, Error> {
        let reference = &self
            .replay
            .as_ref()
            .ok_or_else(|| Error::Message("this platform has no replay engines".into()))?
            .reference;
        let requested = requested.unwrap_or(reference);
        let legacy = self
            .engines
            .iter()
            .find(|(_, e)| e.compare.as_deref() == Some(requested));
        let (id, engine) = match legacy {
            Some((id, e)) => (id.as_str(), e),
            None => self.lookup(requested)?,
        };
        let check = |id: &str, engine: &Engine| {
            if let Some(missing) = requires.iter().find(|o| !engine.provides.contains(o)) {
                return Err(Error::Message(format!(
                    "{id} cannot supply required observation '{missing}'"
                )));
            }
            Ok(())
        };
        check(id, engine)?;
        if let Some(other) = compare_with {
            if legacy.is_some() {
                return Err(Error::Message(
                    "choose one comparison with --compare-with or a legacy comparison mode".into(),
                ));
            }
            if self.lookup(other)?.0 != reference {
                return Err(Error::Message(format!(
                    "compare against the platform reference '{reference}'"
                )));
            }
        }
        if compare_with.is_some() || legacy.is_some() {
            check(reference, &self.engines[reference])?;
            let adapter = engine
                .compare
                .as_deref()
                .ok_or_else(|| Error::Message(format!("{id} cannot compare with {reference}")))?;
            Ok(Selected {
                id,
                adapter,
                reference: Some(reference),
            })
        } else {
            Ok(Selected {
                id,
                adapter: &engine.adapter,
                reference: None,
            })
        }
    }
}
