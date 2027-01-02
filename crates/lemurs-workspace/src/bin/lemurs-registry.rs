//! The website build needs only the workspace reader, not the emulator toolchain.
fn main() -> Result<(), Box<dyn std::error::Error>> {
    let workspace = lemurs_workspace::Workspace::find(&std::env::current_dir()?)?;
    serde_json::to_writer_pretty(std::io::stdout().lock(), &workspace.registry()?)?;
    Ok(())
}
