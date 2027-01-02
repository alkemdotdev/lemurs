mod support;

use lemurs_nes_movie::fm2;
use serde_json::{Value, json};
use sha2::{Digest, Sha256};
use std::{fs, process::Command};
use support::{GAME, fixture};

const SEED: &[u8] = include_bytes!("../../../Lemurs/NES/crates/movie/examples/two-pads.fm2");

fn sha(bytes: &[u8]) -> String {
    hex::encode(Sha256::digest(bytes))
}

fn receipt(edit: Value) -> Value {
    let seed = json!({"value":3,"victory_row":3,"prompt_picture":4,"pictures":5,"start_to_victory_ppu_dots":99});
    let best = if edit.is_null() {
        seed.clone()
    } else {
        json!({"value":2,"victory_row":2,"prompt_picture":3,"pictures":4,"start_to_victory_ppu_dots":66})
    };
    let mut report = json!({"game":"test/game","category":"synthetic","version":1,"verified":true,
        "game_sha256":sha(b"abc"), "input_sha256":sha(SEED), "edit":edit, "counters":[3,1],
        "mode":"checkpoint","from_row":2,"to_row":3,"budget":3,"port":1,"actions":["A","B"],
        "seed":seed, "best":best,"proposals":3,"trials":[
            {"comparison":"rejected"},{"comparison":"rejected"},{"comparison":"rejected"}]});
    if !edit.is_null() {
        report["trials"][0] = json!({"edit":edit, "comparison":"faster","timing":best});
    }
    report
}

fn run(root: &std::path::Path, reply: &Value, flags: &[&str]) -> std::process::Output {
    let game = root.join(GAME);
    fs::write(game.join("seed.fm2"), SEED).unwrap();
    fs::write(root.join("reply.json"), reply.to_string()).unwrap();
    Command::new(env!("CARGO_BIN_EXE_lemurs"))
        .current_dir(game)
        .args([
            "search",
            "--rom",
            "image",
            "--input",
            "seed.fm2",
            "--category",
            "synthetic",
            "--from-row",
            "2",
            "--to-row",
            "3",
            "--budget",
            "3",
        ])
        .args(flags)
        .output()
        .unwrap()
}

