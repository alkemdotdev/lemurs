//! Cheat codes for RAM and for the program.
//!
//! | Code | Effect |
//! | --- | --- |
//! | `AAAA:VV` | Keep a byte at a value |
//! | `AAAA?CC:VV` | The same, only while the byte is CC |
//! | `SXIOPO`, `YEUZUGAA` | Game Genie codes of six or eight letters |
//!
//! Addresses and bytes are hexadecimal. Join several codes with `+`.

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Cheat {
    address: u16,
    compare: Option<u8>,
    value: u8,
}

impl Cheat {
    fn parse(code: &str) -> Option<Self> {
        let code = code.trim();
        let Some((place, value)) = code.split_once(':') else {
            return Self::game_genie(code);
        };
        let hex = |s: &str, digits| {
            (s.len() == digits && s.bytes().all(|b| b.is_ascii_hexdigit()))
                .then(|| u16::from_str_radix(s, 16).ok())?
        };
        let (address, compare) = match place.split_once('?') {
            Some((address, compare)) => (address, Some(hex(compare, 2)? as u8)),
            None => (place, None),
        };
        Some(Self {
            address: hex(address, 4).filter(|a| !(0x2000..0x8000).contains(a))?,
            compare,
            value: hex(value, 2)? as u8,
        })
    }

    /// <https://www.nesdev.org/wiki/Game_Genie#Code_format>
    fn game_genie(code: &str) -> Option<Self> {
        let letter = |c: char| "APZLGITYEOXUKSVN".find(c.to_ascii_uppercase());
        let n: Vec<u16> = (code.chars().map(letter))
            .map(|n| n.map(|n| n as u16))
            .collect::<Option<_>>()?;
        let (&[a, b, c, d, e, f], rest) = n.split_first_chunk()?;
        let byte = |low: u16, high: u16, bit3: u16| {
            ((high & 7) << 4 | (low & 8) << 4 | low & 7 | bit3 & 8) as u8
        };
        let address = 0x8000
            | (d & 7) << 12
            | (f & 7) << 8
            | (e & 8) << 8
            | (c & 7) << 4
            | (b & 8) << 4
            | e & 7
            | d & 8;
        let (value, compare) = match *rest {
            [] => (byte(a, b, f), None),
            [g, h] => (byte(a, b, h), Some(byte(g, h, f))),
            _ => return None,
        };
        Some(Self {
            address,
            compare,
            value,
        })
    }

    pub fn apply(self, ram: &mut [u8; 2048]) {
        if self.address < 0x2000 {
            let byte = &mut ram[usize::from(self.address & 0x7ff)];
            if self.compare.is_none_or(|c| c == *byte) {
                *byte = self.value;
            }
        }
    }

    /// Change each 8 KiB bank in which the code can hit, and return what was there.
    ///
    /// A cheat cartridge watches the address instead. The difference shows only if a
    /// game also runs the same bank at another address.
    pub fn patch(self, program: &mut [u8]) -> Vec<(usize, u8)> {
        if self.address < 0x8000 || program.is_empty() {
            return vec![];
        }
        // A program of 32 KiB or less never moves.
        let (first, step) = if program.len() <= 0x8000 {
            (usize::from(self.address & 0x7fff) % program.len(), 0x8000)
        } else {
            (usize::from(self.address & 0x1fff), 0x2000)
        };
        let mut old = vec![];
        for at in (first..program.len()).step_by(step) {
            if self.compare.is_none_or(|c| c == program[at]) {
                old.push((at, std::mem::replace(&mut program[at], self.value)));
            }
        }
        old
    }
}

/// All parts of one code, or nothing if any part is wrong.
pub fn parse(code: &str) -> Option<Vec<Cheat>> {
    code.split('+').map(Cheat::parse).collect()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn codes_write_work_ram_and_bad_ones_are_refused() {
        let mut ram = [0; 2048];
        ram[0x10] = 5;
        for cheat in parse("075A:09+0810?05:07 + 0011?01:FF").unwrap() {
            cheat.apply(&mut ram);
        }
        assert_eq!((ram[0x75a], ram[0x10], ram[0x11]), (9, 7, 0));
        for bad in [
            "",
            "SXIOP",
            "SXIOPOA",
            "SXIOPB",
            "75A:09",
            "6000:01",
            "0000:1",
            "0000:01+x",
            "+000:01",
        ] {
            assert_eq!(parse(bad), None, "{bad}");
        }
    }

    #[test]
    fn game_genie_codes_decode_and_patch_only_matching_banks() {
        // Super Mario Bros. with infinite lives.
        let code = |address, compare, value| {
            Some(vec![Cheat {
                address,
                compare,
                value,
            }])
        };
        assert_eq!(parse("SXIOPO"), code(0x91d9, None, 0xad));
        // The example for eight letters on the NESdev wiki.
        assert_eq!(parse("zexpygla"), code(0x94a7, Some(0x03), 0x02));
        let mut program = vec![0; 0x10000];
        program[0x2000 + 0x14a7] = 3;
        let old = parse("ZEXPYGLA").unwrap()[0].patch(&mut program);
        assert_eq!(old, [(0x34a7, 3)]);
        assert_eq!(program[0x34a7], 2);
        let mut small = vec![0; 0x4000];
        assert_eq!(parse("D1D9:01").unwrap()[0].patch(&mut small).len(), 1);
        assert_eq!(small[0x11d9], 1);
    }
}
