//! What is plugged into the console. Mirrors `Lemurs/NES/Ports.lean`.
//!
//! Sockets 0 and 1 are the controller ports, which the CPU reads at $4016 and
//! $4017. Socket 2 is the Famicom's expansion port. Socket 3 is a second
//! expansion socket on an adapter or on an Arkanoid II controller.
use crate::ppu::Ppu;

mod device;
mod gun;
mod input;
mod keyboard;
mod mouse;
mod paddle;
mod storage;
mod table;
mod tablet;
#[cfg(test)]
mod vectors;

pub use device::Device;
pub use input::Input;

use gun::Gun;
use keyboard::{Keyboard, Piano};
use mouse::Mouse;
use paddle::Paddle;
use storage::{Barcode, BattleBox, TurboFile};
use table::Buttons;
use tablet::Tablet;

/// A device with its state.
#[cfg_attr(test, derive(Debug))]
#[derive(Clone, PartialEq, Eq)]
enum Plug {
    Empty,
    Buttons(Buttons),
    Gun(Gun),
    Paddle(Paddle),
    Mouse(Mouse),
    Keyboard(Keyboard),
    Piano(Piano),
    Tablet(Tablet),
    TurboFile(TurboFile),
    BattleBox(BattleBox),
    Barcode(Barcode),
}

impl Plug {
    fn new(device: Device) -> Self {
        if let Some(table) = table::table(device) {
            return Self::Buttons(Buttons::new(table));
        }
        match device {
            Device::Zapper => Self::Gun(Gun::new(gun::Kind::Zapper)),
            Device::BandaiHyperShot => Self::Gun(Gun::new(gun::Kind::HyperShot)),
            Device::VsZapper => Self::Gun(Gun::new(gun::Kind::Vs)),
            Device::PatrolmanGun => Self::Gun(Gun::new(gun::Kind::Patrolman)),
            Device::Paddle => Self::Paddle(Paddle::default()),
            Device::Mouse => Self::Mouse(Mouse::new(false)),
            Device::SuborMouse => Self::Mouse(Mouse::new(true)),
            Device::Keyboard | Device::SuborKeyboard => Self::Keyboard(Keyboard::default()),
            Device::Piano => Self::Piano(Piano::default()),
            Device::Tablet => Self::Tablet(Tablet::default()),
            Device::TurboFile => Self::TurboFile(TurboFile::new()),
            Device::BattleBox => Self::BattleBox(BattleBox::new()),
            Device::Barcode => Self::Barcode(Barcode::default()),
            _ => Self::Empty,
        }
    }

    /// The five data lines that this device drives on one register.
    fn lines(&self, socket: usize, port: usize, pins: u8, now: u64, lit: bool) -> u8 {
        match self {
            Self::Empty => 0,
            Self::Buttons(d) => d.lines(socket, port, pins),
            Self::Gun(d) => d.lines(socket, port, pins, lit),
            Self::Paddle(d) => d.lines(socket, port, pins, now),
            Self::Mouse(d) => d.lines(socket, port, pins),
            Self::Keyboard(d) => d.lines(port, pins),
            Self::Piano(d) => d.lines(port),
            Self::Tablet(d) => d.lines(port, pins),
            Self::TurboFile(d) => d.lines(port),
            Self::BattleBox(d) => d.lines(port),
            Self::Barcode(d) => d.lines(port, now),
        }
    }

    /// The OUT pins change from `old` to `new`.
    fn drive(&mut self, old: u8, new: u8, now: u64) {
        match self {
            Self::Buttons(d) => d.drive(old, new),
            Self::Gun(d) => d.drive(old, new),
            Self::Paddle(d) => d.drive(old, new, now),
            Self::Mouse(d) => d.drive(old, new),
            Self::Keyboard(d) => d.drive(old, new),
            Self::Piano(d) => d.drive(old, new),
            Self::Tablet(d) => d.drive(old, new),
            Self::TurboFile(d) => d.drive(old, new),
            Self::BattleBox(d) => d.drive(old, new),
            Self::Empty | Self::Barcode(_) => {}
        }
    }

    /// A read of one register ends.
    fn clock(&mut self, socket: usize, port: usize, pins: u8, now: u64) {
        match self {
            Self::Buttons(d) => d.clock(port, pins),
            Self::Gun(d) => d.clock(port, pins),
            Self::Paddle(d) if port == Paddle::knob_port(socket) => d.clock(pins, now),
            Self::Mouse(d) if port == socket & 1 => d.clock(pins),
            Self::Piano(d) => d.clock(port),
            Self::BattleBox(d) => d.clock(port, pins),
            _ => {}
        }
    }

