//! What a frontend can plug in, and how its buttons reach the console.
//!
//! Two standard pads take the short way, one byte each. Everything else goes through
//! the engine's device model, which reads a typed input for each of four sockets.
use crate::options::Settings;
use lemurs_nes_accelerator::{Device, Input};

/// Libretro's numbers for the buttons of a pad.
pub mod button {
    pub const B: u32 = 0;
    pub const TURBO_B: u32 = 1;
    pub const SELECT: u32 = 2;
    pub const START: u32 = 3;
    pub const UP: u32 = 4;
    pub const DOWN: u32 = 5;
    pub const LEFT: u32 = 6;
    pub const RIGHT: u32 = 7;
    pub const A: u32 = 8;
    pub const TURBO_A: u32 = 9;
    pub const L: u32 = 10;
    pub const R: u32 = 11;
}
use button::*;

/// The device classes and numbers of libretro that the core reads.
pub mod source {
    pub const JOYPAD: u32 = 1;
    pub const MOUSE: u32 = 2;
    pub const LIGHTGUN: u32 = 4;
    pub const MOUSE_X: u32 = 0;
    pub const MOUSE_Y: u32 = 1;
    pub const MOUSE_LEFT: u32 = 2;
    pub const MOUSE_RIGHT: u32 = 3;
    pub const GUN_TRIGGER: u32 = 2;
    pub const GUN_X: u32 = 13;
    pub const GUN_Y: u32 = 14;
    pub const GUN_OFFSCREEN: u32 = 15;
    pub const GUN_RELOAD: u32 = 16;
}

/// What the player chose for a port.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub enum Choice {
    Nothing,
    /// A standard pad, or what the cartridge header names.
    #[default]
    Automatic,
    Zapper,
    Paddle,
    PowerPad,
    Mouse,
}

impl Choice {
    fn device(self) -> Device {
        match self {
            Self::Nothing => Device::Empty,
            Self::Automatic => Device::Pad,
            Self::Zapper => Device::Zapper,
            Self::Paddle => Device::Paddle,
            Self::PowerPad => Device::PowerPad,
            Self::Mouse => Device::Mouse,
        }
    }
}

/// Answers a frontend gives about one port, class, and button or axis.
pub trait Buttons {
    /// All buttons of a pad, bit by libretro number.
    fn pad(&self, port: u32) -> u16;
    fn ask(&self, port: u32, class: u32, id: u32) -> i16;
}

/// The input of one picture.
pub enum Held {
    Pads([u8; 2]),
    Devices([Input; 4]),
}

/// A Zapper sends one pulse for each pull. This many pictures is enough for any game.
const PULL: u8 = 2;

#[derive(Default)]
pub struct Controllers {
    /// Nothing stands for two standard pads.
    devices: Option<[Device; 4]>,
    knobs: [i32; 4],
    pulls: [u8; 4],
    triggers: [bool; 4],
    frames: u32,
}

impl Controllers {
    /// Work out the sockets. `named` comes from the header of the cartridge.
    pub fn plan(choices: [Choice; 2], named: Option<[Device; 4]>, four: bool) -> [Device; 4] {
        let automatic = choices == [Choice::Automatic; 2];
        match named {
            Some(devices) if automatic => devices,
            _ if four && automatic => {
                let mut devices = [Device::Empty; 4];
                devices[0] = Device::FourScore;
                devices
            }
            _ => {
                let [one, two] = choices.map(Choice::device);
                [one, two, Device::Empty, Device::Empty]
            }
        }
    }

    pub fn standard() -> [Device; 4] {
        [Device::Pad, Device::Pad, Device::Empty, Device::Empty]
    }

    pub fn plug(&mut self, devices: [Device; 4]) {
        *self = Self {
            devices: (devices != Self::standard()).then_some(devices),
            knobs: [256; 4],
            frames: self.frames,
            ..Self::default()
        };
    }

