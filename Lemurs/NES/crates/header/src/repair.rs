//! Decide which header an image needs, and say why.
//!
//! A header that works stays. Only a run that shows a wrong board starts a
//! search, and only a clear winner changes the image.
use crate::{
    image::{Board, Error, Format, HEADER, Header, Region, Wiring},
    search::{self, Candidate, Shelf},
    trial::{self, Trial, Trouble},
    wiring,
};
use lemurs_nes_accelerator::boards;

/// How much the answer can be trusted.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Confidence {
    /// The header plays the program without a sign of a wrong board.
    Works,
    /// A run showed the error, and one answer repairs it.
    Repaired,
    /// A list of known images settled a case that the runs left open.
    Listed,
    /// Something is wrong, but no answer is clear. The image stays as it is.
    Unsure,
}

/// A statement about the image, in the order of discovery.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Finding(pub String);

#[derive(Clone, Debug)]
pub struct Report {
    pub before: Header,
    pub after: Header,
    pub confidence: Confidence,
    pub findings: Vec<Finding>,
    /// The boards that the search played, best first, with their scores.
    pub tried: Vec<(Board, f64)>,
    /// A guess that the image does not follow. Either the pictures speak for the
    /// other name table wiring while the game runs, or an NES 2.0 image only runs
    /// on a board that its header does not name.
    pub suggestion: Option<Header>,
    /// The image to play.
    pub image: Vec<u8>,
    changed: bool,
}

impl Report {
    /// Whether the image differs from the file.
    pub fn changed(&self) -> bool {
        self.changed
    }

    /// The file with the suggested header.
    pub fn suggested_image(&self, file: &[u8]) -> Option<Vec<u8>> {
        let suggestion = self.suggestion.as_ref()?;
        Some(search::image(suggestion, &file[HEADER..]))
    }
}

/// What the caller already knows.
#[derive(Clone, Debug, Default)]
pub struct Hints {
    /// Boards of images that share banks with this one. They join the trial.
    pub relatives: Vec<Board>,
    /// The header of a known image with the same contents. It settles a case
    /// that stays open, and nothing else.
    pub known: Option<Header>,
}

/// Pictures that the header's own board plays. At 60 pictures per second this is
/// 15 seconds.
const PICTURES: u32 = 900;

/// An image, and everything that the steps find out about it.
struct Case<'a> {
    /// The file, with the few changes that let an engine load it.
    file: Vec<u8>,
    /// The header of that file, and then the one that the image needs.
    header: Header,
    findings: Vec<Finding>,
    tried: Vec<(Board, f64)>,
    suggestion: Option<Header>,
    hints: &'a Hints,
}

impl Case<'_> {
    fn note(&mut self, text: impl Into<String>) {
        self.findings.push(Finding(text.into()));
    }

    /// The image as the steps left it. It keeps the bytes of the file if they can
    /// express the header.
    fn image(&self) -> Vec<u8> {
        if Header::parse(&self.file) == Ok(self.header) {
            self.file.clone()
        } else {
            search::image(&self.header, &self.file[HEADER..])
        }
    }

    /// Make the file loadable. An old tool can name a trainer or a size that the
    /// file does not have.
    fn fit_file(&mut self) {
        let header = &mut self.header;
        if header.format == Format::Nes2 {
            return;
        }
        if header.region == Region::Pal {
            header.region = Region::Ntsc;
            self.file[9] &= !1;
            self.note("an old header asks for PAL. All 33 that we could check were wrong");
        }
        let header = &mut self.header;
        if header.trainer && header.program + header.patterns == self.file.len() - HEADER {
            header.trainer = false;
            self.file[6] &= !4;
            self.note("the header names a trainer, and the file has none");
        }
        let header = &mut self.header;
        let end = header.start() + header.program;
        let size = end + header.patterns;
        let missing = size.saturating_sub(self.file.len());
        if missing == 0 {
            return;
        }
        if self.file.len() >= end {
            self.file.resize(size, 0);
            self.note(format!(
                "the file lacks {missing} bytes of patterns. Zeros replace them"
            ));
            return;
        }
        // Programs start from the end of their ROM, so find one that is there.
        let banks = (self.file.len() - header.start()) / 0x4000;
        if (1..256).contains(&banks) {
            header.program = banks * 0x4000;
            header.patterns = 0;
            self.file[4] = banks as u8;
            self.file[5] = 0;
            self.note(format!(
                "the file ends {missing} bytes early. It holds {banks} banks"
            ));
        }
    }
}

/// Things that are often true of a wrong board and sometimes of the right one.
/// They go into the report and change nothing. Acting on them broke 4 of 300
/// good headers.
fn signs(header: &Header, trial: &Trial) -> Vec<&'static str> {
    let notes = &trial.notes;
    let small = header.program <= 0x8000 && header.patterns <= 0x2000;
    let signs = [
        (
            notes.past_program > 0,
            "the program selects banks past the end of its ROM",
        ),
        (
            notes.past_patterns > 0,
            "the program selects patterns past the end of their ROM",
        ),
        (
            header.patterns != 0 && notes.pattern_writes_lost >= 2048,
            "the program loads patterns into a ROM",
        ),
        (
            header.board.mapper == 0 && !small,
            "the board cannot reach all of the ROM",
        ),
    ];
    signs
        .into_iter()
        .filter(|(seen, _)| *seen)
        .map(|(_, text)| text)
        .collect()
}

