//! BizHawk BK2 input exchange for NesHawk and read-only quickerNES replay.
//!
//! See `BK2.md` in the crate for the supported headers and controls.
//! Column names in the log key determine button identity, even if the author
//! changed the order or the characters that mark pressed buttons.

use std::collections::{BTreeMap, HashSet};
use std::io::{Cursor, Read, Write};

use serde::Deserialize;
use zip::{ZipArchive, ZipWriter, write::SimpleFileOptions};

use crate::{Frame, MAX_BYTES, MAX_FRAMES, MAX_HEADER_BYTES, MAX_HEADERS, Movie, Region};

const HEADER: &str = "Header.txt";
const INPUT: &str = "Input Log.txt";
const SYNC: &str = "SyncSettings.json";
const COMMENTS: &str = "Comments.txt";
const SUBTITLES: &str = "Subtitles.txt";
const MAX_LOG: usize = 24 * MAX_FRAMES + 1024; // Two pads, delimiters and CRLF.
const MAX_METADATA: usize = MAX_HEADER_BYTES + 2 * MAX_HEADERS + 1024;
const SYNC_TYPE: &str =
    "BizHawk.Emulation.Cores.Nintendo.NES.NES+NESSyncSettings, BizHawk.Emulation.Cores";

#[derive(Clone, Copy, PartialEq, Eq)]
enum Core {
    NesHawk,
    QuickNes,
}

/// Read a BK2 ZIP in memory. Reject ambiguous archives and unsupported devices
/// before returning any frames. Playback on the target core is a separate check.
pub fn decode(bytes: &[u8]) -> Result<Movie, String> {
    read_archive(bytes, Core::NesHawk)
}

/// Decode a BizHawk 2.11 quickerNES power-on movie for NTSC replay.
/// Requires one pad on port 1, an unplugged port 2 and no console commands.
/// Keep the original archive. The BK2 writer only targets NesHawk.
pub fn decode_quicknes(bytes: &[u8]) -> Result<Movie, String> {
    read_archive(bytes, Core::QuickNes)
}

fn read_archive(bytes: &[u8], core: Core) -> Result<Movie, String> {
    if bytes.len() > MAX_BYTES.min(32 * 1024 * 1024) || !bytes.starts_with(b"PK\x03\x04") {
        return Err("BK2: expected a ZIP of at most 32 MiB".into());
    }
    let mut zip = ZipArchive::new(Cursor::new(bytes)).map_err(zip_error)?;
    if zip.len() > 7 {
        return Err("BK2: too many archive members".into());
    }
    zip.validate_header_consistency().map_err(zip_error)?;
    for name in zip.file_names() {
        match name.map_err(zip_error)?.as_ref() {
            HEADER | INPUT | SYNC | COMMENTS | SUBTITLES | "BizState 1.0" | "BizVersion.txt" => {}
            _ => return Err("BK2: unsupported archive member (expected a power-on movie)".into()),
        }
    }

    let mut movie = Movie {
        region: Region::Ntsc,
        ports: [true, false],
        headers: Vec::new(),
        frames: Vec::new(),
    };
    let header = read_text(&mut zip, HEADER, MAX_METADATA)?;
    read_header(&header, &mut movie, core)?;
    read_log(&read_text(&mut zip, INPUT, MAX_LOG)?, &mut movie)?;
    if core == Core::QuickNes {
        let sync = read_text(&mut zip, SYNC, MAX_METADATA)?;
        let sync = sync.trim();
        check_quicknes(sync, &movie)?;
        movie.headers.push(("bk2.sync".into(), sync.into()));
    } else if zip.index_for_name(SYNC).is_some() {
        let sync = read_text(&mut zip, SYNC, MAX_METADATA)?;
        let sync = sync.trim();
        if !sync.is_empty() {
            check_sync(sync, &movie)?;
            if sync != default_sync(&movie) {
                movie.headers.push(("bk2.sync".into(), sync.into()));
            }
        }
    }
    for (name, key) in [(COMMENTS, "bk2.comment"), (SUBTITLES, "bk2.subtitle")] {
        if zip.index_for_name(name).is_some() {
            let text = read_text(&mut zip, name, MAX_METADATA)?;
            for line in text.lines().filter(|line| !line.trim().is_empty()) {
                if movie.headers.len() >= MAX_HEADERS {
                    return Err("BK2: too many metadata lines".into());
                }
                movie.headers.push((key.into(), line.into()));
            }
        }
    }
    movie.validate()?;
    check_counts(&movie)?;
    Ok(movie)
}

