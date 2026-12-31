use base64::{Engine as _, engine::general_purpose::STANDARD};

/// FM2 can represent the same 16 ROM checksum bytes in either format.
pub(crate) fn parse_checksum(value: &str) -> Result<[u8; 16], String> {
    if let Some(data) = value.strip_prefix("base64:") {
        if data.len() == 24
            && let Ok(bytes) = STANDARD.decode(data)
            && let Ok(hash) = bytes.try_into()
        {
            return Ok(hash);
        }
    } else if let Some(hex) = value.strip_prefix("0x")
        && hex.len() == 32
        && hex.bytes().all(|b| b.is_ascii_hexdigit())
        && let Ok(hash) = u128::from_str_radix(hex, 16)
    {
        return Ok(hash.to_be_bytes());
    }
    Err("expected a 16-byte base64: or 0x romChecksum".into())
}
