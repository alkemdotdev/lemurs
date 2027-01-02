//! Discover Lemurs games and compare their declared cases with an executable Lean model.

mod engines;
mod receipt;
mod registry;
use engines::Selected;
pub use engines::{Engine, Engines};
pub use registry::{Category, Direction, Game, Grader, Platform, Registry, Runner};
mod search;

pub use search::{SearchAction, SearchPlan};

use serde::{Deserialize, Serialize};
use serde_json::Value;
use std::{
    collections::BTreeMap,
    io::Write,
    path::{Path, PathBuf},
    process::{Command, Stdio},
};
use thiserror::Error;

#[derive(Debug, Error)]
pub enum Error {
    #[error("{0}")]
    Message(String),
    #[error(transparent)]
    Io(#[from] std::io::Error),
    #[error(transparent)]
    Toml(#[from] toml::de::Error),
    #[error(transparent)]
    Json(#[from] serde_json::Error),
}

#[derive(Debug, Deserialize)]
#[serde(deny_unknown_fields)]
struct Case {
    request: Message,
    response: Message,
}

impl Game {
    fn replay_target(&self) -> Result<&str, Error> {
        self.commands
            .replay
            .as_deref()
            .ok_or_else(|| Error::Message(format!("{} has no cartridge replay", self.id)))
    }

    pub fn case_count(&self) -> usize {
        self.cases.len()
    }
}

// Every message has a version; the remaining typed JSON fields belong to the game.
#[derive(Debug, Serialize, Deserialize, PartialEq)]
struct Message {
    version: u64,
    #[serde(flatten)]
    fields: BTreeMap<String, Value>,
}

/// Choose the observations a game-owned replay target should check.
pub enum Reference<'a> {
    Stored,
    Files(&'a Path),
    Fresh,
}

/// Movie replay settings. Defaults preserve Lean playback with complete pictures.
#[derive(Clone, Copy, Debug, Default)]
pub struct ReplayOptions<'a> {
    pub engine: Option<&'a str>,
    pub compare_with: Option<&'a str>,
    pub profile: Option<&'a Path>,
    pub headless: bool,
}

/// A full-game submission. The selected game owns the category and clock.
#[derive(Clone, Copy, Debug)]
pub struct Candidate<'a> {
    pub category: &'a str,
    pub engine: Option<&'a str>,
    pub compare_with: Option<&'a str>,
    pub headless: bool,
}

#[derive(Debug)]
pub struct Workspace {
    root: PathBuf,
}

impl Workspace {
    pub fn root(&self) -> &Path {
        &self.root
    }

    /// Search the current directory and its parents for the two workspace manifests.
    pub fn find(start: &Path) -> Result<Self, Error> {
        let root = start
            .ancestors()
            .find(|dir| dir.join("Cargo.toml").is_file() && dir.join("lakefile.toml").is_file())
            .ok_or_else(|| Error::Message("no Lemurs workspace found".into()))?;
        Ok(Self {
            root: root.to_path_buf(),
        })
    }

    pub fn games(&self) -> Result<Vec<Game>, Error> {
        Ok(self
            .registry()?
            .platforms
            .into_values()
            .flat_map(|p| p.games.into_values())
            .collect())
    }

    /// Select an explicit game ID or infer one from the invoking directory.
    pub fn select(&self, id: Option<&str>, cwd: &Path) -> Result<Game, Error> {
        self.games()?
            .into_iter()
            .find(|game| match id {
                Some(id) => game.id == id,
                None => cwd.starts_with(self.root.join(&game.directory)),
            })
            .ok_or_else(|| {
                Error::Message(match id {
                    Some(id) => format!("unknown game: {id}"),
                    None => "pass a game id or run inside a game directory".into(),
                })
            })
    }

    fn replay_command(&self, game: &Game, image: &Path) -> Result<Command, Error> {
        self.image_command(game.replay_target()?, image)
    }

    fn image_command(&self, target: &str, image: &Path) -> Result<Command, Error> {
        // Resolve paths in the caller's directory before invoking Lake at the root.
        let image = local_file(image, "cartridge file for --rom")?;
        let mut child = Command::new("lake");
        child
            .current_dir(&self.root)
            .args(["exe", target])
            .arg(image);
        Ok(child)
    }

    /// A game selects its own Lake target. The shared CLI has no game dependencies.
    pub fn replay(&self, game: &Game, image: &Path, reference: Reference<'_>) -> Result<(), Error> {
        let mut child = self.replay_command(game, image)?;
        if let Reference::Files(dir) = reference {
            let directory = dir
                .canonicalize()
                .ok()
                .filter(|p| p.is_dir())
                .ok_or_else(|| {
                    Error::Message("expected a reference directory for --compare".into())
                })?;
            child.arg("--compare").arg(directory);
        }
        if matches!(reference, Reference::Fresh) {
            child.arg("--cross-check");
        }
        run_replay(game, &mut child)
    }

