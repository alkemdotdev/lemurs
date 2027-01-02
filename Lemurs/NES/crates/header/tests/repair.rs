//! Repair images made here. Each program draws something and changes a color on
//! every picture, unless a wrong header stops it.
use lemurs_nes_header::{
    image::{Board, Header, Wiring},
    known::Known,
    repair::{Confidence, Hints, Report, repair},
};

/// KIL stops the processor, so a program that leaves its path ends there.
const STOP: u8 = 0x02;

/// 6502 code that grows by whole steps.
#[derive(Default)]
struct Code(Vec<u8>);

impl Code {
    fn store(&mut self, address: u16, value: u8) -> &mut Self {
        let [low, high] = address.to_le_bytes();
        self.0.extend([0xa9, value, 0x8d, low, high]);
        self
    }

    fn jump(&mut self, address: u16) -> &mut Self {
        let [low, high] = address.to_le_bytes();
        self.0.extend([0x4c, low, high]);
        self
    }

    /// BIT $2002, BPL back to it.
    fn wait(&mut self) -> &mut Self {
        self.0.extend([0x2c, 0x02, 0x20, 0x10, 0xfb]);
        self
    }

    fn video_address(&mut self, address: u16) -> &mut Self {
        self.store(0x2006, (address >> 8) as u8)
            .store(0x2006, address as u8)
    }

    /// Fill 256 bytes with X, the index, changed by `flip`.
    fn page(&mut self, address: u16, flip: u8) -> &mut Self {
        self.video_address(address);
        // LDX #0, TXA, EOR #flip, STA $2007, INX, BNE back to TXA
        self.0
            .extend([0xa2, 0, 0x8a, 0x49, flip, 0x8d, 7, 0x20, 0xe8, 0xd0, 0xf7]);
        self
    }

    fn palette(&mut self) -> &mut Self {
        self.video_address(0x3f00);
        [0x0f, 0x30, 0x16, 0x2a]
            .into_iter()
            .fold(self, |code, color| code.store(0x2007, color))
    }

    /// Draw on, and change one color and the page on the screen forever. Bit 4 of
    /// the counter selects page 0 or `other`, as $2000 numbers them.
    fn show(&mut self, origin: u16, other: u8) {
        self.store(0x2001, 0x0a);
        let start = origin + self.0.len() as u16;
        self.wait();
        // INC $10
        self.0.extend([0xe6, 0x10]);
        self.video_address(0x3f02);
        // LDA $10, AND #$3F, STA $2007
        self.0.extend([0xa5, 0x10, 0x29, 0x3f, 0x8d, 7, 0x20]);
        self.store(0x2006, 0).store(0x2006, 0);
        self.store(0x2005, 0).store(0x2005, 0);
        // LDY #0, LDA $10, AND #16, BEQ over, LDY #other, STY $2000
        self.0.extend([
            0xa0, 0, 0xa5, 0x10, 0x29, 16, 0xf0, 2, 0xa0, other, 0x8c, 0, 0x20,
        ]);
        self.jump(start);
    }
}

/// `banks` of 16 KiB. The last one starts with `reset`.
fn image(header: [u8; 4], banks: &[&[u8]]) -> Vec<u8> {
    let mut image = b"NES\x1a".to_vec();
    image.extend([banks.len() as u8, 1]);
    image.extend(header);
    image.extend([0; 6]);
    for bank in banks {
        let mut bytes = vec![STOP; 0x4000];
        bytes[..bank.len()].copy_from_slice(bank);
        bytes[0x3ffa..].copy_from_slice(&[0, 0xc0, 0, 0xc0, 0, 0xc0]);
        image.extend(bytes);
    }
    // 512 tiles that all look different.
    image.extend((0..8192u32).map(|i| (i / 16 * 73 + i % 16 * 29 + i / 512 * 11) as u8));
    image
}

fn run(image: &[u8]) -> Report {
    repair(image, &Hints::default(), &mut None).unwrap()
}

/// Two pages that differ, on the screen in turn.
fn two_pages(second: u16, other: u8) -> Vec<u8> {
    let mut code = Code::default();
    code.wait().wait();
    for quarter in 0..3 {
        code.page(0x2000 + quarter * 256, 0x11 * quarter as u8);
        code.page(second + quarter * 256, 0x5a ^ (0x11 * quarter as u8));
    }
    code.palette().show(0xc000, other);
    code.0
}

#[test]
fn a_header_that_works_stays_byte_for_byte() {
    for wiring in [0, 1] {
        let program = two_pages(if wiring == 1 { 0x2400 } else { 0x2800 }, 2 - wiring);
        let mut file = image([wiring, 0, 0, 0], &[&program]);
        // A title behind the last chip.
        file.extend([0x41; 128]);
        let report = run(&file);
        assert_eq!(
            report.confidence,
            Confidence::Works,
            "{:?}",
            report.findings
        );
        assert!(!report.changed());
        assert_eq!(report.image, file);
    }
}