#[test]
fn export_changes_one_pad_or_removes_one_row_and_leaves_the_seed_intact() {
    let temp = fixture(r#"search = "reply""#);
    let root = temp.path().canonicalize().unwrap();
    let game = root.join(GAME);
    let base = format!(
        "{}\n--search\n{}\n--category\nsynthetic\n--from-row\n2\n--to-row\n3\n--budget\n3\n",
        game.join("image").display(),
        game.join("seed.fm2").display()
    );
    let cases = [
        (
            json!({"row":3,"port":2,"button":"B","mask":2}),
            &["--buttons", "b,A", "--port", "2", "--cold"][..],
            "--port\n2\n--buttons\nb,A\n--cold",
        ),
        (
            json!({"row":2,"port":0,"button":"delete-row","mask":0}),
            &["--delete-row"][..],
            "--delete-row",
        ),
        (
            Value::Null,
            &[][..],
            "--port\n1\n--buttons\nA,B,Select,Start,Up,Down,Left,Right",
        ),
    ];
    for (id, (edit, options, expected)) in cases.into_iter().enumerate() {
        let dest = format!("winner {id}.fm2");
        let args = [options, &["--out", &dest]].concat();
        let mut reply = receipt(edit);
        match id {
            0 => {
                reply["port"] = json!(2);
                reply["mode"] = json!("cold");
                reply["actions"] = json!(["B", "A"]);
                reply["trials"].as_array_mut().unwrap().swap(0, 2);
            }
            1 => {
                reply["port"] = Value::Null;
                reply["actions"] = json!(["delete-row"]);
                reply["proposals"] = json!(2);
                reply["trials"].as_array_mut().unwrap().pop();
            }
            _ => {
                reply["actions"] =
                    json!(["A", "B", "Select", "Start", "Up", "Down", "Left", "Right"])
            }
        }
        let result = run(&root, &reply, &args);
        assert!(
            result.status.success(),
            "{}",
            String::from_utf8_lossy(&result.stderr)
        );
        assert_eq!(
            fs::read_to_string(root.join("arguments")).unwrap(),
            base.clone() + expected
        );
        let file = game.join(&dest);
        let bytes = fs::read(&file).unwrap();
        let report: Value = serde_json::from_slice(&result.stdout).unwrap();
        assert_eq!(report["counters"], reply["counters"]);
        assert_eq!(report["output_sha256"], sha(&bytes));
        let mut movie = fm2::decode(SEED).unwrap();
        match id {
            0 => movie.frames[2].pads[1] ^= 2,
            1 => {
                movie.frames.remove(1);
            }
            _ => assert_eq!(bytes, SEED),
        }
        assert_eq!(fm2::decode(&bytes).unwrap(), movie);
        assert_eq!(fs::read(game.join("seed.fm2")).unwrap(), SEED);
        #[cfg(unix)]
        {
            use std::os::unix::fs::PermissionsExt;
            assert_eq!(file.metadata().unwrap().permissions().mode() & 0o077, 0);
        }
        let again = run(&root, &receipt(Value::Null), &args);
        assert!(!again.status.success() && again.stdout.is_empty());
        assert_eq!(fs::read(&file).unwrap(), bytes);
    }
}

#[test]
fn no_export_on_wrong_identity_incomplete_verification_or_an_out_of_plan_edit() {
    let temp = fixture(r#"search = "reply""#);
    for (field, bad) in [
        ("game", json!("other/game")),
        ("category", json!("other")),
        ("game_sha256", json!(sha(SEED))),
        ("input_sha256", json!(sha(b"abc"))),
        ("verified", json!(false)),
        ("version", json!(0)),
        ("output_sha256", json!("stale")),
        ("mode", json!("cold")),
        ("from_row", json!(1)),
        ("to_row", json!(4)),
        ("budget", json!(4)),
        ("actions", json!(["B", "A"])),
        ("port", json!(2)),
        ("proposals", json!(1)),
        ("trials", Value::Null),
        ("seed", Value::Null),
        ("best", Value::Null),
        ("edit", json!({"row":1,"port":1,"button":"A","mask":1})),
        ("edit", json!({"row":2,"port":2,"button":"A","mask":1})),
        ("edit", json!({"row":2,"port":1,"button":"B","mask":1})),
        (
            "edit",
            json!({"row":2,"port":1,"button":"Right","mask":128}),
        ),
        (
            "edit",
            json!({"row":2,"port":0,"button":"delete-row","mask":0}),
        ),
        // The budget ends on A at row 3.
        ("edit", json!({"row":3,"port":1,"button":"B","mask":2})),
    ] {
        let mut reply = if field == "edit" {
            receipt(bad.clone())
        } else {
            receipt(Value::Null)
        };
        reply[field] = bad;
        let result = run(
            temp.path(),
            &reply,
            &["--buttons", "A,B", "--out", "unverified.fm2"],
        );
        assert!(
            !result.status.success() && result.stdout.is_empty(),
            "{reply}"
        );
        assert!(!temp.path().join(GAME).join("unverified.fm2").exists());
    }
}

#[test]
fn reject_conflicting_proposal_types_or_existing_output_before_starting_lean() {
    let temp = fixture(r#"search = "reply""#);
    for args in [
        &["--delete-row", "--buttons", "A"][..],
        &["--delete-row", "--port", "1"][..],
        &["--out", "seed.fm2"][..],
        &["--port", "3"][..],
    ] {
        let result = run(temp.path(), &receipt(Value::Null), args);
        assert!(!result.status.success() && result.stdout.is_empty());
    }
    assert!(!temp.path().join("arguments").exists());
    assert_eq!(
        fs::read(temp.path().join(GAME).join("seed.fm2")).unwrap(),
        SEED
    );
}

#[test]
fn a_verified_flag_alone_cannot_authorize_a_winner() {
    let temp = fixture(r#"search = "reply""#);
    for (key, bad) in [
        ("comparison", json!("rejected")),
        ("edit", Value::Null),
        ("timing", json!({"value":2})),
    ] {
        let mut reply = receipt(json!({"row":2,"port":1,"button":"A","mask":1}));
        reply["trials"][0][key] = bad;
        let result = run(
            temp.path(),
            &reply,
            &["--buttons", "A,B", "--out", "invalid.fm2"],
        );
        assert!(!result.status.success() && result.stdout.is_empty());
        assert!(String::from_utf8_lossy(&result.stderr).contains("no matching successful trial"));
        assert!(!temp.path().join(GAME).join("invalid.fm2").exists());
    }
}