/// The one candidate that plays better than all others which play differently.
/// The list starts with the best score.
fn winner(candidates: &[Candidate]) -> Option<&Candidate> {
    let best = candidates.first()?;
    let digest = best.trial.digest();
    let rival = candidates
        .iter()
        .find(|other| other.trial.digest() != digest);
    let clear = rival.is_none_or(|rival| best.score - rival.score >= CLEAR);
    (clear && best.trial.trouble().is_none() && best.trial.pictures() >= 4).then_some(best)
}

fn describe(board: Board) -> String {
    let info = boards()
        .find(|info| info.mapper == board.mapper && info.submappers.contains(&board.submapper));
    info.map_or(board.to_string(), |info| format!("{board} {}", info.name))
}

/// The distance between two scores that counts as clear.
const CLEAR: f64 = 0.7;

/// Work out the header of an image. `shelf` can serve many images.
pub fn repair(file: &[u8], hints: &Hints, shelf: &mut Option<Shelf>) -> Result<Report, Error> {
    let before = Header::parse(file)?;
    if file.len() <= before.start() {
        return Err(Error::NoProgram);
    }
    let mut case = Case {
        file: file.to_vec(),
        header: before,
        findings: Vec::new(),
        tried: Vec::new(),
        suggestion: None,
        hints,
    };
    case.fit_file();
    let resized = case.file != file;
    let mut confidence = settle_board(&mut case, shelf);
    if resized && confidence == Confidence::Works {
        confidence = Confidence::Repaired;
    }
    if confidence != Confidence::Unsure {
        let wired = other_wiring(&mut case);
        if confidence == Confidence::Repaired {
            // The game did not run before, so there is nothing to lose.
            case.header = wired.unwrap_or(case.header);
        } else {
            case.suggestion = wired;
        }
    }
    if confidence == Confidence::Unsure
        && let Some(known) = hints.known
    {
        case.note(format!(
            "a list of known images names mapper {}",
            describe(known.board)
        ));
        case.header = known;
        confidence = Confidence::Listed;
    }
    let (after, image) = match confidence {
        Confidence::Unsure => (before, file.to_vec()),
        _ => (case.header, case.image()),
    };
    Ok(Report {
        before,
        after,
        confidence,
        findings: case.findings,
        tried: case.tried,
        suggestion: case.suggestion,
        changed: image != file,
        image,
    })
}

/// Keep a board that runs the program. Otherwise look for one that does.
fn settle_board(case: &mut Case, shelf: &mut Option<Shelf>) -> Confidence {
    let own = trial::run(&case.file, PICTURES);
    let trouble = match &own {
        // A new header that names missing hardware is not a wrong one.
        Err(reason) if case.header.format == Format::Nes2 => {
            case.note(format!("the engine cannot play it: {reason}"));
            return Confidence::Unsure;
        }
        Err(reason) => reason.clone(),
        Ok(trial) => match trial.trouble() {
            // A hack can wait for something that these inputs do not do. The
            // search made all four games that it changed for this reason worse.
            Some(Trouble::Frozen) => {
                case.note("the game stops moving");
                return Confidence::Unsure;
            }
            Some(trouble) => trouble.to_string(),
            None => {
                let signs = signs(&case.header, trial);
                signs.into_iter().for_each(|sign| case.note(sign));
                return Confidence::Works;
            }
        },
    };
    case.note(format!(
        "with mapper {}: {trouble}",
        describe(case.header.board)
    ));
    let writes = own.map(|trial| trial.notes.writes).unwrap_or_default();
    let shelf = shelf.get_or_insert_default();
    let header = case.header;
    let found = search::candidates(
        shelf,
        &header,
        &case.file[HEADER..],
        &writes,
        &case.hints.relatives,
    );
    case.tried = found
        .iter()
        .map(|candidate| (candidate.header.board, candidate.score))
        .collect();
    let Some(board) = winner(&found).map(|best| best.header.board) else {
        case.note("no board plays it clearly better than the others");
        return Confidence::Unsure;
    };
    if board == case.header.board {
        return Confidence::Works;
    }
    case.note(format!("mapper {} plays it", describe(board)));
    let repaired = Header {
        board,
        ram: None,
        ..case.header
    };
    if case.header.format == Format::Nes2 {
        // Somebody chose this board and its variant. Leave the decision to a person.
        case.suggestion = Some(repaired);
        return Confidence::Unsure;
    }
    case.header = repaired;
    Confidence::Repaired
}

/// The header with the other wiring, if the pictures speak for it.
fn other_wiring(case: &mut Case) -> Option<Header> {
    let tally = wiring::compare(&case.image(), PICTURES).ok()?;
    let other = match case.header.wiring {
        Wiring::Stacked => Wiring::SideBySide,
        Wiring::SideBySide => Wiring::Stacked,
        Wiring::Four => return None,
    };
    let reason = tally.reason_to_change(case.header.wiring)?;
    case.note(format!("the name tables look like {other}: {reason}"));
    Some(case.header.with_wiring(other))
}
