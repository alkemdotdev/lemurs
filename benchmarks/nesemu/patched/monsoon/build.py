#!/usr/bin/env python3
"""Backport the Monsoon development APU into the pinned 0.2.5 benchmark worker."""

import argparse
import hashlib
import json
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
REV = "59a9ac99225ba6d82f4cb3ad4b2efe271fc7e8db"
UPSTREAM = f"https://raw.githubusercontent.com/EmIsGreat/Monsoon-Emulator/{REV}/core/src/emulation"
CRATE = "monsoon-core-0.2.5"
BINARY = "bench-monsoon-audio-patched"


def fetch(url, sha, dest):
    subprocess.run(["curl", "-qfsSL", "--retry", "3", url, "-o", dest], check=True)
    if hashlib.sha256(dest.read_bytes()).hexdigest() != sha:
        raise ValueError(f"Wrong SHA-256 for {url}")


def patch(path, *edits):
    s = path.read_text()
    for old, new in edits:
        if s.count(old) != 1:
            raise ValueError(f"Expected one match for {old!r} in {path.name}")
        s = s.replace(old, new)
    path.write_text(s)


def part(text, first, after):
    start = text.index(first)
    return text[start : text.index(after, start)]


def backport(core, apu, board):
    emu = core / "src/emulation"
    # The benchmark takes mixed mono samples without the desktop audio device,
    # debug WAV exporter or resampler thread. Keep Monsoon's generators,
    # frame counter, mixer and filter. The shell supplies only sample delivery.
    body = (HERE / "apu.rs.in").read_text()
    body = body.replace("// CONSTANTS", part(apu, "use serde::", "#[derive(Debug)]"))
    body = body.replace(
        "// DEVICES", part(apu, "    pub frame_counter:", "    pub sample_producer:")
    )
    body = body.replace(
        "// CLOCK",
        part(
            apu,
            "        if let Some(res) = self.frame_counter.clock",
            "        if is_proper",
        ),
    )
    body = body.replace(
        "// SYNTHESIS",
        part(apu, "    #[inline]\n    pub fn clock_half_frame", "use std::fmt::{"),
    )
    filter_code = part(
        apu,
        "#[derive(Serialize, Deserialize, Clone, Debug, PartialEq)]\npub struct AudioFilter",
        "    pub fn reset(",
    )
    body = body.replace("// FILTER", filter_code + "}\n")
    (emu / "apu.rs").write_text(body)
    patch(
        emu / "mod.rs",
        ("pub(crate) mod board;", "pub(crate) mod apu;\npub(crate) mod board;"),
    )

    # Keep 0.2.5's original $4016 controller strobe and both pad read paths.
    regs = part(board, "    fn write_apu_io(", "fn get_len_halt_status_bit(")
    base = emu / "board.rs"
    old = part(base.read_text(), "    fn write_apu_io(", "pub struct PpuBusView")
    regs = regs.replace(
        part(regs, "            0x4016 =>", "            0x4017 =>"),
        part(old, "            0x4016 =>", "            _ =>"),
    )
    regs = regs.replace(
        "        match addr {",
        "        if (0x4010..=0x4013).contains(&addr) { self.apu.unsupported_dmc = true; }\n        match addr {",
    )
    regs = regs.replace(
        "if !dmc_bit {",
        "if dmc_bit { self.apu.unsupported_dmc = true; }\n                if !dmc_bit {",
    )
    patch(
        base,
        (old, regs),
        (
            "pub struct Board {",
            "use crate::emulation::apu::{Apu, EnvelopeUnit, LengthCounter, SweepUnit};\npub struct Board {\n    pub apu: Apu,",
        ),
        (
            "            cpu,\n            ppu,",
            "            cpu,\n            ppu,\n            apu: Apu::default(),",
        ),
        (
            "            cpu: Cpu::from",
            "            apu: Apu::default(),\n            cpu: Cpu::from",
        ),
        (
            "pub struct CpuBusView<'a> {",
            "pub struct CpuBusView<'a> {\n    apu: &'a mut Apu,",
        ),
        (
            "        irq: &'a mut bool,",
            "        apu: &'a mut Apu,\n        irq: &'a mut bool,",
        ),
        (
            "            ppu,\n            irq,",
            "            ppu,\n            apu,\n            irq,",
        ),
        (
            "fn poll_irq(&mut self) -> bool { *self.irq }",
            "fn poll_irq(&mut self) -> bool { *self.irq || self.apu.poll_irq() }",
        ),
        ("0x4000..=0x4014 => open_bus.read(),", "0x4015 => self.apu.status(),"),
        (
            "0x4000..=0x4014 => self.cpu_open_bus.read(),",
            "0x4015 => { let v = self.apu.status(); self.apu.frame_counter.frame_interrupt = false; v },",
        ),
    )
    for name, prefix in [("trace.rs", ""), ("util.rs", "$self.")]:
        text = f"&mut {prefix}board.irq,"
        patch(core / "src" / name, (text, f"&mut {prefix}board.apu, {text}"))

    patch(
        emu / "nes.rs",
        (
            "    pub fn last_memory_access",
            """    pub fn drain_audio(&mut self) -> Result<std::vec::Drain<'_, f32>, &'static str> {
        if self.board.apu.unsupported_dmc {
            return Err("Monsoon APU backport does not support DMC");
        }
        Ok(self.board.apu.samples.drain(..))
    }

    pub fn last_memory_access""",
        ),
        (
            "            let cpu_res = cpu.step(&mut cpu_bus_view!(self));",
            """            let cpu_res = cpu.step(&mut cpu_bus_view!(self));
            self.board.apu.tick();""",
        ),
    )


