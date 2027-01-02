//! Keep both generated sources in fresh private directories inside the checkout.
use super::Result;
use std::{
    fs,
    path::{Component, Path},
};

pub(super) fn new_directory(path: &Path) -> Result<()> {
    let mut parts = path.components();
    if parts.next() != Some(Component::Normal(".local".as_ref()))
        || parts.clone().next().is_none()
        || parts.any(|p| !matches!(p, Component::Normal(_)))
    {
        return Err("expected a new directory below .local/".into());
    }
    let mut builder = fs::DirBuilder::new();
    #[cfg(unix)]
    std::os::unix::fs::DirBuilderExt::mode(&mut builder, 0o700);
    let mut parent = Path::new(".").to_owned();
    for part in path.parent().unwrap().components() {
        parent.push(part);
        if !parent.try_exists()? {
            builder.create(&parent)?;
        }
        if !fs::symlink_metadata(&parent)?.is_dir() {
            return Err("expected an ordinary directory below the checkout".into());
        }
    }
    builder.create(path)?;
    Ok(())
}
