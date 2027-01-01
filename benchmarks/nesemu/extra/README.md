# Run four more NES emulators

**TL;DR** Build these optional workers to compare four independent Rust emulators on the same NTSC cartridges and controller inputs as Lemurs.

From the repository root, run

```sh
out=$(mktemp -d)
cargo build --locked --release --manifest-path benchmarks/nesemu/extra/Cargo.toml --target-dir "$out"
cargo lemurs bench-nesemu --case audio --worker-bin \
  "$out/release/bench-xnes" "$out/release/bench-monsoon" \
  "$out/release/bench-yane" "$out/release/bench-nes-sim"
```

Remove `--case audio` to run every scene. The [benchmark guide](../README.md)
describes the timing interval, frame checks and baseline.

| Upstream | Output modes | License |
| --- | --- | --- |
| [x-nes 0.1.2](https://crates.io/crates/x-nes/0.1.2) | Color codes, RGB, RGB + audio | MIT or Apache-2.0 |
| [Monsoon 0.2.5](https://crates.io/crates/monsoon-core/0.2.5) | Color codes, RGB | Apache-2.0 |
| [YANE 1.1.11](https://crates.io/crates/yane/1.1.11) | RGB + audio | MIT |
| [nes-sim 0.4.0](https://crates.io/crates/nes-sim/0.4.0) | RGB + audio | MIT |

The [lockfile](Cargo.lock) pins the upstream sources separately from the
Lemurs workspace. All four cores render each frame. None exposes a
state-only mode here. The worker converts color indices to XRGB8888 with
Monsoon’s 2C02G palette inside the RGB timer.

- **x-nes** outputs 48kHz audio on request. A zero sample rate disables
  sample generation. The worker rejects unexpected samples.
- **Monsoon** uses version 0.2.5 for stable Rust. Version 0.2.10 requires
  nightly features. The worker reads memory through its debugger.
- **YANE** mixes once per CPU cycle. The worker averages samples into
  48kHz intervals and carries partial intervals across frames.
- **nes-sim** uses the `debug` feature in a release build to read RAM.
  For cartridge diagnostics, the worker reads a disposable copy of the
  machine because a debugger read changes the live CPU data bus.

Use `--describe` on one worker to inspect its identity and modes.
The diagnostic runners use `--diagnostic` for cartridge RAM,
`--sprites` for the status byte and pixel crop, and `--coin` for
AccuracyCoin menu observations. The parent runners grade those observations.
