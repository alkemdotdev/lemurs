//! Compare finite sequences of observations without running emulators.
use crate::trace::Level;
use serde::{Deserialize, Serialize};
use serde_json::Value;
use std::collections::{BTreeMap, BTreeSet};

/// An observation after one completed step. Input is raw caller-defined context.
#[derive(Clone, Debug, PartialEq, Serialize)]
pub struct Observation {
    pub input: Value,
    pub fields: BTreeMap<String, Value>,
}

// Serde's derived struct visitor also accepts positional arrays. Require an
// object first, then let the derive check for missing and duplicate keys.
impl<'de> Deserialize<'de> for Observation {
    fn deserialize<D: serde::Deserializer<'de>>(de: D) -> Result<Self, D::Error> {
        struct Row;
        impl<'de> serde::de::Visitor<'de> for Row {
            type Value = Observation;
            fn expecting(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
                f.write_str("an observation object with input and fields")
            }
            fn visit_map<M: serde::de::MapAccess<'de>>(
                self,
                entries: M,
            ) -> Result<Observation, M::Error> {
                #[derive(Deserialize)]
                #[serde(deny_unknown_fields)]
                struct Record {
                    #[serde(deserialize_with = "scalar")]
                    input: Value,
                    #[serde(deserialize_with = "unique_fields")]
                    fields: BTreeMap<String, Value>,
                }
                let row =
                    Record::deserialize(serde::de::value::MapAccessDeserializer::new(entries))?;
                Ok(Observation {
                    input: row.input,
                    fields: row.fields,
                })
            }
        }
        de.deserialize_map(Row)
    }
}

// Never accept a float, even when the decoder rounded a large integer to it.
// Reject composites at the opening delimiter, without building a nested Value.
fn scalar<'de, D: serde::Deserializer<'de>>(deserializer: D) -> Result<Value, D::Error> {
    struct Scalar;
    impl serde::de::Visitor<'_> for Scalar {
        type Value = Value;
        fn expecting(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
            f.write_str("an exact 64-bit integer, string, boolean or null")
        }
        fn visit_unit<E>(self) -> Result<Value, E> {
            Ok(Value::Null)
        }
        fn visit_bool<E>(self, v: bool) -> Result<Value, E> {
            Ok(v.into())
        }
        fn visit_str<E>(self, v: &str) -> Result<Value, E> {
            Ok(v.into())
        }
        fn visit_i64<E>(self, v: i64) -> Result<Value, E> {
            Ok(v.into())
        }
        fn visit_u64<E>(self, v: u64) -> Result<Value, E> {
            Ok(v.into())
        }
    }
    deserializer.deserialize_any(Scalar)
}

fn valid_name(name: &str) -> bool {
    !name.is_empty() && name.trim() == name && !name.contains(char::is_control)
}

/// Validate the requested field list before comparing a trace. An empty
/// list means all fields. Names are case sensitive and never normalized.
pub fn validate_fields(fields: &[&str]) -> Result<(), String> {
    let mut names = BTreeSet::new();
    for name in fields {
        if !valid_name(name) {
            return Err(format!("invalid observation field {name:?}"));
        }
        if !names.insert(name) {
            return Err(format!("duplicate observation field {name:?}"));
        }
    }
    Ok(())
}

fn unique_fields<'de, D: serde::Deserializer<'de>>(
    deserializer: D,
) -> Result<BTreeMap<String, Value>, D::Error> {
    struct Fields;
    impl<'de> serde::de::Visitor<'de> for Fields {
        type Value = BTreeMap<String, Value>;
        fn expecting(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
            f.write_str("an object with unique observation names")
        }
        fn visit_map<M: serde::de::MapAccess<'de>>(
            self,
            mut entries: M,
        ) -> Result<Self::Value, M::Error> {
            #[derive(Deserialize)]
            struct Scalar(#[serde(deserialize_with = "scalar")] Value);
            let mut fields = BTreeMap::new();
            while let Some(name) = entries.next_key::<String>()? {
                if !valid_name(&name) || fields.contains_key(&name) {
                    return Err(serde::de::Error::custom(format!(
                        "invalid or duplicate observation field {name:?}"
                    )));
                }
                fields.insert(name, entries.next_value::<Scalar>()?.0);
            }
            if fields.is_empty() {
                return Err(serde::de::Error::custom("no observation fields"));
            }
            Ok(fields)
        }
    }
    deserializer.deserialize_map(Fields)
}

/// A difference at a one-based step. Missing values are distinct from JSON null.
#[derive(Clone, Debug, PartialEq)]
pub struct Difference {
    pub level: Level,
    /// One-based row number in the declared unit. Always frames for `first_difference`.
    pub frame: u64,
    pub reference_input: Option<Value>,
    pub candidate_input: Option<Value>,
    pub kind: DifferenceKind,
}

