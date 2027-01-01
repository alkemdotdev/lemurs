//! These ZIPs contain synthetic button presses, with no cartridge or save data.

use std::io::{Cursor, Read, Write};

use lemurs_nes_movie::{Frame, Movie, Region, bk2, decode_quicknes};
use zip::{ZipArchive, ZipWriter, write::SimpleFileOptions};

const HEADER: &str = "Platform NES\nCore NesHawk\n";
const KEY: &str =
    "LogKey:#Power|Reset|#P1 Up|P1 Down|P1 Left|P1 Right|P1 Start|P1 Select|P1 B|P1 A|";
const ROW: &str = "|.r|...R...A|";

fn fixture(header: &str, log: &str, extra: &[(&str, &str)]) -> Vec<u8> {
    let mut zip = ZipWriter::new(Cursor::new(Vec::new()));
    for (name, value) in [("Header.txt", header), ("Input Log.txt", log)]
        .into_iter()
        .chain(extra.iter().copied())
    {
        zip.start_file(
            name,
            SimpleFileOptions::default().compression_method(zip::CompressionMethod::Stored),
        )
        .unwrap();
        zip.write_all(value.as_bytes()).unwrap();
    }
    zip.finish().unwrap().into_inner()
}

fn log() -> String {
    format!("[Input]\n{KEY}\n{ROW}\n[/Input]\n")
}

fn member(bytes: &[u8], name: &str) -> String {
    let mut text = String::new();
    ZipArchive::new(Cursor::new(bytes))
        .unwrap()
        .by_name(name)
        .unwrap()
        .read_to_string(&mut text)
        .unwrap();
    text
}

const QUICK_HEADER: &str = "Platform NES\nCore quickerNES\nemuVersion Version 2.11\nSHA1 AABB\n";
const QUICK_SYNC: &str = r#"{"o":{"$type":"BizHawk.Emulation.Cores.Consoles.Nintendo.QuickNES.QuickNES+QuickNESSyncSettings, BizHawk.Emulation.Cores","Port1":1,"Port2":0}}"#;

fn quick_log() -> String {
    log()
        .replace("Power|Reset", "Reset|Power")
        .replace(ROW, "|..|...R...A|")
}

#[test]
fn quicknes_is_an_explicit_read_only_profile() {
    let bytes = fixture(
        QUICK_HEADER,
        &quick_log(),
        &[("SyncSettings.json", QUICK_SYNC)],
    );
    assert!(bk2::decode(&bytes).is_err());
    let movie = decode_quicknes(&bytes).unwrap();
    assert_eq!(movie.region, Region::Ntsc);
    assert_eq!(movie.ports, [true, false]);
    assert_eq!(
        movie.frames,
        [Frame {
            commands: 0,
            pads: [129, 0]
        }]
    );
    assert!(
        movie
            .headers
            .contains(&("bk2.header.SHA1".into(), "AABB".into()))
    );
    assert!(
        movie
            .headers
            .contains(&("bk2.header.Core".into(), "quickerNES".into()))
    );
    assert!(
        movie
            .headers
            .contains(&("bk2.sync".into(), QUICK_SYNC.into()))
    );
    assert!(bk2::encode(&movie).is_err());
}

#[test]
fn quicknes_requires_an_uninterrupted_ntsc_power_on_run() {
    let sync = [("SyncSettings.json", QUICK_SYNC)];
    for header in [
        QUICK_HEADER.replace("Core quickerNES\n", ""),
        QUICK_HEADER.replace("quickerNES", "NesHawk"),
        QUICK_HEADER.replace("2.11", "2.10"),
        format!("{QUICK_HEADER}PAL 1\n"),
        format!("{QUICK_HEADER}StartsFromSavestate True\n"),
    ] {
        assert!(
            decode_quicknes(&fixture(&header, &quick_log(), &sync)).is_err(),
            "{header}"
        );
    }
    for command in ["r.", ".P"] {
        let log = quick_log().replace("|..|", &format!("|{command}|"));
        let error = decode_quicknes(&fixture(QUICK_HEADER, &log, &sync)).unwrap_err();
        assert!(error.contains("frame 0"), "{error}");
    }
    let two_pads = quick_log()
        .replace(
            "P1 A|",
            "P1 A|#P2 Up|P2 Down|P2 Left|P2 Right|P2 Start|P2 Select|P2 B|P2 A|",
        )
        .replace("...R...A|", "...R...A|........|");
    assert!(decode_quicknes(&fixture(QUICK_HEADER, &two_pads, &sync)).is_err());
}

