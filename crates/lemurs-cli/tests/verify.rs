mod support;

use serde_json::{Value, json};
use std::{
    fs,
    path::Path,
    process::{Command, Output},
};
use support::GAME;

const REVIEW: &str = r#"
id = "new-run"
date = "2027-01-02"
authors = ["Runner"]
url = "https://example.org/watch"
eligibility = "Checked the one-player route and both controllers."
[[sources]]
name = "Community"
url = "https://example.net/record"
note = "Compared the published inputs."
[[sources]]
name = "Author"
url = "https://example.org/record"
note = "Confirmed the final frame."
"#;

fn sample() -> Value {
    json!({
        "version":1,"game":"test/game","game_sha256":"ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad",
        "input_sha256":"2cf24dba5fb0a30e26e83b2ac5b9e29e1b161e5c1fa7425e73043362938b9824",
        "category":"synthetic","revision":"world","timing":"NTSC","clock_id":"elapsed",
        "status":"candidate","rule_version":1,"clock":"Start through finish",
        "engine":"native","headless":true,"unit":"frames","value":4,"score_ms":67,"profile":"test",
        "objective":"minimize","input_frames":5,"start_row":1,"finish_frame":4,
        "confirmation_row":5,"observation":{"opaque":"private extra data"}
    })
}

fn fixture() -> tempfile::TempDir {
    let temp = support::fixture("");
    let root = temp.path();
    // Each invocation reads the engine-specific observations afresh.
    fs::write(
        root.join("Reply.lean"),
        r#"
def main (args : List String) : IO Unit := do
  let [_, "--candidate", _, "--category", "synthetic", "--engine", engine, "--headless"] := args
    | throw (IO.userError "expected a full-game replay")
  IO.FS.withFile "calls" .append fun h => h.putStrLn engine
  IO.print (← IO.FS.readFile (engine ++ ".json"))
"#,
    )
    .unwrap();
    let mut candidate = sample();
    fs::write(root.join("native.json"), candidate.to_string()).unwrap();
    candidate["engine_id"] = json!("lemurs-nes-rust");
    fs::write(root.join(GAME).join("claim.json"), candidate.to_string()).unwrap();
    let mut reference = sample();
    reference["engine"] = json!("lean");
    fs::write(root.join("lean.json"), reference.to_string()).unwrap();
    fs::write(root.join(GAME).join("review.toml"), REVIEW).unwrap();
    fs::write(
        root.join(GAME).join("runs.json"),
        r#"{"asOf":"2027-01-01","review":"https://example.org/rules","sources":[],"runs":[]}"#,
    )
    .unwrap();
    temp
}

fn run(dir: &Path, command: &str, flags: &[&str]) -> Output {
    let mut process = Command::new(env!("CARGO_BIN_EXE_lemurs"));
    process
        .current_dir(dir)
        .args([command, "claim.json", "--rom", "image", "--input", "pads"]);
    if command == "submit" {
        process.args(["--metadata", "review.toml"]);
    }
    process.args(flags).output().unwrap()
}
fn read(out: Output) -> Value {
    assert!(
        out.status.success(),
        "{}",
        String::from_utf8_lossy(&out.stderr)
    );
    serde_json::from_slice(&out.stdout).unwrap()
}
fn reject(out: Output, why: &str) {
    assert!(!out.status.success() && out.stdout.is_empty());
    let reason = String::from_utf8(out.stderr).unwrap();
    assert!(reason.contains(why), "{reason}");
    assert!(!reason.contains("private"), "{reason}");
}

