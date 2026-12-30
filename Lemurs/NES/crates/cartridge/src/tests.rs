use super::*;
use serde_json::{Value, json};
use tempfile::tempdir;

fn image() -> Vec<u8> {
    let mut bytes = vec![0; HEADER + PRG_UNIT + CHR_UNIT];
    bytes[..6].copy_from_slice(b"NES\x1a\x01\x01");
    bytes
}

fn descriptor(bytes: &[u8]) -> Value {
    json!({
        "name": "Synthetic",
        "mapper": 0,
        "file_sha256": hex::encode(Sha256::digest(bytes)),
        "payload_sha256": hex::encode(Sha256::digest(&bytes[HEADER..]))
    })
}

fn register(dir: &Path, name: &str, entry: &Value) {
    let game = dir.join(name);
    fs::create_dir_all(&game).unwrap();
    fs::write(game.join("cartridge.json"), entry.to_string()).unwrap();
}

#[test]
fn exact_image_is_the_one_returned_to_the_emulator() {
    let dir = tempdir().unwrap();
    let bytes = image();
    register(dir.path(), "Dummy", &descriptor(&bytes));
    let local = dir.path().join("unrelated-name");
    fs::write(&local, &bytes).unwrap();
    let found = identify_file(&local, dir.path()).unwrap();
    assert_eq!(found.name, "Synthetic");
    assert_eq!(found.mapper, 0);
    assert_eq!(found.load(&local).unwrap(), bytes);
    let mut altered = bytes;
    altered[HEADER] ^= 1;
    fs::write(&local, &altered).unwrap();
    assert!(matches!(found.load(&local), Err(Error::Unknown)));
}

#[test]
fn distinguishes_an_alternate_header_from_an_altered_payload() {
    let dir = tempdir().unwrap();
    let mut bytes = image();
    register(dir.path(), "Original", &descriptor(&bytes));
    bytes[6] ^= 1;
    assert!(matches!(
        identify(&bytes, dir.path()),
        Err(Error::HeaderMismatch)
    ));
    let mut second = descriptor(&bytes);
    second["name"] = "Alternate".into();
    register(dir.path(), "Second", &second);
    assert_eq!(identify(&bytes, dir.path()).unwrap().name, "Alternate");
    bytes[HEADER + PRG_UNIT] ^= 1;
    assert!(matches!(identify(&bytes, dir.path()), Err(Error::Unknown)));
}

#[test]
fn trainer_belongs_to_the_file_but_not_the_payload() {
    let mut bytes = image();
    let mut entry = descriptor(&bytes);
    bytes[6] |= 4;
    bytes.splice(HEADER..HEADER, [42; TRAINER]);
    entry["file_sha256"] = hex::encode(Sha256::digest(&bytes)).into();
    let cart: Cartridge = serde_json::from_value(entry).unwrap();
    cart.verify(&bytes).unwrap();
    bytes[HEADER] ^= 1;
    assert!(matches!(cart.verify(&bytes), Err(Error::HeaderMismatch)));
}

#[test]
fn rejects_missing_prg_truncation_and_extra_bytes() {
    let mut bytes = image();
    for len in [0, HEADER - 1, HEADER, bytes.len() - 1] {
        assert!(Fingerprint::of(&bytes[..len]).is_err());
    }
    bytes.push(0);
    assert!(matches!(Fingerprint::of(&bytes), Err(Error::Length { .. })));
    bytes[4] = 0;
    assert!(matches!(Fingerprint::of(&bytes), Err(Error::Header(_))));
}

#[test]
fn validates_the_linear_nes2_size_and_all_twelve_mapper_bits() {
    let mut bytes = image();
    bytes[6] = 0x10;
    bytes[7] = 0x28;
    bytes[8] = 3;
    bytes[9] = 0x10;
    assert!(matches!(Fingerprint::of(&bytes), Err(Error::Length { .. })));
    bytes.resize(bytes.len() + 256 * CHR_UNIT, 0);
    assert_eq!(Fingerprint::of(&bytes).unwrap().mapper, 0x321);
    for exponent in [0x0f, 0xf0] {
        bytes[9] = exponent;
        assert!(matches!(Fingerprint::of(&bytes), Err(Error::Header(_))));
    }
}

#[test]
fn refuses_unknown_layouts_and_malformed_signatures() {
    for (index, value) in [(0, 0), (7, 2), (7, 4), (7, 12), (12, 1)] {
        let mut bytes = image();
        bytes[index] = value;
        assert!(matches!(Fingerprint::of(&bytes), Err(Error::Header(_))));
    }
    let mut extra = image();
    extra[7] = 8;
    extra[14] = 1;
    assert!(matches!(Fingerprint::of(&extra), Err(Error::Header(_))));
}

#[test]
fn skips_unregistered_games_and_rejects_duplicate_matches() {
    let dir = tempdir().unwrap();
    let bytes = image();
    register(dir.path(), "Nested/Ignore", &descriptor(&bytes));
    assert!(matches!(identify(&bytes, dir.path()), Err(Error::Unknown)));
    for game in ["First", "Second"] {
        register(dir.path(), game, &descriptor(&bytes));
    }
    assert!(matches!(
        identify(&bytes, dir.path()),
        Err(Error::Duplicate)
    ));
}

#[test]
fn rejects_inconsistent_or_malformed_manifest_fields() {
    let dir = tempdir().unwrap();
    let bytes = image();
    for (key, bad) in [
        ("mapper", json!(1)),
        ("payload_sha256", json!("00".repeat(32))),
    ] {
        let mut bad_entry = descriptor(&bytes);
        bad_entry[key] = bad;
        register(dir.path(), "Bad", &bad_entry);
        assert!(matches!(
            identify(&bytes, dir.path()),
            Err(Error::Inconsistent)
        ));
    }
    for (key, bad) in [
        ("mapper", json!(4096)),
        ("mapper", json!(-1)),
        ("name", json!("\n")),
        ("payload_sha256", json!("GG".repeat(32))),
        ("file_sha256", json!("00")),
        ("file_sha256", json!("ABCDEF".repeat(11))),
        ("typo", json!(true)),
    ] {
        let mut bad_entry = descriptor(&bytes);
        bad_entry[key] = bad;
        register(dir.path(), "Bad", &bad_entry);
        assert!(matches!(
            identify(&bytes, dir.path()),
            Err(Error::Manifest { .. })
        ));
    }
}

#[test]
fn rejects_non_files_and_oversized_images_before_loading() {
    let dir = tempdir().unwrap();
    assert!(matches!(read_image(dir.path()), Err(Error::NotFile)));
    let path = dir.path().join("oversized");
    File::create(&path)
        .unwrap()
        .set_len(MAX_IMAGE as u64 + 1)
        .unwrap();
    assert!(matches!(read_image(&path), Err(Error::Header(_))));
}
