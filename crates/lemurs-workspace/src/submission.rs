//! Build a reviewable runs.json from a verified recording and human attribution.
//! This module neither reads files nor publishes anything.
use crate::{Error, VerifiedRun};
use serde::{Deserialize, Serialize};
use serde_json::{Value, json, value::RawValue};
use std::collections::BTreeSet;
use url::Url;

/// Only the reviewer supplies these fields. The replay supplies every measurement.
#[derive(Debug, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Review {
    pub id: String,
    pub authors: Vec<String>,
    pub date: String,
    pub url: String,
    pub input_url: Option<String>,
    /// The reviewer has checked that the input may be shared publicly.
    #[serde(default)]
    pub input_public: bool,
    pub eligibility: String,
    pub sources: Vec<ReviewSource>,
}

#[derive(Debug, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct ReviewSource {
    pub name: String,
    pub url: String,
    pub note: String,
}

#[derive(Debug)]
pub struct Proposal {
    pub ledger: String,
    pub run: Value,
}

fn invalid(message: &str) -> Error {
    Error::Message(format!("cannot propose run: {message}"))
}

fn date(s: &str) -> Result<(), Error> {
    if s.len() != 10
        || !s
            .parse::<toml::value::Datetime>()
            .is_ok_and(|d| d.date.is_some() && d.time.is_none())
    {
        return Err(invalid("use a calendar date in YYYY-MM-DD format"));
    }
    Ok(())
}

// Never include the rejected value in errors. A typo here can expose a local path.
fn public_text(s: &str) -> Result<(), Error> {
    if s.trim().is_empty() || s.chars().any(char::is_control) {
        return Err(invalid("expected nonempty, single-line review text"));
    }
    let paths = ["/Users/", "/home/", ".local/", "~/", "\\"];
    if paths.iter().any(|marker| s.contains(marker)) {
        return Err(invalid("remove local paths from public metadata"));
    }
    for word in s.split_whitespace() {
        if (word.starts_with('/') && word.len() > 1) || word.starts_with("../") {
            return Err(invalid("remove local paths from public metadata"));
        }
        if word.contains("://") {
            host(word)?;
        }
    }
    Ok(())
}

fn host(s: &str) -> Result<String, Error> {
    let reject = || invalid("expected a public HTTPS URL without credentials");
    let url = Url::parse(s).map_err(|_| reject())?;
    let domain = url.domain().ok_or_else(reject)?.trim_end_matches('.');
    if !s.starts_with("https://")
        || s.contains(['\\', ' '])
        || s.chars().any(char::is_control)
        || !url.username().is_empty()
        || url.password().is_some()
        || !domain.contains('.')
        || domain.ends_with(".local")
        || domain.ends_with(".localhost")
        || url.query_pairs().any(|(key, _)| {
            matches!(
                key.to_ascii_lowercase().as_str(),
                "access_token" | "token" | "api_key" | "password" | "x-amz-signature" | "signature"
            )
        })
    {
        return Err(reject());
    }
    Ok(domain.strip_prefix("www.").unwrap_or(domain).to_owned())
}

impl Review {
    /// Check attribution before running potentially expensive replays.
    pub fn validate(&self) -> Result<(), Error> {
        if self.id.is_empty()
            || !self
                .id
                .bytes()
                .all(|b| b.is_ascii_alphanumeric() || b == b'-')
        {
            return Err(invalid("use letters, digits and hyphens for the run ID"));
        }
        if self.authors.is_empty() || self.sources.is_empty() {
            return Err(invalid(
                "provide at least one author and one reviewed source",
            ));
        }
        date(&self.date)?;
        public_text(&self.eligibility)?;
        for author in &self.authors {
            public_text(author)?;
        }
        host(&self.url)?;
        if self.input_url.is_some() != self.input_public {
            return Err(invalid(
                "pair input_url with input_public = true only for a public recording",
            ));
        }
        if let Some(input) = &self.input_url {
            host(input)?;
        }
        for source in &self.sources {
            public_text(&source.name)?;
            public_text(&source.note)?;
            host(&source.url)?;
        }
        Ok(())
    }
}

// Leave every existing object intact, including game-specific fields and formatting.
#[derive(Deserialize, Serialize)]
#[serde(rename_all = "camelCase", deny_unknown_fields)]
struct Ledger {
    as_of: String,
    review: String,
    sources: Vec<Box<RawValue>>,
    runs: Vec<Box<RawValue>>,
}

