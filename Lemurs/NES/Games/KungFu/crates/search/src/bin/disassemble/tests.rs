use super::*;

fn synthetic() -> (Vec<u8>, Value) {
    let mut image = vec![0; HEADER + END - BASE + CHR];
    let data = &mut image[HEADER..];
    // LDA #7, BNE back, LDA absolute at $0004, JMP indirect through $0200.
    data[..10].copy_from_slice(&[0xa9, 7, 0xd0, 0xfc, 0xad, 4, 0, 0x6c, 0, 2]);
    data[10..16].copy_from_slice(&[0, 0x80, 0, 4, 0x80, 0x80]);
    let map = json!({
        "ranges": [
            {"start":BASE,"end":BASE+10,"kind":"code","name":"Loop"},
            {"start":BASE+10,"end":BASE+12,"kind":"pointers"},
            {"start":BASE+12,"end":BASE+16,"kind":"split"},
            {"start":BASE+16,"end":BASE+18,"kind":"padding"},
            {"start":BASE+18,"end":END,"kind":"unknown"}
        ],
        "labels": [
            {"address":BASE,"name":"Entry"},
            {"address":4,"name":"Counter"},
            {"address":BASE+19,"name":"Inside"}
        ]
    });
    (image, map)
}

fn parse(image: &[u8], map: &Value) -> Result<Program> {
    Program::read(&image[HEADER..HEADER + END - BASE], map)
}

#[test]
fn emit_both_pointer_layouts_aliases_and_explicit_operand_widths() -> Result<()> {
    let (image, map) = synthetic();
    let program = parse(&image, &map)?;
    let (src, assets) = program.source(&image)?;
    assert_eq!(program.direct_transfers, 1);
    assert_eq!(program.indirect_jumps, [BASE + 7]);
    assert!(program.open_fallthroughs.is_empty());
    assert_eq!(assets.len(), image.len() - 18);
    for text in [
        "L8000_Entry:\nL8000_Loop:",
        "BNE L8000_Entry",
        "LDA a:L0004_Counter",
        "JMP (L0200)",
        ".word L8000_Entry",
        ".lobytes L8004",
        ".hibytes L8004",
        ".res 2, $00",
        "L8013_Inside = * + 1",
    ] {
        assert!(src.contains(text), "missing {text}");
    }
    Ok(())
}

#[test]
fn reject_gaps_overlap_odd_tables_and_out_of_bounds_ranges() {
    for (row, key, value) in [
        (0, "start", BASE + 1),
        (1, "start", BASE + 9),
        (1, "end", BASE + 11),
        (2, "end", BASE + 15),
        (3, "end", BASE + 16),
        (4, "end", END - 1),
        (4, "end", END + 1),
    ] {
        let (image, mut map) = synthetic();
        map["ranges"][row as usize][key] = json!(value);
        assert!(
            parse(&image, &map).is_err(),
            "accepted row {row} {key}={value}"
        );
    }
}

#[test]
fn reject_unsafe_labels_and_misclassified_bytes() {
    let (image, mut map) = synthetic();
    map["labels"][0]["name"] = json!("Label:\n.include \"other.s\"");
    assert!(parse(&image, &map).is_err());
    let (image, mut map) = synthetic();
    map["ranges"][0]["end"] = json!(BASE + 9);
    assert!(
        parse(&image, &map)
            .err()
            .unwrap()
            .to_string()
            .contains("crosses range end")
    );
    for (offset, byte, expected) in [
        (0, 0x02, "unsupported opcode at $8000"),
        (3, 0xfd, "targets undecoded $8001"),
        (3, 6, "targets undecoded $800A"),
        (17, 1, "padding changes at $8011"),
    ] {
        let (mut image, map) = synthetic();
        image[HEADER + offset] = byte;
        assert!(
            parse(&image, &map)
                .err()
                .unwrap()
                .to_string()
                .contains(expected)
        );
    }
}

#[test]
fn separate_open_fallthrough_from_a_decoded_branch_target() -> Result<()> {
    let (mut image, map) = synthetic();
    image[HEADER + 7..HEADER + 10].copy_from_slice(&[0xea, 0xd0, 0xf6]);
    let program = parse(&image, &map)?;
    assert_eq!(program.direct_transfers, 2);
    assert_eq!(program.open_fallthroughs, [BASE + 8]);
    Ok(())
}

#[test]
fn reject_short_changed_and_misplaced_outputs() {
    assert!(compare(&[9, 8], &[9]).is_err());
    assert!(
        compare(&[9, 8], &[9, 7])
            .unwrap_err()
            .to_string()
            .contains("offset 1")
    );
    for path in [".local", ".local/../escape", "/tmp", "output"] {
        assert!(new_directory(Path::new(path)).is_err());
    }
}

#[test]
fn all_documented_opcodes_have_distinct_encodings() {
    let entries: Vec<_> = (0..=255).filter_map(decode).collect();
    assert_eq!(entries.len(), 151);
    for (i, entry) in entries.iter().enumerate() {
        assert!(!entries[..i].contains(entry), "duplicate {entry:?}");
    }
}

#[test]
#[ignore = "requires ca65 and ld65"]
fn roundtrip_every_documented_opcode() -> Result<()> {
    let mut prg = Vec::new();
    for byte in 0..=255 {
        let Some((op, mode)) = decode(byte) else {
            continue;
        };
        prg.push(byte);
        match mode {
            Mode::Rel => prg.push(0xfe), // Branch to this instruction.
            Mode::Abs if matches!(op, "JMP" | "JSR") => prg.extend([0, 0x80]),
            // Absolute and zero-page operands deliberately use the same address.
            _ if mode.width() == 3 => prg.extend([0x42, 0]),
            _ if mode.width() == 2 => prg.push(0x42),
            _ => {}
        }
    }
    let stop = BASE + prg.len();
    prg.extend([0, 0x80, 0, 1, 0x80, 0x80]);
    prg.resize(END - BASE, 0xef);
    let map = json!({"ranges": [
        {"start":BASE,"end":stop,"kind":"code"},
        {"start":stop,"end":stop+2,"kind":"pointers"},
        {"start":stop+2,"end":stop+6,"kind":"split"},
        {"start":stop+6,"end":stop+8,"kind":"padding"},
        {"start":stop+8,"end":END,"kind":"data"}
    ]});
    let program = Program::read(&prg, &map)?;
    let image = [&[0; HEADER][..], &prg, &[0; CHR]].concat();
    let (src, assets) = program.source(&image)?;
    let out = Path::new(".local").join(format!("synthetic-{}", std::process::id()));
    new_directory(&out)?;
    fs::write(out.join("layout.cfg"), LAYOUT)?;
    fs::write(out.join("assets.bin"), assets)?;
    compare(&image, &assemble(&out, "synthetic", &src)?)?;
    controls(&out, &program, &src, &image)?;
    fs::remove_file(out.join("layout.cfg"))?;
    fs::remove_file(out.join("assets.bin"))?;
    fs::remove_dir(out)?;
    Ok(())
}
