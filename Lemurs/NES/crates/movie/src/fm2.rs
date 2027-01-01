//! FCEUX version 3, standard pads only. Binary and text logs share a header.
//! See <https://fceux.com/web/help/fm2.html>.

pub use crate::checksum::parse_checksum;
use crate::{Frame, MAX_BYTES, MAX_FRAMES, MAX_HEADER_BYTES, MAX_HEADERS, Movie, Region};
use std::{collections::HashSet, io::Write};
use uuid::Uuid;

/// Parse a complete FM2. A declared length must cover the entire input log.
/// Reject embedded saves and project trailers rather than losing their data.
pub fn decode(bytes: &[u8]) -> Result<Movie, String> {
    if bytes.len() > MAX_BYTES {
        return Err(format!("FM2 exceeds {MAX_BYTES} bytes"));
    }
    let offset = bytes
        .windows(2)
        .position(|w| w == b"\n|")
        .ok_or("FM2: missing input log")?
        + 1;
    // Allow structural fields, CRLF and the extra "comment " on author rows.
    if offset > MAX_HEADER_BYTES + 12 * MAX_HEADERS + 1024 {
        return Err("FM2: header too large".into());
    }
    let (raw_header, log) = bytes.split_at(offset);
    let text = std::str::from_utf8(raw_header).map_err(|e| format!("FM2 header: {e}"))?;
    let mut lines = text.lines();
    if lines.next() != Some("version 3") {
        return Err("FM2 line 1: expected version 3".into());
    }

    let mut region = Region::Ntsc;
    let mut ports = [None; 2];
    let mut binary = false;
    let mut length = None;
    let mut headers = Vec::new();
    let mut seen = HashSet::from(["version"]);
    for (i, line) in lines.enumerate() {
        let n = i + 2;
        // FCEUX checks for a pipe before parsing the current header field.
        // After binary 1, the first pipe must start the log on its own line.
        if binary && line.contains('|') {
            return Err(format!("FM2 line {n}: early binary delimiter in header"));
        }
        let (key, value) = line
            .split_once(' ')
            .ok_or_else(|| format!("FM2 line {n}: expected key and value"))?;
        if !matches!(key, "comment" | "subtitle") && !seen.insert(key) {
            return Err(format!("FM2 line {n}: duplicate {key}"));
        }
        let flag = || match value {
            "0" => Ok(false),
            "1" => Ok(true),
            _ => Err(format!("FM2 line {n}: expected 0 or 1 for {key}")),
        };
        match key {
            "palFlag" => {
                if flag()? {
                    region = Region::Pal;
                }
            }
            "binary" => binary = flag()?,
            "port0" => ports[0] = Some(flag()?),
            "port1" => ports[1] = Some(flag()?),
            "port2" | "fourscore" | "FDS" | "microphone" if value == "0" => (),
            "port2" | "fourscore" | "FDS" | "microphone" | "savestate" | "saveram" => {
                return Err(format!("FM2 line {n}: unsupported {key}"));
            }
            "author" => return Err(format!("FM2 line {n}: use comment author")),
            "length" => {
                let count = value
                    .parse::<i32>()
                    .map_err(|_| format!("FM2 line {n}: invalid length"))?;
                if count >= 0 {
                    length = Some(count as usize);
                }
            }
            _ => {
                if headers.len() >= MAX_HEADERS {
                    return Err(format!("FM2 line {n}: too many headers"));
                }
                let (key, value) = match (key, value.strip_prefix("author ")) {
                    ("comment", Some(author)) => ("author", author),
                    _ => (key, value),
                };
                headers.push((key.to_owned(), value.to_owned()));
            }
        }
    }
    let [Some(first), Some(second)] = ports else {
        return Err("FM2: port0 and port1 are required".into());
    };
    if !seen.contains("port2") {
        return Err("FM2: missing port2".into());
    }
    let ports = [first, second];
    validate_headers(&headers, true)?;
    let frames = if binary {
        binary_log(&log[1..], ports)?
    } else {
        text_log(log, ports)?
    };
    if let Some(expected) = length
        && expected != frames.len()
    {
        return Err(format!(
            "FM2 length: expected {expected} frames, got {}",
            frames.len()
        ));
    }
    let movie = Movie {
        region,
        ports,
        headers,
        frames,
    };
    movie.validate()?;
    Ok(movie)
}

