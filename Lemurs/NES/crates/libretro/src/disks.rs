//! The drive of a Famicom Disk System: swap sides and keep what a game wrote.
//!
//! The file that the player owns never changes. A written disk goes to
//! `NAME.lemurs.fds` in the save directory and replaces the original at the next start.
use crate::{
    abi::{DiskControl, GameInfo},
    console::{Console, is_disk},
    enter,
    frontend::Frontend,
};
use std::{
    ffi::c_uint,
    fs,
    path::{Path, PathBuf},
};

pub struct Drive {
    sides: usize,
    /// Counted from zero. One past the last means that no disk is chosen.
    index: usize,
    ejected: bool,
    path: Option<PathBuf>,
}

impl Drive {
    pub const fn empty() -> Self {
        Self {
            sides: 0,
            index: 0,
            ejected: false,
            path: None,
        }
    }

    pub fn new(sides: usize, path: Option<&Path>) -> Self {
        Self {
            sides,
            path: path.map(Path::to_owned),
            ..Self::empty()
        }
    }
}

fn save_path(frontend: &Frontend, game: Option<&Path>) -> Option<PathBuf> {
    let name = game?.file_stem()?.to_str()?;
    Some(
        frontend
            .save_directory()?
            .join(format!("{name}.lemurs.fds")),
    )
}

/// The disk as an earlier session left it.
pub fn saved(frontend: &Frontend, image: &[u8], game: Option<&Path>) -> Option<Vec<u8>> {
    let disk = is_disk(image).then(|| fs::read(save_path(frontend, game)?).ok())??;
    is_disk(&disk).then_some(disk)
}

pub fn store(frontend: &Frontend, console: &Console, drive: &Drive) -> Result<(), String> {
    let Some(disk) = console.changed_disk()? else {
        return Ok(());
    };
    let path = save_path(frontend, drive.path.as_deref())
        .ok_or("the frontend names no save directory or game file")?;
    // Replace the old save only once the new one is complete.
    let part = path.with_extension("part");
    fs::write(&part, disk)
        .and_then(|()| fs::rename(&part, &path))
        .map_err(|error| format!("{}: {error}", path.display()))
}

unsafe extern "C" fn set_eject_state(ejected: bool) -> bool {
    enter(|core| {
        let Some(console) = &mut core.console else {
            return false;
        };
        let drive = &mut core.drive;
        let side = if ejected || drive.index >= drive.sides {
            0
        } else {
            drive.index + 1
        };
        let done = drive.sides != 0 && console.insert_side(side).is_ok();
        if done {
            drive.ejected = ejected;
        }
        done
    })
}

unsafe extern "C" fn get_eject_state() -> bool {
    enter(|core| core.drive.ejected)
}

unsafe extern "C" fn get_image_index() -> c_uint {
    enter(|core| core.drive.index as c_uint)
}

/// Allowed only while the drive is open.
unsafe extern "C" fn set_image_index(index: c_uint) -> bool {
    enter(|core| {
        let allowed = core.drive.ejected;
        if allowed {
            core.drive.index = (index as usize).min(core.drive.sides);
        }
        allowed
    })
}

unsafe extern "C" fn get_num_images() -> c_uint {
    enter(|core| core.drive.sides as c_uint)
}

/// One file holds all sides, so nobody can add another.
unsafe extern "C" fn replace_image_index(_: c_uint, _: *const GameInfo) -> bool {
    false
}

unsafe extern "C" fn add_image_index() -> bool {
    false
}

pub static CONTROL: DiskControl = DiskControl {
    set_eject_state,
    get_eject_state,
    get_image_index,
    set_image_index,
    get_num_images,
    replace_image_index,
    add_image_index,
};
