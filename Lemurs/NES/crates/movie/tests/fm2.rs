use lemurs_nes_movie::{Format, Frame, MAX_FRAMES, Region, fm2};

const DEMO: &str = include_str!("../examples/two-pads.fm2");

#[test]
fn repeated_credits_comments_subtitles_and_settings_retain_order() {
    let source = DEMO.replace("palFlag 0", "palFlag 1")
        .replace("comment author Example", "comment author Li\ncomment title Start\ncomment author Éva\nsubtitle 1 Press B\nNewPPU 1\nRAMInitOption 0\nRAMInitSeed -3")
        .replace('\n', "\r\n");
    let movie = fm2::decode(source.as_bytes()).unwrap();
    assert_eq!(movie.region, Region::Pal);
    assert_eq!(movie.ports, [true; 2]);
    assert_eq!(
        movie.frames,
        [
            Frame {
                commands: 0,
                pads: [129, 12]
            },
            Frame {
                commands: 1,
                pads: [0, 1]
            },
            Frame {
                commands: 2,
                pads: [0, 0]
            },
        ]
    );
    assert_eq!(
        movie.headers[5..8],
        [
            ("author".into(), "Li".into()),
            ("comment".into(), "title Start".into()),
            ("author".into(), "Éva".into()),
        ]
    );
    for format in [Format::Fm2, Format::Json] {
        let output = format.encode(&movie).unwrap();
        assert_eq!(format.decode(&output).unwrap(), movie);
    }
}

#[test]
fn binary_and_text_cover_both_ports_and_all_masks() {
    for ports in [[true, true], [true, false], [false, true], [false, false]] {
        let header = DEMO
            .split_once('|')
            .unwrap()
            .0
            .replace("port0 1", &format!("port0 {}", ports[0] as u8))
            .replace("port1 1", &format!("port1 {}", ports[1] as u8));
        let mut bytes = format!("{header}binary 1\nlength 256\n|").into_bytes();
        for mask in 0..=255u8 {
            bytes.push(mask & 3);
            if ports[0] {
                bytes.push(mask);
            }
            if ports[1] {
                bytes.push(!mask);
            }
        }
        let movie = fm2::decode(&bytes).unwrap();
        for (i, frame) in movie.frames.iter().enumerate() {
            let mask = i as u8;
            assert_eq!(frame.commands, mask & 3);
            assert_eq!(
                frame.pads,
                [
                    if ports[0] { mask } else { 0 },
                    if ports[1] { !mask } else { 0 }
                ]
            );
        }
        assert_eq!(fm2::decode(&fm2::encode(&movie).unwrap()).unwrap(), movie);
    }
}

#[test]
fn columns_are_positional_and_whitespace_is_a_release() {
    let input = DEMO.replace("R......A", "x      x");
    let movie = fm2::decode(input.as_bytes()).unwrap();
    assert_eq!(movie.frames[0].pads[0], 0x81);
    assert!(
        String::from_utf8(fm2::encode(&movie).unwrap())
            .unwrap()
            .contains("|R......A|")
    );
}

#[test]
fn reject_unsupported_headers_ambiguous_rows_and_bad_lengths() {
    for (from, to, reason) in [
        ("version 3", "version 2", "line 1"),
        ("emuVersion 20700\n", "", "missing emuVersion"),
        ("romFilename synthetic\n", "", "missing romFilename"),
        ("guid 000", "guid x", "invalid guid"),
        ("base64:", "invalid:", "romChecksum"),
        ("port2 0", "port2 1", "unsupported port2"),
        ("port2 0", "port2 0\nport1 0", "duplicate port1"),
        ("port0 1", "port0 2", "port0"),
        ("fourscore 0", "fourscore 1", "fourscore"),
        ("palFlag 0", "FDS 1", "FDS"),
        ("palFlag 0", "microphone 1", "microphone"),
        ("palFlag 0", "savestate 0x00", "savestate"),
        ("palFlag 0", "saveram 0x00", "saveram"),
        ("palFlag 0", "length 4", "expected 4 frames"),
        ("palFlag 0", "length 2", "expected 2 frames"),
        ("port1 1", "port1 0", "frame 0, port 1"),
        ("R......A", ".......", "frame 0, port 0"),
        ("|1|", "|4|", "frame 1"),
        ("|2|", "|+2|", "frame 2"),
        ("|2|", "2|", "frame 2"),
        ("....TS..||", "........|1|", "frame 0"),
    ] {
        let error = fm2::decode(DEMO.replace(from, to).as_bytes()).unwrap_err();
        assert!(error.contains(reason), "{to:?}: {error}");
    }
    let mut bytes = format!("{}binary 1\n|", DEMO.split_once('|').unwrap().0).into_bytes();
    bytes.extend([0, 1]);
    assert!(fm2::decode(&bytes).unwrap_err().contains("truncated"));
    bytes.extend(vec![0; 3 * MAX_FRAMES + 1]);
    assert!(fm2::decode(&bytes).unwrap_err().contains("exceeds"));
}

#[test]
fn json_rejects_impossible_inputs_and_extra_fields() {
    let movie = fm2::decode(DEMO.as_bytes()).unwrap();
    let mut value = serde_json::to_value(&movie).unwrap();
    for (field, bad) in [
        ("pads", serde_json::json!([0, 256])),
        ("pads", serde_json::json!([0])),
        ("commands", serde_json::json!(16)),
        ("cycle", serde_json::json!(1)),
    ] {
        let mut invalid = value.clone();
        invalid["frames"][0][field] = bad;
        assert!(
            Format::Json
                .decode(&serde_json::to_vec(&invalid).unwrap())
                .is_err()
        );
    }
    value["ports"] = serde_json::json!([false, true]);
    let error = Format::Json
        .decode(&serde_json::to_vec(&value).unwrap())
        .unwrap_err();
    assert!(
        error.contains("frame 0: input on disconnected port 0"),
        "{error}"
    );
    for (key, value) in [
        ("author", "x\nsavestate 0x00"),
        ("savestate", "0x00"),
        ("port0", "0"),
    ] {
        let mut modified = movie.clone();
        modified.headers.push((key.into(), value.into()));
        assert!(Format::Json.encode(&modified).is_err());
        assert!(fm2::encode(&modified).is_err());
    }
}

#[test]
fn reject_too_many_headers_before_parsing_frames() {
    let bytes = format!(
        r#"{{"headers":[{}],"frames":null}}"#,
        vec![r#"["k","v"]"#; 4097].join(",")
    );
    let error = Format::Json.decode(bytes.as_bytes()).unwrap_err();
    assert!(error.contains("4096"), "{error}");
}

#[test]
fn binary_delimiter_cannot_hide_in_a_header_value() {
    let header = DEMO.split_once('|').unwrap().0;
    // FCEUX switches to binary on the first pipe after binary 1. Starting at
    // the next line instead would silently drop three bytes from the log.
    for field in ["comment |R", "subtitle 0 |R"] {
        let bad = format!("{header}binary 1\n{field}\n|\x00\x01\x02");
        let error = fm2::decode(bad.as_bytes()).unwrap_err();
        assert!(error.contains("binary delimiter"), "{error}");
    }
    // Before binary mode a pipe is ordinary metadata. Inside the log it
    // can be a pad byte. A header without a pipe remains legal after the flag.
    let good = format!("{header}comment |R\nbinary 1\nlength 1\n|\x00|\x02");
    let movie = fm2::decode(good.as_bytes()).unwrap();
    assert_eq!(
        movie.frames,
        [Frame {
            commands: 0,
            pads: [124, 2]
        }]
    );
}
