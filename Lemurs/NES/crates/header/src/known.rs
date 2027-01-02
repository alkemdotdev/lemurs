//! A list of known images, for the cases that no run can settle.
//!
//! Each line holds digests and header fields. It names no game and holds nothing
//! from a ROM.
use crate::image::{HEADER, Header};
use sha2::{Digest, Sha256};
use std::{collections::HashMap, fmt::Write as _};
use thiserror::Error;

#[derive(Debug, Error)]
pub enum Error {
    #[error("line {0}: expected four hexadecimal fields")]
    Line(usize),
    #[error("cannot read the DAT file: {0}")]
    Dat(#[from] roxmltree::Error),
}

/// What identifies one image: the CRC-32 and the length of everything after the
/// header, then the start of the SHA-256 of header and contents together.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
struct Entry {
    header: [u8; HEADER],
    seal: [u8; 8],
}

#[derive(Clone, Debug, Default)]
pub struct Known(HashMap<(u32, u32), Entry>);

fn seal(header: &[u8; HEADER], contents: &[u8]) -> [u8; 8] {
    let digest = Sha256::new()
        .chain_update(header)
        .chain_update(contents)
        .finalize();
    *digest.first_chunk().expect("a digest has 32 bytes")
}

/// The CRC-32 of the contents alone, from the one of a file with this header.
fn crc_without_header(file: u32, header: &[u8], length: u64) -> u32 {
    // A CRC is linear, so the header's share moves by the length behind it.
    let mut front = crc32fast::Hasher::new();
    front.update(header);
    front.combine(&crc32fast::Hasher::new_with_initial_len(0, length));
    front.finalize() ^ file
}

fn bytes<const N: usize>(text: &str) -> Option<[u8; N]> {
    let digits: Vec<u8> = text.bytes().filter(|b| !b.is_ascii_whitespace()).collect();
    let (pairs, []) = digits.as_chunks::<2>() else {
        return None;
    };
    let value = |pair: &[u8; 2]| u8::from_str_radix(str::from_utf8(pair).ok()?, 16).ok();
    pairs
        .iter()
        .map(value)
        .collect::<Option<Vec<u8>>>()?
        .try_into()
        .ok()
}

impl Known {
    pub fn len(&self) -> usize {
        self.0.len()
    }

    pub fn is_empty(&self) -> bool {
        self.0.is_empty()
    }

    /// Add an image whose header is right.
    pub fn add(&mut self, image: &[u8]) -> bool {
        let Some((header, contents)) = image.split_first_chunk::<HEADER>() else {
            return false;
        };
        let key = (crc32fast::hash(contents), contents.len() as u32);
        let entry = Entry {
            header: *header,
            seal: seal(header, contents),
        };
        self.0.insert(key, entry).is_none()
    }

    /// Read the entries of a No-Intro DAT file with headers. Its digests cover the
    /// header too, so each one has to be taken apart.
    pub fn add_dat(&mut self, text: &str) -> Result<usize, Error> {
        let options = roxmltree::ParsingOptions {
            allow_dtd: true,
            ..Default::default()
        };
        let document = roxmltree::Document::parse_with_options(text, options)?;
        let before = self.len();
        for rom in document
            .descendants()
            .filter(|node| node.has_tag_name("rom"))
        {
            let entry = (|| {
                let size: u32 = rom.attribute("size")?.parse().ok()?;
                let header = bytes::<HEADER>(rom.attribute("header")?)?;
                let file = u32::from_be_bytes(bytes(rom.attribute("crc")?)?);
                let digest = bytes::<32>(rom.attribute("sha256")?)?;
                let length = size.checked_sub(HEADER as u32)?;
                let crc = crc_without_header(file, &header, length.into());
                Some((
                    (crc, length),
                    Entry {
                        header,
                        seal: *digest.first_chunk()?,
                    },
                ))
            })();
            self.0.extend(entry);
        }
        Ok(self.len() - before)
    }

