//! Run one process with a time limit. A crash or an endless loop in one
//! emulator then costs one result and never the whole sweep.
use serde::{Deserialize, Serialize};
use std::{
    io::Read,
    process::{Child, Command, ExitStatus, Stdio},
    thread,
    time::{Duration, Instant},
};

/// A process that gave no recording. Neither case says anything good about
/// the image, so no report may count it as a pass.
#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum Failure {
    TimedOut { seconds: u64 },
    Crashed { reason: String },
}

impl Failure {
    fn crash(reason: impl ToString) -> Self {
        Self::Crashed {
            reason: reason.to_string(),
        }
    }
}

/// Return everything the process wrote to its standard output.
pub fn run(command: &mut Command, limit: Duration) -> Result<Vec<u8>, Failure> {
    let mut child = command
        .stdin(Stdio::null())
        .stdout(Stdio::piped())
        .stderr(Stdio::null())
        .spawn()
        .map_err(Failure::crash)?;
    let mut pipe = child.stdout.take().expect("a piped standard output");
    // Read on another thread, since a full pipe would block the process.
    let reader = thread::spawn(move || {
        let mut bytes = Vec::new();
        pipe.read_to_end(&mut bytes).map(|_| bytes)
    });
    let status = wait(&mut child, limit);
    let output = reader.join().expect("the reader does not panic");
    let status = status?;
    if !status.success() {
        return Err(Failure::crash(status));
    }
    output.map_err(Failure::crash)
}

fn wait(child: &mut Child, limit: Duration) -> Result<ExitStatus, Failure> {
    let start = Instant::now();
    loop {
        if let Some(status) = child.try_wait().map_err(Failure::crash)? {
            return Ok(status);
        }
        if start.elapsed() >= limit {
            // Reap the process too, so that no zombie outlives the sweep.
            let _ = child.kill();
            child.wait().map_err(Failure::crash)?;
            return Err(Failure::TimedOut {
                seconds: limit.as_secs(),
            });
        }
        thread::sleep(Duration::from_millis(5));
    }
}

#[cfg(all(test, unix))]
mod tests {
    use super::*;

    fn shell(script: &str, limit: Duration) -> Result<Vec<u8>, Failure> {
        run(Command::new("/bin/sh").args(["-c", script]), limit)
    }

    #[test]
    fn output_crash_and_timeout_are_three_outcomes() {
        let second = Duration::from_secs(20);
        // More than a pipe holds at once.
        let long = shell("head -c 300000 /dev/zero", second).unwrap();
        assert_eq!(long.len(), 300_000);
        let crash = shell("echo partial; kill -SEGV $$", second).unwrap_err();
        assert!(matches!(&crash, Failure::Crashed { reason } if reason.contains("11")));
        assert!(shell("exit 3", second).is_err());
        let stuck = shell("exec sleep 30", Duration::from_millis(50)).unwrap_err();
        assert_eq!(stuck, Failure::TimedOut { seconds: 0 });
    }
}
