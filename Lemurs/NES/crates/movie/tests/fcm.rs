use lemurs_nes_movie::{Frame, Region, fcm, fm2};

// Independent header layout with two strings, padding and an opaque state.
fn fixture(flags: u32, count: u32, stream: &[u8]) -> Vec<u8> {
    let mut bytes = b"FCM\x1a".to_vec();
    for word in [2, flags, count, 9, stream.len() as u32, 64, 68] {
        bytes.extend(word.to_le_bytes());
    }
    bytes.extend(0..16);
    bytes.extend(9816u32.to_le_bytes());
    bytes.extend(b"demo\0Ada\0\0\0\0skip");
    bytes.extend(stream);
    bytes
}

#[test]
fn simultaneous_toggles_hold_across_frames_but_commands_do_not() {
    // Start from reset. Hold P1 A+Right and P2 Start. Release Right and
    // power-cycle at frame 2. The dummy at frame 4 ends the recording.
    let stream = [0, 7, 11, 0x27, 2, 0x82, 0xa0, 2];
    let movie = fcm::decode(&fixture(0x16, 4, &stream)).unwrap();
    assert_eq!(movie.region, Region::Pal);
    assert_eq!(movie.ports, [true; 2]);
    assert_eq!(
        movie.frames,
        [
            Frame {
                commands: 1,
                pads: [129, 8]
            },
            Frame {
                commands: 0,
                pads: [129, 8]
            },
            Frame {
                commands: 2,
                pads: [1, 8]
            },
            Frame {
                commands: 0,
                pads: [1, 8]
            },
        ]
    );
    let encoded = fcm::encode(&movie).unwrap();
    // On export the reset is explicit, the state is omitted, and each
    // command precedes any simultaneous button changes.
    assert_eq!(encoded[8], 0x1c);
    assert_eq!(&encoded[24..32], &[64, 0, 0, 0, 64, 0, 0, 0]);
    assert_eq!(&encoded[64..], &[0x81, 0, 7, 11, 0xa2, 2, 7, 0xa0, 2]);
    assert_eq!(fcm::decode(&encoded).unwrap(), movie);
    let fm2 = fm2::decode(&fm2::encode(&movie).unwrap()).unwrap();
    assert_eq!(fm2.frames, movie.frames);
    assert_eq!(fm2.region, movie.region);
    assert_eq!(fcm::encode(&fm2).unwrap(), encoded);
}

#[test]
fn legacy_delta_boundaries_follow_fceux_and_export_in_canonical_widths() {
    // Some old writers omitted one byte from the width for exact multiples.
    let stream = [0x20, 0, 1, 0x4f, 0, 0, 1, 0xa0, 1];
    let movie = fcm::decode(&fixture(8, 65_793, &stream)).unwrap();
    assert_eq!(movie.frames[0], Frame::default());
    assert_eq!(movie.frames[255].pads, [0, 0]);
    assert_eq!(movie.frames[256].pads, [1, 0]);
    assert_eq!(movie.frames[65_791].pads, [1, 0]);
    assert_eq!(movie.frames[65_792].pads, [1, 128]);
    let encoded = fcm::encode(&movie).unwrap();
    assert_eq!(&encoded[64..], &[0x40, 0, 1, 0x6f, 0, 0, 1, 0xa0, 1]);
    assert_eq!(fcm::decode(&encoded).unwrap(), movie);
}

#[test]
fn invalid_layouts_and_partial_files_are_rejected() {
    let bytes = fixture(8, 1, &[0xa0, 1]);
    for end in 0..bytes.len() {
        assert!(fcm::decode(&bytes[..end]).is_err(), "prefix {end}");
    }
    for (offset, value) in [
        (0, 0),
        (4, 1),
        (8, 0),
        (8, 10),
        (8, 40),
        (12, 0),
        (12, u32::MAX),
        (20, 1),
        (24, 51),
        (24, 60),
        (24, 69),
        (28, u32::MAX),
    ] {
        let mut bad = bytes.clone();
        bad[offset..offset + 4].copy_from_slice(&value.to_le_bytes());
        assert!(fcm::decode(&bad).is_err(), "offset {offset}, value {value}");
    }
    for (offset, byte) in [(52, 255), (57, b'\n'), (63, 1)] {
        let mut bad = bytes.clone();
        bad[offset] = byte;
        assert!(fcm::decode(&bad).is_err());
    }
}

#[test]
fn reject_input_that_would_drop_or_invent_events() {
    for (stream, reason) in [
        (&[0x40, 1][..], "truncated FCM delta"),
        (&[0x20, 0], "truncated legacy"),
        (&[0x10, 0xa0, 1], "unsupported FCM event"),
        (&[0x83, 0xa0, 1], "unsupported FCM event"),
        (&[0x81, 0x82, 0xa0, 1], "multiple FCM commands"),
        (&[0x00], "missing final"),
        (&[0x20, 1], "only a final"),
        (&[0xa0, 1, 0], "only a final"),
        (&[0xa0, 2], "exceeds"),
    ] {
        let err = fcm::decode(&fixture(8, 1, stream)).unwrap_err();
        assert!(err.contains(reason), "{err}");
    }
}

#[test]
fn refuse_lossy_commands_ports_or_missing_identity() {
    let movie = fcm::decode(&fixture(8, 1, &[0xa0, 1])).unwrap();
    for key in ["emuVersion", "romChecksum"] {
        let mut bad = movie.clone();
        bad.headers.retain(|(k, _)| k != key);
        assert!(fcm::encode(&bad).unwrap_err().contains(key));
    }
    let mut bad = movie.clone();
    bad.ports[1] = false;
    assert!(fcm::encode(&bad).unwrap_err().contains("two connected"));
    let mut bad = movie;
    bad.frames[0].commands = 3;
    assert!(fcm::encode(&bad).unwrap_err().contains("frame 0"));
}

#[test]
fn hex_checksum_and_multiple_authors_keep_byte_and_credit_order() {
    let mut movie = fcm::decode(&fixture(8, 3, &[0, 7, 0x27, 2, 0xa0, 1])).unwrap();
    assert_eq!(
        movie.frames.iter().map(|f| f.pads[0]).collect::<Vec<_>>(),
        [0x81, 0x81, 0x01]
    );
    movie.headers.push(("author".into(), "Zoë".into()));
    let i = movie
        .headers
        .iter()
        .position(|(key, _)| key == "romChecksum")
        .unwrap();
    movie.headers[i].1 = "0x000102030405060708090a0b0c0d0e0f".into();
    let bytes = fcm::encode(&movie).unwrap();
    assert_eq!(&bytes[32..48], &(0..16).collect::<Vec<_>>());
    let parsed = fcm::decode(&bytes).unwrap();
    assert!(
        parsed
            .headers
            .contains(&("author".into(), "Ada, Zoë".into()))
    );
    for value in [
        "0x01",
        "base64:AA==",
        "base64:@@@",
        "0x+00102030405060708090a0b0c0d0e0f",
    ] {
        movie.headers[i].1 = value.into();
        assert!(fcm::encode(&movie).unwrap_err().contains("romChecksum"));
    }
}
