//! Saved traces sample one completed event per row. No resampling or alignment.
use crate::compare::{Difference, Observation, compare_rows, validate_fields};
use serde::Deserialize;
use std::convert::Infallible;
use std::fmt;
use std::str::FromStr;

/// The unit of one row, numbered from 1 at the declared origin.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Level {
    Cycle,
    Instruction,
    Frame,
}

impl fmt::Display for Level {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.write_str(match self {
            Self::Cycle => "cycle",
            Self::Instruction => "instruction",
            Self::Frame => "frame",
        })
    }
}

impl FromStr for Level {
    type Err = String;

    fn from_str(s: &str) -> Result<Self, Self::Err> {
        match s {
            "cycle" => Ok(Self::Cycle),
            "instruction" => Ok(Self::Instruction),
            "frame" => Ok(Self::Frame),
            _ => Err(format!(
                "unknown level {s:?}, expected cycle, instruction or frame"
            )),
        }
    }
}

fn validate_clock(clock: &str) -> Result<(), String> {
    if clock.is_empty() || clock.trim() != clock || clock.chars().any(char::is_control) {
        Err(format!("invalid clock identity {clock:?}"))
    } else {
        Ok(())
    }
}

/// Finite observations from one clock and starting point.
#[derive(Debug)]
pub struct Trace {
    level: Level,
    clock: Option<String>,
    rows: Vec<Observation>,
}

impl Trace {
    /// Bare arrays retain the original frame-only contract. A versioned trace
    /// must identify its clock and origin, even when comparing a single field.
    pub fn from_json(bytes: &[u8]) -> Result<Self, String> {
        #[derive(Deserialize)]
        #[serde(deny_unknown_fields)]
        struct Document {
            version: u64,
            level: String,
            clock: String,
            rows: Vec<Observation>,
        }
        let trace = match bytes.iter().find(|b| !b.is_ascii_whitespace()) {
            Some(b'[') => Self {
                level: Level::Frame,
                clock: None,
                rows: serde_json::from_slice(bytes).map_err(|e| e.to_string())?,
            },
            _ => {
                let doc: Document = serde_json::from_slice(bytes).map_err(|e| e.to_string())?;
                if doc.version != 1 {
                    return Err(format!("unsupported trace version {}", doc.version));
                }
                validate_clock(&doc.clock)?;
                Self {
                    level: doc.level.parse()?,
                    clock: Some(doc.clock),
                    rows: doc.rows,
                }
            }
        };
        if trace.rows.is_empty() {
            return Err("empty trace".into());
        }
        Ok(trace)
    }

    pub fn level(&self) -> Level {
        self.level
    }

    pub fn row_count(&self) -> usize {
        self.rows.len()
    }

    /// Borrow the decoded observations in their original sampling order.
    pub fn rows(&self) -> &[Observation] {
        &self.rows
    }

    /// No clock is declared for a legacy frame array.
    pub fn clock(&self) -> Option<&str> {
        self.clock.as_deref()
    }

    /// Quote declared identifiers so the label for legacy arrays is unambiguous.
    pub fn clock_label(&self) -> String {
        match self.clock() {
            Some(id) => format!("{id:?}"),
            None => "undeclared (legacy array)".into(),
        }
    }

    /// A pair can agree on the wrong clock. Pin a specific origin before comparing.
    pub fn require_clock(&self, expected: &str) -> Result<(), String> {
        validate_clock(expected)?;
        if self.clock() != Some(expected) {
            return Err(format!(
                "expected clock {expected:?}, found {}",
                self.clock_label()
            ));
        }
        Ok(())
    }

