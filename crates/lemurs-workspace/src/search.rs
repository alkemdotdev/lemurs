//! Forward a bounded search to the selected game's Lean replay target.
use crate::{Error, Game, Workspace, local_file, receipt, valid_target};
use serde_json::Value;
use std::{path::Path, process::Stdio};

#[derive(Clone, Copy, Debug)]
pub enum SearchAction<'a> {
    Toggle { port: u8, buttons: &'a str },
    DeleteRow,
}

#[derive(Clone, Copy, Debug)]
pub struct SearchPlan<'a> {
    pub category: &'a str,
    /// First and last input rows, one-based and inclusive.
    pub from_row: u32,
    pub to_row: u32,
    pub budget: u32,
    pub action: SearchAction<'a>,
    pub cold: bool,
}

impl Workspace {
    /// Require a verified winner tied to this game, category, image and seed.
    /// The caller checks the proposed edit against the movie format before exporting.
    pub fn search(
        &self,
        game: &Game,
        image: &Path,
        input: &Path,
        plan: SearchPlan<'_>,
    ) -> Result<Value, Error> {
        if !valid_target(plan.category) {
            return Err(Error::Message(
                "expected a category ID for --category".into(),
            ));
        }
        if plan.from_row == 0 || plan.from_row > plan.to_row {
            return Err(Error::Message(
                "expected 1 <= --from-row <= --to-row".into(),
            ));
        }
        let target = game
            .commands
            .search
            .as_deref()
            .ok_or_else(|| Error::Message(format!("{} has no search command", game.id)))?;
        game.category(plan.category)?;
        let mut child = self.image_command(target, image)?;
        let input = local_file(input, "file for --input")?;
        child
            .arg("--search")
            .arg(&input)
            .args(["--category", plan.category])
            .arg("--from-row")
            .arg(plan.from_row.to_string())
            .arg("--to-row")
            .arg(plan.to_row.to_string())
            .arg("--budget")
            .arg(plan.budget.to_string());
        match plan.action {
            SearchAction::Toggle { port, buttons } => {
                child
                    .arg("--port")
                    .arg(port.to_string())
                    .args(["--buttons", buttons]);
            }
            SearchAction::DeleteRow => {
                child.arg("--delete-row");
            }
        }
        if plan.cold {
            child.arg("--cold");
        }
        let result = child.stderr(Stdio::inherit()).output()?;
        if !result.status.success() {
            return Err(Error::Message(format!("{}: search failed", game.id)));
        }
        let invalid =
            |why: &str| Error::Message(format!("{}: invalid search receipt ({why})", game.id));
        let report: Value = serde_json::from_slice(&result.stdout)
            .map_err(|_| invalid("expected one JSON object"))?;
        if report["version"] != 1
            || report["verified"] != true
            || report.get("edit").is_none()
            || report.get("output_sha256").is_some()
        {
            return Err(invalid(
                "expected a verified version 1 result and an edit or null",
            ));
        }
        if report["game"] != game.id || report["category"] != plan.category {
            return Err(invalid("wrong game or category"));
        }
        if report["game_sha256"] != receipt::digest(image)?
            || report["input_sha256"] != receipt::digest(&input)?
        {
            return Err(invalid("image or seed SHA-256 mismatch"));
        }
        plan.check(&report).map_err(invalid)?;
        Ok(report)
    }
}

impl SearchPlan<'_> {
    fn check(&self, report: &Value) -> Result<(), &'static str> {
        let mode = if self.cold { "cold" } else { "checkpoint" };
        let (port, buttons) = match self.action {
            SearchAction::Toggle { port, buttons } => (Value::from(port), buttons),
            SearchAction::DeleteRow => (Value::Null, "delete-row"),
        };
        let actions = report["actions"].as_array().ok_or("missing actions")?;
        if report["mode"] != mode
            || report["from_row"] != self.from_row
            || report["to_row"] != self.to_row
            || report["budget"] != self.budget
            || report.get("port") != Some(&port)
            || !actions
                .iter()
                .map(|a| a.as_str().unwrap_or("").to_ascii_lowercase())
                .eq(buttons.split(',').map(str::to_ascii_lowercase))
        {
            return Err("wrong search plan");
        }
        let trials = report["trials"].as_array().ok_or("missing trials")?;
        let possible = u64::from(self.to_row - self.from_row + 1) * actions.len() as u64;
        if report["proposals"] != trials.len()
            || trials.len() as u64 != possible.min(self.budget.into())
        {
            return Err("incomplete trials");
        }
        let seed = &report["seed"];
        let best = &report["best"];
        for timing in [seed, best] {
            for key in [
                "value",
                "victory_row",
                "prompt_picture",
                "pictures",
                "start_to_victory_ppu_dots",
            ] {
                if timing[key].as_u64().is_none_or(|n| n == 0) {
                    return Err("missing seed or winner timing");
                }
            }
        }
        let edit = &report["edit"];
        if edit.is_null() {
            if best != seed || trials.iter().any(|t| t["comparison"] == "faster") {
                return Err("unchanged winner disagrees with seed or trials");
            }
        } else if best["value"].as_u64() >= seed["value"].as_u64()
            || !trials.iter().any(|trial| {
                trial["edit"] == *edit
                    && trial["comparison"] == "faster"
                    && trial["timing"] == *best
            })
        {
            return Err("no matching successful trial for winner");
        }
        Ok(())
    }
}
