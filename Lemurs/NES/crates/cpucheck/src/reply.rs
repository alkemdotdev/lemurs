//! Decimal reply rows from Lemurs.Hardware.MOS6502.Oracle. Parse once per batch.
use super::{State, Step};
use ariadne::{Config, IndexType, Label, Report, ReportKind, Source};
use chumsky::prelude::*;

type Error<'a> = extra::Err<Rich<'a, char>>;

/// Accumulate the digits once. A row contains dozens of fields, all at most 16 bits.
fn number<'a, T: TryFrom<u32>>(name: &'static str) -> impl Parser<'a, &'a str, T, Error<'a>> {
    custom(move |input| {
        let start = input.cursor();
        let mut value = 0u32;
        while let Some(c @ '0'..='9') = input.peek() {
            input.skip();
            value = value * 10 + (c as u32 - '0' as u32);
            if value > u16::MAX.into() {
                break;
            }
        }
        let span: SimpleSpan = input.span_since(&start);
        if span.start == span.end {
            return Err(Rich::custom(span, format!("expected {name}")));
        }
        T::try_from(value).map_err(|_| Rich::custom(span, format!("{name} out of range")))
    })
}

fn step<'a>() -> impl Parser<'a, &'a str, Step, Error<'a>> {
    let field = |name| number::<u8>(name).then_ignore(just(' '));
    let address = || number::<u16>("address").then_ignore(just(' '));
    let flag = |name| one_of("01").labelled(name).map(|c| c == '1');
    let state = group((
        number::<u16>("PC").then_ignore(just(' ')),
        field("S"),
        field("A"),
        field("X"),
        field("Y"),
        field("P"),
    ))
    .map(|(pc, s, a, x, y, p)| State { pc, s, a, x, y, p });
    let cycle =
        group((address(), field("bus byte"), flag("bus direction 0 or 1"))).then_ignore(just(' '));
    let memory = address().then(number::<u8>("post-step RAM byte"));
    // Look ahead at delimiters instead of constructing speculative errors for every
    // successful row. Both sequences must contain the opcode fetch.
    let accesses = custom(move |input| {
        let mut bus = Vec::with_capacity(8);
        bus.push(input.parse(&cycle)?);
        while !matches!(input.peek(), Some('|') | None) {
            bus.push(input.parse(&cycle)?);
        }
        input.parse(just("| "))?;
        let mut post = Vec::with_capacity(bus.len());
        post.push(input.parse(&memory)?);
        while input.peek().is_some() {
            input.parse(just(' '))?;
            post.push(input.parse(&memory)?);
        }
        Ok((bus, post))
    });
    group((
        flag("halt flag 0 or 1").then_ignore(just(' ')),
        state,
        accesses,
    ))
    .map(|(halted, state, (bus, post))| Step {
        halted,
        state,
        bus,
        post,
    })
}

pub(super) fn parse(output: &str) -> anyhow::Result<Vec<Step>> {
    let parser = step();
    output
        .lines()
        .enumerate()
        .map(|(n, line)| {
            parser
                .parse(line)
                .into_result()
                .map_err(|errors| diagnostic(n, output, &errors[0]))
        })
        .collect()
}

#[cold]
fn diagnostic(index: usize, output: &str, error: &Rich<'_, char>) -> anyhow::Error {
    let offset = output
        .split_inclusive('\n')
        .take(index)
        .map(str::len)
        .sum::<usize>();
    let span = (
        "mos6502-oracle",
        offset + error.span().start..offset + error.span().end,
    );
    let mut report = Vec::new();
    Report::build(ReportKind::Error, span.clone())
        .with_config(
            Config::default()
                .with_color(false)
                .with_index_type(IndexType::Byte),
        )
        .with_message("invalid CPU reply")
        .with_label(Label::new(span).with_message(error.to_string()))
        .finish()
        .write(("mos6502-oracle", Source::from(output)), &mut report)
        .expect("writing to memory cannot fail");
    anyhow::anyhow!("{}", String::from_utf8_lossy(&report))
}

#[cfg(test)]
mod tests {
    use super::*;

    const VALID: &str = "1 65535 255 0 1 2 255 65535 0 0 12 255 1 | 65535 0 12 255";

    #[test]
    fn retains_halt_cycles_and_post_step_ram() {
        let rows = parse(&format!("{VALID}\r\n{VALID}\n")).unwrap();
        assert_eq!(rows.len(), 2);
        let first = &rows[0];
        assert!(first.halted);
        assert_eq!(first.state.pc, u16::MAX);
        assert_eq!(first.state.s, u8::MAX);
        assert_eq!(first.bus, [(65535, 0, false), (12, 255, true)]);
        assert_eq!(first.post, [(65535, 0), (12, 255)]);
    }

    #[test]
    fn points_to_the_invalid_register_in_a_later_row() {
        let bad = VALID.replacen("255", "256", 1);
        let error = parse(&format!("{VALID}\r\n{bad}")).unwrap_err().to_string();
        assert!(error.contains("mos6502-oracle:2:9"), "{error}");
        assert!(error.contains("S out of range"), "{error}");
    }

    #[test]
    fn rejects_missing_extra_or_oversized_fields() {
        for bad in [
            VALID.replace("65535", "65536"),
            VALID.replace("65535", "9999999999999999999999"),
            VALID.replace("12 255 1", "12 255 2"),
            VALID.replace("12 255 1", "12 255"),
            VALID.replace("12 255 1", "12 256 1"),
            VALID.replace(" | ", " "),
            VALID.replace("65535 0 12 255", ""),
            VALID.replace("65535 0 12 255", "65535 0 12"),
            VALID.replace("65535 0 12 255", "65535 0 12 256"),
            VALID.replace("65535 0 12 255", "65536 0"),
            VALID.replace("65535 0 12 255", "65535 0 garbage"),
        ] {
            assert!(parse(&bad).is_err(), "{bad}");
        }
    }
}
