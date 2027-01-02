//! The dot is measured against the reference median. The thin segment
//! spans the individual trials, so a noisy run stays visible in the export.
use super::{
    BASELINE, Comparison, Report, Timing, frames_per_second, name_and_version, relative, setup,
    status_label, xml,
};
use std::fmt::Write;

const HEADER: usize = 182;
const ROW: usize = 66;
const START: f64 = 284.0;
const END: f64 = 697.0;

// Signed log2 positions give every doubling the same width. Keep the
// labeled 1× line inside the plot even when all engines finish faster.
struct Scale {
    left: i32,
    right: i32,
    step: i32,
}

impl Scale {
    fn new(data: &Comparison<'_>) -> Self {
        let (mut left, mut right) = (-1, 1);
        for t in &data.measured {
            left = left.min((t.ratio * t.low / t.fps).log2().floor() as i32);
            right = right.max((t.ratio * t.high / t.fps).log2().ceil() as i32);
        }
        let step = ((right - left + 4) / 5).max(1);
        Self {
            left: left.div_euclid(step) * step,
            right: ((right + step - 1) / step) * step,
            step,
        }
    }
    fn x(&self, exponent: f64) -> f64 {
        START
            + (END - START) * (exponent - f64::from(self.left)) / f64::from(self.right - self.left)
    }
    fn grid(&self, body: &mut String, bottom: usize) {
        for i in (self.left..=self.right).step_by(self.step as usize) {
            let x = self.x(f64::from(i));
            let weight = if i == 0 { 2 } else { 1 };
            let color = if i == 0 { "#30221f" } else { "#b49a7b" };
            let label = match i {
                -8..=-1 => format!("1/{}×", 1u32 << (-i)),
                0..=9 => format!("{}×", 1u32 << i),
                _ => format!("2^{i}×"),
            };
            writeln!(
                body,
                r#"<text x="{x:.2}" y="161" text-anchor="middle">{label}</text>
<path d="M{x:.2} {HEADER}V{bottom}" stroke="{color}" stroke-width="{weight}"/>"#
            )
            .unwrap();
        }
    }
}

fn row(body: &mut String, t: &Timing<'_>, scale: &Scale, y: usize) {
    let (project, version) = name_and_version(&t.engine.name);
    let x = scale.x(t.ratio.log2());
    let lo = scale.x((t.ratio * t.low / t.fps).log2());
    let hi = scale.x((t.ratio * t.high / t.fps).log2());
    let baseline = scale.x(0.);
    let opacity = if (hi - lo) < 1. { 0 } else { 1 };
    let color = if t.engine.name == BASELINE {
        "#30221f"
    } else if t.ratio < 1. {
        "#8b3326"
    } else {
        "#214f50"
    };
    let name_y = if version.is_empty() { 8 } else { 1 };
    let font = if project.len() > 20 { 17 } else { 22 };
    let speed = frames_per_second(t.fps);
    let range = t.range();
    let ratio = relative(t.ratio);
    let fps_y = if range.is_empty() { 8 } else { 1 };
    writeln!(
        body,
        r##"<g transform="translate(0,{y})">
<title>{} · {} · {speed}</title>
<text x="34" y="{name_y}" font-size="{font}" font-weight="700">{}</text>
<text x="34" y="21" font-size="16" fill="#594135">{}</text>
<path d="M{baseline:.2} 0H{x:.2}" stroke="{color}" stroke-width="11"/>
<path d="M{lo:.2} -10v20m0 -10H{hi:.2}m0 -10v20" fill="none" stroke="#30221f" stroke-width="2.5" opacity="{opacity}"/>
<circle cx="{x:.2}" cy="0" r="8" fill="{color}" stroke="#f7e3c1" stroke-width="2"/>
<g text-anchor="end">
<text x="864" y="9" fill="{color}" font-size="26" font-weight="700">{}</text>
<text x="1086" y="{fps_y}" font-size="22" font-weight="700">{speed}</text>
<text x="1086" y="21" font-size="16" fill="#594135">{range}</text>
</g></g>"##,
        xml(&t.engine.name),
        xml(&ratio),
        xml(project),
        xml(version),
        xml(&ratio)
    )
    .unwrap();
}

// Untimed engines have the same name column as timed ones. There is no
// point on the speed scale for a missing result, even when it was a failure.
fn untimed_rows(body: &mut String, data: &Comparison<'_>, mut y: usize) -> usize {
    for e in &data.omitted {
        let (project, version) = name_and_version(&e.name);
        let offset = if version.is_empty() { 32 } else { 23 };
        let reason = e.reason.as_deref().expect("validated by Comparison");
        writeln!(
            body,
            r##"<g transform="translate(0,{y})">
<text x="34" y="{offset}" font-size="20" font-weight="700">{}</text>
<text x="34" y="42" font-size="16" fill="#594135">{}</text>
<text x="284" y="32" fill="#702e22" font-size="18" font-weight="700">{}</text>
<text x="456" y="32" font-size="17">{}</text>
<path d="M18 52H1102" stroke="#b49a7b"/>
</g>"##,
            xml(project),
            xml(version),
            status_label(e.status),
            xml(reason)
        )
        .unwrap();
        y += 52;
    }
    y + 10
}