    /// Why this device cannot take this input.
    fn check(&self, input: Input) -> Result<(), &'static str> {
        let fits = match (self, input) {
            (_, Input::Idle) | (Self::Mouse(_), Input::Motion { .. }) => true,
            (Self::Tablet(_), Input::Stylus { .. }) | (Self::Barcode(_), Input::Barcode(_)) => true,
            (Self::Buttons(d), Input::Buttons(held)) => u64::from(held) < 1 << d.table.names.len(),
            (Self::Gun(d), Input::Gun { aim, buttons, .. }) => {
                aim.is_none_or(|(_, y)| y < 240) && (buttons == 0 || d.kind == gun::Kind::HyperShot)
            }
            (Self::Paddle(_), Input::Knob { position, .. }) => position < 512,
            (Self::Keyboard(_), Input::Keys(held)) => held < 1 << Keyboard::KEYS,
            (Self::Piano(_), Input::Keys(held)) => held < 1 << Piano::KEYS,
            _ => return Err("the input does not fit the device"),
        };
        if fits {
            Ok(())
        } else {
            Err("the input is out of range")
        }
    }

    /// Take the input of the next picture, which `check` has passed.
    fn press(&mut self, input: Input, now: u64) {
        if let Self::Gun(gun) = self {
            gun.restart();
        }
        match (self, input) {
            (Self::Buttons(d), Input::Buttons(held)) => d.held = held,
            (Self::Buttons(d), _) => d.held = 0,
            (
                Self::Gun(d),
                Input::Gun {
                    aim,
                    trigger,
                    buttons,
                },
            ) => {
                (d.aim, d.trigger) = (aim, trigger);
                d.serial.held = match d.kind {
                    gun::Kind::Vs => trigger.into(),
                    _ => buttons.into(),
                };
            }
            (Self::Gun(d), _) => (d.aim, d.trigger, d.serial.held) = (None, false, 0),
            (Self::Paddle(d), Input::Knob { position, fire }) => {
                (d.position, d.fire) = (position, fire);
            }
            (Self::Paddle(d), _) => d.fire = false,
            (
                Self::Mouse(d),
                Input::Motion {
                    right,
                    down,
                    left_button,
                    right_button,
                },
            ) => {
                d.step(right, down);
                (d.left_button, d.right_button) = (left_button, right_button);
            }
            (Self::Mouse(d), _) => (d.left_button, d.right_button) = (false, false),
            (Self::Keyboard(Keyboard { held, .. }) | Self::Piano(Piano { held, .. }), input) => {
                *held = if let Input::Keys(keys) = input {
                    keys
                } else {
                    0
                };
            }
            (Self::Tablet(d), Input::Stylus { x, y, touch, click }) => {
                (d.at, d.touch, d.click) = ([x, y], touch, click);
            }
            (Self::Tablet(d), _) => (d.touch, d.click) = (false, false),
            (Self::Barcode(d), Input::Barcode(text)) => *d = Barcode::send(text, now),
            (Self::Empty | Self::TurboFile(_) | Self::BattleBox(_) | Self::Barcode(_), _) => {}
        }
    }
}

/// Everything that is plugged in, and the OUT pins.
#[cfg_attr(test, derive(Debug))]
#[derive(Clone, PartialEq, Eq)]
pub(crate) struct Ports {
    sockets: [Plug; 4],
    devices: [Device; 4],
    /// The last write to $4016.
    written: u8,
    /// What the devices see. It follows a write on the next get-to-put edge.
    pins: u8,
    /// The guns have looked at every pixel up to this dot of the video chip.
    sensed: u64,
}

/// Whether socket `first + 1` can hold `b` beside `a`. An Arkanoid II controller
/// only takes another Arkanoid controller, and an adapter takes none.
fn leaves_room(a: Device, first: usize, b: Device) -> bool {
    if b == Device::Empty {
        true
    } else if first == 0 {
        !matches!(a, Device::FourScore | Device::PortTest)
    } else {
        a.sockets().contains(&3) && (a == Device::Paddle) == (b == Device::Paddle)
    }
}

impl Ports {
    /// `dot` is the time of the video chip.
    pub(crate) fn connect(devices: [Device; 4], dot: u64) -> Result<Self, String> {
        for (socket, device) in devices.into_iter().enumerate() {
            if !device.sockets().contains(&socket) {
                return Err(format!("socket {socket} cannot hold {}", device.name()));
            }
        }
        for first in [0, 2] {
            let [a, b] = [devices[first], devices[first + 1]];
            if !leaves_room(a, first, b) {
                return Err(format!("{} leaves no room for {}", a.name(), b.name()));
            }
        }
        Ok(Self {
            sockets: devices.map(Plug::new),
            devices,
            written: 0,
            pins: 0,
            sensed: dot,
        })
    }