    /// Require the same declared level and clock. The caller still has to
    /// establish that each producer followed the declared sampling rules.
    pub fn compare(
        self,
        candidate: Self,
        expected: Option<Level>,
        fields: &[&str],
        compare_input: bool,
    ) -> Result<Option<Difference>, String> {
        if self.level != candidate.level {
            return Err(format!(
                "different trace levels (reference {}, candidate {})",
                self.level, candidate.level
            ));
        }
        if let Some(level) = expected
            && level != self.level
        {
            return Err(format!("expected {level} traces, found {}", self.level));
        }
        if self.clock != candidate.clock {
            return Err(format!(
                "different clocks (reference {}, candidate {})",
                self.clock_label(),
                candidate.clock_label()
            ));
        }
        validate_fields(fields)?;
        Ok(compare_rows(
            self.rows.into_iter().map(Ok::<_, Infallible>),
            candidate.rows.into_iter().map(Ok::<_, Infallible>),
            self.level,
            fields,
            compare_input,
        ))
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::compare::DifferenceKind;

    const ROW: &str = r#"{"input":0,"fields":{"pc":42,"ram":1}}"#;
    const OTHER: &str = r#"{"input":1,"fields":{"pc":42,"ram":2}}"#;

    fn trace(level: &str, clock: &str, rows: &[&str]) -> Trace {
        let rows = rows.join(",");
        let document =
            format!(r#"{{"version":1,"level":"{level}","clock":"{clock}","rows":[{rows}]}}"#);
        Trace::from_json(document.as_bytes()).unwrap()
    }

    #[test]
    fn compare_only_selected_values_and_require_the_declared_level() {
        for unit in ["cycle", "instruction", "frame"] {
            let a = || trace(unit, "cpu/reset", &[ROW, ROW]);
            let b = || trace(unit, "cpu/reset", &[ROW, OTHER]);
            let level = Some(unit.parse().unwrap());
            assert_eq!(a().compare(b(), level, &["pc"], false), Ok(None));
            for fields in [&[][..], &["ram", "pc"]] {
                let d = a().compare(b(), None, fields, false).unwrap().unwrap();
                assert_eq!(
                    d.to_string(),
                    format!("{unit} 2: ram differs (reference 1, candidate 2) | inputs 0 vs 1")
                );
            }
            let d = a().compare(b(), level, &["pc"], true).unwrap().unwrap();
            assert_eq!(d.kind, DifferenceKind::Input);
            assert_eq!(d.frame, 2);
        }
    }

    #[test]
    fn a_selection_cannot_hide_missing_observations_or_early_termination() {
        let a = || trace("cycle", "cpu/reset", &[ROW, ROW]);
        let missing = trace(
            "cycle",
            "cpu/reset",
            &[ROW, r#"{"input":0,"fields":{"pc":42}}"#],
        );
        let d = missing
            .compare(a(), None, &["ram"], false)
            .unwrap()
            .unwrap();
        assert_eq!(
            d.to_string(),
            "cycle 2: ram differs (reference <missing>, candidate 1) | inputs 0 vs 0"
        );
        let d = a().compare(a(), None, &["typo"], false).unwrap().unwrap();
        assert!(
            d.to_string()
                .contains("required field \"typo\" missing from both rows")
        );
        let short = trace("cycle", "cpu/reset", &[ROW]);
        let d = a().compare(short, None, &["pc"], false).unwrap().unwrap();
        assert_eq!(
            d.to_string(),
            "cycle 2: candidate trace ended early | inputs 0 vs <missing>"
        );
    }

    #[test]
    fn level_and_clock_must_match_even_if_every_row_matches() {
        let a = || trace("cycle", "cpu/reset", &[ROW]);
        let instruction = trace("instruction", "cpu/reset", &[ROW]);
        let other = trace("cycle", "ppu/reset", &[ROW]);
        assert!(a().compare(instruction, None, &[], false).is_err());
        assert!(a().compare(other, None, &[], false).is_err());
        assert!(a().compare(a(), Some(Level::Frame), &[], false).is_err());
        let legacy = || Trace::from_json(format!(" [{ROW}]").as_bytes()).unwrap();
        assert_eq!(
            legacy().compare(legacy(), Some(Level::Frame), &[], false),
            Ok(None)
        );
        assert!(
            legacy()
                .compare(legacy(), Some(Level::Cycle), &[], false)
                .is_err()
        );
        let frame = trace("frame", "cpu/reset", &[ROW]);
        assert!(legacy().compare(frame, None, &[], false).is_err());
    }

    #[test]
    fn a_required_clock_excludes_legacy_or_wrong_origins() {
        let cycle = trace("cycle", "cpu/reset", &[ROW]);
        assert_eq!(cycle.clock(), Some("cpu/reset"));
        assert_eq!(cycle.require_clock("cpu/reset"), Ok(()));
        for name in ["", "cpu/reset ", "cpu/RESET", "cpu/boot", "cpu/\nreset"] {
            assert!(cycle.require_clock(name).is_err());
        }
        let legacy = Trace::from_json(format!("[{ROW}]").as_bytes()).unwrap();
        assert_eq!(legacy.clock(), None);
        assert!(
            legacy
                .require_clock("cpu/reset")
                .unwrap_err()
                .contains("undeclared")
        );
        let named = trace("frame", "<legacy array>", &[ROW]);
        let cause = named.compare(legacy, None, &[], false).unwrap_err();
        assert!(cause.contains("undeclared"));
        assert!(cause.contains(r#""<legacy array>""#));
    }

    #[test]
    fn validate_the_scope_before_comparing_values() {
        let a = || trace("instruction", "cpu/reset", &[ROW]);
        let b = || trace("instruction", "cpu/reset", &[OTHER]);
        for fields in [&["pc", "pc"][..], &[""], &[" pc"], &["pc "], &["x\ny"]] {
            assert!(a().compare(b(), None, fields, true).is_err());
        }
        let first = a().compare(b(), None, &["ram"], true).unwrap().unwrap();
        assert_eq!(first.kind, DifferenceKind::Input);
        assert_eq!(
            first.to_string(),
            "instruction 1: input differs | inputs 0 vs 1"
        );
    }

    #[test]
    fn exact_fields_never_coerce_or_round_a_value() {
        let sample = |x: &str| {
            let row = format!(r#"{{"input":0,"fields":{{"x":{x}}}}}"#);
            trace("cycle", "cpu/reset", &[&row])
        };
        for (a, b) in [
            ("18446744073709551614", "18446744073709551615"),
            ("-9223372036854775808", "-9223372036854775807"),
            ("null", r#""null""#),
            ("false", "0"),
        ] {
            let diff = sample(a)
                .compare(sample(b), None, &["x"], false)
                .unwrap()
                .unwrap();
            assert_eq!(
                diff.to_string(),
                format!("cycle 1: x differs (reference {a}, candidate {b}) | inputs 0 vs 0")
            );
        }
    }

    #[test]
    fn refuse_empty_or_ambiguous_traces() {
        let valid =
            format!(r#"{{"version":1,"level":"cycle","clock":"cpu/reset","rows":[{ROW}]}}"#);
        for invalid in [
            "[]".into(),
            valid.replace(ROW, ""),
            valid.replace("cpu/reset", " "),
            valid.replace("cpu/reset", " cpu/reset"),
            valid.replace("cpu/reset", r"cpu/\nreset"),
            valid.replace("cpu/reset", "cpu/reset "),
            valid.replace("cpu/reset", r"cpu/\u0000reset"),
            valid.replace("42", "18446744073709551616"),
            valid.replace("42", "-9223372036854775809"),
            valid.replace("cycle", "tick"),
            valid.replace(r#""cycle""#, r#"{"cycle":null}"#),
            valid.replace("version\":1", "version\":2"),
            valid.replace(r#""level":"cycle","#, ""),
            valid.replace(r#""level":"cycle","#, r#""level":"cycle","level":"frame","#),
            valid.replace("clock", "unknown"),
            valid.replace(r#""pc":42"#, r#""pc":42,"pc":0"#),
        ] {
            assert!(Trace::from_json(invalid.as_bytes()).is_err(), "{invalid}");
        }
    }
}