#[derive(Clone, Debug, PartialEq)]
pub enum DifferenceKind {
    Input,
    Field {
        name: String,
        reference: Option<Value>,
        candidate: Option<Value>,
    },
    Length {
        reference_present: bool,
        candidate_present: bool,
    },
    Error {
        reference: Option<String>,
        candidate: Option<String>,
    },
}

/// Return the first difference in frame order and then field-name order.
/// An empty selection compares all fields present on either side. Inputs are
/// reported as context, not compared unless also included as a field.
pub fn first_difference<R, C, RE, CE>(
    reference: R,
    candidate: C,
    fields: &[&str],
) -> Option<Difference>
where
    R: IntoIterator<Item = Result<Observation, RE>>,
    C: IntoIterator<Item = Result<Observation, CE>>,
    RE: std::fmt::Display,
    CE: std::fmt::Display,
{
    compare_rows(reference, candidate, Level::Frame, fields, false)
}

pub(crate) fn compare_rows<RE: std::fmt::Display, CE: std::fmt::Display>(
    reference: impl IntoIterator<Item = Result<Observation, RE>>,
    candidate: impl IntoIterator<Item = Result<Observation, CE>>,
    level: Level,
    fields: &[&str],
    compare_input: bool,
) -> Option<Difference> {
    let selected: BTreeSet<_> = fields.iter().copied().collect();
    let mismatch = first_difference_by(reference, candidate, |a, b| {
        if compare_input && a.input != b.input {
            return Some(DifferenceKind::Input);
        }
        let difference = |name: &str| {
            let (left, right) = (a.fields.get(name), b.fields.get(name));
            // Missing from both rows is a bad selection. JSON null is a value.
            (left != right || left.is_none()).then(|| DifferenceKind::Field {
                name: name.to_owned(),
                reference: left.cloned(),
                candidate: right.cloned(),
            })
        };
        if selected.is_empty() {
            // Choose the same field regardless of key order on disk.
            let name = a
                .fields
                .keys()
                .chain(b.fields.keys())
                .filter(|&k| a.fields.get(k) != b.fields.get(k))
                .min()?;
            difference(name)
        } else {
            selected.iter().find_map(|key| difference(key))
        }
    })?;
    let kind = match mismatch.kind {
        TypedDifferenceKind::Fields(d) => d,
        TypedDifferenceKind::Length => DifferenceKind::Length {
            reference_present: mismatch.reference.is_some(),
            candidate_present: mismatch.candidate.is_some(),
        },
        TypedDifferenceKind::Error {
            reference,
            candidate,
        } => DifferenceKind::Error {
            reference: reference.map(|e| e.to_string()),
            candidate: candidate.map(|e| e.to_string()),
        },
    };
    Some(Difference {
        level,
        frame: mismatch.frame,
        reference_input: mismatch.reference.map(|row| row.input),
        candidate_input: mismatch.candidate.map(|row| row.input),
        kind,
    })
}

impl std::fmt::Display for Difference {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        let show = |v: &Option<Value>| {
            v.as_ref()
                .map(Value::to_string)
                .unwrap_or_else(|| "<missing>".into())
        };
        write!(f, "{} {}: ", self.level, self.frame)?;
        match &self.kind {
            DifferenceKind::Input => write!(f, "input differs")?,
            DifferenceKind::Field {
                name,
                reference: None,
                candidate: None,
            } => write!(f, "required field {name:?} missing from both rows")?,
            DifferenceKind::Field {
                name,
                reference,
                candidate,
            } => write!(
                f,
                "{} differs (reference {}, candidate {})",
                name.escape_debug(),
                show(reference),
                show(candidate)
            )?,
            DifferenceKind::Length {
                reference_present, ..
            } => write!(
                f,
                "{} trace ended early",
                if *reference_present {
                    "candidate"
                } else {
                    "reference"
                }
            )?,
            DifferenceKind::Error {
                reference,
                candidate,
            } => {
                if let Some(e) = reference {
                    write!(f, "reference error: {e} ")?
                }
                if let Some(e) = candidate {
                    write!(f, "candidate error: {e}")?
                }
            }
        }
        write!(
            f,
            " | inputs {} vs {}",
            show(&self.reference_input),
            show(&self.candidate_input)
        )
    }
}

/// A typed mismatch; successful rows are retained for input and value context.
#[derive(Debug, PartialEq)]
pub struct TypedDifference<R, C, D, RE, CE> {
    pub frame: u64,
    pub reference: Option<R>,
    pub candidate: Option<C>,
    pub kind: TypedDifferenceKind<D, RE, CE>,
}
#[derive(Debug, PartialEq)]
pub enum TypedDifferenceKind<D, RE, CE> {
    Fields(D),
    Length,
    Error {
        reference: Option<RE>,
        candidate: Option<CE>,
    },
}

