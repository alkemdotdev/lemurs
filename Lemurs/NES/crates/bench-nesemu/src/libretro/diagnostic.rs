//! Read the diagnostic cartridge's work RAM through the libretro memory map.
//! RETRO_MEMORY_SAVE_RAM often omits this block because it has no battery.
use super::{Call, Retro};
use anyhow::{Result, ensure};
use lemurs_nes_tetanes::diagnostics;
use std::{
    cell::Cell,
    ffi::{c_char, c_void},
    path::Path,
    ptr,
};

// ABI from libretro.h, RETRO_ENVIRONMENT_SET_MEMORY_MAPS.
#[repr(C)]
#[derive(Default)]
struct Descriptor {
    flags: u64,
    ptr: *const u8,
    offset: usize,
    start: usize,
    select: usize,
    disconnect: usize,
    len: usize,
    addrspace: *const c_char,
}

#[repr(C)]
struct Map {
    descriptors: *const Descriptor,
    count: u32,
}

const START: usize = 0x6000;
const PAGE: usize = 256;
type Pages = [*const u8; 32];
thread_local! {
    // The library and its RAM live on the Retro owner's thread. Copy only
    // the page pointers: Mesen's descriptor array lives on its stack.
    static WORK: Cell<Option<Pages>> = const { Cell::new(None) };
}

fn pages(descriptors: &[Descriptor]) -> Pages {
    let mut pages: Pages = [ptr::null(); 32];
    for d in descriptors {
        // The pinned cores publish ordinary 256 B, 1 KiB or 8 KiB windows.
        // Never infer CPU addresses from masked mappings or PPU descriptors.
        if !(START..0x8000).contains(&d.start)
            || !d.start.is_multiple_of(PAGE)
            || !d.len.is_power_of_two()
            || d.len < PAGE
            || d.len > 0x8000 - d.start
            || d.select != 0
            || d.disconnect != 0
            || !d.addrspace.is_null()
            || d.ptr.is_null()
            || d.flags & 1 != 0
            || d.offset > isize::MAX as usize - d.len
        {
            continue;
        }
        let first = (d.start - START) / PAGE;
        for i in 0..d.len / PAGE {
            let page = &mut pages[first + i];
            if !page.is_null() {
                // Do not guess which one corresponds to the current bank.
                return [ptr::null(); 32];
            }
            *page = d.ptr.wrapping_add(d.offset + i * PAGE);
        }
    }
    pages
}

// SAFETY: data points to a live retro_memory_map for the duration of this call.
// The library must keep its exposed RAM valid until unload, per libretro.h.
pub(super) unsafe fn memory_map(data: *mut c_void) -> bool {
    if WORK.get().is_none() {
        return false;
    }
    // SAFETY: inspect only during the callback.
    let map = unsafe { &*data.cast::<Map>() };
    WORK.set(Some([ptr::null(); 32]));
    if map.descriptors.is_null() || map.count == 0 || map.count > 65536 {
        return false;
    }
    // SAFETY: the libretro callback supplies this many live descriptors.
    let descriptors = unsafe { std::slice::from_raw_parts(map.descriptors, map.count as usize) };
    WORK.set(Some(pages(descriptors)));
    true
}

impl Retro {
    /// Use only with cores that publish stable CPU memory through memory maps.
    ///
    /// # Safety
    /// As for [Retro::load], the core is trusted native code. Its reported
    /// memory map must stay readable between calls until replaced or unloaded.
    pub unsafe fn load_diagnostic(path: &Path, image: &[u8]) -> Result<Self> {
        ensure!(
            super::DIRECTORY.get().is_none(),
            "use a fresh process for each diagnostic"
        );
        WORK.set(Some([ptr::null(); 32]));
        // SAFETY: same caller contract as load, plus stable mapped RAM.
        unsafe { Self::load(path, image) }
    }

    /// Load with chosen core options and watch the cartridge's work RAM.
    ///
    /// # Safety
    /// As for [Retro::load_diagnostic].
    pub unsafe fn load_observer(
        path: &Path,
        image: &[u8],
        startup: &super::Startup,
    ) -> Result<Self> {
        ensure!(
            super::DIRECTORY.get().is_none(),
            "use a fresh process for each diagnostic"
        );
        WORK.set(Some([ptr::null(); 32]));
        // SAFETY: same caller contract as load_diagnostic.
        unsafe { Self::load_with(path, image, startup) }
    }

    /// Guard against accidentally attributing a measurement to a different core.
    pub fn verify_engine(&self, engine: &str) -> Result<()> {
        let project = self.name.split_whitespace().next().unwrap_or("");
        ensure!(
            project.eq_ignore_ascii_case(engine),
            "expected {engine}, got {}",
            self.name
        );
        Ok(())
    }

    /// Press the core's reset button without reloading the cartridge.
    pub fn reset(&mut self) -> Result<()> {
        // SAFETY: this is the libretro v1 void reset entry point. The library
        // is live and an exclusive borrow rules out outstanding RAM slices.
        unsafe {
            let reset = self._library.get::<Call>(b"retro_reset\0")?;
            reset();
        }
        Ok(())
    }
}

impl diagnostics::Console for Retro {
    fn step(&mut self) -> Result<(), String> {
        self.run_diagnostic(0).map_err(|e| e.to_string())
    }

    fn peek(&mut self, address: u16) -> Option<u8> {
        let offset = usize::from(address).checked_sub(START)?;
        let page = *WORK.get()?.get(offset / PAGE)?;
        if page.is_null() {
            return None;
        }
        // SAFETY: only load_diagnostic enables WORK. Its core is still live,
        // and maps the full page between calls on this thread.
        Some(unsafe { *page.add(offset % PAGE) })
    }

    fn reset(&mut self) -> bool {
        Retro::reset(self).is_ok()
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn complete_linear_windows_only() {
        let bytes = [0u8; 8192 + 16];
        let descriptor = |start, len| Descriptor {
            start,
            len,
            ptr: bytes.as_ptr(),
            offset: 16,
            ..Descriptor::default()
        };
        let map = pages(&[descriptor(0x6000, PAGE), descriptor(0x6400, 1024)]);
        assert_eq!(map[0], bytes[16..].as_ptr());
        assert!(map[1].is_null());
        assert_eq!(map[7], bytes[16 + 768..].as_ptr());
        assert_eq!(
            pages(&[descriptor(START, 8192)])[31],
            bytes[16 + 31 * PAGE..].as_ptr()
        );
        for d in [
            descriptor(0, 8192),
            descriptor(0x6001, PAGE),
            descriptor(0x6000, 64),
            Descriptor {
                select: 0x6000,
                ..descriptor(START, 8192)
            },
            Descriptor {
                offset: usize::MAX,
                ..descriptor(START, 8192)
            },
        ] {
            assert!(pages(&[d]).iter().all(|p| p.is_null()));
        }
        assert!(
            pages(&[descriptor(START, 8192), descriptor(START, PAGE)])
                .iter()
                .all(|p| p.is_null())
        );
    }
}
