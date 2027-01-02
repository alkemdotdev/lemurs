//! Common receipt fields. A game can add observations specific to its rules.
use crate::{Candidate, Category, Direction, Error, Selected};
use serde::Deserialize;
use sha2::{Digest, Sha256};
use std::{fs::File, io::Read, path::Path};

#[derive(Deserialize)]
#[serde(rename_all = "lowercase")]
enum Objective {
    Minimize,
    Maximize,
}

#[derive(Deserialize)]
struct Receipt {
    game: String,
    game_sha256: String,
    input_sha256: String,
    version: u64,
    category: String,
    clock: String,
    profile: String,
    unit: String,
    objective: Objective,
    input_frames: u64,
    finish_frame: u64,
    value: u64,
    start_row: Option<u64>,
    confirmation_row: Option<u64>,
    neutral_frames: Option<u64>,
    prompt_row: Option<u64>,
}

pub(super) fn digest(path: &Path) -> Result<String, Error> {
    let mut file = File::open(path)?;
    let mut hasher = Sha256::new();
    let mut buffer = [0; 16384];
    loop {
        let n = file.read(&mut buffer)?;
        if n == 0 {
            return Ok(hex::encode(hasher.finalize()));
        }
        hasher.update(&buffer[..n]);
    }
}

// A late confirmation is not a late finish. Without a declared neutral
// extension the finish must remain inside the recorded movie.
fn validate_bounds(r: &Receipt, category: Option<&Category>) -> Result<(), &'static str> {
    let limit = category
        .and_then(|c| c.max_neutral_frames)
        .map_or(0, |n| u64::from(n.get()));
    let tail = r.neutral_frames.unwrap_or_default();
    if tail > limit {
        return Err("neutral continuation exceeds category limit");
    }
    if r.finish_frame == 0 || r.finish_frame.saturating_sub(r.input_frames) > tail {
        return Err("finish outside the recording or permitted continuation");
    }
    if limit > 0 {
        let confirmed = r.confirmation_row.ok_or("missing confirmation row")?;
        if confirmed < r.finish_frame
            || r.neutral_frames != Some(confirmed.saturating_sub(r.input_frames))
        {
            return Err("neutral continuation does not match the confirmation row");
        }
        if r.start_row.is_none() {
            return Err("missing start row");
        }
    }
    if let Some(start) = r.start_row {
        if start == 0 || start > r.input_frames || start > r.finish_frame {
            return Err("start outside the recording or after the finish");
        }
        if let Some(rule) = category
            && r.unit == "frames"
        {
            let expected = match rule.clock.as_str() {
                "edges" => r.finish_frame - start,
                "elapsed" => r.finish_frame - start + 1,
                "movie" => r.input_frames,
                _ => return Err("unsupported frame clock"),
            };
            if r.value != expected {
                return Err("frame count disagrees with the category clock");
            }
        }
    }
    if r.confirmation_row.is_some_and(|row| row < r.finish_frame) {
        return Err("confirmation precedes the finish");
    }
    if let Some(prompt) = r.prompt_row
        && (prompt <= r.finish_frame
            || prompt == u64::MAX
            || Some(prompt + 1) != r.confirmation_row)
    {
        return Err("expected two prompt rows after the finish");
    }
    if limit == 0
        && let Some(confirmed) = r.confirmation_row
    {
        let allowance = if r.prompt_row.is_some() { 900 } else { 0 };
        if confirmed.saturating_sub(r.input_frames) > allowance {
            return Err("confirmation outside permitted window");
        }
    }
    Ok(())
}

