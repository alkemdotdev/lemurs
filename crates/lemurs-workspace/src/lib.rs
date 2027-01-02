//! Discover Lemurs games and compare their declared cases with an executable Lean model.

mod receipt;
mod search;

pub use search::{SearchAction, SearchPlan};

use serde::{Deserialize, Serialize};
use serde_json::Value;
use std::{
    collections::{BTreeMap, BTreeSet},
    fs,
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
pub struct Game {
    pub id: String,
    target: String,
    replay: Option<String>,
    grader: Option<String>,
    cases: Vec<Case>,
    #[serde(skip)]
    directory: PathBuf,
}

#[derive(Debug, Deserialize)]
#[serde(deny_unknown_fields)]
struct Case {
    request: Message,
    response: Message,
}

impl Game {
    fn replay_target(&self) -> Result<&str, Error> {
        self.replay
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

/// Execution mode for the game's movie replay.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum MovieEngine {
    Lean,
    Native,
    Fast,
    Compare,
    CompareFast,
}

impl std::str::FromStr for MovieEngine {
    type Err = &'static str;

    fn from_str(value: &str) -> Result<Self, Self::Err> {
        match value {
            "lean" => Ok(Self::Lean),
            "native" => Ok(Self::Native),
            // The fast engine was called batched before.
            "fast" | "batched" => Ok(Self::Fast),
            "compare" => Ok(Self::Compare),
            "compare-fast" | "compare-batched" => Ok(Self::CompareFast),
            _ => Err("expected lean, native, fast, compare or compare-fast"),
        }
    }
}

impl MovieEngine {
    fn as_str(self) -> &'static str {
        match self {
            Self::Lean => "lean",
            Self::Native => "native",
            Self::Fast => "fast",
            Self::Compare => "compare",
            Self::CompareFast => "compare-fast",
        }
    }
}

/// Movie replay settings. Defaults preserve Lean playback with complete pictures.
#[derive(Clone, Copy, Debug, Default)]
pub struct ReplayOptions<'a> {
    pub engine: Option<MovieEngine>,
    pub profile: Option<&'a Path>,
    pub headless: bool,
}

/// A full-game submission. The selected game owns the category and clock.
#[derive(Clone, Copy, Debug)]
pub struct Candidate<'a> {
    pub category: &'a str,
    pub engine: Option<MovieEngine>,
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

    /// Discover markers at `Lemurs/<platform>/Games/<game>/game.toml`.
    pub fn games(&self) -> Result<Vec<Game>, Error> {
        let mut games = Vec::new();
        let mut ids = BTreeSet::new();
        for platform in directories(&self.root.join("Lemurs"))? {
            for directory in directories(&platform.join("Games"))? {
                let marker = directory.join("game.toml");
                if !marker.is_file() {
                    continue;
                }
                let mut game: Game = toml::from_str(&fs::read_to_string(&marker)?)?;
                if !valid_id(&game.id)
                    || !valid_target(&game.target)
                    || game
                        .replay
                        .as_deref()
                        .is_some_and(|target| !valid_target(target))
                    || game
                        .grader
                        .as_deref()
                        .is_some_and(|target| !valid_target(target))
                    || game.cases.is_empty()
                {
                    return Err(Error::Message(format!(
                        "invalid marker {}",
                        marker.display()
                    )));
                }
                if !ids.insert(game.id.clone()) {
                    return Err(Error::Message(format!("duplicate game id: {}", game.id)));
                }
                game.directory = directory;
                games.push(game);
            }
        }
        games.sort_by(|a, b| a.id.cmp(&b.id));
        Ok(games)
    }

    /// Select an explicit game ID or infer one from the invoking directory.
    pub fn select(&self, id: Option<&str>, cwd: &Path) -> Result<Game, Error> {
        self.games()?
            .into_iter()
            .find(|game| match id {
                Some(id) => game.id == id,
                None => cwd.starts_with(&game.directory),
            })
            .ok_or_else(|| {
                Error::Message(match id {
                    Some(id) => format!("unknown game: {id}"),
                    None => "pass a game id or run inside a game directory".into(),
                })
            })
    }

    fn replay_command(&self, game: &Game, image: &Path) -> Result<Command, Error> {
        let target = game.replay_target()?;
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
        let mut child = self.replay_command(game, image)?;
        child
            .arg("--movie")
            .arg(local_file(movie, "file for --movie")?);
        if let Some(engine) = options.engine {
            child.arg("--engine").arg(engine.as_str());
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
            .grader
            .as_deref()
            .ok_or_else(|| Error::Message(format!("{} has no grader", game.id)))?;
        self.run_grader(game, target, image, input, None)
    }

    /// Replay an unregistered input under a game-defined category.
    /// The receipt must identify the selected game, both files and this category.
    pub fn grade_candidate(
        &self,
        game: &Game,
        image: &Path,
        input: &Path,
        candidate: Candidate<'_>,
    ) -> Result<String, Error> {
        if !valid_target(candidate.category) {
            return Err(Error::Message(
                "expected a category ID for --category".into(),
            ));
        }
        self.run_grader(game, game.replay_target()?, image, input, Some(candidate))
    }

    fn run_grader(
        &self,
        game: &Game,
        target: &str,
        image: &Path,
        input: &Path,
        candidate: Option<Candidate<'_>>,
    ) -> Result<String, Error> {
        let image = local_file(image, "file for --rom")?;
        let input = local_file(input, "file for --input")?;
        let mut child = Command::new("lake");
        child
            .current_dir(&self.root)
            .args(["exe", target])
            .arg(&image);
        if let Some(c) = candidate {
            child
                .arg("--candidate")
                .arg(&input)
                .arg("--category")
                .arg(c.category);
            if let Some(engine) = c.engine {
                child.arg("--engine").arg(engine.as_str());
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
        receipt::validate(
            result.stdout,
            &game.id,
            &image,
            &input,
            candidate.map(|c| c.category),
        )
    }

    /// Send each case to a fresh Lean executable and check the complete JSON reply.
    pub fn check(&self, game: &Game) -> Result<(), Error> {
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
                .args(["exe", &game.target])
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

fn valid_id(id: &str) -> bool {
    id.split_once('/').is_some_and(|(platform, game)| {
        [platform, game]
            .iter()
            .all(|s| valid_target(s) && !s.bytes().any(|byte| byte.is_ascii_uppercase()))
    })
}

fn valid_target(target: &str) -> bool {
    !target.is_empty()
        && target
            .bytes()
            .all(|c| c.is_ascii_alphanumeric() || c == b'-' || c == b'_')
        && !target.starts_with('-')
}

fn directories(path: &Path) -> Result<Vec<PathBuf>, Error> {
    if !path.exists() {
        return Ok(Vec::new());
    }
    let mut result = Vec::new();
    for entry in fs::read_dir(path)? {
        let entry = entry?;
        if entry.file_type()?.is_dir() {
            result.push(entry.path());
        }
    }
    result.sort();
    Ok(result)
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn ids_have_two_components() {
        assert!(valid_id("toy/dash"));
        for id in [
            "",
            "toy",
            "toy/",
            "/dash",
            "toy/dash/demo",
            "../dash",
            "toy/ game",
        ] {
            assert!(!valid_id(id));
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
    fn the_old_names_of_the_fast_engine_still_work() {
        for (old, new) in [("batched", "fast"), ("compare-batched", "compare-fast")] {
            let engine: MovieEngine = old.parse().unwrap();
            assert_eq!(engine, new.parse().unwrap());
            assert_eq!(engine.as_str(), new);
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
        assert_eq!(workspace.select(None, &game.directory).unwrap().id, game.id);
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