fn text_log(log: &[u8], ports: [bool; 2]) -> Result<Vec<Frame>, String> {
    let text = std::str::from_utf8(log).map_err(|e| format!("FM2 input: {e}"))?;
    let mut frames = Vec::new();
    for (i, row) in text.lines().enumerate() {
        if i >= MAX_FRAMES {
            return Err(format!("FM2 exceeds {MAX_FRAMES} frames"));
        }
        let invalid = || format!("FM2 frame {i}: expected |commands|port0|port1||");
        let body = row
            .strip_prefix('|')
            .and_then(|s| s.strip_suffix("||"))
            .ok_or_else(invalid)?;
        let (command, pads_text) = body.split_once('|').ok_or_else(invalid)?;
        let (p1, p2) = pads_text.split_once('|').ok_or_else(invalid)?;
        if p2.contains('|') {
            return Err(invalid());
        }
        let commands = command
            .parse::<u8>()
            .ok()
            .filter(|_| command.bytes().all(|b| b.is_ascii_digit()))
            .ok_or_else(|| format!("FM2 frame {i}: invalid command byte"))?;
        let mut pads = [0; 2];
        for (port, field) in [p1, p2].into_iter().enumerate() {
            let width = if ports[port] { 8 } else { 0 };
            if field.len() != width || !field.bytes().all(|b| (32..=126).contains(&b)) {
                return Err(format!(
                    "FM2 frame {i}, port {port}: expected {width} printable ASCII columns"
                ));
            }
            // FCEUX reads columns by position. Only a dot or a space releases a button.
            for byte in field.bytes() {
                pads[port] = (pads[port] << 1) | u8::from(!matches!(byte, b' ' | b'.'));
            }
        }
        frames.push(Frame { commands, pads });
    }
    Ok(frames)
}

fn binary_log(log: &[u8], ports: [bool; 2]) -> Result<Vec<Frame>, String> {
    let width = 1 + usize::from(ports[0]) + usize::from(ports[1]);
    if !log.len().is_multiple_of(width) {
        return Err(format!(
            "FM2 frame {}: truncated {width}-byte record",
            log.len() / width
        ));
    }
    if log.len() / width > MAX_FRAMES {
        return Err(format!("FM2 exceeds {MAX_FRAMES} frames"));
    }
    Ok(log
        .chunks_exact(width)
        .map(|row| {
            let mut data = row[1..].iter();
            let pads = ports.map(|active| if active { *data.next().unwrap() } else { 0 });
            Frame {
                commands: row[0],
                pads,
            }
        })
        .collect())
}

fn validate_headers(headers: &[(String, String)], require_guid: bool) -> Result<(), String> {
    let mut seen = HashSet::new();
    for (key, value) in headers {
        if !matches!(key.as_str(), "author" | "comment" | "subtitle") && !seen.insert(key.as_str())
        {
            return Err(format!("FM2: duplicate {key}"));
        }
        let valid = match key.as_str() {
            "emuVersion" | "rerecordCount" => value.parse::<i32>().is_ok_and(|v| v >= 0),
            "RAMInitOption" | "RAMInitSeed" => value.parse::<i32>().is_ok(),
            "NewPPU" => matches!(value.as_str(), "0" | "1"),
            "romFilename" => !value.is_empty(),
            "romChecksum" => parse_checksum(value).is_ok(),
            "guid" => value.len() == 36 && Uuid::parse_str(value).is_ok(),
            "author" | "comment" | "subtitle" => true,
            _ => return Err(format!("FM2: unsupported header {key}")),
        };
        if !valid {
            return Err(format!("FM2: invalid {key}"));
        }
    }
    for key in ["emuVersion", "romFilename", "romChecksum", "guid"] {
        if (key != "guid" || require_guid) && !seen.contains(key) {
            return Err(format!("FM2: missing {key}"));
        }
    }
    Ok(())
}

/// Emit a canonical text log. Preserve the GUID or generate one for a new FM2.
pub fn encode(movie: &Movie) -> Result<Vec<u8>, String> {
    movie.validate()?;
    let headers: Vec<_> = movie
        .headers
        .iter()
        .filter(|(key, _)| !key.starts_with("bk2.") && !key.starts_with("fcm."))
        .cloned()
        .collect();
    validate_headers(&headers, false)?;
    let mut out = Vec::new();
    writeln!(
        out,
        "version 3\npalFlag {}\nfourscore 0\nport0 {}\nport1 {}\nport2 0",
        u8::from(movie.region == Region::Pal),
        u8::from(movie.ports[0]),
        u8::from(movie.ports[1])
    )
    .unwrap();
    if !headers.iter().any(|(key, _)| key == "guid") {
        writeln!(out, "guid {}", Uuid::new_v4()).unwrap();
    }
    for (key, value) in headers {
        let field = if key == "author" {
            "comment author"
        } else {
            &key
        };
        writeln!(out, "{field} {value}").unwrap();
    }
    for row in &movie.frames {
        write!(out, "|{}|", row.commands).unwrap();
        for (active, mask) in movie.ports.into_iter().zip(row.pads) {
            if active {
                for (column, name) in b"RLDUTSBA".iter().enumerate() {
                    out.push(if mask & (128 >> column) != 0 {
                        *name
                    } else {
                        b'.'
                    });
                }
            }
            out.push(b'|');
        }
        out.extend_from_slice(b"|\n");
    }
    Ok(out)
}