pub(super) fn draw(title: &str, subtitle: &str, report: &Report, data: &Comparison<'_>) -> String {
    let mut body = String::new();
    let bottom = HEADER + ROW * data.measured.len();
    let scale = Scale::new(data);
    for (i, t) in data.measured.iter().enumerate() {
        let y = HEADER + i * ROW;
        if t.engine.name == BASELINE {
            writeln!(
                body,
                r##"<rect x="18" y="{y}" width="1084" height="{ROW}" fill="#edd6b4"/>"##
            )
            .unwrap();
        }
        writeln!(body, r##"<path d="M18 {y}H1102" stroke="#b49a7b"/>"##).unwrap();
    }
    scale.grid(&mut body, bottom);
    for (i, t) in data.measured.iter().enumerate() {
        row(&mut body, t, &scale, HEADER + i * ROW + ROW / 2);
    }
    writeln!(
        body,
        r##"<path d="M18 {bottom}H1102" stroke="#785946" stroke-width="2"/>"##
    )
    .unwrap();
    let footer = untimed_rows(&mut body, data, bottom);
    let host = setup(report);
    let (heading, guide) = if report.rounds == 1 {
        ("Speed", "Each dot shows the measured speed.")
    } else {
        (
            "Median and range",
            "The dot marks the median. The range covers the slowest to fastest trial.",
        )
    };
    sheet(&Sheet {
        title,
        subtitle,
        about: &format!("{guide} Equal distances show equal speed ratios."),
        columns: &format!(
            r#"<text x="34" y="161">Emulator</text>
<text x="864" y="161" text-anchor="end">vs. TetaNES</text>
<text x="1086" y="161" text-anchor="end">{heading}</text>"#
        ),
        body: &body,
        footer,
        host: &host,
        note: &format!("Log scale · {guide}"),
    })
}

/// The frame that every chart shares. The title sits on a dark sleeve, the data
/// on warm paper and the host in a dark footer.
pub(super) struct Sheet<'a> {
    pub title: &'a str,
    pub subtitle: &'a str,
    /// Ends the description for readers who cannot see the chart.
    pub about: &'a str,
    pub columns: &'a str,
    pub body: &'a str,
    /// Where the footer starts.
    pub footer: usize,
    pub host: &'a str,
    pub note: &'a str,
}

pub(super) fn sheet(sheet: &Sheet<'_>) -> String {
    let Sheet {
        about,
        columns,
        body,
        footer,
        note,
        ..
    } = *sheet;
    let h = footer + 76;
    let title_size = if sheet.title.chars().count() > 47 {
        30
    } else {
        34
    };
    let subtitle_size = if sheet.subtitle.chars().count() > 68 {
        20
    } else {
        22
    };
    let (title, subtitle, host) = (xml(sheet.title), xml(sheet.subtitle), xml(sheet.host));
    format!(
        r##"<svg xmlns="http://www.w3.org/2000/svg" width="1120" height="{h}" viewBox="0 0 1120 {h}" role="img" aria-labelledby="title desc" font-family="Chivo,Arial,sans-serif" font-size="19" fill="#30221f">
<title id="title">{title}</title>
<desc id="desc">{subtitle}. {host}. {about}</desc>
<rect width="1120" height="{h}" fill="#d7bf9e"/>
<path d="M0 0H1025V37Q1025 113 949 113H0Z" fill="#211b19"/>
<g fill="#f0d6ad">
<text x="34" y="49" font-size="{title_size}" font-family="Fraunces,Georgia,serif" font-weight="700">{title}</text>
<text x="34" y="91" font-size="{subtitle_size}">{subtitle}</text></g>
<g fill="none" stroke-width="5">
<path d="M0 113H949Q1025 113 1025 37V0" stroke="#c18f45"/>
<path d="M0 118H949Q1030 118 1030 37V0" stroke="#b46233"/>
<path d="M0 123H949Q1035 123 1035 37V0" stroke="#a54636"/>
<path d="M0 128H949Q1040 128 1040 37V0" stroke="#793f49"/>
<path d="M0 133H949Q1045 133 1045 37V0" stroke="#425f65"/></g>
<g font-weight="700">
{columns}
</g>
{body}
<g transform="translate(0,{footer})">
<rect width="1120" height="76" fill="#322826"/>
<text x="34" y="32" fill="#f0d6ad" font-weight="700">{host}</text>
<text x="34" y="58" fill="#f0d6ad" font-size="17">{note}</text>
</g>
</svg>
"##
    )
}
