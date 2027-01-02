//! What can be plugged in. Mirrors `Device` in `Ports.lean`.
use super::table::{self, BASIC_KEYS, NAMES, PIANO_KEYS, SUBOR_KEYS};

/// A plug for one of the four sockets. The NESdev wiki has a page for each one.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq, Hash)]
pub enum Device {
    #[default]
    Empty,
    /// The standard controller.
    Pad,
    /// The second pad of a Famicom, with its microphone.
    FamicomPad,
    SnesPad,
    VirtualBoyPad,
    /// The pad of the Famicom Network System.
    NetworkPad,
    TvNet,
    TvNetRank2,
    HoriTrack,
    Pachinko,
    PowerPad,
    TopRider,
    PartyTap,
    /// Four pads in both ports of the NES.
    FourScore,
    /// The Hori 4 Players Adapter with four pads, for the Famicom.
    HoriHub,
    PortTest,
    /// Two knobs for the prototype of Arkanoid II.
    PaddlePrototype,
    Mahjong,
    /// Also the Tap-tap Mat.
    FamilyTrainer,
    KonamiHyperShot,
    ExcitingBoxing,
    Zapper,
    BandaiHyperShot,
    VsZapper,
    /// The Arkanoid controller. Its wires depend on the socket.
    Paddle,
    /// The Super NES Mouse.
    Mouse,
    SuborMouse,
    /// The Family BASIC keyboard with an idle tape recorder.
    Keyboard,
    SuborKeyboard,
    /// The Doremikko piano.
    Piano,
    /// The Oeka Kids tablet.
    Tablet,
    TurboFile,
    BattleBox,
    Barcode,
    /// The gun of City Patrolman, which sends its aim. Only a UM6578 can read it.
    PatrolmanGun,
}

impl Device {
    pub const ALL: [Self; NAMES.len()] = table::ALL;

    /// A short name such as `famicom-pad`.
    pub fn name(self) -> &'static str {
        NAMES[self as usize]
    }

    pub fn named(name: &str) -> Option<Self> {
        Self::ALL.into_iter().find(|device| device.name() == name)
    }

    /// Names for the bits of `Input::Buttons`, from bit 0.
    pub fn buttons(self) -> &'static [&'static str] {
        table::table(self).map_or(&[], |table| table.names)
    }

    /// Names for the bits of `Input::Keys`, from bit 0.
    pub fn keys(self) -> &'static [&'static str] {
        match self {
            Self::Keyboard => &BASIC_KEYS,
            Self::SuborKeyboard => &SUBOR_KEYS,
            Self::Piano => &PIANO_KEYS,
            _ => &[],
        }
    }

    /// The sockets that the plug fits, from 0 to 3.
    pub fn sockets(self) -> &'static [usize] {
        table::sockets(self)
    }

    /// Byte 15 of an NES 2.0 image, or 0. It names a default expansion device.
    pub fn header_number(image: &[u8]) -> u8 {
        match image {
            [_, _, _, _, _, _, _, version, .., _] if image.len() >= 16 && version & 12 == 8 => {
                image[15] & 0x7f
            }
            _ => 0,
        }
    }

    /// The devices that the header asks for. `None` if it names nothing or a device
    /// that nobody models. A movie or a caller may always choose others.
    pub fn suggested(image: &[u8]) -> Option<[Self; 4]> {
        table::suggested(Self::header_number(image))
    }
}
