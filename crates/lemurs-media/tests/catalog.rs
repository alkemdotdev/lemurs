mod common;

use image_webp::{ColorType, WebPEncoder};
use lemurs_media::{
    catalog::{Catalog, Kind, at_revision},
    image, inspect_flac,
};
use std::{fs, path::Path, process::Command};
use tempfile::TempDir;

fn repo() -> TempDir {
    let dir = tempfile::tempdir().unwrap();
    assert!(
        Command::new("git")
            .args(["init", "-q"])
            .current_dir(dir.path())
            .status()
            .unwrap()
            .success()
    );
    dir
}

fn commit_fixture(root: &Path) {
    for args in [
        &["add", "."][..],
        &[
            "-c",
            "user.name=Test",
            "-c",
            "user.email=test@example.invalid",
            "-c",
            "commit.gpgsign=false",
            "commit",
            "-q",
            "-m",
            "fixture",
        ],
    ] {
        assert!(
            Command::new("git")
                .args(args)
                .current_dir(root)
                .status()
                .unwrap()
                .success()
        );
    }
}

fn check_error(root: &Path, needle: &str) {
    let error = Catalog::discover(root).unwrap().check().unwrap_err();
    assert!(format!("{error:#}").contains(needle), "{error:#}");
}

const CREDIT: &str =
    "[[source]]\ncredit='Test author'\norigin='test generator'\nrights='test fixture'\n";

#[test]
fn credits_and_pixels_belong_to_each_owner() {
    let dir = repo();
    let root = dir.path();
    let game = root.join("nested game");
    fs::create_dir(&game).unwrap();
    let art = game.join("one pixel.webp");
    let manifest = game.join("media.toml");
    WebPEncoder::new(fs::File::create(&art).unwrap())
        .encode(&[2, 3, 4, 0], 1, 1, ColorType::Rgba8)
        .unwrap();
    check_error(root, "missing credit");
    let hash = image::inspect(&art).unwrap().rgba_sha256;
    let record = format!("'one pixel.webp' = {{width=1,height=1,rgba_sha256='{hash}'}}");
    let valid = format!("{CREDIT}[source.images]\n{record}\n");
    fs::write(&manifest, valid.replace("Test author", " ")).unwrap();
    check_error(root, "provide credit");
    fs::write(&manifest, valid.replace(&hash, &"0".repeat(64))).unwrap();
    check_error(root, "media changed");
    fs::write(&manifest, valid.replace("one pixel", "../outside")).unwrap();
    check_error(root, "below the manifest");
    fs::write(&manifest, &valid).unwrap();
    fs::write(root.join(".gitignore"), "dist/\n").unwrap();
    fs::create_dir(root.join("dist")).unwrap();
    fs::write(root.join("dist/ignored.png"), []).unwrap();
    let stats = Catalog::discover(root).unwrap().check().unwrap();
    assert_eq!(stats.0[&Kind::Raster].count, 1);
    fs::copy(&art, game.join("copy.webp")).unwrap();
    fs::write(&manifest, valid + &record.replace("one pixel", "copy")).unwrap();
    check_error(root, "duplicates");
    fs::remove_file(&art).unwrap();
    check_error(root, "missing or unsupported");
}

#[test]
fn stats_compare_a_revision_to_the_working_tree() {
    let dir = repo();
    let root = dir.path();
    fs::write(root.join("old name.PNG"), [1, 2, 3]).unwrap();
    check_error(root, "use WebP");
    commit_fixture(root);
    fs::remove_file(root.join("old name.PNG")).unwrap();
    fs::write(root.join("new.webp"), [1, 2]).unwrap();
    assert_eq!(at_revision(root, "HEAD").unwrap().total().bytes, 3);
    assert_eq!(
        Catalog::discover(root)
            .unwrap()
            .stats()
            .unwrap()
            .total()
            .bytes,
        2
    );
    assert!(at_revision(root, "not-a-revision").is_err());
}

#[test]
fn flac_checks_the_sample_values_and_the_clock() {
    // Four interleaved stereo frames containing signed 16-bit integers 1 through 8.
    let bytes = hex::decode(concat!(
        "664c6143000000221000100000001b00001b01f402f000000004f24ec90793a7eb046d5cfac43cf0a528",
        "84000028200000007265666572656e6365206c6962464c414320312e352e3020323032353032313100000000",
        "fff864180003480200010003000500070380010004000c00203853"
    ))
    .unwrap();
    let dir = repo();
    let file = dir.path().join("probe.flac");
    fs::write(&file, &bytes).unwrap();
    let audio = inspect_flac(&file).unwrap();
    assert_eq!(
        (
            audio.channels,
            audio.bits_per_sample,
            audio.samples_per_channel
        ),
        (2, 16, 4)
    );
    // SHA-256 of integers 1 through 8 as interleaved little-endian i32s.
    const EXPECTED: &str = "8b4b2444e57aed8c2d05a1293255da1b048c63224317d4666230760935fa4a18";
    assert_eq!(audio.pcm_sha256, EXPECTED);
    let manifest = format!(
        "{CREDIT}[source.audio.'probe.flac']\nsample_rate=8000\nchannels=2\nbits_per_sample=16\nsamples_per_channel=4\npcm_sha256='{}'\n",
        EXPECTED
    );
    let path = dir.path().join("media.toml");
    fs::write(&path, &manifest).unwrap();
    Catalog::discover(dir.path()).unwrap().check().unwrap();
    fs::write(&path, manifest.replace(EXPECTED, &"0".repeat(64))).unwrap();
    check_error(dir.path(), "media changed");
    fs::write(&path, manifest.replace("8000", "16000")).unwrap();
    check_error(dir.path(), "media changed");
    fs::write(&file, &bytes[..bytes.len() - 3]).unwrap();
    assert!(inspect_flac(&file).is_err());
}

