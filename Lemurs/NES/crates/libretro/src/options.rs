//! One table of settings. The C layer translates it for old and new frontends.
use lemurs_nes_accelerator::Region;
use std::ffi::CStr;

pub struct Choice {
    pub value: &'static CStr,
    pub label: &'static CStr,
}

pub struct Definition {
    pub key: &'static CStr,
    pub title: &'static CStr,
    pub info: &'static CStr,
    pub category: &'static CStr,
    /// The first choice is the default.
    pub choices: &'static [Choice],
}

pub const CATEGORIES: [(&CStr, &CStr, &CStr); 4] = [
    (c"video", c"Video", c"Colors and picture edges."),
    (c"audio", c"Audio", c"Sound output."),
    (c"input", c"Input", c"Controllers."),
    (c"system", c"System", c"How the console runs."),
];

macro_rules! choices {
    ($($value:literal => $label:literal),+ $(,)?) => {
        &[$(Choice { value: $value, label: $label }),+]
    };
}

pub const PALETTE: &CStr = c"lemurs_palette";
pub const DEPTH: &CStr = c"lemurs_color_depth";
pub const CROP_VERTICAL: &CStr = c"lemurs_crop_vertical";
pub const CROP_HORIZONTAL: &CStr = c"lemurs_crop_horizontal";
pub const FILTER: &CStr = c"lemurs_audio_filter";
pub const OPPOSITES: &CStr = c"lemurs_opposite_directions";
pub const TURBO: &CStr = c"lemurs_turbo";
pub const REGION: &CStr = c"lemurs_region";
pub const PLAYERS: &CStr = c"lemurs_players";
pub const ENGINE: &CStr = c"lemurs_engine";

pub const DEFINITIONS: [Definition; 10] = [
    Definition {
        key: PALETTE,
        title: c"Palette",
        info: c"Composite decodes the console's video signal. Custom reads lemurs.pal (192 or 1,536 bytes) from the system directory.",
        category: c"video",
        choices: choices![c"pixellate" => c"Pixellate", c"composite" => c"Composite", c"custom" => c"Custom"],
    },
    Definition {
        key: DEPTH,
        title: c"Color depth (restart)",
        info: c"16-bit halves the size of each picture and rounds its colors.",
        category: c"video",
        choices: choices![c"32" => c"32-bit", c"16" => c"16-bit"],
    },
    Definition {
        key: CROP_VERTICAL,
        title: c"Crop top and bottom",
        info: c"Hide rows that many televisions did not show.",
        category: c"video",
        choices: choices![c"0" => c"0 px", c"8" => c"8 px", c"16" => c"16 px"],
    },
    Definition {
        key: CROP_HORIZONTAL,
        title: c"Crop left and right",
        info: c"Hide columns where scrolling games often show wrong tiles.",
        category: c"video",
        choices: choices![c"0" => c"0 px", c"8" => c"8 px"],
    },
    Definition {
        key: FILTER,
        title: c"Audio filter",
        info: c"Console applies the three analog filters of an NES. Off delivers the plain DAC level.",
        category: c"audio",
        choices: choices![c"console" => c"Console", c"off" => c"Off"],
    },
    Definition {
        key: OPPOSITES,
        title: c"Left + Right, Up + Down",
        info: c"Released lets go of both directions. Recorded runs can need them together.",
        category: c"input",
        choices: choices![c"allowed" => c"Allowed", c"released" => c"Released"],
    },
    Definition {
        key: TURBO,
        title: c"Turbo on X and Y",
        info: c"Hold X for turbo A or Y for turbo B. Choose how long each press and release lasts.",
        category: c"input",
        choices: choices![c"off" => c"Off", c"1" => c"1 frame", c"2" => c"2 frames", c"4" => c"4 frames"],
    },
    Definition {
        key: PLAYERS,
        title: c"Players",
        info: c"Four plugs in a Four Score and reads ports 3 and 4. Games without support for it can misread the adapter.",
        category: c"input",
        choices: choices![c"2" => c"2", c"4" => c"4"],
    },
    Definition {
        key: REGION,
        title: c"Console region (restart)",
        info: c"Automatic reads an NES 2.0 header. An old header does not name a region and means NTSC.",
        category: c"system",
        choices: choices![c"auto" => c"Automatic", c"ntsc" => c"NTSC", c"pal" => c"PAL", c"dendy" => c"Dendy"],
    },
    Definition {
        key: ENGINE,
        title: c"Engine (restart)",
        info: c"Event-driven is faster. Single-step advances every chip on every CPU cycle, for comparison.",
        category: c"system",
        choices: choices![c"event-driven" => c"Event-driven", c"single-step" => c"Single-step"],
    },
];

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub enum Palette {
    #[default]
    Pixellate,
    Composite,
    Custom,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Settings {
    pub palette: Palette,
    pub deep_color: bool,
    pub crop_x: usize,
    pub crop_y: usize,
    pub filter: bool,
    pub opposites: bool,
    /// Frames that a turbo button stays down and then up.
    pub turbo: Option<u32>,
    pub four_players: bool,
    /// Replace the region in the header.
    pub region: Option<Region>,
    pub event_driven: bool,
}

impl Default for Settings {
    fn default() -> Self {
        Self::read(|_| None)
    }
}

impl Settings {
    /// Ask for every setting. An unknown or missing value means the default.
    pub fn read(mut value: impl FnMut(&'static CStr) -> Option<Vec<u8>>) -> Self {
        let mut get = |key| value(key).unwrap_or_default();
        let number = |text: Vec<u8>, allowed: &[usize]| {
            let n = std::str::from_utf8(&text).ok().and_then(|s| s.parse().ok());
            n.filter(|n| allowed.contains(n)).unwrap_or(0)
        };
        Self {
            palette: match get(PALETTE).as_slice() {
                b"composite" => Palette::Composite,
                b"custom" => Palette::Custom,
                _ => Palette::Pixellate,
            },
            deep_color: get(DEPTH) != b"16",
            crop_x: number(get(CROP_HORIZONTAL), &[8]),
            crop_y: number(get(CROP_VERTICAL), &[8, 16]),
            filter: get(FILTER) != b"off",
            opposites: get(OPPOSITES) != b"released",
            turbo: match number(get(TURBO), &[1, 2, 4]) {
                0 => None,
                n => Some(n as u32),
            },
            four_players: get(PLAYERS) == b"4",
            region: std::str::from_utf8(&get(REGION))
                .ok()
                .and_then(|name| name.parse().ok()),
            event_driven: get(ENGINE) != b"single-step",
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn every_listed_choice_changes_the_settings_and_the_first_is_the_default() {
        for d in &DEFINITIONS {
            let with = |c: &Choice| {
                Settings::read(|key| (key == d.key).then(|| c.value.to_bytes().to_vec()))
            };
            let seen: Vec<_> = d.choices.iter().map(with).collect();
            assert_eq!(seen[0], Settings::default(), "{:?}", d.key);
            for (i, a) in seen.iter().enumerate() {
                assert!(!seen[..i].contains(a), "{:?} choice {i}", d.key);
            }
            assert!(CATEGORIES.iter().any(|c| c.0 == d.category));
        }
    }
}
