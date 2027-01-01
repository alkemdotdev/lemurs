use std::fs;

pub const GAME: &str = "Lemurs/Synthetic/Games/Example";

// The stand-in game logs its arguments and emits the supplied receipt.
pub fn fixture(marker: &str) -> tempfile::TempDir {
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
        game.join("game.toml"),
        r#"
id = "test/game"
target = "model"
MARKER
[[cases]]
request = {version = 1}
response = {version = 1}
"#
        .replace("MARKER", marker),
    )
    .unwrap();
    fs::write(game.join("image"), "abc").unwrap();
    fs::write(game.join("pads"), "hello").unwrap();
    temp
}