fn zip_error(error: impl std::fmt::Display) -> String {
    format!("BK2 ZIP: {error}")
}

fn read_text(
    zip: &mut ZipArchive<Cursor<&[u8]>>,
    name: &str,
    limit: usize,
) -> Result<String, String> {
    let file = zip.by_name(name).map_err(|e| format!("BK2 {name}: {e}"))?;
    let size = file.size();
    if size > limit as u64 {
        return Err(format!("BK2 {name}: exceeds {limit} bytes"));
    }
    // Bound actual inflation independently of the length in the directory.
    let mut text = String::new();
    file.take(size + 1)
        .read_to_string(&mut text)
        .map_err(|e| format!("BK2 {name}: {e}"))?;
    if text.len() as u64 != size {
        return Err(format!("BK2 {name}: incorrect uncompressed size"));
    }
    if text.starts_with('\u{feff}') {
        text.remove(0);
    }
    Ok(text)
}

// BizHawk displays a TimeSpan computed from both fields when available.
// A lone ClockRate is normal in a movie saved before its last frame.
fn check_counts(movie: &Movie) -> Result<(), String> {
    let mut cycles = None;
    let mut rate = None;
    for (key, value) in &movie.headers {
        match key.as_str() {
            "rerecordCount" => {
                value
                    .parse::<u64>()
                    .map_err(|_| "BK2: invalid rerecordCount")?;
            }
            "bk2.header.CycleCount" => {
                cycles = Some(
                    value
                        .parse::<u64>()
                        .map_err(|_| "BK2: invalid CycleCount")?,
                );
            }
            "bk2.header.ClockRate" => {
                let hz = value.parse::<f64>().map_err(|_| "BK2: invalid ClockRate")?;
                if !hz.is_finite() || hz <= 0.0 {
                    return Err("BK2: expected a finite positive ClockRate".into());
                }
                rate = Some(hz);
            }
            _ => {}
        }
    }
    // System.TimeSpan stores signed 100ns ticks.
    if let (Some(cycles), Some(rate)) = (cycles, rate)
        && cycles as f64 / rate >= i64::MAX as f64 / 10_000_000.0
    {
        return Err("BK2: CycleCount / ClockRate exceeds the duration range".into());
    }
    Ok(())
}

fn read_header(text: &str, movie: &mut Movie, core: Core) -> Result<(), String> {
    let mut keys = HashSet::new();
    for (index, line) in text.lines().enumerate() {
        if line.trim().is_empty() {
            continue;
        }
        let (name, value) = line
            .split_once(' ')
            .ok_or_else(|| format!("BK2 header line {}: missing value", index + 1))?;
        if name.is_empty() || !keys.insert(name) || keys.len() > MAX_HEADERS + 4 {
            return Err(format!(
                "BK2 header line {}: empty, duplicate or excess key",
                index + 1
            ));
        }
        let key = match name {
            "Platform" if value == "NES" => continue,
            "Platform" => return Err("BK2: expected Platform NES".into()),
            "Core" if core == Core::QuickNes => "bk2.header.Core".into(),
            "Core" if value == "NesHawk" => continue,
            "Core" => return Err("BK2: only the NesHawk core is supported".into()),
            "PAL" => {
                movie.region = match value {
                    "0" => Region::Ntsc,
                    "1" => Region::Pal,
                    _ => return Err("BK2: expected PAL 0 or PAL 1".into()),
                };
                continue;
            }
            "StartsFromSavestate" | "StartsFromSaveRam" if value.eq_ignore_ascii_case("false") => {
                continue;
            }
            "StartsFromSavestate"
            | "StartsFromSaveRam"
            | "SavestateBinaryBase64Blob"
            | "SyncSettings" => {
                return Err(format!("BK2: unsupported {name} header"));
            }
            "MovieVersion" if value == "BizHawk v2.0.0" => continue,
            "Author" => "author".into(),
            "GameName" => "romFilename".into(),
            "rerecordCount" => "rerecordCount".into(),
            _ => format!("bk2.header.{name}"),
        };
        movie.headers.push((key, value.into()));
    }
    if !keys.contains("Platform") {
        return Err("BK2: missing Platform NES".into());
    }
    Ok(())
}

