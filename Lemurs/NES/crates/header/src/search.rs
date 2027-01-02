//! Find the board that a program was made for by trying boards.
use crate::{
    code, common,
    fit::Registers,
    image::{Board, Header},
    lookalikes,
    trial::{self, Trial},
};
use lemurs_nes_accelerator::{boards, watch::Target};
use std::collections::{BTreeMap, BTreeSet};

/// Pictures in the first round, which every candidate plays, and in the second.
const FIRST: u32 = 200;
const SECOND: u32 = 640;
/// Candidates that reach the second round.
const FINALISTS: usize = 5;

/// Every board that the engine knows, ready to answer single writes.
pub struct Shelf(Vec<(Board, Registers)>);

impl Default for Shelf {
    fn default() -> Self {
        let numbers = boards().flat_map(|info| {
            let first = info.submappers.iter().take(1);
            first.map(move |&submapper| Board {
                mapper: info.mapper,
                submapper,
            })
        });
        let known = numbers.filter_map(|board| Some((board, Registers::new(board)?)));
        Self(known.collect())
    }
}

impl Shelf {
    /// How well a board explains some writes.
    pub fn evidence(&mut self, board: Board, writes: &BTreeMap<u16, Target>) -> f64 {
        let found = self.0.iter_mut().find(|(known, _)| *known == board);
        match found {
            Some((_, registers)) => registers.evidence(writes),
            // A variant that shares its first number's registers.
            None => Registers::new(board).map_or(0.0, |mut new| new.evidence(writes)),
        }
    }
}

/// The RAM that an image without sizes gets on a board, as NES 2.0 states it.
pub fn usual_ram(header: &Header) -> [u8; 4] {
    let board = header.board;
    let info = boards()
        .find(|info| info.mapper == board.mapper && info.submappers.contains(&board.submapper));
    let (work, patterns) = info.map_or((8192, 0), |info| (info.work_ram, info.pattern_ram));
    let patterns = if header.patterns == 0 {
        patterns.max(8192)
    } else {
        patterns
    };
    let shift = |bytes: usize| match bytes.div_ceil(64) {
        0 => 0,
        units => units.next_power_of_two().trailing_zeros() as u8,
    };
    let work = shift(work);
    if header.battery {
        [0, work, shift(patterns), 0]
    } else {
        [work, 0, shift(patterns), 0]
    }
}

/// The file with a header in front of its contents. An NES 2.0 image has to end
/// with its last chip.
pub fn image(header: &Header, contents: &[u8]) -> Vec<u8> {
    let mut image = header.nes2(usual_ram(header)).to_vec();
    let size = header.start() - 16 + header.program + header.patterns;
    image.extend_from_slice(&contents[..size.min(contents.len())]);
    image
}

/// One board that the program has played on.
pub struct Candidate {
    pub header: Header,
    pub trial: Trial,
    /// How well the board explains the writes of this run.
    pub evidence: f64,
    /// Related to the board that the header names.
    pub related: bool,
    pub score: f64,
}

impl Candidate {
    /// Put all signs on one scale. The weights come from a fit to half of the
    /// images whose board is known. See README.md.
    fn rate(&mut self, own: Board) {
        let notes = &self.trial.notes;
        let count = |n: u32| f64::from(n).ln_1p();
        let trouble = self.trial.trouble().is_some();
        self.score = WEIGHTS.evidence * self.evidence
            + WEIGHTS.common * common::log_chance(self.header.board.mapper)
            + WEIGHTS.related * f64::from(u8::from(self.related))
            + WEIGHTS.variant * f64::from(u8::from(self.header.board.mapper == own.mapper))
            + WEIGHTS.past_program * count(notes.past_program)
            + WEIGHTS.past_patterns * count(notes.past_patterns)
            + WEIGHTS.lost * count(notes.pattern_writes_lost)
            + WEIGHTS.seams * self.trial.seams().max(1.0).ln()
            + WEIGHTS.pictures * (self.trial.pictures().max(1) as f64).ln()
            + WEIGHTS.blank * self.trial.blank()
            + WEIGHTS.trouble * f64::from(u8::from(trouble));
    }
}

