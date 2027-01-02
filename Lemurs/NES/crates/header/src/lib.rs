//! Work out the header of an NES image from what its program does.
#![forbid(unsafe_code)]
pub mod code;
pub mod common;
pub mod fit;
pub mod image;
pub mod known;
pub mod lookalikes;
pub mod repair;
pub mod search;
pub mod trial;
pub mod wiring;