    /// Turbo, knobs and triggers, so that a loaded state repeats the same inputs.
    pub fn save(&self) -> [u8; 28] {
        let mut out = [0; 28];
        out[..4].copy_from_slice(&self.frames.to_le_bytes());
        for i in 0..4 {
            out[4 + 4 * i..][..4].copy_from_slice(&self.knobs[i].to_le_bytes());
            out[20 + i] = self.pulls[i];
            out[24 + i] = self.triggers[i].into();
        }
        out
    }

    pub fn load(&mut self, saved: &[u8; 28]) {
        let word = |at: usize| [saved[at], saved[at + 1], saved[at + 2], saved[at + 3]];
        self.frames = u32::from_le_bytes(word(0));
        for i in 0..4 {
            self.knobs[i] = i32::from_le_bytes(word(4 + 4 * i));
            self.pulls[i] = saved[20 + i];
            self.triggers[i] = saved[24 + i] != 0;
        }
    }

    pub fn read(&mut self, settings: &Settings, from: &impl Buttons) -> Held {
        let frames = self.frames;
        self.frames = frames.wrapping_add(1);
        let pad = |port| nes_pad(settings, frames, from.pad(port));
        let Some(devices) = self.devices else {
            return Held::Pads([pad(0), pad(1)]);
        };
        Held::Devices(std::array::from_fn(|socket| {
            // A device on the expansion port listens to the second player.
            let port = if socket == 0 { 0 } else { 1 };
            match devices[socket] {
                Device::FourScore | Device::HoriHub => {
                    let all = (0..4).fold(0, |bits, p| bits | u32::from(pad(p)) << (8 * p));
                    Input::Buttons(all)
                }
                Device::Pad if socket >= 2 => Input::Buttons(pad(socket as u32).into()),
                Device::Pad | Device::FamicomPad => Input::Buttons(pad(port).into()),
                Device::PowerPad | Device::FamilyTrainer => {
                    // The twelve mat buttons follow the twelve buttons of a RetroPad.
                    Input::Buttons(u32::from(from.pad(port)) & 0xfff)
                }
                Device::Zapper | Device::VsZapper | Device::BandaiHyperShot => {
                    self.gun(devices[socket], socket, port, from)
                }
                Device::Paddle => self.paddle(socket, port, from),
                Device::Mouse | Device::SuborMouse => {
                    let mouse = |id| from.ask(port, source::MOUSE, id);
                    let step = |id| mouse(id).clamp(-127, 127) as i8;
                    Input::Motion {
                        right: step(source::MOUSE_X),
                        down: step(source::MOUSE_Y),
                        left_button: mouse(source::MOUSE_LEFT) != 0,
                        right_button: mouse(source::MOUSE_RIGHT) != 0,
                    }
                }
                _ => Input::Idle,
            }
        }))
    }

    fn gun(&mut self, device: Device, socket: usize, port: u32, from: &impl Buttons) -> Input {
        let ask = |id| from.ask(port, source::LIGHTGUN, id);
        // A shot away from the screen also pulls the trigger.
        let reload = ask(source::GUN_RELOAD) != 0;
        let held = ask(source::GUN_TRIGGER) != 0 || reload;
        if held && !self.triggers[socket] {
            self.pulls[socket] = PULL;
        }
        self.triggers[socket] = held;
        let pulse = self.pulls[socket] > 0;
        self.pulls[socket] = self.pulls[socket].saturating_sub(1);
        let place = |id, size: i32| ((i32::from(ask(id)) + 0x8000) * size) >> 16;
        let away = reload || ask(source::GUN_OFFSCREEN) != 0;
        Input::Gun {
            aim: (!away).then(|| {
                let x = place(source::GUN_X, 256) as u8;
                (x, place(source::GUN_Y, 240) as u8)
            }),
            trigger: if device == Device::BandaiHyperShot {
                held
            } else {
                pulse
            },
            buttons: 0,
        }
    }