struct Weights {
    evidence: f64,
    common: f64,
    related: f64,
    variant: f64,
    past_program: f64,
    past_patterns: f64,
    lost: f64,
    seams: f64,
    pictures: f64,
    blank: f64,
    trouble: f64,
}

const WEIGHTS: Weights = Weights {
    evidence: 0.04,
    common: 0.46,
    related: 0.2,
    variant: 0.8,
    past_program: -0.05,
    past_patterns: -0.1,
    lost: -0.27,
    seams: -0.8,
    pictures: 1.2,
    blank: -0.3,
    trouble: -6.0,
};

/// Boards to try next to the ones that explain the writes best.
const USUAL: [u16; 12] = [0, 1, 2, 3, 4, 5, 7, 11, 34, 66, 71, 206];

/// Play the program on every plausible board, best score first. `extra` lists
/// boards from elsewhere, such as images that share banks. They get a trial and
/// nothing else.
pub fn candidates(
    shelf: &mut Shelf,
    header: &Header,
    contents: &[u8],
    writes: &BTreeMap<u16, Target>,
    extra: &[Board],
) -> Vec<Candidate> {
    let own = header.board;
    let program = &contents[header.start() - 16..][..header.program];
    let found = code::stores(program);
    let related: BTreeSet<u16> = lookalikes::of(own.mapper).collect();
    let mut ranks: Vec<(f64, Board)> = shelf
        .0
        .iter_mut()
        .map(|(board, registers)| {
            let run = registers.score(writes);
            let code = registers.score(&found);
            (run + 0.25 * code + common::log_chance(board.mapper), *board)
        })
        .collect();
    ranks.sort_by(|a, b| b.0.total_cmp(&a.0).then(a.1.cmp(&b.1)));
    let chosen: Vec<Board> = ranks
        .iter()
        .enumerate()
        .filter(|(rank, (_, board))| {
            *rank < 10
                || board.mapper == own.mapper
                || related.contains(&board.mapper)
                || USUAL.contains(&board.mapper) && board.submapper == 0
                || extra.contains(board)
        })
        .map(|(_, (_, board))| *board)
        .chain((!ranks.iter().any(|(_, board)| *board == own)).then_some(own))
        .collect();
    let mut play = |board: Board, frames: u32| {
        let header = Header {
            board,
            ram: None,
            rest: [0; 4],
            ..*header
        };
        let trial = trial::run(&image(&header, contents), frames).ok()?;
        let mut candidate = Candidate {
            header,
            evidence: shelf.evidence(board, &trial.notes.writes),
            related: related.contains(&board.mapper) || extra.contains(&board),
            trial,
            score: 0.0,
        };
        candidate.rate(own);
        Some(candidate)
    };
    let mut first: Vec<Candidate> = chosen
        .into_iter()
        .filter_map(|board| play(board, FIRST))
        .collect();
    first.sort_by(|a, b| b.score.total_cmp(&a.score));
    // Boards that show the same pictures so far share one place in the next
    // round. Two of them play it, since they can part later.
    let mut groups: Vec<(u64, usize)> = Vec::new();
    first.retain(|candidate| {
        let digest = candidate.trial.digest();
        let place = groups.iter().position(|&(known, _)| known == digest);
        let place = place.unwrap_or_else(|| {
            groups.push((digest, 0));
            groups.len() - 1
        });
        groups[place].1 += 1;
        place < FINALISTS && groups[place].1 <= 2
    });
    let mut second: Vec<Candidate> = first
        .into_iter()
        .filter_map(|candidate| play(candidate.header.board, SECOND))
        .collect();
    second.sort_by(|a, b| b.score.total_cmp(&a.score));
    second
}