def build(root, out, scenes):
    lock = (EXTRA / "Cargo.lock").read_text()
    package = next(
        p for p in tomllib.loads(lock)["package"] if p["name"] == "monsoon-core"
    )
    if package["version"] != "0.2.5":
        raise ValueError("Monsoon pin changed. Review the backport.")
    fetch(
        f"https://static.crates.io/crates/monsoon-core/{CRATE}.crate",
        package["checksum"],
        root / "core.crate",
    )
    with tarfile.open(root / "core.crate") as archive:
        archive.extractall(root, filter="data")
    core = root / CRATE
    fetch(
        UPSTREAM + "/apu.rs",
        "5fd4066264e98ed8f2c36c61c1f8e55c2723d3a43269f111ddb5d034c7240c28",
        root / "apu.rs",
    )
    fetch(
        UPSTREAM + "/board.rs",
        "cac1d020c2bc5b2a2bfcff6be0ae4ce7972f7efc206c63827b36521dfee9f776",
        root / "board.rs",
    )
    backport(core, (root / "apu.rs").read_text(), (root / "board.rs").read_text())
    # Give the modified crate a distinct package name. The parity test
    # links both versions from the same dependency lock and source archive.
    patch(
        core / "Cargo.toml",
        ('name = "monsoon-core"', 'name = "monsoon-audio"'),
        ('name = "monsoon_core"', 'name = "monsoon_audio"'),
    )
    block = part(lock, '[[package]]\nname = "monsoon-core"', "\n\n")
    origin = f'source = "{package["source"]}"\nchecksum = "{package["checksum"]}"\n'
    patched = block.replace(origin, "").replace('"monsoon-core"', '"monsoon-audio"')
    lock = lock.replace(block, patched + "\n\n" + block)
    lock = lock.replace(' "monsoon-core",', ' "monsoon-audio",\n "monsoon-core",')
    (root / "Cargo.lock").write_text(lock)
    manifest = (EXTRA / "Cargo.toml").read_text()
    manifest += f'\n[dependencies.monsoon-audio]\npath = "{CRATE}"\n'
    manifest += f"\n[lib]\npath = {json.dumps((EXTRA / 'src/lib.rs').as_posix())}\n"
    manifest += f'\n[[bin]]\nname = "{BINARY}"\npath = "worker.rs"\n'
    manifest += '\n[[bin]]\nname = "parity"\npath = "parity.rs"\n'
    (root / "Cargo.toml").write_text(manifest)
    for file in ["worker.rs", "parity.rs"]:
        shutil.copyfile(HERE / file, root / file)
    target = root / "target"
    subprocess.run(
        [
            "cargo",
            "build",
            "--release",
            "--locked",
            "--jobs",
            "2",
            "--target-dir",
            target,
            "--bins",
        ],
        cwd=root,
        env=cargo_env(root),
        check=True,
    )
    worker = target / "release" / BINARY
    if scenes:
        verify(worker, scenes, root)
    out.mkdir(parents=True, exist_ok=True)
    shutil.copy2(worker, out / BINARY)


def verify(worker, scenes, root):
    images = [
        scenes / f"{name}.nes"
        for name in (
            "scroll",
            "background",
            "sprites",
            "cpu",
            "dma",
            "palette",
            "audio",
        )
    ]
    subprocess.run([worker.with_name("parity"), *images], check=True, timeout=60)

    def sample(image, active):
        reply = subprocess.check_output([worker, image, "240", "--av"], timeout=60)
        stats = json.loads(reply)
        if not (
            stats["width"] == 256
            and stats["height"] == 240
            and stats["video_format"] == "XRGB8888"
            and stats["audio_rate_hz"] == 48000
            and abs(stats["audio_frames"] - 191684) <= 2
            and (stats["audio_peak"] > 0) == active
        ):
            raise ValueError(f"{image.name}: wrong RGB or audio output: {stats}")
        return stats["audio_peak"]

    for image in images:
        sample(image, image.stem == "audio")
    # The synthetic cartridge enables four channels with LDA #$0F / STA $4015.
    # Compare silence, each individual source and an unsupported DMC request.
    data = bytearray(images[-1].read_bytes())
    if data[0x350:0x355] != bytes.fromhex("a9 0f 8d 15 40"):
        raise ValueError("Review the channel-enable instruction in BenchScene.lean")
    control = root / "channel.nes"
    peaks = []
    for mask in (0, 1, 2, 4, 8):
        data[0x351] = mask
        control.write_bytes(data)
        peaks.append(sample(control, mask != 0))
    if len(set(peaks)) != len(peaks):
        raise ValueError(f"Expected five distinct control peaks, got {peaks}")
    data[0x351] = 16
    control.write_bytes(data)
    result = subprocess.run(
        [worker, control, "60", "--av"], capture_output=True, check=False, timeout=60
    )
    if (
        result.returncode != 1
        or result.stdout
        or b"does not support DMC" not in result.stderr
    ):
        raise ValueError("DMC must fail without reporting a measurement")
    print(
        f"Monsoon APU backport: seven RGB+audio scenes passed, 420 frames matched stock. Control peaks: {peaks}"
    )


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--out-dir", type=Path, required=True)
    parser.add_argument("--verify", type=Path, metavar="SCENE_DIR")
    args = parser.parse_args()
    try:
        with tempfile.TemporaryDirectory() as work:
            build(Path(work), args.out_dir.resolve(), args.verify)
    except (OSError, ValueError, subprocess.SubprocessError, tarfile.TarError) as error:
        sys.exit(f"Monsoon APU backport: {error}")