    /// Replay a local movie with the game's own decoder and timing rules.
    ///
    /// # Errors
    /// Returns an error if the files or replay target are missing or the target fails.
    pub fn replay_movie(&self, game: &Game, image: &Path, movie: &Path) -> Result<(), Error> {
        self.replay_movie_with_options(game, image, movie, ReplayOptions::default())
    }

    /// Forward the selected settings to the game's movie replay target.
    ///
    /// # Errors
    /// Returns an error if inputs or the replay target are missing, the profile
    /// output already exists or the target fails.
    pub fn replay_movie_with_options(
        &self,
        game: &Game,
        image: &Path,
        movie: &Path,
        options: ReplayOptions<'_>,
    ) -> Result<(), Error> {
        let selected = if options.engine.is_some() || options.compare_with.is_some() {
            if !game.replay.engines {
                return Err(Error::Message(format!(
                    "{} does not support engine selection",
                    game.id
                )));
            }
            Some(
                game.playback
                    .select(options.engine, options.compare_with, &[])?,
            )
        } else {
            None
        };
        let mut child = self.replay_command(game, image)?;
        child
            .arg("--movie")
            .arg(local_file(movie, "file for --movie")?);
        if let Some(engine) = selected {
            child.arg("--engine").arg(engine.adapter);
        }
        if let Some(path) = options.profile {
            let dest = std::path::absolute(path)?;
            if dest.try_exists()? {
                return Err(Error::Message("choose a new file for --profile".into()));
            }
            child.arg("--profile").arg(dest);
        }
        if options.headless {
            child.arg("--headless");
        }
        run_replay(game, &mut child)
    }

    /// Pass only the local image and the original recording to a game-owned grader.
    pub fn grade(&self, game: &Game, image: &Path, input: &Path) -> Result<String, Error> {
        let target = game
            .commands
            .stage
            .as_deref()
            .ok_or_else(|| Error::Message(format!("{} has no grader for a stage", game.id)))?;
        let mut command = Command::new("lake");
        command.args(["exe", target]);
        self.run_grader(game, command, image, input, None)
    }

    /// Resolve a category before opening either private input. A replay target
    /// does not imply that the game accepts unreviewed submissions.
    pub fn grade_candidate(
        &self,
        game: &Game,
        image: &Path,
        input: &Path,
        candidate: Candidate<'_>,
    ) -> Result<String, Error> {
        if !registry::slug(candidate.category) {
            return Err(Error::Message(
                "expected a category ID for --category".into(),
            ));
        }
        let category = game.category(candidate.category)?;
        let name = category.grader.as_ref().ok_or_else(|| {
            Error::Message(format!(
                "{}: no grader for '{}'",
                game.id, candidate.category
            ))
        })?;
        let grader = &game.graders[name];
        let engine =
            game.playback
                .select(candidate.engine, candidate.compare_with, &grader.requires)?;
        let mut command = match grader.runner {
            Runner::Lake => {
                let mut command = Command::new("lake");
                command.args(["exe", &grader.target]);
                command
            }
            Runner::Cargo => {
                let mut command = Command::new("cargo");
                command.args([
                    "run",
                    "--quiet",
                    "--locked",
                    "--release",
                    "--package",
                    grader.package.as_deref().unwrap(),
                    "--bin",
                    &grader.target,
                    "--",
                ]);
                command
            }
        };
        let image = local_file(image, "file for --rom")?;
        if receipt::digest(&image)? != game.images[&category.revision] {
            return Err(Error::Message(format!(
                "{}: cartridge SHA-256 mismatch for revision '{}'",
                game.id, category.revision
            )));
        }
        command.current_dir(&self.root);
        self.run_grader(
            game,
            command,
            &image,
            input,
            Some((candidate, category, engine)),
        )
    }

    fn run_grader(
        &self,
        game: &Game,
        mut child: Command,
        image: &Path,
        input: &Path,
        submission: Option<(Candidate<'_>, &Category, Selected<'_>)>,
    ) -> Result<String, Error> {
        let image = local_file(image, "file for --rom")?;
        let input = local_file(input, "file for --input")?;
        child.current_dir(&self.root).arg(&image);
        if let Some((c, _, engine)) = submission {
            child
                .arg("--candidate")
                .arg(&input)
                .args(["--category", c.category]);
            if c.engine.is_some() {
                child.args(["--engine", engine.adapter]);
            }
            if c.headless {
                child.arg("--headless");
            }
        } else {
            child.arg(&input);
        }
        let result = child.stderr(Stdio::inherit()).output()?;
        if !result.status.success() {
            return Err(Error::Message(format!("{}: grading failed", game.id)));
        }
        receipt::validate(result.stdout, &game.id, &image, &input, submission)
    }