// The slots are in BizHawk display order. Masks use NES serial order.
const COMMANDS: [(&str, u8, char); 2] = [("Power", 2, 'P'), ("Reset", 1, 'r')];
const PAD: [(&str, u8, char); 8] = [
    ("Up", 16, 'U'),
    ("Down", 32, 'D'),
    ("Left", 64, 'L'),
    ("Right", 128, 'R'),
    ("Start", 8, 'S'),
    ("Select", 4, 's'),
    ("B", 2, 'B'),
    ("A", 1, 'A'),
];

fn read_group(key: &str, prefix: &str, controls: &[(&str, u8, char)]) -> Result<Vec<u8>, String> {
    let mut masks = Vec::new();
    for column in key.split('|') {
        let Some((_, mask, _)) = controls
            .iter()
            .find(|(name, _, _)| column.strip_prefix(prefix) == Some(*name))
        else {
            return Err(format!("BK2 LogKey: unsupported column {column:?}"));
        };
        if masks.contains(mask) {
            return Err(format!("BK2 LogKey: duplicate column {column:?}"));
        }
        masks.push(*mask);
    }
    if masks.len() != controls.len() {
        return Err(format!(
            "BK2 LogKey: expected {} columns for {prefix:?}",
            controls.len()
        ));
    }
    Ok(masks)
}

fn read_log(text: &str, movie: &mut Movie) -> Result<(), String> {
    let mut lines = text.lines();
    if lines.next() != Some("[Input]") {
        return Err("BK2: missing [Input]".into());
    }
    let key = lines
        .next()
        .filter(|line| line.len() <= 1024)
        .and_then(|line| line.strip_prefix("LogKey:#"))
        .and_then(|key| key.strip_suffix('|'))
        .ok_or("BK2: malformed LogKey")?;
    let mut groups = key.split("|#");
    let commands = read_group(groups.next().unwrap(), "", &COMMANDS)?;
    let p1 = read_group(groups.next().ok_or("BK2: missing P1")?, "P1 ", &PAD)?;
    let p2 = groups
        .next()
        .map(|key| read_group(key, "P2 ", &PAD))
        .transpose()?;
    if groups.next().is_some() {
        return Err("BK2: unsupported extra controller".into());
    }
    movie.ports[1] = p2.is_some();
    for line in lines.by_ref() {
        if line == "[/Input]" {
            return if lines.all(str::is_empty) {
                Ok(())
            } else {
                Err("BK2: trailing input data".into())
            };
        }
        let index = movie.frames.len();
        if index == MAX_FRAMES {
            return Err(format!("BK2: exceeds {MAX_FRAMES} frames"));
        }
        let mut fields = line.split('|');
        let invalid = || format!("BK2 frame {index}: row does not match LogKey");
        if fields.next() != Some("") {
            return Err(invalid());
        }
        let mut decode_field = |masks: &[u8]| {
            let field = fields.next().ok_or_else(invalid)?;
            if field.len() != masks.len() || !field.bytes().all(|b| (b' '..=b'~').contains(&b)) {
                return Err(invalid());
            }
            Ok(field.bytes().zip(masks).fold(
                0,
                |bits, (b, mask)| if b == b'.' { bits } else { bits | mask },
            ))
        };
        let frame = Frame {
            commands: decode_field(&commands)?,
            pads: [
                decode_field(&p1)?,
                p2.as_deref().map(decode_field).transpose()?.unwrap_or(0),
            ],
        };
        if fields.next() != Some("") || fields.next().is_some() {
            return Err(invalid());
        }
        movie.frames.push(frame);
    }
    Err("BK2: missing [/Input]".into())
}

// Deserialize only the settings for this core. In particular a foreign type
// name or a second Controls object must not override the checked ports.
#[derive(Deserialize)]
#[serde(deny_unknown_fields, bound(deserialize = "T: Deserialize<'de>"))]
struct Sync<T> {
    #[serde(deserialize_with = "object")]
    o: T,
}

#[derive(Deserialize)]
#[serde(rename_all = "PascalCase", deny_unknown_fields)]
struct Settings {
    #[serde(rename = "$type")]
    core: String,
    #[serde(default)]
    region_override: u8,
    #[serde(deserialize_with = "object")]
    controls: Controls,
    #[serde(default)]
    board_properties: BTreeMap<String, String>,
    #[serde(rename = "VSDipswitches", default)]
    switches: BTreeMap<String, bool>,
    #[serde(rename = "InitialWRamStatePattern")]
    _ram: Option<Vec<u8>>,
}

