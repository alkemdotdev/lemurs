use std::fs;

pub const GAME: &str = "Lemurs/Synthetic/Games/Example";

// Slugs intentionally differ from folder names. Only the grader and search
// targets can produce receipts, so routing either through replay must fail.
pub fn fixture(commands: &str) -> tempfile::TempDir {
    let temp = tempfile::tempdir().unwrap();
    let root = temp.path();
    let game = root.join(GAME);
    fs::create_dir_all(&game).unwrap();
    fs::write(root.join("Cargo.toml"), "").unwrap();
    fs::write(
        root.join("lean-toolchain"),
        include_str!("../../../../lean-toolchain"),
    )
    .unwrap();
    fs::write(
        root.join("lakefile.toml"),
        r#"
name = "fixture"

[[lean_exe]]
name = "reply"
root = "Reply"

[[lean_exe]]
name = "example-replay"
root = "Movie"
"#,
    )
    .unwrap();
    fs::write(
        root.join("Reply.lean"),
        r#"
def main (args : List String) : IO Unit := do
  IO.FS.writeFile "arguments" (String.intercalate "\n" args)
  IO.print (← IO.FS.readFile "reply.json")
"#,
    )
    .unwrap();
    fs::write(
        root.join("Movie.lean"),
        r#"def main : IO Unit := IO.println "movie""#,
    )
    .unwrap();
    fs::write(
        root.join("Lemurs/platforms.toml"),
        "[platforms.test]\nmanifest = \"Synthetic/platform.toml\"",
    )
    .unwrap();
    fs::write(
        root.join("Lemurs/Synthetic/platform.toml"),
        r#"
display_name = "Synthetic platform"

[replay]
reference = "lemurs-nes-lean"

[engines.lemurs-nes-lean]
display_name = "Reference"
adapter = "lean"
provides = ["frame-timing", "work-ram", "palette-indices"]

[engines.lemurs-nes-rust]
display_name = "Native"
adapter = "native"
aliases = ["rust"]
compare = "compare"
provides = ["frame-timing", "work-ram", "palette-indices"]

[engines.lemurs-nes-rust-event-driven]
display_name = "Event-driven"
adapter = "event-driven"
compare = "compare-event-driven"
provides = ["frame-timing", "work-ram", "palette-indices"]

[engines.ram-only]
display_name = "State only"
adapter = "state"
provides = ["frame-timing", "work-ram"]

[games.game]
manifest = "Games/Example/game.toml"
"#,
    )
    .unwrap();
    fs::write(
        game.join("game.toml"),
        format!(
            r#"
display_name = "Example"

[commands]
replay = "example-replay"
{commands}

[replay]
engines = true

[graders.full-game]
runner = "lake"
target = "reply"
requires = ["frame-timing", "work-ram", "palette-indices"]

[revisions]
world = "cartridge.json"

[categories.synthetic]
grader = "full-game"
display_name = "Synthetic"
rule_version = 1
revision = "world"
timing = "NTSC"
clock = "elapsed"
label = "Start to finish"
unit = "ms"
score_unit = "frames"
direction = "min"
rule = "Reach the finish."

[categories.manual]
display_name = "Manual"
rule_version = 1
revision = "world"
timing = "NTSC"
clock = "elapsed"
label = "Start to finish"
unit = "ms"
direction = "min"
rule = "Reach the finish with one hand."
"#
        ),
    )
    .unwrap();
    fs::write(
        game.join("cartridge.json"),
        r#"{"file_sha256":"ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"}"#,
    )
    .unwrap();
    fs::write(game.join("image"), "abc").unwrap();
    fs::write(game.join("pads"), "hello").unwrap();
    temp
}