    /// Send each case to a fresh Lean executable and check the complete JSON reply.
    pub fn check(&self, game: &Game) -> Result<(), Error> {
        let target = game
            .commands
            .check
            .as_deref()
            .ok_or_else(|| Error::Message(format!("{} has no model checks", game.id)))?;
        for (index, case) in game.cases.iter().enumerate() {
            let request = &case.request;
            let expected = &case.response;
            if request.version != 1 || expected.version != 1 {
                return Err(Error::Message(
                    "unsupported protocol version in marker".into(),
                ));
            }
            let mut child = Command::new("lake")
                .current_dir(&self.root)
                .args(["exe", target])
                .stdin(Stdio::piped())
                .stdout(Stdio::piped())
                .spawn()?;
            let mut stdin = child
                .stdin
                .take()
                .ok_or_else(|| Error::Message("missing Lean stdin".into()))?;
            let sent = writeln!(stdin, "{}", serde_json::to_string(request)?);
            drop(stdin);
            let output = child.wait_with_output()?;
            if !output.status.success() {
                return Err(Error::Message(format!(
                    "{} case {}: Lean exited with {}",
                    game.id,
                    index + 1,
                    output.status
                )));
            }
            sent?;
            let actual: Message = serde_json::from_slice(&output.stdout)?;
            if &actual != expected {
                return Err(Error::Message(format!(
                    "{} case {}: expected {expected:?}, got {actual:?}",
                    game.id,
                    index + 1
                )));
            }
        }
        Ok(())
    }
}

fn local_file(path: &Path, expected: &str) -> Result<PathBuf, Error> {
    path.canonicalize()
        .ok()
        .filter(|p| p.is_file())
        .ok_or_else(|| Error::Message(format!("expected a local {expected}")))
}

fn run_replay(game: &Game, child: &mut Command) -> Result<(), Error> {
    if !child.status()?.success() {
        return Err(Error::Message(format!("{}: replay failed", game.id)));
    }
    Ok(())
}

fn valid_target(target: &str) -> bool {
    !target.is_empty()
        && target
            .bytes()
            .all(|c| c.is_ascii_alphanumeric() || c == b'-' || c == b'_')
        && !target.starts_with('-')
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn slugs_are_path_safe() {
        assert!(registry::slug("game-2"));
        for value in ["", "UPPER", "a--b", "a/b", "../a", "a-", "-x", "a_b"] {
            assert!(!registry::slug(value));
        }
    }

    #[test]
    fn target_validation_rejects_options_and_paths() {
        assert!(valid_target("dash-model"));
        for bad in ["", "-option", "../run", "x;echo"] {
            assert!(!valid_target(bad));
        }
    }
    #[test]
    fn typed_protocol_requires_a_version() {
        assert!(serde_json::from_str::<Message>(r#"{"irq":true}"#).is_err());
        assert!(serde_json::from_str::<Message>(r#"{"version":"1"}"#).is_err());
    }

    #[test]
    fn discovers_and_checks_game_and_rejects_wrong_answer() {
        let root = Path::new(env!("CARGO_MANIFEST_DIR"))
            .parent()
            .unwrap()
            .parent()
            .unwrap();
        let workspace = Workspace::find(root).unwrap();
        let mut game = workspace.select(Some("toy/dash"), root).unwrap();
        assert_eq!(
            workspace
                .select(None, &root.join(&game.directory))
                .unwrap()
                .id,
            game.id
        );
        assert!(workspace.select(Some("missing"), root).is_err());
        workspace.check(&game).unwrap();
        game.cases[0]
            .response
            .fields
            .insert("reference".into(), serde_json::json!([999]));
        assert!(workspace.check(&game).is_err());
    }

    #[test]
    fn lean_rejects_invalid_requests() {
        let root = Path::new(env!("CARGO_MANIFEST_DIR"))
            .parent()
            .unwrap()
            .parent()
            .unwrap();
        for request in [
            r#"{"version":2,"irq":false,"inputs":[]}"#,
            r#"{"version":1,"irq":"yes","inputs":[]}"#,
            r#"{"version":1,"irq":false,"inputs":[],"extra":0}"#,
        ] {
            let mut child = Command::new("lake")
                .current_dir(root)
                .args(["exe", "dash-model"])
                .stdin(Stdio::piped())
                .stdout(Stdio::piped())
                .stderr(Stdio::piped())
                .spawn()
                .unwrap();
            writeln!(child.stdin.take().unwrap(), "{request}").unwrap();
            assert!(!child.wait_with_output().unwrap().status.success());
        }
    }
}