#[test]
fn quicknes_requires_matching_typed_sync_settings() {
    assert!(decode_quicknes(&fixture(QUICK_HEADER, &quick_log(), &[])).is_err());
    for text in [
        String::new(),
        QUICK_SYNC.replace("QuickNESSyncSettings", "NESSyncSettings"),
        QUICK_SYNC.replace("\"Port1\":1", "\"Port1\":0"),
        QUICK_SYNC.replace("\"Port2\":0", "\"Port2\":1"),
        QUICK_SYNC.replace("\"Port2\":0", "\"Port2\":1,\"Port2\":0"),
        QUICK_SYNC.replace("\"Port2\":0", "\"Port2\":0,\"RegionOverride\":2"),
        format!("{QUICK_SYNC} null"),
        format!("[{}]", &QUICK_SYNC[5..QUICK_SYNC.len() - 1]),
    ] {
        let bytes = fixture(QUICK_HEADER, &quick_log(), &[("SyncSettings.json", &text)]);
        assert!(decode_quicknes(&bytes).is_err(), "{text}");
    }
}

#[test]
fn reordered_fields_use_the_log_key_and_non_dots_mark_presses() {
    let reordered = concat!(
        "\u{feff}[Input]\r\n",
        "LogKey:#Reset|Power|#P1 A|P1 Select|P1 Start|P1 Up|P1 Left|P1 Right|P1 Down|P1 B|\r\n",
        // A space is pressed in BK2. FM2 treats it as released.
        "|x.|1.... ..|\r\n[/Input]\r\n",
    );
    let bytes = fixture("\u{feff}Platform NES\r\nAuthor Zoë\r\n", reordered, &[]);
    let movie = bk2::decode(&bytes).unwrap();
    assert_eq!(
        movie.frames,
        [Frame {
            commands: 1,
            pads: [129, 0]
        }]
    );
    assert_eq!(movie.headers, [("author".into(), "Zoë".into())]);
    assert_eq!(
        member(&bk2::encode(&movie).unwrap(), "Input Log.txt"),
        log()
    );
}

#[test]
fn round_trip_every_pad_mask_and_command_with_two_ports() {
    let movie = Movie {
        region: Region::Pal,
        ports: [true, true],
        headers: [
            ("author", "Nova"),
            ("romFilename", "Example"),
            ("bk2.header.SHA1", "AABB"),
            ("bk2.comment", "Synthetic"),
            ("bk2.subtitle", "subtitle 1 0 0 1 FFFFFFFF Begin"),
        ]
        .map(|(key, value)| (key.to_string(), value.to_string()))
        .into(),
        frames: (0..=3)
            .flat_map(|commands| {
                (0..=255).map(move |pad| Frame {
                    commands,
                    pads: [pad, !pad],
                })
            })
            .collect(),
    };
    let encoded = bk2::encode(&movie).unwrap();
    assert_eq!(bk2::decode(&encoded).unwrap(), movie);
    assert_eq!(bk2::encode(&movie).unwrap(), encoded);
    let log = member(&encoded, "Input Log.txt");
    assert!(log.contains("|Pr|UDLRSsBA|........|\n"));
    assert!(member(&encoded, "Header.txt").contains("PAL 1\n"));
    let sync: serde_json::Value =
        serde_json::from_str(&member(&encoded, "SyncSettings.json")).unwrap();
    assert_eq!(sync["o"]["Controls"]["NesRightPort"], "ControllerNES");
    assert_eq!(sync["o"]["RegionOverride"], 2);
}

#[test]
fn unsupported_or_ambiguous_input_never_disappears() {
    for bad in [
        log().replace("Reset", "FDS Eject"),
        log().replace("P1 Select", "P1 Start"),
        log().replace("P1 Up", "P1 Zapper X"),
        log().replace("P1 A|\n", "P1 A|#P3 A|\n"),
        log().replace(ROW, "|.r|...R...A|.......A|"),
        log().replace(ROW, "|.r|...R...|"),
        log().replace("[/Input]", ""),
        log() + "|..|........|\n",
    ] {
        assert!(bk2::decode(&fixture(HEADER, &bad, &[])).is_err(), "{bad}");
    }
    let bad = log().replace(ROW, &format!("{ROW}\n|.r|BAD|"));
    assert!(
        bk2::decode(&fixture(HEADER, &bad, &[]))
            .unwrap_err()
            .contains("frame 1")
    );
}