    /// A number for what is plugged in, never zero.
    pub(crate) fn shape(&self) -> u32 {
        let number = |sum: u32, &device: &Device| sum * Device::ALL.len() as u32 + device as u32;
        1 + self.devices.iter().fold(0, number)
    }

    /// Hand each device its input. Change nothing if one of them cannot take it.
    pub(crate) fn press(&mut self, inputs: &[Input; 4], now: u64) -> Result<(), String> {
        for (socket, (plug, &input)) in self.sockets.iter().zip(inputs).enumerate() {
            let checked = plug.check(input);
            checked.map_err(|why| format!("socket {socket}: {why}"))?;
        }
        for (plug, &input) in self.sockets.iter_mut().zip(inputs) {
            plug.press(input, now);
        }
        Ok(())
    }

    /// The CPU writes $4016.
    pub(crate) fn write(&mut self, value: u8) {
        self.written = value & 7;
    }

    /// Bring the last write to the devices.
    #[inline]
    pub(crate) fn settle(&mut self, now: u64) {
        if self.written != self.pins {
            for plug in &mut self.sockets {
                plug.drive(self.pins, self.written, now);
            }
            self.pins = self.written;
        }
    }

    /// D0 to D4 of $4016, which is port 0, or of $4017. Guns need `sense` first.
    pub(crate) fn lines(&self, port: usize, now: u64, dot: u64) -> u8 {
        self.sockets.iter().enumerate().fold(0, |sum, (i, plug)| {
            let lit = matches!(plug, Plug::Gun(gun) if gun.lit(dot));
            sum | plug.lines(i, port, self.pins, now, lit)
        })
    }

    /// A read of one register ends.
    pub(crate) fn clock(&mut self, port: usize, now: u64) {
        for (socket, plug) in self.sockets.iter_mut().enumerate() {
            plug.clock(socket, port, self.pins, now);
        }
    }

    /// The lines of the port at $4026 of a UM6578 that a device pulls low.
    pub(crate) fn pulls_low(&self) -> u8 {
        let sends =
            |plug: &Plug| matches!(plug, Plug::Gun(gun) if gun.kind == gun::Kind::Patrolman);
        u8::from(self.sockets.iter().any(sends)) << 4
    }

    /// A light gun needs every row of every picture.
    pub(crate) fn watch_beam(&self) -> bool {
        self.sockets.iter().any(|plug| matches!(plug, Plug::Gun(_)))
    }

    /// Show the guns what the beam drew since the last time.
    pub(crate) fn sense(&mut self, ppu: &Ppu) {
        for plug in &mut self.sockets {
            if let Plug::Gun(gun) = plug {
                gun.sense(ppu, self.sensed);
            }
        }
        self.sensed = ppu.cycles;
    }

    /// The memory of a Turbo File or a Battle Box.
    pub(crate) fn storage(&self, socket: usize) -> Option<&[u8]> {
        match self.sockets.get(socket)? {
            Plug::TurboFile(file) => Some(&file.bytes),
            Plug::BattleBox(file) => Some(&file.bytes),
            _ => None,
        }
    }

    pub(crate) fn storage_mut(&mut self, socket: usize) -> Option<&mut [u8]> {
        match self.sockets.get_mut(socket)? {
            Plug::TurboFile(file) => Some(&mut file.bytes),
            Plug::BattleBox(file) => Some(&mut file.bytes),
            _ => None,
        }
    }
}

impl crate::state::State for Plug {
    fn pass(&mut self, tape: &mut impl crate::state::Tape) {
        // `Ports::shape` has compared the devices.
        match self {
            Self::Empty => {}
            Self::Buttons(d) => d.pass(tape),
            Self::Gun(d) => d.pass(tape),
            Self::Paddle(d) => d.pass(tape),
            Self::Mouse(d) => d.pass(tape),
            Self::Keyboard(d) => d.pass(tape),
            Self::Piano(d) => d.pass(tape),
            Self::Tablet(d) => d.pass(tape),
            Self::TurboFile(d) => d.pass(tape),
            Self::BattleBox(d) => d.pass(tape),
            Self::Barcode(d) => d.pass(tape),
        }
    }
}

crate::state::state!(Ports { sockets, written, pins, sensed; devices });
