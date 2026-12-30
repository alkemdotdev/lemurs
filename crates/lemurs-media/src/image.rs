use anyhow::{Context, Result, bail, ensure};
use image_webp::WebPDecoder;
use serde::Deserialize;
use std::{fs::File, io::BufReader, path::Path, process::Command};
use tempfile::NamedTempFile;

use crate::digest;

/// Pixel identity includes the grid. Two shapes can have identical byte streams.
#[derive(Debug, Clone, Deserialize, PartialEq, Eq, PartialOrd, Ord)]
#[serde(deny_unknown_fields)]
pub struct Image {
    pub width: u32,
    pub height: u32,
    pub rgba_sha256: String,
    pub icc_sha256: Option<String>,
}

struct Pixels {
    width: u32,
    height: u32,
    rgba: Vec<u8>,
    icc: Option<String>,
}

impl Pixels {
    fn proof(&self) -> Image {
        Image {
            width: self.width,
            height: self.height,
            rgba_sha256: digest(&self.rgba),
            icc_sha256: self.icc.clone(),
        }
    }

    fn compare(&self, other: &Self) -> Result<()> {
        ensure!(
            (self.width, self.height) == (other.width, other.height),
            "dimensions differ: {}×{} vs {}×{} pixels",
            self.width,
            self.height,
            other.width,
            other.height
        );
        ensure!(self.icc == other.icc, "ICC profiles differ");
        let (a, _) = self.rgba.as_chunks::<4>();
        let (b, _) = other.rgba.as_chunks::<4>();
        let differences = a.iter().zip(b);
        if let Some((i, (a, b))) = differences.enumerate().find(|(_, (a, b))| a != b) {
            let w = self.width as usize;
            bail!("pixel ({}, {}) differs: RGBA {a:?} vs {b:?}", i % w, i / w);
        }
        Ok(())
    }
}