fn entry(data: &Value) -> Result<Box<RawValue>, Error> {
    Ok(RawValue::from_string(
        serde_json::to_string_pretty(data)?.replace('\n', "\n    "),
    )?)
}

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
struct Row {
    id: String,
    metric: String,
    #[serde(default)]
    excluded: bool,
    movie_frames: Option<u64>,
    movie_ms: Option<u64>,
    elapsed_frames: Option<u64>,
    elapsed_ms: Option<u64>,
    replay: Option<Replay>,
}

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
struct Replay {
    input_sha256: String,
    finishes: Vec<u64>,
}

impl Ledger {
    fn check_board(&self, v: &VerifiedRun, review: &Review) -> Result<(), Error> {
        let movie = v.clock_id == "movie";
        let mut contenders = BTreeSet::new();
        let mut best = None;
        for raw in &self.runs {
            let row: Row = serde_json::from_str(raw.get())?;
            if review.id == row.id || review.id == row.metric {
                return Err(invalid("run ID already in use"));
            }
            // A game may use the input hash alone to select a replay.
            // Excluding a result from ranking cannot resolve that ambiguity.
            if (v.unique_inputs || row.metric == v.category)
                && row
                    .replay
                    .as_ref()
                    .is_some_and(|r| r.input_sha256 == v.input_sha256)
            {
                return Err(invalid(if v.unique_inputs {
                    "input already registered in this game"
                } else {
                    "input already registered in this category"
                }));
            }
            if row.metric != v.category || row.excluded {
                continue;
            }
            contenders.insert(row.id);
            let (frames, ms) = match (
                row.movie_frames,
                row.movie_ms,
                row.elapsed_frames,
                row.elapsed_ms,
            ) {
                (Some(n), Some(ms), None, None) if movie => (n, ms),
                (None, None, Some(n), Some(ms)) if !movie => (n, ms),
                _ => return Err(invalid("existing timing uses another clock")),
            };
            if (frames == v.value && ms != v.score_ms)
                || (frames < v.value && ms > v.score_ms)
                || (frames > v.value && ms < v.score_ms)
            {
                return Err(invalid("conflicting frame counts and times"));
            }
            if let Some(replay) = row.replay {
                let Some(&finish) = replay.finishes.first() else {
                    return Err(invalid("missing replay finish"));
                };
                if replay.finishes.len() < 2 || replay.finishes.iter().any(|&f| f != finish) {
                    return Err(invalid("inconsistent replay finishes"));
                }
                // The earliest victory among tied recordings protects the finish.
                best = Some(best.map_or((frames, finish), |b: (u64, u64)| b.min((frames, finish))));
            }
        }
        if movie && best.is_some_and(|(frames, finish)| v.value < frames && v.finish_frame > finish)
        {
            return Err(invalid("a shorter movie cannot move victory later"));
        }

        #[derive(Deserialize)]
        struct Source {
            url: String,
            leaders: Vec<String>,
        }
        let mut hosts = BTreeSet::new();
        for raw in &self.sources {
            let source: Source = serde_json::from_str(raw.get())?;
            if source.leaders.iter().any(|id| contenders.contains(id)) {
                hosts.insert(host(&source.url)?);
            }
        }
        for source in &review.sources {
            hosts.insert(host(&source.url)?);
        }
        if hosts.len() < 2 {
            return Err(invalid("review a second source host for this category"));
        }
        Ok(())
    }
}

// Keep a copy of the replayed values beside the reviewer’s attribution.
// The site checks the displayed row against these fields when reading Git.
#[derive(Serialize)]
#[serde(rename_all = "camelCase")]
struct Measurement<'a> {
    category: &'a str,
    input_sha256: &'a str,
    movie_rows: u64,
    start: u64,
    finish: u64,
    frames: u64,
    score_ms: u64,
    #[serde(skip_serializing_if = "Option::is_none")]
    prompt_row: Option<u64>,
    #[serde(skip_serializing_if = "Option::is_none")]
    neutral_frames: Option<u64>,
}