#[test]
fn submit_reproduces_twice_and_writes_only_the_requested_new_file() {
    let temp = fixture();
    let root = temp.path();
    let dir = root.join(GAME);
    let previous = fs::read(dir.join("runs.json")).unwrap();
    let preview = read(run(&dir, "submit", &["--json"]));
    assert_eq!(preview["written"], false);
    assert_eq!(preview["status"], "proposal");
    assert!(!preview.to_string().contains("private"));
    let report = read(run(&dir, "submit", &["--out", "proposal.json", "--json"]));
    assert_eq!(
        fs::read_to_string(root.join("calls")).unwrap(),
        "native\nlean\nnative\nlean\n"
    );
    assert_eq!(report["written"], true);
    let ledger: Value =
        serde_json::from_slice(&fs::read(dir.join("proposal.json")).unwrap()).unwrap();
    assert_eq!(ledger["runs"][0], report["run"]);
    assert_eq!(ledger["runs"][0], preview["run"]);
    assert_eq!(ledger["runs"][0]["elapsedFrames"], 4);
    let measurement = &ledger["runs"][0]["replay"]["verification"]["measurement"];
    assert_eq!(measurement["frames"], 4);
    assert_eq!(measurement["scoreMs"], 67);
    assert_eq!(
        measurement["inputSha256"],
        report["verification"]["input_sha256"]
    );
    assert_eq!(ledger["runs"][0]["replay"]["finishes"], json!([4, 4]));
    assert_eq!(
        ledger["runs"][0]["replay"]["verification"]["engineId"],
        "lemurs-nes-lean"
    );
    assert_eq!(
        ledger["runs"][0]["replay"]["verification"]["candidateEngineId"],
        "lemurs-nes-rust"
    );
    assert!(!ledger.to_string().contains("private"));
    reject(run(&dir, "submit", &["--out", "runs.json"]), "new file");
    assert_eq!(fs::read(dir.join("runs.json")).unwrap(), previous);
    fs::copy(dir.join("proposal.json"), dir.join("runs.json")).unwrap();
    reject(run(&dir, "submit", &["--out", "duplicate.json"]), "already");
    assert!(!dir.join("duplicate.json").exists());
}

#[test]
fn verify_never_accepts_a_saved_verdict_or_a_different_reference() {
    let temp = fixture();
    let root = temp.path();
    let dir = root.join(GAME);
    let report = read(run(&dir, "verify", &["--json"]));
    assert_eq!(report["finishes"], json!([4, 4]));
    assert_eq!(report["engine_id"], "lemurs-nes-lean");
    assert_eq!(report["candidate_engine_id"], "lemurs-nes-rust");
    assert_eq!(
        fs::read_to_string(root.join("calls")).unwrap(),
        "native\nlean\n"
    );
    let saved = fs::read_to_string(dir.join("claim.json")).unwrap();
    for (field, wrong, err) in [
        ("status", json!("verified"), "candidate receipt"),
        ("version", json!(2), "candidate receipt"),
        ("input_sha256", json!("a".repeat(64)), "SHA-256"),
        ("value", json!(3), "value"),
        ("profile", json!("private profile"), "profile"),
        ("rule_version", json!(2), "rule_version"),
        ("clock_id", json!("movie"), "clock_id"),
        ("observation", json!({}), "observation"),
    ] {
        let mut bad: Value = serde_json::from_str(&saved).unwrap();
        bad[field] = wrong;
        fs::write(dir.join("claim.json"), bad.to_string()).unwrap();
        reject(run(&dir, "verify", &[]), err);
    }
    fs::write(dir.join("claim.json"), saved).unwrap();
    let mut bad = sample();
    bad["engine"] = json!("lean");
    bad["observation"] = json!({"bad":"private reference"});
    fs::write(root.join("lean.json"), bad.to_string()).unwrap();
    reject(
        run(&dir, "submit", &["--out", "new.json"]),
        "reference replay",
    );
    assert!(!dir.join("new.json").exists());
}

#[test]
fn reject_invalid_or_sensitive_review_metadata_before_replay() {
    let temp = fixture();
    let root = temp.path();
    let dir = root.join(GAME);
    for (data, reason) in [
        (format!("value=1\n{REVIEW}"), "metadata"),
        (
            REVIEW.replace("Runner", "/Users/private/path"),
            "local paths",
        ),
    ] {
        fs::write(dir.join("review.toml"), data).unwrap();
        let out = run(&dir, "submit", &["--out", "new.json"]);
        let error = String::from_utf8(out.stderr).unwrap();
        assert!(
            !out.status.success() && out.stdout.is_empty() && error.contains(reason),
            "{error}"
        );
        assert!(!error.contains("/Users/private"));
    }
    assert!(!root.join("calls").exists() && !dir.join("new.json").exists());
}