// Guard allocation before decoding a declared frame size, including on 32-bit hosts.
const MAX_RGBA: usize = 256 * 1024 * 1024;
fn check_grid(width: u32, height: u32) -> Result<()> {
    ensure!(
        u64::from(width) * u64::from(height) <= (MAX_RGBA / 4) as u64,
        "decoded image exceeds 256 MiB of RGBA"
    );
    Ok(())
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum WebpEncoding {
    Lossless,
    Lossy,
}

fn decode_webp(path: &Path) -> Result<(Pixels, WebpEncoding)> {
    let mut decoder = WebPDecoder::new(BufReader::new(File::open(path)?))?;
    decoder.set_memory_limit(MAX_RGBA);
    ensure!(
        !decoder.is_animated(),
        "use still frames and a timed trace for replays"
    );
    let encoding = if decoder.is_lossy() {
        WebpEncoding::Lossy
    } else {
        WebpEncoding::Lossless
    };
    let (width, height) = decoder.dimensions();
    check_grid(width, height)?;
    let icc = decoder.icc_profile()?.as_deref().map(digest);
    let mut data = vec![0; decoder.output_buffer_size().context("invalid WebP size")?];
    decoder.read_image(&mut data)?;
    let rgba = if decoder.has_alpha() {
        data
    } else {
        expand(&data, 3)
    };
    Ok((
        Pixels {
            width,
            height,
            rgba,
            icc,
        },
        encoding,
    ))
}

/// Fully decode standalone artwork, including lossy files. The digest describes
/// this decoded copy only. Evidence and conversion checks use the strict reader.
pub fn inspect_webp(path: &Path) -> Result<(Image, WebpEncoding)> {
    let (pixels, encoding) = decode_webp(path).with_context(|| path.display().to_string())?;
    Ok((pixels.proof(), encoding))
}

fn webp(path: &Path) -> Result<Pixels> {
    let (pixels, encoding) = decode_webp(path)?;
    ensure!(
        encoding == WebpEncoding::Lossless,
        "lossy WebP: exact pixels require a lossless source"
    );
    Ok(pixels)
}

fn expand(data: &[u8], channels: usize) -> Vec<u8> {
    let mut out = Vec::with_capacity(data.len() / channels * 4);
    for pixel in data.chunks_exact(channels) {
        out.extend_from_slice(&match *pixel {
            [v] => [v, v, v, 255],
            [v, a] => [v, v, v, a],
            [r, g, b] => [r, g, b, 255],
            _ => unreachable!("already RGBA"),
        });
    }
    out
}

// PNG is an import format. Never silently discard frames or reduce sample depth.
fn png(reader: impl std::io::BufRead + std::io::Seek) -> Result<Pixels> {
    let mut decoder = png::Decoder::new(reader);
    decoder.set_transformations(png::Transformations::EXPAND);
    let mut reader = decoder.read_info()?;
    let info = reader.info();
    check_grid(info.width, info.height)?;
    ensure!(
        info.animation_control.is_none(),
        "animated PNG needs an explicit frame mapping"
    );
    ensure!(
        info.bit_depth != png::BitDepth::Sixteen,
        "16-bit PNG cannot round-trip through 8-bit WebP"
    );
    ensure!(
        info.coding_independent_code_points.is_none()
            && (info.srgb.is_some()
                || info.icc_profile.is_some()
                || (info.gama_chunk.is_none() && info.chrm_chunk.is_none())),
        "use an explicit sRGB or ICC source to preserve the color space"
    );
    let icc = info.icc_profile.as_deref().map(digest);
    let mut data = vec![0; reader.output_buffer_size().context("invalid PNG size")?];
    let frame = reader.next_frame(&mut data)?;
    reader.finish()?;
    let channels = frame.color_type.samples();
    let rgba = if channels == 4 {
        data
    } else {
        expand(&data, channels)
    };
    Ok(Pixels {
        width: frame.width,
        height: frame.height,
        rgba,
        icc,
    })
}

fn load(path: &Path) -> Result<Pixels> {
    match crate::extension(path).as_str() {
        "png" => png(BufReader::new(File::open(path)?)),
        "webp" => webp(path),
        _ => bail!("expected a lossless WebP or PNG input: {}", path.display()),
    }
    .with_context(|| path.display().to_string())
}

/// Read unassociated RGBA, including the RGB values at zero alpha.
pub fn inspect(path: &Path) -> Result<Image> {
    Ok(load(path)?.proof())
}

/// Report the first mismatching pixel, using a top-left origin.
pub fn compare(a: &Path, b: &Path) -> Result<Image> {
    let original = load(a)?;
    original.compare(&load(b)?)?;
    Ok(original.proof())
}

/// Compare a PNG read from the base tree without trusting a replacement's manifest.
pub(crate) fn compare_png(png_bytes: &[u8], candidate: &Path) -> Result<()> {
    png(std::io::Cursor::new(png_bytes))?.compare(&webp(candidate)?)
}

/// Publish a new candidate only after decoding it and comparing every pixel.
pub fn optimize(input: &Path, output: &Path, fast: bool) -> Result<Image> {
    ensure!(
        crate::extension(output) == "webp",
        "output must end in .webp"
    );
    ensure!(
        !output.try_exists()?,
        "refusing to overwrite {}",
        output.display()
    );
    let original = load(input)?;
    let dir = output
        .parent()
        .filter(|p| !p.as_os_str().is_empty())
        .unwrap_or(Path::new("."));
    let tmp = NamedTempFile::new_in(dir)?;
    let result = Command::new("cwebp")
        .args([
            "-quiet",
            "-z",
            if fast { "6" } else { "9" },
            "-exact",
            "-metadata",
            "icc",
            "-o",
        ])
        .arg(tmp.path())
        .arg("--")
        .arg(input)
        .output()
        .context("install libwebp's cwebp to encode a candidate")?;
    ensure!(
        result.status.success(),
        "cwebp failed: {}",
        String::from_utf8_lossy(&result.stderr).trim()
    );
    original.compare(&webp(tmp.path())?)?;
    tmp.persist_noclobber(output)
        .with_context(|| format!("could not create {}", output.display()))?;
    Ok(original.proof())
}