    fn paddle(&mut self, socket: usize, port: u32, from: &impl Buttons) -> Input {
        // The measured range of an Arkanoid controller is about 0x62 to 0x152.
        let knob = &mut self.knobs[socket];
        let held = |id: u32| i32::from(from.pad(port) >> id & 1);
        // The knob may come from a state, so keep the sum in range.
        let moved = i32::from(from.ask(port, source::MOUSE, source::MOUSE_X));
        *knob = ((*knob).clamp(0, 511) + moved + 4 * (held(RIGHT) - held(LEFT))).clamp(0x62, 0x152);
        Input::Knob {
            position: *knob as u16,
            fire: held(A) != 0 || from.ask(port, source::MOUSE, source::MOUSE_LEFT) != 0,
        }
    }
}

/// The bits of an NES pad, A first, from a libretro button mask.
fn nes_pad(settings: &Settings, frames: u32, mask: u16) -> u8 {
    let held = |id: u32| u8::from(mask >> id & 1 != 0);
    let down = settings
        .turbo
        .is_some_and(|n| (frames / n).is_multiple_of(2));
    let turbo = |id| held(id) & u8::from(down);
    // Select to Right have the same order on both sides.
    let mut pad = (held(A) | turbo(TURBO_A)) | (held(B) | turbo(TURBO_B)) << 1 | mask as u8 & 0xfc;
    if !settings.opposites {
        for pair in [0x30, 0xc0] {
            if pad & pair == pair {
                pad &= !pair;
            }
        }
    }
    pad
}

#[cfg(test)]
mod tests {
    use super::*;

    struct Fake(Vec<((u32, u32, u32), i16)>, [u16; 4]);

    impl Buttons for Fake {
        fn pad(&self, port: u32) -> u16 {
            self.1[port as usize]
        }
        fn ask(&self, port: u32, class: u32, id: u32) -> i16 {
            let found = self.0.iter().find(|(key, _)| *key == (port, class, id));
            found.map_or(0, |(_, value)| *value)
        }
    }

    fn inputs(c: &mut Controllers, fake: &Fake) -> [Input; 4] {
        match c.read(&Settings::default(), fake) {
            Held::Devices(inputs) => inputs,
            Held::Pads(_) => panic!("expected devices"),
        }
    }

    #[test]
    fn four_players_share_one_adapter() {
        let mut c = Controllers::default();
        c.plug(Controllers::plan([Choice::Automatic; 2], None, true));
        let fake = Fake(vec![], [1 << A, 1 << B, 1 << START, 1 << RIGHT]);
        assert_eq!(inputs(&mut c, &fake)[0], Input::Buttons(0x8008_0201));
    }

    #[test]
    fn a_zapper_pulses_once_for_each_pull() {
        let mut c = Controllers::default();
        c.plug(Controllers::plan(
            [Choice::Automatic, Choice::Zapper],
            None,
            false,
        ));
        let gun = |id, value| ((1, source::LIGHTGUN, id), value);
        let held = Fake(
            vec![
                gun(source::GUN_TRIGGER, 1),
                gun(source::GUN_X, 0x7fff),
                gun(source::GUN_Y, -0x8000),
            ],
            [0; 4],
        );
        let pulse = |input| {
            matches!(
                input,
                Input::Gun {
                    trigger: true,
                    aim: Some((255, 0)),
                    ..
                }
            )
        };
        let seen: Vec<_> = (0..4).map(|_| pulse(inputs(&mut c, &held)[1])).collect();
        assert_eq!(seen, [true, true, false, false]);
    }

    #[test]
    fn a_header_names_devices_until_the_player_chooses() {
        let gun = [Device::Pad, Device::Zapper, Device::Empty, Device::Empty];
        let named = Some(gun);
        let auto = [Choice::Automatic; 2];
        assert_eq!(Controllers::plan(auto, named, false), gun);
        let chosen = Controllers::plan([Choice::Automatic, Choice::Nothing], named, false);
        assert_eq!(chosen[1], Device::Empty);
        assert_eq!(
            Controllers::plan(auto, None, false),
            Controllers::standard()
        );
    }
}