#[test]
fn pages_that_overwrite_each_other_suggest_the_other_wiring() {
    for (flag, second, other, right) in [
        (0, 0x2400, 1, Wiring::SideBySide),
        (1, 0x2800, 2, Wiring::Stacked),
    ] {
        let file = image([flag, 0, 0, 0], &[&two_pages(second, other)]);
        let report = run(&file);
        let suggestion = report.suggestion.expect("the pictures show the error");
        assert_eq!(suggestion.wiring, right, "{:?}", report.findings);
        // The game runs, so the image stays. The suggestion ends the doubt.
        assert_eq!(report.image, file);
        assert_eq!(
            run(&report.suggested_image(&file).unwrap()).suggestion,
            None
        );
    }
}

/// The start selects bank 1 at $8000 and continues there.
fn banked() -> Vec<u8> {
    let mut start = Code::default();
    start.wait().wait().store(0x8000, 1).jump(0x8000);
    let mut main = Code::default();
    main.page(0x2000, 0).palette().show(0x8000, 0);
    image([0; 4], &[&[], &main.0, &[], &start.0])
}

#[test]
fn a_program_that_switches_banks_finds_its_board() {
    let report = run(&banked());
    assert_eq!(
        report.confidence,
        Confidence::Repaired,
        "{:?}",
        report.findings
    );
    assert_eq!(
        report.after.board,
        Board {
            mapper: 2,
            submapper: 0
        }
    );
    assert_eq!(run(&report.image).confidence, Confidence::Works);
}

#[test]
fn an_nes2_header_gets_a_suggestion_and_keeps_its_board() {
    let mut file = banked();
    file[7] = 8;
    file[10] = 7;
    let report = run(&file);
    assert_eq!(
        (report.confidence, report.changed()),
        (Confidence::Unsure, false)
    );
    let suggested = report.suggested_image(&file).unwrap();
    assert_eq!(Header::parse(&suggested).unwrap().board.mapper, 2);
    assert_eq!(run(&suggested).confidence, Confidence::Works);
}

#[test]
fn repairs_give_the_same_answer_twice() {
    let mut shelf = None;
    let file = banked();
    let first = repair(&file, &Hints::default(), &mut shelf).unwrap();
    let second = repair(&file, &Hints::default(), &mut shelf).unwrap();
    assert_eq!((first.image, first.tried), (second.image, second.tried));
}

#[test]
fn a_program_that_draws_at_once_plays_on_the_suggested_console() {
    let mut code = Code::default();
    code.page(0x2000, 0).palette().show(0xc000, 0);
    let file = image([0; 4], &[&code.0]);
    let report = run(&file);
    assert_eq!(
        report.confidence,
        Confidence::Works,
        "{:?}",
        report.findings
    );
    assert_eq!(report.image, file);
}

#[test]
fn only_a_list_settles_a_program_that_no_board_plays() {
    let mut file = image([0x10, 0, 0, 0], &[&[STOP]]);
    let report = run(&file);
    assert_eq!(report.confidence, Confidence::Unsure);
    assert_eq!(report.image, file);

    let mut good = file.clone();
    good[6..9].copy_from_slice(&[0x50, 0x28, 0x10]);
    let mut known = Known::default();
    known.add(&good);
    let hints = Hints {
        known: known.find(&file[16..], &report.before),
        ..Hints::default()
    };
    let listed = repair(&file, &hints, &mut None).unwrap();
    assert_eq!(listed.confidence, Confidence::Listed);
    assert_eq!(
        listed.after.board,
        Board {
            mapper: 37,
            submapper: 1
        }
    );

    // The list stays quiet about a header that works.
    file = image([0; 4], &[&two_pages(0x2800, 2)]);
    let hints = Hints {
        known: Some(listed.after),
        ..Hints::default()
    };
    assert!(!repair(&file, &hints, &mut None).unwrap().changed());
}

#[test]
fn a_damaged_old_file_loads_with_the_fewest_changes() {
    let whole = image([0; 4], &[&two_pages(0x2800, 2)]);

    // A trainer that is not there.
    let mut file = whole.clone();
    file[6] = 4;
    let report = run(&file);
    assert_eq!(
        report.confidence,
        Confidence::Repaired,
        "{:?}",
        report.findings
    );
    assert_eq!(report.image, whole);

    // The bit for PAL in an old header.
    file[6] = 0;
    file[9] = 1;
    assert_eq!(run(&file).image, whole);

    // The last patterns are missing, and zeros take their place.
    let report = run(&whole[..whole.len() - 100]);
    assert!(report.changed());
    assert_eq!(report.image.len(), whole.len());
    assert_eq!(report.before, report.after);
}

#[test]
fn a_game_that_stops_keeps_its_board() {
    let mut code = Code::default();
    code.wait()
        .wait()
        .page(0x2000, 0)
        .palette()
        .store(0x2001, 0x0a);
    let end = 0xc000 + code.0.len() as u16;
    code.jump(end);
    let file = image([0; 4], &[&code.0]);
    let report = run(&file);
    assert_eq!(
        (report.confidence, report.changed()),
        (Confidence::Unsure, false)
    );
    assert!(report.tried.is_empty());
}