    /// The header of a known image with these contents. Data after the last chip
    /// does not matter.
    pub fn find(&self, contents: &[u8], claimed: &Header) -> Option<Header> {
        let size = claimed.start() - HEADER + claimed.program + claimed.patterns;
        let skip = claimed.start() - HEADER;
        let whole = [
            contents,
            contents.get(..size)?,
            contents.get(skip..)?,
            contents.get(skip..size)?,
        ];
        whole.into_iter().find_map(|part| {
            let entry = self.0.get(&(crc32fast::hash(part), part.len() as u32))?;
            let same = seal(&entry.header, part) == entry.seal;
            same.then(|| Header::parse(&entry.header).ok())?
        })
    }

    /// One line for each image, in a fixed order.
    pub fn to_text(&self) -> String {
        let mut entries: Vec<_> = self.0.iter().collect();
        entries.sort_unstable_by_key(|(key, _)| **key);
        let mut text = String::new();
        for ((crc, length), entry) in entries {
            let hex = |bytes: &[u8]| bytes.iter().map(|b| format!("{b:02x}")).collect::<String>();
            let (header, seal) = (hex(&entry.header), hex(&entry.seal));
            writeln!(text, "{crc:08x} {length:x} {header} {seal}").expect("write to a string");
        }
        text
    }

    pub fn from_text(text: &str) -> Result<Self, Error> {
        let parse = |line: &str| {
            let mut fields = line.split_whitespace();
            let crc = u32::from_str_radix(fields.next()?, 16).ok()?;
            let length = u32::from_str_radix(fields.next()?, 16).ok()?;
            let entry = Entry {
                header: bytes(fields.next()?)?,
                seal: bytes(fields.next()?)?,
            };
            fields.next().is_none().then_some(((crc, length), entry))
        };
        let lines = text.lines().enumerate();
        lines
            .map(|(i, line)| parse(line).ok_or(Error::Line(i + 1)))
            .collect::<Result<_, _>>()
            .map(Self)
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn image(mapper: u8) -> Vec<u8> {
        let mut image = b"NES\x1a\x01\x01".to_vec();
        image.extend([mapper << 4, 8, 0, 0, 0, 0, 0, 0, 0, 0]);
        image.extend((0..24576u32).map(|i| (i * 7 + i / 256) as u8));
        image
    }

    #[test]
    fn finds_contents_behind_another_header_and_before_a_title() {
        let mut known = Known::default();
        assert!(known.add(&image(3)));
        let mut old = image(0);
        old[7] = 0;
        old.extend([0x41; 128]);
        let claimed = Header::parse(&old).unwrap();
        let found = known.find(&old[16..], &claimed).unwrap();
        assert_eq!(found.board.mapper, 3);
        old[5000] ^= 1;
        assert_eq!(known.find(&old[16..], &claimed), None);
    }

    #[test]
    fn a_dat_entry_equals_the_entry_from_the_file() {
        let image = image(3);
        let hex = |bytes: &[u8]| {
            bytes
                .iter()
                .map(|b| format!("{b:02X} "))
                .collect::<String>()
        };
        let sha: [u8; 32] = Sha256::digest(&image).into();
        let dat = format!(
            r#"<datafile><game><rom size="{}" crc="{:08x}" sha256="{}" header="{}"/></game></datafile>"#,
            image.len(),
            crc32fast::hash(&image),
            hex(&sha).replace(' ', ""),
            hex(&image[..16]).trim()
        );
        let (mut a, mut b) = (Known::default(), Known::default());
        assert_eq!(a.add_dat(&dat).unwrap(), 1);
        b.add(&image);
        assert_eq!(a.to_text(), b.to_text());
    }

    #[test]
    fn text_survives_a_round_trip_and_a_bad_line_has_a_number() {
        let mut known = Known::default();
        known.add(&image(1));
        known.add(&image(2));
        let text = known.to_text();
        // Equal contents have one answer.
        assert_eq!(text.lines().count(), 1);
        assert_eq!(Known::from_text(&text).unwrap().to_text(), text);
        let bad = format!("{text}12 zz\n");
        assert_eq!(
            Known::from_text(&bad).unwrap_err().to_string(),
            "line 2: expected four hexadecimal fields"
        );
    }
}
