use image_webp::{ColorType, WebPEncoder};
use lemurs_media::image::{compare, inspect, optimize};
use std::{fs, fs::File, path::Path, process::Command};
use tempfile::tempdir;

fn png(path: &Path, width: u32, height: u32, depth: png::BitDepth, data: &[u8]) {
    let mut encoder = png::Encoder::new(File::create(path).unwrap(), width, height);
    encoder.set_color(png::ColorType::Rgba);
    encoder.set_depth(depth);
    encoder
        .write_header()
        .unwrap()
        .write_image_data(data)
        .unwrap();
}

fn webp(path: &Path, width: u32, height: u32, rgba: &[u8]) {
    WebPEncoder::new(File::create(path).unwrap())
        .encode(rgba, width, height, ColorType::Rgba8)
        .unwrap();
}

#[test]
fn inspect_and_compare_preserve_transparent_rgb() {
    let dir = tempdir().unwrap();
    let original = dir.path().join("original.png");
    let same = dir.path().join("same.webp");
    let changed = dir.path().join("changed.png");
    let pixels = [12, 34, 56, 0, 7, 8, 9, 255];
    png(&original, 2, 1, png::BitDepth::Eight, &pixels);
    webp(&same, 2, 1, &pixels);
    png(
        &changed,
        2,
        1,
        png::BitDepth::Eight,
        &[13, 34, 56, 0, 7, 8, 9, 255],
    );

    let proof = inspect(&original).unwrap();
    assert_eq!((proof.width, proof.height), (2, 1));
    assert_eq!(proof, inspect(&same).unwrap());
    assert_eq!(proof, compare(&original, &same).unwrap());
    assert_ne!(proof.rgba_sha256, inspect(&changed).unwrap().rgba_sha256);
    assert!(
        format!("{:#}", compare(&original, &changed).unwrap_err()).contains("pixel (0, 0) differs")
    );
}

#[test]
fn compare_rejects_same_bytes_in_a_different_grid() {
    let dir = tempdir().unwrap();
    let row = dir.path().join("row.png");
    let column = dir.path().join("column.png");
    let pixels = [1, 2, 3, 4, 5, 6, 7, 8];
    png(&row, 2, 1, png::BitDepth::Eight, &pixels);
    png(&column, 1, 2, png::BitDepth::Eight, &pixels);
    assert_eq!(
        inspect(&row).unwrap().rgba_sha256,
        inspect(&column).unwrap().rgba_sha256
    );
    assert!(format!("{:#}", compare(&row, &column).unwrap_err()).contains("dimensions differ"));
}

#[test]
fn rejects_corrupt_lossy_and_sixteen_bit_inputs() {
    let dir = tempdir().unwrap();
    let corrupt = dir.path().join("corrupt.png");
    fs::write(&corrupt, b"not a png").unwrap();
    assert!(inspect(&corrupt).is_err());
    let lossy = dir.path().join("lossy.webp");
    // A 1 x 1 red VP8 image encoded by cwebp at quality 75.
    fs::write(
        &lossy,
        [
            0x52, 0x49, 0x46, 0x46, 0x3c, 0, 0, 0, 0x57, 0x45, 0x42, 0x50, 0x56, 0x50, 0x38, 0x20,
            0x30, 0, 0, 0, 0xd0, 1, 0, 0x9d, 1, 0x2a, 1, 0, 1, 0, 2, 0, 0x34, 0x25, 0xa0, 2, 0x74,
            0xba, 1, 0xf8, 0, 3, 0xb0, 0, 0xfe, 0xf0, 0xc4, 0x0b, 0xff, 0x20, 0xb9, 0x61, 0x75,
            0xc8, 0xd7, 0xff, 0x20, 0x3f, 0xe4, 7, 0xfc, 0x80, 0xff, 0xf8, 0xf2, 0, 0, 0,
        ],
    )
    .unwrap();
    assert!(format!("{:#}", inspect(&lossy).unwrap_err()).contains("lossy WebP"));
    let sixteen = dir.path().join("sixteen.png");
    png(
        &sixteen,
        1,
        1,
        png::BitDepth::Sixteen,
        &[0, 1, 0, 2, 0, 3, 0, 4],
    );
    assert!(format!("{:#}", inspect(&sixteen).unwrap_err()).contains("16-bit PNG"));
}

#[test]
fn optimize_preserves_pixels_and_refuses_to_overwrite() {
    let dir = tempdir().unwrap();
    let input = dir.path().join("input.png");
    let output = dir.path().join("output.webp");
    png(
        &input,
        2,
        1,
        png::BitDepth::Eight,
        &[12, 34, 56, 0, 7, 8, 9, 255],
    );
    fs::write(&output, b"existing").unwrap();
    assert!(
        format!("{:#}", optimize(&input, &output, true).unwrap_err())
            .contains("refusing to overwrite")
    );
    assert_eq!(fs::read(&output).unwrap(), b"existing");
    fs::remove_file(&output).unwrap();
    match Command::new("cwebp").arg("-version").output() {
        Err(error) if error.kind() == std::io::ErrorKind::NotFound => return,
        result => assert!(
            result.unwrap().status.success(),
            "cwebp is present but failed to run"
        ),
    }
    let proof = optimize(&input, &output, true).unwrap();
    assert_eq!(proof, inspect(&input).unwrap());
    assert_eq!(proof, compare(&input, &output).unwrap());
}
