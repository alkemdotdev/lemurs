//! Core admits platforms. Each platform binds a public slug to a game directory.
//! The owning game defines the commands, categories and pages inside it.
use crate::{
    Case, Error, Workspace,
    engines::{Engine, Engines, Replay},
    valid_target,
};
use serde::{Deserialize, Serialize};
use std::{
    collections::{BTreeMap, BTreeSet},
    fs,
    path::{Path, PathBuf},
    sync::Arc,
};

type Map<T> = BTreeMap<String, T>;

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct Root {
    platforms: Map<Binding>,
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct Binding {
    manifest: String,
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct PlatformFile {
    site: Option<PlatformSite>,
    display_name: String,
    games: Map<Binding>,
    #[serde(default)]
    engines: Map<Engine>,
    replay: Option<Replay>,
}

#[derive(Debug, Serialize)]
pub struct Registry {
    pub platforms: Map<Platform>,
}

#[derive(Debug, Deserialize, Serialize)]
#[serde(deny_unknown_fields)]
pub struct PlatformSite {
    pub summary: String,
    #[serde(default)]
    pub articles: Vec<String>,
}

#[derive(Debug, Serialize)]
pub struct Platform {
    #[serde(skip_serializing_if = "Option::is_none")]
    pub site: Option<PlatformSite>,
    pub directory: String,
    pub display_name: String,
    #[serde(flatten, serialize_with = "serialize_engines")]
    pub playback: Arc<Engines>,
    pub games: Map<Game>,
}

fn serialize_engines<S: serde::Serializer>(
    engines: &Engines,
    serializer: S,
) -> Result<S::Ok, S::Error> {
    engines.serialize(serializer)
}

#[derive(Debug, Default, Deserialize, Serialize)]
#[serde(deny_unknown_fields)]
pub struct Commands {
    #[serde(skip_serializing_if = "Option::is_none")]
    pub check: Option<String>,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub replay: Option<String>,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub stage: Option<String>,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub search: Option<String>,
}

#[derive(Debug, Deserialize, Serialize)]
#[serde(deny_unknown_fields)]
pub struct Site {
    pub page: String,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub category_order: Option<Vec<String>>,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub legacy_frame_article: Option<String>,
}

#[derive(Debug, Deserialize, Serialize)]
#[serde(deny_unknown_fields)]
pub struct Article {
    pub slug: String,
    pub display_name: String,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub path: Option<String>,
}

#[derive(Debug, Deserialize, Serialize)]
#[serde(deny_unknown_fields)]
pub struct Credit {
    pub name: String,
    pub role: String,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub source: Option<String>,
}

#[derive(Debug, Deserialize, Serialize, PartialEq, Eq)]
#[serde(rename_all = "lowercase")]
pub enum Direction {
    Min,
    Max,
}

#[derive(Debug, Deserialize, Serialize)]
#[serde(deny_unknown_fields)]
pub struct Category {
    pub display_name: String,
    pub rule_version: std::num::NonZeroU32,
    pub revision: String,
    pub timing: String,
    pub clock: String,
    pub label: String,
    pub unit: String,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub score_unit: Option<String>,
    /// Maximum released-controller rows allowed after the recorded input.
    #[serde(skip_serializing_if = "Option::is_none")]
    pub max_neutral_frames: Option<std::num::NonZeroU32>,
    pub direction: Direction,
    pub rule: String,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub grader: Option<String>,
}

#[derive(Debug, Deserialize, Serialize, PartialEq, Eq)]
#[serde(rename_all = "lowercase")]
pub enum Runner {
    Lake,
    Cargo,
}

#[derive(Debug, Deserialize, Serialize)]
#[serde(deny_unknown_fields)]
pub struct Grader {
    pub runner: Runner,
    pub target: String,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub package: Option<String>,
    pub requires: Vec<String>,
}

#[derive(Debug, Deserialize, Serialize, Default)]
#[serde(deny_unknown_fields)]
pub struct Movie {
    pub engines: bool,
    /// The replay command selects records by movie digest alone.
    #[serde(default)]
    pub unique_inputs: bool,
}

#[derive(Debug, Deserialize, Serialize)]
#[serde(deny_unknown_fields)]
pub struct Game {
    #[serde(skip_deserializing)]
    pub id: String,
    /// Repository-relative path. Only the registry can set it.
    #[serde(skip_deserializing)]
    pub directory: String,
    pub display_name: String,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub summary: Option<String>,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub publisher: Option<String>,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub year: Option<u16>,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub site: Option<Site>,
    #[serde(default)]
    pub commands: Commands,
    #[serde(default)]
    pub replay: Movie,
    #[serde(default)]
    pub articles: Vec<Article>,
    #[serde(default)]
    pub credits: Vec<Credit>,
    #[serde(default)]
    pub links: Map<String>,
    #[serde(default)]
    pub revisions: Map<String>,
    #[serde(default)]
    pub graders: Map<Grader>,
    #[serde(default)]
    pub categories: Map<Category>,
    #[serde(default, skip_serializing)]
    pub(crate) cases: Vec<Case>,
    #[serde(skip)]
    pub(crate) playback: Arc<Engines>,
    #[serde(skip)]
    pub(crate) images: Map<String>,
}

pub(crate) fn slug(s: &str) -> bool {
    s.split('-').all(|part| {
        !part.is_empty()
            && part
                .bytes()
                .all(|b| b.is_ascii_lowercase() || b.is_ascii_digit())
    })
}

fn read<T: serde::de::DeserializeOwned>(root: &Path, path: &Path) -> Result<T, Error> {
    let body = fs::read_to_string(root.join(path))
        .map_err(|e| Error::Message(format!("{}: {e}", path.display())))?;
    toml::from_str(&body).map_err(|e| Error::Message(format!("{}: {e}", path.display())))
}

// Restrict the entire path, including symlink ancestors. A game cannot claim
// another platform's manifest, even via a ../ path or a linked directory.
fn manifest(root: &Path, parent: &Path, file: &str, expected: &str) -> Result<PathBuf, Error> {
    let Some((dir, leaf)) = file.split_once('/') else {
        return Err(Error::Message(format!(
            "expected <directory>/{expected}, got '{file}'"
        )));
    };
    if !valid_target(dir) || leaf != expected {
        return Err(Error::Message(format!("invalid {expected} path '{file}'")));
    }
    let path = parent.join(file);
    if root.join(&path).canonicalize().ok().as_deref() != Some(root.join(&path).as_path()) {
        return Err(Error::Message(format!(
            "missing or linked manifest {}",
            path.display()
        )));
    }
    Ok(path)
}

#[derive(Deserialize, Default)]
struct Lake {
    #[serde(default)]
    lean_exe: Vec<LakeTarget>,
}
#[derive(Deserialize)]
struct LakeTarget {
    name: String,
}

impl Workspace {
    /// Load the same data used by the CLI, CI and the static website.
    pub fn registry(&self) -> Result<Registry, Error> {
        let root = self.root.canonicalize()?;
        let area = Path::new("Lemurs");
        let config: Root = read(&root, &area.join("platforms.toml"))?;
        let lake: Lake = read(&root, Path::new("lakefile.toml"))?;
        let targets = lake.lean_exe.into_iter().map(|e| e.name).collect();
        let mut platforms = Map::new();
        let mut paths = BTreeSet::new();
        for (slug_id, binding) in config.platforms {
            let path = manifest(&root, area, &binding.manifest, "platform.toml")?;
            if !slug(&slug_id) || !paths.insert(path.clone()) {
                return Err(Error::Message(format!(
                    "invalid platform slug or repeated manifest for '{slug_id}'"
                )));
            }
            if matches!(
                slug_id.as_str(),
                "games" | "docs" | "blog" | "guide" | "style" | "brand"
            ) {
                return Err(Error::Message(format!(
                    "reserved platform URL '/{slug_id}/'"
                )));
            }
            let platform: PlatformFile = read(&root, &path)?;
            if let Some(site) = &platform.site {
                let mut articles = BTreeSet::new();
                if site.summary.trim().is_empty()
                    || site
                        .articles
                        .iter()
                        .any(|id| !slug(id) || !articles.insert(id))
                {
                    return Err(Error::Message(format!(
                        "{slug_id}: invalid platform summary or article index"
                    )));
                }
            }
            let playback = Arc::new(Engines {
                replay: platform.replay,
                engines: platform.engines,
            });
            playback
                .validate()
                .map_err(|e| Error::Message(format!("{}: {e}", path.display())))?;
            if platform.display_name.trim().is_empty() {
                return Err(Error::Message(format!(
                    "{slug_id}: missing platform display name"
                )));
            }
            let mut games = Map::new();
            for (key, entry) in platform.games {
                let id = format!("{slug_id}/{key}");
                let binding = entry.manifest.strip_prefix("Games/").ok_or_else(|| {
                    Error::Message(format!("{id}: expected Games/<directory>/game.toml"))
                })?;
                let file = manifest(
                    &root,
                    &path.parent().unwrap().join("Games"),
                    binding,
                    "game.toml",
                )?;
                if !slug(&key) || key == "articles" || !paths.insert(file.clone()) {
                    return Err(Error::Message(format!(
                        "invalid game slug or repeated manifest for '{id}'"
                    )));
                }
                let mut game: Game = read(&root, &file)?;
                game.directory = file.parent().unwrap().to_string_lossy().replace('\\', "/");
                game.id = id;
                game.playback = playback.clone();
                game.validate(&root, &targets)
                    .map_err(|e| Error::Message(format!("{}: {e}", file.display())))?;
                games.insert(key, game);
            }
            platforms.insert(
                slug_id,
                Platform {
                    directory: path.parent().unwrap().to_string_lossy().replace('\\', "/"),
                    display_name: platform.display_name,
                    site: platform.site,
                    playback,
                    games,
                },
            );
        }
        Ok(Registry { platforms })
    }
}

impl Game {
    pub(crate) fn category(&self, name: &str) -> Result<&Category, Error> {
        self.categories
            .get(name)
            .ok_or_else(|| Error::Message(format!("{}: unknown category '{name}'", self.id)))
    }

    fn validate(&mut self, root: &Path, lake: &BTreeSet<String>) -> Result<(), String> {
        if self.display_name.trim().is_empty() {
            return Err("missing game display name".into());
        }
        self.validate_site(root)?;
        self.validate_commands(lake)?;
        self.load_images(root)?;
        self.validate_categories()
    }

    fn validate_commands(&self, lake: &BTreeSet<String>) -> Result<(), String> {
        let c = &self.commands;
        if c.check.is_some() == self.cases.is_empty() {
            return Err("provide commands.check and at least one case together".into());
        }
        for (name, target) in [
            ("check", &c.check),
            ("replay", &c.replay),
            ("stage", &c.stage),
            ("search", &c.search),
        ] {
            if let Some(target) = target
                && (!valid_target(target) || !lake.contains(target))
            {
                return Err(format!(
                    "commands.{name}: unknown Lake executable '{target}'"
                ));
            }
        }
        if self.replay.engines && (c.replay.is_none() || self.playback.replay.is_none()) {
            return Err(
                "selectable movie engines require a replay command and a platform reference".into(),
            );
        }
        for (key, grader) in &self.graders {
            let valid = match grader.runner {
                Runner::Lake => grader.package.is_none() && lake.contains(&grader.target),
                Runner::Cargo => grader.package.as_deref().is_some_and(valid_target),
            };
            if !slug(key) || !valid_target(&grader.target) || !valid {
                return Err(format!(
                    "graders.{key}: invalid {:?} target '{}'",
                    grader.runner, grader.target
                ));
            }
            if grader.requires.iter().any(|s| !slug(s)) {
                return Err(format!("graders.{key}: invalid observation name"));
            }
            self.playback
                .select(None, None, &grader.requires)
                .map_err(|e| format!("graders.{key}: {e}"))?;
        }
        Ok(())
    }

    fn load_images(&mut self, root: &Path) -> Result<(), String> {
        for (key, path) in &self.revisions {
            let file = root.join(&self.directory).join(path);
            if !slug(key)
                || !path.strip_suffix(".json").is_some_and(valid_target)
                || file.canonicalize().ok().as_ref() != Some(&file)
            {
                return Err(format!(
                    "revisions.{key}: expected a local cartridge descriptor"
                ));
            }
            #[derive(Deserialize)]
            struct Image {
                file_sha256: String,
            }
            let image: Image = serde_json::from_slice(&fs::read(&file).map_err(|e| e.to_string())?)
                .map_err(|e| format!("{path}: {e}"))?;
            if image.file_sha256.len() != 64
                || !image
                    .file_sha256
                    .bytes()
                    .all(|c| c.is_ascii_hexdigit() && !c.is_ascii_uppercase())
            {
                return Err(format!("{path}: invalid file_sha256"));
            }
            self.images.insert(key.clone(), image.file_sha256);
        }
        Ok(())
    }

    fn validate_categories(&self) -> Result<(), String> {
        for (key, cat) in &self.categories {
            if !slug(key)
                || [
                    &cat.display_name,
                    &cat.timing,
                    &cat.clock,
                    &cat.label,
                    &cat.unit,
                    &cat.rule,
                ]
                .iter()
                .any(|s| s.trim().is_empty())
                || cat.score_unit.as_ref().is_some_and(|s| s.trim().is_empty())
            {
                return Err(format!(
                    "categories.{key}: invalid slug or empty rule field"
                ));
            }
            if cat.max_neutral_frames.is_some() && cat.clock != "edges" {
                return Err(format!(
                    "categories.{key}: only an edges clock may score after input ends"
                ));
            }
            if !self.revisions.contains_key(&cat.revision) {
                return Err(format!(
                    "categories.{key}: unknown revision '{}'",
                    cat.revision
                ));
            }
            if let Some(name) = &cat.grader
                && !self.graders.contains_key(name)
            {
                return Err(format!("categories.{key}: unknown grader '{name}'"));
            }
        }
        if let Some(order) = self.site.as_ref().and_then(|s| s.category_order.as_ref())
            && (order.len() != self.categories.len()
                || !order
                    .iter()
                    .collect::<BTreeSet<_>>()
                    .into_iter()
                    .eq(self.categories.keys()))
        {
            return Err("site.category_order must contain each category exactly once".into());
        }
        Ok(())
    }

    fn validate_site(&self, root: &Path) -> Result<(), String> {
        if let Some(site) = &self.site {
            if self.summary.as_deref().is_none_or(|s| s.trim().is_empty()) {
                return Err("site pages require a summary".into());
            }
            match site.page.as_str() {
                "overview" => {
                    if self.year.is_none()
                        || self
                            .publisher
                            .as_deref()
                            .is_none_or(|s| s.trim().is_empty())
                    {
                        return Err("game overviews require a publisher and year".into());
                    }
                    if self.articles.iter().any(|a| a.path.is_some()) {
                        return Err("overview articles use articles/<slug>.astro".into());
                    }
                }
                "custom" => {}
                path if path
                    .strip_prefix('/')
                    .and_then(|p| p.strip_suffix('/'))
                    .is_some_and(|p| p.split('/').all(slug)) => {}
                _ => return Err("site.page must be overview, custom or a local page path".into()),
            }
        }
        let mut seen = BTreeSet::new();
        for a in &self.articles {
            if !slug(&a.slug) || !seen.insert(&a.slug) || a.display_name.trim().is_empty() {
                return Err(format!("invalid or duplicate article '{}'", a.slug));
            }
            let path = match &a.path {
                Some(path) if path.strip_suffix(".astro").is_some_and(valid_target) => path.clone(),
                Some(path) => return Err(format!("invalid article path '{path}'")),
                None => format!("articles/{}.astro", a.slug),
            };
            if !root.join(&self.directory).join(&path).is_file() {
                return Err(format!("missing article '{path}'"));
            }
        }
        Ok(())
    }
}