/// Add a candidate to an existing ledger in memory. Only the verified observations
/// and the review enter the output, never the raw receipt or the local file paths.
pub fn propose(previous: &str, verified: &VerifiedRun, review: &Review) -> Result<Proposal, Error> {
    review.validate()?;
    let mut ledger: Ledger = serde_json::from_str(previous)?;
    date(&ledger.as_of)?;
    let v = verified;
    if review.id == v.category || matches!(review.id.as_str(), "sources" | "main" | "search") {
        return Err(invalid("run ID collides with a page anchor"));
    }
    public_text(&v.profile)?;
    ledger.check_board(v, review)?;
    let measurement = Measurement {
        category: &v.category,
        input_sha256: &v.input_sha256,
        movie_rows: v.input_frames,
        start: v.start_row,
        finish: v.finish_frame,
        frames: v.value,
        score_ms: v.score_ms,
        prompt_row: v.prompt_row,
        neutral_frames: (v.neutral_frames > 0).then_some(v.neutral_frames),
    };
    let mut replay = json!({
        "inputSha256":v.input_sha256, "emulator":v.engine_id, "movieRows":v.input_frames,
        "start":v.start_row, "finishes":v.finishes,
        "verification":{
            "version":1,"ruleVersion":v.rule_version,"revision":v.revision,
            "timing":v.timing,"clock":v.clock_id,"engineId":v.engine_id,
            "candidateEngineId":v.candidate_engine_id,"profile":v.profile,
            "gameSha256":v.game_sha256,"confirmationRow":v.confirmation_row,
            "grader":v.grader,"eligibility":review.eligibility,"measurement":measurement,
        }
    });
    if let Some(url) = &review.input_url {
        replay["inputUrl"] = json!(url);
    }
    if let Some(row) = measurement.prompt_row {
        replay["promptRow"] = json!(row);
    }
    if let Some(count) = measurement.neutral_frames {
        replay["neutralFrames"] = json!(count);
    }
    let mut run = json!({
        "id":review.id, "authors":review.authors, "date":review.date, "url":review.url,
        "metric":v.category, "replay":replay,
    });
    let (frames, millis) = match v.clock_id.as_str() {
        "movie" => ("movieFrames", "movieMs"),
        "edges" | "elapsed" => ("elapsedFrames", "elapsedMs"),
        _ => return Err(invalid("unsupported clock")),
    };
    run[frames] = json!(v.value);
    run[millis] = json!(v.score_ms);
    ledger.as_of = ledger.as_of.max(review.date.clone());
    for source in &review.sources {
        ledger.sources.push(entry(&json!({
            "name":source.name, "url":source.url, "note":source.note, "leaders":[review.id],
        }))?);
    }
    ledger.runs.push(entry(&run)?);
    Ok(Proposal {
        ledger: format!("{}\n", serde_json::to_string_pretty(&ledger)?),
        run,
    })
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::verify::tests::verified;

    const REVIEW: &str = r#"
id = "new-run"
authors = ["P. Player"]
date = "2028-02-29"
url = "https://example.org/watch"
eligibility = "Both runners followed the route rules."
[[sources]]
name = "Review"
url = "https://example.net/review"
note = "Confirmed the final handoff."
"#;

    fn ledger(v: &VerifiedRun) -> String {
        json!({
            "asOf":"2027-12-01", "review":"https://example.org/rules",
            "sources":[{"name":"Archive","leaders":["older"],"url":"https://example.org/old","note":"First replay."}],
            "runs":[{"id":"older","authors":["Player"],"metric":v.category,"date":"2027-10-02","url":"https://example.org/old",
                "elapsedFrames":v.value,"elapsedMs":v.score_ms,"reason":"Input unavailable"}],
        }).to_string()
    }

    #[test]
    fn proposed_data_comes_from_replays_and_keeps_original_rows() {
        let mut v = verified();
        v.clock_id = "edges".into();
        v.finish_frame = v.start_row + v.value;
        v.finishes = [v.finish_frame; 2];
        v.profile = "NTSC / power on / dot 0".into();
        v.neutral_frames = 80;
        v.confirmation_row = v.input_frames + 80;
        v.prompt_row = None;
        let review: Review = toml::from_str(REVIEW).unwrap();
        let old = ledger(&v);
        let proposal = propose(&old, &v, &review).unwrap();
        let base: Ledger = serde_json::from_str(&old).unwrap();
        assert!(proposal.ledger.contains(base.runs[0].get()));
        assert!(proposal.ledger.contains(base.sources[0].get()));
        let updated: Value = serde_json::from_str(&proposal.ledger).unwrap();
        assert_eq!(updated["asOf"], review.date);
        assert_eq!(updated["sources"][1]["leaders"], json!([review.id]));
        assert_eq!(updated["runs"][1], proposal.run);
        assert_eq!(proposal.run["elapsedFrames"], v.value);
        let replay = &proposal.run["replay"];
        assert_eq!(replay["finishes"], json!(v.finishes));
        assert_eq!(replay["neutralFrames"], 80);
        assert!(replay.get("inputUrl").is_none());
        assert_eq!(replay["verification"]["engineId"], v.engine_id);
        assert_eq!(
            replay["verification"]["candidateEngineId"],
            v.candidate_engine_id
        );
        assert_eq!(replay["verification"]["eligibility"], review.eligibility);
        assert_eq!(
            replay["verification"]["measurement"],
            json!({
                "category":v.category, "inputSha256":v.input_sha256, "movieRows":v.input_frames,
                "start":v.start_row, "finish":v.finish_frame, "frames":v.value, "scoreMs":v.score_ms,
                "neutralFrames":80,
            })
        );
    }

    #[test]
    fn input_link_needs_explicit_permission_and_a_public_url() {
        let mut review: Review = toml::from_str(REVIEW).unwrap();
        let mut v = verified();
        v.prompt_row = Some(5);
        v.confirmation_row = 6;
        review.input_url = Some("https://example.net/movie.fm2".into());
        assert!(review.validate().is_err());
        review.input_public = true;
        let row = propose(&ledger(&v), &v, &review).unwrap().run;
        assert_eq!(row["replay"]["inputUrl"], "https://example.net/movie.fm2");
        let measurement = &row["replay"]["verification"]["measurement"];
        assert_eq!(measurement["promptRow"], 5);
        assert!(measurement.get("neutralFrames").is_none());
        review.input_url = None;
        assert!(review.validate().is_err());
    }

    #[test]
    fn game_wide_input_uniqueness_is_opt_in_and_includes_exclusions() {
        let mut v = verified();
        let review: Review = toml::from_str(REVIEW).unwrap();
        let mut old: Value = serde_json::from_str(&ledger(&v)).unwrap();
        old["runs"].as_array_mut().unwrap().push(json!({
            "id":"old-copy", "metric":"another", "movieFrames":v.input_frames,
            "replay":{"inputSha256":v.input_sha256,"finishes":v.finishes},
        }));
        assert!(propose(&old.to_string(), &v, &review).is_ok());
        v.unique_inputs = true;
        for excluded in [false, true] {
            old["runs"][1]["excluded"] = json!(excluded);
            let err = propose(&old.to_string(), &v, &review).unwrap_err();
            assert!(err.to_string().contains("already registered in this game"));
        }
    }

    #[test]
    fn reject_invalid_attribution_without_echoing_private_data() {
        assert!(toml::from_str::<Review>(&format!("score_ms=1\n{REVIEW}")).is_err());
        for (from, to) in [
            ("2028-02-29", "2027-02-29"),
            ("new-run", "../private"),
            ("P. Player", "/Users/private/run.fm2"),
            ("P. Player", ""),
            (
                "Confirmed the final handoff.",
                "See https://private:password@example.org/",
            ),
            (
                "Confirmed the final handoff.",
                "Follow file:///private/movie.fm2",
            ),
            (
                "https://example.org/watch",
                "https://private:password@example.org/movie",
            ),
            (
                "https://example.net/review",
                "https://example.net/?token=private",
            ),
            ("https://example.net/review", "http://example.net/private"),
        ] {
            let review: Review = toml::from_str(&REVIEW.replace(from, to)).unwrap();
            let err = review.validate().unwrap_err().to_string();
            assert!(!err.contains("private"));
        }
    }

    #[test]
    fn compare_only_eligible_recordings_in_the_selected_category() {
        let mut v = verified();
        v.clock_id = "movie".into();
        v.value = v.input_frames;
        let mut review: Review = toml::from_str(REVIEW).unwrap();
        let mut old: Value = serde_json::from_str(&ledger(&v)).unwrap();
        old["runs"][0] = json!({"id":"older","metric":v.category,"movieFrames":v.value+1,
            "movieMs":v.score_ms+16, "replay":{"inputSha256":"0".repeat(64),"finishes":[v.finish_frame,v.finish_frame]}});
        let check = |o: &Value, r: &Review| propose(&o.to_string(), &v, r);
        assert!(check(&old, &review).is_ok());
        let mut collision = old.clone();
        collision["runs"][0]["replay"]["inputSha256"] = json!(v.input_sha256);
        assert!(check(&collision, &review).is_err());
        for (field, value) in [("id", json!("new-run")), ("movieMs", json!(v.score_ms - 1))] {
            let mut changed = old.clone();
            changed["runs"][0][field] = value;
            assert!(check(&changed, &review).is_err());
        }
        let mut earlier = old.clone();
        earlier["runs"][0]["replay"]["finishes"] = json!([v.finish_frame - 1, v.finish_frame - 1]);
        assert!(
            check(&earlier, &review)
                .unwrap_err()
                .to_string()
                .contains("later")
        );
        let mut different = old.clone();
        different["runs"][0]["metric"] = json!("elsewhere");
        assert!(
            check(&different, &review)
                .unwrap_err()
                .to_string()
                .contains("second source host")
        );
        review.sources[0].url = "https://www.example.org/review".into();
        assert!(
            check(&old, &review)
                .unwrap_err()
                .to_string()
                .contains("second source host")
        );
    }
}