#[test]
fn base_pixels_survive_a_manifest_change() {
    let dir = repo();
    let root = dir.path();
    let old = root.join("hidden color.png");
    let mut encoder = png::Encoder::new(fs::File::create(&old).unwrap(), 1, 1);
    encoder.set_color(png::ColorType::Rgba);
    encoder.set_depth(png::BitDepth::Eight);
    encoder
        .write_header()
        .unwrap()
        .write_image_data(&[12, 34, 56, 0])
        .unwrap();
    commit_fixture(root);
    fs::remove_file(old).unwrap();

    let file = root.join("hidden color.WebP");
    let replace = |red: u8| {
        WebPEncoder::new(fs::File::create(&file).unwrap())
            .encode(&[red, 34, 56, 0], 1, 1, ColorType::Rgba8)
            .unwrap();
        let hash = image::inspect(&file).unwrap().rgba_sha256;
        fs::write(root.join("media.toml"), format!(
            "{CREDIT}[source.images]\n'hidden color.WebP' = {{width=1,height=1,rgba_sha256='{hash}'}}\n"
        )).unwrap();
        let catalog = Catalog::discover(root).unwrap();
        // The declared digest is correct for both versions.
        catalog.check().unwrap();
        catalog.check_conversions("HEAD")
    };
    assert_eq!(replace(12).unwrap(), 1);
    let error = format!("{:#}", replace(13).unwrap_err());
    assert!(error.contains("hidden color.png"), "{error}");
    assert!(error.contains("pixel (0, 0) differs"), "{error}");
}

#[test]
fn standalone_art_needs_credit_but_no_master_or_pixel_digest() {
    let dir = repo();
    let root = dir.path();
    let photo = root.join("one off.webp");
    let manifest = root.join("media.toml");
    fs::write(&photo, common::LOSSY_RED).unwrap();
    check_error(root, "missing credit");
    fs::write(&manifest, format!("{CREDIT}artwork = ['one off.webp']\n")).unwrap();
    let catalog = Catalog::discover(root).unwrap();
    assert_eq!(catalog.check().unwrap().total().count, 1);
    fs::write(&manifest, format!("{CREDIT}files = ['one off.webp']\n")).unwrap();
    check_error(root, "use artwork");
    fs::write(
        &manifest,
        format!("{CREDIT}artwork = ['one off.webp', 'one off.webp']\n"),
    )
    .unwrap();
    check_error(root, "listed twice");
    let (decoded, _) = image::inspect_webp(&photo).unwrap();
    fs::write(
        &manifest,
        format!(
            "{CREDIT}[source.images]\n'one off.webp' = {{width=1,height=1,rgba_sha256='{}'}}\n",
            decoded.rgba_sha256
        ),
    )
    .unwrap();
    check_error(root, "lossy WebP");
    fs::write(&manifest, format!("{CREDIT}artwork = ['one off.webp']\n")).unwrap();
    fs::write(&photo, b"invalid WebP").unwrap();
    assert!(catalog.check().is_err());
}

#[test]
fn changing_the_manifest_cannot_downgrade_an_existing_capture() {
    let dir = repo();
    let root = dir.path();
    let shot = root.join("frame.webp");
    let manifest = root.join("media.toml");
    WebPEncoder::new(fs::File::create(&shot).unwrap())
        .encode(&[255, 0, 0], 1, 1, ColorType::Rgb8)
        .unwrap();
    let pin = image::inspect(&shot).unwrap().rgba_sha256;
    fs::write(
        &manifest,
        format!(
            "{CREDIT}[source.images]\n'frame.webp' = {{width=1,height=1,rgba_sha256='{pin}'}}\n"
        ),
    )
    .unwrap();
    commit_fixture(root);
    fs::write(&shot, common::LOSSY_RED).unwrap();
    fs::write(&manifest, format!("{CREDIT}artwork = ['frame.webp']\n")).unwrap();
    let catalog = Catalog::discover(root).unwrap();
    catalog.check().unwrap();
    let error = catalog.check_conversions("HEAD").unwrap_err().to_string();
    assert!(
        error.contains("frame.webp") && error.contains("cannot reclassify"),
        "{error}"
    );
}