#[test]
fn rejects_saved_starts_other_systems_and_conflicting_settings() {
    for header in [
        "Platform SNES",
        "Core NesHawk",
        "Platform NES\nCore QuickNES",
        "Platform NES\nrerecordCount -1",
        "Platform NES\nPAL 1\nPAL 0",
        "Platform NES\nStartsFromSaveRam True",
        "Platform NES\nStartsFromSavestate True",
    ] {
        assert!(bk2::decode(&fixture(header, &log(), &[])).is_err());
    }
    let mut movie = bk2::decode(&fixture(HEADER, &log(), &[])).unwrap();
    let sync = member(&bk2::encode(&movie).unwrap(), "SyncSettings.json");
    for bad in [
        sync.replace("UnpluggedNES", "ControllerNES"),
        sync.replace("ControllerNES", "Zapper"),
        sync.replace("\"RegionOverride\":1", "\"RegionOverride\":2"),
        sync.replace("\"Famicom\":false", "\"Famicom\":true"),
    ] {
        assert!(bk2::decode(&fixture(HEADER, &log(), &[("SyncSettings.json", &bad)])).is_err());
    }
    movie
        .headers
        .push(("bk2.header.StartsFromSaveRam".into(), "True".into()));
    assert!(bk2::encode(&movie).is_err());
    movie.headers.clear();
    movie.ports = [false, true];
    movie.frames[0].pads = [0, 1];
    assert!(bk2::encode(&movie).is_err());
}

#[test]
fn rejects_duplicate_members_state_data_damaged_or_oversized_zips() {
    let mut duplicate = fixture(HEADER, &log(), &[("Spare!.txt", HEADER)]);
    for index in 0..duplicate.len() - 10 {
        if &duplicate[index..index + 10] == b"Spare!.txt" {
            duplicate[index..index + 10].copy_from_slice(b"Header.txt");
        }
    }
    assert!(bk2::decode(&duplicate).unwrap_err().contains("duplicate"));
    assert!(bk2::decode(&fixture(HEADER, &log(), &[("Core.bin", "")])).is_err());
    assert!(bk2::decode(&fixture(HEADER, &log(), &[])[..50]).is_err());
    let long = "a".repeat(2 * 1024 * 1024);
    assert!(
        bk2::decode(&fixture(HEADER, &log(), &[("Comments.txt", &long)]))
            .unwrap_err()
            .contains("exceeds")
    );
}

#[test]
fn duration_headers_must_fit_bizhawk_on_read_and_write() {
    for (count, rate) in [
        ("-1", "1.2"),
        ("1", "0"),
        ("1", "NaN"),
        ("1", "inf"),
        ("1", "-1"),
        ("999999999999999999999999", "1"),
        ("1", "1e-300"),
    ] {
        let header = format!("{HEADER}CycleCount {count}\nClockRate {rate}\n");
        assert!(bk2::decode(&fixture(&header, &log(), &[])).is_err());
        let mut movie = bk2::decode(&fixture(HEADER, &log(), &[])).unwrap();
        movie
            .headers
            .push(("bk2.header.CycleCount".into(), count.into()));
        movie
            .headers
            .push(("bk2.header.ClockRate".into(), rate.into()));
        assert!(bk2::encode(&movie).is_err());
    }
    for extra in [
        "ClockRate 1789772.7",
        "ClockRate 1789772.7\nCycleCount 29800",
    ] {
        let movie = bk2::decode(&fixture(&format!("{HEADER}{extra}"), &log(), &[])).unwrap();
        assert_eq!(bk2::decode(&bk2::encode(&movie).unwrap()).unwrap(), movie);
    }
}

#[test]
fn sync_settings_require_named_objects_and_non_null_expansion() {
    let mut movie = bk2::decode(&fixture(HEADER, &log(), &[])).unwrap();
    let sync = member(&bk2::encode(&movie).unwrap(), "SyncSettings.json");
    let mut root: serde_json::Value = serde_json::from_str(&sync).unwrap();
    let mut settings = root["o"].clone();
    let mut controls = settings["Controls"].clone();
    let mut invalid = Vec::new();

    // Positional arrays can otherwise deserialize as Rust structs.
    invalid.push(serde_json::json!([settings]));
    invalid.push(serde_json::json!({"o": [settings["$type"], 1, controls, {}, {}, null]}));
    settings["Controls"] =
        serde_json::json!([false, "ControllerNES", "UnpluggedNES", "UnpluggedFam"]);
    invalid.push(serde_json::json!({"o": settings}));
    root["o"]["Controls"]["FamicomExpPort"] = serde_json::Value::Null;
    invalid.push(root.clone());

    let duplicate = sync.replace(r#""Controls":"#, r#""Controls":{},"Controls":"#);
    for text in invalid
        .into_iter()
        .map(|bad| bad.to_string())
        .chain([duplicate, format!("{sync} null")])
    {
        let archive = fixture(HEADER, &log(), &[("SyncSettings.json", &text)]);
        assert!(bk2::decode(&archive).is_err(), "accepted {text}");
        movie.headers = vec![("bk2.sync".into(), text.clone())];
        assert!(bk2::encode(&movie).is_err(), "exported {text}");
    }
    // Omitting the field uses NesHawk's default expansion device.
    controls.as_object_mut().unwrap().remove("FamicomExpPort");
    root["o"]["Controls"] = controls;
    movie.headers = vec![("bk2.sync".into(), root.to_string())];
    assert_eq!(bk2::decode(&bk2::encode(&movie).unwrap()).unwrap(), movie);
}