#[derive(Deserialize)]
#[serde(rename_all = "PascalCase", deny_unknown_fields)]
struct Controls {
    #[serde(default)]
    famicom: bool,
    nes_left_port: String,
    nes_right_port: String,
    #[serde(default = "default_expansion")]
    famicom_exp_port: String,
}

fn default_expansion() -> String {
    "UnpluggedFam".into()
}

// Serde normally accepts positional arrays for named structs. Require a JSON
// object without converting through Value, which would erase duplicate keys.
fn object<'de, D, T>(de: D) -> Result<T, D::Error>
where
    D: serde::Deserializer<'de>,
    T: Deserialize<'de>,
{
    struct Object<T>(std::marker::PhantomData<T>);

    impl<'de, T: Deserialize<'de>> serde::de::Visitor<'de> for Object<T> {
        type Value = T;

        fn expecting(&self, f: &mut std::fmt::Formatter) -> std::fmt::Result {
            f.write_str("a JSON object")
        }

        fn visit_map<A: serde::de::MapAccess<'de>>(self, map: A) -> Result<T, A::Error> {
            T::deserialize(serde::de::value::MapAccessDeserializer::new(map))
        }
    }
    de.deserialize_map(Object(std::marker::PhantomData))
}

fn right_port(movie: &Movie) -> &'static str {
    if movie.ports[1] {
        "ControllerNES"
    } else {
        "UnpluggedNES"
    }
}

fn region_id(region: Region) -> u8 {
    match region {
        Region::Ntsc => 1,
        Region::Pal => 2,
    }
}

fn parse_sync<'a, T: Deserialize<'a>>(text: &'a str) -> Result<T, String> {
    let mut de = serde_json::Deserializer::from_str(text);
    let invalid = |e| format!("BK2 {SYNC}: {e}");
    let sync: Sync<T> = object(&mut de).map_err(invalid)?;
    de.end().map_err(invalid)?;
    Ok(sync.o)
}

fn check_quicknes(text: &str, movie: &Movie) -> Result<(), String> {
    #[derive(Deserialize)]
    #[serde(rename_all = "PascalCase", deny_unknown_fields)]
    struct QuickSettings {
        #[serde(rename = "$type")]
        core: String,
        port1: u8,
        port2: u8,
    }

    const QUICK_TYPE: &str = "BizHawk.Emulation.Cores.Consoles.Nintendo.QuickNES.QuickNES+QuickNESSyncSettings, BizHawk.Emulation.Cores";
    let settings: QuickSettings = parse_sync(text)?;
    if settings.core != QUICK_TYPE
        || (settings.port1, settings.port2) != (1, 0)
        || movie.ports != [true, false]
    {
        return Err("BK2: expected quickerNES with a single P1 pad".into());
    }
    for (name, expected) in [
        ("bk2.header.Core", "quickerNES"),
        ("bk2.header.emuVersion", "Version 2.11"),
    ] {
        if !movie
            .headers
            .iter()
            .any(|(key, value)| key == name && value == expected)
        {
            return Err(format!("BK2: expected {name} {expected}"));
        }
    }
    if movie.region != Region::Ntsc {
        return Err("BK2: expected an NTSC quickerNES recording".into());
    }
    if let Some(index) = movie.frames.iter().position(|frame| frame.commands != 0) {
        return Err(format!(
            "BK2 frame {index}: unexpected reset or power command"
        ));
    }
    Ok(())
}

fn check_sync(text: &str, movie: &Movie) -> Result<(), String> {
    let settings: Settings = parse_sync(text)?;
    let controls = settings.controls;
    if settings.core != SYNC_TYPE
        || settings
            .board_properties
            .keys()
            .any(|key| key.starts_with('$'))
        || settings.switches.keys().any(|key| key.starts_with('$'))
        || controls.famicom
        || controls.famicom_exp_port != "UnpluggedFam"
        || controls.nes_left_port != "ControllerNES"
        || controls.nes_right_port != right_port(movie)
    {
        return Err("BK2: expected NesHawk sync settings matching the recorded pads".into());
    }
    if settings.region_override != 0 && settings.region_override != region_id(movie.region) {
        return Err("BK2: region override conflicts with PAL header".into());
    }
    Ok(())
}

