"""Build isolated output-mode experiments from the stock Rust worker lockfile."""

import argparse
import hashlib
import json
import os
import shutil
import subprocess
import sys
import tarfile
import tempfile
import tomllib
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parent))
from rust_env import cargo_env

EXTRA = HERE.parents[1] / "extra"
CRATES = ("monsoon-core", "nes-sim", "x-nes", "yane")
WORKERS = ("monsoon", "nes-sim", "xnes", "yane")
SCENES = ("scroll", "sprites", "background", "cpu", "dma", "palette", "audio")


def patch(root, name):
    # Do not let git discover a parent repository and drop out-of-prefix hunks.
    env = dict(os.environ, GIT_CEILING_DIRECTORIES=str(root.parent))
    subprocess.run(
        ["git", "apply", "--whitespace=error-all", HERE / (name + ".patch")],
        cwd=root,
        env=env,
        check=True,
    )


def prepare(extra, stage):
    project = stage / "benchmarks/nesemu/extra"
    project.mkdir(parents=True)
    for f in ("Cargo.toml", "Cargo.lock"):
        shutil.copyfile(extra / f, project / f)
    shutil.copytree(extra / "src", project / "src")
    # The stock worker shares its diagnostic protocol with the TetaNES adapter.
    shared = Path("Lemurs/NES/crates/lemurs-tetanes/src/diagnostics.rs")
    (stage / shared).parent.mkdir(parents=True)
    shutil.copyfile(extra.parents[2] / shared, stage / shared)
    patch(project, "host")
    shutil.copyfile(HERE / "audit.rs", project / "src/audit.rs")
    return project


def vendor(project):
    # Cargo locates each exact locked package. Extract verified archives into
    # private paths instead of editing Cargo's registry or the stock worker.
    data = subprocess.check_output(
        ["cargo", "metadata", "--locked", "--format-version", "1"],
        cwd=project,
        env=cargo_env(project),
    )
    paths = {
        p["name"]: Path(p["manifest_path"]).parent
        for p in json.loads(data)["packages"]
        if p["name"] in CRATES
    }
    lock = project / "Cargo.lock"
    text = lock.read_text()
    entries = {
        p["name"]: p for p in tomllib.loads(text)["package"] if p["name"] in CRATES
    }
    lines = ["", "[patch.crates-io]"]
    for name in CRATES:
        entry = entries[name]
        root = paths[name]
        archive = root.parents[2] / "cache" / root.parent.name / (root.name + ".crate")
        if hashlib.sha256(archive.read_bytes()).hexdigest() != entry["checksum"]:
            raise ValueError(f"{name}: archive differs from Cargo.lock")
        with tarfile.open(archive, "r:gz") as crate:
            crate.extractall(project, filter="data")
        target = project / root.name
        if name == "x-nes":
            for f in target.rglob("*.rs"):
                f.write_bytes(f.read_bytes().replace(b"\r\n", b"\n"))
        patch(target, name)
        lines.append(f'{name} = {{ path = "{root.name}" }}')
        # Path packages have no registry source/checksum. Retain all versions
        # and dependency lists, and require Cargo to accept this lock unchanged.
        identity = f'name = "{name}"\nversion = "{entry["version"]}"\n'
        source = f'source = "{entry["source"]}"\nchecksum = "{entry["checksum"]}"\n'
        if text.count(identity + source) != 1:
            raise ValueError(f"expected exactly one locked {name}")
        text = text.replace(identity + source, identity)
    lock.write_text(text)
    with (project / "Cargo.toml").open("a") as out:
        print("\n".join(lines), file=out)
    patch(project, "adapters")


def build(project, directory, audit):
    flags = ["--check-cfg=cfg(lemurs_audit)"]
    if audit:
        flags.append("--cfg=lemurs_audit")
    env = cargo_env(project, *flags)
    subprocess.run(
        ["cargo", "build", "--release", "--locked", "--bins"],
        cwd=project,
        env=env,
        check=True,
    )
    directory.mkdir(parents=True, exist_ok=True)
    for name in WORKERS:
        binary = "bench-" + name
        shutil.copy2(
            project / "target/release" / binary, directory / (binary + "-patched")
        )


def verify(stock, audit, scenes):
    for name in WORKERS:
        binary = "bench-" + name + "-patched"
        for scene in SCENES:
            # 304 covers the maximum warm-up of 64 and all 240 timed frames.
            args = [scenes / (scene + ".nes"), "304"]
            print(
                f"{scene} / {name}: compare control, silent video and state", flush=True
            )
            with tempfile.TemporaryFile(dir=stock) as capture:
                subprocess.run(
                    [stock / binary, *args, "--capture"], stdout=capture, check=True
                )
                capture.seek(0)
                subprocess.run(
                    [audit / binary, *args, "--verify"], stdin=capture, check=True
                )


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--out-dir", type=Path, required=True)
    parser.add_argument(
        "--verify",
        type=Path,
        metavar="SCENES_DIR",
        help="also compare 304 frames per cartridge with stock",
    )
    parser.add_argument("--extra", type=Path, default=EXTRA)
    args = parser.parse_args()
    dest = args.out_dir.resolve()
    dest.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=dest) as tmp:
        stage = Path(tmp)
        project = prepare(args.extra.resolve(), stage)
        if args.verify:
            build(project, stage / "stock", True)
        vendor(project)
        if args.verify:
            build(project, stage / "audit", True)
            verify(stage / "stock", stage / "audit", args.verify)
        build(project, dest, False)


if __name__ == "__main__":
    main()