/// Release stdout only after checking a single complete receipt. Leave
/// game-specific fields intact and keep malformed output out of diagnostics.
pub(super) fn validate(
    bytes: Vec<u8>,
    game: &str,
    image: &Path,
    input: &Path,
    submission: Option<(Candidate<'_>, &Category, Selected<'_>)>,
) -> Result<String, Error> {
    let invalid = |why: &str| Error::Message(format!("{game}: invalid grade receipt ({why})"));
    let output = String::from_utf8(bytes).map_err(|_| invalid("expected UTF-8"))?;
    if !output.trim_start().starts_with('{') {
        return Err(invalid("expected a JSON object"));
    }
    let r: Receipt = serde_json::from_str(&output).map_err(|_| invalid("expected one receipt"))?;
    if r.game != game {
        return Err(invalid("wrong game"));
    }
    if submission.is_some_and(|(request, _, _)| request.category != r.category) {
        return Err(invalid("wrong category"));
    }
    if r.version != 1
        || [&r.category, &r.clock, &r.profile, &r.unit]
            .iter()
            .any(|field| field.trim().is_empty())
    {
        return Err(invalid("missing rules or finish outside the recording"));
    }
    validate_bounds(&r, submission.map(|(_, rule, _)| rule)).map_err(invalid)?;
    if r.game_sha256 != digest(image)? || r.input_sha256 != digest(input)? {
        return Err(invalid("image or input SHA-256 mismatch"));
    }
    if let Some((request, category, engine)) = submission {
        #[derive(Deserialize)]
        struct Evidence {
            rule_version: u32,
            revision: String,
            timing: String,
            clock_id: String,
            engine: String,
            headless: bool,
        }
        let evidence: Evidence = serde_json::from_str(&output)
            .map_err(|_| invalid("missing rule or engine evidence"))?;
        if evidence.rule_version != category.rule_version.get()
            || evidence.revision != category.revision
            || evidence.clock_id != category.clock
            || evidence.timing != category.timing
        {
            return Err(invalid(
                "wrong rule version, revision, clock or timing standard",
            ));
        }
        if r.unit
            != category
                .score_unit
                .as_ref()
                .unwrap_or(&category.unit)
                .as_str()
            || !matches!(
                (&r.objective, &category.direction),
                (Objective::Minimize, Direction::Min) | (Objective::Maximize, Direction::Max)
            )
        {
            return Err(invalid("wrong score unit or ranking direction"));
        }
        if evidence.engine != engine.adapter || evidence.headless != request.headless {
            return Err(invalid("wrong replay engine or output mode"));
        }
        let mut json: serde_json::Value = serde_json::from_str(&output)?;
        if json.get("engine_id").is_some() || json.get("comparison_engine_id").is_some() {
            return Err(invalid("engine identifiers are reserved for the registry"));
        }
        json["engine_id"] = engine.id.into();
        if let Some(other) = engine.reference {
            json["comparison_engine_id"] = other.into();
        }
        return Ok(format!("{json}\n"));
    }
    Ok(output)
}

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::json;

    fn rule(clock: &str, limit: Option<u32>) -> Category {
        serde_json::from_value(json!({
            "display_name":"Game A", "rule_version":1, "revision":"usa", "timing":"NTSC",
            "clock":clock, "label":"First clear", "unit":"ms", "score_unit":"frames",
            "direction":"min", "rule":"Finish on the first clear.", "max_neutral_frames":limit
        }))
        .unwrap()
    }

    fn run() -> Receipt {
        serde_json::from_value(json!({
            "game":"test/game", "game_sha256":"a".repeat(64), "input_sha256":"b".repeat(64),
            "version":1, "category":"game-a", "clock":"First clear", "profile":"NTSC",
            "unit":"frames", "objective":"minimize", "value":12638,
            "start_row":487, "input_frames":13091, "finish_frame":13125,
            "confirmation_row":13905, "neutral_frames":814
        }))
        .unwrap()
    }

    #[test]
    fn edge_clock_counts_a_late_finish_but_never_the_confirmation() {
        let edges = rule("edges", Some(1200));
        let check = |r: &Receipt| validate_bounds(r, Some(&edges));
        let mut r = run();
        assert!(check(&r).is_ok());
        assert!(validate_bounds(&r, Some(&rule("edges", None))).is_err());
        assert!(validate_bounds(&r, None).is_err());
        r.value += 1;
        assert!(check(&r).is_err());
        r.value -= 1;
        r.neutral_frames = Some(1200);
        assert!(check(&r).is_err());
        r.confirmation_row = Some(14291);
        assert!(check(&r).is_ok());
        r.confirmation_row = Some(14292);
        r.neutral_frames = Some(1201);
        assert!(check(&r).is_err());
        r.neutral_frames = Some(34);
        r.confirmation_row = Some(13124);
        assert!(check(&r).is_err());
    }

    #[test]
    fn confirmation_only_never_extends_a_movie_finish() {
        for clock in ["movie", "elapsed"] {
            let category = rule(clock, None);
            let check = |r: &Receipt| validate_bounds(r, Some(&category));
            let mut r = run();
            r.start_row = Some(1);
            r.finish_frame = r.input_frames;
            r.value = r.input_frames;
            r.neutral_frames = None;
            r.prompt_row = Some(r.input_frames + 899);
            r.confirmation_row = Some(r.input_frames + 900);
            assert!(check(&r).is_ok());
            r.finish_frame += 1;
            assert!(check(&r).is_err());
            r.finish_frame -= 1;
            r.prompt_row = Some(r.input_frames + 900);
            r.confirmation_row = Some(r.input_frames + 901);
            assert!(check(&r).is_err());
            r.prompt_row = None;
            r.confirmation_row = Some(r.input_frames + 1);
            assert!(check(&r).is_err());
            r.start_row = Some(0);
            r.confirmation_row = Some(r.input_frames);
            assert!(check(&r).is_err());
        }
    }
}
