//! Time a versioned trace parse and a full scan to the final changed field.
use lemurs_replay::compare::{Difference, DifferenceKind, Observation};
use lemurs_replay::trace::{Level, Trace};
use serde_json::json;
use std::hint::black_box;
use std::time::Instant;

const ROWS: u64 = 4096;
const CLOCK: &str = "bench/reset-v1";

fn document(rows: &[Observation]) -> Vec<u8> {
    serde_json::to_vec(&json!({
        "version": 1, "level": "instruction", "clock": CLOCK, "rows": rows,
    }))
    .unwrap()
}

fn main() {
    let rows: Vec<_> = (0..ROWS)
        .map(|i| Observation {
            input: (i % 2).into(),
            fields: [
                ("pc".into(), (0x8000 + i).into()),
                ("a".into(), (i % 256).into()),
            ]
            .into(),
        })
        .collect();
    let reference = document(&rows);
    let mut changed = rows.clone();
    changed
        .last_mut()
        .unwrap()
        .fields
        .insert("a".into(), 0.into());
    let candidate = document(&changed);
    let expected = Difference {
        level: Level::Instruction,
        frame: ROWS,
        reference_input: Some(1.into()),
        candidate_input: Some(1.into()),
        kind: DifferenceKind::Field {
            name: "a".into(),
            reference: Some(255.into()),
            candidate: Some(0.into()),
        },
    };
    for sample in 0..13 {
        let start = Instant::now();
        let a = black_box(Trace::from_json(black_box(&reference))).unwrap();
        let parse = start.elapsed();
        let b = Trace::from_json(&candidate).unwrap();
        a.require_clock(CLOCK).unwrap();
        assert_eq!(a.level(), Level::Instruction);
        for (trace, values) in [(&a, &rows), (&b, &changed)] {
            assert_eq!(trace.row_count(), values.len());
            for (i, (actual, wanted)) in trace.rows().iter().zip(values).enumerate() {
                assert_eq!(actual, wanted, "instruction {}", i + 1);
            }
        }

        let start = Instant::now();
        let difference = black_box(a.compare(b, Some(Level::Instruction), &[], true));
        let compare = start.elapsed();
        assert_eq!(difference.unwrap().as_ref(), Some(&expected));
        if sample >= 2 {
            println!("{} {}", parse.as_nanos(), compare.as_nanos());
        }
    }
}