fn default_sync(movie: &Movie) -> String {
    serde_json::json!({"o": {
        "$type": SYNC_TYPE,
        "RegionOverride": region_id(movie.region),
        "Controls": {
            "Famicom": false, "FamicomExpPort": "UnpluggedFam",
            "NesLeftPort": "ControllerNES", "NesRightPort": right_port(movie)
        }
    }})
    .to_string()
}

/// Write a deterministic, deflated BK2. The first port must have a gamepad.
/// Repeated authors share BizHawk's single Author field.
pub fn encode(movie: &Movie) -> Result<Vec<u8>, String> {
    movie.validate()?;
    check_counts(movie)?;
    if !movie.ports[0] {
        return Err("BK2: expected a standard gamepad on port 0 (P1)".into());
    }
    let mut header = String::from("Platform NES\nCore NesHawk\n");
    if movie.region == Region::Pal {
        header.push_str("PAL 1\n");
    }
    let mut names = HashSet::new();
    let mut sync = None;
    let mut comments = String::new();
    let mut subtitles = String::new();
    let authors = movie
        .headers
        .iter()
        .filter(|(key, _)| key == "author")
        .map(|(_, value)| value.as_str())
        .collect::<Vec<_>>()
        .join(", ");
    for (key, value) in &movie.headers {
        let name = match key.as_str() {
            "author" => {
                if names.insert("Author") {
                    header.push_str(&format!("Author {authors}\n"));
                }
                continue;
            }
            "romFilename" => "GameName",
            "rerecordCount" => "rerecordCount",
            "bk2.sync" => {
                if sync.replace(value.as_str()).is_some() {
                    return Err("BK2: duplicate sync settings".into());
                }
                check_sync(value, movie)?;
                continue;
            }
            "bk2.comment" | "bk2.subtitle" => {
                let dest = if key == "bk2.comment" {
                    &mut comments
                } else {
                    &mut subtitles
                };
                dest.push_str(value);
                dest.push('\n');
                continue;
            }
            _ => {
                let Some(name) = key.strip_prefix("bk2.header.") else {
                    continue;
                };
                if matches!(
                    name,
                    "Platform"
                        | "PAL"
                        | "Core"
                        | "StartsFromSavestate"
                        | "StartsFromSaveRam"
                        | "SavestateBinaryBase64Blob"
                        | "SyncSettings"
                        | "Author"
                        | "GameName"
                        | "rerecordCount"
                ) {
                    return Err(format!("BK2: cannot override {name}"));
                }
                name
            }
        };
        if name.is_empty() || name.contains(char::is_whitespace) || !names.insert(name) {
            return Err(format!("BK2: invalid or duplicate header {name:?}"));
        }
        header.push_str(&format!("{name} {value}\n"));
    }
    if !names.contains("MovieVersion") {
        header.push_str("MovieVersion BizHawk v2.0.0\n");
    }
    let default = default_sync(movie);
    let mut zip = ZipWriter::new(Cursor::new(Vec::new()));
    for (name, text) in [
        (HEADER, header.as_str()),
        (COMMENTS, &comments),
        (SUBTITLES, &subtitles),
        (SYNC, sync.unwrap_or(&default)),
        (INPUT, &write_log(movie)),
    ] {
        zip.start_file(
            name,
            SimpleFileOptions::default().compression_method(zip::CompressionMethod::Deflated),
        )
        .map_err(zip_error)?;
        zip.write_all(text.as_bytes()).map_err(zip_error)?;
    }
    Ok(zip.finish().map_err(zip_error)?.into_inner())
}

fn write_log(movie: &Movie) -> String {
    let mut log = String::from("[Input]\nLogKey:");
    let groups = [
        ("", COMMANDS.as_slice()),
        ("P1 ", PAD.as_slice()),
        ("P2 ", PAD.as_slice()),
    ];
    let groups = &groups[..if movie.ports[1] { 3 } else { 2 }];
    for (prefix, controls) in groups {
        log.push('#');
        for (name, _, _) in *controls {
            log.push_str(prefix);
            log.push_str(name);
            log.push('|');
        }
    }
    log.push('\n');
    for frame in &movie.frames {
        for ((_, controls), bits) in
            groups
                .iter()
                .zip([frame.commands, frame.pads[0], frame.pads[1]])
        {
            log.push('|');
            for (_, mask, symbol) in *controls {
                log.push(if bits & mask == 0 { '.' } else { *symbol });
            }
        }
        log.push_str("|\n");
    }
    log.push_str("[/Input]\n");
    log
}
