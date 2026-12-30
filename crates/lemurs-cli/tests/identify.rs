use std::{fs, process::Command};

/// A new game only needs a local manifest. The input path is relative to the caller.
#[test]
fn identify_from_a_game_directory() {
    let root = tempfile::tempdir().unwrap();
    let game = root.path().join("Lemurs/NES/Games/Example");
    fs::create_dir_all(&game).unwrap();
    for name in ["Cargo.toml", "lakefile.toml"] {
        fs::write(root.path().join(name), "").unwrap();
    }
    // The fixture has one 16KiB bank of zeros and no trainer or graphics ROM.
    let mut image = vec![0_u8; 16 + 16384];
    image[..5].copy_from_slice(b"NES\x1a\x01");
    fs::write(
        game.join("cartridge.json"),
        r#"{
            "name": "Synthetic",
            "mapper": 0,
            "file_sha256": "dc0d9711c5cbfa24c5fb8091cbbe4df8aeb732ecb57229999c9207fa2637f485",
            "payload_sha256": "4fe7b59af6de3b665b67788cc2f99892ab827efae3a467342b3bb4e3bc8e5bfe"
        }"#,
    )
    .unwrap();

    let run = |bytes: &[u8]| {
        let name = "private file";
        fs::write(game.join(name), bytes).unwrap();
        Command::new(env!("CARGO_BIN_EXE_lemurs"))
            .current_dir(&game)
            .args(["identify", name])
            .output()
            .unwrap()
    };
    let found = run(&image);
    assert!(found.status.success());
    assert_eq!(found.stdout, b"Synthetic: exact file match (mapper 0)\n");
    assert!(found.stderr.is_empty());

    image[6] = 1;
    let other = run(&image);
    assert_eq!(other.status.code(), Some(1));
    assert!(other.stdout.is_empty());
    let error = String::from_utf8(other.stderr).unwrap();
    assert!(error.contains("header or trainer differs"));
    assert!(!error.contains("private file"));
    assert!(!error.contains(&*game.to_string_lossy()));
}
