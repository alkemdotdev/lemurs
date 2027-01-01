"""Keep Cargo on the same compiler in the checkout and temporary builds."""

import os
import shutil
import subprocess
from pathlib import Path

HERE = Path(__file__).resolve().parent


def cargo_env(project: Path, *flags: str):
    env = os.environ.copy()
    if shutil.which("rustup"):
        # Otherwise a temporary directory may use a different rustup default.
        toolchain = subprocess.check_output(
            ["rustup", "show", "active-toolchain"], text=True, cwd=HERE
        ).split()[0]
        env["RUSTUP_TOOLCHAIN"] = toolchain

    def rustc(location):
        return subprocess.check_output(["rustc", "-vV"], cwd=location, env=env)

    if rustc(project) != subprocess.check_output(["rustc", "-vV"], cwd=HERE):
        raise RuntimeError("temporary build selected a different Rust compiler")
    sysroot = subprocess.check_output(
        ["rustc", "--print", "sysroot"], text=True, cwd=project, env=env
    ).strip()
    env["CARGO_ENCODED_RUSTFLAGS"] = "\x1f".join(
        [
            *flags,
            f"--remap-path-prefix={HERE.parents[2]}=/project",
            f"--remap-path-prefix={project}=/worker",
            f"--remap-path-prefix={env.get('CARGO_HOME', Path.home() / '.cargo')}=/cargo",
            f"--remap-path-prefix={sysroot}=/rust-sysroot",
        ]
    )
    env["CARGO_TARGET_DIR"] = str(project / "target")
    return env
