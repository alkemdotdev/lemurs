//! The consoles that byte 13 of an NES 2.0 header names. Mirrors
//! `Lemurs/NES/ConsoleKind.lean`.

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
#[repr(u8)]
pub enum ConsoleKind {
    /// An NES, a Famicom or an arcade machine.
    #[default]
    Standard,
    /// A famiclone whose CPU keeps the decimal mode.
    Decimal,
    Vt01,
    Vt02,
    Vt03,
    /// UMC's UM6578 and the UM6576, its predecessor.
    Um6578,
}

impl ConsoleKind {
    /// The console behind the low half of byte 13.
    pub(crate) fn of_header(number: u8) -> Option<Self> {
        Some(match number {
            3 => Self::Decimal,
            5 => Self::Vt01,
            6 => Self::Vt02,
            7 => Self::Vt03,
            11 => Self::Um6578,
            _ => return None,
        })
    }

    /// The pages of these mapper numbers describe one console only.
    pub(crate) fn of_mapper(mapper: u16) -> Option<Self> {
        matches!(mapper, 405 | 600 | 601 | 602).then_some(Self::Um6578)
    }

    /// The engines play it.
    pub(crate) fn supported(self) -> bool {
        matches!(self, Self::Standard | Self::Um6578)
    }

    /// It has a bus of its own, so the chips run in step on a path of their own.
    pub(crate) fn own_bus(self) -> bool {
        self == Self::Um6578
    }
}