/// Compare native rows without JSON conversion or per-frame allocation.
/// The callback selects fields and returns a caller-defined description of the
/// first differing field. Input can be retained in each row as context.
pub fn first_difference_by<R, C, RE, CE, D>(
    reference: impl IntoIterator<Item = Result<R, RE>>,
    candidate: impl IntoIterator<Item = Result<C, CE>>,
    mut compare: impl FnMut(&R, &C) -> Option<D>,
) -> Option<TypedDifference<R, C, D, RE, CE>> {
    let mut reference = reference.into_iter();
    let mut candidate = candidate.into_iter();
    let mut frame = 0_u64;
    loop {
        let (r, c) = (reference.next(), candidate.next());
        if r.is_none() && c.is_none() {
            return None;
        }
        frame = frame.checked_add(1).expect("trace exceeds u64 frames");
        let (r, re) = match r {
            Some(Ok(v)) => (Some(v), None),
            Some(Err(e)) => (None, Some(e)),
            None => (None, None),
        };
        let (c, ce) = match c {
            Some(Ok(v)) => (Some(v), None),
            Some(Err(e)) => (None, Some(e)),
            None => (None, None),
        };
        let kind = if re.is_some() || ce.is_some() {
            Some(TypedDifferenceKind::Error {
                reference: re,
                candidate: ce,
            })
        } else if let (Some(r), Some(c)) = (&r, &c) {
            compare(r, c).map(TypedDifferenceKind::Fields)
        } else {
            Some(TypedDifferenceKind::Length)
        };
        if let Some(kind) = kind {
            return Some(TypedDifference {
                frame,
                reference: r,
                candidate: c,
                kind,
            });
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::json;
    use std::convert::Infallible;
    fn row(input: u8, x: u8, y: u8) -> Observation {
        Observation {
            input: json!(input),
            fields: BTreeMap::from([("x".into(), json!(x)), ("y".into(), json!(y))]),
        }
    }
    fn rows(v: Vec<Observation>) -> impl Iterator<Item = Result<Observation, Infallible>> {
        v.into_iter().map(Ok)
    }
    #[test]
    fn selected_fields_and_input_context() {
        let a = vec![row(0, 1, 2), row(0, 3, 4)];
        let b = vec![row(128, 1, 9), row(128, 5, 4)];
        let d = first_difference(rows(a.clone()), rows(b.clone()), &["x"]).unwrap();
        assert_eq!(d.frame, 2);
        assert_eq!(
            (d.reference_input, d.candidate_input),
            (Some(json!(0)), Some(json!(128)))
        );
        assert_eq!(
            d.kind,
            DifferenceKind::Field {
                name: "x".into(),
                reference: Some(json!(3)),
                candidate: Some(json!(5))
            }
        );
        assert_eq!(
            first_difference(rows(a.clone()), rows(b.clone()), &[])
                .unwrap()
                .frame,
            1
        );
        assert!(first_difference(rows(a.clone()), rows(a), &[]).is_none());
        assert!(matches!(
            first_difference(rows(b.clone()), rows(b), &["absent"])
                .unwrap()
                .kind,
            DifferenceKind::Field {
                reference: None,
                candidate: None,
                ..
            }
        ));
    }
    #[test]
    fn length_and_errors_are_not_matches() {
        let d = first_difference(rows(vec![row(0, 0, 0)]), rows(vec![]), &[]).unwrap();
        assert_eq!(d.frame, 1);
        assert!(matches!(
            d.kind,
            DifferenceKind::Length {
                reference_present: true,
                candidate_present: false
            }
        ));
        let d = first_difference(
            [Ok(row(0, 0, 0)), Err("broken")],
            [Ok::<_, &str>(row(0, 0, 0)), Ok(row(1, 0, 0))],
            &[],
        )
        .unwrap();
        assert_eq!(d.frame, 2);
        assert!(matches!(
            d.kind,
            DifferenceKind::Error {
                reference: Some(_),
                candidate: None
            }
        ));
    }
    #[test]
    fn native_rows_can_compare_without_serialization() {
        let a = [Ok::<_, &str>((0, 1)), Ok((0, 2))];
        let b = [Ok::<_, &str>((128, 1)), Ok((128, 3))];
        let d = first_difference_by(a, b, |r, c| (r.1 != c.1).then_some(("position", r.1, c.1)))
            .unwrap();
        assert_eq!(d.frame, 2);
        assert_eq!(d.reference, Some((0, 2)));
        assert_eq!(d.kind, TypedDifferenceKind::Fields(("position", 2, 3)));
    }
}

#[cfg(test)]
mod regression {
    use super::*;
    use serde_json::json;
    use std::convert::Infallible;
    #[test]
    fn saved_rows_reject_rounded_numbers_and_ambiguous_keys() {
        for fields in [
            r#"{"x":-9223372036854775809}"#,
            r#"{"x":1,"\u0078":1}"#,
            r#"{"x":1e3}"#,
            r#"{"x":[0]}"#,
            r#"{"x":{"a":1}}"#,
            r#"{" x":1}"#,
            r#"{"x\ny":1}"#,
            r#"{"x":18446744073709551616}"#,
            r#"{"x":1,"x":2}"#,
            r#"{"x":0.5}"#,
            "{}",
        ] {
            let row = format!(r#"{{"input":0,"fields":{fields}}}"#);
            assert!(
                serde_json::from_str::<Observation>(&row).is_err(),
                "{fields}"
            );
        }
        let row: Observation =
            serde_json::from_str(r#"{"input":0,"fields":{"x":18446744073709551615}}"#).unwrap();
        assert_eq!(row.fields["x"].as_u64(), Some(u64::MAX));
    }

    #[test]
    fn rows_require_named_unique_members_and_a_scalar_input() {
        for row in [
            r#"[0,{"x":1}]"#,
            r#"{"input":0,"input":1,"fields":{"x":1}}"#,
            r#"{"input":0,"fields":{"x":1},"fields":{"x":1}}"#,
            r#"{"input":18446744073709551616,"fields":{"x":1}}"#,
            r#"{"input":[0],"fields":{"x":1}}"#,
            r#"{"input":0,"fields":{"x":1},"unrecognized":true}"#,
            r#"{"fields":{"x":1}}"#,
        ] {
            assert!(serde_json::from_str::<Observation>(row).is_err(), "{row}");
        }
        let row: Observation = serde_json::from_str(
            r#"{"fields":{"x":-9223372036854775808,"jump":false,"msg":"ok","y":null},"input":null}"#,
        ).unwrap();
        assert_eq!(row.fields["x"].as_i64(), Some(i64::MIN));
        assert_eq!(row.fields["jump"], false);
        assert_eq!(row.fields["msg"], "ok");
        assert_eq!(row.fields["y"], Value::Null);
        assert_eq!(row.input, Value::Null);
    }
    #[test]
    fn every_requested_name_is_distinct_and_unambiguous() {
        for fields in [&["x", "x"], &["", "x"], &["a", " b"], &["x", "y\nz"]] {
            assert!(validate_fields(fields).is_err());
        }
        assert!(validate_fields(&[]).is_ok());
        assert!(validate_fields(&["X", "x", "delta x"]).is_ok());
    }

    #[test]
    fn compare_both_key_sets_in_name_order_without_coercion() {
        let sample =
            |json: &str| Ok::<Observation, Infallible>(serde_json::from_str(json).unwrap());
        let a = r#"{"input":0,"fields":{"z":1,"q":2}}"#;
        let b = r#"{"input":1,"fields":{"z":2,"a":0,"q":"2"}}"#;
        for (left, right) in [(a, b), (b, a)] {
            let d = first_difference([sample(left)], [sample(right)], &[]).unwrap();
            assert!(matches!(d.kind, DifferenceKind::Field {name, ..} if name=="a"));
            let d = first_difference([sample(left)], [sample(right)], &["z", "q"]).unwrap();
            assert!(matches!(d.kind, DifferenceKind::Field {name, ..} if name=="q"));
        }
    }

    #[test]
    fn a_present_null_differs_from_a_missing_field() {
        let a = Observation {
            input: json!(0),
            fields: BTreeMap::from([("x".into(), Value::Null)]),
        };
        let b = Observation {
            input: json!(128),
            fields: BTreeMap::new(),
        };
        let d = first_difference([Ok::<_, Infallible>(a)], [Ok::<_, Infallible>(b)], &[]).unwrap();
        assert_eq!(
            d.to_string(),
            "frame 1: x differs (reference null, candidate <missing>) | inputs 0 vs 128"
        );
    }
    #[test]
    fn return_at_the_first_difference_without_reading_a_later_error() {
        let mut source = [Ok::<_, &str>(1), Err("later")].into_iter();
        let mut candidate = [Ok::<_, &str>(0), Ok(2)].into_iter();
        let difference =
            first_difference_by(&mut source, &mut candidate, |a, b| (a != b).then_some(()));
        assert_eq!(difference.unwrap().frame, 1);
        assert_eq!(source.next(), Some(Err("later")));
        assert_eq!(candidate.next(), Some(Ok(2)));
    }
}
